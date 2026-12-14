/**
 * SEN-C-601: writes tests/dynamic_farm/fixtures/animal_buy_cases.json, the shared cases of `buy_animal` (SEN-C-600's
 * server command, the client's prediction in modules/dynamic_farm/parcel_farm.gd). Every `expect` is the server's
 * (server/src/parcels/farm.ts on the shipped rules, assets/farm/data/dynamic_farm.json, the owner's SEN-Q-957 table);
 * server/test/parcels/livestock_buy.test.ts and tests/dynamic_farm/test_animals_sheet.gd both check them. Rerun after
 * the rules change and review the diff.
 * SEN-C-775 (R15): the first animal of an empty barn or pen (buy.first) from the farm level and Ranching level it opens at, every
 * next one at its own Ranching level (buy.prices[].ranching); the gates come after the limit and before the feed and coins.
 * SEN-C-816 (design SEN-C-784 v5 §3): a bought animal goes into the bag (bag_animals), the house as it was; the limit (the
 * quota) and the price count every one of the kind, in its houses and in the bag.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/animal_buy_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const FILE = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'animal_buy_cases.json');
const T0 = 1795406400000;

const coop = (animals: string[]) => ({ id: 1, type: 'coop', model: 'chicken_yard', x: 20, y: 20, width: 7, depth: 5, rotation: 1,
  built_at: T0 - 60_000, animals });
const barn = (animals: string[]) => ({ id: 2, type: 'barn', model: 'cow_barn', x: 30, y: 20, width: 11, depth: 6, rotation: 0,
  built_at: T0 - 60_000, animals, cutouts: [[0, 0, 2, 2]] });
const pen = (animals: string[]) => ({ id: 3, type: 'sheep_pen', model: 'sheep_pen', x: 20, y: 30, width: 6, depth: 6, rotation: 0,
  built_at: T0 - 60_000, animals });
const hens = (n: number) => Array.from({ length: n }, (_, i) => i % 2 ? 'hen_brown' : 'hen_white');
const many = (kind: string, n: number) => Array.from({ length: n }, () => kind);

const ranchingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.ranching.xp[level - 2];
/** A farm at `level` (default 15) with Ranching at `ranching` (default 15): no gate stands in the price and limit cases. */
function farm(buildings: unknown[], bag: Record<string, number>, coins: number, level = 15, ranching = 15): ParcelFarmState {
  return {
    v: 1, buildings, house: null, cleared: [], tilled: [], crops: {}, bag, welcomed_at: T0 - 86_400_000, coins, sales: 3,
    gathered: {}, blueprints_claimed: { coop: T0 - 3_600_000 }, energy: { value: 200, at: T0, rested_on: null }, drops: [],
    drop_seq: 0, pail_water: 0, grants: {}, level, requests_done: 15, skills: { xp: { ranching: ranchingAt(ranching) }, firsts: [] },
  } as unknown as ParcelFarmState;
}
/** `f` with animals of each kind waiting in the bag (SEN-C-816). */
const inBag = (f: ParcelFarmState, animals: Record<string, string[]>): ParcelFarmState => ({ ...f, bag_animals: animals });
const buy = (building: number): FarmCommand => ({ type: 'buy_animal', building });

