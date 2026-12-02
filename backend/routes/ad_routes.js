'use strict';
// routes/ad_routes.js — 24h popup ads: public read for the apps, admin-only create/list/delete.
const { createAd, listActiveAds, deleteAd } = require('../ads/ad_service');
const { adImageFileName, normalizeLinkUrl } = require('../ads/ad_validation');
const { parseAudience } = require('../ads/ad_model');

function normalizeAudience(raw, { allowUndefined = true } = {}) {
  if (raw === undefined || raw === null || raw === '') {
    return allowUndefined ? { value: 'both' } : { error: 'Invalid target_audience' };
  }
  const value = parseAudience(String(raw));
  if (!value) return { error: 'target_audience must be rider, driver, or both' };
  return { value };
}

module.exports = function register(ctx) {
  const { app, requireAdmin, limiters, isSafeId } = ctx;

  const sendActiveAds = (forApp) => async (req, res) => {
    try {
      res.set('Cache-Control', 'no-store');
      // Public route: a missing audience gets only the ads meant for everyone, never role-specific ones.
      let audience = forApp ? 'both' : undefined;
      if (forApp && req.query?.audience) {
        const parsed = normalizeAudience(req.query.audience, { allowUndefined: false });
        if (parsed.error) return res.status(400).json({ error: parsed.error, ads: [] });
        audience = parsed.value;
      }
      res.json({ success: true, ads: await listActiveAds({ audience }) });
    } catch (e) {
      console.error('[ads] list failed:', e.message);
      res.status(500).json({ error: 'Failed to load ads', ads: [] });
    }
  };

  // Mobile apps: /api/ads/active?audience=rider or ?audience=driver
  app.get('/api/ads/active', sendActiveAds(true));

  // Admin: gets all active ads regardless of target_audience
  app.get('/api/admin/ads', requireAdmin, limiters.bulkRead, sendActiveAds(false));

  app.post('/api/admin/ads', requireAdmin, limiters.adminWrite, async (req, res) => {
    const { image_url: imageUrl, link_url: rawLink, target_audience: rawAudience } = req.body || {};
    if (!adImageFileName(imageUrl)) {
      return res.status(400).json({ error: 'image_url must be an uploaded ad image' });
    }
    const link = normalizeLinkUrl(rawLink);
    if (link.error) return res.status(400).json({ error: link.error });

    const audience = normalizeAudience(rawAudience);
    if (audience.error) return res.status(400).json({ error: audience.error });

    try {
      const ad = await createAd({
        imageUrl,
        linkUrl: link.value,
        targetAudience: audience.value,
      });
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
