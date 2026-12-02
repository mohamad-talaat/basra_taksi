'use strict';
// node scripts/zaincash_v2_test.js — ZainCash Payment Gateway v2 client with a fake HTTP layer (no network).
const assert = require('assert');
const zc = require('../lib/zaincash_v2');
const { verifyAndCredit } = require('../lib/zaincash_credit');

const CFG = { baseUrl: 'https://pg-api-uat.zaincash.iq/', clientId: 'cid', clientSecret: 'sec', serviceType: 'Basra+Taksi,Topup' };
let passed = 0;
const t = async (name, fn) => { zc.clearTokenCache(); await fn(); passed++; console.log('  ✅', name); };

function fakeHttp({ initData, inquiryData, failFirstWith401 = false } = {}) {
  const calls = [];
  let seen401 = false;
  return {
    calls,
    post: async (url, body, opts) => {
      calls.push({ method: 'POST', url, body, opts });
      if (url.endsWith('/oauth2/token')) return { data: { access_token: `tok${calls.length}`, expires_in: 3600 } };
      if (failFirstWith401 && !seen401) { seen401 = true; throw Object.assign(new Error('401'), { response: { status: 401 } }); }
      return { data: initData };
    },
    get: async (url, opts) => { calls.push({ method: 'GET', url, opts }); return { data: inquiryData }; },
  };
}

