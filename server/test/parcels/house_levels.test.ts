/**
 * SEN-C-795（R17 每栋单独升，所有者 SEN-Q-1231“每栋建筑单独升级”、SEN-Q-1254 选 A；SEN-C-771 第 2 版细则 1–3、6、8，第 3.2 节）：
 * 鸡舍、牛棚、羊圈每座各有等级，升哪座付哪座，价钱不随座数涨、不加占地；新盖的从一级起；一座住几只看这座的等级；加成只给这座里的；
 * 拆掉时这座升级花的也退 1/5。SEN-C-816：买到的动物进背包（名额按人算，buy.max），一座住几只管的是从背包放进棚（place_animal）。
 * SEN-C-825：按批买（R15），每次升级多住的正好是下一批。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { demolishRefund, upgradeRefund } from '../../src/parcels/blueprints.js';
import { abandonPlotFarm, applyFarmCommands, emptyFarm, houseExtra, ownedAnimals, parseFarmCommands, rebaseFarm, welcome, type FarmCommand,
  type ParcelFarmState } from '../../src/parcels/farm.js';
import { houseBonus, houseCapacity, houseLevelOf, loadParcelRules, nextHouseLevel, parseParcelRules, upgradesCost,
  type ParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
/** Placing several pens needs more land than a new parcel has: the land rule left out (land is SEN-C-776's, not this card's). */
const roomy: ParcelRules = { ...rules, land: undefined };
const T0 = Date.UTC(2026, 11, 14, 4);
const DAY = 86_400_000;
const FEED = { coop: 'crop_carrot', barn: 'crop_corn', sheep_pen: 'wild_herb' } as const;
type Pen = keyof typeof FEED;
const up = (building: number): FarmCommand => ({ type: 'upgrade_building', building });
const place = (building: number): FarmCommand => ({ type: 'place_animal', building });

