// SEN-C-716: the whole city cut into 150 m chunks, one downloadable file per chunk, and the manifest the client reads.
//
// Chunks. The grid is C-712's: east/north metres from the centre of the city's bounds (CITY_BBOX, the r8 client
// manifest's), chunk (i, j) covering [i*150, (i+1)*150) x [j*150, (j+1)*150). Unlike C-712, which put each building in
// the chunk of its own centre, every building of a parcel goes to one chunk (the one holding the mean of its
// buildings' centres), so a parcel is in exactly one chunk and a claim change rebuilds exactly that chunk. A claimed
// parcel's buildings are left out of its chunk (listed under `excluded`): the client draws them as it does today, with
// the claim colours or the parcel's miniature (C-712 §5).
//
// Chunk file `c/<i>_<j>.<hash>.bin`: gzip (level 9) of
//   "C3D1", u32 LE header length, header JSON (UTF-8), the buildings GLB, the roof gear GLB
// header: { format: 1, key, tile: bytes, gear: bytes, parcels: [baked parcel ids], excluded: [claimed parcel ids],
//           tops: { parcel: highest point in metres }, trees: [[lon, lat, size, variant, rotation]], lamps: [[lon, lat]] }
// The file compresses itself, so what goes over the wire does not depend on the CDN compressing GLB (it does not
// compress binary types, docs/plans/C-716.md §4), and one file per chunk is one request instead of C-712's 2.6.
// <hash> is the first 16 hex digits of the SHA-256 of the uncompressed content: a changed chunk is a new address, so
// chunk files can be cached forever and old ones keep working for clients that have not read the new manifest yet.
//
// manifest.json: { format: 1, dataset, generated_at, origin: [lon0, lat0], chunk_m, bbox, chunks: { "<i>_<j>": hash } }
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { gunzipSync, gzipSync } from 'node:zlib';
import { building, chunkMeshes, hash, inside, rng } from './model.mjs';

/** The r8 client manifest's city bounds [W, S, E, N]: their centre is the chunk grid's origin. */
export const CITY_BBOX = [-122.5147127, 37.7079188, -122.3556413, 37.8360721];
export const CHUNK_M = 150;
export const FORMAT = 1;
const MAGIC = 'C3D1';
const R = 6378137, K = Math.PI / 180;

/** Local east/north metres around the bounds' centre (the projection C-563 and C-712 cut chunks in). */
export function projector([w, s, e, n] = CITY_BBOX) {
  const lon0 = (w + e) / 2, lat0 = (s + n) / 2, kx = K * R * Math.cos(lat0 * K);
  return {
    lon0, lat0,
    to: ([lon, lat]) => [(lon - lon0) * kx, (lat - lat0) * K * R],
    from: ([x, y]) => [+(lon0 + x / kx).toFixed(7), +(lat0 + y / (K * R)).toFixed(7)],
  };
}
export const chunkKey = ([x, y]) => `${Math.floor(x / CHUNK_M)}_${Math.floor(y / CHUNK_M)}`;
const polygons = (g) => (g.type === 'Polygon' ? [g.coordinates] : g.type === 'MultiPolygon' ? g.coordinates : []);
const mean = (pts) => [pts.reduce((a, p) => a + p[0], 0) / pts.length, pts.reduce((a, p) => a + p[1], 0) / pts.length];

/**
 * Buildings by chunk: key -> [{ rings (metres), b }]; and parcel -> key. A parcel's chunk is that of the mean of its
 * buildings' centres (each the mean of its first outer ring's vertices); a building without a parcel goes by its own.
 */
export function bucket(buildings, proj) {
  const byParcel = new Map();
  for (const b of buildings) {
    const parts = polygons(b.geometry).map((poly) => poly.map((r) => r.map(proj.to))).filter((p) => p[0]?.length >= 3);
    if (!parts.length) continue;
    const id = b.block_id || b.id;
    if (!byParcel.has(id)) byParcel.set(id, []);
    byParcel.get(id).push({ b, parts, c: mean(parts[0][0]) });
  }
  const chunks = new Map(), parcelChunk = new Map();
  for (const [id, list] of byParcel) {
    const key = chunkKey(mean(list.map((x) => x.c)));
    parcelChunk.set(id, key);
    if (!chunks.has(key)) chunks.set(key, []);
    for (const { b, parts } of list) for (const rings of parts) chunks.get(key).push({ rings, b });
  }
  return { chunks, parcelChunk };
}

