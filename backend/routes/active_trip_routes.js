// routes/active_trip_routes.js — منقول حرفياً من server.js (الأسطر 348-348) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireSelfOrAdmin, redisManager, models } = ctx;

app.get('/api/trips/active/:riderId', requireSelfOrAdmin('riderId'), async (req, res) => {
  try {
    const { riderId } = req.params;
    
    
    if (redisManager?.isConnected) {
      try {
        const cached = await redisManager.client.get(`active_trip:${riderId}`);
        if (cached) {
          return res.json({ trip: JSON.parse(cached) });
        }
      } catch (e) {
        
      }
    }

    
    const trip = await Promise.race([
      models.Trip.findOne({
        $or: [{ riderId }, { driverId: riderId }],
        status: { $in: ['pending', 'accepted', 'driver_arrived', 'in_progress'] },
      }).sort({ createdAt: -1 }).lean(),
      new Promise((_, reject) => setTimeout(() => reject(new Error('DB timeout')), 5000))
    ]).catch(err => {
      console.error('DB query error:', err.message);
      return null;
    });

    
    if (trip && redisManager?.isConnected) {
      try {
        await redisManager.client.setex(`active_trip:${riderId}`, 30, JSON.stringify(trip));
      } catch (e) {
        
      }
    }

    res.json({ trip: trip || null });
  } catch (error) {
    console.error('❌ Active trip fetch error:', error);
    
    res.json({ trip: null });
  }
});
};
