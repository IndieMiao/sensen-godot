/**
 * SEN-C-777 (R18–R22, R37, C-748 final §8 and §11): writes tests/dynamic_farm/fixtures/processing_cases.json, the processing, workbench and
 * offline cases both sides run (server test/parcels/processing.test.ts, client tests/dynamic_farm/test_processing.gd): the processing
 * buildings' blueprints and prices, queuing recipes (inputs taken, one item after another, done while away), the 10-hour queue and the
 * 16-hour upgrade, collecting goods with Cooking or Crafting experience, demolishing a busy building, the workbench's tools, fish traps
 * and pea bait, the auto feeder's 16-hour trough, Jasmine's ingots and selling goods. Each `expect` is what the server rules
 * (assets/farm/data/dynamic_farm.json) give; rerun after changing those numbers and review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/processing_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';
import type { SkillId } from '../../../server/src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'processing_cases.json');
/** 2026-11-23 04:00 UTC. */
const T0 = 1795406400000;
const MIN = 60_000;
const HOUR = 3_600_000;
type Farm = Record<string, unknown>;

const xpAt = (id: SkillId, level: number): number => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const building = (id: number, type: string, x: number, y: number, extra: Farm = {}) => ({ id, type, model: rules.buildings[type].model, x, y,
  width: rules.buildings[type].width, depth: rules.buildings[type].depth, rotation: 0, built_at: T0 - HOUR, ...extra });
/** The mill (2), the oven (3), the workbench (4), the jam pot (5), the loom (6), the dairy (7) and a coop (8) stand. */
const SHOPS = [building(2, 'mill', 0, 0), building(3, 'oven', 4, 0), building(4, 'workbench', 8, 0), building(5, 'jam_pot', 0, 4),
  building(6, 'loom', 4, 4), building(7, 'dairy', 8, 4)];
/** A farm at `level` with Cooking and Crafting at `cooking` / `crafting`, 5,000 coins, the shops standing and `bag`. */
const base = (level: number, cooking: number, crafting: number, bag: Record<string, number> = {}, change: Farm = {}): Farm => ({
  v: 1, buildings: SHOPS, house: null, cleared: [], tilled: [], crops: {}, bag: { hoe_starter: 1, ...bag },
  welcomed_at: T0 - 30 * 24 * HOUR, coins: 5000, sales: 3, gathered: {}, blueprints_claimed: {}, energy: { value: 200, at: T0, rested_on: null },
  drops: [], drop_seq: 0, pail_water: 0, grants: { watering: T0 - HOUR, barn_corn: T0 - HOUR }, level, requests_done: 0,
  skills: { xp: { cooking: xpAt('cooking', cooking), crafting: xpAt('crafting', crafting) }, firsts: [] }, ...change,
});
/** The same farm with the mill (2) already queued: `jobs`. */
const milling = (jobs: Farm[], bag: Record<string, number> = {}, change: Farm = {}): Farm =>
  base(10, 10, 5, bag, { buildings: SHOPS.map(b => b.id === 2 ? { ...b, jobs } : b), ...change });
const flour = (count: number, start_at: number) => ({ recipe: 'wheat_flour', count, seconds: 180, start_at, items: { crop_wheat: 3 } });

const process = (b: number, recipe: string, count = 1): FarmCommand => ({ type: 'process', building: b, recipe, count });
const collect = (b: number): FarmCommand => ({ type: 'collect_goods', building: b });
const craft = (c: string, count = 1, b = 4): FarmCommand => ({ type: 'craft', building: b, craft: c, count });
const upgrade = (u: string): FarmCommand => ({ type: 'buy_farm_upgrade', upgrade: u });

