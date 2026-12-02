// Warms the tile server (renderd + nginx disk cache) for the areas the app
// preloads, so the first real riders/drivers never wait for on-demand rendering.
// Keep ZONES in sync with lib/services/map_services/map_tile_preloader.dart.
//
// Usage:  node scripts/warm_tiles.mjs --dry            (count tiles only)
//         node scripts/warm_tiles.mjs                   (warm, 6 in parallel)
//         node scripts/warm_tiles.mjs --concurrency=4
// Env:    TILE_BASE=https://host/tile   (default: the production VPS)

const BASE = process.env.TILE_BASE ?? 'https://5-9-160-113.nip.io/tile';
const args = process.argv.slice(2);
const dry = args.includes('--dry');
const concurrency = Math.min(
  8,
  Number(args.find((a) => a.startsWith('--concurrency='))?.split('=')[1] ?? 6),
);
const MAX_CONSECUTIVE_FAILURES = 25;

// [name, south, west, north, east, minZoom, maxZoom]
const ZONES = [
  ['governorate overview', 30.3, 47.55, 30.7, 48.0, 12, 14],
  ['urban core', 30.4, 47.68, 30.62, 47.92, 15, 15],
  ['city', 30.46, 47.72, 30.58, 47.88, 16, 16],
  ['street level core', 30.48, 47.76, 30.56, 47.85, 17, 17],
  // Building level for the city heart (server renders up to z19).
  ['city heart z18', 30.47, 47.75, 30.565, 47.855, 18, 18],
  // Beyond the app preload: the wider city (Zubair, Abu Al-Khaseeb roads).
  ['wider city z16', 30.35, 47.6, 30.65, 47.95, 16, 16],
];

const lon2x = (lon, z) => Math.floor(((lon + 180) / 360) * 2 ** z);
const lat2y = (lat, z) => {
  const r = (lat * Math.PI) / 180;
  return Math.floor(
    ((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * 2 ** z,
  );
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function buildTileList() {
  const seen = new Set();
  for (const [, s, w, n, e, zMin, zMax] of ZONES) {
    for (let z = zMin; z <= zMax; z++) {
      const x0 = lon2x(w, z);
      const x1 = lon2x(e, z);
      const y0 = lat2y(n, z); // north edge = smaller y
      const y1 = lat2y(s, z);
      for (let x = x0; x <= x1; x++) {
        for (let y = y0; y <= y1; y++) seen.add(`${z}/${x}/${y}`);
      }
    }
  }
  return [...seen];
}

async function fetchTile(path) {
  let last = { ok: false, status: 0, cache: null, ms: 0, err: 'n/a' };
  for (let attempt = 0; attempt < 3; attempt++) {
    const t0 = performance.now();
    try {
      const res = await fetch(`${BASE}/${path}.png`, {
        signal: AbortSignal.timeout(30000),
        headers: { 'User-Agent': 'basra-taksi-warmup' },
      });
      await res.arrayBuffer();
      last = {
        ok: res.ok,
        status: res.status,
        cache: res.headers.get('x-tile-cache'),
        ms: performance.now() - t0,
      };
      if (res.status < 500) return last;
    } catch (e) {
      last = { ok: false, status: 0, cache: null, ms: 0, err: String(e.message) };
    }
    await sleep(500 * (attempt + 1));
  }
  return last;
}

const tiles = buildTileList();
const perZoom = {};
for (const t of tiles) perZoom[t.split('/')[0]] = (perZoom[t.split('/')[0]] ?? 0) + 1;
console.log(`tiles: ${tiles.length}`, perZoom);
if (dry) process.exit(0);

const stats = { hit: 0, miss: 0, other: 0, failed: 0, missMs: 0, aborted: false };
let next = 0;
let done = 0;
let consecutiveFailures = 0;

async function worker() {
  while (!stats.aborted) {
    const i = next++;
    if (i >= tiles.length) return;
    const r = await fetchTile(tiles[i]);
    if (!r.ok) {
      stats.failed++;
      consecutiveFailures++;
      if (consecutiveFailures >= MAX_CONSECUTIVE_FAILURES) stats.aborted = true;
    } else {
      consecutiveFailures = 0;
      if (r.cache === 'HIT') stats.hit++;
      else if (r.cache === 'MISS') {
        stats.miss++;
        stats.missMs += r.ms;
      } else stats.other++;
    }
    if (++done % 250 === 0) {
      console.log(`${done}/${tiles.length} hit=${stats.hit} miss=${stats.miss} failed=${stats.failed}`);
    }
  }
}

await Promise.all(Array.from({ length: concurrency }, worker));
console.log('done', {
  total: tiles.length,
  processed: done,
  hit: stats.hit,
  miss: stats.miss,
  other: stats.other,
  failed: stats.failed,
  avgMissMs: stats.miss ? Math.round(stats.missMs / stats.miss) : 0,
  aborted: stats.aborted,
});
