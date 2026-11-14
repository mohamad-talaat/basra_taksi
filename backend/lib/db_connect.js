// lib/db_connect.js — منقول حرفياً من server.js (الأسطر 315-315) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { mongoose, models, redisManager, notificationService } = ctx;

mongoose.connect(process.env.MONGODB_URI || 'mongodb://127.0.0.1:27017/taxibasra', {
  maxPoolSize: 100,      
  minPoolSize: 20,       
  serverSelectionTimeoutMS: 5000,
  socketTimeoutMS: 45000,
  maxIdleTimeMS: 30000,  
  compressors: ['zlib'], 
  retryWrites: true,
  w: 'majority'
}).then(async () => {
  console.log('✅ MongoDB connected (Pool: 100)');
  console.log('🔑 API Key Loaded. Length:', process.env.API_SECRET ? process.env.API_SECRET.length : 0);
    console.log('✅ MongoDB Connected');
  
  
  require('../driver_cleanup_cron');
  
  await models.User.createIndexes();
  await models.Trip.createIndexes();
  if (models.Transaction) await models.Transaction.createIndexes();
  if (models.Rating) await models.Rating.createIndexes();
  console.log('✅ Indexes created');
  
  await redisManager.connect();
  await notificationService.initialize();
  
  console.log('🚀 System Ready for Production');
}).catch(e => {
  console.error('❌ MongoDB error:', e);
  process.exit(1);
});
};
