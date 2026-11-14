// routes/early_mounts.js — منقول حرفياً من server.js (الأسطر 149-162) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, limiters, imageUploadRouter, imageUploadBase64Router, collectionsRouter, zaincashRoutes,
    discountCodesRoutes, adminSettingsRouter, riderTypesRouter, requireAdmin, adminChatRouter, adminAuthRouter,
    authRouter, destinationChangeRoutes, additionalEndpoints, models, dashboardEndpoints } = ctx;

 

 

app.use('/api/images', limiters.upload, imageUploadRouter);
app.use('/api', imageUploadBase64Router);
app.use('/api/collections', collectionsRouter);
app.use('/api/zaincash', zaincashRoutes);
app.use('/api/discount-codes', discountCodesRoutes);
app.use('/api/settings', adminSettingsRouter);
app.use('/api/rider-types', riderTypesRouter);
app.use(['/api/admin/trip-chats', '/api/admin/support-chats'], requireAdmin);
app.use('/api/admin', adminChatRouter);
app.use('/api/admin', adminAuthRouter);
app.use('/api/auth', authRouter);
app.use(destinationChangeRoutes);
app.use('/', additionalEndpoints(models)); 
app.use('/', dashboardEndpoints);
};
