
const cron = require('node-cron');
const logger = require('./lib/logger');
const mongoose = require('mongoose');



function parseDurationMs(value) {
  if (!value || value === '0') return null;
  const str = String(value).toLowerCase().trim();
  const match = str.match(/^(\d+)_(hour|day)s?$/);
  if (!match) return null;
  const n = parseInt(match[1], 10);
  const unit = match[2];
  return unit === 'hour' ? n * 60 * 60 * 1000 : n * 24 * 60 * 60 * 1000;
}


// ⛔ تنظيف دوري للمحادثات والإشعارات فقط (ليست سجلات مالية). أي حذف للمستخدمين/الرحلات/المعاملات
// ممنوع على مستوى النموذج (HARD_DELETE_FORBIDDEN في models.js) ولا يمكن تمريره هنا حتى بالخطأ.
async function bulkDelete(Model, filter, label) {
  try {
    if (typeof Model.softDeleteMany === 'function') throw new Error(`refusing hard delete on protected model ${Model.modelName}`);
    if (!filter || Object.keys(filter).length === 0) throw new Error('empty filter refused');
    const result = await Model.deleteMany(filter);
    if (result.deletedCount > 0) {
      logger.debug(`[DynamicCleanup] 🗑️  ${label}: deleted ${result.deletedCount}`);
    }
    return result.deletedCount;
  } catch (err) {
    logger.error(`[DynamicCleanup] ❌ ${label} failed:`, err.message);
    return 0;
  }
}


let isInitialized = false;

