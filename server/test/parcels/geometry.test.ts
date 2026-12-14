/**
 * C-37：服务端持有地块几何后的校验。几何来自托管数据集（client-manifest → manifest → 农场文件逐级核对 SHA-256），
 * 这里用仓库里钉过的 r8 农场文件（tests/dynamic_farm/fixtures/r8、yard）在内存里“托管”，不连网。
 *   - geometry.ts：配置、解码、保护通道与客户端一致（geometry_cases.json，客户端 test_server_geometry.gd 核对同一张表）、
 *     中心点、信任链和缓存；
 *   - farm.ts：放建筑、挪建筑、开垦、外围采集按几何拒绝；
 *   - routes.ts：认领核对地块编号、中心点由服务端算；命令取几何；换数据集要新数据集里有这块地。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { newInstallKey } from '../../src/http/auth.js';
import { contentVersion, DEFAULT_CONTENT_DIR, loadContent } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, landZoneOf, parseFarmCommands, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import {
  CORE, decodeFarmGeometry, EXTENSION, flagsAt, fromUtm, GeometryUnavailable, gridToLngLat, loadParcelDatasets, outerPool, ParcelGeometrySource,
  parseParcelDatasets, PATH, RESERVE, type ParcelDatasets, type ParcelGeometry,
} from '../../src/parcels/geometry.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { buildCases } from '../../tools/gen_geometry_cases.js';
import { loadYardRecipe, planYard } from '../../src/parcels/yard.js';
import { inLandZone, landCap } from '../../src/parcels/land.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const shippedRules = rules;
const yardRecipe = loadYardRecipe(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const FIXTURES = path.join(ROOT, 'tests', 'dynamic_farm', 'fixtures');
const R4 = 'sf-dynamic-farm-20261118-r4';
const R6 = 'sf-dynamic-farm-20261124-r6';
const R8 = 'sf-dynamic-farm-20261125-r8';
const T0 = Date.UTC(2026, 11, 2, 4);
const sha = (b: Uint8Array | string) => createHash('sha256').update(b).digest('hex');
const farmBytes = (file: string) => readFileSync(path.join(FIXTURES, file));
const farmJson = (file: string) => JSON.parse(farmBytes(file).toString('utf8'));
/** 起步区里最窄的一块（核心区 8 格宽）和一块大院子（C-193、C-253 的钉死文件）。 */
const NARROW = 'r8/p-0147008.json';
const BIG = 'yard/p-0178001.json';
const geometryOf = (file: string): ParcelGeometry => {
  const raw = farmJson(file);
  return decodeFarmGeometry(raw, raw.dataset_version, raw.block_id)!;
};

/** 在内存里托管一个数据集：client-manifest、manifest 和农场文件；calls 记下载过的地址。 */
function hosted(farms: Record<string, Uint8Array>, dataset = R8, base = 'https://data.test/r8/') {
  const files = Object.fromEntries(Object.entries(farms).map(([id, b]) => [`farms/${id}.json`, sha(b)]));
  const manifest = Buffer.from(JSON.stringify({ dataset_version: dataset, files: { 'index.geojson': sha('x'), ...files } }));
  const client = Buffer.from(JSON.stringify({ dataset_version: dataset, source_manifest_sha256: sha(manifest) }));
  const served = new Map<string, Uint8Array>([[`${base}client-manifest.json`, client], [`${base}manifest.json`, manifest]]);
  for (const [id, b] of Object.entries(farms)) served.set(`${base}farms/${id}.json`, b);
  const calls: string[] = [];
  let down = false;
  const fetch = async (url: string) => {
    calls.push(url);
    if (down) throw new Error('connection refused');
    const b = served.get(url);
    if (!b) throw new Error(`${url}: HTTP 404`);
    return b;
  };
  const datasets: ParcelDatasets = { sources: new Map([[dataset, { base_url: base, client_manifest_sha256: sha(client) }]]), legacy: new Set([R4]) };
  return { datasets, fetch, calls, served, setDown: (v: boolean) => { down = v; } };
}

/** 找一块 w×h 的格子（左下角），每格都满足 ok。 */
function block(g: ParcelGeometry, w: number, h: number, ok: (flags: number, x: number, y: number) => boolean): [number, number] {
  for (let y = 0; y + h <= g.height; y++)
    for (let x = 0; x + w <= g.width; x++) {
      let all = true;
      for (let dy = 0; dy < h && all; dy++) for (let dx = 0; dx < w && all; dx++) all = ok(flagsAt(g, x + dx, y + dy), x + dx, y + dy);
      if (all) return [x, y];
    }
  throw new Error('no such block');
}
const firstCell = (g: ParcelGeometry, ok: (flags: number, x: number, y: number) => boolean): string => block(g, 1, 1, ok).join(',');
const legalCore = (f: number) => (f & CORE) !== 0 && (f & PATH) === 0;
/** C-354：服务端摆的院子杂物占的格。 */
const propCells = (g: ParcelGeometry): Set<string> => {
  const out = new Set<string>();
  for (const [x, y, size] of planYard(g, yardRecipe).props)
    for (let dy = 0; dy < size; dy++) for (let dx = 0; dx < size; dx++) out.add(`${x + dx},${y + dy}`);
  return out;
};
/** 核心区、不在保护通道、没有院子杂物的格；SEN-C-793：还在开局的开垦区里（没买扩地，landZoneOf）。 */
const freeCore = (g: ParcelGeometry) => {
  const props = propCells(g);
  const zone = landZoneOf(rules, {} as ParcelFarmState, g)!;
  return (f: number, x: number, y: number) => legalCore(f) && !props.has(`${x},${y}`) && inLandZone(zone, x, y);
};

