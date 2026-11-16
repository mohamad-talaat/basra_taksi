'use strict';
/**
 * scripts/app_pricing_test.js — 1.12: لا E11000 على `app_pricing` تحت التزامن، وشكل toLegacyFormat() كما هو.
 * يعمل بدون mongod (fake model بسلوك unique-_id) + فحوص Mongoose cast بدون اتصال.
 * تشغيل: node scripts/app_pricing_test.js
 */
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const models = require('../models');
const { getOrCreatePricing, upsertPricing, keyedSettingUpsert, retryOnDupKey, isDupKey } = require('../lib/app_pricing');

const S = models.AppSettings;
let passed = 0;
async function t(name, fn) {
  try { await fn(); passed++; console.log(`  ✅ ${name}`); } catch (e) { console.error(`  ❌ ${name}\n     ${e.stack || e}`); process.exitCode = 1; }
}
const tick = () => new Promise((r) => setImmediate(r));
const dupErr = () => Object.assign(new Error('E11000 duplicate key error collection: app_settings index: _id_ dup key: { _id: "app_pricing" }'), { code: 11000 });

/** fake model: unique `_id`، والـ upsert يتخلل event loop بين الفحص والإدراج (يحاكي سباق السيرفر) فيرمي E11000 للخاسر. */
function fakeModel({ failOtherWith } = {}) {
  const store = new Map();
  let upserts = 0;
  const hydrate = (id, extra = {}) => new S({ _id: id, ...extra });
  return {
    store, get upserts() { return upserts; },
    async findById(id) { await tick(); return store.has(id) ? store.get(id) : null; },
    async create(doc) { await tick(); if (store.has(doc._id)) throw dupErr(); const d = hydrate(doc._id, doc); store.set(doc._id, d); return d; },
    async findOneAndUpdate(filter, update, opts) {
      upserts++;
      if (failOtherWith) throw failOtherWith;
      const id = filter._id;
      const had = store.has(id);
      await tick();
      if (!had) {
        await tick();
        if (store.has(id)) throw dupErr(); // الخاسر في السباق
        store.set(id, hydrate(id, update.$setOnInsert || {}));
      }
      const doc = store.get(id);
      if (update.$set) Object.assign(doc, update.$set);
      return doc;
    },
    fromLegacyFormat: S.fromLegacyFormat,
  };
}
const norm = (o) => JSON.parse(JSON.stringify(o).replace(/"\d{4}-\d\d-\d\dT[\d:.]+Z"/g, '"<date>"'));

