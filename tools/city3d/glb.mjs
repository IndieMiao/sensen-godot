// SEN-C-716: the scheme B mesh builder and GLB (glTF 2.0) writer, taken unchanged from the C-550 / C-563 / C-712
// prototypes (C-512's writer plus shared textures written once and unused materials skipped). No dependencies.
//
// Axes as the Mapbox model layer reads them (docs/plans/C-314.md): glTF +X east, +Y up, +Z south. Callers pass
// east/north/up metres; the builder maps (e, n, u) to (x, y, z) = (e, u, -n), a proper rotation, so a triangle that is
// counter-clockwise seen from its outside stays front-facing.
import { deflateSync } from 'node:zlib';

/** sRGB hex to linear RGB (glTF factors are linear). */
export function linear(hex) {
  const c = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255);
  return c.map((v) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
}

const MAX_VERTS = 65535; // 16-bit indices: Mapbox's per-mesh limit (C-200 §3).

export class MeshBuilder {
  constructor() {
    /** name -> { color, emissive, chunks: [{ pos: [], nrm: [], idx: [] }] } */
    this.materials = new Map();
    this.triangles = 0;
  }

  /** `textures`: optional { base, emissive } PNG buffers; faces of a textured material must pass UVs. */
  material(name, color, emissive = null, textures = null) {
    if (!this.materials.has(name)) this.materials.set(name, { color, emissive, textures, chunks: [{ pos: [], nrm: [], uv: [], idx: [] }] });
    return this.materials.get(name);
  }

  /** A flat polygon (ENU points, 3..n): a convex fan, or triangulated by the caller (`tris`, then also pass `n`). */
  face(mat, points, tris = null, n = normal(points), uv = null) {
    const m = this.materials.get(mat);
    let chunk = m.chunks.at(-1);
    if (chunk.pos.length / 3 + points.length > MAX_VERTS) m.chunks.push((chunk = { pos: [], nrm: [], uv: [], idx: [] }));
    if (m.textures) for (const [u, v] of uv) chunk.uv.push(u, v);
    const base = chunk.pos.length / 3;
    for (const [e, no, u] of points) {
      chunk.pos.push(e, u, -no);
      chunk.nrm.push(n[0], n[2], -n[1]);
    }
    const list = tris ?? points.slice(2).flatMap((_, i) => [0, i + 1, i + 2]);
    for (const i of list) chunk.idx.push(base + i);
    this.triangles += list.length / 3;
  }

  /** An axis-aligned box in ENU, rotated by `yaw` (radians, counter-clockwise from east) about (cx, cn). */
  box(mat, cx, cn, u0, w, d, h, yaw = 0) {
    const c = Math.cos(yaw), s = Math.sin(yaw);
    const p = (x, y, u) => [cx + x * c - y * s, cn + x * s + y * c, u];
    const [a, b, e, f] = [p(-w / 2, -d / 2, 0), p(w / 2, -d / 2, 0), p(w / 2, d / 2, 0), p(-w / 2, d / 2, 0)];
    const ring = [a, b, e, f];
    for (let i = 0; i < 4; i++) {
      const [q, r] = [ring[i], ring[(i + 1) % 4]];
      this.face(mat, [[q[0], q[1], u0], [r[0], r[1], u0], [r[0], r[1], u0 + h], [q[0], q[1], u0 + h]]);
    }
    this.face(mat, ring.map(([x, y]) => [x, y, u0 + h]));
  }