describe('dynamic_farm_datasets.json (C-37)', () => {
  it('pins r6 and r8 (the client config.json addresses and client-manifest SHA-256) and lists r4 as retired', () => {
    const d = loadParcelDatasets(DEFAULT_CONTENT_DIR, rules);
    const config = JSON.parse(readFileSync(path.join(ROOT, 'modules', 'dynamic_farm', 'map', 'config.json'), 'utf8'));
    expect(d.sources.get(R8)).toEqual({ base_url: config.base_url, client_manifest_sha256: config.manifest_sha256 });
    expect(d.sources.get(R6)?.base_url).toBe(config.releases[R6]);
    expect(d.sources.get(R6)?.client_manifest_sha256).toBe('727ff59ae8a94c6af4620dd5ecdf605233f2c5f86ddcc11a98d93f908b9d0cb5');
    expect([...d.legacy]).toEqual([R4]);
  });

  it('refuses a file that leaves a registered dataset unchecked, names an unknown one, or has a bad address', () => {
    const base = { version: 1, datasets: { [R6]: { base_url: 'https://a.test/r6/', client_manifest_sha256: sha('a') },
      [R8]: { base_url: 'https://a.test/r8/', client_manifest_sha256: sha('b') } }, legacy: [R4] };
    expect(() => parseParcelDatasets(base, rules)).not.toThrow();
    expect(() => parseParcelDatasets({ ...base, legacy: [] }, rules)).toThrow(/既没有来源/);
    expect(() => parseParcelDatasets({ ...base, legacy: [R4, R8] }, rules)).toThrow(/既有来源又是 legacy/);
    expect(() => parseParcelDatasets({ ...base, legacy: [R4, 'sf-other'] }, rules)).toThrow(/不在/);
    expect(() => parseParcelDatasets({ ...base, datasets: { ...base.datasets, [R8]: { base_url: 'http://a.test/r8/', client_manifest_sha256: sha('b') } } }, rules)).toThrow(/https/);
    expect(() => parseParcelDatasets({ ...base, datasets: { ...base.datasets, [R8]: { base_url: 'https://a.test/r8/', client_manifest_sha256: 'abc' } } }, rules)).toThrow();
    expect(() => parseParcelDatasets({ ...base, version: 2 }, rules)).toThrow();
  });

  it('gather reach_m and require_position are optional and bounded; the shipped rules require a position within 5 m', () => {
    expect(rules.economy.gather.reach_m).toBe(5);
    expect(rules.economy.gather.require_position).toBe(true);
    const raw = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));
    const withGather = (g: Record<string, unknown>) => () => parseParcelRules({ ...raw, economy: { ...raw.economy, gather: { ...raw.economy.gather, ...g } } });
    expect(withGather({ reach_m: undefined, require_position: undefined })).not.toThrow();
    expect(withGather({ reach_m: 0.4 })).toThrow(/reach_m/);
    expect(withGather({ reach_m: 51 })).toThrow(/reach_m/);
    expect(withGather({ require_position: 'yes' })).toThrow(/require_position/);
  });
});

