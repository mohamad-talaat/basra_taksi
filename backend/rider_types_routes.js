const express = require('express');
const router = express.Router();
const models = require('./models');
const { requireAdmin, isAdminReq } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { keyedSettingUpsert, retryOnDupKey } = require('./lib/app_pricing');

// مفاتيح/حقول سرية لا تُقرأ من هذا المسار إلا للأدمن (كان /config/zaincash_config يعيد الـ secretKey لأي حامل للمفتاح)
const SECRET_KEY_NAME = /zaincash|secret|credential|password|privatekey/i;
const stripSecrets = (o) => {
  if (!o || typeof o !== 'object') return o;
  const c = Array.isArray(o) ? o.slice() : { ...o };
  Object.keys(c).forEach((k) => { if (SECRET_KEY_NAME.test(k)) delete c[k]; else if (c[k] && typeof c[k] === 'object') c[k] = stripSecrets(c[k]); });
  return c;
};


router.get('/', async (req, res) => {
  try {
    const settings = await models.AppSettings.findOne({ 
      $or: [{ _id: 'rider_types' }, { id: 'rider_types' }, { settingKey: 'rider_types' }] 
    }).lean();
    
    if (!settings || !settings.data) {
      return res.status(404).json({ 
        error: 'Rider types configuration not found',
        configs: [] 
      });
    }

    res.json({ 
      success: true,
      configs: settings.data.configs || []
    });
  } catch (e) {
    console.error('❌ Error fetching rider types:', e);
    res.status(500).json({ error: e.message, configs: [] });
  }
});







router.get('/config/:key', async (req, res) => {
  try {
    const { key } = req.params;
    if (!isAdminReq(req) && SECRET_KEY_NAME.test(key)) return res.status(403).json({ error: 'Forbidden' });
    const doc = await models.AppSettings.findOne({
      $or: [{ _id: key }, { id: key }, { settingKey: key }]
    }).lean();

    if (!doc) return res.status(404).json({ error: `Setting '${key}' not found`, data: null });
    const out = doc.data || doc;
    res.json({ success: true, key, data: isAdminReq(req) ? out : stripSecrets(out) });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});


router.put('/config/:key', requireAdmin, limiters.adminWrite, async (req, res) => {
  try {
    const { key } = req.params;
    const payload = req.body;

    // 1.12: `_id` صريح عند الإنشاء (default الـ schema = 'app_pricing' كان يسبب E11000)
    const up = keyedSettingUpsert(key, {
      id: key,
      settingKey: key,
      data: payload.data || payload,
      updatedAt: new Date()
    }, ['settingKey']);
    const doc = await retryOnDupKey(() => models.AppSettings.findOneAndUpdate(up.filter, up.update, up.options));

    console.log(`✅ app_settings[${key}] saved`);
    res.json({ success: true, key, data: doc.data });
  } catch (e) {
    console.error(`❌ Setting save error [${key}]:`, e.message);
    res.status(500).json({ error: e.message });
  }
});

module.exports = router;
