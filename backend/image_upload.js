const express = require('express');
const router = express.Router();
const path = require('path');
const sharp = require('sharp');
const fs = require('fs').promises;
const { limiters, validateApiKey, timingSafeEqualStr } = require('./middleware/http_hardening');
const { requireSelfOrAdmin, requireUser, blocked } = require('./middleware/auth_middleware');
const G = require('./middleware/upload_guard');

// المفتاح الثابت المكتوب في الكود حُذف — يُقارن بـ API_SECRET من .env (نفس القيمة الحالية) بمقارنة آمنة زمنياً
const keyGuard = (req, res, next) => {
  if (req.admin || req.adminCompat) return next();
  const k = String(req.headers['x-api-key'] || '');
  if (process.env.API_SECRET && timingSafeEqualStr(k, process.env.API_SECRET)) return next();
  return res.status(401).json({ error: 'Unauthorized' });
};

const FOLDERS = {
  profile: 'profiles', vehicle: 'vehicles',
  nationalIdFront: 'driver_docs', nationalIdBack: 'driver_docs',
  drivingLicenseFront: 'driver_docs', drivingLicenseBack: 'driver_docs',
  vehicleRegFront: 'driver_docs', vehicleRegBack: 'driver_docs',
  ownershipDocument: 'driver_docs', driver_documents_iraq: 'driver_docs',
};
const typeOf = (req) => req.query.type || (req.body && req.body.type) || 'document';
const userIdOf = (req) => G.safeSegment(String(req.query.userId || (req.body && req.body.userId) || ''), 'unknown');

const upload = G.makeDiskUpload({
  folderFor: (req) => FOLDERS[typeOf(req)] || 'documents',
  prefixFor: (req) => userIdOf(req),
}).single('image');

const baseUrl = () => process.env.BASE_URL || 'http://5.9.160.113:3000';
const claimedUid = (req) => String(req.query.userId || (req.body && req.body.userId) || '');

// رفع صورة (multipart) — نفس المسار/الحقول/الرد
router.post('/upload', limiters.upload, keyGuard, requireUser, (req, res) => {
  upload(req, res, async (err) => {
    if (err) return G.uploadErrorHandler(err, req, res, () => {});
    if (!req.file) return res.status(400).json({ error: 'No file uploaded' });
    // الملكية تُفحص بعد multer (حقل userId قد يكون داخل الـ multipart)
    if (req.user && !req.admin && claimedUid(req) && claimedUid(req) !== req.user.uid &&
        blocked(req, res, `upload for foreign userId=${claimedUid(req)}`)) {
      await fs.unlink(req.file.path).catch(() => {});
      return;
    }
    if (!claimedUid(req)) {
      await fs.unlink(req.file.path).catch(() => {});
      return res.status(400).json({ error: 'userId required' });
    }
    try {
      await G.assertRealImage(req.file.path);
      const width = typeOf(req) === 'profile' ? 512 : 1024;
      await sharp(req.file.path).resize(width, width, { fit: 'inside', withoutEnlargement: true })
        .jpeg({ quality: 85 }).toFile(req.file.path + '.opt');
      await fs.rename(req.file.path + '.opt', req.file.path);
    } catch (e) {
      if (e instanceof G.UploadError) return res.status(e.status).json({ error: e.message });
      console.error('⚠️ Image optimization failed:', e.message);
    }
    const subfolder = path.basename(req.file.destination);
    const url = `${baseUrl()}/uploads/${subfolder}/${req.file.filename}`;
    console.log(`✅ Image uploaded: ${url}`);
    res.json({ url, filename: req.file.filename, type: subfolder, size: req.file.size });
  });
});

// رفع base64 — نفس الحقول: image, fileName, folder, userId
router.post('/upload/base64', limiters.upload, keyGuard, requireUser, async (req, res) => {
  try {
    const { image, fileName, folder } = req.body || {};
    const r = await G.saveBase64Image({ image, fileName, folder });
    res.json({ success: true, url: `${baseUrl()}/uploads/${r.folder}/${r.fileName}`, fileName: r.fileName, folder: r.folder });
  } catch (e) {
    if (e instanceof G.UploadError) return res.status(e.status).json({ error: e.message });
    console.error('❌ Base64 upload error:', e.message);
    res.status(500).json({ error: 'Failed to upload image' });
  }
});

// حذف صورة: يُحذف الملف الذي يخص صاحبه فقط (الاسم يبدأ بـ userId) أو الأدمن
router.post('/delete', limiters.destructive, keyGuard, requireUser, async (req, res) => {
  try {
    const { url } = req.body || {};
    if (typeof url !== 'string' || !url) return res.status(400).json({ error: 'URL required' });
    const filename = path.basename(url.split('?')[0]);
    if (!/^[A-Za-z0-9._-]{1,200}$/.test(filename) || !G.allowedExt(filename)) return res.status(400).json({ error: 'Invalid file name' });
    if (req.user && !req.admin && !filename.startsWith(`${req.user.uid}_`)) return res.status(403).json({ error: 'Forbidden' });

    for (const sub of await fs.readdir(G.UPLOADS_ROOT)) {
      const fp = G.resolveInside(sub, filename);
      try { await fs.unlink(fp); console.log(`🗑️ Deleted: ${fp}`); return res.json({ success: true }); } catch (_) { /* التالي */ }
    }
    res.status(404).json({ error: 'File not found' });
  } catch (e) {
    res.status(500).json({ error: 'Failed to delete image' });
  }
});

router.get('/list/:userId', keyGuard, requireSelfOrAdmin('userId'), async (req, res) => {
  try {
    const uid = G.safeSegment(req.params.userId, '');
    if (!uid) return res.json({ images: [] });
    const images = [];
    for (const sub of await fs.readdir(G.UPLOADS_ROOT)) {
      const dir = G.resolveInside(sub);
      let files = []; try { files = await fs.readdir(dir); } catch (_) { continue; }
      for (const file of files) {
        if (file.startsWith(`${uid}_`)) images.push({ url: `${baseUrl()}/uploads/${sub}/${file}`, filename: file, type: sub });
      }
    }
    res.json({ images });
  } catch (e) {
    res.status(500).json({ error: 'Failed to list images' });
  }
});

module.exports = router;
