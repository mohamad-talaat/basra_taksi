'use strict';
/**
 * scripts/payment_route_test.js — runs the REAL processTripPayment handler against in-memory fakes (no DB, no network).
 *   node scripts/payment_route_test.js
 */
process.env.JWT_SECRET = 'a'.repeat(48); process.env.API_SECRET = 'k'; process.env.NODE_ENV = 'test';
const assert = require('assert');
const makeRouter = require('../tripRoutes');

const plain = (o) => JSON.parse(JSON.stringify(o));
const chain = (fn) => { const p = Promise.resolve().then(fn); p.select = () => p; p.lean = () => p; return p; };

function setup({ users, trips, failSaveOnce = false }) {
    const U = new Map(users.map((u) => [u.uid, { paidTrips: [], ...u }]));
    const T = new Map(trips.map((t) => [t._id, plain(t)]));
    const log = { txn: [], wt: [], usage: [] };
    let saveFails = failSaveOnce ? 1 : 0;
    const wrap = (d) => d && Object.assign(plain(d), {
        get(k) { return this[k]; },
        set(o) { Object.assign(this, o); this.__mod = { ...(this.__mod || {}), ...o }; },
        markModified() {},
        async save() { if (saveFails > 0) { saveFails--; throw new Error('save boom'); } Object.assign(T.get(this._id), plain(this.__mod || {})); this.__mod = {}; },
    });
    const Trip = {
        findOne: async ({ _id }) => wrap(T.get(_id)),
        findOneAndUpdate: (f, u) => chain(() => {
            const d = T.get(f._id); if (!d || d.paymentStatus === 'paid') return null;
            const lockOk = d.paymentLock !== true || (d.paymentLockAt && new Date(d.paymentLockAt) < f.$or[1].paymentLockAt.$lt);
            if (!lockOk) return null;
            Object.assign(d, u.$set); return wrap(d);
        }),
        updateOne: async (f, u) => {
            const d = T.get(f._id); if (!d) return { modifiedCount: 0 };
            if (f.paymentPlan && f.paymentPlan.$exists === false && d.paymentPlan) return { modifiedCount: 0 };
            if (f.paymentStatus && f.paymentStatus.$ne && d.paymentStatus === f.paymentStatus.$ne) return { modifiedCount: 0 };
            Object.assign(d, u.$set || {}); for (const k of Object.keys(u.$unset || {})) delete d[k];
            return { modifiedCount: 1 };
        },
        findById: (id) => chain(() => plain(T.get(id))),
    };
    const User = {
        findOne: (f) => chain(() => { const d = U.get(f.uid); return d ? { ...d, paidTrips: [...d.paidTrips] } : null; }),
        findOneAndUpdate: (f, u) => chain(() => {
            const d = U.get(f.uid); if (!d) return null;
            if (d.paidTrips.includes(f.paidTrips.$ne)) return null;
            if (f.balance && !(d.balance >= f.balance.$gte)) return null;
            d.balance += u.$inc.balance; d.paidTrips = [...d.paidTrips, ...u.$push.paidTrips.$each].slice(u.$push.paidTrips.$slice);
            return { balance: d.balance };
        }),
    };
    const models = {
        Trip, User,
        AppSettings: { findOne: () => chain(() => null) },
        Transaction: { insertMany: async (docs) => { for (const d of docs) { if (log.txn.some((x) => x._id === d._id)) { const e = new Error('dup'); e.code = 11000; throw e; } log.txn.push(d); } } },
        WalletTransaction: { insertMany: async (docs) => { for (const d of docs) { if (log.wt.some((x) => x._id === d._id)) { const e = new Error('dup'); e.code = 11000; throw e; } log.wt.push(d); } } },
        DiscountCodeUsage: {
            findOne: (f) => chain(() => log.usage.find((x) => x.tripId === f.tripId && x.codeId === f.codeId && x.userId === f.userId) || null),
            create: async (d) => { if (log.usage.some((x) => x._id === d._id)) { const e = new Error('dup'); e.code = 11000; throw e; } log.usage.push(d); },
        },
        DiscountCode: { findOneAndUpdate: async () => { log.inc = (log.inc || 0) + 1; } },
    };
    const router = makeRouter(models, null, null, null);
    const layer = router.stack.filter((l) => l.route && l.route.path === '/:tripId/process-payment').pop(); // module-level router is shared: take the latest registration
    const handler = layer.route.stack[layer.route.stack.length - 1].handle;
    const pay = async (tripId, body = {}, user = { uid: 'd' }) => {
        let status = 200, json = null;
        const res = { status(s) { status = s; return this; }, json(j) { json = j; return this; } };
        await handler({ params: { tripId }, body, user, ip: '127.0.0.1' }, res);
        return { s: status, j: json };
    };
    return { U, T, log, pay };
}
const wallet = (o = {}) => ({ _id: 't1', riderId: 'r', driverId: 'd', status: 'in_progress', fare: 5000, originalFare: 5000, discountAmount: 0, paymentMethod: 'wallet', paymentStatus: 'pending', ...o });
let pass = 0;
const t = async (n, fn) => { try { await fn(); pass++; console.log('  ✅', n); } catch (e) { console.log('  ❌', n, '→', e.stack.split('\n').slice(0, 3).join(' | ')); process.exitCode = 1; } };
const mute = () => { if (process.env.H_DEBUG) return () => {}; const o = { l: console.log, w: console.warn, e: console.error }; console.log = console.warn = console.error = () => {}; return () => Object.assign(console, { log: o.l, warn: o.w, error: o.e }); };

