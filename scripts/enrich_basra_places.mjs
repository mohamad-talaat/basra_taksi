// Enriches assets/data/basra_places.json with REAL OpenStreetMap data.
// No coordinate is typed by hand: every point comes from an OSM node/way.
//
// Sources
//   1) Overpass snapshot cached by build_basra_gazetteer.mjs
//      ($TMP/basra_gaz_cache, OSM base 2026-11-23): place nodes + named roads.
//   2) Photon (photon.komoot.io - OSM geocoder): reverse/forward harvests
//      around each target district centre (public Overpass is down: 502/timeouts).
//
// What it fixes
//   * Same-name areas far apart used to collapse into one (الجمهورية of Zubair
//     won over الجمهورية of Basra). They are now kept and suffixed with the
//     locality: "الجمهورية - البصرة" / "الجمهورية - الزبير".
//   * Adds real streets, squares, schools, mosques, hospitals, markets... for
//     the districts that were almost empty (العشار, الجمهورية, الرباط, ...).
//
// It only ADDS (and renames far-duplicate areas); existing items stay.
// Re-running is idempotent. Photon answers are cached in $TMP/basra_photon_cache.
//
// Usage: node scripts/enrich_basra_places.mjs [--dry]
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const DRY = process.argv.includes('--dry');
const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const FILE = join(ROOT, 'assets', 'data', 'basra_places.json');
const OVERPASS_CACHE = join(tmpdir(), 'basra_gaz_cache');
const PHOTON_CACHE = join(tmpdir(), 'basra_photon_cache');
const PHOTON = 'https://photon.komoot.io';
const UA = 'basra-taksi-gazetteer/2.1 (build script)';
const METRO = { s: 30.33, w: 47.58, n: 30.7, e: 48.1 };
const NEAR_KM = 3;
const GAP_MS = 1200;

// Districts to enrich (names only - centres come from OSM data below).
const TARGETS = [
  'الجمهورية', 'العشار', 'الطويسة', 'التميمية', 'الرباط', 'البراضية',
  'البراضعية', 'المعقل', 'القبلة', 'الجبيلة', 'الحيانية', 'التنومة', 'كوت الحجاج',
];
// Names that must be searchable even when OSM has no `place` node for them.
const NAME_HARVEST = [...TARGETS, 'الجزائر', 'حي الحسين'];
// Place nodes looked up on Photon when the Overpass cache lacks them.
const PLACE_LOOKUP = ['الجبيلة', 'البراضعية', 'الجزائر', 'الحسين'];
// OSM node ids of the localities used to suffix same-name areas.
const LOCALITY_NODES = { 428339490: 'البصرة', 237489444: 'الزبير', 2487918582: 'أبو الخصيب' };
const LOCALITY_NAMES = Object.values(LOCALITY_NODES);

// ---------- helpers ----------
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const AR = /[\u0600-\u06FF]/;
const LATIN = /[A-Za-z]/;
const clean = (s) => (typeof s === 'string' ? s.replace(/\s+/g, ' ').trim() : '');
const pickName = (...c) => {
  for (const v of c) {
    const s = clean(v);
    if (s && AR.test(s) && !LATIN.test(s) && s.length >= 3 && !/^[\d\s]/.test(s)) return s;
  }
  return null;
};
const norm = (s) =>
  s.replace(/[أإآ]/g, 'ا').replace(/ى/g, 'ي').replace(/ة/g, 'ه').replace(/\s+/g, ' ').trim().toLowerCase();
// Names that carry a fixed, hand-chosen suffix (never renamed by the duplicate-name pass).
const FIXED_NAMES = new Set(['حي الحسين - القرنة', 'حي الحسين - البصرة']);
const baseOf = (name) => name.replace(new RegExp(` - (${[...LOCALITY_NAMES, 'القرنة'].join('|')})$`), '');
const keyOf = (name) => {
  const n = norm(baseOf(name));
  return n.startsWith('ال') && n.length > 3 ? n.slice(2) : n;
};
const km = (a, b) => {
  const r = Math.PI / 180;
  const dx = (a.lng - b.lng) * Math.cos(((a.lat + b.lat) / 2) * r);
  return Math.sqrt(dx * dx + (a.lat - b.lat) ** 2) * 111.32;
};
const inMetro = (p) => p.lat >= METRO.s && p.lat <= METRO.n && p.lng >= METRO.w && p.lng <= METRO.e;
// Province-wide region (districts and qadaas outside the city metro box).
const PROV = { s: 29.85, w: 47.3, n: 31.1, e: 48.65 };
const inRegion = (p) => p.lat >= PROV.s && p.lat <= PROV.n && p.lng >= PROV.w && p.lng <= PROV.e;
const r6 = (x) => +x.toFixed(6);
const nameKind = (name, fallback) =>
  /^(جسر|مجسر|الجسر)/.test(name) ? 'bridge'
    : /^(ساحة|الساحة|دوار|تقاطع)/.test(name) ? 'square'
      : fallback;
