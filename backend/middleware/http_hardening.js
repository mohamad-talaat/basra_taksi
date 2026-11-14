'use strict';
/**
 * http_hardening.js — Rate limiting + تعقيم المدخلات (NoSQL Injection) + فحص x-api-key
 *
 * ملاحظة: app.set('trust proxy', 1) إلزامي خلف Nginx حتى يكون req.ip هو IP العميل الحقيقي
 * وليس 127.0.0.1 (وإلا تشترك كل المستخدمين بحصة واحدة).
 */
const rateLimit = require('express-rate-limit');
const crypto = require('crypto');

/* ───────────────────────── Rate limiters ───────────────────────── */
// مفتاح العدّ: الأدمن/المستخدم المصادَق أولاً، وإلا IP  (شبكات الموبايل CGNAT تشارك IP لذلك لا نعتمد IP وحده)
// ميزانيات منفصلة لكل فئة: ترافيك اللوحة (adc) لا يستهلك حصة مستخدمي التطبيق خلف نفس الـ IP (CGNAT) والعكس
const keyByIdentity = (req) =>
  (req.admin && `adm:${req.admin.uid}`) || (req.user && `usr:${req.user.uid}`) ||
  ((req.adminCompat || trustedAdminIp(req.ip)) && `adc:${req.ip}`) || `ip:${req.ip}`;

const tooMany = (windowMs, code) => (req, res) =>
  res.status(429).json({ error: 'Too many requests', code: code || 'RATE_LIMITED', retryAfter: Math.ceil(windowMs / 1000) });

// IPs موثوقة للأدمن (اختياري): TRUSTED_ADMIN_IPS=1.2.3.4,5.6.7.8 ⇒ نفس حدود الأدمن (لا تمنح أي صلاحية، حدود معدّل فقط)
let _trustedRaw = null; let _trusted = new Set();
const trustedAdminIp = (ip) => {
  const raw = process.env.TRUSTED_ADMIN_IPS || '';
  if (raw !== _trustedRaw) { _trustedRaw = raw; _trusted = new Set(raw.split(',').map((s) => s.trim()).filter(Boolean)); }
  return _trusted.has(ip);
};
/** لوحة التحكم (JWT أو الوضع الانتقالي) أو IP موثوق */
const isAdminTier = (req) => !!(req.admin || req.adminCompat || trustedAdminIp(req.ip));

function limiter({ windowMs, max, adminMax, key = keyByIdentity, code, skipSuccessfulRequests = false }) {
  return rateLimit({
    windowMs,
    limit: (req) => (adminMax && isAdminTier(req) ? adminMax : max),
    standardHeaders: true,
    legacyHeaders: false,
    keyGenerator: key,
    skipSuccessfulRequests,
    handler: (req, res) => {
      console.warn(`🛑 [RATE-LIMIT:${code || 'generic'}] ${req.method} ${req.originalUrl.split('?')[0]} key=${key(req)}`);
      return tooMany(windowMs, code)(req, res);
    },
  });
}

const limiters = {
  // عام لكل /api  (مصادَق: 300/د ، مجهول: 600/د لأن CGNAT)
  api: rateLimit({
    windowMs: 60 * 1000,
    limit: (req) => (req.admin ? 1500 : (req.adminCompat || trustedAdminIp(req.ip)) ? 3000 : req.user ? 300 : 600),
    standardHeaders: true,
    legacyHeaders: false,
    keyGenerator: keyByIdentity,
    handler: tooMany(60 * 1000, 'API_RATE'),
    skip: (req) => req.path === '/health',
  }),
  // تسجيل دخول الأدمن: 5 محاولات فاشلة/15د لكل (IP + إيميل)
  adminLogin: limiter({
    windowMs: 15 * 60 * 1000, max: 5, code: 'ADMIN_LOGIN', skipSuccessfulRequests: true,
    key: (req) => `adminlogin:${req.ip}:${String((req.body && req.body.email) || '').toLowerCase().slice(0, 120)}`,
  }),
  // firebase-login
  login: limiter({ windowMs: 15 * 60 * 1000, max: 30, code: 'LOGIN', key: (req) => `login:${req.ip}` }),
  // حذف/إجراءات هدّامة: 3/ساعة
  destructive: limiter({ windowMs: 60 * 60 * 1000, max: 3, code: 'DESTRUCTIVE' }),
  // إنشاء رحلات
  tripCreate: limiter({ windowMs: 60 * 1000, max: 5, code: 'TRIP_CREATE' }),
  // عمليات مالية (قسائم، دفع، سحب)
  financial: limiter({ windowMs: 60 * 1000, max: 20, adminMax: 120, code: 'FINANCIAL' }),
  // تخمين أكواد القسائم/الخصم
  codeGuess: limiter({ windowMs: 10 * 60 * 1000, max: 15, code: 'CODE_GUESS' }),
  // كتابات الأدمن
  adminWrite: limiter({ windowMs: 60 * 1000, max: 120, adminMax: 600, code: 'ADMIN_WRITE' }),
  // تصدير / قوائم ضخمة
  bulkRead: limiter({ windowMs: 60 * 1000, max: 30, adminMax: 1200, code: 'BULK_READ' }),   // اللوحة تستطلع كل 5 ثوانٍ عدة collections
  // رفع ملفات
  upload: limiter({ windowMs: 15 * 60 * 1000, max: 30, adminMax: 200, code: 'UPLOAD' }),
  // إنشاء/كتابة عامة عبر collections
  collectionsWrite: limiter({ windowMs: 60 * 1000, max: 60, adminMax: 600, code: 'COLLECTIONS_WRITE' }),
  // إشعارات جماعية
  broadcast: limiter({ windowMs: 60 * 60 * 1000, max: 10, code: 'BROADCAST' }),
};

