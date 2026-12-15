/**
 * SEN-C-830 (R20, C-748 final §6 and §8; PM decision Q-1346): writes tests/dynamic_farm/fixtures/tool_cases.json, the cases both sides run
 * for the workbench tools' effects (server test/parcels/tools.test.ts, client tests/dynamic_farm/test_tools.gd): the sprinkler's pail of 12
 * and its 3×3 press (the client's batch of water commands), the water pump's watering without the pail's water, the feed bucket's meals at a
 * third of the Energy, the gold bell collar's Milk +15 %, and a tool made once by the first-make record (V-2898 point 2; SEN-C-846 adds the
 * pearl rod's). Each `expect` is what the server rules (assets/farm/data/dynamic_farm.json) give; rerun after changing those numbers and
 * review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/tool_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';
import type { SkillId } from '../../../server/src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'tool_cases.json');
/** 2026-11-23 04:00 UTC. */
const T0 = 1795406400000;
const HOUR = 3_600_000;
type Farm = Record<string, unknown>;

const xpAt = (id: SkillId, level: number): number => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const building = (id: number, type: string, x: number, y: number, extra: Farm = {}) => ({ id, type, model: rules.buildings[type].model, x, y,
  width: rules.buildings[type].width, depth: rules.buildings[type].depth, rotation: 0, built_at: T0 - HOUR, ...extra });
const WELL = building(2, 'well', 30, 30);
const BENCH = building(4, 'workbench', 8, 0);
const COOP = building(8, 'coop', 20, 20, { animals: ['hen_white'] });
/** A farm at `level`, Crafting and Ranching at their levels, 200 Energy (under the level's most), the well, workbench and coop and `bag`. */
const base = (level: number, bag: Record<string, number> = {}, change: Farm = {}): Farm => ({
  v: 1, buildings: [WELL, BENCH, COOP], house: null, cleared: [], tilled: [], crops: {}, bag: { hoe_starter: 1, pail: 1, ...bag },
  welcomed_at: T0 - 30 * 24 * HOUR, coins: 0, sales: 3, gathered: {}, blueprints_claimed: {}, energy: { value: 200, at: T0, rested_on: null },
  drops: [], drop_seq: 0, pail_water: 0, grants: { watering: T0 - HOUR, barn_corn: T0 - HOUR }, level, requests_done: 0,
  skills: { xp: { crafting: xpAt('crafting', 13), ranching: xpAt('ranching', 9) }, firsts: [] }, ...change,
});
/** `n` dry carrots sown in a row from 1,1. */
const sown = (n: number): Farm => {
  const cells = Array.from({ length: n }, (_, i) => `${1 + i},1`);
  return { tilled: cells, crops: Object.fromEntries(cells.map(c => [c, { crop: 'crop_carrot', planted_at: T0 - HOUR, ripe_at: Number.MAX_SAFE_INTEGER, watered_at: null }])) };
};
const waters = (n: number): FarmCommand[] => Array.from({ length: n }, (_, i) => ({ type: 'water', cell: `${1 + i},1` }));
const draw: FarmCommand = { type: 'draw_water', building: 2 };
const feed = (count: number): FarmCommand => ({ type: 'feed', building: 8, count });
const sell = (item: string, count: number): FarmCommand => ({ type: 'sell', item, count });
const craft = (c: string): FarmCommand => ({ type: 'craft', building: 4, craft: c, count: 1 });
const made = (...ids: string[]) => ({ skills: { xp: { crafting: xpAt('crafting', 13) }, firsts: ids.map(id => `craft:${id}`) } });