function run(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules): ParcelFarmState {
  const out = applyFarmCommands(r, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail)}`);
  return out.state;
}
const refused = (state: ParcelFarmState, commands: FarmCommand[], expected: Record<string, unknown>) => {
  const frozen = structuredClone(state);
  expect(applyFarmCommands(rules, state, commands, T0)).toEqual({ ok: false, ...expected });
  expect(state).toEqual(frozen);
};

/** 农场 level 级、养殖 15 级，这块地上盖好 n 座 type（编号 1..n；SEN-C-816 盖下是空的，各买一只放进去），金币和材料清零。 */
function farmWith(type: Pen, n: number, level = 15): ParcelFarmState {
  let s = welcome(rules, emptyFarm(), T0 - 3 * DAY)!;
  s.level = level;
  s.skills = { xp: { ranching: rules.skills!.list.ranching.xp[13] }, firsts: [] };
  s.blueprints_claimed = { barn: T0, sheep_pen: T0 };
  s.coins = 1_000_000;
  s.bag = { ...s.bag, wood: 999, stone: 999 };
  for (let i = 0; i < n; i++) s = run(s, [{ type: 'place_building', building: type, x: 2 + i * 14, y: 2, rotation: 0 }], T0, roomy);
  for (const b of s.buildings) if (!b.animals!.length) {
    s.bag[FEED[type]] = 999;
    s = run(s, [{ type: 'buy_animal', building: b.id }, place(b.id)]);
  }
  s.coins = 0;
  s.bag = {};
  // SEN-C-825: a second house's buy is a whole batch (the 2nd–3rd hens …); only the one placed is kept.
  delete s.bag_animals;
  return s;
}
/** 够付 type 从 from 级升到 to 级的金币和木石。 */
function fund(s: ParcelFarmState, type: Pen, from: number, to: number): ParcelFarmState {
  const l = rules.buildings[type].livestock!;
  const need = upgradesCost(l, to);
  const had = upgradesCost(l, from);
  return { ...s, coins: s.coins + need.coins - had.coins,
    bag: { ...s.bag, wood: (s.bag.wood ?? 0) + need.materials.wood - (had.materials.wood ?? 0),
      stone: (s.bag.stone ?? 0) + need.materials.stone - (had.materials.stone ?? 0) } };
}

describe('SEN-C-795 rules: the R17 table per building', () => {
  it('each level\'s price, farm level, capacity and bonus are the final plan\'s R17 table (SEN-C-771 v2 §3.2), Lv1 the Q-957 numbers', () => {
    const table = {
      coop: { cap: [6, 10, 14], levels: [[9, 2400, 30, 20, 15], [13, 9000, 60, 40, 30]] },
      barn: { cap: [4, 6, 8], levels: [[11, 5000, 50, 40, 15], [15, 12000, 80, 60, 30]] },
      sheep_pen: { cap: [8, 12, 16], levels: [[13, 6000, 50, 50, 15], [15, 14000, 80, 80, 30]] },
    } as const;
    for (const [type, want] of Object.entries(table)) {
      const l = rules.buildings[type].livestock!;
      expect([1, 2, 3].map(n => houseCapacity(l, n))).toEqual(want.cap);
      expect([1, 2, 3].map(n => houseBonus(l, n))).toEqual([0, 15, 30]);
      expect(l.levels!.map(v => [v.farm_level, v.coins, v.materials.wood, v.materials.stone, v.bonus_percent])).toEqual(want.levels);
      expect(nextHouseLevel(l, 3)).toBeNull();
    }
    // Folded into coins at 10 a Timber and 20 a Stone (SEN-C-771 §3.2): 3,100 / 10,400, 6,300 / 14,000, 7,500 / 16,400.
    const folded = (type: string) => rules.buildings[type].livestock!.levels!.map(v => v.coins + 10 * v.materials.wood + 20 * v.materials.stone);
    expect([folded('coop'), folded('barn'), folded('sheep_pen')]).toEqual([[3100, 10400], [6300, 14000], [7500, 16400]]);
    // Other buildings have no levels.
    for (const type of ['cottage', 'well', 'lemon_tree']) expect(rules.buildings[type].livestock?.levels).toBeUndefined();
  });

  it('reads a building\'s level: none, malformed or below 1 is Lv1; past the top it is the top', () => {
    const l = rules.buildings.coop.livestock!;
    for (const level of [undefined, 0, -2, 1.5, '2', null]) expect(houseLevelOf(l, { level })).toBe(1);
    expect(houseLevelOf(l, { level: 2 })).toBe(2);
    expect(houseLevelOf(l, { level: 9 })).toBe(3);
  });

  it('refuses malformed levels or capacity at load time', () => {
    const l = rules.buildings.coop.livestock!;
    const withLevels = (change: object) => () => parseParcelRules(structuredClone({ ...rules, buildings: { ...rules.buildings,
      coop: { ...rules.buildings.coop, livestock: { ...l, ...change } } } }));
    expect(withLevels({})).not.toThrow();
    expect(withLevels({ levels: undefined })).not.toThrow(); // no upgrades
    expect(withLevels({ capacity: undefined, levels: undefined })).not.toThrow(); // Lv1 holds buy.max
    const lv = l.levels!;
    for (const bad of [
      { capacity: 0 }, { capacity: 15 }, { capacity: 2.5 },
      { levels: [] }, { levels: 'x' },
      { levels: [{ ...lv[0], capacity: 5 }, lv[1]] }, // fewer than Lv1
      { levels: [lv[0], { ...lv[1], capacity: 9 }] }, // fewer than Lv2
      { levels: [lv[0], { ...lv[1], capacity: 15 }] }, // more than buy.max
      { levels: [lv[0], { ...lv[1], farm_level: 8 }] }, // opens before the level under it
      { levels: [{ ...lv[0], coins: -1 }, lv[1]] },
      { levels: [{ ...lv[0], materials: { wood: 0 } }, lv[1]] },
      { levels: [{ ...lv[0], materials: [] }, lv[1]] },
      { levels: [{ ...lv[0], bonus_percent: 1001 }, lv[1]] },
      { levels: [{ ...lv[0], farm_level: undefined }, lv[1]] },
    ]) expect(withLevels(bad)).toThrow(/coop\.livestock\.(levels|capacity)/);
  });
});

describe('SEN-C-795 upgrade_building', () => {
  it('parses a positive whole building id only', () => {
    expect(parseFarmCommands([{ type: 'upgrade_building', building: 2, level: 3 }])).toEqual([{ type: 'upgrade_building', building: 2 }]);
    for (const bad of [{ type: 'upgrade_building' }, { type: 'upgrade_building', building: 0 }, { type: 'upgrade_building', building: '1' }])
      expect(parseFarmCommands([bad])).toBeNull();
  });

  for (const type of ['coop', 'barn', 'sheep_pen'] as const) {
    it(`${type}: upgrades only the one picked, at the table's price however many stand, no Energy, footprint unchanged`, () => {
      const l = rules.buildings[type].livestock!;
      const s = fund(farmWith(type, 3), type, 1, 2);
      const before = structuredClone(s);
      const one = run(s, [up(2)]);
      expect(one.buildings.map(b => houseLevelOf(l, b))).toEqual([1, 2, 1]);
      expect(one.buildings[1].level).toBe(2);
      expect(one.coins).toBe(0);
      expect(one.bag).toEqual({});
      expect(one.energy).toEqual(before.energy);
      // Not ×1.25 for the three standing: a second one costs the same.
      const two = run(fund(one, type, 1, 2), [up(3)]);
      expect(two.buildings.map(b => houseLevelOf(l, b))).toEqual([1, 2, 2]);
      expect(two.coins).toBe(0);
      // Lv3 after Lv2, the table's Lv3 price.
      const three = run(fund(two, type, 2, 3), [up(2)]);
      expect(three.buildings.map(b => houseLevelOf(l, b))).toEqual([1, 3, 2]);
      expect(three.coins).toBe(0);
      // The footprint, place, animals and drops are as they were.
      const { level: _l, ...rest } = three.buildings[1];
      expect(rest).toEqual(before.buildings[1]);
      refused(fund(three, type, 1, 3), [up(2)], { index: 0, code: 'BUILDING_MAX_LEVEL', detail: { building: 2, level: 3 } });
    });
  }

  it('a new one goes down at Lv1 whatever the others are', () => {
    const s = run(fund(farmWith('coop', 1), 'coop', 1, 3), [up(1), up(1)]);
    const more = run({ ...s, bag: { wood: 50, stone: 50 } }, [{ type: 'place_building', building: 'coop', x: 30, y: 2, rotation: 0 }], T0, roomy);
    expect(more.buildings.map(b => b.level)).toEqual([3, undefined]);
  });

  it('waits for the farm level, then takes materials before coins; short of either nothing is taken', () => {
    const l = rules.buildings.coop.livestock!;
    const [lv2, lv3] = l.levels!;
    refused(fund(farmWith('coop', 1, 8), 'coop', 1, 2), [up(1)], { index: 0, code: 'CONDITION_NOT_MET', detail: { level: 8, min_level: 9 } });
    const at9 = run(fund(farmWith('coop', 1, 9), 'coop', 1, 2), [up(1)]);
    refused(fund(at9, 'coop', 2, 3), [up(1)], { index: 0, code: 'CONDITION_NOT_MET', detail: { level: 9, min_level: 13 } });
    const full = fund(farmWith('coop', 1), 'coop', 1, 2);
    refused({ ...full, bag: { ...full.bag, wood: lv2.materials.wood - 1 } }, [up(1)],
      { index: 0, code: 'NOT_ENOUGH', detail: { item: 'wood', have: lv2.materials.wood - 1, need: lv2.materials.wood } });
    refused({ ...full, coins: lv2.coins - 1 }, [up(1)], { index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: lv2.coins - 1, need: lv2.coins } });
    // Two in one batch need both prices.
    refused(full, [up(1), up(1)], { index: 1, code: 'NOT_ENOUGH', detail: { item: 'wood', have: 0, need: lv3.materials.wood } });
  });

  it('a building that has no levels, or none at all, is refused', () => {
    const s = fund(farmWith('coop', 1), 'coop', 1, 2);
    refused(s, [up(9)], { index: 0, code: 'NO_BUILDING', detail: { building: 9 } });
    const cottage = run(s, [{ type: 'place_building', building: 'cottage', x: 40, y: 20, rotation: 0 }], T0, roomy);
    refused(cottage, [up(2)], { index: 0, code: 'NOT_UPGRADABLE', detail: { building: 2 } });
  });
});

