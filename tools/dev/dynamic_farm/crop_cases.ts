/**
 * C-231 (C-309 adds the 0.4.8 crops, same loop; SEN-C-775 the twelve batch-2 crops, seeds by Farming level): writes tests/dynamic_farm/fixtures/crop_cases.json, the 0.4.7 crop cases both sides run (server
 * test/parcels/farm.test.ts, client tests/dynamic_farm/test_crops.gd). `cases` are command batches (buy at Jasmine's
 * from each crop's level, sow, water, harvest, sell); `grants` are entries (the barn owners' 10 corn, SEN-C-223 §3).
 * Each `expect` is what the server rules (assets/farm/data/dynamic_farm.json) give; rerun after changing the crop
 * numbers and review the diff.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/crop_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, grant, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';
import { isRare } from '../../../server/src/parcels/rare.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'crop_cases.json');
const T0 = 1795406400000;
const DAY = 86_400_000;
type Farm = Record<string, unknown>;

const WELL = { id: 1, type: 'well', model: 'well', x: 30, y: 30, width: 1, depth: 1, rotation: 0, built_at: T0 - DAY };
const BARN = { id: 2, type: 'barn', model: 'cow_barn', x: 10, y: 10, width: 11, depth: 6, rotation: 0, built_at: T0 - DAY, animals: ['cow', 'cow'],
  cutouts: [[0, 0, 2, 2]] };
/** Farming experience that is exactly `level` (SEN-C-775: seeds sell by Farming level). */
const farmingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.farming.xp[level - 2];
/** A farm at Lv2 with Farming at `level`, 200 coins, a well, a full pail and three tilled cells. */
const base = (level: number, change: Farm = {}): Farm => ({
  v: 1, buildings: [WELL], house: null, cleared: [], tilled: ['1,1', '2,1', '3,1'], crops: {}, bag: { hoe_starter: 1, pail: 1 },
  welcomed_at: T0 - 30 * DAY, coins: 200, sales: 3, gathered: {}, blueprints_claimed: {}, energy: { value: 200, at: T0, rested_on: null },
  drops: [], drop_seq: 0, pail_water: 3, grants: { watering: T0 - DAY, barn_corn: T0 - DAY }, level: 2, requests_done: 0,
  skills: { xp: { farming: farmingAt(level) }, firsts: [] }, ...change,
});

const cases: [string, Farm, FarmCommand[], number][] = [];
for (const [crop, c] of Object.entries(rules.crops)) {
  // SEN-C-780: the golden pumpkin's seed is a rare material, not at Jasmine's (its cases are in rare_cases.ts).
  if (isRare(rules, c.seed)) continue;
  const level = rules.skills!.farming[crop] ?? 1;
  const name = crop.replace('crop_', '');
  const sown = { ...base(level), crops: { '1,1': { crop, planted_at: T0, ripe_at: T0 + c.grow_seconds * 1000, watered_at: T0 } } };
  cases.push(
    [`${name}: Jasmine sells its seeds at Farming Lv${level}; sown on tilled soil, dry until watered`, base(level),
      [{ type: 'buy', item: c.seed, count: 2 }, { type: 'sow', cell: '1,1', crop }, { type: 'water', cell: '1,1' }], T0],
    [`${name}: not ripe a second before ${c.grow_seconds} s`, sown, [{ type: 'harvest', cell: '1,1' }], T0 + c.grow_seconds * 1000 - 1000],
    [`${name}: ripe at ${c.grow_seconds} s, ${c.yield} into the bag, sold at Jasmine's`, sown,
      [{ type: 'harvest', cell: '1,1' }, { type: 'sell', item: crop, count: c.yield }], T0 + c.grow_seconds * 1000],
  );
  if (level > 1) cases.push([`${name}: below Farming Lv${level} Jasmine does not sell its seeds (SKILL_LOW); nothing changes`, base(level - 1),
    [{ type: 'buy', item: c.seed, count: 1 }], T0]);
}
cases.push(
  ['a seed already in the bag sows below its level (pumpkin at Farming Lv1)', base(1, { bag: { hoe_starter: 1, pail: 1, seed_pumpkin: 1 } }),
    [{ type: 'sow', cell: '2,1', crop: 'crop_pumpkin' }], T0],
  ['the farm level no longer sells seeds: pumpkin at farm Lv9 and Farming Lv4 is refused', base(4, { level: 9 }),
    [{ type: 'buy', item: 'seed_pumpkin', count: 1 }], T0],
  ['the batch stops at the first refusal: wheat bought, cabbage at Farming Lv1 refused, nothing changes', base(1),
    [{ type: 'buy', item: 'seed_wheat', count: 1 }, { type: 'buy', item: 'seed_cabbage', count: 1 }], T0],
  ['the cows eat 5 corn, not carrots; a meal is 2 hours (SEN-C-775)', base(2, { buildings: [WELL, BARN], blueprints_claimed: { barn: T0 - DAY }, bag: { crop_corn: 7, crop_carrot: 9 } }),
    [{ type: 'feed', building: 2 }], T0],
  ['4 corn and 9 carrots: the cows are not fed', base(2, { buildings: [WELL, BARN], blueprints_claimed: { barn: T0 - DAY }, bag: { crop_corn: 4, crop_carrot: 9 } }),
    [{ type: 'feed', building: 2 }], T0],
);

