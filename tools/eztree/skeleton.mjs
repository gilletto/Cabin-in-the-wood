// Woodland - tree skeleton capture, the round main-chain tube and the shared bark coordinates.
// See docs/design/destructible_trees.md (sections 1-3).
//
// installSkeletonCapture(proto) patches the EZ-Tree prototype so that every branch records its
// sections (origin, orientation, radius: the same data EZ-Tree builds its rings from), its parent,
// whether it is the "terminal" continuation of its parent, and the vertex/index ranges it wrote.
// EZ-Tree draws random numbers once per section, never per segment, so nothing here changes the
// shape of the trees.
//
// buildTree(tree, extra, THREE) then turns the captured data into:
//  - chains: a branch plus its terminal continuations (one axis);
//  - the MAIN chain (trunk + continuations) rebuilt as a round tube: Catmull-Rom centre line
//    (no kinks), rotation-minimizing frames, dense rings at the base, flare by (s, theta);
//  - bark attributes on EVERY bark vertex (tube and EZ-Tree branches alike):
//      UV  = (px, pz)   position around the pith in the chain's frame (model units)
//      UV2 = (s, r_nom) arc length along the chain and nominal radius (model units)
//      TANGENT = direction around the branch (w = -1: binormal = +T, along the branch)
//      COLOR_0 = (owner limb, cluster id lo, cluster id hi, kind) as bytes: owner limb = the thick
//                chain this vertex belongs to, or its nearest thick ancestor (0 = main chain): hiding
//                a limb (a branch broken in the fall) hides its twigs and leaves too
//  - the .skel sidecar (rings of the tube, sections of every chain, chains and clusters).
// All output is post-lean (the whole-tree tilt is applied at the end, as before).

export const THICK_R = 0.025; // model units: chains starting at least this thick are "limbs" (5 cm)
export const KIND_TUBE = 0, KIND_TWIG = 1, KIND_LEAF = 2;
export const NO_LIMB = 255;

// ------------------------------------------------------------------ capture
export function installSkeletonCapture(proto, THREE) {
  _THREE = THREE;
  const prevBranch = proto.generateBranch;
  proto.generateBranch = function (branch) {
    if (!this._skel) this._skel = { branches: [] };
    const rec = {
      id: this._skel.branches.length,
      parent: branch._parent ?? -1,
      level: branch.level,
      terminal: !!branch._terminal,
      seg: branch.segmentCount,
      sec: branch.sectionCount,
      radius: branch.radius,
      sections: null,
      v0: this.branches.verts.length / 3,
      i0: this.branches.indices.length,
      l0: this.leaves.verts.length / 3,
    };
    this._skel.branches.push(rec);
    const prevCur = this._skelCur;
    this._skelCur = rec;
    const qlen = this.branchQueue.length;
    prevBranch.call(this, branch);
    this._skelCur = prevCur;
    rec.v1 = this.branches.verts.length / 3;
    rec.i1 = this.branches.indices.length;
    rec.l1 = this.leaves.verts.length / 3;
    if (!rec.sections) throw new Error(`branch ${rec.id}: sections not captured`);
    const last = rec.sections[rec.sections.length - 1].origin;
    for (let q = qlen; q < this.branchQueue.length; q++) {
      const b = this.branchQueue[q];
      b._parent = rec.id;
      if (b.level === branch.level + 1 && b.origin.distanceTo(last) < 1e-9) b._terminal = true;
    }
  };
  // Exactly one of these two runs at the end of every generateBranch, with that branch's sections.
  const capture = (self, sections) => {
    const rec = self._skelCur;
    if (rec && !rec.sections)
      rec.sections = sections.map((s) => ({ origin: s.origin.clone(), quat: quatFromEuler(s.orientation), radius: s.radius }));
  };
  const prevChildren = proto.generateChildBranches;
  proto.generateChildBranches = function (count, level, sections) {
    capture(this, sections);
    return prevChildren.call(this, count, level, sections);
  };
  const prevLeaves = proto.generateLeaves;
  proto.generateLeaves = function (sections) {
    capture(this, sections);
    return prevLeaves.call(this, sections);
  };
}

