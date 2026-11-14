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
    const { isOnline, lat, lng } = req.body;

    
    const updateData = { 'additionalData.isOnline': isOnline };
    
    
    if (isOnline && lat && lng) {
      const hash = geohash.encode(lat, lng, 6);
      updateData['additionalData.currentLat'] = lat;
      updateData['additionalData.currentLng'] = lng;
      updateData['geohash'] = hash;
      updateData['lastLocationUpdate'] = new Date();
      
      console.log(`📍 Driver ${driverId} went ONLINE at: ${lat}, ${lng} (geohash: ${hash})`);
    } else if (!isOnline) {
      console.log(`🚫 Driver ${driverId} went OFFLINE`);
    }

    await models.User.findOneAndUpdate(
      { uid: driverId },
      updateData
    );
    
    if (isOnline && redisManager.isConnected) {
      await redisManager.setDriverOnline(driverId, { lat, lng });
      if (lat && lng) {
        await redisManager.addDriverLocation(driverId, lat, lng);
      }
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
    const { lat, lng } = req.body;
    
    
    if (lat && lng) {
      const hash = geohash.encode(lat, lng, 6);
      
      await models.User.findOneAndUpdate(
        { uid: driverId },
        {
          'additionalData.currentLat': lat,
          'additionalData.currentLng': lng,
          'additionalData.isOnline': true,
          'geohash': hash,
          'lastLocationUpdate': new Date(),
        }
      );
      
      console.log(`💓 Heartbeat: ${driverId} at ${lat.toFixed(4)}, ${lng.toFixed(4)} (${hash})`);
    }
    
    
    if (redisManager.isConnected) {
      await redisManager.setDriverOnline(driverId, { lat, lng });
      if (lat && lng) {
        await redisManager.addDriverLocation(driverId, lat, lng);
      }
    }
    
    res.json({ success: true, timestamp: Date.now() });
    
  } catch (error) {
    console.error('❌ Heartbeat error:', error);
    res.status(500).json({ error: error.message });
  }
});
};
