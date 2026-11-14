const express = require('express');
const router = express.Router();
const rateLimit = require('express-rate-limit');
const mongoose = require('mongoose');
const G = require('./middleware/trip_security_guard');
const { requireUser, requireSelfOrAdmin, bindBodyIdentity, requireActiveUser } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');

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
        const { receivedAmount } = req.body;
        const { Trip, User, AppSettings, WalletTransaction, Transaction } = models;
        let lockHeld = false;
        let balancesApplied = false;

        console.log(`[PAYMENT] Starting process for Trip: ${tripId}, Received: ${receivedAmount}`);

        try {
            const trip = await Trip.findOne({ _id: tripId });
            if (!trip) {
                console.error(`[PAYMENT ERROR] Trip not found: ${tripId}`);
                return res.status(404).json({ success: false, error: 'الرحلة غير موجودة' });
            }

            if (trip.get('paymentStatus') === 'paid') {
                return res.status(200).json({ success: true, message: 'تم دفع الرحلة مسبقاً' });
            }
            if (!trip.driverId || ['pending', 'cancelled'].includes(trip.status)) {
                return res.status(409).json({ success: false, error: 'الرحلة غير قابلة للدفع في حالتها الحالية' });
            }
            // 🔒 قفل ذري: طلبان متزامنان لنفس الرحلة لا يمرّان معاً (يمنع double-spend). القفل ينتهي تلقائياً بعد دقيقتين.
            const claim = await Trip.updateOne(
                { _id: tripId, paymentStatus: { $ne: 'paid' },
                  $or: [{ paymentLock: { $ne: true } }, { paymentLockAt: { $lt: new Date(Date.now() - 120000) } }] },
                { $set: { paymentLock: true, paymentLockAt: new Date() } }
            );
            if (!claim.modifiedCount) {
                return res.status(409).json({ success: false, error: 'جاري معالجة الدفع لهذه الرحلة' });
            }
            lockHeld = true;

            const [driver, rider, settings] = await Promise.all([
                User.findOne({ uid: trip.driverId }),
                User.findOne({ uid: trip.riderId }),
                AppSettings.findOne({ _id: 'app_pricing' }).lean()
            ]);

            if (!driver) throw new Error('لم يتم العثور على بيانات السائق');
            if (!rider)  throw new Error('لم يتم العثور على بيانات الراكب');

            
            const discountAmount    = Number(trip.discountAmount)  || 0;
            const trueOriginalFare  = Number(trip.originalFare)    || Number(trip.fare) || 0;
            const fareAfterDiscount = Number(trip.fare)            || 0;
            const finalFare         = Number(trip.newFare)         || fareAfterDiscount;
            const received          = Number(receivedAmount)       || 0;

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
                console.log(`🎯 [COMMISSION EXEMPT] Driver ${trip.driverId} | isCommissionExempt=${driver.isCommissionExempt} | stickerStatus=${driver.stickerStatus}`);
            } else {
                commissionAmount = Math.round(commissionAmount / 250) * 250;
                commissionAmount = Math.max(minComm, Math.min(maxComm, commissionAmount));
            }

            console.log(`[PAYMENT] origFare=${trueOriginalFare}, afterDiscount=${fareAfterDiscount}, discount=${discountAmount}, commission=${commissionAmount}`);

            const riderBefore  = Number(rider.balance)  || 0;
            const driverBefore = Number(driver.balance) || 0;
            const changeAmount = received > finalFare ? received - finalFare : 0;
            if (changeAmount > G.MAX_CHANGE_IQD()) {
                console.warn(`🚨 [PAYMENT] suspicious change=${changeAmount} trip=${tripId} driver=${trip.driverId}`);
                await Trip.updateOne({ _id: tripId }, { $set: { paymentLock: false } });
                return res.status(400).json({ success: false, error: 'قيمة الفكة غير منطقية' });
            }
            const transactions = [];

            if (trip.paymentMethod === 'app' || trip.paymentMethod === 'wallet') {
                
                rider.balance  = (Number(rider.balance)  || 0) - fareAfterDiscount;
                const driverEarnings = trueOriginalFare - commissionAmount;
                driver.balance = (Number(driver.balance) || 0) + driverEarnings + discountAmount;

                transactions.push(
                    { userId: trip.riderId,  amount: -fareAfterDiscount,               type: 'trip_payment',           reason: 'trip_payment',           description: `دفع رحلة #${tripId.substring(0,8)} عبر المحفظة` },
                    { userId: trip.driverId, amount: driverEarnings + discountAmount,   type: 'trip_earning',           reason: 'trip_earning',            description: `كسب رحلة #${tripId.substring(0,8)}` }
                );
                if (commissionAmount > 0) {
                    transactions.push({ userId: trip.driverId, amount: -commissionAmount, type: 'commission', reason: 'commission', description: `عمولة رحلة #${tripId.substring(0,8)}` });
                }
                if (discountAmount > 0) {
                    transactions.push({
                        userId: trip.driverId,
                        amount: discountAmount,
                        type: 'discount_reimbursement',
                        reason: 'discount_reimbursement',
                        description: `تعويض خصم رحلة #${tripId.substring(0,8)} (محفظة) — كود: ${trip.discountCode || ''}`
                    });
                }
            } else {
                
                const netCashEffect = -commissionAmount + discountAmount;
                driver.balance = (Number(driver.balance) || 0) + netCashEffect;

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
                    driver.balance = (Number(driver.balance) || 0) - changeAmount;
                    rider.balance  = (Number(rider.balance)  || 0) + changeAmount;
                    transactions.push(
                        { userId: trip.driverId, amount: -changeAmount, type: 'change_transfer', reason: 'change_transfer', description: `فكة رحلة #${tripId.substring(0,8)} → للراكب` },
                        { userId: trip.riderId,  amount:  changeAmount, type: 'change_received',  reason: 'change_received',  description: `فكة مستلمة رحلة #${tripId.substring(0,8)}` }
                    );
                }
            }

            
            // ⚠️ TripSchema هو strict:false وحقول الدفع غير معرّفة فيه: trip.paymentStatus = 'paid' (إسناد مباشر) لا يُحفظ أبداً
            // (وكان حارس "تم الدفع مسبقاً" لا يعمل). لذلك نستعمل trip.set() صراحةً كي تُكتب في MongoDB.
            const driverGets = (trip.paymentMethod === 'app' || trip.paymentMethod === 'wallet')
                ? (trueOriginalFare - commissionAmount + discountAmount)
                : (fareAfterDiscount - commissionAmount + discountAmount - changeAmount);
            trip.set({
                paymentStatus:  'paid',
                status:         'completed',
                receivedAmount: received,
                paymentDetails: {
                    trueOriginalFare, fareAfterDiscount, finalFare,
                    discountAmount, commissionAmount, changeAmount,
                    isCommissionExempt: isExempt,
                    processedAt: new Date(),
                },
                driverGets,
            });

            // تحديث الأرصدة بـ $inc ذري (بدل save() الذي يكتب فوق تحديثات متزامنة)
            const riderDelta  = (Number(rider.balance)  || 0) - riderBefore;
            const driverDelta = (Number(driver.balance) || 0) - driverBefore;
            if (![riderDelta, driverDelta].every(Number.isFinite)) throw new Error('Invalid balance delta');
            const [riderFresh, driverFresh] = await Promise.all([
                User.findOneAndUpdate({ uid: trip.riderId },  { $inc: { balance: riderDelta } },  { new: true }).select('balance').lean(),
                User.findOneAndUpdate({ uid: trip.driverId }, { $inc: { balance: driverDelta } }, { new: true }).select('balance').lean(),
            ]);
            balancesApplied = true;
            if (riderFresh)  rider.balance  = riderFresh.balance;
            if (driverFresh) driver.balance = driverFresh.balance;
            trip.paymentLock = false;
            trip.markModified('paymentLock');   // القيمة المحمّلة كانت false ⇒ بدون هذا السطر لا يُكتب مسح القفل في DB
            await trip.save();

            
            if (trip.discountCodeId) {
                const { DiscountCode, DiscountCodeUsage } = models;
                try {
                    await DiscountCode?.findOneAndUpdate(
                        { _id: trip.discountCodeId, $expr: { $lt: ['$currentUses', '$maxUses'] } },
                        { $inc: { currentUses: 1 } }
                    );

                    const usageId = `dcu_pay_${trip._id.toString()}_${Date.now()}`;
                    await DiscountCodeUsage?.create({
                        _id: usageId,
                        userId:         trip.riderId.toString(),
                        codeId:         trip.discountCodeId.toString(),
                        code:           trip.discountCode || '',
                        tripId:         trip._id.toString(),
                        discountAmount: discountAmount,
                        usedAt:         new Date(),
                    });

                    console.log(`✅ [PAYMENT] Coupon consumed | couponId=${trip.discountCodeId} | rider=${trip.riderId} | discount=${discountAmount}`);
                } catch (couponErr) {
                    console.warn(`⚠️ [PAYMENT] Coupon consumption failed (non-fatal) | couponId=${trip.discountCodeId} | err=${couponErr.message}`);
                }
            }

            const driverFreshBalance = driver.balance;
            const riderFreshBalance  = rider.balance;

            
            if (transactions.length > 0) {
                const stamp = Date.now();
                const txnDocs = transactions.map((t, i) => ({
                    _id: `txn_${stamp}_${i}_${Math.random().toString(36).substr(2,5)}`,
                    tripId, status: 'completed', createdAt: new Date(), ...t
                }));
                await Transaction?.insertMany(txnDocs).catch(e => console.warn('[PAYMENT] Txn log failed:', e.message));

                const walletDocs = transactions.map((t, i) => ({
                    _id: `wt_${stamp}_${i}_${Math.random().toString(36).substr(2,6)}`,
                    tripId, status: 'completed', createdAt: new Date(), ...t
                }));
                await WalletTransaction?.insertMany(walletDocs).catch(e => console.warn('[PAYMENT] WalletTxn log failed:', e.message));
            }

            
            if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
                await Promise.all([
                    redisManager.client.del(`user:${trip.driverId}`),
                    redisManager.client.del(`user:${trip.riderId}`),
                    redisManager.client.del(`active_trip:${trip.driverId}`),
                    redisManager.client.del(`active_trip:${trip.riderId}`),
                    redisManager.client.del(`trip:${tripId}`),
                ]).catch(e => console.warn('[PAYMENT] Redis clear:', e.message));
            }

            
            if (global.io) {
                if (trip.driverId) {
                    global.io.to(`user:${trip.driverId}`).emit('balance_updated', {
                        balance: driverFreshBalance,
                        reason: discountAmount > 0 ? 'discount_reimbursement' : 'trip_payment'
                    });
                }
                if (trip.riderId && (changeAmount > 0 || trip.paymentMethod === 'app' || trip.paymentMethod === 'wallet')) {
                    global.io.to(`user:${trip.riderId}`).emit('balance_updated', {
                        balance: riderFreshBalance,
                        reason: 'trip_payment'
                    });
                }
            }

            console.log(`✅ [PAYMENT] Done | Trip:${tripId} | driver.balance=${driverFreshBalance} | discount_reimbursement=${discountAmount}`);
            res.status(200).json({ success: true, message: 'تمت معالجة الدفع بنجاح' });

        } catch (error) {
            console.error('\n❌❌ [PAYMENT CRITICAL] ─────────────────────────────────────');
            console.error('CRITICAL PAYMENT ROUTE ERROR:', error.stack || error);
            console.error('──────────────────────────────────────────────────\n');
            if (lockHeld && !balancesApplied) {
                await Trip.updateOne({ _id: tripId, paymentStatus: { $ne: 'paid' } }, { $set: { paymentLock: false } }).catch(() => {});
            }
            res.status(500).json({
                success: false,
                message: 'Internal Server Error',
                error:   error.message,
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
            console.error('❌ Active trip error:', error);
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
        try {
            if (TripLock.has(tripId)) return res.status(409).json({ error: 'Trip is being processed' });
            TripLock.set(tripId, { driverId, timestamp: Date.now() });
            const driver = await models.User.findOne({ uid: driverId }).lean();
            if (!driver) throw new Error('Driver not found');
            if (driver.isApproved === false || driver.isBanned || driver.isSuspended) throw new Error('Driver not eligible');
            const trip = await models.Trip.findOneAndUpdate(
                { _id: tripId, status: 'pending' },
                { $set: { status: 'accepted', driverId, driverName: driver.name, driverPhone: driver.phone, acceptedAt: new Date() } },
                { new: true }
            );
            if (!trip) throw new Error('Trip already taken by another driver');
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
            } catch (pushError) { console.error('❌ Push Notification Error:', pushError); }
            res.json({ success: true, trip: fullTrip });
        } catch (error) {
            console.error('❌ Acceptance Error:', error);
            res.status(400).json({ error: error.message });
        } finally {
            TripLock.delete(tripId);
        }
    });

    
    router.post('/:tripId/process-payment', limiters.financial, G.driverOnly((r) => r.params.tripId), G.paymentAmountGuard, processTripPayment);

    
    require('./lib/trip_rush_routes')(router, { models, G, notificationService });

    
    router.post('/driver-approve-changes', G.driverBody(), async (req, res) => {
        try {
            const { tripId, approved } = req.body;
            const trip = await models.Trip.findOne({ _id: tripId });
            if (!trip) return res.status(404).json({ success: false, error: 'Trip not found' });
            if (!trip.pendingChanges) {
                return res.status(400).json({ success: false, error: 'No pending changes', debug: { tripId, status: trip.status } });
            }

            if (approved) {
                trip.fare              = trip.pendingChanges.newFare;
                trip.distance          = trip.pendingChanges.newDistance;
                trip.estimatedDuration = trip.pendingChanges.newDuration;
                trip.waitingTime       = trip.pendingChanges.newWaitingTime ?? trip.waitingTime ?? 0;
                if (trip.pendingChanges.newAdditionalStops !== undefined) {
                    trip.additionalStops = trip.pendingChanges.newAdditionalStops;
                }
                trip.driverApproved      = true;
                trip.destinationChanged  = false;
                trip.pendingChanges      = undefined;
                if (trip.riderId) {
                    const rider = await models.User.findOne({ uid: trip.riderId }).select('fcmToken').lean();
                    if (rider?.fcmToken) {
                        notificationService.sendFCM(rider.fcmToken,
                            { title: '✅ تم الموافقة', body: 'السائق وافق على التعديلات' },
                            { type: 'trip_changes_approved', tripId }
                        ).catch(() => {});
                    }
                }
            } else {
                const old = trip.pendingChanges.oldData;
                trip.destinationLocation = old.destination;
                trip.additionalStops     = old.stops;
                trip.fare                = old.fare;
                trip.distance            = old.distance;
                trip.estimatedDuration   = old.duration;
                trip.driverApproved      = false;
                trip.destinationChanged  = false;
                trip.pendingChanges      = undefined;
                if (trip.riderId) {
                    const rider = await models.User.findOne({ uid: trip.riderId }).select('fcmToken').lean();
                    if (rider?.fcmToken) {
                        notificationService.sendFCM(rider.fcmToken,
                            { title: '❌ تم الرفض', body: 'السائق رفض التعديلات. تم الرجوع للوجهة الأصلية' },
                            { type: 'trip_changes_rejected', tripId }
                        ).catch(() => {});
                    }
                }
            }

            await trip.save();

            if (global.io && trip.riderId) {
                global.io.to(`user:${trip.riderId}`).emit('trip_destination_approved', {
                    tripId: trip._id.toString(), approved,
                    fare: trip.fare, distance: trip.distance,
                    estimatedDuration: trip.estimatedDuration,
                    waitingTime: trip.waitingTime ?? 0,
                    destinationLocation: trip.destinationLocation,
                    additionalStops: trip.additionalStops,
                });
            }
            res.json({ success: true, approved, trip: trip.toObject(), message: approved ? 'Changes applied' : 'Changes rejected' });
        } catch (error) {
            console.error('❌ [APPROVAL] Critical error:', error);
            res.status(500).json({ success: false, error: error.message });
        }
    });

    
    router.post('/update-destination', G.riderBody(), async (req, res) => {
        try {
            const { tripId, newDestination, additionalStops, estimatedFare, estimatedDistance, estimatedDuration, newWaitingTime } = req.body;
            const sanitizedStops = (additionalStops || []).slice(0, 1);
            const trip = await models.Trip.findOne({ _id: tripId });
            if (!trip) return res.status(404).json({ success: false, error: 'Trip not found' });

            let finalFare = estimatedFare;
            if (!finalFare && estimatedDistance) {
                try {
                    const settings   = await models.AppSettings.findById('app_pricing').lean();
                    const perKmRate  = settings?.pricing?.perKmRate          || 750;
                    const minFare    = settings?.pricing?.minimumFare         || 1500;
                    const plusFee    = trip.isPlusTrip ? (settings?.surcharges?.plusTrip || 500) : 0;
                    const roundPct   = settings?.surcharges?.roundTripPercentage || 50;
                    const waitMins   = (newWaitingTime ?? trip.waitingTime ?? 0);
                    const waitFee    = waitMins * (settings?.surcharges?.waitingPerMinute || 100);
                    let routeFare    = estimatedDistance * perKmRate;
                    (additionalStops || []).forEach((stop, i) => {
                        const stopNumber = i + 2;
                        const multiRates = settings?.pricing?.multiStopRates || [];
                        const rateEntry  = multiRates.find(r => r.stopNumber === stopNumber) || {};
                        const stopKmRate = rateEntry.perKmRate   ?? perKmRate;
                        const discPct    = rateEntry.discountPct ?? 0;
                        let segFare      = (stop.segmentDistanceKm ?? 0) * stopKmRate;
                        if (discPct > 0) segFare *= (1 - discPct / 100);
                        routeFare += segFare;
                    });
                    if (routeFare < minFare) routeFare = minFare;
                    if (trip.isRoundTrip) routeFare += routeFare * (roundPct / 100);
                    let total = routeFare + plusFee + waitFee;
                    finalFare = Math.ceil(total / 250) * 250;
                    if (finalFare < minFare) finalFare = minFare;
                } catch (e) { finalFare = trip.fare; }
            }

            finalFare = finalFare || trip.fare;
            if (finalFare < trip.fare) finalFare = trip.fare;

            const oldData = {
                destination: { lat: trip.destinationLocation.lat, lng: trip.destinationLocation.lng, address: trip.destinationLocation.address },
                stops: trip.additionalStops ? [...trip.additionalStops] : [],
                fare: trip.fare, distance: trip.distance, duration: trip.estimatedDuration
            };

            trip.destinationLocation   = newDestination;
            trip.additionalStops       = sanitizedStops;
            trip.destinationChanged    = true;
            trip.destinationChangedAt  = new Date();
            trip.driverApproved        = null;
            trip.pendingChanges = {
                newFare: finalFare, newDistance: estimatedDistance || trip.distance,
                newDuration: estimatedDuration || trip.estimatedDuration,
                newDestination, newWaitingTime: newWaitingTime ?? trip.waitingTime ?? 0,
                newAdditionalStops: sanitizedStops, oldData
            };
            if (newWaitingTime !== undefined && newWaitingTime !== null) trip.waitingTime = newWaitingTime;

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
                    ).catch(() => {});
                }
            }
            res.json({ success: true, message: 'Trip updated, waiting for driver approval', newFare: finalFare });
        } catch (error) {
            console.error('❌ [UPDATE DEST] Critical error:', error);
            res.status(500).json({ success: false, error: error.message });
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
                } catch (e) {}
            }
            if (global.io) {
                global.io.to(trip._id.toString()).emit('trip_status_changed', { tripId: trip._id.toString(), status, trip: fullTrip });
            }
            if (status === 'cancelled' && oldTrip?.discountCode && oldTrip?.paymentStatus !== 'paid') {
                try {
                    if (models.DiscountCode) {
                        await models.DiscountCode.updateOne({ code: oldTrip.discountCode.toUpperCase() }, { $inc: { currentUses: -1 } });
                        console.log(`↩️ [DISCOUNT ROLLBACK/status] code=${oldTrip.discountCode}`);
                    }
                } catch (e) { console.warn('[DISCOUNT ROLLBACK/status]:', e.message); }
            }
            if (trip.riderId && ['driver_arrived', 'in_progress', 'completed'].includes(status)) {
                const driverName = trip.driverName || fullTrip.driver?.name || 'السائق';
                notificationService.notifyTripStatusUpdate(trip._id.toString(), status, trip.riderId, driverName).catch(() => {});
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
                } catch (e) {}
            }
            if (req.body.status) {
                const fullTrip = await enrichTripData(trip);
                if (req.body.status === 'cancelled') {
                    const targetId = req.body.cancelledBy === trip.driverId ? trip.riderId : trip.driverId;
                    if (targetId) {
                        notificationService.sendToUser(targetId, { title: 'إلغاء الرحلة', body: 'تم إلغاء الرحلة' }, { type: 'trip_cancelled', tripId: trip._id.toString() }).catch(() => {});
                    }
                    if (global.io) global.io.to(trip._id.toString()).emit('trip_cancelled', { tripId: trip._id.toString() });
                    if (trip.discountCode && trip.paymentStatus !== 'paid') {
                        try {
                            if (models.DiscountCode) {
                                await models.DiscountCode.updateOne({ code: trip.discountCode.toUpperCase() }, { $inc: { currentUses: -1 } });
                                console.log(`↩️ [DISCOUNT ROLLBACK] code=${trip.discountCode}, trip=${trip._id}`);
                            }
                        } catch (e) { console.warn('[DISCOUNT ROLLBACK]:', e.message); }
                    }
                } else if (trip.riderId && ['driver_arrived', 'in_progress', 'completed'].includes(req.body.status)) {
                    const driverName = trip.driverName || fullTrip.driver?.name || 'السائق';
                    notificationService.notifyTripStatusUpdate(trip._id.toString(), req.body.status, trip.riderId, driverName).catch(() => {});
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
            const limit = parseInt(req.query.limit) || 50;
            const trips = await models.Trip.find({
                $or: [{ riderId: userId }, { driverId: userId }],
                status: { $in: ['completed', 'cancelled'] }
            }).sort({ createdAt: -1 }).limit(limit).lean();
            res.json({ success: true, trips });
        } catch (error) {
            console.error('❌ Trip history error:', error);
            res.status(500).json({ success: false, error: error.message });
        }
    });

    
    router.post('/', tripCreationLimiter, requireUser, bindBodyIdentity('riderId'), requireActiveUser, G.createSanitizer, async (req, res) => {
        console.log('🔍 [CREATE TRIP] Received riderId:', req.body.riderId);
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
                console.warn(`⚠️ [CREATE TRIP] Zero/invalid fare received from rider=${req.body.riderId}: ${req.body.fare}`);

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
                        console.error('❌ [CREATE TRIP] Server-side fare recalculation failed:', recalcErr.message);
                    }
                }

                if (recalculatedFare && recalculatedFare > 0) {
                    console.log(`♻️ [CREATE TRIP] Recalculated fare server-side: ${recalculatedFare} (was ${req.body.fare})`);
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
                console.log(`🔒 [CREATE TRIP] Coupon validated (not yet consumed): code=${cleanCode}, couponId=${resolvedCouponId}, userId=${userId}`);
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
            const trip = new models.Trip({
                ...tripBody,
                additionalStops: rawStops.slice(0, 1),
                _id: tripId,
                ...(resolvedCouponId && { discountCodeId: resolvedCouponId }),
                status: 'pending',
                createdAt: new Date()
            });
            await trip.save();
            console.log('✅ [CREATE TRIP] Saved:', trip._id, '| discountCodeId:', trip.discountCodeId || 'none');

            if (req.body.nearbyDriverIds?.length > 0) {
                notificationService.notifyNearbyDrivers(req.body.nearbyDriverIds, {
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
                }).catch(() => {});
            }
            res.status(201).json({ success: true, trip });
        } catch (error) {
            console.error('❌ [CREATE TRIP] Error:', error);
            res.status(400).json({ error: error.message });
        }
    });

    return router;
};