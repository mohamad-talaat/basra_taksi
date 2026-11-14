// routes/driver_pending_routes.js — منقول حرفياً من server.js (الأسطر 1062-1062) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireSelfOrAdmin, models } = ctx;

app.get('/api/drivers/:driverId/pending-requests', requireSelfOrAdmin('driverId'), async (req, res) => {
  try {
    const { driverId } = req.params;

    
    const driver = await models.User.findOne({ uid: driverId })
      .select('isBanned isSuspended isBlocked isApproved isActive bannedUntil balance')
      .lean();

    if (!driver) return res.json({ success: true, requests: [] });

    const now = new Date();
    const isTempBanned = driver.bannedUntil && new Date(driver.bannedUntil) > now;

    
    let debtLimitOk = true;
    try {
      const settings = await models.AppSettings.findOne({ _id: 'app_pricing' }).lean();
      const limit = settings?.driver?.debtLimitIqD ?? 50000;
      debtLimitOk = (driver.balance ?? 0) >= -limit;
    } catch (_) {}

    if (
      driver.isBanned ||
      driver.isSuspended ||
      driver.isBlocked ||
      driver.isApproved === false ||
      driver.isActive === false ||
      isTempBanned ||
      !debtLimitOk
    ) {
      console.log(`🚫 [PENDING] Driver ${driverId} blocked from requests (banned/suspended/debt)`);
      return res.json({ success: true, requests: [] });
    }

    const trips = await models.Trip.find({
      status: 'pending',
      nearbyDriverIds: driverId,
    })
    .sort({ createdAt: -1 })
    .limit(10)
    .lean();

    const requests = trips.map(trip => ({
      tripId: trip._id.toString(),
      _id: trip._id.toString(),
      id: trip._id.toString(),
      riderId: trip.riderId,
      riderName: trip.riderName || '',
      riderPhone: trip.riderPhone || '',
      pickupLocation: trip.pickupLocation,
      pickupLat: trip.pickupLocation?.lat || 0,
      pickupLng: trip.pickupLocation?.lng || 0,
      pickupAddress: trip.pickupLocation?.address || '',
      destinationLocation: trip.destinationLocation,
      destinationLat: trip.destinationLocation?.lat || 0,
      destinationLng: trip.destinationLocation?.lng || 0,
      destinationAddress: trip.destinationLocation?.address || '',
      additionalStops: trip.additionalStops || [],
      fare: trip.fare || 0,
      distance: trip.distance || 0,
      estimatedDuration: trip.estimatedDuration || 0,
      riderType: trip.riderType || 'regularTaxi',
      tripType: trip.tripType || 'taxi',
      isPlusTrip: trip.isPlusTrip || false,
      isRoundTrip: trip.isRoundTrip || false,
      isRush: trip.isRush || false,
      waitingTime: trip.waitingTime || 0,
      paymentMethod: trip.paymentMethod || 'cash',
      notes: trip.notes || '',
      status: trip.status,
      createdAt: trip.createdAt?.toISOString(),
    }));

    res.json({ success: true, requests });
  } catch (error) {
    console.error('❌ Pending requests error:', error);
    res.status(500).json({ error: error.message });
  }
});
};
