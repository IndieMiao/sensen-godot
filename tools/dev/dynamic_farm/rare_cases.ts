/**
 * SEN-C-780 (R41, C-748 final §12): writes tests/dynamic_farm/fixtures/rare_cases.json, the rare-material cases both sides run (server
 * test/parcels/rare.test.ts, client tests/dynamic_farm/test_rare.gd): a roll per harvested cell, fruit and settled cast from content Lv8,
 * nothing below it; the 150th try without one always gives one and each rare material counts its own; the golden pumpkin sown with a
 * gold seed from Farming Lv11; the workbench's amber lamp, bell chime and pearl hairpin, made again and again; rare materials do not sell.
 * No server random source here, so the rolls are hash32 of the parcel and the save's roll count (rare.ts), the same on both sides.
 * Each `expect` is what the server rules (assets/farm/data/dynamic_farm.json) give; rerun after changing those numbers and review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/rare_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';
import type { SkillId } from '../../../server/src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'rare_cases.json');
/** 2026-11-23 04:00 UTC. */
const T0 = 1795406400000;
const HOUR = 3_600_000;
const DAY = 24 * HOUR;
const PARCEL = 'p-rare';
type Farm = Record<string, unknown>;

const xpAt = (id: SkillId, level: number): number => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const building = (id: number, type: string, x: number, y: number, extra: Farm = {}) => ({ id, type, model: rules.buildings[type].model, x, y,
  width: rules.buildings[type].width, depth: rules.buildings[type].depth, rotation: 0, built_at: T0 - DAY, ...extra });
const WELL = building(1, 'well', 30, 30);
const BENCH = building(4, 'workbench', 8, 0);
/** A farm at Lv12 with these skill levels, 500 coins, a well, a workbench, three tilled cells and `bag`. */
const base = (skills: Partial<Record<SkillId, number>>, bag: Record<string, number> = {}, change: Farm = {}): Farm => ({
  v: 1, buildings: [WELL, BENCH], house: null, cleared: [], tilled: ['1,1', '2,1', '3,1'], crops: {}, bag: { hoe_starter: 1, pail: 1, ...bag },
  welcomed_at: T0 - 30 * DAY, coins: 500, sales: 3, gathered: {}, blueprints_claimed: {}, energy: { value: 200, at: T0, rested_on: null },
  drops: [], drop_seq: 0, pail_water: 3, grants: { watering: T0 - DAY, barn_corn: T0 - DAY }, level: 12, requests_done: 0,
  skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, lv]) => [id, xpAt(id as SkillId, lv!)])), firsts: [] }, ...change,
});
/** `crop` ripe on the cells `cells`. */
const ripe = (crop: string, cells: string[]) => Object.fromEntries(cells.map(cell => [cell, { crop, planted_at: T0 - DAY, ripe_at: T0 - HOUR, watered_at: T0 - DAY }]));
const harvest = (cell: string): FarmCommand => ({ type: 'harvest', cell });
const craft = (c: string, count = 1): FarmCommand => ({ type: 'craft', building: 4, craft: c, count });
/** A tree of `type` with every fruit hanging (two days since it was last picked). */
const tree = (type: string) => building(9, type, 20, 20, { fruit_day: Math.floor(T0 / DAY) - 10 });
/** A cast already bitten at the night rail (Fishing Lv9 spot) or the dock, not reeled: `cancel_line` gives it up. */
const cast = (site: string, bite_at: number): Farm => ({ cast: { at: T0 - 60_000, bite_at, hook_ms: 1500, rarity: 1, seed: 12345, bait: null,
  rod: 'rod_carbon', spot: [8.5, 1.0], site }, casts: 9, caught: {}, landed_at: null, gifted_at: T0 - DAY, bought: { day: null, counts: {} },
  last: null, bites: 9 });

