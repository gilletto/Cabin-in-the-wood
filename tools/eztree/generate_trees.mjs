// Woodland - headless generator of European autumn trees with EZ-Tree (Dan Greenheck, MIT).
//
// Usage (from the tools/eztree folder, after `npm install`):
//   node generate_trees.mjs --out ../../assets/nature/trees [--previews <folder>] [--only beech,oak]
// Options:
//   --out <dir>        output folder (creates <species>/<species>_<n>.glb and trees.json)
//   --previews <dir>   also writes an orthographic PNG silhouette for each tree
//                      (use a folder OUTSIDE the Godot project, otherwise Godot imports them)
//   --only <list>      regenerates only the listed species (the other entries of trees.json stay)
//   --modules <dir>    alternative node_modules folder (if the script is not next to node_modules)
//   --leaves <dir>     folder with the EZ-Tree leaf PNGs for the previews
//                      (default: node_modules/@dgreenheck/ez-tree/src/lib/assets/leaves)
//
// No Godot, no browser: EZ-Tree runs in Node with a fake `document`
// (the package textures are not needed, the geometry is all we export).
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { writeGLB, decodePNG, encodePNG } from './lib_glb_png.mjs';
import { installSkeletonCapture, buildTree, checkCapture } from './skeleton.mjs';

// ------------------------------------------------------------------ arguments
const args = {};
for (let i = 2; i < process.argv.length; i++) {
  const a = process.argv[i];
  if (a.startsWith('--')) args[a.slice(2)] = process.argv[i + 1] && !process.argv[i + 1].startsWith('--') ? process.argv[++i] : true;
}
const HERE = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.resolve(args.out || path.join(HERE, 'out'));
const PREV = args.previews ? path.resolve(args.previews) : null;
const ONLY = args.only ? String(args.only).split(',') : null;
const MODULES = args.modules ? path.resolve(args.modules) : path.join(HERE, 'node_modules');

// ------------------------------------------------------------------ fake DOM
// three.TextureLoader (called by EZ-Tree when the module loads) creates an <img>:
// we give it an inert object. No image is ever decoded.
const fakeEl = () => ({ style: {}, addEventListener() {}, removeEventListener() {}, setAttribute() {}, getContext: () => null });
globalThis.document = { createElementNS: fakeEl, createElement: fakeEl };
globalThis.self = globalThis;

const THREE = await import(pathToFileURL(path.join(MODULES, 'three/build/three.module.js')).href);
const EZ = await import(pathToFileURL(path.join(MODULES, '@dgreenheck/ez-tree/build/ez-tree.es.js')).href);
const { Tree } = EZ;
const LEAF_DIR = path.resolve(args.leaves || path.join(MODULES, '@dgreenheck/ez-tree/src/lib/assets/leaves'));

// ------------------------------------------------------------------ patch EZ-Tree
// 1) Remembers the Branch class (used by the whorls below). The bark UVs of EZ-Tree are not
//    used: skeleton.mjs gives every bark vertex the shared bark coordinates.
const proto = Tree.prototype;
const origGenerateBranch = proto.generateBranch;
proto.generateBranch = function (branch) {
  this._BranchClass = branch.constructor;
  origGenerateBranch.call(this, branch);
};