/**
 * Trees and lamps by chunk (stylize3 / stylize712's rules and order): DataSF street trees, trees scattered in parks
 * on an 8 m grid, then street-side slots kept at least 7 m from other trees and outside every footprint; lamps as
 * prepared. key -> { trees: [[lon, lat, size, variant, rotation]], lamps: [[lon, lat]] }.
 */
export function placePoints(block, extras, proj) {
  const G = 20, T = 10;
  const fpGrid = new Map();
  for (const b of block.buildings) for (const poly of polygons(b.geometry)) {
    const ring = poly[0].map(proj.to);
    const xs = ring.map((p) => p[0]), ys = ring.map((p) => p[1]);
    for (let i = Math.floor(Math.min(...xs) / G); i <= Math.floor(Math.max(...xs) / G); i++) for (let j = Math.floor(Math.min(...ys) / G); j <= Math.floor(Math.max(...ys) / G); j++) {
      const c = `${i},${j}`; if (!fpGrid.has(c)) fpGrid.set(c, []); fpGrid.get(c).push(ring);
    }
  }
  const out = new Map();
  const at = (key) => { if (!out.has(key)) out.set(key, { trees: [], lamps: [] }); return out.get(key); };
  const placed = new Map();
  const plant = (p, size, key) => {
    const c = `${Math.floor(p[0] / T)},${Math.floor(p[1] / T)}`; if (!placed.has(c)) placed.set(c, []); placed.get(c).push(p);
    at(chunkKey(p)).trees.push([...proj.from(p), +size.toFixed(3), Math.floor(hash(`${key}v`) * 3), Math.round(hash(`${key}r`) * 360)]);
  };
  const free = (p, d) => {
    for (let i = Math.floor((p[0] - d) / T); i <= Math.floor((p[0] + d) / T); i++) for (let j = Math.floor((p[1] - d) / T); j <= Math.floor((p[1] + d) / T); j++)
      for (const q of placed.get(`${i},${j}`) ?? []) if (Math.hypot(p[0] - q[0], p[1] - q[1]) < d) return false;
    for (const f of fpGrid.get(`${Math.floor(p[0] / G)},${Math.floor(p[1] / G)}`) ?? []) if (inside(p, f)) return false;
    return true;
  };
  for (const t of block.trees) plant(proj.to([t.lon, t.lat]), Math.min(1, (t.dbh ?? 6) / 16), `${t.lon},${t.lat}`);
  const prand = rng('parks');
  for (const park of block.parks) {
    const ring = park.ring.map(proj.to);
    const xs = ring.map((p) => p[0]), ys = ring.map((p) => p[1]);
    for (let x = Math.min(...xs) + 4; x < Math.max(...xs); x += 8) for (let y = Math.min(...ys) + 4; y < Math.max(...ys); y += 8) {
      const p = [x + (prand() - 0.5) * 5, y + (prand() - 0.5) * 5];
      if (prand() < 0.25 || ![[0, 0], [3, 0], [-3, 0], [0, 3], [0, -3]].every(([u, v]) => inside([p[0] + u, p[1] + v], ring))) continue;
      plant(p, 0.5 + prand() * 0.5, `park${x},${y}`);
    }
  }
  for (const f of extras.slots.features) { const p = proj.to(f.geometry.coordinates); if (!free(p, 7)) continue; plant(p, 0.35 + hash(`${p}`) * 0.5, `slot${p}`); }
  for (const f of extras.lamps.features) at(chunkKey(proj.to(f.geometry.coordinates))).lamps.push(f.geometry.coordinates.map((v) => +v.toFixed(7)));
  return out;
}

/** One chunk's content: the GLBs of its unclaimed parcels and its header (without the byte counts). */
export function chunkContent(key, list, claimed, points) {
  const [i, j] = key.split('_').map(Number);
  const c = [(i + 0.5) * CHUNK_M, (j + 0.5) * CHUNK_M];
  const parcels = new Set(), excluded = new Set(), tops = {};
  let tile = Buffer.alloc(0), gear = Buffer.alloc(0);
  if (list?.length) {
    const { mesh, gear: gearMesh } = chunkMeshes();
    for (const { rings, b } of list) {
      const parcel = b.block_id || '';
      if (parcel && claimed.has(parcel)) { excluded.add(parcel); continue; }
      const top = building(mesh, gearMesh, rings.map((r) => r.map(([x, y]) => [x - c[0], y - c[1]])), b.height_m ?? 9, b.id);
      if (!parcel || !top) continue;
      parcels.add(parcel);
      tops[parcel] = Math.max(tops[parcel] ?? 0, Math.ceil(top * 10) / 10);
    }
    if (mesh.triangles) tile = mesh.glb();
    if (gearMesh.triangles) gear = gearMesh.glb();
  }
  const sorted = (s) => [...s].sort();
  const header = { format: FORMAT, key, parcels: sorted(parcels), excluded: sorted(excluded),
    tops: Object.fromEntries(sorted(Object.keys(tops)).map((p) => [p, tops[p]])), trees: points?.trees ?? [], lamps: points?.lamps ?? [] };
  return { header, tile, gear };
}

