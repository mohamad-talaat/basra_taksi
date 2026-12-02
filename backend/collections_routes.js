const express = require('express');
const router = express.Router();
const models = require('./models');
const bcrypt = require('bcryptjs');
const { requireUser, authMode, violation } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { sanitizeUserWrite, sanitizeTripWrite, auditClientBalanceWrite, balanceMode } = require('./middleware/field_guards');
const { toIqd } = require('./lib/payment_ledger');
const { keyedSettingUpsert, retryOnDupKey } = require('./lib/app_pricing');
const { parseIraqDate } = require('./lib/iraq_time');

/**
 * /api/collections/*  — طبقة CRUD عامة.
 * كانت: بلا أي مصادقة + DELETE لأي مستند + GET يعيد كل شيء (بما فيه hash كلمات مرور الأدمن).
 * الآن: سياسة لكل collection + Soft Delete + تحقق ملكية + قائمة بيضاء لعوامل الاستعلام.
 */
const modelMap = {
  'admins': models.Admin,
  'app_settings': models.AppSettings,
  'vouchers': models.Voucher,
  'notifications': models.Notification,
  'admin_notifications': models.AdminNotification,
  'adminnotifications': models.AdminNotification,
  'admin_earnings': models.AdminEarning,
  'admin_expenses': models.AdminExpense,
  'ratings': models.Rating,
  'transactions': models.Transaction,
  'withdrawal_requests': models.WithdrawalRequest,
  'zaincash_withdrawals': models.ZainCashWithdrawal,
  'zaincash_transactions': models.ZainCashTransaction,
  'payment_transactions': models.PaymentTransaction,
  'trips': models.Trip,
  'users': models.User,
  'support_chats': models.SupportChat,
  'trip_chats': models.TripChat,
  'support_chat_messages': models.SupportChatMessage,
  'trip_chat_messages': models.TripChatMessage,
  'wallet': models.WalletTransaction,
  'adminActions': models.AdminAction,
  'discount_codes': models.DiscountCode,
  'services': models.Service,
};

// collections لا يلمسها إلا الأدمن (قراءة/كتابة)
const ADMIN_ONLY = new Set(['admins', 'vouchers', 'admin_earnings', 'admin_expenses',
  'discount_codes', 'services', 'adminActions', 'wallet']);
// collections يكتب فيها الراكب/السائق (مع قيود)
const APP_WRITABLE = new Set(['users', 'trips', 'transactions', 'ratings', 'notifications', 'admin_notifications',
  'adminnotifications', 'withdrawal_requests', 'zaincash_withdrawals', 'zaincash_transactions',
  'support_chats', 'trip_chats', 'support_chat_messages', 'trip_chat_messages']);
// حقول الملكية لكل collection
const OWNER = {
  users: ['uid'], trips: ['riderId', 'driverId'], transactions: ['userId'], payment_transactions: ['riderId', 'driverId'],
  withdrawal_requests: ['userId'], zaincash_withdrawals: ['userId'], zaincash_transactions: ['userId'],
  notifications: ['userId'], support_chats: ['userId'],
};
// 1.5: collections لا يستعملها تطبيق الموبايل عبر الـ CRUD العام (الشات له مساراته) ⇒ أدمن فقط (monitor = تسجيل، enforce = 403)
const CHAT_ADMIN_ONLY = new Set(['trip_chats', 'trip_chat_messages', 'support_chat_messages']);
// أنواع معاملات يولّدها السيرفر فقط (processTripPayment): كتابتها من عميل = تزوير (تُجمّع في إحصائيات العمولة)
const SERVER_TX_TYPES = new Set(['commission', 'trip_payment', 'trip_earning', 'discount_reimbursement', 'change_transfer', 'change_received']);
const WITHDRAWAL_COLLECTIONS = new Set(['withdrawal_requests', 'zaincash_withdrawals']);
// طلب السحب بعد إنشائه: حقوله المالية لا تتغير من العميل (TOCTOU مع موافقة الأدمن) ولا يُعدّل بعد المعالجة
const WITHDRAWAL_IMMUTABLE = ['userId', 'amount', 'method', 'accountNumber', 'msisdn', 'phone', 'requestedAt'];
const RATING_RATER_FIELDS = ['raterUserId', 'raterId', 'ratedById'];
const ADMIN_NOTIF = new Set(['admin_notifications', 'adminnotifications']);
const FINANCIAL_STATUS_FIELDS = ['status', 'processedAt', 'rejectionReason', 'completedAt', 'rejectedAt', 'approvedAt', 'approvedBy'];
const SOFT_FIELDS = ['isDeleted', 'deletedAt', 'deletedBy', 'deleteReason'];
const SECRET_KEY_RE = /secret|password|privatekey|credential/i;
const PUBLIC_USER_HIDE = ['balance', 'fcmToken', 'email', 'emergencyContact', 'password', 'token',
  'drivingLicenseImage', 'drivingLicenseImageBack', 'nationalIdImage', 'nationalIdImageBack',
  'vehicleRegistrationImageFront', 'vehicleRegistrationImageBack', 'ownershipDocumentImage'];

