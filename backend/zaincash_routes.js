const express = require('express');
const router = express.Router();
const crypto = require('crypto');
const axios = require('axios');
const jwt = require('jsonwebtoken');
const { limiters } = require('./middleware/http_hardening');
const { requireUser, blocked } = require('./middleware/auth_middleware');

const loadConfig = async () => {
  try {
    const db = require('./models').mongoose.connection.db;
    const settings = await db.collection('app_settings').findOne({ settingKey: 'zaincash_config' });
    
    let config = null;
    
    if (settings) {
      config = settings.data || settings;
      console.log('✅ ZainCash config from MongoDB');
    } else {
      console.warn('⚠️ Using ENV fallback');
      config = {
        baseUrl: process.env.ZAINCASH_BASE_URL || 'https://test.zaincash.iq',
        merchantId: process.env.ZAINCASH_MERCHANT_ID,
        secretKey: process.env.ZAINCASH_SECRET_KEY,
        msisdn: process.env.ZAINCASH_MSISDN
      };
    }
    
    if (!config.merchantId || !config.secretKey) {
      console.error('❌ ZainCash config incomplete!');
    }
    
    return config;
  } catch (error) {
    console.error('❌ Config load error:', error.message);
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
    console.error('❌ JWT error:', error);
    throw error;
  }
};

router.post('/create', limiters.financial, requireUser, async (req, res) => {
  console.log('🔥 ZainCash /create', { amount: req.body && req.body.amount, orderId: req.body && req.body.orderId });

  try {
    const config = await loadConfig();
    
    if (!config) {
      console.error('❌ Config is null');
      return res.status(500).json({ 
        success: false, 
        message: 'فشل تحميل الإعدادات',
        details: 'Config loading failed'
      });
    }
    
    const { amount, orderId, serviceType, redirectUrl, userId } = req.body;
    
    console.log('📦 Parsed data:', { amount, orderId, serviceType, redirectUrl, userId });
    
    const amt = Number(amount);
    if (!Number.isFinite(amt) || amt < 250 || amt > 5000000 || typeof orderId !== 'string' || orderId.length > 128 ||
        typeof redirectUrl !== 'string' || redirectUrl.length > 500 || typeof serviceType !== 'string' || serviceType.length > 100) {
      return res.status(400).json({ success: false, message: 'بيانات غير صالحة' });
    }
    if (req.user && userId && String(userId) !== req.user.uid && blocked(req, res, `zaincash create for foreign userId=${userId}`)) return;
    if (!amount || !orderId || !serviceType || !redirectUrl) {
      console.error('❌ Missing fields:', { amount, orderId, serviceType, redirectUrl });
      return res.status(400).json({ 
        success: false, 
        message: 'بيانات ناقصة',
        details: 'Required: amount, orderId, serviceType, redirectUrl'
      });
    }
    
    if (!config.merchantId || !config.secretKey) {
      console.error('❌ Config incomplete:', {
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
    
    console.log('🔐 Creating JWT with:', {
      amount,
      orderId,
      serviceType,
      msisdn: config.msisdn,
      baseUrl: config.baseUrl
    });
    
    const token = createJWT(config, amount, orderId, serviceType, redirectUrl);
    console.log(`✅ JWT created for: ${orderId}`);
    
    console.log('🌐 Calling ZainCash API:', `${config.baseUrl}/transaction/init`);
    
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
    
    console.log('📥 ZainCash Response:', zaincashResponse.data);
    
    if (zaincashResponse.data && zaincashResponse.data.id) {
      const transactionId = zaincashResponse.data.id;
      const paymentUrl = `${config.baseUrl}/transaction/pay?id=${transactionId}`;
      
      console.log('✅ Success:', { transactionId, paymentUrl });
      
      return res.json({
        success: true,
        transactionId,
        paymentUrl,
        message: 'تم إنشاء المعاملة'
      });
    } else {
      console.error('❌ Invalid ZainCash response:', zaincashResponse.data);
      return res.status(500).json({ 
        success: false, 
        message: 'فشل إنشاء المعاملة',
        details: 'ZainCash did not return transaction ID'
      });
    }
    
  } catch (error) {
    console.error('❌ ZainCash Error:', { message: error.message, response: error.response?.data });
    
    return res.status(500).json({ 
      success: false, 
      message: 'حدث خطأ في الخادم',
      details: 'ZainCash request failed'
    });
  }
});

router.post('/webhook', async (req, res) => {
  try {
    const config = await loadConfig();
    if (!config) {
      return res.status(500).json({ error: 'Config not loaded' });
    }
    
    const { token } = req.body;
    
    if (!token) {
      return res.status(400).json({ error: 'Token required' });
    }
    
    const decoded = jwt.verify(token, config.secretKey);
    
    console.log('✅ Webhook:', decoded);
    try {
      await require('./models').AdminAction.create({
        _id: `zcwh_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`, adminId: 'zaincash-webhook',
        type: 'zaincash_webhook_verified', Id: String(decoded.orderid || decoded.orderId || ''),
        newState: { status: decoded.status, id: decoded.id, amount: decoded.amount }, timestamp: new Date(),
      });
    } catch (e) { console.warn('[zaincash webhook audit]', e.message); }
    
    res.json({ success: true, data: decoded });
  } catch (error) {
    console.error('❌ Webhook error:', error);
    res.status(400).json({ error: 'Invalid token' });
  }
});

module.exports = router;
