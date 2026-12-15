/**
 * SEN-C-816: writes tests/dynamic_farm/fixtures/animal_bag_cases.json, the shared cases of animals in and out of the bag
 * (design SEN-C-784 v5, owner SEN-Q-1283 A, SEN-Q-1254 A): buy_animal into the bag (the quota, buy.max, counts the houses on
 * every parcel and the bag), place_animal (a house holds what its level allows, SEN-C-795), stow_animal, a demolished house's animals into the bag (even one), and SEN-C-600's stored_animals
 * read into the bag, and farm Lv2's gift hen into the bag (a house is built empty; design SEN-C-784 §3, SEN-C-771 rule 5).
 * SEN-C-825: a buy is a whole batch (R15).
 * Every `expect` is the server's (server/src/parcels/farm.ts on the shipped rules);
 * server/test/parcels/livestock_bag.test.ts and tests/dynamic_farm/test_bag_animals_page.gd (the client's
 * modules/dynamic_farm/parcel_farm.gd) both check them. Rerun after the rules change and review the diff.
 *
 *   cd server && pnpm exec tsx ../tools/dev/dynamic_farm/animal_bag_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type DropState, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const FILE = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'animal_bag_cases.json');
const T0 = 1795406400000;
const MIN = 60_000;

const coop = (id: number, animals: string[]) => ({ id, type: 'coop', model: 'chicken_yard', x: 20, y: 20 + id * 10, width: 7, depth: 5,
  rotation: 1, built_at: T0 - MIN, animals });
const barn = (id: number, animals: string[]) => ({ id, type: 'barn', model: 'cow_barn', x: 40, y: 20, width: 11, depth: 6, rotation: 0,
  built_at: T0 - MIN, animals, cutouts: [[0, 0, 2, 2]] });
const pen = (id: number, animals: string[]) => ({ id, type: 'sheep_pen', model: 'sheep_pen', x: 60, y: 20, width: 6, depth: 6, rotation: 0,
  built_at: T0 - MIN, animals });
const well = (id: number) => ({ id, type: 'well', model: 'well', x: 5, y: 5, width: 2, depth: 2, rotation: 0, built_at: T0 - MIN });
const hens = (n: number) => Array.from({ length: n }, (_, i) => i % 2 ? 'hen_brown' : 'hen_white');
const egg = (id: number, building: number, animal: number, readyIn: number): DropState =>
  ({ id, item: 'egg', amount: 1, building, animal, spot: id % 10, ready_at: T0 + readyIn });

const ranchingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.ranching.xp[level - 2];
/** A farm at Lv15 and Ranching 15 (no gate), welcomed a week ago (no newbie meals), with `extra` on top. */
function farm(buildings: unknown[], extra: Partial<ParcelFarmState> & Record<string, unknown> = {}): ParcelFarmState {
  return {
    v: 1, buildings, house: null, cleared: [], tilled: [], crops: {}, bag: {}, welcomed_at: T0 - 7 * 86_400_000, coins: 0, sales: 3,
    gathered: {}, blueprints_claimed: { coop: T0 - 3_600_000, barn: T0 - 3_600_000 }, energy: { value: 200, at: T0, rested_on: null },
    drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 15, requests_done: 15,
    skills: { xp: { ranching: ranchingAt(15) }, firsts: [] }, ...extra,
  } as unknown as ParcelFarmState;
}
const buy = (building: number): FarmCommand => ({ type: 'buy_animal', building });
const place = (building: number): FarmCommand => ({ type: 'place_animal', building });
const stow = (building: number): FarmCommand => ({ type: 'stow_animal', building });
const putCoop: FarmCommand = { type: 'place_building', building: 'coop', x: 20, y: 30, rotation: 1 };

