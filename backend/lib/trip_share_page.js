// lib/trip_share_page.js — public live-tracking page for a shared trip (served by routes/trip_share_routes.js).
// PAGE is a plain template literal and the token is substituted afterwards: NO backticks, NO ${} and NO backslashes inside it.
const PAGE = `<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="robots" content="noindex,nofollow">
<meta name="color-scheme" content="light dark">
<meta name="theme-color" content="#e65100">
<title>تتبع الرحلة - تاكسي البصرة</title>
<link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.css">
<style>
:root{--bg:#fff;--fg:#0f172a;--muted:#64748b;--card:#fff;--line:#e5e9f0;--chip:#f1f5f9;--accent:#e65100;--route:#1d6fe8;--casing:#fff;--ok:#16a34a;--warn:#d97706;--bad:#dc2626;--map:#e8edf3;--grid:rgba(15,23,42,.05);--sheet-h:230px}
@media (prefers-color-scheme:dark){:root{--bg:#0b1220;--fg:#e8eef7;--muted:#94a3b8;--card:#131c2b;--line:#243247;--chip:#1c2738;--accent:#ff8a3d;--route:#5aa2ff;--casing:#0b1220;--map:#17202d;--grid:rgba(255,255,255,.05)}
.leaflet-tile-pane{filter:brightness(.78) contrast(1.05) saturate(.85)}}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{height:100%;margin:0;background:var(--bg);color:var(--fg);font-family:system-ui,-apple-system,"Segoe UI",Tahoma,Arial,sans-serif;overflow:hidden}
#map{position:fixed;inset:0;z-index:0;background-color:var(--map);background-image:linear-gradient(var(--grid) 1px,transparent 1px),linear-gradient(90deg,var(--grid) 1px,transparent 1px);background-size:48px 48px;outline:0}
.leaflet-top.leaflet-right{margin-top:calc(64px + env(safe-area-inset-top,0px))}
.leaflet-bottom{bottom:var(--sheet-h)}
.leaflet-control-attribution{font-size:10px;opacity:.8}
.leaflet-control-zoom a{width:36px;height:36px;line-height:36px}
.top{position:fixed;z-index:1000;inset-inline:0;top:0;padding:calc(10px + env(safe-area-inset-top,0px)) 12px 0;display:flex;gap:8px;align-items:center;pointer-events:none}
.chip{pointer-events:auto;background:var(--card);color:var(--fg);border-radius:14px;padding:8px 12px;font-size:13px;font-weight:700;box-shadow:0 4px 16px rgba(15,23,42,.2);display:flex;align-items:center;gap:8px;white-space:nowrap}
.chip .logo{font-size:17px;line-height:1}
.dot{width:9px;height:9px;border-radius:50%;background:#94a3b8;flex:none}
.live.ok .dot{background:var(--ok);animation:ping 1.8s infinite}
.live.warn .dot{background:var(--warn)}
.live.warn{color:var(--warn)}
@keyframes ping{0%{box-shadow:0 0 0 0 rgba(22,163,74,.55)}100%{box-shadow:0 0 0 9px rgba(22,163,74,0)}}
.banner{position:fixed;z-index:1001;inset-inline:12px;top:calc(60px + env(safe-area-inset-top,0px));margin-inline:auto;max-width:420px;background:#7f1d1d;color:#fff;border-radius:12px;padding:9px 14px;font-size:13px;font-weight:600;text-align:center;box-shadow:0 6px 18px rgba(0,0,0,.35)}
.banner[hidden],.toast[hidden]{display:none}
.toast{position:fixed;z-index:1002;inset-inline:16px;margin-inline:auto;max-width:420px;bottom:calc(var(--sheet-h) + 16px);background:#0f172a;color:#fff;border-radius:12px;padding:10px 14px;font-size:13px;text-align:center;box-shadow:0 6px 18px rgba(0,0,0,.35)}
.fabs{position:fixed;z-index:1000;inset-inline-end:12px;bottom:calc(var(--sheet-h) + 14px);display:flex;flex-direction:column;gap:10px}
.fab{width:46px;height:46px;border:0;border-radius:14px;background:var(--card);color:var(--fg);display:flex;align-items:center;justify-content:center;box-shadow:0 4px 16px rgba(15,23,42,.25);cursor:pointer}
.fab svg{width:22px;height:22px;fill:none;stroke:currentColor;stroke-width:2;stroke-linecap:round;stroke-linejoin:round}
.fab[aria-pressed=true]{background:var(--accent);color:#fff}
.sheet{position:fixed;z-index:1000;inset-inline:0;bottom:0;margin-inline:auto;max-width:560px;background:var(--card);color:var(--fg);border-radius:22px 22px 0 0;box-shadow:0 -8px 30px rgba(15,23,42,.25);padding:4px 16px calc(12px + env(safe-area-inset-bottom,0px))}
.grab{display:block;width:100%;border:0;background:none;padding:8px 0 6px;cursor:pointer}
.grab i{display:block;width:44px;height:5px;border-radius:9px;background:var(--line);margin:0 auto}
.head{display:flex;align-items:center;gap:12px}
.sicon{width:46px;height:46px;border-radius:14px;background:var(--chip);display:flex;align-items:center;justify-content:center;font-size:24px;flex:none}
.stext{flex:1;min-width:0}
.title{font-size:16px;font-weight:800;line-height:1.35}
.sub{margin-top:2px;font-size:13px;color:var(--muted);line-height:1.5}
.eta{flex:none;text-align:center;background:var(--accent);color:#fff;border-radius:14px;padding:6px 12px;min-width:64px}
.eta b{display:block;font-size:22px;line-height:1.1;font-weight:800}
.eta span{font-size:11px;opacity:.9}
.sk .title,.sk .sub{color:transparent;background:linear-gradient(90deg,var(--chip) 25%,var(--line) 50%,var(--chip) 75%);background-size:200% 100%;animation:sh 1.2s infinite;border-radius:8px}
.sk .sub{width:60%}
@keyframes sh{0%{background-position:200% 0}100%{background-position:-200% 0}}
.steps{display:flex;list-style:none;margin:14px 0 4px;padding:0}
.steps li{flex:1;display:flex;flex-direction:column;align-items:center;gap:6px;position:relative;font-size:11px;color:var(--muted);text-align:center}
.steps li b{width:12px;height:12px;border-radius:50%;background:var(--line);position:relative;z-index:1;border:2px solid var(--card);box-sizing:content-box}
.steps li::before{content:"";position:absolute;top:6px;inset-inline-start:50%;width:100%;height:3px;background:var(--line)}
.steps li:last-child::before{display:none}
.steps li.done b,.steps li.done::before{background:var(--ok)}
.steps li.done{color:var(--fg)}
.steps li.cur b{background:var(--accent);box-shadow:0 0 0 4px rgba(230,81,0,.2)}
.steps li.cur{color:var(--fg);font-weight:700}
.more{margin-top:10px}
.sheet.collapsed .more{display:none}
.driver{display:flex;align-items:center;gap:12px;padding:10px 12px;background:var(--chip);border-radius:16px}
.driver[hidden],.addr[hidden],.note[hidden]{display:none}
.avatar{width:42px;height:42px;border-radius:50%;background:var(--accent);color:#fff;font-weight:800;font-size:18px;display:flex;align-items:center;justify-content:center;flex:none}
.dinfo{flex:1;min-width:0}
.dname{font-weight:800;font-size:15px}
.dcar{font-size:13px;color:var(--muted);margin-top:2px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.plate{flex:none;background:#fff;color:#000;border:2px solid #000;border-radius:8px;padding:2px 10px;font-weight:800;font-size:14px;letter-spacing:.5px;direction:ltr}
.addr{margin-top:10px;padding:2px 4px}
.arow{display:flex;gap:12px;align-items:flex-start;position:relative;padding:6px 0;font-size:13px;line-height:1.55}
.arow::before{content:"";position:absolute;inset-inline-start:5px;top:22px;bottom:-8px;width:2px;background:var(--line)}
.arow:last-child::before{display:none}
.arow i{width:12px;height:12px;border-radius:50%;flex:none;margin-top:5px;position:relative;z-index:1}
.arow span{color:var(--muted)}
.arow b{display:block;color:var(--fg);font-weight:600}
.note{margin-top:10px;background:rgba(217,119,6,.12);color:var(--warn);border-radius:12px;padding:8px 12px;font-size:13px;font-weight:600}
.foot{margin-top:10px;text-align:center;font-size:11px;color:var(--muted)}
.sheet.ended .steps,.sheet.ended .more,.sheet.ended .eta{display:none}
.mk{display:flex;flex-direction:column;align-items:center;width:84px;pointer-events:none}
.lbl{background:var(--card);color:var(--fg);font-size:11px;font-weight:700;padding:2px 8px;border-radius:999px;box-shadow:0 1px 6px rgba(0,0,0,.3);white-space:nowrap;margin-bottom:3px}
.pin{width:28px;height:28px;border-radius:50%;border:3px solid #fff;display:flex;align-items:center;justify-content:center;box-shadow:0 2px 8px rgba(0,0,0,.4);position:relative;color:#fff;font:700 12px system-ui,sans-serif}
.pin::after{content:"";position:absolute;bottom:-9px;left:50%;margin-left:-2px;width:4px;height:9px;background:inherit;border-radius:0 0 2px 2px}
.pin svg{width:14px;height:14px;fill:#fff}
.pin.g{background:#16a34a}.pin.r{background:#dc2626}.pin.a{background:#f59e0b}
.me i{display:block;width:18px;height:18px;border-radius:50%;background:#2563eb;border:3px solid #fff;box-shadow:0 1px 6px rgba(0,0,0,.4);animation:rp 2s infinite}
@keyframes rp{0%{box-shadow:0 0 0 0 rgba(37,99,235,.55)}100%{box-shadow:0 0 0 14px rgba(37,99,235,0)}}
.carwrap{width:44px;height:64px;position:relative}
.carwrap::before{content:"";position:absolute;inset:14px 4px;border-radius:50%;background:rgba(251,191,36,.35);animation:rp2 2.2s infinite}
@keyframes rp2{0%{transform:scale(.7);opacity:.9}100%{transform:scale(1.6);opacity:0}}
.carrot{width:100%;height:100%;transition:transform .8s linear;transform-origin:50% 50%;filter:drop-shadow(0 3px 4px rgba(0,0,0,.45))}
.carrot svg{width:100%;height:100%}
@media (prefers-reduced-motion:reduce){*{animation:none!important;transition:none!important}}
</style>
</head>
<body>
<div id="map" role="application" aria-label="خريطة تتبع الرحلة"></div>
<header class="top">
  <div class="chip"><span class="logo">🚖</span><span>تاكسي البصرة</span></div>
  <div class="chip live" id="live"><span class="dot"></span><span id="liveTxt">جاري الاتصال</span></div>
</header>
<div id="banner" class="banner" role="alert" hidden>انقطع الاتصال… جارٍ إعادة المحاولة</div>
<div class="fabs" id="fabs">
  <button id="fitBtn" class="fab" type="button" aria-label="عرض المسار كاملاً"><svg viewBox="0 0 24 24"><path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/></svg></button>
  <button id="followBtn" class="fab" type="button" aria-pressed="false" aria-label="تتبع السيارة"><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3.5"/><path d="M12 2v4M12 18v4M2 12h4M18 12h4"/></svg></button>
</div>
<section class="sheet sk" id="sheet" aria-live="polite">
  <button class="grab" id="grab" type="button" aria-label="إظهار أو إخفاء التفاصيل"><i></i></button>
  <div class="head">
    <div class="sicon" id="sicon">🚕</div>
    <div class="stext"><div class="title" id="title">جاري التحميل</div><div class="sub" id="sub">جاري التحميل</div></div>
    <div class="eta" id="eta" hidden><b id="etaN">0</b><span id="etaU">دقيقة</span></div>
  </div>
  <ol class="steps" id="steps">
    <li><b></b><span>البحث عن سائق</span></li>
    <li><b></b><span>في الطريق</span></li>
    <li><b></b><span>وصل السائق</span></li>
    <li><b></b><span>الرحلة جارية</span></li>
  </ol>
  <div class="more">
    <div class="driver" id="driverCard" hidden>
      <div class="avatar" id="avatar">س</div>
      <div class="dinfo"><div class="dname" id="dname"></div><div class="dcar" id="dcar"></div></div>
      <div class="plate" id="plate" hidden></div>
    </div>
    <div class="note" id="note" hidden></div>
    <div class="addr" id="addr" hidden></div>
    <div class="foot">تتبع آمن ومؤقت — يتوقف الرابط تلقائياً عند انتهاء الرحلة</div>
  </div>
</section>
<div id="toast" class="toast" role="status" hidden></div>
<script src="https://cdnjs.cloudflare.com/ajax/libs/leaflet/1.9.4/leaflet.min.js"></script>
<script>
(function(){
  var TOKEN = '__TOKEN__';
  var $ = function (id) { return document.getElementById(id); };
  var TITLE = { pending: 'بانتظار تعيين سائق', accepted: 'السائق في الطريق لنقطة الانطلاق', driver_arrived: 'السائق وصل لنقطة الانطلاق', in_progress: 'الرحلة جارية' };
  var ICON = { pending: '🔎', accepted: '🚕', driver_arrived: '📍', in_progress: '🛣️' };
  var STEP = { pending: 0, accepted: 1, driver_arrived: 2, in_progress: 3 };
  var reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var dark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;

  var map = L.map('map', { zoomControl: false, zoomSnap: 0.5 }).setView([30.5085, 47.7835], 12);
  map.attributionControl.setPrefix(false);
  L.control.zoom({ position: 'topright' }).addTo(map);
  var tiles = L.tileLayer('/tile/{z}/{x}/{y}.png', { maxZoom: 19, attribution: '&copy; OpenStreetMap' }).addTo(map);
  var tileOk = 0, tileErr = 0, tileWarned = false;
  tiles.on('tileload', function () { tileOk++; });
  tiles.on('tileerror', function () {
    tileErr++;
    if (!tileWarned && tileErr >= 8 && tileOk === 0) { tileWarned = true; toast('الخريطة التفصيلية غير متاحة في هذه المنطقة، لكن المواقع تظهر بدقة'); }
  });

  var toastTimer = null;
  function toast(t) {
    var e = $('toast'); e.textContent = t; e.hidden = false;
    clearTimeout(toastTimer); toastTimer = setTimeout(function () { e.hidden = true; }, 5000);
  }

  function labeled(cls, label, inner) {
    return L.divIcon({ className: '', html: '<div class="mk"><div class="lbl">' + label + '</div><div class="pin ' + cls + '">' + inner + '</div></div>', iconSize: [84, 66], iconAnchor: [42, 62] });
  }
  var FLAG = '<svg viewBox="0 0 24 24"><path d="M6 3v18h2v-7h9l-1.5-4L17 6H8V3z"/></svg>';
  var DOT = '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="5"/></svg>';
  var pickupIcon = labeled('g', 'انطلاق', DOT);
  var destIcon = labeled('r', 'وصول', FLAG);
  var riderIcon = L.divIcon({ className: '', html: '<div class="mk"><div class="lbl">الراكب</div><div class="me"><i></i></div></div>', iconSize: [84, 46], iconAnchor: [42, 36] });
  var CAR_SVG = '<svg viewBox="0 0 40 64"><rect x="5" y="3" width="30" height="58" rx="13" fill="#fbbf24" stroke="#1f2937" stroke-width="2"/><rect x="10" y="14" width="20" height="11" rx="4" fill="#1f2937"/><rect x="10" y="40" width="20" height="9" rx="3" fill="#1f2937"/><rect x="14" y="28" width="12" height="8" rx="2" fill="#f59e0b" stroke="#1f2937" stroke-width="1"/><rect x="8" y="5" width="7" height="3" rx="1.5" fill="#fff"/><rect x="25" y="5" width="7" height="3" rx="1.5" fill="#fff"/><rect x="8" y="56" width="7" height="3" rx="1.5" fill="#ef4444"/><rect x="25" y="56" width="7" height="3" rx="1.5" fill="#ef4444"/></svg>';
  var carIcon = L.divIcon({ className: '', html: '<div class="carwrap"><div class="carrot">' + CAR_SVG + '</div></div>', iconSize: [44, 64], iconAnchor: [22, 32] });

  var layers = { pickup: null, dest: null, rider: null, stops: [] };
  var cur = null, ended = false, follow = false, userMoved = false, fitted = false, carSeen = false;
  var offset = 0, timer = null, fails = 0;
  var car = { m: null, pos: null, head: 0, raf: 0, at: null };

  function place(key, p, icon, z) {
    if (!p) { if (layers[key]) { map.removeLayer(layers[key]); layers[key] = null; } return; }
    if (layers[key]) layers[key].setLatLng([p.lat, p.lng]);
    else layers[key] = L.marker([p.lat, p.lng], { icon: icon, interactive: false, zIndexOffset: z || 0 }).addTo(map);
  }

  function bearing(a, b) {
    var r = Math.PI / 180, dl = (b.lng - a.lng) * r;
    var y = Math.sin(dl) * Math.cos(b.lat * r);
    var x = Math.cos(a.lat * r) * Math.sin(b.lat * r) - Math.sin(a.lat * r) * Math.cos(b.lat * r) * Math.cos(dl);
    return (Math.atan2(y, x) / r + 360) % 360;
  }
  function setHeading(b) {
    var diff = ((b - (car.head % 360)) + 540) % 360 - 180;
    car.head = car.head + diff;
    var el = car.m && car.m.getElement() && car.m.getElement().querySelector('.carrot');
    if (el) el.style.transform = 'rotate(' + car.head + 'deg)';
  }
  function camera() { if (follow && car.pos) map.panTo(car.pos, { animate: false }); }
  function moveCar(to, ms) {
    cancelAnimationFrame(car.raf);
    var from = car.pos;
    if (!ms) { car.pos = to; car.m.setLatLng(to); camera(); return; }
    var t0 = performance.now();
    (function step(now) {
      var k = Math.min(1, (now - t0) / ms);
      car.pos = L.latLng(from.lat + (to.lat - from.lat) * k, from.lng + (to.lng - from.lng) * k);
      car.m.setLatLng(car.pos); camera();
      if (k < 1) car.raf = requestAnimationFrame(step);
    })(t0);
  }
  function setCar(p) {
    if (!p) { if (car.m) { map.removeLayer(car.m); car.m = null; car.pos = null; } car.at = null; return; }
    var to = L.latLng(p.lat, p.lng);
    car.at = p.at || null;
    if (!car.m) {
      car.pos = to;
      car.m = L.marker(to, { icon: carIcon, interactive: false, zIndexOffset: 1000 }).addTo(map);
      return;
    }
    var d = car.pos.distanceTo(to);
    if (d < 2) return;
    if (d >= 6) setHeading(bearing(car.pos, to));
    moveCar(to, reduce || d > 400 ? 0 : 1600);
  }

  function allPoints() {
    var pts = [];
    if (!cur) return pts;
    if (cur.pickup) pts.push([cur.pickup.lat, cur.pickup.lng]);
    if (cur.destination) pts.push([cur.destination.lat, cur.destination.lng]);
    (cur.stops || []).forEach(function (s) { pts.push([s.lat, s.lng]); });
    if (car.pos) pts.push([car.pos.lat, car.pos.lng]);
    if (cur.rider) pts.push([cur.rider.lat, cur.rider.lng]);
    return pts;
  }
  function sheetH() { return $('sheet').offsetHeight || 230; }
  function fitAll() {
    var pts = allPoints();
    if (!pts.length) return;
    follow = false; syncFollow();
    map.fitBounds(pts, { paddingTopLeft: [40, 90], paddingBottomRight: [40, sheetH() + 30], maxZoom: 17, animate: !reduce });
  }
  function syncFollow() { $('followBtn').setAttribute('aria-pressed', follow ? 'true' : 'false'); }
  $('fitBtn').addEventListener('click', fitAll);
  $('followBtn').addEventListener('click', function () {
    if (!car.pos) { toast('موقع السائق غير متاح حالياً'); return; }
    follow = !follow; syncFollow();
    if (follow) map.setView(car.pos, Math.max(map.getZoom(), 16), { animate: !reduce });
  });
  $('map').addEventListener('pointerdown', function () { userMoved = true; follow = false; syncFollow(); });
  $('map').addEventListener('wheel', function () { userMoved = true; follow = false; syncFollow(); }, { passive: true });

  var sheet = $('sheet');
  function syncSheetVar() { document.documentElement.style.setProperty('--sheet-h', sheetH() + 'px'); }
  if (window.ResizeObserver) new ResizeObserver(syncSheetVar).observe(sheet);
  $('grab').addEventListener('click', function () { sheet.classList.toggle('collapsed'); syncSheetVar(); });
  if (window.innerHeight < 700) sheet.classList.add('collapsed');
  syncSheetVar();

  var routeA = null, routeB = null, routeInfo = null, routeAt = 0, routeBusy = false, routeFrom = null;
  function drawRoute() {
    var c = routeInfo && routeInfo.coords;
    if (!c || c.length < 2) {
      if (routeA) { map.removeLayer(routeA); map.removeLayer(routeB); routeA = routeB = null; }
      return;
    }
    if (!routeA) {
      routeA = L.polyline(c, { color: dark ? '#0b1220' : '#ffffff', weight: 10, opacity: 0.95, lineCap: 'round', lineJoin: 'round', interactive: false }).addTo(map);
      routeB = L.polyline(c, { color: dark ? '#5aa2ff' : '#1d6fe8', weight: 5, opacity: 1, lineCap: 'round', lineJoin: 'round', interactive: false }).addTo(map);
    } else { routeA.setLatLngs(c); routeB.setLatLngs(c); }
  }
  function loadRoute(force) {
    if (routeBusy || ended) return;
    var now = Date.now();
    if (now - routeAt < (force ? 8000 : 20000)) return;
    routeBusy = true; routeAt = now; routeFrom = car.pos;
    fetch('/t/' + TOKEN + '/route', { cache: 'no-store' })
      .then(function (r) { return r.ok ? r.json() : null; })
      .then(function (j) {
        routeBusy = false;
        if (!j || j.ended || ended) return;
        routeInfo = j.route || null; drawRoute(); renderHead();
      })
      .catch(function () { routeBusy = false; });
  }

  function pad(n) { return n < 10 ? '0' + n : String(n); }
  function fmtDur(sec) {
    var m = Math.max(1, Math.round(sec / 60));
    if (m < 60) return { n: String(m), u: 'دقيقة' };
    return { n: Math.floor(m / 60) + ':' + pad(m % 60), u: 'ساعة' };
  }
  function fmtDist(m) { return m < 1000 ? (Math.max(10, Math.round(m / 10) * 10)) + ' م' : (m / 1000).toFixed(1) + ' كم'; }
  function clock(sec) {
    var d = new Date(Date.now() + sec * 1000), h = d.getHours(), mi = d.getMinutes(), ap = h >= 12 ? 'م' : 'ص';
    h = h % 12 || 12; return h + ':' + pad(mi) + ' ' + ap;
  }

  function renderHead() {
    if (!cur || ended) return;
    var st = cur.status, ri = routeInfo, eta = null, sub = '';
    if (st === 'accepted') {
      if (ri && ri.toPickup) { eta = ri.toPickup.t; sub = fmtDist(ri.toPickup.d) + ' عن نقطة الانطلاق • الوصول ' + clock(ri.toPickup.t); }
      else sub = car.pos ? 'جاري حساب وقت الوصول' : 'جاري تحديد موقع السائق';
    } else if (st === 'driver_arrived') { sub = 'السائق بانتظار الراكب'; }
    else if (st === 'in_progress') {
      if (ri) { eta = ri.duration; sub = fmtDist(ri.distance) + ' متبقية • الوصول المتوقع ' + clock(ri.duration); }
      else sub = 'في الطريق إلى الوجهة';
    } else sub = 'ستظهر بيانات السائق فور قبول الرحلة';
    $('sicon').textContent = ICON[st] || '🚕';
    $('title').textContent = TITLE[st] || 'الرحلة جارية';
    $('sub').textContent = sub;
    var e = $('eta');
    if (eta !== null) { var f = fmtDur(eta); $('etaN').textContent = f.n; $('etaU').textContent = f.u; e.hidden = false; } else e.hidden = true;
    var lis = $('steps').children, idx = STEP[st] || 0;
    for (var i = 0; i < lis.length; i++) lis[i].className = i < idx ? 'done' : (i === idx ? 'cur' : '');
  }

  function row(color, label, text) {
    var r = document.createElement('div'); r.className = 'arow';
    var i = document.createElement('i'); i.style.background = color;
    var w = document.createElement('div');
    var s = document.createElement('span'); s.textContent = label;
    var b = document.createElement('b'); b.textContent = text || 'غير محدد';
    w.appendChild(s); w.appendChild(b); r.appendChild(i); r.appendChild(w);
    return r;
  }
  function renderAddr(d) {
    var box = $('addr'); box.textContent = '';
    if (!d.pickup && !d.destination) { box.hidden = true; return; }
    if (d.pickup) box.appendChild(row('#16a34a', 'نقطة الانطلاق', d.pickup.address));
    if (d.destination) box.appendChild(row('#dc2626', 'الوجهة', d.destination.address));
    (d.stops || []).forEach(function (s, i) { box.appendChild(row('#f59e0b', 'محطة إضافية ' + (i + 1), s.address)); });
    box.hidden = false;
  }
  function renderDriver(d) {
    var c = $('driverCard');
    if (!d.driver || !d.driver.name) { c.hidden = true; return; }
    c.hidden = false;
    $('avatar').textContent = d.driver.name.charAt(0);
    $('dname').textContent = d.driver.name;
    $('dcar').textContent = [d.driver.vehicle, d.driver.color].filter(Boolean).join(' • ') || 'تاكسي';
    var p = $('plate');
    if (d.driver.plate) { p.textContent = d.driver.plate; p.hidden = false; } else p.hidden = true;
  }

  function ageSec() { return car.at ? Math.max(0, Math.round((Date.now() + offset - car.at) / 1000)) : null; }
  function fmtAge(s) { return s < 60 ? s + ' ث' : Math.round(s / 60) + ' د'; }
  function renderLive() {
    var live = $('live'), t = $('liveTxt'), note = $('note');
    if (ended) { live.className = 'chip live'; t.textContent = 'انتهى التتبع'; note.hidden = true; return; }
    if (!cur) return;
    if (cur.status === 'pending') { live.className = 'chip live ok'; t.textContent = 'مباشر'; note.hidden = true; return; }
    var a = ageSec();
    if (a === null) { live.className = 'chip live warn'; t.textContent = 'موقع السائق غير متاح'; note.textContent = 'لم يصل موقع السائق بعد، سيظهر تلقائياً فور توفره'; note.hidden = false; return; }
    if (a <= 20) { live.className = 'chip live ok'; t.textContent = 'مباشر'; note.hidden = true; }
    else if (a <= 45) { live.className = 'chip live ok'; t.textContent = 'قبل ' + fmtAge(a); note.hidden = true; }
    else { live.className = 'chip live warn'; t.textContent = 'قبل ' + fmtAge(a); note.textContent = 'إشارة السائق ضعيفة، آخر موقع معروف قبل ' + fmtAge(a); note.hidden = false; }
  }
  setInterval(renderLive, 1000);

  function showEnded(status) {
    ended = true; cancelAnimationFrame(car.raf);
    place('pickup', null); place('dest', null); place('rider', null); setCar(null);
    layers.stops.forEach(function (m) { map.removeLayer(m); }); layers.stops = [];
    routeInfo = null; drawRoute();
    sheet.className = 'sheet ended'; $('fabs').hidden = true;
    var ok = status !== 'cancelled';
    $('sicon').textContent = ok ? '✅' : '⛔';
    $('title').textContent = ok ? 'وصل الراكب بسلام' : 'تم إلغاء الرحلة';
    $('sub').textContent = ok ? 'انتهت الرحلة وتوقف التتبع' : 'توقف التتبع';
    renderLive();
  }

  function render(d) {
    if (d.ended) { showEnded(d.status); return false; }
    var changed = !cur || cur.status !== d.status;
    cur = d;
    sheet.classList.remove('sk');
    place('pickup', d.pickup, pickupIcon, 100);
    place('dest', d.destination, destIcon, 100);
    layers.stops.forEach(function (m) { map.removeLayer(m); });
    layers.stops = (d.stops || []).map(function (s, i) {
      return L.marker([s.lat, s.lng], { icon: labeled('a', 'وصول ' + (i + 1), String(i + 1)), interactive: false, zIndexOffset: 100 }).addTo(map);
    });
    place('rider', d.rider, riderIcon, 500);
    var hadCar = !!car.m;
    setCar(d.car);
    renderHead(); renderDriver(d); renderAddr(d); renderLive();
    if (!fitted && allPoints().length) { fitted = true; fitAll(); }
    else if (d.car && !hadCar && !userMoved) fitAll();
    var moved = routeFrom && car.pos ? routeFrom.distanceTo(car.pos) > 150 : false;
    loadRoute(changed || moved);
    return true;
  }

  function tick() {
    clearTimeout(timer);
    fetch('/t/' + TOKEN + '/data', { cache: 'no-store' })
      .then(function (r) {
        if (r.status === 404) { invalid(); return null; }
        if (!r.ok) throw new Error('http ' + r.status);
        return r.json();
      })
      .then(function (d) {
        if (!d) return;
        fails = 0; $('banner').hidden = true;
        offset = (d.now || Date.now()) - Date.now();
        if (render(d)) timer = setTimeout(tick, 4000);
      })
      .catch(function () {
        fails++; if (fails >= 2) $('banner').hidden = false;
        timer = setTimeout(tick, 8000);
      });
  }
  function invalid() {
    ended = true; sheet.className = 'sheet ended'; $('fabs').hidden = true;
    $('sicon').textContent = '🔒'; $('title').textContent = 'رابط التتبع غير صالح';
    $('sub').textContent = 'قد يكون الرابط منتهياً أو غير صحيح'; $('live').className = 'chip live'; $('liveTxt').textContent = 'غير متاح';
  }
  document.addEventListener('visibilitychange', function () {
    if (ended) return;
    if (document.hidden) clearTimeout(timer); else tick();
  });
  tick();
})();
</script>
</body>
</html>`;

function renderTripSharePage(token) {
  // The route has already validated the token against /^[A-Za-z0-9_-]{20,64}$/; re-check so this stays safe standalone.
  if (!/^[A-Za-z0-9_-]{20,64}$/.test(String(token))) throw new Error('invalid token');
  return PAGE.replace('__TOKEN__', String(token));
}

module.exports = { renderTripSharePage };
