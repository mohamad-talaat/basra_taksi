'use strict';
const mongoose = require('mongoose');

const AD_LIFETIME_MS = 24 * 60 * 60 * 1000;
const AD_AUDIENCES = ['both', 'rider', 'driver'];

// Accepted spellings (new + legacy) -> canonical value. Anything unknown/missing is treated as 'both'.
const AUDIENCE_ALIASES = {
  both: 'both', all: 'both', everyone: 'both',
  rider: 'rider', riders: 'rider', passenger: 'rider', passengers: 'rider',
  driver: 'driver', drivers: 'driver', captain: 'driver', captains: 'driver',
};

/** Canonical audience for a raw value, or null when the value is not a recognised spelling. */
function parseAudience(raw) {
  if (typeof raw !== 'string') return null;
  return AUDIENCE_ALIASES[raw.trim().toLowerCase()] || null;
}

/** Every stored spelling that maps to [canonical] (used to match legacy documents in queries). */
function audienceSpellings(canonical) {
  return Object.keys(AUDIENCE_ALIASES).filter((k) => AUDIENCE_ALIASES[k] === canonical);
}

const AdSchema = new mongoose.Schema(
  {
    _id: { type: String, required: true },
    image_url: { type: String, required: true },
    link_url: { type: String, default: null },
    target_audience: {
      type: String,
      enum: AD_AUDIENCES,
      default: 'both',
      index: true,
    },
    created_at: { type: Date, required: true, default: Date.now },
    expires_at: { type: Date, required: true, index: true },
  },
  { collection: 'ads', versionKey: false }
);

AdSchema.index({ created_at: -1 });

// Deliberately no TTL index: the cleanup job must delete the image file BEFORE the document,
// otherwise a Mongo-side TTL purge would orphan the uploaded file on disk.
const Ad = mongoose.models.Ad || mongoose.model('Ad', AdSchema);

module.exports = { Ad, AD_LIFETIME_MS, AD_AUDIENCES, parseAudience, audienceSpellings };
