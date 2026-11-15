'use strict';
/**
 * scripts/payment_ledger_test.js — unit test (no DB, no network) for lib/payment_ledger.js
 * + Mongoose cast/select sanity for the new `paidTrips` / `paymentPlan` paths.
 *   node scripts/payment_ledger_test.js
 */
const assert = require('assert');
const L = require('../lib/payment_ledger');

let pass = 0;
const t = async (name, fn) => {
    try { await fn(); pass++; console.log('  ✅', name); }
    catch (e) { console.log('  ❌', name, '→', e.message); process.exitCode = 1; }
};

/** Minimal in-memory stand-in for the Mongoose User model (only what payment_ledger uses). */
function fakeUsers(seed) {
    const docs = new Map(seed.map((d) => [d.uid, { paidTrips: [], ...d }]));
    let failNext = 0; // number of upcoming successful-looking updates to fail (simulate transient DB error)
    const chain = (fn) => { const p = Promise.resolve().then(fn); p.select = () => p; p.lean = () => p; return p; };
    return {
        docs,
        failOnce(n = 1) { failNext = n; },
        findOneAndUpdate(filter, update) {
            return chain(() => {
                const d = docs.get(filter.uid);
                if (!d) return null;
                if (filter.paidTrips && filter.paidTrips.$ne !== undefined && d.paidTrips.includes(filter.paidTrips.$ne)) return null;
                if (filter.balance && filter.balance.$gte !== undefined && !(d.balance >= filter.balance.$gte)) return null;
                if (failNext > 0 && update.$inc.balance > 0) { failNext--; throw new Error('transient DB error'); }
                d.balance += update.$inc.balance;
                const { $each, $slice } = update.$push.paidTrips;
                d.paidTrips = [...d.paidTrips, ...$each].slice($slice);
                return { balance: d.balance };
            });
        },
        findOne(filter) { return chain(() => { const d = docs.get(filter.uid); return d ? { balance: d.balance, paidTrips: d.paidTrips } : null; }); },
    };
}
const fresh = () => fakeUsers([{ uid: 'r', balance: 10000 }, { uid: 'd', balance: 0 }]);
const entries = (rd, dd, requireFunds = false) => [{ uid: 'r', delta: rd, requireFunds }, { uid: 'd', delta: dd }];