const ISO_RE = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}/;
const isAdm = (req) => !!(req.admin || req.adminCompat);   // adminCompat = لوحة الويب القديمة (ADMIN_LEGACY_MODE=origin)
// كتابة حسابات الأدمن تتطلب JWT أدمن حقيقي دائماً (لا تُقبل في الوضع الانتقالي)
const adminWriteDenied = (req, collection) => collection === 'admins' && !req.admin;
const bad = (res, code, msg) => res.status(code).json({ error: msg });
// true = تم الرد بـ 403 (enforce)؛ false = monitor (سجّل فقط وأكمل)
function blocked(req, res, reason) {
  let proceed = false;
  violation(req, res, () => { proceed = true; }, reason);
  return !proceed;
}

// الطلب المُعالج ⇒ 409؛ المعلّق ⇒ حذف الحقول المالية من التعديل. true = تم الرد.
function lockWithdrawalEdit(res, existing, data) {
  if (existing.status && existing.status !== 'pending') { bad(res, 409, 'Request already processed'); return true; }
  WITHDRAWAL_IMMUTABLE.forEach((k) => delete data[k]);
  return false;
}
// طلب سحب أكبر من الرصيد: يُسجّل دائماً، ويُرفض (409) فقط مع WITHDRAWAL_REQUIRE_BALANCE=1 (الموافقة تتحقق من الرصيد أيضاً في dashboard_endpoints)
async function overdraftBlocked(req, res, data) {
  const uid = String(data.userId || (req.user && req.user.uid) || '');
  if (!uid) return false;
  const u = await models.User.findOne({ uid }).select('balance').lean();
  const bal = u ? (Number(u.balance) || 0) : 0;
  if (!u || data.amount <= bal) return false;
  console.warn(`[WITHDRAWAL-OVERDRAFT] user=${uid} amount=${data.amount} balance=${bal} ip=${req.ip}`);
  if (process.env.WITHDRAWAL_REQUIRE_BALANCE !== '1') return false;
  res.status(409).json({ error: 'Insufficient balance', code: 'INSUFFICIENT_BALANCE' });
  return true;
}
const ratingOwnedBy = (doc, uid) => RATING_RATER_FIELDS.some((f) => doc && doc[f] && String(doc[f]) === String(uid));

function convertDates(obj) {
  Object.keys(obj).forEach((k) => {
    const v = obj[k];
    if (typeof v === 'string' && ISO_RE.test(v)) obj[k] = parseIraqDate(v) || new Date(v);
  });
  return obj;
}
function redact(collection, doc) {
  if (!doc) return doc;
  const d = { ...doc };
  if (collection === 'admins') { delete d.password; delete d.token; }   // لا تُعاد أبداً (حتى للأدمن)
  return d;
}
// أسرار app_settings (مثل secretKey لـ ZainCash) تُحذف من ردود غير الأدمن فقط
function stripAppSecrets(doc) {
  const d = { ...doc };
  Object.keys(d).forEach((k) => { if (SECRET_KEY_RE.test(k)) delete d[k]; });
  if (d.data && typeof d.data === 'object') {
    d.data = { ...d.data };
    Object.keys(d.data).forEach((k) => { if (SECRET_KEY_RE.test(k)) delete d.data[k]; });
  }
  return d;
}
function publicUser(doc) {
  const d = { ...doc }; PUBLIC_USER_HIDE.forEach((k) => delete d[k]); return d;
}
function ownerOf(collection, doc, uid) {
  const fields = OWNER[collection];
  if (!fields) return true;
  return fields.some((f) => doc && String(doc[f]) === String(uid));
}
function keyFor(collection) {
  if (collection === 'users') return 'uid';
  if (collection === 'trips') return 'tripCode';
  if (collection === 'app_settings') return 'id';
  return '_id';
}

