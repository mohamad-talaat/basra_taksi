'use strict';
// scripts/logger_test.js — اختبار lib/logger.js (Audit 2.1). تشغيل: node scripts/logger_test.js
const path = require('path');
const logger = require(path.join(__dirname, '..', 'lib', 'logger'));

let pass = 0; let fail = 0;
const ok = (name, cond) => { if (cond) { pass++; console.log(`  ✅ ${name}`); } else { fail++; console.log(`  ❌ ${name}`); } };

// التقاط خرج console
function capture(fn) {
  const out = [];
  const orig = { log: console.log, warn: console.warn, error: console.error };
  console.log = (...a) => out.push(['log', a.join(' ')]);
  console.warn = (...a) => out.push(['warn', a.join(' ')]);
  console.error = (...a) => out.push(['error', a.join(' ')]);
  try { fn(); } finally { Object.assign(console, orig); }
  return out;
}

const JWT = 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTYifQ.abcDEF123_-xyz';
const savedEnv = { NODE_ENV: process.env.NODE_ENV, LOG_DEBUG: process.env.LOG_DEBUG };

console.log('[1] debug gating');
process.env.NODE_ENV = 'production'; delete process.env.LOG_DEBUG;
ok('production: isDebug=false', logger.isDebug() === false);
ok('production: debug مكتوم', capture(() => logger.debug('hidden')).length === 0);
ok('production: info/warn/error تظهر', capture(() => { logger.info('a'); logger.warn('b'); logger.error('c'); }).length === 3);
process.env.LOG_DEBUG = '1';
ok('production + LOG_DEBUG=1: debug يظهر', capture(() => logger.debug('shown')).length === 1);
delete process.env.LOG_DEBUG; process.env.NODE_ENV = 'development';
ok('development: debug يظهر', capture(() => logger.debug('shown')).length === 1);

console.log('[2] channels');
const ch = capture(() => { logger.error('e'); logger.warn('w'); logger.info('i'); });
ok('error→console.error / warn→console.warn / info→console.log', ch[0][0] === 'error' && ch[1][0] === 'warn' && ch[2][0] === 'log');

console.log('[3] PII / secrets scrubbing (text)');
process.env.NODE_ENV = 'production';
const txt = capture(() => logger.info(`jwt=${JWT} hdr=Bearer abc.def.ghi phone=07701234567 intl=+9647701234567 apiKey=SUPERSECRET123 password: hunter2 uri=mongodb://admin:p4ss@127.0.0.1:27017/db`)).map((x) => x[1]).join('\n');
ok('JWT محجوب', !txt.includes(JWT) && !txt.includes('eyJ'));
ok('Bearer محجوب', !txt.includes('abc.def.ghi'));
ok('هاتف محلي محجوب', !txt.includes('07701234567'));
ok('هاتف دولي محجوب', !txt.includes('9647701234567'));
ok('api key محجوب', !txt.includes('SUPERSECRET123'));
ok('password محجوب', !txt.includes('hunter2'));
ok('بيانات اعتماد URI محجوبة', !txt.includes('p4ss') && txt.includes('127.0.0.1'));

console.log('[4] PII scrubbing (objects)');
const obj = capture(() => logger.info('payload', { phone: '07701234567', token: JWT, nested: { password: 'x1', apiKey: 'k', authorization: 'Bearer zzz' }, tripId: 'abc123', fare: 5000 })).map((x) => x[1]).join('\n');
ok('مفاتيح حساسة [REDACTED]', obj.includes('[REDACTED]') && !obj.includes('07701234567') && !obj.includes('x1"') && !obj.includes(JWT));
ok('الحقول العادية تبقى', obj.includes('abc123') && obj.includes('5000'));
const circ = { a: 1 }; circ.self = circ;
ok('مراجع دائرية لا ترمي', capture(() => logger.info(circ)).length === 1);

console.log('[5] لا مساس بالنصوص العادية والوسوم الحرجة');
const keep = capture(() => {
  logger.info('[SOCKET-SHADOW] user=65f1a2b3c4d5e6f708192a3b event=join ts=1731800000000');
  logger.warn('[FARE-CORRECTED] trip=65f1a2b3c4d5e6f708192a3b 5000 -> 5250');
}).map((x) => x[1]).join('\n');
ok('[SOCKET-SHADOW] كاملة', keep.includes('[SOCKET-SHADOW] user=65f1a2b3c4d5e6f708192a3b event=join ts=1731800000000'));
ok('[FARE-CORRECTED] كاملة', keep.includes('[FARE-CORRECTED] trip=65f1a2b3c4d5e6f708192a3b 5000 -> 5250'));

console.log('[6] Error handling');
const e = new Error(`failed for 07701234567 token=${JWT}`);
const errOut = capture(() => logger.error('boom', e)).map((x) => x[1]).join('\n');
ok('error: الرسالة مفلترة + stack موجود', !errOut.includes('07701234567') && !errOut.includes(JWT) && errOut.includes('at '));
const warnOut = capture(() => logger.warn('w', e)).map((x) => x[1]).join('\n');
ok('production warn: بلا stack', !warnOut.includes('\n    at '));

process.env.NODE_ENV = savedEnv.NODE_ENV === undefined ? '' : savedEnv.NODE_ENV;
if (savedEnv.NODE_ENV === undefined) delete process.env.NODE_ENV;
if (savedEnv.LOG_DEBUG !== undefined) process.env.LOG_DEBUG = savedEnv.LOG_DEBUG;

console.log(`\n${pass} ✅  ${fail} ❌`);
process.exit(fail ? 1 : 0);
