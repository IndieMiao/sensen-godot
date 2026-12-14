/**
 * SEN-C-775 (R14, C-748 final §6): writes tests/dynamic_farm/fixtures/orchard_cases.json, the fruit tree and fertilizer cases both
 * sides run (server test/parcels/farm2.test.ts, client tests/dynamic_farm/test_orchard.gd): saplings at Jasmine's (one at a time,
 * farm and Farming level, ×1.1 a tree), planting one as a 2×2 building, fruit by farm day (04:00) hanging at most twice, picking for
 * 1 Energy and Farming experience; fertilizing a sown cell (Farming 6, 5 coins) and the 25 % more it harvests. Each `expect` is what the
 * server rules (assets/farm/data/dynamic_farm.json) give; rerun after changing those numbers and review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/orchard_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'orchard_cases.json');
/** 2026-11-23 04:00 UTC: the player day (UTC−8, 04:00) turns 8 hours later. */
const T0 = 1795406400000;
const HOUR = 3_600_000;
const DAY = 24 * HOUR;
const TURN = T0 + 8 * HOUR;
type Farm = Record<string, unknown>;

const farmingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.farming.xp[level - 2];
/** A farm at `level` with Farming at `farming`, 3,000 coins and three sown, watered cells. */
const base = (level: number, farming: number, change: Farm = {}): Farm => ({
  v: 1, buildings: [], house: null, cleared: [], tilled: ['1,1', '2,1', '3,1'], crops: {}, bag: { hoe_starter: 1, pail: 1 },
  welcomed_at: T0 - 30 * DAY, coins: 3000, sales: 3, gathered: {}, blueprints_claimed: {}, energy: { value: 200, at: T0, rested_on: null },
  drops: [], drop_seq: 0, pail_water: 3, grants: { watering: T0 - DAY, barn_corn: T0 - DAY }, level, requests_done: 0,
  skills: { xp: { farming: farmingAt(farming) }, firsts: [] }, ...change,
});
const tree = (id: number, type: string, x: number, y: number, fruit_day: number) => ({ id, type, model: type, x, y, width: 2, depth: 2, rotation: 0,
  built_at: T0 - DAY, fruit_day });
/** The player day of T0 (energy.ts dayIndex). */
const D0 = Math.floor((T0 - 12 * HOUR) / DAY);
/** A sown, watered cell; fertilized with the throw `roll` (C-775#48), or with none (a save from before the throw was kept). */
const sown = (crop: string, cell: string, fertilized: boolean, roll?: number) => ({ crop, planted_at: T0, ripe_at: T0 + rules.crops[crop].grow_seconds * 1000,
  watered_at: T0, ...(fertilized ? { fertilized: true } : {}), ...(roll === undefined ? {} : { fertilizer_roll: roll }) });

const buy = (item: string, count = 1): FarmCommand => ({ type: 'buy', item, count });
const pick = (building: number): FarmCommand => ({ type: 'pick_fruit', building });
const fertilize = (cell: string): FarmCommand => ({ type: 'fertilize', cell });
const harvest = (cell: string): FarmCommand => ({ type: 'harvest', cell });

