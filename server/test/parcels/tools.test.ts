/**
 * SEN-C-830（C-748 最终版第 8 节 R20 工具表、第 6 节“浇水另扣体力……大水壶减半、洒水器 ¼、水泵水管不扣”；做法见 docs/plans/C-830.md，
 * 拍板 Q-1346）：洒水器、水泵水管、喂料桶、金铃项圈拿到手后的效果；工具只做一次、制造经验只给一次按首次制作记录判断（V-2898 第 2 条）。
 * 客户端用同一份 processing_cases.json（tests/dynamic_farm/test_processing.gd）和 test_tools.gd。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { farmCommandEvents } from '../../src/analytics/events.js';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { energyCost, feedEnergy, maxEnergy } from '../../src/parcels/energy.js';
import { applyFarmCommands, emptyFarm, grant, welcome, type BuildingState, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { sellBonusPercent, sellPrice } from '../../src/parcels/kitchen.js';
import { crafted, craftRefusal } from '../../src/parcels/processing.js';
import { hasPump, loadParcelRules, pailUses, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';
import type { SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
/** Placing several buildings needs more land than a new parcel has (land is SEN-C-776's, not this card's). */
const roomy: ParcelRules = { ...rules, land: undefined };
const T0 = Date.UTC(2026, 11, 14, 4);
const DAY = 86_400_000;
const raw = () => JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));
const xpAt = (id: SkillId, level: number) => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];

