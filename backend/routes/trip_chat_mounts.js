// routes/trip_chat_mounts.js — منقول حرفياً من server.js (الأسطر 1036-1059) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { createLimiter, models, io, redisManager, notificationService, app } = ctx;

const tripCreationLimiter = createLimiter(60 * 1000, 3);

const tripRoutes = require('../tripRoutes')(models, io, redisManager, notificationService, tripCreationLimiter);
const chatRoutes = require('../chatRoutes')(models, io);

app.use('/api/trips', tripRoutes);
app.use('/api/chat', chatRoutes);
console.log('✅ Trip routes loaded from separate file');
console.log('✅ Chat routes loaded');

const TripLock = new Map();


setInterval(() => {
  const now = Date.now();
  const LOCK_TIMEOUT = 15000;
  for (const [tripId, lockData] of TripLock.entries()) {
    if (now - lockData.timestamp > LOCK_TIMEOUT) {
      TripLock.delete(tripId);
      console.log(`🧹 Removed stale lock for trip: ${tripId}`);
    }
  }
}, 30000);
console.log('✅ Race condition protection enabled');
};