// 2) Whorls for the spruce: the level-1 branches grow in groups at the same height,
//    distributed radially, instead of scattered at random along the trunk. Logic copied from
//    Tree.generateChildBranches of EZ-Tree (MIT), changing only position and radial angle.
const origGenerateChildBranches = proto.generateChildBranches;
proto.generateChildBranches = function (count, level, sections) {
  const wh = this._whorl;
  if (!wh || level !== 1) return origGenerateChildBranches.call(this, count, level, sections);
  const opt = this.options;
  const nWhorls = Math.ceil(count / wh.perWhorl);
  const s0 = opt.branch.start[level];
  let i = 0;
  for (let k = 0; k < nWhorls && i < count; k++) {
    const t = s0 + (1 - s0) * Math.pow((k + 0.5 + this.rng.random(0.3, -0.3)) / nWhorls, wh.spacingPow || 1);
    const nHere = Math.min(count - i, wh.perWhorl + Math.round(this.rng.random(1, -1)));
    const radialOffset = this.rng.random();
    for (let m = 0; m < nHere; m++, i++) {
      const childBranchStart = Math.min(0.995, Math.max(s0, t));
      const sectionIndex = Math.floor(childBranchStart * (sections.length - 1));
      const sectionA = sections[sectionIndex];
      const sectionB = sectionIndex === sections.length - 1 ? sectionA : sections[sectionIndex + 1];
      const alpha = (childBranchStart - sectionIndex / (sections.length - 1)) / (1 / (sections.length - 1));
      const origin = new THREE.Vector3().lerpVectors(sectionA.origin, sectionB.origin, alpha);
      const radius = opt.branch.radius[level] * ((1 - alpha) * sectionA.radius + alpha * sectionB.radius);
      const qA = new THREE.Quaternion().setFromEuler(sectionA.orientation);
      const qB = new THREE.Quaternion().setFromEuler(sectionB.orientation);
      const parentOrientation = new THREE.Euler().setFromQuaternion(qB.slerp(qA, alpha));
      const radialAngle = 2 * Math.PI * (radialOffset + m / nHere + this.rng.random(0.06, -0.06));
      const angle = opt.branch.angle[level] + this.rng.random(wh.angleJitter || 0, -(wh.angleJitter || 0));
      const q1 = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(1, 0, 0), angle / (180 / Math.PI));
      const q2 = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), radialAngle);
      const q3 = new THREE.Quaternion().setFromEuler(parentOrientation);
      const orientation = new THREE.Euler().setFromQuaternion(q3.multiply(q2.multiply(q1)));
      const lenJ = 1 + this.rng.random(wh.lengthJitter || 0, -(wh.lengthJitter || 0));
      const length = opt.branch.length[level] * (1 - childBranchStart) * lenJ;
      this.branchQueue.push(new this._BranchClass(origin, orientation, length, radius, level,
        opt.branch.sections[level], opt.branch.segments[level]));
    }
  }
};

// 3) Skeleton capture (skeleton.mjs): sections, parents and vertex ranges of every branch.
//    Installed last, so it wraps the two patches above.
installSkeletonCapture(proto, THREE);

// ------------------------------------------------------------------ species
// Units: metres. All the options are in the EZ-Tree schema (TreeOptions);
// `extra` holds the touch-ups made by this script after generation.
const base = () => ({
  seed: 0,
  type: 'deciduous',
  bark: { type: 'oak', tint: 0xffffff, flatShading: false, textured: false, textureScale: { x: 1, y: 1 } },
  branch: {
    levels: 3,
    angle: { 1: 50, 2: 50, 3: 45 },
    children: { 0: 8, 1: 5, 2: 4 },
    force: { direction: { x: 0, y: 1, z: 0 }, strength: 0.0008 },
    gnarliness: { 0: 0.01, 1: 0.05, 2: 0.05, 3: 0.04 },
    length: { 0: 9, 1: 5, 2: 2.5, 3: 0.9 },
    radius: { 0: 0.2, 1: 0.45, 2: 0.55, 3: 0.6 },
    sections: { 0: 14, 1: 8, 2: 5, 3: 3 },
    segments: { 0: 10, 1: 6, 2: 4, 3: 3 },
    start: { 1: 0.6, 2: 0.25, 3: 0.2 },
    taper: { 0: 0.45, 1: 0.6, 2: 0.7, 3: 0.75 },
    twist: { 0: 0, 1: 0, 2: 0, 3: 0 },
  },
  leaves: { type: 'aspen', billboard: 'double', angle: 35, count: 4, start: 0.3, size: 1.3, sizeVariance: 0.3, tint: 0xffffff, alphaTest: 0.5 },
  trellis: { enabled: false },
});

// Saplings: fewer sections/segments, they are small and numerous.
const YOUNG_MESH = { sections: { 0: 8, 1: 5, 2: 3, 3: 2 }, segments: { 0: 6, 1: 4, 2: 3, 3: 3 } };