const cases: [string, Farm, FarmCommand[], number][] = [
  ['a lemon sapling at farm Lv6 and Farming Lv6: 800 coins, one into the bag', base(6, 6), [buy('sapling_lemon')], T0],
  ['farm Lv5: refused (CONDITION_NOT_MET), nothing changes', base(5, 6), [buy('sapling_lemon')], T0],
  ['Farming Lv5: refused (SKILL_LOW), nothing changes', base(6, 5), [buy('sapling_lemon')], T0],
  ['one lemon tree planted: the next sapling is 880', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [buy('sapling_lemon')], T0],
  ['a tree planted and a sapling in the bag: 968', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)], bag: { sapling_lemon: 1 } }),
    [buy('sapling_lemon')], T0],
  ['two in one batch: 800 then 880', base(6, 6), [buy('sapling_lemon'), buy('sapling_lemon')], T0],
  ['two at once: refused (BAD_COUNT)', base(6, 6), [buy('sapling_lemon', 2)], T0],
  ['799 coins: refused, nothing changes', base(6, 6, { coins: 799 }), [buy('sapling_lemon')], T0],
  ['an apple sapling at farm Lv10 and Farming Lv10: 1,500', base(10, 10), [buy('sapling_apple')], T0],
  ['an avocado sapling at farm Lv13 and Farming Lv12: refused', base(13, 12), [buy('sapling_avocado')], T0],
  ['the sapling goes down as a 2×2 tree, counting from today', base(6, 6, { bag: { sapling_lemon: 1 } }),
    [{ type: 'place_building', building: 'lemon_tree', x: 10, y: 10, rotation: 0 }], T0],
  ['not over a tilled cell', base(6, 6, { bag: { sapling_lemon: 1 } }), [{ type: 'place_building', building: 'lemon_tree', x: 1, y: 0, rotation: 0 }], T0],
  ['C-775#48: the Lv6 gift at Farming Lv5 does not go down (SKILL_LOW)', base(6, 5, { bag: { sapling_lemon: 1 } }),
    [{ type: 'place_building', building: 'lemon_tree', x: 10, y: 10, rotation: 0 }], T0],
  ['planted today: nothing to pick yet (NOT_RIPE with the next turn)', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [pick(1)], TURN - 1],
  ['after the 04:00 turn: 3 lemons for 1 Energy, Farming experience, counting again from today',
    base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [pick(1)], TURN],
  ['two turns later: 6 lemons (it hangs twice)', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [pick(1)], TURN + DAY],
  ['five turns later: still 6', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [pick(1)], TURN + 4 * DAY],
  ['picked: nothing again the same day', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [pick(1), pick(1)], TURN],
  ['an apple tree every second day: not after one turn', base(10, 10, { buildings: [tree(1, 'apple_tree', 10, 10, D0)] }), [pick(1)], TURN],
  ['an apple tree after two turns: 5 apples', base(10, 10, { buildings: [tree(1, 'apple_tree', 10, 10, D0)] }), [pick(1)], TURN + DAY],
  ['C-775#48: an apple tree picked three turns in keeps the half round: it counts from the second day',
    base(10, 10, { buildings: [tree(1, 'apple_tree', 10, 10, D0)] }), [pick(1)], TURN + 2 * DAY],
  ['... and ripens again one turn later', base(10, 10, { buildings: [tree(1, 'apple_tree', 10, 10, D0 + 2)] }), [pick(1)], TURN + 3 * DAY],
  ['a lemon tree that hung full counts from the day it is picked', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }), [pick(1)],
    TURN + 2 * DAY],
  ['no Energy: refused', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)], energy: { value: 0, at: TURN, rested_on: null } }), [pick(1)], TURN],
  ['a well is no tree', base(6, 6, { buildings: [{ id: 1, type: 'well', model: 'well', x: 9, y: 9, width: 1, depth: 1, rotation: 0, built_at: T0 }] }),
    [pick(1)], TURN],
  ['no such building', base(6, 6), [pick(4)], TURN],
  // SEN-C-800 (owner SEN-Q-1296 A): demolished in the edit mode's Save, a tree gives back a fifth (economy.demolish.sapling) of what its
  // sapling costs at Jasmine's once it is gone, coins only; its ripe fruit goes into the bag.
  ['demolished (SEN-C-800): a fifth of its sapling\'s price (800 → 160 coins) and its 3 ripe lemons', base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0)] }),
    [{ type: 'save_layout', moves: [], demolish: [1] }], TURN],
  ['one of two lemon trees demolished, none ripe yet: with one left a sapling costs 880 (×1.1), a fifth is 176 coins',
    base(6, 6, { buildings: [tree(1, 'lemon_tree', 10, 10, D0), tree(2, 'lemon_tree', 14, 10, D0)] }), [{ type: 'save_layout', moves: [], demolish: [1] }], T0],
  ['fertilizing a sown cell at Farming Lv6: 5 coins, no Energy', base(6, 6, { crops: { '1,1': sown('crop_carrot', '1,1', false) } }), [fertilize('1,1')], T0],
  ['Farming Lv5: refused (SKILL_LOW)', base(6, 5, { crops: { '1,1': sown('crop_carrot', '1,1', false) } }), [fertilize('1,1')], T0],
  ['twice: refused (ALREADY_FERTILIZED)', base(6, 6, { crops: { '1,1': sown('crop_carrot', '1,1', false) } }), [fertilize('1,1'), fertilize('1,1')], T0],
  ['an empty cell: refused (NO_CROP)', base(6, 6), [fertilize('1,1')], T0],
  ['4 coins: refused', base(6, 6, { coins: 4, crops: { '1,1': sown('crop_carrot', '1,1', false) } }), [fertilize('1,1')], T0],
  ['a dry cell takes it too', base(6, 6, { crops: { '1,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: 8_640_000_000_000_000, watered_at: null } } }),
    [fertilize('1,1')], T0],
];
// The harvests: sunflower 4 → 5 whole; the others' share of a fruit by the throw kept when spread (C-775#48: 10 under, 30 and 90 over a
// carrot's 25), or by hash32 of the cell for a save without one.
for (const [crop, cells] of [['crop_carrot', ['1,1', '2,1', '3,1']], ['crop_strawberry', ['1,1', '2,1', '3,1']]] as [string, string[]][]) {
  const c = rules.crops[crop];
  const rolls = [10, 30, 90];
  cases.push([`fertilized ${crop.replace('crop_', '')} (${c.yield} a cell) with throws ${rolls.join(' ')} harvested on ${cells.join(' ')}`,
    base(14, 14, { crops: Object.fromEntries(cells.map((cell, i) => [cell, sown(crop, cell, true, rolls[i])])) }), cells.map(harvest), T0 + c.grow_seconds * 1000]);
}
for (const [crop, cells] of [['crop_sunflower', ['1,1']], ['crop_artichoke', ['1,1', '2,1', '3,1']], ['crop_strawberry', ['1,1', '2,1', '3,1']],
  ['crop_carrot', ['1,1', '2,1', '3,1']]] as [string, string[]][]) {
  const c = rules.crops[crop];
  cases.push([`fertilized ${crop.replace('crop_', '')} (${c.yield} a cell) harvested on ${cells.join(' ')}`,
    base(14, 14, { crops: Object.fromEntries(cells.map(cell => [cell, sown(crop, cell, true)])) }), cells.map(harvest), T0 + c.grow_seconds * 1000]);
}
cases.push(['unfertilized, the same carrot gives 1', base(6, 6, { crops: { '1,1': sown('crop_carrot', '1,1', false) } }), [harvest('1,1')], T0 + 60_000]);

const out = {
  _note: 'SEN-C-775 (R14, C-748 final §6, owner SEN-Q-1201): fruit trees (lemon, apple, avocado; saplings at Jasmine\'s one at a time, farm and Farming level, ×1.1 a tree of that kind; fruit every 1/2/3 player days after the 04:00 turn, hanging twice; picking 1 Energy and 2 Farming experience a fruit; SEN-C-776: a sapling is no kept blueprint, planting takes it from the bag and the parcel\'s land; SEN-C-800, owner SEN-Q-1296 A: demolishing gives back a fifth of the sapling\'s price then, coins only, and its ripe fruit) and fertilizer (Farming 6, 5 coins a cell, 25 % more at harvest, the share of a fruit by the 0–99 throw made when spread: the server\'s random source, here its fallback hash32 of parcel, cell, planting and spreading time; a save without a throw by hash32 of the cell and planting time). C-775#48: a sapling goes down from its Farming level; a pick keeps the part of a round unless the tree hung full. Each case runs through server/src/parcels/farm.ts (server/test/parcels/farm2.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_orchard.gd); both must give `expect`. Generated by tools/dev/dynamic_farm/orchard_cases.ts.',
  cases: cases.map(([name, farm, commands, now]) => {
    const r = applyFarmCommands(rules, structuredClone(farm) as unknown as ParcelFarmState, commands, now);
    return { name, farm, commands, now, expect: r.ok ? { ok: true, buildings: r.state.buildings, crops: r.state.crops, bag: r.state.bag, coins: r.state.coins,
      energy: r.state.energy, skills: r.state.skills ?? null } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} } };
  }),
};
writeFileSync(OUT, `${JSON.stringify(out, null, 1)}\n`);
console.log(`${out.cases.length} cases written to ${OUT}`);
