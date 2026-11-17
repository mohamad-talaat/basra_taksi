
const { splitRatingComment, extractRatingTags } = require('./rating_tags');
const express = require('express');
const router = express.Router();
const admin = require('firebase-admin');

async function syncSettingsToFirebase(legacyData) {
  try {
    const db = admin.firestore();
    await db.collection('app_settings').doc('app_pricing').set(
      { ...legacyData, lastUpdated: new Date().toISOString() },
      { merge: true }
    );
  } catch (err) {
    console.error('⚠️ [dashboard_endpoints] Firebase sync فشل (MongoDB محفوظ):', err.message);
  }
}

module.exports = (models) => {
  const { requireAdmin } = require('./middleware/auth_middleware');
  const { limiters } = require('./middleware/http_hardening');
  const { toIqd, applyBalanceOnce } = require('./lib/payment_ledger');
  const { getOrCreatePricing, upsertPricing } = require('./lib/app_pricing');

  // 🔐 كل مسارات اللوحة تتطلب أدمن (JWT، أو الوضع الانتقالي ADMIN_LEGACY_MODE=origin) — ما عدا قراءة /api/settings (يستخدمها التطبيق)
  router.use(['/api/trips/all-active', '/api/stats', '/api/notifications/cleanup', '/api/coupons', '/api/withdrawals',
    '/api/ratings/summary', '/api/admin', '/api/trips/cancelled', '/api/trips/export', '/api/app_settings'], requireAdmin);
  router.use(['/api/settings', '/api/settings/pricing'], (req, res, next) => (req.method === 'GET' ? next() : requireAdmin(req, res, next)));
  router.use('/api/withdrawals', limiters.adminWrite);
  router.use(['/api/trips/export', '/api/trips/all-active', '/api/ratings/summary', '/api/stats'], limiters.bulkRead);
  
  router.get('/api/trips/all-active', async (req, res) => {
    try {
      const activeStatuses = ['pending', 'accepted', 'driver_arrived', 'in_progress'];
      const trips = await models.Trip.find({ status: { $in: activeStatuses } })
        .sort({ createdAt: -1 })
        .lean();

      
      const riderIds = [...new Set(trips.map(t => t.riderId).filter(Boolean))];
      const driverIds = [...new Set(trips.map(t => t.driverId).filter(Boolean))];
      const allIds = [...new Set([...riderIds, ...driverIds])];

      const users = await models.User.find({ uid: { $in: allIds } })
        .select('uid name phone carModel carColor carYear profileImage')
        .lean();
      const userMap = {};
      users.forEach(u => { userMap[u.uid] = u; });

      const enriched = trips.map(t => {
        const rider = userMap[t.riderId];
        const driver = userMap[t.driverId];
        return {
          ...t,
          riderName: rider?.name || t.riderName || 'غير معروف',
          riderPhone: rider?.phone || t.riderPhone || '',
          driverName: driver?.name || t.driverName || null,
          driverPhone: driver?.phone || t.driverPhone || null,
          driverCar: driver ? `${driver.carModel || ''} ${driver.carColor || ''}`.trim() : null,
        };
      });

      res.json({ success: true, trips: enriched, count: enriched.length });
    } catch (error) {
      res.status(500).json({ error: error.message });
    }
  });

  
  router.get('/api/stats', async (req, res) => {
    try {
      const [users, drivers, trips, pendingWithdrawals] = await Promise.all([
        models.User.countDocuments({ userType: { $ne: 'driver' } }),
        models.User.countDocuments({ userType: 'driver' }),
        models.Trip.countDocuments(),
        models.WithdrawalRequest.countDocuments({ status: 'pending' }),
      ]);

      res.json({
        totalUsers: users,
        totalDrivers: drivers,
        totalTrips: trips,
        pendingWithdrawals,
      });
    } catch (error) {
      res.status(500).json({ error: error.message });
    }
  });

  
  router.delete('/api/notifications/cleanup', async (req, res) => {
    try {
      const now = new Date();
      const result = await models.Notification.deleteMany({
        type: 'admin_notification',
        expiresAt: { $lt: now },
      });
      res.json({ deleted: result.deletedCount });
    } catch (error) {
      res.status(500).json({ error: error.message });
    }
  });

  
  router.patch('/api/coupons/:collection/:id/status', async (req, res) => {
    try {
      const { collection, id } = req.params;
      const { status } = req.body;

      const Model =
        collection === 'discount_codes'
          ? models.DiscountCode
          : models.Voucher;
      await Model.findByIdAndUpdate(id, { status });
      res.json({ success: true });
    } catch (error) {
      res.status(500).json({ error: error.message });
    }
  });

  
  router.patch('/api/withdrawals/:id/approve', async (req, res) => {
    try {
      const { id } = req.params;
      // 🔒 ذري: أول طلب فقط ينقل pending→completed؛ أي تكرار/تزامن يحصل على 409 (يمنع الخصم المزدوج)
      let wr = await models.WithdrawalRequest.findOneAndUpdate(
        { _id: String(id), status: 'pending' },
        { $set: { status: 'completed', completedAt: new Date(), approveClaimedAt: new Date() } },
        { new: true }
      );
      if (!wr) {
        // crash recovery: claimed between 1 minute and 6h ago but the balance debit never landed -> finish it (debit is idempotent via a marker;
        // the 1-minute floor keeps a concurrent double-click from racing the original request)
        wr = await models.WithdrawalRequest.findOne({
          _id: String(id), status: 'completed', balanceDeductedAt: { $exists: false },
          approveClaimedAt: { $gt: new Date(Date.now() - 6 * 3600 * 1000), $lt: new Date(Date.now() - 60 * 1000) },
        }).lean();
        if (!wr) return res.status(409).json({ success: false, error: 'Withdrawal not pending (already processed or not found)' });
        console.warn(`[WITHDRAWAL-RECOVERY] resuming debit id=${id}`);
      }

      // المبلغ والمستخدم من الطلب المخزّن لا من body (يمنع خصم مبلغ/حساب مختلف)
      const amount = toIqd(wr.amount ?? (req.body && req.body.amount));
      const userId = String(wr.userId || req.body.userId || '');
      if (!Number.isFinite(amount) || amount <= 0 || !userId) {
        await models.WithdrawalRequest.updateOne({ _id: wr._id }, { status: 'pending', completedAt: null });
        return res.status(400).json({ success: false, error: 'Invalid amount/user' });
      }
      const revertClaim = () => models.WithdrawalRequest.updateOne(
        { _id: wr._id, status: 'completed', balanceDeductedAt: { $exists: false } },
        { $set: { status: 'pending', completedAt: null }, $unset: { approveClaimedAt: 1 } }
      );
      // debit exactly once (marker wd_<id>) and only if the balance covers it; WITHDRAWAL_ALLOW_NEGATIVE=1 restores the legacy negative-balance behaviour
      let deducted = null;
      try {
        const newBalance = await applyBalanceOnce(models.User, userId, -amount, `wd_${wr._id}`,
          { requireFunds: process.env.WITHDRAWAL_ALLOW_NEGATIVE !== '1' });
        deducted = { balance: newBalance };
      } catch (debitErr) {
        if (debitErr.code === 'INSUFFICIENT_FUNDS') {
          await revertClaim();
          console.warn(`[WITHDRAWAL] insufficient balance id=${id} user=${userId} amount=${amount}`);
          return res.status(409).json({ success: false, code: 'INSUFFICIENT_BALANCE', error: 'Insufficient balance' });
        }
        if (!/^User not found/.test(debitErr.message)) throw debitErr;
      }
      if (!deducted) {
        await revertClaim();
        return res.status(404).json({ success: false, error: 'User not found' });
      }
      await models.WithdrawalRequest.updateOne({ _id: wr._id }, { $set: { balanceDeductedAt: new Date() } });
      if (Number(deducted.balance) < 0) console.warn(`⚠️ [WITHDRAWAL] negative balance after approval user=${userId} balance=${deducted.balance}`);
      console.log(`💸 [WITHDRAWAL] approved id=${id} user=${userId} amount=${amount} by=${req.admin ? req.admin.email : 'legacy-admin'}`);

      res.json({ success: true });
    } catch (error) {
      console.error('[WITHDRAWAL] approve failed:', error);
      res.status(500).json({ success: false, error: 'Server Error' });
    }
  });

  router.patch('/api/withdrawals/:id/reject', async (req, res) => {
    try {
      const { id } = req.params;
      const { reason } = req.body;

      const r = await models.WithdrawalRequest.findOneAndUpdate({ _id: String(id), status: 'pending' }, {
        status: 'rejected',
        rejectionReason: typeof reason === 'string' ? reason.slice(0, 500) : '',
        rejectedAt: new Date(),
      });
      if (!r) return res.status(409).json({ success: false, error: 'Withdrawal not pending' });

      res.json({ success: true });
    } catch (error) {
      console.error('[WITHDRAWAL] reject failed:', error);
      res.status(500).json({ success: false, error: 'Server Error' });
    }
  });

  
  router.get('/api/ratings/summary', async (req, res) => {
    try {
      const ratings = await models.Rating.find({}).sort({ createdAt: -1 }).limit(2000).lean();
      const val = (r) => Number(r.ratingValue ?? r.rating ?? 0) || 0;

      // trips -> trip code + who the rater was (ratings only store the rated user)
      const tripKeys = [...new Set(ratings.map((r) => r.tripId).filter(Boolean).map(String))];
      const trips = await models.Trip.find({ tripCode: { $in: tripKeys } })
        .select('tripCode riderId driverId riderName driverName').lean();
      const tripMap = Object.fromEntries(trips.map((t) => [t.tripCode, t]));

      const usersMap = {};
      const raterIds = new Set();
      for (const r of ratings) {
        const ratedId = r.ratedUserId || r.driverId || r.riderId;
        const v = val(r);
        if (!ratedId || v <= 0) continue;

        if (!usersMap[ratedId]) {
          usersMap[ratedId] = {
            userId: ratedId,
            // rated by a rider => the rated user is a driver, and vice versa
            userType: r.ratedBy === 'rider' ? 'driver' : r.ratedBy === 'driver' ? 'rider' : (r.driverId ? 'driver' : (r.ratedUserType || 'rider')),
            userName: r.ratedUserName || r.driverName || r.riderName || 'غير معروف',
            userEmail: r.ratedUserEmail || '',
            userPhoto: r.ratedUserPhoto || null,
            ratingSum: 0,
            ratings: [],
            distribution: { 1: 0, 2: 0, 3: 0, 4: 0, 5: 0 },
            tagMap: {},
          };
        }
        const u = usersMap[ratedId];
        const star = Math.min(5, Math.max(1, Math.round(v)));
        u.ratingSum += v;
        u.distribution[star] += 1;

        const t = tripMap[String(r.tripId)];
        const raterIsRider = r.ratedBy === 'rider';
        const ratedById = r.raterUserId || (t && (raterIsRider ? t.riderId : t.driverId)) || null;
        if (ratedById) raterIds.add(ratedById);

        const tags = extractRatingTags(r);
        tags.forEach((tag) => {
          if (!u.tagMap[tag]) u.tagMap[tag] = { count: 0, sum: 0 };
          u.tagMap[tag].count += 1;
          u.tagMap[tag].sum += v;
        });

        u.ratings.push({
          tripId: r.tripId || r._id,
          tripCode: (t && t.tripCode) || r.tripId || null,
          rating: v,
          comment: r.comment || null,
          text: splitRatingComment(r.comment).text,
          tags,
          tripDate: r.createdAt || null,
          ratedByName: r.raterUserName || (t && (raterIsRider ? t.riderName : t.driverName)) || null,
          ratedByType: r.ratedBy || null,
          ratedById,
        });
      }

      const lookupIds = [...new Set([...Object.keys(usersMap), ...raterIds])];
      const nameById = {};
      if (lookupIds.length > 0) {
        const users = await models.User.find({ uid: { $in: lookupIds } })
          .select('uid name email profileImage userType averageRating totalTrips')
          .lean();
        for (const u of users) {
          nameById[u.uid] = u.name;
          if (usersMap[u.uid]) {
            usersMap[u.uid].userName = u.name || usersMap[u.uid].userName;
            usersMap[u.uid].userEmail = u.email || '';
            usersMap[u.uid].userPhoto = u.profileImage || null;
            usersMap[u.uid].userType = u.userType || usersMap[u.uid].userType;
            usersMap[u.uid].totalTrips = u.totalTrips || usersMap[u.uid].ratings.length;
          }
        }
      }

      const summaries = Object.values(usersMap).map((u) => {
        u.ratings.forEach((r) => { if (r.ratedById && nameById[r.ratedById]) r.ratedByName = nameById[r.ratedById]; });
        const tags = Object.entries(u.tagMap)
          .map(([tag, x]) => {
            const avg = x.sum / x.count;
            return { tag, count: x.count, avg: Math.round(avg * 10) / 10, sentiment: avg >= 4 ? 'positive' : avg <= 2.5 ? 'negative' : 'neutral' };
          })
          .sort((a, b) => b.count - a.count)
          .slice(0, 8);
        return {
          userId: u.userId,
          userName: u.userName,
          userEmail: u.userEmail,
          userPhoto: u.userPhoto,
          userType: u.userType,
          averageRating: u.ratings.length > 0 ? u.ratingSum / u.ratings.length : 0,
          totalRatings: u.ratings.length,
          totalTrips: u.totalTrips || u.ratings.length,
          distribution: u.distribution,
          fiveStarCount: u.distribution[5],
          lowStarCount: u.distribution[1] + u.distribution[2],
          lastRatedAt: u.ratings[0] ? u.ratings[0].tripDate : null,
          tags,
          ratings: u.ratings, // newest first
        };
      });

      res.json({ success: true, summaries });
    } catch (error) {
      console.error('Ratings summary error:', error);
      res.status(500).json({ error: error.message });
    }
  });

  router.get('/api/admin/badge-counts', async (req, res) => {
    try {
      const [pendingDrivers, pendingStickers, pendingWallets] = await Promise.all([
        
        models.User.countDocuments({
          userType: 'driver',
          $or: [
            { isEditing: true },
            { isApproved: false },
            { isApproved: null },
          ],
        }),
        
        models.User.countDocuments({ stickerStatus: 'pending' }),
        
        models.WithdrawalRequest
          ? models.WithdrawalRequest.countDocuments({ status: 'pending' })
          : Promise.resolve(0),
      ]);

      res.json({
        success: true,
        pendingDrivers,
        pendingStickers,
        pendingWallets,
      });
    } catch (err) {
      console.error('❌ badge-counts error:', err.message);
      res.status(500).json({ error: err.message });
    }
  });

  

router.get('/api/admin/trip-chats', async (req, res) => {
    try {
        
        let chats = await models.Chat.find({})
            .sort({ updatedAt: -1 })
            .limit(100)
            .lean();

        
        if (chats.length === 0) {
            console.log("⚠️ Chats collection empty, trying aggregation from Messages...");
            chats = await models.Message.aggregate([
                { $sort: { timestamp: -1 } },
                { $group: {
                    _id: "$chatId",
                    lastMessage: { $first: "$message" },
                    lastMessageTime: { $first: "$timestamp" },
                    tripId: { $first: "$tripId" },
                    participants: { $addToSet: "$senderId" } 
                }},
                { $project: { chatId: "$_id", lastMessage: 1, lastMessageTime: 1, tripId: 1, participants: 1 } }
            ]).limit(50);
        }

        
        
        // One user query for all chats (was one query per chat = N+1); each chat still gets only its own participants.
        const allParticipantIds = [...new Set(chats.flatMap((c) => (c.participants || []).map(String)))];
        const allChatUsers = allParticipantIds.length
            ? await models.User.find({
                $or: [{ uid: { $in: allParticipantIds } }, { _id: { $in: allParticipantIds } }]
            }, { uid: 1, _id: 1, name: 1, userType: 1 }).lean()
            : [];
        const enriched = await Promise.all(chats.map(async (chat) => {
            let participantDetails = {};
            const pIds = chat.participants || [];
            
            if (pIds.length > 0) {
                
                const pSet = new Set(pIds.map(String));
                const users = allChatUsers.filter((u) => pSet.has(String(u.uid)) || pSet.has(String(u._id)));

                users.forEach(u => {
                    const key = u.uid || u._id.toString();
                    participantDetails[key] = { 
                        name: u.name || "مستخدم غير معروف", 
                        type: u.userType || "user" 
                    };
                });
            }

            return {
                ...chat,
                chatId: chat.chatId || chat._id.toString(), 
                participantDetails
            };
        }));

        res.json({ success: true, chats: enriched });
    } catch (e) {
        console.error("❌ Admin Chat Error:", e);
        res.status(500).json({ error: e.message });
    }
});

  router.get('/api/admin/trip-chats/:chatId/messages', async (req, res) => {
    try {
      
      const messages = await models.Message.find({ chatId: req.params.chatId })
        .sort({ timestamp: 1 })
        .limit(100)
        .lean();
      res.json({ success: true, messages });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });

  
  router.get('/api/admin/support-chats', async (req, res) => {
    try {
      const chats = await models.SupportChat.find({})
        .sort({ lastActivity: -1 })
        .limit(200)
        .lean();
      res.json({ success: true, chats });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });

  router.get('/api/admin/support-chats/:chatId/messages', async (req, res) => {
    try {
      const messages = await models.SupportChatMessage.find({ chatId: req.params.chatId })
        .sort({ timestamp: 1 })
        .limit(100)
        .lean();
      res.json({ success: true, messages });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });

  router.post('/api/admin/support-chats/:chatId/messages', async (req, res) => {
    try {
      const { message, senderType = 'admin', senderName = 'الإدارة' } = req.body;
      const msgId = `msg_${Date.now()}_${Math.random().toString(36).substr(2, 6)}`;
      const newMsg = await models.SupportChatMessage.create({
        _id: msgId,
        chatId: req.params.chatId,
        message: message.trim(),
        senderType,
        senderName,
        timestamp: new Date(),
        read: false,
      });
      await models.SupportChat.findByIdAndUpdate(req.params.chatId, {
        lastMessage: message.trim(),
        lastActivity: new Date(),
      });
      res.json({ success: true, message: newMsg });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });

  router.patch('/api/admin/support-chats/:chatId/status', async (req, res) => {
    try {
      const { status } = req.body;
      await models.SupportChat.findByIdAndUpdate(req.params.chatId, { status, lastActivity: new Date() });
      res.json({ success: true });
    } catch (e) {
      res.status(500).json({ error: e.message });
    }
  });


  
  router.get('/api/trips/all-active', async (req, res) => {
    try {
      const activeStatuses = ['pending', 'accepted', 'driver_arrived', 'in_progress'];
      const trips = await models.Trip.find({ status: { $in: activeStatuses } })
        .sort({ createdAt: -1 })
        .limit(500)
        .lean();

      
      const riderIds = [...new Set(trips.filter(t => t.riderId).map(t => t.riderId))];
      const driverIds = [...new Set(trips.filter(t => t.driverId).map(t => t.driverId))];
      const allIds = [...new Set([...riderIds, ...driverIds])];

      const users = await models.User.find({ uid: { $in: allIds } })
        .select('uid name phone profileImage userType carModel carColor additionalData averageRating')
        .lean();

      const usersMap = {};
      users.forEach(u => { usersMap[u.uid] = u; });

      const enriched = trips.map(trip => {
        const rider = usersMap[trip.riderId];
        const driver = usersMap[trip.driverId];
        return {
          ...trip,
          riderName: trip.riderName || rider?.name || 'غير معروف',
          riderPhone: trip.riderPhone || rider?.phone || '',
          riderPhoto: rider?.profileImage || '',
          driverName: driver?.name || trip.driverName || 'لم يُعيَّن',
          driverPhone: driver?.phone || trip.driverPhone || '',
          driverPhoto: driver?.profileImage || driver?.additionalData?.profileImage || '',
          driverCar: driver?.carModel || driver?.additionalData?.carModel || '',
          driverRating: driver?.averageRating || 0,
        };
      });

      res.json({ success: true, trips: enriched, count: enriched.length });
    } catch (error) {
      console.error('❌ Active trips error:', error);
      res.status(500).json({ error: error.message });
    }
  });

  
  router.get('/api/trips/cancelled', async (req, res) => {
    try {
      const { limit = 500, skip = 0, startDate, endDate } = req.query;
      const query = { status: 'cancelled' };
      if (startDate || endDate) {
        query.createdAt = {};
        if (startDate) query.createdAt.$gte = new Date(startDate);
        if (endDate) query.createdAt.$lte = new Date(endDate);
      }
      const trips = await models.Trip.find(query)
        .sort({ createdAt: -1 })
        .skip(parseInt(skip))
        .limit(parseInt(limit))
        .lean();
      res.json({ success: true, trips, count: trips.length });
    } catch (error) {
      res.status(500).json({ error: error.message });
    }
  });

  
  router.get('/api/trips/export', async (req, res) => {
    try {
      const { startDate, endDate, status } = req.query;

      const query = {
        ...(status && { status }),
        ...(startDate &&
          endDate && {
            createdAt: {
              $gte: new Date(startDate),
              $lte: new Date(endDate),
            },
          }),
      };

      const trips = await models.Trip.find(query)
        .sort({ createdAt: -1 })
        .limit(5000)
        .lean();

      res.json(trips);
    } catch (error) {
      res.status(500).json({ error: error.message });
    }
  });


  
  
  router.get(['/api/settings', '/api/settings/pricing'], async (req, res) => {
    try {
      // 1.12: get-or-create ذري (لا E11000 عند التزامن)
      const settings = await getOrCreatePricing(models.AppSettings);
      
      
      res.json(settings.toLegacyFormat());
    } catch (error) {
      console.error('❌ GET Settings Error:', error);
      res.status(500).json({ error: 'Server Error' });
    }
  });

  
  router.put(['/api/settings', '/api/settings/pricing'], async (req, res) => {
    try {
      console.log('📥 البيانات القادمة من الفلاتر:', req.body);

      
      const nestedData = models.AppSettings.fromLegacyFormat(req.body);

      const settings = await upsertPricing(models.AppSettings, nestedData);

      console.log('✅ تم الحفظ في قاعدة البيانات بنجاح!');
      const legacyResult = settings.toLegacyFormat();
      await syncSettingsToFirebase(legacyResult);
      
      
      res.json(legacyResult);
    } catch (error) {
      console.error('❌ PUT Settings Error:', error);
      res.status(500).json({ error: error.message });
    }
  });

  
  router.put('/api/app_settings/pricing', async (req, res) => {
    try {
      const adminName = req.body.updatedBy || 'Admin';
      
      
      const defaultData = models.AppSettings.fromLegacyFormat({ updatedBy: adminName });

      const settings = await upsertPricing(models.AppSettings, defaultData);

      const legacyResult = settings.toLegacyFormat();
      await syncSettingsToFirebase(legacyResult);

      res.json(legacyResult);
    } catch (error) {
      console.error('❌ Reset Settings Error:', error);
      res.status(500).json({ error: error.message });
    }
  });

  return router;
};
