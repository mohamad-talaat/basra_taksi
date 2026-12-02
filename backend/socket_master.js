/**
 * ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
 * 🎯 MASTER SOCKET SYSTEM - Pure WebSocket (NO FIREBASE)
 * ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
 */

const PureWebSocketNotificationService = require('./websocket_notification_pure');
const logger = require('./lib/logger');
const { guardedJoin, guardedJoinTrip } = require('./middleware/socket_guard');

/** Optional Socket.IO ack (additive: old clients send none, so this is a no-op for them). */
function ackReply(ack, ok) {
  if (typeof ack !== 'function') return;
  try { ack({ ok: ok !== false }); } catch (e) { logger.debug('[SOCKET-ACK] ack failed:', e && e.message); }
}

module.exports = function setupMasterSocket(io) {
  const onlineDrivers = new Map();
  const onlineRiders = new Map();
  
  
  const notificationService = new PureWebSocketNotificationService(io);

  // Disconnect grace: a transient socket drop must NOT flip the driver offline while
  // the driver is still sending heartbeats (HTTP) or has re-registered another socket.
  const OFFLINE_GRACE_MS = 20000;
  const HEARTBEAT_FRESH_MS = 45000;
  const MAX_OFFLINE_CHECKS = 3;
  function scheduleOfflineCheck(driverId, attempt) {
    setTimeout(async () => {
      try {
        if (onlineDrivers.has(driverId)) return; // reconnected
        const { User } = require('./models');
        const cutoff = new Date(Date.now() - HEARTBEAT_FRESH_MS);
        // Atomic conditional update: only zero when there is no fresh heartbeat.
        const res = await User.updateOne(
          { uid: driverId, $or: [{ lastLocationUpdate: { $lt: cutoff } }, { lastLocationUpdate: { $exists: false } }] },
          { $set: { 'additionalData.isOnline': false } }
        );
        if (res && res.modifiedCount > 0) {
          logger.debug(`DB: Driver ${driverId} set to Offline after disconnect grace`);
        } else if (attempt + 1 < MAX_OFFLINE_CHECKS) {
          scheduleOfflineCheck(driverId, attempt + 1); // heartbeat still fresh: re-check later
        }
      } catch (e) { logger.error('Error updating status on disconnect:', e); }
    }, attempt === 0 ? OFFLINE_GRACE_MS : HEARTBEAT_FRESH_MS).unref();
  }
  
  io.on('connection', (socket) => {
    logger.debug(`🔌 Socket connected: ${socket.id}`);
    
    
    notificationService.setupSocketHandlers(socket);
    
    
    
    
    
    
    socket.on('register_rider', (data, ack) => {
      const riderId = typeof data === 'string' ? data : data?.riderId;
      if (!riderId) return ackReply(ack, false);
      
      const riderRoom = `user:${riderId}`;
      if (!guardedJoin(socket, riderRoom)) return ackReply(ack, false);
      socket.join('riders');
      
      onlineRiders.set(riderId, {
        socketId: socket.id,
        room: riderRoom,
        lastSeen: Date.now(),
        connectedAt: Date.now()
      });
      
      logger.debug(`✅ Rider ${riderId} online (Total: ${onlineRiders.size})`);
      socket.emit('rider_registration_confirmed', { riderId, room: riderRoom, timestamp: Date.now() });
      ackReply(ack, true);
    });
    
    
socket.on('join_chat', (data, ack) => {
  const chatId = typeof data === 'string' ? data : data?.chatId;
  if (!chatId) ackReply(ack, false);
  if (chatId) {
    ackReply(ack, guardedJoin(socket, `chat:${chatId}`));
    logger.debug(`📡 User joined chat room: chat:${chatId}`);
  }
});
    
    socket.on('register_driver', async (data, ack) => {
      const driverId = typeof data === 'string' ? data : data?.driverId;
      if (!driverId) return ackReply(ack, false);
      const driverRoom = `driver:${driverId}`;
      const userRoom = `user:${driverId}`;
      if (!guardedJoin(socket, driverRoom) || !guardedJoin(socket, userRoom)) return ackReply(ack, false);
      socket.join('drivers');
      onlineDrivers.set(driverId, {
        socketId: socket.id,
        room: driverRoom,
        lastSeen: Date.now(),
        connectedAt: Date.now()
      });
      
      try {
        const { User } = require('./models');
      
        await User.updateOne({ uid: driverId }, { $set: { 'additionalData.isOnline': true, lastSeen: new Date() } });
      } catch (e) { logger.error('❌ isOnline update error:', e.message); }
      logger.debug(`✅ Driver ${driverId} online (Total: ${onlineDrivers.size})`);
      socket.emit('driver_registration_confirmed', { driverId, room: driverRoom, timestamp: Date.now() });
      ackReply(ack, true);
    });

    
    socket.on('join_user_room', (userId, ack) => {
      if (!(userId && typeof userId === 'string')) ackReply(ack, false);
      if (userId && typeof userId === 'string') {
        ackReply(ack, guardedJoin(socket, `user:${userId}`));
        logger.debug(`👥 Socket ${socket.id} joined user:${userId}`);
      }
    });

    
    socket.on('join', (roomName) => {
      if (roomName && typeof roomName === 'string') {
        guardedJoin(socket, roomName);
        logger.debug(`👥 Socket ${socket.id} joined room: ${roomName}`);
      }
    });
    
    socket.on('driver_online', (data) => {
      const driverId = typeof data === 'string' ? data : data?.driverId;
      if (driverId && onlineDrivers.has(driverId)) {
        onlineDrivers.get(driverId).lastSeen = Date.now();
      }
    });
  socket.on('driver_offline', async (data) => {
  const driverId = typeof data === 'string' ? data : data?.driverId;
  if (driverId) {
    socket.leave(`driver:${driverId}`);
    socket.leave('drivers');
    onlineDrivers.delete(driverId);
    
    try {
      const { User } = require('./models');
      await User.updateOne({ uid: driverId }, { $set: { 'additionalData.isOnline': false } });
    } catch (e) { logger.error(e); }
    
    logger.debug(`⚪ Driver ${driverId} offline manually`);
  }
});


    socket.on('trip_created', async (data) => {
      const { tripId, nearbyDriverIds } = data;
      if (!tripId || !nearbyDriverIds?.length) return;
      try {
        // NOTE: FCM for new_trip_request is already sent by tripRoutes.js
        // (via MasterNotificationService.notifyNearbyDrivers) the moment the
        // HTTP trip-creation endpoint is called. Calling notifyNearbyDrivers
        // here again would fire a SECOND FCM (with a notification block from
        // PureWebSocketNotificationService), causing the duplicate bell-icon
        // notification visible in the Android status bar.
        // This handler now only forwards the real-time socket event so that
        // online drivers who are already connected receive the trip data
        // instantly — no FCM duplication.
        const { Trip } = require('./models');
        const trip = await Trip.findById(tripId).lean();
        if (!trip) return;

        const onlineInSocket = nearbyDriverIds.filter(uid => {
          const room = io.sockets.adapter.rooms.get(`driver:${uid}`);
          return room && room.size > 0;
        });
        const eligibleIds = onlineInSocket.length > 0 ? onlineInSocket : nearbyDriverIds;
        logger.debug(`[trip_created] socket-only emit → ${eligibleIds.length} drivers (no FCM)`);

        // Socket-only: no FCM here
        eligibleIds.forEach(uid => {
          io.to(`driver:${uid}`).emit('new_trip_request', {
            tripId: trip._id.toString(),
            pickupAddress: trip.pickupLocation?.address,
            destinationAddress: trip.destinationLocation?.address,
            fare: trip.fare,
            distance: trip.distance,
            estimatedDuration: trip.estimatedDuration || 1,
            pickupLat: trip.pickupLocation?.lat,
            pickupLng: trip.pickupLocation?.lng,
          });
        });
      } catch (e) { logger.error('❌ trip_created socket error:', e.message); }
    });

    socket.on('trip_accepted', async (data) => {
      const { tripId, driverId, riderId, driverName } = data || {};
      if (!tripId || !driverId || !riderId) return;
      
      // The relay is only legitimate for a trip the DB really shows as accepted by that driver for that rider:
      // otherwise any socket client could announce a fake acceptance (or broadcast trip_accepted_by_other).
      try {
        const accepted = await require('./models').Trip.findOne({
          _id: tripId, driverId, riderId,
          status: { $in: ['accepted', 'driver_arrived', 'in_progress'] },
        }).select('_id').lean();
        if (!accepted) {
          logger.warn(`[SOCKET-ACCEPT-REJECTED] trip=${tripId} driver=${driverId} socket=${socket.id}`);
          return;
        }
      } catch (e) {
        logger.error('trip_accepted verify error:', e.message);
        return;
      }
      
      // Real-time socket delivery to rider
      io.to(`user:${riderId}`).emit('trip_accepted', data);
      io.emit('trip_accepted_by_other', { tripId, driverId });
      
      // FCM push (data-only, via MasterNotificationService) —
      // avoid calling PureWebSocketNotificationService which sends FCM
      // with a notification block and causes duplicates.
      const notifMaster = require('./notifications_master');
      await notifMaster.notifyTripStatusUpdate(
        tripId, 'accepted', riderId, driverName
      ).catch(e => logger.error('notifyTripAccepted error:', e.message));
      
      logger.info(`✅ Trip ${tripId} accepted by driver ${driverId}`);
    });
    
    socket.on('trip_status_update', async (data) => {
      const { tripId, status, riderId, driverName } = data;
      
      // Real-time socket delivery
      io.to(`trip:${tripId}`).emit('trip_status_changed', data);
      io.to(`user:${riderId}`).emit('trip_status_changed', data);
      
      // FCM push via MasterNotificationService only (data-only, no duplicates)
      const notifMaster = require('./notifications_master');
      await notifMaster.notifyTripStatusUpdate(
        tripId, status, riderId, driverName
      ).catch(e => logger.error('notifyTripStatus error:', e.message));
      
      logger.info(`📍 Trip ${tripId} status: ${status}`);
    });
    
    socket.on('trip_cancelled', async (data) => {
      const { tripId, riderId, driverId, cancelledBy } = data;
      
      
      const targetUserId = cancelledBy === driverId ? riderId : driverId;
      
      if (driverId) io.to(`driver:${driverId}`).emit('trip_cancelled', data);
      if (riderId) io.to(`user:${riderId}`).emit('trip_cancelled', data);
      io.to(`trip:${tripId}`).emit('trip_cancelled', data);
      
      
      if (targetUserId) {
        await notificationService.sendToUser(
          targetUserId,
          { title: ' الرحلة', body: 'تم إلغاء الرحلة' },
          { type: 'trip_cancelled', tripId }
        ).catch(err => logger.error('Notification error:', err));
      }
      
      logger.info(`❌ Trip ${tripId} cancelled by ${cancelledBy}`);
    });
    
    
    
    
    
 socket.on('send_chat_message', async (data) => {
  const { chatId, senderId, receiverId, message, tripId, senderName } = data;

  const payload = {
    chatId,
    message: {
      ...data,
      timestamp: new Date(),
      read: false
    },
    tripId
  };

  
  io.to(`user:${receiverId}`).emit('new_message', payload); 
  io.to(`chat:${chatId}`).emit('new_message', payload);

io.to('admins').emit('refresh_chat_list', { chatId, tripId });
      
      
      const User = require('./models').User;
      const receiver = await User.findById(receiverId).select('userType').lean();
      
      if (receiver) {
        await notificationService.notifyChatMessage(
          receiverId,
          receiver.userType,
          senderName || 'مستخدم',
          message,
          chatId,
          tripId
        );
      }
      
      logger.debug(`💬 Message ${senderId} → ${receiverId} in chat ${chatId}`);
    });
    
    
    
    
    
    // Live driver fix -> Redis (read by the public share page). Only the verified driver of the trip may write it.
    const persistDriverFix = async (tripId, lat, lng) => {
      try {
        const uid = socket.data.user && socket.data.user.uid;
        const la = Number(lat);
        const ln = Number(lng);
        if (!uid || !Number.isFinite(la) || !Number.isFinite(ln) || Math.abs(la) > 90 || Math.abs(ln) > 180) return;
        const redisManager = require('./redis_manager');
        if (!redisManager.isConnected || !redisManager.client || typeof redisManager.client.setex !== 'function') return;
        const cache = socket.data.driverTrips || (socket.data.driverTrips = new Map());
        const key = String(tripId);
        let realId = cache.get(key);
        if (!realId) {
          const t = await require('./models').Trip.findOne({ $or: [{ _id: key }, { tripCode: key }] }).select('driverId').lean();
          if (!t || t.driverId !== uid) return;
          realId = String(t._id);
          cache.set(key, realId);
        }
        await redisManager.client.setex(`trip_location:${realId}`, 60, JSON.stringify({ lat: la, lng: ln, timestamp: Date.now() }));
      } catch (e) { logger.debug('persistDriverFix failed: ' + (e && e.message)); }
    };

    socket.on('update_location', (data) => {
      const { tripId, lat, lng, userId, userType } = data;
      if (tripId && lat && lng) {
        socket.to(`trip:${tripId}`).emit('location_changed', { 
          userId, 
          userType, 
          lat, 
          lng, 
          timestamp: Date.now() 
        });
        persistDriverFix(tripId, lat, lng);
      }
    });
    
    socket.on('join_trip', async (data, ack) => {
      const { tripId } = data;
      if (!tripId) ackReply(ack, false);
      if (tripId) {
        ackReply(ack, await guardedJoinTrip(socket, tripId, `trip:${tripId}`));
        logger.debug(`📍 Socket ${socket.id} joined trip ${tripId}`);
      }
    });
    
    socket.on('leave_trip', (data) => {
      const { tripId } = data;
      if (tripId) {
        socket.leave(`trip:${tripId}`);
        logger.debug(`🚪 Socket ${socket.id} left trip ${tripId}`);
      }
    });
    
    
    
    

socket.on('disconnect', () => {

  
  for (const [driverId, info] of onlineDrivers.entries()) {
    if (info.socketId === socket.id) {
      onlineDrivers.delete(driverId);
      logger.debug(`🚪 Driver ${driverId} disconnected (Socket)`);
      
      
      scheduleOfflineCheck(driverId, 0);
      break;
    }
  }

  
  for (const [riderId, info] of onlineRiders.entries()) {
    if (info.socketId === socket.id) {
      onlineRiders.delete(riderId);
      logger.debug(`🚪 Rider ${riderId} disconnected`);
      break;
    }
  }
});    
    
    
  });
  
  
  global.getOnlineDrivers = () => {
    const wsDrivers = notificationService.getOnlineDrivers();
    const socketDrivers = Array.from(onlineDrivers.keys());
    return [...new Set([...wsDrivers, ...socketDrivers])];
  };
  
  global.getOnlineRiders = () => {
    const wsRiders = notificationService.getOnlineRiders();
    const socketRiders = Array.from(onlineRiders.keys());
    return [...new Set([...wsRiders, ...socketRiders])];
  };
  
  global.isUserOnline = (userId) => {
    return notificationService.isUserOnline(userId) || onlineDrivers.has(userId) || onlineRiders.has(userId);
  };
  
  global.broadcastToDrivers = (driverIds, event, data) => {
    driverIds.forEach(id => {
      const room = `driver:${id}`;
      io.to(room).emit(event, data);
    });
    logger.debug(`📤 Broadcasted ${event} to ${driverIds.length} drivers`);
  };
  
  global.broadcastToRiders = (riderIds, event, data) => {
    riderIds.forEach(id => {
      const room = `user:${id}`;
      io.to(room).emit(event, data);
    });
    logger.debug(`📤 Broadcasted ${event} to ${riderIds.length} riders`);
  };
  
  global.notificationService = notificationService;
  
  
  global.getNotificationStats = () => {
    return {
      ...notificationService.getStats(),
      socketDrivers: onlineDrivers.size,
      socketRiders: onlineRiders.size
    };
  };
  
  return { io, onlineDrivers, onlineRiders, notificationService };
};
