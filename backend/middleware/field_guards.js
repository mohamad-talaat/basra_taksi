'use strict';
/**
 * field_guards.js — منع Mass-Assignment (رفع صلاحيات / تعديل أموال عبر body)
 * كل دالة تُرجع { clean, stripped } ويُسجَّل ما حُذف لأغراض المراقبة.
 */

/** حقول لا يملك العميل (راكب/سائق) حق كتابتها على حسابه — الأدمن فقط */
const USER_PRIVILEGED = new Set([
  'isApproved', 'isBanned', 'isBlocked', 'isSuspended',
  'banReason', 'bannedBy', 'bannedAt', 'bannedUntil', 'banExpiresAt',
  'suspendReason', 'suspendedBy', 'suspendedAt', 'suspendExpiresAt', 'suspensionReason',
  'isCommissionExempt', 'commissionExemptUntil',
  'stickerStatus', 'stickerApprovedAt', 'stickerApprovedBy', 'stickerRejectionReason',
  'approvedAt', 'approvedBy', 'rejectionReason',
  'role', 'permissions', 'password', 'token',
  'isDeleted', 'deletedAt', 'deletedBy', 'deleteReason',
  'driverStats', 'riderStats',
  'paidTrips', // payment idempotency markers (lib/payment_ledger.js) - server only
  '_id', 'uid', 'createdAt', 'updatedAt',
]);

/** يمنع تغيير الرصيد من العميل بالكامل عند block ، ويمنع الرفع فقط عند decrease_only (الإنقاص/السحب مسموح)، ويدقّقه عند audit */
const balanceMode = () => (process.env.CLIENT_BALANCE_WRITES || 'audit').toLowerCase(); // allow | audit | decrease_only | block

function sanitizeUserWrite(body, { isAdmin = false, isCreate = false, existingBalance } = {}) {
  if (isAdmin) return { clean: { ...body }, stripped: [] };
  const clean = {};
  const stripped = [];
  for (const [k, v] of Object.entries(body || {})) {
    if (k.startsWith('$')) { stripped.push(k); continue; }
    // إعادة الحساب لـ "قيد المراجعة" اتجاه آمن (false) فنسمح به؛ التفعيل true للأدمن فقط
    if (k === 'isApproved' && v === false) { clean[k] = v; continue; }
    if (USER_PRIVILEGED.has(k)) {
      // عند إنشاء الحساب: نسمح بـ isApproved:false فقط (قيمة آمنة) ولا نحتاجها فنحذفها
      stripped.push(k);
      continue;
    }
    if (k === 'userType' && !['rider', 'driver'].includes(v)) { stripped.push(k); continue; }
    if (k === 'balance') {
      if (isCreate) { stripped.push(k); continue; }       // حساب جديد يبدأ بـ 0 دائماً
      if (balanceMode() === 'block') { stripped.push(k); continue; }
      // decrease_only: رفع الرصيد (أو قيمة غير رقمية) من العميل مرفوض؛ الرفع يكون من السيرفر/الأدمن فقط
      if (balanceMode() === 'decrease_only') {
        const nv = Number(v);
        if (!Number.isFinite(nv) || nv > (Number(existingBalance) || 0)) { stripped.push(k); continue; }
      }
    }
    clean[k] = v;
  }
  return { clean, stripped };
}

/** حقول مالية/منطقية لا يُسمح للعميل بتعديلها مباشرة على الرحلة (لها مساراتها الخاصة) */
const TRIP_PROTECTED = new Set([
  '_id', 'tripCode', 'riderId',
  'fare', 'originalFare', 'newFare', 'oldFare',
  'discountAmount', 'discountCode', 'discountCodeId', 'promoCode',
  'paymentStatus', 'paymentDetails', 'driverGets', 'receivedAmount',
  // payment plan/lock: written by processTripPayment only; method: fixed at creation; route-change + rush state:
  // dedicated endpoints (/update-destination, /driver-approve-changes, /apply-rush)
  'paymentPlan', 'paymentState', 'paymentLock', 'paymentLockAt', 'paymentMethod',
  'pendingChanges', 'pendingDestinationChange', 'waitingTimeEdited', 'shareToken', 'isRush', 'rushActivatedAt',
  'lockToken', 'isDeleted', 'deletedAt', 'deletedBy', 'deleteReason',
  'createdAt',
]);

function sanitizeTripWrite(body, { isAdmin = false } = {}) {
  if (isAdmin) return { clean: { ...body }, stripped: [] };
  const clean = {};
  const stripped = [];
  for (const [k, v] of Object.entries(body || {})) {
    if (k.startsWith('$') || TRIP_PROTECTED.has(k)) { stripped.push(k); continue; }
    clean[k] = v;
  }
  return { clean, stripped };
}

/** سجل تدقيق لأي تغيير رصيد قادم من العميل */
async function auditClientBalanceWrite(models, { uid, actor, oldBalance, newBalance, route }) {
  try {
    if (oldBalance === newBalance) return;
    await models.AdminAction.create({
      _id: `bal_${Date.now()}_${Math.random().toString(36).slice(2, 8)}`,
      adminId: `client:${actor || 'legacy'}`,
      type: 'client_balance_write',
      Id: uid,
      newState: { old: oldBalance, new: newBalance, delta: Number(newBalance) - Number(oldBalance), route },
      timestamp: new Date(),
    });
  } catch (e) {
    console.warn('[balance-audit] failed:', e.message);
  }
}

module.exports = { sanitizeUserWrite, sanitizeTripWrite, auditClientBalanceWrite, balanceMode, USER_PRIVILEGED, TRIP_PROTECTED };
