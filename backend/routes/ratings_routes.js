// routes/ratings_routes.js — حفظ التقييمات + قوائم/تفاصيل التقييم (نافذة احتفاظ 3 أشهر + فحوصات IDOR)
const { withRetention } = require('../lib/retention');

module.exports = function register(ctx) {
  const { app, requireUser, models, requireAdmin, requireSelfOrAdmin, blocked, collectionsRouter, limiters } = ctx;

  // FIX: dedicated handler (was forwarded to collectionsRouter.handle with url '/api/ratings', which never matched '/:collection' -> nothing saved)
  app.post('/api/ratings', requireUser, limiters.collectionsWrite, async (req, res) => {
    try {
      const body = req.body || {};
      const id = body.id || body._id || (body.tripId ? `${body.tripId}_${body.ratedBy || 'rider'}_rating` : null);
      if (!id || typeof id !== 'string' || id.length > 200) {
        return res.status(400).json({ success: false, error: 'id or tripId required' });
      }
      const mapped = {
        tripId: body.tripId,
        ratedUserId: body.ratedUserId || body.driverId || body.captainId,
        rating: body.rating || body.ratingValue,
        comment: typeof body.comment === 'string' ? body.comment.slice(0, 1000) : '',
      };
      if (!mapped.ratedUserId || typeof mapped.ratedUserId !== 'string') {
        return res.status(400).json({ success: false, error: 'ratedUserId required' });
      }
      const stars = Number(mapped.rating);
      if (!Number.isFinite(stars) || stars < 1 || stars > 5) {
        return res.status(400).json({ success: false, error: 'rating must be between 1 and 5' });
      }

      // IDOR / rating-bombing: المقيِّم والمُقيَّم يجب أن يكونا طرفَي الرحلة، والمقيِّم هو صاحب التوكن (إن وُجد)
      const raterId = String(body.ratedById || body.raterId || body.raterUserId || '');
      if (req.user && raterId && raterId !== req.user.uid && blocked(req, res, `rating on behalf of ${raterId}`)) return;
      if (body.tripId) {
        const tid = String(body.tripId);
        const trip = await models.Trip.findOne({ $or: [{ _id: tid }, { tripCode: tid }] }).select('riderId driverId').lean();
        if (trip) {
          const parties = [trip.riderId, trip.driverId].filter(Boolean);
          const bad = !parties.includes(mapped.ratedUserId) ||
            (raterId && (!parties.includes(raterId) || raterId === mapped.ratedUserId));
          if (bad) {
            console.warn(`🚨 [RATING] non-participant rating trip=${tid} rated=${mapped.ratedUserId} rater=${raterId || '-'} ip=${req.ip}`);
            return res.status(403).json({ success: false, error: 'not a participant of this trip' });
          }
        }
      }

      // extra fields from the app (ratedBy, raterId, ...) are kept (schema is strict:false); mapped fields win
      const clean = { ...body, ...mapped, rating: stars };
      delete clean.id; delete clean._id; delete clean.createdAt; delete clean.updatedAt; // timestamps:true sets createdAt

      // upsert ذرّي: نفس الرحلة تُقيَّم مرة أخرى ⇒ تحديث بلا تكرار ولا سباق بين findById و save
      await models.Rating.updateOne({ _id: id }, { $set: clean }, { upsert: true, setDefaultsOnInsert: true });
      res.json({ success: true, id });
    } catch (error) {
      console.error('❌ [ratings] save FAILED:', error.name, '|', error.message);
      res.status(500).json({ success: false, error: 'Failed to save rating' });
    }
  });

  // قوائم كل التقييمات: أدمن فقط (كانت مفتوحة لأي حامل مفتاح) + نافذة 3 أشهر
  app.get('/api/ratings/:type(captains|customers)', requireAdmin, limiters.bulkRead, async (req, res) => {
    try {
      const { type } = req.params;
      const page  = Math.max(1, parseInt(req.query.page  ?? 1,  10));
      const limit = Math.min(100, Math.max(1, parseInt(req.query.limit ?? 20, 10)));
      const skip  = (page - 1) * limit;

      const base = type === 'captains'
        ? { driverId: { $exists: true, $ne: null }, ratedBy: { $in: ['rider', 'passenger', null] } }
        : { riderId:  { $exists: true, $ne: null }, ratedBy: { $in: ['driver', 'captain']         } };
      const filter = withRetention(base);

      const [ratings, total] = await Promise.all([
        models.Rating.find(filter).sort({ createdAt: -1 }).skip(skip).limit(limit).lean(),
        models.Rating.countDocuments(filter),
      ]);
      const pages = Math.ceil(total / limit);
      res.json({ success: true, type, ratings, pagination: { page, limit, total, pages, hasNext: page < pages } });
    } catch (err) {
      console.error(`❌ /api/ratings/${req.params.type} error:`, err.message);
      res.status(500).json({ error: 'Operation failed' });
    }
  });

  app.post('/api/admins', requireAdmin, (req, res) => {
    req.params.collection = 'admins';
    collectionsRouter.handle(req, res);
  });

  app.post('/api/notifications', requireUser, (req, res) => {
    req.params.collection = 'notifications';
    collectionsRouter.handle(req, res);
  });

  app.post('/api/withdrawals', requireUser, limiters.financial, (req, res) => {
    req.params.collection = 'withdrawal_requests';
    collectionsRouter.handle(req, res);
  });

  // تقييمات مستخدم: صاحبه أو أدمن، ضمن نافذة الاحتفاظ فقط
  app.get('/api/ratings/:userId', requireSelfOrAdmin('userId'), async (req, res) => {
    try {
      const ratings = await models.Rating.find(withRetention({ ratedUserId: String(req.params.userId) }))
        .sort({ createdAt: -1 })
        .lean();
      const val = (r) => Number(r.ratingValue ?? r.rating ?? 0) || 0;
      const avg = ratings.length > 0 ? ratings.reduce((sum, r) => sum + val(r), 0) / ratings.length : 0;
      res.json({ success: true, ratings, average: avg, count: ratings.length });
    } catch (error) {
      res.status(500).json({ error: 'Operation failed' });
    }
  });
};
