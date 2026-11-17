/**
 * 🔒 Trip Atomic Locking System
 * يضمن أن رحلة واحدة = سائق واحد فقط
 * حتى لو محاولة في نفس الميلي ثانية
 */

const models = require('./models');
const logger = require('./lib/logger');
const { findOtherActiveTrip, keepClaimOrRelease, BUSY_STATUSES } = require('./lib/trip_accept');

/**
 * محاولة قبول رحلة بشكل آمن (Atomic)
 * @returns {accepted: boolean, trip: object, reason: string}
 */
async function attemptAcceptTrip({
  tripId,
  driverId,
  driverName,
  driverEmail,
  driverPhone,
  driverPhoto,
  driverVehicleNumber,
  driverVehicleType,
}) {
  try {
    const now = Date.now();
    const lockToken = `${driverId}-${now}`;
    
    
    const existingTrip = await models.Trip.findOne({
      $or: [{ _id: tripId }, { tripCode: tripId }]
    }).lean();
    
    if (!existingTrip) {
      logger.debug(`❌ Trip ${tripId} not found in database`);
      return {
        accepted: false,
        reason: 'TRIP_NOT_FOUND',
        message: 'الرحلة غير موجودة',
      };
    }
    
    logger.debug(`🔍 Trip ${tripId} current status: ${existingTrip.status}, lockToken: ${existingTrip.lockToken}`);
    
    if (existingTrip.status !== 'pending') {
      logger.debug(`⚠️ Trip ${tripId} already ${existingTrip.status} by ${existingTrip.driverId}`);
      return {
        accepted: false,
        reason: 'TRIP_NOT_PENDING',
        message: 'تم قبول الرحلة من سائق آخر',
      };
    }
    
    if (existingTrip.lockToken && existingTrip.lockToken !== null) {
      logger.debug(`🔒 Trip ${tripId} is locked with token: ${existingTrip.lockToken}`);
      return {
        accepted: false,
        reason: 'TRIP_LOCKED',
        message: 'تم قبول الرحلة من سائق آخر',
      };
    }

    // One active trip per driver (same guard as REST /accept): pre-check, claim, post-claim re-check.
    const busy = await findOtherActiveTrip(models.Trip, driverId, existingTrip._id);
    if (busy) {
      logger.warn(`[ACCEPT-BUSY] driver=${driverId} trip=${tripId} other=${busy._id}`);
      return { accepted: false, reason: 'DRIVER_BUSY', message: 'لديك رحلة نشطة بالفعل' };
    }

    
    const trip = await models.Trip.findOneAndUpdate(
      {
        $and: [
          { $or: [{ _id: tripId }, { tripCode: tripId }] },
          { status: 'pending' },
          { $or: [
            { lockToken: { $exists: false } },
            { lockToken: null },
          ]},
        ],
      },
      {
        $set: {
          status: 'accepted',
          driverId,
          driverName,
          driverEmail,
          driverPhone,
          driverPhoto,
          driverVehicleNumber,
          driverVehicleType,
          lockToken,
          acceptedAt: new Date(),
          acceptedAtMillis: now,
          acceptedAtMicros: now * 1000,
        },
      },
      {
        new: true,
        runValidators: true,
      }
    );

    if (!trip) {
      
      logger.debug(`❌ Driver ${driverId} failed to accept trip ${tripId} - race condition`);
      return {
        accepted: false,
        reason: 'TRIP_ALREADY_ACCEPTED',
        message: 'رحلة محجوزة بالفعل من سائق آخر',
      };
    }

    if (!(await keepClaimOrRelease(models.Trip, trip))) {
      logger.warn(`[ACCEPT-BUSY] driver=${driverId} trip=${tripId} concurrent accept released`);
      return { accepted: false, reason: 'DRIVER_BUSY', message: 'لديك رحلة نشطة بالفعل' };
    }

    logger.debug(`✅ Driver ${driverId} accepted trip ${tripId} with lock ${lockToken}`);

    return {
      accepted: true,
      trip: trip.toObject(),
      lockToken,
    };

  } catch (error) {
    logger.error('❌ attemptAcceptTrip error:', error);
    return {
      accepted: false,
      reason: 'ERROR',
      message: 'تعذّر قبول الرحلة',
    };
  }
}

