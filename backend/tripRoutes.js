const express = require('express');
const logger = require('./lib/logger');
const router = express.Router();
const rateLimit = require('express-rate-limit');
const mongoose = require('mongoose');
const G = require('./middleware/trip_security_guard');
const { requireUser, requireSelfOrAdmin, bindBodyIdentity, requireActiveUser } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { toIqd, isDupKey, exposed, applyDeltasOnce, insertIgnoreDup } = require('./lib/payment_ledger');
const AdvancedFeatures = require('./advanced_features');
const fareCalc = require('./lib/fare_calc');
const { normalizePaymentMethod, isElectronic } = require('./lib/payment_method');
const { urgentFeeFromSettings } = require('./lib/trip_rush_routes');
const { findOtherActiveTrip, keepClaimOrRelease } = require('./lib/trip_accept');
const { couponConsumedForTrip } = require('./lib/coupon_usage');
const bt = require('./lib/baghdad_time');

const tripCreationLimiter = rateLimit({
    windowMs: 60 * 1000,
    max: 3,
    keyGenerator: (req) => (req.user && req.user.uid) || req.ip,
    message: { error: "لقد قمت بطلبات كثيرة، حاول بعد دقيقة" }
});

const formatUserData = (user) => {
    if (!user) return null;
    const pCode   = user.provinceCode   || (user.additionalData && user.additionalData.provinceCode)   || "";
    const pLetter = user.plateLetter    || (user.additionalData && user.additionalData.plateLetter)    || "";
    const pName   = user.provinceName   || (user.additionalData && user.additionalData.provinceName)   || "";
    const pNum    = user.plateNumber    || (user.additionalData && user.additionalData.plateNumber)    || "";
    const finalPlate = pNum || pCode || "";
    return {
        uid: user.uid, id: user.uid, name: user.name || "", phone: user.phone || "",
        vehicleModel: user.carModel || user.vehicleModel || (user.additionalData && user.additionalData.carModel) || "سيارة",
        vehicleColor: user.carColor || user.vehicleColor || (user.additionalData && user.additionalData.carColor) || "غير محدد",
        vehicleType:  user.vehicleType  || (user.additionalData && user.additionalData.carType) || "car",
        vehicleYear:  user.vehicleYear  || (user.additionalData && user.additionalData.vehicleYear) || "",
        plateNumber: finalPlate, plateLetter: pLetter, provinceCode: pCode, provinceName: pName,
        profileImage: user.profileImage || (user.additionalData && user.additionalData.profileImage) || "",
        profilePicture: user.profileImage || "",
        vehicleImage: user.carImage || user.vehicleImage || (user.additionalData && user.additionalData.carImage) || "",
        rating: user.averageRating || user.rating || 0,
        userType: user.userType || "driver",
    };
};

const TripLock = new Map();

