// routes/finance_forward_routes.js — منقول حرفياً من server.js (الأسطر 164-187) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, requireAdmin, collectionsRouter } = ctx;

 

app.post('/api/admin/earnings', requireAdmin, (req, res, next) => {
  req.params.collection = 'admin_earnings';
  collectionsRouter.handle(req, res, next);
});
app.post('/api/admin/expenses', requireAdmin, (req, res, next) => {
  req.params.collection = 'admin_expenses';
  collectionsRouter.handle(req, res, next);
});
app.post('/api/finance/earnings', requireAdmin, (req, res, next) => {
  req.params.collection = 'admin_earnings';
  collectionsRouter.handle(req, res, next);
});
app.post('/api/finance/expenses', requireAdmin, (req, res, next) => {
  req.params.collection = 'admin_expenses';
  collectionsRouter.handle(req, res, next);
});
app.post('/api/finance/withdrawals', requireAdmin, (req, res, next) => {
  req.params.collection = 'zaincash_withdrawals';
  collectionsRouter.handle(req, res, next);
});
app.post('/api/finance/zaincash', requireAdmin, (req, res, next) => {
  req.params.collection = 'zaincash_transactions';
  collectionsRouter.handle(req, res, next);
});
};
