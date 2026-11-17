'use strict';
// lib/logger.js — logger خفيف بلا dependencies (Audit 2.1)
// - المستويات: error < warn < info < debug؛ debug مفعّل فقط لو NODE_ENV !== 'production' أو LOG_DEBUG=1
// - يحجب تلقائياً: JWT / Bearer / API keys / كلمات السر / OTP / أرقام الهواتف (في النصوص وفي مفاتيح الكائنات)
// - لا يغيّر console.* الموجودة؛ سطور المراقبة الحرجة ([AUTH-*], [SOCKET-SHADOW]…) تبقى كما هي في أماكنها.

const REDACTED = '[REDACTED]';

// مفاتيح الكائنات الحساسة (تُحجب قيمتها كاملة)
const SENSITIVE_KEY = /^(pin|cvv|otp)$|pass(word|wd)?|secret|token|jwt|authori[sz]ation|api[-_]?key|x-api-key|cookie|credential|private[-_]?key|phone|msisdn|mobile|card[-_]?number|iban/i;

// أنماط داخل النصوص
const TEXT_PATTERNS = [
  [/eyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]*/g, '[JWT]'],                 // JWT
  [/\bBearer\s+[A-Za-z0-9._~+\/=-]+/gi, 'Bearer [REDACTED]'],                              // Bearer xxx
  [/\b(api[-_]?key|x-api-key|secret|password|passwd|token|otp)(["']?\s*[:=]\s*["']?)[^\s"',;&}]+/gi, '$1$2[REDACTED]'], // key=value
  [/\b([a-z][a-z0-9+.-]*:\/\/)[^\s:@\/]+:[^\s@\/]+@/gi, '$1[REDACTED]@'],                  // scheme://user:pass@host
  [/(?:\+|\b00)\d{8,15}\b/g, '[PHONE]'],                                                   // +9647701234567 / 009647…
  [/\b(?:964)?0?7\d{9}\b/g, '[PHONE]'],                                                    // 07701234567 / 7701234567 / 9647701234567
];

const LEVELS = { error: 0, warn: 1, info: 2, debug: 3 };

function isDebug() {
  return process.env.NODE_ENV !== 'production' || process.env.LOG_DEBUG === '1';
}

let stackAllowed = false; // stack traces: always at error level, otherwise only in debug mode

function scrubText(s) {
  let out = String(s);
  for (const [re, rep] of TEXT_PATTERNS) out = out.replace(re, rep);
  return out;
}

function scrubValue(v, depth, seen) {
  if (v == null) return v;
  const t = typeof v;
  if (t === 'string') return scrubText(v);
  if (t === 'number' || t === 'boolean' || t === 'bigint') return v;
  if (t === 'function') return '[Function]';
  if (v instanceof Error) {
    const base = `${v.name}: ${scrubText(v.message)}`;
    return (isDebug() || stackAllowed) ? `${base}\n${scrubText(v.stack || '')}` : base;
  }
  if (v instanceof Date) return v.toISOString();
  if (depth <= 0) return '[…]';
  if (seen.has(v)) return '[Circular]';
  seen.add(v);
  if (Array.isArray(v)) return v.slice(0, 20).map((x) => scrubValue(x, depth - 1, seen));
  const out = {};
  for (const k of Object.keys(v).slice(0, 40)) {
    out[k] = SENSITIVE_KEY.test(k) ? REDACTED : scrubValue(v[k], depth - 1, seen);
  }
  return out;
}

function format(args) {
  return args
    .map((a) => {
      const s = scrubValue(a, 4, new WeakSet());
      if (typeof s === 'string') return s;
      try { return JSON.stringify(s); } catch (_) { return '[Unserializable]'; }
    })
    .join(' ');
}

function emit(level, args) {
  if (level === 'debug' && !isDebug()) return;
  stackAllowed = level === 'error';
  let line;
  try { line = `${new Date().toISOString()} ${level.toUpperCase().padEnd(5)} ${format(args)}`; } finally { stackAllowed = false; }
  if (level === 'error') console.error(line);
  else if (level === 'warn') console.warn(line);
  else console.log(line);
}

const logger = {
  error: (...a) => emit('error', a),
  warn: (...a) => emit('warn', a),
  info: (...a) => emit('info', a),
  debug: (...a) => emit('debug', a),
  isDebug,
  scrub: (v) => scrubValue(v, 4, new WeakSet()),
  scrubText,
  LEVELS,
};

module.exports = logger;
