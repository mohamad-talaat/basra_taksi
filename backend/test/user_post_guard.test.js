'use strict';
const test = require('node:test');
const assert = require('node:assert');
const register = require('../routes/user_routes');
const { sanitizeUserWrite } = require('../middleware/field_guards');

function setup(existing) {
  const routes = {};
  let written = null;
  const models = {
    User: {
      findOne: () => ({ setOptions: () => ({ select: () => ({ lean: async () => existing }) }) }),
      findOneAndUpdate: async (_q, update) => { written = update.$set; return { ...existing, ...update.$set }; },
    },
  };
  const ctx = {
    redisManager: { isConnected: false }, models, sanitizeUserWrite,
    app: { post: (p, ...h) => { routes[`POST ${p}`] = h[h.length - 1]; }, get() {}, patch() {}, delete() {} },
    requireUser: () => {}, str: (v) => (v == null ? '' : String(v)), isSafeId: () => true, blocked: () => false,
    auditClientBalanceWrite: async () => {}, publicUser: (u) => u, requireSelfOrAdmin: () => () => {}, limiters: {},
    requireStrongSelfOrAdmin: () => () => {}, requireAdmin: () => {}, requireRecentFirebaseAuth: () => () => {},
    invalidateUserStateCache: () => {},
  };
  register(ctx);
  const res = { status() { return this; }, json() { return this; }, headersSent: false };
  return { call: (body) => routes['POST /api/users']({ body, user: { uid: 'u1' }, ip: '1' }, res), written: () => written };
}

test('POST on existing account never blanks name/phone nor resets profile flags', async () => {
  const s = setup({ uid: 'u1', userType: 'driver', name: 'Ali', phone: '07700000000', profileImage: 'http://img', isApproved: true, isProfileComplete: true });
  await s.call({ uid: 'u1', name: '', phone: '', profileImage: null, userType: 'driver', isProfileComplete: false, isEditing: false, status: 'pending' });
  const w = s.written();
  assert.strictEqual(w.name, undefined);
  assert.strictEqual(w.phone, undefined);
  assert.strictEqual(w.profileImage, undefined);
  assert.strictEqual(w.isProfileComplete, undefined);
  assert.strictEqual(w.status, undefined);
  assert.strictEqual(w.userType, 'driver');
});

test('POST on existing account fills only blank identity fields; completed account keeps its role', async () => {
  const s = setup({ uid: 'u1', userType: 'driver', name: '', phone: '', isProfileComplete: true });
  await s.call({ uid: 'u1', name: 'Ali', phone: '0770', userType: 'rider' });
  const w = s.written();
  assert.strictEqual(w.name, 'Ali');
  assert.strictEqual(w.phone, '0770');
  assert.strictEqual(w.userType, 'driver');
});

test('fresh rider shell can be converted to driver with onboarding defaults', async () => {
  const s = setup({ uid: 'u1', userType: 'rider', name: 'G', phone: '' });
  await s.call({ uid: 'u1', userType: 'driver', status: 'pending', isEditing: false, isProfileComplete: false });
  const w = s.written();
  assert.strictEqual(w.userType, 'driver');
  assert.strictEqual(w.status, 'pending');
  assert.strictEqual(w.isProfileComplete, undefined);
});

test('new account is created with the full payload', async () => {
  const s = setup(null);
  await s.call({ uid: 'u2', name: 'New', phone: '', userType: 'driver', isProfileComplete: false });
  const w = s.written();
  assert.strictEqual(w.name, 'New');
  assert.strictEqual(w.userType, 'driver');
});