/**
 * إلغاء قبول رحلة (في حالة خطأ)
 */
async function releaseTrip(tripId, driverId) {
  try {
    const trip = await models.Trip.findOneAndUpdate(
      {
        $or: [{ _id: tripId }, { tripCode: tripId }],
        driverId,
        status: 'accepted',
      },
      {
        $set: {
          status: 'pending',
          driverId: null,
          lockToken: null,
          acceptedAt: null,
        },
      },
      { new: true }
    );

    if (trip) {
      logger.debug(`🔓 Released trip ${tripId} from driver ${driverId}`);
    }

    return !!trip;

  } catch (error) {
    logger.error('❌ releaseTrip error:', error);
    return false;
  }
}

/**
 * Auto-cancel الرحلات pending المنتهية
 */
async function cancelExpiredTrips() {
  try {
    const now = new Date();
    
    
    const oneMinuteAgo = new Date(now.getTime() - 60 * 1000);
    
    const expiredTrips = await models.Trip.find({
      status: 'pending',
      createdAt: { $lte: oneMinuteAgo },
    }).lean();
    
    if (expiredTrips.length === 0) return 0;
    
    logger.debug(`⏰ Found ${expiredTrips.length} expired trips (>60s)`);
    
    
    const result = await models.Trip.updateMany(
      {
        status: 'pending',
        createdAt: { $lte: oneMinuteAgo },
      },
      {
        $set: {
          status: 'cancelled',
          cancelledBy: 'system',
          notes: 'انتهى وقت البحث (أكثر من 60 ثانية)',
          completedAt: now,
        },
      }
    );

    logger.debug(`⏰ Auto-cancelled ${result.modifiedCount} expired trips`);
    
    
    if (expiredTrips.length > 0) {
      
      const codesForRollback = expiredTrips
        .filter(t => t.discountCode && t.paymentStatus !== 'paid')
        .map(t => t.discountCode.toUpperCase());

      if (codesForRollback.length > 0) {
        try {
          const { DiscountCode } = models;
          
          const codeCounts = codesForRollback.reduce((acc, c) => {
            acc[c] = (acc[c] || 0) + 1; return acc;
          }, {});
          await Promise.all(Object.entries(codeCounts).map(([code, count]) =>
            DiscountCode.updateOne({ code }, { $inc: { currentUses: -count } })
              .catch(e => logger.warn(`[ROLLBACK] ${code}:`, e.message))
          ));
          logger.info(`↩️ [DISCOUNT ROLLBACK/expired] rolled back ${codesForRollback.length} coupons`);
        } catch (e) { logger.warn('[DISCOUNT ROLLBACK/expired] non-critical:', e.message); }
      }

      for (const trip of expiredTrips) {
        const tripId = trip._id.toString();
        
        
        if (trip.nearbyDriverIds && trip.nearbyDriverIds.length > 0) {
          trip.nearbyDriverIds.forEach(driverId => {
            global.io.to(driverId).emit('trip_cancelled', { 
              tripId,
              reason: 'expired' 
            });
            logger.debug(`📤 Notified driver ${driverId} about expired trip ${tripId}`);
          });
        }
        
        
        if (trip.riderId) {
          global.io.to(trip.riderId).emit('trip_expired', { tripId });
          logger.debug(`📤 Notified rider ${trip.riderId} about expired trip ${tripId}`);
        }
      }
    }

    return result.modifiedCount;

  } catch (error) {
    logger.error('❌ cancelExpiredTrips error:', error);
    return 0;
  }
}

/**
 * تحقق من أن السائق لا يزال يملك الرحلة
 */
async function verifyTripOwnership(tripId, driverId) {
  try {
    const trip = await models.Trip.findOne({
      $or: [{ _id: tripId }, { tripCode: tripId }],
      driverId,
      status: { $in: BUSY_STATUSES }, // was ['accepted','inProgress']: 'in_progress' (the real value) never matched
    }).lean();

    return !!trip;

  } catch (error) {
    logger.error('❌ verifyTripOwnership error:', error);
    return false;
  }
}

module.exports = {
  attemptAcceptTrip,
  releaseTrip,
  cancelExpiredTrips,
  verifyTripOwnership,
};
