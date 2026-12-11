// SEN-C-716: the generator on a small made-up block (no network): palette 乙, chunking by parcel, claimed parcels
// left out, the chunk file format, and that a claim change rebuilds only its parcel's chunk.
import assert from 'node:assert/strict';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { gunzipSync, inflateSync } from 'node:zlib';
import { bucket, buildAll, CHUNK_M, chunkContent, chunkKey, chunkPath, contentHash, pack, projector, readChunk, unpack, update } from '../city.mjs';
import { ALL_WALLS, atlas, bandOf, BANDS, roofOf, sharedModels, tier } from '../model.mjs';
import { ROOFS, WALLS, WINDOW_LIT } from '../palette.mjs';

const work = mkdtempSync(join(tmpdir(), 'city3d-test-'));
after(() => rmSync(work, { recursive: true, force: true }));
const proj = projector();

/** A square footprint (metres from the origin, side `s`) as GeoJSON lon/lat. */
function square(x, y, s = 10) {
  const ring = [[x, y], [x + s, y], [x + s, y + s], [x, y + s], [x, y]].map(proj.from);
  return { type: 'Polygon', coordinates: [ring] };
}
const b = (id, parcel, x, y, h = 9, s = 10) => ({ id, block_id: parcel, height_m: h, geometry: square(x, y, s) });
const point = (x, y) => ({ type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: proj.from([x, y]) } });

test('palette 乙: walls by storeys and footprint, every wall in the atlas, roofs by share', () => {
  assert.equal(tier(1, 100), 'low');
  assert.equal(tier(3, 100), 'low');
  assert.equal(tier(4, 100), 'mid');
  assert.equal(tier(6, 100), 'mid');
  assert.equal(tier(7, 100), 'high');
  assert.equal(tier(2, 2500), 'high', 'a big footprint is 大体量商业');
  assert.deepEqual([...new Set(BANDS.map((x) => x.wall))].sort(), ALL_WALLS.map((_, i) => i), 'every wall colour has a window band');
  for (const [storeys, tierName] of [[2, 'low'], [5, 'mid'], [9, 'high']]) {
    for (let k = 0; k < 40; k++) assert.ok(WALLS[tierName].includes(ALL_WALLS[BANDS[bandOf(`b${k}`, storeys, 100)].wall]));
  }
  const counts = [0, 0, 0];
  for (let k = 0; k < 4000; k++) counts[roofOf(`r${k}`)]++;
  ROOFS.forEach(([, share], i) => assert.ok(Math.abs(counts[i] / 4000 - share) < 0.05, `roof ${i} share ${counts[i] / 4000}`));
  assert.ok(BANDS.every((x) => x.lit >= 0.35 && x.lit <= 0.45), 'lit windows 35-45%');
  // W-2458: the models are drawn unlit, so a lit window is its base colour; a glow over it washed it out to #FFFFC0.
  const rows = (png) => {
    const w = png.readUInt32BE(16), h = png.readUInt32BE(20), raw = inflateSync(png.subarray(41, 41 + png.readUInt32BE(33)));
    return Array.from({ length: h }, (_, y) => raw.subarray(y * (w * 4 + 1) + 1, (y + 1) * (w * 4 + 1)));
  };
  const lit = WINDOW_LIT.slice(1).match(/../g).map((v) => parseInt(v, 16));
  const { base, emissive } = atlas();
  const bands = 12 * 64;
  assert.ok(rows(base).slice(0, bands).some((r) => r.some((_, i) => i % 4 === 0 && lit.every((v, c) => r[i + c] === v))), 'lit windows in the base atlas');
  assert.ok(rows(emissive).slice(0, bands / 2).every((r) => r.every((v, i) => i % 4 === 3 || v === 0)), 'no glow over the window bands');
});

test('a parcel goes to one chunk, by the mean of its buildings', () => {
  // Two buildings of p-1 straddle the line x = 0 (chunks -1 and 0); their mean is just east of it.
  const { chunks, parcelChunk } = bucket([b('p-1#0', 'p-1', -12, 10), b('p-1#1', 'p-1', 4, 10), b('p-2#0', 'p-2', -60, 10)], proj);
  assert.equal(parcelChunk.get('p-1'), '0_0');
  assert.equal(parcelChunk.get('p-2'), '-1_0');
  assert.equal(chunks.get('0_0').length, 2);
  assert.equal(chunkKey([CHUNK_M * 2 + 1, -1]), '2_-1');
});

