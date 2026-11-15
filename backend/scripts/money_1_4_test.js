'use strict';
/**
 * scripts/money_1_4_test.js - Batch 1.4 (wallet / webhook / withdrawals) against the REAL handlers with in-memory fakes
 * (no DB, no network):  node scripts/money_1_4_test.js
 */
process.env.JWT_SECRET = 'a'.repeat(48); process.env.API_SECRET = 'k'; process.env.NODE_ENV = 'test';
process.env.ZAINCASH_SECRET_KEY = 'zc-test-secret'; process.env.ZAINCASH_MERCHANT_ID = 'm1';
const assert = require('assert');
const jwt = require('jsonwebtoken');

let pass = 0;
const t = async (name, fn) => {
    try { await fn(); pass++; console.log('  \u2705', name); }
    catch (e) { console.log('  \u274c', name, '->', e.message); process.exitCode = 1; }
};
const quiet = () => { if (process.env.DEBUG_TEST) return () => {}; const o = { w: console.warn, l: console.log, e: console.error }; console.warn = console.log = console.error = () => {}; return () => Object.assign(console, { warn: o.w, log: o.l, error: o.e }); };
const chain = (fn) => { const p = Promise.resolve().then(fn); p.select = () => p; p.lean = () => p; p.limit = () => p; return p; };
const dup = () => Object.assign(new Error('E11000 dup'), { code: 11000 });
const mkRes = () => { const r = { s: 200, j: null, status(s) { r.s = s; return r; }, json(j) { r.j = j; return r; } }; return r; };
const copy = (o) => (o ? JSON.parse(JSON.stringify(o), (k, v) => (typeof v === 'string' && /^\d{4}-\d\d-\d\dT/.test(v) ? new Date(v) : v)) : o);

/** In-memory User model (only what lib/payment_ledger uses). */
function fakeUsers(seed) {
    const docs = new Map(seed.map((d) => [d.uid, { paidTrips: [], ...d }]));
    const st = { failNext: 0 };
    return {
        docs, st,
        findOneAndUpdate: (f, u) => chain(() => {
            const d = docs.get(f.uid); if (!d) return null;
            if (f.paidTrips && d.paidTrips.includes(f.paidTrips.$ne)) return null;
            if (f.balance && !(d.balance >= f.balance.$gte)) return null;
            if (st.failNext > 0) { st.failNext--; throw new Error('transient DB error'); }
            d.balance += u.$inc.balance;
            d.paidTrips = [...d.paidTrips, ...u.$push.paidTrips.$each].slice(u.$push.paidTrips.$slice);
            return { balance: d.balance };
        }),
        findOne: (f) => chain(() => { const d = docs.get(f.uid); return d ? { balance: d.balance, paidTrips: [...d.paidTrips] } : null; }),
    };
}

