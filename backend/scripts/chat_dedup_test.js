'use strict';
// scripts/chat_dedup_test.js - audit 2.9: idempotent chat send (no DB).
const assert = require('assert');
const { parseClientMessageId, saveOnce } = require('../lib/chat_dedup');

function makeModel({ raceOnce = false } = {}) {
  const rows = [];
  let raced = false;
  class M {
    constructor(d) { Object.assign(this, d); }
    async save() {
      if (raceOnce && !raced && this.clientMessageId) { raced = true; rows.push({ ...this }); const e = new Error('dup'); e.code = 11000; throw e; }
      if (this.clientMessageId && rows.some((r) => r.chatId === this.chatId && r.senderId === this.senderId && r.clientMessageId === this.clientMessageId)) { const e = new Error('dup'); e.code = 11000; throw e; }
      rows.push({ ...this });
    }
    static async findOne(k) { const r = rows.find((x) => Object.entries(k).every(([a, b]) => x[a] === b)); return r ? Object.assign(new M({}), r) : null; }
  }
  return { M, rows };
}
(async () => {
  let n = 0; const ok = (m) => { n++; console.log('  \u2705 ' + m); };
  assert.strictEqual(parseClientMessageId('abc'), null); ok('too-short id ignored (old-client behaviour)');
  assert.strictEqual(parseClientMessageId({ $ne: 1 }), null); ok('object id (NoSQL injection) ignored');
  assert.strictEqual(parseClientMessageId('1700000000000_ab12cd34'), '1700000000000_ab12cd34'); ok('valid id accepted');

  let { M, rows } = makeModel();
  const base = { chatId: 'c1', senderId: 'u1', receiverId: 'u2', message: 'hi', tripId: 't1' };
  let r1 = await saveOnce(M, { ...base, clientMessageId: '1700000000000_ab12cd34' });
  let r2 = await saveOnce(M, { ...base, clientMessageId: '1700000000000_ab12cd34' });
  assert.ok(!r1.duplicate && r2.duplicate && rows.length === 1); ok('retry with same id -> one row, duplicate=true');

  await saveOnce(M, { ...base, senderId: 'u3', clientMessageId: '1700000000000_ab12cd34' });
  assert.strictEqual(rows.length, 2); ok('same id from another sender is independent');

  await saveOnce(M, base); await saveOnce(M, base);
  assert.strictEqual(rows.length, 4); ok('no clientMessageId -> legacy behaviour (every send saved)');

  ({ M, rows } = makeModel({ raceOnce: true }));
  const r3 = await saveOnce(M, { ...base, clientMessageId: 'race_000000001' });
  assert.ok(r3.duplicate && rows.length === 1); ok('concurrent duplicate (E11000) resolves to the stored message');

  console.log(`\nchat_dedup_test: ${n} \u2705`);
})().catch((e) => { console.error('\u274C', e); process.exit(1); });
