// middleware/terminal_handlers.js — منقول حرفياً من server.js (الأسطر 2021-2031) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, server, mongoose, redisManager, io } = ctx;

app.use((req, res) => {
  res.status(404).json({ error: 'Not Found' });
});

app.use((err, req, res, next) => {
  console.error('Error:', err);
  res.status(500).json({ error: 'Internal Server Error' });
});


let shuttingDown = false;
const FORCE_EXIT_MS = 10000; // must stay below pm2 kill_timeout

const gracefulShutdown = async (signal) => {
  if (shuttingDown) return;
  shuttingDown = true;
  app.locals.shuttingDown = true; // /health -> 503 so the proxy stops routing here
  console.log(`${signal} received: graceful shutdown started`);

  const forceTimer = setTimeout(() => {
    console.error('Graceful shutdown timed out, forcing exit');
    process.exit(1);
  }, FORCE_EXIT_MS);
  forceTimer.unref();

  let exitCode = 0;
  const step = async (label, fn) => {
    try { await fn(); } catch (e) { exitCode = 1; console.error(`Shutdown step failed [${label}]:`, e.message); }
  };

  await step('cron', async () => {
    require('node-cron').getTasks().forEach((t) => t.stop());
    require('../cron/retention_purge').stop();
  });
  await step('http+socket', () => new Promise((resolve) => {
    if (typeof server.closeIdleConnections === 'function') server.closeIdleConnections();
    // io.close() also closes the underlying HTTP server
    if (io && typeof io.close === 'function') io.close(() => resolve());
    else server.close(() => resolve());
  }));
  await step('mongodb', () => mongoose.connection.close(false));
  await step('redis', () => redisManager.disconnect());

  console.log('Graceful shutdown complete');
  process.exit(exitCode);
};

process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
process.on('SIGINT', () => gracefulShutdown('SIGINT'));
};