const kindClass = (k) => (k === 'street' || k === 'bridge' || k === 'square' ? 'road' : k);

// ---------- load existing ----------
const base = JSON.parse(readFileSync(FILE, 'utf8'));
const items = base.items.map((i) => ({ ...i }));
// "حي الحسين" at (31.02, 47.43) is the Qurna one; the rider-facing one lives in Basra city (Al-Hayaniya).
for (const it of items) {
  if (it.k === 'area' && it.n === 'حي الحسين' && it.lat > 30.9) it.n = 'حي الحسين - القرنة';
}
for (const it of items) {
  if (it.d === 'حي الحسين') it.d = 'حي الحسين - القرنة';
}
console.log('existing items:', items.length);
const before = items.length;

// ---------- Overpass cache (areas + roads) ----------
const cacheFiles = existsSync(OVERPASS_CACHE)
  ? readdirSync(OVERPASS_CACHE).filter((f) => /^\d+\.json$/.test(f)).sort((a, b) => parseInt(a) - parseInt(b))
  : [];
const cacheEls = [];
let osmBase = base.osmBase ?? null;
for (const f of cacheFiles) {
  const j = JSON.parse(readFileSync(join(OVERPASS_CACHE, f), 'utf8'));
  osmBase = j.osm3s?.timestamp_osm_base ?? osmBase;
  cacheEls.push(...j.elements);
}
console.log('overpass cache files:', cacheFiles.length, 'elements:', cacheEls.length);

const localities = [];
for (const e of cacheEls) {
  if (e.type === 'node' && LOCALITY_NODES[e.id]) {
    localities.push({ name: LOCALITY_NODES[e.id], lat: e.lat, lng: e.lon });
  }
}
if (localities.length < LOCALITY_NAMES.length) {
  throw new Error('locality nodes missing from Overpass cache; run build_basra_gazetteer.mjs first');
}
const localityOf = (p) => localities.reduce((a, b) => (km(p, a) <= km(p, b) ? a : b)).name;

// ---------- Photon ----------
mkdirSync(PHOTON_CACHE, { recursive: true });
let netCalls = 0;
async function photon(pathAndQuery) {
  const url = PHOTON + pathAndQuery;
  const file = join(PHOTON_CACHE, createHash('sha1').update(url).digest('hex') + '.json');
  if (existsSync(file)) return JSON.parse(readFileSync(file, 'utf8'));
  let last;
  for (let attempt = 0; attempt < 5; attempt++) {
    try {
      await sleep(GAP_MS * (attempt + 1));
      netCalls++;
      const res = await fetch(url, { headers: { 'User-Agent': UA }, signal: AbortSignal.timeout(30000) });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const json = await res.json();
      if (!Array.isArray(json.features)) throw new Error('no features');
      writeFileSync(file, JSON.stringify(json));
      return json;
    } catch (e) {
      last = e;
      console.error(`  photon retry ${attempt + 1}: ${e.message}`);
    }
  }
  console.error('  photon gave up:', last?.message);
  return { features: [] };
}
const feat = (f) => {
  const p = f.properties ?? {};
  const [lng, lat] = f.geometry.coordinates;
  return { p, lat, lng, o: `${(p.osm_type ?? '?').toLowerCase()}${p.osm_id}` };
};
const BBOX = `${METRO.w},${METRO.s},${METRO.e},${METRO.n}`;

// ---------- 1) Areas ----------
const PLACE_RANK = { city: 0, town: 0, suburb: 0, quarter: 1, neighbourhood: 1, village: 2 };
let areas = items
  .filter((i) => i.k === 'area')
  .map((i) => ({ item: i, name: i.n, lat: i.lat, lng: i.lng }));
