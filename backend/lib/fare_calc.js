'use strict';
/**
 * lib/fare_calc.js — server-side fare authority for post-creation changes (destination / stop edits).
 * Pure functions: no DB, no I/O. The formula is the same one the rider app and the zero-fare
 * recalculation in POST /trips use, so honest clients get the same number.
 *
 * Route model (identical to the rider app): pickup → destination is the MAIN leg; the optional extra
 * stop is visited AFTER the destination and is priced as its own segment (destination → stop) plus the
 * flat per-stop surcharge from the pricing settings.
 *
 * Rollback switch: FARE_SERVER_AUTHORITY=0 → routes go back to trusting the client fare (legacy).
 * Distance sanity: FARE_MAX_DETOUR (default 3) = max road/straight-line ratio accepted.
 */

const FARE_STEP_IQD = 250;
const FARE_TOLERANCE_IQD = 250;
const MAX_TRIP_KM = 300;
const MAX_WAIT_MIN = 240;
const MIN_ROAD_FACTOR = 0.9; // a road is never shorter than ~the straight line
const ESTIMATE_ROAD_FACTOR = 1.35; // same fallback factor as the rider app (LocationService)
const EARTH_RADIUS_KM = 6371;

const maxDetour = () => {
  const v = Number(process.env.FARE_MAX_DETOUR);
  return Number.isFinite(v) && v >= 1.2 ? v : 3;
};
const serverAuthority = () => process.env.FARE_SERVER_AUTHORITY !== '0';

const finite = (v) => {
  if (v === null || v === undefined || (typeof v === 'string' && v.trim() === '')) return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
};
const clamp = (n, lo, hi) => Math.min(Math.max(n, lo), hi);
const toInt = (v) => {
  const n = finite(v);
  return n === null ? 0 : Math.round(n);
};
const round2 = (n) => Math.round(n * 100) / 100;