/* ───────── بناء استعلام آمن (قائمة بيضاء) ───────── */
const FIELD_RE = /^[A-Za-z0-9_][A-Za-z0-9_.]{0,80}$/;
const OPS = ['$eq', '$ne', '$gt', '$gte', '$lt', '$lte', '$in'];
const isScalar = (v) => v === null || ['string', 'number', 'boolean'].includes(typeof v);
function buildQuery(filters) {
  const q = {};
  if (!filters || typeof filters !== 'object' || Array.isArray(filters)) return q;
  for (const [field, cond] of Object.entries(filters)) {
    if (!FIELD_RE.test(field)) { const e = new Error(`invalid filter field: ${field}`); e.status = 400; throw e; }
    if (Array.isArray(cond)) { if (cond.length <= 200 && cond.every(isScalar)) q[field] = cond; continue; }
    if (cond && typeof cond === 'object') {
      const c = {};
      for (const [op, val] of Object.entries(cond)) {
        if (!OPS.includes(op)) continue;
        if (op === '$in') { if (Array.isArray(val) && val.length <= 200 && val.every(isScalar)) c.$in = val; }
        else if (isScalar(val)) c[op] = val;
      }
      if (Object.keys(c).length) q[field] = c;
    } else if (isScalar(cond)) {
      q[field] = cond;
    }
  }
  return q;
}

