'use strict';
const fs = require('fs');
const path = require('path');

const UPLOADS_ROOT = path.resolve(__dirname, '..', 'uploads');
const DELETED_DISPLAY_NAME = 'مستخدم محذوف';
const MAX_SCAN_DEPTH = 4;

/** Profile, contact, location, document and vehicle fields that identify a person. */
const PII_FIELDS = [
  'email', 'phone', 'profileImage', 'fcmToken', 'emergencyContact',
  'address', 'birthDate', 'dateOfBirth', 'nationalId', 'idNumber', 'licenseNumber',
  'currentLat', 'currentLng', 'geohash', 'lastLocationUpdate', 'lastSeen',
  'carImage', 'carModel', 'carColor', 'vehicleYear',
  'plateLetter', 'plateNumber', 'provinceCode', 'provinceName',
  'drivingLicenseImage', 'drivingLicenseImageBack',
  'nationalIdImage', 'nationalIdImageBack',
  'vehicleRegistrationImageFront', 'vehicleRegistrationImageBack',
  'ownershipDocumentImage', 'stickerImageUrl',
];

function collectUploadUrls(value, found = new Set(), depth = 0) {
  if (depth > MAX_SCAN_DEPTH || value == null) return found;
  if (typeof value === 'string') {
    if (value.includes('/uploads/')) found.add(value);
  } else if (Array.isArray(value)) {
    value.forEach((item) => collectUploadUrls(item, found, depth + 1));
  } else if (typeof value === 'object') {
    Object.values(value).forEach((item) => collectUploadUrls(item, found, depth + 1));
  }
  return found;
}

function resolveUploadPath(url) {
  const match = /\/uploads\/([^?#]+)/.exec(url);
  if (!match) return null;
  try {
    const target = path.resolve(UPLOADS_ROOT, decodeURIComponent(match[1]));
    return target.startsWith(UPLOADS_ROOT + path.sep) ? target : null;
  } catch (_) {
    return null;
  }
}

async function removeUploadedFiles(urls) {
  const targets = [...new Set([...urls].map(resolveUploadPath).filter(Boolean))];
  const results = await Promise.allSettled(targets.map((target) => fs.promises.unlink(target)));
  return results.filter((result) => result.status === 'fulfilled').length;
}

/** Trips are kept for accounting, but the denormalised contact details of the deleted user are wiped. */
async function scrubTripSnapshots(models, uid) {
  const options = { withDeleted: true };
  await Promise.all([
    models.Trip.updateMany(
      { riderId: uid },
      { $set: { riderName: DELETED_DISPLAY_NAME }, $unset: { riderPhone: '', notes: '' } },
    ).setOptions(options),
    models.Trip.updateMany(
      { driverId: uid },
      { $set: { driverName: DELETED_DISPLAY_NAME }, $unset: { driverPhone: '' } },
    ).setOptions(options),
  ]);
}

/**
 * Irreversibly strips personal data from a (soft-deleted) account while keeping the
 * financial skeleton (id, userType, balance, counters) required for bookkeeping.
 */
async function anonymizeAccount(models, uid) {
  const user = await models.User.findOne({ uid }).setOptions({ withDeleted: true }).lean();
  if (!user) return { found: false, filesRemoved: 0 };

  const uploadUrls = collectUploadUrls(user);
  const unset = Object.fromEntries(PII_FIELDS.map((field) => [field, '']));

  await models.User.updateOne({ uid }, {
    $set: {
      name: DELETED_DISPLAY_NAME,
      isActive: false,
      isOnline: false,
      isAvailable: false,
      additionalData: { isOnline: false, isAvailable: false },
      anonymizedAt: new Date(),
    },
    $unset: unset,
  }).setOptions({ withDeleted: true });

  await scrubTripSnapshots(models, uid);
  const filesRemoved = await removeUploadedFiles(uploadUrls);
  return { found: true, filesRemoved };
}

module.exports = { anonymizeAccount, PII_FIELDS, DELETED_DISPLAY_NAME };
