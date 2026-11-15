'use strict';
/**
 * lib/payment_ledger.js — money helpers for a STANDALONE MongoDB (no multi-document transactions).
 *
 * Every balance mutation is ONE atomic single-document update that also records `refId` (the tripId)
 * in the user's `paidTrips` marker array. Replaying the same payment is therefore a no-op, which makes
 * the whole payment safely retryable after a crash / timeout (idempotency instead of rollback).
 *
 * Invariants:
 *  - Entries that require funds are applied first, then debits, then credits ⇒ a failure midway can
 *    park money in limbo but never mint it, and an INSUFFICIENT_FUNDS failure happens before anything
 *    was applied (no compensation needed).
 *  - Amounts are integer IQD (Number.isSafeInteger) — never floats.
 */
const MARKER_CAP = 25; // per-user ring buffer of recently applied refIds (retries happen within minutes)

/** Non-negative integer IQD from any input (NaN/Infinity/negative → 0). */
const toIqd = (v) => {
    const n = Number(v);
    return Number.isFinite(n) ? Math.max(0, Math.round(n)) : 0;
};

const isDupKey = (e) => Boolean(e) && (e.code === 11000 ||
    (Array.isArray(e.writeErrors) && e.writeErrors.length > 0 &&
        e.writeErrors.every((w) => (w.code ?? (w.err && w.err.code)) === 11000)));

/** Error whose message is safe to show to the client. */
const exposed = (msg) => Object.assign(new Error(msg), { expose: true });

class InsufficientFundsError extends Error {
    constructor(uid) {
        super('INSUFFICIENT_FUNDS');
        this.code = 'INSUFFICIENT_FUNDS';
        this.uid = uid;
    }
}

/**
 * Apply `delta` to one user exactly once per `refId`.
 * @returns {Promise<number|null>} balance after the update (current balance on replay), null when delta is 0.
 */
async function applyBalanceOnce(User, uid, delta, refId, { requireFunds = false } = {}) {
    if (!Number.isSafeInteger(delta)) throw new Error(`Invalid balance delta for ${uid}`);
    if (delta === 0) return null;

    const filter = { uid, paidTrips: { $ne: refId } };
    if (requireFunds && delta < 0) filter.balance = { $gte: -delta };

    const updated = await User.findOneAndUpdate(
        filter,
        { $inc: { balance: delta }, $push: { paidTrips: { $each: [refId], $slice: -MARKER_CAP } } },
        { new: true }
    ).select('balance').lean();
    if (updated) return updated.balance;

    // No match ⇒ replay (marker already there), missing user, or insufficient funds. Disambiguate.
    const cur = await User.findOne({ uid }).select('balance +paidTrips').lean();
    if (!cur) throw new Error(`User not found: ${uid}`);
    if (Array.isArray(cur.paidTrips) && cur.paidTrips.includes(refId)) return cur.balance;
    throw new InsufficientFundsError(uid);
}

/**
 * Apply several {uid, delta, requireFunds} entries for one refId, in a crash-safe order, with bounded
 * retries on transient errors. Safe to call again with the same refId (already-applied entries are skipped).
 * @returns {Promise<Object<string, number>>} uid → balance after (only for entries with delta ≠ 0)
 */
async function applyDeltasOnce(User, entries, refId, { attempts = 3 } = {}) {
    const ordered = [...entries].sort((a, b) =>
        (b.requireFunds ? 1 : 0) - (a.requireFunds ? 1 : 0) || a.delta - b.delta);
    const balances = {};
    for (let i = 1; ; i++) {
        try {
            for (const e of ordered) {
                const b = await applyBalanceOnce(User, e.uid, e.delta, refId, { requireFunds: e.requireFunds });
                if (b !== null) balances[e.uid] = b;
            }
            return balances;
        } catch (err) {
            if (err.code === 'INSUFFICIENT_FUNDS' || i >= attempts) throw err;
            await new Promise((r) => setTimeout(r, 150 * i));
        }
    }
}

/** insertMany that tolerates replays (duplicate _id) and only logs real failures. */
async function insertIgnoreDup(Model, docs, label) {
    if (!Model || !docs.length) return;
    try {
        await Model.insertMany(docs, { ordered: false });
    } catch (e) {
        if (!isDupKey(e)) console.warn(`[PAYMENT] ${label} log failed:`, e.message);
    }
}

module.exports = { toIqd, isDupKey, exposed, InsufficientFundsError, applyBalanceOnce, applyDeltasOnce, insertIgnoreDup };
