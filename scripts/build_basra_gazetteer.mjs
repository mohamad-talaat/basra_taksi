// Builds assets/data/basra_places.json from OpenStreetMap (Overpass API).
// Every coordinate comes straight from OSM geometry (node position or the
// `center` of a way); nothing is typed in by hand.
//
// Overpass answers 502/504 to one big query, so the work is split into small
// queries that run one after another (2 s apart), each retried across mirrors.
//
// Usage: node scripts/build_basra_gazetteer.mjs
import { writeFileSync, mkdirSync, existsSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const OUT = join(ROOT, 'assets', 'data', 'basra_places.json');

const GAP_MS = 2000;
const MAX_ATTEMPTS = 9;
// Finished steps are cached here so a re-run after a failure resumes instead
// of starting over; the folder is removed after a successful build.
const CACHE_DIR = join(tmpdir(), 'basra_gaz_cache');
const ENDPOINTS = [
  'https://overpass-api.de/api/interpreter',
  'https://overpass.kumi.systems/api/interpreter',
  'https://overpass.private.coffee/api/interpreter',
];

// bbox order for Overpass: south,west,north,east.
const PROVINCE = [29.03, 46.5, 31.05, 48.6]; // Basra governorate (towns only)
const METRO = [30.33, 47.58, 30.7, 48.1]; // Basra + Zubair + Abu Al-Khaseeb + Hartha
const CORE = [30.43, 47.7, 30.6, 47.9]; // city core (minor streets, mosques)
const bb = (b) => b.join(',');
const quads = (b) => {
  const [s, w, n, e] = b;
  const my = (s + n) / 2;
  const mx = (w + e) / 2;
  return [[s, w, my, mx], [s, mx, my, e], [my, w, n, mx], [my, mx, n, e]];
};

const ql = (body) => `[out:json][timeout:60];\n(\n${body}\n);\nout center tags;`;

const STEPS = [
  // 1) Districts and areas.
  {
    group: 'districts',
    label: 'metro suburbs/neighbourhoods',
    ql: ql(`  node["place"~"^(suburb|neighbourhood|quarter|town|village)$"]["name"](${bb(METRO)});`),
  },
  {
    group: 'districts',
    label: 'governorate cities/towns',
    ql: ql(`  node["place"~"^(city|town)$"]["name"](${bb(PROVINCE)});`),
  },
  // 2) Named streets: main roads city-wide, minor roads per core quadrant.
  {
    group: 'streets',
    label: 'main roads',
    ql: ql(`  way["highway"~"^(motorway|trunk|primary|secondary|tertiary)$"]["name"](${bb(METRO)});`),
  },
  ...quads(CORE).map((q, i) => ({
    group: 'streets',
    label: `minor roads core ${i + 1}/4`,
    ql: ql(`  way["highway"~"^(unclassified|residential|living_street)$"]["name"](${bb(q)});`),
  })),
  // 3) Squares, junctions, bridges, hospitals, universities, malls, markets...
  {
    group: 'landmarks',
    label: 'squares/roundabouts/bridges',
    ql: ql(`  nwr["place"="square"]["name"](${bb(METRO)});
  way["junction"="roundabout"]["name"](${bb(METRO)});
  way["bridge"="yes"]["name"](${bb(METRO)});
  way["man_made"="bridge"]["name"](${bb(METRO)});`),
  },
  {
    group: 'landmarks',
    label: 'hospitals/universities/markets/stations',
    ql: ql(`  nwr["amenity"~"^(hospital|university|college|marketplace|bus_station)$"]["name"](${bb(METRO)});
  nwr["healthcare"="hospital"]["name"](${bb(METRO)});
  nwr["public_transport"="station"]["name"](${bb(METRO)});
  nwr["railway"="station"]["name"](${bb(METRO)});
  nwr["aeroway"~"^(aerodrome|terminal)$"]["name"](${bb(METRO)});`),
  },
  {
    group: 'landmarks',
    label: 'malls/hotels/attractions/parks',
    ql: ql(`  nwr["shop"="mall"]["name"](${bb(METRO)});
  nwr["tourism"~"^(hotel|attraction|museum)$"]["name"](${bb(METRO)});
  nwr["leisure"="park"]["name"](${bb(METRO)});`),
  },
  {
    group: 'landmarks',
    label: 'mosques (core)',
    ql: ql(`  nwr["amenity"="place_of_worship"]["religion"="muslim"]["name"](${bb(CORE)});`),
  },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function overpass(query, label) {
  let last;
  for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
    const url = ENDPOINTS[attempt % ENDPOINTS.length];
    try {
      const res = await fetch(url, {
        method: 'POST',
        headers: {
          'User-Agent': 'basra-taksi-gazetteer/2.0 (build script)',
          Accept: 'application/json',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: 'data=' + encodeURIComponent(query),
        signal: AbortSignal.timeout(90000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const json = await res.json();
      if (!Array.isArray(json.elements)) throw new Error('no elements');
      return json;
    } catch (e) {
      last = e;
      console.error(`  [${label}] attempt ${attempt + 1} via ${new URL(url).host}: ${e.message}`);
      await sleep(Math.min(GAP_MS * (attempt + 1), 15000));
    }
  }
  throw new Error(`step "${label}" failed: ${last?.message}`);
}

const AR = /[\u0600-\u06FF]/;
const LATIN = /[A-Za-z]/;
const pickName = (t) => {
  const c = [t['name:ar'], t.name].find((v) => v && AR.test(v) && !LATIN.test(v));
  const s = c ? c.replace(/\s+/g, ' ').trim() : null;
  return s && s.length >= 3 && !/^[\d\s]/.test(s) ? s : null;
};
const centerOf = (e) =>
  e.type === 'node'
    ? { lat: e.lat, lng: e.lon }
    : e.center
      ? { lat: e.center.lat, lng: e.center.lon }
      : null;
const km = (a, b) => {
  const r = Math.PI / 180;
  const dx = (a.lng - b.lng) * Math.cos(((a.lat + b.lat) / 2) * r);
  return Math.sqrt(dx * dx + (a.lat - b.lat) ** 2) * 111.32;
};

// ---- Fetch (sequential, 2 s apart) ----
const byGroup = { districts: new Map(), streets: new Map(), landmarks: new Map() };
let osmBase = null;
for (let i = 0; i < STEPS.length; i++) {
  const s = STEPS[i];
  const cacheFile = join(CACHE_DIR, `${i}.json`);
  let data;
  if (existsSync(cacheFile)) {
    data = JSON.parse(readFileSync(cacheFile, 'utf8'));
  } else {
    if (i > 0) await sleep(GAP_MS);
    data = await overpass(s.ql, s.label);
    mkdirSync(CACHE_DIR, { recursive: true });
    writeFileSync(cacheFile, JSON.stringify(data));
  }
  osmBase = data.osm3s?.timestamp_osm_base ?? osmBase;
  for (const e of data.elements) byGroup[s.group].set(`${e.type}/${e.id}`, e);
  console.log(`ok ${i + 1}/${STEPS.length} ${s.label}: ${data.elements.length}`);
}

// ---- 1) Districts ----
const PLACE_RANK = { city: 0, town: 0, suburb: 0, quarter: 1, neighbourhood: 1, village: 2 };
const districts = [];
for (const e of byGroup.districts.values()) {
  const name = pickName(e.tags ?? {});
  if (name && e.type === 'node') {
    districts.push({ name, lat: e.lat, lng: e.lon, rank: PLACE_RANK[e.tags.place] ?? 2 });
  }
}
const nearestDistrict = (p) => {
  let best = null;
  let bd = Infinity;
  for (const d of districts) {
    const x = km(p, d);
    if (x < bd) { bd = x; best = d; }
  }
  return bd <= 4 ? best.name : null;
};

const out = new Map();
const add = (n, d, k, p, rank, w = 1) => {
  const key = `${k === 'area' ? '' : d ?? ''}|${n}`;
  const prev = out.get(key);
  if (!prev || rank < prev.rank) {
    out.set(key, { n, d, k, lat: +p.lat.toFixed(6), lng: +p.lng.toFixed(6), rank, w });
  }
};
for (const d of districts) add(d.name, d.name, 'area', d, d.rank);

// ---- 2) Streets: one entry per (name, district), nearest segment to the mean ----
const STREET_RANK = {
  motorway: 0, trunk: 0, primary: 1, secondary: 2, tertiary: 3,
  unclassified: 4, residential: 5, living_street: 5,
};
const nameKind = (name, fallback) =>
  /^(جسر|مجسر|الجسر)/.test(name) ? 'bridge'
    : /^(ساحة|الساحة|دوار|تقاطع)/.test(name) ? 'square'
      : fallback;

const groups = new Map();
for (const e of byGroup.streets.values()) {
  const t = e.tags ?? {};
  const name = pickName(t);
  const c = centerOf(e);
  if (!name || !c) continue;
  const d = nearestDistrict(c);
  const key = `${d ?? ''}|${name}`;
  if (!groups.has(key)) groups.set(key, { name, d, pts: [], rank: 9 });
  const g = groups.get(key);
  g.pts.push(c);
  g.rank = Math.min(g.rank, STREET_RANK[t.highway] ?? 6);
}
for (const g of groups.values()) {
  // Minor streets need 2+ mapped segments (real streets, not stubs).
  if (g.rank >= 4 && g.pts.length < 2) continue;
  const m = {
    lat: g.pts.reduce((s, p) => s + p.lat, 0) / g.pts.length,
    lng: g.pts.reduce((s, p) => s + p.lng, 0) / g.pts.length,
  };
  const pt = g.pts.reduce((a, b) => (km(a, m) <= km(b, m) ? a : b));
  add(g.name, g.d, nameKind(g.name, 'street'), pt, g.rank, g.pts.length);
}

// ---- 3) Landmarks ----
const kindOf = (t, name) => {
  if (t.place === 'square' || t.junction === 'roundabout') return 'square';
  if (t.bridge || t.man_made === 'bridge') return 'bridge';
  if (t.amenity === 'hospital' || t.healthcare === 'hospital') return 'hospital';
  if (t.amenity === 'marketplace' || t.shop === 'mall') return 'market';
  if (t.amenity === 'place_of_worship') return 'mosque';
  if (t.amenity === 'university' || t.amenity === 'college') return 'education';
  if (t.leisure === 'park') return 'park';
  return nameKind(name, 'landmark');
};
const LANDMARK_RANK = { hospital: 1, education: 1, market: 2, square: 2, bridge: 2, landmark: 2, park: 3, mosque: 4 };
for (const e of byGroup.landmarks.values()) {
  const t = e.tags ?? {};
  const name = pickName(t);
  const c = centerOf(e);
  if (!name || !c) continue;
  const k = kindOf(t, name);
  // OSM tags private clinics/pharmacies as hospitals too: keep real ones only.
  if (k === 'hospital' && !/مستشفى|مستشفي/.test(name)) continue;
  add(name, nearestDistrict(c), k, c, LANDMARK_RANK[k] ?? 3);
}

// ---- Quotas (keeps the asset light while covering every category) ----
const all = [...out.values()];
const pre = {};
for (const i of all) pre[i.k] = (pre[i.k] ?? 0) + 1;
console.log('before quotas:', JSON.stringify(pre));

const QUOTA = {
  area: 400, street: 600, hospital: 60, education: 50, market: 80,
  square: 100, bridge: 40, park: 30, mosque: 80, landmark: 100,
};
const items = [];
for (const [k, q] of Object.entries(QUOTA)) {
  items.push(
    ...all
      .filter((i) => i.k === k)
      .sort((a, b) => a.rank - b.rank || b.w - a.w || a.n.localeCompare(b.n, 'ar'))
      .slice(0, q),
  );
}
items.sort((a, b) => (a.d ?? '').localeCompare(b.d ?? '', 'ar') || a.rank - b.rank || a.n.localeCompare(b.n, 'ar'));

const byKind = {};
for (const i of items) byKind[i.k] = (byKind[i.k] ?? 0) + 1;

mkdirSync(dirname(OUT), { recursive: true });
writeFileSync(
  OUT,
  JSON.stringify({
    v: 2,
    source: 'OpenStreetMap contributors (ODbL) via Overpass API',
    osmBase,
    bbox: bb(METRO),
    count: items.length,
    items: items.map(({ n, d, k, lat, lng }) => ({ n, d, k, lat, lng })),
  }),
);
console.log('written', OUT, 'items:', items.length, JSON.stringify(byKind));
console.log('districts:', districts.length);
rmSync(CACHE_DIR, { recursive: true, force: true });
