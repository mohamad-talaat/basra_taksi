const express = require('express');
const logger = require('./lib/logger');
const router = express.Router();
const axios = require('axios');
const jwt = require('jsonwebtoken');
const { limiters } = require('./middleware/http_hardening');
const { requireUser, blocked } = require('./middleware/auth_middleware');
const { isDupKey, toIqd } = require('./lib/payment_ledger');
const { verifyAndCredit } = require('./lib/zaincash_credit');
const zcV2 = require('./lib/zaincash_v2');
const zcV1 = require('./lib/zaincash_v1_init');

const brief = (v) => { try { return JSON.stringify(v).slice(0, 300); } catch (_) { return null; } };

const envConfig = () => ({
  // v2 (Payment Gateway API) — client credentials + API key (verifies redirect / webhook JWTs)
  baseUrl: process.env.ZAINCASH_BASE_URL,
  clientId: process.env.ZAINCASH_CLIENT_ID,
  clientSecret: process.env.ZAINCASH_CLIENT_SECRET,
  apiKey: process.env.ZAINCASH_API_KEY,
  serviceType: process.env.ZAINCASH_SERVICE_TYPE,
  scope: process.env.ZAINCASH_SCOPE,
  // legacy v1 (merchantId + secret + msisdn)
  merchantId: process.env.ZAINCASH_MERCHANT_ID,
  secretKey: process.env.ZAINCASH_SECRET_KEY,
  msisdn: process.env.ZAINCASH_MSISDN,
});

/**
 * Provider config. Precedence: v2 credentials in the `zaincash_config` app_settings doc → v2 credentials in .env →
 * legacy v1 (doc, then .env). `version` tells the routes which provider API to speak.
 */
const loadConfig = async () => {
  let stored = null;
  try {
    const db = require('./models').mongoose.connection.db;
    const doc = await db.collection('app_settings').findOne({ settingKey: 'zaincash_config' });
    stored = doc ? (doc.data || doc) : null;
  } catch (error) {
    logger.error('❌ Config load error:', error.message);
  }
  const env = envConfig();

  if (zcV2.isV2Config(stored)) return { ...stored, version: 2 };
  if (zcV2.isV2Config(env)) return { ...env, version: 2 };

  const legacy = stored || { baseUrl: env.baseUrl || 'https://test.zaincash.iq', merchantId: env.merchantId, secretKey: env.secretKey, msisdn: env.msisdn };
  logger.warn(`⚠️ ZainCash v2 credentials missing — falling back to the legacy v1 API (unreliable); config source=${stored ? 'db' : 'env'} baseUrl=${legacy.baseUrl}`);
  if (!legacy.merchantId || !legacy.secretKey) logger.error('❌ ZainCash config incomplete!');
  return { ...legacy, version: 1 };
};

/** Public https origin of this API (ZainCash redirects the customer back to it). PUBLIC_BASE_URL wins over the Host header. */
const publicBase = (req) => {
  const fixed = String(process.env.PUBLIC_BASE_URL || '').trim().replace(/\/+$/, '');
  if (fixed) return fixed;
  const host = String(req.headers['x-forwarded-host'] || req.get('host') || '').split(',')[0].trim();
  return /^[a-z0-9.-]+(:\d+)?$/i.test(host) ? `https://${host}` : '';
};

// Legacy v1 JWT (merchant secret) — only used when no v2 credentials exist.
const createJWT = (config, amount, orderId, serviceType, redirectUrl) => {
  try {
    const payload = {
      amount,
      serviceType,
      msisdn: /^\d+$/.test(String(config.msisdn)) ? Number(config.msisdn) : config.msisdn,
      orderId,
      redirectUrl,
      iat: Math.floor(Date.now() / 1000),
      exp: Math.floor(Date.now() / 1000) + (60 * 60 * 4)
    };

    return jwt.sign(payload, config.secretKey);
  } catch (error) {
    logger.error('❌ JWT error:', error);
    throw error;
  }
};

// server-owned expected amount: verification must match it (client-written zaincash_transactions docs are NOT trusted)
const recordExpected = async (req, transactionId, amtIqd, orderId) => {
  try {
    await require('./models').AdminAction.updateOne(
      { _id: `zcexp_${transactionId}` },
      { $setOnInsert: { adminId: 'zaincash-create', type: 'zaincash_expected', Id: String(orderId), newState: { amount: amtIqd, orderId, uid: req.user ? req.user.uid : null }, timestamp: new Date() } },
      { upsert: true }
    );
  } catch (expErr) { logger.warn('[zaincash expected-amount]', expErr.message); }
};

