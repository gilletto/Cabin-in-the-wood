// Woodland - rereads the generated GLBs and checks structure, counts, bounds, normals and UVs,
// the shared bark attributes (UV2, TANGENT, COLOR_0) and that the main tube matches the .skel
// ring table (docs/design/destructible_trees.md).
// Usage: node validate_glb.mjs <trees folder>   (exit code 1 if anything is wrong)
import fs from 'node:fs';
import path from 'node:path';
import { readGLB } from './lib_glb_png.mjs';
import { decodeSkel } from './skeleton.mjs';

const root = path.resolve(process.argv[2] || '.');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'trees.json'), 'utf8'));
let bad = 0;
const fail = (f, msg) => { bad++; console.log(`  ERROR ${f}: ${msg}`); };
const m0 = (rel) => manifest.trees[rel];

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
    // shared bark attributes
    const C = p.attributes.COLOR_0 !== undefined ? g.getAccessor(p.attributes.COLOR_0) : null;
    if (!C || C.acc.count !== nv || C.acc.componentType !== 5121) fail(rel, `${key}: missing COLOR_0 bytes`);
    if (pi === 0) {
      const U2 = p.attributes.TEXCOORD_1 !== undefined ? g.getAccessor(p.attributes.TEXCOORD_1) : null;
      const TG = p.attributes.TANGENT !== undefined ? g.getAccessor(p.attributes.TANGENT) : null;
      if (!U2 || U2.acc.count !== nv) fail(rel, 'bark: missing TEXCOORD_1');
      if (!TG || TG.acc.count !== nv) fail(rel, 'bark: missing TANGENT');
      if (U2) { let badR = 0; for (let i = 0; i < nv; i++) if (!(U2.data[i * 2 + 1] > 0)) badR++; if (badR) fail(rel, `${badR} vertices with r_nom <= 0`); }
      // the main tube (kind 0, limb 0) must lie on the .skel rings: ring i vertex k at
      // c + R*(cos n + sin b), R = |UV| (flared radius). Vertices are written ring by ring.
      const skel = decodeSkel(fs.readFileSync(path.join(root, m0(rel).skel)));
      const rings = skel.blocks[0], RF = skel.header.ring_floats;
      let v = 0, worst = 0;
      for (let r = 0; r < skel.header.main.ring_count; r++) {
        const o = r * RF, sides = rings[o + 11];
        const c = [rings[o + 1], rings[o + 2], rings[o + 3]], T = [rings[o + 4], rings[o + 5], rings[o + 6]], n = [rings[o + 7], rings[o + 8], rings[o + 9]];
        const b = [n[1] * T[2] - n[2] * T[1], n[2] * T[0] - n[0] * T[2], n[0] * T[1] - n[1] * T[0]];
        for (let k = 0; k <= sides; k++, v++) {
          if (C && (C.data[v * 4] !== 0 || C.data[v * 4 + 3] !== 0)) { fail(rel, `tube vertex ${v} has wrong COLOR ids`); break; }
          const px = U.data[v * 2], pz = U.data[v * 2 + 1];
          const q = [0, 1, 2].map((a) => c[a] + n[a] * px + b[a] * pz);
          worst = Math.max(worst, Math.hypot(q[0] - P.data[v * 3], q[1] - P.data[v * 3 + 1], q[2] - P.data[v * 3 + 2]));
          if (U2 && Math.abs(U2.data[v * 2] - rings[o]) > 1e-4) { fail(rel, `tube vertex ${v}: s != ring s`); break; }
        }
      }
      out.tube_err_mm = +(worst * 1000).toFixed(3);
      if (worst > 1e-4) fail(rel, `tube vertices off the ring table by ${(worst * 1000).toFixed(2)} mm`);
      // ids: owner limbs 1..n (every thick limb owns at least its own vertices), clusters contiguous
      const limbs = new Set(), clusters = new Set();
      for (let i = 0; i < nv; i++) { const l = C.data[i * 4]; if (l > 0 && l < 255) limbs.add(l); const cl = C.data[i * 4 + 1] | (C.data[i * 4 + 2] << 8); if (cl) clusters.add(cl); }
      if (limbs.size !== skel.header.chains.filter((ch) => ch.limb > 0 && ch.limb < 255).length) fail(rel, 'limb ids != .skel');
      if (clusters.size && Math.max(...clusters) !== clusters.size) fail(rel, 'cluster ids not contiguous');
      out.limbs = limbs.size; out.clusters = clusters.size;
    }
  }
  const m = manifest.trees[rel];
  if (Math.abs(bbMax[1] - m.height_m) > 0.02) fail(rel, `height ${bbMax[1]} != json ${m.height_m}`);
  if (m.bark_tris !== out.bark.tris || m.leaf_tris !== out.leaves.tris) fail(rel, 'triangle count != json');
  if (!m.young && (out.bark.tris > 12500 || out.leaves.tris > 8000)) fail(rel, 'over the triangle budget');
  out.bounds = { min: bbMin.map((x) => +x.toFixed(2)), max: bbMax.map((x) => +x.toFixed(2)) };
  console.log(JSON.stringify(out));
}
console.log(bad ? `\n${bad} problems` : '\nAll GLBs valid.');
process.exit(bad ? 1 : 0);