describe('parcel geometry (C-37)', () => {
  it('matches the shared table the client is held to (core, protected path, outer cells, centre)', () => {
    const shipped = JSON.parse(readFileSync(path.join(FIXTURES, 'geometry_cases.json'), 'utf8'));
    expect(buildCases()).toEqual(shipped);
    expect(Object.keys(shipped.farms)).toHaveLength(7);
  });

  it('decodes the pinned r8 farms: zone counts, spawn in the core, entry outside, a protected path from one to the other', () => {
    for (const file of ['r8/p-0078042.json', NARROW, BIG]) {
      const raw = farmJson(file);
      const g = geometryOf(file);
      expect(g.parcel_id).toBe(raw.block_id);
      let core = 0, ext = 0, path = 0;
      for (const f of g.cells) { if (f & CORE) core++; if (f & EXTENSION) ext++; if (f & PATH) path++; }
      expect([core, ext]).toEqual([raw.counts.core_cell_count, raw.counts.extension_cell_count]);
      expect(flagsAt(g, ...g.spawn) & (CORE | PATH)).toBe(CORE | PATH);
      expect(flagsAt(g, ...g.entry) & EXTENSION).toBe(EXTENSION);
      expect(path).toBeGreaterThan(9);
    }
  });

  it('computes the centre from the farm: near the dataset index centre of the parcel (starter zone list)', () => {
    const zone = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm_starter_zone.json'), 'utf8')).zones[0];
    for (const file of ['r8/p-0078042.json', NARROW, BIG]) {
      const g = geometryOf(file);
      const [lng, lat] = zone.parcels[g.parcel_id];
      const metres = Math.hypot((g.center.lng - lng) * 111_320 * Math.cos((lat * Math.PI) / 180), (g.center.lat - lat) * 110_540);
      expect(metres).toBeLessThan(20);
    }
  });

  it('inverts the generator UTM projection (round trip to under a millimetre)', () => {
    // The generator's forward Krüger series (tools/dynamic_farm_gen/src/geo.ts toUtm), with Math.* instead of detmath.
    const F = 1 / 298.257223563, N = F / (2 - F), E = Math.sqrt(F * (2 - F));
    const A_HAT = (6378137 / (1 + N)) * (1 + N ** 2 / 4 + N ** 4 / 64 + N ** 6 / 256);
    const ALPHA = [N / 2 - (2 * N ** 2) / 3 + (5 * N ** 3) / 16 + (41 * N ** 4) / 180 - (127 * N ** 5) / 288 + (7891 * N ** 6) / 37800,
      (13 * N ** 2) / 48 - (3 * N ** 3) / 5 + (557 * N ** 4) / 1440 + (281 * N ** 5) / 630 - (1983433 * N ** 6) / 1935360,
      (61 * N ** 3) / 240 - (103 * N ** 4) / 140 + (15061 * N ** 5) / 26880 + (167603 * N ** 6) / 181440,
      (49561 * N ** 4) / 161280 - (179 * N ** 5) / 168 + (6601661 * N ** 6) / 7257600,
      (34729 * N ** 5) / 80640 - (3418889 * N ** 6) / 1995840, (212378941 * N ** 6) / 319334400];
    const toUtm = (lon: number, lat: number): [number, number] => {
      const tau = Math.tan((lat * Math.PI) / 180), lambda = ((lon + 123) * Math.PI) / 180;
      const sigma = Math.sinh(E * Math.atanh((E * tau) / Math.sqrt(1 + tau * tau)));
      const tauP = tau * Math.sqrt(1 + sigma * sigma) - sigma * Math.sqrt(1 + tau * tau);
      const xiP = Math.atan2(tauP, Math.cos(lambda)), etaP = Math.asinh(Math.sin(lambda) / Math.sqrt(tauP * tauP + Math.cos(lambda) ** 2));
      let xi = xiP, eta = etaP;
      for (let j = 1; j <= 6; j++) {
        xi += ALPHA[j - 1] * Math.sin(2 * j * xiP) * Math.cosh(2 * j * etaP);
        eta += ALPHA[j - 1] * Math.cos(2 * j * xiP) * Math.sinh(2 * j * etaP);
      }
      return [500000 + 0.9996 * A_HAT * eta, 0.9996 * A_HAT * xi];
    };
    for (const [lon, lat] of [[-122.4071619, 37.7992264], [-122.5147, 37.7079], [-122.3556, 37.8361], [-123, 38]]) {
      const [e, n] = toUtm(lon, lat);
      const [lon2, lat2] = fromUtm(e, n);
      expect(Math.abs(lon2 - lon) * 88_000).toBeLessThan(0.001);
      expect(Math.abs(lat2 - lat) * 111_000).toBeLessThan(0.001);
    }
    // Grid point (0,0) is origin_m; the grid's x runs rotation_deg from east (the generator's unrotate).
    const [e0, n0] = toUtm(-122.42, 37.8);
    const at = gridToLngLat([10, 0], [e0, n0], 30, 0.5);
    const [e1, n1] = toUtm(at.lng, at.lat);
    expect(Math.hypot(e1 - e0, n1 - n0)).toBeCloseTo(5, 1);
    expect(Math.atan2(n1 - n0, e1 - e0) * 180 / Math.PI).toBeCloseTo(30, 0);
  });

  it('refuses a farm that is not the asked parcel or whose rows break the schema', () => {
    const raw = farmJson(NARROW);
    expect(decodeFarmGeometry(raw, R6, raw.block_id)).toBeNull();
    expect(decodeFarmGeometry(raw, R8, 'p-0000001')).toBeNull();
    const broken = (f: (d: any) => void) => { const d = structuredClone(raw); f(d); return decodeFarmGeometry(d, R8, raw.block_id); };
    expect(broken(d => { d.schema = 3; })).toBeNull();
    expect(broken(d => { d.zones.extension.runs.push(d.zones.core.runs[0].slice()); })).toBeNull();
    expect(broken(d => { d.walk_reserve.no_solid_decor_runs.push([0, 0, d.grid.width]); })).toBeNull();
    expect(broken(d => { d.walk_reserve.spawn_cell = d.walk_reserve.entry_cell; })).toBeNull();
    expect(broken(d => { d.grid.width = 545; })).toBeNull();
    expect(broken(() => {})).not.toBeNull();
  });
});

describe('ParcelGeometrySource (C-37)', () => {
  const narrow = farmBytes(NARROW), big = farmBytes(BIG);
  const ids = { [farmJson(NARROW).block_id]: narrow, [farmJson(BIG).block_id]: big };
  const NARROW_ID = farmJson(NARROW).block_id as string;

  it('downloads, checks and caches a parcel; one download for parallel asks; null for a parcel not in the dataset', async () => {
    const h = hosted(ids);
    const src = new ParcelGeometrySource(h.datasets, { fetch: h.fetch, log: () => {} });
    const [a, b] = await Promise.all([src.parcel(R8, NARROW_ID), src.parcel(R8, NARROW_ID)]);
    expect(a).toBe(b);
    expect(a?.core_count).toBe(farmJson(NARROW).counts.core_cell_count);
    expect(await src.parcel(R8, NARROW_ID)).toBe(a);
    expect(await src.parcel(R8, 'p-9999999')).toBeNull();
    expect(await src.parcel(R8, '../manifest')).toBeNull();
    expect(h.calls.filter(u => u.endsWith('manifest.json'))).toHaveLength(2);
    expect(h.calls.filter(u => u.includes('/farms/'))).toHaveLength(1);
    expect(src.covers(R8) && !src.covers(R4) && src.retired(R4)).toBe(true);
    await expect(src.parcel(R4, NARROW_ID)).rejects.toBeInstanceOf(GeometryUnavailable);
  });

  it('trusts nothing it cannot check: a changed farm file, manifest or client manifest is unavailable, not a parcel', async () => {
    const farm = hosted(ids);
    farm.served.set(`https://data.test/r8/farms/${NARROW_ID}.json`, Buffer.concat([narrow, Buffer.from(' ')]));
    await expect(new ParcelGeometrySource(farm.datasets, { fetch: farm.fetch, log: () => {} }).parcel(R8, NARROW_ID)).rejects.toThrow(/does not match the manifest/);
    const manifest = hosted(ids);
    manifest.served.set('https://data.test/r8/manifest.json', Buffer.from('{}'));
    await expect(new ParcelGeometrySource(manifest.datasets, { fetch: manifest.fetch, log: () => {} }).parcel(R8, NARROW_ID)).rejects.toThrow(/manifest.json does not match/);
    const client = hosted(ids);
    client.datasets.sources.set(R8, { base_url: 'https://data.test/r8/', client_manifest_sha256: sha('another') });
    await expect(new ParcelGeometrySource(client.datasets, { fetch: client.fetch, log: () => {} }).parcel(R8, NARROW_ID)).rejects.toThrow(/pinned/);
    // A farm file that hashes right but is another parcel's (the manifest names it under this id) is refused too.
    const swapped = hosted({ [NARROW_ID]: big });
    await expect(new ParcelGeometrySource(swapped.datasets, { fetch: swapped.fetch, log: () => {} }).parcel(R8, NARROW_ID)).rejects.toThrow(/not a valid/);
  });

  it('after a failed manifest it waits retryMs before asking the host again', async () => {
    const h = hosted(ids);
    let clock = 0;
    const src = new ParcelGeometrySource(h.datasets, { fetch: h.fetch, retryMs: 30_000, now: () => clock, log: () => {} });
    h.setDown(true);
    await expect(src.parcel(R8, NARROW_ID)).rejects.toBeInstanceOf(GeometryUnavailable);
    await expect(src.parcel(R8, NARROW_ID)).rejects.toThrow(/retry later/);
    expect(h.calls).toHaveLength(1);
    h.setDown(false);
    clock = 30_000;
    expect(await src.parcel(R8, NARROW_ID)).not.toBeNull();
  });
});