const cases: [string, Farm, FarmCommand[], number][] = [
  // The buildings (R27, R28 ×1.25 a building more on a parcel).
  ['the mill blueprint is free at Scott\'s from farm Lv3', base(3, 1, 1), [{ type: 'claim_blueprint', blueprint: 'mill' }], T0],
  ['farm Lv2: the mill blueprint waits (CONDITION_NOT_MET)', base(2, 1, 1), [{ type: 'claim_blueprint', blueprint: 'mill' }], T0],
  ['a second mill on the parcel: ×1.25 (500 coins, 13 Timber, 8 Stone)', base(3, 1, 1, { wood: 20, stone: 20 }, { blueprints_claimed: { mill: T0 - HOUR } }),
    [{ type: 'place_building', building: 'mill', x: 20, y: 20, rotation: 0 }], T0],
  ['the workbench takes no coins: 10 Timber and 4 Stone', base(4, 1, 1, { wood: 10, stone: 4 }, { buildings: [], blueprints_claimed: { workbench: T0 - HOUR } }),
    [{ type: 'place_building', building: 'workbench', x: 20, y: 20, rotation: 0 }], T0],
  // Queuing (R18): inputs taken when queued, one item after another.
  ['wheat flour at the mill: 3 wheat taken, ready 3 minutes later', base(3, 1, 1, { crop_wheat: 4 }), [process(2, 'wheat_flour')], T0],
  ['five at once: 15 wheat, one after another', base(3, 1, 1, { crop_wheat: 15 }), [process(2, 'wheat_flour', 5)], T0],
  ['queued twice: the same recipe joins the last batch', base(3, 1, 1, { crop_wheat: 9 }), [process(2, 'wheat_flour', 2), process(2, 'wheat_flour')], T0],
  ['another recipe queues after the first', base(3, 2, 1, { crop_wheat: 3, crop_corn: 3 }), [process(2, 'wheat_flour'), process(2, 'corn_flour')], T0],
  ['an idle mill starts at once (the last batch done long ago stays apart)', milling([flour(1, T0 - 2 * HOUR)], { crop_wheat: 3 }), [process(2, 'wheat_flour')], T0],
  ['short of wheat: NOT_ENOUGH with the whole need, nothing taken', base(3, 1, 1, { crop_wheat: 8 }), [process(2, 'wheat_flour', 3)], T0],
  ['Cooking 1: corn flour (Cooking 2) refused (SKILL_LOW)', base(3, 1, 1, { crop_corn: 3 }), [process(2, 'corn_flour')], T0],
  ['farm Lv2: Cooking is not open yet (CONDITION_NOT_MET)', base(2, 1, 1, { crop_wheat: 3 }), [process(2, 'wheat_flour')], T0],
  ['bread is the oven\'s (WRONG_BUILDING)', base(5, 4, 1, { egg: 1, wheat_flour: 1 }), [process(2, 'bread')], T0],
  ['an unknown recipe', base(3, 1, 1), [process(2, 'flour_mix')], T0],
  ['a coop is no workshop', base(3, 1, 1, {}, { buildings: [...SHOPS, building(8, 'coop', 20, 20, { animals: ['hen_white'] })] }), [process(8, 'wheat_flour')], T0],
  ['no such building', base(3, 1, 1), [process(9, 'wheat_flour')], T0],
  ['bread at the oven from the mill\'s flour', base(5, 4, 1, { egg: 2, wheat_flour: 2 }), [process(3, 'bread', 2)], T0],
  ['queuing costs no Energy, even with none left', base(3, 1, 1, { crop_wheat: 3 }, { energy: { value: 0, at: T0, rested_on: null } }), [process(2, 'wheat_flour')], T0],
  // The queue's 10 hours (R22).
  ['200 flour fill the 10 hours exactly', base(3, 1, 1, { crop_wheat: 600 }), [process(2, 'wheat_flour', 200)], T0],
  ['201 flour: QUEUE_FULL with the free seconds', base(3, 1, 1, { crop_wheat: 603 }), [process(2, 'wheat_flour', 201)], T0],
  ['a full queue an hour later: 20 more fit (it counts from now)', milling([flour(200, T0)], { crop_wheat: 63 }), [process(2, 'wheat_flour', 20)], T0 + HOUR],
  ['... but not 21', milling([flour(200, T0)], { crop_wheat: 63 }), [process(2, 'wheat_flour', 21)], T0 + HOUR],
  ['a batch at 999 (done ones uncollected) takes no more: the next goes in its own batch', milling([flour(990, T0 - 50 * HOUR)], { crop_wheat: 30 },
    { farm_upgrades: { queue: T0 - HOUR } }), [process(2, 'wheat_flour', 10)], T0 - 50 * HOUR + 990 * 180_000 - 60_000],
  ['raisins: one 8-hour batch fits, a second does not', base(10, 10, 5, { crop_grape: 8 }), [process(5, 'raisins'), process(5, 'raisins')], T0],
  ['with the queue upgrade (16 hours) two raisins fit', base(10, 10, 5, { crop_grape: 8 }, { farm_upgrades: { queue: T0 - HOUR } }),
    [process(5, 'raisins', 2)], T0],
  // Collecting (R5): the goods into the bag, experience a piece.
  ['collected after 3 minutes: 1 wheat flour, Cooking 2 + 10 for the first', milling([flour(1, T0)]), [collect(2)], T0 + 3 * MIN],
  ['a millisecond early: NOTHING_READY with the time', milling([flour(1, T0)]), [collect(2)], T0 + 3 * MIN - 1],
  ['3 of 5 done: 3 collected, the other 2 keep their times', milling([flour(5, T0)]), [collect(2)], T0 + 10 * MIN],
  ['across two batches', milling([flour(2, T0), { recipe: 'corn_flour', count: 2, seconds: 300, start_at: T0 + 6 * MIN, items: { crop_corn: 3 } }]),
    [collect(2)], T0 + 13 * MIN],
  ['R37: the whole 10-hour queue done while away, collected 12 hours later', milling([flour(200, T0)]), [collect(2)], T0 + 12 * HOUR],
  ['an hour\'s flour sack at Cooking 4 (its level, farm Lv6): 2 + 2 a piece (each 30 minutes 1)', milling([{ recipe: 'flour_sack', count: 2,
    seconds: 3600, start_at: T0, items: { crop_wheat: 12 } }], {}, { level: 6, skills: { xp: { cooking: xpAt('cooking', 4) }, firsts: ['make:flour_sack'] } }),
    [collect(2)], T0 + 2 * HOUR],
  ['yarn queued at the loom (Crafting 4)', base(9, 1, 4, { wool: 2 }), [process(6, 'yarn')], T0],
  ['yarn collected an hour later', base(9, 1, 4, {}, { buildings: SHOPS.map(b => b.id === 6 ? { ...b, jobs: [{ recipe: 'yarn', count: 1, seconds: 3600,
    start_at: T0, items: { wool: 2 } }] } : b) }), [collect(6)], T0 + HOUR],
  ['the beeswax candle is queued at the workbench (Crafting 10)', base(10, 1, 10, { honey: 1 }), [process(4, 'beeswax_candle')], T0],
  // Demolishing a processing building.
  ['demolishing a mill still working (SEN-C-800 save_layout; SEN-Q-1254 A): 2 done into the bag, the 3rd in the stones lost, the last 2\'s wheat back',
    milling([flour(5, T0)]), [{ type: 'save_layout', moves: [], demolish: [2] }], T0 + 7 * MIN],
  ['demolishing a mill with everything done: the goods into the bag (experience too), a fifth back', milling([flour(2, T0)]),
    [{ type: 'save_layout', moves: [], demolish: [2] }], T0 + 6 * MIN],
  // The workbench (R20): tools once, fish traps one to three, pea bait again and again.
  ['the scythe at the workbench: 4 Stone, 10 wheat, 8 Timber; 30 Crafting + 10 for the first', base(4, 1, 1, { stone: 4, crop_wheat: 10, wood: 8 }),
    [craft('sickle')], T0],
  ['a second scythe: ALREADY_OWNED', base(4, 1, 1, { stone: 8, crop_wheat: 20, wood: 16, sickle: 1 }), [craft('sickle')], T0],
  ['two at once: BAD_COUNT', base(4, 1, 1, { stone: 8, crop_wheat: 20, wood: 16 }), [craft('sickle', 2)], T0],
  ['scythe II at Crafting 2: SKILL_LOW', base(5, 1, 2, { stone: 12, crop_wheat: 20, wood: 20 }), [craft('sickle_2')], T0],
  ['the sprinkler at farm Lv7: CONDITION_NOT_MET (Lv8)', base(7, 1, 4, { stone: 30, copper_ingot: 10 }), [craft('sprinkler')], T0],
  ['farm Lv3: Crafting is not open yet', base(3, 1, 1, { stone: 4, crop_wheat: 10, wood: 8 }), [craft('sickle')], T0],
  ['the second fish trap needs the first (NEED_PREVIOUS)', base(5, 1, 4, { stone: 6, wood: 14 }), [craft('fish_trap_2')], T0],
  ['the first and second fish traps in one batch', base(5, 1, 4, { stone: 10, wood: 24 }), [craft('fish_trap'), craft('fish_trap_2')], T0],
  ['five pea baits: 10 peas, 2 Crafting each', base(4, 1, 1, { crop_pea: 11 }), [craft('bait_pea', 5)], T0],
  ['short of peas', base(4, 1, 1, { crop_pea: 9 }), [craft('bait_pea', 5)], T0],
  ['crafting at the mill: NOT_WORKBENCH', base(4, 1, 1, { crop_pea: 2 }), [craft('bait_pea', 1, 2)], T0],
  ['an unknown craft', base(4, 1, 1), [craft('anvil')], T0],
  // Scott's upgrades (R22, R37).
  ['the queue upgrade at farm Lv10 and Cooking 11: 3,000 coins, 20 Timber, 20 Stone', base(10, 11, 1, { wood: 20, stone: 20 }), [upgrade('queue')], T0],
  ['Cooking 10: SKILL_LOW', base(10, 10, 1, { wood: 20, stone: 20 }), [upgrade('queue')], T0],
  ['farm Lv9: CONDITION_NOT_MET', base(9, 11, 1, { wood: 20, stone: 20 }), [upgrade('queue')], T0],
  ['bought once only', base(10, 11, 1, { wood: 40, stone: 40 }), [upgrade('queue'), upgrade('queue')], T0],
  ['short of Stone', base(10, 11, 1, { wood: 20, stone: 19 }), [upgrade('queue')], T0],
  ['2,999 coins', base(10, 11, 1, { wood: 20, stone: 20 }, { coins: 2999 }), [upgrade('queue')], T0],
  ['the auto feeder at farm Lv7 and Ranching 9: 2,000 coins, 20 Timber, 10 Stone',
    base(7, 1, 1, { wood: 20, stone: 10 }, { skills: { xp: { ranching: xpAt('ranching', 9) }, firsts: [] } }), [upgrade('feeder')], T0],
  ['Ranching 8: SKILL_LOW', base(7, 1, 1, { wood: 20, stone: 10 }, { skills: { xp: { ranching: xpAt('ranching', 8) }, firsts: [] } }), [upgrade('feeder')], T0],
  ['an unknown upgrade', base(10, 11, 1), [upgrade('oven')], T0],
];
// R37: the auto feeder's 16-hour trough: six hens take 32 meals each instead of 20.
const hens = ['hen_white', 'hen_brown', 'hen_white', 'hen_brown', 'hen_white', 'hen_brown'];
const coop = (feeder: boolean): Farm => base(7, 1, 1, { crop_carrot: 200 }, { buildings: [building(8, 'coop', 20, 20, { animals: hens })],
  skills: { xp: { ranching: xpAt('ranching', 9) }, firsts: [] }, ...(feeder ? { farm_upgrades: { feeder: T0 - HOUR } } : {}) });
