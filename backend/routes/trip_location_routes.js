// routes/trip_location_routes.js — منقول حرفياً من server.js (الأسطر 981-981) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireTripRole, redisManager, models, io } = ctx;

app.post('/api/trips/:tripId/location', requireTripRole(['driver'], (r) => r.params.tripId), async (req, res) => {
  try {
    const { tripId } = req.params;
    const { driverId, lat, lng } = req.body;

    
    if (redisManager.isConnected && redisManager.client && typeof redisManager.client.setex === 'function') {
      const locationData = { lat, lng, timestamp: Date.now() };
      await redisManager.client.setex(
        `trip_location:${tripId}`,
        60,
        JSON.stringify(locationData)
      );
    }

    
    models.Trip.findOneAndUpdate(
      { $or: [{ _id: tripId }, { tripCode: tripId }] },
      {
        'driverLocation.lat': lat,
        'driverLocation.lng': lng,
        lastLocationUpdate: new Date(),
      }
    ).exec().catch(err => console.error('⚠️ DB location update failed:', err));

    
    io.to(tripId).emit('location_changed', { lat, lng, timestamp: Date.now() });

    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});
};