const candidates = [];
for (const e of cacheEls) {
  const t = e.tags ?? {};
  if (e.type !== 'node' || !(t.place in PLACE_RANK)) continue;
  const name = pickName(t['name:ar'], t.name);
  if (!name || name === 'بصرة') continue;
  const p = { lat: e.lat, lng: e.lon };
  if (!inMetro(p)) continue;
  candidates.push({ name, lat: e.lat, lng: e.lon, o: `n${e.id}`, rank: PLACE_RANK[t.place] });
}
for (const q of PLACE_LOOKUP) {
  const j = await photon(`/api/?q=${encodeURIComponent(q)}&limit=10&lang=default&bbox=${BBOX}&osm_tag=place`);
  for (const f of j.features) {
    const { p, lat, lng, o } = feat(f);
    const name = pickName(p.name);
    if (!name || !inMetro({ lat, lng })) continue;
    if (!['village', 'suburb', 'neighbourhood', 'quarter', 'town', 'city'].includes(p.osm_value)) continue;
    if (keyOf(name) !== keyOf(q)) continue;
    candidates.push({ name, lat, lng, o, rank: PLACE_RANK[p.osm_value] ?? 2 });
  }
}
candidates.sort((a, b) => a.rank - b.rank);
const newAreas = [];
for (const c of candidates) {
  const same = [...areas, ...newAreas].filter((a) => keyOf(a.name) === keyOf(c.name));
  if (same.some((a) => km(a, c) <= NEAR_KM)) continue; // same place already known
  newAreas.push(c);
}
areas = [...areas, ...newAreas];

// Far duplicates (same name, > 3 km apart) get "name - locality".
const renamed = new Map(); // old name -> [{name, lat, lng}]
const byKey = new Map();
for (const a of areas) {
  const k = keyOf(a.name);
  if (!byKey.has(k)) byKey.set(k, []);
  byKey.get(k).push(a);
}
const droppedAreas = new Set();
for (const group of byKey.values()) {
  if (group.length < 2) continue;
  const seenNames = new Set();
  for (const a of group) {
    if (FIXED_NAMES.has(a.name)) { seenNames.add(a.name); continue; }
    const target = `${baseOf(a.name)} - ${localityOf(a)}`;
    if (seenNames.has(target)) { droppedAreas.add(a); continue; }
    seenNames.add(target);
    if (a.name !== target) {
      const old = a.name;
      a.name = target;
      if (!renamed.has(old)) renamed.set(old, []);
      renamed.get(old).push(a);
    }
  }
}
areas = areas.filter((a) => !droppedAreas.has(a));
for (const a of areas) if (a.item) a.item.n = a.name;
// Existing items that pointed at a renamed district follow the nearest one.
for (const it of items) {
  const list = it.d ? renamed.get(it.d) : null;
  if (!list) continue;
  it.d = list.reduce((x, y) => (km(it, x) <= km(it, y) ? x : y)).name;
}
for (const a of newAreas) {
  if (droppedAreas.has(a)) continue;
  items.push({ n: a.name, d: a.name, k: 'area', lat: r6(a.lat), lng: r6(a.lng), o: a.o });
}
for (const it of items) if (it.k === 'area') it.d = it.n;
console.log('areas now:', areas.length, '(new:', newAreas.filter((a) => !droppedAreas.has(a)).length, ') renamed:', [...renamed.keys()].join(' | '));

const nearestArea = (p, maxKm = 4) => {
  let best = null;
  let bd = Infinity;
  for (const a of areas) {
    const x = km(p, a);
    if (x < bd) { bd = x; best = a; }
  }
  return bd <= maxKm ? best.name : null;
};

// ---------- index for duplicate checks ----------
const index = new Map();
const addIndex = (it) => {
  const k = keyOf(it.n);
  if (!index.has(k)) index.set(k, []);
  index.get(k).push(it);
};
items.forEach(addIndex);
const isDup = (n, k, p, maxKm) =>
  (index.get(keyOf(n)) ?? []).some((o) => kindClass(o.k) === kindClass(k) && km(o, p) <= maxKm);
const accept = (it, maxKm) => {
  if (!inRegion(it) || isDup(it.n, it.k, it, maxKm)) return false;
  const row = { n: it.n, d: it.d ?? nearestArea(it), k: it.k, lat: r6(it.lat), lng: r6(it.lng) };
  if (it.o) row.o = it.o;
  items.push(row);
  addIndex(row);
  return true;
};

