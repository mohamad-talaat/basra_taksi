/**
 * 🎯 Advanced Features Module
 * - Smart Trip Matching
 * - Ban/Suspend System
 * - Fraud Detection
 * - Dynamic Pricing
 */

const models = require('./models');
const geohash = require('ngeohash');





/**
 * بحث ذكي عن أفضل سائق متاح
 * الأولويات:
 * 1. المسافة (الأقرب)
 * 2. Rating (أعلى من 4.0)
 * 3. Acceptance Rate (أعلى من 70%)
 * 4. Response Time (الأسرع)
 */
async function findBestDriver({
  lat,
  lng,
  radiusKm = 10,
  isPlusTrip = false,
  maxDrivers = 10,
}) {
  try {
    
    const centerHash = geohash.encode(lat, lng, 6);
    const neighbors = geohash.neighbors(centerHash);
    const searchHashes = [centerHash, ...Object.values(neighbors)];

    
    const now = new Date();
    const primaryQuery = {
      userType: 'driver',
      isActive: true,
      isApproved: true,
      isBanned: false,
      isBlocked: false,
      isSuspended: false,
      $or: [{ bannedUntil: { $exists: false } }, { bannedUntil: null }, { bannedUntil: { $lte: now } }],
      'additionalData.isOnline': true,
      'additionalData.isAvailable': true,
      geohash: { $in: searchHashes },
    };

    if (isPlusTrip) {
      primaryQuery.vehicleType = 'plus';
    }

    let drivers = await models.User.find(primaryQuery)
      .select('uid name additionalData vehicleType driverStats')
      .limit(100)
      .lean();

    
    if (drivers.length === 0) {
      console.log('⚠️ No online drivers found, searching recently active...');
      
      const tenMinutesAgo = new Date(Date.now() - 10 * 60 * 1000);
      const fallbackQuery = {
        userType: 'driver',
        isActive: true,
        isApproved: true,
        isBanned: false,
        isBlocked: false,
        isSuspended: false,
        $or: [{ bannedUntil: { $exists: false } }, { bannedUntil: null }, { bannedUntil: { $lte: now } }],
        lastLocationUpdate: { $gte: tenMinutesAgo },
        geohash: { $in: searchHashes },
      };

      if (isPlusTrip) {
        fallbackQuery.vehicleType = 'plus';
      }

      drivers = await models.User.find(fallbackQuery)
        .select('uid name additionalData vehicleType driverStats lastLocationUpdate')
        .limit(50)
        .lean();
      
      console.log(`🔄 Fallback search found ${drivers.length} recently active drivers`);
    }

    
    if (drivers.length === 0) {
      console.log('⚠️ Expanding search radius to 50km...');
      
      const wideQuery = {
        userType: 'driver',
        isActive: true,
        isApproved: true,
        isBanned: false,
        isBlocked: false,
        isSuspended: false,
        $or: [{ bannedUntil: { $exists: false } }, { bannedUntil: null }, { bannedUntil: { $lte: now } }],
        'additionalData.currentLat': { $exists: true },
        'additionalData.currentLng': { $exists: true },
      };

      drivers = await models.User.find(wideQuery)
        .select('uid name additionalData vehicleType driverStats')
        .limit(200)
        .lean();
      
      console.log(`🌍 Wide search found ${drivers.length} total drivers`);
    }

    
    const scored = [];
    
    for (const driver of drivers) {
      const dLat = driver.additionalData?.currentLat;
      const dLng = driver.additionalData?.currentLng;
      
      if (!dLat || !dLng) continue;

      const distance = calculateDistance(lat, lng, dLat, dLng);
      if (distance > radiusKm) continue;

      
      const stats = driver.driverStats || {};
      const rating = stats.averageRating || 0;
      const acceptanceRate = stats.acceptanceRate || 0;
      const totalTrips = stats.totalTrips || 0;
      const avgResponseTime = stats.avgResponseTimeSec || 999;

      
      const distanceScore = distance * 10; 
      const ratingScore = (5 - rating) * 20; 
      const acceptanceScore = (100 - acceptanceRate) * 0.5; 
      const responseScore = avgResponseTime / 10; 
      const experienceBonus = totalTrips > 100 ? -10 : 0; 

      const totalScore = 
        distanceScore + 
        ratingScore + 
        acceptanceScore + 
        responseScore + 
        experienceBonus;

      scored.push({
        driverId: driver.uid,
        name: driver.name,
        distance,
        rating,
        acceptanceRate,
        totalTrips,
        score: totalScore,
        lat: dLat,
        lng: dLng,
      });
    }

    
    scored.sort((a, b) => a.score - b.score);

    return scored.slice(0, maxDrivers);

  } catch (error) {
    console.error('❌ findBestDriver error:', error);
    return [];
  }
}





