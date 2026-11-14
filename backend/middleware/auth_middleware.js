'use strict';
/**
 * auth_middleware.js  —  المصدر الوحيد للتحقق من الهوية والصلاحيات (AuthN / AuthZ)
 *
 * الهويات المدعومة:
 *   1) Admin JWT      : موقّع بـ ADMIN_JWT_SECRET (مفتاح منفصل عن مفتاح المستخدمين) + aud/iss + tokenVersion
 *   2) User JWT       : الصادر من /api/auth/firebase-login (JWT_SECRET)
 *   3) Firebase IdToken: يُقبل كبديل (مثلاً لحذف الحساب)
 *
 * AUTH_MODE (env):
 *   monitor (الافتراضي) : مسارات الراكب/السائق القديمة تعمل بالـ x-api-key فقط مع تسجيل [LEGACY-AUTH]،
 *                         وانتهاكات الملكية (BOLA) تُسجَّل فقط [BOLA-SHADOW] بدون حظر → لا يتعطل أي تطبيق قديم.
 *   enforce             : أي طلب بدون هوية صالحة = 401، وأي وصول لمورد غيرك = 403.
 *
 * مسارات الأدمن والحذف والمسارات المالية الحساسة تتطلب هوية حقيقية دائماً (في كلا الوضعين).
 */
const jwt = require('jsonwebtoken');
const crypto = require('crypto');
const admin = require('firebase-admin');

const IS_PROD = process.env.NODE_ENV === 'production';

/* ───────────────────────── الأسرار ───────────────────────── */
const USER_JWT_SECRET = process.env.JWT_SECRET || '';
if (!USER_JWT_SECRET) {
  const m = '[SECURITY] JWT_SECRET غير موجود في .env — لا يمكن تشغيل السيرفر بدون سر JWT.';
  if (IS_PROD) throw new Error(m);
  console.warn(m);
}
if (/change|your-secret|ChangeInProd/i.test(USER_JWT_SECRET) || USER_JWT_SECRET.length < 32) {
  console.warn('⚠️ [SECURITY] JWT_SECRET يبدو ضعيفاً/افتراضياً — ولّد سراً عشوائياً (48 بايت) وبدّله.');
}

// مفتاح الأدمن: يُفضّل ADMIN_JWT_SECRET مستقل. إن لم يوجد نشتق مفتاحاً مستقلاً من JWT_SECRET (domain separation)
let ADMIN_JWT_SECRET = process.env.ADMIN_JWT_SECRET || '';
if (ADMIN_JWT_SECRET.length < 32) {
  ADMIN_JWT_SECRET = crypto.createHmac('sha256', USER_JWT_SECRET || 'dev-only')
    .update('basra-taxi/admin-jwt/v1').digest('hex');
  console.warn('⚠️ [SECURITY] ADMIN_JWT_SECRET غير مضبوط (أو أقصر من 32) — تم اشتقاق مفتاح أدمن مؤقت. اضبطه في .env.');
}

const ADMIN_AUD = 'basra-admin';
const ADMIN_ISS = 'basra-taxi';
const ADMIN_TTL = process.env.ADMIN_JWT_EXPIRES || '5h';
const USER_TTL = process.env.JWT_EXPIRES || '30d';

const authMode = () => ((process.env.AUTH_MODE || 'monitor').toLowerCase() === 'enforce' ? 'enforce' : 'monitor');

/* ───────────────────────── إصدار التوكنات ───────────────────────── */
function signAdminToken(adm) {
  return jwt.sign(
    { uid: String(adm.uid || adm._id), email: adm.email, role: 'admin', typ: 'admin', tv: adm.tokenVersion || 0 },
    ADMIN_JWT_SECRET,
    { algorithm: 'HS256', expiresIn: ADMIN_TTL, audience: ADMIN_AUD, issuer: ADMIN_ISS, jwtid: crypto.randomUUID() }
  );
}

function signUserToken(user) {
  return jwt.sign(
    { uid: user.uid, userType: user.userType, email: user.email, typ: 'user' },
    USER_JWT_SECRET,
    { algorithm: 'HS256', expiresIn: USER_TTL }
  );
}

/* ───────────────────────── Firebase (مع كاش قصير) ───────────────────────── */
const fbCache = new Map();
async function verifyFirebase(token) {
  const hit = fbCache.get(token);
  if (hit && hit.exp > Date.now()) return hit.decoded;
  const decoded = await admin.auth().verifyIdToken(token);
  fbCache.set(token, { decoded, exp: Math.min(decoded.exp * 1000, Date.now() + 5 * 60 * 1000) });
  if (fbCache.size > 5000) {
    const now = Date.now();
    for (const [k, v] of fbCache) if (v.exp < now) fbCache.delete(k);
    if (fbCache.size > 5000) fbCache.clear();
  }
  return decoded;
}

