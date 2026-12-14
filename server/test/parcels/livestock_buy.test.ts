/**
 * SEN-C-600（所有者 SEN-C-592#3）：新建的鸡棚、牛棚、羊圈只带 1 只；在 Scott 处花金币和这种动物的饲料买更多（buy_animal），
 * 到上限就拒；上限、价格和地上产物上限按所有者批的 Q-957 表（C-600#26）；老存档部署时删到每栋 1 只（livestock_trim.ts），只跑一次。
 */
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import pg from 'pg';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { applyFarmCommands, emptyFarm, ownedAnimals, parseFarmCommands, rebaseFarm, welcome, withEconomy, type DropState, type FarmCommand,
  type ParcelFarmState } from '../../src/parcels/farm.js';
import { LIVESTOCK_TRIM_ID, trimLivestock, trimLivestockOnce } from '../../src/parcels/livestock_trim.js';
import { loadParcelRules, MAX_ANIMALS, nextAnimal, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 11, 9, 4);
const MIN = 60_000;
const TYPES = { coop: 'crop_carrot', barn: 'crop_corn', sheep_pen: 'wild_herb' } as const;
type Pen = keyof typeof TYPES;
const buyOne = (building: number): FarmCommand => ({ type: 'buy_animal', building });
/** SEN-C-816：买到的进背包，放进这座棚要另一条命令。 */
const placeOne = (building: number): FarmCommand => ({ type: 'place_animal', building });

