// lib/app_factory.js — إنشاء app/server/io (منقول حرفياً من server.js الأسطر 60-92)
module.exports = function createApp(ctx) {
  const { express, http, SecurityMiddleware, socketLib, installSocketAuth, canJoinRoom, notificationService } = ctx;


const app = express();
app.set('trust proxy', 1);   // خلف Nginx: req.ip = IP العميل الحقيقي (ضروري للـ rate limit والسجلات)
app.disable('x-powered-by');
const server = http.createServer(app);
const security = new SecurityMiddleware();

const io = socketLib(server, {
  cors: {
    origin: process.env.ALLOWED_ORIGINS?.split(',') || '*',
    methods: ['GET', 'POST'],
    credentials: true
  },
  transports: ['websocket', 'polling'],
  pingTimeout: 60000,
  pingInterval: 25000,
  maxHttpBufferSize: 1e6,
});

 

global.io = io;
installSocketAuth(io);   // Firebase/JWT عند الاتصال (monitor: اختياري — enforce: إلزامي)
global.canJoinRoom = canJoinRoom;
global.notificationService = notificationService;

console.log('🔌 Socket.io initialized');


const setupMasterSocket = require('../socket_master');
const { io: socketIO } = setupMasterSocket(io);

console.log('✅ Master Socket + Notifications loaded');
  return { app, server, security, io, socketIO };
};