(async () => {
    /* ───────────────────────── payment sweeper ───────────────────────── */
    console.log('\n[payment sweeper]');
    const { sweepStuckPayments } = require('../lib/payment_sweeper');
    const MIN = 60 * 1000;
    const plan = (ageMin, over = {}) => ({
        riderDelta: -5000, driverDelta: 4500, received: 5000, driverGets: 4500, transactions: [{ userId: 'r', amount: -5000, type: 'trip_payment' }],
        paymentDetails: { trueOriginalFare: 5000, commissionAmount: 500, discountAmount: 0, changeAmount: 0 }, plannedAt: new Date(Date.now() - ageMin * MIN), ...over,
    });
    function sweepEnv(trips, users) {
        const T = new Map(trips.map((x) => [x._id, x]));
        const U = fakeUsers(users);
        const lockOk = (d, f) => d.paymentLock !== true || (d.paymentLockAt && new Date(d.paymentLockAt) < f.$or[1].paymentLockAt.$lt);
        const Trip = {
            find: (f) => chain(() => [...T.values()].filter((d) => {
                if (d.paymentState !== f.paymentState || d.paymentStatus === 'paid' || !d.paymentPlan) return false;
                const b = f['paymentPlan.plannedAt']; const at = new Date(d.paymentPlan.plannedAt);
                if (b.$lt && !(at < b.$lt)) return false; if (b.$gt && !(at > b.$gt)) return false; if (b.$lte && !(at <= b.$lte)) return false;
                return !f.$or || lockOk(d, f);
            }).map((d) => ({ _id: d._id }))),
            findOneAndUpdate: (f, u) => chain(() => {
                const d = T.get(f._id); if (!d || d.paymentState !== 'applying' || d.paymentStatus === 'paid' || !lockOk(d, f)) return null;
                Object.assign(d, u.$set); return copy(d);
            }),
            updateOne: async (f, u) => {
                const d = T.get(f._id); if (!d || (f.paymentStatus && d.paymentStatus === f.paymentStatus.$ne)) return { modifiedCount: 0 };
                Object.assign(d, u.$set || {}); for (const k of Object.keys(u.$unset || {})) delete d[k]; return { modifiedCount: 1 };
            },
        };
        const logs = { txn: [], wt: [] };
        const sink = (arr) => ({ insertMany: async (docs) => { for (const d of docs) { if (arr.some((x) => x._id === d._id)) throw dup(); arr.push(d); } } });
        return { T, U, models: { Trip, User: U, Transaction: sink(logs.txn), WalletTransaction: sink(logs.wt) }, logs };
    }
    const stuckTrip = (o = {}) => ({ _id: 't1', riderId: 'r', driverId: 'd', status: 'in_progress', paymentStatus: 'pending', paymentState: 'applying', paymentPlan: plan(10), ...o });
    const users = () => [{ uid: 'r', balance: 10000 }, { uid: 'd', balance: 0 }];

    await t('stuck >5min plan is completed exactly once (second sweep is a no-op)', async () => {
        const E = sweepEnv([stuckTrip()], users()); const q = quiet();
        const r1 = await sweepStuckPayments(E); const r2 = await sweepStuckPayments(E); q();
        assert.strictEqual(r1.completed, 1); assert.strictEqual(r2.completed, 0);
        assert.strictEqual(E.U.docs.get('r').balance, 5000); assert.strictEqual(E.U.docs.get('d').balance, 4500);
        const tr = E.T.get('t1'); assert.strictEqual(tr.paymentStatus, 'paid'); assert.strictEqual(tr.status, 'completed');
        assert.strictEqual(tr.paymentState, 'done'); assert.strictEqual(tr.paymentLock, false); assert.strictEqual(E.logs.txn.length, 1);
    });
    await t('fresh plan (<5min) is left alone', async () => {
        const E = sweepEnv([stuckTrip({ paymentPlan: plan(1) })], users()); const q = quiet();
        const r = await sweepStuckPayments(E); q();
        assert.strictEqual(r.completed, 0); assert.strictEqual(E.U.docs.get('r').balance, 10000); assert.strictEqual(E.T.get('t1').paymentStatus, 'pending');
    });
    await t('live payment lock (<2min) blocks the sweeper', async () => {
        const E = sweepEnv([stuckTrip({ paymentLock: true, paymentLockAt: new Date() })], users()); const q = quiet();
        const r = await sweepStuckPayments(E); q();
        assert.strictEqual(r.completed, 0); assert.strictEqual(E.U.docs.get('r').balance, 10000);
    });
    await t('plan older than the safe window is only reported, never applied', async () => {
        const E = sweepEnv([stuckTrip({ paymentPlan: plan(300) })], users()); const q = quiet();
        const r = await sweepStuckPayments(E); q();
        assert.strictEqual(r.completed, 0); assert.strictEqual(r.stale, 1); assert.strictEqual(E.U.docs.get('r').balance, 10000);
    });
    await t('rider leg already applied before the crash -> only the driver leg is applied now', async () => {
        const E = sweepEnv([stuckTrip()], [{ uid: 'r', balance: 5000, paidTrips: ['t1'] }, { uid: 'd', balance: 0 }]); const q = quiet();
        await sweepStuckPayments(E); q();
        assert.strictEqual(E.U.docs.get('r').balance, 5000); assert.strictEqual(E.U.docs.get('d').balance, 4500);
    });
    await t('WALLET_ENFORCE_BALANCE=1 + broke rider -> plan cleared, nothing moves', async () => {
        process.env.WALLET_ENFORCE_BALANCE = '1';
        const E = sweepEnv([stuckTrip()], [{ uid: 'r', balance: 100 }, { uid: 'd', balance: 0 }]); const q = quiet();
        const r = await sweepStuckPayments(E); q(); delete process.env.WALLET_ENFORCE_BALANCE;
        assert.strictEqual(r.cleared, 1); assert.strictEqual(E.U.docs.get('d').balance, 0);
        assert.strictEqual(E.T.get('t1').paymentPlan, undefined); assert.strictEqual(E.T.get('t1').paymentLock, false);
    });
    await t('transient DB failure -> lock released, next sweep completes without double-debit', async () => {
        const E = sweepEnv([stuckTrip()], users()); E.U.st.failNext = 3; const q = quiet();
        const r1 = await sweepStuckPayments(E); E.U.st.failNext = 0;
        const r2 = await sweepStuckPayments(E); q();
        assert.strictEqual(r1.failed, 1); assert.strictEqual(r2.completed, 1);
        assert.strictEqual(E.U.docs.get('r').balance, 5000); assert.strictEqual(E.U.docs.get('d').balance, 4500);
    });

    /* ───────────────────────── voucher redeem ───────────────────────── */
    console.log('\n[voucher redeem]');
    function voucherEnv({ vouchers, users: us }) {
        const V = new Map(vouchers.map((v) => [v.code, { ...v }]));
        const U = fakeUsers(us);
        const Voucher = {
            findOneAndUpdate: (f, u) => chain(() => {
                const d = V.get(f.code); if (!d || d.isUsed !== f.isUsed || !(d.expiresAt > f.expiresAt.$gt)) return null;
                Object.assign(d, u.$set); return { ...d };
            }),
            findOne: (f) => chain(() => {
                const d = V.get(f.code);
                if (!d || d.isUsed !== f.isUsed || d.usedBy !== f.usedBy || !(d.redeemClaimedAt > f.redeemClaimedAt.$gt) || !(d.redeemClaimedAt < f.redeemClaimedAt.$lt) || d.creditedAt) return null;
                return { ...d };
            }),
            updateOne: async (f, u) => {
                const d = V.get(f.code); if (!d) return;
                if (f.usedBy && d.usedBy !== f.usedBy) return; if (f.creditedAt && d.creditedAt) return;
                Object.assign(d, u.$set || {}); for (const k of Object.keys(u.$unset || {})) delete d[k];
            },
        };
        let handler = null;
        const app = { use() {}, post(p, ...h) { handler = h[h.length - 1]; } };
        const pass = () => {};
        require('../routes/voucher_redeem_routes')({ app, security: { sanitizeInput: pass }, limiters: { codeGuess: pass }, requireUser: pass, bindBodyIdentity: () => pass, models: { Voucher, User: U }, redisManager: null });
        const redeem = async (userId, code = 'ABC') => { const res = mkRes(); await handler({ body: { code, userId } }, res); return res; };
        return { V, U, redeem };
    }
    const future = new Date(Date.now() + 86400000);
    const v1 = () => ({ code: 'ABC', amount: 1500.7, isUsed: false, expiresAt: future });

    await t('concurrent double redeem -> credited once, integer IQD', async () => {
        const E = voucherEnv({ vouchers: [v1()], users: [{ uid: 'u1', balance: 0 }] }); const q = quiet();
        const [a, b] = await Promise.all([E.redeem('u1'), E.redeem('u1')]); q();
        assert.deepStrictEqual([a.s, b.s].sort(), [200, 404]);
        assert.strictEqual(E.U.docs.get('u1').balance, 1501);
        const ok = a.s === 200 ? a : b; assert.strictEqual(ok.j.newBalance, 1501); assert.strictEqual(ok.j.amount, 1501);
    });
    await t('crash between claim and credit -> same user retries and gets credited ONCE; others cannot', async () => {
        const E = voucherEnv({ vouchers: [v1()], users: [{ uid: 'u1', balance: 0 }, { uid: 'u2', balance: 0 }] });
        E.U.st.failNext = 1; const q = quiet();
        const r1 = await E.redeem('u1');
        assert.strictEqual(r1.s, 500); assert.strictEqual(E.U.docs.get('u1').balance, 0);
        assert.strictEqual((await E.redeem('u1')).s, 404);                    // within 1 min: not a recovery (could be a double-tap)
        E.V.get('ABC').redeemClaimedAt = new Date(Date.now() - 5 * 60 * 1000); // user retries minutes later
        assert.strictEqual((await E.redeem('u2')).s, 404);                    // not the claimer
        const r2 = await E.redeem('u1'); const r3 = await E.redeem('u1'); q();
        assert.strictEqual(r2.s, 200); assert.strictEqual(E.U.docs.get('u1').balance, 1501);
        assert.strictEqual(r3.s, 404); assert.strictEqual(E.U.docs.get('u1').balance, 1501);
        assert.strictEqual(E.U.docs.get('u2').balance, 0);
    });
    await t('legacy used voucher (no redeemClaimedAt) is never re-credited', async () => {
        const E = voucherEnv({ vouchers: [{ ...v1(), isUsed: true, usedBy: 'u1' }], users: [{ uid: 'u1', balance: 0 }] }); const q = quiet();
        const r = await E.redeem('u1'); q();
        assert.strictEqual(r.s, 404); assert.strictEqual(E.U.docs.get('u1').balance, 0);
    });
    await t('unknown user -> voucher released again', async () => {
        const E = voucherEnv({ vouchers: [v1()], users: [] }); const q = quiet();
        const r = await E.redeem('ghost'); q();
        assert.strictEqual(r.s, 404); assert.strictEqual(E.V.get('ABC').isUsed, false); assert.strictEqual(E.V.get('ABC').usedBy, undefined);
    });

    /* ───────────────────────── discount codes /apply ───────────────────────── */
    console.log('\n[discount apply]');
    const models = require('../models');
    const discountRouter = require('../discount_codes_routes');
    const applyHandler = (() => { const l = discountRouter.stack.find((x) => x.route && x.route.path === '/apply'); return l.route.stack[l.route.stack.length - 1].handle; })();
    function discountEnv({ code, trips }) {
        const C = { ...code }; const usage = new Map(); const T = new Map(trips.map((x) => [x._id, { ...x }]));
        models.DiscountCode.findOne = () => chain(() => ({ ...C }));
        models.DiscountCode.findOneAndUpdate = (f, u) => chain(() => { if (!(C.currentUses < C.maxUses)) return null; C.currentUses += u.$inc.currentUses; return { ...C }; });
        models.DiscountCode.updateOne = async (f, u) => { C.currentUses += u.$inc.currentUses; };
        models.DiscountCodeUsage.findOne = (f) => chain(() => [...usage.values()].find((d) => d.code === f.code && d.userId === f.userId && d.tripId === f.tripId) || null);
        models.DiscountCodeUsage.countDocuments = async (f) => [...usage.values()].filter((d) => d.code === f.code && d.userId === f.userId).length;
        models.DiscountCodeUsage.create = async (d) => { if (usage.has(d._id)) throw dup(); usage.set(d._id, { ...d }); await Promise.resolve(); return d; };
        models.Trip.findById = (id) => chain(() => (T.get(id) ? { ...T.get(id) } : null));
        models.Trip.updateOne = async (f, u) => { Object.assign(T.get(f._id), u.$set); };
        const apply = async (userId, tripId, over = {}) => { const res = mkRes(); await applyHandler({ body: { code: 'SAVE', userId, tripId, discountAmount: 1000.4, ...over }, ip: '1.1.1.1' }, res); return res; };
        return { C, usage, T, apply };
    }
    const dcode = (o = {}) => ({ _id: 'c1', code: 'SAVE', discountAmount: 1000, maxUses: 100, currentUses: 0, usagesPerUser: 1, isActive: true, expiryDate: future, ...o });
    const trips2 = [{ _id: 'tA', riderId: 'u1', fare: 6000 }, { _id: 'tB', riderId: 'u1', fare: 6000 }];

    await t('single-use per user: concurrent applies on different trips -> exactly one wins, counter not leaked', async () => {
        const E = discountEnv({ code: dcode(), trips: trips2 }); const q = quiet();
        const [a, b] = await Promise.all([E.apply('u1', 'tA'), E.apply('u1', 'tB')]); q();
        assert.deepStrictEqual([a.s, b.s].sort(), [200, 400]);
        assert.strictEqual(E.usage.size, 1); assert.strictEqual(E.C.currentUses, 1);
    });
    await t('double tap on the SAME trip -> success twice, consumed once', async () => {
        const E = discountEnv({ code: dcode({ usagesPerUser: 3 }), trips: trips2 }); const q = quiet();
        const a = await E.apply('u1', 'tA'); const b = await E.apply('u1', 'tA'); q();
        assert.strictEqual(a.s, 200); assert.strictEqual(b.s, 200);
        assert.strictEqual(E.usage.size, 1); assert.strictEqual(E.C.currentUses, 1);
        assert.strictEqual(E.T.get('tA').fare, 5000);
    });
    await t('usagesPerUser=2 -> two trips pass, the third is refused', async () => {
        const E = discountEnv({ code: dcode({ usagesPerUser: 2 }), trips: [...trips2, { _id: 'tC', riderId: 'u1', fare: 6000 }] }); const q = quiet();
        const r = [await E.apply('u1', 'tA'), await E.apply('u1', 'tB'), await E.apply('u1', 'tC')]; q();
        assert.deepStrictEqual(r.map((x) => x.s), [200, 200, 400]); assert.strictEqual(E.C.currentUses, 2);
    });
    await t('global maxUses race: 5 users, maxUses=2 -> only 2 succeed', async () => {
        const E = discountEnv({ code: dcode({ maxUses: 2 }), trips: ['1', '2', '3', '4', '5'].map((i) => ({ _id: `t${i}`, riderId: `u${i}`, fare: 6000 })) }); const q = quiet();
        const rs = await Promise.all(['1', '2', '3', '4', '5'].map((i) => E.apply(`u${i}`, `t${i}`))); q();
        assert.strictEqual(rs.filter((x) => x.s === 200).length, 2); assert.strictEqual(E.C.currentUses, 2);
    });
    await t('discount stays an integer and capped by the stored coupon value', async () => {
        const E = discountEnv({ code: dcode(), trips: trips2 }); const q = quiet();
        await E.apply('u1', 'tA', { discountAmount: 999999.9 }); q();
        assert.strictEqual(E.T.get('tA').discountAmount, 1000); assert.ok(Number.isInteger(E.T.get('tA').fare));
    });

    /* ───────────────────────── withdrawals approve / reject ───────────────────────── */
    console.log('\n[withdrawals]');
    function wdEnv({ wrs, users: us }) {
        const W = new Map(wrs.map((w) => [w._id, { ...w }]));
        const U = fakeUsers(us);
        const WithdrawalRequest = {
            findOneAndUpdate: (f, u) => chain(() => {
                const d = W.get(f._id); if (!d || d.status !== f.status) return null;
                Object.assign(d, u.$set || u); return { ...d };
            }),
            findOne: (f) => chain(() => {
                const d = W.get(f._id);
                if (!d || d.status !== f.status || d.balanceDeductedAt || !(d.approveClaimedAt > f.approveClaimedAt.$gt) || !(d.approveClaimedAt < f.approveClaimedAt.$lt)) return null; return { ...d };
            }),
            updateOne: async (f, u) => {
                const d = W.get(f._id); if (!d) return;
                if (f.status && d.status !== f.status) return; if (f.balanceDeductedAt && d.balanceDeductedAt) return;
                Object.assign(d, u.$set || u); for (const k of Object.keys(u.$unset || {})) delete d[k];
            },
        };
        const router = require('../dashboard_endpoints')({ WithdrawalRequest, User: U });
        const h = (p) => { const l = router.stack.filter((x) => x.route && x.route.path === p).pop(); return l.route.stack[l.route.stack.length - 1].handle; };
        const call = (hd) => async (id, body = {}) => { const res = mkRes(); await hd({ params: { id }, body, admin: { email: 'a@x' } }, res); return res; };
        return { W, U, approve: call(h('/api/withdrawals/:id/approve')), reject: call(h('/api/withdrawals/:id/reject')) };
    }
    const wr = (o = {}) => ({ _id: 'w1', userId: 'u1', amount: 20000, status: 'pending', ...o });

    await t('concurrent approve -> debited once', async () => {
        const E = wdEnv({ wrs: [wr()], users: [{ uid: 'u1', balance: 50000 }] }); const q = quiet();
        const rs = await Promise.all([E.approve('w1'), E.approve('w1'), E.approve('w1')]); q();
        assert.deepStrictEqual(rs.map((r) => r.s).sort(), [200, 409, 409]);
        assert.strictEqual(E.U.docs.get('u1').balance, 30000); assert.ok(E.W.get('w1').balanceDeductedAt);
    });
    await t('insufficient balance -> 409 INSUFFICIENT_BALANCE, request back to pending, balance untouched', async () => {
        const E = wdEnv({ wrs: [wr()], users: [{ uid: 'u1', balance: 5000 }] }); const q = quiet();
        const r = await E.approve('w1'); q();
        assert.strictEqual(r.s, 409); assert.strictEqual(r.j.code, 'INSUFFICIENT_BALANCE');
        assert.strictEqual(E.W.get('w1').status, 'pending'); assert.strictEqual(E.U.docs.get('u1').balance, 5000);
    });
    await t('WITHDRAWAL_ALLOW_NEGATIVE=1 restores the legacy behaviour', async () => {
        process.env.WITHDRAWAL_ALLOW_NEGATIVE = '1';
        const E = wdEnv({ wrs: [wr()], users: [{ uid: 'u1', balance: 5000 }] }); const q = quiet();
        const r = await E.approve('w1'); q(); delete process.env.WITHDRAWAL_ALLOW_NEGATIVE;
        assert.strictEqual(r.s, 200); assert.strictEqual(E.U.docs.get('u1').balance, -15000);
    });
    await t('crash after claim (debit failed) -> 500 w/o internals; re-approve finishes the debit once', async () => {
        const E = wdEnv({ wrs: [wr()], users: [{ uid: 'u1', balance: 50000 }] }); E.U.st.failNext = 1; const q = quiet();
        const r1 = await E.approve('w1');
        assert.strictEqual(r1.s, 500); assert.strictEqual(r1.j.error, 'Server Error'); assert.ok(!JSON.stringify(r1.j).includes('transient'));
        assert.strictEqual(E.W.get('w1').status, 'completed'); assert.strictEqual(E.U.docs.get('u1').balance, 50000);
        assert.strictEqual((await E.approve('w1')).s, 409);                   // within 1 min: no recovery (could be a double-click)
        E.W.get('w1').approveClaimedAt = new Date(Date.now() - 5 * 60 * 1000);
        const r2 = await E.approve('w1'); const r3 = await E.approve('w1'); q();
        assert.strictEqual(r2.s, 200); assert.strictEqual(r3.s, 409); assert.strictEqual(E.U.docs.get('u1').balance, 30000);
    });
    await t('missing user -> 404 and request released; reject only from pending', async () => {
        const E = wdEnv({ wrs: [wr(), wr({ _id: 'w2' })], users: [] }); const q = quiet();
        const r = await E.approve('w1');
        assert.strictEqual(r.s, 404); assert.strictEqual(E.W.get('w1').status, 'pending');
        const rj = await E.reject('w2', { reason: 'x'.repeat(900) }); const rj2 = await E.reject('w2'); q();
        assert.strictEqual(rj.s, 200); assert.strictEqual(E.W.get('w2').rejectionReason.length, 500); assert.strictEqual(rj2.s, 409);
    });

    /* ───────────────────────── zaincash webhook ───────────────────────── */
    console.log('\n[zaincash webhook]');
    const zcRouter = require('../zaincash_routes');
    const webhook = (() => { const l = zcRouter.stack.find((x) => x.route && x.route.path === '/webhook'); return l.route.stack[l.route.stack.length - 1].handle; })();
    const AA = new Map();
    models.AdminAction.findById = (id) => chain(() => AA.get(id) || null);
    models.AdminAction.create = async (d) => { if (AA.has(d._id)) throw dup(); AA.set(d._id, copy(d)); return d; };
    const sign = (p, key = 'zc-test-secret') => jwt.sign(p, key);
    const hook = async (payload, key) => { const res = mkRes(); await webhook({ body: { token: sign(payload, key) } }, res); return res; };
    AA.set('zcexp_TX1', { newState: { amount: 5000 } });

    await t('valid webhook passes once, the replay is a no-op marked replayed', async () => {
        const q = quiet(); const a = await hook({ id: 'TX1', orderid: 'o1', status: 'success', amount: 5000 }); const b = await hook({ id: 'TX1', orderid: 'o1', status: 'success', amount: 5000 }); q();
        assert.strictEqual(a.s, 200); assert.strictEqual(a.j.success, true); assert.ok(!a.j.replayed);
        assert.strictEqual(b.s, 200); assert.strictEqual(b.j.replayed, true);
        assert.strictEqual([...AA.keys()].filter((k) => k.startsWith('zcwh_')).length, 1); // only ONE verified-audit row
    });
    await t('different status for the same transaction is a new event, not a replay', async () => {
        const q = quiet(); const r = await hook({ id: 'TX1', orderid: 'o1', status: 'failed', amount: 5000 }); q();
        assert.ok(!r.j.replayed);
    });
    await t('amount mismatch -> 409 + audit row, no replay marker consumed', async () => {
        const q = quiet(); const r = await hook({ id: 'TX1', orderid: 'o1', status: 'pending', amount: 50 }); q();
        assert.strictEqual(r.s, 409); assert.ok([...AA.keys()].some((k) => k.startsWith('zcwhbad_')));
        assert.ok(!AA.has('zcwhseen_TX1_pending'));
    });
    await t('unknown transaction (legacy) still passes; forged signature is rejected', async () => {
        const q = quiet(); const ok = await hook({ id: 'LEGACY', orderid: 'o9', status: 'success', amount: 1000 }); const bad = await hook({ id: 'TX1', status: 'success', amount: 5000 }, 'wrong-key'); q();
        assert.strictEqual(ok.s, 200); assert.strictEqual(bad.s, 400);
    });

    console.log(`\n== ${pass} passed${process.exitCode ? ' - WITH FAILURES' : ''} ==`);
    await require('mongoose').disconnect().catch((e) => console.warn('disconnect:', e.message));
    setTimeout(() => process.exit(process.exitCode || 0), 100);
})();