function initCron() {
  if (isInitialized) return;
  
  
  if (mongoose.connection.readyState !== 1) {
    logger.debug('⏳ Waiting for MongoDB connection before starting cron...');
    setTimeout(initCron, 2000);
    return;
  }

  const User = mongoose.model('User');

  
  cron.schedule('*/5 * * * *', async () => {
    try {
      const INACTIVITY_THRESHOLD = 10 * 60 * 1000; 
      const cutoffTime = new Date(Date.now() - INACTIVITY_THRESHOLD);

      
      const inactiveDrivers = await User.find({
        userType: 'driver',
        isOnline: true,
        lastLocationUpdate: { $lt: cutoffTime },
      });

      if (inactiveDrivers.length > 0) {
        logger.debug(`🧹 Found ${inactiveDrivers.length} inactive drivers`);

        for (const driver of inactiveDrivers) {
          await User.findByIdAndUpdate(driver._id, {
            isOnline: false,
            isAvailable: false,
          });

          logger.debug(`✅ Driver ${driver._id} marked offline (inactive for 10+ min)`);
        }
      }
    } catch (error) {
      logger.error('❌ Error in driver cleanup cron:', error.message);
    }
  });

  
  cron.schedule('0 * * * *', async () => {
    try {
      const AdminNotification = mongoose.model('AdminNotification');
      const now = new Date();
      const result = await AdminNotification.deleteMany({ expiresAt: { $lt: now } });
      if (result.deletedCount > 0) {
        logger.info(`🔔 Auto-deleted ${result.deletedCount} expired admin notifications`);
      }
    } catch (error) {
      logger.error('❌ Error cleaning expired admin notifications:', error.message);
    }
  });

  
  cron.schedule('0 3 * * *', async () => {
    logger.debug('[DynamicCleanup] Starting dynamic cleanup...');

    
    let cfg = {};
    try {
      const AppSettings = mongoose.model('AppSettings');
      const doc = await AppSettings.findById('app_pricing').lean();
      
      cfg = {
        chatCleanupDuration:          doc?.chatCleanupDuration          ?? '1_day',
        specialChatCleanupDuration:   doc?.specialChatCleanupDuration   ?? '7_days',
        wallLogsCleanupDuration:      doc?.wallLogsCleanupDuration      ?? '7_days',
        notificationsCleanupDuration: doc?.notificationsCleanupDuration ?? '30_days',
        inactiveRoomsCleanupDuration: doc?.inactiveRoomsCleanupDuration ?? '90_days',
      };
    } catch (err) {
      logger.error('[DynamicCleanup] Failed to read settings — using defaults:', err.message);
      cfg = {
        chatCleanupDuration:          '1_day',
        specialChatCleanupDuration:   '7_days',
        wallLogsCleanupDuration:      '7_days',
        notificationsCleanupDuration: '30_days',
        inactiveRoomsCleanupDuration: '90_days',
      };
    }

    
    const Message            = mongoose.model('Message');
    const Chat               = mongoose.model('Chat');
    const SupportChatMessage = mongoose.model('SupportChatMessage');
    const TripChatMessage    = mongoose.model('TripChatMessage');
    const SupportChat        = mongoose.model('SupportChat');
    const TripChat           = mongoose.model('TripChat');
    const Notification       = mongoose.model('Notification');

    let totalDeleted = 0;

    
    const chatMs = parseDurationMs(cfg.chatCleanupDuration);
    if (chatMs) {
      const cutoff = new Date(Date.now() - chatMs);
      logger.debug(`[DynamicCleanup] Chat cutoff: ${cutoff.toISOString()} (${cfg.chatCleanupDuration})`);
      totalDeleted += await bulkDelete(Message,         { createdAt:  { $lt: cutoff } }, 'Messages');
      totalDeleted += await bulkDelete(Chat,            { createdAt:  { $lt: cutoff } }, 'Chats');
      totalDeleted += await bulkDelete(TripChatMessage, { timestamp:  { $lt: cutoff } }, 'TripChatMessages');
      totalDeleted += await bulkDelete(TripChat,        { lastActivity: { $lt: cutoff } }, 'TripChats');
    } else {
      logger.debug(`[DynamicCleanup] ⏭️  Chat cleanup disabled (chatCleanupDuration=0)`);
    }

    
    const specialMs = parseDurationMs(cfg.specialChatCleanupDuration);
    if (specialMs) {
      const cutoff = new Date(Date.now() - specialMs);
      logger.debug(`[DynamicCleanup] Support chat cutoff: ${cutoff.toISOString()} (${cfg.specialChatCleanupDuration})`);
      totalDeleted += await bulkDelete(SupportChatMessage, { timestamp:    { $lt: cutoff } }, 'SupportChatMessages');
      totalDeleted += await bulkDelete(SupportChat,        { lastActivity:  { $lt: cutoff } }, 'SupportChats');
    } else {
      logger.debug(`[DynamicCleanup] ⏭️  Support chat cleanup disabled`);
    }

    
    const notifMs = parseDurationMs(cfg.notificationsCleanupDuration);
    if (notifMs) {
      const cutoff = new Date(Date.now() - notifMs);
      logger.debug(`[DynamicCleanup] Notifications cutoff: ${cutoff.toISOString()} (${cfg.notificationsCleanupDuration})`);
      totalDeleted += await bulkDelete(Notification, { createdAt: { $lt: cutoff } }, 'Notifications');
    } else {
      logger.debug(`[DynamicCleanup] ⏭️  Notifications cleanup disabled`);
    }

    
    const rideChatMs  = 10 * 24 * 60 * 60 * 1000;
    const ratingsMs   = 90 * 24 * 60 * 60 * 1000; // client request: ratings are wiped every 90 days

    try {
      const TripMessage = mongoose.model('TripChatMessage');
      const RideChat    = mongoose.model('TripChat');
      const rideCutoff  = new Date(Date.now() - rideChatMs);
      totalDeleted += await bulkDelete(TripMessage, { createdAt: { $lt: rideCutoff } }, 'RideChatMessages (30d)');
      totalDeleted += await bulkDelete(RideChat,    { updatedAt: { $lt: rideCutoff } }, 'RideChats (30d)');
    } catch (e) { logger.warn('[CLEANUP] ride chat retention step failed:', e && e.message); }

    
    // التقييمات: قاعدة العميل (ليست سجلات مالية). RATINGS_RETENTION_DAYS=0 يعطّل المسح تماماً.
    try {
      const retentionDays = process.env.RATINGS_RETENTION_DAYS !== undefined ? parseInt(process.env.RATINGS_RETENTION_DAYS, 10) : 90;
      if (retentionDays > 0) {
        const Rating      = mongoose.model('Rating');
        const ratingsCutoff = new Date(Date.now() - retentionDays * 24 * 60 * 60 * 1000);
        totalDeleted += await bulkDelete(Rating, { createdAt: { $lt: ratingsCutoff } }, `Ratings (${retentionDays}d)`);
      }
    } catch (e) { logger.warn('[CLEANUP] ratings retention step failed:', e && e.message); }

    logger.info(`[DynamicCleanup] ✅ Done — total deleted: ${totalDeleted}`);
  });

  logger.info('✅ Dynamic cleanup cron started (daily at 3:00 AM)');

  isInitialized = true;

  
  cron.schedule('0 4 * * *', async () => {
    try {
      const now = new Date();
      
      const expiredDrivers = await User.find({
        isCommissionExempt: true,
        commissionExemptUntil: { $lt: now },
      }).select('uid stickerImageUrl name').lean();

      if (expiredDrivers.length === 0) return;

      const path = require('path');
      const fs = require('fs');

      for (const driver of expiredDrivers) {
        
        if (driver.stickerImageUrl) {
          try {
            const fileName = driver.stickerImageUrl.split('/').pop()?.split('?')[0];
            if (fileName) {
              const filePath = path.join(__dirname, 'uploads', 'sticker_videos', fileName);
              if (fs.existsSync(filePath)) {
                fs.unlinkSync(filePath);
                logger.debug(`🗑️ Deleted sticker video for driver ${driver.uid}: ${fileName}`);
              }
            }
          } catch (fileErr) {
            logger.warn(`⚠️ Could not delete video for ${driver.uid}:`, fileErr.message);
          }
        }

        
        await User.updateOne({ uid: driver.uid }, {
          isCommissionExempt: false,
          commissionExemptUntil: null,
          stickerStatus: 'none',
          stickerImageUrl: null,
          stickerApprovedAt: null,
          stickerApprovedBy: null,
        });

        
        if (global.io) {
          global.io.to(`user:${driver.uid}`).emit('notification', {
            title: '⏰ انتهى إعفاء العمولة',
            body: 'انتهى شهر الإعفاء. صوّر فيديو جديد لتجديد الإعفاء',
            type: 'sticker_expired',
          });
        }
      }

      logger.info(`✅ Sticker expiry cron: reset ${expiredDrivers.length} expired driver(s)`);
    } catch (err) {
      logger.error('❌ Sticker expiry cron error:', err.message);
    }
  });

  logger.info('✅ Sticker expiry cron started (daily at 4:00 AM)');

  
  cron.schedule('0 2 * * *', async () => {
    logger.debug('[InactiveDriverCleanup] Starting...');

    
    let cleanupDays = 0;
    try {
      const AppSettings = mongoose.model('AppSettings');
      
      
      const settingsDoc = await AppSettings.findById('app_pricing').lean();
      if (!settingsDoc) {
        logger.debug('[InactiveDriverCleanup] No settings document found — aborting.');
        return;
      }
      
      cleanupDays = parseInt(settingsDoc.inactiveCleanupDays ?? 0, 10);
    } catch (err) {
      logger.error('[InactiveDriverCleanup] Failed to read settings:', err.message);
      return;
    }

    if (!cleanupDays || cleanupDays <= 0) {
      logger.debug('[InactiveDriverCleanup] Disabled (inactiveCleanupDays=0) — skipping.');
      return;
    }

    logger.debug(`[InactiveDriverCleanup] Threshold: ${cleanupDays} days.`);

    
    
    
    let allDrivers;
    try {
      allDrivers = await User.find({ userType: 'driver' })
        .select('_id uid lastSeen createdAt')
        .lean();
    } catch (err) {
      logger.error('[InactiveDriverCleanup] Failed to fetch drivers:', err.message);
      return;
    }

    if (!allDrivers.length) {
      logger.debug('[InactiveDriverCleanup] No drivers in DB.');
      return;
    }

    logger.debug(`[InactiveDriverCleanup] Total drivers analyzed: ${allDrivers.length}`);

    
    const now = Date.now();
    const thresholdMs = cleanupDays * 24 * 60 * 60 * 1000;

    const toDelete = allDrivers.filter((driver) => {
      
      const rawDate = driver.lastSeen ?? driver.createdAt;
      if (!rawDate) {
        logger.warn(`[InactiveDriverCleanup] Driver ${driver._id} has no date — skipping.`);
        return false;
      }
      
      const dateMs = rawDate instanceof Date ? rawDate.getTime() : new Date(rawDate).getTime();
      if (isNaN(dateMs)) {
        logger.warn(`[InactiveDriverCleanup] Driver ${driver._id} has invalid date — skipping.`);
        return false;
      }
      const inactiveDays = Math.floor((now - dateMs) / (24 * 60 * 60 * 1000));
      if (inactiveDays >= cleanupDays) {
        logger.debug(`[InactiveDriverCleanup] Driver ${driver.uid ?? driver._id} inactive ${inactiveDays} days — flagged.`);
        return true;
      }
      return false;
    });

    if (!toDelete.length) {
      logger.debug('[InactiveDriverCleanup] No drivers exceed the inactivity threshold.');
      return;
    }

    logger.info(`[InactiveDriverCleanup] Flagged for deactivation: ${toDelete.length}/${allDrivers.length}`);

    
    const Trip        = mongoose.model('Trip');
    const Transaction = mongoose.model('Transaction');
    const Rating      = mongoose.model('Rating');

    // ⛔ لا حذف نهائي أبداً: الرحلات والمعاملات المالية والتقييمات وحساب السائق كلها تبقى (قيود محاسبية).
    // السائق غير النشط يُعطّل فقط: isActive:false + isSuspended:true + isOnline:false — ويمكن إعادة تفعيله من الأدمن.
    let deactivated = 0;
    for (const driver of toDelete) {
      const uid = driver.uid;
      const id  = String(driver._id);
      try {
        const r = await User.updateOne(
          { _id: driver._id, userType: 'driver', suspendReason: { $ne: 'inactive_cleanup' } },
          { $set: {
              isActive: false, isSuspended: true, isOnline: false, isAvailable: false,
              suspendReason: 'inactive_cleanup', suspendedBy: 'system:inactive-driver-cron', suspendedAt: new Date(),
              'additionalData.isOnline': false,
          } }
        );
        if (r.modifiedCount) { deactivated++; logger.info(`[InactiveDriverCleanup] ⏸️ Deactivated driver ${uid ?? id} (no deletion)`); }
      } catch (dErr) {
        logger.error(`[InactiveDriverCleanup] ❌ Failed to deactivate driver ${id}:`, dErr.message);
      }
    }

    logger.info(`[InactiveDriverCleanup] Done: ${deactivated}/${toDelete.length} deactivated (soft, reversible).`);
  });

  logger.info('✅ Inactive driver auto-DEACTIVATE cron started (daily at 2:00 AM)');
}


initCron();

module.exports = { initCron };
