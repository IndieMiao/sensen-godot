/**
 * C-290（SEN-C-285 G13，所有者 SEN-C-285#5 第 3 题“要给”）：清院子杂物掉材料。杂草 → 野草药，灌木（枝条）和树 → 木材，
 * 碎石 → 石头；体力和个数在 dynamic_farm.json 的 economy.clear_drops。旧客户端不报种类：照旧 2 体力、不掉东西。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { energyCost } from '../../src/parcels/energy.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 11, 1, 20);
/** A welcomed farm at 100 Energy (no regeneration within T0). */
const welcomed = (): ParcelFarmState => ({ ...welcome(rules, emptyFarm(), T0)!, energy: { value: 100, at: T0, rested_on: null } });
const clear = (cell: string, role?: string): FarmCommand => (role === undefined ? { type: 'clear_obstacle', cell } : { type: 'clear_obstacle', cell, role });
function run(state: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState {
  const out = applyFarmCommands(rules, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
}

describe('C-290 clearing yard obstacles gives materials', () => {
  it('defaults: weed 2 Energy → 1 herb, bush 2 → 1 Timber, tree 3 → 2 Timber, stone 2 → 1 Stone', () => {
    expect(rules.economy.clear_drops).toEqual({
      weed: { item: 'wild_herb', amount: 1, energy: 2, max_objects: 512 },
      bush: { item: 'wood', amount: 1, energy: 2, max_objects: 174 },
      tree: { item: 'wood', amount: 2, energy: 3, max_objects: 72 },
      stone: { item: 'stone', amount: 1, energy: 2, max_objects: 266 },
    });
    // The same items and rates as the outer gathering of C-236 (a tree 3 Energy for 2 Timber, a rock 2 for 1 Stone, a flower 2 for 1 herb).
    const src = rules.economy.gather.sources;
    expect([src.tree.item, src.tree.amount, src.tree.energy]).toEqual(['wood', 2, 3]);
    expect([src.rock.item, src.rock.amount, src.rock.energy]).toEqual(['stone', 1, 2]);
    expect([src.flower.item, src.flower.amount, src.flower.energy]).toEqual(['wild_herb', 1, 2]);
  });

  it('each role pays its own Energy and puts its drop in the bag', () => {
    const s = welcomed();
    const before = s.energy!.value;
    const bag = { ...s.bag };
    const out = run(s, [clear('2,2', 'weed'), clear('3,3', 'bush'), clear('4,4', 'tree'), clear('5,5', 'stone')]);
    expect(out.energy!.value).toBe(before - 2 - 2 - 3 - 2);
    expect(out.bag.wild_herb ?? 0).toBe((bag.wild_herb ?? 0) + 1);
    expect(out.bag.wood ?? 0).toBe((bag.wood ?? 0) + 3);
    expect(out.bag.stone ?? 0).toBe((bag.stone ?? 0) + 1);
    expect(out.cleared).toEqual(['2,2', '3,3', '4,4', '5,5']);
    expect(out.cleared_drops).toEqual({ weed: 1, bush: 1, tree: 1, stone: 1 });
    expect(energyCost(rules, clear('4,4', 'tree'))).toBe(3);
    expect(energyCost(rules, clear('4,4', 'weed'))).toBe(2);
  });

  it('an old client (no role) still clears for energy.costs.clear_obstacle and gets nothing; its save gains no field', () => {
    const s = welcomed();
    const out = run(s, [clear('2,2')]);
    expect(out.energy!.value).toBe(s.energy!.value - rules.energy.costs.clear_obstacle);
    expect(out.bag).toEqual(s.bag);
    expect(out.cleared_drops).toBeUndefined();
    expect(energyCost(rules, clear('2,2'))).toBe(2);
  });

  it('refuses an unknown role, and a cell cleared before, without changing the save', () => {
    const s = welcomed();
    expect(applyFarmCommands(rules, s, [clear('2,2', 'boulder')], T0)).toMatchObject({ ok: false, code: 'UNKNOWN_OBSTACLE', detail: { role: 'boulder' } });
    const once = run(s, [clear('2,2', 'tree')]);
    expect(applyFarmCommands(rules, once, [clear('2,2', 'tree')], T0)).toMatchObject({ ok: false, code: 'ALREADY_CLEARED' });
    expect(s).toEqual(welcomed());
  });

  it('a short farm is refused NO_ENERGY with the role’s price and gets nothing', () => {
    const s = { ...welcomed(), energy: { value: 2, at: T0, rested_on: null } };
    expect(applyFarmCommands(rules, s, [clear('2,2', 'tree')], T0)).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 3, have: 2 } });
    expect(run(s, [clear('2,2', 'stone')]).bag.stone).toBe((s.bag.stone ?? 0) + 1);
  });

  it('a role gives at most max_objects drops a farm; past it the obstacle still clears for nothing', () => {
    const s = { ...welcomed(), cleared_drops: { tree: 72 } };
    const out = run(s, [clear('2,2', 'tree')]);
    expect(out.cleared).toContain('2,2');
    expect(out.bag.wood ?? 0).toBe(s.bag.wood ?? 0);
    expect(out.cleared_drops).toEqual({ tree: 72 });
    expect(out.energy!.value).toBe(s.energy!.value - 3);
  });

  it('parses the role: absent or a short id; anything else is a malformed request', () => {
    expect(parseFarmCommands([{ type: 'clear_obstacle', cell: '1,2' }])).toEqual([{ type: 'clear_obstacle', cell: '1,2' }]);
    expect(parseFarmCommands([{ type: 'clear_obstacle', cell: '1,2', role: 'tree', extra: 1 }])).toEqual([{ type: 'clear_obstacle', cell: '1,2', role: 'tree' }]);
    for (const role of [3, '', 'Tree', 'x'.repeat(65), null]) expect(parseFarmCommands([{ type: 'clear_obstacle', cell: '1,2', role }])).toBeNull();
  });

  it('old saves read without the field; malformed counts are dropped', () => {
    expect(withEconomy(welcomed()).cleared_drops).toBeUndefined();
    const read = withEconomy({ ...welcomed(), cleared_drops: { tree: 2, weed: -1, bush: 1.5, stone: 'x' } as unknown as Record<string, number> });
    expect(read.cleared_drops).toEqual({ tree: 2 });
  });

  it('refuses malformed clear_drops at load time; without them clearing gives nothing', () => {
    const bad = (clear_drops: unknown) => () => parseParcelRules({ ...rules, economy: { ...rules.economy, clear_drops } });
    expect(bad([])).toThrow();
    expect(bad({ tree: { item: 'wood', amount: 0, energy: 3, max_objects: 72 } })).toThrow();
    expect(bad({ tree: { item: 'wood', amount: 2, energy: -1, max_objects: 72 } })).toThrow();
    expect(bad({ tree: { item: 'wood', amount: 2, energy: 3, max_objects: 0 } })).toThrow();
    expect(bad({ Tree: { item: 'wood', amount: 2, energy: 3, max_objects: 72 } })).toThrow();
    const { clear_drops: _drops, ...economy } = rules.economy;
    const plain = parseParcelRules({ ...rules, economy });
    const s = welcomed();
    expect(applyFarmCommands(plain, s, [clear('2,2', 'tree')], T0)).toMatchObject({ ok: false, code: 'UNKNOWN_OBSTACLE' });
    const out = applyFarmCommands(plain, s, [clear('2,2')], T0);
    expect(out.ok && out.state.bag).toEqual(s.bag);
  });
});

/**
 * 客户端和服务端同一套规则：tests/dynamic_farm/fixtures/clear_drop_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_parcel_farming.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-290 the client runs the same clearing cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'clear_drop_cases.json'), 'utf8'));
  it('has every role and the refusals', () => expect(shared.cases.length).toBeGreaterThanOrEqual(10));
  for (const c of shared.cases) {
    it(c.name, () => {
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: shared.parcel_id });
      expect(r.ok ? { ok: true, energy: r.state.energy, bag: r.state.bag, cleared_drops: r.state.cleared_drops ?? null }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
    });
  }
});