router.post('/create', limiters.financial, requireUser, async (req, res) => {
  logger.debug('🔥 ZainCash /create', { amount: req.body && req.body.amount, orderId: req.body && req.body.orderId });

  try {
    const config = await loadConfig();

    if (!config) {
      logger.error('❌ Config is null');
      return res.status(500).json({
        success: false,
        message: 'فشل تحميل الإعدادات',
        details: 'Config loading failed'
      });
    }

    const { amount, orderId, serviceType, redirectUrl, userId } = req.body;

    logger.debug('📦 Parsed data:', { amount, orderId, serviceType, redirectUrl, userId });

    const amt = Number(amount);
    const amtIqd = toIqd(amount); // integer IQD only (provider request + expected-amount record)
    if (!Number.isFinite(amt) || amt < 250 || amt > 5000000 || typeof orderId !== 'string' || orderId.length > 128 ||
        typeof redirectUrl !== 'string' || redirectUrl.length > 500 || typeof serviceType !== 'string' || serviceType.length > 100) {
      return res.status(400).json({ success: false, message: 'بيانات غير صالحة' });
    }
    if (req.user && userId && String(userId) !== req.user.uid && blocked(req, res, `zaincash create for foreign userId=${userId}`)) return;
    if (!amount || !orderId || !serviceType || !redirectUrl) {
      logger.error('❌ Missing fields:', { amount, orderId, serviceType, redirectUrl });
      return res.status(400).json({
        success: false,
        message: 'بيانات ناقصة',
        details: 'Required: amount, orderId, serviceType, redirectUrl'
      });
    }

    // ── v2: OAuth2 token → transaction/init → hosted checkout (redirectUrl) ──
    if (config.version === 2) {
      const base = publicBase(req);
      if (!base) return res.status(500).json({ success: false, message: 'إعدادات زين كاش غير مكتملة', details: 'PUBLIC_BASE_URL is not set' });
      const init = await zcV2.initPayment(config, {
        amountIqd: amtIqd,
        orderId,
        serviceType,
        successUrl: `${base}/api/zaincash/return/success`,
        failureUrl: `${base}/api/zaincash/return/failure`,
      });
      if (!init.transactionId || !init.redirectUrl) {
        logger.error('❌ Invalid ZainCash v2 init response:', brief(init.raw));
        return res.status(502).json({
          success: false,
          message: 'فشل إنشاء المعاملة',
          details: 'ZainCash did not return transaction ID',
          providerResponse: brief(init.raw)
        });
      }
      await recordExpected(req, init.transactionId, amtIqd, orderId);
      logger.info('✅ ZainCash v2 session created:', { transactionId: init.transactionId, orderId });
      return res.json({
        success: true,
        transactionId: init.transactionId,
        paymentUrl: init.redirectUrl,
        message: 'تم إنشاء المعاملة'
      });
    }

    // ── legacy v1 (kept only as a fallback while no v2 credentials are configured) ──
    if (!config.merchantId || !config.secretKey) {
      logger.error('❌ Config incomplete:', {
        hasMerchantId: !!config.merchantId,
        hasSecretKey: !!config.secretKey,
        hasBaseUrl: !!config.baseUrl,
        hasMsisdn: !!config.msisdn
      });
      return res.status(500).json({
        success: false,
        message: 'إعدادات زين كاش غير مكتملة',
        details: 'لا يوجد merchantId أو secretKey - تواصل مع الإدارة'
      });
    }

    const init = await zcV1.initWithRetry({
      baseUrl: config.baseUrl,
      merchantId: config.merchantId,
      makeToken: () => createJWT(config, amtIqd, orderId, serviceType, redirectUrl),
    });
    logger.info(`[ZAINCASH-V1] init order=${orderId} ok=${init.ok} attempts=${init.attempts} status=${init.ok ? 200 : init.status}`);

    if (init.ok) {
      const transactionId = init.id;
      const paymentUrl = `${config.baseUrl}/transaction/pay?id=${transactionId}`;
      await recordExpected(req, transactionId, amtIqd, orderId);

      return res.json({
        success: true,
        transactionId,
        paymentUrl,
        message: 'تم إنشاء المعاملة'
      });
    }
    if (init.error) {
      logger.error('❌ ZainCash Error:', { message: init.error.message, status: init.status, response: brief(init.data) });
      return res.status(502).json({
        success: false,
        message: 'حدث خطأ في الخادم',
        details: 'ZainCash request failed',
        providerStatus: init.status || init.error.code || null,
        providerError: brief(init.data)
      });
    }
    logger.error('❌ Invalid ZainCash response:', init.data);
    return res.status(502).json({
      success: false,
      message: 'فشل إنشاء المعاملة',
      details: 'ZainCash did not return transaction ID',
      providerResponse: brief(init.data)
    });

  } catch (error) {
    const providerStatus = error.response ? error.response.status : null;
    logger.error('❌ ZainCash Error:', { message: error.message, status: providerStatus, response: brief(error.response && error.response.data) });

    return res.status(502).json({
      success: false,
      message: 'حدث خطأ في الخادم',
      details: 'ZainCash request failed',
      providerStatus: providerStatus || error.code || null,
      providerError: brief(error.response && error.response.data)
    });
  }
});

