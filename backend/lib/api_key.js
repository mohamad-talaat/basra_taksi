'use strict';
/**
 * api_key.js — مقارنة x-api-key (معرّف التطبيق، وليس عامل مصادقة؛ الحماية الحقيقية = JWT).
 *
 * تدوير المفتاح بدون قطع العملاء القدامى:
 *   API_SECRET          = المفتاح الحالي (الجديد بعد التدوير)
 *   API_SECRET_PREVIOUS = مفتاح/مفاتيح قديمة مقبولة مؤقتاً (مفصولة بفواصل)
 * الخطوات: (1) ضع الجديد في API_SECRET والقديم في API_SECRET_PREVIOUS ثم أعد التشغيل
 * (2) انشر نسخة الموبايل بالمفتاح الجديد وارفع الإصدار الإلزامي (isUpdateMandatory) (3) احذف API_SECRET_PREVIOUS.
 * Rollback = إعادة القيم السابقة في .env. لا تُطبع قيم المفاتيح في أي لوج.
 */
const crypto = require('crypto');

const clean = (v) => String(v || '').trim();
const digest = (s) => crypto.createHash('sha256').update(String(s)).digest();

function acceptedKeys() {
  const keys = [clean(process.env.API_SECRET)];
  for (const k of clean(process.env.API_SECRET_PREVIOUS).split(',')) {
    const v = k.trim();
    if (v) keys.push(v);
  }
  return keys.filter(Boolean);
}

/** مقارنة زمنية ثابتة؛ تمر على كل المفاتيح المقبولة بلا خروج مبكر. */
function apiKeyMatches(received) {
  const r = clean(received);
  if (!r) return false;
  const rd = digest(r);
  let ok = false;
  for (const k of acceptedKeys()) {
    if (crypto.timingSafeEqual(rd, digest(k))) ok = true;
  }
  return ok;
}

if (process.env.NODE_ENV !== 'test') {
  const previous = acceptedKeys().length - (clean(process.env.API_SECRET) ? 1 : 0);
  console.log(`[API-KEY] primary=${clean(process.env.API_SECRET) ? 'set' : 'MISSING'} previous=${previous}`);
}

module.exports = { apiKeyMatches };