/* ───────────────────────── POST /:collection (upsert) ───────────────────────── */
router.post('/:collection', limiters.collectionsWrite, requireUser, async (req, res) => {
  try {
    const { collection } = req.params;
    const Model = modelMap[collection];
    if (!Model) return bad(res, 400, `Unknown collection: ${collection}`);
    const admin = isAdm(req);
    if (adminWriteDenied(req, collection)) return bad(res, 401, 'Admin JWT required to modify admins');
    if (!admin && (ADMIN_ONLY.has(collection) || collection === 'app_settings' || collection === 'payment_transactions')) {
      return bad(res, 403, 'Admin privileges required');
    }
    if (!admin && !APP_WRITABLE.has(collection)) return bad(res, 403, 'Collection not writable');

    const data = req.body || {};
    const queryField = keyFor(collection);
    let docId = data.id || data._id || data.uid;
    if (collection === 'users') docId = data.uid || data.id;
    else if (collection === 'trips') docId = data.tripCode || data.id;
    else if (collection === 'app_settings') docId = data.id;
    if (!docId || typeof docId !== 'string' || docId.length > 128) return bad(res, 400, `${queryField} field required`);

    let cleanData = { ...data };
    delete cleanData._id;
    if (collection !== 'app_settings') delete cleanData.id;
    delete cleanData.createdAt; delete cleanData.updatedAt;
    convertDates(cleanData);
    if (collection === 'users') cleanData.uid = docId;
    else if (collection === 'app_settings') cleanData.id = docId;

    if (!admin) {
      SOFT_FIELDS.forEach((k) => delete cleanData[k]);
      const existing = await Model.findOne({ [queryField]: docId }).setOptions({ withDeleted: true }).lean();
      if (existing && existing.isDeleted) return bad(res, 403, 'Account/record deleted');

      // ملكية: لا تكتب فوق مستند غيرك ولا تنتحل userId غيرك
      if (req.user) {
        const owned = existing ? ownerOf(collection, existing, req.user.uid) : true;
        const claimsOther = OWNER[collection] && OWNER[collection].includes('userId') && cleanData.userId && String(cleanData.userId) !== req.user.uid;
        const usersOther = collection === 'users' && docId !== req.user.uid;
        if ((!owned || claimsOther || usersOther) && blocked(req, res, `collections write ${collection}/${docId}`)) return;
      }
      if (CHAT_ADMIN_ONLY.has(collection) && blocked(req, res, `collections ${collection} is admin-only`)) return;
      if (collection === 'ratings' && existing && req.user && !ratingOwnedBy(existing, req.user.uid)
        && blocked(req, res, `overwrite rating ${docId}`)) return;

      if (collection === 'users') {
        const { clean, stripped } = sanitizeUserWrite(cleanData, { isCreate: !existing, existingBalance: existing && existing.balance });
        if (stripped.length) console.warn(`[USER-WRITE] stripped [${stripped}] uid=${docId} ip=${req.ip}`);
        cleanData = clean; cleanData.uid = docId;
        if (existing && cleanData.balance !== undefined && Number(cleanData.balance) !== Number(existing.balance)) {
          await auditClientBalanceWrite(models, { uid: docId, actor: req.user && req.user.uid, oldBalance: existing.balance, newBalance: cleanData.balance, route: 'POST /collections/users' });
        }
      } else if (collection === 'trips') {
        if (existing) {
          const { clean, stripped } = sanitizeTripWrite(cleanData);
          if (stripped.length) console.warn(`[TRIP-WRITE] stripped [${stripped}] trip=${docId}`);
          cleanData = clean;
        } else {
          ['paymentStatus', 'paymentDetails', 'driverGets', 'receivedAmount', 'lockToken'].forEach((k) => delete cleanData[k]);
        }
      } else if (collection === 'transactions') {
        if (SERVER_TX_TYPES.has(String(cleanData.type)) && blocked(req, res, `forged transaction type ${cleanData.type}`)) return;
        if (existing) ['userId', 'amount', 'type'].forEach((k) => delete cleanData[k]);
      } else if (WITHDRAWAL_COLLECTIONS.has(collection)) {
        FINANCIAL_STATUS_FIELDS.forEach((k) => delete cleanData[k]);
        if (existing) {
          if (lockWithdrawalEdit(res, existing, cleanData)) return;
        } else {
          cleanData.status = 'pending';
          cleanData.amount = toIqd(cleanData.amount);
          if (!(cleanData.amount > 0)) return bad(res, 400, 'amount must be > 0');
          if (await overdraftBlocked(req, res, cleanData)) return;
        }
      } else if (['admin_notifications', 'adminnotifications'].includes(collection)) {
        if (cleanData.type !== 'withdrawal_request') return bad(res, 403, 'Only withdrawal_request notifications allowed');
      }
      if (req.user && OWNER[collection] && OWNER[collection].includes('userId') && authMode() === 'enforce') cleanData.userId = req.user.uid;
    } else if (collection === 'admins' && cleanData.password && !String(cleanData.password).startsWith('$2')) {
      cleanData.password = await bcrypt.hash(String(cleanData.password), 12);
    }

    if (collection === 'app_settings') {
      // 1.12: schema _id default = 'app_pricing' كان يتسرب لأي مستند إعداد جديد مفتاحه `id` ⇒ E11000 في كل حفظ (المستند لا يُنشأ أبداً)
      const up = keyedSettingUpsert(docId, cleanData);
      await retryOnDupKey(() => Model.findOneAndUpdate(up.filter, up.update, up.options));
    } else {
      await Model.findOneAndUpdate({ [queryField]: docId }, { $set: cleanData },
        { upsert: true, new: true, setDefaultsOnInsert: true, runValidators: false });
    }
    if (['adminnotifications', 'admin_notifications'].includes(collection) && global.io) {
      try {
        const all = await Model.find({}).sort({ createdAt: -1 }).limit(500).lean();
        global.io.emit('collection:adminnotifications', all);
      } catch (e) { console.error('⚠️ Socket emit error:', e.message); }
    }
    return res.json({ success: true, docId, [queryField]: docId });
  } catch (e) {
    console.error(`❌ Fail [${req.params.collection}]:`, e.message);
    if (!res.headersSent) res.status(500).json({ error: 'Operation failed' });
  }
});