export function pack({ header, tile, gear }) {
  const json = Buffer.from(JSON.stringify({ ...header, tile: tile.length, gear: gear.length }));
  const head = Buffer.alloc(8);
  head.write(MAGIC, 0, 'latin1'); head.writeUInt32LE(json.length, 4);
  return Buffer.concat([head, json, tile, gear]);
}
export function unpack(buf) {
  if (buf.subarray(0, 4).toString('latin1') !== MAGIC) throw new Error('not a city3d chunk');
  const n = buf.readUInt32LE(4);
  const header = JSON.parse(buf.subarray(8, 8 + n).toString('utf8'));
  const tile = buf.subarray(8 + n, 8 + n + header.tile), gear = buf.subarray(8 + n + header.tile, 8 + n + header.tile + header.gear);
  if (8 + n + header.tile + header.gear !== buf.length) throw new Error('chunk length mismatch');
  return { header, tile, gear };
}
export const contentHash = (buf) => createHash('sha256').update(buf).digest('hex').slice(0, 16);
export const chunkPath = (key, h) => `c/${key}.${h}.bin`;

/**
 * Writes through a temporary file and a rename, so a run killed half way (the timer of sync.mjs, a reboot) never leaves
 * a truncated chunk, manifest or state behind: the next run either sees the old file or the whole new one.
 */
export function writeAtomic(file, data) {
  writeFileSync(`${file}.tmp`, data);
  renameSync(`${file}.tmp`, file);
}

/** Writes the chunk file (if new) and returns its hash, raw and wire bytes. */
function writeChunk(publish, key, content) {
  const raw = pack(content), h = contentHash(raw);
  const file = join(publish, chunkPath(key, h));
  let wire;
  if (existsSync(file)) wire = readFileSync(file).length;
  else { const gz = gzipSync(raw, { level: 9 }); writeAtomic(file, gz); wire = gz.length; }
  return { hash: h, raw: raw.length, wire, tile: content.tile.length, gear: content.gear.length, file: chunkPath(key, h) };
}

/** The prepared inputs (prepare.mjs), optionally only what lies inside `bbox` [W, S, E, N] (a sample area). */
export function loadPrepared(prep, bbox = null) {
  const block = JSON.parse(readFileSync(join(prep, 'block.json'), 'utf8'));
  const extras = { slots: JSON.parse(readFileSync(join(prep, 'slots.geojson'), 'utf8')), lamps: JSON.parse(readFileSync(join(prep, 'lamps.geojson'), 'utf8')) };
  if (bbox) {
    const [w, s, e, n] = bbox;
    const inb = ([x, y]) => x >= w && x <= e && y >= s && y <= n;
    block.buildings = block.buildings.filter((x) => polygons(x.geometry)[0] && inb(mean(polygons(x.geometry)[0][0])));
    block.trees = block.trees.filter((t) => inb([t.lon, t.lat]));
    block.parks = block.parks.filter((p) => p.ring.some(inb));
    for (const fc of Object.values(extras)) fc.features = fc.features.filter((f) => inb(f.geometry.coordinates));
  }
  return { block, extras };
}

const readJson = (file, fallback) => (existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : fallback);
/** Claimed parcel ids from a JSON array file (or none). */
export const readClaimed = (file) => new Set(file ? JSON.parse(readFileSync(file, 'utf8')).map(String) : []);

/**
 * Builds every chunk into `publish` and writes manifest.json there. `state` (a file outside `publish`) remembers the
 * claimed parcels and per-chunk sizes for `update`. Returns the report.
 */
