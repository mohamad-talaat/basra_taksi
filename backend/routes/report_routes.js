// routes/report_routes.js — منقول حرفياً من server.js (الأسطر 1581-1665) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, limiters, requireUser, bindBodyIdentity, models, requireAdmin } = ctx;

// NEW (2026-09-30): trip reports - rider / driver / admin
app.post('/api/reports', limiters.financial, requireUser, bindBodyIdentity('userId'), async (req, res) => {
  try {
    const { tripId, tripCode, userId, userType, reportText, category } = req.body || {};
    const text = typeof reportText === 'string' ? reportText.trim() : '';
    if (!tripId || !userId || !text) {
      return res.status(400).json({ success: false, error: 'tripId, userId, reportText required' });
    }
    const report = await models.Report.create({
      tripId: String(tripId),
      tripCode: tripCode ? String(tripCode) : undefined,
      userId: String(userId),
      userType: ['rider', 'driver', 'admin'].includes(userType) ? userType : 'rider',
      reportText: text.slice(0, 1000),
      category: category ? String(category).slice(0, 60) : undefined,
    });
    if (global.io) global.io.to('admins').emit('trip_report', { id: report._id, tripId: report.tripId, userType: report.userType });
    res.json({ success: true, id: report._id });
  } catch (error) {
    console.error('reports POST error:', error.message);
    res.status(500).json({ success: false, error: error.message });
  }
});

// Enriched list for the dashboard: report + trip + rider + driver + reporter, in one call
app.get('/api/reports', requireAdmin, async (req, res) => {
  try {
    const filter = {};
    if (req.query.tripId) filter.tripId = String(req.query.tripId);
    if (req.query.status) filter.status = String(req.query.status);
    if (req.query.userType) filter.userType = String(req.query.userType);
    const reports = await models.Report.find(filter).sort({ createdAt: -1 }).limit(300).lean();

    const tripKeys = [...new Set(reports.map((r) => r.tripCode || r.tripId).filter(Boolean))];
    const trips = await models.Trip.find({ tripCode: { $in: tripKeys } }).lean();
    const tripMap = Object.fromEntries(trips.map((t) => [t.tripCode, t]));

    const uids = new Set();
    reports.forEach((r) => uids.add(r.userId));
    trips.forEach((t) => { if (t.riderId) uids.add(t.riderId); if (t.driverId) uids.add(t.driverId); });
    const users = await models.User.find({ uid: { $in: [...uids].filter(Boolean) } })
      .select('uid name phone phoneNumber email userType profileImage carModel carPlate carColor averageRating totalTrips')
      .lean();
    const userMap = Object.fromEntries(users.map((u) => [u.uid, u]));
    const person = (uid, fallbackName, fallbackPhone) => {
      const u = userMap[uid] || {};
      return {
        uid: uid || null,
        name: u.name || fallbackName || null,
        phone: u.phone || u.phoneNumber || fallbackPhone || null,
        email: u.email || null,
        photo: u.profileImage || null,
        car: [u.carModel, u.carColor, u.carPlate].filter(Boolean).join(' - ') || null,
        rating: u.averageRating ?? null,
        totalTrips: u.totalTrips ?? null,
      };
    };

    const out = reports.map((r) => {
      const t = tripMap[r.tripCode || r.tripId] || null;
      return {
        ...r,
        reporter: person(r.userId),
        trip: t && {
          tripCode: t.tripCode,
          status: t.status,
          fare: t.fare,
          distance: t.distance,
          paymentMethod: t.paymentMethod || null,
          createdAt: t.createdAt || null,
          pickupAddress: t.pickupLocation?.address || null,
          destinationAddress: t.destinationLocation?.address || null,
          cancellationReason: t.cancellationReason || null,
        },
        rider: t ? person(t.riderId, t.riderName, t.riderPhone) : null,
        driver: t ? person(t.driverId, t.driverName, t.driverPhone) : null,
      };
    });
    res.json({ success: true, reports: out });
  } catch (error) {
    console.error('reports GET error:', error.message);
    res.status(500).json({ success: false, error: error.message });
  }
});

app.patch('/api/reports/:id', requireAdmin, async (req, res) => {
  try {
    const set = {};
    if (['open', 'reviewed', 'closed'].includes(req.body?.status)) set.status = req.body.status;
    if (typeof req.body?.adminNote === 'string') set.adminNote = req.body.adminNote.slice(0, 1000);
    const doc = await models.Report.findByIdAndUpdate(req.params.id, { $set: set }, { new: true }).lean();
    if (!doc) return res.status(404).json({ success: false, error: 'Report not found' });
    res.json({ success: true, report: doc });
  } catch (error) {
    res.status(500).json({ success: false, error: error.message });
  }
});
};
