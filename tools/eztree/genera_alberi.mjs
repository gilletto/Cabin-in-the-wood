// Woodland - generatore headless di alberi autunnali europei con EZ-Tree (Dan Greenheck, MIT).
//
// Uso (dalla cartella tools/eztree, dopo `npm install`):
//   node genera_alberi.mjs --out ../../assets/nature/alberi [--previews <cartella>] [--only faggio,quercia]
// Opzioni:
//   --out <dir>        cartella di uscita (crea <specie>/<specie>_<n>.glb e alberi.json)
//   --previews <dir>   scrive anche una silhouette PNG ortografica per ogni albero
//                      (usa una cartella FUORI dal progetto Godot, altrimenti Godot le importa)
//   --only <lista>     rigenera solo le specie indicate (le altre voci di alberi.json restano)
//   --modules <dir>    cartella node_modules alternativa (se lo script non sta accanto a node_modules)
//   --leaves <dir>     cartella con le PNG delle foglie di EZ-Tree per le anteprime
//                      (default: node_modules/@dgreenheck/ez-tree/src/lib/assets/leaves)
//
// Nessun Godot, nessun browser: EZ-Tree gira in Node con un finto `document`
// (le texture del pacchetto non servono, la geometria e' tutto cio' che esportiamo).
import fs from 'node:fs';
import path from 'node:path';
import { pathToFileURL, fileURLToPath } from 'node:url';
import { writeGLB, decodePNG, encodePNG } from './lib_glb_png.mjs';

// ------------------------------------------------------------------ argomenti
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

// ------------------------------------------------------------------ finto DOM
// three.TextureLoader (chiamato da EZ-Tree al caricamento del modulo) crea un <img>:
// gli diamo un oggetto inerte. Nessuna immagine viene mai decodificata.
const fakeEl = () => ({ style: {}, addEventListener() {}, removeEventListener() {}, setAttribute() {}, getContext: () => null });
globalThis.document = { createElementNS: fakeEl, createElement: fakeEl };
globalThis.self = globalThis;

const THREE = await import(pathToFileURL(path.join(MODULES, 'three/build/three.module.js')).href);
const EZ = await import(pathToFileURL(path.join(MODULES, '@dgreenheck/ez-tree/build/ez-tree.es.js')).href);
const { Tree } = EZ;
const LEAF_DIR = path.resolve(args.leaves || path.join(MODULES, '@dgreenheck/ez-tree/src/lib/assets/leaves'));

// ------------------------------------------------------------------ patch EZ-Tree
// 1) UV della corteccia: EZ-Tree mette V = 0/1 alternato per sezione (texture specchiata).
//    Le ricalcoliamo: U gira attorno al ramo (0..nU, nU = ripetizioni intere), V cresce lungo
//    la lunghezza in metri / larghezza di una ripetizione => texel quadrati, texture tileabile.
//    I rami "terminali" (prosecuzione dello stesso asse) ereditano V e scala dal genitore.
const BARK_TILE_M = 1.0; // una ripetizione della texture copre ~1 m di corteccia
const proto = Tree.prototype;
const origGenerateBranch = proto.generateBranch;
proto.generateBranch = function (branch) {
  if (!this._uvCont) { this._uvCont = new Map(); this._mainTop = null; this._trunk = null; }
  this._BranchClass = branch.constructor;
  const start = this.branches.verts.length / 3;
  origGenerateBranch.call(this, branch);
  const V = this.branches.verts, UV = this.branches.uvs;
  const seg = branch.segmentCount, N = seg + 1, rings = branch.sectionCount + 1;
  const key = (x, y, z) => `${x.toFixed(3)},${y.toFixed(3)},${z.toFixed(3)}`;
  const centers = [];
  for (let i = 0; i < rings; i++) {
    let cx = 0, cy = 0, cz = 0;
    for (let j = 0; j < seg; j++) { const k = (start + i * N + j) * 3; cx += V[k]; cy += V[k + 1]; cz += V[k + 2]; }
    centers.push([cx / seg, cy / seg, cz / seg]);
  }
  const o = branch.origin;
  const inherited = this._uvCont.get(key(o.x, o.y, o.z));
  let nU, w, v0, isMain;
  if (inherited && inherited.seg === seg) ({ nU, w, v: v0, isMain } = inherited);
  else {
    const r0 = Math.max(branch.radius, 1e-4);
    nU = Math.max(1, Math.round((2 * Math.PI * r0) / BARK_TILE_M));
    w = (2 * Math.PI * r0) / nU;
    w = Math.max(w, 0.02);
    v0 = 0;
    isMain = branch.level === 0;
  }
  let s = 0;
  for (let i = 0; i < rings; i++) {
    if (i > 0) { const a = centers[i], b = centers[i - 1]; s += Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]); }
    for (let j = 0; j <= seg; j++) {
      const k = (start + i * N + j) * 2;
      UV[k] = (j / seg) * nU;
      UV[k + 1] = v0 + s / w;
    }
  }
  const last = centers[rings - 1];
  this._uvCont.set(key(last[0], last[1], last[2]), { nU, w, v: v0 + s / w, seg, isMain });
  if (branch.level === 0) this._trunk = { start, seg, rings };
  if (isMain) this._mainTop = last;
};

