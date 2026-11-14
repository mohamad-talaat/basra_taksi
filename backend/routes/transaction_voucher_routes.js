// routes/transaction_voucher_routes.js — منقول حرفياً من server.js (الأسطر 1189-1234) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireUser, collectionsRouter, requireSelfOrAdmin, models, requireAdmin,
    limiters } = ctx;

app.post('/api/transactions', requireUser, async (req, res) => {
  req.params.collection = 'transactions';
  collectionsRouter.handle(req, res);
});

app.get('/api/transactions/:userId', requireSelfOrAdmin('userId'), async (req, res) => {
  try {
    const transactions = await models.Transaction.find({ userId: req.params.userId })
      .sort({ createdAt: -1 })
      .limit(50)
      .lean();
    res.json({ success: true, transactions });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});


app.post('/api/vouchers', requireAdmin, (req, res) => {
  req.params.collection = 'vouchers';
  collectionsRouter.handle(req, res);
});

app.get('/api/vouchers/:code', requireAdmin, limiters.codeGuess, async (req, res) => {
  try {
    const voucher = await models.Voucher.findOne({ code: req.params.code }).lean();
    if (!voucher) return res.status(404).json({ error: 'Voucher not found' });
    res.json({ success: true, voucher });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});


// NOTE: '/api/discount-codes/validate' and '/api/discount-codes/apply' used to be
// duplicated here as well as in discount_codes_routes.js. Since
// app.use('/api/discount-codes', discountCodesRoutes) is registered earlier
// (near the top of this file) and its handlers always send a response,
// this duplicate copy was 100% dead/unreachable code — removed to avoid
// future confusion or someone editing the wrong (dead) copy by mistake.
// The live implementation (with startDate/requireAccountBefore/
// applicableUserIds checks and atomic maxUses updates) lives in
// discount_codes_routes.js.


app.post('/api/vouchers/:code/redeem', (req, res) => res.status(410).json({ error: 'Use POST /api/vouchers/redeem' }));
};
