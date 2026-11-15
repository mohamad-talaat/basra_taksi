'use strict';
/**
 * scripts/accept_guard_test.js — Batch 1.3: the REAL POST /:id/accept handler against in-memory fakes (no DB/network).
 *   node scripts/accept_guard_test.js
 */
process.env.JWT_SECRET = 'a'.repeat(48); process.env.API_SECRET = 'k'; process.env.NODE_ENV = 'test';
const assert = require('assert');
const makeRouter = require('../tripRoutes');

const tick = () => new Promise((r) => setImmediate(r));
const isOp = (v) => v && typeof v === 'object' && !(v instanceof Date) && Object.keys(v).some((k) => k.startsWith('$'));
const val = (x) => (x instanceof Date ? x.getTime() : x);
function matches(doc, filter) {
    return Object.entries(filter).every(([k, c]) => {
        const v = doc[k];
        if (!isOp(c)) return val(v) === val(c);
        return Object.entries(c).every(([op, x]) => {
            if (op === '$ne') return val(v) !== val(x);
            if (op === '$in') return x.includes(v);
            if (op === '$gte') return v !== undefined && v !== null && val(v) >= val(x);
            throw new Error('unsupported op ' + op);
        });
    });
}
const q = (fn) => { const p = Promise.resolve().then(async () => { await tick(); return fn(); }); p.select = () => p; p.lean = () => p; p.sort = () => p; return p; };

function setup(trips, users) {
    const T = new Map(trips.map((t) => [t._id, { ...t }]));
    const wrap = (d) => d && Object.assign({ ...d }, { toObject() { return { ...this }; } });
    const Trip = {
        findOne: (f) => q(() => { const d = [...T.values()].find((x) => matches(x, f)); return d ? { ...d } : null; }),
        findOneAndUpdate: (f, u) => q(() => {
            const d = [...T.values()].find((x) => matches(x, f)); if (!d) return null;
            Object.assign(d, u.$set); return wrap(d);
        }),
        updateOne: (f, u) => q(() => {
            const d = [...T.values()].find((x) => matches(x, f)); if (!d) return { modifiedCount: 0 };
            Object.assign(d, u.$set || {}); for (const k of Object.keys(u.$unset || {})) delete d[k]; return { modifiedCount: 1 };
        }),
    };
    const U = new Map(users.map((u) => [u.uid, u]));
    const models = { Trip, User: { findOne: ({ uid }) => q(() => (U.get(uid) ? { ...U.get(uid) } : null)) } };
    const router = makeRouter(models, null, null, { sendToUser: () => Promise.resolve() });
    const handler = router.stack.filter((l) => l.route && l.route.path === '/:id/accept' && l.route.methods.post).pop().route.stack.pop().handle;
    const accept = async (tripId, driverId) => {
        let status = 200, json = null;
        const res = { status(s) { status = s; return this; }, json(j) { json = j; return this; } };
        await handler({ params: { id: tripId }, body: { driverId }, user: { uid: driverId }, ip: '127.0.0.1' }, res);
        return { s: status, j: json };
    };
    return { T, accept };
}
const pend = (id, o = {}) => ({ _id: id, riderId: 'r' + id, status: 'pending', ...o });
const drivers = ['d1', 'd2'].map((uid) => ({ uid, name: uid, phone: '07' }));
const hoursAgo = (h) => new Date(Date.now() - h * 3600 * 1000);

let pass = 0;
const t = async (n, fn) => { try { await fn(); pass++; console.log('  ✅', n); } catch (e) { console.log('  ❌', n, '→', e.stack.split('\n').slice(0, 3).join(' | ')); process.exitCode = 1; } };
const mute = () => { if (process.env.H_DEBUG) return () => {}; const o = { l: console.log, w: console.warn, e: console.error }; console.log = console.warn = console.error = () => {}; return () => Object.assign(console, { log: o.l, warn: o.w, error: o.e }); };