const merge = (a, b) => {
  for (const k in b) {
    if (b[k] && typeof b[k] === 'object' && !Array.isArray(b[k]) && a[k] && typeof a[k] === 'object') merge(a[k], b[k]);
    else a[k] = b[k];
  }
  return a;
};
const scaleLengths = (o, s, levels = [0, 1, 2, 3]) => { for (const l of levels) if (o.branch.length[l] != null) o.branch.length[l] *= s; };

// Each species: function (variant, young) -> { options, extra }
const SPECIES = {
  beech: {
    name: 'European beech (Fagus sylvatica)',
    adults: [{ seed: 1101, s: 1.0 }, { seed: 1207, s: 1.05 }, { seed: 1313, s: 0.92 }],
    youngs: [{ seed: 1501, s: 1.0 }, { seed: 1607, s: 0.75 }],
    build(v, young) {
      const o = merge(base(), {
        seed: v.seed,
        bark: { type: 'oak' },
        branch: {
          length: { 0: 9.5, 1: 6.0, 2: 2.8, 3: 0.9 },
          radius: { 0: 0.21, 1: 0.45, 2: 0.55, 3: 0.6 },
          angle: { 1: 54, 2: 48, 3: 45 },
          children: { 0: 9, 1: 5, 2: 4 },
          sections: { 0: 14, 1: 8, 2: 5, 3: 2 },
          start: { 1: 0.62, 2: 0.25, 3: 0.2 },
          gnarliness: { 0: 0.006, 1: 0.04, 2: 0.04, 3: 0.03 },
          force: { strength: 0.0006 },
        },
        leaves: { type: 'aspen', count: 4, size: 1.35, angle: 35 },
      });
      const extra = { flare: 0.3, lobes: 5, lean_deg: 0, underground_m: 0.6 };
      if (young) {
        merge(o, { branch: { levels: 3, length: { 0: 2.2, 1: 1.6, 2: 0.8, 3: 0.35 }, radius: { 0: 0.045 },
          children: { 0: 6, 1: 3, 2: 3 }, start: { 1: 0.4 }, ...YOUNG_MESH }, leaves: { size: 0.7, count: 4 } });
        extra.flare = 0.15;
      }
      scaleLengths(o, v.s);
      o.branch.radius[0] *= Math.sqrt(v.s);
      return { options: o, extra };
    },
  },
  oak: {
    name: 'Oak (Quercus robur / petraea)',
    adults: [{ seed: 2101, s: 1.0 }, { seed: 2207, s: 1.08 }, { seed: 2311, s: 0.9 }],
    youngs: [{ seed: 2501, s: 1.0 }, { seed: 2609, s: 0.75 }],
    build(v, young) {
      const o = merge(base(), {
        seed: v.seed,
        bark: { type: 'oak' },
        branch: {
          length: { 0: 6.5, 1: 7.0, 2: 3.4, 3: 1.1 },
          radius: { 0: 0.28, 1: 0.55, 2: 0.55, 3: 0.6 },
          angle: { 1: 56, 2: 48, 3: 45 },
          children: { 0: 7, 1: 5, 2: 4 },
          sections: { 0: 14, 1: 8, 2: 5, 3: 2 },
          start: { 1: 0.6, 2: 0.15, 3: 0.2 },
          taper: { 0: 0.35, 1: 0.6, 2: 0.7, 3: 0.75 },
          gnarliness: { 0: 0.035, 1: 0.09, 2: 0.07, 3: 0.05 },
          twist: { 1: 0.08 },
          force: { strength: 0.0004 },
        },
        leaves: { type: 'oak', count: 4, size: 1.4, angle: 40 },
      });
      const extra = { flare: 0.45, lobes: 4, lean_deg: 2.5, underground_m: 0.6 };
      if (young) {
        merge(o, { branch: { length: { 0: 1.8, 1: 1.7, 2: 0.8, 3: 0.35 }, radius: { 0: 0.05 }, angle: { 1: 50 },
          children: { 0: 5, 1: 3, 2: 3 }, start: { 1: 0.5 }, ...YOUNG_MESH }, leaves: { size: 0.7 } });
        extra.flare = 0.2;
      }
      scaleLengths(o, v.s);
      o.branch.radius[0] *= Math.sqrt(v.s);
      return { options: o, extra };
    },
  },
  birch: {
    name: 'Silver birch (Betula pendula)',
    adults: [{ seed: 3101, s: 1.0 }, { seed: 3203, s: 1.07 }, { seed: 3307, s: 0.88 }],
    youngs: [{ seed: 3501, s: 1.0 }, { seed: 3607, s: 0.75 }],
    build(v, young) {
      const o = merge(base(), {
        seed: v.seed,
        bark: { type: 'birch' },
        branch: {
          length: { 0: 11.0, 1: 3.2, 2: 1.7, 3: 0.8 },
          radius: { 0: 0.13, 1: 0.4, 2: 0.55, 3: 0.6 },
          angle: { 1: 36, 2: 55, 3: 70 },
          children: { 0: 14, 1: 4, 2: 3 },
          sections: { 0: 16, 1: 7, 2: 4, 3: 2 },
          start: { 1: 0.38, 2: 0.2, 3: 0.1 },
          taper: { 0: 0.5, 1: 0.6, 2: 0.7, 3: 0.75 },
          gnarliness: { 0: 0.012, 1: 0.04, 2: 0.04, 3: 0.03 },
          force: { strength: -0.0005 },
        },
        leaves: { type: 'aspen', count: 4, size: 0.85, angle: 30 },
      });
      const extra = { flare: 0.15, lobes: 3, lean_deg: 4, underground_m: 0.5 };
      if (young) {
        merge(o, { branch: { length: { 0: 3.2, 1: 1.1, 2: 0.6, 3: 0.3 }, radius: { 0: 0.035 },
          children: { 0: 8, 1: 3, 2: 2 }, start: { 1: 0.3 }, ...YOUNG_MESH }, leaves: { size: 0.55 } });
        extra.flare = 0.08;
      }
      scaleLengths(o, v.s);
      o.branch.radius[0] *= Math.sqrt(v.s);
      return { options: o, extra };
    },
  },
  spruce: {
    name: 'Norway spruce (Picea abies)',
    adults: [{ seed: 4101, s: 1.0 }, { seed: 4203, s: 1.1 }, { seed: 4307, s: 0.88 }],
    youngs: [],
    build(v) {
      const o = merge(base(), {
        seed: v.seed,
        type: 'evergreen',
        bark: { type: 'pine' },
        branch: {
          levels: 1,
          length: { 0: 22, 1: 5.4 },
          radius: { 0: 0.22, 1: 0.12 },
          angle: { 1: 100 },
          children: { 0: 80 },
          start: { 1: 0.075 },
          sections: { 0: 18, 1: 4 },
          segments: { 0: 10, 1: 3 },
          gnarliness: { 0: 0.004, 1: 0.03 },
          force: { strength: 0.0004 },
        },
        leaves: { type: 'pine', count: 11, size: 1.25, angle: 50, start: 0.1, sizeVariance: 0.25 },
      });
      const extra = { flare: 0.3, lobes: 5, lean_deg: 0, underground_m: 0.6, leafTopShrink: 10, whorl: { perWhorl: 5, angleJitter: 8, lengthJitter: 0.15 } };
      o.branch.length[0] *= v.s;
      o.branch.length[1] *= v.s;
      o.branch.radius[0] *= Math.sqrt(v.s);
      return { options: o, extra };
    },
  },
};

