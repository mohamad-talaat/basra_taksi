// middleware/base_stack.js — منقول حرفياً من server.js (الأسطر 96-141) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, corsMiddleware, helmet, compression, express, attachIdentity,
    mongoSanitize, limiters, path, rootDir } = ctx;

// DEBUG: transparent request log (set LOG_REQUESTS=0 to silence). If a request shows here -> it reached Node; if not -> Nginx/Proxy dropped it.
app.use((req, res, next) => {
  if (process.env.LOG_REQUESTS === '0') return next();
  const t0 = Date.now();
  console.log(`[REQ ->] ${new Date().toISOString()} ${req.method} ${req.originalUrl} ip=${req.headers['x-forwarded-for'] || req.ip} origin=${req.headers.origin || '-'}`);
  res.on('finish', () => console.log(`[REQ <-] ${req.method} ${req.originalUrl} ${res.statusCode} ${Date.now() - t0}ms`));
  next();
});

app.use(corsMiddleware());   // بديل الـ CORS اليدوي (نفس السلوك افتراضياً؛ CORS_STRICT=true للتقييد بـ ALLOWED_ORIGINS)


if (process.env.NODE_ENV === 'production') {
  app.use(helmet({
    crossOriginResourcePolicy: { policy: "cross-origin" },
    contentSecurityPolicy: {
      directives: {
        defaultSrc: ["'self'"],
        imgSrc: ["'self'", "data:", "https:"],
      }
    }
  }));
}
app.use(compression());

// صور base64 من اللوحة تحتاج حجماً أكبر؛ باقي المسارات 5MB (كانت 10MB لكل شيء)
app.use(['/api/upload/image', '/api/images/upload/base64'], express.json({ limit: '10mb' }));
app.use(express.json({ limit: '5mb' }));

// ══════ سلسلة الأمان (تسبق كل الـ Routers) ══════
app.use(attachIdentity);              // Admin JWT / User JWT / Firebase token → req.admin / req.user (كل المسارات بما فيها /stats)
app.use(mongoSanitize);               // يحذف مفاتيح $ من body/query/params (NoSQL injection)
app.use('/api', limiters.api);        // Rate limit عام بالهوية أو IP

// app.use('/uploads', (req, res, next) => {
//   res.header('Access-Control-Allow-Origin', '*');
//   res.header('Access-Control-Allow-Methods', 'GET, OPTIONS');
//   res.header('Access-Control-Allow-Headers', 'Origin, X-Requested-With, Content-Type, Accept, Authorization');
  
//   // إذا كان الطلب استكشافياً لـ CORS، قم بالرد بنجاح فوراً دون تمريره للـ static
//   if (req.method === 'OPTIONS') {
//     return res.sendStatus(200);
//   }
//   next();
// }, express.static(path.join(rootDir, 'uploads')));

app.use('/uploads', (req, res, next) => {
  res.header('Access-Control-Allow-Origin', '*');
  res.header('Access-Control-Allow-Methods', 'GET');
  next();
}, express.static(path.join(rootDir, 'uploads')));
};