// ---------- 2) Streets from the Overpass cache ----------
const HW_RANK = { motorway: 0, trunk: 0, primary: 1, secondary: 2, tertiary: 3, unclassified: 4, residential: 5, living_street: 5 };
const centerOf = (e) => (e.type === 'node' ? { lat: e.lat, lng: e.lon } : e.center ? { lat: e.center.lat, lng: e.center.lon } : null);
const groups = new Map();
for (const e of cacheEls) {
  const t = e.tags ?? {};
  if (!(t.highway in HW_RANK)) continue;
  const name = pickName(t['name:ar'], t.name);
  const c = centerOf(e);
  if (!name || !c || !inMetro(c)) continue;
  const d = nearestArea(c);
  const key = `${d ?? ''}|${name}`;
  if (!groups.has(key)) groups.set(key, { name, d, pts: [], rank: 9, o: `${e.type[0]}${e.id}` });
  const g = groups.get(key);
  g.pts.push(c);
  g.rank = Math.min(g.rank, HW_RANK[t.highway]);
}
let fromCache = 0;
for (const g of groups.values()) {
  if (g.rank >= 4 && g.pts.length < 2) continue;
  const m = {
    lat: g.pts.reduce((s, p) => s + p.lat, 0) / g.pts.length,
    lng: g.pts.reduce((s, p) => s + p.lng, 0) / g.pts.length,
  };
  const pt = g.pts.reduce((a, b) => (km(a, m) <= km(b, m) ? a : b));
  if (accept({ n: g.name, d: g.d, k: nameKind(g.name, 'street'), lat: pt.lat, lng: pt.lng, o: g.o }, 1.5)) fromCache++;
}
console.log('streets added from Overpass cache:', fromCache);

// ---------- 3) Photon harvest around the district centres ----------
const centres = [];
for (const t of TARGETS) {
  for (const a of areas) {
    if (keyOf(a.name) !== keyOf(t)) continue;
    if (localityOf(a) !== 'البصرة') continue; // Basra city only
    if (!centres.some((c) => km(c, a) < 0.05)) centres.push({ name: a.name, lat: a.lat, lng: a.lng });
  }
}
console.log('centres:', centres.map((c) => `${c.name}@${c.lat.toFixed(4)},${c.lng.toFixed(4)}`).join(' | '));

const REV = [
  ['highway', 50], ['amenity:hospital', 8], ['amenity:clinic', 10], ['amenity:school', 14],
  ['amenity:university', 5], ['amenity:college', 5], ['amenity:place_of_worship', 16],
  ['amenity:marketplace', 8], ['shop:mall', 5], ['leisure:park', 8], ['tourism:hotel', 8],
  ['amenity:police', 6], ['place:square', 8], ['junction:roundabout', 8],
];

function classify(p, name, allowExtra = false) {
  const key = p.osm_key;
  const val = p.osm_value;
  if (key === 'highway') {
    if (val === 'motorway_junction') return /^(تقاطع|ساحة|دوار)/.test(name) ? { k: 'square', rank: 2 } : null;
    if (!(val in HW_RANK)) return null;
    return { k: nameKind(name, 'street'), rank: HW_RANK[val] };
  }
  if ((key === 'place' && val === 'square') || (key === 'junction' && val === 'roundabout')) return { k: 'square', rank: 2 };
  if (key === 'man_made' && val === 'bridge') return { k: 'bridge', rank: 2 };
  if (key === 'amenity') {
    if (val === 'hospital') return /مستشفى|مستشفي/.test(name) ? { k: 'hospital', rank: 1 } : null;
    if (val === 'clinic') return /مركز صحي|مستوصف|مجمع صحي/.test(name) ? { k: 'landmark', rank: 3 } : null;
    if (val === 'school') return /مدرسة|اعدادية|إعدادية|ثانوية|متوسطة|معهد/.test(name) ? { k: 'education', rank: 3 } : null;
    if (val === 'university' || val === 'college') return { k: 'education', rank: 1 };
    if (val === 'marketplace') return { k: 'market', rank: 2 };
    if (val === 'place_of_worship') return /جامع|مسجد|حسينية|مرقد|مقام/.test(name) ? { k: 'mosque', rank: 4 } : null;
    if (val === 'police') return /مركز شرطة|مديرية|قيادة|مخفر/.test(name) ? { k: 'landmark', rank: 3 } : null;
    if (val === 'fuel' && allowExtra) return { k: 'landmark', rank: 5 };
  }
  if (key === 'shop' && val === 'mall') return { k: 'market', rank: 2 };
  if (key === 'leisure') {
    if (val === 'park' || val === 'garden') return { k: 'park', rank: 3 };
    if (allowExtra && ['pitch', 'stadium', 'sports_centre'].includes(val)) return { k: 'landmark', rank: 4 };
  }
  if (key === 'tourism' && ['hotel', 'attraction', 'museum'].includes(val)) return { k: 'landmark', rank: 3 };
  return null;
}