const cases: { name: string; farm: ParcelFarmState; commands: FarmCommand[] }[] = [
  { name: 'the bought batch goes into the bag, the coop as it was; the 2nd–3rd chickens\' price (SEN-C-825: 140 coins, 10 carrots)',
    farm: farm([coop(1, hens(1))], { bag: { crop_carrot: 10 }, coins: 140 }), commands: [buy(1)] },
  { name: 'the price counts the bag too: 2 in the coop and 1 in the bag buy the 4th–6th (360 coins)',
    farm: farm([coop(1, hens(2))], { bag: { crop_carrot: 15 }, coins: 360, bag_animals: { coop: ['hen_brown'] } }), commands: [buy(1)] },
  { name: 'the quota (buy.max) counts the bag: 6 in the coop and 8 in the bag, ANIMAL_LIMIT',
    farm: farm([coop(1, hens(6))], { bag: { crop_carrot: 50 }, coins: 5000, bag_animals: { coop: hens(8) } }), commands: [buy(1)] },
  { name: 'the quota counts every coop of the parcel',
    farm: farm([coop(1, hens(6)), coop(2, hens(6))], { bag: { crop_carrot: 50 }, coins: 5000, bag_animals: { coop: hens(2) } }), commands: [buy(2)] },
  { name: 'the quota counts the player\'s other parcels (other_animals, filled by the server)',
    farm: farm([coop(1, hens(4))], { bag: { crop_carrot: 50 }, coins: 5000, bag_animals: { coop: hens(2) }, other_animals: { coop: 8 } }),
    commands: [buy(1)] },
  { name: 'four short of the quota with other parcels: the 11th–14th hens at their batch price',
    farm: farm([coop(1, hens(4))], { bag: { crop_carrot: 50 }, coins: 5000, other_animals: { coop: 6, barn: 2 } }), commands: [buy(1)] },
  { name: 'an old save one short of the quota (bought one at a time): the one left of its batch at its share',
    farm: farm([coop(1, hens(4))], { bag: { crop_carrot: 50 }, coins: 5000, other_animals: { coop: 9, barn: 2 } }), commands: [buy(1)] },
  { name: 'a barn\'s first cow, bought into the bag, then placed',
    farm: farm([barn(2, [])], { coins: 200 }), commands: [buy(2), place(2)] },
  { name: 'placed: the first in the bag goes in, after the coop\'s hens',
    farm: farm([coop(1, hens(2))], { bag_animals: { coop: ['hen_brown', 'hen_white'], barn: ['cow'] } }), commands: [place(1)] },
  { name: 'the last one placed: its kind leaves the bag\'s animals',
    farm: farm([coop(1, hens(2))], { bag_animals: { coop: ['hen_brown'] } }), commands: [place(1)] },
  { name: 'a full coop: HOUSE_FULL with its 6',
    farm: farm([coop(1, hens(6))], { bag_animals: { coop: ['hen_brown'] } }), commands: [place(1)] },
  { name: 'none of the kind in the bag: NO_ANIMAL',
    farm: farm([coop(1, hens(1))], { bag_animals: { barn: ['cow'] } }), commands: [place(1)] },
  { name: 'placing into a well: NOT_LIVESTOCK; into nothing: NO_BUILDING',
    farm: farm([well(4)], { bag_animals: { coop: ['hen_brown'] } }), commands: [place(4)] },
  { name: 'no such house: NO_BUILDING',
    farm: farm([coop(1, hens(1))], { bag_animals: { coop: ['hen_brown'] } }), commands: [place(9)] },
  { name: 'taken back: the coop\'s last hen into the bag, its laid egg with it (Ranching), its meal in progress lost, its queued meal to another hen',
    farm: farm([coop(1, hens(3))], { drop_seq: 6, drops: [egg(1, 1, 0, 10 * MIN), egg(2, 1, 2, -MIN), egg(3, 1, 2, 20 * MIN),
      egg(4, 1, 2, 50 * MIN), egg(5, 1, 1, -2 * MIN), egg(6, 1, 1, 40 * MIN)] }), commands: [stow(1)] },
  { name: 'the only hen taken back: its queued meals go back to the bag as carrots',
    farm: farm([coop(1, hens(1))], { drop_seq: 3, drops: [egg(1, 1, 0, 10 * MIN), egg(2, 1, 0, 40 * MIN), egg(3, 1, 0, 70 * MIN)] }),
    commands: [stow(1)] },
  { name: 'an empty coop: NO_ANIMALS',
    farm: farm([coop(1, [])]), commands: [stow(1)] },
  { name: 'taken back then placed again: the bag goes first in, first out',
    farm: farm([coop(1, hens(2)), coop(2, [])], { bag_animals: { coop: ['hen_white'] } }), commands: [stow(1), place(2), place(2)] },
  { name: 'a demolished coop with one hen: the hen into the bag (SEN-Q-1254 A)',
    farm: farm([coop(1, hens(1)), well(4)]), commands: [{ type: 'save_layout', moves: [], demolish: [1] }] },
  { name: 'a demolished pen with three sheep: all into the bag after the one there',
    farm: farm([pen(3, ['sheep', 'sheep', 'sheep'])], { bag_animals: { sheep_pen: ['sheep'] } }), commands: [{ type: 'save_layout', moves: [], demolish: [3] }] },
  { name: 'SEN-C-600\'s stored herds are read into the bag, after the bag\'s own, and are not kept',
    farm: farm([pen(3, [])], { bag_animals: { sheep_pen: ['sheep'] }, stored_animals: { sheep_pen: [['sheep', 'sheep']], barn: [['cow']] } }),
    commands: [place(3)] },
  { name: 'a coop demolished with its 6 hens and built again: it goes down empty, the hens in the bag (the quota)',
    farm: farm([coop(1, hens(6))], { bag: { wood: 500, stone: 500 }, coins: 100000 }),
    commands: [{ type: 'save_layout', moves: [], demolish: [1] }, putCoop] },
  { name: 'a hen in the bag: a new coop goes down empty',
    farm: farm([], { bag: { wood: 500, stone: 500 }, coins: 100000, bag_animals: { coop: ['hen_brown'] } }), commands: [putCoop] },
  { name: 'no chicken anywhere: a new coop goes down empty all the same (building gives no animal, SEN-C-771 rule 5)',
    farm: farm([], { bag: { wood: 500, stone: 500 }, coins: 100000 }), commands: [putCoop] },
  { name: 'every hen taken back into the bag, then the farm levels up: the empty coop stays empty, nothing given',
    farm: farm([coop(1, [])], { level: 3, bag_animals: { coop: hens(6) }, bag: { crop_corn: 6, egg: 10, wood: 15, stone: 11 }, coins: 350 }),
    commands: [{ type: 'upgrade_farm' }] },
  { name: 'farm Lv2 (chickens open) gives one hen into the bag; the two empty coops stay empty',
    farm: farm([coop(1, []), coop(2, [])], { level: 1, skills: { xp: {}, firsts: [] }, bag: { crop_carrot: 5, crop_wheat: 5 }, coins: 100 }),
    commands: [{ type: 'upgrade_farm' }] },
  { name: 'farm Lv2 with no coop yet: the hen waits in the bag',
    farm: farm([], { level: 1, skills: { xp: {}, firsts: [] }, bag: { crop_carrot: 5, crop_wheat: 5 }, coins: 100 }),
    commands: [{ type: 'upgrade_farm' }] },
  { name: 'farm Lv2\'s hen placed into the coop built before it',
    farm: farm([coop(1, [])], { level: 1, skills: { xp: {}, firsts: [] }, bag: { crop_carrot: 5, crop_wheat: 5 }, coins: 100 }),
    commands: [{ type: 'upgrade_farm' }, place(1)] },
  { name: 'a placed hen is fed and lays as the others',
    farm: farm([coop(1, hens(1))], { bag: { crop_carrot: 2 }, bag_animals: { coop: ['hen_brown'] } }),
    commands: [place(1), { type: 'feed', building: 1, count: 2 }] },
];

