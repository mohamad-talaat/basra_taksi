const express = require('express');
const router = express.Router();
const admin = require('firebase-admin'); 
const { requireAdmin } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { getOrCreatePricing, upsertPricing } = require('./lib/app_pricing');

module.exports = (AppSettings, redisManager) => {
  
  
  async function syncToFirebase(legacyData) {
    try {
      const db = admin.firestore();
      await db.collection('app_settings').doc('app_pricing').set(
        { ...legacyData, lastUpdated: new Date().toISOString() },
        { merge: true }
      );
      console.log('🔥 تم sync الإعدادات إلى Firebase (app_settings/app_pricing) بنجاح');
    } catch (err) {
      console.error('⚠️ Firebase sync فشل (MongoDB محفوظ):', err.message);
      
    }
  }
  
  
  router.get('/', async (req, res) => {
    try {
      let settings = await AppSettings.findById('app_pricing');
      if (!settings) {
        // 1.12: إنشاء ذري (لا E11000 عند تزامن أكثر من طلب أول مرة)؛ seed من Firebase فقط لو متاح
        let seed = null;
        try {
          const snap = await admin.firestore().collection('app_settings').doc('app_pricing').get();
          if (snap.exists) seed = AppSettings.fromLegacyFormat(snap.data());
        } catch (fbErr) {
          console.warn('⚠️ Firebase restore skipped:', fbErr.message);
        }
        settings = await getOrCreatePricing(AppSettings, { seed });
        if (seed) console.log('🔥 تم استعادة الإعدادات من Firebase إلى MongoDB');
      }
      res.json(settings.toLegacyFormat());
    } catch (error) {
      console.error('❌ Settings Route Critical Error:', error);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  
  router.put('/', requireAdmin, limiters.adminWrite, async (req, res) => {
    try {
      
      const nestedData = AppSettings.fromLegacyFormat(req.body);

      
      const updatedSettings = await upsertPricing(AppSettings, nestedData);

      
      if (redisManager && redisManager.client) {
        await redisManager.client.del('app_settings').catch(() => {});
      }

      
      const legacyResult = updatedSettings.toLegacyFormat();
      await syncToFirebase(legacyResult);

      console.log('✅ تم حفظ التسعيرة في MongoDB + Firebase');
      res.json({ success: true, settings: legacyResult });
    } catch (error) {
      console.error('❌ Settings Update Error:', error);
      res.status(400).json({ error: error.message });
    }
  });

  return router;
};