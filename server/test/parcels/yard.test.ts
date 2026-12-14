/**
 * C-354：院子原有杂物由服务端自己摆（yard.ts），清杂物按它核对，停在已下线数据集（r4）上的地块拒绝空间命令（Q-583）。
 *   - dynamic_farm_yard.json 是客户端 499-art-recipe.json、499-art-inventory.json 的副本，逐项一致；
 *   - planYard 摆出来的满足 farm_core_obstacles.gd 的规则（与客户端逐件一致由 geometry_cases.json 和
 *     tests/dynamic_farm/test_server_geometry.gd 核对，geometry.test.ts 核对表是重算的结果）；
 *   - farm.ts：有几何时存档里客户端报的格局被换成服务端的，放建筑、开垦、清杂物都按它；r4 上空间命令 DATASET_RETIRED。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, SPATIAL_COMMANDS, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { CORE, decodeFarmGeometry, EXTENSION, flagsAt, PATH, RESERVE, type ParcelGeometry } from '../../src/parcels/geometry.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { FixedRandom, layOutYard, loadYardRecipe, parseYardRecipe, planYard, ROLES } from '../../src/parcels/yard.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const shippedRules = rules;
const recipe = loadYardRecipe(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const FIXTURES = path.join(ROOT, 'tests', 'dynamic_farm', 'fixtures');
const T0 = Date.UTC(2026, 11, 2, 4);
const json = (file: string) => JSON.parse(readFileSync(file, 'utf8'));
const geometryOf = (file: string): ParcelGeometry => {
  const raw = json(path.join(FIXTURES, file));
  return decodeFarmGeometry(raw, raw.dataset_version, raw.block_id)!;
};
const FARMS = ['r8/p-0078042.json', 'r8/p-0147008.json', 'yard/p-0178001.json', 'r4/p-3139010.json', 'r4/p-5402049.json'];
const BIG = geometryOf('yard/p-0178001.json');

describe('dynamic_farm_yard.json (C-354)', () => {
  it('is the client recipe core_obstacles and the inventory bounds / solid of its models', () => {
    const raw = json(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm_yard.json'));
    const client = json(path.join(ROOT, 'assets', 'dynamic_farm', '499-art-recipe.json'));
    const inventory = new Map((json(path.join(ROOT, 'assets', 'dynamic_farm', '499-art-inventory.json')).assets as any[]).map(a => [a.id, a]));
    expect(raw.core_obstacles).toEqual(client.core_obstacles);
    const ids = Object.values(client.core_obstacles.roles as Record<string, { ids: string[] }>).flatMap(r => r.ids);
    expect(Object.keys(raw.assets).sort()).toEqual([...new Set(ids)].sort());
    for (const id of ids)
      expect(raw.assets[id]).toEqual({ bounds_godot_m: inventory.get(id).bounds_godot_m, solid: Boolean(inventory.get(id).collision_proxy.solid) });
    expect(Object.keys(client.core_obstacles.roles).sort()).toEqual([...ROLES].sort());
  });

  it('refuses a malformed file (the server does not start)', () => {
    const raw = json(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm_yard.json'));
    const broken = (f: (d: any) => void) => () => { const d = structuredClone(raw); f(d); return parseYardRecipe(d); };
    expect(broken(() => {})).not.toThrow();
    expect(broken(d => { d.version = 2; })).toThrow(/version/);
    expect(broken(d => { d.core_obstacles.coverage = 2; })).toThrow(/core_obstacles/);
    expect(broken(d => { delete d.core_obstacles.roles.bush; })).toThrow(/bush/);
    expect(broken(d => { d.core_obstacles.roles.weed.share = 'half'; })).toThrow(/share/);
    expect(broken(d => { delete d.core_obstacles.roles.tree.scale; })).toThrow(/scale/);
    expect(broken(d => { delete d.assets.wild_pz_pine_03; })).toThrow(/wild_pz_pine_03/);
    expect(broken(d => { d.assets.wild_pz_rock_13.solid = 1; })).toThrow(/wild_pz_rock_13/);
  });
});

describe('planYard (C-354)', () => {
  it('xorshift32 seeded from the first 32 bits of the SHA-256, as farm_scenery.gd FixedRandom', () => {
    const r = new FixedRandom('22c4c854' + '0'.repeat(56));
    expect([r.next(), r.next(), r.next(), r.next()]).toEqual([3255608275, 2561406440, 616979075, 492823624]);
    const zero = new FixedRandom('00000000');
    expect([zero.next(), zero.next()]).toEqual([1085196063, 2447379481]);
    expect(new FixedRandom('ffffffff').unit()).toBeLessThan(1);
  });

  it('keeps to the client layout rules: core cells, off the arrivals, the wanted counts, open ground around what blocks', () => {
    for (const file of FARMS) {
      const g = geometryOf(file);
      const yard = planYard(g, recipe);
      expect(planYard(g, recipe)).toBe(yard);
      const target = Math.round(g.core_count * recipe.coverage);
      const counts: Record<string, number> = {};
      const owner = new Map<string, number>();
      yard.props.forEach(([x, y, size, , role], i) => {
        counts[role] = (counts[role] ?? 0) + 1;
        expect(size).toBe(role === 'tree' ? 2 : 1);
        for (let dy = 0; dy < size; dy++) for (let dx = 0; dx < size; dx++) {
          const cx = x + dx, cy = y + dy;
          expect(flagsAt(g, cx, cy) & CORE).toBe(CORE);
          for (const a of [g.spawn, g.entry]) expect(Math.max(Math.abs(cx - a[0]), Math.abs(cy - a[1]))).toBeGreaterThan(1);
          expect(owner.has(`${cx},${cy}`)).toBe(false);
          owner.set(`${cx},${cy}`, i);
        }
      });
      // Weeds, stones and bushes as many as wanted (these farms have room); trees take the remainder of the target.
      let assigned = 0;
      for (const role of ROLES.slice(0, -1)) {
        const want = Math.round(target * recipe.roles[role].share!);
        expect(counts[role] ?? 0, `${file} ${role}`).toBe(want);
        assigned += want;
      }
      expect(counts.tree ?? 0).toBeLessThanOrEqual(Math.max(0, target - assigned));
      // Every blocking prop has open ground all around it (no other blocking prop, nothing off the parcel), and a tree's
      // ring holds no other prop at all.
      for (const [x, y, size, solid, role] of yard.props) {
        if (!solid) continue;
        for (let dy = -1; dy <= size; dy++) for (let dx = -1; dx <= size; dx++) {
          if (dx >= 0 && dx < size && dy >= 0 && dy < size) continue;
          const n = `${x + dx},${y + dy}`;
          expect(flagsAt(g, x + dx, y + dy)).not.toBe(0);
          const other = owner.get(n);
          if (other !== undefined) expect(role === 'tree' ? true : yard.props[other][3], `${file} ${n} beside ${role}`).toBe(role === 'tree' ? false : 0);
        }
      }
    }
  });

  it('C-354#36: the cells the client\'s outer groves take (farm_walk.gd reserved) never change the layout', () => {
    // A parcel whose ground runs round a hole (not parcel ground): the core is the upper half of the ring, the extension
    // the lower half. Groves take a band across the lower half's bottom arm, cutting the ring there (the ground stays
    // joined, as try_box keeps it). The yard must come out prop for prop the same with and without those cells.
    const W = 24, H = 24, cells = new Uint8Array(W * H);
    const hole = (x: number, y: number) => x >= 8 && x <= 15 && y >= 8 && y <= 15;
    let core = 0;
    for (let y = 2; y <= 21; y++) for (let x = 2; x <= 21; x++) {
      if (hole(x, y)) continue;
      cells[y * W + x] = y <= 11 ? CORE : EXTENSION;
      if (y <= 11) core++;
    }
    // The walking reserve: every core cell and every ground cell within two of the core (farm_data.gd), and the arrivals.
    for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
      if (!cells[y * W + x]) continue;
      let near = false;
      for (let dy = -2; dy <= 2 && !near; dy++) for (let dx = -2; dx <= 2 && !near; dx++) near = flagsAt({ width: W, height: H, cells } as ParcelGeometry, x + dx, y + dy) === CORE;
      if (near || (x <= 4 && y >= 19)) cells[y * W + x] |= RESERVE;
    }
    const g = { dataset_version: 'test', parcel_id: 'p-ring', width: W, height: H, cells, spawn: [4, 4], entry: [3, 20], core_count: core,
      center: { lng: 0, lat: 0 } } as ParcelGeometry;
    const groves = new Set<number>();
    for (let y = 16; y <= 21; y++) for (let x = 11; x <= 12; x++) groves.add(y * W + x);
    for (const i of groves) expect(cells[i] & RESERVE).toBe(0);
    const plain = layOutYard(g, recipe);
    expect(plain.props.filter(p => p[3] === 1).length).toBeGreaterThan(3);
    expect(layOutYard(g, recipe, groves)).toEqual(plain);
    // (The check bites: cells taken right beside the core, which groves never take, do change it.)
    const beside = new Set<number>();
    for (let x = 2; x <= 21; x++) if (!hole(x, 12)) beside.add(12 * W + x);
    expect(layOutYard(g, recipe, beside)).not.toEqual(plain);
    // And on the real farms: every parcel cell next to the core (where a prop's ring can reach) is in the walking reserve,
    // which groves never take.
    for (const file of FARMS) {
      const f = geometryOf(file);
      for (let y = 0; y < f.height; y++) for (let x = 0; x < f.width; x++) {
        if (!(flagsAt(f, x, y) & CORE)) continue;
        for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
          const n = flagsAt(f, x + dx, y + dy);
          if (n) expect(n & RESERVE, `${file} ${x + dx},${y + dy}`).toBe(RESERVE);
        }
      }
    }
  });

  it('writes the save yard format: the core and the protected path as rows, props as [x, y, side, solid, role]', () => {
    const yard = planYard(BIG, recipe);
    let core = 0, keep = 0;
    for (const [y, x, n] of yard.core) for (let i = 0; i < n; i++) { expect(flagsAt(BIG, x + i, y) & CORE).toBe(CORE); core++; }
    for (const [y, x, n] of yard.keep) for (let i = 0; i < n; i++) { expect(flagsAt(BIG, x + i, y) & PATH).toBe(PATH); keep++; }
    expect(core).toBe(BIG.core_count);
    expect(keep).toBe([...BIG.cells].filter(f => f & PATH).length);
    expect(yard.v).toBe(1);
    // Another parcel id is another layout (the seed is the parcel id and the recipe version).
    expect(planYard({ ...BIG, parcel_id: 'p-0178002' }, recipe).props).not.toEqual(yard.props);
  });
});

describe('farm commands with the server yard (C-354)', () => {
  // SEN-C-793：这里只看院子杂物；开垦区的范围在 buildings_land.test.ts 里看，这里的规则不带 land（不限范围）。
  const rules = { ...shippedRules, land: undefined };
  const g = BIG;
  const yard = planYard(g, recipe);
  const ctx = { parcel_id: g.parcel_id, claimed_at: T0, geometry: g, yard };
  const farm = (extra: Partial<ParcelFarmState> = {}): ParcelFarmState => ({
    ...emptyFarm(), welcomed_at: T0, energy: { value: 200, at: T0, rested_on: null },
    bag: { hoe_starter: 1, blueprint_cottage: 1, crop_carrot: 2, seed_carrot: 1 }, ...extra,
  });
  const apply = (s: ParcelFarmState, commands: FarmCommand[], c: object = ctx) => applyFarmCommands(rules, s, commands, T0, c as typeof ctx);
  const byRole = (role: string) => yard.props.find(p => p[4] === role)!;
  const [sx, sy] = byRole('stone');
  const stone = `${sx},${sy}`;
  const [tx, ty] = byRole('tree');

  it('replaces the yard the client reported with the server one: an empty reported yard does not let a stone be tilled', () => {
    const lying = farm({ yard: { v: 1, core: [[0, 0, 1]], keep: [], props: [] } });
    expect(apply(lying, [{ type: 'till', cell: stone }])).toMatchObject({ ok: false, code: 'OBSTACLE', detail: { cells: [stone] } });
    const out = apply(lying, [{ type: 'clear_obstacle', cell: stone, role: 'stone' }]);
    if (!out.ok) throw new Error(out.code);
    expect(out.state.yard).toEqual(yard);
    expect(out.state.yard).not.toBe(yard);
  });

  it('V-1272: a save without a yard (0.4.7 and older clients) is checked against the server yard but keeps none, so it never refreshes', () => {
    const plain = farm({ regrow: { at: 0, from: 0 } });
    delete plain.yard;
    expect(apply(plain, [{ type: 'till', cell: stone }])).toMatchObject({ ok: false, code: 'OBSTACLE' });
    expect(apply(plain, [{ type: 'clear_obstacle', cell: stone, role: 'tree' }])).toMatchObject({ ok: false, code: 'OBSTACLE_MISMATCH' });
    const first = apply(plain, [{ type: 'clear_obstacle', cell: stone, role: 'stone' }]);
    if (!first.ok) throw new Error(first.code);
    expect(first.state.yard).toBeUndefined();
    // Three days of batches later (spatial or not), nothing has grown in the yard.
    let state = first.state;
    for (let day = 1; day <= 3; day++) {
      const out = applyFarmCommands(rules, state, day === 1 ? [{ type: 'till', cell: stone }] : [{ type: 'sell', item: 'crop_carrot', count: 1 }],
        T0 + day * 86_400_000, ctx);
      if (!out.ok) throw new Error(out.code);
      state = out.state;
    }
    expect(state.yard).toBeUndefined();
    expect(Object.keys(state.wild ?? {})).toHaveLength(0);
  });

  it('clears a prop by its anchor cell and its role: the drop by the server role, once', () => {
    const out = apply(farm(), [{ type: 'clear_obstacle', cell: `${tx},${ty}`, role: 'tree' }, { type: 'clear_obstacle', cell: stone, role: 'stone' }]);
    if (!out.ok) throw new Error(out.code);
    expect(out.state.cleared).toEqual([`${tx},${ty}`, stone]);
    expect(out.state.bag.wood).toBe(rules.economy.clear_drops!.tree.amount);
    expect(out.state.bag.stone).toBe(rules.economy.clear_drops!.stone.amount);
    expect(apply(out.state, [{ type: 'clear_obstacle', cell: stone, role: 'stone' }])).toMatchObject({ ok: false, code: 'ALREADY_CLEARED' });
    // Cleared, the stone's cell can be tilled.
    expect(apply(out.state, [{ type: 'till', cell: stone }]).ok).toBe(true);
  });

  it('refuses a cell that is no prop anchor (NO_OBSTACLE) and a role that is not the prop’s (OBSTACLE_MISMATCH)', () => {
    const free = (() => {
      const taken = new Set(yard.props.map(([x, y]) => `${x},${y}`));
      for (let y = 0; y < g.height; y++) for (let x = 0; x < g.width; x++) if ((flagsAt(g, x, y) & CORE) && !taken.has(`${x},${y}`)) return `${x},${y}`;
      throw new Error('no free cell');
    })();
    expect(apply(farm(), [{ type: 'clear_obstacle', cell: free, role: 'weed' }])).toMatchObject({ ok: false, code: 'NO_OBSTACLE', detail: { cell: free } });
    // A tree is named by its anchor (lower-left) cell only.
    expect(apply(farm(), [{ type: 'clear_obstacle', cell: `${tx + 1},${ty + 1}`, role: 'tree' }])).toMatchObject({ ok: false, code: 'NO_OBSTACLE' });
    expect(apply(farm(), [{ type: 'clear_obstacle', cell: stone, role: 'tree' }])).toMatchObject({ ok: false, code: 'OBSTACLE_MISMATCH', detail: { role: 'stone' } });
    // Nothing of a refused batch is kept, energy included.
    const out = apply(farm(), [{ type: 'clear_obstacle', cell: stone, role: 'stone' }, { type: 'clear_obstacle', cell: free }]);
    expect(out).toMatchObject({ ok: false, index: 1, code: 'NO_OBSTACLE' });
  });

  it('an old client that sends no role still clears a real prop, without a drop, as before', () => {
    const out = apply(farm(), [{ type: 'clear_obstacle', cell: stone }]);
    if (!out.ok) throw new Error(out.code);
    expect(out.state.cleared).toEqual([stone]);
    expect(out.state.bag.stone).toBeUndefined();
  });

  it('without geometry (a test or QA server without datasets) clearing stays as before', () => {
    expect(apply(farm(), [{ type: 'clear_obstacle', cell: '1,1', role: 'weed' }], { parcel_id: g.parcel_id }).ok).toBe(true);
  });

  it('geometry without its yard is a programming error, not an open check', () => {
    expect(() => apply(farm(), [{ type: 'till', cell: stone }], { parcel_id: g.parcel_id, geometry: g })).toThrow(/yard/);
  });

  describe('a claim left on the retired r4 (Q-583)', () => {
    const r4 = { parcel_id: g.parcel_id, claimed_at: T0, retired: true };
    it('refuses building, moving, tilling, gathering and clearing the yard with DATASET_RETIRED', () => {
      const spatial: FarmCommand[] = [
        { type: 'place_house', x: 10, y: 10 }, { type: 'place_building', building: 'cottage', x: 10, y: 10, rotation: 0 },
        { type: 'move_building', building: 1, x: 10, y: 10, rotation: 0 }, { type: 'till', cell: '10,10' },
        { type: 'gather', object: `${g.parcel_id}:${rules.economy.gather.recipe_version}:x:10,10:0`, at: [10, 10] },
        { type: 'clear_obstacle', cell: '10,10', role: 'weed' },
        // SEN-C-776：扩地按这块地的核心格算，也要几何。
        { type: 'expand_land' },
        // SEN-C-800：编辑模式的 Save 按这块地的几何核对挪过的建筑。
        { type: 'save_layout', moves: [{ building: 1, x: 10, y: 10, rotation: 0 }], demolish: [] },
      ];
      expect(new Set(spatial.map(c => c.type))).toEqual(new Set(SPATIAL_COMMANDS));
      for (const c of spatial) expect(apply(farm(), [c], r4), c.type).toMatchObject({ ok: false, index: 0, code: 'DATASET_RETIRED' });
      // The whole batch, at the spatial command.
      expect(apply(farm(), [{ type: 'sell', item: 'crop_carrot', count: 1 }, { type: 'till', cell: '10,10' }], r4))
        .toMatchObject({ ok: false, index: 1, code: 'DATASET_RETIRED' });
    });

    it('leaves the other commands and the save as they were', () => {
      const s = farm({ tilled: ['10,10'], yard: { v: 1, core: [[10, 10, 1]], keep: [], props: [[10, 10, 1, 0, 'weed']] } });
      const out = apply(s, [{ type: 'sell', item: 'crop_carrot', count: 1 }, { type: 'sow', cell: '10,10', crop: 'crop_carrot' }], r4);
      if (!out.ok) throw new Error(out.code);
      expect(out.state.coins).toBe(rules.economy.sell_prices.crop_carrot);
      expect(out.state.yard).toEqual(s.yard);
    });
  });
});
