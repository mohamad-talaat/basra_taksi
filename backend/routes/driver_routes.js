// routes/driver_routes.js — منقول حرفياً من server.js (الأسطر 833-978) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireUser, AdvancedFeatures, requireSelfOrAdmin, models, redisManager } = ctx;

const geohash = require('ngeohash');

app.post('/api/drivers/nearby', requireUser, async (req, res) => {
  try {
    const { lat, lng, radius = 10, isPlusTrip = false } = req.body;

    if (!lat || !lng) {
      return res.status(400).json({ error: 'lat & lng مطلوبين' });
    }

    const drivers = await AdvancedFeatures.findBestDriver({
      lat,
      lng,
      radiusKm: radius,
      isPlusTrip,
      maxDrivers: 10,
    });

    console.log(`✅ Smart Match: ${drivers.length} سائق`);
    
    res.json({
      success: true,
      count: drivers.length,
      drivers: drivers.map(d => ({
        id: d.driverId,
        name: d.name,
        distance: d.distance,
        rating: d.rating,
        score: d.score,
      })),
    });

  } catch (error) {
    console.error('❌ Error finding drivers:', error);
    res.status(500).json({ error: error.message });
  }
});

app.post('/api/drivers/:driverId/location', requireSelfOrAdmin('driverId'), async (req, res) => {
  try {
    const { driverId } = req.params;
    const { lat, lng } = req.body;

    if (!lat || !lng) {
      return res.status(400).json({ error: 'lat & lng مطلوبين' });
    }

    const hash = geohash.encode(lat, lng, 6);

    await models.User.findOneAndUpdate(
      { uid: driverId },
      {
        'additionalData.currentLat': lat,
        'additionalData.currentLng': lng,
        geohash: hash,
        lastLocationUpdate: new Date(),
      }
    );

    res.json({ success: true });

  } catch (error) {
    console.error('❌ Error updating location:', error);
    res.status(500).json({ error: error.message });
  }
});

app.post('/api/drivers/:driverId/status', requireSelfOrAdmin('driverId'), async (req, res) => {
  try {
    const { driverId } = req.params;
    const { isOnline: rawOnline, lat: rawLat, lng: rawLng } = req.body;
    const isOnline = rawOnline === true || rawOnline === 'true' || rawOnline === 1;
    const lat = Number(rawLat);
    const lng = Number(rawLng);
    const hasCoords = rawLat != null && rawLng != null && Number.isFinite(lat) && Number.isFinite(lng);

    const updateData = { 'additionalData.isOnline': isOnline };

    // Mongo is the source of truth for Smart Match; always written, independent of Redis.
    if (isOnline) {
      updateData['lastLocationUpdate'] = new Date();
    }
    if (isOnline && hasCoords) {
      const hash = geohash.encode(lat, lng, 6);
      updateData['additionalData.currentLat'] = lat;
      updateData['additionalData.currentLng'] = lng;
      updateData['geohash'] = hash;
      
      console.log(`📍 Driver ${driverId} went ONLINE at: ${lat}, ${lng} (geohash: ${hash})`);
    } else if (!isOnline) {
      console.log(`🚫 Driver ${driverId} went OFFLINE`);
    }

    await models.User.findOneAndUpdate(
      { uid: driverId },
      updateData
    );
    
    if (isOnline && redisManager.isConnected) {
      try {
        await redisManager.setDriverOnline(driverId, hasCoords ? { lat, lng } : null);
        if (hasCoords) await redisManager.addDriverLocation(driverId, lat, lng);
      } catch (e) { console.error('Redis status sync failed (non-fatal):', e.message); }
    }

    res.json({ success: true });

  } catch (error) {
    console.error('❌ Error updating status:', error);
    res.status(500).json({ error: error.message });
  }
});

app.post('/api/drivers/:driverId/heartbeat', requireSelfOrAdmin('driverId'), async (req, res) => {
  try {
    const { driverId } = req.params;
    const lat = Number(req.body.lat);
    const lng = Number(req.body.lng);
    const hasCoords = req.body.lat != null && req.body.lng != null && Number.isFinite(lat) && Number.isFinite(lng);

    // Always mark online + fresh timestamp in Mongo (even without coords / with Redis down).
    const update = { 'additionalData.isOnline': true, 'lastLocationUpdate': new Date() };
    if (hasCoords) {
      const hash = geohash.encode(lat, lng, 6);
      update['additionalData.currentLat'] = lat;
      update['additionalData.currentLng'] = lng;
      update['geohash'] = hash;
      console.log(`💓 Heartbeat: ${driverId} at ${lat.toFixed(4)}, ${lng.toFixed(4)} (${hash})`);
    }
    await models.User.findOneAndUpdate({ uid: driverId }, update);

    if (redisManager.isConnected) {
      try {
        await redisManager.setDriverOnline(driverId, hasCoords ? { lat, lng } : null);
        if (hasCoords) await redisManager.addDriverLocation(driverId, lat, lng);
      } catch (e) { console.error('Redis heartbeat sync failed (non-fatal):', e.message); }
    }
    
    res.json({ success: true, timestamp: Date.now() });
    
  } catch (error) {
    console.error('❌ Heartbeat error:', error);
    res.status(500).json({ error: error.message });
  }
});
};
