'use strict';
/**
 * lib/retention.js — سياسة الاحتفاظ بالبيانات (3 أشهر افتراضياً).
 *  • retentionCutoff(): تاريخ الحد الأدنى المسموح (الآن − RETENTION_MONTHS شهراً تقويمياً).
 *  • withRetention(filter): يدمج شرط createdAt >= cutoff مع أي فلتر (مع الحفاظ على أي شرط createdAt موجود).
 *  • clampMonths(requested): نافذة الاستعلام المطلوبة من العميل — لا تتجاوز نافذة الاحتفاظ أبداً
 *    (months=0 أو 999 كانت تُرجع "كل الزمن"؛ الآن تُرجع الحد الأقصى فقط).
 */
const DEFAULT_MONTHS = 3;

function retentionMonths() {
  const n = parseInt(process.env.RETENTION_MONTHS, 10);
  return Number.isFinite(n) && n > 0 ? Math.min(n, 12) : DEFAULT_MONTHS;
}

function retentionCutoff(now = new Date(), months = retentionMonths()) {
  const d = new Date(now.getTime());
  d.setMonth(d.getMonth() - months);
  return d;
}

function withRetention(filter = {}, now = new Date()) {
  const cutoff = retentionCutoff(now);
  const existing = filter.createdAt && typeof filter.createdAt === 'object' ? filter.createdAt : null;
  let gte = cutoff;
  if (existing && existing.$gte instanceof Date && existing.$gte > cutoff) gte = existing.$gte;
  return { ...filter, createdAt: { ...(existing || {}), $gte: gte } };
}

function clampMonths(requested) {
  const max = retentionMonths();
  const n = parseInt(requested, 10);
  return !Number.isFinite(n) || n <= 0 || n > max ? max : n;
}

module.exports = { retentionMonths, retentionCutoff, withRetention, clampMonths };