(async () => {
    console.log('\n[ledger]');
    await t('toIqd: integers only, never negative/NaN/Infinity', () => {
        assert.strictEqual(L.toIqd(2999.6), 3000);
        assert.strictEqual(L.toIqd('5000.4'), 5000);
        assert.deepStrictEqual([L.toIqd(-5), L.toIqd(NaN), L.toIqd(Infinity), L.toIqd(null), L.toIqd(undefined)], [0, 0, 0, 0, 0]);
    });
    await t('same refId applied twice → balance changes once', async () => {
        const U = fresh();
        await L.applyDeltasOnce(U, entries(-5000, 4500), 'trip1');
        await L.applyDeltasOnce(U, entries(-5000, 4500), 'trip1');
        assert.strictEqual(U.docs.get('r').balance, 5000);
        assert.strictEqual(U.docs.get('d').balance, 4500);
    });
    await t('4 concurrent replays → applied exactly once', async () => {
        const U = fresh();
        await Promise.all([1, 2, 3, 4].map(() => L.applyDeltasOnce(U, entries(-5000, 4500), 'trip1')));
        assert.strictEqual(U.docs.get('r').balance, 5000);
        assert.strictEqual(U.docs.get('d').balance, 4500);
    });
    await t('transient failure on the 2nd leg → in-call retry completes without double-debit', async () => {
        const U = fresh();
        U.failOnce(1); // the driver credit (positive) fails once
        await L.applyDeltasOnce(U, entries(-5000, 4500), 'trip1');
        assert.strictEqual(U.docs.get('r').balance, 5000);
        assert.strictEqual(U.docs.get('d').balance, 4500);
    });
    await t('crash after rider leg (retries exhausted) → later replay finishes only the missing leg', async () => {
        const U = fresh();
        U.failOnce(5);
        await assert.rejects(() => L.applyDeltasOnce(U, entries(-5000, 4500), 'trip1', { attempts: 2 }), /transient/);
        assert.strictEqual(U.docs.get('r').balance, 5000);  // debited
        assert.strictEqual(U.docs.get('d').balance, 0);     // not yet credited
        U.failOnce(0);                                      // DB is healthy again
        await L.applyDeltasOnce(U, entries(-5000, 4500), 'trip1');
        assert.strictEqual(U.docs.get('r').balance, 5000);  // NOT debited again
        assert.strictEqual(U.docs.get('d').balance, 4500);
    });
    await t('requireFunds: insufficient → INSUFFICIENT_FUNDS before anything moves', async () => {
        const U = fresh();
        await assert.rejects(() => L.applyDeltasOnce(U, entries(-20000, 18000, true), 'trip1'), (e) => e.code === 'INSUFFICIENT_FUNDS');
        assert.strictEqual(U.docs.get('r').balance, 10000);
        assert.strictEqual(U.docs.get('d').balance, 0);
        assert.deepStrictEqual(U.docs.get('r').paidTrips, []);
    });
    await t('debit-side order: driver debit (change) is applied before rider credit', async () => {
        const U = fresh(); const order = [];
        const orig = U.findOneAndUpdate.bind(U);
        U.findOneAndUpdate = (f, u) => { order.push(f.uid); return orig(f, u); };
        await L.applyDeltasOnce(U, entries(2000, -2500), 'trip3');
        assert.deepStrictEqual(order, ['d', 'r']);
    });
    await t('non-integer / NaN delta rejected', async () => {
        await assert.rejects(() => L.applyBalanceOnce(fresh(), 'r', 10.5, 'x'), /Invalid balance delta/);
        await assert.rejects(() => L.applyBalanceOnce(fresh(), 'r', NaN, 'x'), /Invalid balance delta/);
    });
    await t('marker ring buffer keeps only the last 25 refIds', async () => {
        const U = fresh();
        for (let i = 0; i < 30; i++) await L.applyBalanceOnce(U, 'd', 1, `t${i}`);
        assert.strictEqual(U.docs.get('d').paidTrips.length, 25);
        assert.strictEqual(U.docs.get('d').balance, 30);
    });
    await t('isDupKey recognises E11000 (single + bulk)', () => {
        assert.ok(L.isDupKey({ code: 11000 }));
        assert.ok(L.isDupKey({ writeErrors: [{ code: 11000 }, { err: { code: 11000 } }] }));
        assert.ok(!L.isDupKey({ code: 121 }) && !L.isDupKey(null));
    });

    console.log('\n[mongoose schema/cast — no DB connection]');
    let models = null;
    try { models = require('../models'); } catch (e) { console.log('  ⚠️ models.js not loadable here, skipped:', e.message); }
    if (models) {
        await t('paidTrips / paymentPlan are select:false (hidden from API reads)', () => {
            assert.strictEqual(models.User.schema.path('paidTrips').options.select, false);
            assert.strictEqual(models.Trip.schema.path('paymentPlan').options.select, false);
        });
        await t('$push/$slice + $ne/$gte casting keeps the intended query', () => {
            const q = models.User.findOneAndUpdate(
                { uid: 'u1', paidTrips: { $ne: 'trip1' }, balance: { $gte: 5000 } },
                { $inc: { balance: -5000 }, $push: { paidTrips: { $each: ['trip1'], $slice: -25 } } }, { new: true });
            const f = q.getFilter(); const u = q._castUpdate(q.getUpdate());
            assert.deepStrictEqual(f.paidTrips, { $ne: 'trip1' });
            assert.deepStrictEqual(f.balance, { $gte: 5000 });
            assert.deepStrictEqual(u.$push.paidTrips.$slice, -25);
            assert.deepStrictEqual(u.$push.paidTrips.$each, ['trip1']);
            assert.strictEqual(u.$inc.balance, -5000);
        });
        await t('Trip claim/plan filters on unknown+new paths are not stripped', () => {
            const q = models.Trip.updateOne({ _id: 't', paymentPlan: { $exists: false } }, { $set: { paymentPlan: { riderDelta: -1 }, paymentState: 'applying' } });
            assert.deepStrictEqual(q.getFilter().paymentPlan, { $exists: false });
            const u = q._castUpdate(q.getUpdate());
            assert.strictEqual(u.$set.paymentState, 'applying');
            assert.deepStrictEqual(u.$set.paymentPlan, { riderDelta: -1 });
        });
    }
    console.log(`\n══ ${pass} passed${process.exitCode ? ' — WITH FAILURES' : ''} ══`);
    if (models) await require('mongoose').disconnect().catch((e) => console.warn('disconnect:', e.message));
})();
