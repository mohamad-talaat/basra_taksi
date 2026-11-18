'use strict';

const DEFAULT_URGENT_FEE = 2000; // must match the settings schema + app default (urgentModeExtraFee)

const ERRORS = {
  NOT_FOUND: { status: 404, message: 'Trip not found' },
  NOT_PENDING: { status: 400, message: 'لا يمكن تفعيل الاستعجال بعد قبول الرحلة' },
};

const ACTIVE_HEARTBEAT_WINDOW_MS = 3 * 60 * 1000;
const ACTIVE_TRIP_STATUSES = ['accepted', 'driver_arrived', 'in_progress', 'picked_up'];

async function filterEligibleDrivers(models, driverIds) {
  const uniqueIds = [...new Set((driverIds || []).map(String).filter(Boolean))];
  if (uniqueIds.length === 0) return [];

  const freshSince = new Date(Date.now() - ACTIVE_HEARTBEAT_WINDOW_MS);

  const busyDriverIds = await models.Trip.distinct('driverId', {
    driverId: { $in: uniqueIds },
    status: { $in: ACTIVE_TRIP_STATUSES },
  });

  const onlineDrivers = await models.User.find({
    uid: { $in: uniqueIds, $nin: busyDriverIds },
    userType: 'driver',
    isActive: { $ne: false },
    isApproved: true,
    isBanned: { $ne: true },
    isBlocked: { $ne: true },
    isSuspended: { $ne: true },
    'additionalData.isOnline': true,
    'additionalData.isAvailable': { $ne: false },
    lastLocationUpdate: { $gte: freshSince },
  })
    .select('uid')
    .lean();

  return onlineDrivers.map((d) => String(d.uid));
}

/** Minimal public view of the trip — safe to broadcast to every nearby driver. */
function pickRushTrip(trip) {
  return {
    id: String(trip._id),
    status: trip.status,
    isRush: true,
    fare: trip.fare,
    originalFare: trip.originalFare ?? null,
    discountAmount: trip.discountAmount ?? 0,
    rushActivatedAt: trip.rushActivatedAt ?? null,
  };
}

function buildRushPayload(trip) {
  const view = pickRushTrip(trip);
  return {
    tripId: view.id,
    isRush: true,
    newFare: view.fare,
    fare: view.fare,
    originalFare: view.originalFare,
    rushActivatedAt: view.rushActivatedAt,
    trip: view,
  };
}

function urgentFeeFromSettings(settings) {
  const fee = Number(settings?.surcharges?.urgentMode ?? DEFAULT_URGENT_FEE);
  return Number.isFinite(fee) && fee >= 0 ? fee : DEFAULT_URGENT_FEE;
}

async function readUrgentFee(models) {
  return urgentFeeFromSettings(await models.AppSettings.findById('app_pricing').lean());
}

/**
 * Atomic + idempotent: the fee is added exactly once even if the rider taps twice
 * or the request is retried. The fee always comes from server settings, never the client.
 */
async function activateRush(models, tripId) {
  const current = await models.Trip.findOne({ _id: tripId }).select('status isRush originalFare').lean();
  if (!current) return { error: 'NOT_FOUND' };

  const urgentFee = await readUrgentFee(models);
  const inc = { fare: urgentFee };
  if (current.originalFare > 0) inc.originalFare = urgentFee;

  const trip = await models.Trip.findOneAndUpdate(
    { _id: tripId, status: 'pending', isRush: { $ne: true } },
    { $set: { isRush: true, rushActivatedAt: new Date() }, $inc: inc },
    { new: true },
  );
  if (trip) return { trip, activated: true };

  const latest = await models.Trip.findOne({ _id: tripId }).lean();
  if (latest && latest.isRush) return { trip: latest, activated: false };
  return { error: 'NOT_PENDING' };
}

function broadcastRush(trip, payload, eligibleDriverIds) {
  if (!global.io) return;
  eligibleDriverIds.forEach((driverId) => {
    global.io.to(`driver:${driverId}`).emit('trip_rush_updated', payload);
  });
  global.io.to(`user:${trip.riderId}`).emit('trip_rush_updated', payload);
}

/** FCM backup: the socket is not guaranteed to be connected on the driver's device. */
function pushRushToDrivers(notificationService, trip, eligibleDriverIds) {
  if (!notificationService || eligibleDriverIds.length === 0) return;
  eligibleDriverIds.forEach((driverId) => {
    notificationService.sendToUser(
      driverId,
      { title: '⚡ رحلة مستعجلة', body: 'تم رفع الأجرة - الراكب مستعجل' },
      {
        action: 'trip_rush_updated',
        tripId: String(trip._id),
        isRush: 'true',
        newFare: String(trip.fare),
      },
    ).catch((err) => console.error('Rush FCM send error:', err.message));
  });
}

module.exports = function registerRushRoutes(router, { models, G, notificationService }) {
  const handle = (readTripId) => async (req, res) => {
    try {
      const result = await activateRush(models, readTripId(req));
      if (result.error) {
        const { status, message } = ERRORS[result.error];
        return res.status(status).json({ success: false, error: message });
      }

      const { trip, activated } = result;
      const eligibleDriverIds = await filterEligibleDrivers(models, trip.nearbyDriverIds);

      broadcastRush(trip, buildRushPayload(trip), eligibleDriverIds);
      if (activated) pushRushToDrivers(notificationService, trip, eligibleDriverIds);

      return res.json({
        success: true,
        newFare: trip.fare,
        trip: pickRushTrip(trip),
        alreadyActive: !activated,
        message: `Rush active, ${eligibleDriverIds.length} drivers notified`,
      });
    } catch (error) {
      console.error('Activate rush error:', error);
      return res.status(500).json({ success: false, error: 'Operation failed' });
    }
  };

  router.post('/:tripId/apply-rush', G.riderOnly((r) => r.params.tripId), handle((r) => r.params.tripId));
  router.post('/activate-rush', G.riderBody(), handle((r) => r.body.tripId));
};

module.exports.buildRushPayload = buildRushPayload;
module.exports.activateRush = activateRush;
module.exports.urgentFeeFromSettings = urgentFeeFromSettings;