const grants: [string, Farm, number][] = [
  ['a 0.4.6 save with a barn: 10 corn on its first 0.4.7 entry', base(2, { buildings: [WELL, BARN], blueprints_claimed: { barn: T0 - DAY },
    grants: { watering: T0 - DAY }, bag: { crop_carrot: 4 } }), T0],
  ['the barn blueprint claimed, not placed: 10 corn', base(2, { blueprints_claimed: { barn: T0 - DAY }, grants: { watering: T0 - DAY },
    bag: {} }), T0],
  ['no barn: noted, nothing given', base(2, { grants: { watering: T0 - DAY } }), T0],
  ['already noted: nothing', base(2, { buildings: [WELL, BARN], blueprints_claimed: { barn: T0 - DAY } }), T0],
  ['a save from before watering with a barn: the well, the pail and the corn at once', base(2, { buildings: [BARN], blueprints_claimed: { barn: T0 - DAY },
    grants: undefined, bag: {} }), T0],
];

const out = {
  _note: 'C-231 (0.4.7): wheat, potato, cabbage, corn and pumpkin at the SEN-C-223 numbers (owner SEN-Q-342); C-309 (0.4.8): pineapple, sweet potato, strawberry and melon at the SEN-C-306 §4 numbers (owner SEN-Q-468); SEN-C-775: the twelve batch-2 crops at C-748 final §6 (SEN-Q-1201), every seed sold by Farming level (skills.farming), not the farm level; the cows eat 5 corn; a save that owns a barn gets 10 corn once on entering. SEN-C-776: blueprints are no bag items (a claimed barn blueprint is in blueprints_claimed); the watering grant is the pail. Each case runs through server/src/parcels/farm.ts (server/test/parcels/farm.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_crops.gd); both must give `expect`. Generated by tools/dev/dynamic_farm/crop_cases.ts.',
  cases: cases.map(([name, farm, commands, now]) => {
    const r = applyFarmCommands(rules, structuredClone(farm) as unknown as ParcelFarmState, commands, now);
    return { name, farm, commands, now, expect: r.ok ? { ok: true, crops: r.state.crops, bag: r.state.bag, coins: r.state.coins, energy: r.state.energy,
      pail_water: r.state.pail_water, drops: r.state.drops } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} } };
  }),
  grants: grants.map(([name, farm, now]) => {
    const r = grant(rules, structuredClone(farm) as unknown as ParcelFarmState, now);
    return { name, farm, now, expect: r ? { gift: r.gift, bag: r.state.bag, grants: r.state.grants } : null };
  }),
};
writeFileSync(OUT, `${JSON.stringify(out, null, 1)}\n`);
console.log(`${out.cases.length} cases, ${out.grants.length} grants written to ${OUT}`);
