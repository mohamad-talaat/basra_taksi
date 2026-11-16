'use strict';
/**
 * lib/payment_sweeper.js - finishes trip payments left in `paymentState:'applying'` (process crash / timeout
 * between "plan saved" and "trip marked paid"). MongoDB is standalone (no transactions), so recovery relies on the
 * idempotency markers: `applyDeltasOnce` skips every leg already applied for this tripId.
 *
 * Safety rules:
 *  - only plans older than STUCK_AFTER_MS (5 min) and whose payment lock is free/expired (same lock as processTripPayment);
 *  - only plans younger than PAYMENT_SWEEP_MAX_AGE_H (default 2h): the per-user marker ring keeps just the last 25
 *    refIds, so an older plan could be re-applied twice -> those are only reported (once) for manual review;
 *  - INSUFFICIENT_FUNDS (WALLET_ENFORCE_BALANCE=1) happens before any balance moves -> plan is cleared, lock released.
 */
const { applyDeltasOnce, insertIgnoreDup, isDupKey } = require('./payment_ledger');
const { couponConsumedForTrip } = require('./coupon_usage');

const STUCK_AFTER_MS = 5 * 60 * 1000;
const LOCK_TTL_MS = 120 * 1000; // same TTL processTripPayment uses
const BATCH = 20;
const reportedStale = new Set();

const maxAgeMs = () => Math.max(1, Number(process.env.PAYMENT_SWEEP_MAX_AGE_H) || 2) * 3600 * 1000;

async function finishOne(models, redisManager, tripId) {
    const { Trip, User, Transaction, WalletTransaction, DiscountCode, DiscountCodeUsage } = models;
    const now = Date.now();

    // claim = same atomic lock as the payment route, so a live request and the sweeper never run together
    const trip = await Trip.findOneAndUpdate(
        {
            _id: tripId, paymentState: 'applying', paymentStatus: { $ne: 'paid' },
            $or: [{ paymentLock: { $ne: true } }, { paymentLockAt: { $lt: new Date(now - LOCK_TTL_MS) } }],
        },
        { $set: { paymentLock: true, paymentLockAt: new Date() } },
        { new: true }
    ).select('+paymentPlan').lean();
    if (!trip) return 'skipped';

    const plan = trip.paymentPlan;
    if (!plan || !trip.riderId || !trip.driverId) {
        await Trip.updateOne({ _id: tripId }, { $set: { paymentLock: false } });
        console.warn(`[PAYMENT-SWEEP] trip=${tripId} has no usable plan - left for manual review`);
        return 'skipped';
    }

    try {
        const enforceFunds = process.env.WALLET_ENFORCE_BALANCE === '1';
        const balances = await applyDeltasOnce(User, [
            { uid: trip.riderId, delta: plan.riderDelta, requireFunds: enforceFunds },
            { uid: trip.driverId, delta: plan.driverDelta },
        ], tripId);

        await Trip.updateOne(
            { _id: tripId, paymentStatus: { $ne: 'paid' } },
            {
                $set: {
                    paymentStatus: 'paid', status: 'completed', receivedAmount: plan.received,
                    paymentDetails: { ...plan.paymentDetails, processedAt: new Date() },
                    driverGets: plan.driverGets, paymentState: 'done', paymentLock: false,
                },
            },
            { strict: false }
        );

        // same deterministic ids as processTripPayment => never double-logged / double-consumed
        if (trip.discountCodeId && DiscountCodeUsage) {
            try {
                if (!(await couponConsumedForTrip(DiscountCodeUsage, { tripId, riderId: trip.riderId, codeId: trip.discountCodeId }))) {
                    await DiscountCodeUsage.create({
                        _id: `dcu_pay_${tripId}`, userId: String(trip.riderId), codeId: String(trip.discountCodeId),
                        code: trip.discountCode || '', tripId: String(tripId),
                        discountAmount: plan.paymentDetails && plan.paymentDetails.discountAmount, usedAt: new Date(),
                    });
                    await DiscountCode.findOneAndUpdate(
                        { _id: trip.discountCodeId, $expr: { $lt: ['$currentUses', '$maxUses'] } },
                        { $inc: { currentUses: 1 } }
                    );
                }
            } catch (couponErr) {
                if (!isDupKey(couponErr)) console.warn(`[PAYMENT-SWEEP] coupon step failed trip=${tripId}:`, couponErr.message);
            }
        }
        const rows = (plan.transactions || []).map((t, i) => ({ tripId, status: 'completed', createdAt: new Date(), ...t, idx: i }));
        await insertIgnoreDup(Transaction, rows.map((r) => ({ ...r, _id: `txn_${tripId}_${r.idx}` })), 'Txn');
        await insertIgnoreDup(WalletTransaction, rows.map((r) => ({ ...r, _id: `wt_${tripId}_${r.idx}` })), 'WalletTxn');

        if (redisManager && redisManager.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
            await Promise.all([
                `user:${trip.driverId}`, `user:${trip.riderId}`, `active_trip:${trip.driverId}`,
                `active_trip:${trip.riderId}`, `trip:${tripId}`,
            ].map((k) => redisManager.client.del(k))).catch((e) => console.warn('[PAYMENT-SWEEP] redis clear:', e.message));
        }
        if (global.io) {
            for (const uid of [trip.driverId, trip.riderId]) {
                if (balances[uid] !== undefined) global.io.to(`user:${uid}`).emit('balance_updated', { balance: balances[uid], reason: 'trip_payment' });
            }
        }
        console.log(`[PAYMENT-SWEEP] completed stuck payment trip=${tripId}`);
        return 'completed';
    } catch (err) {
        if (err && err.code === 'INSUFFICIENT_FUNDS') {
            await Trip.updateOne(
                { _id: tripId, paymentStatus: { $ne: 'paid' } },
                { $set: { paymentLock: false }, $unset: { paymentPlan: 1, paymentState: 1 } }
            );
            console.warn(`[PAYMENT-SWEEP] insufficient rider balance - plan cleared trip=${tripId}`);
            return 'cleared';
        }
        await Trip.updateOne({ _id: tripId, paymentStatus: { $ne: 'paid' } }, { $set: { paymentLock: false } })
            .catch((e) => console.warn('[PAYMENT-SWEEP] unlock failed:', e.message));
        console.error(`[PAYMENT-SWEEP] failed trip=${tripId}:`, err.message);
        return 'failed';
    }
}