(async () => {
  console.log('\n[app_pricing] concurrency');

  await t('control: القديم (findById ثم create) يرمي E11000 تحت التزامن', async () => {
    const m = fakeModel();
    const old = async () => { const d = await m.findById('app_pricing'); return d || m.create({ _id: 'app_pricing' }); };
    const r = await Promise.allSettled(Array.from({ length: 10 }, old));
    assert.ok(r.some((x) => x.status === 'rejected' && isDupKey(x.reason)), 'the fake must reproduce the race');
  });

  await t('getOrCreatePricing: 25 استدعاء متزامن ⇒ لا رمي، كلها نفس المستند، إنشاء واحد', async () => {
    const m = fakeModel();
    const r = await Promise.allSettled(Array.from({ length: 25 }, () => getOrCreatePricing(m)));
    assert.deepStrictEqual(r.filter((x) => x.status === 'rejected').map((x) => x.reason.message), []);
    assert.strictEqual(m.store.size, 1);
    const docs = r.map((x) => x.value);
    assert.ok(docs.every((d) => d === m.store.get('app_pricing')));
  });

  await t('المستند موجود ⇒ fast path بلا أي upsert', async () => {
    const m = fakeModel();
    await getOrCreatePricing(m);
    const before = m.upserts;
    await Promise.all(Array.from({ length: 10 }, () => getOrCreatePricing(m)));
    assert.strictEqual(m.upserts, before);
  });

  await t('seed يُستعمل عند الإنشاء فقط (لا يلمس مستنداً موجوداً)', async () => {
    const m = fakeModel();
    const first = await getOrCreatePricing(m, { seed: { latestAppVersion: '9.9.9' } });
    assert.strictEqual(first.latestAppVersion, '9.9.9');
    const second = await getOrCreatePricing(m, { seed: { latestAppVersion: '1.1.1' } });
    assert.strictEqual(second.latestAppVersion, '9.9.9');
  });

  await t('خطأ غير E11000 يُرمى كما هو (لا ابتلاع)', async () => {
    const boom = Object.assign(new Error('network down'), { code: 6 });
    await assert.rejects(() => getOrCreatePricing(fakeModel({ failOtherWith: boom })), /network down/);
  });

  await t('E11000 دائم بلا مستند (حالة غير منطقية) يُرمى بدل إرجاع null', async () => {
    const m = fakeModel({ failOtherWith: dupErr() });
    await assert.rejects(() => getOrCreatePricing(m), (e) => isDupKey(e));
  });

  await t('upsertPricing: 25 PUT متزامن لمستند غير موجود ⇒ لا E11000 والنتيجة هي المستند نفسه', async () => {
    const m = fakeModel();
    const r = await Promise.allSettled(Array.from({ length: 25 }, (_, i) => upsertPricing(m, { latestAppVersion: `1.0.${i}` })));
    assert.deepStrictEqual(r.filter((x) => x.status === 'rejected').map((x) => x.reason.message), []);
    assert.strictEqual(m.store.size, 1);
  });

  await t('retryOnDupKey: يعيد مرة واحدة فقط ويمرّر الأخطاء الأخرى', async () => {
    let n = 0;
    assert.strictEqual(await retryOnDupKey(async () => { if (n++ === 0) throw dupErr(); return 'ok'; }), 'ok');
    n = 0;
    await assert.rejects(() => retryOnDupKey(async () => { n++; throw dupErr(); }), (e) => isDupKey(e));
    assert.strictEqual(n, 2);
    await assert.rejects(() => retryOnDupKey(async () => { throw new Error('x'); }), /x/);
  });

  console.log('\n[app_pricing] API shape (toLegacyFormat) — بلا تغيير');

  await t('toLegacyFormat للمستند الجديد = نفس مستند الـ defaults القديم (نفس المفاتيح والقيم)', async () => {
    const m = fakeModel();
    const viaHelper = await getOrCreatePricing(m);
    const legacyOld = new S({ _id: 'app_pricing' }).toLegacyFormat();
    assert.deepStrictEqual(norm(viaHelper.toLegacyFormat()), norm(legacyOld));
    assert.strictEqual(viaHelper.toLegacyFormat().id, 'app_pricing');
  });

  console.log('\n[app_pricing] Mongoose cast (بدون اتصال)');
  const setDefaults = require('mongoose/lib/helpers/setDefaultsOnInsert');
  const castUpdate = (filter, update, opts) => {
    const q = S.findOneAndUpdate(filter, update, opts);
    return setDefaults(q._conditions, S.schema, q.getUpdate(), { setDefaultsOnInsert: true, upsert: true });
  };

  await t('BUG الأصلي: upsert بمفتاح `id` مع setDefaultsOnInsert يحقن _id=app_pricing', async () => {
    const r = castUpdate({ id: 'rider_types' }, { $set: { id: 'rider_types', data: {} } }, { upsert: true, setDefaultsOnInsert: true });
    assert.strictEqual(r.$setOnInsert._id, 'app_pricing');
  });

  await t('الإصلاح: keyedSettingUpsert يحدد _id=المفتاح (و $or يطابق _id/id/settingKey)', async () => {
    const up = keyedSettingUpsert('rider_types', { id: 'rider_types', settingKey: 'rider_types', data: { a: 1 }, _id: 'evil' }, ['settingKey']);
    assert.deepStrictEqual(up.filter.$or, [{ _id: 'rider_types' }, { id: 'rider_types' }, { settingKey: 'rider_types' }]);
    assert.strictEqual(up.update.$set._id, undefined);
    const r = castUpdate(up.filter, up.update, up.options);
    assert.strictEqual(r.$setOnInsert._id, 'rider_types');
    assert.strictEqual(r.$set.id, 'rider_types');
  });

  await t('getOrCreatePricing: الـ defaults تُملأ عند الإنشاء بلا تعارض مسارات (بدون seed ومع seed)', async () => {
    for (const seed of [undefined, S.fromLegacyFormat({ updatedBy: 'x' })]) {
      const r = castUpdate({ _id: 'app_pricing' }, { $setOnInsert: seed ? { ...seed } : {} }, { upsert: true, setDefaultsOnInsert: true });
      const keys = Object.keys(r.$setOnInsert);
      assert.ok(keys.length > 0, 'defaults/seed must be present');
      assert.strictEqual(r.$setOnInsert._id, undefined, '_id comes from the filter');
      const conflict = keys.find((a) => keys.some((b) => b !== a && b.startsWith(a + '.')));
      assert.strictEqual(conflict, undefined, `path conflict at ${conflict}`);
      if (!seed) assert.ok(keys.some((k) => k.startsWith('pricing')));
    }
  });

  console.log('\n[app_pricing] hygiene');

  await t('models_settings_new.js (نموذج مكرر بنفس الـ _id) غير مستورد في أي مكان', async () => {
    const root = path.join(__dirname, '..');
    const hits = [];
    (function walk(dir) {
      for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
        if (e.name === 'node_modules' || e.name === '.git') continue;
        const p = path.join(dir, e.name);
        if (e.isDirectory()) walk(p);
        else if (e.name.endsWith('.js') && e.name !== 'models_settings_new.js' && e.name !== 'app_pricing_test.js'
          && /models_settings_new/.test(fs.readFileSync(p, 'utf8'))) hits.push(path.relative(root, p));
      }
    }(root));
    assert.deepStrictEqual(hits, []);
  });

  console.log(`\n══ ${passed} passed ══`);
  process.exit(process.exitCode || 0);
})();
