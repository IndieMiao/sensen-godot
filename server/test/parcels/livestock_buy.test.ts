/**
 * SEN-C-600（所有者 SEN-C-592#3）：新建的鸡棚、牛棚、羊圈只带 1 只；在 Scott 处花金币和这种动物的饲料买更多（buy_animal），
 * 到上限就拒；上限、价格和地上产物上限按所有者批的 Q-957 表（C-600#26）；老存档部署时删到每栋 1 只（livestock_trim.ts），只跑一次。
 * SEN-C-825：第 2 只起按方案最终版 R15 的批一批一批买（rules.ts nextAnimals）。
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
import { loadParcelRules, MAX_ANIMALS, nextAnimals, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';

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
  it('the coop comes with one hen, the barn and pen empty with their first animal to buy (SEN-C-775); caps and batch prices are the final plan\'s R15 (SEN-C-825)', () => {
    expect(rules.buildings.coop.livestock!.animals).toEqual(['hen_white']);
    // SEN-C-775 (R15, C-748 final §7): the cow and the sheep open a level after their buildings, bought at Scott's: 200 and 100 coins.
    expect(rules.buildings.barn.livestock!.animals).toEqual([]);
    expect(rules.buildings.barn.livestock!.buy!.first).toEqual({ coins: 200, feed: 0 });
    expect(rules.buildings.sheep_pen.livestock!.animals).toEqual([]);
    expect(rules.buildings.sheep_pen.livestock!.buy!.first).toEqual({ coins: 100, feed: 0 });
    // SEN-C-825 (design SEN-C-784 v5 §3, SEN-C-771 rule 4): from the 2nd animal on they are bought in R15's batches (C-748 final §7,
    // owner SEN-Q-1201 A), "the 2nd–3rd hens 140 coins (Ranching 1)" …; the feed is Q-957's per head (C-600#26: 5 carrots, 10 corn,
    // 6 Wild Herb) times the batch. SEN-C-795's per-head split is gone; its sums were these.
    // SEN-C-795 (R17, SEN-Q-1254 A): a Lv1 building holds the Q-957 numbers (6 / 4 / 8, `capacity`); the most (`max`, the quota) is what
    // a Lv3 one holds (14 / 8 / 16); the ground holds a full Lv3 trough, SEN-C-777 the auto feeder's 16 hours of it.
    const table = {
      coop: { cap: 6, max: 14, item: 'crop_carrot', ground: 448, each: 5,
        batches: [[2, 3, 140, 1], [4, 6, 360, 3], [7, 10, 720, 10], [11, 14, 1000, 15]] },
      barn: { cap: 4, max: 8, item: 'crop_corn', ground: 64, each: 10, batches: [[2, 4, 900, 5], [5, 6, 1000, 12], [7, 8, 1200, 15]] },
      sheep_pen: { cap: 8, max: 16, item: 'wild_herb', ground: 64, each: 6, batches: [[2, 8, 1330, 8], [9, 12, 1600, 14], [13, 16, 2000, 15]] },
    } as const;
    for (const [type, want] of Object.entries(table)) {
      const l = rules.buildings[type].livestock!;
      expect(l.buy!.max).toBe(want.max);
      expect(l.capacity).toBe(want.cap);
      expect(l.levels!.at(-1)!.capacity).toBe(want.max);
      expect(l.buy!.max).toBeLessThanOrEqual(MAX_ANIMALS);
      expect(l.buy!.batches).toEqual(want.batches.map(([from, to, coins, ranching]) => ({ to, coins, feed: want.each * (to - from + 1), ranching })));
      expect(l.feed).toBe(want.item);
      expect(l.max_ground).toBe(want.ground);
      expect(l.spots.length).toBeGreaterThanOrEqual(1);
    }
    // The upgrades' extra room (SEN-C-795) is whole batches: a Lv1/Lv2/Lv3 house's capacity ends a batch, so a full house's worth is
    // bought batch by batch (hens 6 → 10 → 14, cows 4 → 6 → 8, sheep 8 → 12 → 16).
    for (const type of Object.keys(table)) {
      const l = rules.buildings[type].livestock!;
      const ends = l.buy!.batches.map(b => b.to);
      for (const cap of [l.capacity!, ...l.levels!.map(v => v.capacity)]) expect([type, cap, ends.includes(cap)]).toEqual([type, cap, true]);
    }
  });

  it('nextAnimals: the whole batch the next one is in, the hens alternating brown and white, cows and sheep like the first', () => {
    const coop = rules.buildings.coop.livestock!;
    expect(nextAnimals(coop, 1)).toEqual({ count: 2, coins: 140, feed: 10, animals: ['hen_brown', 'hen_white'], ranching: 1 });
    expect(nextAnimals(coop, 3)).toEqual({ count: 3, coins: 360, feed: 15, animals: ['hen_brown', 'hen_white', 'hen_brown'], ranching: 3 });
    expect(nextAnimals(coop, 6)).toEqual({ count: 4, coins: 720, feed: 20, animals: ['hen_white', 'hen_brown', 'hen_white', 'hen_brown'], ranching: 10 });
    expect(nextAnimals(coop, 10)).toMatchObject({ count: 4, coins: 1000, feed: 20, ranching: 15 });
    expect(nextAnimals(coop, 14)).toBeNull();
    // SEN-C-775: an empty building's first animal at buy.first, opening at livestock.open.ranching; a batch of one.
    expect(nextAnimals(coop, 0)).toEqual({ count: 1, coins: 0, feed: 0, animals: ['hen_brown'], ranching: 1 });
    const barn = rules.buildings.barn.livestock!;
    expect(nextAnimals(barn, 0)).toEqual({ count: 1, coins: 200, feed: 0, animals: ['cow'], ranching: 3 });
    expect(nextAnimals(barn, 1)).toEqual({ count: 3, coins: 900, feed: 30, animals: ['cow', 'cow', 'cow'], ranching: 5 });
    expect(nextAnimals(rules.buildings.sheep_pen.livestock!, 1)).toEqual({ count: 7, coins: 1330, feed: 42, animals: Array(7).fill('sheep'), ranching: 8 });
    // An old save bought one at a time (before SEN-C-825) can stand inside a batch: the rest of it, at its share (rounded), the batch's sum kept.
    expect(nextAnimals(coop, 2)).toEqual({ count: 1, coins: 70, feed: 5, animals: ['hen_white'], ranching: 1 });
    expect(nextAnimals(coop, 4)).toEqual({ count: 2, coins: 240, feed: 10, animals: ['hen_white', 'hen_brown'], ranching: 3 });
    expect(nextAnimals(coop, 13)).toEqual({ count: 1, coins: 250, feed: 5, animals: ['hen_brown'], ranching: 15 });
    expect(nextAnimals(rules.buildings.sheep_pen.livestock!, 3)).toMatchObject({ count: 5, coins: 950, feed: 30 });
  });

  it('refuses a malformed buy rule at load time', () => {
    const l = rules.buildings.coop.livestock!;
    const withBuy = (buy: unknown, animals: string[] = l.animals) => () => parseParcelRules({ ...rules, buildings: { ...rules.buildings,
      coop: { ...rules.buildings.coop, livestock: { ...l, animals, buy, capacity: undefined, levels: undefined } } } });
    expect(withBuy(l.buy)).not.toThrow();
    expect(withBuy(undefined)).not.toThrow(); // no buy rule: cannot buy
    expect(withBuy({ max: 1, batches: [] })).not.toThrow();
    const batch = (to: number, coins = 10, feed = 1) => ({ to, coins, feed });
    expect(withBuy({ max: 16, batches: [batch(2), batch(5), batch(16)] })).not.toThrow();
    expect(withBuy({ max: 16, batches: Array.from({ length: 15 }, (_, i) => batch(i + 2)) })).not.toThrow(); // one a batch
    for (const bad of [
      { max: 17, batches: [batch(17)] }, // over MAX_ANIMALS
      { max: 0, batches: [] },
      { max: 3, batches: [batch(2)] }, // short of the quota
      { max: 3, batches: [batch(2), batch(4)] }, // past it
      { max: 3, batches: [batch(3), batch(3)] }, // not growing
      { max: 3, batches: [batch(1), batch(3)] }, // the 1st is buy.first's
      { max: 3, batches: [batch(2.5), batch(3)] },
      { max: 2, batches: [] },
      { max: 2, batches: [{ to: 2, coins: -1, feed: 1 }] },
      { max: 2, batches: [{ to: 2, coins: 100_001, feed: 1 }] },
      { max: 2, batches: [{ to: 2, coins: 1, feed: 1000 }] },
      { max: 2, batches: [{ to: 2, coins: 1.5, feed: 1 }] },
      { max: 2, batches: [{ to: 2, coins: 1 }] },
      { max: 2, batches: [{ coins: 1, feed: 1 }] },
      { max: 2, batches: [batch(2)], animals: [] },
      { max: 2, batches: [batch(2)], animals: ['Hen!'] },
      { max: '2', batches: [batch(2)] },
      { max: 2, prices: [{ coins: 1, feed: 1 }] }, // SEN-C-795's per-head prices are gone
      [2],
      null,
    ]) expect(withBuy(bad)).toThrow(/buy/);
    // The cap is never below the animals a new pen comes with.
    expect(withBuy({ max: 2, batches: [batch(2)] }, ['hen_white', 'hen_brown', 'hen_white'])).toThrow(/buy/);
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
    it(`${type}: each buy takes a whole batch (SEN-C-825), its coins and feed from the config, into the bag (SEN-C-816); at the quota it is refused`, () => {
      const l = rules.buildings[type].livestock!;
      const buy = l.buy!;
      const coins = buy.batches.reduce((sum, p) => sum + p.coins, 0) + 7;
      const feed = buy.batches.reduce((sum, p) => sum + p.feed, 0) + 2;
      let s = withPen(type, coins, feed);
      const energy = s.energy;
      // SEN-C-816: the quota is buy.max, every one owned counted (in houses and in the bag), however many a Lv1 house holds
      // (SEN-C-795 `capacity`; placing them is house_levels.test.ts').
      let from = 1;
      for (const batch of buy.batches) {
        const before = s;
        s = run(s, [buyOne(1)]);
        expect(s.buildings[0].animals).toHaveLength(1);
        expect(s.bag_animals![type]).toHaveLength(batch.to - 1);
        expect(ownedAnimals(s, type)).toBe(batch.to);
        expect(ownedAnimals(s, type) - ownedAnimals(before, type)).toBe(batch.to - from);
        expect(s.coins).toBe(before.coins - batch.coins);
        expect(s.bag[l.feed]).toBe(before.bag[l.feed] - batch.feed);
        from = batch.to;
      }
      expect(s.coins).toBe(7);
      expect(s.bag[l.feed]).toBe(2);
      expect(s.energy).toEqual(energy); // no Energy
      expect(s.drops).toEqual([]);
      refused(s, [buyOne(1)], { index: 0, code: 'ANIMAL_LIMIT', detail: { building: 1, max: buy.max } });
    });
  }

  it('the quota (R15: the Ranching level is how many you can have) not leaving room for the whole batch refuses it whole', () => {
    const s = withPen('coop', 10_000, 100);
    // At Ranching 9 a player with six hens (one in the coop, five in the bag) can have no more: the 7th–10th need Ranching 10 (SKILL_LOW,
    // the key's `Ranching Lv10 needed`), however much room the houses have; at 10 the four come at once, then 11–14 wait for 15.
    const six = { ...s, bag_animals: { coop: Array(5).fill('hen_brown') } };
    const ranching = (level: number) => ({ xp: { ranching: rules.skills!.list.ranching.xp[level - 2] }, firsts: [] });
    refused({ ...six, skills: ranching(9) }, [buyOne(1)], { index: 0, code: 'SKILL_LOW', detail: { skill: 'ranching', level: 9, need: 10 } });
    const ten = run({ ...six, skills: ranching(10) }, [buyOne(1)]);
    expect(ownedAnimals(ten, 'coop')).toBe(10);
    expect(ten.coins).toBe(10_000 - 720);
    refused(ten, [buyOne(1)], { index: 0, code: 'SKILL_LOW', detail: { skill: 'ranching', level: 10, need: 15 } });
    // An old save one short of the quota (bought one at a time before SEN-C-825): the one left of its batch, at its share; then Max reached.
    const one = run({ ...s, bag_animals: { coop: Array(12).fill('hen_brown') } }, [buyOne(1)]);
    expect(ownedAnimals(one, 'coop')).toBe(14);
    expect(one.coins).toBe(10_000 - 250);
    refused(one, [buyOne(1)], { index: 0, code: 'ANIMAL_LIMIT', detail: { building: 1, max: 14 } });
    // Owning more than the quota (another parcel's houses, other_animals): refused.
    refused({ ...s, bag_animals: { coop: Array(12).fill('hen_brown') }, other_animals: { coop: 2 } }, [buyOne(1)],
      { index: 0, code: 'ANIMAL_LIMIT', detail: { building: 1, max: 14 } });
  });

  it('short of feed or coins, nothing is taken; feed is checked first; the batch\'s whole price is asked', () => {
    const [p] = rules.buildings.coop.livestock!.buy!.batches;
    refused(withPen('coop', p.coins, p.feed - 1), [buyOne(1)],
      { index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: p.feed - 1, need: p.feed } });
    refused(withPen('coop', p.coins - 1, p.feed), [buyOne(1)], { index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: p.coins - 1, need: p.coins } });
    refused(withPen('coop', 0, 0), [buyOne(1)], { index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: p.feed } });
    // Exactly enough: bought, nothing left.
    const s = run(withPen('coop', p.coins, p.feed), [buyOne(1)]);
    expect(s.coins).toBe(0);
    expect(s.bag.crop_carrot).toBeUndefined();
    expect(s.buildings[0].animals).toEqual(['hen_white']);
    expect(s.bag_animals).toEqual({ coop: ['hen_brown', 'hen_white'] });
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

  it('a later refusal in the commands keeps nothing; the next batch is priced by the count after the first', () => {
    const [a, b] = rules.buildings.coop.livestock!.buy!.batches;
    const s = withPen('coop', a.coins + b.coins, a.feed + b.feed);
    refused(s, [buyOne(1), buyOne(1), buyOne(1)], { index: 2, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: 20 } });
    refused({ ...s, coins: a.coins + b.coins - 1 }, [buyOne(1), buyOne(1)], { index: 1, code: 'NOT_ENOUGH_COINS', detail: { coins: b.coins - 1, need: b.coins } });
    const two = run(s, [buyOne(1), buyOne(1)]);
    expect(two.bag_animals).toEqual({ coop: ['hen_brown', 'hen_white', 'hen_brown', 'hen_white', 'hen_brown'] });
    expect(two.coins).toBe(0);
  });

  it('a bought hen is fed and lays like the first; feeding, laying and the ground cap are unchanged', () => {
    const [p] = rules.buildings.coop.livestock!.buy!.batches;
    let s = run(withPen('coop', p.coins, p.feed + 2), [buyOne(1), placeOne(1)]);
    s = run(s, [{ type: 'feed', building: 1 }, { type: 'feed', building: 1 }]);
    expect(s.drops.map(d => d.animal)).toEqual([0, 1]);
    expect(applyFarmCommands(rules, s, [{ type: 'feed', building: 1 }], T0)).toMatchObject({ ok: false, code: 'NO_FEED' });
    expect(run(s, [{ type: 'pick_up', drop: 2 }], T0 + 2 * MIN).bag.egg).toBe(1);
  });

  it('bought animals go into the bag when the pen is demolished (SEN-C-816, even one; C-800\'s HAS_ANIMALS gone) and through a dataset rebase; a new pen goes down empty', () => {
    const [p] = rules.buildings.sheep_pen.livestock!.buy!.batches;
    const s = run(withPen('sheep_pen', p.coins, p.feed), [buyOne(1), placeOne(1), placeOne(1)]);
    expect(s.buildings[0].animals).toEqual(['sheep', 'sheep', 'sheep']);
    expect(s.bag_animals).toEqual({ sheep_pen: Array(5).fill('sheep') });
    const demolish = { type: 'save_layout', moves: [], demolish: [1] } as FarmCommand;
    const stored = run(s, [demolish]);
    expect(stored.buildings).toEqual([]);
    expect(stored.bag_animals).toEqual({ sheep_pen: Array(8).fill('sheep') });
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
    expect(moved.bag_animals).toEqual({ sheep_pen: Array(8).fill('sheep') });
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
