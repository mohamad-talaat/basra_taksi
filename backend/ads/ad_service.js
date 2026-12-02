'use strict';
const crypto = require('crypto');
const fsp = require('fs').promises;
const mongoose = require('mongoose');
const G = require('../middleware/upload_guard');
const { Ad, AD_LIFETIME_MS, parseAudience, audienceSpellings } = require('./ad_model');
const { adImageFileName } = require('./ad_validation');

const CLEANUP_INTERVAL_MS = 5 * 60 * 1000;
const QUERY_PURGE_THROTTLE_MS = 60 * 1000;
const PURGE_BATCH_SIZE = 200;
const PURGE_MAX_BATCHES = 5;
const MAX_ACTIVE_LISTED = 20;

let lastPurgeAt = 0;
let purgeInFlight = null;
let cleanupTimer = null;

const toDto = (ad, nowMs = Date.now()) => ({
  id: ad._id,
  image_url: ad.image_url,
  link_url: ad.link_url || null,
  target_audience: parseAudience(ad.target_audience) || 'both',
  created_at: ad.created_at,
  expires_at: ad.expires_at,
  remaining_seconds: Math.max(0, Math.floor((new Date(ad.expires_at).getTime() - nowMs) / 1000)),
});

/** true = the file no longer exists (deleted, already gone, or not one of ours); false = deletion failed. */
async function removeImageFile(imageUrl) {
  const fileName = adImageFileName(imageUrl);
  if (!fileName) return true;
  try {
    await fsp.unlink(G.resolveInside('ads', fileName));
    return true;
  } catch (e) {
    if (e.code === 'ENOENT') return true;
    console.error('[ads] image delete failed:', e.message);
    return false;
  }
}

async function createAd({ imageUrl, linkUrl, targetAudience = 'both' }) {
  const now = new Date();
  const ad = await Ad.create({
    _id: crypto.randomUUID(),
    image_url: imageUrl,
    link_url: linkUrl,
    target_audience: targetAudience,
    created_at: now,
    expires_at: new Date(now.getTime() + AD_LIFETIME_MS),
  });
  return toDto(ad.toObject());
}

async function purgeBatch(now) {
  const expired = await Ad.find({ expires_at: { $lte: now } }).limit(PURGE_BATCH_SIZE).lean();
  const removableIds = [];
  for (const ad of expired) {
    if (await removeImageFile(ad.image_url)) removableIds.push(ad._id);
  }
  if (removableIds.length) {
    await Ad.deleteMany({ _id: { $in: removableIds }, expires_at: { $lte: now } });
  }
  return { fetched: expired.length, deleted: removableIds.length };
}

/** Deletes expired ads (file first, then document). Single-flight; safe to call concurrently / from several processes. */
function purgeExpiredAds() {
  if (mongoose.connection.readyState !== 1) return Promise.resolve(0);
  if (purgeInFlight) return purgeInFlight;
  purgeInFlight = (async () => {
    let total = 0;
    try {
      for (let i = 0; i < PURGE_MAX_BATCHES; i++) {
        const { fetched, deleted } = await purgeBatch(new Date());
        total += deleted;
        if (fetched < PURGE_BATCH_SIZE || deleted === 0) break;
      }
      if (total) console.log(`[ads] purged ${total} expired ad(s)`);
    } catch (e) {
      console.error('[ads] purge failed:', e.message);
    } finally {
      lastPurgeAt = Date.now();
      purgeInFlight = null;
    }
    return total;
  })();
  return purgeInFlight;
}

function schedulePurgeOnRead() {
  if (purgeInFlight || Date.now() - lastPurgeAt < QUERY_PURGE_THROTTLE_MS) return;
  purgeExpiredAds();
}

/**
 * Active ads only (expires_at > now), oldest first.
 * audience 'rider' | 'driver' -> that audience + 'both'; audience 'both' -> 'both' only;
 * audience undefined -> every ad (admin listing only; the public route always passes an audience).
 * Legacy spellings (e.g. 'all', 'drivers') and missing values are matched too.
 */
async function listActiveAds({ audience } = {}) {
  schedulePurgeOnRead();
  const nowMs = Date.now();
  const query = { expires_at: { $gt: new Date(nowMs) } };

  if (audience === 'rider' || audience === 'driver' || audience === 'both') {
    const bothOrUnset = [
      { target_audience: { $in: audienceSpellings('both') } },
      { target_audience: { $exists: false } },
      { target_audience: null },
    ];
    query.$or = audience === 'both'
      ? bothOrUnset
      : [{ target_audience: { $in: audienceSpellings(audience) } }, ...bothOrUnset];
  }

  const ads = await Ad.find(query)
    .sort({ created_at: 1, _id: 1 }) // oldest published first: the apps show ads in publish order
    .limit(MAX_ACTIVE_LISTED)
    .lean();
  return ads.map((ad) => toDto(ad, nowMs));
}

async function deleteAd(id) {
  const ad = await Ad.findById(id).lean();
  if (!ad) return false;
  if (await removeImageFile(ad.image_url)) {
    await Ad.deleteOne({ _id: id });
  } else {
    // Hide it immediately; the scheduled purge retries the file deletion.
    await Ad.updateOne({ _id: id }, { $set: { expires_at: new Date() } });
  }
  return true;
}

function startCleanupJob() {
  if (cleanupTimer) return cleanupTimer;
  cleanupTimer = setInterval(purgeExpiredAds, CLEANUP_INTERVAL_MS);
  cleanupTimer.unref();
  console.log(`[ads] cleanup job scheduled every ${CLEANUP_INTERVAL_MS / 60000} min`);
  return cleanupTimer;
}

module.exports = { createAd, listActiveAds, deleteAd, purgeExpiredAds, startCleanupJob };
