// lib/start_server.js — منقول حرفياً من server.js (الأسطر 2286-2327) بلا تغيير في المنطق
const logger = require('./logger');

module.exports = function register(ctx) {
  const { app, server } = ctx;

  // ⛔ تم إلغاء الحذف الدوري للرحلات المكتملة/الملغاة: هي سجلات محاسبية/رقابية لا تُحذف نهائياً أبداً
  // (وأي محاولة Trip.deleteMany ترمي HARD_DELETE_FORBIDDEN من models.js).

  // Route dump: debug mode only (NODE_ENV !== 'production' or LOG_DEBUG=1)
  function showRoutes(stack, prefix = '') {
    stack.forEach((layer) => {
      if (layer.route) {
        const m = Object.keys(layer.route.methods).join(',').toUpperCase();
        logger.debug(`[ROUTE] ${m.padEnd(10)} ${prefix}${layer.route.path}`);
      } else if (layer.name === 'router' && layer.handle.stack) {
        const mount = layer.regexp.fast_slash ? '' : layer.regexp.source
          .replace('^\\/', '/').replace('\\/?(?=\\/|$)', '').replace(/\\\//g, '/');
        logger.debug(`[MOUNT] ${prefix}${mount || '/'}`);
        showRoutes(layer.handle.stack, prefix + mount);
      }
    });
  }

  if (logger.isDebug() && app._router && app._router.stack) {
    logger.debug('========== REGISTERED ROUTES (in match order) ==========');
    showRoutes(app._router.stack);
    logger.debug('========================================================');
  }

  const PORT = process.env.PORT || 3000;

  const startServer = () => {
    server.listen(PORT, process.env.BIND_HOST || '0.0.0.0', () => {
      console.log(`
    🚀==================================================🚀
       SERVER RUNNING ON PORT: ${PORT}
       SYSTEM STATUS: ACTIVE
       HEALTH CHECK: http://localhost:${PORT}/
    🚀==================================================🚀
      `);
    });
  };

  server.on('error', (e) => {
    if (e.code === 'EADDRINUSE') {
      console.error(`❌ Port ${PORT} is already in use. Please run: fuser -k ${PORT}/tcp`);
      process.exit(1); 
    }
  });

  startServer();
};