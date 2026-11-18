'use strict';
const test = require('node:test');
const assert = require('node:assert');
const geohash = require('ngeohash');

const get = (o, p) => p.split('.').reduce((v, k) => (v == null ? undefined : v[k]), o);

function matches(doc, q) {
  return Object.entries(q).every(([k, cond]) => {
    if (k === '$or') return cond.some((c) => matches(doc, c));
    const v = get(doc, k);
    if (cond === null || typeof cond !== 'object' || cond instanceof Date) return v === cond;
    return Object.entries(cond).every(([op, arg]) => {
      switch (op) {
        case '$ne': return v !== arg;
        case '$in': return arg.includes(v);
        case '$gte': return v != null && v >= arg;
        case '$lte': return v != null && v <= arg;
        case '$exists': return (v !== undefined) === arg;
        default: throw new Error(`unsupported op ${op}`);
      }
    });
  });
}

const LAT = 30.5;
const LNG = 47.8;
const mkDriver = (uid, extra = {}) => ({
  uid,
  name: uid,
  userType: 'driver',
  isApproved: true,
  geohash: geohash.encode(LAT, LNG, 6),
  lastLocationUpdate: new Date(),
  additionalData: { isOnline: true, currentLat: LAT, currentLng: LNG },
  ...extra,
});

function load(users, busy = []) {
  const modelsPath = require.resolve('../models');
  require.cache[modelsPath] = {
    id: modelsPath, filename: modelsPath, loaded: true,
    exports: {
      User: { find: (q) => ({ select: () => ({ limit: () => ({ lean: async () => users.filter((u) => matches(u, q)) }) }) }) },
      Trip: { distinct: async () => busy },
    },
  };
  const featPath = require.resolve('../advanced_features');
  delete require.cache[featPath];
  return require(featPath).findBestDriver;
}

test('matches online nearby driver whose doc lacks isAvailable/isActive/ban flags', async () => {
  const findBestDriver = load([mkDriver('d1')]);
  const res = await findBestDriver({ lat: LAT, lng: LNG });
  assert.deepStrictEqual(res.map((d) => d.driverId), ['d1']);
});

test('excludes offline, explicitly unavailable, banned, suspended, inactive, stale and busy drivers', async () => {
  const users = [
    mkDriver('ok'),
    mkDriver('offline', { additionalData: { isOnline: false, currentLat: LAT, currentLng: LNG } }),
    mkDriver('unavail', { additionalData: { isOnline: true, isAvailable: false, currentLat: LAT, currentLng: LNG } }),
    mkDriver('banned', { isBanned: true }),
    mkDriver('suspended', { isSuspended: true }),
    mkDriver('inactive', { isActive: false }),
    mkDriver('stale', { lastLocationUpdate: new Date(Date.now() - 10 * 60 * 1000) }),
    mkDriver('busy'),
  ];
  const findBestDriver = load(users, ['busy']);
  const res = await findBestDriver({ lat: LAT, lng: LNG });
  assert.deepStrictEqual(res.map((d) => d.driverId), ['ok']);
});

test('drops drivers beyond radius and returns closest first', async () => {
  const near = mkDriver('near');
  const mid = mkDriver('mid', { additionalData: { isOnline: true, currentLat: LAT + 0.02, currentLng: LNG } });
  const far = mkDriver('far', { additionalData: { isOnline: true, currentLat: LAT + 0.5, currentLng: LNG } });
  const findBestDriver = load([far, mid, near]);
  const res = await findBestDriver({ lat: LAT, lng: LNG, radiusKm: 10 });
  assert.deepStrictEqual(res.map((d) => d.driverId), ['near', 'mid']);
});
