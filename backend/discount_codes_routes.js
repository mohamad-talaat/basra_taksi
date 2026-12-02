const express = require('express');
const router = express.Router();
const { DiscountCode, DiscountCodeUsage, Trip } = require('./models');
const { requireAdmin, requireUser, bindBodyIdentity } = require('./middleware/auth_middleware');
const { limiters } = require('./middleware/http_hardening');
const { toIqd, isDupKey } = require('./lib/payment_ledger');
const { parseIraqDate } = require('./lib/iraq_time');

/**
 * 🎫 Discount Codes Routes
 * التعامل مع أكواد الخصم - التحقق والتطبيق
 */


router.post('/create', requireAdmin, limiters.adminWrite, async (req, res) => {
  try {
    const body = req.body;
    if (!body.code || !body.discountAmount || !body.maxUses || !body.expiryDate) {
      return res.status(400).json({ success: false, message: 'بيانات ناقصة: code, discountAmount, maxUses, expiryDate مطلوبة' });
    }

    const expiryAt = parseIraqDate(body.expiryDate);
    if (!expiryAt) {
      return res.status(400).json({ success: false, message: 'تاريخ الانتهاء غير صالح' });
    }

    const cleanCode = body.code.toUpperCase().trim();

    const existing = await DiscountCode.findOne({ code: cleanCode }).lean();
    if (existing) {
      return res.status(409).json({ success: false, message: 'هذا الكود موجود بالفعل' });
    }

    
    const docId = body.id || body._id || `dc_${Date.now()}_${Math.random().toString(36).substr(2, 8)}`;

    const doc = await DiscountCode.create({
      _id: docId,
      code: cleanCode,
      title: body.title || cleanCode,
      discountAmount: toIqd(body.discountAmount),
      minimumAmount: toIqd(body.minimumAmount),
      maxUses: Math.max(0, Math.round(Number(body.maxUses)) || 0),
      currentUses: 0,
      usagesPerUser: Number(body.usagesPerUser) || Number(body.usagePerUser) || 1,
      expiryDate: expiryAt,
      startDate: parseIraqDate(body.startDate) || new Date(),
      endDate: parseIraqDate(body.endDate),
      requireAccountBefore: parseIraqDate(body.requireAccountBefore),
      isActive: body.isActive !== false,
      serviceIdDiscount: body.serviceIdDiscount || 'All',
      applicableUserIds: body.applicableUserIds || [],
      createdAt: new Date(),
    });

    console.log(`✅ [DISCOUNT CREATE] code=${cleanCode}, id=${docId}, usagePerUser=${doc.usagePerUser}`);
    return res.status(201).json({ success: true, id: docId, code: doc });
  } catch (error) {
    console.error('❌ Error creating discount code:', error);
    if (isDupKey(error)) return res.status(409).json({ success: false, message: 'هذا الكود موجود بالفعل' });
    return res.status(500).json({ success: false, message: 'حدث خطأ في إنشاء الكود' });
  }
});


