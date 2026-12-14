/**
 * SEN-C-775 (R15–R17, C-748 final §7): moves tests/dynamic_farm/fixtures/coop_cases.json and barn_cases.json to batch 2's ranching
 * and re-derives every `expect` from the server rules (assets/farm/data/dynamic_farm.json): hens 30 minutes an egg (2 minutes in the
 * first 48 hours, which every coop case is in), the trough holding 10 hours (queued meals instead of one wait a hen; full at
 * animals × meals, laid drops counting), animals opening by farm and Ranching level (the coop's hen at farm Lv2; the barn empty,
 * its first cow bought), the barn's blueprint from farm Lv3, a cow 2 hours a milk. It rewrites the files in place: inputs that a
 * case's name depends on are moved to the new levels, names that no longer say what the case shows are renamed, and new cases
 * are added at the end. Running it twice changes nothing. Review the diff after running it. The sheep pen the same way (its
 * first sheep bought at farm Lv6 and Ranching 6, 4 Wild Herbs a meal, a wool every 4 hours, 2 meals a sheep). SEN-C-776's cases
 * (blueprints kept, built for coins and materials, ×1.25 a second one) are the input; server/tools/regen_building_cases.ts gives the
 * same `expect`s.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/ranch_cases_c775.ts
 */
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const DIR = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures');
type Case = { name: string; farm: ParcelFarmState; commands: FarmCommand[]; now: number; expect: unknown };
type Doc = { _note: string; cases: Case[] };
const MIN = 60_000;
const ranchingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.ranching.xp[level - 2];

function refit(file: string, names: Record<string, string>, change: (c: Case) => void, extra: (doc: Doc) => Case[], project: (s: ParcelFarmState) => unknown,
  note: [string, string]): void {
  const doc = JSON.parse(readFileSync(path.join(DIR, file), 'utf8')) as Doc;
  for (const c of doc.cases) {
    c.name = names[c.name] ?? c.name;
    change(c);
  }
  for (const c of extra(doc)) if (!doc.cases.some(x => x.name === c.name)) doc.cases.push(c);
  for (const c of doc.cases) {
    const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
    c.expect = r.ok ? { ok: true, ...project(r.state) as object } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  }
  if (!doc._note.includes(note[1])) doc._note = doc._note.includes(note[0]) ? doc._note.replace(note[0], `${note[0]} ${note[1]}`) : `${doc._note} ${note[1]}`;
  writeFileSync(path.join(DIR, file), `${JSON.stringify(doc, null, 1)}\n`);
  console.log(`${file}: ${doc.cases.length} cases`);
  for (const c of doc.cases) console.log('  ', (c.expect as { ok: boolean; code?: string }).ok ? 'ok              ' : String((c.expect as { code: string }).code).padEnd(16), c.name);
}