function run(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules): ParcelFarmState {
  const out = applyFarmCommands(r, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
}
/**
 * 农场 15 级、养殖 15 级（SEN-C-775：动物按农场等级、养殖等级开放，这里都开了），盖好一栋 type（编号 1；SEN-C-776：牛棚、羊圈的蓝图
 * 领过，第一座的金币和材料先补进来、盖的时候扣掉）带 1 只（SEN-C-816：盖下都是空的；鸡舍放进升 2 级送的那只，牛棚、羊圈第一只按 buy.first
 * 买好）；金币、饲料按 coins / feed。
 */
function withPen(type: Pen, coins = 0, feed = 0): ParcelFarmState {
  const s = welcome(rules, emptyFarm(), T0 - 86_400_000)!;
  const rule = rules.buildings[type];
  s.level = 15;
  s.skills = { xp: { ranching: rules.skills!.list.ranching.xp[13] }, firsts: [] };
  s.blueprints_claimed = { barn: T0, sheep_pen: T0 };
  s.coins = rule.coins ?? 0;
  s.bag = { ...s.bag, ...rule.materials };
  // SEN-C-816: a house goes down empty; the coop gets the hen farm Lv2 gave (in the bag), the barn and pen buy their first.
  if (rule.livestock!.animals.length) s.bag_animals = { [type]: [...rule.livestock!.animals] };
  let placed = run(s, [{ type: 'place_building', building: type, x: 20, y: 20, rotation: 0 }, ...(s.bag_animals ? [placeOne(1)] : [])]);
  if (!placed.buildings[0].animals!.length) {
    const first = rule.livestock!.buy!.first!;
    placed.coins = first.coins;
    placed.bag[TYPES[type]] = first.feed;
    placed = run(placed, [buyOne(1), placeOne(1)]);
  }
  placed.coins = coins;
  if (feed) placed.bag[TYPES[type]] = feed;
  else delete placed.bag[TYPES[type]];
  return placed;
}
const refused = (state: ParcelFarmState, commands: FarmCommand[], expected: Record<string, unknown>, now = T0) => {
  const frozen = structuredClone(state);
  expect(applyFarmCommands(rules, state, commands, now)).toEqual({ ok: false, ...expected });
  expect(state).toEqual(frozen);
};

describe('SEN-C-600 rules: one animal per new pen, the buy rule from the config', () => {
  it('the coop comes with one hen, the barn and pen empty with their first animal to buy (SEN-C-775); caps and prices are the owner\'s Q-957 table', () => {
    expect(rules.buildings.coop.livestock!.animals).toEqual(['hen_white']);
    // SEN-C-775 (R15, C-748 final §7): the cow and the sheep open a level after their buildings, bought at Scott's: 200 and 100 coins.
    expect(rules.buildings.barn.livestock!.animals).toEqual([]);
    expect(rules.buildings.barn.livestock!.buy!.first).toEqual({ coins: 200, feed: 0 });
    expect(rules.buildings.sheep_pen.livestock!.animals).toEqual([]);
    expect(rules.buildings.sheep_pen.livestock!.buy!.first).toEqual({ coins: 100, feed: 0 });
    // Q-957 (C-600#26): from the 2nd animal on, coins each plus the animal's own feed (SEN-C-592#2 question 3).
    const table = {
      // SEN-C-775: each with the Ranching level it opens at (C-748 final §7); the ground holds the 10-hour trough of a full pen.
      // SEN-C-795 (R17, SEN-Q-1254 A): a Lv1 building holds the Q-957 numbers (6 / 4 / 8, `capacity`); the most (`max`) is what a Lv3 one
      // holds (14 / 8 / 16), the ones past Lv1 at the final plan's R15 batches split a head each (hens 7–10: 720 at Ranching 10, 11–14:
      // 1,000 at 15; cows 5–6: 1,000 at 12, 7–8: 1,200 at 15; sheep 9–12: 1,600 at 14, 13–16: 2,000 at 15); the ground holds a full Lv3 trough, SEN-C-777 the auto
      // feeder's 16 hours of it.
      coop: { cap: 6, max: 14, coins: [60, 80, 100, 120, 140, 165, 175, 185, 195, 235, 245, 255, 265], feed: 5, item: 'crop_carrot', ground: 448,
        ranching: [1, 1, 3, 3, 3, 10, 10, 10, 10, 15, 15, 15, 15] },
      barn: { cap: 4, max: 8, coins: [200, 300, 400, 450, 550, 550, 650], feed: 10, item: 'crop_corn', ground: 64, ranching: [5, 5, 5, 12, 12, 15, 15] },
      sheep_pen: { cap: 8, max: 16, coins: [100, 130, 160, 190, 220, 250, 280, 370, 390, 410, 430, 470, 490, 510, 530], feed: 6, item: 'wild_herb',
        ground: 64, ranching: [8, 8, 8, 8, 8, 8, 8, 14, 14, 14, 14, 15, 15, 15, 15] },
    } as const;
    const sum = (a: readonly number[], from: number, to: number) => a.slice(from - 2, to - 1).reduce((x, y) => x + y, 0);
    expect([sum(table.coop.coins, 7, 10), sum(table.coop.coins, 11, 14)]).toEqual([720, 1000]);
    expect([sum(table.barn.coins, 5, 6), sum(table.barn.coins, 7, 8)]).toEqual([1000, 1200]);
    expect([sum(table.sheep_pen.coins, 9, 12), sum(table.sheep_pen.coins, 13, 16)]).toEqual([1600, 2000]);
    for (const [type, want] of Object.entries(table)) {
      const l = rules.buildings[type].livestock!;
      expect(l.buy!.max).toBe(want.max);
      expect(l.capacity).toBe(want.cap);
      expect(l.levels!.at(-1)!.capacity).toBe(want.max);
      expect(l.buy!.max).toBeLessThanOrEqual(MAX_ANIMALS);
      expect(l.buy!.prices).toEqual(want.coins.map((coins, i) => ({ coins, feed: want.feed, ranching: want.ranching[i] })));
      expect(l.feed).toBe(want.item);
      expect(l.max_ground).toBe(want.ground);
      expect(l.spots.length).toBeGreaterThanOrEqual(1);
    }
  });

  it('the bought hens alternate brown and white; cows and sheep look like the first', () => {
    const coop = rules.buildings.coop.livestock!;
    expect([1, 2, 3, 4, 5].map(n => nextAnimal(coop, n)?.animal)).toEqual(['hen_brown', 'hen_white', 'hen_brown', 'hen_white', 'hen_brown']);
    expect(nextAnimal(coop, 14)).toBeNull();
    // SEN-C-775: an empty building's first animal at buy.first, opening at livestock.open.ranching.
    expect(nextAnimal(coop, 0)).toEqual({ coins: 0, feed: 0, animal: 'hen_brown', ranching: 1 });
    expect(nextAnimal(rules.buildings.barn.livestock!, 0)).toEqual({ coins: 200, feed: 0, animal: 'cow', ranching: 3 });
    expect(nextAnimal(rules.buildings.barn.livestock!, 3)).toMatchObject({ animal: 'cow' });
    expect(nextAnimal(rules.buildings.sheep_pen.livestock!, 1)).toEqual({ ...rules.buildings.sheep_pen.livestock!.buy!.prices[0], animal: 'sheep' });
  });

  it('refuses a malformed buy rule at load time', () => {
    const l = rules.buildings.coop.livestock!;
    const withBuy = (buy: unknown, animals: string[] = l.animals) => () => parseParcelRules({ ...rules, buildings: { ...rules.buildings,
      coop: { ...rules.buildings.coop, livestock: { ...l, animals, buy, capacity: undefined, levels: undefined } } } });
    expect(withBuy(l.buy)).not.toThrow();
    expect(withBuy(undefined)).not.toThrow(); // no buy rule: cannot buy
    expect(withBuy({ max: 1, prices: [] })).not.toThrow();
    const prices = (n: number) => Array.from({ length: n }, (_, i) => ({ coins: 10 * (i + 1), feed: i }));
    expect(withBuy({ max: 16, prices: prices(15) })).not.toThrow();
    for (const bad of [
      { max: 17, prices: prices(16) }, // over MAX_ANIMALS
      { max: 0, prices: [] },
      { max: 3, prices: prices(3) }, // one price too many
      { max: 3, prices: prices(1) }, // one short
      { max: 2, prices: [{ coins: -1, feed: 1 }] },
      { max: 2, prices: [{ coins: 100_001, feed: 1 }] },
      { max: 2, prices: [{ coins: 1, feed: 1000 }] },
      { max: 2, prices: [{ coins: 1.5, feed: 1 }] },
      { max: 2, prices: [{ coins: 1 }] },
      { max: 2, prices: prices(1), animals: [] },
      { max: 2, prices: prices(1), animals: ['Hen!'] },
      { max: '2', prices: prices(1) },
      [2],
      null,
    ]) expect(withBuy(bad)).toThrow(/buy/);
    // The cap is never below the animals a new pen comes with.
    expect(withBuy({ max: 2, prices: prices(1) }, ['hen_white', 'hen_brown', 'hen_white'])).toThrow(/buy/);
  });
});

describe('SEN-C-600 buy_animal at Scott\'s', () => {
  it('parses a positive whole building id only', () => {
    expect(parseFarmCommands([{ type: 'buy_animal', building: 3, coins: 0 }])).toEqual([{ type: 'buy_animal', building: 3 }]);
    for (const bad of [{ type: 'buy_animal' }, { type: 'buy_animal', building: 0 }, { type: 'buy_animal', building: '1' },
      { type: 'buy_animal', building: 1.5 }, { type: 'buy_animal', building: 2 ** 31 }])
      expect(parseFarmCommands([bad])).toBeNull();
  });

  for (const type of ['coop', 'barn', 'sheep_pen'] as const) {
    it(`${type}: each one takes its coins and feed from the config and goes into the bag (SEN-C-816); at the quota it is refused`, () => {
      const l = rules.buildings[type].livestock!;
      const buy = l.buy!;
      const coins = buy.prices.reduce((sum, p) => sum + p.coins, 0) + 7;
      const feed = buy.prices.reduce((sum, p) => sum + p.feed, 0) + 2;
      let s = withPen(type, coins, feed);
      const energy = s.energy;
      // SEN-C-816: the quota is buy.max, every one owned counted (in houses and in the bag), however many a Lv1 house holds
      // (SEN-C-795 `capacity`; placing them is house_levels.test.ts').
      const room = buy.max;
      for (let have = 1; have < room; have++) {
        const before = s;
        s = run(s, [buyOne(1)]);
        expect(s.buildings[0].animals).toHaveLength(1);
        expect(s.bag_animals![type]).toHaveLength(have);
        expect(ownedAnimals(s, type)).toBe(have + 1);
        expect(s.coins).toBe(before.coins - buy.prices[have - 1].coins);
        expect(s.bag[l.feed]).toBe(before.bag[l.feed] - buy.prices[have - 1].feed);
      }
      const left = buy.prices.slice(room - 1);
      expect(s.coins).toBe(7 + left.reduce((sum, p) => sum + p.coins, 0));
      expect(s.bag[l.feed]).toBe(2 + left.reduce((sum, p) => sum + p.feed, 0));
      expect(s.energy).toEqual(energy); // no Energy
      expect(s.drops).toEqual([]);
      refused(s, [buyOne(1)], { index: 0, code: 'ANIMAL_LIMIT', detail: { building: 1, max: room } });
    });
  }

  it('short of feed or coins, nothing is taken; feed is checked first', () => {
    const [p] = rules.buildings.coop.livestock!.buy!.prices;
    refused(withPen('coop', p.coins, p.feed - 1), [buyOne(1)],
      { index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: p.feed - 1, need: p.feed } });
    refused(withPen('coop', p.coins - 1, p.feed), [buyOne(1)], { index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: p.coins - 1, need: p.coins } });
    refused(withPen('coop', 0, 0), [buyOne(1)], { index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: p.feed } });
    // Exactly enough: bought, nothing left.
    const s = run(withPen('coop', p.coins, p.feed), [buyOne(1)]);
    expect(s.coins).toBe(0);
    expect(s.bag.crop_carrot).toBeUndefined();
    expect(s.buildings[0].animals).toEqual(['hen_white']);
    expect(s.bag_animals).toEqual({ coop: ['hen_brown'] });
  });

  it('no pen, not a livestock building, or a rule without buy: refused', () => {
    const s = withPen('coop', 10_000, 100);
    refused(s, [buyOne(9)], { index: 0, code: 'NO_BUILDING', detail: { building: 9 } });
    const cottage = run(s, [{ type: 'place_building', building: 'cottage', x: 50, y: 50, rotation: 0 }]);
    refused(cottage, [buyOne(2)], { index: 0, code: 'NOT_LIVESTOCK', detail: { building: 2 } });
    const { buy: _buy, ...noBuy } = rules.buildings.coop.livestock!;
    const closed = parseParcelRules({ ...structuredClone(rules), buildings: { ...rules.buildings, coop: { ...rules.buildings.coop, livestock: noBuy } } });
    expect(applyFarmCommands(closed, s, [buyOne(1)], T0)).toEqual({ ok: false, index: 0, code: 'NOT_FOR_SALE', detail: { building: 1 } });
  });

  it('a later refusal in the batch keeps nothing; the price follows the count within a batch', () => {
    const [a, b] = rules.buildings.coop.livestock!.buy!.prices;
    const s = withPen('coop', a.coins + b.coins, a.feed + b.feed);
    refused(s, [buyOne(1), buyOne(1), buyOne(1)], { index: 2, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: expect.any(Number) } });
    const two = run(s, [buyOne(1), buyOne(1)]);
    expect(two.bag_animals).toEqual({ coop: ['hen_brown', 'hen_white'] });
    expect(two.coins).toBe(0);
  });

  it('a bought hen is fed and lays like the first; feeding, laying and the ground cap are unchanged', () => {
    const [p] = rules.buildings.coop.livestock!.buy!.prices;
    let s = run(withPen('coop', p.coins, p.feed + 2), [buyOne(1), placeOne(1)]);
    s = run(s, [{ type: 'feed', building: 1 }, { type: 'feed', building: 1 }]);
    expect(s.drops.map(d => d.animal)).toEqual([0, 1]);
    expect(applyFarmCommands(rules, s, [{ type: 'feed', building: 1 }], T0)).toMatchObject({ ok: false, code: 'NO_FEED' });
    expect(run(s, [{ type: 'pick_up', drop: 2 }], T0 + 2 * MIN).bag.egg).toBe(1);
  });

  it('bought animals go into the bag when the pen is demolished (SEN-C-816, even one; C-800\'s HAS_ANIMALS gone) and through a dataset rebase; a new pen goes down empty', () => {
    const [p, q] = rules.buildings.sheep_pen.livestock!.buy!.prices;
    const s = run(withPen('sheep_pen', p.coins + q.coins, p.feed + q.feed), [buyOne(1), buyOne(1), placeOne(1), placeOne(1)]);
    expect(s.buildings[0].animals).toEqual(['sheep', 'sheep', 'sheep']);
    const demolish = { type: 'save_layout', moves: [], demolish: [1] } as FarmCommand;
    const stored = run(s, [demolish]);
    expect(stored.buildings).toEqual([]);
    expect(stored.bag_animals).toEqual({ sheep_pen: ['sheep', 'sheep', 'sheep'] });
    // Survives the database (JSON) and a read.
    const reread = withEconomy(JSON.parse(JSON.stringify(stored)));
    expect(reread.bag_animals).toEqual(stored.bag_animals);
    const funded = { ...reread, coins: 1200, bag: { ...reread.bag, wood: 15, stone: 15 } };
    const again = run(funded, [{ type: 'place_building', building: 'sheep_pen', x: 40, y: 40, rotation: 1 }]);
    expect(again.buildings[0].animals).toEqual([]);
    expect(run(again, [placeOne(1), placeOne(1), placeOne(1)]).buildings[0].animals).toEqual(['sheep', 'sheep', 'sheep']);
    // A coop with only its one hen: that hen too (SEN-Q-1254 A); a pen's one sheep likewise.
    expect(run(withPen('coop'), [demolish]).bag_animals).toEqual({ coop: ['hen_white'] });
    expect(run(withPen('sheep_pen'), [demolish]).bag_animals).toEqual({ sheep_pen: ['sheep'] });
    // Rebase onto a newer dataset: the pen's price back (the blueprint stays claimed) and its sheep into the bag.
    const moved = rebaseFarm(rules, s, T0);
    expect(moved.buildings).toEqual([]);
    expect(moved.coins).toBe(s.coins + 1200);
    expect(moved.blueprints_claimed.sheep_pen).toBe(T0);
    expect(moved.bag_animals).toEqual({ sheep_pen: ['sheep', 'sheep', 'sheep'] });
    expect(moved.stored_animals).toBeUndefined();
  });
});

