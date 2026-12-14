/**
 * C-229: writes tests/dynamic_farm/fixtures/arrange_cases.json, the move and demolish cases both sides run (server
 * test/parcels/farm.test.ts, client tests/dynamic_farm/test_building_arrange.gd). Each `expect` is what the server rules
 * (assets/farm/data/dynamic_farm.json) give; rerun after changing a building's numbers and review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/arrange_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'arrange_cases.json');
const T0 = 1795406400000;
const MIN = 60_000;
type Farm = Record<string, unknown>;

const COTTAGE = { id: 1, type: 'cottage', model: 'cottage', x: 40, y: 40, width: 3, depth: 3, rotation: 0, built_at: T0 - 9000 };
const COOP = { id: 2, type: 'coop', model: 'chicken_yard', x: 20, y: 40, width: 7, depth: 5, rotation: 0, built_at: T0 - 8000,
  animals: ['hen_white', 'hen_brown', 'hen_white'] };
const BARN = { id: 3, type: 'barn', model: 'cow_barn', x: 20, y: 20, width: 11, depth: 6, rotation: 0, built_at: T0 - 7000,
  animals: ['cow', 'cow'], cutouts: [[0, 0, 2, 2]] };
const PEN = { id: 4, type: 'sheep_pen', model: 'sheep_pen', x: 40, y: 20, width: 6, depth: 6, rotation: 0, built_at: T0 - 6000,
  animals: ['sheep', 'sheep', 'sheep', 'sheep'] };
const WELL = { id: 5, type: 'well', model: 'well', x: 50, y: 50, width: 1, depth: 1, rotation: 0, built_at: T0 - 5000 };
const house = { model: 'cottage', x: 40, y: 40, width: 3, depth: 3, rotation: 0, built_at: T0 - 9000 };
const drop = (id: number, item: string, building: number, animal: number, spot: number, ready_at: number) =>
  ({ id, item, amount: 1, building, animal, spot, ready_at });

/** A level-3 yard with all five buildings standing. */
const yard = (change: Farm = {}): Farm => ({
  v: 1, buildings: [COTTAGE, COOP, BARN, PEN, WELL], house, cleared: [], tilled: ['60,60'], crops: { '60,60': { crop: 'crop_carrot',
    planted_at: T0 - 1000, ripe_at: T0 + 59_000, watered_at: T0 - 1000 } }, bag: { hoe_starter: 1, crop_carrot: 4, wood: 2 },
  welcomed_at: T0 - 86_400_000, coins: 50, sales: 1, gathered: {}, blueprints_claimed: { barn: T0 - 1000, sheep_pen: T0 - 1000 }, land_steps: 7,
  energy: { value: 30, at: T0, rested_on: null }, drops: [], drop_seq: 0, pail_water: 1, grants: {}, level: 3, requests_done: 0,
  ...change,
});
const move = (building: number, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'move_building', building, x, y, rotation });
/** SEN-C-800: the edit mode's Save, [building, x, y, rotation] moved and `demolish` taken down, judged as one final layout. */
const layout = (moves: [number, number, number, number][], demolish: number[] = []): FarmCommand =>
  ({ type: 'save_layout', moves: moves.map(([building, x, y, rotation]) => ({ building, x, y, rotation })), demolish });
const place = (building: string, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building, x, y, rotation });

const eggs = { drops: [drop(1, 'egg', 2, 0, 3, T0 - MIN), drop(2, 'egg', 2, 1, 6, T0 + MIN)], drop_seq: 2 };
const laid = { drops: [drop(1, 'egg', 2, 0, 3, T0 - MIN), drop(2, 'milk', 3, 0, 2, T0 - 2 * MIN), drop(3, 'wool', 4, 1, 5, T0 - 3 * MIN)], drop_seq: 3 };
/** The sheds with no animals (SEN-C-800's cases; SEN-C-816: a shed with animals is demolished too, its animals into the bag). */
const empty = (change: Farm = {}): Farm => yard({ buildings: [COTTAGE, { ...COOP, animals: [] }, { ...BARN, animals: [] }, { ...PEN, animals: [] }, WELL],
  ...change });

