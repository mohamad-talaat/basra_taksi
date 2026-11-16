'use strict';
/**
 * scripts/auth_1_5_test.js - Batch 1.5 (BOLA / authorization sweep) against the REAL handlers with in-memory fakes
 * (no DB, no network):  node scripts/auth_1_5_test.js
 */
process.env.JWT_SECRET = 'a'.repeat(48); process.env.API_SECRET = 'k'; process.env.NODE_ENV = 'test';
const assert = require('assert');
const jwt = require('jsonwebtoken');

let pass = 0;
const t = async (name, fn) => {
    try { await fn(); pass++; console.log('  \u2705', name); }
    catch (e) { console.log('  \u274c', name, '->', e.stack.split('\n').slice(0, 3).join(' | ')); process.exitCode = 1; }
};
const quiet = () => { if (process.env.DEBUG_TEST) return () => {}; const o = { w: console.warn, l: console.log, e: console.error }; console.warn = console.log = console.error = () => {}; return () => Object.assign(console, { warn: o.w, log: o.l, error: o.e }); };
const chain = (fn) => { const p = Promise.resolve().then(fn); p.select = p.lean = p.setOptions = p.limit = p.sort = () => p; return p; };
const mkRes = () => { const r = { s: 200, j: null, status(s) { r.s = s; return r; }, json(j) { r.j = j; return r; } }; return r; };
const lastHandler = (router, path, method) => {
    const l = router.stack.find((x) => x.route && x.route.path === path && x.route.methods[method]);
    return l.route.stack[l.route.stack.length - 1].handle;
};