// ------------------------------------------------------------------ generation
function generate(options, extra) {
  const tree = new Tree();
  tree.options.copy(structuredClone(options));
  tree._whorl = extra.whorl || null;
  tree.generate();
  const l = tree.leaves;

  // Two draws, in this order, as before: flare phase, then lean direction.
  const rnd = mulberry(options.seed * 7 + 3);
  const phase = rnd() * Math.PI * 2;
  let leanDir = 0, leanQuat = null;
  if (extra.lean_deg) {
    leanDir = rnd() * Math.PI * 2;
    leanQuat = new THREE.Quaternion().setFromAxisAngle(
      new THREE.Vector3(Math.cos(leanDir), 0, Math.sin(leanDir)), (extra.lean_deg * Math.PI) / 180);
  }

  // Bark: the main chain becomes a round tube, every bark vertex gets the shared bark
  // coordinates (skeleton.mjs). Lean already applied.
  const built = buildTree(tree, { ...extra, _phase: phase }, options, THREE, leanQuat);
  const captureErr = checkCapture(tree, built);
  if (captureErr > 1e-4) throw new Error(`skeleton capture error ${captureErr}`);

  // Leaves: face normals for each card (EZ-Tree reuses the normal of the first card
  // also for the one rotated by 90 degrees) and V flipped for the glTF convention.
  let lpos = Array.from(l.verts), lidx = Array.from(l.indices);
  const luv = [], lnor = [];
  for (let q = 0; q < lpos.length / 12; q++) {
    const p = (i) => [lpos[q * 12 + i * 3], lpos[q * 12 + i * 3 + 1], lpos[q * 12 + i * 3 + 2]];
    const a = p(0), bb = p(1), c = p(2);
    const e1 = sub(bb, a), e2 = sub(c, a);
    const n = norm(cross(e1, e2));
    for (let i = 0; i < 4; i++) lnor.push(...n);
  }
  if (extra.leafTopShrink) {
    // Smaller cards toward the top (tapered tip of the spruce).
    let top = 0;
    for (let i = 1; i < lpos.length; i += 3) top = Math.max(top, lpos[i]);
    for (let q = 0; q < lpos.length / 12; q++) {
      const o = [0, 1, 2].map((a) => (lpos[q * 12 + 3 + a] + lpos[q * 12 + 6 + a]) / 2);
      const f = 0.3 + 0.7 * Math.min(1, Math.max(0, (top - o[1]) / extra.leafTopShrink));
      for (let i = 0; i < 4; i++) for (let a = 0; a < 3; a++) {
        const k = q * 12 + i * 3 + a;
        lpos[k] = o[a] + (lpos[k] - o[a]) * f;
      }
    }
  }
  for (let i = 0; i < l.uvs.length; i += 2) luv.push(l.uvs[i], 1 - l.uvs[i + 1]);

  if (leanQuat) {
    const v = new THREE.Vector3();
    const rot = (arr) => {
      for (let i = 0; i < arr.length; i += 3) {
        v.set(arr[i], arr[i + 1], arr[i + 2]).applyQuaternion(leanQuat);
        arr[i] = v.x; arr[i + 1] = v.y; arr[i + 2] = v.z;
      }
    };
    rot(lpos); rot(lnor);
  }

  // Normalizes the bark normals.
  const nor = built.bark.normals;
  for (let i = 0; i < nor.length; i += 3) {
    const n = norm([nor[i], nor[i + 1], nor[i + 2]]);
    nor[i] = n[0]; nor[i + 1] = n[1]; nor[i + 2] = n[2];
  }

  return {
    bark: built.bark,
    leaves: { positions: new Float32Array(lpos), normals: new Float32Array(lnor), uvs: new Float32Array(luv), indices: new Uint32Array(lidx), colors: built.leafColors },
    tube: built.info,
    skel: built.skelBuffer,
    leanDir,
  };
}

