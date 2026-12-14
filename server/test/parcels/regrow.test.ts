/**
 * C-307 资源自动刷新（SEN-C-215，数值 SEN-C-306 / docs/plans/C-306.md，所有者 SEN-Q-468“按默认值执行，加草丛单独上限 10%”）：
 * 每 8 小时按“地块 + 时段”结算，离线最多补 3 天，新地前 3 天不刷；空地最多被占 50%，保护通道和建筑、耕地四周不刷，
 * 树有总数上限，草丛不超过 10%；树苗分段长大、大树撒种、草丛蔓延；空耕地 72 小时退回；客户端同一套用例（regrow_cases.json）。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { energyCost } from '../../src/parcels/energy.js';
import { applyFarmCommands, buildingCells, emptyFarm, parseFarmCommands, rebaseFarm, settleFarm, welcome, withEconomy,
  type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { parseYard, periodOf, periodStart, spaced, yardOf, type YardMap, type YardProp, type YardRun } from '../../src/parcels/regrow.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { picked, regrowCases, type RegrowCase } from '../../tools/gen_regrow_cases.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const R = rules.regrow!;
const HOUR = 3_600_000;
const DAY = 24 * HOUR;
/** 2026-12-02 04:00 农场时间（UTC 12:00）。 */
const T0 = Date.UTC(2026, 11, 2, 12);
const PID = 'p-0132028';
const P0 = periodOf(rules, T0);
const tick = (p: number) => periodStart(rules, p) + 60_000;

/** w×h 的矩形核心区，通道是 x=mid 那一列左右各 1 格、从 y=0 到 y=keepTo。 */
function rect(w: number, h: number, props: YardProp[] = [], keepTo = -1): YardMap {
  const core: YardRun[] = Array.from({ length: h }, (_, y) => [y, 0, w]);
  const mid = Math.floor(w / 2);
  const keep: YardRun[] = keepTo < 0 ? [] : Array.from({ length: keepTo + 1 }, (_, y) => [y, mid - 1, 3]);
  return { v: 1, core, keep, props };
}
const farm = (yard?: YardMap, extra: Partial<ParcelFarmState> = {}): ParcelFarmState =>
  ({ ...welcome(rules, emptyFarm(), T0 - 30 * DAY)!, energy: { value: 200, at: T0, rested_on: null }, ...(yard ? { yard } : {}), ...extra });
/** 结算到 now（认领在 claimed，默认很久以前）；返回新存档。 */
function settle(s: ParcelFarmState, now: number, claimed = T0 - 100 * DAY): ParcelFarmState {
  const f = withEconomy(s);
  settleFarm(rules, f, now, PID, claimed);
  return f;
}
/** 从 T0 开始（第一次结算只记下时段），一个时段一个时段地结算到第 n 个时段。 */
function days(s: ParcelFarmState, periods: number, claimed?: number): ParcelFarmState {
  let f = settle(s, T0, claimed);
  for (let p = P0 + 1; p <= P0 + periods; p++) f = settle(f, tick(p), claimed);
  return f;
}
const kinds = (s: ParcelFarmState) => Object.values(s.wild ?? {}).reduce<Record<string, number>>((m, w) => ({ ...m, [w.k]: (m[w.k] ?? 0) + 1 }), {});
const run = (s: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, s, commands, now, { parcel_id: PID, claimed_at: T0 - 100 * DAY });