/* ───────────────────────── مساعدات ───────────────────────── */
const bearer = (req) => {
  const h = req.headers.authorization || '';
  return h.startsWith('Bearer ') ? h.slice(7).trim() : null;
};

const logThrottle = new Map();
function throttledWarn(key, msg) {
  const now = Date.now();
  if ((logThrottle.get(key) || 0) > now - 60 * 1000) return; // مرة/دقيقة لكل مفتاح
  logThrottle.set(key, now);
  console.warn(msg);
}
const legacyLog = (req) =>
  throttledWarn(`legacy:${req.method}:${req.baseUrl}${req.route ? req.route.path : req.path}`,
    `[LEGACY-AUTH] ${req.method} ${req.originalUrl.split('?')[0]} ip=${req.ip} (طلب بدون هوية — مسموح مؤقتاً في وضع monitor)`);

/** ملكية مخالفة: monitor = تسجيل فقط ، enforce = 403 */
function violation(req, res, next, reason) {
  const who = req.user ? req.user.uid : 'anon';
  if (authMode() === 'enforce') {
    console.warn(`🚨 [BOLA-BLOCKED] ${req.method} ${req.originalUrl.split('?')[0]} by=${who} ip=${req.ip} reason=${reason}`);
    return res.status(403).json({ error: 'Forbidden', code: 'NOT_OWNER' });
  }
  throttledWarn(`bola:${who}:${req.method}:${req.originalUrl.split('?')[0]}`,
    `[BOLA-SHADOW] كان سيُحظر في enforce: ${req.method} ${req.originalUrl.split('?')[0]} by=${who} ip=${req.ip} reason=${reason}`);
  return next();
}

/** true = تم الرد 403 (enforce) ، false = monitor (سجّل وأكمل) */
function blocked(req, res, reason) {
  let proceed = false;
  violation(req, res, () => { proceed = true; }, reason);
  return !proceed;
}

/* ───────────────────────── 1) تعريف الهوية (لا يرفض أبداً) ───────────────────────── */
/** يعيد { admin } أو { user } أو { error } أو {} (بدون توكن) */
async function identifyToken(token) {
  if (!token) return {};
  try {
    const d = jwt.verify(token, ADMIN_JWT_SECRET, { algorithms: ['HS256'], audience: ADMIN_AUD, issuer: ADMIN_ISS });
    if (d.typ === 'admin' && d.role === 'admin') return { admin: { uid: String(d.uid), email: d.email, tv: d.tv || 0, jti: d.jti } };
  } catch (_) { /* ليس توكن أدمن */ }
  if (USER_JWT_SECRET) {
    try {
      const d = jwt.verify(token, USER_JWT_SECRET, { algorithms: ['HS256'] });
      if (d.uid && d.role !== 'admin' && d.typ !== 'admin') return { user: { uid: String(d.uid), userType: d.userType, via: 'jwt' } };
    } catch (_) { /* ليس توكن مستخدم */ }
  }
  try {
    const fb = await verifyFirebase(token);
    return { user: { uid: fb.uid, email: fb.email, via: 'firebase', authTime: fb.auth_time } };
  } catch (_) {
    return { error: 'invalid_token' };
  }
}

/**
 * طلب صادر من متصفح؟  Origin يُرسَل في الطلبات cross-origin و POST؛ أما GET على نفس الدومين فلا يحمل Origin،
 * لذلك نقبل أيضاً Sec-Fetch-Site (يضيفه المتصفح تلقائياً ولا يستطيع JS تغييره) و Referer.
 * تطبيقات الموبايل (Dart/dart:io) لا ترسل أياً منها فتبقى خارج الوضع الانتقالي.
 */
const browserish = (req) => !!(req.headers.origin || req.headers['sec-fetch-site'] || req.headers.referer);

async function attachIdentity(req, res, next) {
  try {
    const r = await identifyToken(bearer(req));
    if (r.admin) req.admin = r.admin;
    else if (r.user) req.user = r.user;
    else if (r.error) {
      // توكن أدمن قديم (قبل الـ refactor) محفوظ في المتصفح: في الوضع الانتقالي نتجاهله لطلبات المتصفح بدل 401
      // يكسر كل صفحات اللوحة حتى يعيد الأدمن الدخول. خارج المتصفح أو مع ADMIN_LEGACY_MODE=off يبقى 401.
      if (legacyAdminMode() === 'origin' && browserish(req)) { req.adminCompat = true; req.staleToken = true; }
      else req.authError = r.error;
    } else if (legacyAdminMode() === 'origin' && browserish(req)) req.adminCompat = true; // لوحة الويب القديمة (مفتاح فقط)
    return next();
  } catch (e) {
    return next(e);
  }
}

