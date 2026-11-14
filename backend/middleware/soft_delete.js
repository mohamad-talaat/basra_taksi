'use strict';
/**
 * soft_delete.js  —  سياسة "لا حذف نهائي" للسجلات الحساسة (مستخدمين / رحلات / معاملات مالية)
 *
 *  • يضيف الحقول: isDeleted / deletedAt / deletedBy / deleteReason
 *  • كل find / count / update / aggregate يستثني المحذوفين تلقائياً
 *      (للاطلاع على المحذوفين:  .setOptions({ withDeleted: true })  أو  Model.findWithDeleted(...) )
 *  • أي deleteOne / deleteMany / findOneAndDelete على هذه النماذج  ← يرمي HARD_DELETE_FORBIDDEN
 *      (حتى لو بقي مسار قديم ينادي deleteMany بالخطأ لن يُمسح شيء)
 *  • Model.softDeleteOne(filter, by, reason) / Model.softDeleteMany(filter, by, reason) / Model.restore(filter)
 *  • queryGuard (عام): يمنع updateMany({}) و deleteMany({}) بفلتر فارغ على أي Model.
 */

/** يمنع الاستعلامات الشاملة بدون فلتر */
function queryGuard(schema) {
  schema.pre(['updateMany', 'deleteMany'], { query: true, document: false }, function (next) {
    const f = this.getFilter();
    if (!f || Object.keys(f).length === 0) {
      return next(new Error(`EMPTY_FILTER_FORBIDDEN: ${this.op} on ${this.model && this.model.modelName}`));
    }
    return next();
  });
}

function softDeletePlugin(schema) {
  // ① الفلتر الفارغ يُفحص قبل أن نضيف شرط isDeleted (الترتيب مهم)
  schema.plugin(queryGuard, { deduplicate: true });

  schema.add({
    isDeleted:    { type: Boolean, default: false, index: true },
    deletedAt:    { type: Date,    default: null },
    deletedBy:    { type: String,  default: null },
    deleteReason: { type: String,  default: null },
  });

  // ② إخفاء المحذوفين
  const hide = function (next) {
    const o = typeof this.getOptions === 'function' ? this.getOptions() : {};
    if (o.withDeleted) return next();
    const f = this.getFilter();
    if (f.isDeleted === undefined) this.where({ isDeleted: { $ne: true } });
    return next();
  };
  schema.pre(
    ['find', 'findOne', 'findOneAndUpdate', 'findOneAndReplace', 'countDocuments', 'updateOne', 'updateMany', 'distinct'],
    hide
  );

  schema.pre('aggregate', function (next) {
    if (this.options && this.options.withDeleted) return next();
    const p = this.pipeline();
    const first = p[0] || {};
    const mustStayFirst = first.$geoNear || first.$search || first.$searchMeta;
    p.splice(mustStayFirst ? 1 : 0, 0, { $match: { isDeleted: { $ne: true } } });
    return next();
  });

  // ③ منع الحذف النهائي
  const forbid = function (next) {
    const name = (this.model && this.model.modelName) || (this.constructor && this.constructor.modelName) || 'doc';
    return next(new Error(`HARD_DELETE_FORBIDDEN on ${name}: استخدم softDeleteOne/softDeleteMany`));
  };
  schema.pre(['deleteOne', 'deleteMany', 'findOneAndDelete'], { query: true, document: false }, forbid);
  schema.pre('deleteOne', { document: true, query: false }, forbid);

  // ④ أدوات الحذف اللطيف
  const stamp = (by, reason) => ({
    $set: { isDeleted: true, deletedAt: new Date(), deletedBy: by || 'system', deleteReason: reason || null },
  });

  schema.statics.softDeleteOne = function (filter, by, reason) {
    if (!filter || Object.keys(filter).length === 0) throw new Error('softDeleteOne requires a non-empty filter');
    return this.updateOne(filter, stamp(by, reason));
  };
  schema.statics.softDeleteMany = function (filter, by, reason) {
    if (!filter || Object.keys(filter).length === 0) throw new Error('softDeleteMany requires a non-empty filter');
    return this.updateMany(filter, stamp(by, reason));
  };
  schema.statics.restore = function (filter) {
    if (!filter || Object.keys(filter).length === 0) throw new Error('restore requires a non-empty filter');
    return this.updateMany(filter, { $set: { isDeleted: false, deletedAt: null, deletedBy: null, deleteReason: null } })
      .setOptions({ withDeleted: true });
  };
  schema.statics.findWithDeleted = function (filter) {
    return this.find(filter || {}).setOptions({ withDeleted: true });
  };
}

module.exports = { softDeletePlugin, queryGuard };
