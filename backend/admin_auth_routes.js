const express = require('express');
const bcrypt = require('bcryptjs');
const router = express.Router();
const models = require('./models');
const { limiters } = require('./middleware/http_hardening');
const { signAdminToken, requireAdmin, requireAdminStrict, invalidateAdminCache } = require('./middleware/auth_middleware');

// hash وهمي لتسوية زمن الاستجابة عندما يكون الإيميل غير موجود (يمنع user-enumeration)
const DUMMY_HASH = '$2a$10$CwTycUXWue0Thq9StjUM0uJ8.ZyQm0gHk0yZ0Yw3nq3l7r8v1s0Oa';

const safeAdmin = (a) => ({
  uid: a.uid || a._id, _id: a._id, name: a.name, email: a.email,
  username: a.username, role: a.role, permissions: a.permissions, isActive: a.isActive,
  lastLogin: a.lastLogin, createdAt: a.createdAt,
});

router.get('/ping', (req, res) => res.json({ ok: true, time: Date.now() }));

// تحقق من الجلسة (يتطلب توكن أدمن حقيقي)
router.get('/verify', requireAdminStrict, (req, res) => {
  res.json({ ok: true, valid: true, uid: req.admin.uid, email: req.admin.email, admin: { uid: req.admin.uid, email: req.admin.email, role: 'admin' } });
});

// تسجيل الدخول — محدود 5 محاولات فاشلة/15 دقيقة لكل IP+email
router.post('/login', limiters.adminLogin, async (req, res) => {
  try {
    const email = String((req.body && req.body.email) || '').trim().toLowerCase();
    const password = String((req.body && req.body.password) || '');
    if (!email || !password || password.length > 200) {
      return res.status(400).json({ error: 'email and password are required' });
    }

    const adm = await models.Admin.findOne({ email }).lean();
    // لا نقبل أبداً حساباً بدون hash bcrypt صالح (كان: bcrypt.compare(password, admin.password || password) = ثغرة تجاوز)
    const hash = adm && typeof adm.password === 'string' && adm.password.startsWith('$2') ? adm.password : DUMMY_HASH;
    const ok = await bcrypt.compare(password, hash);

    if (!adm || !ok || adm.isActive === false || hash === DUMMY_HASH) {
      console.warn(`🚨 [ADMIN-LOGIN-FAIL] email=${email} ip=${req.ip}`);
      return res.status(401).json({ error: 'Invalid credentials' });
    }

    const token = signAdminToken(adm);
    await models.Admin.updateOne({ _id: adm._id }, { $set: { lastLogin: new Date(), SessionCreatedAt: new Date() } });
    console.log(`✅ [ADMIN-LOGIN] ${email} ip=${req.ip}`);

    res.json({ token, admin: { uid: adm.uid || adm._id, _id: adm._id, name: adm.name, email: adm.email } });
  } catch (e) {
    console.error('❌ Admin login error:', e.message);
    res.status(500).json({ error: 'Login failed' });
  }
});

// تسجيل الخروج: يرفع tokenVersion فتبطل كل توكنات هذا الأدمن
router.post('/logout', requireAdminStrict, async (req, res) => {
  try {
    await models.Admin.updateOne({ $or: [{ uid: req.admin.uid }, { _id: req.admin.uid }] }, { $inc: { tokenVersion: 1 } });
    invalidateAdminCache(req.admin.uid);
    res.json({ success: true });
  } catch (e) {
    res.status(500).json({ error: 'Logout failed' });
  }
});

// إنشاء أدمن جديد: كان مفتوحاً للجميع! الآن أدمن موثّق فقط (أول أدمن يُنشأ بـ scripts/create_admin.js)
router.post('/create', requireAdminStrict, limiters.adminWrite, async (req, res) => {
  try {
    const email = String((req.body && req.body.email) || '').trim().toLowerCase();
    const { username, password, name } = req.body || {};
    if (!email || !password || String(password).length < 10) {
      return res.status(400).json({ error: 'email and password (min 10 chars) are required' });
    }
    if (await models.Admin.findOne({ email }).lean()) {
      return res.status(409).json({ error: 'Admin with this email already exists' });
    }
    const adminId = `admin_${Date.now()}`;
    await new models.Admin({
      _id: adminId, uid: adminId, email,
      username: username || email.split('@')[0],
      name: name || 'Admin',
      password: await bcrypt.hash(String(password), 12),
      role: 'admin', permissions: ['*'], isActive: true,
      createdAt: new Date(), lastLogin: null,
    }).save();   // قائمة بيضاء للحقول: لا spread لـ req.body (Mass Assignment)
    console.log(`✅ Admin created: ${email} by ${req.admin.email}`);
    res.status(201).json({ success: true, id: adminId, email });
  } catch (e) {
    console.error('❌ Create admin error:', e.message);
    res.status(500).json({ error: 'Failed to create admin' });
  }
});

// جلب أدمن: أدمن موثّق فقط، وبدون password/token (كان يعيد الـ hash والتوكن!)
router.get('/:uid', requireAdmin, async (req, res, next) => {
  try {
    const a = await models.Admin.findOne({ $or: [{ uid: String(req.params.uid) }, { _id: String(req.params.uid) }] }).lean();
    if (!a) return next();
    res.json(safeAdmin(a));
  } catch (e) {
    return next();
  }
});

module.exports = router;
