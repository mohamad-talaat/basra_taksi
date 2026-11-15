'use strict';
/**
 * lib/trip_accept.js — "one active trip per driver" guard shared by every accept path (REST + trip_locking).
 * MongoDB is standalone (no transactions), so the guard is: pre-check → atomic trip claim → post-claim re-check.
 * If two accepts for DIFFERENT trips race, each sees the other on its re-check and releases its own claim:
 * at most one survives (both may fail — the driver simply retries; money/state never doubles).
 *
 * Rollback: DRIVER_BUSY_GUARD=0 disables the guard. DRIVER_BUSY_MAX_AGE_H (default 6): an "active" trip
 * accepted longer ago than this is treated as abandoned and never blocks the driver.
 */

const BUSY_STATUSES = ['accepted', 'driver_arrived', 'in_progress', 'inProgress'];

const guardEnabled = () => process.env.DRIVER_BUSY_GUARD !== '0';
const maxAgeMs = () => {
  const h = Number(process.env.DRIVER_BUSY_MAX_AGE_H);
  return (Number.isFinite(h) && h > 0 ? h : 6) * 3600 * 1000;
};

/** The driver's other live trip (lean doc) or null. */
async function findOtherActiveTrip(Trip, driverId, exceptTripId) {
  if (!guardEnabled() || !driverId) return null;
  return Trip.findOne({
    driverId,
    _id: { $ne: exceptTripId },
    status: { $in: BUSY_STATUSES },
    acceptedAt: { $gte: new Date(Date.now() - maxAgeMs()) },
  }).select('_id status acceptedAt').lean();
}

/** Puts a just-claimed trip back to pending (only if it is still our untouched claim). */
async function releaseClaim(Trip, claimed) {
  await Trip.updateOne(
    { _id: claimed._id, driverId: claimed.driverId, status: 'accepted', acceptedAt: claimed.acceptedAt },
    {
      $set: { status: 'pending' },
      $unset: {
        driverId: 1, driverName: 1, driverPhone: 1, driverEmail: 1, driverPhoto: 1,
        driverVehicleNumber: 1, driverVehicleType: 1, lockToken: 1,
        acceptedAt: 1, acceptedAtMillis: 1, acceptedAtMicros: 1,
      },
    }
  );
}

/** After a successful claim: true = keep it; false = the driver turned out busy and the claim was released. */
async function keepClaimOrRelease(Trip, claimed) {
  const other = await findOtherActiveTrip(Trip, claimed.driverId, claimed._id);
  if (!other) return true;
  await releaseClaim(Trip, claimed);
  return false;
}

module.exports = { BUSY_STATUSES, findOtherActiveTrip, keepClaimOrRelease };
