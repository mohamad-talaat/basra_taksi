// Shared by server.js (unified ratings) and dashboard_endpoints.js (ratings summary).
// ---- Rating tags ------------------------------------------------------------------------------
// The apps let the user pick a preset reason (these exact strings, see trip_rating_view.dart) and store it
// as `tags: [reason]` (older docs: comment = "<reason>" or "<reason> - <free text>").
const KNOWN_RATING_TAGS = [
  'سلوك غير لائق', 'تأخر عن الموعد', 'أمر بالسير في طريق خاطئ', 'أزعج أثناء الرحلة',
  'لم يدفع المبلغ بالكامل', 'طلب تعديل الوجهة', 'تحدث بطريقة غير محترمة', 'ترك مخلفات',
  'تأخر قليلًا', 'مكالمة طويلة', 'لم يكن واضحًا في الوجهة',
  'جيد جدًا', 'لطيف', 'هادئ', 'ممتاز', 'مهذب جدًا', 'تجربة رائعة', 'دفع إكرامية',
  'قيادة خطيرة', 'معاملة سيئة', 'سيارة غير نظيفة', 'رائحة كريهة',
  'تأخر كثير', 'عدم اتباع المسار', 'مكيف لا يعمل', 'سيارة قديمة',
  'محادثة مزعجة', 'موسيقى عالية', 'توقف غير مبرر',
  'قيادة جيدة', 'سيارة مقبولة', 'يعرف الطريق',
  'قيادة ممتازة', 'سيارة نظيفة ومريحة', 'سائق محترف', 'خدمة رائعة',
];
// Free-text fallback: same meaning -> same tag (only used when no preset tag was found)
const RATING_KEYWORDS = [
  ['سائق ممتاز', /(ممتاز|رائع|محترف|احسن|أحسن|الله يعطيك)/],
  ['سيارة نظيفة', /(نظيف|نظافة|رائحة طيبة|ريحة حلوة)/],
  ['قيادة آمنة', /(آمن|امن|هادئ|هادي|سياقة حلوة|قيادة جيدة)/],
  ['وقت الوصول', /(وصل بسرعة|سريع|بالوقت|بوقته|دقيق في الموعد)/],
  ['تأخر', /(تأخر|تاخر|تأخير|متأخر)/],
  ['معاملة سيئة', /(سيئ|سيء|وقح|قليل أدب|قليل ادب|مزعج|معاملة)/],
  ['قيادة خطيرة', /(خطر|سرعة عالية|تهور|متهور)/],
];
function splitRatingComment(comment) {
  const c = String(comment || '').trim();
  for (const t of KNOWN_RATING_TAGS) {
    if (c === t) return { tag: t, text: '' };
    if (c.startsWith(t + ' - ')) return { tag: t, text: c.slice(t.length + 3).trim() };
  }
  return { tag: null, text: c };
}
function extractRatingTags(d) {
  const tags = new Set();
  if (Array.isArray(d.tags)) d.tags.forEach((t) => { if (t) tags.add(String(t)); });
  const { tag, text } = splitRatingComment(d.comment);
  if (tag) tags.add(tag);
  if (!tags.size && text) {
    for (const [name, re] of RATING_KEYWORDS) if (re.test(text)) tags.add(name);
  }
  return [...tags];
}

module.exports = { KNOWN_RATING_TAGS, RATING_KEYWORDS, splitRatingComment, extractRatingTags };