let _THREE = null;
const quatFromEuler = (e) => new _THREE.Quaternion().setFromEuler(e);

// ------------------------------------------------------------------ small vector helpers
const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const mul = (a, k) => [a[0] * k, a[1] * k, a[2] * k];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const len = (a) => Math.hypot(a[0], a[1], a[2]);
const norm = (a) => { const l = len(a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
const lerp3 = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
const v3 = (v) => [v.x, v.y, v.z];
const rotQ = (q, a) => { const v = new _THREE.Vector3(a[0], a[1], a[2]).applyQuaternion(q); return [v.x, v.y, v.z]; };

// ------------------------------------------------------------------ chains
function buildChains(skel) {
  const B = skel.branches;
  const termChild = new Map();
  for (const r of B) if (r.terminal) termChild.set(r.parent, r.id);
  const chains = [];
  const chainOf = new Int32Array(B.length).fill(-1);
  for (const r of B) {
    if (r.terminal) continue;
    const ids = [];
    for (let id = r.id; id !== undefined; id = termChild.get(id)) ids.push(id);
    const ch = { id: chains.length, branches: ids, root: r.id };
    // polyline of section origins (a continuation starts where its parent ended: skip the duplicate)
    const pts = [], rad = [], quat = [], owner = [], secIndex = [];
    ids.forEach((bid, k) => {
      B[bid].sections.forEach((s, i) => {
        if (k > 0 && i === 0) return;
        pts.push(v3(s.origin)); rad.push(s.radius); quat.push(s.quat); owner.push(bid); secIndex.push(i);
      });
    });
    const sArr = [0];
    for (let i = 1; i < pts.length; i++) sArr.push(sArr[i - 1] + len(sub(pts[i], pts[i - 1])));
    Object.assign(ch, { pts, rad, quat, owner, secIndex, s: sArr, length: sArr[sArr.length - 1] });
    for (const bid of ids) chainOf[bid] = ch.id;
    chains.push(ch);
  }
  // parent chain and attach point (projection of the root origin onto the parent's polyline)
  for (const ch of chains) {
    const root = B[ch.root];
    ch.parentChain = root.parent < 0 ? -1 : chainOf[root.parent];
    ch.rootRadius = root.radius;
  }
  return { chains, chainOf };
}

// closest point of a polyline (pts, s) to p: {s, d, i, t}
function projectPolyline(pts, sArr, p) {
  let best = { s: 0, d: Infinity, i: 0, t: 0 };
  for (let i = 0; i < pts.length - 1; i++) {
    const a = pts[i], ab = sub(pts[i + 1], a);
    const l2 = dot(ab, ab);
    const t = l2 > 0 ? Math.min(1, Math.max(0, dot(sub(p, a), ab) / l2)) : 0;
    const d = len(sub(p, add(a, mul(ab, t))));
    if (d < best.d) best = { s: sArr[i] + (sArr[i + 1] - sArr[i]) * t, d, i, t };
  }
  return best;
}

// ------------------------------------------------------------------ the main tube
// Centripetal Catmull-Rom through the control points, sampled densely; arc length, radius,
// tangent and rotation-minimizing frame are then looked up by s.
function makeCurve(pts, rad, n0hint) {
  const P = pts, K = P.length;
  const ext0 = sub(mul(P[0], 2), P[1]), extN = sub(mul(P[K - 1], 2), P[K - 2]);
  const at = (i) => (i < 0 ? ext0 : i >= K ? extN : P[i]);
  const SUB = 16;
  const D = [], R = [];
  for (let i = 0; i < K - 1; i++) {
    const p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2);
    const tj = (ti, a, b) => ti + Math.max(Math.sqrt(len(sub(b, a))), 1e-6);
    const t0 = 0, t1 = tj(t0, p0, p1), t2 = tj(t1, p1, p2), t3 = tj(t2, p2, p3);
    for (let k = 0; k < SUB; k++) {
      const u = k / SUB, t = t1 + (t2 - t1) * u;
      const A1 = add(mul(p0, (t1 - t) / (t1 - t0)), mul(p1, (t - t0) / (t1 - t0)));
      const A2 = add(mul(p1, (t2 - t) / (t2 - t1)), mul(p2, (t - t1) / (t2 - t1)));
      const A3 = add(mul(p2, (t3 - t) / (t3 - t2)), mul(p3, (t - t2) / (t3 - t2)));
      const B1 = add(mul(A1, (t2 - t) / (t2 - t0)), mul(A2, (t - t0) / (t2 - t0)));
      const B2 = add(mul(A2, (t3 - t) / (t3 - t1)), mul(A3, (t - t1) / (t3 - t1)));
      D.push(add(mul(B1, (t2 - t) / (t2 - t1)), mul(B2, (t - t1) / (t2 - t1))));
      R.push(rad[i] + (rad[i + 1] - rad[i]) * u);
    }
  }
  D.push(P[K - 1]); R.push(rad[K - 1]);
  const S = [0];
  for (let i = 1; i < D.length; i++) S.push(S[i - 1] + len(sub(D[i], D[i - 1])));
  const T = D.map((_, i) => norm(sub(D[Math.min(i + 1, D.length - 1)], D[Math.max(i - 1, 0)])));
  // rotation-minimizing frames (double reflection, Wang et al. 2008)
  const N = [norm(sub(n0hint, mul(T[0], dot(n0hint, T[0]))))];
  for (let i = 0; i < D.length - 1; i++) {
    const v1 = sub(D[i + 1], D[i]), c1 = dot(v1, v1);
    if (c1 < 1e-14) { N.push(N[i]); continue; }
    const rL = sub(N[i], mul(v1, (2 / c1) * dot(v1, N[i])));
    const tL = sub(T[i], mul(v1, (2 / c1) * dot(v1, T[i])));
    const v2 = sub(T[i + 1], tL), c2 = dot(v2, v2);
    N.push(c2 < 1e-14 ? rL : norm(sub(rL, mul(v2, (2 / c2) * dot(v2, rL)))));
  }
  const length = S[S.length - 1];
  const find = (s) => {
    let lo = 0, hi = S.length - 1;
    while (hi - lo > 1) { const m = (lo + hi) >> 1; if (S[m] <= s) lo = m; else hi = m; }
    const f = S[hi] > S[lo] ? (s - S[lo]) / (S[hi] - S[lo]) : 0;
    return [lo, hi, Math.min(1, Math.max(0, f))];
  };
  // frame at s; below 0 the trunk continues straight down along -T(0) (underground)
  const frame = (s) => {
    if (s <= 0) {
      const c = add(D[0], mul(T[0], s));
      return { c, T: T[0], n: N[0], b: norm(cross(N[0], T[0])), r: R[0] };
    }
    const [a, b, f] = find(Math.min(s, length));
    const Tt = norm(lerp3(T[a], T[b], f));
    let n = lerp3(N[a], N[b], f);
    n = norm(sub(n, mul(Tt, dot(n, Tt))));
    return { c: lerp3(D[a], D[b], f), T: Tt, n, b: norm(cross(n, Tt)), r: R[a] + (R[b] - R[a]) * f };
  };
  return { frame, length, dense: D, S };
}

// ring s values (model units) and side counts
function ringSchedule(length, under, maxR) {
  const out = [];
  if (under > 0) out.push(-under, -under / 2);
  const push = (s) => { if (s < length - 1e-6 && (!out.length || s > out[out.length - 1] + 1e-6)) out.push(s); };
  for (let s = 0; s < 1.2 - 1e-9; s += 0.1) push(s);
  for (let s = 1.2; s < 4 - 1e-9; s += 0.25) push(s);
  for (let s = 4; s < length; s += 0.7) push(s);
  out.push(length);
  // sides by chord rule on the largest radius of each ring, never increasing upward, halving only.
  // 32 only where the axe works (the felling band, up to ~1.7 m): 16 sides leave a 3 mm chord
  // error on a 20 cm radius, invisible above eye height.
  const sides = out.map((s) => { const R = maxR(s); return R >= 0.12 && s < 1.7 ? 32 : R >= 0.05 ? 16 : 8; });
  for (let i = 1; i < sides.length; i++) sides[i] = Math.min(sides[i], sides[i - 1]);
  for (let i = 1; i < sides.length; i++) if (sides[i] * 4 <= sides[i - 1]) sides[i] = sides[i - 1] / 2;
  return { s: out, sides };
}

// ------------------------------------------------------------------ whole tree
/**
 * @returns {{bark, leaves, skelBuffer: Buffer, info}} bark/leaves: typed arrays ready for writeGLB
 */
export function buildTree(tree, extra, options, THREE, leanQuat) {
  _THREE = THREE;
  const skel = tree._skel;
  const B = skel.branches;
  const V = tree.branches.verts, NO = tree.branches.normals, IDX = tree.branches.indices;
  const { chains, chainOf } = buildChains(skel);
  const main = chains[0];
  if (main.root !== 0) throw new Error('main chain must start at branch 0');

  // limbs and clusters
  let nextLimb = 1, nextCluster = 1;
  for (const ch of chains) {
    ch.limb = ch.id === 0 ? 0 : ch.rootRadius >= THICK_R && nextLimb < NO_LIMB ? nextLimb++ : NO_LIMB;
    ch.cluster = 0;
  }
  for (const ch of chains) { // chains come in queue order: a parent always before its children
    if (ch.id === 0) { ch.owner = 0; continue; }
    const parent = chains[ch.parentChain];
    ch.owner = ch.limb !== NO_LIMB ? ch.limb : parent.owner;
    if (ch.limb !== NO_LIMB) continue;
    ch.cluster = parent.limb !== NO_LIMB ? nextCluster++ : parent.cluster;
  }

  // ---- main tube
  const flare = { amp: extra.flare || 0, lobes: extra.lobes || 5, phase: extra._phase || 0, decay: 0.45, k2: 0.04 };
  flare.ph2 = flare.phase * 1.7;
  const L0 = B[main.root].sections.length > 1 ? (() => { // length of the old level-0 span (ellipse fade)
    const ss = B[main.root].sections; let l = 0;
    for (let i = 1; i < ss.length; i++) l += ss[i].origin.distanceTo(ss[i - 1].origin);
    return l;
  })() : 1;
  const ellFade = (s) => Math.min(1, Math.max(0, (L0 - s) / 1.0));
  const F = (s, th) => 1 + flare.amp * Math.exp(-Math.max(s, 0) / flare.decay) * (1 + 0.6 * Math.cos(flare.lobes * th + flare.phase))
    + flare.k2 * Math.cos(2 * th + flare.ph2) * ellFade(s);
  const under = extra.underground_m || 0;
  const underK = (s) => (s < 0 ? 1 + 0.05 * Math.min(1, -s / Math.max(under, 1e-3)) : 1);
  const n0hint = rotQ(main.quat[0], [1, 0, 0]);
  const curve = makeCurve(main.pts, main.rad, n0hint);
  const rNom = (s) => Math.max(curve.frame(Math.max(s, 0)).r, 0.001); // the spruce tip goes to 0
  const Rat = (s, th) => rNom(s) * F(s, th) * underK(s);
  const sched = ringSchedule(curve.length, under, (s) => rNom(s) * (1 + flare.amp * Math.exp(-Math.max(s, 0) / flare.decay) * 1.6 + flare.k2));

  const out = { pos: [], nor: [], uv: [], uv2: [], tan: [], col: [], idx: [] };
  const pushV = (p, n, uv, uv2, t, c) => {
    out.pos.push(...p); out.nor.push(...n); out.uv.push(...uv); out.uv2.push(...uv2); out.tan.push(...t, -1); out.col.push(...c);
    return out.pos.length / 3 - 1;
  };
  const ringTable = []; // s, c3, T3, n3, r_nom, sides
  const ringStart = [];
  for (let i = 0; i < sched.s.length; i++) {
    const s = sched.s[i], sides = sched.sides[i];
    const fr = curve.frame(s);
    const r0 = rNom(s);
    ringTable.push(s, ...fr.c, ...fr.T, ...fr.n, r0, sides);
    ringStart.push(out.pos.length / 3);
    for (let k = 0; k <= sides; k++) {
      const th = (2 * Math.PI * k) / sides;
      const er = add(mul(fr.n, Math.cos(th)), mul(fr.b, Math.sin(th)));
      const et = add(mul(fr.n, -Math.sin(th)), mul(fr.b, Math.cos(th)));
      const R = Rat(s, th);
      const h = 0.005;
      const dRds = (Rat(s + h, th) - Rat(s - h, th)) / (2 * h);
      const dRdt = (Rat(s, th + 0.01) - Rat(s, th - 0.01)) / 0.02;
      const N = norm(sub(sub(er, mul(fr.T, dRds)), mul(et, dRdt / Math.max(R, 1e-5))));
      pushV(add(fr.c, mul(er, R)), N, [R * Math.cos(th), R * Math.sin(th)], [s, r0], et, [0, 0, 0, KIND_TUBE]);
    }
  }
  // stitch the rings (same winding as EZ-Tree: v1, v3, v2 / v2, v3, v4 with v3 on the next ring)
  for (let i = 0; i < sched.s.length - 1; i++) {
    const a = ringStart[i], b = ringStart[i + 1], na = sched.sides[i], nb = sched.sides[i + 1];
    if (na === nb) {
      for (let k = 0; k < na; k++) out.idx.push(a + k, b + k, a + k + 1, a + k + 1, b + k, b + k + 1);
    } else { // na = 2 nb: two lower vertices per upper one
      for (let k = 0; k < nb; k++) {
        const l0 = a + 2 * k, l1 = l0 + 1, l2 = l0 + 2, u0 = b + k, u1 = b + k + 1;
        out.idx.push(l0, u0, l1, l1, u0, u1, l1, u1, l2);
      }
    }
  }
  const tubeVerts = out.pos.length / 3;

  // ---- EZ-Tree bark of every other chain, with the shared attributes
  const ownerChain = (bid) => chains[chainOf[bid]];
  for (const ch of chains) {
    if (ch.id === 0) continue;
    const color = [ch.owner, ch.cluster & 255, (ch.cluster >> 8) & 255, KIND_TWIG];
    let sBase = 0;
    ch.branches.forEach((bid, k) => {
      const r = B[bid], N1 = r.seg + 1, rings = r.sec + 1;
      // s of each ring along the chain polyline (a continuation continues s)
      const ringS = [];
      for (let i = 0; i < rings; i++) ringS.push(i === 0 ? sBase : ringS[i - 1] + r.sections[i].origin.distanceTo(r.sections[i - 1].origin));
      sBase = ringS[rings - 1];
      const remap = new Map();
      for (let v = r.v0; v < r.v1; v++) {
        const local = v - r.v0, i = Math.floor(local / N1), j = local % N1;
        const sec = r.sections[i];
        const a = (2 * Math.PI * j) / r.seg;
        const et = rotQ(sec.quat, [-Math.sin(a), 0, Math.cos(a)]);
        remap.set(v, pushV([V[v * 3], V[v * 3 + 1], V[v * 3 + 2]], [NO[v * 3], NO[v * 3 + 1], NO[v * 3 + 2]],
          [sec.radius * Math.cos(a), sec.radius * Math.sin(a)], [ringS[i], Math.max(sec.radius, 0.001)], et, color));
      }
      for (let t = r.i0; t < r.i1; t++) out.idx.push(remap.get(IDX[t]));
    });
  }
  void ownerChain;

  // ---- leaves: same geometry, COLOR_0 ids of the branch that grew them
  const LV = tree.leaves.verts;
  const leafCol = new Uint8Array((LV.length / 3) * 4);
  for (const r of B) {
    const ch = chains[chainOf[r.id]];
    for (let v = r.l0; v < r.l1; v++) leafCol.set([ch.owner, ch.cluster & 255, (ch.cluster >> 8) & 255, KIND_LEAF], v * 4);
  }

  // ---- s_emerge and attach points (projection on the parent chain)
  const mainProj = (p) => { // projection on the main tube centre line: {s, d}
    const D = curve.dense, S = curve.S;
    return projectPolyline(D, S, p);
  };
  for (const ch of chains) {
    if (ch.parentChain < 0) { ch.parent_s = 0; ch.s_emerge = 0; continue; }
    const par = chains[ch.parentChain];
    const proj = (p) => (par.id === 0 ? mainProj(p) : projectPolyline(par.pts, par.s, p));
    const pr = proj(ch.pts[0]);
    ch.parent_s = pr.s;
    const parR = (s) => (par.id === 0 ? rNom(s) * (1 + flare.amp * 1.6) : interpR(par, s));
    ch.s_emerge = ch.length;
    for (let i = 0; i < ch.pts.length; i++) {
      const q = proj(ch.pts[i]);
      if (q.d > parR(q.s)) { ch.s_emerge = ch.s[i]; break; }
    }
  }

  // ---- lean: positions, normals, tangents and skeleton data
  const rot = (arr, stride) => {
    if (!leanQuat) return;
    for (let i = 0; i < arr.length; i += stride) {
      const p = rotQ(leanQuat, [arr[i], arr[i + 1], arr[i + 2]]);
      arr[i] = p[0]; arr[i + 1] = p[1]; arr[i + 2] = p[2];
    }
  };
  rot(out.pos, 3); rot(out.nor, 3); rot(out.tan, 4);
  for (let i = 0; i < ringTable.length; i += 12) {
    for (const o of [1, 4, 7]) {
      if (!leanQuat) break;
      const p = rotQ(leanQuat, ringTable.slice(i + o, i + o + 3));
      ringTable[i + o] = p[0]; ringTable[i + o + 1] = p[1]; ringTable[i + o + 2] = p[2];
    }
  }
  const secTable = [];
  for (const ch of chains) {
    ch.sec_off = secTable.length / 9;
    for (let i = 0; i < ch.pts.length; i++) {
      let p = ch.pts[i], q = ch.quat[i].clone();
      if (leanQuat) { p = rotQ(leanQuat, p); q = leanQuat.clone().multiply(q); }
      secTable.push(ch.s[i], p[0], p[1], p[2], q.x, q.y, q.z, q.w, ch.rad[i]);
    }
    ch.sec_count = ch.pts.length;
  }

  // ---- .skel sidecar
  const header = {
    version: 1,
    units: 'model',
    thick_r: THICK_R,
    flare: { ...flare, ell_end: L0 },
    under: { s0: -under, k: 1.05 },
    ring_floats: 12, // s, c3, T3, n3, r_nom, sides
    section_floats: 9, // s, origin3, quat4 (x, y, z, w), radius
    main: { ring_off: 0, ring_count: sched.s.length, length: curve.length },
    chains: chains.map((ch) => ({
      id: ch.id, branches: ch.branches, parent: ch.parentChain, parent_s: r4(ch.parent_s), s_emerge: r4(ch.s_emerge),
      level: B[ch.root].level, limb: ch.limb, owner: ch.owner, cluster: ch.cluster, root_r: r4(ch.rootRadius), length: r4(ch.length),
      end_r: r4(ch.rad[ch.rad.length - 1]), sec_off: ch.sec_off, sec_count: ch.sec_count,
    })),
    clusters: [],
  };
  const clusterSeen = new Set();
  for (const ch of chains) {
    if (ch.cluster && !clusterSeen.has(ch.cluster) && chains[ch.parentChain].limb !== NO_LIMB) {
      clusterSeen.add(ch.cluster);
      header.clusters.push({ id: ch.cluster, chain: ch.id, on_chain: ch.parentChain, attach_s: r4(ch.parent_s), s_emerge: r4(ch.s_emerge) });
    }
  }
  const skelBuffer = encodeSkel(header, [new Float32Array(ringTable), new Float32Array(secTable)]);

  return {
    bark: {
      positions: new Float32Array(out.pos), normals: new Float32Array(out.nor), uvs: new Float32Array(out.uv),
      uvs2: new Float32Array(out.uv2), tangents: new Float32Array(out.tan), colors: Uint8Array.from(out.col),
      indices: new Uint32Array(out.idx),
    },
    leafColors: leafCol,
    skelBuffer,
    info: { tubeVerts, rings: sched.s.length, chains: chains.length, limbs: nextLimb - 1, clusters: nextCluster - 1,
      ringStart, ringSides: sched.sides },
    check: { chains, B, curve, Rat, sched },
  };
}

function interpR(ch, s) {
  for (let i = 1; i < ch.s.length; i++) if (ch.s[i] >= s) {
    const f = (s - ch.s[i - 1]) / Math.max(ch.s[i] - ch.s[i - 1], 1e-9);
    return ch.rad[i - 1] + (ch.rad[i] - ch.rad[i - 1]) * f;
  }
  return ch.rad[ch.rad.length - 1];
}
const r4 = (x) => Math.round(x * 1e4) / 1e4;

// 'SKEL', u32 version, u32 json length (padded to 4), json, then for each block: u32 float count + floats
export function encodeSkel(header, blocks) {
  header.blocks = blocks.map((b) => b.length);
  let json = Buffer.from(JSON.stringify(header), 'utf8');
  const pad = (4 - (json.length % 4)) % 4;
  if (pad) json = Buffer.concat([json, Buffer.alloc(pad, 0x20)]);
  const head = Buffer.alloc(12);
  head.write('SKEL', 0, 'ascii');
  head.writeUInt32LE(header.version, 4);
  head.writeUInt32LE(json.length, 8);
  const parts = [head, json];
  for (const b of blocks) {
    const n = Buffer.alloc(4); n.writeUInt32LE(b.length, 0);
    parts.push(n, Buffer.from(b.buffer, b.byteOffset, b.byteLength));
  }
  return Buffer.concat(parts);
}

export function decodeSkel(buf) {
  if (buf.toString('ascii', 0, 4) !== 'SKEL') throw new Error('not a .skel file');
  const jl = buf.readUInt32LE(8);
  const header = JSON.parse(buf.toString('utf8', 12, 12 + jl));
  let o = 12 + jl;
  const blocks = [];
  for (let i = 0; i < header.blocks.length; i++) {
    const n = buf.readUInt32LE(o); o += 4;
    blocks.push(new Float32Array(buf.buffer.slice(buf.byteOffset + o, buf.byteOffset + o + n * 4)));
    o += n * 4;
  }
  return { header, blocks };
}

// ------------------------------------------------------------------ self check
// Rebuilds every EZ-Tree ring vertex of the non-main chains from the captured sections (pre-lean
// data in `check`): proves the capture is exact. Returns the largest error (model units).
export function checkCapture(tree, built) {
  const { chains, B } = built.check;
  const V = tree.branches.verts;
  let worst = 0;
  for (const ch of chains) {
    if (ch.id === 0) continue;
    for (const bid of ch.branches) {
      const r = B[bid], N1 = r.seg + 1;
      for (let v = r.v0; v < r.v1; v++) {
        const local = v - r.v0, i = Math.floor(local / N1), j = local % N1;
        const sec = r.sections[i], a = (2 * Math.PI * j) / r.seg;
        const p = add(v3(sec.origin), rotQ(sec.quat, [Math.cos(a) * sec.radius, 0, Math.sin(a) * sec.radius]));
        worst = Math.max(worst, len(sub(p, [V[v * 3], V[v * 3 + 1], V[v * 3 + 2]])));
      }
    }
  }
  return worst;
}