// Where ZainCash sends the customer after paying / cancelling. The app's WebView watches for this URL (the `token`
// query is only a hint — the amount and the credit are decided by POST /verify-and-credit, never by this page).
const returnPage = (ok) => `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>زين كاش</title>
<style>body{font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;background:#0f172a;color:#fff;text-align:center}</style>
</head><body><div><h2>${ok ? 'جاري التحقق من الدفع…' : 'لم تتم العملية'}</h2><p>يمكنك العودة إلى التطبيق</p></div></body></html>`;

router.get('/return/:result', (req, res) => {
  const result = req.params.result;
  if (result !== 'success' && result !== 'failure') return res.status(404).end();
  res.set('Cache-Control', 'no-store');
  return res.type('html').send(returnPage(result === 'success'));
});

// Legacy v1 provider-side status check (transaction/get), signed with the merchant secret that never leaves the server.
const checkTransaction = async (config, txId) => {
  const now = Math.floor(Date.now() / 1000);
  const token = jwt.sign({ id: txId, msisdn: config.msisdn, iat: now, exp: now + 3600 }, config.secretKey);
  const r = await axios.post(
    `${config.baseUrl}/transaction/get`,
    { token, merchantId: config.merchantId },
    { headers: { 'Content-Type': 'application/json' }, timeout: 8000 }
  );
  return r.data;
};

const fetcherFor = (config) => (config.version === 2
  ? (id) => zcV2.inquire(config, id)
  : (id) => checkTransaction(config, id));

// Server-side top-up: verifies the transaction with ZainCash and credits the wallet atomically, exactly once.
// Amount + beneficiary come only from the server-written `zcexp_<txId>` record created by POST /create.
router.post('/verify-and-credit', limiters.financial, requireUser, async (req, res) => {
  try {
    const txId = req.body && req.body.transactionId;
    const config = await loadConfig();
    if (!config || (config.version !== 2 && (!config.merchantId || !config.secretKey))) {
      return res.status(500).json({ success: false, message: 'إعدادات زين كاش غير مكتملة' });
    }
    const { User, AdminAction, Transaction } = require('./models');
    const out = await verifyAndCredit(
      { User, AdminAction, Transaction, fetchTransaction: fetcherFor(config) },
      { txId, callerUid: req.user ? req.user.uid : null }
    );
    if (out.status === 403 && blocked(req, res, `zaincash verify for foreign tx=${txId}`)) return;
    return res.status(out.status).json(out.body);
  } catch (error) {
    logger.error('❌ ZainCash verify error:', error.message);
    return res.status(500).json({ success: false, message: 'حدث خطأ في الخادم' });
  }
});

// v2 webhook (`webhook_token`, HS256 signed with the API key). The JWT only tells us WHICH transaction changed:
// the inquiry API stays the source of truth, so a wallet is credited only for what ZainCash itself reports as paid.
const handleV2Webhook = async (config, decoded, res) => {
  const { User, AdminAction, Transaction } = require('./models');
  const data = decoded.data && typeof decoded.data === 'object' ? decoded.data : decoded;
  const pick = (...vals) => vals.find((v) => v !== undefined && v !== null && v !== '');
  const txId = String(pick(data.transactionId, data.id, decoded.transactionId, decoded.id) || '').slice(0, 64);
  const eventId = String(pick(decoded.eventId, data.eventId) || '').slice(0, 64);
  const status = String(pick(data.currentStatus, data.status, decoded.currentStatus, decoded.status) || '').slice(0, 32);
  logger.info('✅ ZainCash v2 webhook verified:', { tx: txId, event: eventId, status });

  if (!txId) return res.json({ success: true, ignored: true });

  if (eventId) {
    try {
      await AdminAction.create({ _id: `zcwhseen_${eventId}`, adminId: 'zaincash-webhook', type: 'zaincash_webhook_seen', Id: txId, timestamp: new Date() });
    } catch (seenErr) {
      if (!isDupKey(seenErr)) throw seenErr;
      logger.warn(`[ZAINCASH-REPLAY] event=${eventId}`);
      return res.json({ success: true, replayed: true });
    }
  }

  const out = await verifyAndCredit(
    { User, AdminAction, Transaction, fetchTransaction: (id) => zcV2.inquire(config, id) },
    { txId, callerUid: null }
  );
  logger.info(`[ZAINCASH-WEBHOOK] tx=${txId} http=${out.status} credited=${!!(out.body && out.body.credited)}`);
  return res.json({ success: true });
};

