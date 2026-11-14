const express = require('express');
const router = express.Router();
const { limiters } = require('./middleware/http_hardening');
const { requireAdmin } = require('./middleware/auth_middleware');
const G = require('./middleware/upload_guard');

/**
 * 📸 رفع صور base64 من لوحة التحكم (أنواع الركوب...) — كان بلا أي حماية + Path Traversal (folder/fileName).
 * نفس المسار والحقول والرد: { success, url, fileName, folder }
 */
router.post('/upload/image', limiters.upload, requireAdmin, async (req, res) => {
  try {
    const { image, fileName, folder } = req.body || {};
    const r = await G.saveBase64Image({ image, fileName, folder });
    const baseUrl = process.env.BASE_URL || 'http://5.9.160.113:3000';
    res.json({ success: true, url: `${baseUrl}/uploads/${r.folder}/${r.fileName}`, fileName: r.fileName, folder: r.folder });
  } catch (e) {
    if (e instanceof G.UploadError) return res.status(e.status).json({ error: e.message });
    console.error('❌ Image upload error:', e.message);
    res.status(500).json({ error: 'Failed to upload image' });
  }
});

module.exports = router;
