// routes/upload_routes.js — منقول حرفياً من server.js (الأسطر 473-494) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { multer, fs, app, requireUser, limiters, sharp } = ctx;

const storage = multer.diskStorage({
  destination: async (req, file, cb) => {
    const dir = 'uploads/images';
    await fs.mkdir(dir, { recursive: true });
    cb(null, dir);
  },
  filename: (req, file, cb) => {
    const uniqueName = `${Date.now()}-${Math.random().toString(36).substr(2, 9)}.jpg`;   // امتداد ثابت (لا امتدادات من العميل)
    cb(null, uniqueName);
  }
});

const upload = multer({
  storage,
  limits: { fileSize: 5 * 1024 * 1024 },
  fileFilter: (req, file, cb) => {
    if (/^image\/(jpeg|jpg|png|webp)$/i.test(file.mimetype || '')) cb(null, true);
    else cb(new Error('Images only'));
  }
});

app.post('/api/upload', requireUser, limiters.upload, upload.single('image'), async (req, res) => {
  try {
    if (!req.file) return res.status(400).json({ error: 'No file' });
    
    const optimizedPath = `uploads/images/opt-${req.file.filename}`;
    await sharp(req.file.path)
      .resize(800, 800, { fit: 'inside', withoutEnlargement: true })
      .jpeg({ quality: 85 })
      .toFile(optimizedPath);
      
    await fs.unlink(req.file.path);
    res.json({ success: true, url: `/${optimizedPath}` });
  } catch (error) {
    res.status(500).json({ error: 'Upload failed' });
  }
});
};
