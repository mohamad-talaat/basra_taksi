const express = require('express');
const mongoose = require('mongoose');
const admin = require('firebase-admin');
const { requireAdmin, requireUser, requireSelfOrAdmin, isAdminReq, blocked } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { safeSegment } = require('./middleware/upload_guard');
const SAFE_FILE = /^[A-Za-z0-9._-]{1,200}$/;   // لا مسارات، لا %2F مفكوكة

module.exports = (models) => {
  const app = express.Router();

  // جلب إحصائيات لوحة التحكم
  app.get('/api/stats', requireAdmin, limiters.bulkRead, async (req, res) => {
    try {
      const [totalUsers, totalDrivers, totalTrips, revenueData] = await Promise.all([
        models.User.countDocuments({ userType: { $ne: 'driver' } }),
        models.User.countDocuments({ userType: 'driver' }),
        models.Trip.countDocuments({ status: 'completed' }),
        models.Trip.aggregate([
          { $match: { status: 'completed', fare: { $exists: true } } },
          { $group: { _id: null, total: { $sum: '$fare' } } }
        ])
      ]);

      res.json({
        totalUsers,
        totalDrivers,
        totalTrips,
        totalRevenue: revenueData[0]?.total || 0
      });
    } catch (e) {
      console.error('❌ Stats error:', e);
      res.status(500).json({ error: 'Failed to fetch stats' });
    }
  });

  // جلب إشعارات الرحلات للسائق
  app.get('/api/drivers/:driverId/trip-notifications', requireSelfOrAdmin('driverId'), async (req, res) => {
    try {
      const { driverId } = req.params;

      const notifications = await mongoose.connection.db
        .collection('trip_notifications')
        .find({
          driverId,
          read: false,
          declined: { $ne: true },
          cancelled: { $ne: true },
        })
        .sort({ createdAt: -1 })
        .limit(10)
        .toArray();

      res.json({ success: true, notifications });
    } catch (error) {
      console.error('❌ Error fetching notifications:', error);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // إرسال إشعار تحديث حالة الحساب (قبول/تعليق/حظر)
  app.post('/api/notify/account-status', limiters.broadcast, requireUser, async (req, res) => {
    try {
      const { userId, status, reason } = req.body;
      if (!userId || !status) {
        return res.status(400).json({ error: 'userId and status are required' });
      }
      if (typeof userId !== 'string' || typeof status !== 'string') return res.status(400).json({ error: 'invalid types' });
      // إشعارات حالة الحساب: الأدمن لأي مستخدم، والمستخدم لنفسه فقط (يمنع إشعارات حظر/رفض مزيفة للغير)
      if (!isAdminReq(req) && req.user && req.user.uid !== userId && blocked(req, res, `account-status for ${userId}`)) return;

      const messages = {
        approved: { title: '✅ تم قبول حسابك', body: 'تهانينا! تم الموافقة على حسابك يمكنك الآن بدء العمل.' },
        rejected: { title: '❌ تم رفض حسابك', body: reason ? `سبب الرفض: ${reason}` : 'تم رفض طلب تسجيلك. تواصل مع الدعم للمزيد.' },
        suspended: { title: '⚠️ تم تعليق حسابك', body: reason ? `السبب: ${reason}` : 'تم تعليق حسابك مؤقتاً.' },
        banned: { title: '🚫 تم حظر حسابك', body: reason ? `السبب: ${reason}` : 'تم حظر حسابك.' },
      };

      const msg = messages[status] || { title: 'تحديث حالة الحساب', body: 'تم تحديث حالة حسابك.' };

      const notificationService = require('./notifications_master');
      const result = await notificationService.sendToUser(
        userId,
        { title: msg.title, body: msg.body },
        { type: 'account_status', status, action: 'open_profile' }
      );

      console.log(`🔔 Account status notification [${status}] → ${userId}:`, result);
      res.json({ success: true, result });
    } catch (error) {
      console.error('❌ Error sending account status notification:', error);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // إرسال إشعار جماعي لجميع المستخدمين أو السائقين
  app.post('/api/notify/broadcast', requireAdmin, limiters.broadcast, async (req, res) => {
    try {
      const { title, body, target, userId, userType } = req.body;
      if (!title || !body || !target) {
        return res.status(400).json({ error: 'title, body, target are required' });
      }

      const notificationService = require('./notifications_master');
      let result;

      if (target === 'user' && userId) {
        result = await notificationService.sendToUser(
          userId,
          { title, body },
          { type: 'admin_notification', action: 'open_notification' }
        );
      } else {
        const query = {};
        if (target === 'drivers') query.userType = 'driver';
        else if (target === 'riders') query.userType = { $ne: 'driver' };

        const users = await models.User.find(query).select('fcmToken uid').lean();
        const tokens = users.map(u => u.fcmToken).filter(Boolean);

        if (tokens.length > 0) {
          const chunks = [];
          for (let i = 0; i < tokens.length; i += 500) chunks.push(tokens.slice(i, i + 500));

          let totalSent = 0;
          for (const chunk of chunks) {
            const resp = await admin.messaging().sendEachForMulticast({
              tokens: chunk,
              notification: { title, body },
              data: { type: 'admin_notification', action: 'open_notification' },
              android: { priority: 'high', notification: { channelId: 'taksi_notifications', sound: 'default' } },
            });
            totalSent += resp.successCount;
          }

          if (global.io) {
            users.forEach(u => {
              if (u.uid) global.io.to(`user:${u.uid}`).emit('notification', { title, body, type: 'admin_notification' });
            });
          }
          result = { success: true, sent: totalSent, total: tokens.length };
        } else {
          result = { success: false, reason: 'NO_TOKENS' };
        }
      }

      res.json({ success: true, result });
    } catch (error) {
      console.error('❌ Broadcast error:', error);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // إدارة رفع فيديو الملصق الاعلاني
  const multer = require('multer');
  const path = require('path');
  const fs = require('fs');

  const storage = multer.diskStorage({
    destination: (req, file, cb) => {
      const dir = path.join(__dirname, 'uploads', 'sticker_videos');
      if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
      cb(null, dir);
    },
    filename: (req, file, cb) => {
      const okExt = ['.mp4', '.mov', '.webm', '.3gp', '.m4v'];
      const e = path.extname(file.originalname).toLowerCase();
      const ext = okExt.includes(e) ? e : '.mp4';
      cb(null, `sticker_${safeSegment(String(req.params.driverId), 'driver')}_${Date.now()}_${require('crypto').randomUUID().slice(0, 8)}${ext}`);
    },
  });

  const upload = multer({
    storage,
    fileFilter: (req, file, cb) => (/^(video\/|application\/octet-stream)/i.test(file.mimetype || '') ? cb(null, true) : cb(new Error('Only video files are allowed'))),
    limits: { fileSize: 50 * 1024 * 1024, files: 1 }, 
  }).single('video');

  app.post('/api/drivers/:driverId/sticker-upload-video', limiters.upload, requireSelfOrAdmin('driverId'), (req, res) => {
    upload(req, res, (err) => {
      if (err) {
        console.error("❌ Multer Error:", err.message);
        return res.status(400).json({ success: false, error: err.message });
      }
      if (!req.file) return res.status(400).json({ success: false, error: 'لم يتم إرسال فيديو' });

      // تجميع الرابط بشكل معقم وسليم
      const baseUrl = process.env.BASE_URL || `${req.protocol}://${req.get('host')}`;
      const videoUrl = `${baseUrl}/uploads/sticker_videos/${req.file.filename}`;

      res.status(200).json({ success: true, videoUrl });
    });
  });

  // عرض فيديو الملصق الاعلاني (Streaming)
  app.get('/uploads/sticker_videos/:filename', (req, res) => {
    // منع Path Traversal (كان ..%2F..%2F.env يقرأ ملفات خارج uploads)
    if (!SAFE_FILE.test(req.params.filename)) return res.status(400).send('Invalid file');
    const dir = path.resolve(__dirname, 'uploads', 'sticker_videos');
    const filePath = path.resolve(dir, req.params.filename);
    if (!filePath.startsWith(dir + path.sep)) return res.status(400).send('Invalid file');
    
    if (!fs.existsSync(filePath)) return res.status(404).send('File not found');

    const stat = fs.statSync(filePath);
    const fileSize = stat.size;
    const range = req.headers.range;

    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Content-Type', 'video/mp4');
    res.setHeader('Accept-Ranges', 'bytes');

    if (range) {
      const parts = range.replace(/bytes=/, "").split("-");
      const start = parseInt(parts[0], 10);
      const end = parts[1] ? parseInt(parts[1], 10) : fileSize - 1;
      const chunksize = (end - start) + 1;
      const file = fs.createReadStream(filePath, {start, end});
      res.writeHead(206, {
        'Content-Range': `bytes ${start}-${end}/${fileSize}`,
        'Content-Length': chunksize,
      });
      file.pipe(res);
    } else {
      res.writeHead(200, { 'Content-Length': fileSize });
      fs.createReadStream(filePath).pipe(res);
    }
  });

  // مشغل الفيديو الداخلي لإثبات الملصق
  app.get('/video-player', (req, res) => {
    const file = req.query.file || '';
    if (typeof file !== 'string' || !SAFE_FILE.test(file)) {
      return res.status(400).send('Invalid file');
    }
    const videoUrl = `/uploads/sticker_videos/${file}`;
    const baseUrl = process.env.BASE_URL || `http://${req.headers.host}`;
    res.setHeader('Content-Type', 'text/html; charset=utf-8');
    res.send(`<!DOCTYPE html>
<html dir="rtl" lang="ar">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>مراجعة فيديو الملصق</title>
  <style>
    * { margin:0; padding:0; box-sizing:border-box; }
    body { background:#111; display:flex; flex-direction:column; align-items:center; justify-content:center; min-height:100vh; font-family:Arial; color:#fff; }
    h3 { margin-bottom:16px; color:#aaa; font-size:14px; }
    video { max-width:960px; width:100%; border-radius:12px; box-shadow:0 8px 32px rgba(0,0,0,.6); }
    .info { margin-top:12px; color:#666; font-size:12px; }
  </style>
</head>
<body>
  <h3>🎥 فيديو إثبات الملصق</h3>
  <video src="${videoUrl}" controls autoplay playsinline></video>
  <p class="info">${file}</p>
</body>
</html>`);
  });

  console.log('✅ Additional API endpoints loaded (with trips + admin notifications)');

  // إرسال طلب الملصق بانتظار الموافقة
  app.post('/api/drivers/:driverId/sticker-submit', requireSelfOrAdmin('driverId'), async (req, res) => {
    try {
      const { driverId } = req.params;
      const { imageUrl } = req.body;
      if (!imageUrl) return res.status(400).json({ error: 'imageUrl مطلوبة' });
      if (typeof imageUrl !== 'string' || imageUrl.length > 500) return res.status(400).json({ error: 'imageUrl غير صالحة' });
      // http(s) فقط (يمنع javascript:/data: في المشغّل الذي تفتحه لوحة الأدمن)
      if (!/^https?:\/\/[^\s]+$/i.test(imageUrl)) return res.status(400).json({ error: 'imageUrl غير صالحة' });

      await models.User.findOneAndUpdate(
        { uid: driverId },
        {
          stickerStatus: 'pending',
          stickerImageUrl: imageUrl,
          stickerSubmittedAt: new Date(),
          stickerRejectionReason: null,
        }
      );

      if (global.io) global.io.to('admins').emit('sticker_request', { driverId, imageUrl });

      res.json({ success: true, message: 'تم إرسال الصورة بنجاح، بانتظار مراجعة الإدارة' });
    } catch (e) {
      console.error('❌ sticker-submit:', e);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // جلب حالة الملصق الإعلاني للسائق
  app.get('/api/drivers/:driverId/sticker-status', requireSelfOrAdmin('driverId'), async (req, res) => {
    try {
      const { driverId } = req.params;
      const driver = await models.User.findOne({ uid: driverId })
        .select('stickerStatus stickerImageUrl stickerSubmittedAt stickerApprovedAt stickerRejectionReason isCommissionExempt commissionExemptUntil')
        .lean();

      if (!driver) return res.status(404).json({ error: 'السائق غير موجود' });

      const now = new Date();
      const isActiveExempt = driver.isCommissionExempt &&
        (!driver.commissionExemptUntil || new Date(driver.commissionExemptUntil) > now);

      res.json({
        success: true,
        stickerStatus: driver.stickerStatus || 'none',
        stickerImageUrl: driver.stickerImageUrl,
        stickerSubmittedAt: driver.stickerSubmittedAt,
        stickerApprovedAt: driver.stickerApprovedAt,
        stickerRejectionReason: driver.stickerRejectionReason,
        isCommissionExempt: isActiveExempt,
        commissionExemptUntil: driver.commissionExemptUntil,
      });
    } catch (e) {
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // تفعيل الإعفاء من العمولة أو الرفض
  app.patch('/api/users/:uid/commission-exempt', requireAdmin, limiters.adminWrite, async (req, res) => {
    try {
      const { uid } = req.params;
      const { action, months = 6, rejectionReason, adminId } = req.body;

      let update = {};
      let notifTitle = '', notifBody = '';

      if (action === 'approve') {
        const exemptUntil = new Date();
        exemptUntil.setMonth(exemptUntil.getMonth() + 1); 
        update = {
          isCommissionExempt: true,
          commissionExemptUntil: exemptUntil,
          stickerStatus: 'approved',
          stickerApprovedAt: new Date(),
          stickerApprovedBy: (req.admin && req.admin.email) || adminId || 'admin',
          stickerRejectionReason: null,
        };
        notifTitle = '🎉 تم تفعيل الإعفاء من العمولة';
        notifBody = `مبروك! ستُعفى من العمولة لمدة شهر كامل حتى ${exemptUntil.toLocaleDateString('ar-IQ')}`;
      } else if (action === 'reject') {
        update = {
          stickerStatus: 'rejected',
          isCommissionExempt: false,
          stickerRejectionReason: rejectionReason || 'الصورة غير واضحة',
        };
        notifTitle = '❌ تم رفض طلب الملصق';
        notifBody = rejectionReason || 'الفيديو غير مقبول — يرجى إعادة التصوير';
      } else if (action === 'revoke') {
        update = {
          isCommissionExempt: false,
          commissionExemptUntil: null,
          stickerStatus: 'none',
        };
        notifTitle = '⚠️ انتهى الإعفاء من العمولة';
        notifBody = 'تم إيقاف الإعفاء، سيُطبق نظام العمولة العادي من الآن';
      } else {
        return res.status(400).json({ error: 'action غير صالح: approve | reject | revoke' });
      }

      const driver = await models.User.findOneAndUpdate({ uid }, update, { new: true })
        .select('name fcmToken uid stickerImageUrl').lean();

      if (!driver) return res.status(404).json({ error: 'السائق غير موجود' });

      // بمجرد ما تتم الموافقة، الفيديو ما تعود له لازمة على السيرفر -- يُمسح فوراً لتوفير المساحة
      if (action === 'approve' && driver.stickerImageUrl) {
        try {
          const videoFileName = path.basename(driver.stickerImageUrl);
          const videoPath = path.join(__dirname, 'uploads', 'sticker_videos', videoFileName);
          if (fs.existsSync(videoPath)) {
            fs.unlinkSync(videoPath);
            console.log(`🗑️ [STICKER] Deleted approved video: ${videoFileName}`);
          }
        } catch (delErr) {
          console.warn('⚠️ [STICKER] Failed to delete video file:', delErr.message);
        }
      }

      if (driver.uid && global.io)
        global.io.to(`user:${driver.uid}`).emit('notification', { title: notifTitle, body: notifBody, type: 'commission_exempt' });

      if (driver.fcmToken) {
        const admin = require('firebase-admin');
        admin.messaging().send({
          token: driver.fcmToken,
          notification: { title: notifTitle, body: notifBody },
          data: { type: 'commission_exempt', action, rejectionReason: rejectionReason || '' },
          android: { priority: 'high', notification: { channelId: 'taksi_notifications', sound: 'default' } },
        }).catch(err => console.warn('FCM sticker notif error:', err));
      }

      res.json({ success: true, message: `تم تنفيذ الإجراء: ${action}` });
    } catch (e) {
      console.error('❌ commission-exempt:', e);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // جلب الطلبات المعلقة للملصق الإعلاني
  app.get('/api/sticker-requests', requireAdmin, async (req, res) => {
    try {
      const drivers = await models.User.find({ stickerStatus: 'pending' })
        .select('uid name phone stickerImageUrl stickerSubmittedAt plateNumber')
        .lean();
      res.json({ success: true, count: drivers.length, drivers });
    } catch (e) {
      res.status(500).json({ error: 'Server Error' });
    }
  });

  // إحصائيات الملصق الإعلاني
  app.get('/api/sticker-stats', requireAdmin, async (req, res) => {
    try {
      const [active, pending, total] = await Promise.all([
        models.User.countDocuments({ isCommissionExempt: true, commissionExemptUntil: { $gt: new Date() } }),
        models.User.countDocuments({ stickerStatus: 'pending' }),
        models.User.countDocuments({ stickerStatus: { $in: ['approved', 'pending', 'rejected'] } }),
      ]);
      res.json({ success: true, activeExemptions: active, pendingRequests: pending, totalParticipants: total });
    } catch (e) {
      res.status(500).json({ error: 'Server Error' });
    }
  });

  return app;
};
