// routes/admin_action_routes.js — منقول حرفياً من server.js (الأسطر 1753-1803) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireAdmin, stampAdmin, AdvancedFeatures, requireUser, models } = ctx;

app.post('/api/admin/ban', requireAdmin, stampAdmin, async (req, res) => {
  try {
    const { userId, reason, bannedBy, duration } = req.body;
    const result = await AdvancedFeatures.banUser(userId, reason, bannedBy, duration);
    res.json(result);
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

app.post('/api/admin/unban', requireAdmin, stampAdmin, async (req, res) => {
  try {
    const { userId, unbannedBy } = req.body;
    const result = await AdvancedFeatures.unbanUser(userId, unbannedBy);
    res.json(result);
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

app.post('/api/admin/suspend', requireAdmin, stampAdmin, async (req, res) => {
  try {
    const { userId, reason, suspendedBy, days = 7 } = req.body;
    const result = await AdvancedFeatures.suspendUser(userId, reason, suspendedBy, days);
    res.json(result);
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});


app.get('/api/fraud/:userId', requireAdmin, async (req, res) => {
  try {
    const analysis = await AdvancedFeatures.detectFraud(req.params.userId);
    res.json(analysis);
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});


app.post('/api/pricing/calculate', requireUser, async (req, res) => {
  try {
    const pricing = await AdvancedFeatures.calculateDynamicPrice(req.body);
    res.json(pricing);
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

app.get('/api/admin/earnings', requireAdmin, async (req, res) => {
  try {
    const { startDate, endDate } = req.query;
    const query = {};
    if (startDate && endDate) {
      query.createdAt = { 
        $gte: new Date(startDate), 
        $lte: new Date(endDate) 
      };
    }
    const earnings = await models.AdminEarning.find(query)
      .sort({ createdAt: -1 })
      .lean();
    const total = earnings.reduce((sum, e) => sum + e.amount, 0);
    res.json({ success: true, earnings, total });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});
};
