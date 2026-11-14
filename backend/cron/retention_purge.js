'use strict';
/**
 * cron/retention_purge.js — مسح دائم للبيانات الأقدم من نافذة الاحتفاظ (3 أشهر افتراضياً).
 *
 * النطاق (PURGEABLE) = بيانات غير مالية فقط (التقييمات). الرحلات/المستخدمون/المعاملات/السحوبات سجلات محاسبية:
 * أي Model لديه softDeleteOne (النماذج المحمية في models.js) يُرفض هنا حتى لو أُضيف للقائمة بالخطأ.
 *
 * السلامة:
 *  • قفل ذري (مستند واحد في cron_locks عبر findOneAndUpdate+upsert): لا يعمل مثيلان معاً.
 *  • الحذف على دفعات بقائمة _id مع إعادة تطبيق شرط createdAt (لا يُحذف مستند جُدِّد بين القراءة والحذف).
 *  • RETENTION_DRY_RUN=1 يعدّ فقط بلا حذف. RETENTION_PURGE_ENABLED=false يعطّل الجدولة. RETENTION_CRON لتغيير الموعد.
 *  • ملاحظة: MongoDB المستقل (بلا replica set) لا يدعم المعاملات متعددة المستندات؛ كل عملية هنا ذرّية على مستوى
 *    المستند/الدفعة وقابلة للإعادة بأمان (idempotent).
 */
const mongoose = require('mongoose');
const { retentionCutoff, retentionMonths } = require('../lib/retention');

const LOCK_ID = 'retention_purge';
const LOCK_TTL_MS = 30 * 60 * 1000;
const BATCH_SIZE = 2000;
const MAX_BATCHES = 500;

// اسم النموذج المسموح مسحه (غير مالي فقط)
const PURGEABLE = ['Rating'];

let task = null;

async function acquireLock(now) {
  try {
    await mongoose.connection.db.collection('cron_locks').findOneAndUpdate(
      { _id: LOCK_ID, $or: [{ lockedUntil: { $lt: now } }, { lockedUntil: null }] },
      { $set: { lockedUntil: new Date(now.getTime() + LOCK_TTL_MS), owner: process.pid } },
      { upsert: true }
    );
    return true;
  } catch (e) {
    if (e && e.code === 11000) return false; // مستند القفل موجود ومحجوز
    throw e;
  }
}

async function releaseLock() {
  try {
    await mongoose.connection.db.collection('cron_locks')
      .updateOne({ _id: LOCK_ID, owner: process.pid }, { $set: { lockedUntil: new Date(0) } });
  } catch (_) { /* best-effort */ }
}

async function purgeModel(Model, cutoff, dryRun) {
  const filter = { createdAt: { $lt: cutoff } };
  if (dryRun) return Model.countDocuments(filter);
  let deleted = 0;
  for (let i = 0; i < MAX_BATCHES; i++) {
    const ids = (await Model.find(filter).select('_id').limit(BATCH_SIZE).lean()).map((d) => d._id);
    if (!ids.length) break;
    const r = await Model.deleteMany({ _id: { $in: ids }, createdAt: { $lt: cutoff } });
    deleted += r.deletedCount || 0;
    if (ids.length < BATCH_SIZE) break;
  }
  return deleted;
}

/** تشغيل مرة واحدة. يعيد ملخصاً { skipped?, cutoff, dryRun, deleted:{Rating:n} } */
async function purgeOnce({ now = new Date(), dryRun = process.env.RETENTION_DRY_RUN === '1' } = {}) {
  if (mongoose.connection.readyState !== 1) return { skipped: 'db-not-ready' };
  if (!(await acquireLock(now))) return { skipped: 'locked' };
  const cutoff = retentionCutoff(now);
  const summary = { cutoff, dryRun, months: retentionMonths(), deleted: {} };
  try {
    for (const name of PURGEABLE) {
      const Model = mongoose.models[name];
      if (!Model) continue;
      if (typeof Model.softDeleteOne === 'function') {
        summary.deleted[name] = 'refused-protected-model';
        console.error(`🚫 [retention] ${name} is a protected (financial/accounting) model — refused`);
        continue;
      }
      summary.deleted[name] = await purgeModel(Model, cutoff, dryRun);
    }
    console.log(`🧹 [retention] cutoff=${cutoff.toISOString()} dryRun=${dryRun} ->`, summary.deleted);
    try {
      const { AdminAction } = require('../models');
      await AdminAction.create({
        _id: `ret_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`,
        adminId: 'system:retention-purge', type: 'retention_purge', Id: 'ratings',
        newState: { cutoff, dryRun, deleted: summary.deleted }, timestamp: new Date(),
      });
    } catch (e) { console.warn('[retention] audit log failed:', e.message); }
    return summary;
  } finally {
    await releaseLock();
  }
}

function start() {
  if (task) return task;
  if (process.env.RETENTION_PURGE_ENABLED === 'false') {
    console.log('ℹ️ [retention] purge disabled (RETENTION_PURGE_ENABLED=false)');
    return null;
  }
  const cron = require('node-cron');
  const expr = process.env.RETENTION_CRON || '15 3 * * *';
  task = cron.schedule(
    expr,
    () => purgeOnce().catch((e) => console.error('❌ [retention] purge failed:', e.message)),
    { timezone: process.env.TZ || 'Asia/Baghdad' }
  );
  console.log(`✅ [retention] purge scheduled (${expr}) — keeping ${retentionMonths()} months`);
  return task;
}

function stop() {
  if (task) { task.stop(); task = null; }
}

module.exports = { start, stop, purgeOnce, PURGEABLE };