function mulberry(a) {
  return () => { a |= 0; a = (a + 0x6d2b79f5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };

// ------------------------------------------------------------------ measurements
function measure(g, extra) {
  const P = g.bark.positions, L = g.leaves.positions, t = g.tube;
  let maxY = 0;
  for (let i = 1; i < P.length; i += 3) maxY = Math.max(maxY, P[i]);
  for (let i = 1; i < L.length; i += 3) maxY = Math.max(maxY, L[i]);
  // Trunk rings: mean radius (centre = mean of the vertices) at height y
  // Main tube rings: mean radius (centre = mean of the vertices) at height y
  const rings = [];
  for (let i = 0; i < t.rings; i++) {
    const st = t.ringStart[i], n = t.ringSides[i];
    let c = [0, 0, 0];
    for (let j = 0; j < n; j++) for (let a = 0; a < 3; a++) c[a] += P[(st + j) * 3 + a];
    c = c.map((x) => x / n);
    let r = 0;
    for (let j = 0; j < n; j++) { const k = (st + j) * 3; r += Math.hypot(P[k] - c[0], P[k + 2] - c[2]); }
    rings.push({ y: c[1], r: r / n, c });
  }
  const radiusAt = (y) => {
    for (let i = 1; i < rings.length; i++) if (rings[i].y >= y) {
      const a = rings[i - 1], b = rings[i], f = (y - a.y) / (b.y - a.y);
      return a.r + (b.r - a.r) * f;
    }
    return rings[rings.length - 1].r;
  };
  // Crown: centre = xz mean of the leaf vertices
  let cx = 0, cz = 0; const n = L.length / 3;
  for (let i = 0; i < L.length; i += 3) { cx += L[i]; cz += L[i + 2]; }
  cx /= n; cz /= n;
  const d = [], ys = [];
  for (let i = 0; i < L.length; i += 3) { d.push(Math.hypot(L[i] - cx, L[i + 2] - cz)); ys.push(L[i + 1]); }
  d.sort((a, b) => a - b); ys.sort((a, b) => a - b);
  const pct = (arr, p) => arr[Math.min(arr.length - 1, Math.floor(p * arr.length))];
  let minX = Infinity, maxX = -Infinity, minZ = Infinity, maxZ = -Infinity, minY = Infinity;
  for (const A of [P, L]) for (let i = 0; i < A.length; i += 3) {
    minX = Math.min(minX, A[i]); maxX = Math.max(maxX, A[i]);
    minZ = Math.min(minZ, A[i + 2]); maxZ = Math.max(maxZ, A[i + 2]);
    minY = Math.min(minY, A[i + 1]);
  }
  const r2 = (x) => Math.round(x * 100) / 100, r3 = (x) => Math.round(x * 1000) / 1000;
  return {
    height_m: r2(maxY),
    crown_radius_m: r2(pct(d, 0.95)),
    crown_radius_max_m: r2(d[d.length - 1]),
    crown_center_xz: [r2(cx), r2(cz)],
    crown_base_height_m: r2(pct(ys, 0.02)),
    trunk_base_radius_m: r3(radiusAt(0.3)),
    trunk_radius_at_1_3m: r3(radiusAt(1.3)),
    trunk_diameter_at_1_3m: r3(2 * radiusAt(1.3)),
    lean: { deg: extra.lean_deg || 0, direction_deg: Math.round((g.leanDir * 180) / Math.PI) },
    bounds_min: [r2(minX), r2(minY), r2(minZ)],
    bounds_max: [r2(maxX), r2(maxY), r2(maxZ)],
    bark_tris: g.bark.indices.length / 3,
    leaf_tris: g.leaves.indices.length / 3,
    bark_verts: g.bark.positions.length / 3,
    leaf_verts: g.leaves.positions.length / 3,
    leaf_cards: g.leaves.indices.length / 6,
  };
}

// ------------------------------------------------------------------ preview
const leafTexCache = {};
function leafTex(type) {
  if (!leafTexCache[type]) leafTexCache[type] = decodePNG(fs.readFileSync(path.join(LEAF_DIR, `${type}_color.png`)));
  return leafTexCache[type];
}
function renderPreview(g, leafType, title, file) {
  const VW = 256, VH = 384, PPM = 12.5; // pixels per metre, the same for all species
  const W = VW * 2 + 4, H = VH;
  const img = new Uint8Array(W * H * 3);
  for (let i = 0; i < W * H; i++) img.set([226, 232, 238], i * 3);
  const tex = leafTex(leafType);
  const views = [ { ox: 0, ax: 0, az: 2 }, { ox: VW + 4, ax: 2, az: 0 } ];
  const groundY = H - 16;
  for (const vw of views) {
    const zbuf = new Float32Array(VW * H).fill(-Infinity);
    for (let y = groundY; y < H; y++) for (let x = 0; x < VW; x++) img.set([150, 140, 110], (y * W + vw.ox + x) * 3);
    // little 1.8 m figure for scale
    for (let y = groundY - Math.round(1.8 * PPM); y < groundY; y++) for (let x = 8; x < 8 + Math.round(0.45 * PPM); x++) img.set([60, 60, 200], (y * W + vw.ox + x) * 3);
    const proj = (A, i) => [vw.ox + VW / 2 + A[i + vw.ax] * PPM, groundY - A[i + 1] * PPM, A[i + vw.az] * (vw.ax === 0 ? 1 : -1)];
    const drawMesh = (m, isLeaf) => {
      const P = m.positions, I = m.indices, U = m.uvs, Nn = m.normals;
      for (let t = 0; t < I.length; t += 3) {
        const ia = I[t], ib = I[t + 1], ic = I[t + 2];
        const a = proj(P, ia * 3), b = proj(P, ib * 3), c = proj(P, ic * 3);
        const minx = Math.max(vw.ox, Math.floor(Math.min(a[0], b[0], c[0]))), maxx = Math.min(vw.ox + VW - 1, Math.ceil(Math.max(a[0], b[0], c[0])));
        const miny = Math.max(0, Math.floor(Math.min(a[1], b[1], c[1]))), maxy = Math.min(H - 1, Math.ceil(Math.max(a[1], b[1], c[1])));
        const area = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]);
        if (Math.abs(area) < 1e-9) continue;
        // simple light from the normal
        const nx = (Nn[ia * 3] + Nn[ib * 3] + Nn[ic * 3]) / 3, ny = (Nn[ia * 3 + 1] + Nn[ib * 3 + 1] + Nn[ic * 3 + 1]) / 3;
        const shade = isLeaf ? 1 : 0.55 + 0.45 * Math.max(0, 0.5 * ny + 0.7 * nx + 0.3);
        for (let y = miny; y <= maxy; y++) for (let x = minx; x <= maxx; x++) {
          const px = x + 0.5, py = y + 0.5;
          const w0 = ((b[0] - px) * (c[1] - py) - (b[1] - py) * (c[0] - px)) / area;
          const w1 = ((c[0] - px) * (a[1] - py) - (c[1] - py) * (a[0] - px)) / area;
          const w2 = 1 - w0 - w1;
          if (w0 < 0 || w1 < 0 || w2 < 0) continue;
          const z = w0 * a[2] + w1 * b[2] + w2 * c[2];
          const zi = y * VW + (x - vw.ox);
          if (z <= zbuf[zi]) continue;
          let col;
          if (isLeaf) {
            const u = w0 * U[ia * 2] + w1 * U[ib * 2] + w2 * U[ic * 2];
            const v = w0 * U[ia * 2 + 1] + w1 * U[ib * 2 + 1] + w2 * U[ic * 2 + 1];
            const tx = Math.min(tex.width - 1, Math.max(0, Math.floor(u * tex.width)));
            const ty = Math.min(tex.height - 1, Math.max(0, Math.floor(v * tex.height)));
            const k = (ty * tex.width + tx) * 4;
            if (tex.data[k + 3] < 128) continue;
            col = [tex.data[k], tex.data[k + 1], tex.data[k + 2]];
          } else col = [110 * shade, 80 * shade, 55 * shade];
          zbuf[zi] = z;
          img.set(col.map((q) => Math.max(0, Math.min(255, q))), (y * W + x) * 3);
        }
      }
    };
    drawMesh(g.bark, false);
    drawMesh(g.leaves, true);
  }
  // horizontal guide lines every 5 m
  for (let m = 5; m * PPM < groundY; m += 5) {
    const y = Math.round(groundY - m * PPM);
    for (let x = 0; x < W; x += 3) { const k = (y * W + x) * 3; if (img[k] === 226) img.set([170, 170, 170], k); }
  }
  void title;
  fs.writeFileSync(file, encodePNG(W, H, img));
}

