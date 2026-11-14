'use strict';
// routes/ad_routes.js — 24h popup ads: public read for the apps, admin-only create/list/delete.
const { createAd, listActiveAds, deleteAd } = require('../ads/ad_service');
const { adImageFileName, normalizeLinkUrl } = require('../ads/ad_validation');

module.exports = function register(ctx) {
  const { app, requireAdmin, limiters, isSafeId } = ctx;

  const sendActiveAds = async (req, res) => {
    try {
      res.set('Cache-Control', 'no-store');
      res.json({ success: true, ads: await listActiveAds() });
    } catch (e) {
      console.error('[ads] list failed:', e.message);
      res.status(500).json({ error: 'Failed to load ads', ads: [] });
    }
  };

  // Mobile apps (x-api-key enforced by the global /api guard).
  app.get('/api/ads/active', sendActiveAds);

  app.get('/api/admin/ads', requireAdmin, limiters.bulkRead, sendActiveAds);

  app.post('/api/admin/ads', requireAdmin, limiters.adminWrite, async (req, res) => {
    const { image_url: imageUrl, link_url: rawLink } = req.body || {};
    if (!adImageFileName(imageUrl)) {
      return res.status(400).json({ error: 'image_url must be an uploaded ad image' });
    }
    const link = normalizeLinkUrl(rawLink);
    if (link.error) return res.status(400).json({ error: link.error });

    try {
      const ad = await createAd({ imageUrl, linkUrl: link.value });
      res.status(201).json({ success: true, ad });
    } catch (e) {
      console.error('[ads] create failed:', e.message);
      res.status(500).json({ error: 'Failed to create ad' });
    }
  });

  app.delete('/api/admin/ads/:id', requireAdmin, limiters.adminWrite, async (req, res) => {
    if (!isSafeId(req.params.id)) return res.status(400).json({ error: 'Invalid ad id' });
    try {
      const found = await deleteAd(req.params.id);
      if (!found) return res.status(404).json({ error: 'Ad not found' });
      res.json({ success: true });
    } catch (e) {
      console.error('[ads] delete failed:', e.message);
      res.status(500).json({ error: 'Failed to delete ad' });
    }
  });
};
