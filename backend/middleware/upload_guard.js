'use strict';
/**
 * middleware/upload_guard.js — رفع الصور بأمان
 *  • الامتدادات المسموحة فقط: jpg / jpeg / png / webp  (لا gif ولا svg ولا html)
 *  • أسماء الملفات عشوائية (UUID) → لا تخمين ولا استبدال لملف موجود
 *  • منع Path Traversal: أي مسار يُحسم بـ path.resolve ويجب أن يبقى داخل مجلد uploads
 *  • الحد الأقصى 5MB، والتحقق من أن المحتوى صورة فعلاً (sharp metadata) وليس مجرد امتداد
 */
const path = require('path');
const crypto = require('crypto');
const multer = require('multer');
const sharp = require('sharp');
const fsp = require('fs').promises;

const UPLOADS_ROOT = path.resolve(__dirname, '..', 'uploads');
const ALLOWED_EXT = new Set(['.jpg', '.jpeg', '.png', '.webp']);
const ALLOWED_FORMATS = new Set(['jpeg', 'png', 'webp']);
const MAX_BYTES = 5 * 1024 * 1024;
const SEGMENT_RE = /^[A-Za-z0-9_-]{1,40}$/;

class UploadError extends Error {
  constructor(msg, status = 400) { super(msg); this.status = status; }
}

/** اسم مجلد آمن (حرف/رقم/_/- فقط) وإلا fallback */
function safeSegment(v, fallback = 'general') {
  return typeof v === 'string' && SEGMENT_RE.test(v) ? v : fallback;
}

/** يمنع الخروج من uploads مهما كانت المدخلات */
function resolveInside(...parts) {
  const full = path.resolve(UPLOADS_ROOT, ...parts);
  if (full !== UPLOADS_ROOT && !full.startsWith(UPLOADS_ROOT + path.sep)) {
    throw new UploadError('Invalid path', 400);
  }
  return full;
}

/** الامتداد المسموح من اسم الملف أو null */
function allowedExt(name) {
  const ext = path.extname(String(name || '')).toLowerCase();
  return ALLOWED_EXT.has(ext) ? ext : null;
}

/** اسم ملف عشوائي: <prefix>_<uuid><ext> */
function randomName(prefix, ext) {
  return `${safeSegment(prefix, 'file')}_${crypto.randomUUID()}${ext}`;
}

/** multer: تخزين على القرص بأسماء UUID داخل مجلد يحدده folderFor(req) */
function makeDiskUpload({ folderFor, prefixFor }) {
  return multer({
    storage: multer.diskStorage({
      destination: async (req, file, cb) => {
        try {
          const dir = resolveInside(safeSegment(folderFor(req), 'documents'));
          await fsp.mkdir(dir, { recursive: true });
          cb(null, dir);
        } catch (e) { cb(e); }
      },
      filename: (req, file, cb) => {
        const ext = allowedExt(file.originalname) || '.jpg';
        cb(null, randomName(prefixFor ? prefixFor(req) : 'img', ext));
      },
    }),
    fileFilter: (req, file, cb) => {
      const okMime = /^(image\/(jpeg|jpg|png|webp)|application\/octet-stream)$/i.test(file.mimetype || ''); // المحتوى يُتحقق منه لاحقاً بـ sharp
      if (allowedExt(file.originalname) && okMime) return cb(null, true);
      return cb(new UploadError('Invalid image format (jpg, jpeg, png, webp only)'));
    },
    limits: { fileSize: MAX_BYTES, files: 1 },
  });
}

/** يتأكد أن الملف المرفوع صورة حقيقية؛ يحذفه إن لم يكن */
async function assertRealImage(filePath) {
  try {
    const meta = await sharp(filePath).metadata();
    if (!ALLOWED_FORMATS.has(meta.format)) throw new Error('bad format');
  } catch (_) {
    await fsp.unlink(filePath).catch(() => {});
    throw new UploadError('File is not a valid image');
  }
}

/** حفظ صورة base64 (لوحة التحكم) — يعيد { folder, fileName, filePath } */
async function saveBase64Image({ image, fileName, folder, width = 1024 }) {
  if (typeof image !== 'string' || typeof fileName !== 'string') throw new UploadError('Image and fileName required');
  const b64 = image.replace(/^data:image\/\w+;base64,/, '');
  if (b64.length > MAX_BYTES * 1.4) throw new UploadError('Image too large (max 5MB)', 413);
  const buffer = Buffer.from(b64, 'base64');
  if (!buffer.length || buffer.length > MAX_BYTES) throw new UploadError('Invalid or too large image', 413);

  const ext = allowedExt(fileName);
  if (!ext) throw new UploadError('Invalid file extension (jpg, jpeg, png, webp only)');
  const safeFolder = safeSegment(folder, 'general');
  const base = safeSegment(path.basename(fileName, path.extname(fileName)).slice(0, 40), 'img');

  const meta = await sharp(buffer).metadata().catch(() => null);
  if (!meta || !ALLOWED_FORMATS.has(meta.format)) throw new UploadError('File is not a valid image');

  const dir = resolveInside(safeFolder);
  await fsp.mkdir(dir, { recursive: true });
  const finalName = randomName(base, ext);
  const filePath = resolveInside(safeFolder, finalName);
  await sharp(buffer).resize(width, width, { fit: 'inside', withoutEnlargement: true }).jpeg({ quality: 85 }).toFile(filePath);
  return { folder: safeFolder, fileName: finalName, filePath };
}

/** معالج أخطاء multer/UploadError بنفس شكل الرد القديم { error } */
function uploadErrorHandler(err, req, res, next) {
  if (!err) return next();
  const status = err.status || (err.code === 'LIMIT_FILE_SIZE' ? 413 : 400);
  return res.status(status).json({ error: err.message || 'Upload failed' });
}

module.exports = {
  UPLOADS_ROOT, UploadError, safeSegment, resolveInside, allowedExt, randomName,
  makeDiskUpload, assertRealImage, saveBase64Image, uploadErrorHandler,
};