cases.push(['without the feeder six hens take 120 meals, not 121', coop(false), [{ type: 'feed', building: 8, count: 121 }], T0]);
cases.push(['with the feeder 192 meals', coop(true), [{ type: 'feed', building: 8, count: 192 }], T0]);
cases.push(['with the feeder not 193', coop(true), [{ type: 'feed', building: 8, count: 193 }], T0]);
// R20: the big watering can: a full pail waters 6 cells instead of 3.
const well = building(9, 'well', 30, 30);
cases.push(['without the big watering can a pail holds 3', base(4, 1, 1, { pail: 1 }, { buildings: [well] }), [{ type: 'draw_water', building: 9 }], T0]);
cases.push(['with the big watering can it holds 6', base(4, 1, 1, { pail: 1, big_can: 1 }, { buildings: [well] }), [{ type: 'draw_water', building: 9 }], T0]);
cases.push(['with 3 left the big can still fills', base(4, 1, 1, { pail: 1, big_can: 1 }, { buildings: [well], pail_water: 3 }), [{ type: 'draw_water', building: 9 }], T0]);
// R20, R37: the pier's fish traps (one slot a trap in the bag): a pea bait in, three fish fixed when set, collected 8 hours on.
const fisher = (level: number, fishing: number, bag: Record<string, number>, change: Farm = {}): Farm => base(level, 1, 1, bag,
  { skills: { xp: { fishing: xpAt('fishing', fishing) }, firsts: [] }, ...change });
