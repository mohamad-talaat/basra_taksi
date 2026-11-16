'use strict';
/**
 * lib/app_pricing.js — 1.12: إنشاء/تحديث مستند التسعير `app_pricing` (و app_settings عموماً) بدون E11000.
 *
 * مصدرا الخطأ المتكرر في pm2 logs:
 *  (أ) سباق الإنشاء: `findById` ثم `create/save` (GET /api/settings من التطبيق + الداشبورد معاً) ⇒ الثاني يرمي E11000.
 *  (ب) الأخطر والمتكرر دائماً: AppSettingsSchema فيه `_id: {default:'app_pricing'}` ⇒ أي upsert بمفتاح غير `_id`
 *      (`{id: key}` في collections، `$or` في rider_types) مع `setDefaultsOnInsert:true` يحقن `_id:'app_pricing'` في المستند
 *      الجديد ⇒ E11000 عند كل حفظ لإعداد جديد (rider_types، إعدادات الخريطة…) لأن المستند لا يُنشأ أبداً.
 *      الحل: `$setOnInsert:{_id:key}` صريح (مايجي default) + مطابقة `_id` أو `id`.
 * لا تغيير في شكل أي response: `toLegacyFormat()` كما هي.
 */
const PRICING_ID = 'app_pricing';

const isDupKey = (e) => !!e && (e.code === 11000 || e.code === 11001);

/** ينفّذ fn؛ لو E11000 (سباق upsert) يعيد المحاولة مرة واحدة (المستند صار موجوداً فالمحاولة الثانية تحدّثه). */
async function retryOnDupKey(fn) {
  try {
    return await fn();
  } catch (e) {
    if (!isDupKey(e)) throw e;
    return fn();
  }
}

/**
 * يرجّع مستند التسعير (Mongoose document له toLegacyFormat) وينشئه بالـ defaults لو غير موجود — ذرياً.
 * seed (اختياري): قيم ابتدائية تُكتب فقط عند الإنشاء (استعادة من Firebase)؛ لا تلمس مستنداً موجوداً.
 */
async function getOrCreatePricing(AppSettings, { seed } = {}) {
  const existing = await AppSettings.findById(PRICING_ID);
  if (existing) return existing;
  const create = () => AppSettings.findOneAndUpdate(
    { _id: PRICING_ID },
    { $setOnInsert: seed ? { ...seed } : {} },
    { upsert: true, new: true, setDefaultsOnInsert: true }
  );
  try {
    return await create();
  } catch (e) {
    if (!isDupKey(e)) throw e;
    const again = await AppSettings.findById(PRICING_ID); // المنافس سبقنا: اقرأ مستنده
    if (again) return again;
    throw e;
  }
}

/** تحديث/إنشاء مستند التسعير بـ $set (نفس سلوك PUT القديم) مع تحمّل سباق الإنشاء. */
function upsertPricing(AppSettings, setData) {
  return retryOnDupKey(() => AppSettings.findOneAndUpdate(
    { _id: PRICING_ID },
    { $set: setData },
    { new: true, upsert: true }
  ));
}

/**
 * upsert لمستند إعداد بمفتاح `key` (يطابق `_id` أو `id` أو حقول إضافية) — يحدد `_id` صراحةً عند الإنشاء
 * فلا يتسرب default `app_pricing`. يرجّع {filter, update, options} لتمريرها لـ findOneAndUpdate.
 */
function keyedSettingUpsert(key, data, alsoMatch = []) {
  const k = String(key);
  const rest = { ...data };
  delete rest._id; // $setOnInsert هو المصدر الوحيد لـ _id
  return {
    filter: { $or: [{ _id: k }, { id: k }, ...alsoMatch.map((f) => ({ [f]: k }))] },
    update: { $set: rest, $setOnInsert: { _id: k } },
    options: { upsert: true, new: true, setDefaultsOnInsert: true, runValidators: false },
  };
}

module.exports = { PRICING_ID, isDupKey, retryOnDupKey, getOrCreatePricing, upsertPricing, keyedSettingUpsert };
