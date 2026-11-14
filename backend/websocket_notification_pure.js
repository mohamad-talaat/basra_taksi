/**
 * ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
 * 🔌 PURE WEBSOCKET NOTIFICATION SERVICE
 * ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
 * Rebuilt adapter for socket_master.js.
 *
 * This file was missing from the repo (no git history was available to
 * restore it from — there is no .git directory in this project at all).
 * Rather than guess at lost code, this implementation deliberately
 * delegates all real notification delivery (FCM push + DB lookups) to
 * `notifications_master.js`, which is the verified, healthy, single
 * source of truth for sending notifications. This file only adds the
 * thin WebSocket-specific glue that socket_master.js expects and that
 * notifications_master.js does not provide:
 *   - setupSocketHandlers(socket)  → per-connection WS housekeeping
 *   - getOnlineDrivers/Riders/isUserOnline/getStats → presence helpers
 *   - parameter-order adapters for notifyTripAccepted / notifyTripStatus /
 *     notifyChatMessage, whose signatures differ slightly from the
 *     master service.
 * ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
 */

const masterNotificationService = require('./notifications_master');

class PureWebSocketNotificationService {
  constructor(io) {
    this.io = io;
    // Lightweight presence tracking. socket_master.js keeps its own
    // authoritative onlineDrivers/onlineRiders maps and unions them with
    // whatever this service reports (see global.getOnlineDrivers/Riders),
    // so these only need to be best-effort.
    this._driverHeartbeats = new Map(); // driverId -> last heartbeat ms
    this._riderHeartbeats = new Map();  // riderId  -> last heartbeat ms
    this._stats = { messagesSent: 0, lastEventAt: null };
  }

  /**
   * Per-socket WebSocket housekeeping. Called once for every new
   * connection from socket_master.js right after the socket connects.
   * Kept intentionally minimal/non-breaking: a heartbeat handler so
   * presence info stays fresh, plus a ready ack the client can ignore
   * safely if unused.
   */
  setupSocketHandlers(socket) {
    socket.emit('notification_service_ready', { timestamp: Date.now() });

    socket.on('ws_heartbeat', (data) => {
      const id = typeof data === 'string' ? data : data?.userId;
      const role = typeof data === 'object' ? data?.role : null;
      if (!id) return;
      if (role === 'driver') {
        this._driverHeartbeats.set(id, Date.now());
      } else if (role === 'rider') {
        this._riderHeartbeats.set(id, Date.now());
      }
    });

    socket.on('disconnect', () => {
      // socket_master.js already removes the driver/rider from its own
      // maps on disconnect; nothing additional required here.
    });
  }

  /**
   * Direct pass-through. notifications_master.sendToUser already emits
   * a socket event AND falls back to FCM, with the same (userId,
   * notification, data) signature socket_master.js calls with.
   */
  async sendToUser(userId, notification, data = {}) {
    this._touch();
    return masterNotificationService.sendToUser(userId, notification, data);
  }

  /**
   * Direct pass-through — same (driverIds, tripData) signature in both.
   */
  async notifyNearbyDrivers(driverIds, tripData) {
    this._touch();
    return masterNotificationService.notifyNearbyDrivers(driverIds, tripData);
  }

  /**
   * socket_master.js calls:
   *   notifyTripAccepted(riderId, driverName, tripId, { driverId, driverPhone, driverVehicle })
   * notifications_master.js has no exact equivalent, so this builds the
   * notification directly via sendToUser (mirrors the 'accepted' case in
   * notifyTripStatusUpdate but preserves the extra driver fields the
   * mobile app needs to render the accepted-trip screen).
   */
  async notifyTripAccepted(riderId, driverName, tripId, extra = {}) {
    this._touch();
    return masterNotificationService.sendToUser(
      riderId,
      { title: '✅ تم قبول الرحلة', body: `السائق ${driverName || 'السائق'} في الطريق إليك` },
      {
        tripId: String(tripId),
        status: 'accepted',
        action: 'open_tracking',
        type: 'trip_update',
        driverId: String(extra.driverId || ''),
        driverName: String(driverName || ''),
        driverPhone: String(extra.driverPhone || ''),
        driverVehicle: String(extra.driverVehicle || ''),
      }
    );
  }

  /**
   * socket_master.js calls: notifyTripStatus(riderId, status, driverName, tripId)
   * notifications_master.js has: notifyTripStatusUpdate(tripId, status, riderId, driverName)
   * Same data, different parameter order — adapt here.
   */
  async notifyTripStatus(riderId, status, driverName, tripId) {
    this._touch();
    return masterNotificationService.notifyTripStatusUpdate(tripId, status, riderId, driverName);
  }

  /**
   * socket_master.js calls:
   *   notifyChatMessage(receiverId, userType, senderName, message, chatId, tripId)
   * notifications_master.js has:
   *   notifyChatMessage(receiverId, senderName, message, chatId, tripId)
   * (no userType param). userType isn't used by the master implementation,
   * so it's accepted here for interface compatibility and simply dropped.
   */
  async notifyChatMessage(receiverId, userType, senderName, message, chatId, tripId) {
    this._touch();
    return masterNotificationService.notifyChatMessage(receiverId, senderName, message, chatId, tripId);
  }

  /**
   * Best-effort presence helpers. socket_master.js unions these with its
   * own authoritative in-memory maps (see global.getOnlineDrivers/Riders
   * /isUserOnline in socket_master.js), so returning the heartbeat-based
   * view here is safe — it can only add to, never override, the accurate
   * data socket_master.js already tracks itself.
   */
  getOnlineDrivers() {
    return Array.from(this._driverHeartbeats.keys());
  }

  getOnlineRiders() {
    return Array.from(this._riderHeartbeats.keys());
  }

  isUserOnline(userId) {
    if (this._driverHeartbeats.has(userId) || this._riderHeartbeats.has(userId)) {
      return true;
    }
    try {
      const room = this.io?.sockets?.adapter?.rooms?.get(`user:${userId}`);
      return !!(room && room.size > 0);
    } catch (e) {
      return false;
    }
  }

  getStats() {
    return {
      service: 'PureWebSocketNotificationService',
      driversTracked: this._driverHeartbeats.size,
      ridersTracked: this._riderHeartbeats.size,
      messagesSent: this._stats.messagesSent,
      lastEventAt: this._stats.lastEventAt,
    };
  }

  _touch() {
    this._stats.messagesSent += 1;
    this._stats.lastEventAt = Date.now();
  }
}

module.exports = PureWebSocketNotificationService;
