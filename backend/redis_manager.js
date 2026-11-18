/**
 * 🚀 Redis Manager - Caching & Real-time Data
 * للـ performance والـ real-time tracking
 */

const Redis = require('ioredis');

class RedisManager {
  constructor() {
    this.redis = null;
    this.isConnected = false;
  }

  /** Alias for the ioredis instance (callers across routes use `redisManager.client`). */
  get client() { return this.redis; }

  async connect() {
    try {
      this.redis = new Redis({
        host: process.env.REDIS_HOST || 'localhost',
        port: process.env.REDIS_PORT || 6379,
        password: process.env.REDIS_PASSWORD || undefined,
        retryStrategy: (times) => {
          const delay = Math.min(times * 50, 2000);
          return delay;
        },
        maxRetriesPerRequest: 3,
      });

      this.redis.on('connect', () => {
        console.log('✅ Redis connected');
        this.isConnected = true;
      });

      this.redis.on('error', (err) => {
        console.error('❌ Redis error:', err.message);
        this.isConnected = false;
      });

      this.redis.on('close', () => {
        console.log('⚠️ Redis connection closed');
        this.isConnected = false;
      });

      return this.redis;

    } catch (error) {
      console.error('❌ Redis connection failed:', error.message);
      this.isConnected = false;
      return null;
    }
  }

  
  
  

  async setDriverOnline(driverId, location = null) {
    if (!this.isConnected) return false;
    
    try {
      const key = `driver:online:${driverId}`;
      const data = {
        driverId,
        timestamp: Date.now(),
        ...(location && { lat: location.lat, lng: location.lng }),
      };

      await this.redis.setex(key, 90, JSON.stringify(data)); 
      return true;

    } catch (error) {
      console.error('Redis setDriverOnline error:', error);
      return false;
    }
  }

  async isDriverOnline(driverId) {
    if (!this.isConnected) return false;
    
    try {
      const key = `driver:online:${driverId}`;
      const exists = await this.redis.exists(key);
      return exists === 1;

    } catch (error) {
      return false;
    }
  }

  async getOnlineDrivers() {
    if (!this.isConnected) return [];
    
    try {
      const keys = await this.redis.keys('driver:online:*');
      const drivers = [];

      for (const key of keys) {
        const data = await this.redis.get(key);
        if (data) {
          drivers.push(JSON.parse(data));
        }
      }

      return drivers;

    } catch (error) {
      return [];
    }
  }

  
  
  

  async cacheTrip(tripId, tripData, ttl = 300) {
    if (!this.isConnected) return false;
    
    try {
      const key = `trip:${tripId}`;
      await this.redis.setex(key, ttl, JSON.stringify(tripData));
      return true;

    } catch (error) {
      return false;
    }
  }

  async getCachedTrip(tripId) {
    if (!this.isConnected) return null;
    
    try {
      const key = `trip:${tripId}`;
      const data = await this.redis.get(key);
      return data ? JSON.parse(data) : null;

    } catch (error) {
      return null;
    }
  }

  async deleteCachedTrip(tripId) {
    if (!this.isConnected) return false;
    
    try {
      const key = `trip:${tripId}`;
      await this.redis.del(key);
      return true;

    } catch (error) {
      return false;
    }
  }

  
  
  

  async checkRateLimit(key, limit, windowSec) {
    if (!this.isConnected) return { allowed: true, remaining: limit };
    
    try {
      const current = await this.redis.incr(key);
      
      if (current === 1) {
        await this.redis.expire(key, windowSec);
      }

      const remaining = Math.max(0, limit - current);
      const allowed = current <= limit;

      return { allowed, remaining, current };

    } catch (error) {
      return { allowed: true, remaining: limit };
    }
  }

  
  
  

  async publish(channel, message) {
    if (!this.isConnected) return false;
    
    try {
      await this.redis.publish(channel, JSON.stringify(message));
      return true;

    } catch (error) {
      return false;
    }
  }

  subscribe(channel, callback) {
    if (!this.isConnected) return null;
    
    try {
      const subscriber = this.redis.duplicate();
      
      subscriber.subscribe(channel, (err) => {
        if (err) {
          console.error('Subscribe error:', err);
        }
      });

      subscriber.on('message', (ch, message) => {
        if (ch === channel) {
          try {
            const data = JSON.parse(message);
            callback(data);
          } catch (e) {
            callback(message);
          }
        }
      });

      return subscriber;

    } catch (error) {
      console.error('Subscribe setup error:', error);
      return null;
    }
  }

  
  
  

  async addDriverLocation(driverId, lat, lng) {
    if (!this.isConnected) return false;
    
    try {
      const key = 'drivers:locations';
      await this.redis.geoadd(key, lng, lat, driverId);
      return true;

    } catch (error) {
      return false;
    }
  }

  async findNearbyDrivers(lat, lng, radiusKm, count = 20) {
    if (!this.isConnected) return [];
    
    try {
      const key = 'drivers:locations';
      const results = await this.redis.georadius(
        key,
        lng,
        lat,
        radiusKm,
        'km',
        'WITHDIST',
        'ASC',
        'COUNT',
        count
      );

      return results.map(([driverId, distance]) => ({
        driverId,
        distance: parseFloat(distance),
      }));

    } catch (error) {
      return [];
    }
  }

  
  
  

  async disconnect() {
    if (this.redis) {
      await this.redis.quit();
      this.isConnected = false;
    }
  }
}


const redisManager = new RedisManager();

module.exports = redisManager;
