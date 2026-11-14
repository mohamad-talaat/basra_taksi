const crypto = require('crypto');


class SecurityMiddleware {
  constructor(apiSecret) {
    // لا سر افتراضي: بدون API_SECRET يُولّد سر عشوائي لكل تشغيل (فتصبح التوقيعات غير قابلة للتزييف)
    this.apiSecret = apiSecret || process.env.API_SECRET || crypto.randomBytes(32).toString('hex');
    this.ipRequestCounts = new Map();
    this.blockedIPs = new Set();
    this.cleanupInterval = setInterval(() => this.cleanupOldEntries(), 60000);
    
    console.log('🔒 Security Middleware initialized');
  }

  
  verifySignature(req, res, next) {
    const signature = req.headers['x-signature'];
    const timestamp = req.headers['x-timestamp'];
    
    if (!signature || !timestamp) {
      return res.status(401).json({ error: 'Missing security headers' });
    }

    
    const age = Date.now() - parseInt(timestamp);
    if (age > 5 * 60 * 1000 || age < 0) {
      return res.status(401).json({ error: 'Request expired or invalid timestamp' });
    }

    
    const data = `${req.path}${timestamp}`;
    const expectedSig = crypto
      .createHmac('sha256', this.apiSecret)
      .update(data)
      .digest('hex');

    
    if (!this.secureCompare(signature, expectedSig)) {
      console.warn(`⚠️ Invalid signature from ${req.ip}`);
      return res.status(403).json({ error: 'Invalid signature' });
    }

    next();
  }

  
  secureCompare(a, b) {
    const A = Buffer.from(String(a)); const B = Buffer.from(String(b));
    if (A.length !== B.length) return false;
    return crypto.timingSafeEqual(A, B);
  }

  
  ipRateLimiter(maxRequests = 100, windowMs = 60000) {
    return (req, res, next) => {
      const ip = this.getClientIP(req);
      
      
      if (this.blockedIPs.has(ip)) {
        return res.status(403).json({ 
          error: 'IP blocked due to suspicious activity',
          retryAfter: 3600 
        });
      }
      
      const now = Date.now();
      
      if (!this.ipRequestCounts.has(ip)) {
        this.ipRequestCounts.set(ip, []);
      }

      const requests = this.ipRequestCounts.get(ip);
      const recentRequests = requests.filter(time => now - time < windowMs);
      
      if (recentRequests.length >= maxRequests) {
        
        if (recentRequests.length >= maxRequests * 3) {
          this.blockedIPs.add(ip);
          console.warn(`🚫 IP ${ip} blocked (excessive requests)`);
          setTimeout(() => this.blockedIPs.delete(ip), 3600000); 
        }
        
        return res.status(429).json({ 
          error: 'Rate limit exceeded',
          retryAfter: Math.ceil(windowMs / 1000),
          limit: maxRequests,
          window: `${windowMs / 1000}s`
        });
      }

      recentRequests.push(now);
      this.ipRequestCounts.set(ip, recentRequests);
      
      
      res.setHeader('X-RateLimit-Limit', maxRequests);
      res.setHeader('X-RateLimit-Remaining', maxRequests - recentRequests.length);
      res.setHeader('X-RateLimit-Reset', new Date(now + windowMs).toISOString());
      
      next();
    };
  }

  
  getClientIP(req) {
    // لا نثق بـ X-Forwarded-For القادم من العميل (يُزوّر). req.ip يعتمد على app.set('trust proxy', 1) خلف Nginx.
    return req.ip || (req.socket && req.socket.remoteAddress) || 'unknown';
  }

  
  cleanupOldEntries() {
    const now = Date.now();
    const cutoff = 5 * 60 * 1000; 

    let cleaned = 0;
    for (const [ip, requests] of this.ipRequestCounts.entries()) {
      const recent = requests.filter(time => now - time < cutoff);
      if (recent.length === 0) {
        this.ipRequestCounts.delete(ip);
        cleaned++;
      } else {
        this.ipRequestCounts.set(ip, recent);
      }
    }
    
    if (cleaned > 0) {
      console.log(`🧹 Cleaned ${cleaned} expired IP entries`);
    }
  }

  
  sanitizeInput(req, res, next) {
    const dangerous = /<script|javascript:|onerror=|onclick=|onload=|eval\(|<iframe/i;   // بدون علم g (كان test() حالة-متغيرة ويتجاهل قيماً بشكل عشوائي)
    
    const sanitize = (obj, path = '') => {
      for (const key in obj) {
        const currentPath = path ? `${path}.${key}` : key;
        
        if (typeof obj[key] === 'string') {
          
          if (dangerous.test(obj[key])) {
            console.warn(`⚠️ XSS attempt detected in ${currentPath} from ${this.getClientIP(req)}`);
            return res.status(400).json({ 
              error: 'Invalid input detected',
              field: currentPath
            });
          }
          
          
          obj[key] = obj[key].trim();
          
        } else if (typeof obj[key] === 'object' && obj[key] !== null) {
          const result = sanitize(obj[key], currentPath);
          if (result) return result; 
        }
      }
    };

    if (req.body) {
      const result = sanitize(req.body);
      if (result) return; 
    }
    
    if (req.query) {
      const result = sanitize(req.query);
      if (result) return;
    }
    
    next();
  }

  
  getStats() {
    return {
      trackedIPs: this.ipRequestCounts.size,
      blockedIPs: this.blockedIPs.size,
      totalRequests: Array.from(this.ipRequestCounts.values())
        .reduce((sum, reqs) => sum + reqs.length, 0)
    };
  }

  
  destroy() {
    clearInterval(this.cleanupInterval);
    this.ipRequestCounts.clear();
    this.blockedIPs.clear();
    console.log('🔒 Security Middleware destroyed');
  }
}

module.exports = SecurityMiddleware;