router.post('/validate', limiters.codeGuess, requireUser, bindBodyIdentity('userId'), async (req, res) => {
  try {
    const { code, tripAmount, userId } = req.body;
    if (typeof code !== 'string' || (userId !== undefined && typeof userId !== 'string')) {
      return res.status(400).json({ success: false, isValid: false, message: 'بيانات غير صالحة' });
    }
    
    if (!code || !tripAmount || !userId) {
      return res.status(400).json({
        success: false,
        isValid: false,
        message: 'بيانات ناقصة: code, tripAmount, userId مطلوبة'
      });
    }

    const cleanCode = code.toUpperCase().trim();
    
    const discountCode = await DiscountCode.findOne({ code: cleanCode }).lean();
    
    if (!discountCode) {
      return res.json({ success: false, isValid: false, message: 'كود الخصم غير صحيح' });
    }
    
    const now = new Date();
    
    if (!discountCode.isActive) {
      return res.json({ success: false, isValid: false, message: 'كود الخصم غير مفعل' });
    }
    
    // ✅ startDate check
    if (discountCode.startDate && new Date(discountCode.startDate) > now) {
      return res.json({ success: false, isValid: false, message: 'كود الخصم لم يبدأ بعد' });
    }
    
    // ✅ endDate / expiryDate check
    const expiryDate = discountCode.endDate || discountCode.expiryDate;
    if (expiryDate && new Date(expiryDate) < now) {
      return res.json({ success: false, isValid: false, message: 'كود الخصم منتهي الصلاحية' });
    }
    
    // Null-safe: older documents may not have currentUses set
    if ((discountCode.currentUses || 0) >= discountCode.maxUses) {
      return res.json({ success: false, isValid: false, message: 'تم استخدام الكود بالكامل' });
    }
    
    if (tripAmount < (discountCode.minimumAmount || 0)) {
      return res.json({ success: false, isValid: false, message: `الحد الأدنى للرحلة: ${discountCode.minimumAmount} د.ع` });
    }
    
    // ✅ Per-user usage limit
    const perUserLimit = parseInt(discountCode.usagesPerUser ?? discountCode.usagePerUser ?? 1, 10);
    if (perUserLimit > 0) {
      const userUsageCount = await DiscountCodeUsage.countDocuments({
        code: cleanCode,
        userId: userId.toString()
      });
      if (userUsageCount >= perUserLimit) {
        return res.json({ success: false, isValid: false, message: 'لقد استخدمت هذا الكود من قبل' });
      }
    }
    
    // ✅ Account age / abuse prevention check
    if (discountCode.requireAccountBefore) {
      const { User } = require('./models');
      const user = await User.findById(userId).select('createdAt').lean();
      if (!user) {
        return res.json({ success: false, isValid: false, message: 'المستخدم غير موجود' });
      }
      // Use .getTime() for reliable numeric comparison regardless of Mongoose Date vs JS Date
      const cutoffTime = new Date(discountCode.requireAccountBefore).getTime();
      const userCreatedTime = new Date(user.createdAt).getTime();
      if (!isNaN(cutoffTime) && !isNaN(userCreatedTime) && userCreatedTime > cutoffTime) {
        return res.json({
          success: false,
          isValid: false,
          message: 'هذا الكود مخصص للحسابات القديمة فقط ولا يمكن استخدامه على حسابات جديدة'
        });
      }
    }
    
    if (discountCode.applicableUserIds?.length > 0 && !discountCode.applicableUserIds.includes(userId)) {
      return res.json({ success: false, isValid: false, message: 'هذا الكود غير متاح لك' });
    }
    
    return res.json({
      success: true,
      isValid: true,
      code: {
        _id: discountCode._id.toString(),
        id: discountCode._id.toString(),
        code: discountCode.code,
        discountAmount: discountCode.discountAmount || 0,
        minimumAmount: discountCode.minimumAmount || 0,
        maxUses: discountCode.maxUses || 0,
        currentUses: discountCode.currentUses || 0,
        usagesPerUser: discountCode.usagesPerUser ?? discountCode.usagePerUser ?? 1,
        expiryDate: expiryDate || discountCode.expiryDate,
        description: discountCode.description || '',
        isActive: discountCode.isActive
      },
      message: 'كود صالح'
    });
    
  } catch (error) {
    console.error('❌ Error validating discount code:', error);
    return res.status(500).json({ success: false, isValid: false, message: 'حدث خطأ في التحقق من الكود' });
  }
});