describe('C-307 the approved numbers (C-306 table, Q-468)', () => {
  it('every 8 hours, 9 catch-ups, 72 h for new land and empty tilled soil, 50%, 8 a refresh, outer 4 cells, trees core/80 ≥ 4, grass 10%', () => {
    expect([R.every_hours, R.catch_up, R.claim_grace_hours, R.tilled_revert_hours]).toEqual([8, 9, 72, 72]);
    expect([R.max_share, R.max_new, R.edge_cells, R.trees_per_cells, R.trees_min]).toEqual([0.5, 8, 4, 80, 4]);
    expect(R.spawn).toEqual(['weed', 'grass', 'sapling', 'stone', 'twig']);
    expect(R.kinds).toEqual({
      weed: { chance: 0.008, clear: 'weed' },
      grass: { chance: 0.002, clear: 'weed', spread: 0.1, max_share: 0.1 },
      sapling: { chance: 0.001, clear: 'bush', tree: true, grow: 'tree_small', after: 6 },
      stone: { chance: 0.005, clear: 'stone', edge_only: true, solid: true },
      twig: { chance: 0.005, clear: 'bush', edge_only: true, solid: true },
      tree_small: { clear: 'bush', tree: true, solid: true, grow: 'tree_big', after: 9 },
      tree_big: { clear: 'tree', tree: true, solid: true, seed: 0.1, seed_radius: 2, seed_kind: 'sapling' },
    });
  });

  it('periods start at 04:00, 12:00 and 20:00 farm time (UTC−8), the clock that turns the day', () => {
    const farmTime = (h: number) => Date.UTC(2026, 11, 2, h + 8);
    expect(periodStart(rules, periodOf(rules, farmTime(4)))).toBe(farmTime(4));
    expect(periodOf(rules, farmTime(12)) - periodOf(rules, farmTime(4))).toBe(1);
    expect(periodOf(rules, farmTime(20)) - periodOf(rules, farmTime(12))).toBe(1);
    expect(periodOf(rules, farmTime(11) + 59 * 60_000)).toBe(periodOf(rules, farmTime(4)));
    expect(periodOf(rules, farmTime(28)) - periodOf(rules, farmTime(4))).toBe(3);
  });

  it('refuses malformed regrow rules at load time; without regrow nothing spawns and tilled soil stays', () => {
    const bad = (regrow: unknown) => () => parseParcelRules({ ...rules, regrow });
    expect(bad({ ...R, every_hours: 5 })).toThrow();
    expect(bad({ ...R, max_share: 1.5 })).toThrow();
    expect(bad({ ...R, spawn: ['weed', 'weed'] })).toThrow();
    expect(bad({ ...R, spawn: ['tree_big'] })).toThrow();
    expect(bad({ ...R, kinds: { ...R.kinds, sapling: { ...R.kinds.sapling, grow: 'nothing' } } })).toThrow();
    expect(bad({ ...R, kinds: { ...R.kinds, tree_big: { ...R.kinds.tree_big, grow: 'sapling', after: 3 } } })).toThrow();
    expect(bad({ ...R, kinds: { ...R.kinds, weed: { chance: 0.995, clear: 'weed' } } })).toThrow();
    const { regrow: _r, ...plain } = rules;
    const off = parseParcelRules(structuredClone(plain));
    const f = withEconomy(farm(rect(30, 20), { tilled: ['1,1'] }));
    expect(settleFarm(off, f, T0 + 30 * DAY, PID)).toBe(false);
    expect(f.wild).toBeUndefined();
    expect(f.tilled).toEqual(['1,1']);
  });
});

