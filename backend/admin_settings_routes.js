const express = require('express');
const router = express.Router();
const admin = require('firebase-admin'); 
const { requireAdmin } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');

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
        
        try {
          const db = admin.firestore();
          const snap = await db.collection('app_settings').doc('app_pricing').get();
          if (snap.exists) {
            const fbData = snap.data();
            settings = await AppSettings.create(
              AppSettings.fromLegacyFormat(fbData)
            );
            console.log('🔥 تم استعادة الإعدادات من Firebase إلى MongoDB');
          } else {
            settings = await AppSettings.create({ _id: 'app_pricing' });
          }
        } catch (_) {
          settings = await AppSettings.create({ _id: 'app_pricing' });
        }
      }
      res.json(settings.toLegacyFormat());
    } catch (error) {
      console.error('❌ Settings Route Critical Error:', error);
      res.status(500).json({ error: error.message });
    }
  });

  
  router.put('/', requireAdmin, limiters.adminWrite, async (req, res) => {
    try {
      
      const nestedData = AppSettings.fromLegacyFormat(req.body);

      
      const updatedSettings = await AppSettings.findOneAndUpdate(
        { _id: 'app_pricing' },
        { $set: nestedData },
        { new: true, upsert: true } 
      );

      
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