describe('farm commands with the parcel geometry (C-37, Q-39, Q-40)', () => {
  // SEN-C-793：这里只看核心区、通道和院子杂物；开垦区的范围在 buildings_land.test.ts 里看，这里的规则不带 land（不限范围）。
  const rules = { ...shippedRules, land: undefined };
  const g = geometryOf(BIG);
  const yard = planYard(g, yardRecipe);
  const freeCore = (g: ParcelGeometry) => {
    const props = propCells(g);
    return (f: number, x: number, y: number) => legalCore(f) && !props.has(`${x},${y}`);
  };
  const ctx = { parcel_id: g.parcel_id, claimed_at: T0, geometry: g, yard };
  const farm = (extra: Partial<ParcelFarmState> = {}): ParcelFarmState => ({
    ...emptyFarm(), welcomed_at: T0, energy: { value: 200, at: T0, rested_on: null },
    bag: { hoe_starter: 1, blueprint_cottage: 1, blueprint_well: 1 }, ...extra,
  });
  const apply = (s: ParcelFarmState, commands: FarmCommand[], c: typeof ctx | { parcel_id: string } = ctx) => applyFarmCommands(rules, s, commands, T0, c);
  const [hx, hy] = block(g, 3, 3, freeCore(g));
  const cottage = (x: number, y: number): FarmCommand => ({ type: 'place_building', building: 'cottage', x, y, rotation: 0 });

  it('a cottage wholly in the core, off the path and the uncleared yard props, is built', () => {
    const out = apply(farm(), [cottage(hx, hy)]);
    expect(out.ok).toBe(true);
  });

  it('refuses a cottage reaching out of the core (NOT_CORE), onto the protected path (ON_PATH) or onto an uncleared prop (OBSTACLE)', () => {
    const [ox, oy] = block(g, 3, 3, f => (f & EXTENSION) !== 0);
    expect(apply(farm(), [cottage(ox, oy)])).toMatchObject({ ok: false, code: 'NOT_CORE' });
    // Off the grid entirely.
    expect(apply(farm(), [cottage(g.width + 5, g.height + 5)])).toMatchObject({ ok: false, code: 'NOT_CORE' });
    // A block straddling the path: core cells only (no yard props), at least one on the path.
    const taken = propCells(g);
    const onPath = (() => {
      for (let y = 0; y + 3 <= g.height; y++) for (let x = 0; x + 3 <= g.width; x++) {
        let core = true, path = false;
        for (let dy = 0; dy < 3; dy++) for (let dx = 0; dx < 3; dx++) {
          const f = flagsAt(g, x + dx, y + dy);
          core &&= (f & CORE) !== 0 && !taken.has(`${x + dx},${y + dy}`);
          path ||= (f & PATH) !== 0;
        }
        if (core && path) return [x, y];
      }
      throw new Error('no core block on the path');
    })();
    expect(apply(farm(), [cottage(onPath[0], onPath[1])])).toMatchObject({ ok: false, code: 'ON_PATH' });
    // C-354: the server's own yard props. A spot in the free core with one weed in it: refused until the weed is
    // cleared (cleared records its anchor cell).
    const props = propCells(g);
    const weed = yard.props.find(([x, y, , , role]) => role === 'weed' && (() => {
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        const f = flagsAt(g, x + dx, y + dy);
        if (!legalCore(f) || ((dx || dy) && props.has(`${x + dx},${y + dy}`))) return false;
      }
      return true;
    })())!;
    expect(weed).toBeDefined();
    const [wx, wy] = weed;
    expect(apply(farm(), [cottage(wx - 1, wy - 1)])).toMatchObject({ ok: false, code: 'OBSTACLE', detail: { cells: [`${wx},${wy}`] } });
    expect(apply(farm({ cleared: [`${wx},${wy}`] }), [cottage(wx - 1, wy - 1)]).ok).toBe(true);
    // A 2×2 tree covers its whole block (its ring is core ground with no other prop): a spot from below-left of it
    // takes all four cells.
    const [tx, ty] = yard.props.find(p => p[4] === 'tree')!;
    expect(apply(farm(), [cottage(tx - 1, ty - 1)])).toMatchObject({ ok: false, code: 'OBSTACLE',
      detail: { cells: [`${tx},${ty}`, `${tx},${ty + 1}`, `${tx + 1},${ty}`, `${tx + 1},${ty + 1}`].sort() } });
  });

  it('moving a building is held to the same rules', () => {
    const built = apply(farm(), [cottage(hx, hy)]);
    if (!built.ok) throw new Error(built.code);
    const id = built.state.buildings[0].id;
    const [ox, oy] = block(g, 3, 3, f => (f & EXTENSION) !== 0);
    expect(apply(built.state, [{ type: 'move_building', building: id, x: ox, y: oy, rotation: 0 }])).toMatchObject({ ok: false, code: 'NOT_CORE' });
    const [mx, my] = block(g, 3, 3, (f, x, y) => freeCore(g)(f, x, y) && (x > hx + 2 || y > hy + 2));
    expect(apply(built.state, [{ type: 'move_building', building: id, x: mx, y: my, rotation: 1 }]).ok).toBe(true);
    // SEN-C-800: the edit mode's Save, the same rules, naming the building it refuses.
    const save = (x: number, y: number, rotation = 0): FarmCommand => ({ type: 'save_layout', moves: [{ building: id, x, y, rotation }], demolish: [] });
    expect(apply(built.state, [save(ox, oy)])).toMatchObject({ ok: false, code: 'NOT_CORE', detail: { building: id } });
    expect(apply(built.state, [save(g.spawn[0] - 1, g.spawn[1] - 1)])).toMatchObject({ ok: false, detail: { building: id } });
    expect(apply(built.state, [save(mx, my, 1)]).ok).toBe(true);
  });

  it('tills only free core cells: the extension, off the parcel, the protected path and uncleared props are refused', () => {
    const legal = firstCell(g, freeCore(g));
    expect(apply(farm(), [{ type: 'till', cell: legal }]).ok).toBe(true);
    expect(apply(farm(), [{ type: 'till', cell: firstCell(g, f => (f & EXTENSION) !== 0) }])).toMatchObject({ ok: false, code: 'NOT_CORE' });
    expect(apply(farm(), [{ type: 'till', cell: `${g.width + 1},0` }])).toMatchObject({ ok: false, code: 'NOT_CORE' });
    expect(apply(farm(), [{ type: 'till', cell: `${g.spawn[0]},${g.spawn[1]}` }])).toMatchObject({ ok: false, code: 'ON_PATH' });
    const [sx, sy] = yard.props.find(p => p[4] === 'stone')!;
    const stone = `${sx},${sy}`;
    expect(apply(farm(), [{ type: 'till', cell: stone }])).toMatchObject({ ok: false, code: 'OBSTACLE', detail: { cells: [stone] } });
    expect(apply(farm({ cleared: [stone] }), [{ type: 'till', cell: stone }]).ok).toBe(true);
    // The whole batch is refused at the bad cell; nothing of it is kept.
    expect(apply(farm(), [{ type: 'till', cell: legal }, { type: 'till', cell: `${g.spawn[0]},${g.spawn[1]}` }])).toMatchObject({ ok: false, index: 1, code: 'ON_PATH' });
  });

  it('without geometry (a retired dataset, a test or QA server without datasets) it stays as before', () => {
    const [ox, oy] = block(g, 3, 3, f => (f & EXTENSION) !== 0);
    expect(apply(farm(), [cottage(ox, oy), { type: 'till', cell: `${g.spawn[0]},${g.spawn[1]}` }], { parcel_id: g.parcel_id }).ok).toBe(true);
  });

  describe('outer gathering', () => {
    const recipe = rules.economy.gather.recipe_version;
    const tree = rules.economy.gather.sources.tree.models[0];
    const outerCell = firstCell(g, outerPool);
    const [cx, cy] = outerCell.split(',').map(Number);
    const id = (cell: string) => `${g.parcel_id}:${recipe}:${tree}:${cell}:0`;
    const gather = (cell: string, at?: [number, number]): FarmCommand => (at ? { type: 'gather', object: id(cell), at } : { type: 'gather', object: id(cell) });
    const near: [number, number] = [cx + 1.5, cy + 0.5];

    it('gathers an object on an outer cell from beside it', () => {
      const out = apply(farm(), [gather(outerCell, near)]);
      expect(out.ok).toBe(true);
      if (out.ok) expect(out.state.bag.wood).toBe(rules.economy.gather.sources.tree.amount);
    });

    it('refuses an object that cannot exist: in the core (NOT_OUTER), off the parcel or on the walking reserve (NO_OBJECT)', () => {
      expect(apply(farm(), [gather(firstCell(g, f => (f & CORE) !== 0), near)])).toMatchObject({ ok: false, code: 'NOT_OUTER' });
      expect(apply(farm(), [gather(`${g.width + 3},${g.height + 3}`, near)])).toMatchObject({ ok: false, code: 'NO_OBJECT' });
      expect(apply(farm(), [gather(firstCell(g, f => (f & EXTENSION) !== 0 && (f & RESERVE) !== 0), near)])).toMatchObject({ ok: false, code: 'NO_OBJECT' });
      // Another parcel's object is still refused first by its id.
      expect(apply(farm(), [{ type: 'gather', object: `p-0000001:${recipe}:${tree}:${outerCell}:0`, at: near }])).toMatchObject({ code: 'NOT_YOUR_PARCEL' });
    });

    it('refuses a gather without a position, from off the parcel, or from farther than reach_m', () => {
      expect(apply(farm(), [gather(outerCell)])).toMatchObject({ ok: false, code: 'NO_POSITION' });
      expect(apply(farm(), [gather(outerCell, [g.width + 2, 1])])).toMatchObject({ ok: false, code: 'BAD_POSITION' });
      const reach = rules.economy.gather.reach_m!;
      // A walkable cell farther than reach_m from the object's cell centre.
      let far: [number, number] | null = null;
      for (let y = 0; y < g.height && !far; y++) for (let x = 0; x < g.width && !far; x++)
        if (flagsAt(g, x, y) && Math.hypot(x - cx, y - cy) * 0.8 > reach + 1) far = [x + 0.5, y + 0.5];
      expect(apply(farm(), [gather(outerCell, far!)])).toMatchObject({ ok: false, code: 'TOO_FAR', detail: { reach_m: reach } });
      // The farthest walkable cell centre still within reach_m is fine.
      let best: [number, number] = near, bestM = 0;
      for (let y = 0; y < g.height; y++) for (let x = 0; x < g.width; x++) {
        const m = Math.hypot(x - cx, y - cy) * 0.8;
        if (flagsAt(g, x, y) && m <= reach && m > bestM) { best = [x + 0.5, y + 0.5]; bestM = m; }
      }
      expect(bestM).toBeGreaterThan(reach - 0.8);
      expect(apply(farm(), [gather(outerCell, best)]).ok).toBe(true);
    });

    it('a position is optional when the rules do not require it, and unchecked without geometry', () => {
      const lax = { ...rules, economy: { ...rules.economy, gather: { ...rules.economy.gather, require_position: false } } };
      expect(applyFarmCommands(lax, farm(), [gather(outerCell)], T0, ctx).ok).toBe(true);
      expect(apply(farm(), [gather(outerCell)], { parcel_id: g.parcel_id }).ok).toBe(true);
    });

    it('parses `at` as two finite grid coordinates and keeps it; anything else is malformed', () => {
      expect(parseFarmCommands([{ type: 'gather', object: id(outerCell), at: [1.25, 3] }])).toEqual([{ type: 'gather', object: id(outerCell), at: [1.25, 3] }]);
      expect(parseFarmCommands([{ type: 'gather', object: id(outerCell) }])).toEqual([{ type: 'gather', object: id(outerCell) }]);
      for (const at of [[1], [1, 2, 3], [-1, 2], [1, Infinity], ['1', 2], [1, 1024], {}]) expect(parseFarmCommands([{ type: 'gather', object: id(outerCell), at }])).toBeNull();
    });
  });
});

