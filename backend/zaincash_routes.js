const express = require('express');
const logger = require('./lib/logger');
const router = express.Router();
const crypto = require('crypto');
const axios = require('axios');
const jwt = require('jsonwebtoken');
const { limiters } = require('./middleware/http_hardening');
const { requireUser, blocked } = require('./middleware/auth_middleware');
const { isDupKey, toIqd } = require('./lib/payment_ledger');
const { verifyAndCredit } = require('./lib/zaincash_credit');

const loadConfig = async () => {
  try {
    const db = require('./models').mongoose.connection.db;
    const settings = await db.collection('app_settings').findOne({ settingKey: 'zaincash_config' });
    
    let config = null;
    
    if (settings) {
      config = settings.data || settings;
      logger.debug('✅ ZainCash config from MongoDB');
    } else {
      logger.warn('⚠️ Using ENV fallback');
      config = {
        baseUrl: process.env.ZAINCASH_BASE_URL || 'https://test.zaincash.iq',
        merchantId: process.env.ZAINCASH_MERCHANT_ID,
        secretKey: process.env.ZAINCASH_SECRET_KEY,
        msisdn: process.env.ZAINCASH_MSISDN
      };
    }
    
    if (!config.merchantId || !config.secretKey) {
      logger.error('❌ ZainCash config incomplete!');
    }
    
    return config;
  } catch (error) {
    logger.error('❌ Config load error:', error.message);
    return {
        baseUrl: process.env.ZAINCASH_BASE_URL || 'https://test.zaincash.iq',
        merchantId: process.env.ZAINCASH_MERCHANT_ID,
        secretKey: process.env.ZAINCASH_SECRET_KEY,
        msisdn: process.env.ZAINCASH_MSISDN
    };
  }
};

const createJWT = (config, amount, orderId, serviceType, redirectUrl) => {
  try {
    const payload = {
      amount,
      serviceType,
      msisdn: config.msisdn,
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
    const amtIqd = toIqd(amount); // integer IQD only (ZainCash JWT + expected-amount record)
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
    
    logger.debug('🔐 Creating JWT with:', {
      amount,
      orderId,
      serviceType,
      baseUrl: config.baseUrl
    });
    
    const token = createJWT(config, amtIqd, orderId, serviceType, redirectUrl);
    logger.debug(`✅ JWT created for: ${orderId}`);
    
    logger.debug('🌐 Calling ZainCash API:', `${config.baseUrl}/transaction/init`);
    
    const zaincashResponse = await axios.post(
      `${config.baseUrl}/transaction/init`,
      {
        token: token,
        merchantId: config.merchantId,
        lang: 'ar'
      },
      {
        headers: { 'Content-Type': 'application/json' },
        timeout: 15000
      }
    );
    
    logger.debug('📥 ZainCash Response:', zaincashResponse.data);
    
    if (zaincashResponse.data && zaincashResponse.data.id) {
      const transactionId = zaincashResponse.data.id;
      const paymentUrl = `${config.baseUrl}/transaction/pay?id=${transactionId}`;

      // server-owned expected amount: the webhook must match it (client-written zaincash_transactions docs are NOT trusted)
      try {
        await require('./models').AdminAction.updateOne(
          { _id: `zcexp_${transactionId}` },
          { $setOnInsert: { adminId: 'zaincash-create', type: 'zaincash_expected', Id: String(orderId), newState: { amount: amtIqd, orderId, uid: req.user ? req.user.uid : null }, timestamp: new Date() } },
          { upsert: true }
        );
      } catch (expErr) { logger.warn('[zaincash expected-amount]', expErr.message); }
      
      logger.debug('✅ Success:', { transactionId, paymentUrl });
      
      return res.json({
        success: true,
        transactionId,
        paymentUrl,
        message: 'تم إنشاء المعاملة'
      });
    } else {
      logger.error('❌ Invalid ZainCash response:', zaincashResponse.data);
      return res.status(500).json({ 
        success: false, 
        message: 'فشل إنشاء المعاملة',
        details: 'ZainCash did not return transaction ID'
      });
    }
    
  } catch (error) {
    logger.error('❌ ZainCash Error:', { message: error.message, response: error.response?.data });
    
    return res.status(500).json({ 
      success: false, 
      message: 'حدث خطأ في الخادم',
      details: 'ZainCash request failed'
    });
  }
});

// Provider-side status check (ZainCash "transaction/get"): signed with the merchant secret, which never leaves the server.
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

// Server-side top-up: verifies the transaction with ZainCash and credits the wallet atomically, exactly once.
// Amount + beneficiary come only from the server-written `zcexp_<txId>` record created by POST /create.
router.post('/verify-and-credit', limiters.financial, requireUser, async (req, res) => {
  try {
    const txId = req.body && req.body.transactionId;
    const config = await loadConfig();
    if (!config || !config.merchantId || !config.secretKey) {
      return res.status(500).json({ success: false, message: 'إعدادات زين كاش غير مكتملة' });
    }
    const { User, AdminAction, Transaction } = require('./models');
    const out = await verifyAndCredit(
      { User, AdminAction, Transaction, fetchTransaction: (id) => checkTransaction(config, id) },
      { txId, callerUid: req.user ? req.user.uid : null }
    );
    if (out.status === 403 && blocked(req, res, `zaincash verify for foreign tx=${txId}`)) return;
    return res.status(out.status).json(out.body);
  } catch (error) {
    logger.error('❌ ZainCash verify error:', error.message);
    return res.status(500).json({ success: false, message: 'حدث خطأ في الخادم' });
  }
});

router.post('/webhook', async (req, res) => {
  try {
    const config = await loadConfig();
    if (!config) {
      return res.status(500).json({ error: 'Config not loaded' });
    }
    
    const { token } = req.body;
    
    if (!token || typeof token !== 'string' || token.length > 8192) {
      return res.status(400).json({ error: 'Token required' });
    }
    
    const decoded = jwt.verify(token, config.secretKey, { algorithms: ['HS256'] });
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
