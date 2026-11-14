// lib/background_jobs.js — منقول حرفياً من server.js (الأسطر 2270-2275) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { AdvancedFeatures, TripLocking } = ctx;

require('../ads/ad_service').startCleanupJob();

setInterval(() => {
  AdvancedFeatures.autoUnsuspendExpired().catch(console.error);
}, 60 * 60 * 1000);


setInterval(() => {
  TripLocking.cancelExpiredTrips().catch(err => {
    console.error('❌ Cron error:', err);
  });
}, 10 * 1000);
};
