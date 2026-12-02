'use strict';
const assert = require('assert');
const bt = require('../lib/baghdad_time');

// 2026-11-22 22:30 UTC = 2026-11-23 01:30 Baghdad -> Baghdad day already rolled over.
const now = new Date('2026-11-22T22:30:00Z');
assert.strictEqual(bt.startOfBaghdadDay(now).toISOString(), '2026-11-22T21:00:00.000Z');
assert.strictEqual(bt.startOfBaghdadDaysAgo(6, now).toISOString(), '2026-11-16T21:00:00.000Z');
assert.strictEqual(bt.startOfBaghdadMonth(now).toISOString(), '2026-10-31T21:00:00.000Z');
assert.strictEqual(bt.baghdadDateKey(now), '2026-11-23');
assert.strictEqual(bt.baghdadDateKey(new Date('2026-11-22T20:59:59Z')), '2026-11-22');

assert.strictEqual(bt.tripEarning({ fare: 8000, originalFare: 10000, paymentDetails: { commissionAmount: 1500 } }), 8500);
assert.strictEqual(bt.tripEarning({ paymentDetails: { trueOriginalFare: 12000, commissionAmount: 2000 }, fare: 1 }), 10000);
assert.strictEqual(bt.tripEarning({ driverGets: 7000 }), 7000);
assert.strictEqual(bt.tripCommission({ paymentDetails: { commissionAmount: 1500 } }), 1500);
assert.strictEqual(bt.tripCommission({}), null);
console.log('baghdad_time_test: all passed');