const strawberries = ripe('crop_strawberry', ['1,1', '2,1', '3,1']);
const cases: [string, Farm, FarmCommand[], number][] = [
  // Content Lv8 and up roll; below it nothing is counted (R41).
  ['a carrot (Farming content Lv1): no roll, no count', base({ farming: 8 }, {}, { crops: ripe('crop_carrot', ['1,1']) }), [harvest('1,1')], T0],
  ['cotton (content Lv7): still no roll', base({ farming: 8 }, {}, { crops: ripe('crop_cotton', ['1,1']) }), [harvest('1,1')], T0],
  ['three strawberries (content Lv8, 1%): three rolls for a gold seed', base({ farming: 8 }, {}, { crops: strawberries }),
    [harvest('1,1'), harvest('2,1'), harvest('3,1')], T0],
  ['an artichoke (content Lv16, 3%): one roll', base({ farming: 16 }, {}, { crops: ripe('crop_artichoke', ['1,1']) }), [harvest('1,1')], T0],
  // The roll: hash32 % 10000 below the chance in basis points (roll 33 is 58, roll 48 is 263).
  ['a lucky roll (58 of 10000) on a strawberry: a gold seed before the pity, its count starts again', base({ farming: 8 }, {},
    { crops: ripe('crop_strawberry', ['1,1']), rare: { since: { gold_seed: 20 }, rolls: 33 } }), [harvest('1,1')], T0],
  ['roll 263 of 10000: no gold seed from a strawberry (1%)', base({ farming: 8 }, {},
    { crops: ripe('crop_strawberry', ['1,1']), rare: { since: { gold_seed: 20 }, rolls: 48 } }), [harvest('1,1')], T0],
  ['roll 263 of 10000: a gold seed from an artichoke (3%)', base({ farming: 16 }, {},
    { crops: ripe('crop_artichoke', ['1,1']), rare: { since: { gold_seed: 20 }, rolls: 48 } }), [harvest('1,1')], T0],
  // The pity (R41: 149 in a row without one, the next always gives one).
  ['149 strawberries without a gold seed: the 150th gives one, the count starts again', base({ farming: 8 }, {},
    { crops: ripe('crop_strawberry', ['1,1']), rare: { since: { gold_seed: 149 }, rolls: 149 } }), [harvest('1,1')], T0],
  ['148 without: the 149th rolls as usual', base({ farming: 8 }, {},
    { crops: ripe('crop_strawberry', ['1,1']), rare: { since: { gold_seed: 148 }, rolls: 148 } }), [harvest('1,1')], T0],
  ['each rare material counts its own: pearls at 149 leave the gold seed count alone', base({ farming: 8 }, {},
    { crops: ripe('crop_strawberry', ['1,1']), rare: { since: { pearl: 149 }, rolls: 400 } }), [harvest('1,1')], T0],
  // A fruit is a try each (R41: “收一个果子”).
  ['an apple tree (content Lv10): ten apples, ten rolls', base({ farming: 10 }, {}, { buildings: [WELL, BENCH, tree('apple_tree')] }),
    [{ type: 'pick_fruit', building: 9 }], T0],
  ['a lemon tree (content Lv6): no roll', base({ farming: 10 }, {}, { buildings: [WELL, BENCH, tree('lemon_tree')] }),
    [{ type: 'pick_fruit', building: 9 }], T0],
  // A settled cast at a spot from Lv8 (the night rail, Lv9) rolls for a pearl; one reeled in before the bite does not.
  ['a bitten cast given up at the night rail (Lv9): a roll for a pearl', base({ fishing: 9 }, { rod_carbon: 1 },
    { fishing: cast('night_rail', T0 - 1000), rare: { since: { pearl: 149 }, rolls: 149 } }), [{ type: 'cancel_line' }], T0],
  ['reeled in before the bite: Energy back, no roll', base({ fishing: 9 }, { rod_carbon: 1 },
    { fishing: cast('night_rail', T0 + 5000), rare: { since: { pearl: 149 }, rolls: 149 } }), [{ type: 'cancel_line' }], T0],
  ['the deep water spot (Lv7): no roll', base({ fishing: 9 }, { rod_carbon: 1 },
    { fishing: cast('deep_water', T0 - 1000), rare: { since: { pearl: 149 }, rolls: 149 } }), [{ type: 'cancel_line' }], T0],
  // The golden pumpkin (§6, §12): a gold seed a cell, Farming 11, 4 hours, sold for 300.
  ['a gold seed at Farming Lv10: SKILL_LOW, nothing changes', base({ farming: 10 }, { gold_seed: 2 }), [{ type: 'sow', cell: '1,1', crop: 'crop_golden_pumpkin' }], T0],
  ['a gold seed at Farming Lv11: sown, watered, ripe in 4 hours', base({ farming: 11 }, { gold_seed: 2 }),
    [{ type: 'sow', cell: '1,1', crop: 'crop_golden_pumpkin' }, { type: 'water', cell: '1,1' }], T0],
  ['a golden pumpkin harvested (content Lv11) and sold for 300', base({ farming: 11 }, {}, { crops: ripe('crop_golden_pumpkin', ['1,1']) }),
    [harvest('1,1'), { type: 'sell', item: 'crop_golden_pumpkin', count: 1 }], T0],
  ['rare materials do not sell', base({ farming: 11 }, { gold_seed: 1 }), [{ type: 'sell', item: 'gold_seed', count: 1 }], T0],
  // The workbench (§12): made again and again from one rare material each; the one-off tools as batch 4.
  ['an amber lamp at Crafting 9: one amber', base({ crafting: 9 }, { amber: 2 }), [craft('amber_lamp')], T0],
  ['an amber lamp at Crafting 8: SKILL_LOW', base({ crafting: 8 }, { amber: 2 }), [craft('amber_lamp')], T0],
  ['two bell chimes at Crafting 10, then a third: the bells run out', base({ crafting: 10 }, { lucky_bell: 2 }), [craft('bell_chime', 2), craft('bell_chime')], T0],
  ['pearl hairpins again and again, sold for 280 each', base({ crafting: 11 }, { pearl: 3 }),
    [craft('pearl_hairpin'), craft('pearl_hairpin', 2), { type: 'sell', item: 'pearl_hairpin', count: 3 }], T0],
  ['the pearl rod once at Crafting 12: four pearls and 20 Timber; a second is refused (ALREADY_OWNED)', base({ crafting: 12 }, { pearl: 8, wood: 40 }), [craft('rod_pearl'), craft('rod_pearl')], T0],
  ['the gold sickle at farm Lv11 and Crafting 13: four gold seeds', base({ crafting: 13 }, { gold_seed: 4, wood: 20, iron_ingot: 10 }), [craft('gold_sickle')], T0],
];

