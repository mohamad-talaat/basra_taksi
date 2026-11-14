'use strict';
/**
 * middleware/socket_guard.js — مصادقة Socket.io ومنع الانضمام لغرف الآخرين
 *
 *  • installSocketAuth(io): عند الاتصال يقرأ handshake.auth.token (أو Authorization: Bearer) ويقبل
 *      Firebase ID Token أو JWT المستخدم أو JWT الأدمن.  توكن غير صالح ⇒ رفض الاتصال دائماً.
 *  • guardedJoin(socket, room): user:<uid> / driver:<uid> لا يدخلها إلا صاحبها، و admins للأدمن فقط.
 *  • guardedJoinTrip(socket, tripId, room): غرف الرحلات للراكب/السائق/أدمن فقط (فحص DB).
 *
 * AUTH_MODE=monitor (الافتراضي): الاتصال بدون توكن مسموح (التطبيقات القديمة لا ترسله) والانتهاكات تُسجَّل [SOCKET-SHADOW].
 * AUTH_MODE=enforce            : اتصال بدون توكن مرفوض، والانتهاكات تُحظر.
 */
const { identifyToken, authMode } = require('./auth_middleware');

function installSocketAuth(io) {
  io.use(async (socket, next) => {
    try {
      const t = (socket.handshake.auth && socket.handshake.auth.token) ||
        String(socket.handshake.headers.authorization || '').replace(/^Bearer /, '');
      const r = await identifyToken(t);
      if (r.admin) socket.data.admin = r.admin;
      else if (r.user) socket.data.user = r.user;
      else if (r.error || authMode() === 'enforce') return next(new Error('unauthorized'));
      return next();
    } catch (e) {
      return next(new Error('unauthorized'));
    }
  });
}

const who = (socket) => (socket.data.admin ? `admin:${socket.data.admin.uid}` : socket.data.user ? socket.data.user.uid : 'anon');

function deny(socket, why) {
  if (authMode() === 'enforce') {
    console.warn(`🚨 [SOCKET-BLOCKED] ${socket.id} by=${who(socket)} ${why}`);
    return false;
  }
  console.warn(`[SOCKET-SHADOW] ${socket.id} by=${who(socket)} كان سيُحظر: ${why}`);
  return true;
}

/** غرف لا تحتاج DB */
function canJoinRoom(socket, room) {
  if (socket.data.admin) return true;
  const u = socket.data.user;
  if (typeof room !== 'string' || room.length > 200) return deny(socket, 'invalid room');
  if (room === 'admins') return deny(socket, 'admins room is admin-only');
  const m = /^(user|driver):(.+)$/.exec(room);
  if (m) {
    if (u && m[2] !== u.uid) return deny(socket, `foreign room ${room}`);
    if (!u && authMode() === 'enforce') return deny(socket, `anonymous join ${room}`);
    return true;
  }
  if (!u && authMode() === 'enforce') return deny(socket, `anonymous join ${room}`);
  return true;
}

/** الانضمام لغرفة (يعيد true إذا انضم) */
function guardedJoin(socket, room) {
  if (!canJoinRoom(socket, room)) return false;
  socket.join(room);
  return true;
}

/** غرف الرحلات: الراكب/السائق/أدمن فقط */
async function guardedJoinTrip(socket, tripId, room) {
  try {
    if (typeof tripId !== 'string' || tripId.length > 128) return false;
    if (socket.data.admin) { socket.join(room); return true; }
    const u = socket.data.user;
    if (!u) {
      if (!deny(socket, `anonymous join trip ${tripId}`)) return false;
      socket.join(room); return true;
    }
    const { Trip } = require('../models');
    const trip = await Trip.findOne({ $or: [{ _id: tripId }, { tripCode: tripId }] }).select('riderId driverId nearbyDriverIds').lean();
    const ok = !!trip && (trip.riderId === u.uid || trip.driverId === u.uid ||
      (Array.isArray(trip.nearbyDriverIds) && trip.nearbyDriverIds.includes(u.uid)));
    if (!ok && !deny(socket, `uid=${u.uid} is not a party of trip ${tripId}`)) return false;
    socket.join(room);
    return true;
  } catch (e) {
    console.error('[socket_guard] trip join error:', e.message);
    return false;
  }
}

module.exports = { installSocketAuth, canJoinRoom, guardedJoin, guardedJoinTrip };