describe('C-307 timing: 8-hour refreshes, catch-up, new land', () => {
  const yard = rect(40, 20);

  it('the first settlement only notes the period (no back-fill at launch); then one refresh a period', () => {
    const first = settle(farm(yard), T0 + 5 * 60_000);
    expect(first.regrow).toEqual({ at: P0, from: P0 + 1 });
    expect(first.wild).toBeUndefined();
    expect(settle(first, T0 + 7 * HOUR)).toEqual(first);   // same period: nothing more
    const next = settle(first, tick(P0 + 1));
    expect(next.regrow!.at).toBe(P0 + 1);
    const n = Object.keys(next.wild ?? {}).length;
    expect(n).toBeGreaterThan(0);
    expect(n).toBeLessThanOrEqual(R.max_new);
  });

  it('a long absence catches up at most 9 refreshes (3 days)', () => {
    const first = settle(farm(yard), T0);
    const away = settle(first, tick(P0 + 30));
    // The same as settling only the last 9 periods one by one.
    let one: ParcelFarmState = { ...structuredClone(first), regrow: { at: P0 + 21, from: P0 + 1 } };
    for (let p = P0 + 22; p <= P0 + 30; p++) one = settle(one, tick(p));
    expect(away.wild).toEqual(one.wild);
    expect(Object.keys(away.wild!).length).toBeLessThanOrEqual(9 * R.max_new);
  });

  it('new land: nothing spawns in periods starting within 72 hours of the claim', () => {
    const claimed = T0 + 30 * 60_000;
    const s = days(farm(yard), 12, claimed);
    expect(s.regrow!.from).toBe(P0 + 10);   // T0 + 72 h + 30 min falls in P0 + 9; P0 + 10 is the first to start after it
    const before = days(farm(yard), 9, claimed);
    expect(before.wild).toBeUndefined();
    expect(Object.keys(s.wild ?? {}).length).toBeGreaterThan(0);
    expect(Object.values(s.wild!).every(w => w.at >= P0 + 10)).toBe(true);
  });

  it('a server clock going back changes nothing', () => {
    const s = days(farm(yard), 6);
    expect(settle(s, T0)).toEqual(s);
  });
});

