// routes/user_status_stats_routes.js — منقول حرفياً من server.js (الأسطر 1679-1729) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireSelfOrAdmin, models, requireAdmin } = ctx;

app.get('/api/users/:uid/status', requireSelfOrAdmin('uid'), async (req, res) => {
  try {
    const { uid } = req.params;
    
    const user = await models.User.findOne({ uid }).lean();
    
    if (!user) {
      return res.status(404).json({ success: false, message: 'User not found' });
    }

    
    let isBanned = false;
    let bannedUntil = null;
    let banReason = null;

    if (user.bannedUntil && new Date(user.bannedUntil) > new Date()) {
      isBanned = true;
      bannedUntil = user.bannedUntil;
      banReason = user.banReason || 'إلغاءات متكررة';
    } else if (user.bannedUntil) {
      
      await models.User.updateOne(
        { uid },
        { $unset: { bannedUntil: "", banReason: "" } }
      );
    }

    
    const status = {
      userId: uid,
      isBanned,
      bannedUntil,
      banReason,
      isSuspended: user.isSuspended === true,
      suspensionReason: user.suspensionReason,
      isApproved: user.isApproved === true,
      isEditing: user.isEditing === true,
      isBlocked: user.isBlocked === true,
      balance: parseFloat(user.balance || 0),
      hasDebtLimit: parseFloat(user.balance || 0) < -14700,
    };

    res.json({ success: true, status });
  } catch (error) {
    console.error('❌ Error fetching account status:', error);
    res.status(500).json({ success: false, error: error.message });
  }
});


app.get('/api/stats/daily', requireAdmin, async (req, res) => {
  try {
    const { date } = req.query;
    const startDate = date ? new Date(date) : new Date();
    startDate.setHours(0, 0, 0, 0);
    const endDate = new Date(startDate);
    endDate.setDate(endDate.getDate() + 1);
    
    const stats = await models.Trip.aggregate([
      { $match: { createdAt: { $gte: startDate, $lt: endDate } } },
      { $group: { 
        _id: '$status', 
        count: { $sum: 1 }, 
        totalFare: { $sum: '$fare' } 
      }}
    ]);
    
    res.json({ success: true, stats, date: startDate });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});
};
