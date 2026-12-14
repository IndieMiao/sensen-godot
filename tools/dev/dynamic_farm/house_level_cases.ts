/**
 * SEN-C-795: writes tests/dynamic_farm/fixtures/house_level_cases.json, the shared cases of a livestock building's own level (R17 per
 * building, owner SEN-Q-1231 / SEN-Q-1254 A; SEN-C-771 v2 rules 1–3, 6, 8): `upgrade_building` on one building, its level's
 * capacity for `place_animal` (SEN-C-816: bought animals wait in the bag; the quota is the player's, buy.max), the level's bonus
 * on `feed` and a fifth of its upgrades back on a demolish (SEN-C-800's `save_layout`). Every `expect` is the
 * server's (server/src/parcels/farm.ts on the shipped rules, assets/farm/data/dynamic_farm.json); server/test/parcels/house_levels.test.ts
 * and tests/dynamic_farm/test_house_levels.gd both check them. Rerun after the rules change and review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/house_level_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const FILE = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'house_level_cases.json');
const T0 = 1797220800000;
const HOUR = 3_600_000;

const hens = (n: number) => Array.from({ length: n }, (_, i) => i % 2 ? 'hen_brown' : 'hen_white');
const coop = (id: number, x: number, animals: string[], level?: number) => ({ id, type: 'coop', model: 'chicken_yard', x, y: 4, width: 7, depth: 5,
  rotation: 0, built_at: T0 - HOUR, animals, ...(level ? { level } : {}) });
const barn = (id: number, animals: string[], level?: number) => ({ id, type: 'barn', model: 'cow_barn', x: 30, y: 20, width: 11, depth: 6, rotation: 0,
  built_at: T0 - HOUR, animals, cutouts: [[0, 0, 2, 2]], ...(level ? { level } : {}) });
const pen = (id: number, animals: string[], level?: number) => ({ id, type: 'sheep_pen', model: 'sheep_pen', x: 4, y: 20, width: 6, depth: 6,
  rotation: 0, built_at: T0 - HOUR, animals, ...(level ? { level } : {}) });
const ranchingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.ranching.xp[level - 2];

/** A farm at `level` with Ranching 15, past the newbie hours (a hen 30 minutes an egg). */
function farm(buildings: unknown[], bag: Record<string, number>, coins: number, level = 15): ParcelFarmState {
  return {
    v: 1, buildings, house: null, cleared: [], tilled: [], crops: {}, bag, welcomed_at: T0 - 10 * 24 * HOUR, coins, sales: 3,
    gathered: {}, blueprints_claimed: { barn: T0 - HOUR, sheep_pen: T0 - HOUR }, energy: { value: 400, at: T0, rested_on: null }, drops: [],
    drop_seq: 0, pail_water: 0, grants: {}, level, requests_done: 15, skills: { xp: { ranching: ranchingAt(15) }, firsts: [] },
  } as unknown as ParcelFarmState;
}
const up = (building: number): FarmCommand => ({ type: 'upgrade_building', building });
const place = (building: number): FarmCommand => ({ type: 'place_animal', building });
/** `f` with animals of each kind waiting in the bag (SEN-C-816). */
const inBag = (f: ParcelFarmState, animals: Record<string, string[]>): ParcelFarmState => ({ ...f, bag_animals: animals });