/** 老存档：鸡棚 3 只、牛棚 2 头、羊圈 4 只，地上有下了的、正在产的。 */
function oldSave(): ParcelFarmState {
  const at = (id: number, type: string, x: number, animals: string[]) => ({ id, type, model: type, x, y: 20, width: 6, depth: 6, rotation: 0,
    built_at: T0 - 86_400_000, animals });
  const drop = (id: number, building: number, animal: number, ready_at: number, item = 'egg'): DropState =>
    ({ id, item, amount: 1, building, animal, spot: id % 4, ready_at });
  const s = withEconomy({ ...emptyFarm(), welcomed_at: T0 - 86_400_000 });
  s.buildings = [
    { id: 1, type: 'cottage', model: 'cottage', x: 2, y: 2, width: 3, depth: 3, rotation: 0, built_at: T0 - 86_400_000 },
    at(2, 'coop', 10, ['hen_white', 'hen_brown', 'hen_white']),
    { ...at(3, 'barn', 30, ['cow', 'cow']), cutouts: [[0, 0, 2, 2]] },
    at(4, 'sheep_pen', 50, ['sheep', 'sheep', 'sheep', 'sheep']),
  ];
  s.drops = [
    drop(1, 2, 0, T0 - MIN), // laid by the first hen
    drop(2, 2, 2, T0 - MIN), // laid by the third hen: stays
    drop(3, 2, 0, T0 + MIN), // the first hen's on its way: stays
    drop(4, 2, 1, T0 + MIN), // the second hen's on its way: goes
    drop(5, 3, 1, T0 + 10 * MIN, 'milk'), // the second cow's on its way: goes
    drop(6, 4, 3, T0, 'wool'), // laid exactly now by the fourth sheep: stays
  ];
  s.drop_seq = 6;
  return s;
}