(async () => {
    await t('wallet payment: rider -5000, driver +4500 (commission 500), trip paid, plan kept', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet()] });
        const un = mute(); const r = await x.pay('t1', { receivedAmount: 0 }); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r));
        assert.strictEqual(x.U.get('r').balance, 15000); assert.strictEqual(x.U.get('d').balance, 4500);
        const tr = x.T.get('t1'); assert.strictEqual(tr.paymentStatus, 'paid'); assert.strictEqual(tr.paymentState, 'done'); assert.strictEqual(tr.paymentLock, false); assert.ok(tr.paymentPlan);
        assert.strictEqual(x.log.txn.length, 3);
    });
    await t('4 concurrent payments → debited once', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet()] });
        const un = mute(); const rs = await Promise.all([1, 2, 3, 4].map(() => x.pay('t1'))); un();
        assert.strictEqual(x.U.get('r').balance, 15000, rs.map((r) => r.s).join());
        assert.strictEqual(x.U.get('d').balance, 4500);
    });
    await t('resume stored plan after crash (rider already debited) → no double debit', async () => {
        const x = setup({
            users: [{ uid: 'r', balance: 15000, paidTrips: ['t1'] }, { uid: 'd', balance: 0 }],
            trips: [wallet({ paymentLock: true, paymentLockAt: new Date(Date.now() - 600000).toISOString(), paymentState: 'applying',
                paymentPlan: { riderDelta: -5000, driverDelta: 4500, received: 0, driverGets: 4500, transactions: [], paymentDetails: { discountAmount: 0, changeAmount: 0, commissionAmount: 500 } } })],
        });
        const un = mute(); const r = await x.pay('t1'); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r));
        assert.strictEqual(x.U.get('r').balance, 15000); assert.strictEqual(x.U.get('d').balance, 4500);
        assert.strictEqual(x.T.get('t1').paymentStatus, 'paid');
    });
    await t('trip.save() fails after balances applied → 500, lock released, retry completes without double charge', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet()], failSaveOnce: true });
        const un = mute(); const r1 = await x.pay('t1'); const mid = { r: x.U.get('r').balance, d: x.U.get('d').balance, lock: x.T.get('t1').paymentLock };
        const r2 = await x.pay('t1'); un();
        assert.strictEqual(r1.s, 500); assert.strictEqual(r1.j.error.includes('boom'), false, 'internal error text must not leak');
        assert.deepStrictEqual(mid, { r: 15000, d: 4500, lock: false });
        assert.strictEqual(r2.s, 200, JSON.stringify(r2));
        assert.strictEqual(x.U.get('r').balance, 15000); assert.strictEqual(x.U.get('d').balance, 4500);
        assert.strictEqual(x.T.get('t1').paymentStatus, 'paid');
    });
    await t('cash + change with fractional inputs → integers, rider +2000 / driver -2500, txn ids deterministic', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 0 }, { uid: 'd', balance: 0 }], trips: [wallet({ paymentMethod: 'cash', fare: 2999.6, originalFare: 2999.6 })] });
        const un = mute(); const r = await x.pay('t1', { receivedAmount: 5000.4 }); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r));
        assert.strictEqual(x.U.get('r').balance, 2000); assert.strictEqual(x.U.get('d').balance, -2500);
        assert.deepStrictEqual(x.log.txn.map((d) => d._id), ['txn_t1_0', 'txn_t1_1', 'txn_t1_2']);
    });
    await t('coupon consumed once even if payment is replayed (deterministic usage id)', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet({ discountCodeId: 'c1', discountCode: 'X', discountAmount: 500, fare: 4500 })] });
        const un = mute(); await x.pay('t1'); x.T.get('t1').paymentStatus = 'pending'; x.T.get('t1').paymentLock = false; await x.pay('t1'); un();
        assert.strictEqual(x.log.usage.length, 1); assert.strictEqual(x.log.inc, 1);
    });
    await t('1.5 coupon already consumed by /apply (usage row for this trip) -> payment does NOT consume it again', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet({ discountCodeId: 'c1', discountCode: 'X', discountAmount: 500, fare: 4500 })] });
        x.log.usage.push({ _id: 'dcu_c1_r_1', userId: 'r', codeId: 'c1', code: 'X', tripId: 't1', discountAmount: 500 }); // what POST /apply writes
        const un = mute(); const r = await x.pay('t1'); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r));
        assert.strictEqual(x.log.usage.length, 1, 'no dcu_pay_ row'); assert.ok(!x.log.inc, 'currentUses must not be incremented twice');
        assert.strictEqual(x.T.get('t1').paymentStatus, 'paid');
    });
    await t('1.5 coupon with usage of ANOTHER trip/user is still consumed by the payment (no /apply for this trip)', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet({ discountCodeId: 'c1', discountCode: 'X', discountAmount: 500, fare: 4500 })] });
        x.log.usage.push({ _id: 'dcu_c1_r_1', userId: 'r', codeId: 'c1', code: 'X', tripId: 'OTHER', discountAmount: 500 });
        const un = mute(); await x.pay('t1'); un();
        assert.strictEqual(x.log.usage.length, 2); assert.strictEqual(x.log.inc, 1);
    });
    await t('WALLET_ENFORCE_BALANCE=1: insufficient → 409 INSUFFICIENT_BALANCE, nothing moved, plan/lock cleared', async () => {
        process.env.WALLET_ENFORCE_BALANCE = '1';
        const x = setup({ users: [{ uid: 'r', balance: 1000 }, { uid: 'd', balance: 0 }], trips: [wallet({ fare: 8000, originalFare: 8000 })] });
        const un = mute(); const r = await x.pay('t1'); un();
        delete process.env.WALLET_ENFORCE_BALANCE;
        assert.strictEqual(r.s, 409); assert.strictEqual(r.j.code, 'INSUFFICIENT_BALANCE');
        const tr = x.T.get('t1');
        assert.strictEqual(x.U.get('r').balance, 1000); assert.strictEqual(x.U.get('d').balance, 0);
        assert.ok(!tr.paymentPlan && tr.paymentLock === false && tr.paymentStatus !== 'paid');
    });
    await t('monitor mode (default): negative balance allowed (legacy behaviour kept)', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 1000 }, { uid: 'd', balance: 0 }], trips: [wallet({ fare: 8000, originalFare: 8000 })] });
        const un = mute(); const r = await x.pay('t1'); un();
        assert.strictEqual(r.s, 200); assert.strictEqual(x.U.get('r').balance, -7000);
    });
    await t('absurd change (> MAX_CHANGE) → 400 and lock released', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 0 }, { uid: 'd', balance: 0 }], trips: [wallet({ paymentMethod: 'cash' })] });
        const un = mute(); const r = await x.pay('t1', { receivedAmount: 9000000 }); un();
        assert.strictEqual(r.s, 400); assert.strictEqual(x.T.get('t1').paymentLock, false); assert.strictEqual(x.U.get('d').balance, 0);
    });
    await t('wallet + coupon: driver nets original - commission ONLY (company absorbs the discount), no reimbursement row', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 20000 }, { uid: 'd', balance: 0 }], trips: [wallet({ paymentMethod: 'app', fare: 4500, originalFare: 5000, discountAmount: 500 })] });
        const un = mute(); const r = await x.pay('t1'); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r));
        assert.strictEqual(x.U.get('r').balance, 15500); assert.strictEqual(x.U.get('d').balance, 4500);
        assert.ok(!x.log.txn.some((d) => d.type === 'discount_reimbursement'));
        assert.strictEqual(x.T.get('t1').driverGets, 4500);
    });
    await t('cash + coupon: driver is reimbursed the discount (cash in hand = original - discount) so he nets original - commission', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 0 }, { uid: 'd', balance: 0 }], trips: [wallet({ paymentMethod: 'cash', fare: 4500, originalFare: 5000, discountAmount: 500 })] });
        const un = mute(); const r = await x.pay('t1', { receivedAmount: 4500 }); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r));
        assert.strictEqual(x.U.get('d').balance, 0); assert.strictEqual(x.U.get('r').balance, 0); // -500 commission +500 reimbursement
        assert.ok(x.log.txn.some((d) => d.type === 'discount_reimbursement'));
    });
    await t('unknown paymentMethod on a stored trip is treated as cash (rider wallet untouched)', async () => {
        const x = setup({ users: [{ uid: 'r', balance: 7000 }, { uid: 'd', balance: 0 }], trips: [wallet({ paymentMethod: 'xyz' })] });
        const un = mute(); const r = await x.pay('t1', { receivedAmount: 5000 }); un();
        assert.strictEqual(r.s, 200, JSON.stringify(r)); assert.strictEqual(x.U.get('r').balance, 7000); assert.strictEqual(x.U.get('d').balance, -500);
    });
    console.log(`\n══ ${pass} passed${process.exitCode ? ' — WITH FAILURES' : ''} ══`);
})();
