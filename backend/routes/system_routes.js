// routes/system_routes.js — منقول حرفياً من server.js (الأسطر 1949-2002) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, mongoose, redisManager, requireAdmin, models, activeTrips,
    connectedClients, limiters, notificationService } = ctx;

app.get('/health', async (req, res) => {
  res.json({
    status: 'ok',
    timestamp: new Date(),
    uptime: process.uptime(),
    mongodb: mongoose.connection.readyState === 1 ? 'connected' : 'disconnected',
    redis: redisManager.isConnected ? 'connected' : 'disconnected'
  });
});

app.get('/stats', requireAdmin, async (req, res) => {
  try {
    const [totalTrips, totalUsers, todayTrips] = await Promise.all([
      models.Trip.countDocuments(),
      models.User.countDocuments(),
      models.Trip.countDocuments({
        createdAt: { $gte: new Date().setHours(0, 0, 0, 0) }
      })
    ]);
    
    res.json({
      activeTrips: activeTrips.size,
      connectedClients: connectedClients.size,
      totalTrips,
      totalUsers,
      todayTrips,
      uptime: process.uptime(),
      memoryUsage: process.memoryUsage()
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});


app.post('/api/send-notification', requireAdmin, limiters.broadcast, async (req, res) => {
  try {
    const { userId, title, body, data } = req.body;
    
    if (!userId || !title || !body) {
      return res.status(400).json({ error: 'Missing required fields' });
    }
    
    await notificationService.initialize();
    const result = await notificationService.sendToUser(userId, { title, body }, data || {});
    
    res.json(result);
  } catch (error) {
    console.error('Notification error:', error);
    res.status(500).json({ error: error.message });
  }
});

app.post('/api/notify-trip-request', requireAdmin, limiters.broadcast, async (req, res) => {
  try {
    const { driverId, tripData } = req.body;
    
    if (!driverId || !tripData) {
      return res.status(400).json({ error: 'Missing required fields' });
    }
    
    await notificationService.initialize();
    const result = await notificationService.notifyNewTripRequest(driverId, tripData);
    
    res.json(result);
  } catch (error) {
    console.error('Trip notification error:', error);
    res.status(500).json({ error: error.message });
  }
});
};