const trap = (type: 'set_trap' | 'collect_trap', i = 0): FarmCommand => ({ type, trap: i });
const SET = { set_at: T0, fish: ['fish_carp', 'fish_crucian', 'fish_carp'] };
cases.push(['a trap set at farm Lv2, Fishing 1: a pea bait taken, three of crucian, carp and mullet fixed', fisher(2, 1, { fish_trap: 1, bait_pea: 2 }), [trap('set_trap')], T0]);
cases.push(['Fishing 3: perch and bass may come too (no rod or bait needed)', fisher(4, 3, { fish_trap: 1, bait_pea: 1 }), [trap('set_trap')], T0 + 7]);
cases.push(['a second slot with one trap: NO_TRAP', fisher(2, 1, { fish_trap: 1, bait_pea: 2 }), [trap('set_trap', 1)], T0]);
cases.push(['two traps, both set', fisher(5, 1, { fish_trap: 2, bait_pea: 2 }), [trap('set_trap', 0), trap('set_trap', 1)], T0]);
cases.push(['set again: TRAP_SET with its time', fisher(2, 1, { fish_trap: 1, bait_pea: 2 }), [trap('set_trap'), trap('set_trap')], T0]);
cases.push(['no pea bait: NO_BAIT', fisher(2, 1, { fish_trap: 1 }), [trap('set_trap')], T0]);
cases.push(['farm Lv1: Fishing is not open', fisher(1, 1, { fish_trap: 1, bait_pea: 1 }), [trap('set_trap')], T0]);
cases.push(['collected 8 hours on: the three fish into the bag, 4 Fishing each', fisher(2, 1, { fish_trap: 1 }, { traps: [SET] }), [trap('collect_trap')], T0 + 8 * HOUR]);
cases.push(['a millisecond early: NOT_READY', fisher(2, 1, { fish_trap: 1 }, { traps: [SET] }), [trap('collect_trap')], T0 + 8 * HOUR - 1]);
cases.push(['an empty slot: TRAP_EMPTY', fisher(2, 1, { fish_trap: 1 }), [trap('collect_trap')], T0]);
cases.push(['collected and set again in one go', fisher(2, 1, { fish_trap: 1, bait_pea: 1 }, { traps: [SET] }), [trap('collect_trap'), trap('set_trap')], T0 + 9 * HOUR]);
// R21: ingots at Jasmine's; goods sell at the final plan's prices.
cases.push(['a copper ingot 60 and an iron ingot 120 at Jasmine\'s', base(4, 1, 1), [{ type: 'buy', item: 'copper_ingot', count: 1 }, { type: 'buy', item: 'iron_ingot', count: 2 }], T0]);
cases.push(['two loaves of bread and a cheese sold: 80 + 129', base(9, 9, 1, { bread: 2, cheese: 1 }), [{ type: 'sell', item: 'bread', count: 2 },
  { type: 'sell', item: 'cheese', count: 1 }], T0]);