const cases: [string, Farm, FarmCommand[], number][] = [
  // The sprinkler (R20 “一组盖住种地的格子”; §6 “洒水器 ¼”): a pail of 12 for the same 2 Energy; a press is its 3×3 as one batch.
  ['with the sprinkler a pail holds 12 (2 Energy)', base(8, { sprinkler: 1 }), [draw], T0],
  ['the sprinkler and the big can: the larger pail, 12', base(8, { sprinkler: 1, big_can: 1 }), [draw], T0],
  ['one sprinkler press: 9 cells watered from a full pail, 3 left, no Energy', base(8, { sprinkler: 1 }, { ...sown(9), pail_water: 12 }), waters(9), T0],
  ['a press with 5 left in the pail: PAIL_EMPTY at the 6th (the client cuts its batch to 5 first)',
    base(8, { sprinkler: 1 }, { ...sown(9), pail_water: 5 }), waters(9), T0],
  // The water pump (§6 “水泵水管不扣”): no pail water used, no well.
  ['with the pump an empty pail waters 9 cells, the pail stays empty', base(11, { water_pump: 1, sprinkler: 1 }, sown(9)), waters(9), T0],
  ['with the pump drawing water is refused as full (no Energy spent on it)', base(11, { water_pump: 1 }), [draw], T0],
  ['without the pump an empty pail: PAIL_EMPTY', base(11, {}, sown(1)), waters(1), T0],
  // The feed bucket (R20 “一次喂同一棚的 3 只”): one press still fills the trough (SEN-C-775), each 3 meals one meal's Energy.
  ['a hen\'s trough filled without the bucket: 20 meals, 20 Energy', base(4, { crop_carrot: 20 }), [feed(20)], T0],
  ['with the bucket: 20 meals, 7 Energy', base(4, { crop_carrot: 20, feed_bucket: 1 }), [feed(20)], T0],
  ['with the bucket one meal still costs 1', base(4, { crop_carrot: 1, feed_bucket: 1 }), [feed(1)], T0],
  ['with the bucket and 6 Energy: NO_ENERGY, 7 needed', base(4, { crop_carrot: 20, feed_bucket: 1 }, { energy: { value: 6, at: T0, rested_on: null } }),
    [feed(20)], T0],
  // The gold bell collar (R20 “牛奶售价 +15%”): Milk 45 → 52 a bottle while it is in the bag.
  ['10 Milk with the collar: 520 coins', base(8, { milk: 10, gold_bell_collar: 1 }), [sell('milk', 10)], T0],
  ['10 Milk without: 450', base(8, { milk: 10 }), [sell('milk', 10)], T0],
  ['the collar leaves eggs alone: 2 eggs 40', base(8, { egg: 2, gold_bell_collar: 1 }), [sell('egg', 2)], T0],
  // Made once by the first-make record (V-2898 point 2).
  ['a scythe made: its record kept', base(4, { stone: 4, crop_wheat: 10, wood: 8 }), [craft('sickle')], T0],
  ['the scythe made before and no longer in the bag: ALREADY_OWNED', base(4, { stone: 4, crop_wheat: 10, wood: 8 }, made('sickle')), [craft('sickle')], T0],
  ['an old save holding the scythe without the record: ALREADY_OWNED', base(4, { stone: 4, crop_wheat: 10, wood: 8, sickle: 1 }), [craft('sickle')], T0],
  ['the first fish trap made (none in the bag): the second can be made', base(5, { stone: 6, wood: 14 }, made('fish_trap')), [craft('fish_trap_2')], T0],
  ['only the first made: the third waits (NEED_PREVIOUS, 1 of 2 made)', base(7, { stone: 8, wood: 18 }, made('fish_trap')), [craft('fish_trap_3')], T0],
  ['the sprinkler made and gone: not made again', base(8, { stone: 30, copper_ingot: 10 }, made('sprinkler')), [craft('sprinkler')], T0],
  // SEN-C-846: the pearl rod (R20, Crafting 12, Timber 20 and 4 pearls), made once by the same record.
  ['the pearl rod made: 4 pearls and 20 Timber, its record kept', base(8, { wood: 20, pearl: 4 }), [craft('rod_pearl')], T0],
  ['the pearl rod made and gone: not made again', base(8, { wood: 20, pearl: 4 }, made('rod_pearl')), [craft('rod_pearl')], T0],
];

const out = {
  _note: 'SEN-C-830 (R20, C-748 final §6 and §8; PM decision Q-1346): with the sprinkler a pail holds 12 waterings for the same 2 Energy (§6 a quarter a cell) and a press waters its 3×3 as a batch of water commands; with the water pump watering takes no water from the pail and drawing is refused as full; with the feed bucket each 3 meals into a trough cost one meal\'s Energy (rounded up); with the gold bell collar Milk sells 15 % higher, rounded (45 → 52); a craft with `nth` is made once by its first-make record (`craft:<id>` in skills.firsts), a save from before holding it counting as made. Each case runs through server/src/parcels/farm.ts (server/test/parcels/tools.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_tools.gd); both must give `expect`. Generated by tools/dev/dynamic_farm/tool_cases.ts.',
  cases: cases.map(([name, farm, commands, now]) => {
    const r = applyFarmCommands(rules, structuredClone(farm) as unknown as ParcelFarmState, commands, now);
    return { name, farm, commands, now, expect: r.ok ? { ok: true, bag: r.state.bag, coins: r.state.coins, energy: r.state.energy!.value,
      pail_water: r.state.pail_water, crops: r.state.crops, drops: r.state.drops.length, skills: r.state.skills ?? null }
      : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} } };
  }),
};
writeFileSync(OUT, `${JSON.stringify(out, null, 1)}\n`);
console.log(`${out.cases.length} cases written to ${OUT}`);