/* ───────────────────────── 2) الأدمن ───────────────────────── */
const adminCache = new Map();
async function loadAdminState(uid) {
  const c = adminCache.get(uid);
  if (c && c.exp > Date.now()) return c.v;
  const models = require('../models');
  const doc = await models.Admin.findOne({ $or: [{ uid }, { _id: uid }] }).select('_id isActive tokenVersion').lean();
  const v = doc ? { ok: doc.isActive !== false, tv: doc.tokenVersion || 0 } : { ok: false, tv: -1 };
  adminCache.set(uid, { v, exp: Date.now() + 15 * 1000 });
  return v;
}
const invalidateAdminCache = (uid) => adminCache.delete(String(uid));

/**
 * ADMIN_LEGACY_MODE (env):
 *   origin (الافتراضي، انتقالي) : لوحة الويب القديمة ترسل x-api-key فقط (بدون Bearer) في 12 ملف Dart، وطلبات المتصفح تحمل Origin.
 *                               نقبلها كأدمن "مؤقتاً" مع تسجيلها. هذا ليس أماناً حقيقياً (Origin يمكن تزويره) بل حفاظ على عمل اللوحة.
 *   off                         : JWT الأدمن فقط (الوضع النهائي بعد تطبيق باتش Dart الذي يرسل Bearer).
 */
function legacyAdminMode() {
  return (process.env.ADMIN_LEGACY_MODE || 'origin').toLowerCase() === 'off' ? 'off' : 'origin';
}

async function requireAdmin(req, res, next) {
  try {
    if (!req.admin && req.adminCompat) {
      throttledWarn(`admincompat:${req.method}:${req.originalUrl.split('?')[0]}`,
        `[ADMIN-LEGACY] ${req.method} ${req.originalUrl.split('?')[0]} ip=${req.ip} origin=${req.headers.origin} (بدون Admin JWT — مسموح مؤقتاً)`);
      return next();
    }
    if (!req.admin) {
      if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
      return res.status(401).json({ error: 'Admin authentication required', code: 'ADMIN_REQUIRED' });
    }
    const st = await loadAdminState(req.admin.uid);
    if (!st.ok || st.tv !== req.admin.tv) {
      return res.status(401).json({ error: 'Admin session revoked', code: 'ADMIN_SESSION_REVOKED' });
    }
    return next();
  } catch (e) {
    return next(e);
  }
}

/** JWT أدمن حقيقي فقط (بدون أي وضع انتقالي) — للعمليات الأخطر: إنشاء أدمن، تغيير كلمات مرور الأدمن */
function requireAdminStrict(req, res, next) {
  if (!req.admin) {
    if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
    return res.status(401).json({ error: 'Admin token required', code: 'ADMIN_JWT_REQUIRED' });
  }
  return requireAdmin(req, res, next);
}

/** أدمن (JWT أو الوضع الانتقالي) — للاستعمال داخل المنطق */
const isAdminReq = (req) => !!(req.admin || req.adminCompat);

/* ───────────────────────── 3) المستخدم ───────────────────────── */
/** يتطلب هوية (أدمن أو مستخدم). في monitor يسمح بالطلبات القديمة بدون توكن مع تسجيلها. */
function requireUser(req, res, next) {
  if (req.admin || req.adminCompat || req.user) return next();
  if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
  if (authMode() !== 'enforce') { legacyLog(req); return next(); }
  return res.status(401).json({ error: 'Authentication required', code: 'AUTH_REQUIRED' });
}

/** هوية حقيقية مطلوبة دائماً (حذف حساب، عمليات لا يمكن أن تكون legacy) */
function requireStrongUser(req, res, next) {
  if (req.admin || req.user) return next();
  if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
  return res.status(401).json({ error: 'Authentication required', code: 'AUTH_REQUIRED' });
}

/** المورد يخص المستخدم نفسه (أو أدمن). getId: اسم باراميتر أو دالة */
function requireSelfOrAdmin(getId) {
  return (req, res, next) => {
    if (req.admin || req.adminCompat) return next();
    const id = typeof getId === 'function' ? getId(req) : req.params[getId];
    if (req.user) {
      if (String(req.user.uid) === String(id)) return next();
      return violation(req, res, next, `uid(${req.user.uid}) != target(${id})`);
    }
    if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
    if (authMode() !== 'enforce') { legacyLog(req); return next(); }
    return res.status(401).json({ error: 'Authentication required', code: 'AUTH_REQUIRED' });
  };
}

