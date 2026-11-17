/**
 * 🎯 MASTER NOTIFICATION SYSTEM - FINAL PRODUCTION VERSION
 * يغطي السائق، الراكب، الشات، والإشعارات الإدارية
 */

const admin = require('firebase-admin');
const logger = require('./lib/logger');
const serviceAccount = require('./firebase-service-account.json'); 
const models = require('./models');
const { buildNewTripNotification } = require('./lib/trip_notification_text');


if (!admin.apps.length) {
  try {
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount)
    });
    logger.debug('🔥 Firebase Admin Initialized');
  } catch (e) {
    logger.error('❌ Firebase Init Error:', e.message);
  }
}

class MasterNotificationService {
  
  constructor() {
    logger.debug('🔔 Notification Service Ready');
  }

  async initialize() {
    return true;
  }
  
  
  
  
  // ─── Data-only FCM (drivers: new_trip_request, custom FullScreenIntent in Flutter) ───
  async sendFCM(token, notification, data = {}) {
    if (!token) return { success: false, reason: 'NO_TOKEN' };
    return this._send(token, notification, data, false);
  }

  // ─── Rich FCM with notification block (riders: trip updates, chat) ───
  // Android displays it natively even when app is killed/Doze mode.
  // Flutter foreground handler shows in-app banner and ignores system tray.
  async sendFCMRich(token, notification, data = {}) {
    if (!token) return { success: false, reason: 'NO_TOKEN' };
    return this._send(token, notification, data, true);
  }

  async _send(token, notification, data, withNotificationBlock) {
    try {
      const stringData = Object.fromEntries(
        Object.entries(data).map(([k, v]) => [k, String(v || '')])
      );
      const enrichedData = {
        ...stringData,
        notif_title: String(notification?.title || ''),
        notif_body:  String(notification?.body  || ''),
      };

      const isNewTrip = data.type === 'new_trip' || data.action === 'new_trip_request';

      const message = {
        token,
        data: enrichedData,
        android: {
          priority: 'high',
          ttl: isNewTrip ? 90000 : 300000,
        },
        apns: {
          headers: {
            'apns-priority': '10',
            'apns-expiration': isNewTrip
              ? String(Math.floor(Date.now() / 1000) + 90)
              : String(Math.floor(Date.now() / 1000) + 300),
          },
          payload: { aps: { contentAvailable: true, badge: 1 } },
        },
      };

      // Add system notification block for rider-facing messages so Android
      // can display them even when the app is in Doze/killed state.
      if (withNotificationBlock && notification?.title) {
        message.notification = {
          title: String(notification.title),
          body:  String(notification.body || ''),
        };
        // Explicitly bind to the correct channel on Android
        message.android.notification = {
          channelId: 'trip_updates',
          sound: 'default',
        };
      }

      await admin.messaging().send(message);
      return { success: true };

    } catch (error) {
      logger.error(`❌ FCM Error for token ending in ...${token.slice(-5)}:`, error.code);
      if (error.code === 'messaging/registration-token-not-registered' ||
          error.code === 'messaging/invalid-argument') {
        await models.User.updateOne({ fcmToken: token }, { $unset: { fcmToken: 1 } });
      }
      return { success: false, error: error.code };
    }
  }

  
  
  
  // sendToUser always uses the rich (notification block) path because it targets
  // riders who need reliable background delivery via Android native display.
  async sendToUser(userId, notification, data = {}) {
    try {
      if (global.io) {
        global.io.to(`user:${userId}`).emit('notification', { ...notification, ...data });
      }
      const user = await models.User.findOne({ uid: userId }).select('fcmToken').lean();
      if (user && user.fcmToken) {
        return await this.sendFCMRich(user.fcmToken, notification, data);
      }
      return { success: false, reason: 'NO_TOKEN_DB' };
    } catch (error) {
      logger.error('❌ sendToUser Error:', error.message);
      return { success: false, error: error.message };
    }
  }

