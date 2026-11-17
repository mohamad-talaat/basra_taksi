const express = require('express');
const jwt = require('jsonwebtoken');
const admin = require('firebase-admin');
const rateLimit = require('express-rate-limit');
const router = express.Router();
const models = require('./models');
const redisManager = require('./redis_manager');
const { signUserToken, USER_JWT_SECRET: JWT_SECRET } = require('./middleware/auth_middleware');

// السر الافتراضي حُذف: السر يأتي من .env فقط (ويفشل التشغيل في production إن لم يكن موجوداً)
const JWT_EXPIRES = process.env.JWT_EXPIRES || '30d';

const loginLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 20,
  message: { error: 'Too many login attempts' },
  standardHeaders: true,
  legacyHeaders: false,
});


router.post('/firebase-login', loginLimiter, async (req, res) => {
  try {
    const { idToken, fcmToken } = req.body;
    if (!idToken || typeof idToken !== 'string' || idToken.length > 8192) return res.status(400).json({ error: 'idToken required' });

    let decoded;
    try {
      decoded = await admin.auth().verifyIdToken(idToken, true);
    } catch (e) {
      const code = e.code || 'auth/unknown';
      const status = code === 'auth/id-token-revoked' ? 401 : 401;
      return res.status(status).json({ error: 'Unauthorized', code });
    }

    const uid = decoded.uid;

    // حساب محذوف (Soft Delete): لا تجديد للجلسة ولا إنشاء مستخدم مكرر بنفس الـ uid (E11000)
    const deletedUser = await models.User.findOne({ uid, isDeleted: true }).select('_id').setOptions({ withDeleted: true }).lean();
    if (deletedUser) return res.status(403).json({ error: 'Account deleted', code: 'ACCOUNT_DELETED' });

    let user = await models.User.findOneAndUpdate(
      { uid },
      {
        $setOnInsert: {
          _id: uid,
          uid,
          email: decoded.email || '',
          name: decoded.name || '',
          profileImage: decoded.picture || null,
          userType: 'rider',
          balance: 0,
          isActive: true,
          isApproved: false,
          createdAt: new Date(),
        },
        $set: {
          updatedAt: new Date(),
          ...(typeof fcmToken === 'string' && fcmToken && fcmToken.length <= 4096 ? { fcmToken, fcmUpdatedAt: new Date() } : {}),
        },
      },
      { upsert: true, new: true, lean: true, runValidators: false }
    );

    if (user.isBanned || user.isBlocked) {
      return res.status(403).json({ error: 'Account suspended', code: 'BANNED' });
    }

    const token = signUserToken(user);

    if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
      await redisManager.client.del(`user:${uid}`).catch(() => {});
    }

    res.json({
      token,
      user: {
        uid: user.uid,
        name: user.name,
        email: user.email,
        userType: user.userType,
        profileImage: user.profileImage,
        balance: user.balance ?? 0,
        isApproved: user.isApproved ?? false,
        isBanned: user.isBanned ?? false,
        isSuspended: user.isSuspended ?? false,
      },
    });
  } catch (e) {
    console.error('❌ firebase-login:', e);
    res.status(500).json({ error: 'Auth failed' });
  }
});


// JWT المستخدم فقط (HS256 مثبّتة؛ توكن الأدمن/الأدوار الأخرى مرفوض). نفس أكواد/أشكال الردود القديمة.
function verifyBearerUser(req) {
  const auth = req.headers.authorization;
  if (!auth?.startsWith('Bearer ')) return { status: 401, error: 'No token' };
  try {
    const d = jwt.verify(auth.slice(7).trim(), JWT_SECRET, { algorithms: ['HS256'] });
    if (!d.uid || d.role === 'admin' || d.typ === 'admin') return { status: 401, error: 'Invalid token' };
    return { uid: String(d.uid) };
  } catch (_) {
    return { status: 401, error: 'Invalid token' };
  }
}

router.post('/refresh', async (req, res) => {
  try {
    const who = verifyBearerUser(req);
    if (who.error) return res.status(who.status).json({ error: who.error });

    const user = await models.User.findOne({ uid: who.uid }).lean();
    if (!user || user.isBanned || user.isBlocked || user.isDeleted) {
      return res.status(403).json({ error: 'Account unavailable' });
    }

    const token = signUserToken(user);
    res.json({ token });
  } catch (e) {
    res.status(401).json({ error: 'Invalid token' });
  }
});


router.patch('/fcm', async (req, res) => {
  try {
    const who = verifyBearerUser(req);
    if (who.error) return res.status(who.status).json({ error: who.error });
    const uid = who.uid;

    const { fcmToken } = req.body || {};
    if (!fcmToken) return res.status(400).json({ error: 'fcmToken required' });
    // نص فقط (كائن مثل {"$ne":..} كان يُخزَّن كما هو) وبطول معقول
    if (typeof fcmToken !== 'string' || fcmToken.length > 4096) return res.status(400).json({ error: 'fcmToken invalid' });

    await models.User.updateOne(
      { uid, isDeleted: { $ne: true }, isBanned: { $ne: true }, isBlocked: { $ne: true } },
      { $set: { fcmToken, fcmUpdatedAt: new Date(), updatedAt: new Date() } }
    );

    if (redisManager?.isConnected && redisManager.client && typeof redisManager.client.del === 'function') {
      await redisManager.client.del(`user:${uid}`).catch(() => {});
    }

    res.json({ success: true });
  } catch (e) {
    res.status(401).json({ error: 'Invalid token' });
  }
});

module.exports = router;