const out = cases.map(c => {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, T0);
  const expect = r.ok
    ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag,
      bag_animals: r.state.bag_animals ?? {}, coins: r.state.coins, skills: r.state.skills ?? {} }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  return { name: c.name, farm: c.farm, commands: c.commands, now: T0, expect };
});

const note = 'SEN-C-816 animals in and out of the bag (design SEN-C-784 v5, owner SEN-Q-1283 A; SEN-Q-1254 A): a bought animal goes '
  + 'into bag_animals (the quota and the price count the houses and the bag); place_animal puts the kind\'s first in the bag into a '
  + 'house (HOUSE_FULL, NO_ANIMAL); stow_animal takes a house\'s last one back (what it laid with it, its meal in progress lost, its '
  + 'queued meals to the others or back as feed); a demolished house\'s animals all go into the bag; SEN-C-600\'s stored_animals are read '
  + 'into the bag; a house goes down empty, and the farm level that opens a kind gives its starting animals into the bag. Each case runs through server/src/parcels/farm.ts (server/test/parcels/livestock_bag.test.ts) and '
  + 'modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_bag_animals_page.gd); both must give `expect`. Generated by '
  + 'tools/dev/dynamic_farm/animal_bag_cases.ts.';
writeFileSync(FILE, JSON.stringify({ _note: note, cases: out }, null, 1) + '\n');
console.log(`${out.length} cases -> ${FILE}`);