const harvested = new Map(); // osm id -> candidate
for (const c of centres) {
  for (const [tag, limit] of REV) {
    const j = await photon(
      `/reverse?lon=${c.lng}&lat=${c.lat}&radius=${NEAR_KM}&limit=${limit}&osm_tag=${encodeURIComponent(tag)}&lang=default`,
    );
    for (const f of j.features) {
      const { p, lat, lng, o } = feat(f);
      const name = pickName(p.name);
      if (!name || !inMetro({ lat, lng })) continue;
      const cl = classify(p, name);
      if (!cl) continue;
      const nearest = centres.reduce((a, b) => (km({ lat, lng }, a) <= km({ lat, lng }, b) ? a : b));
      if (km({ lat, lng }, nearest) > NEAR_KM + 0.2) continue;
      const prev = harvested.get(o);
      if (!prev) harvested.set(o, { n: name, k: cl.k, rank: cl.rank, lat, lng, o, centre: nearest.name });
    }
  }
  console.log(`harvested around ${c.name}: total candidates ${harvested.size}`);
}

// Streets: one entry per (centre, name), nearest segment to the mean point.
const QUOTA = { street: 16, hospital: 3, education: 5, market: 4, mosque: 4, park: 2, square: 4, bridge: 2, landmark: 5 };
const perCentre = new Map();
const streetGroups = new Map();
for (const h of harvested.values()) {
  if (h.k === 'street') {
    const key = `${h.centre}|${keyOf(h.n)}`;
    if (!streetGroups.has(key)) streetGroups.set(key, { ...h, pts: [], rank: 9 });
    const g = streetGroups.get(key);
    g.pts.push({ lat: h.lat, lng: h.lng, o: h.o });
    g.rank = Math.min(g.rank, h.rank);
  } else {
    const key = `${h.centre}|${h.k}`;
    if (!perCentre.has(key)) perCentre.set(key, []);
    perCentre.get(key).push(h);
  }
}
const centreOf = (name) => centres.find((c) => c.name === name);
for (const g of streetGroups.values()) {
  const m = {
    lat: g.pts.reduce((s, p) => s + p.lat, 0) / g.pts.length,
    lng: g.pts.reduce((s, p) => s + p.lng, 0) / g.pts.length,
  };
  const pt = g.pts.reduce((a, b) => (km(a, m) <= km(b, m) ? a : b));
  if (g.rank >= 4 && g.pts.length < 2 && !/^(شارع|طريق)/.test(g.n)) continue;
  const key = `${g.centre}|street`;
  if (!perCentre.has(key)) perCentre.set(key, []);
  perCentre.get(key).push({ ...g, lat: pt.lat, lng: pt.lng, o: pt.o });
}
let fromPhoton = 0;
for (const [key, list] of perCentre) {
  const [cname, kind] = key.split('|');
  const c = centreOf(cname);
  list.sort((a, b) => a.rank - b.rank || km(a, c) - km(b, c));
  let taken = 0;
  for (const h of list) {
    if (taken >= QUOTA[kind]) break;
    if (accept(h, kind === 'street' ? 1.5 : 0.5)) { taken++; fromPhoton++; }
  }
}
console.log('items added from Photon area harvest:', fromPhoton);