// 2) Palchi (verticilli) per l'abete: i rami di livello 1 nascono a gruppi alla stessa quota,
//    distribuiti radialmente, invece che sparsi a caso lungo il tronco. Logica copiata da
//    Tree.generateChildBranches di EZ-Tree (MIT) cambiando solo posizione e angolo radiale.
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

// ------------------------------------------------------------------ specie
// Unita': metri. Tutte le opzioni sono nello schema di EZ-Tree (TreeOptions);
// `extra` contiene i ritocchi fatti da questo script dopo la generazione.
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

// Saplings: meno sezioni/segmenti, sono piccoli e numerosi.
const YOUNG_MESH = { sections: { 0: 8, 1: 5, 2: 3, 3: 2 }, segments: { 0: 6, 1: 4, 2: 3, 3: 3 } };

const merge = (a, b) => {
  for (const k in b) {
    if (b[k] && typeof b[k] === 'object' && !Array.isArray(b[k]) && a[k] && typeof a[k] === 'object') merge(a[k], b[k]);
    else a[k] = b[k];
  }
  return a;
};
const scaleLengths = (o, s, levels = [0, 1, 2, 3]) => { for (const l of levels) if (o.branch.length[l] != null) o.branch.length[l] *= s; };

// Ogni specie: funzione (variante, giovane) -> { options, extra }
const SPECIES = {
  faggio: {
    nome: 'Faggio (Fagus sylvatica)',
    adulti: [{ seed: 1101, s: 1.0 }, { seed: 1207, s: 1.05 }, { seed: 1313, s: 0.92 }],
    giovani: [{ seed: 1501, s: 1.0 }, { seed: 1607, s: 0.75 }],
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
  quercia: {
    nome: 'Quercia (Quercus robur / petraea)',
    adulti: [{ seed: 2101, s: 1.0 }, { seed: 2207, s: 1.08 }, { seed: 2311, s: 0.9 }],
    giovani: [{ seed: 2501, s: 1.0 }, { seed: 2609, s: 0.75 }],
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
  betulla: {
    nome: 'Betulla (Betula pendula)',
    adulti: [{ seed: 3101, s: 1.0 }, { seed: 3203, s: 1.07 }, { seed: 3307, s: 0.88 }],
    giovani: [{ seed: 3501, s: 1.0 }, { seed: 3607, s: 0.75 }],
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
  abete: {
    nome: 'Abete rosso (Picea abies)',
    adulti: [{ seed: 4101, s: 1.0 }, { seed: 4203, s: 1.1 }, { seed: 4307, s: 0.88 }],
    giovani: [],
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

// ------------------------------------------------------------------ generazione
function generate(options, extra) {
  const tree = new Tree();
  tree.options.copy(structuredClone(options));
  tree._whorl = extra.whorl || null;
  tree.generate();
  const b = tree.branches, l = tree.leaves;
  let pos = Array.from(b.verts), nor = Array.from(b.normals), uv = Array.from(b.uvs), idx = Array.from(b.indices);
  const trunk = tree._trunk;
  const N = trunk.seg + 1;

  // Svasatura alla base (contrafforti radicali) solo sui vertici del tronco.
  const rnd = mulberry(options.seed * 7 + 3);
  const phase = rnd() * Math.PI * 2;
  const flareAt = (y, j) => {
    const th = (j / trunk.seg) * Math.PI * 2;
    const yy = Math.max(0, y);
    return 1 + extra.flare * Math.exp(-yy / 0.45) * (1 + 0.6 * Math.cos(extra.lobes * th + phase)) + 0.04 * Math.cos(2 * th + phase * 1.7);
  };
  const ringCenter = (i) => {
    let c = [0, 0, 0];
    for (let j = 0; j < trunk.seg; j++) for (let a = 0; a < 3; a++) c[a] += pos[(trunk.start + i * N + j) * 3 + a];
    return c.map((x) => x / trunk.seg);
  };
  const centers = [];
  for (let i = 0; i < trunk.rings; i++) centers.push(ringCenter(i));
  for (let i = 0; i < trunk.rings; i++) {
    const c = centers[i];
    for (let j = 0; j <= trunk.seg; j++) {
      const k = (trunk.start + i * N + j) * 3;
      const f = flareAt(pos[k + 1], j % trunk.seg);
      pos[k] = c[0] + (pos[k] - c[0]) * f;
      pos[k + 2] = c[2] + (pos[k + 2] - c[2]) * f;
    }
  }
  // Prolunga il tronco sotto terra (per terreni in pendenza): un anello in piu' a -underground.
  if (extra.underground_m > 0) {
    const baseIdx = pos.length / 3;
    const d = extra.underground_m;
    const vScale = (uv[(trunk.start + N) * 2 + 1] - uv[trunk.start * 2 + 1]) /
      Math.max(1e-6, centers[1][1] - centers[0][1]);
    for (let j = 0; j <= trunk.seg; j++) {
      const k = (trunk.start + j) * 3;
      pos.push(pos[k] * 1.05, pos[k + 1] - d, pos[k + 2] * 1.05);
      nor.push(nor[k], nor[k + 1], nor[k + 2]);
      uv.push(uv[(trunk.start + j) * 2], uv[(trunk.start + j) * 2 + 1] - d * vScale);
    }
    for (let j = 0; j < trunk.seg; j++) {
      const v1 = baseIdx + j, v2 = baseIdx + j + 1, v3 = trunk.start + j, v4 = trunk.start + j + 1;
      idx.push(v1, v3, v2, v2, v3, v4);
    }
  }

  // Foglie: normali di faccia per ogni card (EZ-Tree riusa la normale della prima card
  // anche per quella ruotata di 90 gradi) e V capovolta per la convenzione glTF.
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
    // Card piu' piccole verso la cima (punta dell'abete affusolata).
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
  // Corteccia: anche qui V verso il basso per glTF (solo segno, la texture e' tileabile).
  for (let i = 1; i < uv.length; i += 2) uv[i] = -uv[i];

  // Inclinazione dell'intero albero attorno alla base.
  let leanDir = 0;
  if (extra.lean_deg) {
    leanDir = rnd() * Math.PI * 2;
    const q = new THREE.Quaternion().setFromAxisAngle(
      new THREE.Vector3(Math.cos(leanDir), 0, Math.sin(leanDir)), (extra.lean_deg * Math.PI) / 180);
    const v = new THREE.Vector3();
    const rot = (arr, isPos) => {
      for (let i = 0; i < arr.length; i += 3) {
        v.set(arr[i], arr[i + 1], arr[i + 2]).applyQuaternion(q);
        arr[i] = v.x; arr[i + 1] = v.y; arr[i + 2] = v.z;
      }
    };
    rot(pos); rot(nor); rot(lpos); rot(lnor);
  }

  // Normalizza le normali della corteccia (la svasatura non le ricalcola, va bene cosi').
  for (let i = 0; i < nor.length; i += 3) {
    const n = norm([nor[i], nor[i + 1], nor[i + 2]]);
    nor[i] = n[0]; nor[i + 1] = n[1]; nor[i + 2] = n[2];
  }

  return {
    bark: { positions: new Float32Array(pos), normals: new Float32Array(nor), uvs: new Float32Array(uv), indices: new Uint32Array(idx) },
    leaves: { positions: new Float32Array(lpos), normals: new Float32Array(lnor), uvs: new Float32Array(luv), indices: new Uint32Array(lidx) },
    trunk: { ...trunk, N },
    leanDir,
  };
}

function mulberry(a) {
  return () => { a |= 0; a = (a + 0x6d2b79f5) | 0; let t = Math.imul(a ^ (a >>> 15), 1 | a); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const norm = (a) => { const l = Math.hypot(a[0], a[1], a[2]) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };

// ------------------------------------------------------------------ misure
function measure(g, extra) {
  const P = g.bark.positions, L = g.leaves.positions, t = g.trunk;
  let maxY = 0;
  for (let i = 1; i < P.length; i += 3) maxY = Math.max(maxY, P[i]);
  for (let i = 1; i < L.length; i += 3) maxY = Math.max(maxY, L[i]);
  // Anelli del tronco: raggio medio (centro = media dei vertici) a quota y
  const rings = [];
  for (let i = 0; i < t.rings; i++) {
    let c = [0, 0, 0];
    for (let j = 0; j < t.seg; j++) for (let a = 0; a < 3; a++) c[a] += P[(t.start + i * t.N + j) * 3 + a];
    c = c.map((x) => x / t.seg);
    let r = 0;
    for (let j = 0; j < t.seg; j++) { const k = (t.start + i * t.N + j) * 3; r += Math.hypot(P[k] - c[0], P[k + 2] - c[2]); }
    rings.push({ y: c[1], r: r / t.seg, c });
  }
  const radiusAt = (y) => {
    for (let i = 1; i < rings.length; i++) if (rings[i].y >= y) {
      const a = rings[i - 1], b = rings[i], f = (y - a.y) / (b.y - a.y);
      return a.r + (b.r - a.r) * f;
    }
    return rings[rings.length - 1].r;
  };
  // Chioma: centro = media xz dei vertici foglia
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

// ------------------------------------------------------------------ anteprima
const leafTexCache = {};
function leafTex(type) {
  if (!leafTexCache[type]) leafTexCache[type] = decodePNG(fs.readFileSync(path.join(LEAF_DIR, `${type}_color.png`)));
  return leafTexCache[type];
}
function renderPreview(g, leafType, title, file) {
  const VW = 256, VH = 384, PPM = 12.5; // pixel per metro, uguale per tutte le specie
  const W = VW * 2 + 4, H = VH;
  const img = new Uint8Array(W * H * 3);
  for (let i = 0; i < W * H; i++) img.set([226, 232, 238], i * 3);
  const tex = leafTex(leafType);
  const views = [ { ox: 0, ax: 0, az: 2 }, { ox: VW + 4, ax: 2, az: 0 } ];
  const groundY = H - 16;
  for (const vw of views) {
    const zbuf = new Float32Array(VW * H).fill(-Infinity);
    for (let y = groundY; y < H; y++) for (let x = 0; x < VW; x++) img.set([150, 140, 110], (y * W + vw.ox + x) * 3);
    // omino 1.8 m per scala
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
        // luce semplice dalla normale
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
  // linee guida orizzontali ogni 5 m
  for (let m = 5; m * PPM < groundY; m += 5) {
    const y = Math.round(groundY - m * PPM);
    for (let x = 0; x < W; x += 3) { const k = (y * W + x) * 3; if (img[k] === 226) img.set([170, 170, 170], k); }
  }
  void title;
  fs.writeFileSync(file, encodePNG(W, H, img));
}

// ------------------------------------------------------------------ main
const results = {};
const prevJsonPath = path.join(OUT, 'alberi.json');
let manifest = { generatore: {}, alberi: {} };
if (ONLY && fs.existsSync(prevJsonPath)) manifest = JSON.parse(fs.readFileSync(prevJsonPath, 'utf8'));
manifest.generatore = {
  strumento: 'EZ-Tree @dgreenheck/ez-tree@1.1.0 (MIT) + tools/eztree/genera_alberi.mjs',
  unita: 'metri, base del tronco nell\'origine, +Y in alto',
  materiali: { corteccia: 'UV: U attorno al ramo (ripetizioni intere), V lungo il ramo, ~1 m per ripetizione', foglie: 'card con UV 0..1 complete, gambo in basso (v=1)' },
  sotto_terra: 'il tronco prosegue sotto y=0 di underground_m (vedi extra) per terreni irregolari',
  nota_misure: 'crown_radius_m = 95-esimo percentile della distanza orizzontale dei vertici foglia dal centro chioma; crown_base_height_m = 2o percentile della quota dei vertici foglia',
};

fs.mkdirSync(OUT, { recursive: true });
if (PREV) fs.mkdirSync(PREV, { recursive: true });
for (const [sp, def] of Object.entries(SPECIES)) {
  if (ONLY && !ONLY.includes(sp)) continue;
  fs.mkdirSync(path.join(OUT, sp), { recursive: true });
  const list = [
    ...def.adulti.map((v, i) => ({ v, young: false, name: `${sp}_${i + 1}` })),
    ...def.giovani.map((v, i) => ({ v, young: true, name: `${sp}_giovane_${i + 1}` })),
  ];
  for (const it of list) {
    const { options, extra } = def.build(it.v, it.young);
    const g = generate(options, extra);
    const m = measure(g, extra);
    const glb = writeGLB({
      name: it.name,
      extras: { specie: sp, height_m: m.height_m, crown_radius_m: m.crown_radius_m, trunk_base_radius_m: m.trunk_base_radius_m },
      primitives: [
        { ...g.bark, material: { name: 'corteccia', pbrMetallicRoughness: { baseColorFactor: [0.36, 0.31, 0.27, 1], metallicFactor: 0, roughnessFactor: 0.95 } } },
        { ...g.leaves, material: { name: 'foglie', doubleSided: true, pbrMetallicRoughness: { baseColorFactor: [0.78, 0.45, 0.14, 1], metallicFactor: 0, roughnessFactor: 0.9 } } },
      ],
    });
    const rel = `${sp}/${it.name}.glb`;
    fs.writeFileSync(path.join(OUT, rel), glb);
    manifest.alberi[rel] = {
      specie: def.nome,
      giovane: it.young,
      seed: options.seed,
      variant_scale: it.v.s,
      ...m,
      file_bytes: glb.length,
      texture_foglie_eztree_usata_in_anteprima: `${options.leaves.type}_color.png`,
      extra,
      options,
    };
    if (PREV) renderPreview(g, options.leaves.type, it.name, path.join(PREV, `${it.name}.png`));
    console.log(`${rel.padEnd(30)} h=${m.height_m}m crown_r=${m.crown_radius_m} base=${m.crown_base_height_m} r0.3=${m.trunk_base_radius_m} d1.3=${m.trunk_diameter_at_1_3m} bark=${m.bark_tris} leaf=${m.leaf_tris} ${(glb.length / 1024).toFixed(0)}KB`);
  }
}
fs.writeFileSync(prevJsonPath, JSON.stringify(manifest, null, 2));