router.post('/webhook', async (req, res) => {
  try {
    const config = await loadConfig();
    if (!config) {
      return res.status(500).json({ error: 'Config not loaded' });
    }

    const token = req.body && (req.body.token || req.body.webhook_token);

    if (!token || typeof token !== 'string' || token.length > 8192) {
      return res.status(400).json({ error: 'Token required' });
    }

    const signingKey = config.version === 2 ? config.apiKey : config.secretKey;
    if (!signingKey) {
      logger.error('❌ ZainCash webhook signing key is not configured');
      return res.status(500).json({ error: 'Config not loaded' });
    }

    const decoded = jwt.verify(token, signingKey, { algorithms: ['HS256'] });
    if (config.version === 2) return await handleV2Webhook(config, decoded, res);

    const { AdminAction } = require('./models');
    const zcId = String(decoded.id || '').slice(0, 64);
    const zcOrderId = String(decoded.orderid || decoded.orderId || '').slice(0, 128);
    const zcStatus = String(decoded.status || '').slice(0, 32);
    const zcAmount = Number(decoded.amount);

    if (zcId) {
      // 1) the signed amount must equal what /create registered for this transaction (no record = legacy transaction: log only)
      const expected = await AdminAction.findById(`zcexp_${zcId}`).select('newState').lean();
      const expAmount = expected && expected.newState ? Number(expected.newState.amount) : null;
      if (expAmount === null) {
        logger.warn(`[ZAINCASH-NO-EXPECTED] id=${zcId} order=${zcOrderId} status=${zcStatus}`);
      } else if (!Number.isFinite(zcAmount) || Math.round(zcAmount) !== expAmount) {
        logger.warn(`[ZAINCASH-AMOUNT-MISMATCH] id=${zcId} order=${zcOrderId} got=${zcAmount} expected=${expAmount}`);
        await AdminAction.create({
          _id: `zcwhbad_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`, adminId: 'zaincash-webhook',
          type: 'zaincash_webhook_amount_mismatch', Id: zcOrderId,
          newState: { status: zcStatus, id: zcId, amount: zcAmount, expected: expAmount }, timestamp: new Date(),
        }).catch((e) => logger.warn('[zaincash webhook audit]', e.message));
        return res.status(409).json({ error: 'Amount mismatch' });
      }

      // 2) replay: exactly one deterministic marker per (transaction, status); a second delivery is a no-op
      try {
        await AdminAction.create({ _id: `zcwhseen_${zcId}_${zcStatus}`, adminId: 'zaincash-webhook', type: 'zaincash_webhook_seen', Id: zcOrderId, timestamp: new Date() });
      } catch (seenErr) {
        if (!isDupKey(seenErr)) throw seenErr;
        logger.warn(`[ZAINCASH-REPLAY] id=${zcId} status=${zcStatus}`);
        return res.json({ success: true, data: decoded, replayed: true });
      }
    }

    logger.info('✅ Webhook verified:', { id: zcId, orderId: zcOrderId, status: zcStatus, amount: zcAmount });
    try {
      await require('./models').AdminAction.create({
        _id: `zcwh_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`, adminId: 'zaincash-webhook',
        type: 'zaincash_webhook_verified', Id: String(decoded.orderid || decoded.orderId || ''),
        newState: { status: decoded.status, id: decoded.id, amount: decoded.amount }, timestamp: new Date(),
      });
    } catch (e) { logger.warn('[zaincash webhook audit]', e.message); }

    res.json({ success: true, data: decoded });
  } catch (error) {
    logger.error('❌ Webhook error:', error);
    res.status(400).json({ error: 'Invalid token' });
  }
});

module.exports = router;
