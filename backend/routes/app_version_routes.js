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



// Mongo (AppSettings) is the source of truth the admin dashboard writes to; Firestore is only a
// best-effort mirror. Read Mongo first (stale/hanging Firestore must never hide a mandatory update),
// fall back to Firestore with a hard timeout, then to safe defaults. Public route: no JWT needed
// (old installs must be able to learn about a mandatory update under AUTH_MODE=enforce).
const _withTimeout = (p, ms) => Promise.race([
  p,
  new Promise((_, rej) => setTimeout(() => rej(new Error(`timeout ${ms}ms`)), ms)),
]);
const _versionPayload = (d) => ({
  latestAppVersion: d.latestAppVersion || '1.0.0',
  isUpdateMandatory: d.isUpdateMandatory === true,
  playStoreUrl: d.playStoreUrl || '',
  iosStoreUrl: d.iosStoreUrl || '',
});

app.get('/api/app-version', async (req, res) => {
  res.set('Cache-Control', 'no-store');
  try {
    const settings = await _withTimeout(AppSettings.findOne({ _id: 'app_pricing' }).lean(), 4000);
    if (settings) return res.json(_versionPayload(settings));
  } catch (e) {
    console.error('⚠️ /api/app-version MongoDB read failed, falling back to Firestore:', e.message);
  }

  try {
    const snap = await _withTimeout(admin.firestore().collection('app_settings').doc('app_pricing').get(), 3000);
    if (snap.exists) return res.json(_versionPayload(snap.data()));
  } catch (e) {
    console.error('❌ /api/app-version Firestore fallback failed:', e.message);
  }
  return res.json(_versionPayload({}));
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