module.exports = (models, io, redisManager, notificationService) => {

    
    const enrichTripData = async (trip) => {
        if (!trip) return null;
        const tripObj = trip.toObject ? trip.toObject() : trip;
        const [driver, rider] = await Promise.all([
            tripObj.driverId ? models.User.findOne({ uid: tripObj.driverId }).lean() : null,
            tripObj.riderId  ? models.User.findOne({ uid: tripObj.riderId  }).lean() : null,
        ]);
        return { ...tripObj, driver: formatUserData(driver), rider: formatUserData(rider) };
    };

    
    const processTripPayment = async (req, res) => {
        const { tripId } = req.params;
        const { Trip, User, AppSettings, WalletTransaction, Transaction } = models;
        // paymentAmountGuard already rejects NaN / negative / > 10M; toIqd forces an integer.
        const received = toIqd(req.body && req.body.receivedAmount);
        let lockHeld = false;
        let trip = null;

        logger.debug(`[PAYMENT] Starting process for Trip: ${tripId}, Received: ${received}`);

        try {
            trip = await Trip.findOne({ _id: tripId });
            if (!trip) {
                logger.error(`[PAYMENT ERROR] Trip not found: ${tripId}`);
                return res.status(404).json({ success: false, error: 'الرحلة غير موجودة' });
            }

            if (trip.get('paymentStatus') === 'paid') {
                return res.status(200).json({ success: true, message: 'تم دفع الرحلة مسبقاً' });
            }
            if (!trip.driverId || ['pending', 'cancelled'].includes(trip.status)) {
                return res.status(409).json({ success: false, error: 'الرحلة غير قابلة للدفع في حالتها الحالية' });
            }
            // 🔒 قفل ذري: طلبان متزامنان لنفس الرحلة لا يمرّان معاً. القفل ينتهي تلقائياً بعد دقيقتين.
            // يرجع المستند بعد القفل (+ خطة الدفع المحفوظة لو محاولة سابقة انقطعت في المنتصف).
            const claimed = await Trip.findOneAndUpdate(
                { _id: tripId, paymentStatus: { $ne: 'paid' },
                  $or: [{ paymentLock: { $ne: true } }, { paymentLockAt: { $lt: new Date(Date.now() - 120000) } }] },
                { $set: { paymentLock: true, paymentLockAt: new Date() } },
                { new: true }
            ).select('+paymentPlan');
            if (!claimed) {
                return res.status(409).json({ success: false, error: 'جاري معالجة الدفع لهذه الرحلة' });
            }
            trip = claimed;
            lockHeld = true;

            const [driver, rider, settings] = await Promise.all([
                User.findOne({ uid: trip.driverId }),
                User.findOne({ uid: trip.riderId }),
                AppSettings.findOne({ _id: 'app_pricing' }).lean()
            ]);

            if (!driver) throw exposed('لم يتم العثور على بيانات السائق');
            if (!rider)  throw exposed('لم يتم العثور على بيانات الراكب');

            // كل المبالغ أعداد صحيحة (IQD) — لا floats في مسار الفلوس
            const discountAmount    = toIqd(trip.discountAmount);
            const trueOriginalFare  = toIqd(trip.originalFare) || toIqd(trip.fare);
            const fareAfterDiscount = toIqd(trip.fare);
            const finalFare         = toIqd(trip.newFare)      || fareAfterDiscount;

            const threshold = settings?.commission?.thresholdIqD  ?? 10000;
            const rateAbove = (settings?.commission?.aboveThreshold ?? 8)  / 100;
            const rateBelow = (settings?.commission?.belowThreshold ?? 10) / 100;
            const minComm   = settings?.commission?.minimumIqD ?? 500;
            const maxComm   = settings?.commission?.maximumIqD ?? 5000;

            const commissionRate = trueOriginalFare >= threshold ? rateAbove : rateBelow;
            let commissionAmount = Math.round(trueOriginalFare * commissionRate);

            const now      = new Date();
            const isExempt = (driver.isCommissionExempt === true &&
                (!driver.commissionExemptUntil || new Date(driver.commissionExemptUntil) > now))
                || driver.stickerStatus === 'approved';

            if (isExempt) {
                commissionAmount = 0;
                logger.debug(`🎯 [COMMISSION EXEMPT] Driver ${trip.driverId} | isCommissionExempt=${driver.isCommissionExempt} | stickerStatus=${driver.stickerStatus}`);
            } else {
                commissionAmount = Math.round(commissionAmount / 250) * 250;
                commissionAmount = Math.max(minComm, Math.min(maxComm, commissionAmount));
            }
            commissionAmount = toIqd(commissionAmount);

            logger.debug(`[PAYMENT] origFare=${trueOriginalFare}, afterDiscount=${fareAfterDiscount}, discount=${discountAmount}, commission=${commissionAmount}`);

            const changeAmount = received > finalFare ? received - finalFare : 0;
            if (changeAmount > G.MAX_CHANGE_IQD()) {
                logger.warn(`🚨 [PAYMENT] suspicious change=${changeAmount} trip=${tripId} driver=${trip.driverId}`);
                await Trip.updateOne({ _id: tripId }, { $set: { paymentLock: false } });
                return res.status(400).json({ success: false, error: 'قيمة الفكة غير منطقية' });
            }
            // وضع monitor: نداء بلا JWT يحرّك فكة بين الأرصدة ⇒ يُسجَّل للمراقبة قبل تفعيل enforce
            if (!req.user && changeAmount > 0) {
                logger.warn(`[PAYMENT-ANON] change=${changeAmount} trip=${tripId} ip=${req.ip}`);
            }

            const transactions = [];
            let riderDelta = 0;
            let driverDelta = 0;

            if (normalizePaymentMethod(trip.paymentMethod) === null) {
                logger.warn(`[PAYMENT-METHOD] unknown value "${String(trip.paymentMethod).slice(0, 20)}" on trip=${tripId} treated as cash`);
            }
            if (isElectronic(trip.paymentMethod)) {
                const driverEarnings = trueOriginalFare - commissionAmount;
                riderDelta  -= fareAfterDiscount;
                driverDelta += driverEarnings; // wallet trip: driver nets original - commission; the company absorbs the discount

                transactions.push(
                    { userId: trip.riderId,  amount: -fareAfterDiscount,               type: 'trip_payment',           reason: 'trip_payment',           description: `دفع رحلة #${tripId.substring(0,8)} عبر المحفظة` },
                    { userId: trip.driverId, amount: driverEarnings,   type: 'trip_earning',           reason: 'trip_earning',            description: `كسب رحلة #${tripId.substring(0,8)}` }
                );
                if (commissionAmount > 0) {
                    transactions.push({ userId: trip.driverId, amount: -commissionAmount, type: 'commission', reason: 'commission', description: `عمولة رحلة #${tripId.substring(0,8)}` });
                }
            } else {
                driverDelta += -commissionAmount + discountAmount;

                if (commissionAmount > 0) {
                    transactions.push({ userId: trip.driverId, amount: -commissionAmount, type: 'commission', reason: 'commission', description: `عمولة كاش رحلة #${tripId.substring(0,8)}` });
                }
                if (discountAmount > 0) {
                    transactions.push({
                        userId: trip.driverId,
                        amount: discountAmount,
                        type: 'discount_reimbursement',
                        reason: 'discount_reimbursement',
                        description: `تعويض خصم كاش رحلة #${tripId.substring(0,8)} — كود: ${trip.discountCode || ''}`
                    });
                }

                if (changeAmount > 0) {
                    driverDelta -= changeAmount;
                    riderDelta  += changeAmount;
                    transactions.push(
                        { userId: trip.driverId, amount: -changeAmount, type: 'change_transfer', reason: 'change_transfer', description: `فكة رحلة #${tripId.substring(0,8)} → للراكب` },
                        { userId: trip.riderId,  amount:  changeAmount, type: 'change_received',  reason: 'change_received',  description: `فكة مستلمة رحلة #${tripId.substring(0,8)}` }
                    );
                }
            }

            const driverGets = (isElectronic(trip.paymentMethod))
                ? (trueOriginalFare - commissionAmount)
                : (fareAfterDiscount - commissionAmount + discountAmount - changeAmount);

            // 🧾 خطة الدفع تُحفظ على الرحلة *قبل* تحريك أي رصيد (MongoDB standalone = لا transactions).
            // لو انقطعت العملية في المنتصف، إعادة المحاولة تستعمل نفس الخطة، وعلامات `paidTrips` في كل مستخدم
            // تمنع تطبيق أي طرف مرتين ⇒ الدفع قابل لإعادة المحاولة بأمان (idempotent).
            let plan = trip.get('paymentPlan');
            if (!plan) {
                plan = {
                    riderDelta, driverDelta, received, driverGets, transactions,
                    paymentDetails: {
                        trueOriginalFare, fareAfterDiscount, finalFare,
                        discountAmount, commissionAmount, changeAmount,
                        isCommissionExempt: isExempt,
                    },
                    plannedAt: new Date(),
                };
                const saved = await Trip.updateOne(
                    { _id: tripId, paymentPlan: { $exists: false } },
                    { $set: { paymentPlan: plan, paymentState: 'applying' } }
                );
                if (!saved.modifiedCount) {
                    const stored = await Trip.findById(tripId).select('+paymentPlan').lean();
                    if (stored?.paymentPlan) plan = stored.paymentPlan;
                }
            } else {
                logger.warn(`[PAYMENT-RECOVERY] resuming stored plan | trip=${tripId}`);
            }

            // شرط الرصيد عند خصم المحفظة: WALLET_ENFORCE_BALANCE=1 (الافتراضي monitor: يسمح ويسجّل بدل ما يكسر العملاء)
            const enforceFunds = process.env.WALLET_ENFORCE_BALANCE === '1';
            const riderBefore  = Number(rider.balance) || 0;
            if (!enforceFunds && plan.riderDelta < 0 && riderBefore + plan.riderDelta < 0) {
                logger.warn(`[PAYMENT-NEGATIVE] rider=${trip.riderId} balance=${riderBefore} debit=${-plan.riderDelta} trip=${tripId}`);
            }

            const balances = await applyDeltasOnce(User, [
                { uid: trip.riderId,  delta: plan.riderDelta,  requireFunds: enforceFunds },
                { uid: trip.driverId, delta: plan.driverDelta },
            ], tripId);
            const riderFreshBalance  = balances[trip.riderId]  ?? riderBefore;
            const driverFreshBalance = balances[trip.driverId] ?? (Number(driver.balance) || 0);

            // ⚠️ TripSchema هو strict:false وحقول الدفع غير معرّفة فيه: الإسناد المباشر لا يُحفظ — نستعمل trip.set() صراحةً.
            // trip هنا محمَّل بعد القفل (paymentLock=true) فمسحه يُسجَّل كتعديل ويُكتب في DB.
            trip.set({
                paymentStatus:  'paid',
                status:         'completed',
                receivedAmount: plan.received,
                paymentDetails: { ...plan.paymentDetails, processedAt: new Date() },
                driverGets:     plan.driverGets,
                paymentState:   'done',
                paymentLock:    false,
            });
            await trip.save();
            lockHeld = false;

            if (trip.discountCodeId) {
                const { DiscountCode, DiscountCodeUsage } = models;
                try {
                    // _id حتمي ⇒ إعادة تنفيذ الدفع لا تستهلك الكوبون مرتين
                    // POST /discount-codes/apply يستهلك الكوبون عند التطبيق ⇒ لو سُجّل usage لهذه الرحلة لا نستهلكه ثانيةً (1.5)
                    let firstTime = !(await couponConsumedForTrip(DiscountCodeUsage, { tripId: trip._id, riderId: trip.riderId, codeId: trip.discountCodeId }));
                    if (!firstTime) logger.debug(`[PAYMENT] Coupon already consumed for trip=${trip._id} — skipped`);
                    try {
                        if (firstTime) await DiscountCodeUsage?.create({
                            _id: `dcu_pay_${trip._id.toString()}`,
                            userId:         trip.riderId.toString(),
                            codeId:         trip.discountCodeId.toString(),
                            code:           trip.discountCode || '',
                            tripId:         trip._id.toString(),
                            discountAmount: plan.paymentDetails.discountAmount,
                            usedAt:         new Date(),
                        });
                    } catch (dupErr) {
                        if (isDupKey(dupErr)) firstTime = false; else throw dupErr;
                    }
                    if (firstTime) {
                        await DiscountCode?.findOneAndUpdate(
                            { _id: trip.discountCodeId, $expr: { $lt: ['$currentUses', '$maxUses'] } },
                            { $inc: { currentUses: 1 } }
                        );
                        logger.info(`✅ [PAYMENT] Coupon consumed | couponId=${trip.discountCodeId} | rider=${trip.riderId} | discount=${plan.paymentDetails.discountAmount}`);
                    }
                } catch (couponErr) {
                    logger.warn(`⚠️ [PAYMENT] Coupon consumption failed (non-fatal) | couponId=${trip.discountCodeId} | err=${couponErr.message}`);
                }
            }

            // سجل المعاملات: _id حتمي (tripId + index) ⇒ لا تكرار عند إعادة المحاولة
            const txRows = plan.transactions || [];
            const docsFor = (prefix) => txRows.map((t, i) => ({
                _id: `${prefix}_${tripId}_${i}`,
                tripId, status: 'completed', createdAt: new Date(), ...t
            }));
            await insertIgnoreDup(Transaction, docsFor('txn'), 'Txn');
            await insertIgnoreDup(WalletTransaction, docsFor('wt'), 'WalletTxn');

            if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
                await Promise.all([
                    redisManager.client.del(`user:${trip.driverId}`),
                    redisManager.client.del(`user:${trip.riderId}`),
                    redisManager.client.del(`active_trip:${trip.driverId}`),
                    redisManager.client.del(`active_trip:${trip.riderId}`),
                    redisManager.client.del(`trip:${tripId}`),
                ]).catch(e => logger.warn('[PAYMENT] Redis clear:', e.message));
            }

            const reportedDiscount = plan.paymentDetails.discountAmount;
            if (global.io) {
                if (trip.driverId) {
                    global.io.to(`user:${trip.driverId}`).emit('balance_updated', {
                        balance: driverFreshBalance,
                        reason: (reportedDiscount > 0 && !isElectronic(trip.paymentMethod)) ? 'discount_reimbursement' : 'trip_payment'
                    });
                }
                if (trip.riderId && (plan.paymentDetails.changeAmount > 0 || isElectronic(trip.paymentMethod))) {
                    global.io.to(`user:${trip.riderId}`).emit('balance_updated', {
                        balance: riderFreshBalance,
                        reason: 'trip_payment'
                    });
                }
            }

            logger.info(`✅ [PAYMENT] Done | Trip:${tripId} | driver.balance=${driverFreshBalance} | discount_reimbursement=${reportedDiscount}`);
            res.status(200).json({ success: true, message: 'تمت معالجة الدفع بنجاح' });

        } catch (error) {
            // الرصيد غير كافٍ: يحدث قبل تحريك أي رصيد (الترتيب في applyDeltasOnce) ⇒ نلغي الخطة ونفك القفل بلا تعويض
            if (error && error.code === 'INSUFFICIENT_FUNDS') {
                await Trip.updateOne(
                    { _id: tripId, paymentStatus: { $ne: 'paid' } },
                    { $set: { paymentLock: false }, $unset: { paymentPlan: 1, paymentState: 1 } }
                ).catch(e => logger.warn('[PAYMENT] unlock failed:', e.message));
                logger.warn(`[PAYMENT] insufficient rider balance | trip=${tripId} rider=${error.uid}`);
                return res.status(409).json({ success: false, code: 'INSUFFICIENT_BALANCE', error: 'رصيد محفظة الراكب غير كافٍ لإتمام الدفع' });
            }
            logger.error('\n❌❌ [PAYMENT CRITICAL] ─────────────────────────────────────');
            logger.error('CRITICAL PAYMENT ROUTE ERROR:', error.stack || error);
            logger.error('──────────────────────────────────────────────────\n');
            // فك القفل دائماً: الخطة محفوظة وعلامات paidTrips تجعل إعادة المحاولة آمنة (تُكمل الطرف الناقص فقط)
            if (lockHeld) {
                await Trip.updateOne(
                    { _id: tripId, paymentStatus: { $ne: 'paid' } },
                    { $set: { paymentLock: false } }
                ).catch(e => logger.warn('[PAYMENT] unlock failed:', e.message));
            }
            res.status(500).json({
                success: false,
                message: 'Internal Server Error',
                error:   error.expose ? error.message : 'تعذّر إتمام الدفع، حاول مرة أخرى',
            });
        }
    };


    router.get('/active/:userId', requireSelfOrAdmin('userId'), async (req, res) => {
        try {
            const { userId } = req.params;
            const trip = await models.Trip.findOne({
                $or: [{ riderId: userId }, { driverId: userId }],
                status: { $in: ['pending', 'accepted', 'in_progress', 'driver_arrived'] },
            }).sort({ createdAt: -1 });
            if (!trip) return res.json({ trip: null });
            const fullTrip = await enrichTripData(trip);
            res.json({ trip: fullTrip });
        } catch (error) {
            logger.error('❌ Active trip error:', error);
            res.json({ trip: null });
        }
    });

    
    router.get('/:id', G.partyOrNearby('id'), async (req, res) => {
        try {
            const trip = await models.Trip.findOne({ $or: [{ _id: req.params.id }, { tripCode: req.params.id }] });
            if (!trip) return res.status(404).json({ error: 'Trip not found' });
            const fullTrip = await enrichTripData(trip);
            res.json({ success: true, trip: fullTrip });
        } catch (error) {
            res.status(500).json({ error: error.message });
        }
    });

    
    router.post('/:id/accept', limiters.financial, G.partyOrNearby('id'), ...G.acceptGuard, async (req, res) => {
        const { id: tripId } = req.params;
        const { driverId }   = req.body;
        let ownsLock = false; // only the request that took the in-memory lock may release it
        const busyReply = (otherId) => {
            logger.warn(`[ACCEPT-BUSY] driver=${driverId} trip=${tripId} other=${otherId}`);
            return res.status(409).json({ error: 'Driver already has an active trip', code: 'DRIVER_BUSY' });
        };
        try {
            if (TripLock.has(tripId)) return res.status(409).json({ error: 'Trip is being processed' });
            TripLock.set(tripId, { driverId, timestamp: Date.now() });
            ownsLock = true;
            const driver = await models.User.findOne({ uid: driverId }).lean();
            if (!driver) throw exposed('Driver not found');
            if (driver.isApproved === false || driver.isBanned || driver.isSuspended) throw exposed('Driver not eligible');
            // One active trip per driver: cheap pre-check, then an atomic claim, then a post-claim re-check (see lib/trip_accept.js).
            const busy = await findOtherActiveTrip(models.Trip, driverId, tripId);
            if (busy) return busyReply(busy._id);
            const trip = await models.Trip.findOneAndUpdate(
                { _id: tripId, status: 'pending' },
                { $set: { status: 'accepted', driverId, driverName: driver.name, driverPhone: driver.phone, acceptedAt: new Date() } },
                { new: true }
            );
            if (!trip) throw exposed('Trip already taken by another driver');
            if (!(await keepClaimOrRelease(models.Trip, trip))) return busyReply('concurrent');
            if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
                await Promise.all([
                    redisManager.client.del(`active_trip:${driverId}`),
                    redisManager.client.del(`active_trip:${trip.riderId}`),
                ]).catch(e => logger.warn('[ACCEPT] Redis clear:', e.message));
            }
            const fullTrip = await enrichTripData(trip);
            if (global.io) {
                global.io.to(`user:${trip.riderId}`).emit('trip_accepted', { tripId: trip._id.toString(), driver: fullTrip.driver });
            }
            try {
                if (notificationService && typeof notificationService.sendToUser === 'function') {
                    await notificationService.sendToUser(trip.riderId,
                        { title: '🚗 تم قبول الرحلة', body: `السائق ${driver.name} في الطريق إليك` },
                        { type: 'trip_accepted', tripId: trip._id.toString() }
                    );
                }
            } catch (pushError) { logger.error('❌ Push Notification Error:', pushError); }
            res.json({ success: true, trip: fullTrip });
        } catch (error) {
            logger.error('❌ Acceptance Error:', error);
            res.status(400).json({ error: error.expose ? error.message : 'Failed to accept trip' });
        } finally {
            if (ownsLock) TripLock.delete(tripId);
        }
    });

    
    router.post('/:tripId/process-payment', limiters.financial, G.driverOnly((r) => r.params.tripId), G.paymentAmountGuard, processTripPayment);

    
    require('./lib/trip_rush_routes')(router, { models, G, notificationService });

    
    // ── Post-creation route/fare changes: the server is the fare authority (see lib/fare_calc.js) ──
    const TERMINAL_STATUSES = ['completed', 'cancelled'];
    // No route/fare change once the trip is over or its payment has started (plan/lock are written by processTripPayment).
    const isTripLockedForChanges = (trip) =>
        TERMINAL_STATUSES.includes(trip.status) ||
        trip.get('paymentStatus') === 'paid' ||
        trip.get('paymentLock') === true ||
        !!trip.get('paymentPlan');

    // Authoritative quote for a changed route. Pricing settings unreadable → null (callers keep the current fare).
    const quoteRouteChange = async (trip, { dest, stops, clientKm, waitingMinutes, previous = null }) => {
        let settings;
        try {
            settings = await models.AppSettings.findById('app_pricing').lean();
        } catch (e) {
            logger.warn('[FARE] pricing settings unavailable:', e.message);
            return null;
        }
        return fareCalc.quoteTripFare({
            settings,
            pickup: fareCalc.cleanPoint(trip.pickupLocation),
            dest,
            stops,
            clientKm,
            waitingMinutes,
            trip: { isPlusTrip: trip.isPlusTrip, isRoundTrip: trip.isRoundTrip, discountAmount: trip.discountAmount, fare: trip.fare },
            urgentFee: trip.isRush ? urgentFeeFromSettings(settings) : 0,
            previous,
        });
    };

    router.post('/driver-approve-changes', G.driverBody(), async (req, res) => {
        try {
            const { tripId, approved } = req.body;
            const trip = await models.Trip.findOne({ _id: tripId }).select('+paymentPlan');
            if (!trip) return res.status(404).json({ success: false, error: 'Trip not found' });
            const pending = trip.pendingChanges;
            if (!pending) {
                return res.status(400).json({ success: false, error: 'No pending changes', debug: { tripId, status: trip.status } });
            }
            if (isTripLockedForChanges(trip)) {
                return res.status(409).json({ success: false, error: 'Trip can no longer be modified' });
            }

            const isApproved = approved === true || approved === 'true';
            const set = { driverApproved: isApproved, destinationChanged: false, updatedAt: new Date() };

            if (isApproved) {
                // Re-derive everything at approval time: pendingChanges is stored data, never trusted blindly.
                const dest = fareCalc.cleanPoint(pending.newDestination) || fareCalc.cleanPoint(trip.destinationLocation);
                if (!dest) return res.status(409).json({ success: false, error: 'Pending destination is invalid' });
                const stops = fareCalc.cleanStops(pending.newAdditionalStops);
                const waitingMinutes = fareCalc.clampWaiting(pending.newWaitingTime ?? trip.waitingTime);
                const prevSnap = pending.oldData || {};
                const previous = fareCalc.cleanPoint(prevSnap.destination) ? {
                    dest: fareCalc.cleanPoint(prevSnap.destination),
                    stops: JSON.parse(JSON.stringify(prevSnap.stops || [])),
                    km: prevSnap.distance,
                    waitingMinutes: prevSnap.waiting ?? 0,
                } : null;
                const quote = await quoteRouteChange(trip, { dest, stops, clientKm: pending.newDistance, waitingMinutes, previous });

                const storedFare = toIqd(pending.newFare);
                let newFare = storedFare;
                if (quote && fareCalc.serverAuthority() && !fareCalc.isWithinTolerance(storedFare, quote.fare)) {
                    logger.warn(`[FARE-CORRECTED] approve trip=${tripId} stored=${storedFare} server=${quote.fare}`);
                    newFare = quote.fare;
                }
                if (!quote || !fareCalc.serverAuthority()) newFare = Math.max(newFare, toIqd(trip.fare));
                if (newFare <= 0) return res.status(409).json({ success: false, error: 'Pending fare is invalid' });

                set.fare = newFare;
                set.distance = (quote && quote.distanceKm) || pending.newDistance || trip.distance;
                set.waitingTime = waitingMinutes;
                // Consumes the rider's single waiting-time edit (only an approved, real change counts; a rejection does not).
                if (waitingMinutes !== fareCalc.clampWaiting(prevSnap.waiting ?? 0)) set.waitingTimeEdited = true;
                if (pending.newDuration) set.estimatedDuration = pending.newDuration;
                if (pending.newAdditionalStops !== undefined) set.additionalStops = quote ? quote.stops : stops;
                // Payment reads originalFare for commission/driver earnings: keep originalFare = fare + discount.
                if (toIqd(trip.originalFare) > 0) set.originalFare = newFare + toIqd(trip.discountAmount);
            } else {
                // The fare is only ever changed on approval, so a rejection restores route data only.
                const old = pending.oldData || {};
                if (fareCalc.cleanPoint(old.destination)) set.destinationLocation = fareCalc.cleanPoint(old.destination);
                if (old.stops !== undefined) set.additionalStops = fareCalc.cleanStops(old.stops);
                if (old.waiting !== undefined && old.waiting !== null) set.waitingTime = fareCalc.clampWaiting(old.waiting);
            }

            // Atomic claim: two concurrent approvals cannot both apply the same pending change.
            const updated = await models.Trip.findOneAndUpdate(
                {
                    _id: tripId,
                    pendingChanges: { $exists: true, $ne: null },
                    paymentStatus: { $ne: 'paid' },
                    paymentLock: { $ne: true },
                    paymentPlan: { $exists: false },
                    status: { $nin: TERMINAL_STATUSES },
                },
                { $set: set, $unset: { pendingChanges: 1 } },
                { new: true }
            );
            if (!updated) return res.status(409).json({ success: false, error: 'Changes already resolved or trip locked' });

            if (updated.riderId) {
                const rider = await models.User.findOne({ uid: updated.riderId }).select('fcmToken').lean();
                if (rider?.fcmToken) {
                    const message = isApproved
                        ? { title: '✅ تم الموافقة', body: 'السائق وافق على التعديلات' }
                        : { title: '❌ تم الرفض', body: 'السائق رفض التعديلات. تم الرجوع للوجهة الأصلية' };
                    notificationService.sendFCM(rider.fcmToken, message,
                        { type: isApproved ? 'trip_changes_approved' : 'trip_changes_rejected', tripId }
                    ).catch((e) => logger.warn('[NOTIFY] rider FCM (trip changes result) failed:', e && e.message));
                }
            }

            if (global.io && updated.riderId) {
                global.io.to(`user:${updated.riderId}`).emit('trip_destination_approved', {
                    tripId: updated._id.toString(), approved: isApproved,
                    fare: updated.fare, distance: updated.distance,
                    estimatedDuration: updated.estimatedDuration,
                    waitingTime: updated.waitingTime ?? 0,
                    waitingTimeEdited: updated.waitingTimeEdited === true,
                    destinationLocation: updated.destinationLocation,
                    additionalStops: updated.additionalStops,
                });
            }
            res.json({ success: true, approved: isApproved, trip: updated.toObject(), message: isApproved ? 'Changes applied' : 'Changes rejected' });
        } catch (error) {
            logger.error('[APPROVAL] Critical error:', error);
            res.status(500).json({ success: false, error: 'Failed to process approval' });
        }
    });

    router.post('/update-destination', G.riderBody(), async (req, res) => {
        try {
            const { tripId, additionalStops, estimatedFare, estimatedDistance, estimatedDuration, newWaitingTime, mainDistanceKm } = req.body;
            const newDestination = fareCalc.cleanPoint(req.body.newDestination);
            if (!newDestination) return res.status(400).json({ success: false, error: 'Invalid destination' });
            const sanitizedStops = fareCalc.cleanStops(additionalStops);

            const trip = await models.Trip.findOne({ _id: tripId }).select('+paymentPlan');
            if (!trip) return res.status(404).json({ success: false, error: 'Trip not found' });
            if (isTripLockedForChanges(trip)) {
                return res.status(409).json({ success: false, error: 'Trip can no longer be modified' });
            }

            const hasWaiting = newWaitingTime !== undefined && newWaitingTime !== null;
            // Route BEFORE this edit (the original snapshot if an earlier edit is still pending): the fare moves by the difference.
            const prevSnap = (trip.pendingChanges && trip.pendingChanges.oldData) || null;
            const previous = {
                dest: fareCalc.cleanPoint(prevSnap ? prevSnap.destination : trip.destinationLocation),
                stops: JSON.parse(JSON.stringify((prevSnap ? prevSnap.stops : trip.additionalStops) || [])),
                km: prevSnap ? prevSnap.distance : trip.distance,
                waitingMinutes: prevSnap ? (prevSnap.waiting ?? 0) : (trip.waitingTime ?? 0),
            };
            const waitingMinutes = fareCalc.clampWaiting(hasWaiting ? newWaitingTime : trip.waitingTime);
            // The rider may change the waiting time once per trip: after an approved change it is locked.
            if (hasWaiting && trip.waitingTimeEdited === true && waitingMinutes !== fareCalc.clampWaiting(previous.waitingMinutes)) {
                return res.status(409).json({ success: false, code: 'WAITING_TIME_ALREADY_EDITED', error: 'Waiting time can only be edited once' });
            }
            // Main leg (pickup → destination) only. Older app builds sent the whole path (incl. the stop) as `estimatedDistance`:
            // with a stop present that value is not usable as the main leg, so the server estimates it instead.
            const clientMainKm = mainDistanceKm !== undefined && mainDistanceKm !== null
                ? mainDistanceKm
                : (sanitizedStops.length === 0 ? estimatedDistance : null);
            const quote = await quoteRouteChange(trip, {
                dest: newDestination, stops: sanitizedStops, clientKm: clientMainKm, waitingMinutes, previous,
            });
            // Stops carry the trusted segment km so the next edit can price them (removal / move).
            const finalStops = quote ? quote.stops : sanitizedStops;

            // The client fare is a hint only: the server price wins (FARE_SERVER_AUTHORITY=0 restores the legacy behaviour).
            const currentFare = toIqd(trip.fare);
            const clientFare = toIqd(estimatedFare);
            let finalFare;
            if (!quote) finalFare = currentFare;
            else if (fareCalc.serverAuthority()) finalFare = quote.fare;
            else finalFare = Math.max(clientFare || quote.fare, currentFare);
            if (quote && clientFare > 0 && !fareCalc.isWithinTolerance(clientFare, finalFare)) {
                logger.warn(`[FARE-CORRECTED] trip=${tripId} client=${clientFare} server=${finalFare} km=${quote.distanceKm} straight=${quote.straightKm} notes=${quote.notes.join('|') || '-'} rider=${trip.riderId}`);
            }

            // A second request while one is still pending must not overwrite the ORIGINAL snapshot
            // (otherwise a rejection would "restore" the unapproved destination).
            const oldData = (trip.pendingChanges && trip.pendingChanges.oldData) || {
                destination: { lat: trip.destinationLocation?.lat, lng: trip.destinationLocation?.lng, address: trip.destinationLocation?.address },
                stops: trip.additionalStops ? [...trip.additionalStops] : [],
                fare: trip.fare, distance: trip.distance, duration: trip.estimatedDuration,
                waiting: trip.waitingTime ?? 0,
            };

            trip.destinationLocation   = newDestination;
            trip.additionalStops       = finalStops;
            trip.destinationChanged    = true;
            trip.destinationChangedAt  = new Date();
            trip.driverApproved        = null;
            trip.pendingChanges = {
                newFare: finalFare,
                newDistance: (quote && quote.distanceKm) || trip.distance,
                newDuration: Number(estimatedDuration) > 0 ? Number(estimatedDuration) : trip.estimatedDuration,
                newDestination,
                newWaitingTime: hasWaiting ? waitingMinutes : (trip.waitingTime ?? 0),
                newAdditionalStops: finalStops, oldData
            };
            if (hasWaiting) trip.waitingTime = waitingMinutes;

            await trip.save();

            if (global.io && trip.driverId) {
                global.io.to(`driver:${trip.driverId}`).emit('trip_destination_changed', {
                    tripId: trip._id.toString(), newDestination, newFare: finalFare, pendingChanges: trip.pendingChanges,
                });
            }
            if (trip.driverId) {
                const driver = await models.User.findOne({ uid: trip.driverId }).select('fcmToken').lean();
                if (driver?.fcmToken) {
                    notificationService.sendFCM(driver.fcmToken,
                        { title: '🔄 تعديل على الرحلة', body: 'الراكب قام بتعديل الوجهة. يرجى المراجعة والموافقة' },
                        { type: 'trip_destination_changed', tripId, action: 'show_approval_dialog', newFare: String(finalFare) }
                    ).catch((e) => logger.warn('[NOTIFY] driver FCM (destination changed) failed:', e && e.message));
                }
            }
            res.json({ success: true, message: 'Trip updated, waiting for driver approval', newFare: finalFare });
        } catch (error) {
            logger.error('[UPDATE DEST] Critical error:', error);
            res.status(500).json({ success: false, error: 'Failed to update destination' });
        }
    });

    
    router.patch('/:id/status', G.party('id'), G.statusGuard, async (req, res) => {
        try {
            const { status } = req.body;
            const oldTrip = await models.Trip.findOne({ $or: [{ _id: req.params.id }, { tripCode: req.params.id }] })
                .select('discountCode paymentStatus riderId driverId driverName').lean();
            const trip = await models.Trip.findOneAndUpdate(
                { $or: [{ _id: req.params.id }, { tripCode: req.params.id }] },
                { status, updatedAt: new Date(),
                  ...(status === 'driver_arrived'  && { arrivedAt:   new Date() }),
                  ...(status === 'in_progress'     && { startedAt:   new Date() }),
                  ...(status === 'completed'        && { completedAt: new Date() }) },
                { new: true }
            );
            if (!trip) return res.status(404).json({ error: 'Trip not found' });
            const fullTrip = await enrichTripData(trip);
            if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
                try {
                    await redisManager.client.del(`trip:${trip._id}`);
                    if (trip.riderId)  await redisManager.client.del(`active_trip:${trip.riderId}`);
                    if (trip.driverId) await redisManager.client.del(`active_trip:${trip.driverId}`);
                } catch (e) { logger.debug('[CACHE] redis invalidate after status update:', e && e.message); }
            }
            if (global.io) {
                global.io.to(trip._id.toString()).emit('trip_status_changed', { tripId: trip._id.toString(), status, trip: fullTrip });
            }
            if (status === 'cancelled' && oldTrip?.discountCode && oldTrip?.paymentStatus !== 'paid') {
                try {
                    if (models.DiscountCode) {
                        await models.DiscountCode.updateOne({ code: oldTrip.discountCode.toUpperCase() }, { $inc: { currentUses: -1 } });
                        logger.info(`↩️ [DISCOUNT ROLLBACK/status] code=${oldTrip.discountCode}`);
                    }
                } catch (e) { logger.warn('[DISCOUNT ROLLBACK/status]:', e.message); }
            }
            if (trip.riderId && ['driver_arrived', 'in_progress', 'completed'].includes(status)) {
                const driverName = trip.driverName || fullTrip.driver?.name || 'السائق';
                notificationService.notifyTripStatusUpdate(trip._id.toString(), status, trip.riderId, driverName).catch((e) => logger.warn('[NOTIFY] rider status notification failed:', e && e.message));
            }
            res.json({ success: true, trip: fullTrip });
        } catch (error) {
            res.status(500).json({ error: error.message });
        }
    });

    
    router.patch('/:id', G.party('id'), G.patchSanitizer, G.statusGuard, async (req, res) => {
        try {
            const trip = await models.Trip.findOneAndUpdate(
                { $or: [{ _id: req.params.id }, { tripCode: req.params.id }] },
                { ...req.body, updatedAt: new Date() },
                { new: true }
            );
            if (!trip) return res.status(404).json({ error: 'Trip not found' });
            if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
                try {
                    await redisManager.client.del(`trip:${trip._id}`);
                    if (trip.riderId)  await redisManager.client.del(`active_trip:${trip.riderId}`);
                    if (trip.driverId) await redisManager.client.del(`active_trip:${trip.driverId}`);
                } catch (e) { logger.debug('[CACHE] redis invalidate after trip patch:', e && e.message); }
            }
            if (req.body.status) {
                const fullTrip = await enrichTripData(trip);
                if (req.body.status === 'cancelled') {
                    const targetId = req.body.cancelledBy === trip.driverId ? trip.riderId : trip.driverId;
                    if (targetId) {
                        notificationService.sendToUser(targetId, { title: 'إلغاء الرحلة', body: 'تم إلغاء الرحلة' }, { type: 'trip_cancelled', tripId: trip._id.toString() }).catch((e) => logger.warn('[NOTIFY] cancel notification failed:', e && e.message));
                    }
                    if (global.io) global.io.to(trip._id.toString()).emit('trip_cancelled', { tripId: trip._id.toString() });
                    if (trip.discountCode && trip.paymentStatus !== 'paid') {
                        try {
                            if (models.DiscountCode) {
                                await models.DiscountCode.updateOne({ code: trip.discountCode.toUpperCase() }, { $inc: { currentUses: -1 } });
                                logger.info(`↩️ [DISCOUNT ROLLBACK] code=${trip.discountCode}, trip=${trip._id}`);
                            }
                        } catch (e) { logger.warn('[DISCOUNT ROLLBACK]:', e.message); }
                    }
                } else if (trip.riderId && ['driver_arrived', 'in_progress', 'completed'].includes(req.body.status)) {
                    const driverName = trip.driverName || fullTrip.driver?.name || 'السائق';
                    notificationService.notifyTripStatusUpdate(trip._id.toString(), req.body.status, trip.riderId, driverName).catch((e) => logger.warn('[NOTIFY] rider status notification failed:', e && e.message));
                }
            }
            const fullTrip = await enrichTripData(trip);
            res.json({ success: true, trip: fullTrip });
        } catch (error) {
            res.status(400).json({ error: error.message });
        }
    });

    
    router.get('/history/:userId', requireSelfOrAdmin('userId'), async (req, res) => {
        try {
            const { userId } = req.params;
            const limit = Math.min(Math.max(parseInt(req.query.limit) || 50, 1), 200);
            // `?days=N` (1..90, Baghdad days, today included) trims the window for the mobile apps (they send 7).
            // Without it the full history is returned, so existing callers (dashboard/reports) are unaffected.
            // Nothing is ever deleted from the DB.
            const days = Math.min(Math.max(parseInt(req.query.days) || 0, 0), 90);
            const query = {
                $or: [{ riderId: userId }, { driverId: userId }],
                status: { $in: ['completed', 'cancelled'] }
            };
            if (days) query.createdAt = { $gte: bt.startOfBaghdadDaysAgo(days - 1) };
            const rows = await models.Trip.find(query).sort({ createdAt: -1 }).limit(limit).lean();
            // `commission` / `driverEarning` are added only on trips where the caller is the driver — riders never get them.
            const trips = rows.map((t) => {
                if (t.driverId !== userId) return t;
                const done = t.status === 'completed';
                return { ...t, commission: done ? bt.tripCommission(t) : null, driverEarning: done ? bt.tripEarning(t) : null };
            });
            res.json({ success: true, trips });
        } catch (error) {
            logger.error('❌ Trip history error:', error);
            res.status(500).json({ success: false, error: 'Failed to load trips' });
        }
    });

    // Driver earnings overview. Today = since Baghdad midnight, week = last 7 days, month = since the 1st,
    // quarter = last 90 Baghdad days (matches the 3-month trip retention) for the detailed-stats sheet.
    router.get('/earnings/:driverId', requireSelfOrAdmin('driverId'), async (req, res) => {
        try {
            const { driverId } = req.params;
            const now = new Date();
            const todayStart = bt.startOfBaghdadDay(now);
            const weekStart = bt.startOfBaghdadDaysAgo(6, now);
            const monthStart = bt.startOfBaghdadMonth(now);
            const quarterStart = bt.startOfBaghdadDaysAgo(89, now);
            const since = new Date(Math.min(weekStart.getTime(), monthStart.getTime(), quarterStart.getTime()));
            // completedAt null/missing (legacy trips) falls back to createdAt so no completed trip is dropped.
            const trips = await models.Trip.find({
                driverId,
                status: 'completed',
                $or: [{ completedAt: { $gte: since } }, { completedAt: null, createdAt: { $gte: since } }],
            }).select('completedAt createdAt fare originalFare driverGets paymentDetails').limit(20000).lean();

            const acc = { today: { earnings: 0, trips: 0 }, week: { earnings: 0, trips: 0 }, month: { earnings: 0, trips: 0 } };
            const quarter = { earnings: 0, trips: 0, commission: 0, bestDay: null };
            const add = (b, e) => { b.earnings += e; b.trips += 1; };
            let monthCommission = 0;
            const perDay = new Map();
            const perDayQuarter = new Map();
            for (const t of trips) {
                const at = new Date(t.completedAt || t.createdAt);
                const e = bt.tripEarning(t);
                if (at >= todayStart) add(acc.today, e);
                if (at >= weekStart) add(acc.week, e);
                if (at >= monthStart) {
                    add(acc.month, e);
                    monthCommission += bt.tripCommission(t) || 0;
                    const key = bt.baghdadDateKey(at);
                    perDay.set(key, (perDay.get(key) || 0) + e);
                }
                if (at >= quarterStart) {
                    add(quarter, e);
                    quarter.commission += bt.tripCommission(t) || 0;
                    const qk = bt.baghdadDateKey(at);
                    perDayQuarter.set(qk, (perDayQuarter.get(qk) || 0) + e);
                }
            }
            let bestDay = null;
            for (const [date, earnings] of perDay) if (!bestDay || earnings > bestDay.earnings) bestDay = { date, earnings };
            for (const [date, earnings] of perDayQuarter) {
                if (!quarter.bestDay || earnings > quarter.bestDay.earnings) quarter.bestDay = { date, earnings };
            }
            const totalTrips = await models.Trip.countDocuments({ driverId, status: 'completed' });
            res.json({ success: true, ...acc, monthCommission, bestDay, totalTrips, quarter });
        } catch (error) {
            logger.error('❌ Driver earnings error:', error);
            res.status(500).json({ success: false, error: 'Failed to load earnings' });
        }
    });

    
    router.post('/', tripCreationLimiter, requireUser, bindBodyIdentity('riderId'), requireActiveUser, G.createSanitizer, async (req, res) => {
        logger.debug('🔍 [CREATE TRIP] Received riderId:', req.body.riderId);
        try {
            const tripId   = req.body._id || req.body.id || `trip_${Date.now()}_${Math.random().toString(36).substr(2, 5)}`;
            const rawStops = req.body.additionalStops || [];

            if (rawStops.length > 1) {
                return res.status(400).json({ success: false, error: 'مسموح بمحطة إضافية واحدة فقط' });
            }

            // 🛡️ Zero-fare booking guard: the rider app can, under a slow
            // connection, let the driver tap "book" before the fare estimate
            // API call resolves — sending fare: 0/null/undefined here. Creating
            // that trip leads to a driver stuck at payment confirmation with
            // no valid amount to validate against, which was causing incorrect
            // wallet/commission deductions. Reject it outright, with one
            // best-effort server-side recalculation attempt first.
            let incomingFare = Number(req.body.fare);
            if (!Number.isFinite(incomingFare) || incomingFare <= 0) {
                logger.warn(`⚠️ [CREATE TRIP] Zero/invalid fare received from rider=${req.body.riderId}: ${req.body.fare}`);

                let recalculatedFare = null;
                const distanceKm = Number(req.body.distance);

                if (Number.isFinite(distanceKm) && distanceKm > 0) {
                    try {
                        const settings  = await models.AppSettings.findById('app_pricing').lean();
                        const perKmRate = settings?.pricing?.perKmRate    || 750;
                        const minFare   = settings?.pricing?.minimumFare  || 1500;
                        const plusFee   = req.body.isPlusTrip ? (settings?.surcharges?.plusTrip || 500) : 0;
                        const roundPct  = settings?.surcharges?.roundTripPercentage || 50;
                        const waitMins  = Number(req.body.waitingTime) || 0;
                        const waitFee   = waitMins * (settings?.surcharges?.waitingPerMinute || 100);

                        let routeFare = distanceKm * perKmRate;
                        if (routeFare < minFare) routeFare = minFare;
                        if (req.body.isRoundTrip) routeFare += routeFare * (roundPct / 100);

                        const total = routeFare + plusFee + waitFee;
                        recalculatedFare = Math.max(minFare, Math.ceil(total / 250) * 250);
                    } catch (recalcErr) {
                        logger.error('❌ [CREATE TRIP] Server-side fare recalculation failed:', recalcErr.message);
                    }
                }

                if (recalculatedFare && recalculatedFare > 0) {
                    logger.debug(`♻️ [CREATE TRIP] Recalculated fare server-side: ${recalculatedFare} (was ${req.body.fare})`);
                    incomingFare = recalculatedFare;
                    req.body.fare = recalculatedFare;
                } else {
                    return res.status(400).json({
                        success: false,
                        error: 'Invalid fare calculation. Please recalculate before booking.'
                    });
                }
            }

            const incomingCode = req.body.discountCode;
            let resolvedCouponId = null;
            let couponForCap = null;

            if (incomingCode && req.body.riderId) {
                const cleanCode = incomingCode.toUpperCase().trim();
                const userId    = req.body.riderId.toString();

                const coupon = await models.DiscountCode?.findOne({ code: cleanCode }).lean();
                if (!coupon || !coupon.isActive) {
                    return res.status(400).json({ success: false, error: 'كود الخصم غير صالح أو غير مفعّل' });
                }
                // endDate is the "alternate expiry" field per the schema comment
                // and is what /validate + /apply already check; using expiryDate
                // alone here let an admin-shortened endDate slip through at
                // trip-creation time even though the coupon was already expired.
                const effectiveExpiry = coupon.endDate || coupon.expiryDate;
                if (effectiveExpiry && new Date(effectiveExpiry) < new Date()) {
                    return res.status(400).json({ success: false, error: 'كود الخصم منتهي الصلاحية' });
                }

                if (coupon.currentUses >= coupon.maxUses) {
                    return res.status(400).json({ success: false, error: 'تم استخدام الكود بالكامل' });
                }

                const perUserLimit = parseInt(coupon.usagesPerUser ?? coupon.usagePerUser ?? 1, 10);
                if (perUserLimit > 0) {
                    const userUses = await models.DiscountCodeUsage?.countDocuments({
                        codeId: coupon._id.toString(),
                        userId: userId,
                    }) || 0;
                    if (userUses >= perUserLimit) {
                        return res.status(400).json({ success: false, error: 'لقد استخدمت هذا الكود من قبل' });
                    }
                }

                resolvedCouponId = coupon._id.toString();
                couponForCap = coupon;
                logger.debug(`🔒 [CREATE TRIP] Coupon validated (not yet consumed): code=${cleanCode}, couponId=${resolvedCouponId}, userId=${userId}`);
            }

            // 🛡️ منع التلاعب بالخصم/السعر الأصلي: بدون كوبون صالح لا يوجد خصم، ومع كوبون لا يتجاوز قيمته
            const tripBody = { ...req.body };
            const baseFare = Number(tripBody.fare) || 0;
            if (couponForCap) {
                const cap = Number(couponForCap.discountAmount) || 0;
                const dAmt = cap > 0 ? Math.min(Math.max(Number(tripBody.discountAmount) || 0, 0), cap) : Math.max(Number(tripBody.discountAmount) || 0, 0);
                tripBody.discountAmount = dAmt;
                tripBody.originalFare = Math.min(Math.max(Number(tripBody.originalFare) || baseFare, baseFare), baseFare + dAmt);
            } else {
                delete tripBody.discountAmount; delete tripBody.discountCode; delete tripBody.discountCodeId;
                tripBody.originalFare = baseFare;
            }
            // Never trust a client-supplied nearbyDriverIds: recompute from live, available drivers.
            const pickupLat = Number(tripBody.pickupLocation?.lat);
            const pickupLng = Number(tripBody.pickupLocation?.lng);

            let verifiedNearbyDriverIds = [];
            if (Number.isFinite(pickupLat) && Number.isFinite(pickupLng)) {
              const matched = await AdvancedFeatures.findBestDriver({
                lat: pickupLat,
                lng: pickupLng,
                radiusKm: 10,
                isPlusTrip: Boolean(tripBody.isPlusTrip),
                maxDrivers: 10,
              });
              verifiedNearbyDriverIds = matched.map((d) => String(d.driverId));
            }
            tripBody.nearbyDriverIds = verifiedNearbyDriverIds;

            // paymentMethod: 'cash' | 'app' ('wallet' is a legacy alias of 'app'); unknown values fall back to cash (logged), never rejected.
            const normalizedMethod = normalizePaymentMethod(tripBody.paymentMethod);
            if (normalizedMethod === null) {
                logger.warn(`[PAYMENT-METHOD] unknown value "${String(tripBody.paymentMethod).slice(0, 20)}" coerced to cash rider=${tripBody.riderId}`);
            }
            tripBody.paymentMethod = normalizedMethod || 'cash';
            const trip = new models.Trip({
                ...tripBody,
                additionalStops: rawStops.slice(0, 1),
                _id: tripId,
                ...(resolvedCouponId && { discountCodeId: resolvedCouponId }),
                status: 'pending',
                createdAt: new Date()
            });
            await trip.save();
            logger.info('✅ [CREATE TRIP] Saved:', trip._id, '| discountCodeId:', trip.discountCodeId || 'none');

            if (verifiedNearbyDriverIds.length > 0) {
                notificationService.notifyNearbyDrivers(verifiedNearbyDriverIds, {
                    tripId:           trip._id.toString(),
                    id:               trip._id.toString(),
                    fare:             trip.fare,
                    originalFare:     trip.originalFare || trip.fare,
                    discountAmount:   trip.discountAmount || 0,
                    discountCode:     trip.discountCode || '',
                    distance:         trip.distance,
                    paymentMethod:    trip.paymentMethod || 'cash',
                    riderType:        trip.riderType || 'regularTaxi',
                    isPlusTrip:       trip.isPlusTrip || false,
                    isRoundTrip:      trip.isRoundTrip || false,
                    isRush:           trip.isRush || false,
                    waitingTime:      trip.waitingTime || 0,
                    estimatedDuration: trip.estimatedDuration || 1,
                    pickupLocation:   trip.pickupLocation,
                    pickupAddress:    trip.pickupLocation?.address,
                    pickupLat:        trip.pickupLocation?.lat,
                    pickupLng:        trip.pickupLocation?.lng,
                    destinationLocation: trip.destinationLocation,
                    destinationAddress:  trip.destinationLocation?.address,
                    destinationLat:      trip.destinationLocation?.lat,
                    destinationLng:      trip.destinationLocation?.lng,
                    additionalStops:  trip.additionalStops || [],
                    notes:            trip.notes || ''
                }).catch((e) => logger.warn('[NOTIFY] nearby drivers new-trip failed:', e && e.message));
            }
            res.status(201).json({ success: true, trip });
        } catch (error) {
            logger.error('❌ [CREATE TRIP] Error:', error);
            res.status(400).json({ error: error.message });
        }
    });

    return router;
};