/** One pass. Returns counts (used by tests / logs). */
async function sweepStuckPayments({ models, redisManager }) {
    const { Trip } = models;
    const now = Date.now();
    const result = { completed: 0, cleared: 0, failed: 0, skipped: 0, stale: 0 };

    const stuck = await Trip.find({
        paymentState: 'applying', paymentStatus: { $ne: 'paid' },
        'paymentPlan.plannedAt': { $lt: new Date(now - STUCK_AFTER_MS), $gt: new Date(now - maxAgeMs()) },
        $or: [{ paymentLock: { $ne: true } }, { paymentLockAt: { $lt: new Date(now - LOCK_TTL_MS) } }],
    }).select('_id').limit(BATCH).lean();
    for (const t of stuck) result[await finishOne(models, redisManager, String(t._id))]++;

    const stale = await Trip.find({
        paymentState: 'applying', paymentStatus: { $ne: 'paid' },
        'paymentPlan.plannedAt': { $lte: new Date(now - maxAgeMs()) },
    }).select('_id').limit(10).lean();
    for (const t of stale) {
        result.stale++;
        if (!reportedStale.has(String(t._id))) {
            reportedStale.add(String(t._id));
            console.error(`[PAYMENT-SWEEP-STALE] trip=${t._id} stuck in 'applying' beyond the safe auto-recovery window - review manually`);
        }
    }
    return result;
}

function startPaymentSweeper(ctx, { intervalMs = 60 * 1000 } = {}) {
    let running = false;
    const timer = setInterval(async () => {
        if (running) return;
        running = true;
        try {
            const mongoose = require('mongoose');
            if (mongoose.connection.readyState === 1) await sweepStuckPayments(ctx);
        } catch (e) {
            console.error('[PAYMENT-SWEEP] pass failed:', e.message);
        } finally {
            running = false;
        }
    }, intervalMs);
    if (timer.unref) timer.unref();
    return timer;
}

module.exports = { sweepStuckPayments, startPaymentSweeper, finishOne };
