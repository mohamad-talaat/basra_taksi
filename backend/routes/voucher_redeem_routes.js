// routes/voucher_redeem_routes.js — منقول حرفياً من server.js (الأسطر 189-192) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, security, limiters, requireUser, bindBodyIdentity, models,
    redisManager } = ctx;
  const { applyBalanceOnce, toIqd } = require('../lib/payment_ledger');

app.use(security.sanitizeInput.bind(security));


app.post('/api/vouchers/redeem', limiters.codeGuess, requireUser, bindBodyIdentity('userId'), async (req, res) => {
  try {
    const { code, userId } = req.body;
    if (typeof code !== 'string' || typeof userId !== 'string' || !code || !userId) return res.status(400).json({ error: 'بيانات ناقصة' });

    const cleanCode = code.toUpperCase().trim();

    
    const claimedAt = new Date();
    let voucher = await models.Voucher.findOneAndUpdate(
      { code: cleanCode, isUsed: false, expiresAt: { $gt: claimedAt } },
      { $set: { isUsed: true, usedBy: userId, usedAt: claimedAt, redeemClaimedAt: claimedAt } },
      { new: true, lean: true }
    );
    if (!voucher) {
      // crash recovery: claimed by THIS user between 1 minute and 6h ago but the credit never landed -> finish it (idempotent via balance marker;
      // the 1-minute floor keeps a concurrent double-tap from racing the original request)
      voucher = await models.Voucher.findOne({
        code: cleanCode, isUsed: true, usedBy: userId,
        redeemClaimedAt: { $gt: new Date(Date.now() - 6 * 3600 * 1000), $lt: new Date(Date.now() - 60 * 1000) }, creditedAt: { $exists: false },
      }).lean();
      if (voucher) console.warn(`[VOUCHER-RECOVERY] resuming credit code=${cleanCode} user=${userId}`);
    }

    if (!voucher) return res.status(404).json({ error: 'الكود غير صالح أو مستخدم' });

    
    // integer IQD + credited exactly once per voucher code (marker on the user doc), never a raw $inc of a stored float
    const amountIqd = toIqd(voucher.amount);
    voucher.amount = amountIqd;
    const revertClaim = () => models.Voucher.updateOne(
      { code: cleanCode, usedBy: userId, creditedAt: { $exists: false } },
      { $set: { isUsed: false }, $unset: { usedBy: 1, usedAt: 1, redeemClaimedAt: 1 } }
    ).catch((e) => console.warn('[VOUCHER] revert failed:', e.message));
    let user = null;
    if (amountIqd > 0) {
      try {
        user = { balance: await applyBalanceOnce(models.User, userId, amountIqd, `vch_${cleanCode}`) };
        await models.Voucher.updateOne({ code: cleanCode }, { $set: { creditedAt: new Date() } });
      } catch (creditErr) {
        if (!/^User not found/.test(creditErr.message)) throw creditErr;
      }
    }

    if (!user) {
      await revertClaim();
      return res.status(404).json({ error: 'المستخدم غير موجود' });
    }

    
    res.json({
      success: true,
      newBalance: user.balance,
      amount: amountIqd,
      message: `تم إضافة ${voucher.amount} د.ع لرصيدك`
    });

    
    setImmediate(async () => {
      try {
        
        if (models.Transaction) {
          await models.Transaction.create({
            userId: userId,
            amount: voucher.amount,
            type: 'voucher_recharge',
            description: `شحن كود: ${cleanCode}`,
            status: 'completed',
            createdAt: new Date()
          });
        }

        
        if (global.io) {
          global.io.to(userId).emit('balance_updated', { 
            balance: user.balance,
            newBalance: user.balance, 
            amount: voucher.amount,
            reason: 'voucher_recharge'
          });
          console.log(`💰 تحديث الرصيد عبر Socket: ${user.balance} لـ ${userId}`);
        }
        
        
        if (redisManager?.isConnected) {
          await redisManager.client.del(`user:${userId}`);
        }
      } catch (bgError) {
        console.error('⚠️ Background Task Error (Non-Critical):', bgError.message);
      }
    });

  } catch (e) {
    console.error('❌ Critical Voucher Error:', e);
    if (!res.headersSent) res.status(500).json({ error: 'Server Error' });
  }
});
};
