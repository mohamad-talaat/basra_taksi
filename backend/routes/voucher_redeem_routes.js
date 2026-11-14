// routes/voucher_redeem_routes.js — منقول حرفياً من server.js (الأسطر 189-192) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, security, limiters, requireUser, bindBodyIdentity, models,
    redisManager } = ctx;

app.use(security.sanitizeInput.bind(security));


app.post('/api/vouchers/redeem', limiters.codeGuess, requireUser, bindBodyIdentity('userId'), async (req, res) => {
  try {
    const { code, userId } = req.body;
    if (typeof code !== 'string' || typeof userId !== 'string' || !code || !userId) return res.status(400).json({ error: 'بيانات ناقصة' });

    const cleanCode = code.toUpperCase().trim();

    
    const voucher = await models.Voucher.findOneAndUpdate(
      { code: cleanCode, isUsed: false, expiresAt: { $gt: new Date() } },
      { $set: { isUsed: true, usedBy: userId, usedAt: new Date() } },
      { new: true, lean: true }
    );

    if (!voucher) return res.status(404).json({ error: 'الكود غير صالح أو مستخدم' });

    
    const user = await models.User.findOneAndUpdate(
      { uid: userId },
      { $inc: { balance: voucher.amount } },
      { new: true, lean: true }
    );

    if (!user) {
      await models.Voucher.updateOne({ code: cleanCode }, { $set: { isUsed: false } });
      return res.status(404).json({ error: 'المستخدم غير موجود' });
    }

    
    res.json({
      success: true,
      newBalance: user.balance,
      amount: voucher.amount,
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