const out = {
  _note: 'SEN-C-777 (R18–R22, R37, C-748 final §8 and §11, owner SEN-Q-1201): the seven processing buildings and the workbench (blueprints Lv3–12, R27\'s first price, ×1.25 a building more on a parcel); `process` queues a recipe in a building (inputs taken, one item after another from the queue\'s end, each at its `seconds`; done while away), at most 10 hours from now (16 with the queue upgrade); `collect_goods` takes the items done into the bag, each giving the building\'s skill (Cooking, or Crafting for the loom and workbench) 2 + 1 each 30 minutes, 10 more the first time; a building still working is not demolished; `craft` makes the workbench\'s tools (once each), fish traps (first to third) and pea bait at once; `buy_farm_upgrade` buys the queue upgrade (Lv10, Cooking 11) and the auto feeder (Lv7, Ranching 9: troughs hold 16 hours); the big watering can fills a pail for 6; `set_trap` / `collect_trap` the pier\'s fish traps (a pea bait, three fish fixed when set by the server\'s random source — here its fallback hash32 of parcel, slot, time and which — collected 8 hours on for 4 Fishing each); Jasmine sells copper and iron ingots. Each case runs through server/src/parcels/farm.ts (server/test/parcels/processing.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_processing.gd); both must give `expect`. Generated by tools/dev/dynamic_farm/processing_cases.ts.',
  cases: cases.map(([name, farm, commands, now]) => {
    const r = applyFarmCommands(rules, structuredClone(farm) as unknown as ParcelFarmState, commands, now);
    return { name, farm, commands, now, expect: r.ok ? { ok: true, buildings: r.state.buildings, bag: r.state.bag, coins: r.state.coins,
      skills: r.state.skills ?? null, farm_upgrades: r.state.farm_upgrades ?? null, blueprints_claimed: r.state.blueprints_claimed,
      drops: r.state.drops.length, pail_water: r.state.pail_water, traps: r.state.traps ?? null } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} } };
  }),
};
writeFileSync(OUT, `${JSON.stringify(out, null, 1)}\n`);
console.log(`${out.cases.length} cases written to ${OUT}`);