const cases: { name: string; farm: ParcelFarmState; commands: FarmCommand[]; now: number }[] = [
  { name: 'a Lv1 coop goes to Lv2 for 2,400 coins, 30 Timber and 20 Stone; the other coop stays Lv1',
    farm: farm([coop(1, 2, hens(6)), coop(2, 12, hens(6))], { wood: 31, stone: 20 }, 2500), commands: [up(2)], now: T0 },
  { name: 'Lv2 to Lv3: 9,000 coins, 60 Timber and 40 Stone, the same with three coops standing',
    farm: farm([coop(1, 2, hens(1)), coop(2, 12, hens(1), 2), coop(3, 22, hens(1))], { wood: 60, stone: 40 }, 9000), commands: [up(2)], now: T0 },
  { name: 'a Lv3 coop is the top: BUILDING_MAX_LEVEL',
    farm: farm([coop(1, 2, hens(1), 3)], { wood: 99, stone: 99 }, 99_999), commands: [up(1)], now: T0 },
  { name: 'below farm Lv9 the coop\'s Lv2 waits: CONDITION_NOT_MET',
    farm: farm([coop(1, 2, hens(1))], { wood: 99, stone: 99 }, 99_999, 8), commands: [up(1)], now: T0 },
  { name: 'short of Stone: NOT_ENOUGH before the coins',
    farm: farm([barn(1, ['cow'])], { wood: 50, stone: 39 }, 0), commands: [up(1)], now: T0 },
  { name: 'short of coins: NOT_ENOUGH_COINS, nothing taken',
    farm: farm([pen(1, ['sheep'])], { wood: 50, stone: 50 }, 5999), commands: [up(1)], now: T0 },
  { name: 'a cottage has no levels: NOT_UPGRADABLE',
    farm: farm([{ id: 1, type: 'cottage', model: 'cottage', x: 2, y: 2, width: 3, depth: 3, rotation: 0, built_at: T0 - HOUR }], {}, 99_999),
    commands: [up(1)], now: T0 },
  { name: 'a Lv1 coop with 6 hens is full: HOUSE_FULL max 6',
    farm: inBag(farm([coop(1, 2, hens(6))], {}, 0), { coop: ['hen_brown'] }), commands: [place(1)], now: T0 },
  { name: 'a Lv2 coop takes a 7th hen from the bag',
    farm: inBag(farm([coop(1, 2, hens(6), 2)], {}, 0), { coop: ['hen_brown', 'hen_white'] }), commands: [place(1)], now: T0 },
  { name: 'a Lv2 coop is full at 10: HOUSE_FULL max 10',
    farm: inBag(farm([coop(1, 2, hens(10), 2)], {}, 0), { coop: ['hen_brown'] }), commands: [place(1)], now: T0 },
  { name: 'a Lv3 barn takes a 7th cow; a Lv2 pen a 9th sheep',
    farm: inBag(farm([barn(1, Array(6).fill('cow'), 3), pen(2, Array(8).fill('sheep'), 2)], {}, 0), { barn: ['cow'], sheep_pen: ['sheep'] }),
    commands: [place(1), place(2)], now: T0 },
  { name: 'feeding a Lv1, a Lv2 and a Lv3 coop 20 meals each: the extra eggs only in the upgraded ones',
    farm: farm([coop(1, 2, hens(1)), coop(2, 12, hens(1), 2), coop(3, 22, hens(1), 3)], { crop_carrot: 60 }, 0),
    commands: [1, 2, 3].map(id => ({ type: 'feed', building: id, count: 20 }) as FarmCommand), now: T0 },
  { name: 'feeding a Lv3 barn: a milk sometimes 2',
    farm: farm([barn(1, Array(8).fill('cow'), 3)], { crop_corn: 200 }, 0), commands: [{ type: 'feed', building: 1, count: 40 }], now: T0 },
  { name: 'demolishing an empty Lv3 coop (SEN-C-800 save_layout) gives a fifth of the coop and of its two upgrades (2,280 coins, 18 Timber, 12 Stone)',
    farm: farm([coop(1, 2, [], 3)], {}, 0), commands: [{ type: 'save_layout', moves: [], demolish: [1] }], now: T0 },
  { name: 'demolishing an empty Lv2 sheep pen, a second standing: its ×1.25 price\'s fifth plus 1,200 coins, 10 Timber, 10 Stone',
    farm: farm([pen(1, [], 2), pen(2, ['sheep'])], {}, 0), commands: [{ type: 'save_layout', moves: [], demolish: [1] }], now: T0 },
  { name: 'upgrading leaves the laying eggs as they are; the next meal gets the bonus',
    farm: { ...farm([coop(1, 2, hens(1))], { wood: 30, stone: 20, crop_carrot: 30 }, 2400),
      drops: [{ id: 1, item: 'egg', amount: 1, building: 1, animal: 0, spot: 0, ready_at: T0 + 1_800_000 }], drop_seq: 1 } as ParcelFarmState,
    commands: [up(1), { type: 'feed', building: 1, count: 19 }], now: T0 },
  { name: 'SEN-C-816: a Lv3 coop\'s 14 hens kept (SEN-C-600 stored_animals) are read into the bag; a coop built again is Lv1 and goes down empty',
    farm: { ...farm([], { wood: 8, stone: 4 }, 0), stored_animals: { coop: [hens(14)] } } as ParcelFarmState,
    commands: [{ type: 'place_building', building: 'coop', x: 2, y: 4, rotation: 0 }], now: T0 },
  { name: 'SEN-C-816: from 14 hens in the bag a new Lv1 coop takes 6, the other 8 wait there',
    farm: inBag(farm([coop(1, 2, [])], {}, 0), { coop: hens(14) }), commands: [1, 2, 3, 4, 5, 6].map(() => place(1)), now: T0 },
];

const out = cases.map(c => {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
  const expect = r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, coins: r.state.coins, bag: r.state.bag,
    ...(r.state.bag_animals ? { bag_animals: r.state.bag_animals } : {}) }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  return { ...c, expect };
});
writeFileSync(FILE, `${JSON.stringify({ _note: 'SEN-C-795: generated by tools/dev/dynamic_farm/house_level_cases.ts from the server rules; R17 per building (SEN-Q-1254 A).', cases: out }, null, 1)}\n`);
console.log(`${out.length} cases`);
for (const c of out) console.log('  ', c.expect.ok ? 'ok              ' : String((c.expect as { code: string }).code).padEnd(16), c.name);
