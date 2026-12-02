// routes/trip_share_routes.js — live trip sharing.
//   POST /api/trips/:tripId/share          (rider of the trip)  -> { url }   authenticated, creates/reuses an unguessable token
//   POST /api/trips/:tripId/rider-location (rider of the trip)  -> stores the rider's live position (Redis only, TTL 120s)
//   GET  /t/:token                         (public)             -> tracking web page (Leaflet + own tile server)
//   GET  /t/:token/data                    (public, rate limited) -> live JSON: points, car position, status
//   GET  /t/:token/route                   (public, rate limited) -> road geometry + ETA (OSRM, cached, proxied server-side)
// The token is the only credential: 18 random bytes, stored on the trip (select:false), dead once the trip ends.
// The public payload never carries phones, ids or the rider's identity.
const crypto = require('crypto');
const logger = require('../lib/logger');
const { renderTripSharePage } = require('../lib/trip_share_page');

const TOKEN_RE = /^[A-Za-z0-9_-]{20,64}$/;
const ENDED = ['completed', 'cancelled'];
const HEARTBEAT_MAX_AGE_MS = 2 * 60 * 1000;
const publicBase = () => String(process.env.PUBLIC_BASE_URL || 'https://5-9-160-113.nip.io').replace(/\/+$/, '');
const osrmBase = () => String(process.env.OSRM_URL || 'https://router.project-osrm.org').replace(/\/+$/, '');

const point = (p) => {
  const lat = Number(p && (p.lat ?? p.latitude));
  const lng = Number(p && (p.lng ?? p.longitude));
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  return { lat, lng, address: p && typeof p.address === 'string' ? p.address.slice(0, 200) : '' };
};