// ------------------------------------------------------------------ main
const results = {};
const prevJsonPath = path.join(OUT, 'trees.json');
let manifest = { generator: {}, trees: {} };
if (ONLY && fs.existsSync(prevJsonPath)) manifest = JSON.parse(fs.readFileSync(prevJsonPath, 'utf8'));
manifest.generator = {
  tool: 'EZ-Tree @dgreenheck/ez-tree@1.1.0 (MIT) + tools/eztree/generate_trees.mjs',
  units: 'metres, trunk base at the origin, +Y up',
  materials: { bark: 'shared bark coordinates: UV = (px, pz) around the pith, UV2 = (s, r_nom) along the chain, TANGENT around, COLOR_0 = (limb, cluster lo, cluster hi, kind); see skeleton.mjs', leaves: 'cards with full 0..1 UVs, stalk at the bottom (v=1); COLOR_0 ids as the bark' },
  underground: 'the trunk continues below y=0 by underground_m (see extra) for uneven terrain',
  measurement_notes: 'crown_radius_m = 95th percentile of the horizontal distance of the leaf vertices from the crown centre; crown_base_height_m = 2nd percentile of the height of the leaf vertices',
};

fs.mkdirSync(OUT, { recursive: true });
if (PREV) fs.mkdirSync(PREV, { recursive: true });
for (const [sp, def] of Object.entries(SPECIES)) {
  if (ONLY && !ONLY.includes(sp)) continue;
  fs.mkdirSync(path.join(OUT, sp), { recursive: true });
  const list = [
    ...def.adults.map((v, i) => ({ v, young: false, name: `${sp}_${i + 1}` })),
    ...def.youngs.map((v, i) => ({ v, young: true, name: `${sp}_young_${i + 1}` })),
  ];
  for (const it of list) {
    const { options, extra } = def.build(it.v, it.young);
    const g = generate(options, extra);
    const m = measure(g, extra);
    const glb = writeGLB({
      name: it.name,
      extras: { species: sp, height_m: m.height_m, crown_radius_m: m.crown_radius_m, trunk_base_radius_m: m.trunk_base_radius_m },
      primitives: [
        { ...g.bark, material: { name: 'bark', pbrMetallicRoughness: { baseColorFactor: [0.36, 0.31, 0.27, 1], metallicFactor: 0, roughnessFactor: 0.95 } } },
        { ...g.leaves, material: { name: 'leaves', doubleSided: true, pbrMetallicRoughness: { baseColorFactor: [0.78, 0.45, 0.14, 1], metallicFactor: 0, roughnessFactor: 0.9 } } },
      ],
    });
    const rel = `${sp}/${it.name}.glb`;
    fs.writeFileSync(path.join(OUT, rel), glb);
    // skeleton sidecar next to the model (read by scripts/felling/tree_skeleton.gd)
    fs.writeFileSync(path.join(OUT, `${sp}/${it.name}.skel`), g.skel);
    manifest.trees[rel] = {
      species: def.name,
      young: it.young,
      seed: options.seed,
      variant_scale: it.v.s,
      ...m,
      file_bytes: glb.length,
      skel: `${sp}/${it.name}.skel`,
      tube: { rings: g.tube.rings, verts: g.tube.tubeVerts, chains: g.tube.chains, limbs: g.tube.limbs, clusters: g.tube.clusters },
      eztree_leaf_texture_used_in_preview: `${options.leaves.type}_color.png`,
      extra,
      options,
    };
    if (PREV) renderPreview(g, options.leaves.type, it.name, path.join(PREV, `${it.name}.png`));
    console.log(`${rel.padEnd(30)} h=${m.height_m}m crown_r=${m.crown_radius_m} base=${m.crown_base_height_m} r0.3=${m.trunk_base_radius_m} d1.3=${m.trunk_diameter_at_1_3m} bark=${m.bark_tris} leaf=${m.leaf_tris} rings=${g.tube.rings} limbs=${g.tube.limbs} clusters=${g.tube.clusters} ${(glb.length / 1024).toFixed(0)}KB skel=${(g.skel.length / 1024).toFixed(0)}KB`);
  }
}
fs.writeFileSync(prevJsonPath, JSON.stringify(manifest, null, 2));
