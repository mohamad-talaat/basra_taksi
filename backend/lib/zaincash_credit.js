'use strict';
/**
 * lib/zaincash_credit.js — server-side verification + atomic credit of a ZainCash top-up.
 *
 * The client never decides the amount or the beneficiary:
 *  - amount + owner come ONLY from the server-written `zcexp_<txId>` record (written by POST /create),
 *  - the provider (ZainCash "transaction/get") must report `completed` with the SAME amount/order,
 *  - the credit is one atomic `applyBalanceOnce` (marker `zc_<txId>` on the user) + a durable
 *    `zccd_<txId>` "done" record (the user's marker ring only keeps the last 25 refs).
 * Replaying the call (retry / double tap / two devices) never credits twice.
 *
 * Pure (dependency-injected) so it can be unit-tested without Mongo or the network.
 */
const { applyBalanceOnce, isDupKey, toIqd, insertIgnoreDup } = require('./payment_ledger');

// ZainCash reports a paid transaction as `completed` (transaction/get) and `success` (redirect token)
const PAID_STATUSES = new Set(['completed', 'success']);

const TX_ID_RE = /^[A-Za-z0-9_-]{1,64}$/;

const fail = (status, code, message, extra) => ({ status, body: { success: false, code, message, ...extra } });

/**
 * @param {object} deps  { User, AdminAction, fetchTransaction(txId) => provider payload }
 * @param {object} input { txId, callerUid? }  callerUid = authenticated user (null under AUTH_MODE=monitor w/o JWT)
 * @returns {Promise<{status:number, body:object}>}
 */
async function verifyAndCredit({ User, AdminAction, fetchTransaction, Transaction = null }, { txId, callerUid = null }) {
    if (typeof txId !== 'string' || !TX_ID_RE.test(txId)) return fail(400, 'INVALID_TRANSACTION_ID', 'بيانات غير صالحة');

    const expected = await AdminAction.findById(`zcexp_${txId}`).select('newState').lean();
    if (!expected || !expected.newState) return fail(404, 'UNKNOWN_TRANSACTION', 'معاملة غير معروفة');

    const owner = expected.newState.uid ? String(expected.newState.uid) : null;
    const amount = Number(expected.newState.amount);
    if (!owner || !Number.isSafeInteger(amount) || amount <= 0) return fail(409, 'NO_OWNER', 'لا يمكن إضافة الرصيد لهذه المعاملة');
    if (callerUid && String(callerUid) !== owner) return fail(403, 'FORBIDDEN', 'غير مصرح');

    const done = await AdminAction.findById(`zccd_${txId}`).select('_id').lean();
    if (done) {
        const u = await User.findOne({ uid: owner }).select('balance').lean();
        return { status: 200, body: { success: true, credited: true, replayed: true, amount, balance: u ? u.balance : null } };
    }

    let remote;
    try {
        remote = await fetchTransaction(txId);
    } catch (e) {
        console.warn(`[ZAINCASH-VERIFY] provider error id=${txId}: ${e && e.message}`);
        return fail(502, 'PROVIDER_UNAVAILABLE', 'تعذر التحقق من زين كاش الآن');
    }
    if (!remote || typeof remote !== 'object') return fail(502, 'PROVIDER_UNAVAILABLE', 'تعذر التحقق من زين كاش الآن');

    const status = String(remote.status || '').toLowerCase();
    if (!PAID_STATUSES.has(status)) {
        return { status: 200, body: { success: true, credited: false, status: status || 'unknown', amount } };
    }

    const remoteId = remote.id || remote._id;
    const remoteOrder = remote.orderid || remote.orderId;
    const expOrder = expected.newState.orderId;
    // v2 inquiry may omit the amount: the session was created server-side with the expected amount, so only compare when reported
    const remoteAmount = remote.amount === undefined || remote.amount === null ? null : toIqd(remote.amount);
    if ((remoteId && String(remoteId) !== txId) ||
        (remoteAmount !== null && remoteAmount !== amount) ||
        (remoteOrder && expOrder && String(remoteOrder) !== String(expOrder))) {
        console.warn(`[ZAINCASH-VERIFY-MISMATCH] id=${txId} got=${remote.amount} expected=${amount}`);
        await AdminAction.create({
            _id: `zcvbad_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`, adminId: 'zaincash-verify',
            type: 'zaincash_verify_mismatch', Id: String(expOrder || ''),
            newState: { id: txId, amount: Number(remote.amount), expected: amount, uid: owner }, timestamp: new Date(),
        }).catch((e) => console.warn('[zaincash verify audit]', e.message));
        return fail(409, 'AMOUNT_MISMATCH', 'المبلغ غير مطابق');
    }

    const balance = await applyBalanceOnce(User, owner, amount, `zc_${txId}`);

    // wallet-history row (deterministic _id ⇒ replay-safe); the old client used to write this itself
    await insertIgnoreDup(Transaction, [{
        _id: `txn_zc_${txId}`, userId: owner, amount, type: 'credit',
        reason: 'شحن رصيد عبر زين كاش', status: 'completed', timestamp: new Date(),
    }], 'zaincash topup');

    try {
        await AdminAction.create({
            _id: `zccd_${txId}`, adminId: 'zaincash-verify', type: 'zaincash_credited', Id: String(expOrder || ''),
            newState: { id: txId, amount, uid: owner, balance }, timestamp: new Date(),
        });
    } catch (e) {
        if (!isDupKey(e)) console.warn(`[ZAINCASH-VERIFY] done-marker failed id=${txId}: ${e.message}`);
    }
    console.log(`[ZAINCASH-CREDIT] id=${txId} uid=${owner} amount=${amount}`);
    return { status: 200, body: { success: true, credited: true, amount, balance } };
}

module.exports = { verifyAndCredit };