module.exports = function register(ctx) {
  const { app, models, redisManager, rateLimit, requireTripRole } = ctx;

  const createLimiter = rateLimit({
    windowMs: 60 * 1000, max: 10,
    keyGenerator: (req) => (req.user && req.user.uid) || req.ip,
    message: { success: false, error: 'Too many requests' },
  });
  const publicLimiter = rateLimit({
    windowMs: 60 * 1000, max: 60,
    message: { ok: false, error: 'Too many requests' },
  });
  const routeLimiter = rateLimit({
    windowMs: 60 * 1000, max: 12,
    message: { ok: false, error: 'Too many requests' },
  });
  const riderLocLimiter = rateLimit({
    windowMs: 60 * 1000, max: 30,
    keyGenerator: (req) => (req.user && req.user.uid) || req.ip,
    message: { success: false, error: 'Too many requests' },
  });
  const redisReady = () => !!(redisManager && redisManager.isConnected && redisManager.client && typeof redisManager.client.get === 'function');

  // Rider's live position for the share page: Redis only (TTL 120s), never persisted, dies with the trip.
  app.post('/api/trips/:tripId/rider-location', riderLocLimiter, requireTripRole(['rider'], (r) => r.params.tripId), async (req, res) => {
    try {
      const p = point(req.body);
      if (!p) return res.status(422).json({ success: false, error: 'Invalid coordinates' });
      const id = String(req.params.tripId);
      const trip = await models.Trip.findOne({ $or: [{ _id: id }, { tripCode: id }] }).select('status').lean();
      if (!trip) return res.status(404).json({ success: false, error: 'Trip not found' });
      if (ENDED.includes(trip.status)) return res.json({ success: true, ended: true });
      if (redisReady() && typeof redisManager.client.setex === 'function') {
        await redisManager.client.setex(`trip_rider_location:${trip._id}`, 120, JSON.stringify({ lat: p.lat, lng: p.lng, timestamp: Date.now() }));
      }
      res.json({ success: true });
    } catch (e) {
      logger.error('[TRIP-SHARE] rider location failed:', e && e.message);
      res.status(500).json({ success: false });
    }
  });

  app.post('/api/trips/:tripId/share', createLimiter, requireTripRole(['rider'], (r) => r.params.tripId), async (req, res) => {
    try {
      const id = String(req.params.tripId);
      const trip = await models.Trip.findOne({ $or: [{ _id: id }, { tripCode: id }] }).select('+shareToken status');
      if (!trip) return res.status(404).json({ success: false, error: 'Trip not found' });
      if (ENDED.includes(trip.status)) return res.status(409).json({ success: false, error: 'Trip already ended' });

      let token = trip.shareToken;
      if (!token) {
        token = crypto.randomBytes(18).toString('base64url');
        await models.Trip.updateOne({ _id: trip._id }, { $set: { shareToken: token } });
      }
      res.json({ success: true, url: `${publicBase()}/t/${token}` });
    } catch (e) {
      logger.error('[TRIP-SHARE] create failed:', e && e.message);
      res.status(500).json({ success: false, error: 'Failed to create share link' });
    }
  });

  const noStore = (res) => {
    res.set({
      'Cache-Control': 'no-store',
      'X-Robots-Tag': 'noindex, nofollow',
      'Referrer-Policy': 'no-referrer',
    });
  };

  const TRIP_FIELDS = '+shareToken status pickupLocation destinationLocation additionalStops driverId driverLocation lastLocationUpdate';

  // Freshest known car position: live socket fix (Redis) > trip.driverLocation > driver heartbeat. The newest timestamp wins,
  // so a stale idle position can never override a live one.
  async function resolveDriverAndCar(trip) {
    const cands = [];
    try {
      if (redisReady()) {
        const raw = await redisManager.client.get(`trip_location:${trip._id}`);
        if (raw) { const j = JSON.parse(raw); const p = point(j); if (p) cands.push({ lat: p.lat, lng: p.lng, at: Number(j.timestamp) || Date.now() }); }
      }
    } catch (e) { logger.debug('[TRIP-SHARE] redis location read failed:', e && e.message); }

    const tl = point(trip.driverLocation);
    if (tl) cands.push({ lat: tl.lat, lng: tl.lng, at: trip.lastLocationUpdate ? new Date(trip.lastLocationUpdate).getTime() : 0 });

    let driver = null;
    if (trip.driverId) {
      const u = await models.User.findOne({ uid: trip.driverId })
        .select('name carModel carColor vehicleModel vehicleColor plateNumber plateLetter provinceName provinceCode additionalData lastLocationUpdate').lean();
      if (u) {
        const ad = u.additionalData || {};
        if (ad.currentLat != null && ad.currentLng != null) {
          const hb = point({ lat: ad.currentLat, lng: ad.currentLng });
          const at = u.lastLocationUpdate ? new Date(u.lastLocationUpdate).getTime() : 0;
          if (hb && at && Date.now() - at < HEARTBEAT_MAX_AGE_MS) cands.push({ lat: hb.lat, lng: hb.lng, at });
        }
        driver = {
          name: String(u.name || '').trim().split(/\s+/)[0] || '',
          vehicle: u.carModel || u.vehicleModel || ad.carModel || '',
          color: u.carColor || u.vehicleColor || ad.carColor || '',
          plate: [u.plateNumber || ad.plateNumber || u.provinceCode || '', u.plateLetter || ad.plateLetter || '', u.provinceName || ad.provinceName || '']
            .filter(Boolean).join(' '),
        };
      }
    }
    cands.sort((a, b) => b.at - a.at);
    const best = cands[0];
    const car = best ? { lat: best.lat, lng: best.lng, at: best.at || null } : null;
    return { driver, car };
  }

  // Route order in this app: pickup -> destination -> additional stops (the last stop is the final drop-off).
  const tripPoints = (trip) => ({
    pickup: point(trip.pickupLocation),
    destination: point(trip.destinationLocation),
    stops: (trip.additionalStops || []).map((s) => {
      const p = point(s && (s.location || s));
      if (p && s && typeof s.address === 'string' && s.address) p.address = s.address.slice(0, 200);
      return p;
    }).filter(Boolean),
  });

  app.get('/t/:token', publicLimiter, (req, res) => {
    noStore(res);
    if (!TOKEN_RE.test(req.params.token)) return res.status(404).type('text/plain').send('Not found');
    // Own CSP (overrides the global one): Leaflet from cdnjs only, tiles/data from this origin.
    res.set('Content-Security-Policy',
      "default-src 'self'; script-src 'self' 'unsafe-inline' https://cdnjs.cloudflare.com; " +
      "style-src 'self' 'unsafe-inline' https://cdnjs.cloudflare.com; img-src 'self' data: https://cdnjs.cloudflare.com; " +
      "connect-src 'self'; frame-ancestors 'none'");
    res.type('html').send(renderTripSharePage(req.params.token));
  });

  app.get('/t/:token/data', publicLimiter, async (req, res) => {
    noStore(res);
    try {
      const token = req.params.token;
      if (!TOKEN_RE.test(token)) return res.status(404).json({ ok: false });
      const trip = await models.Trip.findOne({ shareToken: token }).select(TRIP_FIELDS).lean();
      if (!trip) return res.status(404).json({ ok: false });
      if (ENDED.includes(trip.status)) return res.json({ ok: true, ended: true, status: trip.status, now: Date.now() });

      const { driver, car } = await resolveDriverAndCar(trip);

      // The rider is shown while waiting for pickup only; once the trip is in progress the rider is in the car.
      let rider = null;
      if (trip.status !== 'in_progress') {
        try {
          if (redisReady()) {
            const rawR = await redisManager.client.get(`trip_rider_location:${trip._id}`);
            if (rawR) { const j = JSON.parse(rawR); const r = point(j); if (r) rider = { lat: r.lat, lng: r.lng, at: Number(j.timestamp) || null }; }
          }
        } catch (e) { logger.debug('[TRIP-SHARE] redis rider read failed:', e && e.message); }
      }

      const pts = tripPoints(trip);
      res.json({
        ok: true,
        ended: false,
        now: Date.now(),
        status: trip.status,
        pickup: pts.pickup,
        destination: pts.destination,
        stops: pts.stops,
        car,
        rider,
        driver,
      });
    } catch (e) {
      logger.error('[TRIP-SHARE] data failed:', e && e.message);
      res.status(500).json({ ok: false });
    }
  });

  // ---- road route + ETA (server-side OSRM proxy: the page CSP only allows same-origin connections) ----
  const routeCache = new Map();
  async function fetchRoute(pts) {
    const key = pts.map((p) => `${p.lat.toFixed(4)},${p.lng.toFixed(4)}`).join(';');
    const hit = routeCache.get(key);
    if (hit && Date.now() - hit.t < 20000) return hit.v;
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), 6000);
    try {
      const url = `${osrmBase()}/route/v1/driving/${pts.map((p) => `${p.lng},${p.lat}`).join(';')}?overview=full&geometries=geojson&steps=false`;
      const r = await fetch(url, { signal: ctl.signal, headers: { 'User-Agent': 'basra-taksi-trip-share/1.0' } });
      if (!r.ok) return null;
      const j = await r.json();
      const rt = j && j.routes && j.routes[0];
      if (!rt || !rt.geometry || !Array.isArray(rt.geometry.coordinates)) return null;
      let coords = rt.geometry.coordinates.map((c) => [c[1], c[0]]);
      if (coords.length > 500) {
        const step = Math.ceil(coords.length / 500);
        coords = coords.filter((_, i) => i % step === 0 || i === coords.length - 1);
      }
      const v = {
        coords,
        distance: Math.round(rt.distance),
        duration: Math.round(rt.duration),
        legs: (rt.legs || []).map((l) => ({ d: Math.round(l.distance), t: Math.round(l.duration) })),
      };
      routeCache.set(key, { t: Date.now(), v });
      if (routeCache.size > 200) routeCache.delete(routeCache.keys().next().value);
      return v;
    } catch (e) {
      logger.debug('[TRIP-SHARE] route fetch failed:', e && e.message);
      return null;
    } finally {
      clearTimeout(timer);
    }
  }

  app.get('/t/:token/route', routeLimiter, async (req, res) => {
    noStore(res);
    try {
      const token = req.params.token;
      if (!TOKEN_RE.test(token)) return res.status(404).json({ ok: false });
      const trip = await models.Trip.findOne({ shareToken: token }).select(TRIP_FIELDS).lean();
      if (!trip) return res.status(404).json({ ok: false });
      if (ENDED.includes(trip.status)) return res.json({ ok: true, ended: true });

      const { car } = await resolveDriverAndCar(trip);
      const { pickup, destination, stops } = tripPoints(trip);
      const rest = [destination, ...stops].filter(Boolean);
      let seq;
      let toPickup = false;
      if (trip.status === 'in_progress') {
        seq = [car, ...rest];
      } else if (trip.status === 'accepted' || trip.status === 'driver_arrived') {
        toPickup = !!car && trip.status === 'accepted';
        seq = [car, pickup, ...rest];
      } else {
        seq = [pickup, ...rest];
      }
      seq = seq.filter(Boolean);
      if (seq.length < 2) return res.json({ ok: true, route: null });
      const route = await fetchRoute(seq);
      if (!route) return res.json({ ok: true, route: null });
      const first = route.legs[0] || null;
      res.json({
        ok: true,
        route: {
          coords: route.coords,
          distance: route.distance,
          duration: route.duration,
          toPickup: toPickup && first ? { d: first.d, t: first.t } : null,
        },
      });
    } catch (e) {
      logger.error('[TRIP-SHARE] route failed:', e && e.message);
      res.status(500).json({ ok: false });
    }
  });
};