(async () => {
  await t('isV2Config needs client id + secret (the API key only verifies callbacks)', () => {
    assert.strictEqual(zc.isV2Config(CFG), true);
    assert.strictEqual(zc.isV2Config({ merchantId: 'm', secretKey: 's' }), false);
    assert.strictEqual(zc.isV2Config({ clientId: 'x' }), false);
  });

  await t('init: form-encoded token call, bearer init call, documented payload, parsed transaction + redirectUrl', async () => {
    const http = fakeHttp({ initData: { transactionDetails: { transactionId: 'a1b2-c3' }, redirectUrl: 'https://pay.example/x', expiryTime: '2026-12-01T00:00:00Z' } });
    const r = await zc.initPayment(CFG, { amountIqd: 5000, orderId: 'TOPUP_1', serviceType: 'x', successUrl: 'https://api/ok', failureUrl: 'https://api/no' }, http);
    assert.strictEqual(r.transactionId, 'a1b2-c3');
    assert.strictEqual(r.redirectUrl, 'https://pay.example/x');
    const [tok, init] = http.calls;
    assert.strictEqual(tok.url, 'https://pg-api-uat.zaincash.iq/oauth2/token');
    assert.strictEqual(tok.opts.headers['Content-Type'], 'application/x-www-form-urlencoded');
    assert.ok(tok.body.includes('grant_type=client_credentials') && tok.body.includes('client_id=cid') && tok.body.includes('scope=payment%3Aread+payment%3Awrite'));
    assert.strictEqual(init.url, 'https://pg-api-uat.zaincash.iq/api/v2/payment-gateway/transaction/init');
    assert.ok(/^Bearer tok/.test(init.opts.headers.Authorization));
    assert.deepStrictEqual(init.body.amount, { value: '5000', currency: 'IQD' });
    assert.deepStrictEqual(init.body.redirectUrls, { successUrl: 'https://api/ok', failureUrl: 'https://api/no' });
    assert.strictEqual(init.body.language, 'Ar');
    assert.strictEqual(init.body.orderId, 'TOPUP_1');
    assert.ok(/^[0-9a-f-]{36}$/.test(init.body.externalReferenceId));
    assert.ok(!/[+,]/.test(init.body.serviceType), 'serviceType must not contain + or ,');
  });

  await t('access token is cached between calls; a 401 refreshes it once and retries', async () => {
    const http = fakeHttp({ initData: { transactionDetails: { transactionId: 't' }, redirectUrl: 'u' }, inquiryData: { status: 'SUCCESS' } });
    await zc.initPayment(CFG, { amountIqd: 1000, orderId: 'o', successUrl: 'a', failureUrl: 'b' }, http);
    await zc.inquire(CFG, 't', http);
    assert.strictEqual(http.calls.filter((c) => c.url.endsWith('/oauth2/token')).length, 1);

    zc.clearTokenCache();
    const flaky = fakeHttp({ initData: { transactionDetails: { transactionId: 't2' }, redirectUrl: 'u2' }, failFirstWith401: true });
    const r = await zc.initPayment(CFG, { amountIqd: 1000, orderId: 'o', successUrl: 'a', failureUrl: 'b' }, flaky);
    assert.strictEqual(r.transactionId, 't2');
    assert.strictEqual(flaky.calls.filter((c) => c.url.endsWith('/oauth2/token')).length, 2);
  });

  await t('init answered without transactionId / redirectUrl is reported as null (route turns it into a failure)', async () => {
    const r = await zc.initPayment(CFG, { amountIqd: 1000, orderId: 'o', successUrl: 'a', failureUrl: 'b' }, fakeHttp({ initData: { error: 'x' } }));
    assert.strictEqual(r.transactionId, null);
    assert.strictEqual(r.redirectUrl, null);
  });

  await t('inquiry statuses map to the credit module vocabulary; only SUCCESS counts as paid', () => {
    const n = (status) => zc.normalizeInquiry({ transactionId: 'x', orderId: 'o', status, amount: { value: '5000.00', currency: 'IQD' } });
    assert.strictEqual(n('SUCCESS').status, 'success');
    assert.strictEqual(n('FAILED').status, 'failed');
    assert.strictEqual(n('OTP_SENT').status, 'pending');
    assert.strictEqual(n('EXPIRED').status, 'expired');
    assert.strictEqual(n('SUCCESS').amount, 5000);
    assert.strictEqual(zc.normalizeInquiry({ status: 'SUCCESS' }).amount, undefined);
  });

  await t('v2 inquiry without an amount still credits once (session amount is server-owned)', async () => {
    const actions = new Map([['zcexp_tx-9', { _id: 'zcexp_tx-9', newState: { amount: 5000, orderId: 'ord', uid: 'u1' } }]]);
    const users = new Map([['u1', { uid: 'u1', balance: 0, paidTrips: [] }]]);
    const q = (v) => ({ select: () => ({ lean: async () => (v ? JSON.parse(JSON.stringify(v)) : null) }) });
    const AdminAction = { findById: (id) => q(actions.get(id)), create: async (d) => { if (actions.has(d._id)) throw Object.assign(new Error('dup'), { code: 11000 }); actions.set(d._id, d); return d; } };
    const User = {
      findOneAndUpdate: (f, u) => { const x = users.get(f.uid); const ok = x && !x.paidTrips.includes(f.paidTrips.$ne); if (ok) { x.balance += u.$inc.balance; x.paidTrips.push(u.$push.paidTrips.$each[0]); } return { select: () => ({ lean: async () => (ok ? { balance: x.balance } : null) }) }; },
      findOne: ({ uid }) => ({ select: () => ({ lean: async () => users.get(uid) || null }) }),
    };
    const http = fakeHttp({ inquiryData: { transactionId: 'tx-9', orderId: 'ord', status: 'SUCCESS' } });
    const deps = { User, AdminAction, fetchTransaction: (id) => zc.inquire(CFG, id, http) };
    const r1 = await verifyAndCredit(deps, { txId: 'tx-9', callerUid: 'u1' });
    const r2 = await verifyAndCredit(deps, { txId: 'tx-9', callerUid: 'u1' });
    assert.strictEqual(r1.body.credited, true);
    assert.strictEqual(r2.body.replayed, true);
    assert.strictEqual(users.get('u1').balance, 5000);
  });

  console.log(`\n${passed} passed`);
})().catch((e) => { console.error(e); process.exit(1); });