const out = {
  _note: 'SEN-C-780 (R41, C-748 final §12, owner SEN-Q-1201 A): rare materials from content Lv8 at 1% + 0.25% a level, the 150th try always gives one, each counted on its own; the golden pumpkin from a gold seed; the amber lamp, bell chime and pearl hairpin at the workbench. Each case runs through server/src/parcels/farm.ts (server/test/parcels/rare.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_rare.gd) with parcel_id `p-rare` and no server random source; both must give `expect`. Generated by tools/dev/dynamic_farm/rare_cases.ts.',
  parcel_id: PARCEL,
  cases: cases.map(([name, farm, commands, now]) => {
    const r = applyFarmCommands(rules, structuredClone(farm) as unknown as ParcelFarmState, commands, now, { parcel_id: PARCEL });
    return { name, farm, commands, now, expect: r.ok ? { ok: true, bag: r.state.bag, coins: r.state.coins, crops: r.state.crops, rare: r.state.rare ?? null }
      : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} } };
  }),
};
writeFileSync(OUT, `${JSON.stringify(out, null, 1)}\n`);
for (const c of out.cases) console.log(c.expect.ok ? 'ok  ' : `${String(c.expect.code).padEnd(4)}`, c.name, c.expect.ok ? JSON.stringify(c.expect.rare) : '');
console.log(`${out.cases.length} cases written to ${OUT}`);
