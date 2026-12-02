'use strict';
// node scripts/zaincash_v1_init_test.js — v1 init retry behaviour (no network).
const assert = require('assert');
const { initWithRetry } = require('../lib/zaincash_v1_init');

let passed = 0;
const test = async (name, fn) => { await fn(); passed += 1; console.log(`  ✅ ${name}`); };
const err503 = () => Object.assign(new Error('503'), { response: { status: 503, data: '<html>503</html>' } });
const fake = (steps) => { const calls = []; return { calls, post: async (url, body) => { calls.push({ url, body }); const s = steps[Math.min(calls.length - 1, steps.length - 1)]; if (s === 'throw503') throw err503(); return s; } }; };
const base = { baseUrl: 'https://zc.test', merchantId: 'm1', makeToken: () => 'jwt', delays: [1, 1] };

(async () => {
  await test('first attempt succeeds → one call, id returned', async () => {
    const http = fake([{ status: 200, data: { id: 'tx1' } }]);
    const r = await initWithRetry({ ...base, http });
    assert.deepStrictEqual([r.ok, r.id, r.attempts, http.calls.length], [true, 'tx1', 1, 1]);
    assert.strictEqual(http.calls[0].url, 'https://zc.test/transaction/init');
  });
  await test('503 then {"err"} then success → retried, succeeds on 3rd', async () => {
    const http = fake(['throw503', { status: 200, data: { err: { msg: 'x' } } }, { status: 200, data: { id: 'tx2' } }]);
    const r = await initWithRetry({ ...base, http });
    assert.deepStrictEqual([r.ok, r.id, r.attempts], [true, 'tx2', 3]);
  });
  await test('keeps failing → gives up after 3 attempts with last status', async () => {
    const http = fake(['throw503']);
    const r = await initWithRetry({ ...base, http });
    assert.deepStrictEqual([r.ok, r.attempts, r.status, http.calls.length], [false, 3, 503, 3]);
  });
  await test('4xx is not retried', async () => {
    const http = { calls: 0, post: async function () { this.calls += 1; throw Object.assign(new Error('400'), { response: { status: 400, data: {} } }); } };
    const r = await initWithRetry({ ...base, http });
    assert.deepStrictEqual([r.ok, r.attempts, http.calls], [false, 1, 1]);
  });
  await test('fresh token is signed on every attempt', async () => {
    let n = 0; const http = fake(['throw503', { status: 200, data: { id: 'tx3' } }]);
    await initWithRetry({ ...base, http, makeToken: () => `jwt${++n}` });
    assert.deepStrictEqual(http.calls.map((c) => c.body.token), ['jwt1', 'jwt2']);
  });
  console.log(`\n${passed} passed`);
})().catch((e) => { console.error(e); process.exit(1); });
