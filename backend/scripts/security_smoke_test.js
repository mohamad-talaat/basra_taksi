'use strict';
/**
 * scripts/security_smoke_test.js — اختبار تكامل للحمايات (يعمل على نسخة مؤقتة + MongoDB في الذاكرة)
 * الاستخدام (من مجلد نسخة اختبار فيها node_modules + mongodb-memory-server):   node scripts/security_smoke_test.js
 */
const { spawn } = require('child_process');
const path = require('path');
const crypto = require('crypto');
const fs = require('fs');
const ROOT = path.resolve(__dirname, '..');

const KEY = 'test-api-key-123456';
const PORT = 3999;
const BASE = `http://127.0.0.1:${PORT}`;
let pass = 0, fail = 0;
const ok = (name, cond, extra) => { if (cond) { pass++; console.log('  ✅', name); } else { fail++; console.log('  ❌', name, extra !== undefined ? '→ ' + JSON.stringify(extra) : ''); } };
const H = (extra = {}) => ({ 'content-type': 'application/json', 'x-api-key': KEY, ...extra });
async function call(method, url, { body, headers, raw } = {}) {
  const r = await fetch(BASE + url, { method, headers: H(headers), body: body === undefined ? undefined : JSON.stringify(body) });
  let j = null; try { j = await r.json(); } catch (_) {}
  return { s: r.status, j };
}