/* ───────────────────────── GET /:collection (قائمة) ───────────────────────── */
router.get('/:collection', limiters.bulkRead, requireUser, async (req, res) => {
  try {
    const { collection } = req.params;
    const Model = modelMap[collection];
    if (!Model) return bad(res, 404, 'Unknown collection');

    if (isAdm(req)) {
      const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 100, 1), 1000);
      const q = Model.find({}).limit(limit);
      if (req.query.includeDeleted === 'true') q.setOptions({ withDeleted: true });
      const docs = (await q.lean()).map((d) => redact(collection, d));
      return res.json({ documents: docs, count: docs.length });
    }
    // الراكب/السائق: إشعارات الإدارة العامة فقط (بدون إشعارات السحب الخاصة بغيرهم)
    if (['adminnotifications', 'admin_notifications'].includes(collection)) {
      const docs = await Model.find({ type: { $ne: 'withdrawal_request' } }).sort({ createdAt: -1 }).limit(200).lean();
      return res.json({ documents: docs, count: docs.length });
    }
    console.warn(`[COLLECTIONS-LIST-DENIED] ${collection} ip=${req.ip} uid=${req.user ? req.user.uid : 'anon'}`);
    return bad(res, 403, 'Listing this collection requires admin');
  } catch (e) {
    console.error('GET collection error:', e.message);
    res.status(500).json({ error: 'Operation failed' });
  }
});

/* ───────────────────────── POST /:collection/query ───────────────────────── */
router.post('/:collection/query', limiters.bulkRead, requireUser, async (req, res) => {
  try {
    const { collection } = req.params;
    const Model = modelMap[collection];
    if (!Model) return bad(res, 404, 'Unknown collection');
    const { filters, orderBy, descending } = req.body || {};
    const admin = isAdm(req);
    let query = buildQuery(filters);
    const maxLimit = admin ? 1000 : 200;
    const limit = Math.min(Math.max(parseInt(req.body && req.body.limit, 10) || (admin ? 200 : 100), 1), maxLimit);
    const options = { limit };
    if (orderBy) {
      if (!FIELD_RE.test(String(orderBy))) return bad(res, 400, 'invalid orderBy');
      options.sort = { [orderBy]: descending ? -1 : 1 };
    }
    let projection = null;

    if (!admin) {
      if (CHAT_ADMIN_ONLY.has(collection) && blocked(req, res, `query ${collection}`)) return;
      // إشعارات الإدارة: لا إشعارات السحب الخاصة بغيرك (نفس تصفية GET القائمة)
      if (ADMIN_NOTIF.has(collection)) query = { $and: [query, { type: { $ne: 'withdrawal_request' } }] };
      if (ADMIN_ONLY.has(collection) || collection === 'app_settings' || (collection === 'payment_transactions' && !req.user)) {
        return bad(res, 403, 'Admin privileges required');
      }
      if (collection === 'users') {
        // قائمة سائقين عامة بحقول غير حساسة فقط
        projection = '-balance -fcmToken -email -emergencyContact -password -token -drivingLicenseImage -drivingLicenseImageBack -nationalIdImage -nationalIdImageBack -vehicleRegistrationImageFront -vehicleRegistrationImageBack -ownershipDocumentImage';
      } else if (OWNER[collection]) {
        const fields = OWNER[collection];
        if (req.user) {
          const scope = { $or: fields.map((f) => ({ [f]: req.user.uid })) };
          if (authMode() === 'enforce') query = { $and: [query, scope] };
          else if (!fields.some((f) => query[f] !== undefined && String(query[f]) === req.user.uid)) {
            throttleShadow(req, collection);
          }
        } else if (!fields.some((f) => query[f] !== undefined)) {
          return bad(res, 403, 'Owner filter required');
        }
      }
    }
    const q = Model.find(query, projection, options);
    if (admin && req.body && req.body.includeDeleted === true) q.setOptions({ withDeleted: true });
    const docs = (await q.lean()).map((d) => redact(collection, d));
    res.json({ documents: docs, count: docs.length });
  } catch (e) {
    if (e.status === 400) return bad(res, 400, e.message);
    console.error('Query error:', e.message);
    res.status(500).json({ error: 'Operation failed' });
  }
});
function throttleShadow(req, collection) {
  console.warn(`[BOLA-SHADOW] query ${collection} without own-scope by=${req.user.uid} ip=${req.ip}`);
}

