// Woodland - dependency-free helpers: GLB and PNG reading/writing (minimal decoder/encoder).
// Used by generate_trees.mjs and validate_glb.mjs.
import zlib from 'node:zlib';

// ---------------------------------------------------------------- GLB writer
/**
 * @param {object} p
 * @param {string} p.name node/mesh name
 * @param {{name:string, positions:Float32Array, normals:Float32Array, uvs:Float32Array, indices:Uint32Array, material:object,
 *   uvs2?:Float32Array, tangents?:Float32Array, colors?:Uint8Array}[]} p.primitives
 * @param {object} [p.extras]
 * @returns {Buffer}
 */
export function writeGLB({ name, primitives, extras }) {
  const views = [];
  const accessors = [];
  const chunks = [];
  let offset = 0;
  const addView = (typed, target) => {
    const buf = Buffer.from(typed.buffer, typed.byteOffset, typed.byteLength);
    const pad = (4 - (buf.length % 4)) % 4;
    views.push({ buffer: 0, byteOffset: offset, byteLength: buf.length, target });
    chunks.push(buf);
    if (pad) chunks.push(Buffer.alloc(pad));
    offset += buf.length + pad;
    return views.length - 1;
  };
  const addAccessor = (typed, type, comps, target, withMinMax) => {
    const bv = addView(typed, target);
    const count = typed.length / comps;
    const acc = {
      bufferView: bv,
      componentType: typed instanceof Float32Array ? 5126 : typed instanceof Uint32Array ? 5125 : typed instanceof Uint8Array ? 5121 : 5123,
      count,
      type,
    };
    if (typed instanceof Uint8Array) acc.normalized = true;
    if (withMinMax) {
      const min = new Array(comps).fill(Infinity), max = new Array(comps).fill(-Infinity);
      for (let i = 0; i < count; i++)
        for (let c = 0; c < comps; c++) {
          const v = typed[i * comps + c];
          if (v < min[c]) min[c] = v;
          if (v > max[c]) max[c] = v;
        }
      acc.min = min;
      acc.max = max;
    }
    accessors.push(acc);
    return accessors.length - 1;
  };

  const materials = [];
  const prims = [];
  for (const p of primitives) {
    const nVerts = p.positions.length / 3;
    const idx = nVerts < 65536 ? Uint16Array.from(p.indices) : Uint32Array.from(p.indices);
    const aPos = addAccessor(p.positions, 'VEC3', 3, 34962, true);
    const aNor = addAccessor(p.normals, 'VEC3', 3, 34962, false);
    const aUv = addAccessor(p.uvs, 'VEC2', 2, 34962, false);
    const aIdx = addAccessor(idx, 'SCALAR', 1, 34963, false);
    const attributes = { POSITION: aPos, NORMAL: aNor, TEXCOORD_0: aUv };
    // optional: second UV set, tangents (VEC4, w = handedness), vertex colours (RGBA bytes)
    if (p.uvs2) attributes.TEXCOORD_1 = addAccessor(p.uvs2, 'VEC2', 2, 34962, false);
    if (p.tangents) attributes.TANGENT = addAccessor(p.tangents, 'VEC4', 4, 34962, false);
    if (p.colors) attributes.COLOR_0 = addAccessor(p.colors, 'VEC4', 4, 34962, false);
    materials.push(p.material);
    prims.push({
      attributes,
      indices: aIdx,
      material: materials.length - 1,
      mode: 4,
    });
  }
  const json = {
    asset: { version: '2.0', generator: 'Woodland generate_trees.mjs (EZ-Tree by Dan Greenheck, MIT)' },
    scene: 0,
    scenes: [{ name, nodes: [0] }],
    nodes: [{ name, mesh: 0, ...(extras ? { extras } : {}) }],
    meshes: [{ name, primitives: prims }],
    materials,
    accessors,
    bufferViews: views,
    buffers: [{ byteLength: offset }],
  };
  let jsonBuf = Buffer.from(JSON.stringify(json), 'utf8');
  const jpad = (4 - (jsonBuf.length % 4)) % 4;
  if (jpad) jsonBuf = Buffer.concat([jsonBuf, Buffer.alloc(jpad, 0x20)]);
  const bin = Buffer.concat(chunks);
  const total = 12 + 8 + jsonBuf.length + 8 + bin.length;
  const header = Buffer.alloc(12);
  header.writeUInt32LE(0x46546c67, 0);
  header.writeUInt32LE(2, 4);
  header.writeUInt32LE(total, 8);
  const jh = Buffer.alloc(8);
  jh.writeUInt32LE(jsonBuf.length, 0);
  jh.writeUInt32LE(0x4e4f534a, 4);
  const bh = Buffer.alloc(8);
  bh.writeUInt32LE(bin.length, 0);
  bh.writeUInt32LE(0x004e4942, 4);
  return Buffer.concat([header, jh, jsonBuf, bh, bin]);
}

