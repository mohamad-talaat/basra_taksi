'use strict';
const mongoose = require('mongoose');

const AD_LIFETIME_MS = 24 * 60 * 60 * 1000;
const AD_AUDIENCES = ['both', 'rider', 'driver'];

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

module.exports = { Ad, AD_LIFETIME_MS, AD_AUDIENCES };