/** {lat,lng[,address]} or null when the point is missing / out of range / null-island. */
function cleanPoint(p) {
  if (!p || typeof p !== 'object') return null;
  const lat = finite(p.lat);
  const lng = finite(p.lng);
  if (lat === null || lng === null || Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  if (lat === 0 && lng === 0) return null;
  const out = { lat, lng };
  if (typeof p.address === 'string') out.address = p.address.slice(0, 300);
  return out;
}

/** Max one extra stop (product rule); drops Mongo-operator keys; clamps segmentDistanceKm. */
function cleanStops(raw) {
  if (!Array.isArray(raw)) return [];
  return raw
    .slice(0, 1)
    .filter((s) => s && typeof s === 'object')
    .map((s) => {
      const out = {};
      for (const [k, v] of Object.entries(s)) {
        if (!k.startsWith('$') && !k.includes('.')) out[k] = v;
      }
      if (out.segmentDistanceKm !== undefined) {
        out.segmentDistanceKm = clamp(finite(out.segmentDistanceKm) ?? 0, 0, MAX_TRIP_KM);
      }
      return out;
    });
}

const stopPoint = (s) => cleanPoint(s && (s.location || s));

/** Same place (≈1 m): used to tell an unchanged destination / stop from a moved one. */
const samePoint = (a, b) => !!a && !!b && Math.abs(a.lat - b.lat) < 1e-5 && Math.abs(a.lng - b.lng) < 1e-5;

function haversineKm(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_KM * Math.asin(Math.min(1, Math.sqrt(h)));
}

function pathKm(points) {
  let total = 0;
  for (let i = 1; i < points.length; i++) total += haversineKm(points[i - 1], points[i]);
  return total;
}

const clampWaiting = (v) => clamp(finite(v) ?? 0, 0, MAX_WAIT_MIN);

/**
 * The client's route distance is only trusted inside a plausible band around the straight line:
 *  - lower bound (no extra stop): 0.9 × straight line → blocks "tiny distance, far destination" underpricing
 *  - upper bound: straight × FARE_MAX_DETOUR + 2 km  → blocks inflated distances
 * `km: null` means nothing usable at all (caller keeps the current fare).
 */
function sanitizeDistanceKm({ clientKm, from, to, stops = [] }) {
  const stopPts = stops.map(stopPoint).filter(Boolean);
  const straight = from && to ? round2(pathKm([from, ...stopPts, to])) : null;
  const notes = [];
  let km = finite(clientKm);
  if (km === null || km <= 0) {
    if (straight === null) return { km: null, straightKm: null, notes: ['no-distance'] };
    km = straight * ESTIMATE_ROAD_FACTOR;
    notes.push('estimated');
  }
  if (km > MAX_TRIP_KM) {
    km = MAX_TRIP_KM;
    notes.push('max');
  }
  if (straight !== null) {
    if (stops.length === 0 && km < straight * MIN_ROAD_FACTOR) {
      km = straight * MIN_ROAD_FACTOR;
      notes.push('raised');
    }
    const cap = straight * maxDetour() + 2;
    if (km > cap) {
      km = cap;
      notes.push('capped');
    }
  }
  return { km: round2(km), straightKm: straight, notes };
}

/** Road / straight-line ratio of the main leg (1 … FARE_MAX_DETOUR); the fallback factor when it cannot be measured. */
function roadRatio(km, from, to) {
  const straight = from && to ? haversineKm(from, to) : 0;
  if (!(km > 0) || straight < 0.2) return ESTIMATE_ROAD_FACTOR;
  return clamp(km / straight, 1, maxDetour());
}

/**
 * Gives every stop a trusted `segmentDistanceKm` (destination → stop; a stop's segment starts at the previous stop).
 * The client value is used when it is inside the plausible band around the straight line; when it is missing
 * (older app versions never sent it) the segment is estimated as straight line × road ratio.
 */
function resolveStops({ origin, stops = [], ratio = ESTIMATE_ROAD_FACTOR }) {
  let from = origin;
  return stops.map((s) => {
    const pt = stopPoint(s);
    const out = { ...s };
    let km = finite(s && s.segmentDistanceKm);
    if (pt && from) {
      const straight = haversineKm(from, pt);
      if (km === null || km <= 0) km = straight * ratio;
      else if (straight > 0.2) km = clamp(km, straight * MIN_ROAD_FACTOR, straight * maxDetour() + 2);
    }
    out.segmentDistanceKm = round2(clamp(km ?? 0, 0, MAX_TRIP_KM));
    if (pt) from = pt;
    return out;
  });
}

/**
 * Flat per-stop surcharge, identical to what the rider app adds (AppSettingsModel.additionalStopCost ←
 * surcharges.additionalStop; the legacy settings endpoint serves `additionalStop || 1000`, so a stored 0 reads as 1000).
 */
function stopFlatFeeIqd(settings) {
  const raw = Number(settings && settings.surcharges && settings.surcharges.additionalStop);
  return Number.isFinite(raw) ? raw || 1000 : 500;
}

/** Same pricing formula as the app / POST /trips recalculation; returns an integer IQD fare. */
function computeFare({ settings, distanceKm, stops = [], isPlusTrip = false, isRoundTrip = false, waitingMinutes = 0 }) {
  const pricing = (settings && settings.pricing) || {};
  const surcharges = (settings && settings.surcharges) || {};
  const perKmRate = pricing.perKmRate || 750;
  const minFare = pricing.minimumFare || 1500;
  const plusFee = isPlusTrip ? surcharges.plusTrip || 500 : 0;
  const roundPct = surcharges.roundTripPercentage || 50;
  const waitFee = clampWaiting(waitingMinutes) * (surcharges.waitingPerMinute || 100);
  const stopFee = stops.length > 0 ? stopFlatFeeIqd(settings) * stops.length : 0;
  const multiRates = pricing.multiStopRates || [];

  let routeFare = clamp(finite(distanceKm) ?? 0, 0, MAX_TRIP_KM) * perKmRate;
  stops.forEach((stop, i) => {
    const entry = multiRates.find((r) => r.stopNumber === i + 2) || {};
    const stopRate = entry.perKmRate ?? perKmRate;
    const discPct = entry.discountPct ?? 0;
    let seg = clamp(finite(stop && stop.segmentDistanceKm) ?? 0, 0, MAX_TRIP_KM) * stopRate;
    if (discPct > 0) seg *= 1 - discPct / 100;
    routeFare += seg;
  });
  if (routeFare < minFare) routeFare = minFare;
  if (isRoundTrip) routeFare += routeFare * (roundPct / 100);

  const fare = Math.ceil((routeFare + plusFee + waitFee + stopFee) / FARE_STEP_IQD) * FARE_STEP_IQD;
  return Math.max(fare, minFare);
}

/**
 * Authoritative fare for a trip whose route changed.
 * Invariant kept for payment: originalFare = fare + discount (rider pays `fare`, commission is on `originalFare`).
 * A rush trip keeps its urgent fee; without `previous` the fare never goes below the current one.
 * clientKm = MAIN leg (pickup → destination) only; stops carry their own segmentDistanceKm.
 * trip: { isPlusTrip, isRoundTrip, discountAmount, fare }
 * Returns `stops` = the stops with their trusted segmentDistanceKm (persist these, later edits need them).
 */
function quoteTripFare({ settings, pickup, dest, stops = [], clientKm, waitingMinutes = 0, trip, urgentFee = 0, previous = null }) {
  const dist = sanitizeDistanceKm({ clientKm, from: pickup, to: dest });
  const ratio = roadRatio(dist.km, pickup, dest);
  const priced = resolveStops({ origin: dest, stops, ratio });
  const urgent = Math.max(0, toInt(urgentFee));
  const flags = { isPlusTrip: !!trip.isPlusTrip, isRoundTrip: !!trip.isRoundTrip };
  const grossFare = computeFare({ settings, distanceKm: dist.km ?? 0, stops: priced, ...flags, waitingMinutes }) + urgent;
  const discount = Math.max(0, toInt(trip.discountAmount));
  const current = Math.max(0, toInt(trip.fare));
  let fare = Math.max(grossFare - discount, current);
  if (previous && previous.dest) {
    // Route edit: price the OLD route with the same formula and apply the difference to the current fare,
    // so adding / removing a stop, waiting time or distance moves the fare both ways (never below the minimum fare).
    const sameDest = samePoint(previous.dest, dest);
    const prevMainKm = sameDest || !pickup
      ? dist.km ?? 0
      : sanitizeDistanceKm({ clientKm: haversineKm(pickup, previous.dest) * ratio, from: pickup, to: previous.dest }).km ?? 0;
    const prevRaw = (Array.isArray(previous.stops) ? previous.stops : []).slice(0, 1);
    let prevStops = resolveStops({ origin: previous.dest, stops: prevRaw, ratio });
    if (sameDest) {
      // A stop that did not move keeps exactly the segment it is priced with now (no phantom delta from two estimates).
      prevStops = prevStops.map((p) => {
        const same = priced.find((n) => samePoint(stopPoint(n), stopPoint(p)));
        return same ? { ...p, segmentDistanceKm: same.segmentDistanceKm } : p;
      });
    }
    const prevGross = computeFare({
      settings,
      distanceKm: prevMainKm,
      stops: prevStops,
      ...flags,
      waitingMinutes: previous.waitingMinutes || 0,
    }) + urgent;
    const delta = grossFare - prevGross;
    fare = current + delta;
    if (delta < 0) {
      const minFare = (settings && settings.pricing && settings.pricing.minimumFare) || 1500;
      fare = Math.max(fare, Math.max(0, minFare - discount));
    }
    if (delta !== 0) fare = Math.max(0, Math.ceil(fare / FARE_STEP_IQD) * FARE_STEP_IQD);
  }
  return { fare, grossFare, distanceKm: dist.km, straightKm: dist.straightKm, stops: priced, notes: dist.notes };
}

/** Lowest / highest fare that is plausible for this pickup→destination (null when coordinates are missing). */
function fareBand(args) {
  const { pickup, dest } = args;
  if (!pickup || !dest) return null;
  const straight = pathKm([pickup, dest]);
  const at = (km) => quoteTripFare({ ...args, clientKm: km }).fare;
  return { minFare: at(straight * MIN_ROAD_FACTOR), maxFare: at(straight * maxDetour() + 2) };
}

const isWithinTolerance = (a, b) => Math.abs(toInt(a) - toInt(b)) <= FARE_TOLERANCE_IQD;

module.exports = {
  cleanPoint,
  cleanStops,
  clampWaiting,
  haversineKm,
  samePoint,
  sanitizeDistanceKm,
  roadRatio,
  resolveStops,
  stopFlatFeeIqd,
  computeFare,
  quoteTripFare,
  fareBand,
  isWithinTolerance,
  serverAuthority,
  FARE_TOLERANCE_IQD,
};
