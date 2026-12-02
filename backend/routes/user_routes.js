// routes/user_routes.js — منقول حرفياً من server.js (الأسطر 512-625) بلا تغيير في المنطق
const { anonymizeAccount } = require('../lib/account_anonymizer');
const logger = require('../lib/logger');

const DELETE_BLOCKING_TRIP_STATUSES = ['pending', 'accepted', 'driver_arrived', 'picked_up', 'in_progress'];
const DELETE_BLOCK_WINDOW_MS = 24 * 60 * 60 * 1000;

// The role is only pinned once the user presses "Save" (rider: phone saved; driver: profile
// submitted) or an admin approved the account. Until then a Google account may still pick the other role.
const hasText = (v) => typeof v === 'string' && v.trim() !== '';
const isRoleLocked = (u) => !!u && (u.isApproved === true || u.isProfileComplete === true
  || (u.userType === 'rider' && hasText(u.phone)));

module.exports = function register(ctx) {
  const { redisManager, app, requireUser, str, isSafeId, blocked,
    models, sanitizeUserWrite, auditClientBalanceWrite, publicUser, requireSelfOrAdmin, limiters,
    requireStrongSelfOrAdmin, requireAdmin, requireRecentFirebaseAuth, invalidateUserStateCache } = ctx;

// ═══ مسارات المستخدمين المحمية (تُسجّل أولاً فتُحجب النسخ القديمة أدناه، وهي الآن غير منفّذة) ═══
const dropUserCache = async (uid) => {
  try { if (redisManager?.isConnected) await redisManager.client.del(`user:${uid}`); } catch (e) { logger.debug('[CACHE] user cache invalidate:', e && e.message); }
};

// إنشاء/مزامنة حساب — حقول الصلاحيات (isApproved/ban/...) تُحذف من طلب العميل
app.post('/api/users', requireUser, async (req, res) => {
  try {
    const body = req.body || {};
    const uid = str(body.uid || body.id);
    if (!isSafeId(uid)) return res.status(400).json({ error: 'valid uid or id required' });
    if (req.user && req.user.uid !== uid && blocked(req, res, `POST /api/users uid=${uid}`)) return;

    const existing = await models.User.findOne({ uid }).setOptions({ withDeleted: true })
      .select('balance isDeleted userType name phone profileImage email isApproved isProfileComplete').lean();
    if (existing && existing.isDeleted) return res.status(403).json({ error: 'Account deleted', code: 'ACCOUNT_DELETED' });

    const isAdminCaller = !!(req.admin || req.adminCompat);
    const { clean, stripped } = sanitizeUserWrite(body, { isAdmin: isAdminCaller, isCreate: !existing, existingBalance: existing && existing.balance });
    if (stripped.length) logger.warn(`[USER-WRITE] stripped [${stripped}] uid=${uid} ip=${req.ip}`);
    if (existing && clean.balance !== undefined && Number(clean.balance) !== Number(existing.balance)) {
      await auditClientBalanceWrite(models, { uid, actor: req.user && req.user.uid, oldBalance: existing.balance, newBalance: clean.balance, route: 'POST /api/users' });
    }

    // POST = create-or-sync. On an EXISTING account a non-admin may only fill blank identity fields
    // (and the app's fcmToken); it can never blank/reset a profile. A failed lookup in the app used to
    // re-POST onboarding defaults (name '', phone '', isProfileComplete false...) over real data.
    const filled = (v) => (typeof v === 'string' ? v.trim() !== '' : v != null);
    let userData;
    if (existing && !isAdminCaller) {
      // a completed/approved account never changes role through a sync call
      const lockedRole = isRoleLocked(existing);
      const roleChange = !!clean.userType && clean.userType !== existing.userType && !lockedRole;
      userData = {
        _id: uid, uid,
        userType: roleChange ? clean.userType : (existing.userType || 'rider'),
        updatedAt: new Date(),
      };
      for (const f of ['name', 'phone', 'profileImage', 'email']) {
        if (filled(clean[f]) && !filled(existing[f])) userData[f] = clean[f];
      }
      if (typeof clean.fcmToken === 'string' && clean.fcmToken) userData.fcmToken = clean.fcmToken;
      if (roleChange) { // fresh role switch: only the new role's onboarding defaults
        for (const f of ['status', 'isEditing', 'isVehicleOwned']) if (clean[f] !== undefined) userData[f] = clean[f];
      }
      if (clean.userType && clean.userType !== userData.userType) logger.warn(`[USER-WRITE] role change ignored uid=${uid} ${existing.userType}->${clean.userType}`);
    } else {
      userData = {
        ...clean, _id: uid, uid,
        userType: clean.userType || (existing && existing.userType) || 'rider',
        updatedAt: new Date(),
      };
    }
    const user = await models.User.findOneAndUpdate(
      { uid }, { $set: userData }, { upsert: true, new: true, runValidators: false }
    );
    try {
      if (redisManager?.isConnected && redisManager?.client?.setex) {
        await redisManager.client.setex(`user:${uid}`, 300, JSON.stringify(user));
      }
    } catch (e) { logger.debug('[CACHE] user cache set after create:', e && e.message); }
    res.status(201).json({ success: true, user });
  } catch (error) {
    logger.error('❌ Sync Error:', error.message);
    if (!res.headersSent) res.status(500).json({ error: 'Sync failed' });
  }
});

app.get('/api/users/:uid', requireUser, async (req, res) => {
  try {
    const uid = str(req.params.uid);
    if (!isSafeId(uid)) return res.status(400).json({ error: 'invalid uid' });
    let user = null;
    if (redisManager?.isConnected && redisManager?.client?.get) {
      try { const c = await redisManager.client.get(`user:${uid}`); if (c) user = JSON.parse(c); } catch (e) { logger.debug('[CACHE] user cache read:', e && e.message); }
    }
    if (!user) {
      user = await models.User.findOne({ uid }).lean();
      if (!user) return res.status(404).json({ error: 'User not found' });
      if (redisManager?.isConnected && redisManager?.client?.setex) {
        try { await redisManager.client.setex(`user:${uid}`, 300, JSON.stringify(user)); } catch (e) { logger.debug('[CACHE] user cache write:', e && e.message); }
      }
    }
    // مستخدم مصادَق يطلب حساب شخص آخر → بيانات عامة فقط (بدون رصيد/وثائق/توكن إشعارات)
    if (req.user && !req.admin && !req.adminCompat && req.user.uid !== uid) user = publicUser(user);
    res.json({ success: true, user });
  } catch (error) {
    res.status(500).json({ error: 'Failed to load user' });
  }
});

app.patch('/api/users/:uid', requireSelfOrAdmin('uid'), async (req, res) => {
  try {
    const uid = str(req.params.uid);
    if (!isSafeId(uid)) return res.status(400).json({ error: 'invalid uid' });
    const existing = await models.User.findOne({ uid }).select('balance userType isApproved isProfileComplete phone').lean();
    if (!existing) return res.json({ success: true, user: null });

    const isAdminCaller = !!(req.admin || req.adminCompat);
    const { clean, stripped } = sanitizeUserWrite(req.body || {}, { isAdmin: isAdminCaller, existingBalance: existing && existing.balance });
    // A saved/approved account never changes role through a PATCH (role switch is POST-sync only, drafts only)
    if (!isAdminCaller && clean.userType !== undefined && clean.userType !== existing.userType && isRoleLocked(existing)) {
      logger.warn(`[USER-PATCH] role change ignored uid=${uid} ${existing.userType}->${clean.userType}`);
      delete clean.userType;
    }
    if (stripped.length) logger.warn(`[USER-PATCH] stripped [${stripped}] uid=${uid} ip=${req.ip}`);
    if (clean.balance !== undefined && Number(clean.balance) !== Number(existing.balance)) {
      await auditClientBalanceWrite(models, { uid, actor: req.user && req.user.uid, oldBalance: existing.balance, newBalance: clean.balance, route: 'PATCH /api/users' });
    }
    if (!Object.keys(clean).length) return res.json({ success: true, user: existing });

    const user = await models.User.findOneAndUpdate({ uid }, { $set: clean }, { new: true, runValidators: true });
    await dropUserCache(uid);
    res.json({ success: true, user });
  } catch (error) {
    const safe = ['ValidationError', 'CastError'].includes(error.name) ? error.message : 'Update failed';
    res.status(400).json({ error: safe });
  }
});

// حذف الحساب: صاحبه (Firebase ID token أو JWT التطبيق) أو أدمن JWT فقط — Soft Delete، لا تُمس أي رحلة/معاملة/تقييم
app.delete('/api/users/:uid', limiters.destructive, requireStrongSelfOrAdmin('uid'), requireRecentFirebaseAuth(600), async (req, res) => {
  try {
    const uid = str(req.params.uid);
    if (!isSafeId(uid)) return res.status(400).json({ error: 'invalid uid' });
    const by = req.admin ? `admin:${req.admin.email}` : `self:${uid}`;

    // Self-service deletion must not strand a live trip or a payout in progress (the other party / accounting depend on them).
    // Only recently-touched trips block: an abandoned zombie request must never make deletion impossible.
    if (!req.admin) {
      const recent = new Date(Date.now() - DELETE_BLOCK_WINDOW_MS);
      const [liveTrip, pendingPayout] = await Promise.all([
        models.Trip.exists({ $or: [{ riderId: uid }, { driverId: uid }], status: { $in: DELETE_BLOCKING_TRIP_STATUSES }, updatedAt: { $gte: recent } }),
        models.WithdrawalRequest.exists({ userId: uid, status: 'pending' }),
      ]);
      if (liveTrip || pendingPayout) {
        return res.status(409).json({ error: 'Finish or cancel the active trip / pending withdrawal first', code: liveTrip ? 'ACTIVE_TRIP' : 'PENDING_PAYOUT' });
      }
    }
    const r = await models.User.softDeleteOne({ uid }, by, 'account deletion request');
    // خصوصية: نزيل توكن الإشعارات ونوقف الاتصال؛ الرحلات والمعاملات المالية والتقييمات تبقى للمحاسبة
    // تنظيف best-effort: لا يجوز أن يُفشل الطلب بعد نجاح الحذف اللطيف
    // PII must be removed irreversibly; a failure here must surface so the client can retry.
    const shouldAnonymize = !req.admin || req.query.anonymize === 'true';
    const anonymized = shouldAnonymize ? await anonymizeAccount(models, uid) : { found: false };
    invalidateUserStateCache(uid);
    try {
      // RedisManager لا يملك الخاصية .client (الاتصال الفعلي this.redis) — كاش المستخدم خامل أصلاً؛ نتجنّب أي TypeError
      const rc = redisManager && redisManager.isConnected && redisManager.client;
      if (rc && typeof rc.del === 'function') await Promise.allSettled([rc.del(`user:${uid}`), rc.del(`active_trip:${uid}`)]);
    } catch (e) { logger.warn('[user-delete] redis cleanup skipped:', e.message); }
    logger.info(`🗑️ [SOFT-DELETE] user ${uid} by ${by} ip=${req.ip} matched=${r.matchedCount}`);
    res.json({ success: true, deleted: r.matchedCount > 0 || anonymized.found, soft: true, anonymized: anonymized.found });
  } catch (error) {
    logger.error('❌ Delete user error:', error.message);
    res.status(500).json({ error: 'Operation failed' });
  }
});

// قائمة المستخدمين: أدمن فقط (كان يكفي x-admin-secret = نفس مفتاح API المسرّب)
app.get('/api/users', requireAdmin, limiters.bulkRead, async (req, res) => {
  try {
    const { userType, isApproved } = req.query;
    const page = Math.max(parseInt(req.query.page, 10) || 1, 1);
    const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 50, 1), 200);
    const query = {};
    if (['rider', 'driver'].includes(userType)) query.userType = userType;
    if (isApproved !== undefined) query.isApproved = isApproved === 'true';

    const users = await models.User.find(query).sort({ createdAt: -1 }).skip((page - 1) * limit).limit(limit).lean();
    const total = await models.User.countDocuments(query);
    res.json({ success: true, users, pagination: { page, limit, total, pages: Math.ceil(total / limit) } });
  } catch (error) {
    res.status(500).json({ error: 'Operation failed' });
  }
});
};