test('claimed parcels are left out and listed; tops cover the parapet', () => {
  const { chunks } = bucket([b('p-1#0', 'p-1', 10, 10, 12), b('p-2#0', 'p-2', 40, 10, 9)], proj);
  const content = chunkContent('0_0', chunks.get('0_0'), new Set(['p-2']), { trees: [[1, 2, 0.5, 1, 90]], lamps: [] });
  assert.deepEqual(content.header.parcels, ['p-1']);
  assert.deepEqual(content.header.excluded, ['p-2']);
  assert.ok(content.header.tops['p-1'] >= 12.25 && content.header.tops['p-1'] < 16, `top ${content.header.tops['p-1']}`);
  assert.equal(content.tile.subarray(0, 4).toString('latin1'), 'glTF');
  const back = unpack(pack(content));
  assert.deepEqual(back.header.parcels, ['p-1']);
  assert.equal(back.header.tile, content.tile.length);
  assert.ok(back.tile.equals(content.tile) && back.gear.equals(content.gear));
  assert.equal(contentHash(pack(content)), contentHash(pack(chunkContent('0_0', chunks.get('0_0'), new Set(['p-2']), { trees: [[1, 2, 0.5, 1, 90]], lamps: [] }))), 'same input, same hash');
});

test('full build, then a claim change rebuilds only that parcel\'s chunk', () => {
  const prep = join(work, 'prep'), publish = join(work, 'publish'), state = join(work, 'state.json');
  mkdirSync(prep, { recursive: true });
  const buildings = [b('p-1#0', 'p-1', 10, 10, 12), b('p-1#1', 'p-1', 30, 10, 8), b('p-2#0', 'p-2', 60, 60), b('p-3#0', 'p-3', 200, 20, 30, 40)];
  writeFileSync(join(prep, 'block.json'), JSON.stringify({ bbox: [], buildings, trees: [{ lon: proj.from([100, 100])[0], lat: proj.from([100, 100])[1], dbh: 8 }], parks: [] }));
  writeFileSync(join(prep, 'slots.geojson'), JSON.stringify({ type: 'FeatureCollection', features: [point(15, 15), point(120, 140)] }));
  writeFileSync(join(prep, 'lamps.geojson'), JSON.stringify({ type: 'FeatureCollection', features: [point(140, 5), point(-40, -40)] }));
  const first = buildAll(prep, publish, { claimed: new Set(['p-2']), dataset: 'test-r1', state });
  assert.deepEqual(Object.keys(first.manifest.chunks), ['-1_-1', '0_0', '1_0']);
  assert.deepEqual(first.manifest.origin, [proj.lon0, proj.lat0]);
  const c00 = readChunk(join(publish, chunkPath('0_0', first.manifest.chunks['0_0'])));
  assert.deepEqual(c00.header.parcels, ['p-1']);
  assert.deepEqual(c00.header.excluded, ['p-2']);
  assert.equal(c00.header.trees.length, 2, 'the street tree and the free slot; the slot inside p-1\'s footprint gets none');
  assert.equal(readChunk(join(publish, chunkPath('-1_-1', first.manifest.chunks['-1_-1']))).header.tile, 0, 'a chunk with only a lamp has no GLB');
  const onDisk = JSON.parse(readFileSync(join(publish, 'manifest.json'), 'utf8'));
  assert.deepEqual(onDisk.chunks, first.manifest.chunks);
  // p-2 released, p-3 claimed: chunks 0_0 and 1_0 change, -1_-1 is not rebuilt.
  const res = update(prep, publish, { claimed: new Set(['p-3']), state });
  assert.deepEqual(res.changed, ['p-2', 'p-3']);
  assert.deepEqual(res.chunks, ['0_0', '1_0']);
  assert.equal(res.manifest.chunks['-1_-1'], first.manifest.chunks['-1_-1']);
  assert.notEqual(res.manifest.chunks['0_0'], first.manifest.chunks['0_0']);
  const again = readChunk(join(publish, chunkPath('0_0', res.manifest.chunks['0_0'])));
  assert.deepEqual(again.header.parcels, ['p-1', 'p-2']);
  assert.deepEqual(again.header.excluded, []);
  assert.deepEqual(readChunk(join(publish, chunkPath('1_0', res.manifest.chunks['1_0']))).header.excluded, ['p-3']);
  assert.ok(existsSync(join(publish, chunkPath('0_0', first.manifest.chunks['0_0']))), 'the old version stays for clients on the old manifest');
  // The file is gzip of the content, named by the content's hash.
  const file = join(publish, chunkPath('0_0', res.manifest.chunks['0_0']));
  assert.equal(contentHash(gunzipSync(readFileSync(file))), res.manifest.chunks['0_0']);
  assert.deepEqual(update(prep, publish, { claimed: new Set(['p-3']), state }).chunks, [], 'nothing changed, nothing rebuilt');
});

test('the packaged shared models are what the generator writes', () => {
  const dir = join(dirname(fileURLToPath(import.meta.url)), '../../android/overlay/city_models');
  for (const [name, glb] of sharedModels()) assert.ok(readFileSync(join(dir, name)).equals(glb), `${name}: run node tools/city3d/city3d.mjs shared`);
});