/**
 * حظر مستخدم (Ban)
 */
async function banUser(userId, reason, bannedBy, duration = null) {
  try {
    const updateData = {
      isBanned: true,
      banReason: reason,
      bannedBy,
      bannedAt: new Date(),
    };

    if (duration) {
      updateData.banExpiresAt = new Date(Date.now() + duration);
    }

    await models.User.findOneAndUpdate(
      { uid: userId },
      updateData
    );

    
    await models.AdminAction.create({
      adminId: bannedBy,
      type: 'banUser',
      Id: userId,
      newState: { isBanned: true, reason },
      timestamp: new Date(),
    });

    console.log(`🚫 User ${userId} banned by ${bannedBy}`);
    return { success: true };

  } catch (error) {
    console.error('❌ banUser error:', error);
    return { success: false, error: error.message };
  }
}

/**
 * إلغاء الحظر (Unban)
 */
async function unbanUser(userId, unbannedBy) {
  try {
    await models.User.findOneAndUpdate(
      { uid: userId },
      {
        isBanned: false,
        banReason: null,
        bannedBy: null,
        bannedAt: null,
        banExpiresAt: null,
      }
    );

    await models.AdminAction.create({
      adminId: unbannedBy,
      type: 'unbanUser',
      Id: userId,
      newState: { isBanned: false },
      timestamp: new Date(),
    });

    console.log(`✅ User ${userId} unbanned by ${unbannedBy}`);
    return { success: true };

  } catch (error) {
    console.error('❌ unbanUser error:', error);
    return { success: false, error: error.message };
  }
}

/**
 * تعليق مستخدم (Suspend)
 */
async function suspendUser(userId, reason, suspendedBy, days = 7) {
  try {
    const expiresAt = new Date(Date.now() + days * 24 * 60 * 60 * 1000);

    await models.User.findOneAndUpdate(
      { uid: userId },
      {
        isSuspended: true,
        suspendReason: reason,
        suspendedBy,
        suspendedAt: new Date(),
        suspendExpiresAt: expiresAt,
      }
    );

    await models.AdminAction.create({
      adminId: suspendedBy,
      type: 'suspendUser',
      Id: userId,
      newState: { isSuspended: true, reason, days },
      timestamp: new Date(),
    });

    console.log(`⏸️ User ${userId} suspended for ${days} days`);
    return { success: true };

  } catch (error) {
    console.error('❌ suspendUser error:', error);
    return { success: false, error: error.message };
  }
}

/**
 * Auto-unsuspend المستخدمين منتهي التعليق
 */
async function autoUnsuspendExpired() {
  try {
    const result = await models.User.updateMany(
      {
        isSuspended: true,
        suspendExpiresAt: { $lte: new Date() },
      },
      {
        isSuspended: false,
        suspendReason: null,
        suspendedBy: null,
        suspendedAt: null,
        suspendExpiresAt: null,
      }
    );

    if (result.modifiedCount > 0) {
      console.log(`✅ Auto-unsuspended ${result.modifiedCount} users`);
    }

    return result.modifiedCount;

  } catch (error) {
    console.error('❌ autoUnsuspendExpired error:', error);
    return 0;
  }
}