// Real features that carry the target names (covers districts without a place node).
let fromNames = 0;
const focus = { lat: (METRO.s + METRO.n) / 2, lng: (METRO.w + METRO.e) / 2 };
for (const q of NAME_HARVEST) {
  const j = await photon(
    `/api/?q=${encodeURIComponent(q)}&limit=25&lang=default&bbox=${BBOX}&lat=${focus.lat}&lon=${focus.lng}`,
  );
  const phrase = norm(q);
  let taken = 0;
  for (const f of j.features) {
    if (taken >= 8) break;
    const { p, lat, lng, o } = feat(f);
    const name = pickName(p.name);
    if (!name || !inMetro({ lat, lng }) || p.osm_key === 'place') continue;
    // "حي X" must appear as written; a bare district name may appear without "ال".
    const hit = norm(name).includes(phrase) || (!q.startsWith('حي ') && keyOf(name).includes(keyOf(q)));
    if (!hit) continue;
    const cl = classify(p, name, true);
    if (!cl) continue;
    if (accept({ n: name, k: cl.k, lat, lng, o }, cl.k === 'street' ? 1.5 : 0.3)) { taken++; fromNames++; }
  }
}
console.log('items added from name harvest:', fromNames);

// ---------- 4) Province balance: every district / qadaa gets real items ----------
const BALANCE_MIN = 8;
const BALANCE = {
  'الزبير': [], 'أبو الخصيب': ['ابي الخصيب'], 'التنومة': [], 'شط العرب': [], 'الهارثة': ['الهارثه', 'هارثة'],
  'كرمة علي': ['كرمه علي'], 'القرنة': [], 'خور الزبير': [], 'سفوان': [], 'أم قصر': ['ام قصر'],
  'القبلة': [], 'المعقل': [], 'البراضعية': ['البراضيه', 'البراضية'], 'الموفقية': [], 'الجبيلة': [],
  'الجزائر': [], 'الطويسة': [], 'الرباط': [], 'التميمية': [], 'حي الحسين': ['الحسين'],
  'الحيانية': [], 'الكزيزة': [], '5 ميل': ['خمس ميل'], 'حمدان': ['الحمدان'], 'بريهة': [],
  'مناوي باشا': [], 'الأصمعي': [], 'مناوي لجم': ['مناوي اللجم'], 'الصبخة': ['الصبخ', 'صبخة العرب'],
  'المهندسين': [], 'الجمعيات': [], 'الجمهورية': [], 'العشار': [],
  'الفاو': [], 'المدينة': [], 'الدير': [],
};
const core = (s) => {
  const k = keyOf(s.replace(/\s*\([^)]*\)/g, '')).replace(/^(حي|منطقه|ناحيه|قضاء|مدينه) /, '');
  return k.startsWith('ال') && k.length > 3 ? k.slice(2) : k;
};
const PLACE_VALUES = new Set(['village', 'suburb', 'neighbourhood', 'quarter', 'town', 'city', 'hamlet', 'locality', 'borough']);
const arName = (v) => {
  const s = clean(v);
  return s && AR.test(s) && !LATIN.test(s) ? s : null;
};
const PROV_BBOX = `${PROV.w},${PROV.s},${PROV.e},${PROV.n}`;
const BASRA_C = { lat: 30.5085, lng: 47.7835 };
const countFor = (c) => items.filter((i) => i.k !== 'area' && (i.d === c.name || km(i, c) <= 2)).length;
const QUOTA2 = { street: 10, hospital: 3, education: 4, market: 3, mosque: 4, park: 2, square: 3, bridge: 2, landmark: 4 };

async function harvestCentre(c, radius) {
  const cand = new Map();
  for (const [tag, limit] of REV) {
    const j = await photon(
      `/reverse?lon=${c.lng}&lat=${c.lat}&radius=${radius}&limit=${limit}&osm_tag=${encodeURIComponent(tag)}&lang=default`,
    );
    for (const f of j.features) {
      const { p, lat, lng, o } = feat(f);
      const name = pickName(p.name);
      if (!name || !inRegion({ lat, lng }) || km({ lat, lng }, c) > radius + 0.2) continue;
      const cl = classify(p, name);
      if (cl && !cand.has(o)) cand.set(o, { n: name, k: cl.k, rank: cl.rank, lat, lng, o });
    }
  }
  const streets = new Map();
  const other = new Map();
  for (const h of cand.values()) {
    if (h.k === 'street') {
      const key = keyOf(h.n);
      const prev = streets.get(key);
      if (!prev || km(h, c) < km(prev, c)) streets.set(key, { ...h, rank: Math.min(h.rank, prev?.rank ?? 9) });
    } else {
      if (!other.has(h.k)) other.set(h.k, []);
      other.get(h.k).push(h);
    }
  }
  const lists = [['street', [...streets.values()]], ...other.entries()];
  let added = 0;
  for (const [kind, list] of lists) {
    list.sort((a, b) => a.rank - b.rank || km(a, c) - km(b, c));
    let taken = 0;
    for (const h of list) {
      if (taken >= (QUOTA2[kind] ?? 3)) break;
      if (accept({ ...h, d: c.name }, kind === 'street' ? 1.5 : 0.5)) { taken++; added++; }
    }
  }
  return added;
}