describe('C-307 where things spawn and the caps', () => {
  it('only free core cells: never on the path, buildings, tilled soil or a cell next to them, nor on an uncleared yard prop', () => {
    const props: YardProp[] = [[3, 15, 1, 0, 'weed'], [30, 4, 2, 1, 'tree'], [8, 8, 1, 1, 'stone']];
    const yard = rect(40, 24, props, 12);
    let s = run(farm(yard), [{ type: 'place_house', x: 25, y: 14 }, { type: 'till', cell: '5,5' }, { type: 'till', cell: '6,5' },
      { type: 'sow', cell: '5,5', crop: 'crop_carrot' }]);
    if (!s.ok) throw new Error(s.code);
    let f = s.state;
    for (let p = P0 + 1; p <= P0 + 120; p++) f = settle(f, tick(p));
    const y = yardOf(yard, R.edge_cells);
    const houses = buildingCells(f);
    const near = (cell: string, set: Set<string> | string[]) => {
      const [x, yy] = cell.split(',').map(Number);
      const has = (c: string) => (set instanceof Set ? set.has(c) : set.includes(c));
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) if (has(`${x + dx},${yy + dy}`)) return true;
      return false;
    };
    const wild = Object.keys(f.wild!);
    expect(wild.length).toBeGreaterThan(100);
    for (const cell of wild) {
      expect(y.core.has(cell)).toBe(true);
      expect(y.keep.has(cell)).toBe(false);
      expect(near(cell, houses)).toBe(false);
      expect(near(cell, f.tilled)).toBe(false);
      expect(['3,15', '30,4', '31,4', '30,5', '31,5', '8,8']).not.toContain(cell);
    }
    // Stones and twigs only within 4 cells of the core's edge.
    for (const [cell, w] of Object.entries(f.wild!)) if (R.kinds[w.k].edge_only) expect(y.band.has(cell)).toBe(true);
    // Not all of the yard's inside is the outer band, so the band rule does something.
    expect([...y.core].some(c => !y.band.has(c))).toBe(true);
  });

  it('at most 8 new a refresh; never more than half the refreshable cells, the yard props counted in', () => {
    const props: YardProp[] = Array.from({ length: 40 }, (_, i) => [2 + (i % 10) * 3, 2 + Math.floor(i / 10) * 3, 1, 0, 'weed'] as YardProp);
    const yard = rect(36, 16, props);
    let f = settle(farm(yard), T0);
    const elig = yardOf(yard, R.edge_cells).core.size;
    for (let p = P0 + 1; p <= P0 + 150; p++) {
      const before = Object.keys(f.wild ?? {}).length;
      f = settle(f, tick(p));
      const after = Object.keys(f.wild ?? {}).length;
      expect(after - before).toBeLessThanOrEqual(R.max_new);
      expect(after + props.length).toBeLessThanOrEqual(Math.floor(elig * R.max_share));
    }
    // An idle small yard fills to the cap within the month and stops there.
    expect(Object.keys(f.wild!).length + props.length).toBeGreaterThanOrEqual(Math.floor(elig * R.max_share) - R.max_new);
  });

  it('trees (saplings, small, big and the yard’s own trees) stay under max(4, core / 80); grass under 10% of refreshable cells', () => {
    const yard = rect(60, 40, [[10, 10, 2, 1, 'tree'], [40, 30, 2, 1, 'tree']]);
    const f = days(farm(yard), 200);
    const k = kinds(f);
    const trees = (k.sapling ?? 0) + (k.tree_small ?? 0) + (k.tree_big ?? 0);
    expect(trees + 2).toBeLessThanOrEqual(Math.max(R.trees_min, Math.floor(2400 / R.trees_per_cells)));
    expect(k.tree_big).toBeGreaterThan(0);
    expect(k.grass).toBeGreaterThan(0);
    expect(k.grass).toBeLessThanOrEqual(Math.floor(2400 * 0.1));
    // Without the grass cap (Q-468 option C) grass would take more.
    const loose = parseParcelRules({ ...structuredClone(rules), regrow: { ...structuredClone(R), kinds: { ...structuredClone(R.kinds),
      grass: { chance: 0.002, clear: 'weed', spread: 0.1 } } } });
    let g = withEconomy(farm(yard));
    settleFarm(loose, g, T0, PID, T0 - 100 * DAY);
    for (let p = P0 + 1; p <= P0 + 200; p++) settleFarm(loose, g = structuredClone(g), tick(p), PID);
    expect(kinds(g).grass).toBeGreaterThan(k.grass);
  });

  it('blocking things (stones, twigs, trees and saplings that grow into them) keep a walkable ring: every cell stays reachable', () => {
    const props: YardProp[] = [[5, 5, 1, 1, 'stone'], [12, 3, 1, 1, 'bush'], [20, 10, 2, 1, 'tree'], [7, 14, 1, 0, 'weed']];
    const yard = rect(30, 18, props, 8);
    const f = days(farm(yard), 240);
    const y = yardOf(yard, R.edge_cells);
    const blocked = new Set<string>();
    for (const p of y.props) if (p.solid) for (const c of p.cells) blocked.add(c);
    const solids = Object.entries(f.wild!).filter(([, w]) => spaced(R, w.k)).map(([c]) => c);
    expect(solids.length).toBeGreaterThan(5);
    for (const cell of solids) {
      const [x, yy] = cell.split(',').map(Number);
      for (let dy = -1; dy <= 1; dy++)
        for (let dx = -1; dx <= 1; dx++) {
          if (!dx && !dy) continue;
          const n = `${x + dx},${yy + dy}`;
          expect(y.core.has(n)).toBe(true);
          expect(blocked.has(n)).toBe(false);
          expect(f.wild![n] && spaced(R, f.wild![n].k)).toBeFalsy();
        }
    }
    for (const [c, w] of Object.entries(f.wild!)) if (R.kinds[w.k].solid) blocked.add(c);
    const open = [...y.core].filter(c => !blocked.has(c));
    const seen = new Set([open[0]]);
    const queue = [open[0]];
    while (queue.length) {
      const [x, yy] = queue.shift()!.split(',').map(Number);
      for (const [dx, dy] of [[1, 0], [-1, 0], [0, 1], [0, -1]]) {
        const n = `${x + dx},${yy + dy}`;
        if (y.core.has(n) && !blocked.has(n) && !seen.has(n)) { seen.add(n); queue.push(n); }
      }
    }
    expect(seen.size).toBe(open.length);
  });
});

