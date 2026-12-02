// Woodland - rereads the generated GLBs and checks structure, counts, bounds, normals and UVs.
// Usage: node validate_glb.mjs <trees folder>   (exit code 1 if anything is wrong)
import fs from 'node:fs';
import path from 'node:path';
import { readGLB } from './lib_glb_png.mjs';

const root = path.resolve(process.argv[2] || '.');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'trees.json'), 'utf8'));
let bad = 0;
const fail = (f, msg) => { bad++; console.log(`  ERROR ${f}: ${msg}`); };

for (const rel of Object.keys(manifest.trees)) {
  const file = path.join(root, rel);
  const g = readGLB(fs.readFileSync(file));
  const j = g.json;
  const mesh = j.meshes[0];
  const out = { file: rel };
  if (j.meshes.length !== 1 || mesh.primitives.length !== 2) fail(rel, 'expected 1 mesh with 2 primitives');
  const names = mesh.primitives.map((p) => j.materials[p.material].name);
  if (names[0] !== 'bark' || names[1] !== 'leaves') fail(rel, `materials ${names}`);
  let bbMin = [Infinity, Infinity, Infinity], bbMax = [-Infinity, -Infinity, -Infinity];
  for (const [pi, p] of mesh.primitives.entries()) {
    const P = g.getAccessor(p.attributes.POSITION), N = g.getAccessor(p.attributes.NORMAL);
    const U = g.getAccessor(p.attributes.TEXCOORD_0), I = g.getAccessor(p.indices);
    const nv = P.acc.count;
    if (!N || N.acc.count !== nv) fail(rel, 'missing normals');
    if (!U || U.acc.count !== nv) fail(rel, 'missing uvs');
    if (I.acc.count % 3) fail(rel, 'indices not a multiple of 3');
    // declared min/max consistent
    const mn = [Infinity, Infinity, Infinity], mx = [-Infinity, -Infinity, -Infinity];
    for (let i = 0; i < nv * 3; i++) {
      const v = P.data[i];
      if (!Number.isFinite(v)) { fail(rel, 'NaN in positions'); break; }
      mn[i % 3] = Math.min(mn[i % 3], v); mx[i % 3] = Math.max(mx[i % 3], v);
    }
    for (let a = 0; a < 3; a++) {
      if (Math.abs(mn[a] - P.acc.min[a]) > 1e-5 || Math.abs(mx[a] - P.acc.max[a]) > 1e-5) fail(rel, 'wrong accessor min/max');
      bbMin[a] = Math.min(bbMin[a], mn[a]); bbMax[a] = Math.max(bbMax[a], mx[a]);
    }
    let badN = 0;
    for (let i = 0; i < nv; i++) {
      const l = Math.hypot(N.data[i * 3], N.data[i * 3 + 1], N.data[i * 3 + 2]);
      if (!(Math.abs(l - 1) < 1e-3)) badN++;
    }
    if (badN) fail(rel, `${badN} non-unit normals`);
    let uMin = Infinity, uMax = -Infinity, vMin = Infinity, vMax = -Infinity;
    for (let i = 0; i < nv; i++) {
      const u = U.data[i * 2], v = U.data[i * 2 + 1];
      if (!Number.isFinite(u) || !Number.isFinite(v)) { fail(rel, 'uv NaN'); break; }
      uMin = Math.min(uMin, u); uMax = Math.max(uMax, u); vMin = Math.min(vMin, v); vMax = Math.max(vMax, v);
    }
    // indices in range + winding consistent with the normals (CCW = front)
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
    if (maxIdx >= nv) fail(rel, 'index out of range');
    const agreePct = (100 * agree) / Math.max(1, tris - degenerate);
    if (agreePct < 97) fail(rel, `winding/normals consistent only at ${agreePct.toFixed(1)}%`);
    const key = pi === 0 ? 'bark' : 'leaves';
    out[key] = { tris, verts: nv, idx: I.acc.componentType === 5123 ? 'u16' : 'u32', uv: [uMin, uMax, vMin, vMax].map((x) => +x.toFixed(2)), winding_ok_pct: +agreePct.toFixed(1), degenerate: degenerate };
    if (pi === 1 && (uMin !== 0 || uMax !== 1 || vMin !== 0 || vMax !== 1)) fail(rel, 'leaf UVs not 0..1');
  }
  const m = manifest.trees[rel];
  if (Math.abs(bbMax[1] - m.height_m) > 0.02) fail(rel, `height ${bbMax[1]} != json ${m.height_m}`);
  if (m.bark_tris !== out.bark.tris || m.leaf_tris !== out.leaves.tris) fail(rel, 'triangle count != json');
  if (!m.young && (out.bark.tris > 12000 || out.leaves.tris > 8000)) fail(rel, 'over the triangle budget');
  out.bounds = { min: bbMin.map((x) => +x.toFixed(2)), max: bbMax.map((x) => +x.toFixed(2)) };
  console.log(JSON.stringify(out));
}
console.log(bad ? `\n${bad} problems` : '\nAll GLBs valid.');
process.exit(bad ? 1 : 0);