function run(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules): ParcelFarmState {
  const out = applyFarmCommands(r, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail)}`);
  return out.state;
}
const tryRun = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);
const energy = (s: ParcelFarmState) => s.energy!.value;

/** 一个老玩家（新手期早过了）：农场 level 级，技能按 skills 的等级，背包 bag。 */
function veteran(level: number, skills: Partial<Record<SkillId, number>> = {}, bag: Record<string, number> = {}): ParcelFarmState {
  const s = grant(rules, welcome(rules, emptyFarm(), T0 - 8 * DAY)!, T0 - 8 * DAY)!.state;
  return { ...s, level, bag: { ...s.bag, ...bag },
    skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] } };
}
/** 盖好一口井，种下 n 格干着的胡萝卜（1,1 起一排）。 */
function sownField(s: ParcelFarmState, n: number): ParcelFarmState {
  s = run(s, [{ type: 'place_building', building: 'well', x: 30, y: 30, rotation: 0 }], T0, roomy);
  const cells = Array.from({ length: n }, (_, i) => `${1 + i},1`);
  return { ...s, tilled: [...s.tilled, ...cells],
    crops: { ...s.crops, ...Object.fromEntries(cells.map(c => [c, { crop: 'crop_carrot', planted_at: T0, ripe_at: Number.MAX_SAFE_INTEGER, watered_at: null }])) } };
}
const waters = (from: number, n: number): FarmCommand[] => Array.from({ length: n }, (_, i) => ({ type: 'water', cell: `${from + i},1` }));
const well = (s: ParcelFarmState): number => s.buildings.find(b => b.type === 'well')!.id;
const draw = (s: ParcelFarmState): FarmCommand => ({ type: 'draw_water', building: well(s) });
/** 一座鸡舍，开局的那只母鸡住着（SEN-C-816：棚盖下是空的，从背包放进去）。 */
function coopFarm(bag: Record<string, number>): ParcelFarmState {
  let s = veteran(4, { ranching: 3 }, { wood: 99, stone: 99 });
  s = { ...s, blueprints_claimed: { ...s.blueprints_claimed, coop: T0 }, bag_animals: { coop: rules.buildings.coop.livestock!.animals.slice(0, 1) } };
  s = run(s, [{ type: 'place_building', building: 'coop', x: 4, y: 4, rotation: 0 }], T0, roomy);
  s = run(s, [{ type: 'place_animal', building: coop(s).id }], T0, roomy);
  return { ...s, bag: { ...s.bag, ...bag } };
}
const coop = (s: ParcelFarmState): BuildingState => s.buildings.find(b => b.type === 'coop')!;

describe('SEN-C-830 the rule table (C-748 final §6, §8 R20; the new numbers are listed in docs/plans/C-830.md)', () => {
  it('the sprinkler fills a pail for 12, waters a 3×3 a press; the pump; the feed bucket 3 meals an Energy; the collar Milk +15 %', () => {
    expect(rules.watering.sprinkler).toEqual({ item: 'sprinkler', uses: 12 });
    expect(rules.watering.pump).toEqual({ item: 'water_pump' });
    expect(rules.processing!.tools!.water).toEqual([{ item: 'sprinkler', cells: 9 }]);
    expect(rules.processing!.feeding).toEqual({ item: 'feed_bucket', portions: 3 });
    expect(rules.processing!.sell_bonus).toEqual([{ item: 'gold_bell_collar', goods: ['milk'], percent: 15 }]);
    // The tools are the workbench's (SEN-C-777) and their items the same ids.
    const c = rules.processing!.crafts!;
    expect([c.sprinkler.min_level, c.sprinkler.crafting, c.water_pump.min_level, c.water_pump.crafting, c.feed_bucket.crafting,
      c.gold_bell_collar.crafting]).toEqual([8, 4, 11, 7, 1, 10]);
    // Per watered cell: no tool 2/3, the big can half (2/6), the sprinkler ¼ (2/12), the pump none (§6).
    const per = (bag: Record<string, number>) => hasPump(rules, bag) ? 0 : rules.energy.costs.draw_water / pailUses(rules, bag);
    expect([per({}), per({ big_can: 1 }), per({ sprinkler: 1 }), per({ big_can: 1, sprinkler: 1 }), per({ water_pump: 1 })])
      .toEqual([2 / 3, 2 / 6, 2 / 12, 2 / 12, 0]);
  });

  it('malformed tool rules are refused at start-up', () => {
    const bad = (edit: (r: any) => void) => { const r = raw(); edit(r); return () => parseParcelRules(r); };
    expect(bad(() => {})).not.toThrow();
    expect(bad(r => { r.watering.sprinkler = { item: 'sprinkler', uses: 2 }; })).toThrow(/watering.sprinkler/);
    expect(bad(r => { r.watering.sprinkler = { item: 'Sprinkler', uses: 12 }; })).toThrow(/watering.sprinkler/);
    expect(bad(r => { r.watering.pump = { item: 7 }; })).toThrow(/watering.pump/);
    expect(bad(r => { r.processing.tools.water = [{ item: 'sprinkler', cells: 10 }]; })).toThrow(/tools.water/);
    expect(bad(r => { r.processing.feeding = { item: 'feed_bucket', portions: 1 }; })).toThrow(/feeding/);
    expect(bad(r => { r.processing.sell_bonus = [{ item: 'gold_bell_collar', goods: ['not_sold'], percent: 15 }]; })).toThrow(/sell_bonus/);
    expect(bad(r => { r.processing.sell_bonus = [{ item: 'gold_bell_collar', goods: ['milk'], percent: 0 }]; })).toThrow(/sell_bonus/);
    expect(bad(r => { r.processing.sell_bonus = {}; })).toThrow(/sell_bonus/);
    // Without them the tools do nothing (an older rule table).
    const plain = (() => { const r = raw(); delete r.watering.sprinkler; delete r.watering.pump; delete r.processing.feeding;
      delete r.processing.sell_bonus; return parseParcelRules(r); })();
    expect([pailUses(plain, { sprinkler: 1 }), hasPump(plain, { water_pump: 1 }), feedEnergy(plain, 20, { feed_bucket: 1 }),
      sellPrice(plain, 'milk', { gold_bell_collar: 1 })]).toEqual([3, false, 20, 45]);
  });
});

describe('SEN-C-830 the sprinkler (R20 “一组盖住种地的格子”, §6 ¼ Energy a cell)', () => {
  it('a pail drawn for 2 Energy waters 12 cells; the 13th finds it empty', () => {
    let s = sownField(veteran(8, {}, { sprinkler: 1 }), 13);
    const full = maxEnergy(rules, s);
    s = run(s, [draw(s)]);
    expect([s.pail_water, energy(s)]).toEqual([12, full - 2]);
    // One press of the client: the tapped cell and the dry ones of its 3×3, each its own water command in one batch.
    s = run(s, waters(1, 9));
    s = run(s, waters(10, 3));
    expect([s.pail_water, energy(s), Object.values(s.crops).filter(c => c.watered_at === T0).length]).toEqual([0, full - 2, 12]);
    expect(tryRun(s, waters(13, 1))).toMatchObject({ ok: false, code: 'PAIL_EMPTY' });
  });

  it('with the big can too, the larger pail counts; without either, 3', () => {
    expect([pailUses(rules, {}), pailUses(rules, { big_can: 1 }), pailUses(rules, { sprinkler: 1 }), pailUses(rules, { sprinkler: 1, big_can: 1 })])
      .toEqual([3, 6, 12, 12]);
    const f = sownField(veteran(8, {}, {}), 1);
    const s = run(f, [draw(f)]);
    expect(s.pail_water).toBe(3);
  });
});

describe('SEN-C-830 the water pump (§6 “水泵水管不扣”)', () => {
  it('watering uses no pail water: an empty pail still waters, no trip to the well, no Energy', () => {
    let s = sownField(veteran(11, {}, { water_pump: 1, sprinkler: 1 }), 20);
    expect(s.pail_water).toBe(0);
    s = run(s, waters(1, 20));
    expect([s.pail_water, energy(s), Object.values(s.crops).every(c => c.watered_at === T0)]).toEqual([0, maxEnergy(rules, s), true]);
    // Drawing is pointless with the pump: refused as full, so no Energy is spent on it.
    expect(tryRun(s, [draw(s)])).toMatchObject({ ok: false, code: 'PAIL_FULL' });
    // Still a pail to water with (it never leaves the bag; a save without one is refused as before).
    const { pail: _, ...bag } = s.bag;
    expect(tryRun({ ...sownField(veteran(11), 1), bag }, waters(1, 1))).toMatchObject({ ok: false, code: 'NO_PAIL' });
  });
});

describe('SEN-C-830 the feed bucket (R20 “一次喂同一棚的 3 只”; one press still fills the trough, SEN-C-775)', () => {
  it('every 3 meals cost one meal\'s Energy, rounded up', () => {
    expect([1, 2, 3, 4, 20].map(n => feedEnergy(rules, n, { feed_bucket: 1 }))).toEqual([1, 1, 1, 2, 7]);
    expect([1, 20].map(n => feedEnergy(rules, n, {}))).toEqual([1, 20]);
    expect(energyCost(rules, { type: 'feed', building: 2, count: 20 }, { feed_bucket: 1 })).toBe(7);
    expect(energyCost(rules, { type: 'feed', building: 2, count: 20 })).toBe(20);
  });

  it('filling a hen\'s trough (20 meals): 20 Energy without, 7 with; the meals and the feed are the same', () => {
    const base = coopFarm({ crop_carrot: 20 });
    const fill: FarmCommand[] = [{ type: 'feed', building: coop(base).id, count: 20 }];
    const without = run(base, fill);
    const withIt = run(coopFarm({ crop_carrot: 20, feed_bucket: 1 }), fill);
    const full = maxEnergy(rules, base);
    expect([energy(without), energy(withIt)]).toEqual([full - 20, full - 7]);
    expect(withIt.drops.filter(d => d.building === coop(withIt).id)).toHaveLength(20);
    expect([without.bag.crop_carrot, withIt.bag.crop_carrot]).toEqual([undefined, undefined]);
    // Short of Energy, the bucket's price is what is asked.
    const low = { ...coopFarm({ crop_carrot: 20, feed_bucket: 1 }), energy: { value: 6, at: T0, rested_on: null } } as ParcelFarmState;
    expect(tryRun(low, fill)).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 7, have: 6 } });
  });
});

describe('SEN-C-830 the gold bell collar (R20 “牛奶售价 +15%”)', () => {
  it('Milk sells for 52 instead of 45 (rounded) while the collar is in the bag; other goods and price floors are as before', () => {
    expect([sellPrice(rules, 'milk', {}), sellPrice(rules, 'milk', { gold_bell_collar: 1 }), sellPrice(rules, 'egg', { gold_bell_collar: 1 }),
      sellPrice(rules, 'milk')]).toEqual([45, 52, 20, 45]);
    expect([sellBonusPercent(rules, 'milk', { gold_bell_collar: 1 }), sellBonusPercent(rules, 'milk', {})]).toEqual([15, 0]);
    const s = { ...veteran(8), coins: 0, bag: { milk: 10, egg: 2, gold_bell_collar: 1 } };
    const sold = run(s, [{ type: 'sell', item: 'milk', count: 10 }, { type: 'sell', item: 'egg', count: 2 }]);
    expect(sold.coins).toBe(520 + 40);
    const plain = run({ ...s, bag: { milk: 10 } }, [{ type: 'sell', item: 'milk', count: 10 }]);
    expect(plain.coins).toBe(450);    // The analytics' market_sell coins are what was paid (the bag after the batch still holds the collar).
    const sale = (bag?: Record<string, number>) => farmCommandEvents(rules, [{ type: 'sell', item: 'milk', count: 10 }], { kind: 'applied' }, 'c', bag)
      .find(e => e.event === 'market_sell')!.props.coins;
    expect([sale(sold.bag), sale(plain.bag), sale()]).toEqual([520, 450, 450]);
  });
});

describe('SEN-C-830 a tool is made once, by the first-make record (V-2898 point 2)', () => {
  const bench = (s: ParcelFarmState): ParcelFarmState => ({ ...s, buildings: [...s.buildings,
    { id: 9, type: 'workbench', model: rules.buildings.workbench.model, x: 40, y: 40, width: 2, depth: 2, rotation: 0, built_at: T0 - DAY }] });
  const b = (s: ParcelFarmState) => s.buildings.find(x => x.id === 9)!;
  const sickleMats = { stone: 4, crop_wheat: 10, wood: 8 };

  it('made and gone from the bag, a sickle cannot be made again, nor pay its Crafting a second time', () => {
    let s = bench(veteran(4, { crafting: 1 }, { ...sickleMats, ...sickleMats }));
    s = run(s, [{ type: 'craft', building: 9, craft: 'sickle', count: 1 }]);
    const xp = s.skills!.xp.crafting;
    expect([s.bag.sickle, s.skills!.firsts.includes('craft:sickle'), xp]).toEqual([1, true, 30 + rules.skills!.first_xp]);
    // Some later card lets a tool leave the bag: it stays made.
    const { sickle: _held, ...rest } = s.bag;
    const gone = { ...s, bag: rest };
    expect(crafted(rules, gone, 'sickle')).toBe(true);
    expect(craftRefusal(rules, gone, b(gone), 'sickle', 1)).toEqual({ code: 'ALREADY_OWNED', detail: { item: 'sickle' } });
    expect(tryRun(gone, [{ type: 'craft', building: 9, craft: 'sickle', count: 1 }])).toMatchObject({ ok: false, code: 'ALREADY_OWNED' });
  });

  it('a save from before (the tool in the bag, no record) counts as made; a craft without nth (bait) is made again and again', () => {
    const old = bench(veteran(4, { crafting: 1 }, { ...sickleMats, sickle: 1, crop_pea: 4 }));
    expect(craftRefusal(rules, old, b(old), 'sickle', 1)).toEqual({ code: 'ALREADY_OWNED', detail: { item: 'sickle' } });
    const baited = run(old, [{ type: 'craft', building: 9, craft: 'bait_pea', count: 1 }, { type: 'craft', building: 9, craft: 'bait_pea', count: 1 }]);
    expect(baited.bag.bait_pea).toBe(2);
  });

  it('fish traps: the 2nd wants the 1st made (not held), each made once; the record survives a trap gone from the bag', () => {
    let s = bench(veteran(7, { crafting: 6 }, { stone: 99, wood: 99 }));
    expect(craftRefusal(rules, s, b(s), 'fish_trap_2', 1)).toEqual({ code: 'NEED_PREVIOUS', detail: { item: 'fish_trap', have: 0, need: 1 } });
    s = run(s, [{ type: 'craft', building: 9, craft: 'fish_trap', count: 1 }]);
    const lost = { ...s, bag: { ...s.bag } };
    delete lost.bag.fish_trap;
    expect(craftRefusal(rules, lost, b(lost), 'fish_trap', 1)?.code).toBe('ALREADY_OWNED');
    expect(craftRefusal(rules, lost, b(lost), 'fish_trap_2', 1)).toBeNull();
    expect(craftRefusal(rules, lost, b(lost), 'fish_trap_3', 1)).toEqual({ code: 'NEED_PREVIOUS', detail: { item: 'fish_trap', have: 1, need: 2 } });
    s = run(lost, [{ type: 'craft', building: 9, craft: 'fish_trap_2', count: 1 }, { type: 'craft', building: 9, craft: 'fish_trap_3', count: 1 }]);
    expect([s.bag.fish_trap, ['fish_trap', 'fish_trap_2', 'fish_trap_3'].every(id => s.skills!.firsts.includes(`craft:${id}`))]).toEqual([2, true]);
    expect(craftRefusal(rules, s, b(s), 'fish_trap_3', 1)?.code).toBe('ALREADY_OWNED');
  });

  it('SEN-C-846: the pearl rod is made once at Crafting 12 (350 experience once); gone from the bag it stays made', () => {
    const low = bench(veteran(8, { crafting: 11 }, { wood: 20, pearl: 4 }));
    expect(craftRefusal(rules, low, b(low), 'rod_pearl', 1)?.code).toBe('SKILL_LOW');
    const start = bench(veteran(8, { crafting: 12 }, { wood: 40, pearl: 8 }));
    const s = run(start, [{ type: 'craft', building: 9, craft: 'rod_pearl', count: 1 }]);
    expect([s.bag.rod_pearl, s.bag.pearl, s.bag.wood, s.skills!.firsts.includes('craft:rod_pearl')]).toEqual([1, 4, 20, true]);
    expect((s.skills!.xp.crafting ?? 0) - (start.skills!.xp.crafting ?? 0)).toBe(350 + rules.skills!.first_xp);
    expect(tryRun(s, [{ type: 'craft', building: 9, craft: 'rod_pearl', count: 1 }])).toMatchObject({ ok: false, code: 'ALREADY_OWNED' });
    const gone = { ...s, bag: { ...s.bag } };
    delete gone.bag.rod_pearl;
    expect(craftRefusal(rules, gone, b(gone), 'rod_pearl', 1)).toEqual({ code: 'ALREADY_OWNED', detail: { item: 'rod_pearl' } });
  });
});

describe('SEN-C-830 the client runs the same tool cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'tool_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(20));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, bag: r.state.bag, coins: r.state.coins, energy: r.state.energy!.value, pail_water: r.state.pail_water,
        crops: r.state.crops, drops: r.state.drops.length, skills: r.state.skills ?? null }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});