/**
 * كشف الاحتيال والأنماط المشبوهة
 */
async function detectFraud(userId) {
  try {
    const flags = [];

    
    const last24h = new Date(Date.now() - 24 * 60 * 60 * 1000);
    const recentTrips = await models.Trip.find({
      $or: [{ riderId: userId }, { driverId: userId }],
      createdAt: { $gte: last24h },
    }).lean();

    const cancelled = recentTrips.filter(t => t.status === 'cancelled').length;
    const total = recentTrips.length;

    if (total > 10 && (cancelled / total) > 0.5) {
      flags.push({
        type: 'HIGH_CANCELLATION_RATE',
        severity: 'high',
        details: `${cancelled}/${total} رحلات ملغاة خلال 24 ساعة`,
      });
    }

    
    const veryShort = recentTrips.filter(t => 
      t.distance && t.distance < 0.5 && t.fare > 5000
    ).length;

    if (veryShort > 5) {
      flags.push({
        type: 'SUSPICIOUS_SHORT_TRIPS',
        severity: 'medium',
        details: `${veryShort} رحلات قصيرة جداً بأسعار عالية`,
      });
    }

    
    const tripPairs = await models.Trip.aggregate([
      {
        $match: {
          $or: [{ riderId: userId }, { driverId: userId }],
          createdAt: { $gte: last24h },
        },
      },
      {
        $group: {
          _id: { rider: '$riderId', driver: '$driverId' },
          count: { $sum: 1 },
        },
      },
      { $match: { count: { $gte: 5 } } },
    ]);

    if (tripPairs.length > 0) {
      flags.push({
        type: 'REPEATED_RIDER_DRIVER_PAIR',
        severity: 'high',
        details: `نفس الزوج يعمل رحلات متكررة`,
      });
    }

    
    const user = await models.User.findOne({ uid: userId }).lean();
    const avgRating = user?.driverStats?.averageRating || user?.riderStats?.averageRating;

    if (avgRating && avgRating < 2.0) {
      flags.push({
        type: 'LOW_RATING',
        severity: 'medium',
        details: `Rating: ${avgRating.toFixed(1)}`,
      });
    }

    
    if (user?.additionalData?.gpsJumps > 10) {
      flags.push({
        type: 'GPS_SPOOFING',
        severity: 'critical',
        details: 'GPS jumping detected',
      });
    }

    return {
      userId,
      isSuspicious: flags.length > 0,
      riskLevel: flags.some(f => f.severity === 'critical') ? 'critical' :
                 flags.some(f => f.severity === 'high') ? 'high' : 'medium',
      flags,
    };

  } catch (error) {
    console.error('❌ detectFraud error:', error);
    return { userId, isSuspicious: false, flags: [] };
  }
}





/**
 * حساب الأجرة الموحد — يطابق منطق AppSettingsService.calculateTotalFare في Flutter
 * الصيغة: distance × perKmRate (بدون baseFare) + stops + roundTrip + extras
 */