/* ───────────────────────── GET /:collection/:docId ───────────────────────── */
router.get('/:collection/:docId', requireUser, async (req, res) => {
  try {
    const { collection, docId } = req.params;
    const Model = modelMap[collection];
    if (!Model) return bad(res, 404, 'Unknown collection');
    const admin = isAdm(req);
    if (!admin && ADMIN_ONLY.has(collection)) return bad(res, 403, 'Admin privileges required');
    if (!admin && CHAT_ADMIN_ONLY.has(collection) && blocked(req, res, `read ${collection}/${docId}`)) return;
    if (!admin && collection === 'app_settings' && /zaincash|secret|key|credential|password/i.test(docId)) {
      return bad(res, 403, 'Forbidden');
    }

    if (collection === 'admin_expenses' && docId === 'totals' && admin) {
      const [exp, com] = await Promise.all([
        models.AdminExpense.aggregate([{ $group: { _id: null, total: { $sum: '$amount' }, count: { $sum: 1 } } }]),
        models.Transaction.aggregate([{ $match: { type: 'commission' } }, { $group: { _id: null, total: { $sum: { $abs: '$amount' } } } }]),
      ]);
      const totalCommission = com[0]?.total || 0;
      const totalExpenses = exp[0]?.total || 0;
      return res.json({ document: { _id: 'totals', totalCommission, totalExpenses, expensesCount: exp[0]?.count || 0, netProfit: totalCommission - totalExpenses } });
    }

    const f = keyFor(collection);
    let doc = f === '_id' ? await Model.findById(String(docId)).lean() : await Model.findOne({ [f]: String(docId) }).lean();
    if (!doc) return bad(res, 404, 'Not Found');
    // إشعارات طلبات السحب (أرقام/مبالغ غيرك) للأدمن فقط — نفس تصفية GET القائمة
    if (!admin && ADMIN_NOTIF.has(collection) && doc.type === 'withdrawal_request') return bad(res, 404, 'Not Found');

    if (!admin) {
      if (req.user && OWNER[collection] && !ownerOf(collection, doc, req.user.uid)) {
        if (collection === 'users') doc = publicUser(doc);            // مستخدم آخر: بيانات عامة فقط
        else if (collection === 'trips') {
          const nearby = Array.isArray(doc.nearbyDriverIds) && doc.nearbyDriverIds.includes(req.user.uid);
          if (!nearby) return violation(req, res, () => res.json({ document: doc }), `read ${collection}/${docId}`);
        } else return violation(req, res, () => res.json({ document: redact(collection, doc) }), `read ${collection}/${docId}`);
      } else if (!req.user && collection === 'users') {
        doc = publicUser(doc);
      }
    }
    return res.json({ document: (!admin && collection === 'app_settings') ? stripAppSecrets(redact(collection, doc)) : redact(collection, doc) });
  } catch (e) {
    res.status(404).json({ error: 'Not Found' });
  }
});

