// routes/ratings_detail_routes.js — منقول حرفياً من server.js (الأسطر 1417-1504) بلا تغيير في المنطق
module.exports = function register(ctx) {
  const { app, models, mongoose, requireSelfOrAdmin } = ctx;

// ==========================================================================
// Captain ratings breakdown - rolling last-3-months window (was 6; ?months=N overrides, 0 = all)
// ==========================================================================
app.get('/api/captain/ratings/breakdown/:driverId', requireSelfOrAdmin('driverId'), async (req, res) => {
  try {
    const { driverId } = req.params;
    if (!driverId) {
      return res.status(400).json({ error: 'driverId required' });
    }

    // Unified: :driverId accepts ANY userId (driver / rider / dashboard). ?months=N optional; default 0 = no date limit (temporary, for debugging total=0)
    const parsedMonths = parseInt(req.query.months, 10);
    const months = Number.isNaN(parsedMonths) ? 3 : parsedMonths; // default 3-month window, ?months=0 = all time
    let sixMonthsAgo = null;
    if (months > 0) { sixMonthsAgo = new Date(); sixMonthsAgo.setMonth(sixMonthsAgo.getMonth() - months); }

    // DEBUG (total=0): what we search with + what is REALLY stored in the ratings collection
    console.log('Searching for ratings with:', { userId: driverId, months });
    if (process.env.DEBUG_RATINGS === '1') console.log('[ratings debug] sample docs:', JSON.stringify(await models.Rating.find({}).sort({ createdAt: -1 }).limit(5).lean()));
    if (process.env.DEBUG_RATINGS === '1') console.log('[ratings debug] collections matching /rat/:', (await mongoose.connection.db.listCollections().toArray()).map((c) => c.name).filter((n) => /rat/i.test(n)), '| Rating model collection =', models.Rating.collection.name);
    if (process.env.DEBUG_RATINGS === '1') console.log('Total docs in Ratings collection:', await models.Rating.countDocuments({}));
    if (process.env.DEBUG_RATINGS === '1') console.log('[ratings debug] first 3 docs:', JSON.stringify(await models.Rating.find({}).limit(3).lean()));
    if (process.env.DEBUG_RATINGS === '1') console.log('[ratings debug] total docs:', await models.Rating.countDocuments({}),
      '| by ratedUserId:', await models.Rating.countDocuments({ ratedUserId: driverId }),
      '| by driverId:', await models.Rating.countDocuments({ driverId }));

    const [result] = await models.Rating.aggregate([
      {
        $match: {
          // FIX: also match legacy docs (driverId field) and docs without ratedBy; a driver is only ever rated by riders
          // rated user = whoever received the rating (driver or rider), so no ratedBy filter
          ratedUserId: driverId, // schema field (see POST /api/ratings mapping)
          ...(sixMonthsAgo ? { createdAt: { $gte: sixMonthsAgo } } : {}),
        },
      },
      // FIX: legacy docs store the value in 'rating' instead of 'ratingValue'
      { $addFields: { _rv: { $ifNull: ['$ratingValue', '$rating'] } } },
      {
        $facet: {
          byStar: [
            { $group: { _id: { $round: ['$_rv', 0] }, count: { $sum: 1 } } },
          ],
          overall: [
            { $group: { _id: null, average: { $avg: '$_rv' }, total: { $sum: 1 } } },
          ],
        },
      },
    ]);

    console.log(`DEBUG: Found ${result?.overall?.[0]?.total ?? 0} ratings for user: ${driverId}`);
    const byStarMap = {};
    (result?.byStar || []).forEach((row) => {
      const star = Math.min(5, Math.max(1, Math.round(row._id)));
      byStarMap[star] = (byStarMap[star] || 0) + row.count;
    });

    const STAR_LABELS = {
      5: 'ممتاز',
      4: 'جيد جدًا',
      3: 'متوسط',
      2: 'سيء',
      1: 'سيء جدًا',
    };

    const breakdown = [5, 4, 3, 2, 1].map((star) => ({
      star,
      label: STAR_LABELS[star],
      count: byStarMap[star] || 0,
    }));

    const overall = result?.overall?.[0] || { average: 0, total: 0 };

    res.json({
      success: true,
      driverId,
      periodMonths: months, // 0 = all time
      average: Math.round((overall.average || 0) * 10) / 10,
      total: overall.total || 0,
      breakdown,
    });
  } catch (error) {
    console.error('captain/ratings/breakdown error:', error.message);
    res.status(500).json({ error: 'Failed to load ratings' });
  }
});

// Rating tag helpers live in rating_tags.js (shared with dashboard_endpoints.js)
const { splitRatingComment, extractRatingTags } = require('../rating_tags');

// NEW: unified ratings for ANY user (driver / rider / dashboard). Same shape as /captain/ratings/breakdown + recent list.
app.get('/api/ratings/unified/:userId', requireSelfOrAdmin('userId'), async (req, res) => {
  try {
    const userId = String(req.params.userId);
    const parsedMonths = parseInt(req.query.months, 10);
    const months = Number.isNaN(parsedMonths) ? 3 : parsedMonths; // default 3-month window, ?months=0 = all time
    const limit = Math.min(parseInt(req.query.limit, 10) || 200, 200);

    // DEBUG: dump real schema so field names are visible in the terminal
    if (process.env.DEBUG_RATINGS === '1') console.log('[ratings debug][unified] userId=' + userId + ' totalDocs=' + (await models.Rating.countDocuments({})));
    if (process.env.DEBUG_RATINGS === '1') console.log('[ratings debug][unified] first 5 docs:', JSON.stringify(await models.Rating.find({}).sort({ createdAt: -1 }).limit(5).lean()));

    const q = { ratedUserId: userId }; // schema field (see POST /api/ratings mapping)
    if (months > 0) {
      const since = new Date();
      since.setMonth(since.getMonth() - months);
      q.createdAt = { $gte: since };
    }

    const docs = await models.Rating.find(q).sort({ createdAt: -1 }).limit(5000).lean();
    const val = (d) => Number(d.ratingValue ?? d.rating ?? 0) || 0;
    const rated = docs.filter((d) => val(d) > 0);
    const total = rated.length;
    const sum = rated.reduce((s, d) => s + val(d), 0);
    console.log(`DEBUG: Found ${docs.length} ratings for user: ${userId}`);

    const starMap = {};
    rated.forEach((d) => {
      const s = Math.min(5, Math.max(1, Math.round(val(d))));
      starMap[s] = (starMap[s] || 0) + 1;
    });
    const LABELS = { 5: 'ممتاز', 4: 'جيد جدًا', 3: 'متوسط', 2: 'سيء', 1: 'سيء جدًا' };

    // most-used tags (preset reasons + keyword-matched free text), with sentiment from the average stars
    const tagMap = {};
    docs.forEach((d) => {
      extractRatingTags(d).forEach((t) => {
        if (!tagMap[t]) tagMap[t] = { count: 0, sum: 0 };
        tagMap[t].count += 1;
        tagMap[t].sum += val(d);
      });
    });
    const tags = Object.entries(tagMap)
      .map(([tag, x]) => {
        const avg = x.sum / x.count;
        return { tag, count: x.count, avg: Math.round(avg * 10) / 10, sentiment: avg >= 4 ? 'positive' : avg <= 2.5 ? 'negative' : 'neutral' };
      })
      .sort((a, b) => b.count - a.count)
      .slice(0, 4); // top 4 most-chosen tags only

    res.json({
      success: true,
      tags,
      userId,
      driverId: userId,
      periodMonths: months,
      average: total ? Math.round((sum / total) * 10) / 10 : 0,
      total,
      breakdown: [5, 4, 3, 2, 1].map((star) => ({ star, label: LABELS[star], count: starMap[star] || 0 })),
      ratings: docs.slice(0, limit).map((d) => ({
        tripId: d.tripId || d._id,
        rating: val(d),
        comment: d.comment || null,
        text: splitRatingComment(d.comment).text,
        tags: extractRatingTags(d),
        ratedBy: d.ratedBy || null,
        ratedById: d.raterUserId || null,
        ratedByName: d.raterUserName || null,
        createdAt: d.createdAt || null,
      })),
    });
  } catch (error) {
    console.error('ratings/unified error:', error.message);
    res.status(500).json({ error: 'Failed to load ratings' });
  }
});
};