const cases: [string, Farm, FarmCommand[], number][] = [
  ...[0, 1, 2, 3].map(r => [`the coop moves and turns ${r * 90}°, its hens, eggs and timers with it, nothing spent`, yard(eggs),
    [move(2, 60, 30, r)], T0] as [string, Farm, FarmCommand[], number]),
  ['the cottage moves (D3: it moves, never demolished); the house mirror follows', yard(), [move(1, 41, 41, 1)], T0],
  ['its own old cells do not count: the barn shifts one cell over itself', yard(), [move(3, 21, 20, 0)], T0],
  ['the barn turned keeps its cutout; the well then stands in the freed corner', yard(), [move(3, 20, 20, 2), move(5, 30, 21)], T0],
  ['onto another building: refused, nothing changes', yard(), [move(5, 41, 41)], T0],
  ['onto tilled soil and a crop: refused, nothing changes', yard(), [move(1, 58, 58)], T0],
  ['off the grid: refused', yard(), [move(2, 1020, 10)], T0],
  ['no such building: refused', yard(), [move(9, 70, 70)], T0],
  ['moves with 0 Energy', yard({ energy: { value: 0, at: T0, rested_on: null } }), [move(5, 70, 70), move(1, 70, 60, 3)], T0],
  ['Save moves and turns several at once, the coop with its hens and eggs, nothing spent', yard(eggs),
    [layout([[2, 60, 30, 1], [1, 41, 41, 3], [5, 70, 70, 0]])], T0],
  ['Save judges the final layout: the cottage and the well swap places', yard(), [layout([[1, 49, 49, 0], [5, 41, 41, 0]])], T0],
  ['Save: the well goes where the demolished coop stood', empty(), [layout([[5, 22, 42, 0]], [2])], T0],
  ['Save onto another building in the final layout: refused whole, naming the building', yard(), [layout([[5, 70, 70, 0], [1, 41, 41, 0], [2, 40, 20, 0]])], T0],
  ['Save onto tilled soil and a crop: refused, nothing changes', yard(), [layout([[1, 58, 58, 0]])], T0],
  ['Save off the grid: refused', yard(), [layout([[2, 1020, 10, 0]])], T0],
  ['Save with no such building: refused', yard(), [layout([[9, 70, 70, 0]])], T0],
  ['demolishing the empty sheep pen gives back a fifth: 240 coins, 3 Timber, 3 Stone (SEN-C-776)', empty(), [layout([], [4])], T0],
  ['demolishing the empty barn gives back a fifth: 120 coins, 4 Timber, 2 Stone (SEN-C-776)', empty(), [layout([], [3])], T0],
  ['demolishing the empty coop and the well gives back a fifth: 2 Timber and 1 Stone, and 1 Stone (SEN-C-776)', empty(), [layout([], [2, 5])], T0],
  ['laid egg, milk and wool go into the bag when their buildings are demolished', empty(laid), [layout([], [2, 3, 4])], T0],
  ['an egg on its way is lost; the coop is demolished all the same, the laid egg in the bag (SEN-Q-1254 A)', empty(eggs), [layout([], [2])], T0],
  ['the egg laid: demolished, both eggs in the bag', empty(eggs), [layout([], [2])], T0 + MIN],
  ['the cottage is never demolished (D3)', yard(), [layout([], [1])], T0],
  ['a coop with hens is demolished too, the hens into the bag (SEN-C-816; C-800\'s HAS_ANIMALS gone)', yard(), [layout([], [5, 2])], T0],
  ['demolished then moved in a later command: refused, nothing changes', empty(), [layout([], [2]), move(2, 70, 70)], T0],
  ['demolished and built again: the full price taken (1,200 coins, 15 Timber, 15 Stone), no sheep (SEN-C-775: the pen brings none)',
    empty({ coins: 1000, bag: { hoe_starter: 1, crop_carrot: 4, wood: 12, stone: 12 } }), [layout([], [4]), place('sheep_pen', 70, 20, 1)], T0],
];

const out = cases.map(([name, farm, commands, now]) => {
  const clean = JSON.parse(JSON.stringify(farm));
  const r = applyFarmCommands(rules, structuredClone(clean), commands, now);
  const expect = r.ok ? { ok: true, buildings: r.state.buildings, house: r.state.house, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag,
    energy: r.state.energy, coins: r.state.coins } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  return { name, farm: clean, commands, now, expect };
});
const note = 'C-229 moving built buildings (design SEN-C-227 D-555 README §5, owner SEN-Q-344 D1–D3): move_building checks the new spot '
  + 'as place_building does, its own old cells not counting, and keeps animals, drops and timers. SEN-C-776 (owner SEN-Q-1245: "不能收起", '
  + '"拆掉退1/5 原价和材料"): demolishing gives back a fifth of what building it again would cost (coins and materials, .5 up); the blueprint '
  + 'stays claimed. SEN-C-800 (the edit mode, design SEN-C-783 v3, owner SEN-Q-1264 A, SEN-Q-1254 A): store_building is gone; the Save sends '
  + 'one save_layout {moves, demolish} judged as the final layout (two buildings may swap); laid drops into the bag, a drop on its way lost; '
  + 'never the cottage (CANNOT_DEMOLISH); a shed with animals too, its animals into the bag (SEN-C-816; they are checked in animal_bag_cases). Each case runs through '
  + 'server/src/parcels/farm.ts (server/test/parcels/farm.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_building_arrange.gd); '
  + 'both must give `expect`. Generated by the server rules: tools/dev/dynamic_farm/arrange_cases.ts (expect also by server/tools/regen_building_cases.ts).';
writeFileSync(OUT, JSON.stringify({ _note: note, cases: out }, null, 1) + '\n');
console.log(`${out.length} cases → ${OUT}`);
for (const c of out) console.log(c.expect.ok ? 'ok  ' : `${String(c.expect.code).padEnd(18)}`, c.name);
