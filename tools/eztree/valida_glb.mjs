// Woodland - rilegge i GLB generati e controlla struttura, conteggi, bounds, normali e UV.
// Uso: node valida_glb.mjs <cartella alberi>   (codice d'uscita 1 se qualcosa non va)
import fs from 'node:fs';
import path from 'node:path';
import { readGLB } from './lib_glb_png.mjs';

const root = path.resolve(process.argv[2] || '.');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'alberi.json'), 'utf8'));
let bad = 0;
const fail = (f, msg) => { bad++; console.log(`  ERRORE ${f}: ${msg}`); };

for (const rel of Object.keys(manifest.alberi)) {
  const file = path.join(root, rel);
  const g = readGLB(fs.readFileSync(file));
  const j = g.json;
  const mesh = j.meshes[0];
  const out = { file: rel };
  if (j.meshes.length !== 1 || mesh.primitives.length !== 2) fail(rel, 'atteso 1 mesh con 2 primitive');
  const names = mesh.primitives.map((p) => j.materials[p.material].name);
  if (names[0] !== 'corteccia' || names[1] !== 'foglie') fail(rel, `materiali ${names}`);
  let bbMin = [Infinity, Infinity, Infinity], bbMax = [-Infinity, -Infinity, -Infinity];
  for (const [pi, p] of mesh.primitives.entries()) {
    const P = g.getAccessor(p.attributes.POSITION), N = g.getAccessor(p.attributes.NORMAL);
    const U = g.getAccessor(p.attributes.TEXCOORD_0), I = g.getAccessor(p.indices);
    const nv = P.acc.count;
    if (!N || N.acc.count !== nv) fail(rel, 'normali mancanti');
    if (!U || U.acc.count !== nv) fail(rel, 'uv mancanti');
    if (I.acc.count % 3) fail(rel, 'indici non multipli di 3');
    // min/max dichiarati coerenti
    const mn = [Infinity, Infinity, Infinity], mx = [-Infinity, -Infinity, -Infinity];
    for (let i = 0; i < nv * 3; i++) {
      const v = P.data[i];
      if (!Number.isFinite(v)) { fail(rel, 'NaN in posizioni'); break; }
      mn[i % 3] = Math.min(mn[i % 3], v); mx[i % 3] = Math.max(mx[i % 3], v);
    }
    for (let a = 0; a < 3; a++) {
      if (Math.abs(mn[a] - P.acc.min[a]) > 1e-5 || Math.abs(mx[a] - P.acc.max[a]) > 1e-5) fail(rel, 'min/max accessor errati');
      bbMin[a] = Math.min(bbMin[a], mn[a]); bbMax[a] = Math.max(bbMax[a], mx[a]);
    }
    let badN = 0;
    for (let i = 0; i < nv; i++) {
      const l = Math.hypot(N.data[i * 3], N.data[i * 3 + 1], N.data[i * 3 + 2]);
      if (!(Math.abs(l - 1) < 1e-3)) badN++;
    }
    if (badN) fail(rel, `${badN} normali non unitarie`);
    let uMin = Infinity, uMax = -Infinity, vMin = Infinity, vMax = -Infinity;
    for (let i = 0; i < nv; i++) {
      const u = U.data[i * 2], v = U.data[i * 2 + 1];
      if (!Number.isFinite(u) || !Number.isFinite(v)) { fail(rel, 'uv NaN'); break; }
      uMin = Math.min(uMin, u); uMax = Math.max(uMax, u); vMin = Math.min(vMin, v); vMax = Math.max(vMax, v);
    }
    // indici in range + avvolgimento coerente con le normali (CCW = fronte)
    let maxIdx = 0, agree = 0, degenerate = 0;
    const tris = I.acc.count / 3;
    for (let t = 0; t < tris; t++) {
      const ia = I.data[t * 3], ib = I.data[t * 3 + 1], ic = I.data[t * 3 + 2];
      maxIdx = Math.max(maxIdx, ia, ib, ic);
      const pa = [P.data[ia * 3], P.data[ia * 3 + 1], P.data[ia * 3 + 2]];
      const e1 = [0, 1, 2].map((a) => P.data[ib * 3 + a] - pa[a]);
      const e2 = [0, 1, 2].map((a) => P.data[ic * 3 + a] - pa[a]);
      const c = [e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]];
      if (Math.hypot(...c) < 1e-12) { degenerate++; continue; }
      const n = [0, 1, 2].map((a) => N.data[ia * 3 + a] + N.data[ib * 3 + a] + N.data[ic * 3 + a]);
      if (c[0] * n[0] + c[1] * n[1] + c[2] * n[2] > 0) agree++;
    }
    if (maxIdx >= nv) fail(rel, 'indice fuori range');
    const agreePct = (100 * agree) / Math.max(1, tris - degenerate);
    if (agreePct < 97) fail(rel, `avvolgimento/normali coerenti solo al ${agreePct.toFixed(1)}%`);
    const key = pi === 0 ? 'corteccia' : 'foglie';
    out[key] = { tris, verts: nv, idx: I.acc.componentType === 5123 ? 'u16' : 'u32', uv: [uMin, uMax, vMin, vMax].map((x) => +x.toFixed(2)), winding_ok_pct: +agreePct.toFixed(1), degeneri: degenerate };
    if (pi === 1 && (uMin !== 0 || uMax !== 1 || vMin !== 0 || vMax !== 1)) fail(rel, 'UV foglie non 0..1');
  }
  const m = manifest.alberi[rel];
  if (Math.abs(bbMax[1] - m.height_m) > 0.02) fail(rel, `altezza ${bbMax[1]} != json ${m.height_m}`);
  if (m.bark_tris !== out.corteccia.tris || m.leaf_tris !== out.foglie.tris) fail(rel, 'conteggio triangoli != json');
  if (!m.giovane && (out.corteccia.tris > 12000 || out.foglie.tris > 8000)) fail(rel, 'fuori budget triangoli');
  out.bounds = { min: bbMin.map((x) => +x.toFixed(2)), max: bbMax.map((x) => +x.toFixed(2)) };
  console.log(JSON.stringify(out));
}
console.log(bad ? `\n${bad} problemi` : '\nTutti i GLB validi.');
process.exit(bad ? 1 : 0);