router.post('/apply', limiters.codeGuess, requireUser, bindBodyIdentity('userId'), async (req, res) => {
  try {
    const { code, userId, tripId } = req.body;
    let discountAmount = req.body.discountAmount;

    if (!code || !userId || !tripId || discountAmount === undefined) {
      return res.status(400).json({ success: false, message: 'بيانات ناقصة' });
    }
    if (typeof code !== 'string' || typeof userId !== 'string' || typeof tripId !== 'string') {
      return res.status(400).json({ success: false, message: 'بيانات غير صالحة' });
    }

    const cleanCode = code.toUpperCase().trim();
    // DiscountCode, DiscountCodeUsage, Trip already imported at top of file
    
    
    const discountCode = await DiscountCode.findOne({ code: cleanCode }).lean();
    if (!discountCode) {
      return res.status(404).json({ success: false, message: 'كود الخصم غير موجود' });
    }

    // 🛡️ قيمة الخصم لا تتجاوز قيمة الكوبون المخزّنة (كانت من body مباشرة = خصم مفتوح)
    const reqAmt = Math.max(toIqd(discountAmount), 0);
    const maxAmt = toIqd(discountCode.discountAmount);
    discountAmount = maxAmt > 0 ? Math.min(reqAmt, maxAmt) : reqAmt;

    // 🛡️ الرحلة يجب أن تخص هذا المستخدم
    const ownTrip = await Trip.findById(String(tripId)).select('riderId').lean();
    if (ownTrip && ownTrip.riderId && String(ownTrip.riderId) !== String(userId)) {
      console.warn(`🚨 [DISCOUNT] apply on foreign trip user=${userId} trip=${tripId} ip=${req.ip}`);
      return res.status(403).json({ success: false, message: 'هذه الرحلة لا تخصك' });
    }

    // 🛡️ Defense-in-depth: /apply is normally only called right after a
    // successful /validate, but nothing stops it being called on its own.
    // Re-check isActive + expiry here too so a coupon can never be consumed
    // after it has expired or been deactivated, even via a direct call.
    if (!discountCode.isActive) {
      return res.status(400).json({ success: false, message: 'كود الخصم غير مفعل' });
    }
    const now = new Date();
    const expiryDate = discountCode.endDate || discountCode.expiryDate;
    if (expiryDate && new Date(expiryDate) < now) {
      return res.status(400).json({ success: false, message: 'كود الخصم منتهي الصلاحية' });
    }

    // idempotent: same user + trip + code already recorded -> success without consuming another use (double tap / retry)
    const sameTrip = await DiscountCodeUsage.findOne({ code: cleanCode, userId: String(userId), tripId: String(tripId) }).select('discountAmount').lean();
    if (sameTrip) {
      return res.json({ success: true, message: `تم تطبيق خصم ${toIqd(sameTrip.discountAmount)} د.ع` });
    }

    const applyPerUserLimit = discountCode.usagesPerUser ?? discountCode.usagePerUser ?? 1;
    if (applyPerUserLimit > 0) {
      const existing = await DiscountCodeUsage.countDocuments({ code: cleanCode, userId });
      if (existing >= applyPerUserLimit) {
        return res.status(400).json({ success: false, message: 'لقد استخدمت هذا الكود بالفعل' });
      }
    }

    
    const updated = await DiscountCode.findOneAndUpdate(
      {
        _id: discountCode._id,
        
        $expr: { $lt: ['$currentUses', '$maxUses'] },
      },
      { $inc: { currentUses: 1 } },
      { new: true }
    );
    if (!updated) {
      return res.status(400).json({ success: false, message: 'تم استخدام الكود بالكامل' });
    }

    
    // single-use race: deterministic per-user slot ids (unique _id) => concurrent applies by the same user can never both win
    const perUserCap = Number(applyPerUserLimit);
    const usageSlots = perUserCap > 0
      ? Array.from({ length: Math.min(Math.floor(perUserCap) || 1, 20) }, (_, k) => `dcu_${discountCode._id}_${userId}_${k + 1}`)
      : [`dcu_${Date.now()}_${Math.random().toString(36).substr(2, 8)}`];
    let usageId = null;
    try {
    
      for (const slot of usageSlots) {
        try {
          await DiscountCodeUsage.create({
            _id: slot,
            userId: userId.toString(),
            codeId: discountCode._id.toString(),
            code: cleanCode,
            tripId,
            discountAmount,
            usedAt: new Date(),
          });
          usageId = slot;
          break;
        } catch (slotErr) {
          if (!isDupKey(slotErr)) throw slotErr;
        }
      }
      if (!usageId) {
        await DiscountCode.updateOne({ _id: discountCode._id }, { $inc: { currentUses: -1 } });
        return res.status(400).json({ success: false, message: 'لقد استخدمت هذا الكود بالفعل' });
      }
      console.log(`✅ [DISCOUNT USAGE] recorded: userId=${userId}, code=${cleanCode}, codeId=${discountCode._id}`);
    } catch (usageErr) {
      
      console.error(`❌ [DISCOUNT USAGE] Failed to record usage for ${cleanCode}:`, usageErr.message, usageErr.errors || '');
      await DiscountCode.updateOne({ _id: discountCode._id }, { $inc: { currentUses: -1 } }).catch((e) => console.warn('[DISCOUNT] use-count rollback failed:', e.message));
      return res.status(500).json({ success: false, message: `فشل تسجيل استخدام الكود` });
    }

    
    const trip = await Trip.findById(tripId);
    if (trip) {
      const originalFare = trip.originalFare || trip.fare || 0;
      const newFare = Math.max(0, originalFare - Number(discountAmount));
      await Trip.updateOne(
        { _id: tripId },
        {
          $set: {
            fare: newFare,
            discountCode: cleanCode,
            discountAmount: Number(discountAmount),
            originalFare: originalFare,
          },
        }
      );
      console.log(`✅ [DISCOUNT] Trip ${tripId}: fare ${originalFare} → ${newFare} (خصم: ${discountAmount})`);
    }

    console.log(`✅ [DISCOUNT] code=${cleanCode}, user=${userId}, trip=${tripId}, uses=${updated.currentUses}/${updated.maxUses}`);
    return res.json({ success: true, message: `تم تطبيق خصم ${discountAmount} د.ع` });
    
  } catch (error) {
    console.error('❌ Error applying discount code:', error);
    return res.status(500).json({ success: false, message: 'حدث خطأ في تطبيق الكود' });
  }
});


router.get('/active', requireAdmin, async (req, res) => {
  try {
    const db = require('./models').mongoose.connection.db;
    const now = new Date();
    
    const activeCodes = await db.collection('discount_codes')
      .find({
        isActive: true,
        $or: [
          { expiryDate: { $gt: now } },
          { expiryDate: null }
        ]
      })
      .toArray();
    
    return res.json({
      success: true,
      codes: activeCodes
    });
    
  } catch (error) {
    console.error('❌ Error fetching active codes:', error);
    return res.status(500).json({
      success: false,
      message: 'حدث خطأ في جلب الأكواد'
    });
  }
});

module.exports = router;
