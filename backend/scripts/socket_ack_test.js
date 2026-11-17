'use strict';
// scripts/socket_ack_test.js - audit 2.9: optional Socket.IO acks on join/register events (no DB/network).
process.env.JWT_SECRET = 'a'.repeat(48); process.env.API_SECRET = 'k'; process.env.NODE_ENV = 'test'; process.env.AUTH_MODE = 'monitor';
const assert = require('assert');
const modelsPath = require.resolve('../models');
require.cache[modelsPath] = { id: modelsPath, filename: modelsPath, loaded: true, exports: { User: { updateOne: async () => ({}), find: () => ({ select: () => ({ lean: async () => [] }) }) } } };
const setup = require('../socket_master');

const handlers = {};
const socket = { id: 's1', data: {}, rooms: new Set(), on(e, fn) { handlers[e] = fn; }, join(r) { this.rooms.add(r); }, leave(r) { this.rooms.delete(r); }, emit() {}, to() { return { emit() {} }; } };
let conn;
const io = { on(e, fn) { if (e === 'connection') conn = fn; }, to() { return { emit() {} }; }, use() {}, sockets: { adapter: { rooms: new Map() } } };
setup(io); conn(socket);

const call = (ev, ...args) => new Promise((resolve) => {
  const r = handlers[ev](...args, (res) => resolve(res));
  Promise.resolve(r).then(() => setTimeout(() => resolve('NO_ACK'), 200));
});
(async () => {
  let n = 0; const ok = (m) => { n++; console.log('  \u2705 ' + m); };
  assert.deepStrictEqual(await call('register_rider', 'r1'), { ok: true }); assert.ok(socket.rooms.has('user:r1')); ok('register_rider acks ok + joins room');
  assert.deepStrictEqual(await call('register_rider', {}), { ok: false }); ok('register_rider without id acks ok:false');
  assert.deepStrictEqual(await call('register_driver', 'd1'), { ok: true }); assert.ok(socket.rooms.has('driver:d1')); ok('register_driver acks ok');
  assert.deepStrictEqual(await call('join_chat', 'chatX'), { ok: true }); assert.ok(socket.rooms.has('chat:chatX')); ok('join_chat acks ok');
  assert.deepStrictEqual(await call('join_user_room', 'u9'), { ok: true }); ok('join_user_room acks ok');
  assert.deepStrictEqual(await call('join_user_room', 123), { ok: false }); ok('join_user_room bad id acks ok:false');
  // legacy client: no ack callback must not throw
  handlers.register_rider('r2'); handlers.join_chat('c2'); ok('legacy clients (no ack) still work');
  console.log(`\nsocket_ack_test: ${n} \u2705`); process.exit(0);
})().catch((e) => { console.error('\u274C', e); process.exit(1); });
