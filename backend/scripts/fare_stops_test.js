'use strict';
// node scripts/fare_stops_test.js — pure fare_calc checks, no Mongo / network.
// Guards the "adding / removing the extra stop never changes the fare" regression.
const assert = require('assert');
const fareCalc = require('../lib/fare_calc');

const SETTINGS = {
  pricing: { perKmRate: 750, minimumFare: 1500 },
  surcharges: { additionalStop: 500, waitingPerMinute: 100, plusTrip: 500, roundTripPercentage: 50 },
};
const PICKUP = { lat: 30.5000, lng: 47.7800 };
const DEST = { lat: 30.5200, lng: 47.8000 }; // ≈ 3 km straight
const STOP = { id: 's1', location: { lat: 30.5300, lng: 47.8100 }, address: 'stop', stopNumber: 3 };
const MAIN_KM = 4;
const trip = (fare) => ({ isPlusTrip: false, isRoundTrip: false, discountAmount: 0, fare });
const q = (o) => fareCalc.quoteTripFare({ settings: SETTINGS, pickup: PICKUP, dest: DEST, stops: [], clientKm: MAIN_KM, waitingMinutes: 0, trip: trip(4000), ...o });

let passed = 0;
const t = (name, fn) => { fn(); passed++; console.log('  ✅', name); };

t('flat stop fee is part of computeFare (500 per stop) and the segment is priced at the per-km rate', () => {
  const none = fareCalc.computeFare({ settings: SETTINGS, distanceKm: 4, stops: [] });
  const one = fareCalc.computeFare({ settings: SETTINGS, distanceKm: 4, stops: [{ segmentDistanceKm: 2 }] });
  assert.strictEqual(none, 3000);
  assert.strictEqual(one, 3000 + 1500 + 500);
});

t('adding a stop raises the fare (segment km + flat fee), even with an unchanged destination', () => {
  const r = q({ stops: [{ ...STOP, segmentDistanceKm: 1.8 }], previous: { dest: DEST, stops: [], waitingMinutes: 0 } });
  assert.ok(r.fare > 4000, `fare ${r.fare} must exceed 4000`);
  assert.strictEqual(r.fare, 4000 + 250 * Math.ceil((1.8 * 750 + 500) / 250));
  assert.strictEqual(r.stops.length, 1);
  assert.strictEqual(r.stops[0].segmentDistanceKm, 1.8);
});

t('removing the stop lowers the fare and add → remove returns to the exact original fare', () => {
  const added = q({ stops: [{ ...STOP, segmentDistanceKm: 1.8 }], previous: { dest: DEST, stops: [], waitingMinutes: 0 } });
  const removed = q({
    trip: trip(added.fare), stops: [],
    previous: { dest: DEST, stops: [{ ...STOP, segmentDistanceKm: 1.8 }], waitingMinutes: 0 },
  });
  assert.ok(removed.fare < added.fare);
  assert.strictEqual(removed.fare, 4000);
});

t('older app (no segmentDistanceKm, no usable distance): the stop is still priced from coordinates', () => {
  const r = q({ clientKm: null, stops: [{ ...STOP }], previous: { dest: DEST, stops: [], waitingMinutes: 0 } });
  assert.ok(r.fare > 4000, `fare ${r.fare} must exceed 4000`);
  assert.ok(r.stops[0].segmentDistanceKm > 0);
});

t('a stop that did not move adds no phantom delta (waiting time unchanged, same destination)', () => {
  const withStop = [{ ...STOP, segmentDistanceKm: 1.8 }];
  const r = q({ stops: withStop, previous: { dest: DEST, stops: [{ ...STOP }], waitingMinutes: 0 } });
  assert.strictEqual(r.fare, 4000);
});

t('waiting minutes still move the fare both ways', () => {
  const up = q({ waitingMinutes: 5, previous: { dest: DEST, stops: [], waitingMinutes: 0 } });
  assert.strictEqual(up.fare, 4500);
  const down = q({ trip: trip(4500), waitingMinutes: 0, previous: { dest: DEST, stops: [], waitingMinutes: 5 } });
  assert.strictEqual(down.fare, 4000);
});

t('a tampered huge segment is clamped to the plausible band', () => {
  const r = q({ stops: [{ ...STOP, segmentDistanceKm: 250 }], previous: { dest: DEST, stops: [], waitingMinutes: 0 } });
  const straight = fareCalc.haversineKm(DEST, STOP.location);
  assert.ok(r.stops[0].segmentDistanceKm <= straight * 3 + 2 + 0.01);
});

t('stopFlatFeeIqd mirrors the legacy settings quirk (0 → 1000, missing → 500)', () => {
  assert.strictEqual(fareCalc.stopFlatFeeIqd({ surcharges: { additionalStop: 0 } }), 1000);
  assert.strictEqual(fareCalc.stopFlatFeeIqd({ surcharges: {} }), 500);
  assert.strictEqual(fareCalc.stopFlatFeeIqd({ surcharges: { additionalStop: 750 } }), 750);
});

console.log(`\n${passed} passed`);