// The coop: every case is a day after the first visit, inside the newbie 48 hours (2 minutes an egg).
const COOP_PLACE = ['the coop goes down unturned with its one hen (SEN-C-600) for the coop blueprint', 'turned a quarter it is 5 wide and 7 deep'];
refit('coop_cases.json', {
  'the coop goes down unturned with its one hen (SEN-C-600) for the coop blueprint':
    'the coop goes down unturned with its one hen (SEN-C-600; the hens open at farm Lv2, SEN-C-775) for the coop blueprint',
  'feeding takes a carrot and 1 Energy; the egg is due in 120 s': 'feeding takes a carrot and 1 Energy; the egg is due in 120 s (the first 48 hours, SEN-C-775)',
  'a fourth carrot waits until a hen has laid': 'a fourth carrot queues in the trough behind the first hen\'s egg (SEN-C-775)',
  'six on the ground: pick some up first': 'six on the ground: the trough still has room for three hens (60 meals, SEN-C-775)',
}, c => {
  if (COOP_PLACE.some(n => c.name.startsWith(n.slice(0, 30)))) c.farm.level = 2;
}, doc => {
  const fed = doc.cases.find(c => c.name.startsWith('feeding takes a carrot'))!;
  const late = { ...structuredClone(fed.farm), welcomed_at: fed.now - 3 * 86_400_000 };
  const three = fed.farm.buildings[0];
  const many = (n: number, at: number) => Array.from({ length: n }, (_, i) => ({ id: i + 1, item: 'egg', amount: 1, building: three.id, animal: i % 3,
    spot: i % 10, ready_at: at }));
  return [
    { name: 'SEN-C-775: after the first 48 hours an egg is 30 minutes', farm: late, commands: fed.commands, now: fed.now, expect: null },
    { name: 'SEN-C-775: the 48 hours count from the meal\'s start: one starting before them is 2 minutes, the next 30',
      farm: { ...structuredClone(fed.farm), welcomed_at: fed.now - 48 * 60 * MIN + 60_000 }, commands: [{ type: 'feed', building: three.id, count: 6 }],
      now: fed.now, expect: null },
    { name: 'SEN-C-775: one press fills six meals for three hens, two each, one after the other, 6 Energy', farm: structuredClone(fed.farm),
      commands: [{ type: 'feed', building: three.id, count: 6 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: more meals than spots: the eggs share spots', farm: { ...structuredClone(late), bag: { ...late.bag, crop_carrot: 12 } },
      commands: [{ type: 'feed', building: three.id, count: 12 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: three hens hold 60 meals: the 61st is TROUGH_FULL', farm: { ...structuredClone(late), drops: many(60, fed.now + 30 * MIN), drop_seq: 60 },
      commands: fed.commands, now: fed.now, expect: null },
    { name: 'SEN-C-775: 60 laid and not picked up: TROUGH_FULL until some are', farm: { ...structuredClone(late), drops: many(60, fed.now), drop_seq: 60 },
      commands: fed.commands, now: fed.now, expect: null },
    { name: 'SEN-C-775: one more than fits in one press: refused whole', farm: { ...structuredClone(late), bag: { ...late.bag, crop_carrot: 80 } },
      commands: [{ type: 'feed', building: three.id, count: 61 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: an empty coop is not fed (NO_ANIMALS)', farm: { ...structuredClone(fed.farm), buildings: [{ ...three, animals: [] }] },
      commands: fed.commands, now: fed.now, expect: null },
  ];
}, s => ({ buildings: s.buildings, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy }),
['Generated by the server rules, author defaults awaiting the owner (SEN-C-154#19).',
  'SEN-C-775 (C-748 final §7): 30 minutes an egg, 2 in the first 48 hours; the trough holds 10 hours (meals queue, laid eggs count); the hens open at farm Lv2. Moved by tools/dev/dynamic_farm/ranch_cases_c775.ts.']);

// The barn: the blueprint from farm Lv3; built empty, the first cow bought; a milk every 2 hours; the trough 5 meals a cow.
const placed = (r: number) => `the barn goes down turned ${r}° with its one cow (SEN-C-600) for 600 coins, 20 Timber and 10 Stone (SEN-C-776)`;
refit('barn_cases.json', {
  ...Object.fromEntries([0, 90, 180, 270].map(r => [placed(r),
    `the barn goes down turned ${r}° empty (SEN-C-775: the first cow is bought at Scott's) for 600 coins, 20 Timber and 10 Stone (SEN-C-776)`])),
  'feeding takes five corn and 1 Energy; the milk is due in 15 minutes': 'feeding takes five corn and 1 Energy; the milk is due in 2 hours (SEN-C-775)',
  'both cows fed: each waits for its milk, no third feeding (SEN-C-600: the ground holds 4)': 'both cows fed: a third meal queues behind the first cow\'s milk (SEN-C-775)',
  'four given on the ground: pick them up first (SEN-C-600: four cows, the ground holds 4)': 'four given on the ground: four cows still have room for 16 more meals (SEN-C-775)',
  'C-209: a C-192 8×6 barn (no cutouts) is taken down: its first price back (600 coins, 20 Timber, 10 Stone; SEN-C-776); the 11×6 goes down where it stood for the same, its cows fed':
    'C-209: a C-192 8×6 barn (no cutouts) is taken down: its first price back (600 coins, 20 Timber, 10 Stone; SEN-C-776); the 11×6 goes down where it stood for the same with its cows (SEN-C-775), fed',
}, () => {}, doc => {
  const fed = doc.cases.find(c => c.name.startsWith('feeding takes five corn'))!;
  const barn = fed.farm.buildings.find(b => b.type === 'barn')!;
  return [
    { name: 'SEN-C-775: two cows hold 10 meals; one press fills them, 1 Energy a meal', farm: { ...structuredClone(fed.farm),
      bag: { ...fed.farm.bag, crop_corn: 50 } }, commands: [{ type: 'feed', building: barn.id, count: 10 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: an 11th meal for two cows: TROUGH_FULL', farm: { ...structuredClone(fed.farm), bag: { ...fed.farm.bag, crop_corn: 55 } },
      commands: [{ type: 'feed', building: barn.id, count: 11 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: an empty barn is not fed (NO_ANIMALS)', farm: { ...structuredClone(fed.farm),
      buildings: fed.farm.buildings.map(b => b.id === barn.id ? { ...b, animals: [] } : b) }, commands: fed.commands, now: fed.now, expect: null },
    { name: 'SEN-C-775: an empty barn\'s first cow at farm Lv4 and Ranching 3, fed at once', farm: { ...structuredClone(fed.farm), level: 4, coins: 200,
      skills: { xp: { ranching: ranchingAt(3) }, firsts: [] }, buildings: fed.farm.buildings.map(b => b.id === barn.id ? { ...b, animals: [] } : b) } as ParcelFarmState,
      commands: [{ type: 'buy_animal', building: barn.id }, fed.commands[0]], now: fed.now, expect: null },
  ];
}, s => ({ buildings: s.buildings, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy, coins: s.coins, blueprints_claimed: s.blueprints_claimed }),
['moved by tools/dev/dynamic_farm/barn_cases_corn.ts.',
  'SEN-C-775 (C-748 final §7): the blueprint from farm Lv3; built empty, the first cow bought at Scott\'s (farm Lv4, Ranching 3); a milk every 2 hours; the trough holds 10 hours (5 meals a cow, queued); a retired C-192 barn\'s cows come back with the new one. Moved by tools/dev/dynamic_farm/ranch_cases_c775.ts.']);

// The sheep pen: built empty (its first sheep bought at farm Lv6 and Ranching 6); 4 Wild Herbs a meal, a wool every 4 hours; the
// trough 2 meals a sheep. The feeding cases' bags hold 4 herbs a meal where they held 3.
const penPlaced = (r: number) => `the pen goes down turned ${r}° with its one sheep (SEN-C-600) for 1,200 coins, 15 Timber and 15 Stone (SEN-C-776)`;
const HERBS: Record<string, number> = { 'four sheep, four wools on four spots': 16 };
refit('sheep_pen_cases.json', {
  ...Object.fromEntries([0, 90, 180, 270].map(r => [penPlaced(r),
    `the pen goes down turned ${r}° empty (SEN-C-775: the first sheep is bought at Scott's) for 1,200 coins, 15 Timber and 15 Stone (SEN-C-776)`])),
  'two Wild Herbs are not enough: nothing changes': 'three Wild Herbs are not enough (SEN-C-775: four a meal): nothing changes',
  'feeding takes three Wild Herbs and 1 Energy; the wool is due in 30 minutes': 'feeding takes four Wild Herbs and 1 Energy; the wool is due in 4 hours (SEN-C-775)',
  'all four fed: each waits for its wool, no fifth feeding (SEN-C-600: the ground holds 8)':
    'all four fed: a fifth meal queues behind the first sheep\'s wool (SEN-C-775), 20 herbs for five',
  'given and one picked up: a sheep eats again': 'given and one picked up: a meal fits again',
  'eight given on the ground: pick them up first (SEN-C-600: eight sheep, the ground holds 8)':
    'eight given on the ground: eight sheep still have room for eight more meals (SEN-C-775)',
}, c => {
  if (c.name.startsWith('three Wild Herbs are not enough')) c.farm.bag.wild_herb = 3;
  if (Object.hasOwn(HERBS, c.name)) c.farm.bag.wild_herb = HERBS[c.name];
  if (c.name.startsWith('all four fed: a fifth meal')) c.farm.bag.wild_herb = 20;
}, doc => {
  const fed = doc.cases.find(c => c.name.startsWith('feeding takes four Wild Herbs'))!;
  const pen = fed.farm.buildings.find(b => b.type === 'sheep_pen')!;
  const placedCase = doc.cases.find(c => c.name.startsWith('the pen goes down turned 0°'))!;
  return [
    { name: 'SEN-C-775: four sheep hold 8 meals; one press fills them, 1 Energy a meal', farm: { ...structuredClone(fed.farm),
      bag: { ...fed.farm.bag, wild_herb: 32 } }, commands: [{ type: 'feed', building: pen.id, count: 8 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: a ninth meal for four sheep: TROUGH_FULL', farm: { ...structuredClone(fed.farm), bag: { ...fed.farm.bag, wild_herb: 36 } },
      commands: [{ type: 'feed', building: pen.id, count: 9 }], now: fed.now, expect: null },
    { name: 'SEN-C-775: an empty pen is not fed (NO_ANIMALS)', farm: { ...structuredClone(fed.farm),
      buildings: fed.farm.buildings.map(b => b.id === pen.id ? { ...b, animals: [] } : b) }, commands: fed.commands, now: fed.now, expect: null },
    { name: 'SEN-C-775: an empty pen\'s first sheep at farm Lv6 and Ranching 6, fed at once', farm: { ...structuredClone(fed.farm), level: 6, coins: 100,
      skills: { xp: { ranching: ranchingAt(6) }, firsts: [] }, buildings: fed.farm.buildings.map(b => b.id === pen.id ? { ...b, animals: [] } : b) } as ParcelFarmState,
      commands: [{ type: 'buy_animal', building: pen.id }, fed.commands[0]], now: fed.now, expect: null },
    { name: 'SEN-C-775: at farm Lv5 the first sheep waits for Lv6 (CONDITION_NOT_MET)', farm: { ...structuredClone(fed.farm), level: 5, coins: 100,
      skills: { xp: { ranching: ranchingAt(6) }, firsts: [] }, buildings: fed.farm.buildings.map(b => b.id === pen.id ? { ...b, animals: [] } : b) } as ParcelFarmState,
      commands: [{ type: 'buy_animal', building: pen.id }], now: fed.now, expect: null },
    { name: 'SEN-C-775: the pen built at farm Lv6 and Ranching 6 is still empty: its first sheep is bought', farm: { ...structuredClone(placedCase.farm), level: 6,
      skills: { xp: { ranching: ranchingAt(6) }, firsts: [] } } as ParcelFarmState, commands: placedCase.commands, now: placedCase.now, expect: null },
  ];
}, s => ({ buildings: s.buildings, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy, coins: s.coins, blueprints_claimed: s.blueprints_claimed,
  requests_done: s.requests_done }),
['Expect recomputed by server/tools/regen_building_cases.ts.',
  'SEN-C-775 (C-748 final §7): built empty, the first sheep bought at Scott\'s (farm Lv6, Ranching 6); 4 Wild Herbs a meal, a wool every 4 hours; the trough holds 10 hours (2 meals a sheep, queued). Moved by tools/dev/dynamic_farm/ranch_cases_c775.ts.']);
