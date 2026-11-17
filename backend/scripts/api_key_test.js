'use strict';
// node scripts/api_key_test.js — x-api-key matching + rotation (API_SECRET_PREVIOUS)
process.env.NODE_ENV = 'test';
const assert = require('assert');
const { apiKeyMatches } = require('../lib/api_key');

let n = 0;
const t = (name, fn) => { fn(); n++; console.log('  ok', name); };

t('empty/missing key rejected, even when API_SECRET unset', () => {
  delete process.env.API_SECRET; delete process.env.API_SECRET_PREVIOUS;
  assert.strictEqual(apiKeyMatches(''), false);
  assert.strictEqual(apiKeyMatches(undefined), false);
  assert.strictEqual(apiKeyMatches('anything'), false);
});

t('primary accepted, wrong rejected, whitespace trimmed', () => {
  process.env.API_SECRET = 'new-secret-aaaaaaaaaaaaaaaa';
  assert.strictEqual(apiKeyMatches('new-secret-aaaaaaaaaaaaaaaa'), true);
  assert.strictEqual(apiKeyMatches(' new-secret-aaaaaaaaaaaaaaaa '), true);
  assert.strictEqual(apiKeyMatches('new-secret-aaaaaaaaaaaaaaab'), false);
  assert.strictEqual(apiKeyMatches('short'), false);
});

t('rotation: previous key still accepted while API_SECRET_PREVIOUS is set', () => {
  process.env.API_SECRET_PREVIOUS = 'old-secret-bbbbbbbbbbbbbbbb';
  assert.strictEqual(apiKeyMatches('old-secret-bbbbbbbbbbbbbbbb'), true);
  assert.strictEqual(apiKeyMatches('new-secret-aaaaaaaaaaaaaaaa'), true);
});

t('rotation: several previous keys (comma separated)', () => {
  process.env.API_SECRET_PREVIOUS = 'old-1-cccccccccccccccc, old-2-dddddddddddddddd';
  assert.strictEqual(apiKeyMatches('old-1-cccccccccccccccc'), true);
  assert.strictEqual(apiKeyMatches('old-2-dddddddddddddddd'), true);
});

t('rotation done: removing API_SECRET_PREVIOUS rejects the old key', () => {
  delete process.env.API_SECRET_PREVIOUS;
  assert.strictEqual(apiKeyMatches('old-1-cccccccccccccccc'), false);
  assert.strictEqual(apiKeyMatches('new-secret-aaaaaaaaaaaaaaaa'), true);
});

console.log(`api_key_test: ${n} \u2705`);