(async () => {
  // ⚠️ الاختبار يكتب firebase-service-account.json وهمياً ثم يحذفه — لا يُشغَّل إلا على نسخة مؤقتة وليس على مجلد backend الحقيقي
  if (!/bt_test|bt_smoke/i.test(ROOT)) { console.error('Refusing to run outside a temp copy (…bt_test / …bt_smoke). Copy backend there first.'); process.exit(3); }
  // dummy firebase service account (لا نستعمل أسرارك الحقيقية في الاختبار)
  const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048, privateKeyEncoding: { type: 'pkcs8', format: 'pem' }, publicKeyEncoding: { type: 'spki', format: 'pem' } });
  fs.writeFileSync(path.join(ROOT, 'firebase-service-account.json'), JSON.stringify({
    type: 'service_account', project_id: 'test-proj', private_key_id: 'x', private_key: privateKey,
    client_email: 'test@test-proj.iam.gserviceaccount.com', client_id: '1', token_uri: 'https://oauth2.googleapis.com/token' }));

  // TEST_MONGO_URI: قاعدة اختبار مؤقتة على mongod حقيقي (اسمها يجب أن ينتهي بـ _test وتُمسح قبل/بعد الاختبار). وإلا → MongoDB في الذاكرة.
  let mongod = null, uri;
  if (process.env.TEST_MONGO_URI) {
    uri = process.env.TEST_MONGO_URI;
    const dbName = (uri.split('?')[0].split('/').pop() || '');
    if (!/_test$/.test(dbName)) { console.error('Refusing: TEST_MONGO_URI database name must end with _test (got "' + dbName + '")'); process.exit(4); }
    const mg = require('mongoose'); await mg.connect(uri); await mg.connection.dropDatabase(); await mg.disconnect();
  } else {
    const { MongoMemoryServer } = require('mongodb-memory-server');
    mongod = await MongoMemoryServer.create();
    uri = mongod.getUri('basra_test');
  }
  const env = { ...process.env, NODE_ENV: 'test', PORT: String(PORT), MONGODB_URI: uri, API_SECRET: KEY,
    JWT_SECRET: crypto.randomBytes(32).toString('hex'), ADMIN_JWT_SECRET: crypto.randomBytes(32).toString('hex'),
    AUTH_MODE: 'monitor', ADMIN_LEGACY_MODE: 'origin', BASE_URL: BASE, ALLOWED_ORIGINS: '*' };
  Object.assign(process.env, env);

  const startServer = (extraEnv = {}) => new Promise((resolve, reject) => {
    const p = spawn(process.execPath, ['server.js'], { cwd: ROOT, env: { ...env, ...extraEnv } });
    let out = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', (d) => { out += d; });
    const t0 = Date.now();
    const iv = setInterval(async () => {
      try { const r = await fetch(BASE + '/health'); if (r.status) { clearInterval(iv); resolve({ p, log: () => out }); } } catch (_) {}
      if (Date.now() - t0 > 40000) { clearInterval(iv); p.kill(); reject(new Error('server did not start:\n' + out.slice(-1500))); }
    }, 500);
  });

  // ── seed ──
  const mongoose = require('mongoose');
  await mongoose.connect(uri);
  const models = require('../models');
  const bcrypt = require('bcryptjs');
  const jwt = require('jsonwebtoken');
  const now = new Date();
  await models.Admin.collection.insertOne({ _id: 'admin_1', uid: 'admin_1', email: 'boss@test.com', password: await bcrypt.hash('CorrectHorse-Battery9', 10), role: 'admin', isActive: true, tokenVersion: 0 });
  await models.User.collection.insertMany([
    { _id: 'u1', uid: 'u1', userType: 'rider', name: 'R1', balance: 20000, isDeleted: false, createdAt: now },
    { _id: 'u2', uid: 'u2', userType: 'rider', name: 'R2', balance: 20000, isDeleted: false, createdAt: now },
    { _id: 'd1', uid: 'd1', userType: 'driver', name: 'D1', balance: 0, isApproved: false, isDeleted: false, createdAt: now },
  ]);
  await models.Trip.collection.insertOne({ _id: 'trip1', tripCode: 'trip1', riderId: 'u2', driverId: 'd1', status: 'in_progress', fare: 5000, originalFare: 5000, discountAmount: 0, paymentMethod: 'wallet', paymentStatus: 'pending', isDeleted: false, createdAt: now });
  await models.Trip.collection.insertOne({ _id: 'trip_u1', tripCode: 'trip_u1', riderId: 'u1', status: 'completed', fare: 3000, paymentStatus: 'paid', isDeleted: false, createdAt: now });

  const userTok = (uid, type = 'rider') => jwt.sign({ uid, userType: type, typ: 'user' }, env.JWT_SECRET, { expiresIn: '1h' });

  let srv = await startServer();
  console.log('\n[1] الأساسيات + المصادقة');
  ok('health', (await call('GET', '/health')).s === 200);
  ok('بدون x-api-key → 401', (await fetch(BASE + '/api/users/u1')).status === 401);

  console.log('\n[2] DELETE /api/users/:uid');
  ok('مفتاح فقط → 401', (await call('DELETE', '/api/users/u1')).s === 401);
  ok('Origin مزوّر + مفتاح → 401 (الحذف صارم)', (await call('DELETE', '/api/users/u1', { headers: { origin: 'https://x.com' } })).s === 401);
  ok('مستخدم آخر → 403', (await call('DELETE', '/api/users/u1', { headers: { authorization: 'Bearer ' + userTok('u2') } })).s === 403);
  const del = await call('DELETE', '/api/users/u1', { headers: { authorization: 'Bearer ' + userTok('u1') } });
  ok('صاحب الحساب → 200 soft', del.s === 200 && del.j && del.j.soft === true, del);
  const raw = await models.User.collection.findOne({ _id: 'u1' });
  ok('السجل ما زال موجوداً مع isDeleted=true', raw && raw.isDeleted === true && raw.deletedAt);
  ok('رحلات المستخدم لم تُمسّ', !!(await models.Trip.collection.findOne({ _id: 'trip_u1' })));
  ok('GET للمحذوف → 404', (await call('GET', '/api/users/u1', { headers: { authorization: 'Bearer ' + userTok('u2') } })).s === 404);
  ok('إعادة الإنشاء بنفس uid → 403 ACCOUNT_DELETED', (await call('POST', '/api/users', { body: { uid: 'u1', userType: 'rider' } })).s === 403);

  console.log('\n[3] GET /api/users (قائمة المستخدمين)');
  ok('مفتاح فقط → 401', (await call('GET', '/api/users')).s === 401);
  const adm = await call('POST', '/api/admin/login', { body: { email: 'boss@test.com', password: 'CorrectHorse-Battery9' } });
  ok('دخول الأدمن → token', adm.s === 200 && !!(adm.j && adm.j.token), adm);
  const AT = 'Bearer ' + (adm.j && adm.j.token);
  ok('Admin JWT → 200', (await call('GET', '/api/users', { headers: { authorization: AT } })).s === 200);
  ok('User JWT → 401', (await call('GET', '/api/users', { headers: { authorization: 'Bearer ' + userTok('u2') } })).s === 401);
  ok('وضع انتقالي: Origin + مفتاح → 200 (لوحة قديمة)', (await call('GET', '/api/users', { headers: { origin: 'https://dash.example' } })).s === 200);

  console.log('\n[4] الأدمن');
  ok('كلمة مرور خاطئة → 401', (await call('POST', '/api/admin/login', { body: { email: 'boss@test.com', password: 'wrong-password-1' } })).s === 401);
  ok('create بدون JWT → 401', (await call('POST', '/api/admin/create', { body: { email: 'x@y.com', password: 'aaaaaaaaaaaa' }, headers: { origin: 'https://dash.example' } })).s === 401);
  ok('create مع JWT → 201', (await call('POST', '/api/admin/create', { body: { email: 'n@y.com', password: 'aaaaaaaaaaaa1' }, headers: { authorization: AT } })).s === 201);
  ok('GET /api/admin/admin_1 لا يعيد password', !JSON.stringify((await call('GET', '/api/admin/admin_1', { headers: { authorization: AT } })).j).includes('password'));
  ok('توكن مستخدم لا يصلح كأدمن', (await call('GET', '/api/admin/verify', { headers: { authorization: 'Bearer ' + userTok('admin_1') } })).s === 401);

  console.log('\n[5] collections');
  ok('قائمة admins بدون هوية → 403', (await call('GET', '/api/collections/admins')).s === 403);
  ok('قائمة users بدون هوية → 403', (await call('GET', '/api/collections/users')).s === 403);
  ok('DELETE users/u2 بدون هوية → 403', (await call('DELETE', '/api/collections/users/u2')).s === 403);
  ok('DELETE (لوحة قديمة) → soft', (await call('DELETE', '/api/collections/trips/trip_u1', { headers: { origin: 'https://dash.example' } })).s === 200
    && (await models.Trip.collection.findOne({ _id: 'trip_u1' })).isDeleted === true);
  ok('كتابة admins بدون JWT → 401', (await call('POST', '/api/collections/admins', { body: { id: 'evil', email: 'e@e.com', password: 'x' }, headers: { origin: 'https://dash.example' } })).s === 401);
  await call('POST', '/api/collections/users', { body: { uid: 'u2', isApproved: true, userType: 'driver', isBanned: false, name: 'changed' } });
  const u2 = await models.User.collection.findOne({ _id: 'u2' });
  ok('isApproved لا يُرفع من العميل لكن الحقول العادية تُحدَّث', u2.isApproved !== true && u2.name === 'changed', u2);

  console.log('\n[6] NoSQL injection / mass-assignment');
  ok('redeem بكائن {$ne} → 400', (await call('POST', '/api/vouchers/redeem', { body: { code: { $ne: null }, userId: 'u2' } })).s === 400);
  const before = (await models.User.collection.findOne({ _id: 'u2' })).balance;
  await call('PATCH', '/api/users/u2', { body: { isApproved: true, isBanned: false, balance: before + 500 } });
  const after = await models.User.collection.findOne({ _id: 'u2' });
  ok('PATCH: isApproved مرفوض', after.isApproved !== true, after.isApproved);
  const audit = await models.AdminAction.collection.findOne({ type: 'client_balance_write', Id: 'u2' });
  ok('تغيير الرصيد من العميل سُجّل للتدقيق', !!audit);
  ok('query بـ $where مرفوض', (await call('POST', '/api/collections/users/query', { body: { filters: { $where: 'sleep(1000)' } }, headers: { origin: 'https://dash.example' } })).s === 400);

  console.log('\n[7] الدفع (Double-spend)');
  const reqPay = () => call('POST', '/api/trips/trip1/process-payment', { body: { receivedAmount: 5000, paymentMethod: 'wallet' } });
  const rb = (await models.User.collection.findOne({ _id: 'u2' })).balance;
  const results = await Promise.all([reqPay(), reqPay(), reqPay(), reqPay()]);
  const rAfter = await models.User.collection.findOne({ _id: 'u2' });
  const t1 = await models.Trip.collection.findOne({ _id: 'trip1' });
  console.log('     statuses:', results.map((r) => r.s).join(','), '| rider', rb, '→', rAfter.balance, '| trip', t1.paymentStatus);
  ok('الرحلة دُفعت مرة واحدة', t1.paymentStatus === 'paid');
  ok('الراكب خُصم مرة واحدة فقط (5000)', rb - rAfter.balance === 5000, rb - rAfter.balance);
  ok('فكة غير منطقية → 400', (await call('POST', '/api/trips/trip1/process-payment', { body: { receivedAmount: 99999999 } })).s === 400);

  console.log('\n[7c] الدفع: إعادة محاولة بعد انقطاع (idempotent) + أعداد صحيحة');
  const staleAt = new Date(Date.now() - 600000);
  await models.User.collection.insertMany([
    // الراكب u3 اتخصم فعلاً (علامة paidTrips موجودة) والسائق لم يُضف له شيء = انقطاع في المنتصف
    { _id: 'u3', uid: 'u3', userType: 'rider', name: 'R3', balance: 15000, paidTrips: ['trip2'], isDeleted: false, createdAt: now },
    { _id: 'd2', uid: 'd2', userType: 'driver', name: 'D2', balance: 0, isDeleted: false, createdAt: now },
    { _id: 'u4', uid: 'u4', userType: 'rider', name: 'R4', balance: 0, isDeleted: false, createdAt: now },
    { _id: 'd3', uid: 'd3', userType: 'driver', name: 'D3', balance: 0, isDeleted: false, createdAt: now },
  ]);
  await models.Trip.collection.insertOne({ _id: 'trip2', tripCode: 'trip2', riderId: 'u3', driverId: 'd2', status: 'in_progress', fare: 5000, originalFare: 5000, discountAmount: 0, paymentMethod: 'wallet', paymentStatus: 'pending',
    paymentLock: true, paymentLockAt: staleAt, paymentState: 'applying',
    paymentPlan: { riderDelta: -5000, driverDelta: 4500, received: 0, driverGets: 4500, transactions: [], paymentDetails: { trueOriginalFare: 5000, fareAfterDiscount: 5000, finalFare: 5000, discountAmount: 0, commissionAmount: 500, changeAmount: 0, isCommissionExempt: false } },
    isDeleted: false, createdAt: now });
  const rp = await call('POST', '/api/trips/trip2/process-payment', { body: { receivedAmount: 0 } });
  const u3 = await models.User.collection.findOne({ _id: 'u3' });
  const d2 = await models.User.collection.findOne({ _id: 'd2' });
  const t2 = await models.Trip.collection.findOne({ _id: 'trip2' });
  ok('استئناف الدفع → 200', rp.s === 200, rp);
  ok('الراكب لم يُخصم مرة ثانية (15000)', u3.balance === 15000, u3.balance);
  ok('السائق استلم الطرف الناقص مرة واحدة (4500)', d2.balance === 4500, d2.balance);
  ok('الرحلة paid + state=done + القفل مفكوك', t2.paymentStatus === 'paid' && t2.paymentState === 'done' && t2.paymentLock === false, t2);
  await call('POST', '/api/trips/trip2/process-payment', { body: { receivedAmount: 0 } });
  ok('تكرار الطلب بعد الدفع لا يغيّر الأرصدة', (await models.User.collection.findOne({ _id: 'd2' })).balance === 4500);
  ok('receivedAmount نصي → 400', (await call('POST', '/api/trips/trip2/process-payment', { body: { receivedAmount: 'abc' } })).s === 400);

  await models.Trip.collection.insertOne({ _id: 'trip3', tripCode: 'trip3', riderId: 'u4', driverId: 'd3', status: 'in_progress', fare: 2999.6, originalFare: 2999.6, discountAmount: 0, paymentMethod: 'cash', paymentStatus: 'pending', isDeleted: false, createdAt: now });
  const rc = await call('POST', '/api/trips/trip3/process-payment', { body: { receivedAmount: 5000.4 } });
  const u4 = await models.User.collection.findOne({ _id: 'u4' });
  const d3 = await models.User.collection.findOne({ _id: 'd3' });
  ok('كاش + فكة → 200', rc.s === 200, rc);
  ok('أرصدة أعداد صحيحة (راكب +2000 / سائق -2500)', u4.balance === 2000 && d3.balance === -2500 && Number.isInteger(u4.balance) && Number.isInteger(d3.balance), [u4.balance, d3.balance]);
  ok('علامة paidTrips مخزّنة (idempotency) ومخفية من الـ API', (u4.paidTrips || []).includes('trip3') && !JSON.stringify((await call('GET', '/api/users/u4', { headers: { authorization: 'Bearer ' + userTok('u4') } })).j).includes('paidTrips'));
  ok('سجل المعاملات بمعرّف حتمي (بلا تكرار)', (await models.Transaction.collection.countDocuments({ tripId: 'trip3' })) === 3 && !!(await models.Transaction.collection.findOne({ _id: 'txn_trip3_0' })));

  console.log('\n[7b] سحب الأموال (approve مرتين)');
  await models.WithdrawalRequest.collection.insertOne({ _id: 'w1', userId: 'd1', amount: 100, status: 'pending' });
  await models.User.collection.updateOne({ _id: 'd1' }, { $set: { balance: 1000 } });
  const ap = await Promise.all([1, 2, 3].map(() => call('PATCH', '/api/withdrawals/w1/approve', { body: {}, headers: { authorization: AT } })));
  ok('موافقة واحدة فقط (200) والباقي 409', ap.filter((x) => x.s === 200).length === 1 && ap.filter((x) => x.s === 409).length === 2, ap.map((x) => x.s));
  ok('خُصم مرة واحدة', (await models.User.collection.findOne({ _id: 'd1' })).balance === 900);

  console.log('\n[8] رفع الملفات / Path Traversal');
  const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
  const up = await call('POST', '/api/upload/image', { headers: { authorization: AT }, body: { image: png, fileName: '../../pwn.jpg', folder: '../..' } });
  ok('folder خبيث → يُحوَّل إلى general أو يُرفض', up.s === 200 ? up.j.folder === 'general' : up.s === 400, up);
  ok('لا ملف خارج uploads', !fs.existsSync(path.resolve(ROOT, '..', 'pwn.jpg')) && !fs.existsSync(path.resolve(ROOT, 'pwn.jpg')));
  ok('امتداد .html مرفوض', (await call('POST', '/api/upload/image', { headers: { authorization: AT }, body: { image: png, fileName: 'x.html', folder: 'a' } })).s === 400);
  ok('رفع بدون أدمن → 401', (await call('POST', '/api/upload/image', { body: { image: png, fileName: 'a.png', folder: 'a' } })).s === 401);
  const tr = await fetch(BASE + '/uploads/sticker_videos/..%2F..%2Fpackage.json', { headers: H() });
  ok('sticker_videos traversal → 400/404 وليس محتوى الملف', tr.status !== 200, tr.status);

  console.log('\n[9] طبقة النموذج (Soft Delete)');
  const thrown = async (fn) => { try { await fn(); return false; } catch (e) { return /HARD_DELETE_FORBIDDEN|EMPTY_FILTER/.test(e.message); } };
  ok('Trip.deleteMany({}) ممنوع', await thrown(() => models.Trip.deleteMany({})));
  ok('User.deleteOne ممنوع', await thrown(() => models.User.deleteOne({ uid: 'u2' })));
  ok('Transaction.findByIdAndDelete ممنوع', await thrown(() => models.Transaction.findByIdAndDelete('x')));
  ok('updateMany({}) ممنوع', await thrown(() => models.Rating.updateMany({}, { $set: { a: 1 } })));

  console.log('\n[10] Rate limit تسجيل دخول الأدمن');
  let last = 0; for (let i = 0; i < 7; i++) last = (await call('POST', '/api/admin/login', { body: { email: 'rl@test.com', password: 'wrong-password-1' } })).s;
  ok('بعد 5 محاولات فاشلة → 429', last === 429, last);

  console.log('\n[10b] لوحة الويب القديمة: نفس الدومين + توكن قديم + حدود المعدّل');
  const stale = jwt.sign({ uid: 'admin_1', email: 'boss@test.com', role: 'admin' }, env.JWT_SECRET, { expiresIn: '1h' }); // شكل التوكن قبل الـ refactor
  ok('Sec-Fetch-Site: same-origin + مفتاح → 200', (await call('GET', '/api/users', { headers: { 'sec-fetch-site': 'same-origin' } })).s === 200);
  ok('Referer + مفتاح → 200', (await call('GET', '/api/users', { headers: { referer: 'https://dash.example/#/home' } })).s === 200);
  ok('trip-chats من لوحة same-origin ليس 401', (await call('GET', '/api/admin/trip-chats', { headers: { 'sec-fetch-site': 'same-origin' } })).s !== 401);
  ok('توكن أدمن قديم + Origin → 200 (لا يكسر اللوحة)', (await call('GET', '/api/users', { headers: { origin: 'https://dash.example', authorization: 'Bearer ' + stale } })).s === 200);
  ok('توكن قديم بدون متصفح (موبايل) → 401', (await call('GET', '/api/users', { headers: { authorization: 'Bearer ' + stale } })).s === 401);
  ok('create admin يبقى صارماً حتى مع Origin', (await call('POST', '/api/admin/create', { headers: { origin: 'https://dash.example' }, body: { email: 'x@y.com', password: 'LongEnough-Pass1' } })).s === 401);
  let adminMax = 0; for (let i = 0; i < 90; i++) { if ((await call('GET', '/api/collections/trips?limit=1', { headers: { origin: 'https://dash.example' } })).s === 429) adminMax++; }
  ok('اللوحة: 90 قراءة جماعية/دقيقة بلا 429', adminMax === 0, adminMax);
  let appLimited = 0; for (let i = 0; i < 45; i++) { if ((await call('GET', '/api/collections/adminnotifications')).s === 429) appLimited++; }
  ok('تطبيق (بدون Origin) ما زال محدوداً بالقراءات الجماعية', appLimited > 0, appLimited);

  srv.p.kill();
  console.log('\n[11] ADMIN_LEGACY_MODE=off');
  srv = await startServer({ ADMIN_LEGACY_MODE: 'off' });
  ok('Origin + مفتاح → 401', (await call('GET', '/api/users', { headers: { origin: 'https://dash.example' } })).s === 401);
  const adm2 = await call('POST', '/api/admin/login', { body: { email: 'boss@test.com', password: 'CorrectHorse-Battery9' } });
  ok('Admin JWT → 200', (await call('GET', '/api/users', { headers: { authorization: 'Bearer ' + adm2.j.token } })).s === 200);
  srv.p.kill();

  console.log('\n[11b] WALLET_ENFORCE_BALANCE=1 (رصيد غير كافٍ)');
  srv = await startServer({ WALLET_ENFORCE_BALANCE: '1' });
  await models.User.collection.insertMany([
    { _id: 'u5', uid: 'u5', userType: 'rider', name: 'R5', balance: 1000, isDeleted: false, createdAt: now },
    { _id: 'd4', uid: 'd4', userType: 'driver', name: 'D4', balance: 0, isDeleted: false, createdAt: now },
  ]);
  await models.Trip.collection.insertOne({ _id: 'trip4', tripCode: 'trip4', riderId: 'u5', driverId: 'd4', status: 'in_progress', fare: 8000, originalFare: 8000, discountAmount: 0, paymentMethod: 'wallet', paymentStatus: 'pending', isDeleted: false, createdAt: now });
  const ins = await call('POST', '/api/trips/trip4/process-payment', { body: { receivedAmount: 0 } });
  const t4 = await models.Trip.collection.findOne({ _id: 'trip4' });
  ok('رصيد غير كافٍ → 409 INSUFFICIENT_BALANCE', ins.s === 409 && ins.j && ins.j.code === 'INSUFFICIENT_BALANCE', ins);
  ok('لا أرصدة تحرّكت ولا خطة/قفل عالق', (await models.User.collection.findOne({ _id: 'u5' })).balance === 1000 && (await models.User.collection.findOne({ _id: 'd4' })).balance === 0 && t4.paymentLock === false && !t4.paymentPlan && t4.paymentStatus !== 'paid', t4);
  await models.User.collection.updateOne({ _id: 'u5' }, { $set: { balance: 9000 } });
  const ok2 = await call('POST', '/api/trips/trip4/process-payment', { body: { receivedAmount: 0 } });
  ok('بعد الشحن → 200 والخصم 8000 مرة واحدة', ok2.s === 200 && (await models.User.collection.findOne({ _id: 'u5' })).balance === 1000, ok2);
  srv.p.kill();

  console.log('\n[12] AUTH_MODE=enforce');
  srv = await startServer({ AUTH_MODE: 'enforce' });
  ok('طلب مستخدم بدون توكن → 401', (await call('GET', '/api/users/u2')).s === 401);
  ok('مستخدم يقرأ نفسه → 200', (await call('GET', '/api/users/u2', { headers: { authorization: 'Bearer ' + userTok('u2') } })).s === 200);
  ok('PATCH حساب غيرك → 403', (await call('PATCH', '/api/users/d1', { body: { name: 'hack' }, headers: { authorization: 'Bearer ' + userTok('u2') } })).s === 403);
  ok('عملية على رحلة غيرك → 403', (await call('PATCH', '/api/trips/trip1/status', { body: { status: 'cancelled' }, headers: { authorization: 'Bearer ' + userTok('u2' === 'x' ? 'x' : 'stranger') } })).s === 403);
  srv.p.kill();

  console.log(`\n══ النتيجة: ${pass} نجح / ${fail} فشل ══`);
  fs.unlinkSync(path.join(ROOT, 'firebase-service-account.json'));
  if (process.env.TEST_MONGO_URI) { await mongoose.connection.dropDatabase(); }
  await mongoose.disconnect(); if (mongod) await mongod.stop();
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.error('TEST HARNESS ERROR:', e); process.exit(2); });