describe('SEN-C-600 trimming old saves to one animal per pen', () => {
  it('keeps the first animal, laid products and the first one\'s product on its way; removes the others and theirs', () => {
    const s = oldSave();
    expect(trimLivestock(s, T0)).toEqual({ buildings: 3, animals: 6, drops: 2 });
    expect(s.buildings.map(b => b.animals)).toEqual([undefined, ['hen_white'], ['cow'], ['sheep']]);
    expect(s.drops.map(d => d.id)).toEqual([1, 2, 3, 6]);
    expect(s.drop_seq).toBe(6);
    // The laid ones are still picked up; the first hen still lays.
    expect(run(s, [{ type: 'pick_up', drop: 2 }, { type: 'pick_up', drop: 6 }]).bag).toMatchObject({ egg: 1, wool: 1 });
    expect(run(s, [{ type: 'pick_up', drop: 3 }], T0 + MIN).bag.egg).toBe(1);
  });

  it('a second pass removes nothing; a save without pens or with one animal each is left alone', () => {
    const s = oldSave();
    trimLivestock(s, T0);
    const once = structuredClone(s);
    expect(trimLivestock(s, T0 + MIN)).toBeNull();
    expect(s).toEqual(once);
    const plain = withEconomy({ ...emptyFarm() });
    expect(trimLivestock(plain, T0)).toBeNull();
    expect(trimLivestock({ ...plain, buildings: undefined } as unknown as ParcelFarmState, T0)).toBeNull();
  });
});

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('SEN-C-600 PostgreSQL: trimLivestockOnce runs once on deploy', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });
  beforeEach(async () => { await truncateAll(pool); });

  const insert = async (parcel: string, farm: ParcelFarmState) => {
    const player = randomUUID();
    await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at) VALUES ($1, $2, 0, 0)', [player, 'test:' + player]);
    await pool.query(`INSERT INTO parcel_claims (community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng,
      claimed_at, farm_version, farm_state, updated_at) VALUES ('sf', 0, $1, $2, 'free', 'sf-dynamic-farm-20261125-r8', 37.7, -122.4, 0, 3, $3, 5)`,
    [parcel, player, JSON.stringify(farm)]);
  };
  const read = async (parcel: string) =>
    (await pool.query('SELECT farm_state, farm_version, updated_at FROM parcel_claims WHERE parcel_id = $1', [parcel])).rows[0];

  it('trims every parcel in one transaction, bumps changed versions, records itself; a rerun changes nothing', async () => {
    await insert('p-old', oldSave());
    const plain = withEconomy({ ...emptyFarm() });
    await insert('p-plain', plain);
    const first = await trimLivestockOnce(pool, T0);
    expect(first).toEqual({ applied: true, parcels: 1, buildings: 3, animals: 6, drops: 2 });
    const old = await read('p-old');
    expect(old.farm_state.buildings.map((b: { animals?: string[] }) => b.animals ?? null)).toEqual([null, ['hen_white'], ['cow'], ['sheep']]);
    expect(old.farm_state.drops.map((d: DropState) => d.id)).toEqual([1, 2, 3, 6]);
    expect(old.farm_version).toBe(4);
    expect(Number(old.updated_at)).toBe(T0);
    const untouched = await read('p-plain');
    expect(untouched.farm_version).toBe(3);
    expect(untouched.farm_state).toEqual(JSON.parse(JSON.stringify(plain)));
    const record = (await pool.query('SELECT applied_at, detail FROM data_migrations WHERE id = $1', [LIVESTOCK_TRIM_ID])).rows[0];
    expect(Number(record.applied_at)).toBe(T0);
    expect(record.detail).toEqual({ parcels: 1, buildings: 3, animals: 6, drops: 2 });

    // Animals bought after the deploy stay through a restart (a second run).
    const bought = structuredClone(old.farm_state) as ParcelFarmState;
    bought.buildings[1].animals = ['hen_white', 'hen_brown', 'hen_white'];
    await pool.query('UPDATE parcel_claims SET farm_state = $2 WHERE parcel_id = $1', ['p-old', JSON.stringify(bought)]);
    await insert('p-new', oldSave());
    expect(await trimLivestockOnce(pool, T0 + MIN)).toEqual({ applied: false, parcels: 0, buildings: 0, animals: 0, drops: 0 });
    expect((await read('p-old')).farm_state.buildings[1].animals).toEqual(['hen_white', 'hen_brown', 'hen_white']);
    expect((await read('p-new')).farm_version).toBe(3);
  });

  it('two processes starting at once trim once', async () => {
    await insert('p-old', oldSave());
    const [a, b] = await Promise.all([trimLivestockOnce(pool, T0), trimLivestockOnce(pool, T0)]);
    expect([a.applied, b.applied].sort()).toEqual([false, true]);
    expect((await read('p-old')).farm_version).toBe(4);
  });

  it('a failure part way rolls everything back, the record too, so the next start runs it', async () => {
    await insert('p-old', oldSave());
    const broken = new Proxy(pool, { get(target, key) {
      if (key !== 'connect') return Reflect.get(target, key);
      return async () => {
        const client = await target.connect();
        const query = client.query.bind(client);
        const patched = client as unknown as { query: unknown; release: (error?: Error) => void };
        const release = client.release.bind(client);
        patched.query = (text: unknown, ...rest: unknown[]) =>
          typeof text === 'string' && text.startsWith('UPDATE data_migrations') ? Promise.reject(new Error('boom')) : query(text as string, ...(rest as []));
        // Back to the pool as it was, so later tests do not get the failing client.
        patched.release = (error?: Error) => { patched.query = query; patched.release = release; release(error); };
        return client;
      };
    } });
    await expect(trimLivestockOnce(broken, T0)).rejects.toThrow('boom');
    expect((await read('p-old')).farm_version).toBe(3);
    expect((await pool.query('SELECT 1 FROM data_migrations WHERE id = $1', [LIVESTOCK_TRIM_ID])).rowCount).toBe(0);
    expect((await trimLivestockOnce(pool, T0)).applied).toBe(true);
  });
});

/**
 * SEN-C-601：客户端和服务端同一套买动物规则。tests/dynamic_farm/fixtures/animal_buy_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_animals_sheet.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果
 * （文件由 tools/dev/dynamic_farm/animal_buy_cases.ts 按服务端生成）。
 */
describe('SEN-C-601 the client runs the same buy_animal cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'animal_buy_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(15));
  for (const c of shared.cases) {
    it(c.name, () => {
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag, energy: r.state.energy,
        coins: r.state.coins, bag_animals: r.state.bag_animals ?? {} } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
    });
  }
});