async function calculateDynamicPrice({
  distanceKm,
  distance,          
  perKmRate,
  perKm,             
  minimumFare = 1500,
  isPlusTrip = false,
  isRoundTrip = false,
  plusTripSurcharge = 500,
  roundTripPercentage = 50,
  waitingTimeMinutes = 0,
  waitingMinuteCost = 100,
  additionalStopDistances = [], 
  multiStopRates = [],          
  isRush = false,               
  lat,
  lng,
}) {
  try {
    const km      = distanceKm ?? distance ?? 0;
    const kmRate  = perKmRate  ?? perKm  ?? 750;

    
    let routeFare = km * kmRate;

    
    if (additionalStopDistances.length > 0) {
      additionalStopDistances.forEach((segDist, i) => {
        const stopNumber = i + 2;
        const rateEntry  = multiStopRates.find(r => r.stopNumber === stopNumber) || {};
        const stopPerKm  = rateEntry.perKmRate   ?? kmRate;
        const discPct    = rateEntry.discountPct ?? 0;
        let segFare      = segDist * stopPerKm;
        if (discPct > 0) segFare *= (1 - discPct / 100);
        routeFare += segFare;
      });
    }

    
    if (routeFare < minimumFare) routeFare = minimumFare;

    
    if (isRoundTrip) routeFare += routeFare * (roundTripPercentage / 100);

    
    let extras = 0;
    if (isPlusTrip)          extras += plusTripSurcharge;
    if (waitingTimeMinutes)  extras += waitingTimeMinutes * waitingMinuteCost;

    let total = routeFare + extras;

    
    total = Math.ceil(total / 250) * 250;

    return { finalFare: total >= minimumFare ? total : minimumFare, distanceKm: km, perKmRate: kmRate };

  } catch (error) {
    console.error('❌ calculateDynamicPrice error:', error);
    const km = distanceKm ?? distance ?? 0;
    const r  = perKmRate  ?? perKm  ?? 750;
    return { finalFare: Math.ceil((km * r) / 250) * 250 || 1500 };
  }
}





/**
 * تحديث إحصائيات السائق بعد كل رحلة
 */
async function updateDriverStats(driverId) {
  try {
    const completedTrips = await models.Trip.find({
      driverId,
      status: 'completed',
    }).lean();

    const totalTrips = completedTrips.length;
    if (totalTrips === 0) return;

    
    const ratings = await models.Rating.find({ ratedUserId: driverId }).lean();
    const avgRating = ratings.length > 0
      ? ratings.reduce((sum, r) => sum + r.ratingValue, 0) / ratings.length
      : 0;

    
    const allRequests = await models.Trip.find({
      driverId,
      status: { $in: ['accepted', 'completed', 'cancelled'] },
    }).lean();

    const accepted = allRequests.filter(t => 
      t.status === 'accepted' || t.status === 'completed'
    ).length;

    const acceptanceRate = allRequests.length > 0
      ? (accepted / allRequests.length) * 100
      : 0;

    
    const responseTimes = allRequests
      .filter(t => t.acceptedAt && t.createdAt)
      .map(t => (t.acceptedAt - t.createdAt) / 1000); 

    const avgResponseTime = responseTimes.length > 0
      ? responseTimes.reduce((sum, t) => sum + t, 0) / responseTimes.length
      : 0;

    
    const cancelled = allRequests.filter(t => 
      t.status === 'cancelled' && t.cancelledBy === 'driver'
    ).length;

    const cancellationRate = allRequests.length > 0
      ? (cancelled / allRequests.length) * 100
      : 0;

    
    await models.User.findOneAndUpdate(
      { uid: driverId },
      {
        driverStats: {
          totalTrips,
          averageRating: parseFloat(avgRating.toFixed(2)),
          acceptanceRate: parseFloat(acceptanceRate.toFixed(1)),
          cancellationRate: parseFloat(cancellationRate.toFixed(1)),
          avgResponseTimeSec: Math.round(avgResponseTime),
          totalEarnings: completedTrips.reduce((sum, t) => sum + (t.driverGets || 0), 0),
        },
      }
    );

    console.log(`✅ Driver ${driverId} stats updated`);

  } catch (error) {
    console.error('❌ updateDriverStats error:', error);
  }
}





function calculateDistance(lat1, lng1, lat2, lng2) {
  const R = 6371;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos(toRad(lat1)) *
      Math.cos(toRad(lat2)) *
      Math.sin(dLng / 2) *
      Math.sin(dLng / 2);
  
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c;
}

function toRad(deg) {
  return (deg * Math.PI) / 180;
}





module.exports = {
  findBestDriver,
  banUser,
  unbanUser,
  suspendUser,
  autoUnsuspendExpired,
  detectFraud,
  calculateDynamicPrice,
  updateDriverStats,
  calculateDistance,
};