(async () => {
    const models = require('./../models');
    const { signUserToken } = require('../middleware/auth_middleware');

    /* ───────────── auth_routes: /refresh + /fcm ───────────── */
    console.log('\n[auth_routes]');
    const authRouter = require('../auth_routes');
    const refresh = lastHandler(authRouter, '/refresh', 'post');
    const fcm = lastHandler(authRouter, '/fcm', 'patch');
    const bearer = (tok) => ({ headers: { authorization: `Bearer ${tok}` } });
    let users = {}; let lastUpdate = null;
    models.User.findOne = () => chain(() => users.u1 || null);
    models.User.updateOne = async (f, u) => { lastUpdate = { f, u }; return {}; };
    const call = async (h, req) => { const res = mkRes(); const q = quiet(); await h({ body: {}, ...req }, res); q(); return res; };
    const good = signUserToken({ uid: 'u1', userType: 'rider', email: 'a@b.c' });

    await t('refresh: no token -> 401 "No token"', async () => { const r = await call(refresh, { headers: {} }); assert.strictEqual(r.s, 401); assert.strictEqual(r.j.error, 'No token'); });
    await t('refresh: admin-typed token (even with the right secret) is rejected', async () => {
        const adm = jwt.sign({ uid: 'u1', typ: 'admin', role: 'admin' }, process.env.JWT_SECRET, { algorithm: 'HS256' });
        const r = await call(refresh, bearer(adm)); assert.strictEqual(r.s, 401);
    });
    await t('refresh: non-HS256 token rejected (algorithm pinned)', async () => {
        const hs512 = jwt.sign({ uid: 'u1' }, process.env.JWT_SECRET, { algorithm: 'HS512' });
        const r = await call(refresh, bearer(hs512)); assert.strictEqual(r.s, 401);
    });
    await t('refresh: valid user token -> new token', async () => {
        users = { u1: { uid: 'u1', userType: 'rider', email: 'a@b.c' } };
        const r = await call(refresh, bearer(good)); assert.strictEqual(r.s, 200); assert.ok(r.j.token);
    });
    await t('refresh: banned / blocked / soft-deleted account -> 403', async () => {
        for (const flag of ['isBanned', 'isBlocked', 'isDeleted']) {
            users = { u1: { uid: 'u1', [flag]: true } };
            const r = await call(refresh, bearer(good)); assert.strictEqual(r.s, 403, flag);
        }
    });
    await t('fcm: object fcmToken (NoSQL-style) rejected, string token stored for the JWT owner only', async () => {
        const bad = await call(fcm, { ...bearer(good), body: { fcmToken: { $ne: null } } });
        assert.strictEqual(bad.s, 400);
        const ok = await call(fcm, { ...bearer(good), body: { fcmToken: 'tok123', uid: 'victim' } });
        assert.strictEqual(ok.s, 200); assert.strictEqual(lastUpdate.f.uid, 'u1'); assert.strictEqual(lastUpdate.u.$set.fcmToken, 'tok123');
        assert.deepStrictEqual(lastUpdate.f.isDeleted, { $ne: true });
    });
    await t('fcm: no / forged token -> 401', async () => {
        assert.strictEqual((await call(fcm, { headers: {}, body: { fcmToken: 'x' } })).s, 401);
        assert.strictEqual((await call(fcm, { ...bearer('garbage'), body: { fcmToken: 'x' } })).s, 401);
    });

    /* ───────────── ratings_detail_routes guards ───────────── */
    console.log('\n[ratings_detail guards]');
    const routes = {};
    const { requireSelfOrAdmin } = require('../middleware/auth_middleware');
    require('../routes/ratings_detail_routes')({ app: { get: (p, ...h) => { routes[p] = h; } }, models, mongoose: {}, requireSelfOrAdmin });
    const guard = routes['/api/ratings/unified/:userId'][0];
    const runGuard = (g, req) => { const res = mkRes(); let nexted = false; const q = quiet(); g({ headers: {}, originalUrl: '/x', ip: '1.1.1.1', ...req }, res, () => { nexted = true; }); q(); return { res, nexted }; };
    await t('both rating routes carry a self-or-admin guard before the handler', () => {
        assert.strictEqual(routes['/api/ratings/unified/:userId'].length, 2);
        assert.strictEqual(routes['/api/captain/ratings/breakdown/:driverId'].length, 2);
    });
    await t('enforce: other user -> 403, self -> next, admin -> next, anonymous -> 401', () => {
        process.env.AUTH_MODE = 'enforce';
        const o = runGuard(guard, { params: { userId: 'u1' }, user: { uid: 'u2' } });
        const s = runGuard(guard, { params: { userId: 'u1' }, user: { uid: 'u1' } });
        const a = runGuard(guard, { params: { userId: 'u1' }, admin: { uid: 'a' } });
        const n = runGuard(guard, { params: { userId: 'u1' } });
        delete process.env.AUTH_MODE;
        assert.strictEqual(o.res.s, 403); assert.ok(!o.nexted); assert.ok(s.nexted); assert.ok(a.nexted); assert.strictEqual(n.res.s, 401);
    });
    await t('monitor (default): legacy clients still pass (logged only)', () => {
        const o = runGuard(guard, { params: { userId: 'u1' }, user: { uid: 'u2' } });
        const n = runGuard(guard, { params: { userId: 'u1' } });
        assert.ok(o.nexted); assert.ok(n.nexted);
    });

    /* ───────────── collections_routes ───────────── */
    console.log('\n[collections]');
    const cr = require('../collections_routes');
    const post = lastHandler(cr, '/:collection', 'post');
    const patch = lastHandler(cr, '/:collection/:docId', 'patch');
    const query = lastHandler(cr, '/:collection/query', 'post');
    const getDoc = lastHandler(cr, '/:collection/:docId', 'get');
    const W = models.WithdrawalRequest;
    let saved = null; let store = null;
    W.findOne = () => chain(() => store);
    W.findOneAndUpdate = (f, u) => chain(() => { saved = u.$set; return { ...u.$set }; });
    models.TripChatMessage.findOne = () => chain(() => null);
    models.TripChatMessage.findOneAndUpdate = (f, u) => chain(() => { saved = u.$set; return {}; });
    models.Transaction.findOne = () => chain(() => null);
    models.Transaction.findOneAndUpdate = (f, u) => chain(() => { saved = u.$set; return {}; });
    const reqBase = (o) => ({ params: {}, body: {}, query: {}, headers: {}, originalUrl: '/api/collections/x', ip: '1.1.1.1', user: { uid: 'u1' }, ...o });
    const run = async (h, o) => { saved = null; const res = mkRes(); const q = quiet(); await h(reqBase(o), res); q(); return res; };

    await t('withdrawal create: status forced pending, amount integer, client status ignored', async () => {
        store = null;
        const r = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w1', userId: 'u1', amount: 5000.7, status: 'completed' } });
        assert.strictEqual(r.s, 200); assert.strictEqual(saved.amount, 5001); assert.strictEqual(saved.status, 'pending');
    });
    await t('withdrawal create: non-positive / garbage amount -> 400', async () => {
        store = null;
        for (const amount of [0, -5, 'abc']) {
            const r = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w1', userId: 'u1', amount } });
            assert.strictEqual(r.s, 400, String(amount));
        }
    });
    await t('pending withdrawal re-POSTed by the client: amount/account/user are immutable', async () => {
        store = { _id: 'w1', userId: 'u1', amount: 5000, status: 'pending' };
        const r = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w1', userId: 'u2', amount: 999999, accountNumber: '0770', note: 'hi' } });
        assert.strictEqual(r.s, 200);
        assert.ok(!('amount' in saved) && !('userId' in saved) && !('accountNumber' in saved)); assert.strictEqual(saved.note, 'hi');
    });
    await t('processed withdrawal cannot be modified by the client (POST + PATCH) -> 409', async () => {
        store = { _id: 'w1', userId: 'u1', amount: 5000, status: 'completed' };
        const a = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w1', amount: 1 } });
        const b = await run(patch, { params: { collection: 'withdrawal_requests', docId: 'w1' }, body: { amount: 1 } });
        assert.strictEqual(a.s, 409); assert.strictEqual(b.s, 409); assert.strictEqual(saved, null);
    });
    await t('overdraft: logged only by default, 409 INSUFFICIENT_BALANCE with WITHDRAWAL_REQUIRE_BALANCE=1', async () => {
        store = null; models.User.findOne = () => chain(() => ({ balance: 1000 }));
        const a = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w2', userId: 'u1', amount: 5000 } });
        process.env.WITHDRAWAL_REQUIRE_BALANCE = '1';
        const b = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w3', userId: 'u1', amount: 5000 } });
        const c = await run(post, { params: { collection: 'withdrawal_requests' }, body: { id: 'w4', userId: 'u1', amount: 800 } });
        delete process.env.WITHDRAWAL_REQUIRE_BALANCE;
        assert.strictEqual(a.s, 200); assert.strictEqual(b.s, 409); assert.strictEqual(b.j.code, 'INSUFFICIENT_BALANCE'); assert.strictEqual(c.s, 200);
    });
    await t('chat collections via the generic CRUD: monitor logs, enforce -> 403 (POST + query + doc read)', async () => {
        const body = { id: 'm1', chatId: 'c1', senderType: 'rider', message: 'x' };
        const m = await run(post, { params: { collection: 'trip_chat_messages' }, body });
        process.env.AUTH_MODE = 'enforce';
        const e1 = await run(post, { params: { collection: 'trip_chat_messages' }, body });
        const e2 = await run(query, { params: { collection: 'trip_chat_messages' }, body: { filters: {} } });
        const e3 = await run(getDoc, { params: { collection: 'trip_chat_messages', docId: 'm1' } });
        delete process.env.AUTH_MODE;
        assert.strictEqual(m.s, 200); assert.strictEqual(e1.s, 403); assert.strictEqual(e2.s, 403); assert.strictEqual(e3.s, 403);
    });
    await t('forged server-only transaction types (commission, ...) blocked in enforce; ordinary types fine', async () => {
        const ok = await run(post, { params: { collection: 'transactions' }, body: { id: 'x1', userId: 'u1', type: 'topup', amount: 10 } });
        process.env.AUTH_MODE = 'enforce';
        const bad = await run(post, { params: { collection: 'transactions' }, body: { id: 'x2', userId: 'u1', type: 'commission', amount: -999999 } });
        const ok2 = await run(post, { params: { collection: 'transactions' }, body: { id: 'x3', userId: 'u1', type: 'zaincash_topup', amount: 10 } });
        delete process.env.AUTH_MODE;
        assert.strictEqual(ok.s, 200); assert.strictEqual(bad.s, 403); assert.strictEqual(ok2.s, 200);
    });
    await t('admin notifications: non-admin query is scoped to non-withdrawal_request; doc read of one is 404', async () => {
        let seen = null;
        models.AdminNotification.find = (q) => { seen = q; return chain(() => []); };
        await run(query, { params: { collection: 'adminnotifications' }, body: { filters: { type: 'x' } } });
        assert.ok(seen.$and && JSON.stringify(seen).includes('"$ne":"withdrawal_request"'), JSON.stringify(seen));
        models.AdminNotification.findById = () => chain(() => ({ _id: 'n1', type: 'withdrawal_request', userId: 'victim' }));
        models.AdminNotification.findOne = models.AdminNotification.findById;
        const r = await run(getDoc, { params: { collection: 'adminnotifications', docId: 'n1' } });
        assert.strictEqual(r.s, 404);
    });
    await t('CLIENT_BALANCE_WRITES=decrease_only: PATCH raise stripped, decrease kept (default audit keeps both)', async () => {
        models.User.findOne = () => chain(() => ({ uid: 'u1', balance: 1000 }));
        let upd = null; models.User.findOneAndUpdate = (f, u) => chain(() => { upd = u.$set; return { uid: 'u1' }; });
        await run(patch, { params: { collection: 'users', docId: 'u1' }, body: { balance: 5000, name: 'n' } });
        assert.strictEqual(upd.balance, 5000); // legacy default untouched
        process.env.CLIENT_BALANCE_WRITES = 'decrease_only';
        await run(patch, { params: { collection: 'users', docId: 'u1' }, body: { balance: 5000, name: 'n' } });
        const raised = { ...upd };
        await run(patch, { params: { collection: 'users', docId: 'u1' }, body: { balance: 400 } });
        const lowered = { ...upd };
        await run(patch, { params: { collection: 'users', docId: 'u1' }, body: { balance: 'NaN!' , name: 'z'} });
        const junk = { ...upd };
        delete process.env.CLIENT_BALANCE_WRITES;
        assert.ok(!('balance' in raised) && raised.name === 'n'); assert.strictEqual(lowered.balance, 400); assert.ok(!('balance' in junk));
    });

    console.log(`\n== ${pass} passed${process.exitCode ? ' - WITH FAILURES' : ''} ==`);
    await require('mongoose').disconnect().catch(() => {});
    setTimeout(() => process.exit(process.exitCode || 0), 100);
})();