/* ───────────────────────── NoSQL injection sanitizer ───────────────────────── */
const FORBIDDEN_KEY = /^\$|^__proto__$|^constructor$|^prototype$/;

function stripOperators(obj, depth = 0) {
  if (!obj || typeof obj !== 'object' || depth > 12) return obj;
  if (Array.isArray(obj)) {
    for (const v of obj) stripOperators(v, depth + 1);
    return obj;
  }
  for (const k of Object.keys(obj)) {
    if (FORBIDDEN_KEY.test(k)) { delete obj[k]; continue; }
    stripOperators(obj[k], depth + 1);
  }
  return obj;
}

/**
 * يحذف أي مفتاح يبدأ بـ $ (مثل {"$ne":null} / {"$where":..}) من body و query و params.
 * استثناء وحيد: body.filters في /collections/:c/query (يمر عبر قائمة بيضاء صارمة داخل المسار نفسه).
 */
function mongoSanitize(req, res, next) {
  try {
    if (req.body && typeof req.body === 'object') {
      if (/\/query\/?$/.test(req.path) && req.body.filters !== undefined) {
        const { filters, ...rest } = req.body;
        stripOperators(rest);
        req.body = { ...rest, filters };
      } else {
        stripOperators(req.body);
      }
    }
    if (req.query) stripOperators(req.query);
    if (req.params) stripOperators(req.params);
    next();
  } catch (e) {
    next(e);
  }
}

/** يضمن أن القيمة نص (يمنع تمرير كائن بدل uid داخل فلتر Mongo) */
const str = (v) => (typeof v === 'string' ? v : (typeof v === 'number' ? String(v) : ''));

/** تحقق من صحة معرّف (uid / tripId) — أحرف آمنة فقط */
const SAFE_ID = /^[A-Za-z0-9_\-:.]{1,128}$/;
const isSafeId = (v) => typeof v === 'string' && SAFE_ID.test(v);

/** رقم موجب منتهٍ */
const posNum = (v) => { const n = Number(v); return Number.isFinite(n) && n > 0 ? n : 0; };

/* ───────────────────────── x-api-key (تعريف التطبيق وليس سراً!) ───────────────────────── */
// المفتاح مدمج داخل APK ولوحة الويب → يُعدّ "معرّف تطبيق" فقط؛ الحماية الحقيقية = JWT.
const timingSafeEqualStr = (a, b) => {
  const A = Buffer.from(String(a)); const B = Buffer.from(String(b));
  if (A.length !== B.length) return false;
  return crypto.timingSafeEqual(A, B);
};

function validateApiKey(req, res, next) {
  if (req.method === 'OPTIONS') return next();
  const p = req.path.replace(/\/$/, '');
  if (['/health', '/stats', '', '/app/version', '/app-version'].includes(p)) return next();
  // مسار التسجيل الأول القديم: POST /api/users بدون مفتاح (يبقى للتوافق، ويُقيَّد بتعقيم الحقول داخل المسار)
  if (p === '/users' && req.method === 'POST') return next();
  // لوحة الأدمن بتوكن أدمن صالح لا تحتاج مفتاح التطبيق
  if (req.admin) return next();

  const received = String(req.headers['x-api-key'] || '').trim();
  const valid = String(process.env.API_SECRET || '').trim();
  if (valid && received && timingSafeEqualStr(received, valid)) return next();
  return res.status(401).json({ error: 'Unauthorized - Valid API Key Required' });
}

/* ───────────────────────── CORS ───────────────────────── */
function corsMiddleware() {
  const allowed = (process.env.ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean);
  const strict = process.env.CORS_STRICT === 'true' && allowed.length > 0 && !allowed.includes('*');
  return (req, res, next) => {
    const origin = req.headers.origin;
    if (origin) {
      if (!strict || allowed.includes(origin)) {
        res.header('Access-Control-Allow-Origin', origin);
        res.header('Vary', 'Origin');
      } else {
        console.warn(`[CORS] origin غير مسموح: ${origin}`);
      }
    }
    res.header('Access-Control-Allow-Methods', 'GET, POST, PUT, PATCH, DELETE, OPTIONS');
    res.header('Access-Control-Allow-Headers', 'Content-Type, Authorization, x-api-key, X-API-Key');
    res.header('Access-Control-Max-Age', '600');
    if (req.method === 'OPTIONS') return res.sendStatus(204);
    return next();
  };
}

module.exports = { limiters, mongoSanitize, stripOperators, str, isSafeId, posNum, validateApiKey, corsMiddleware, timingSafeEqualStr };