  async notifyNearbyDrivers(driverIds, tripData) {
    if (!driverIds || driverIds.length === 0) return;

    logger.debug(`🚗 [NOTIFY] driverIds received: ${JSON.stringify(driverIds)}`);

    
    let debtLimit = -20000;
    try {
        const settings = await models.AppSettings.findOne({ _id: 'app_pricing' }).lean();
        debtLimit = -(settings?.driver?.debtLimitIqD ?? 20000);
    } catch (e) { }

    const now = new Date();

    
    const drivers = await models.User.find({
        uid: { $in: driverIds },
        fcmToken: { $exists: true, $ne: null },
        isBanned:    { $ne: true },
        isSuspended: { $ne: true },
        isBlocked:   { $ne: true },
        isApproved:  true,
        isActive:    { $ne: false },
        'additionalData.isOnline': true, 
        $and: [
            { $or: [{ bannedUntil: { $exists: false } }, { bannedUntil: null }, { bannedUntil: { $lte: now } }] },
            { $or: [{ balance: { $exists: false } }, { balance: { $gte: debtLimit } }] },
        ],
    }).select('uid fcmToken name').lean();

    const blockedCount = driverIds.length - drivers.length;
    logger.debug(`🚗 [NOTIFY] ${driverIds.length} candidates → ${drivers.length} eligible (${blockedCount} blocked/no-token)`);

    if (drivers.length === 0) {
        
        logger.warn(`⚠️ [NOTIFY] No drivers with fcmToken+approved found. Trying socket-only...`);
        if (global.io) {
            driverIds.forEach(uid => {
                global.io.to(`driver:${uid}`).emit('new_trip_request', tripData);
                logger.info(`📡 [SOCKET-ONLY] → driver:${uid}`);
            });
        }
        return { success: false, reason: 'NO_ELIGIBLE_DRIVERS_WITH_TOKEN' };
    }

    
    const fcmPayload = {
        tripId:            String(tripData.tripId || tripData.id || ''),
        id:                String(tripData.tripId || tripData.id || ''),
        type:              'new_trip',
        action:            'new_trip_request',
        fare:              String(tripData.fare              || 0),
        originalFare:      String(tripData.originalFare      || tripData.fare || 0),
        discountAmount:    String(tripData.discountAmount    || 0),
        discountCode:      String(tripData.discountCode      || ''),
        distance:          String(tripData.distance          || 0),
        estimatedDuration: String(tripData.estimatedDuration || 0),
        paymentMethod:     String(tripData.paymentMethod     || 'cash'),
        riderType:         String(tripData.riderType         || 'regularTaxi'),
        isPlusTrip:        String(tripData.isPlusTrip        || false),
        isRoundTrip:       String(tripData.isRoundTrip       || false),
        isRush:            String(tripData.isRush            || false),
        waitingTime:       String(tripData.waitingTime       || 0),
        pickupLat:         String(tripData.pickupLocation?.lat    || tripData.pickupLat    || 0),
        pickupLng:         String(tripData.pickupLocation?.lng    || tripData.pickupLng    || 0),
        pickupAddress:     String(tripData.pickupLocation?.address || tripData.pickupAddress || ''),
        destinationLat:    String(tripData.destinationLocation?.lat    || tripData.destinationLat    || 0),
        destinationLng:    String(tripData.destinationLocation?.lng    || tripData.destinationLng    || 0),
        destinationAddress:String(tripData.destinationLocation?.address || tripData.destinationAddress || ''),
        additionalStops:   JSON.stringify(tripData.additionalStops || []),
        notes:             String(tripData.notes || ''),
    };

    drivers.forEach(driver => {
        
        this.sendFCM(
            driver.fcmToken,
            buildNewTripNotification(tripData),
            fcmPayload
        ).then(r => logger.debug(`📲 [FCM] → ${driver.name} (${driver.uid}): ${r.success ? '✅' : '❌ ' + r.error}`));

        
        if (global.io) {
            global.io.to(`driver:${driver.uid}`).emit('new_trip_request', tripData);
            logger.debug(`📡 [SOCKET] new_trip_request → driver:${driver.uid}`);
        }
    });

    return { success: true, count: drivers.length };
  }


  async notifyTripStatusUpdate(tripId, status, riderId, driverName = 'السائق') {
    let title = '';
    let body = '';

    switch (status) {
      case 'accepted':
        title = '✅ تم قبول الرحلة';
        body = `السائق ${driverName} في الطريق إليك`;
        break;
      case 'driver_arrived':
        title = '📍 السائق وصل';
        body = 'السائق ينتظرك في نقطة الانطلاق';
        break;
      case 'in_progress':
      case 'picked_up':
        title = '🚀 بدأت الرحلة';
        body = 'نتمنى لك رحلة آمنة ومريحة';
        break;
      case 'completed':
      case 'finished':
        title = '🏁 اكتملت الرحلة';
        body = 'شكراً لاستخدامك تكسي البصرة';
        break;
      case 'cancelled':
        title = '🚫 تم إلغاء الرحلة';
        body = 'تم إلغاء الرحلة من قبل الطرف الآخر';
        break;
      default:
        return; 
    }

    
    await this.sendToUser(
      riderId,
      { title, body },
      { 
        tripId: String(tripId), 
        status: status, 
        action: 'open_tracking', 
        type: 'trip_update' 
      }
    );
  }

  async notifyChatMessage(receiverId, senderName, message, chatId, tripId) {
    return await this.sendToUser(
      receiverId,
      { title: `💬 رسالة من ${senderName}`, body: String(message).substring(0, 100) },
      { chatId: String(chatId), tripId: String(tripId), action: 'open_chat', type: 'chat', senderName: String(senderName) }
    );
  }
}

module.exports = new MasterNotificationService();
