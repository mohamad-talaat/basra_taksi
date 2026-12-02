'use strict';

const IRAQ_OFFSET = '+03:00';
const TZ_SUFFIX_RE = /(Z|[+-]\d{2}:?\d{2})$/i;
const NAIVE_DATETIME_RE = /^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?$/;
const DATE_ONLY_RE = /^\d{4}-\d{2}-\d{2}$/;

/**
 * Parses a date input into an absolute instant. Strings with no timezone marker
 * (naive wall-clock) are interpreted as Asia/Baghdad (UTC+3, no DST) instead of the server's OS timezone.
 * Returns null for empty/invalid input.
 */
function parseIraqDate(value) {
  if (value === null || value === undefined || value === '') return null;
  if (value instanceof Date) return Number.isNaN(value.getTime()) ? null : value;
  if (typeof value === 'number') {
    const d = new Date(value);
    return Number.isNaN(d.getTime()) ? null : d;
  }
  if (typeof value !== 'string') return null;
  let s = value.trim();
  if (DATE_ONLY_RE.test(s)) s += `T00:00:00.000${IRAQ_OFFSET}`;
  else if (NAIVE_DATETIME_RE.test(s) && !TZ_SUFFIX_RE.test(s)) s = `${s.replace(' ', 'T')}${IRAQ_OFFSET}`;
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? null : d;
}

module.exports = { parseIraqDate, IRAQ_OFFSET };
