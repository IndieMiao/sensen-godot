/**
 * SEN-C-777 动态农场第 4 批（C-748 最终版第 8、11 节；所有者 SEN-Q-1201 选 A）：加工建筑和配方（R18、R19）、工作台（R20）、铜锭铁锭（R21）、
 * 加工排队上限（R22）、离线照做和自动喂料器（R37）。客户端用同一份 processing_cases.json（tests/dynamic_farm/test_processing.gd）。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, rebaseFarm, welcome, withEconomy, type BuildingState, type FarmCommand,
  type ParcelFarmState } from '../../src/parcels/farm.js';
import { energyCost } from '../../src/parcels/energy.js';
import { farmFor, saveFor } from '../../src/parcels/plots.js';
import { goodsReady, nextReadyAt, processRoom, queueEnd, recipeXp, trapPool } from '../../src/parcels/processing.js';
import { keyedRoll } from '../../src/parcels/rolls.js';
import { loadParcelRules, pailUses, parseParcelRules } from '../../src/parcels/rules.js';
import type { SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const p = rules.processing!;
const T0 = Date.UTC(2026, 11, 14, 4);
const MIN = 60_000;
const HOUR = 3_600_000;
const raw = () => JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));
const xpAt = (id: SkillId, level: number) => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const shop = (id: number, type: string, extra: Partial<BuildingState> = {}): BuildingState => ({ id, type, model: rules.buildings[type].model,
  x: id * 4, y: 0, width: rules.buildings[type].width, depth: rules.buildings[type].depth, rotation: 0, built_at: T0 - HOUR, ...extra });
const at = (level: number, skills: Partial<Record<SkillId, number>>, bag: Record<string, number> = {}): ParcelFarmState => ({
  ...welcome(rules, emptyFarm(), T0 - HOUR)!, level, coins: 5000, bag: { ...bag }, buildings: [shop(2, 'mill'), shop(3, 'oven'), shop(4, 'workbench')],
  skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] } });
function run(state: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState {
  const out = applyFarmCommands(rules, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail)}`);
  return out.state;
}
const mill = (s: ParcelFarmState) => s.buildings.find(b => b.type === 'mill')!;

describe('dynamic_farm.json batch 4 (SEN-C-777)', () => {
  it('R18, R27: seven processing buildings and the workbench, their blueprints, first prices and skills (C-748 final §8, §9 chart)', () => {
    const table: [string, number, number, number, number, number, string][] = [
      // type, blueprint level, coins, wood, stone, cells, skill
      ['mill', 3, 400, 10, 6, 9, 'cooking'], ['workbench', 4, 0, 10, 4, 4, 'crafting'], ['oven', 5, 1200, 20, 15, 9, 'cooking'],
      ['jam_pot', 7, 1500, 12, 12, 9, 'cooking'], ['dairy', 8, 3000, 30, 20, 9, 'cooking'], ['loom', 9, 4000, 30, 30, 9, 'crafting'],
      ['tea_house', 11, 5000, 30, 40, 9, 'cooking'], ['press', 12, 6000, 40, 40, 9, 'cooking'],
    ];
    for (const [type, level, coins, wood, stone, cells, skill] of table) {
      const b = rules.buildings[type];
      expect([rules.economy.blueprints[type], b.coins ?? 0, b.materials, b.width * b.depth, p.buildings[type]], type)
        .toEqual([{ min_level: level }, coins, { wood, stone }, cells, skill]);
    }
    expect(Object.keys(p.buildings)).toHaveLength(8);
    expect(p.crafts_at).toBe('workbench');
  });

  it('R18, R19: 37 recipes at the final plan\'s table: inputs, minutes, price and skill level', () => {
    // recipe: building, inputs, minutes, price, level (C-748 final §8 "全部配方").
    const table: Record<string, [string, Record<string, number>, number, number, number]> = {
      wheat_flour: ['mill', { crop_wheat: 3 }, 3, 12, 1], corn_flour: ['mill', { crop_corn: 3 }, 5, 18, 2], beet_sugar: ['mill', { crop_beet: 2 }, 6, 20, 2],
      potato_starch: ['mill', { crop_potato: 3 }, 15, 24, 3], flour_sack: ['mill', { crop_wheat: 12 }, 60, 55, 4], tofu: ['mill', { crop_soybean: 3 }, 45, 24, 5],
      sweet_potato_flour: ['mill', { crop_sweet_potato: 2 }, 30, 30, 6], beeswax_candle: ['workbench', { honey: 1 }, 45, 66, 10],
      hash_browns: ['oven', { crop_potato: 3 }, 15, 24, 3], bread: ['oven', { egg: 1, wheat_flour: 1 }, 20, 40, 4],
      corn_tortilla: ['oven', { egg: 1, corn_flour: 1 }, 15, 46, 5], pumpkin_pie: ['oven', { egg: 1, crop_pumpkin: 1, wheat_flour: 1 }, 45, 71, 6],
      sweet_potato_pie: ['oven', { egg: 1, crop_sweet_potato: 2, wheat_flour: 1 }, 120, 87, 7], apple_pie: ['oven', { fruit_apple: 2, egg: 1, wheat_flour: 1 }, 60, 83, 12],
      golden_pumpkin_pie: ['oven', { egg: 1, crop_golden_pumpkin: 1, wheat_flour: 1 }, 120, 395, 12], honey_cake: ['oven', { egg: 1, honey: 1, wheat_flour: 1 }, 90, 113, 13],
      ketchup: ['jam_pot', { crop_tomato: 3, beet_sugar: 1 }, 30, 49, 6], strawberry_jam: ['jam_pot', { crop_strawberry: 3, beet_sugar: 1 }, 60, 63, 8],
      lemon_jam: ['jam_pot', { fruit_lemon: 3, beet_sugar: 1 }, 120, 85, 9], raisins: ['jam_pot', { crop_grape: 4 }, 480, 146, 10],
      kimchi: ['jam_pot', { crop_cabbage: 2, crop_chili: 1 }, 120, 65, 11], salted_duck_egg: ['jam_pot', { duck_egg: 3 }, 240, 199, 12],
      guacamole: ['jam_pot', { fruit_avocado: 2, crop_onion: 1 }, 240, 154, 15], pickled_artichoke: ['jam_pot', { crop_artichoke: 2 }, 240, 104, 16],
      butter: ['dairy', { milk: 1 }, 30, 57, 8], cheese: ['dairy', { milk: 2 }, 120, 129, 9], goat_cheese: ['dairy', { goat_milk: 2 }, 240, 269, 17],
      yarn: ['loom', { wool: 2 }, 60, 81, 4], cotton_cloth: ['loom', { crop_cotton: 3 }, 120, 50, 5], sweater: ['loom', { cotton_cloth: 1, yarn: 1 }, 360, 234, 8],
      cotton_thread: ['loom', { crop_cotton: 2 }, 60, 28, 11], alpaca_blanket: ['loom', { alpaca_wool: 2, yarn: 1 }, 480, 440, 15],
      lemon_tea: ['tea_house', { fruit_lemon: 1, crop_tea: 1 }, 60, 35, 13], tea_cake: ['tea_house', { crop_tea: 3 }, 240, 86, 13],
      juice: ['press', { crop_melon: 1, crop_pineapple: 1 }, 60, 72, 14], apple_juice: ['press', { fruit_apple: 3 }, 120, 80, 14],
      sunflower_oil: ['press', { crop_sunflower: 3 }, 180, 71, 14],
    };
    expect(Object.keys(p.recipes).sort()).toEqual(Object.keys(table).sort());
    for (const [id, [building, items, minutes, price, level]] of Object.entries(table)) {
      expect([p.recipes[id], rules.economy.sell_prices[id]], id).toEqual([{ building, items, seconds: minutes * 60, level }, price]);
    }
    // C-777#9: raisins 146, one number shared with SEN-C-779's grape trellis.
    expect(rules.economy.sell_prices.raisins).toBe(146);
    // Every farm level's processed good is made somewhere (R7); the salad is the kitchen's dish (any quality, levelItemIds).
    for (const l of rules.farm_levels) for (const item of Object.keys(l.items))
      if (!/^(crop_|fruit_|fish|@|wood|stone|egg|milk|wool|honey|duck_egg|goat_milk|alpaca_wool)/.test(item))
        expect(Object.hasOwn(p.recipes, item) || item === 'dish_lettuce_salad', `Lv${l.level} ${item}`).toBe(true);
  });

  it('R5: processing costs no Energy and gives 2 a piece plus 1 a 30 minutes of machine time', () => {
    expect(p.xp).toEqual({ base: 2, per_seconds: 1800 });
    expect([recipeXp(p, p.recipes.wheat_flour), recipeXp(p, p.recipes.tofu), recipeXp(p, p.recipes.flour_sack), recipeXp(p, p.recipes.raisins)])
      .toEqual([2, 3, 4, 18]);
    for (const c of [{ type: 'process', building: 2, recipe: 'wheat_flour', count: 1 }, { type: 'collect_goods', building: 2 },
      { type: 'craft', building: 4, craft: 'sickle', count: 1 }, { type: 'buy_farm_upgrade', upgrade: 'queue' }] as FarmCommand[])
      expect(energyCost(rules, c), c.type).toBe(0);
  });

  it('R20, R21, R22, R37: the workbench\'s tools, fish traps and bait; ingots at Jasmine\'s; the two upgrades at Scott\'s', () => {
    const c = p.crafts!;
    expect(c.sickle).toEqual({ items: { stone: 4, crop_wheat: 10, wood: 8 }, min_level: 4, crafting: 1, xp: 30, nth: 1 });
    expect([c.fish_trap.nth, c.fish_trap_2.item, c.fish_trap_2.nth, c.fish_trap_3.min_level, c.fish_trap_3.crafting]).toEqual([1, 'fish_trap', 2, 7, 6]);
    expect(c.bait_pea).toEqual({ items: { crop_pea: 2 }, min_level: 4, crafting: 1, xp: 2 });
    // SEN-C-780 (R41): and the three made again and again from rare materials (rare.test.ts).
    expect(Object.keys(c)).toHaveLength(18);
    expect([rules.economy.buy_prices.copper_ingot, rules.economy.buy_prices.iron_ingot]).toEqual([60, 120]);
    // The tools' reach (the client splits a press into this many harvest / sow commands) and the big watering can's 6.
    expect(p.tools).toEqual({ harvest: [{ item: 'sickle', cells: 3 }, { item: 'sickle_2', cells: 4 }, { item: 'copper_sickle', cells: 5 },
      { item: 'gold_sickle', cells: 9 }], sow: [{ item: 'seed_bag', cells: 3 }], water: [{ item: 'sprinkler', cells: 9 }] });
    expect([rules.watering.big, pailUses(rules, {}), pailUses(rules, { big_can: 1 })]).toEqual([{ item: 'big_can', uses: 6 }, 3, 6]);
    expect(p.queue_hours).toBe(10);
    expect(p.upgrades).toEqual({
      queue: { hours: 16, coins: 3000, items: { wood: 20, stone: 20 }, min_level: 10, skills: { cooking: 11 } },
      feeder: { hours: 16, coins: 2000, items: { wood: 20, stone: 10 }, min_level: 7, skills: { ranching: 9 } },
    });
  });

  it('malformed processing rules are refused at start-up', () => {
    const bad = (edit: (r: any) => void) => { const r = raw(); edit(r); return () => parseParcelRules(r); };
    expect(bad(() => {})).not.toThrow();
    expect(bad(r => { r.processing.buildings.smelter = 'cooking'; })).toThrow(/smelter/);
    expect(bad(r => { r.processing.buildings.coop = 'cooking'; })).toThrow(/coop/);
    expect(bad(r => { r.processing.buildings.mill = 'mining'; })).toThrow(/mill/);
    expect(bad(r => { r.processing.recipes.bread.building = 'coop'; })).toThrow(/bread/);
    expect(bad(r => { r.processing.recipes.bread.seconds = 0; })).toThrow(/bread/);
    expect(bad(r => { r.processing.recipes.bread.items = {}; })).toThrow(/bread/);
    expect(bad(r => { r.processing.recipes.yarn.items = { yarn: 1 }; })).toThrow(/yarn/);
    expect(bad(r => { r.processing.queue_hours = 0; })).toThrow(/processing/);
    expect(bad(r => { r.processing.crafts_at = 'coop'; })).toThrow(/crafts_at/);
    expect(bad(r => { r.processing.crafts.sickle.nth = 0; })).toThrow(/sickle/);
    expect(bad(r => { r.processing.upgrades.oven = { hours: 16, coins: 1, items: { wood: 1 }, min_level: 1 }; })).toThrow(/oven/);
    expect(bad(r => { r.processing.upgrades.queue.skills = { baking: 3 }; })).toThrow(/queue/);
    expect(bad(r => { r.kitchen.recipes.beet_soup.energy = [30, 35]; })).toThrow(/beet_soup/);
    expect(bad(r => { r.kitchen.upgrades.extension.cooking = 0; })).toThrow(/extension/);
    expect(bad(r => { r.processing.tools.harvest = [{ item: 'sickle', cells: 1 }]; })).toThrow(/tools/);
    expect(bad(r => { r.processing.tools.dig = [{ item: 'spade', cells: 3 }]; })).toThrow(/tools/);
    expect(bad(r => { r.watering.big = { item: 'big_can', uses: 2 }; })).toThrow(/watering/);
    expect(() => parseParcelRules((() => { const r = raw(); delete r.processing; return r; })())).not.toThrow();
  });

  it('command shapes: counts 1–999, building ids, recipe and craft ids', () => {
    expect(parseFarmCommands([{ type: 'process', building: 2, recipe: 'wheat_flour', count: 3, extra: 1 }]))
      .toEqual([{ type: 'process', building: 2, recipe: 'wheat_flour', count: 3 }]);
    expect(parseFarmCommands([{ type: 'process', building: 2, recipe: 'wheat_flour' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'process', building: 2, recipe: 'wheat_flour', count: 1000 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'process', building: 0, recipe: 'wheat_flour', count: 1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'process', building: 2, recipe: 'Wheat Flour', count: 1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'collect_goods', building: 2 }])).toEqual([{ type: 'collect_goods', building: 2 }]);
    expect(parseFarmCommands([{ type: 'craft', building: 4, craft: 'bait_pea', count: 5 }])).toEqual([{ type: 'craft', building: 4, craft: 'bait_pea', count: 5 }]);
    expect(parseFarmCommands([{ type: 'craft', building: 4, craft: 'bait_pea', count: 0 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'buy_farm_upgrade', upgrade: 'queue' }])).toEqual([{ type: 'buy_farm_upgrade', upgrade: 'queue' }]);
    expect(parseFarmCommands([{ type: 'buy_farm_upgrade' }])).toBeNull();
  });

  it('R37: a queue is done by the clock alone: the save read back an hour later, nothing settled, the goods are there', () => {
    const queued = run(at(3, { cooking: 1 }, { crop_wheat: 30 }), [{ type: 'process', building: 2, recipe: 'wheat_flour', count: 10 }]);
    const reread = withEconomy(JSON.parse(JSON.stringify(queued)));
    expect(mill(reread).jobs).toEqual([{ recipe: 'wheat_flour', count: 10, seconds: 180, start_at: T0, items: { crop_wheat: 3 } }]);
    expect([goodsReady(mill(reread), T0 + 10 * MIN), nextReadyAt(mill(reread), T0 + 10 * MIN), queueEnd(mill(reread), T0)])
      .toEqual([3, T0 + 12 * MIN, T0 + 30 * MIN]);
    const later = run(reread, [{ type: 'collect_goods', building: 2 }], T0 + HOUR);
    expect([later.bag.wheat_flour, mill(later).jobs]).toEqual([10, undefined]);
    // How many more fit ("Fill"): the queue's time and the wheat both count.
    expect(processRoom(rules, reread, mill(reread), 'wheat_flour', T0)).toBe(0);
    expect(processRoom(rules, { ...reread, bag: { crop_wheat: 999 } }, mill(reread), 'wheat_flour', T0)).toBe(190);
    expect(processRoom(rules, { ...reread, bag: { crop_wheat: 999 } }, mill(reread), 'corn_flour', T0)).toBe(0);
  });

  it('a malformed queue or upgrade in a save is dropped when read; jobs and upgrades survive the multi-plot save', () => {
    const s = at(10, { cooking: 1 });
    const read = withEconomy({ ...s, farm_upgrades: { queue: T0, oven: T0, feeder: 'x' } as never,
      buildings: [shop(2, 'mill', { jobs: [{ recipe: 'wheat_flour', count: 0, seconds: 180, start_at: T0, items: {} }] as never }),
        shop(3, 'oven', { jobs: 'x' as never }), shop(5, 'loom', { jobs: [{ recipe: 'yarn', count: 1, seconds: 3600, start_at: T0, items: { wool: 2 } }] })] });
    expect(read.farm_upgrades).toEqual({ queue: T0 });
    expect(read.buildings.map(b => b.jobs)).toEqual([undefined, undefined, [{ recipe: 'yarn', count: 1, seconds: 3600, start_at: T0, items: { wool: 2 } }]]);
    // The queue lives on its building (a plot's), the upgrades travel with the person (plots.ts).
    const save = saveFor(undefined, 'p-1', read);
    expect((save as unknown as { farm_upgrades: unknown }).farm_upgrades).toEqual({ queue: T0 });
    expect(farmFor(save, 'p-1').buildings[2].jobs).toEqual(read.buildings[2].jobs);
  });

  it('moving a mill keeps its queue; a rebase gives the goods done and the inputs of the rest back', () => {
    const queued = run(at(3, { cooking: 1 }, { crop_wheat: 30 }), [{ type: 'process', building: 2, recipe: 'wheat_flour', count: 10 }]);
    const moved = run(queued, [{ type: 'move_building', building: 2, x: 30, y: 30, rotation: 1 }]);
    expect(mill(moved).jobs).toEqual(mill(queued).jobs);
    const rebased = rebaseFarm(rules, moved, T0 + 10 * MIN);
    // 3 done into the bag (no experience), 7 not done give their 21 wheat back; the mill's price comes back too.
    expect([rebased.bag.wheat_flour, rebased.bag.crop_wheat, rebased.buildings]).toEqual([3, 21, []]);
    expect(rebased.skills).toEqual(queued.skills);
  });
});

describe('SEN-C-857 the pier trap\'s fish are the save key\'s throws (keyed rolls)', () => {
  const KEY = 'ab'.repeat(32);
  const ctx = { parcel_id: 'p-1', keyed_rolls: true, cast_seed: () => Math.floor(Math.random() * 2 ** 32) };
  const fisher = (bag: Record<string, number>, extra: Partial<ParcelFarmState> = {}): ParcelFarmState =>
    ({ ...at(2, { fishing: 1 }, bag), roll_key: KEY, ...extra });
  const keyed = (s: ParcelFarmState, commands: FarmCommand[], now: number) => applyFarmCommands(rules, s, commands, now, ctx);
  const fishOf = (s: ParcelFarmState, n: number) => [0, 1, 2].map(i => trapPool(rules, s)[keyedRoll(KEY, `trap:${n}:${i}`) % trapPool(rules, s).length]);

  it('the same save gets the same fish whenever it is sent (the time and the request\'s random source do not matter); the count goes up', () => {
    const s = fisher({ fish_trap: 1, bait_pea: 2 });
    const outs = [T0, T0 + 7_000, T0 + HOUR].map(now => keyed(s, [{ type: 'set_trap', trap: 0 }], now));
    for (const out of outs) {
      if (!out.ok) throw new Error(out.code);
      expect(out.state.traps![0]!.fish).toEqual(fishOf(s, 0));
      expect([out.state.trap_sets, out.state.bag.bait_pea]).toEqual([1, 1]);
    }
  });

  it('each trap set is its own throw: two slots in one batch, then collected and set again', () => {
    const s = fisher({ fish_trap: 2, bait_pea: 3 });
    const two = keyed(s, [{ type: 'set_trap', trap: 0 }, { type: 'set_trap', trap: 1 }], T0);
    if (!two.ok) throw new Error(two.code);
    expect([two.state.traps![0]!.fish, two.state.traps![1]!.fish, two.state.trap_sets]).toEqual([fishOf(s, 0), fishOf(s, 1), 2]);
    const again = keyed(two.state, [{ type: 'collect_trap', trap: 0 }, { type: 'set_trap', trap: 0 }], T0 + 9 * HOUR);
    if (!again.ok) throw new Error(again.code);
    expect([again.state.traps![0]!.fish, again.state.trap_sets]).toEqual([fishOf(s, 2), 3]);
    // A refused batch writes nothing, the count included: the resend is the same throw.
    const refused = keyed(two.state, [{ type: 'collect_trap', trap: 0 }, { type: 'set_trap', trap: 0 }, { type: 'sell', item: 'crop_carrot', count: 99 }],
      T0 + 9 * HOUR);
    expect(refused).toMatchObject({ ok: false, index: 2 });
    expect(two.state.trap_sets).toBe(2);
  });

  it('keyed without a key: setting is NO_ROLL_KEY (nothing taken), collecting still works; unkeyed writes no count', () => {
    const { roll_key: _k, ...bare } = fisher({ fish_trap: 1, bait_pea: 1 });
    expect(keyed(bare, [{ type: 'set_trap', trap: 0 }], T0)).toMatchObject({ ok: false, index: 0, code: 'NO_ROLL_KEY' });
    const set = { ...bare, traps: [{ set_at: T0, fish: ['fish_carp', 'fish_crucian', 'fish_carp'] }] };
    const collected = keyed(set, [{ type: 'collect_trap', trap: 0 }], T0 + 9 * HOUR);
    if (!collected.ok) throw new Error(collected.code);
    expect([collected.state.bag.fish_carp, collected.state.bag.fish_crucian, collected.state.traps]).toEqual([2, 1, undefined]);
    // The local stand-in and the shared cases (no keyed_rolls) keep their hash32 fallback and write no count.
    expect(run(fisher({ fish_trap: 1, bait_pea: 1 }), [{ type: 'set_trap', trap: 0 }])).not.toHaveProperty('trap_sets');
  });

  it('a malformed count is dropped when read (counted from 0)', () => {
    for (const bad of [-1, 1.5, '3', 2 ** 31] as unknown[])
      expect(withEconomy({ ...fisher({}), trap_sets: bad as number })).not.toHaveProperty('trap_sets');
    expect(withEconomy({ ...fisher({}), trap_sets: 4 }).trap_sets).toBe(4);
  });
});

describe('SEN-C-777 the client runs the same processing cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'processing_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(50));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, bag: r.state.bag, coins: r.state.coins, skills: r.state.skills ?? null,
        farm_upgrades: r.state.farm_upgrades ?? null, blueprints_claimed: r.state.blueprints_claimed, drops: r.state.drops.length,
        pail_water: r.state.pail_water, traps: r.state.traps ?? null }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});