describe('C-307 growth, seeding and spreading', () => {
  it('a sapling becomes a small tree after 6 refreshes (48 h) and a big tree 9 later (72 h); a building beside it holds it back', () => {
    const s = settle(farm(rect(30, 20)), T0);
    s.wild = { '10,10': { k: 'sapling', at: P0 } };
    let f = s;
    for (let p = P0 + 1; p <= P0 + 5; p++) f = settle(f, tick(p));
    expect(f.wild!['10,10']).toEqual({ k: 'sapling', at: P0 });
    f = settle(f, tick(P0 + 6));
    expect(f.wild!['10,10']).toEqual({ k: 'tree_small', at: P0 + 6 });
    for (let p = P0 + 7; p <= P0 + 14; p++) f = settle(f, tick(p));
    expect(f.wild!['10,10'].k).toBe('tree_small');
    f = settle(f, tick(P0 + 15));
    expect(f.wild!['10,10']).toEqual({ k: 'tree_big', at: P0 + 15 });
    // A cottage put down right beside the sapling: it stays a sapling (a solid tree there could cut the yard), until it goes.
    const held = settle(farm(rect(30, 20)), T0);
    held.wild = { '10,10': { k: 'sapling', at: P0 } };
    const built = run(held, [{ type: 'place_house', x: 11, y: 11 }], T0 + 60_000);
    if (!built.ok) throw new Error(built.code);
    let h = built.state;
    for (let p = P0 + 1; p <= P0 + 8; p++) h = settle(h, tick(p));
    expect(h.wild!['10,10'].k).toBe('sapling');
  });

  it('a big tree sows saplings within 2 cells; grass spreads to a side neighbour', () => {
    const s = settle(farm(rect(40, 30)), T0);
    s.wild = { '20,15': { k: 'tree_big', at: P0 }, '5,25': { k: 'grass', at: P0 } };
    const f = days(s, 0);
    let g = f;
    let sown = 0, spread = 0;
    for (let p = P0 + 1; p <= P0 + 60; p++) {
      g = settle(g, tick(p));
      for (const [cell, w] of Object.entries(g.wild!)) {
        const [x, y] = cell.split(',').map(Number);
        if (w.k === 'sapling' && w.at === p && Math.abs(x - 20) <= 2 && Math.abs(y - 15) <= 2) sown++;
        if (w.k === 'grass' && w.at === p) spread++;
      }
    }
    expect(sown).toBeGreaterThan(0);
    expect(spread).toBeGreaterThan(0);
  });
});