const cases: { name: string; farm: ParcelFarmState; commands: FarmCommand[] }[] = [
  { name: 'the 2nd hen: 60 coins and 5 carrots, a brown hen into the bag (SEN-C-816)',
    farm: farm([coop(hens(1))], { crop_carrot: 7 }, 100), commands: [buy(1)] },
  { name: 'the 3rd hen costs 80 coins and is white',
    farm: farm([coop(hens(2))], { crop_carrot: 5 }, 80), commands: [buy(1)] },
  { name: 'the 6th hen costs 140 coins',
    farm: farm([coop(hens(5))], { crop_carrot: 5 }, 200), commands: [buy(1)] },
  { name: 'the 2nd cow: 200 coins and 10 corn',
    farm: farm([barn(['cow'])], { crop_corn: 12 }, 250), commands: [buy(2)] },
  { name: 'the 4th cow costs 400 coins',
    farm: farm([barn(many('cow', 3))], { crop_corn: 10 }, 400), commands: [buy(2)] },
  { name: 'the 2nd sheep: 100 coins and 6 Wild Herb, the last herbs leave the bag',
    farm: farm([pen(['sheep'])], { wild_herb: 6 }, 100), commands: [buy(3)] },
  { name: 'the 8th sheep costs 280 coins',
    farm: farm([pen(many('sheep', 7))], { wild_herb: 6 }, 300), commands: [buy(3)] },
  { name: 'two hens in one batch: 60 then 80 coins',
    farm: farm([coop(hens(1))], { crop_carrot: 10 }, 140), commands: [buy(1), buy(1)] },
  { name: 'the second of a batch short of coins: the batch is refused, nothing taken',
    farm: farm([coop(hens(1))], { crop_carrot: 10 }, 139), commands: [buy(1), buy(1)] },
  { name: 'six hens in the coop and eight in the bag: the quota (buy.max), ANIMAL_LIMIT with its 14',
    farm: inBag(farm([coop(hens(6))], { crop_carrot: 50 }, 5000), { coop: many('hen_brown', 8) }), commands: [buy(1)] },
  { name: 'six hens in the coop: under the quota, a full Lv1 coop still buys the 7th into the bag (SEN-C-795 capacity 6)',
    farm: farm([coop(hens(6))], { crop_carrot: 50 }, 5000), commands: [buy(1)] },
  { name: 'at the quota and short of feed and coins: the quota comes first',
    farm: inBag(farm([barn(many('cow', 4))], {}, 0), { barn: many('cow', 4) }), commands: [buy(2)] },
  { name: 'short of carrots: NOT_ENOUGH with have and need',
    farm: farm([coop(hens(2))], { crop_carrot: 2 }, 5000), commands: [buy(1)] },
  { name: 'short of feed and coins: the feed comes first',
    farm: farm([pen(['sheep', 'sheep'])], { wild_herb: 3 }, 10), commands: [buy(3)] },
  { name: 'short of coins: NOT_ENOUGH_COINS with coins and need',
    farm: farm([barn(['cow'])], { crop_corn: 10 }, 150), commands: [buy(2)] },
  { name: 'no such building: NO_BUILDING',
    farm: farm([coop(hens(1))], { crop_carrot: 10 }, 500), commands: [buy(9)] },
  { name: 'a bought hen, placed in the coop (SEN-C-816), is fed and lays as the others',
    farm: farm([coop(hens(1))], { crop_carrot: 7 }, 60),
    commands: [buy(1), { type: 'place_animal', building: 1 }, { type: 'feed', building: 1 }, { type: 'feed', building: 1 }] },
  { name: 'each kind buys its own animals',
    farm: farm([coop(hens(1)), barn(['cow']), pen(['sheep'])], { crop_carrot: 5, crop_corn: 10, wild_herb: 6 }, 360),
    commands: [buy(1), buy(2), buy(3)] },
  { name: 'SEN-C-775: the 3rd hen at Ranching 1', farm: farm([coop(hens(2))], { crop_carrot: 5 }, 80, 2, 1), commands: [buy(1)] },
  { name: 'SEN-C-775: the 4th hen needs Ranching 3 (SKILL_LOW)', farm: farm([coop(hens(3))], { crop_carrot: 5 }, 100, 4, 2), commands: [buy(1)] },
  { name: 'SEN-C-775: an empty barn\'s first cow at farm Lv4 and Ranching 3: 200 coins, no corn', farm: farm([barn([])], {}, 200, 4, 3), commands: [buy(2)] },
  { name: 'SEN-C-775: an empty barn at farm Lv3: the cows open at Lv4 (CONDITION_NOT_MET)', farm: farm([barn([])], {}, 500, 3, 5), commands: [buy(2)] },
  { name: 'SEN-C-775: an empty barn at Ranching 2: SKILL_LOW 3', farm: farm([barn([])], {}, 500, 4, 2), commands: [buy(2)] },
  { name: 'SEN-C-775: the 2nd cow needs Ranching 5', farm: farm([barn(['cow'])], { crop_corn: 10 }, 200, 9, 4), commands: [buy(2)] },
  { name: 'SEN-C-775: an empty pen\'s first sheep at farm Lv6 and Ranching 6: 100 coins', farm: farm([pen([])], {}, 100, 6, 6), commands: [buy(3)] },
  { name: 'SEN-C-775: the 2nd sheep needs Ranching 8', farm: farm([pen(['sheep'])], { wild_herb: 6 }, 100, 9, 7), commands: [buy(3)] },
  { name: 'SEN-C-775: the gate comes before the feed and coins', farm: farm([coop(hens(3))], {}, 0, 4, 2), commands: [buy(1)] },
  { name: 'SEN-C-775: an empty barn\'s first cow, placed (SEN-C-816), is fed and gives milk 2 hours later', farm: farm([barn([])], { crop_corn: 5 }, 200, 4, 3),
    commands: [buy(2), { type: 'place_animal', building: 2 }, { type: 'feed', building: 2 }] },
];

const out = cases.map(c => {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, T0);
  const expect = r.ok
    ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag, energy: r.state.energy, coins: r.state.coins,
      bag_animals: r.state.bag_animals ?? {} }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  return { name: c.name, farm: c.farm, commands: c.commands, now: T0, expect };
});

const note = 'SEN-C-601 buy_animal at Scott\'s (SEN-C-600 server, owner SEN-Q-957 prices and limits): one more animal for a built '
  + 'coop, barn or sheep pen for coins and its feed, refused in the order no building, full, feed, coins (SEN-C-599#19). SEN-C-775 (R15): '
  + 'an empty barn or pen buys its first animal (buy.first) once the farm and Ranching levels open it, each next one at its Ranching level; '
  + 'refused in the order no building, full, farm level (first only), Ranching, feed, coins. SEN-C-816: the bought one goes into the bag '
  + '(bag_animals); full is the quota (buy.max), every one of the kind in its houses and the bag, which the price counts too. Each case '
  + 'runs through server/src/parcels/farm.ts (server/test/parcels/livestock_buy.test.ts) and modules/dynamic_farm/parcel_farm.gd '
  + '(tests/dynamic_farm/test_animals_sheet.gd); both must give `expect`. Generated by tools/dev/dynamic_farm/animal_buy_cases.ts.';
writeFileSync(FILE, JSON.stringify({ _note: note, cases: out }, null, 1) + '\n');
console.log(`${out.length} cases -> ${FILE}`);