describe('SEN-C-795 a building holds what its level allows', () => {
  for (const type of ['coop', 'barn', 'sheep_pen'] as const) {
    it(`${type}: animals from the bag go in up to its level\'s capacity (SEN-C-816 place_animal); the quota is the player\'s buy.max`, () => {
      const l = rules.buildings[type].livestock!;
      const look = l.buy!.animals?.[0] ?? l.animals[0];
      let s = farmWith(type, 2);
      // Bought up to the quota: all of them wait in the bag, however full the houses are.
      s.bag_animals = { [type]: Array(l.buy!.max - 2).fill(look) };
      expect(ownedAnimals(s, type)).toBe(l.buy!.max);
      expect(applyFarmCommands(rules, { ...s, coins: 100_000, bag: { [l.feed]: 999 } }, [{ type: 'buy_animal', building: 1 }], T0))
        .toMatchObject({ ok: false, code: 'ANIMAL_LIMIT', detail: { building: 1, max: l.buy!.max } });
      const fill = (state: ParcelFarmState, id: number, to: number): ParcelFarmState =>
        run(state, Array(to - state.buildings.find(b => b.id === id)!.animals!.length).fill(place(id)));
      const full = (state: ParcelFarmState, id: number, max: number) =>
        expect(applyFarmCommands(rules, state, [place(id)], T0)).toEqual({ ok: false, index: 0, code: 'HOUSE_FULL', detail: { building: id, max } });
      s = fill(s, 1, houseCapacity(l, 1));
      full(s, 1, houseCapacity(l, 1));
      s = run(fund(s, type, 1, 2), [up(1)]);
      s = fill(s, 1, houseCapacity(l, 2));
      full(s, 1, houseCapacity(l, 2));
      // A Lv3 house holds the whole quota: the other house's one comes back to the bag and goes in too.
      s = run(fund(s, type, 2, 3), [up(1), { type: 'stow_animal', building: 2 }]);
      s = fill(s, 1, houseCapacity(l, 3));
      expect(s.buildings[0].animals).toHaveLength(l.buy!.max);
      expect(s.bag_animals).toBeUndefined();
      expect(applyFarmCommands(rules, s, [place(2)], T0)).toMatchObject({ ok: false, code: 'NO_ANIMAL' });
      // The other one is still Lv1: full at Lv1's capacity.
      s = run({ ...s, bag_animals: { [type]: Array(houseCapacity(l, 1) + 1).fill(look) } }, Array(houseCapacity(l, 1)).fill(place(2)));
      full(s, 2, houseCapacity(l, 1));
    });
  }

  for (const type of ['coop', 'barn', 'sheep_pen'] as const) {
    it(`SEN-C-825 ${type}: a full house's next batch (R15) is bought whole into the bag; each upgrade's extra room takes exactly the next batch`, () => {
      const l = rules.buildings[type].livestock!;
      const look = l.buy!.animals?.[0] ?? l.animals[0];
      let s = farmWith(type, 1);
      s = run({ ...s, bag_animals: { [type]: Array(houseCapacity(l, 1) - 1).fill(look) } }, Array(houseCapacity(l, 1) - 1).fill(place(1)));
      let paid = 0;
      for (const level of [2, 3]) {
        const before = houseCapacity(l, level - 1);
        expect(s.buildings[0].animals).toHaveLength(before);
        const batch = l.buy!.batches.find(b => b.to > before)!;
        // A full house does not stop the purchase (SEN-C-784 §3): the whole batch waits in the bag.
        s = run({ ...s, coins: batch.coins, bag: { [l.feed]: batch.feed } }, [{ type: 'buy_animal', building: 1 }]);
        paid += batch.coins;
        expect([s.coins, s.bag[l.feed]]).toEqual([0, undefined]);
        expect(s.bag_animals![type]).toHaveLength(batch.to - before);
        expect(applyFarmCommands(rules, s, [place(1)], T0)).toEqual({ ok: false, index: 0, code: 'HOUSE_FULL', detail: { building: 1, max: before } });
        // The upgrade's room is the batch: all of it goes in, the house full again at its new level.
        s = run(fund(s, type, level - 1, level), [up(1), ...Array(batch.to - before).fill(place(1))]);
        expect(s.buildings[0].animals).toHaveLength(houseCapacity(l, level));
        expect(s.bag_animals).toBeUndefined();
      }
      // The batches past Lv1 sum to R15's: hens 720 + 1,000, cows 1,000 + 1,200, sheep 1,600 + 2,000.
      expect(paid).toBe({ coop: 1720, barn: 2200, sheep_pen: 3600 }[type]);
      expect(applyFarmCommands(rules, { ...s, coins: 100_000, bag: { [l.feed]: 999 } }, [{ type: 'buy_animal', building: 1 }], T0))
        .toMatchObject({ ok: false, code: 'ANIMAL_LIMIT', detail: { building: 1, max: l.buy!.max } });
    });
  }
});