  glb() {
    const bin = [];
    let offset = 0;
    const bufferViews = [], accessors = [], meshes = [], nodes = [], materials = [], images = [], textures = [];
    const push = (typed, target) => {
      const bytes = new Uint8Array(typed.buffer, typed.byteOffset, typed.byteLength);
      bin.push(bytes);
      const pad = (4 - (bytes.length % 4)) % 4;
      if (pad) bin.push(new Uint8Array(pad));
      bufferViews.push({ buffer: 0, byteOffset: offset, byteLength: bytes.length, target });
      offset += bytes.length + pad;
      return bufferViews.length - 1;
    };
    const texCache = new Map();
    for (const [name, m] of this.materials) {
      if (!m.chunks.some((c) => c.idx.length)) continue;
      const mat = { name, pbrMetallicRoughness: { baseColorFactor: [...linear(m.color), 1], metallicFactor: 0, roughnessFactor: 0.9 } };
      if (m.emissive) mat.emissiveFactor = linear(m.emissive);
      if (m.textures) {
        const tex = (png) => {
          if (texCache.has(png)) return { index: texCache.get(png) };
          bin.push(png); const pad = (4 - (png.length % 4)) % 4; if (pad) bin.push(new Uint8Array(pad));
          bufferViews.push({ buffer: 0, byteOffset: offset, byteLength: png.length }); offset += png.length + pad;
          images.push({ bufferView: bufferViews.length - 1, mimeType: 'image/png' });
          textures.push({ source: images.length - 1, sampler: 0 });
          texCache.set(png, textures.length - 1);
          return { index: textures.length - 1 };
        };
        mat.pbrMetallicRoughness.baseColorTexture = tex(m.textures.base);
        if (m.textures.emissive) { mat.emissiveTexture = tex(m.textures.emissive); mat.emissiveFactor = [1, 1, 1]; }
      }
      materials.push(mat);
      const mi = materials.length - 1;
      m.chunks.forEach((chunk, ci) => {
        if (!chunk.idx.length) return;
        const pos = new Float32Array(chunk.pos);
        const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
        pos.forEach((v, i) => { min[i % 3] = Math.min(min[i % 3], v); max[i % 3] = Math.max(max[i % 3], v); });
        accessors.push({ bufferView: push(pos, 34962), componentType: 5126, count: pos.length / 3, type: 'VEC3', min, max });
        const pa = accessors.length - 1;
        accessors.push({ bufferView: push(new Float32Array(chunk.nrm), 34962), componentType: 5126, count: pos.length / 3, type: 'VEC3' });
        const na = accessors.length - 1;
        const attributes = { POSITION: pa, NORMAL: na };
        if (m.textures) {
          accessors.push({ bufferView: push(new Float32Array(chunk.uv), 34962), componentType: 5126, count: pos.length / 3, type: 'VEC2' });
          attributes.TEXCOORD_0 = accessors.length - 1;
        }
        accessors.push({ bufferView: push(new Uint16Array(chunk.idx), 34963), componentType: 5123, count: chunk.idx.length, type: 'SCALAR' });
        meshes.push({ name: `${name}-${ci}`, primitives: [{ attributes, indices: accessors.length - 1, material: mi }] });
        nodes.push({ name: `${name}-${ci}`, mesh: meshes.length - 1 });
      });
    }
    const gltf = {
      asset: { version: '2.0', generator: 'sensen city3d (C-716)' },
      scene: 0, scenes: [{ nodes: nodes.map((_, i) => i) }], nodes, meshes, materials, accessors, bufferViews,
      ...(images.length ? { images, textures, samplers: [{ magFilter: 9729, minFilter: 9987, wrapS: 10497, wrapT: 10497 }] } : {}),
      buffers: [{ byteLength: offset }],
    };
    let json = Buffer.from(JSON.stringify(gltf));
    json = Buffer.concat([json, Buffer.alloc((4 - (json.length % 4)) % 4, 0x20)]);
    const body = Buffer.concat(bin.map((b) => Buffer.from(b)));
    const header = Buffer.alloc(12);
    header.writeUInt32LE(0x46546c67, 0); header.writeUInt32LE(2, 4); header.writeUInt32LE(12 + 8 + json.length + 8 + body.length, 8);
    const chunk = (type, data) => { const h = Buffer.alloc(8); h.writeUInt32LE(data.length, 0); h.writeUInt32LE(type, 4); return Buffer.concat([h, data]); };
    return Buffer.concat([header, chunk(0x4e4f534a, json), chunk(0x004e4942, body)]);
  }

  stats() {
    let verts = 0, meshes = 0;
    for (const m of this.materials.values()) for (const c of m.chunks) { verts += c.pos.length / 3; if (c.idx.length) meshes++; }
    return { triangles: this.triangles, vertices: verts, meshes, materials: this.materials.size };
  }
}

/** Newell normal of a planar polygon (ENU). */
function normal(points) {
  let x = 0, y = 0, z = 0;
  for (let i = 0; i < points.length; i++) {
    const [a, b] = [points[i], points[(i + 1) % points.length]];
    x += (a[1] - b[1]) * (a[2] + b[2]);
    y += (a[2] - b[2]) * (a[0] + b[0]);
    z += (a[0] - b[0]) * (a[1] + b[1]);
  }
  const l = Math.hypot(x, y, z) || 1;
  return [x / l, y / l, z / l];
}

/** A minimal RGBA PNG encoder (for the window textures). */
export function png(width, height, rgba) {
  const raw = Buffer.alloc((width * 4 + 1) * height);
  for (let y = 0; y < height; y++) Buffer.from(rgba.buffer, rgba.byteOffset + y * width * 4, width * 4).copy(raw, y * (width * 4 + 1) + 1);
  const crcTable = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
  const crc = (buf) => { let c = 0xffffffff; for (const b of buf) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
  const chunk = (type, data) => {
    const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
    const body = Buffer.concat([Buffer.from(type), data]);
    const c = Buffer.alloc(4); c.writeUInt32BE(crc(body));
    return Buffer.concat([len, body, c]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0); ihdr.writeUInt32BE(height, 4); ihdr[8] = 8; ihdr[9] = 6;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