// Fixed centres built only from coordinates that already exist in the data (real OSM / Photon rows).
const ensureArea = (name, src) => {
  if (!src) { console.log('  fixed centre skipped (source missing):', name); return; }
  if (areas.some((a) => a.name === name)) return;
  const row = { n: name, d: name, k: 'area', lat: r6(src.lat), lng: r6(src.lng) };
  if (src.o) row.o = src.o;
  items.push(row);
  addIndex(row);
  areas.push({ item: row, name, lat: row.lat, lng: row.lng });
  console.log(`  fixed centre: ${name} @ ${row.lat},${row.lng} ${row.o ?? ''}`);
};
const srcItem = (n, d) => items.find((i) => i.k !== 'area' && i.n === n && (!d || i.d === d));
const hayaniya = areas.find((a) => a.name === 'الحيانية');
ensureArea('حي الحسين - البصرة', hayaniya && { lat: hayaniya.lat, lng: hayaniya.lng, o: hayaniya.item?.o });
ensureArea('الجزائر', srcItem('شارع الجزائر'));
ensureArea('كرمة علي', srcItem('مجمع كليات كرمة علي جامعة البصرة'));
ensureArea('حمدان', srcItem('طريق حمدان', 'الصبخ'));
ensureArea('الجمعيات', srcItem('متوسطة القباب/ شقق الجمعيات'));
ensureArea('المدينة', srcItem('فلكة المدينة الرياضية'));

const balanceReport = [];
const notFound = [];
let balAdded = 0;
for (const [target, aliases] of Object.entries(BALANCE)) {
  const keys = new Set([target, ...aliases].map(core));
  let centresT = areas.filter((a) => keys.has(core(a.name)) && inRegion(a));
  if (!centresT.length) {
    let found = [];
    for (const tagQ of ['&osm_tag=place', '']) {
     for (const qq of [target, ...aliases]) {
      const j = await photon(`/api/?q=${encodeURIComponent(qq)}&limit=15&lang=default&bbox=${PROV_BBOX}${tagQ}`);
      for (const f of j.features) {
        const { p, lat, lng, o } = feat(f);
        const name = arName(p.name);
        if (!name || !inRegion({ lat, lng }) || !keys.has(core(name.replace(/\s*\([^)]*\)/g, '')))) continue;
        const isPlace = p.osm_key === 'place' && PLACE_VALUES.has(p.osm_value);
        if (!isPlace && !['boundary', 'landuse'].includes(p.osm_key)) continue;
        found.push({ name, lat, lng, o, rank: isPlace ? PLACE_RANK[p.osm_value] ?? 2 : 3 });
      }
      if (found.length) break;
     }
     if (found.length) break;
    }
    found.sort((a, b) => a.rank - b.rank || km(a, BASRA_C) - km(b, BASRA_C));
    if (found.length) {
      const f = found[0];
      const row = { n: f.name, d: f.name, k: 'area', lat: r6(f.lat), lng: r6(f.lng), o: f.o };
      items.push(row);
      addIndex(row);
      const a = { item: row, name: f.name, lat: row.lat, lng: row.lng };
      areas.push(a);
      centresT = [a];
      balAdded++;
      console.log(`  new area from OSM: ${f.name} @ ${row.lat},${row.lng} (${f.o})`);
    } else {
      notFound.push(target);
      continue;
    }
  }
  for (const c of centresT) {
    let have = countFor(c);
    const start = have;
    if (have < BALANCE_MIN) {
      balAdded += await harvestCentre(c, NEAR_KM);
      have = countFor(c);
    }
    if (have < BALANCE_MIN - 2) {
      balAdded += await harvestCentre(c, 6);
      have = countFor(c);
    }
    if (have < BALANCE_MIN) {
      const box = `${c.lng - 0.12},${c.lat - 0.1},${c.lng + 0.12},${c.lat + 0.1}`;
      const j = await photon(`/api/?q=${encodeURIComponent(target)}&limit=20&lang=default&bbox=${box}&lat=${c.lat}&lon=${c.lng}`);
      const phrase = norm(target);
      let taken = 0;
      for (const f of j.features) {
        if (taken >= 6) break;
        const { p, lat, lng, o } = feat(f);
        const name = pickName(p.name);
        if (!name || p.osm_key === 'place' || km({ lat, lng }, c) > 8 || !norm(name).includes(phrase)) continue;
        const cl = classify(p, name, true);
        if (cl && accept({ n: name, k: cl.k, lat, lng, o, d: c.name }, cl.k === 'street' ? 1.5 : 0.3)) { taken++; balAdded++; }
      }
      have = countFor(c);
    }
    balanceReport.push(`${c.name}: ${start} -> ${have}`);
  }
}
// Targets without any real OSM place node: only real, named features carrying the name.
for (const target of notFound) {
  const j = await photon(`/api/?q=${encodeURIComponent(target)}&limit=25&lang=default&bbox=${PROV_BBOX}&lat=${BASRA_C.lat}&lon=${BASRA_C.lng}`);
  const phrase = norm(target);
  let taken = 0;
  for (const f of j.features) {
    if (taken >= 8) break;
    const { p, lat, lng, o } = feat(f);
    const name = pickName(p.name);
    if (!name || p.osm_key === 'place' || !norm(name).includes(phrase)) continue;
    const cl = classify(p, name, true);
    if (cl && accept({ n: name, k: cl.k, lat, lng, o, d: target }, cl.k === 'street' ? 1.5 : 0.3)) { taken++; balAdded++; }
  }
  console.log(`  name-only harvest ${target}: ${taken}`);
}
const RENAME = { 'ناحية سفوان': 'سفوان', 'هارثه': 'الهارثة' }; // OSM spelling -> name riders type
for (const it of items) {
  if (RENAME[it.n] && it.k === 'area') it.n = RENAME[it.n];
  if (RENAME[it.d]) it.d = RENAME[it.d];
}
console.log('\nprovince balance: items added', balAdded);
console.log(balanceReport.join('\n'));
if (notFound.length) console.log('NO real OSM node found for:', notFound.join(' | '));