describe('SEN-C-795 the bonus is only for that building', () => {
  it('a Lv2 coop lays 15 % more, a Lv3 one 30 %, a Lv1 one next to them none; the trough grows with the hens', () => {
    const l = rules.buildings.coop.livestock!;
    let s = farmWith('coop', 3);
    s = run(fund(s, 'coop', 1, 2), [up(2)]);
    s = run(fund(s, 'coop', 1, 3), [up(3), up(3)]);
    // One hen each, fed again and again (the drops picked up in between) over many days.
    let laid = [0, 0, 0];
    let meals = 0;
    let now = T0;
    for (let round = 0; round < 50; round++) {
      s = { ...s, bag: { ...s.bag, crop_carrot: 60 }, energy: undefined };
      s = run(s, [1, 2, 3].map(id => ({ type: 'feed', building: id, count: 20 }) as FarmCommand), now);
      now += 11 * 3_600_000;
      for (const d of s.drops) laid[d.building - 1] += d.amount;
      s = run(s, s.drops.map(d => ({ type: 'pick_up', drop: d.id }) as FarmCommand), now);
      meals += 20;
    }
    expect(meals).toBe(1000);
    expect(laid[0]).toBe(1000);
    expect(laid[1]).toBeGreaterThan(1100);
    expect(laid[1]).toBeLessThan(1200);
    expect(laid[2]).toBeGreaterThan(1250);
    expect(laid[2]).toBeLessThan(1350);
    // The extra is the same on the client (hash32 of the building and drop ids).
    const b = s.buildings[2];
    expect([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(id => houseExtra(l, b, id))).toEqual([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(id => houseExtra(l, { ...b }, id)));
    expect(houseExtra(l, s.buildings[0], 1)).toBe(0);
  });
});

describe('SEN-C-795 demolishing an upgraded one gives back a fifth of its upgrades too (SEN-Q-1254 A ②)', () => {
  it('a Lv3 coop: the building\'s fifth plus 2,280 coins, 18 Timber and 12 Stone', () => {
    const plain = demolishRefund(rules, 'coop', 1);
    expect(demolishRefund(rules, 'coop', 1, 3)).toEqual({ coins: plain.coins + 2280,
      materials: { wood: (plain.materials.wood ?? 0) + 18, stone: (plain.materials.stone ?? 0) + 12 } });
    expect(demolishRefund(rules, 'coop', 1, 2)).toEqual({ coins: plain.coins + 480,
      materials: { wood: (plain.materials.wood ?? 0) + 6, stone: (plain.materials.stone ?? 0) + 4 } });
    // A Lv2 barn: 1,000 coins, 10 Timber, 8 Stone more; a Lv3 sheep pen: 4,000, 26, 26.
    const barn = demolishRefund(rules, 'barn', 1);
    expect(demolishRefund(rules, 'barn', 1, 2)).toEqual({ coins: barn.coins + 1000, materials: { wood: barn.materials.wood + 10, stone: barn.materials.stone + 8 } });
    const pen = demolishRefund(rules, 'sheep_pen', 1);
    expect(demolishRefund(rules, 'sheep_pen', 1, 3)).toEqual({ coins: pen.coins + 4000, materials: { wood: pen.materials.wood + 26, stone: pen.materials.stone + 26 } });
    // SEN-C-800: demolished through the edit mode's save_layout; SEN-C-816: its hen goes into the bag.
    const s = run(fund(farmWith('coop', 1), 'coop', 1, 3), [up(1), up(1)]);
    const gone = run(s, [{ type: 'save_layout', moves: [], demolish: [1] }]);
    expect(gone.coins).toBe(plain.coins + 2280);
    expect(gone.bag).toMatchObject({ wood: (plain.materials.wood ?? 0) + 18, stone: (plain.materials.stone ?? 0) + 12 });
    expect(gone.bag_animals).toEqual({ coop: s.buildings[0].animals });
  });

  it('SEN-C-816 (in place of V-2873): a Lv3 coop\'s 14 hens go into the bag on a dataset rebase; a new coop is Lv1, goes down empty and takes 6 of them', () => {
    let s = run(fund(farmWith('coop', 1), 'coop', 1, 3), [up(1), up(1)]);
    s = run({ ...s, bag_animals: { coop: Array(13).fill('hen_brown') } }, Array(13).fill(place(1)));
    expect(s.buildings[0].animals).toHaveLength(14);
    s = rebaseFarm(rules, s, T0);
    expect(s.bag_animals?.coop).toHaveLength(14);
    expect(s).not.toHaveProperty('stored_animals');
    s = run({ ...s, bag: { ...s.bag, wood: 99, stone: 99 } }, [{ type: 'place_building', building: 'coop', x: 2, y: 2, rotation: 0 }], T0, roomy);
    expect(s.buildings[0].level).toBeUndefined();
    expect(s.buildings[0].animals).toEqual([]);
    s = run(s, Array(6).fill(place(1)));
    expect(applyFarmCommands(rules, s, [place(1)], T0)).toMatchObject({ ok: false, code: 'HOUSE_FULL', detail: { building: 1, max: 6 } });
    expect(s.bag_animals?.coop).toHaveLength(8);
    expect(ownedAnimals(s, 'coop')).toBe(14);
  });

  it('abandoning a bought plot (SEN-C-779) counts an upgraded building\'s upgrades as a demolish would: a fifth of them back', () => {
    const lv3 = run(fund(farmWith('coop', 1), 'coop', 1, 3), [up(1), up(1)]);
    const plain = abandonPlotFarm(rules, farmWith('coop', 1), T0).refund;
    const gone = abandonPlotFarm(rules, lv3, T0);
    const back = gone.refund;
    // SEN-C-816: its hen into the bag (SEN-C-779's 'kept for the next one' replaced).
    expect(gone.state.bag_animals).toEqual({ coop: lv3.buildings[0].animals });
    expect(gone.state).not.toHaveProperty('stored_animals');
    expect(back.coins - plain.coins).toBe(2280);
    expect([(back.materials.wood ?? 0) - (plain.materials.wood ?? 0), (back.materials.stone ?? 0) - (plain.materials.stone ?? 0)]).toEqual([18, 12]);
    expect(upgradeRefund(rules, 'coop', 1)).toEqual({ coins: 0, materials: {} });
    expect(upgradeRefund(rules, 'coop', 3)).toEqual({ coins: 2280, materials: { wood: 18, stone: 12 } });
  });

  it('a dataset rebase gives the upgrades back whole, with the buildings\' price', () => {
    const s = run(fund(farmWith('barn', 1), 'barn', 1, 2), [up(1)]);
    const plain = rebaseFarm(rules, farmWith('barn', 1), T0);
    const moved = rebaseFarm(rules, s, T0);
    expect(moved.coins - plain.coins).toBe(5000);
    expect([moved.bag.wood - (plain.bag.wood ?? 0), moved.bag.stone - (plain.bag.stone ?? 0)]).toEqual([50, 40]);
  });
});

/**
 * SEN-C-795：客户端和服务端同一套按栋升级规则。tests/dynamic_farm/fixtures/house_level_cases.json（tools/dev/dynamic_farm/house_level_cases.ts
 * 生成）的每个用例在这里按服务端跑，客户端 tests/dynamic_farm/test_house_levels.gd 按同一份跑。
 */
describe('SEN-C-795 the client runs the same house level cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'house_level_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(10));
  for (const c of shared.cases) {
    it(c.name, () => {
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
      const got = r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, coins: r.state.coins, bag: r.state.bag,
        ...(r.state.bag_animals ? { bag_animals: r.state.bag_animals } : {}) }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
      expect(got).toEqual(c.expect);
    });
  }
});