// ---------------------------------------------------------------- GLB reader
export function readGLB(buf) {
  if (buf.readUInt32LE(0) !== 0x46546c67) throw new Error('wrong GLB magic');
  if (buf.readUInt32LE(4) !== 2) throw new Error('GLB version != 2');
  if (buf.readUInt32LE(8) !== buf.length) throw new Error('inconsistent GLB length');
  const jl = buf.readUInt32LE(12);
  if (buf.readUInt32LE(16) !== 0x4e4f534a) throw new Error('missing JSON chunk');
  const json = JSON.parse(buf.subarray(20, 20 + jl).toString('utf8'));
  const bo = 20 + jl;
  const bl = buf.readUInt32LE(bo);
  if (buf.readUInt32LE(bo + 4) !== 0x004e4942) throw new Error('missing BIN chunk');
  const bin = buf.subarray(bo + 8, bo + 8 + bl);
  const comps = { SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4 };
  const getAccessor = (i) => {
    const a = json.accessors[i];
    const v = json.bufferViews[a.bufferView];
    const n = a.count * comps[a.type];
    const start = (v.byteOffset || 0) + (a.byteOffset || 0);
    const slice = bin.buffer.slice(bin.byteOffset + start, bin.byteOffset + start + v.byteLength);
    const T = a.componentType === 5126 ? Float32Array : a.componentType === 5125 ? Uint32Array : a.componentType === 5121 ? Uint8Array : Uint16Array;
    return { acc: a, data: new T(slice, 0, n) };
  };
  return { json, bin, getAccessor };
}

// ---------------------------------------------------------------- PNG
export function decodePNG(buf) {
  const sig = '89504e470d0a1a0a';
  if (buf.subarray(0, 8).toString('hex') !== sig) throw new Error('not a PNG');
  let p = 8, w, h, depth, ctype, interlace, palette = null, trns = null;
  const idat = [];
  while (p < buf.length) {
    const len = buf.readUInt32BE(p);
    const type = buf.toString('ascii', p + 4, p + 8);
    const data = buf.subarray(p + 8, p + 8 + len);
    if (type === 'IHDR') {
      w = data.readUInt32BE(0); h = data.readUInt32BE(4);
      depth = data[8]; ctype = data[9]; interlace = data[12];
    } else if (type === 'PLTE') palette = data;
    else if (type === 'tRNS') trns = data;
    else if (type === 'IDAT') idat.push(data);
    else if (type === 'IEND') break;
    p += 12 + len;
  }
  if (depth !== 8 || interlace) throw new Error(`PNG not supported depth=${depth} interlace=${interlace}`);
  const ch = { 0: 1, 2: 3, 3: 1, 4: 2, 6: 4 }[ctype];
  const raw = zlib.inflateSync(Buffer.concat(idat));
  const stride = w * ch;
  const out = Buffer.alloc(w * h * ch);
  let prev = Buffer.alloc(stride);
  for (let y = 0; y < h; y++) {
    const f = raw[y * (stride + 1)];
    const line = raw.subarray(y * (stride + 1) + 1, (y + 1) * (stride + 1));
    const cur = Buffer.alloc(stride);
    for (let x = 0; x < stride; x++) {
      const a = x >= ch ? cur[x - ch] : 0, b = prev[x], c = x >= ch ? prev[x - ch] : 0;
      let v = line[x];
      if (f === 1) v += a;
      else if (f === 2) v += b;
      else if (f === 3) v += (a + b) >> 1;
      else if (f === 4) {
        const pp = a + b - c, pa = Math.abs(pp - a), pb = Math.abs(pp - b), pc = Math.abs(pp - c);
        v += pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      }
      cur[x] = v & 255;
    }
    cur.copy(out, y * stride);
    prev = cur;
  }
  const rgba = new Uint8Array(w * h * 4);
  for (let i = 0; i < w * h; i++) {
    let r, g, b, a = 255;
    if (ctype === 3) {
      const k = out[i];
      r = palette[k * 3]; g = palette[k * 3 + 1]; b = palette[k * 3 + 2];
      if (trns && k < trns.length) a = trns[k];
    } else if (ctype === 0) { r = g = b = out[i]; }
    else if (ctype === 4) { r = g = b = out[i * 2]; a = out[i * 2 + 1]; }
    else if (ctype === 2) { r = out[i * 3]; g = out[i * 3 + 1]; b = out[i * 3 + 2]; }
    else { r = out[i * 4]; g = out[i * 4 + 1]; b = out[i * 4 + 2]; a = out[i * 4 + 3]; }
    rgba.set([r, g, b, a], i * 4);
  }
  return { width: w, height: h, data: rgba };
}

const crcTable = (() => {
  const t = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    t[n] = c >>> 0;
  }
  return t;
})();
function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = crcTable[(c ^ buf[i]) & 255] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
export function encodePNG(width, height, rgb) {
  const raw = Buffer.alloc((width * 3 + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (width * 3 + 1)] = 0;
    Buffer.from(rgb.buffer, rgb.byteOffset + y * width * 3, width * 3).copy(raw, y * (width * 3 + 1) + 1);
  }
  const chunk = (type, data) => {
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length);
    const td = Buffer.concat([Buffer.from(type, 'ascii'), data]);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(crc32(td));
    return Buffer.concat([len, td, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; ihdr[9] = 2; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
  return Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}
