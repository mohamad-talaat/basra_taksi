'use strict';
/**
 * scripts/verify_syntax.js — يشغّل node --check على كل ملفات الباك إند (بدون node_modules/uploads/backup)
 * ثم يحاول تحميل الوحدات الخالية من الاتصال (middleware/*) للتأكد أن require سليمة.
 * التشغيل:  node scripts/verify_syntax.js
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..');
const SKIP = new Set(['node_modules', 'uploads', 'logs', 'legacy']);
const files = [];
(function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    if (e.isDirectory()) { if (!SKIP.has(e.name) && !e.name.includes('backup')) walk(path.join(dir, e.name)); }
    else if (e.name.endsWith('.js') && !e.name.startsWith('_p')) files.push(path.join(dir, e.name));
  }
})(ROOT);

let failed = 0;
for (const f of files) {
  try {
    execFileSync(process.execPath, ['--check', f], { stdio: 'pipe' });
    console.log('OK    ' + path.relative(ROOT, f));
  } catch (e) {
    failed++;
    console.log('FAIL  ' + path.relative(ROOT, f) + '\n' + String(e.stderr || e.message).split('\n').slice(0, 6).join('\n'));
  }
}

// تحميل الوحدات المستقلة (تتطلب npm install)
for (const m of ['middleware/http_hardening', 'middleware/field_guards', 'middleware/soft_delete', 'middleware/upload_guard']) {
  try { require(path.join(ROOT, m)); console.log('LOAD  ' + m); }
  catch (e) { failed++; console.log('LOADFAIL ' + m + ': ' + e.message); }
}

// فحص أن كل أنماط قد تكسر الأمان لم تعد موجودة
const FORBIDDEN = [
  [/default_secret_change_me/, 'سر افتراضي'],
  [/BasraTaxiJWT2025_ChangeInProd/, 'JWT secret افتراضي'],
  [/\$2y\$10\$hBbAZo2G/, 'ZainCash secret داخل الكود'],
];
// Live secrets come from env only (never hardcoded here): flag any file that embeds the current/previous API secret.
for (const name of ['API_SECRET', 'API_SECRET_PREVIOUS']) {
  const v = process.env[name];
  if (v && v.length >= 16) FORBIDDEN.push([new RegExp(v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')), name + ' value embedded in code']);
}
for (const f of files) {
  if (path.resolve(f) === __filename) continue; // this scanner lists the patterns itself
  const s = fs.readFileSync(f, 'utf8');
  for (const [re, why] of FORBIDDEN) if (re.test(s)) { failed++; console.log(`SECRET ${path.relative(ROOT, f)} → ${why}`); }
}

console.log(failed ? `\n❌ ${failed} مشكلة` : '\n✅ كل الفحوصات نجحت');
process.exit(failed ? 1 : 0);
