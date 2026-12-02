'use strict';
// Iraq (Asia/Baghdad) is a fixed UTC+3 zone (no DST): day/week/month boundaries are computed on that offset.
const BAGHDAD_OFFSET_MS = 3 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

/** UTC instant of 00:00 Baghdad time of the day that contains `now`. */
function startOfBaghdadDay(now = new Date()) {
  const local = now.getTime() + BAGHDAD_OFFSET_MS;
  return new Date(local - (((local % DAY_MS) + DAY_MS) % DAY_MS) - BAGHDAD_OFFSET_MS);
}

/** Start of the Baghdad day `daysBack` days before today. */
function startOfBaghdadDaysAgo(daysBack, now = new Date()) {
  return new Date(startOfBaghdadDay(now).getTime() - daysBack * DAY_MS);
}

/** UTC instant of 00:00 Baghdad time on the 1st of the current Baghdad month. */
function startOfBaghdadMonth(now = new Date()) {
  const local = new Date(now.getTime() + BAGHDAD_OFFSET_MS);
  return new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), 1) - BAGHDAD_OFFSET_MS);
}

/** `YYYY-MM-DD` of the Baghdad calendar day that contains `date`. */
function baghdadDateKey(date) {
  return new Date(date.getTime() + BAGHDAD_OFFSET_MS).toISOString().slice(0, 10);
}

/** What the driver actually earned from one completed trip: original fare minus commission. */
function tripEarning(trip) {
  const d = trip.paymentDetails || {};
  const original = Number(d.trueOriginalFare) || Number(trip.originalFare) || Number(trip.fare) || 0;
  if (d.commissionAmount !== undefined && d.commissionAmount !== null) {
    return Math.max(0, Math.round(original - (Number(d.commissionAmount) || 0)));
  }
  return Math.max(0, Math.round(Number(trip.driverGets) || 0));
}

/** Commission charged on a trip, or null when it was not recorded (legacy trips). */
function tripCommission(trip) {
  const c = trip.paymentDetails && trip.paymentDetails.commissionAmount;
  return c === undefined || c === null ? null : Math.round(Number(c) || 0);
}

module.exports = { startOfBaghdadDay, startOfBaghdadDaysAgo, startOfBaghdadMonth, baghdadDateKey, tripEarning, tripCommission };