/* ───────────────────────── PATCH /:collection/:docId ───────────────────────── */
router.patch('/:collection/:docId', limiters.collectionsWrite, requireUser, async (req, res) => {
  try {
    const { collection, docId } = req.params;
    const Model = modelMap[collection];
    if (!Model) return bad(res, 404, 'Not Found');
    const admin = isAdm(req);
    if (adminWriteDenied(req, collection)) return bad(res, 401, 'Admin JWT required to modify admins');
    if (!admin && (ADMIN_ONLY.has(collection) || collection === 'app_settings' || collection === 'payment_transactions')) {
      return bad(res, 403, 'Admin privileges required');
    }
    let updates = convertDates({ ...(req.body || {}) });
    delete updates._id; delete updates.id;
    const f = keyFor(collection);
    const filter = { [f]: String(docId) };

    if (!admin) {
      SOFT_FIELDS.forEach((k) => delete updates[k]);
      const existing = await Model.findOne(filter).lean();
      if (!existing) return bad(res, 404, 'Document not found');
      if (req.user && !ownerOf(collection, existing, req.user.uid)) {
        if (blocked(req, res, `patch ${collection}/${docId}`)) return;
      }
      if (CHAT_ADMIN_ONLY.has(collection) && blocked(req, res, `collections ${collection} is admin-only`)) return;
      if (collection === 'ratings' && req.user && !ratingOwnedBy(existing, req.user.uid)
        && blocked(req, res, `patch rating ${docId}`)) return;
      if (collection === 'users') {
        const { clean, stripped } = sanitizeUserWrite(updates, { existingBalance: existing.balance });
        if (stripped.length) console.warn(`[USER-PATCH] stripped [${stripped}] uid=${docId} ip=${req.ip}`);
        updates = clean;
        if (updates.balance !== undefined && Number(updates.balance) !== Number(existing.balance)) {
          await auditClientBalanceWrite(models, { uid: docId, actor: req.user && req.user.uid, oldBalance: existing.balance, newBalance: updates.balance, route: 'PATCH /collections/users' });
        }
      } else if (collection === 'trips') {
        const { clean, stripped } = sanitizeTripWrite(updates);
        if (stripped.length) console.warn(`[TRIP-PATCH] stripped [${stripped}] trip=${docId}`);
        updates = clean;
      } else if (WITHDRAWAL_COLLECTIONS.has(collection)) {
        FINANCIAL_STATUS_FIELDS.forEach((k) => delete updates[k]);
        if (lockWithdrawalEdit(res, existing, updates)) return;
      } else if (['transactions'].includes(collection)) {
        ['userId', 'amount', 'type'].forEach((k) => delete updates[k]);
      }
    }
    if (!Object.keys(updates).length) return res.json({ success: true, document: null, note: 'no allowed fields' });

    const doc = await Model.findOneAndUpdate(filter, { $set: updates }, { new: true }).lean();
    if (!doc) return bad(res, 404, 'Document not found');
    res.json({ success: true, document: redact(collection, doc) });
  } catch (e) {
    console.error('Update error:', e.message);
    res.status(500).json({ error: 'Operation failed' });
  }
});

/* ───────────────────────── DELETE /:collection/:docId  (Soft Delete) ───────────────────────── */
router.delete('/:collection/:docId', limiters.adminWrite, requireUser, async (req, res) => {
  try {
    const { collection, docId } = req.params;
    const Model = modelMap[collection];
    if (!Model) return bad(res, 404, 'Not Found');
    const admin = isAdm(req);
    if (adminWriteDenied(req, collection)) return bad(res, 401, 'Admin JWT required to modify admins');
    const f = keyFor(collection);
    const filter = { [f]: String(docId) };

    if (!admin) {
      // الراكب/السائق: يحذف إشعاراته فقط. أي شيء آخر = ممنوع
      if (collection !== 'notifications') return bad(res, 403, 'Delete requires admin');
      if (req.user) {
        const d = await Model.findOne(filter).lean();
        if (d && !ownerOf(collection, d, req.user.uid)) return bad(res, 403, 'Forbidden');
      }
    }

    const by = admin ? ((req.admin && (req.admin.email || req.admin.uid)) || 'dashboard-legacy') : (req.user ? req.user.uid : 'legacy-app');
    if (typeof Model.softDeleteOne === 'function') {
      const r = await Model.softDeleteOne(filter, by, `collections DELETE ${collection}`);
      console.log(`🗑️ SOFT-deleted [${collection}] ${docId} by ${by} (matched=${r.matchedCount})`);
    } else {
      await Model.deleteOne(filter);          // chats / notifications / ratings فقط (ليست سجلات مالية)
      console.log(`🗑️ Deleted [${collection}] ${docId} by ${by}`);
    }
    res.json({ success: true, softDeleted: typeof Model.softDeleteOne === 'function' });
  } catch (e) {
    res.status(500).json({ error: 'Operation failed' });
  }
});

module.exports = router;
