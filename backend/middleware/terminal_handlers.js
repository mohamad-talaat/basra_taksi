// middleware/terminal_handlers.js — منقول حرفياً من server.js (الأسطر 2021-2031) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, server, mongoose, redisManager } = ctx;

app.use((req, res) => {
  res.status(404).json({ error: 'Not Found' });
});

app.use((err, req, res, next) => {
  console.error('Error:', err);
  res.status(500).json({ error: 'Internal Server Error' });
});


process.on('SIGTERM', async () => {
  console.log('SIGTERM signal received: closing HTTP server');
  server.close(() => {
    mongoose.connection.close(false, async () => {
      console.log('MongoDB connection closed');
      await redisManager.disconnect();
      console.log('Redis connection closed');
      process.exit(0);
    });
  });
});
};
