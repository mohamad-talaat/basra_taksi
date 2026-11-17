'use strict';
// Smoke test for multer 2.x behind middleware/upload_guard.js (audit 2.6). No DB/network: ephemeral local server.
const fs = require('fs');
const path = require('path');
const express = require('express');
const sharp = require('sharp');
const G = require('../middleware/upload_guard');

let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

(async () => {
  const FOLDER = 'zz_multer_test';
  const app = express();
  const up = G.makeDiskUpload({ folderFor: () => FOLDER, prefixFor: () => 'img' }).single('image');
  app.post('/up', up, (req, res) => res.json({ ok: true, name: req.file && req.file.filename }));
  app.use(G.uploadErrorHandler);
  const server = await new Promise((r) => { const s = app.listen(0, '127.0.0.1', () => r(s)); });
  const base = `http://127.0.0.1:${server.address().port}`;

  const png = await sharp({ create: { width: 8, height: 8, channels: 3, background: '#fff' } }).png().toBuffer();
  const send = (blob, name, extra) => {
    const fd = new FormData();
    if (extra) for (const [k, v] of Object.entries(extra)) fd.append(k, v);
    fd.append('image', blob, name);
    return fetch(base + '/up', { method: 'POST', body: fd });
  };

  let r = await send(new Blob([png], { type: 'image/png' }), 'a.png');
  let j = await r.json();
  ok(r.status === 200 && /^img_[0-9a-f-]{36}\.png$/.test(j.name || ''), 'valid png accepted, UUID filename');

  r = await send(new Blob([png], { type: 'image/png' }), 'evil.html');
  ok(r.status === 400, 'bad extension rejected (400)');

  r = await send(new Blob([Buffer.alloc(5 * 1024 * 1024 + 10)], { type: 'image/png' }), 'big.png');
  ok(r.status === 413, 'oversized file rejected (413)');

  r = await send(new Blob([png], { type: 'image/png' }), 'a.png', { 'a[b][c][d][e][f][g][h][i][j][k]': 'x', 'arr[99999999]': 'x' });
  ok(r.status < 500, `deeply nested / huge-index field names do not crash (status ${r.status})`);

  r = await send(new Blob([png], { type: 'image/png' }), 'a.png');
  ok(r.status === 200, 'server still alive after hostile field names');

  server.close();
  fs.rmSync(path.join(G.UPLOADS_ROOT, FOLDER), { recursive: true, force: true });
  console.log(`\nupload_multer_test: ${pass} ✅ ${fail} ❌`);
  process.exit(fail ? 1 : 0);
})().catch((e) => { console.error(e); process.exit(1); });
