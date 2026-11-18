'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { anonymizeAccount, DELETED_MESSAGE } = require('../lib/account_anonymizer');
const register = require('../routes/user_routes');

const query = (value) => { const q = Promise.resolve(value); q.setOptions = () => q; q.select = () => q; q.lean = () => q; return q; };

test('anonymizeAccount scrubs payout numbers, chat text, rating comments and notifications', async () => {
  const calls = [];
  const rec = (name) => ({ updateMany: (f, u) => { calls.push([name, f, u]); return query({}); }, deleteMany: (f) => { calls.push([name, f]); return query({}); } });
  const models = {
    User: { findOne: () => query({ uid: 'u1', phone: '0770' }), updateOne: (f, u) => { calls.push(['User', f, u]); return query({}); } },
    Trip: { find: () => query([{ _id: 't1' }, { _id: 't2' }]), updateMany: () => query({}) },
    Rating: rec('Rating'), WithdrawalRequest: rec('Withdrawal'), ZainCashWithdrawal: rec('Zain'),
    SupportChat: rec('SupportChat'), SupportChatMessage: rec('SupportMsg'), TripChatMessage: rec('TripMsg'),
    Message: rec('Message'), Chat: rec('Chat'), Notification: rec('Notification'),
  };
  const r = await anonymizeAccount(models, 'u1');
  assert.strictEqual(r.found, true);
  const by = (n) => calls.filter((c) => c[0] === n);
  assert.deepStrictEqual(by('Withdrawal')[0][2], { $unset: { accountNumber: '' } });
  assert.deepStrictEqual(by('Zain')[0][2], { $unset: { accountNumber: '' } });
  assert.strictEqual(by('TripMsg')[0][2].$set.message, DELETED_MESSAGE);
  assert.strictEqual(by('Message')[0][2].$set.message, DELETED_MESSAGE);
  assert.deepStrictEqual(by('Notification')[0][1], { userId: 'u1' });
  const ratings = by('Rating');
  assert.deepStrictEqual(ratings.map((c) => c[1].ratedBy).sort(), ['driver', 'rider']);
  assert.deepStrictEqual(ratings[0][1].tripId.$in, ['t1', 't2']);
});

function deleteHandler({ liveTrip, pendingPayout, admin }) {
  let handler; let softDeleted = false;
  const models = {
    Trip: { exists: async () => liveTrip }, WithdrawalRequest: { exists: async () => pendingPayout },
    User: { softDeleteOne: async () => { softDeleted = true; return null; } },
  };
  register({
    redisManager: { isConnected: false }, models, requireUser: () => {}, str: String, isSafeId: () => true, blocked: () => false,
    sanitizeUserWrite: (x) => x, auditClientBalanceWrite: async () => {}, publicUser: (u) => u, requireSelfOrAdmin: () => () => {},
    limiters: { destructive: () => {} }, requireStrongSelfOrAdmin: () => () => {}, requireAdmin: () => {},
    requireRecentFirebaseAuth: () => () => {}, invalidateUserStateCache: () => {},
    app: { delete: (p, ...h) => { handler = h[h.length - 1]; }, post() {}, get() {}, patch() {} },
  });
  const out = {};
  const res = { status(c) { out.status = c; return this; }, json(b) { out.body = b; return this; }, headersSent: false };
  return { run: async () => { try { await handler({ params: { uid: 'u1' }, admin, user: { uid: 'u1' }, ip: '1', body: {} }, res); } catch (e) { out.err = e; } return out; }, softDeleted: () => softDeleted };
}

test('self-deletion is blocked (409) by a live trip or a pending withdrawal, never by admin', async () => {
  const a = deleteHandler({ liveTrip: { _id: 1 }, pendingPayout: null });
  const ra = await a.run();
  assert.strictEqual(ra.status, 409); assert.strictEqual(ra.body.code, 'ACTIVE_TRIP'); assert.strictEqual(a.softDeleted(), false);
  const b = deleteHandler({ liveTrip: null, pendingPayout: { _id: 2 } });
  const rb = await b.run();
  assert.strictEqual(rb.status, 409); assert.strictEqual(rb.body.code, 'PENDING_PAYOUT'); assert.strictEqual(b.softDeleted(), false);
  const c = deleteHandler({ liveTrip: { _id: 1 }, pendingPayout: { _id: 2 }, admin: { email: 'a@b.c' } });
  await c.run();
  assert.strictEqual(c.softDeleted(), true);
});
