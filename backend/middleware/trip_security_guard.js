'use strict';
/**
 * middleware/trip_security_guard.js — حماية مسارات الرحلات من BOLA / IDOR / Mass-Assignment
 *
 *  • party / rider / driver  : يتحقق أن صاحب التوكن هو راكب الرحلة أو سائقها الفعلي (أو أدمن)
 *  • statusGuard             : مَن يحق له تغيير الحالة (السائق فقط: وصل/بدأ/اكتملت — الراكب: إلغاء)
 *  • patchSanitizer          : يحذف الحقول المالية/الحساسة من body قبل تعديل الرحلة
 *  • createSanitizer         : يربط riderId بالتوكن ويحذف حقول الدفع/السائق من إنشاء الرحلة
 *  • acceptGuard             : driverId = صاحب التوكن + السائق غير محظور/غير موقوف
 *  • paymentGuard            : الدفع من سائق الرحلة فقط + قيمة receivedAmount منطقية
 * يعمل وفق AUTH_MODE: monitor يسجّل فقط (لا يكسر التطبيقات القديمة) ، enforce يحظر.
 */
const { requireTripRole, requireActiveUser, bindBodyIdentity, violation, authMode } = require('./auth_middleware');
const { sanitizeTripWrite } = require('./field_guards');

const fromParam = (name) => (req) => req.params[name];
const fromBody = (name = 'tripId') => (req) => req.body && req.body[name];

const DRIVER_ONLY_STATUS = new Set(['driver_arrived', 'in_progress', 'completed']);
const KNOWN_STATUS = /^[a-z_]{3,30}$/;

/** تغيير الحالة: مراحل الرحلة للسائق فقط */
function statusGuard(req, res, next) {
  const status = req.body && req.body.status;
  if (status === undefined) return next();
  if (typeof status !== 'string' || !KNOWN_STATUS.test(status)) {
    return res.status(400).json({ error: 'Invalid status' });
  }
  if (req.admin || req.adminCompat || !req.user || !req.tripAccess) return next();
  if (DRIVER_ONLY_STATUS.has(status) && req.tripAccess.driverId !== req.user.uid) {
    return violation(req, res, next, `status=${status} set by non-driver uid=${req.user.uid}`);
  }
  return next();
}

/** PATCH /trips/:id — لا تعديل للحقول المالية من العميل */
function patchSanitizer(req, res, next) {
  if (req.admin || req.adminCompat) return next();
  const { clean, stripped } = sanitizeTripWrite(req.body || {});
  if (stripped.length) console.warn(`[TRIP-PATCH] stripped [${stripped}] trip=${req.params.id} ip=${req.ip}`);
  req.body = clean;
  return next();
}

const CREATE_STRIP = ['paymentStatus', 'paymentDetails', 'driverGets', 'receivedAmount', 'driverId', 'driverName',
  'driverPhone', 'acceptedAt', 'lockToken', 'isDeleted', 'deletedAt', 'deletedBy', 'deleteReason',
  'completedAt', 'startedAt', 'arrivedAt', 'cancelledAt'];

/** POST /trips — إنشاء رحلة */
function createSanitizer(req, res, next) {
  if (req.admin || req.adminCompat) return next();
  const stripped = CREATE_STRIP.filter((k) => req.body && req.body[k] !== undefined);
  stripped.forEach((k) => delete req.body[k]);
  if (stripped.length) console.warn(`[TRIP-CREATE] stripped [${stripped}] ip=${req.ip}`);
  return next();
}

/** قبول الرحلة: driverId يُربط بصاحب التوكن */
const acceptGuard = [bindBodyIdentity('driverId'), requireActiveUser];

/** الدفع: سائق الرحلة فقط + قيمة المبلغ المستلم منطقية */
function paymentAmountGuard(req, res, next) {
  const raw = req.body && req.body.receivedAmount;
  if (raw === undefined || raw === null) return next();
  const r = Number(raw);
  if (!Number.isFinite(r) || r < 0 || r > 10000000) {
    return res.status(400).json({ success: false, error: 'receivedAmount غير صالح' });
  }
  return next();
}
const MAX_CHANGE_IQD = () => Number(process.env.MAX_CHANGE_IQD) || 250000;

const tripGuard = {
  party: (p = 'id') => requireTripRole(['rider', 'driver'], fromParam(p)),
  partyOrNearby: (p = 'id') => requireTripRole(['rider', 'driver', 'nearby'], fromParam(p)),
  riderOnly: (src) => requireTripRole(['rider'], src),
  driverOnly: (src) => requireTripRole(['driver'], src),
  riderBody: () => requireTripRole(['rider'], fromBody('tripId')),
  driverBody: () => requireTripRole(['driver'], fromBody('tripId')),
  statusGuard, patchSanitizer, createSanitizer, acceptGuard, paymentAmountGuard, MAX_CHANGE_IQD,
  authMode,
};

module.exports = tripGuard;