describe('C-307 empty tilled soil goes back after 72 hours', () => {
  it('counts from tilling, harvest; sowing stops it; a dry sown crop never goes back; old tilled soil counts from the first settlement', () => {
    const legacy = farm(undefined, { tilled: ['1,1', '2,1', '3,1'],
      crops: { '3,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: Number.MAX_SAFE_INTEGER, watered_at: null } } });
    let f = settle(legacy, T0 + 10 * 60_000);
    expect(f.idle).toEqual({ '1,1': T0 + 10 * 60_000, '2,1': T0 + 10 * 60_000 });
    const sown = run(f, [{ type: 'sow', cell: '2,1', crop: 'crop_carrot' }], T0 + HOUR);
    if (!sown.ok) throw new Error(sown.code);
    f = sown.state;
    expect(f.idle).toEqual({ '1,1': T0 + 10 * 60_000 });
    for (let p = P0 + 1; p <= P0 + 9; p++) f = settle(f, tick(p));
    expect(f.tilled).toEqual(['1,1', '2,1', '3,1']);   // 72 h less 10 minutes at the 9th refresh
    f = settle(f, tick(P0 + 10));
    expect(f.tilled).toEqual(['2,1', '3,1']);
    expect(f.idle).toEqual({});
    // Tilled again: a fresh 72 hours from tilling.
    const again = run(f, [{ type: 'till', cell: '1,1' }], tick(P0 + 10));
    if (!again.ok) throw new Error(again.code);
    expect(again.state.idle).toEqual({ '1,1': tick(P0 + 10) });
  });

  it('flattening tilled soil (C-292) drops its empty-since time', () => {
    const f = settle(farm(undefined, { tilled: ['1,1'] }), T0);
    expect(f.idle).toEqual({ '1,1': T0 });
    const out = run(f, [{ type: 'flatten', cell: '1,1' }], T0 + HOUR);
    if (!out.ok) throw new Error(out.code);
    expect(out.state.tilled).toEqual([]);
    expect(out.state.idle).toEqual({});
  });

  it('a harvest starts the count again from that moment', () => {
    let f = settle(farm(undefined, { tilled: ['1,1'], crops: { '1,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: T0 + 1000, watered_at: T0 } } }), T0);
    const out = run(f, [{ type: 'harvest', cell: '1,1' }], T0 + 2 * DAY);
    if (!out.ok) throw new Error(out.code);
    f = out.state;
    expect(f.idle).toEqual({ '1,1': T0 + 2 * DAY });
    f = settle(f, T0 + 5 * DAY - 60_000);
    expect(f.tilled).toEqual(['1,1']);
    f = settle(f, T0 + 5 * DAY + 8 * HOUR);
    expect(f.tilled).toEqual([]);
  });
});

describe('C-307 clearing what refreshed: clear_wild', () => {
  const grown = (): ParcelFarmState => {
    const s = settle(farm(rect(30, 20)), T0);
    s.wild = { '2,2': { k: 'weed', at: P0 }, '4,4': { k: 'grass', at: P0 }, '6,6': { k: 'sapling', at: P0 }, '8,8': { k: 'tree_small', at: P0 },
      '10,10': { k: 'tree_big', at: P0 }, '12,2': { k: 'stone', at: P0 }, '14,2': { k: 'twig', at: P0 } };
    return s;
  };
  const clear = (cell: string, kind: string): FarmCommand => ({ type: 'clear_wild', cell, kind });

  it('Energy and drops by the C-290 role: weed and grass → herb, sapling, small tree and twig → 1 Timber, big tree 3 → 2 Timber, stone → Stone', () => {
    // Foraging and Mining already at their caps, so no level gift (SEN-C-797) joins the drops counted here.
    const s = { ...grown(), skills: { xp: { foraging: 1_000_000, mining: 1_000_000 }, firsts: [] } };
    const out = run(s, ['2,2:weed', '4,4:grass', '6,6:sapling', '8,8:tree_small', '10,10:tree_big', '12,2:stone', '14,2:twig']
      .map(x => clear(x.split(':')[0], x.split(':')[1])), T0 + 60_000);
    if (!out.ok) throw new Error(out.code);
    expect(out.state.energy!.value).toBe(200 - (2 + 2 + 2 + 2 + 3 + 2 + 2));
    expect(out.state.bag.wild_herb ?? 0).toBe((s.bag.wild_herb ?? 0) + 2);
    expect(out.state.bag.wood ?? 0).toBe((s.bag.wood ?? 0) + 1 + 1 + 2 + 1);
    expect(out.state.bag.stone ?? 0).toBe((s.bag.stone ?? 0) + 1);
    expect(out.state.wild).toEqual({});
    // Not the yard's one-off clearing: no cleared cells, no C-290 counts used up.
    expect(out.state.cleared).toEqual(s.cleared);
    expect(out.state.cleared_drops).toBeUndefined();
    expect(energyCost(rules, clear('10,10', 'tree_big'))).toBe(3);
    expect(energyCost(rules, clear('6,6', 'sapling'))).toBe(2);
  });

  it('refusals leave the save alone: nothing there, grown since the client looked, short of Energy; tilling or building on it', () => {
    const s = grown();
    expect(run(s, [clear('1,1', 'weed')], T0 + 60_000)).toMatchObject({ ok: false, code: 'NO_WILD' });
    expect(run(s, [clear('6,6', 'weed')], T0 + 60_000)).toMatchObject({ ok: false, code: 'WILD_CHANGED', detail: { kind: 'sapling' } });
    expect(run({ ...s, energy: { value: 2, at: T0 + 60_000, rested_on: null } }, [clear('10,10', 'tree_big')], T0 + 60_000))
      .toMatchObject({ ok: false, code: 'NO_ENERGY' });
    expect(run(s, [{ type: 'till', cell: '2,2' }], T0 + 60_000)).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
    expect(run(s, [{ type: 'place_house', x: 2, y: 1 }], T0 + 60_000)).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
  });

  it('the command shape: a canonical cell and a kind id', () => {
    expect(parseFarmCommands([{ type: 'clear_wild', cell: '3,4', kind: 'tree_big' }])).toEqual([{ type: 'clear_wild', cell: '3,4', kind: 'tree_big' }]);
    expect(parseFarmCommands([{ type: 'clear_wild', cell: '03,4', kind: 'weed' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'clear_wild', cell: '3,4' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'clear_wild', cell: '3,4', kind: 'Weed!' }])).toBeNull();
  });
});

describe('C-307 the yard map and old saves', () => {
  it('parseYard keeps the shape and refuses anything else', () => {
    const y = rect(4, 3, [[1, 1, 2, 1, 'tree']], 1);
    expect(parseYard(JSON.parse(JSON.stringify(y)))).toEqual(y);
    expect(parseYard({ ...y, v: 2 })).toBeNull();
    expect(parseYard({ ...y, core: [] })).toBeNull();
    expect(parseYard({ ...y, core: [[0, 1023, 2]] })).toBeNull();
    expect(parseYard({ ...y, props: [[1, 1, 5, 1, 'tree']] })).toBeNull();
    expect(parseYard({ ...y, props: [[1, 1, 1, 2, 'tree']] })).toBeNull();
    expect(parseYard({ ...y, core: [[0, 0, 8193]] })).toBeNull();
  });

  it('a save without the fields reads as it was; malformed entries are dropped; a rebase empties the yard, wild and idle', () => {
    const old = farm();
    expect(withEconomy(old)).toEqual(old);
    const odd = withEconomy({ ...old, wild: { '1,1': { k: 'weed', at: 3 }, 'x': { k: 'weed', at: 1 }, '2,2': { k: 'Weed', at: 1 } },
      regrow: { at: 'x' }, idle: { '1,1': 'soon', '2,2': 5 } } as unknown as ParcelFarmState);
    expect(odd.wild).toEqual({ '1,1': { k: 'weed', at: 3 } });
    expect(odd.regrow).toBeUndefined();
    expect(odd.idle).toEqual({ '2,2': 5 });
    const s = days(farm(rect(30, 20)), 20);
    expect(Object.keys(s.wild!).length).toBeGreaterThan(0);
    const moved = rebaseFarm(rules, s, tick(P0 + 20));
    expect(moved.yard).toBeUndefined();
    expect(moved.wild).toBeUndefined();
    expect(moved.idle).toBeUndefined();
    expect(moved.regrow).toEqual(s.regrow);
  });

  it('things left on cells no longer free (a new yard map, an old client’s building) are dropped at the next settlement', () => {
    const s = days(farm(rect(30, 20)), 20);
    const smaller = { ...s, yard: rect(10, 10) };
    const f = settle(smaller, tick(P0 + 20));
    expect(Object.keys(f.wild!).every(c => yardOf(smaller.yard, R.edge_cells).core.has(c))).toBe(true);
  });
});

describe('C-307 the client runs the same cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'regrow_cases.json'), 'utf8'));

  it('the fixture is what the server computes now (regenerate with tools/gen_regrow_cases.ts)', () => {
    expect(shared.cases).toEqual(JSON.parse(JSON.stringify(regrowCases())));
  });

  for (const c of shared.cases as RegrowCase[])
    it(c.name, () => {
      let s = c.state;
      for (const [i, step] of c.steps.entries()) {
        const out = applyFarmCommands(rules, s, step.commands, step.now, { parcel_id: c.parcel_id, ...(c.claimed_at === null ? {} : { claimed_at: c.claimed_at }) });
        expect([i, out.ok, out.ok ? undefined : out.code]).toEqual([i, step.ok, step.code]);
        if (out.ok) s = out.state;
        if (step.expect) expect(picked(s)).toEqual(step.expect);
      }
    });
});
