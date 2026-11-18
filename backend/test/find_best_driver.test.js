'use strict';
const test = require('node:test');
const assert = require('node:assert');
const geohash = require('ngeohash');
const models = require('../models');
const { findBestDriver } = require('../advanced_features');

/** Minimal Mongo matcher: equality, $ne, $gte, $lte, $exists, $in, $or, dotted paths. */
const get = (doc, p) => p.split('.').reduce((o, k) => (o == null ? undefined : o[k]), doc);
function matches(doc, q) {
  return Object.entries(q).every(([k, c]) => {
    if (k === '$or') return c.some((s) => matches(doc, s));
    const v = get(doc, k);
    if (c === null || typeof c !== 'object' || c instanceof Date) return c === null ? v == null : v === c;
    return Object.entries(c).every(([op, x]) => {
      if (op === '$ne') return v !== x;
      if (op === '$gte') return v != null && v >= x;
      if (op === '$lte') return v != null && v <= x;
      if (op === '$exists') return (v !== undefined) === x;
      if (op === '$in') return x.includes(v);
      throw new Error(`unsupported ${op}`);
    });
  });
}

const LAT = 31.0259, LNG = 30.6061;
function driver(over = {}) {
  return {
    uid: 'drv1', name: 'D', userType: 'driver', isApproved: true, isActive: true, vehicleType: 'car',
    geohash: geohash.encode(LAT, LNG, 6), lastLocationUpdate: new Date(),
    additionalData: { isOnline: true, currentLat: LAT, currentLng: LNG }, ...over,
  };
}
function stub(docs) {
  const find = (q) => ({ select() { return this; }, limit() { return this; }, lean: async () => docs.filter((d) => matches(d, q)) });
  models.User.find = find;
  models.Trip.distinct = async () => [];
}

test('online approved driver with no additionalData.isAvailable / ban flags is matched', async () => {
  stub([driver()]);
  const r = await findBestDriver({ lat: LAT, lng: LNG });
  assert.deepStrictEqual(r.map((d) => d.driverId), ['drv1']);
});

test('explicitly unavailable, banned, offline or stale drivers are still excluded', async () => {
  stub([
    driver({ uid: 'a', additionalData: { isOnline: true, isAvailable: false, currentLat: LAT, currentLng: LNG } }),
    driver({ uid: 'b', isBanned: true }),
    driver({ uid: 'c', additionalData: { isOnline: false, currentLat: LAT, currentLng: LNG } }),
    driver({ uid: 'd', lastLocationUpdate: new Date(Date.now() - 10 * 60 * 1000) }),
    driver({ uid: 'e', isApproved: false }),
  ]);
  assert.deepStrictEqual(await findBestDriver({ lat: LAT, lng: LNG }), []);
});

test('explicit isAvailable:true driver still matches; plus trips need vehicleType plus', async () => {
  stub([driver({ uid: 'f', additionalData: { isOnline: true, isAvailable: true, currentLat: LAT, currentLng: LNG } })]);
  assert.strictEqual((await findBestDriver({ lat: LAT, lng: LNG })).length, 1);
  assert.strictEqual((await findBestDriver({ lat: LAT, lng: LNG, isPlusTrip: true })).length, 0);
});