// ---------- write ----------
const KIND_ORDER = ['area', 'street', 'square', 'bridge', 'hospital', 'education', 'market', 'park', 'mosque', 'landmark'];
items.sort(
  (a, b) =>
    (a.d ?? '').localeCompare(b.d ?? '', 'ar') ||
    KIND_ORDER.indexOf(a.k) - KIND_ORDER.indexOf(b.k) ||
    a.n.localeCompare(b.n, 'ar'),
);
const out = {
  v: 2,
  source: 'OpenStreetMap contributors (ODbL) via Overpass API (cached 2026-11-23) + Photon geocoder (photon.komoot.io, OSM data)',
  osmBase,
  bbox: `${PROV.s},${PROV.w},${PROV.n},${PROV.e}`,
  count: items.length,
  items,
};
if (!DRY) writeFileSync(FILE, JSON.stringify(out));

// ---------- report ----------
const kinds = {};
for (const i of items) kinds[i.k] = (kinds[i.k] ?? 0) + 1;
console.log(`\n${DRY ? '[dry] ' : ''}items: ${before} -> ${items.length}`, JSON.stringify(kinds));
console.log('with OSM id:', items.filter((i) => i.o).length, '| photon network calls:', netCalls);
console.log('\nper district (d = district | within 3 km of centre, non-area):');
const report = [...centres];
for (const name of ['الجزائر', 'حي الحسين']) report.push({ name, lat: null, lng: null });
for (const c of report) {
  const byD = items.filter((i) => i.k !== 'area' && i.d === c.name).length;
  const near = c.lat == null ? null : items.filter((i) => i.k !== 'area' && km(i, c) <= NEAR_KM).length;
  const kk = {};
  for (const i of items) if (i.k !== 'area' && c.lat != null && km(i, c) <= NEAR_KM) kk[i.k] = (kk[i.k] ?? 0) + 1;
  const named = items.filter((i) => i.k !== 'area' && norm(i.n).includes(norm(baseOf(c.name).replace(/^حي /, '')))).length;
  console.log(`${c.name}: d=${byD} | <=3km=${near ?? '-'} | name-matches=${named} ${JSON.stringify(kk)}`);
}
