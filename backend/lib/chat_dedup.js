'use strict';
/**
 * lib/chat_dedup.js - idempotent chat send (audit 2.9).
 * The client attaches `clientMessageId` (generated once per message, re-used on retry), so a retry after a
 * lost HTTP response returns the already-saved message instead of creating a duplicate.
 * Old clients (no clientMessageId) keep the previous behaviour exactly.
 */
const CLIENT_MSG_ID_RE = /^[A-Za-z0-9_.:-]{8,64}$/;

/** Valid id or null (invalid/missing -> treated as an old client, never an error). */
function parseClientMessageId(v) {
  return typeof v === 'string' && CLIENT_MSG_ID_RE.test(v) ? v : null;
}

/** Saves `doc` once per (chatId, senderId, clientMessageId). Returns { message, duplicate }. */
async function saveOnce(Message, doc) {
  if (!doc.clientMessageId) {
    const m = new Message(doc);
    await m.save();
    return { message: m, duplicate: false };
  }
  const key = { chatId: doc.chatId, senderId: doc.senderId, clientMessageId: doc.clientMessageId };
  const existing = await Message.findOne(key);
  if (existing) return { message: existing, duplicate: true };
  try {
    const m = new Message(doc);
    await m.save();
    return { message: m, duplicate: false };
  } catch (e) {
    if (e && e.code === 11000) { // concurrent retry won the race (unique partial index)
      const again = await Message.findOne(key);
      if (again) return { message: again, duplicate: true };
    }
    throw e;
  }
}

module.exports = { parseClientMessageId, saveOnce, CLIENT_MSG_ID_RE };
