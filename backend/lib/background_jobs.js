// lib/background_jobs.js — منقول حرفياً من server.js (الأسطر 2270-2275) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { AdvancedFeatures, TripLocking } = ctx;

require('../ads/ad_service').startCleanupJob();

// finish trip payments stuck in paymentState 'applying' (>5 min, within the safe marker window) - see lib/payment_sweeper.js
require('./payment_sweeper').startPaymentSweeper({ models: ctx.models, redisManager: ctx.redisManager });

setInterval(() => {
  AdvancedFeatures.autoUnsuspendExpired().catch(console.error);
}, 60 * 60 * 1000);


setInterval(() => {
  TripLocking.cancelExpiredTrips().catch(err => {
    console.error('❌ Cron error:', err);
  });
}, 10 * 1000);
};