export function buildAll(prep, publish, { claimed = new Set(), bbox = null, dataset = '', state, log = () => {} }) {
  mkdirSync(join(publish, 'c'), { recursive: true });
  const proj = projector();
  const { block, extras } = loadPrepared(prep, bbox);
  const { chunks } = bucket(block.buildings, proj);
  const points = placePoints(block, extras, proj);
  const keys = [...new Set([...chunks.keys(), ...points.keys()])].sort();
  const rows = {};
  let n = 0;
  for (const key of keys) {
    const t0 = performance.now();
    const content = chunkContent(key, chunks.get(key), claimed, points.get(key));
    rows[key] = { ...writeChunk(publish, key, content), parcels: content.header.parcels.length, trees: content.header.trees.length,
      lamps: content.header.lamps.length, build_ms: +(performance.now() - t0).toFixed(1) };
    if (++n % 500 === 0) log(`${n}/${keys.length} chunks`);
  }
  const manifest = writeManifest(publish, rows, dataset);
  const report = summary(rows);
  if (state) writeAtomic(state, JSON.stringify({ claimed: [...claimed].sort(), bbox, dataset, rows }));
  return { manifest, report, written: keys.map((k) => rows[k].file) };
}

/**
 * Rebuilds only the chunks of parcels whose claim changed since the last build or update (the state file), writes
 * their new files and a new manifest. Returns the changed chunks and the files to upload (manifest.json last).
 */
export function update(prep, publish, { claimed, state, log = () => {} }) {
  const prev = readJson(state, null);
  if (!prev) throw new Error(`no state at ${state}: run a full build first`);
  const before = new Set(prev.claimed);
  const changed = [...new Set([...claimed].filter((p) => !before.has(p)).concat([...before].filter((p) => !claimed.has(p))))].sort();
  const proj = projector();
  const { block, extras } = loadPrepared(prep, prev.bbox);
  const { chunks, parcelChunk } = bucket(block.buildings, proj);
  const keys = [...new Set(changed.map((p) => parcelChunk.get(p)).filter(Boolean))].sort();
  const points = keys.length ? placePoints(block, extras, proj) : new Map();
  const rows = { ...prev.rows };
  for (const key of keys) {
    const t0 = performance.now();
    const content = chunkContent(key, chunks.get(key), claimed, points.get(key));
    rows[key] = { ...writeChunk(publish, key, content), parcels: content.header.parcels.length, trees: content.header.trees.length,
      lamps: content.header.lamps.length, build_ms: +(performance.now() - t0).toFixed(1) };
    log(`rebuilt ${key}`);
  }
  const manifest = writeManifest(publish, rows, prev.dataset);
  writeAtomic(state, JSON.stringify({ ...prev, claimed: [...claimed].sort(), rows }));
  return { changed, chunks: keys, manifest, written: keys.map((k) => rows[k].file) };
}

function writeManifest(publish, rows, dataset) {
  const proj = projector();
  const manifest = { format: FORMAT, dataset, generated_at: new Date().toISOString(), origin: [proj.lon0, proj.lat0], chunk_m: CHUNK_M,
    bbox: CITY_BBOX, chunks: Object.fromEntries(Object.keys(rows).sort().map((k) => [k, rows[k].hash])) };
  writeAtomic(join(publish, 'manifest.json'), JSON.stringify(manifest));
  return manifest;
}

function summary(rows) {
  const all = Object.values(rows), withTile = all.filter((r) => r.tile);
  const sum = (list, k) => list.reduce((a, r) => a + r[k], 0);
  const pct = (v, p) => { v = [...v].sort((a, b) => a - b); return v[Math.min(v.length - 1, Math.round((p / 100) * (v.length - 1)))]; };
  const dist = (v) => (v.length ? { mean: Math.round(v.reduce((a, x) => a + x, 0) / v.length), p50: pct(v, 50), p90: pct(v, 90), max: Math.max(...v) } : null);
  return { chunks: all.length, chunks_with_buildings: withTile.length, raw_bytes: sum(all, 'raw'), wire_bytes: sum(all, 'wire'),
    tile_bytes: sum(all, 'tile'), gear_bytes: sum(all, 'gear'), parcels: sum(all, 'parcels'), trees: sum(all, 'trees'), lamps: sum(all, 'lamps'),
    per_chunk_wire: dist(withTile.map((r) => r.wire)), per_chunk_raw: dist(withTile.map((r) => r.raw)), build_ms: dist(withTile.map((r) => r.build_ms)) };
}

/** Reads a chunk file back (tests and checks). */
export const readChunk = (file) => unpack(gunzipSync(readFileSync(file)));
