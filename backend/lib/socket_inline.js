// lib/socket_inline.js — منقول حرفياً من server.js (الأسطر 1825-1946) بلا تغيير في المنطق
const logger = require('./logger');

module.exports = function register(ctx) {
  const { io, guardedJoinTrip, canJoinRoom } = ctx;

const activeTrips = new Map();
const connectedClients = new Map();
const updateRateLimit = new Map();
const connectionAttempts = new Map();

const MAX_CONN_ATTEMPTS = 5;
const CONN_WINDOW = 60000;

io.use((socket, next) => {
  const ip = socket.handshake.address;
  const now = Date.now();
  
  if (!connectionAttempts.has(ip)) {
    connectionAttempts.set(ip, []);
  }
  
  const attempts = connectionAttempts.get(ip);
  const recentAttempts = attempts.filter(time => now - time < CONN_WINDOW);
  
  if (recentAttempts.length >= MAX_CONN_ATTEMPTS) {
    return next(new Error('Too many connection attempts'));
  }
  
  recentAttempts.push(now);
  connectionAttempts.set(ip, recentAttempts);
  next();
});

const checkRateLimit = (socketId) => {
  const now = Date.now();
  const lastUpdate = updateRateLimit.get(socketId) || 0;
  if (now - lastUpdate < 3000) return false;
  updateRateLimit.set(socketId, now);
  return true;
};

io.on('connection', (socket) => {
  logger.debug(`✅ ${socket.id} connected`);
  
  socket.on('join_trip', (data) => {
    const { tripId, userId, userType } = data;
    if (!tripId || !userId) {
      return socket.emit('error', { message: 'Invalid data' });
    }
    
    guardedJoinTrip(socket, tripId, tripId).catch(() => {});   // ينضم فقط إن كان راكب/سائق الرحلة (أو أدمن)
    connectedClients.set(socket.id, { userId: (socket.data.user && socket.data.user.uid) || userId, userType, tripId });
    
    const trip = activeTrips.get(tripId);
    if (trip) {
      socket.emit('location_changed', { 
        lat: trip.lat, 
        lng: trip.lng, 
        timestamp: trip.lastUpdate 
      });
    }
    
    logger.debug(`📍 ${userId} (${userType}) joined trip ${tripId}`);
  });
  
  
  socket.on('join', (room) => {
    if (room && typeof room === 'string' && canJoinRoom(socket, room)) {
      socket.join(room);
      logger.debug(`✅ Socket ${socket.id.substring(0, 8)} joined room: ${room}`);
    }
  });
  
  socket.on('update_location', (data) => {
    const { tripId, lat, lng } = data;
    if (!tripId || lat === undefined || lng === undefined) {
      return socket.emit('error', { message: 'Invalid data' });
    }
    
    const client = connectedClients.get(socket.id);
    if (!client || client.userType !== UserType.driver) {
      return socket.emit('error', { message: 'Unauthorized' });
    }
    
    if (!checkRateLimit(socket.id)) return;
    
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      return socket.emit('error', { message: 'Invalid coordinates' });
    }
    
    activeTrips.set(tripId, { 
      driverId: client.userId, 
      lat, 
      lng, 
      lastUpdate: Date.now() 
    });
    
    io.to(tripId).emit('location_changed', { lat, lng, timestamp: Date.now() });
  });
  
  socket.on('end_trip', (data) => {
    const { tripId } = data;
    if (activeTrips.has(tripId)) {
      activeTrips.delete(tripId);
      io.to(tripId).emit('trip_ended', { tripId });
      logger.debug(`🏁 Trip ${tripId} ended`);
    }
  });
  
  socket.on('disconnect', () => {
    connectedClients.delete(socket.id);
    updateRateLimit.delete(socket.id);
    logger.debug(`❌ ${socket.id} disconnected`);
  });
});

setInterval(() => {
  const now = Date.now();
  for (const [ip, attempts] of connectionAttempts.entries()) {
    const recent = attempts.filter(time => now - time < CONN_WINDOW);
    if (recent.length === 0) {
      connectionAttempts.delete(ip);
    } else {
      connectionAttempts.set(ip, recent);
    }
  }
}, 5 * 60 * 1000);

  Object.assign(ctx, { activeTrips, connectedClients });
};
