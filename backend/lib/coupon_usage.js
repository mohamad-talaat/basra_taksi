'use strict';
/**
 * lib/coupon_usage.js — استهلاك الكوبون مرة واحدة لكل رحلة.
 *
 * مساران قد يستهلكان نفس الكوبون لنفس الرحلة:
 *   1) POST /api/discount-codes/apply  → usage بـ _id = dcu_<codeId>_<userId>_<slot> + currentUses+1
 *   2) processTripPayment / payment_sweeper → usage بـ _id = dcu_pay_<tripId> + currentUses+1
 * أي usage مسجّل لنفس (رحلة + كود + راكب) يعني أن الاستهلاك تم ⇒ المسار الثاني لا يزيد العداد مرة أخرى.
 */
async function couponConsumedForTrip(DiscountCodeUsage, { tripId, riderId, codeId }) {
  if (!DiscountCodeUsage || !tripId || !codeId || !riderId) return false;
  const hit = await DiscountCodeUsage
    .findOne({ tripId: String(tripId), codeId: String(codeId), userId: String(riderId) })
    .select('_id')
    .lean();
  return !!hit;
}

module.exports = { couponConsumedForTrip };