describe('routes with the parcel geometry (C-37)', () => {
  const content = loadContent(DEFAULT_CONTENT_DIR);
  const CV = contentVersion(DEFAULT_CONTENT_DIR);
  const NARROW_ID = farmJson(NARROW).block_id as string;
  const BIG_ID = farmJson(BIG).block_id as string;
  const narrowGeo = geometryOf(NARROW);
  const bigGeo = geometryOf(BIG);

  async function setup() {
    const h = hosted({ [NARROW_ID]: farmBytes(NARROW), [BIG_ID]: farmBytes(BIG) });
    const geometry = new ParcelGeometrySource(h.datasets, { fetch: h.fetch, log: () => {} });
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => T0, contentVersion: CV });
    const parcels = new MemoryParcelStore(id => store.displayNameOf(id));
    const app = await buildApp({
      store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'), regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'),
      pepper: 'test-pepper', now: () => T0, realtimeEnabled: false, guestWrites: true,
      parcels: { store: parcels, rules, reselect: false, geometry, yardRecipe, guestWrites: true },
    });
    return { app, h, parcels };
  }
  let network = 0;
  /** 一个游客（每个来自不同网络，免得撞上匿名注册的每网络上限）。 */
  const guest = async (app: FastifyInstance): Promise<{ token: string; player: string }> => {
    const r = await app.inject({ method: 'POST', url: '/v1/auth/anonymous', remoteAddress: `198.51.100.${++network}`, payload: { install_key: newInstallKey() } });
    expect(r.statusCode).toBe(200);
    return { token: r.json().token, player: r.json().player_id };
  };
  const token = async (app: FastifyInstance): Promise<string> => (await guest(app)).token;
  const bearer = (t: string) => ({ authorization: `Bearer ${t}` });
  const claim = (app: FastifyInstance, t: string, body: Record<string, unknown>) =>
    app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(t), payload: body });

  it('claims a parcel of the dataset with the server-computed centre; the client centre is not needed and not used', async () => {
    const { app } = await setup();
    const t = await token(app);
    const r = await claim(app, t, { dataset_version: R8, parcel_id: NARROW_ID, center: [-122.5, 37.7] });
    expect(r.statusCode).toBe(201);
    expect(r.json().parcel.center).toEqual([narrowGeo.center.lng, narrowGeo.center.lat]);
    const other = await claim(app, await token(app), { dataset_version: R8, parcel_id: BIG_ID });
    expect(other.statusCode).toBe(201);
    expect(other.json().parcel.center).toEqual([bigGeo.center.lng, bigGeo.center.lat]);
    // A malformed centre is still malformed.
    expect((await claim(app, await token(app), { dataset_version: R8, parcel_id: BIG_ID, center: [1] })).statusCode).toBe(400);
    await app.close();
  });

  it('refuses a parcel id not in the dataset (UNKNOWN_PARCEL) and claims on the retired r4 (DATASET_RETIRED); owners still get theirs back', async () => {
    const { app } = await setup();
    const t = await token(app);
    expect((await claim(app, t, { dataset_version: R8, parcel_id: 'p-9999999', center: [-122.42, 37.8] })).json().code).toBe('UNKNOWN_PARCEL');
    expect((await claim(app, t, { dataset_version: R4, parcel_id: NARROW_ID, center: [-122.42, 37.8] })).json().code).toBe('DATASET_RETIRED');
    expect((await claim(app, t, { dataset_version: R8, parcel_id: NARROW_ID })).statusCode).toBe(201);
    expect((await claim(app, t, { dataset_version: R8, parcel_id: NARROW_ID })).statusCode).toBe(200);
    const again = await claim(app, t, { dataset_version: R8, parcel_id: 'p-9999999' });
    expect([again.statusCode, again.json().code]).toEqual([409, 'ALREADY_CLAIMED']);
    await app.close();
  });

  it('answers 503 GEOMETRY_UNAVAILABLE while the dataset host is down, for claims and spatial commands only', async () => {
    const { app, h } = await setup();
    const t = await token(app);
    expect((await claim(app, t, { dataset_version: R8, parcel_id: NARROW_ID })).statusCode).toBe(201);
    const enter = await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: {} });
    const version = enter.json().parcel.farm_version;
    // SEN-C-776 (R30): entering with the parcel's geometry notes its land cap (42% of its core cells, 240–600) for the client.
    expect(enter.json().parcel.farm.land_cap).toBe(landCap(rules.land!, narrowGeo.core_count));
    expect(enter.json().parcel.farm.land_cap).toBeGreaterThanOrEqual(240);
    // Cached now: a cached parcel keeps working while the host is down.
    h.setDown(true);
    const legal = firstCell(narrowGeo, freeCore(narrowGeo));
    const till = await app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(t), payload: { base_version: version, commands: [{ type: 'till', cell: legal }] } });
    expect(till.statusCode).toBe(200);
    const fresh = await setup();
    const t2 = await token(fresh.app);
    fresh.h.setDown(true);
    expect((await claim(fresh.app, t2, { dataset_version: R8, parcel_id: NARROW_ID })).json().code).toBe('GEOMETRY_UNAVAILABLE');
    await app.close();
    await fresh.app.close();
  });

  it('checks spatial commands against the claimed parcel: tilling the extension is NOT_CORE, legal tilling passes, other commands need no geometry', async () => {
    const { app, h } = await setup();
    const t = await token(app);
    await claim(app, t, { dataset_version: R8, parcel_id: NARROW_ID });
    let version = (await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: {} })).json().parcel.farm_version;
    const send = (commands: unknown[]) => app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(t), payload: { base_version: version, commands } });
    const out = await send([{ type: 'till', cell: firstCell(narrowGeo, f => (f & EXTENSION) !== 0) }]);
    const legal = firstCell(narrowGeo, freeCore(narrowGeo));
    expect([out.statusCode, out.json().code]).toEqual([422, 'NOT_CORE']);
    const path = await send([{ type: 'till', cell: `${narrowGeo.spawn[0]},${narrowGeo.spawn[1]}` }]);
    expect(path.json().code).toBe('ON_PATH');
    const ok = await send([{ type: 'till', cell: legal }]);
    expect(ok.statusCode).toBe(200);
    version = ok.json().parcel.farm_version;
    const farCalls = h.calls.length;
    h.setDown(true);
    expect((await send([{ type: 'claim_coffee' }])).json().code).not.toBe('GEOMETRY_UNAVAILABLE');
    expect(h.calls.length).toBe(farCalls);
    await app.close();
  });

  it('C-354: entering stores the yard the server lays out, not the one the client reports', async () => {
    const { app } = await setup();
    const t = await token(app);
    await claim(app, t, { dataset_version: R8, parcel_id: NARROW_ID });
    const lying = { v: 1, core: [[0, 0, 1]], keep: [], props: [] };
    const enter = await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: { dataset_version: R8, yard: lying } });
    expect(enter.statusCode).toBe(200);
    const yard = planYard(narrowGeo, yardRecipe);
    expect(enter.json().parcel.farm.yard).toEqual(yard);
    // A malformed reported yard is still malformed.
    expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: { dataset_version: R8, yard: { v: 2 } } })).statusCode).toBe(400);
    // V-1272: a 0.4.7 or older client reports no yard; its save keeps none (C-307: no yard, no refresh), even after a
    // spatial command, while its building and tilling are still held to the server yard.
    const t2 = await token(app);
    await claim(app, t2, { dataset_version: R8, parcel_id: BIG_ID });
    const plain = await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t2), payload: { dataset_version: R8 } });
    expect(plain.json().parcel.farm.yard).toBeUndefined();
    // SEN-C-793：开局开垦区里的一块碎石（在范围外的先按 OUTSIDE_LAND 拒绝）。
    const bigZone = landZoneOf(rules, {} as ParcelFarmState, bigGeo)!;
    const [bx, by] = planYard(bigGeo, yardRecipe).props.find(p => p[4] === 'stone' && inLandZone(bigZone, p[0], p[1]))!;
    const old = (commands: unknown[], v: number) => app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(t2), payload: { base_version: v, commands } });
    const onStone = await old([{ type: 'till', cell: `${bx},${by}` }], plain.json().parcel.farm_version);
    expect([onStone.statusCode, onStone.json().code]).toEqual([422, 'OBSTACLE']);
    const tilled = await old([{ type: 'till', cell: firstCell(bigGeo, freeCore(bigGeo)) }], plain.json().parcel.farm_version);
    expect(tilled.statusCode).toBe(200);
    expect(tilled.json().parcel.farm.yard).toBeUndefined();
    expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t2), payload: {} })).json().parcel.farm.yard).toBeUndefined();
    // Clearing goes by that yard: a stone by its cell and role, not a cell the yard has no prop on.
    const [sx, sy] = yard.props.find(p => p[4] === 'stone')!;
    const send = (commands: unknown[], v: number) => app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(t), payload: { base_version: v, commands } });
    let version = enter.json().parcel.farm_version;
    const wrong = await send([{ type: 'clear_obstacle', cell: `${sx},${sy}`, role: 'weed' }], version);
    expect([wrong.statusCode, wrong.json().code]).toEqual([422, 'OBSTACLE_MISMATCH']);
    const ok = await send([{ type: 'clear_obstacle', cell: `${sx},${sy}`, role: 'stone' }], version);
    expect(ok.statusCode).toBe(200);
    version = ok.json().parcel.farm_version;
    const free = firstCell(narrowGeo, freeCore(narrowGeo));
    expect((await send([{ type: 'clear_obstacle', cell: free, role: 'weed' }], version)).json().code).toBe('NO_OBSTACLE');
    await app.close();
  });

  it('C-354: clearing the yard needs the geometry (503 while the host is down and the parcel is not cached)', async () => {
    const { app, h, parcels } = await setup();
    const { token: t, player } = await guest(app);
    await parcels.claim(player, { community_id: 'sf', layer: 0, parcel_id: NARROW_ID, dataset_version: R8, center: { lng: -122.41, lat: 37.79 } }, emptyFarm(), T0);
    h.setDown(true);
    const [sx, sy] = planYard(narrowGeo, yardRecipe).props[0];
    const r = await app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(t), payload: { base_version: 0, commands: [{ type: 'clear_obstacle', cell: `${sx},${sy}` }] } });
    expect([r.statusCode, r.json().code]).toEqual([503, 'GEOMETRY_UNAVAILABLE']);
    // Entering still works while the host is down; the yard waits for the next entry.
    const enter = await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: { dataset_version: R8 } });
    expect(enter.statusCode).toBe(200);
    expect(enter.json().parcel.farm.yard).toBeUndefined();
    await app.close();
  });

  it('C-354 (Q-583): a claim left on the retired r4 is refused spatial commands (DATASET_RETIRED); the rest works, the save stays', async () => {
    const { app, h, parcels } = await setup();
    const { token: t, player } = await guest(app);
    await parcels.claim(player, { community_id: 'sf', layer: 0, parcel_id: NARROW_ID, dataset_version: R4, center: { lng: -122.41, lat: 37.79 } },
      { ...emptyFarm(), tilled: ['10,10'] }, T0);
    // An old package enters without a dataset: the claim stays on r4.
    const enter = await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: {} });
    expect(enter.json().parcel.dataset_version).toBe(R4);
    let version = enter.json().parcel.farm_version;
    const send = (commands: unknown[]) => app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(t), payload: { base_version: version, commands } });
    for (const c of [{ type: 'till', cell: '10,10' }, { type: 'place_house', x: 10, y: 10 }, { type: 'clear_obstacle', cell: '10,10', role: 'weed' }]) {
      const r = await send([c]);
      expect([r.statusCode, r.json().code, r.json().index]).toEqual([422, 'DATASET_RETIRED', 0]);
      expect(r.json().parcel.farm_version).toBe(version);
    }
    // Sowing the soil tilled before (the welcome gift's carrot seeds) works as before, the save otherwise untouched.
    const sow = await send([{ type: 'sow', cell: '10,10', crop: 'crop_carrot' }]);
    expect(sow.statusCode).toBe(200);
    expect(sow.json().parcel.farm.tilled).toEqual(['10,10']);
    expect(Object.keys(sow.json().parcel.farm.crops)).toEqual(['10,10']);
    version = sow.json().parcel.farm_version;
    expect((await send([{ type: 'till', cell: '11,10' }])).json().code).toBe('DATASET_RETIRED');
    // r4 has no geometry host: nothing was asked of it.
    expect(h.calls.some(u => u.includes('r4'))).toBe(false);
    await app.close();
  });

  it('C-354: routes with geometry but no yard recipe do not start', async () => {
    const h = hosted({});
    const geometry = new ParcelGeometrySource(h.datasets, { fetch: h.fetch, log: () => {} });
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => T0, contentVersion: CV });
    await expect(buildApp({
      store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'), regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'),
      pepper: 'test-pepper', now: () => T0, realtimeEnabled: false, guestWrites: true,
      parcels: { store: new MemoryParcelStore(async () => null), rules, reselect: false, geometry, guestWrites: true },
    })).rejects.toThrow(/yardRecipe/);
  });

  it('rebases to a newer dataset only when the parcel is in it', async () => {
    const r8 = hosted({ [NARROW_ID]: farmBytes(NARROW) });
    // r6 → r8: the parcel claimed on r6 (no r6 host needed here: rebase only asks the newer dataset).
    const datasets: ParcelDatasets = { sources: new Map([...r8.datasets.sources, [R6, { base_url: 'https://data.test/r6/', client_manifest_sha256: sha('r6') }]]), legacy: new Set([R4]) };
    const geometry = new ParcelGeometrySource(datasets, { fetch: r8.fetch, log: () => {} });
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => T0, contentVersion: CV });
    const parcels = new MemoryParcelStore(id => store.displayNameOf(id));
    const app = await buildApp({
      store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'), regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'),
      pepper: 'test-pepper', now: () => T0, realtimeEnabled: false, guestWrites: true,
      parcels: { store: parcels, rules, reselect: false, geometry, yardRecipe, guestWrites: true },
    });
    const enter = async (t: string) => (await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(t), payload: { dataset_version: R8 } })).json().parcel;
    const inR8 = await guest(app), gone = await guest(app);
    // Claimed earlier on r6 (written straight into the store: r6's host is not served here).
    await parcels.claim(inR8.player, { community_id: 'sf', layer: 0, parcel_id: NARROW_ID, dataset_version: R6, center: { lng: -122.41, lat: 37.79 } }, emptyFarm(), T0);
    await parcels.claim(gone.player, { community_id: 'sf', layer: 0, parcel_id: 'p-0000042', dataset_version: R6, center: { lng: -122.41, lat: 37.79 } }, emptyFarm(), T0);
    expect((await enter(inR8.token)).dataset_version).toBe(R8);
    expect((await enter(gone.token)).dataset_version).toBe(R6);
    expect(r8.calls.filter(u => u.includes('/farms/'))).toEqual([`https://data.test/r8/farms/${NARROW_ID}.json`]);
    await app.close();
  });
});
