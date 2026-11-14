// middleware/api_guards.js — منقول حرفياً من server.js (الأسطر 268-312) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { rateLimit, app } = ctx;

const createLimiter = (windowMs, max, skipFailedRequests = true) => rateLimit({ 
  windowMs, 
  max,
  skipFailedRequests,
  message: { error: 'Too many requests', retryAfter: windowMs / 1000 },
  standardHeaders: true,
  legacyHeaders: false,
  keyGenerator: (req) => req.ip || req.headers['x-forwarded-for'] || 'unknown',
  skip: (req) => {
    
    return req.path === '/health' || req.path === '/';
  }
});


app.use('/api/upload', createLimiter(15 * 60 * 1000, 20, false));

app.use('/api/trips', createLimiter(60 * 1000, 200));
app.use('/api/users', createLimiter(60 * 1000, 300)); 
app.use('/api/', createLimiter(15 * 60 * 1000, 1000));


const validateApiKey = (req, res, next) => {
  
  if (req.method === 'OPTIONS') {
    return next();
  }
  
  const path = req.path.replace(/\/$/, '');
  if (['/health', '/stats', '/', '/app/version', '/app-version'].includes(path) || (path.startsWith('/users') && req.method === 'POST')) {
    return next();
  }

  const receivedKey = (req.headers['x-api-key'] || req.headers['X-API-Key'] || '').toString().trim();
  const validKey = (process.env.API_SECRET || '').toString().trim();

  if (receivedKey === validKey && validKey !== '') {
    return next();
  }

  res.status(401).json({ error: 'Unauthorized - Valid API Key Required' });
};


app.use('/api', validateApiKey);

  Object.assign(ctx, { createLimiter });
};
