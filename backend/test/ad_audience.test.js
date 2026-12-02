'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { parseAudience, audienceSpellings } = require('../ads/ad_model');

test('parseAudience maps new and legacy spellings to canonical values', () => {
  for (const v of ['both', 'ALL', ' everyone ']) assert.strictEqual(parseAudience(v), 'both');
  for (const v of ['rider', 'Riders', 'passenger']) assert.strictEqual(parseAudience(v), 'rider');
  for (const v of ['driver', 'drivers', 'Captain']) assert.strictEqual(parseAudience(v), 'driver');
  for (const v of ['admin', '', null, undefined, 5]) assert.strictEqual(parseAudience(v), null);
});

test('audienceSpellings never leaks a spelling across roles', () => {
  const rider = audienceSpellings('rider');
  const driver = audienceSpellings('driver');
  assert.ok(rider.includes('rider') && !rider.includes('driver') && !rider.includes('both'));
  assert.ok(driver.includes('driver') && !driver.includes('rider') && !driver.includes('both'));
  assert.ok(audienceSpellings('both').includes('all'));
});
