'use strict';
// node scripts/zaincash_credit_test.js — in-memory fakes, no Mongo / network.
const assert = require('assert');
const { verifyAndCredit } = require('../lib/zaincash_credit');

const dup = () => Object.assign(new Error('dup'), { code: 11000 });
function makeEnv() {
    const actions = new Map();
    const txns = new Map();
    const users = new Map([['u1', { uid: 'u1', balance: 1000, paidTrips: [] }], ['u2', { uid: 'u2', balance: 0, paidTrips: [] }]]);
    const q = (v) => ({ select: () => ({ lean: async () => (v ? JSON.parse(JSON.stringify(v)) : null) }), lean: async () => v });
    const AdminAction = {
        findById: (id) => q(actions.get(id)),
        create: async (d) => { if (actions.has(d._id)) throw dup(); actions.set(d._id, d); return d; },
    };
    const User = {
        findOneAndUpdate: (f, u) => {
            const x = users.get(f.uid);
            const ok = x && !x.paidTrips.includes(f.paidTrips.$ne) && (!f.balance || x.balance >= f.balance.$gte);
            if (ok) { x.balance += u.$inc.balance; x.paidTrips.push(u.$push.paidTrips.$each[0]); }
            return { select: () => ({ lean: async () => (ok ? { balance: x.balance } : null) }) };
        },
        findOne: ({ uid }) => ({ select: () => ({ lean: async () => users.get(uid) || null }) }),
    };
    const Transaction = {
        insertMany: async (docs) => { for (const d of docs) { if (txns.has(d._id)) throw dup(); txns.set(d._id, d); } },
    };
    return { actions, txns, users, AdminAction, User, Transaction };
}
const seed = (env, id, o = {}) => env.actions.set(`zcexp_${id}`, { _id: `zcexp_${id}`, newState: { amount: 5000, orderId: 'ord1', uid: 'u1', ...o } });
let passed = 0;
const t = async (name, fn) => { await fn(); passed++; console.log('  ✅', name); };

(async () => {
    await t('completed + matching amount credits owner once; replay and concurrent calls do not double-credit', async () => {
        const e = makeEnv(); seed(e, 'tx1');
        const deps = { User: e.User, AdminAction: e.AdminAction, Transaction: e.Transaction, fetchTransaction: async () => ({ status: 'completed', amount: 5000, orderid: 'ord1', id: 'tx1' }) };
        const rs = await Promise.all([1, 2, 3].map(() => verifyAndCredit(deps, { txId: 'tx1', callerUid: 'u1' })));
        rs.forEach((r) => { assert.strictEqual(r.status, 200); assert.strictEqual(r.body.credited, true); });
        assert.strictEqual(e.users.get('u1').balance, 6000);
        const again = await verifyAndCredit(deps, { txId: 'tx1', callerUid: 'u1' });
        assert.strictEqual(again.body.replayed, true);
        assert.strictEqual(e.users.get('u1').balance, 6000);
        assert.strictEqual(e.txns.size, 1);
        assert.strictEqual(e.txns.get('txn_zc_tx1').userId, 'u1');
    });
    await t('redirect-token status `success` is treated as paid (credits once)', async () => {
        const e = makeEnv(); seed(e, 'tx8');
        const deps = { User: e.User, AdminAction: e.AdminAction, Transaction: e.Transaction, fetchTransaction: async () => ({ status: 'success', amount: 5000 }) };
        const r = await verifyAndCredit(deps, { txId: 'tx8', callerUid: 'u1' });
        assert.strictEqual(r.body.credited, true); assert.strictEqual(e.users.get('u1').balance, 6000);
    });
    await t('replay after the user marker ring was evicted still does not credit (durable done record)', async () => {
        const e = makeEnv(); seed(e, 'tx2');
        const deps = { User: e.User, AdminAction: e.AdminAction, fetchTransaction: async () => ({ status: 'completed', amount: 5000 }) };
        await verifyAndCredit(deps, { txId: 'tx2', callerUid: 'u1' });
        e.users.get('u1').paidTrips = [];
        await verifyAndCredit(deps, { txId: 'tx2', callerUid: 'u1' });
        assert.strictEqual(e.users.get('u1').balance, 6000);
    });
    await t('amount mismatch (provider says 100, expected 5000) → 409, no credit', async () => {
        const e = makeEnv(); seed(e, 'tx3');
        const r = await verifyAndCredit({ User: e.User, AdminAction: e.AdminAction, fetchTransaction: async () => ({ status: 'completed', amount: 100 }) }, { txId: 'tx3', callerUid: 'u1' });
        assert.strictEqual(r.status, 409); assert.strictEqual(e.users.get('u1').balance, 1000);
    });
    await t('pending / failed → credited:false, no credit', async () => {
        const e = makeEnv(); seed(e, 'tx4');
        const r = await verifyAndCredit({ User: e.User, AdminAction: e.AdminAction, fetchTransaction: async () => ({ status: 'pending', amount: 5000 }) }, { txId: 'tx4', callerUid: 'u1' });
        assert.strictEqual(r.body.credited, false); assert.strictEqual(e.users.get('u1').balance, 1000);
    });
    await t('foreign caller → 403; unknown tx → 404; no owner → 409; bad id → 400', async () => {
        const e = makeEnv(); seed(e, 'tx5'); seed(e, 'tx6', { uid: null });
        const deps = { User: e.User, AdminAction: e.AdminAction, fetchTransaction: async () => ({ status: 'completed', amount: 5000 }) };
        assert.strictEqual((await verifyAndCredit(deps, { txId: 'tx5', callerUid: 'u2' })).status, 403);
        assert.strictEqual((await verifyAndCredit(deps, { txId: 'nope', callerUid: 'u1' })).status, 404);
        assert.strictEqual((await verifyAndCredit(deps, { txId: 'tx6', callerUid: 'u1' })).status, 409);
        assert.strictEqual((await verifyAndCredit(deps, { txId: '../x', callerUid: 'u1' })).status, 400);
        assert.strictEqual((await verifyAndCredit(deps, { txId: { $ne: 1 }, callerUid: 'u1' })).status, 400);
        assert.strictEqual(e.users.get('u1').balance, 1000); assert.strictEqual(e.users.get('u2').balance, 0);
    });
    await t('provider outage → 502, no credit; client-supplied amount is never used', async () => {
        const e = makeEnv(); seed(e, 'tx7');
        const r = await verifyAndCredit({ User: e.User, AdminAction: e.AdminAction, fetchTransaction: async () => { throw new Error('timeout'); } }, { txId: 'tx7', callerUid: 'u1', amount: 999999 });
        assert.strictEqual(r.status, 502); assert.strictEqual(e.users.get('u1').balance, 1000);
    });
    console.log(`zaincash_credit_test: ${passed} ✅`);
})().catch((e) => { console.error('❌', e); process.exit(1); });
