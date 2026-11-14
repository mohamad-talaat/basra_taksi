// routes/app_version_routes.js — منقول حرفياً من server.js (الأسطر 395-449) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, AppSettings, admin, requireAdmin } = ctx;

let _appVersionCache = null;

app.get('/api/app/version', async (req, res) => {
  try {
    if (!_appVersionCache) {
      const saved = await AppSettings.findOne({ _id: 'app_version' }).lean();
      if (saved?.value) _appVersionCache = saved.value;
    }
  } catch (e) { console.error(e); }

  res.json(_appVersionCache || {
    latest: '2.2.4',      
    min_required: '1.0.0', 
    message: 'يوجد تحديث جديد لتطبيق تكسي البصرة! قم بالتحديث الآن لتجربة أفضل. 🚖',
    android_url: 'https://play.google.com/store/apps/details?id=com.ns21arb',
    ios_url: 'https://apps.apple.com/app/id000000000',
  });
});



app.get('/api/app-version', async (req, res) => {
  try {
    const db = admin.firestore();
    const snap = await db.collection('app_settings').doc('app_pricing').get();
    if (snap.exists) {
      const data = snap.data();
      return res.json({
        latestAppVersion: data.latestAppVersion || '1.0.0',
        isUpdateMandatory: data.isUpdateMandatory === true,
        playStoreUrl: data.playStoreUrl || '',
        iosStoreUrl: data.iosStoreUrl || '',
      });
    }
  } catch (e) {
    console.error('⚠️ /api/app-version Firestore read failed, falling back to MongoDB:', e.message);
  }

  try {
    const settings = await AppSettings.findOne({ _id: 'app_pricing' }).lean();
    return res.json({
      latestAppVersion: settings?.latestAppVersion || '1.0.0',
      isUpdateMandatory: settings?.isUpdateMandatory === true,
      playStoreUrl: settings?.playStoreUrl || '',
      iosStoreUrl: settings?.iosStoreUrl || '',
    });
  } catch (e) {
    console.error('❌ /api/app-version MongoDB fallback failed:', e.message);
    return res.json({ latestAppVersion: '1.0.0', isUpdateMandatory: false, playStoreUrl: '', iosStoreUrl: '' });
  }
});



app.post('/api/admin/app-version', requireAdmin, async (req, res) => {
  try {
    const { latest, min_required, message } = req.body;
    if (!latest) return res.status(400).json({ error: 'latest مطلوب' });
    const value = {
      latest,
      min_required: min_required || '2.0.0',
      message: message || 'تحديث جديد متاح',
      android_url: 'https://play.google.com/store/apps/details?id=com.ns21arb',
      ios_url: 'https://apps.apple.com/app/id000000000',
    };
    await AppSettings.findOneAndUpdate(
      { _id: 'app_version' },
      { $set: { value } },
      { upsert: true }
    );
    _appVersionCache = value;
    console.log(`✅ App version updated → ${latest}`);
    res.json({ success: true, version: value });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});
};