/** نسخة صارمة دائماً (بدون legacy) — للحذف */
function requireStrongSelfOrAdmin(getId) {
  return (req, res, next) => {
    if (req.admin) return next();
    const id = typeof getId === 'function' ? getId(req) : req.params[getId];
    if (!req.user) {
      if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
      return res.status(401).json({ error: 'Authentication required', code: 'AUTH_REQUIRED' });
    }
    if (String(req.user.uid) !== String(id)) {
      console.warn(`🚨 [BOLA-BLOCKED] ${req.method} ${req.originalUrl.split('?')[0]} by=${req.user.uid} target=${id} ip=${req.ip}`);
      return res.status(403).json({ error: 'Forbidden: you can only act on your own account', code: 'NOT_OWNER' });
    }
    return next();
  };
}

/**
 * Destructive self-service actions (account deletion) need a FRESH Firebase sign-in
 * (auth_time), not just a long-lived app JWT that could have been stolen.
 */
function requireRecentFirebaseAuth(maxAgeSeconds = 600) {
  return (req, res, next) => {
    if (req.admin) return next();
    const user = req.user || {};
    const ageSeconds = Math.floor(Date.now() / 1000) - Number(user.authTime || 0);
    if (user.via === 'firebase' && user.authTime && ageSeconds <= maxAgeSeconds) return next();
    return res.status(401).json({ error: 'Recent login required', code: 'REAUTH_REQUIRED' });
  };
}

/** يربط حقل في body بهوية المستخدم المصادَق (يمنع انتحال riderId / driverId / userId) */
function bindBodyIdentity(field) {
  return (req, res, next) => {
    if (req.admin || req.adminCompat || !req.user) return next();
    const v = req.body && req.body[field];
    if (v !== undefined && v !== null && String(v) !== req.user.uid) {
      return violation(req, res, next, `body.${field}(${v}) != uid(${req.user.uid})`);
    }
    if (authMode() === 'enforce' && req.body) req.body[field] = req.user.uid;
    return next();
  };
}

/** صلاحية على رحلة: roles ⊂ ['rider','driver','nearby'] */
function requireTripRole(roles, idGetter) {
  return async (req, res, next) => {
    try {
      if (req.admin || req.adminCompat) return next();
      const id = idGetter(req);
      if (!id) return res.status(400).json({ error: 'tripId required' });

      if (!req.user) {
        if (req.authError) return res.status(401).json({ error: 'Invalid or expired token', code: 'TOKEN_INVALID' });
        if (authMode() !== 'enforce') { legacyLog(req); return next(); }
        return res.status(401).json({ error: 'Authentication required', code: 'AUTH_REQUIRED' });
      }
      const models = require('../models');
      const trip = await models.Trip.findOne({ $or: [{ _id: String(id) }, { tripCode: String(id) }] })
        .select('riderId driverId nearbyDriverIds').lean();
      if (!trip) return res.status(404).json({ error: 'Trip not found' });

      const uid = req.user.uid;
      const ok =
        (roles.includes('rider') && trip.riderId === uid) ||
        (roles.includes('driver') && trip.driverId === uid) ||
        (roles.includes('nearby') && Array.isArray(trip.nearbyDriverIds) && trip.nearbyDriverIds.includes(uid));
      if (!ok) return violation(req, res, next, `uid(${uid}) is not [${roles}] of trip ${id}`);
      req.tripAccess = trip;
      return next();
    } catch (e) {
      return next(e);
    }
  };
}

/** المستخدم نشط (غير محظور/محذوف) — للمسارات التي تُنشئ رحلات/أموال */
const userStateCache = new Map();
async function requireActiveUser(req, res, next) {
  try {
    if (req.admin || req.adminCompat || !req.user) return next();
    const uid = req.user.uid;
    let c = userStateCache.get(uid);
    if (!c || c.exp < Date.now()) {
      const models = require('../models');
      const u = await models.User.findOne({ uid }).select('isBanned isBlocked isDeleted')
        .setOptions({ withDeleted: true }).lean();
      c = { bad: !!(u && (u.isDeleted || u.isBanned || u.isBlocked)), exp: Date.now() + 30 * 1000 };
      userStateCache.set(uid, c);
    }
    if (c.bad) return res.status(403).json({ error: 'Account suspended', code: 'BANNED' });
    return next();
  } catch (e) {
    return next(e);
  }
}

const invalidateUserStateCache = (uid) => userStateCache.delete(String(uid));
module.exports = {
  authMode, attachIdentity,
  requireAdmin, requireAdminStrict, isAdminReq, legacyAdminMode, requireUser, requireStrongUser,
  requireSelfOrAdmin, requireStrongSelfOrAdmin, requireRecentFirebaseAuth, invalidateUserStateCache,
  bindBodyIdentity, requireTripRole, requireActiveUser,
  signAdminToken, signUserToken, invalidateAdminCache,
  violation, blocked, legacyLog, identifyToken,
  USER_JWT_SECRET,
};
