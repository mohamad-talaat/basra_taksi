'use strict';

const ADS_IMAGE_PATH = /^\/uploads\/ads\/([A-Za-z0-9._-]{1,200}\.(?:jpe?g|png|webp))$/i;
const MAX_URL_LENGTH = 2048;

function parseHttpUrl(value) {
  try {
    const url = new URL(value);
    return (url.protocol === 'http:' || url.protocol === 'https:') && url.hostname ? url : null;
  } catch (_) {
    return null;
  }
}

/** File name inside uploads/ads for an uploaded ad image URL, or null if the URL is not an ads upload. */
function adImageFileName(imageUrl) {
  if (typeof imageUrl !== 'string' || imageUrl.length > MAX_URL_LENGTH) return null;
  const url = parseHttpUrl(imageUrl);
  const match = url && ADS_IMAGE_PATH.exec(url.pathname);
  return match ? match[1] : null;
}

/** Optional link: empty/missing -> { value: null }; invalid -> { error }. */
function normalizeLinkUrl(raw) {
  if (raw === undefined || raw === null) return { value: null };
  if (typeof raw !== 'string') return { error: 'link_url must be a string' };
  const trimmed = raw.trim();
  if (!trimmed) return { value: null };
  if (trimmed.length > MAX_URL_LENGTH || !parseHttpUrl(trimmed)) {
    return { error: 'link_url must be a valid http(s) URL' };
  }
  return { value: trimmed };
}

module.exports = { adImageFileName, normalizeLinkUrl };