(async () => {
    await t('two drivers, same trip, concurrently → exactly one wins', async () => {
        const x = setup([pend('t1')], drivers); const un = mute();
        const [a, b] = await Promise.all([x.accept('t1', 'd1'), x.accept('t1', 'd2')]); un();
        assert.deepStrictEqual([a.s, b.s].filter((s) => s === 200).length, 1, JSON.stringify([a, b]));
        assert.strictEqual(x.T.get('t1').status, 'accepted');
    });
    await t('same driver, two different trips, concurrently → at most one trip stays accepted, loser back to pending', async () => {
        const x = setup([pend('t1'), pend('t2')], drivers); const un = mute();
        const rs = await Promise.all([x.accept('t1', 'd1'), x.accept('t2', 'd1')]); un();
        const accepted = [...x.T.values()].filter((tr) => tr.status === 'accepted');
        assert.ok(accepted.length <= 1, JSON.stringify([...x.T.values()]));
        assert.ok(rs.filter((r) => r.s === 200).length <= 1);
        for (const tr of x.T.values()) if (tr.status === 'pending') { assert.strictEqual(tr.driverId, undefined); assert.strictEqual(tr.acceptedAt, undefined); }
        for (const r of rs.filter((r) => r.s !== 200)) assert.strictEqual(r.j.code, 'DRIVER_BUSY');
    });
    await t('driver already on a live trip → 409 DRIVER_BUSY, new trip stays pending', async () => {
        for (const st of ['accepted', 'driver_arrived', 'in_progress']) {
            const x = setup([pend('t1'), { _id: 'busy', riderId: 'x', status: st, driverId: 'd1', acceptedAt: hoursAgo(0.5) }], drivers); const un = mute();
            const r = await x.accept('t1', 'd1'); un();
            assert.strictEqual(r.s, 409, st); assert.strictEqual(r.j.code, 'DRIVER_BUSY'); assert.strictEqual(x.T.get('t1').status, 'pending');
        }
    });
    await t('abandoned trip (accepted > 6h ago) does not block; completed/cancelled never block', async () => {
        const x = setup([pend('t1'), pend('t2'), { _id: 'old', riderId: 'x', status: 'accepted', driverId: 'd1', acceptedAt: hoursAgo(10) },
            { _id: 'done', riderId: 'x', status: 'completed', driverId: 'd1', acceptedAt: hoursAgo(0.1) }], drivers); const un = mute();
        const r = await x.accept('t1', 'd1'); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r)); assert.strictEqual(x.T.get('t1').driverId, 'd1');
    });
    await t('another driver\'s live trip does not block this driver; success response shape kept', async () => {
        const x = setup([pend('t1'), { _id: 'o', riderId: 'x', status: 'in_progress', driverId: 'd2', acceptedAt: hoursAgo(0.2) }], drivers); const un = mute();
        const r = await x.accept('t1', 'd1'); un();
        assert.strictEqual(r.s, 200); assert.strictEqual(r.j.success, true); assert.ok(r.j.trip && r.j.trip.driver === null || r.j.trip);
    });
    await t('DRIVER_BUSY_GUARD=0 → legacy behaviour (no guard)', async () => {
        process.env.DRIVER_BUSY_GUARD = '0';
        const x = setup([pend('t1'), { _id: 'busy', riderId: 'x', status: 'in_progress', driverId: 'd1', acceptedAt: hoursAgo(0.5) }], drivers); const un = mute();
        const r = await x.accept('t1', 'd1'); un(); delete process.env.DRIVER_BUSY_GUARD;
        assert.strictEqual(r.s, 200);
    });
    await t('taken trip / unknown driver → 400 with the same readable messages; internal errors are masked', async () => {
        const x = setup([pend('t1', { status: 'accepted', driverId: 'd2' })], drivers); const un = mute();
        const taken = await x.accept('t1', 'd1'); const nodrv = await x.accept('t1', 'ghost'); un();
        assert.strictEqual(taken.s, 400); assert.strictEqual(taken.j.error, 'Trip already taken by another driver');
        assert.strictEqual(nodrv.s, 400); assert.strictEqual(nodrv.j.error, 'Driver not found');
    });
    await t('in-memory lock is released after every request (a rejected duplicate must not strand or steal it)', async () => {
        const x = setup([pend('t1')], drivers); const un = mute();
        await Promise.all([x.accept('t1', 'd1'), x.accept('t1', 'd2'), x.accept('t1', 'd1')]);
        const again = await x.accept('t1', 'd2'); un();
        assert.notStrictEqual(again.j && again.j.error, 'Trip is being processed');
    });
    console.log(`\n══ ${pass} passed${process.exitCode ? ' — WITH FAILURES' : ''} ══`);
})();
