/** 动态农场地块内命令（C-31）：首次进入的赠品、格子一致性、背包、按服务端时间成熟。 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, grant, MAX_BATCH, MAX_BUY_COUNT, MAX_COINS, MAX_SELL_COUNT, NEVER, parseCell, parseFarmCommands, rebaseFarm,
  ownedAnimals, retireDraftBuildings, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { dayKey, maxEnergy } from '../../src/parcels/energy.js';
import { emptyBoard } from '../../src/parcels/requests.js';
import { emptyKitchen } from '../../src/parcels/kitchen.js';
import { buildingMax, communityOf, isNewerDataset, loadParcelRules, MARKET_SHOP, nextAnimals, nextFarmLevel, parseParcelRules, seedSkill, shopDaily, shopOf, type Cutout } from '../../src/parcels/rules.js';
import type { SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 10, 23, 4);
/** 首次进入后的农场。 */
const welcomed = (): ParcelFarmState => welcome(rules, emptyFarm(), T0)!;
/** SEN-C-776（R25）：开局礼包里井和鸡舍的木石已经用掉的农场（测采集、出售时只数采来的木石）。 */
const spentStarter = (): ParcelFarmState => {
  const s = welcomed();
  delete s.bag.wood;
  delete s.bag.stone;
  return s;
};

function run(state: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState {
  const out = applyFarmCommands(rules, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
}
/**
 * SEN-C-600：给编号 building 的养殖建筑买 n 只。先按规则里这几只的价补上金币和饲料，买完金币、饲料和买之前一样，
 * 只多了动物（新建的棚子只带 1 只，测多只动物时用它）。SEN-C-816：买到的进背包，再放进这座棚（place_animal）。
 * SEN-C-825：一条 buy_animal 买一整批（nextAnimals），n 要正好凑成整批。
 */
function buyAnimals(state: ParcelFarmState, building: number, n: number, now = T0): ParcelFarmState {
  const b = state.buildings.find(x => x.id === building)!;
  const l = rules.buildings[b.type].livestock!;
  // SEN-C-775: an empty barn or pen buys its first animal at buy.first. SEN-C-816: priced by every one of the kind.
  const batches: { coins: number; feed: number }[] = [];
  for (let have = ownedAnimals(state, b.type), left = n; left > 0;) {
    const next = nextAnimals(l, have)!;
    if (next.count > left) throw new Error(`buyAnimals: ${n} is not whole batches`);
    batches.push(next);
    have += next.count;
    left -= next.count;
  }
  const s = structuredClone(state);
  s.coins += batches.reduce((sum, p) => sum + p.coins, 0);
  s.bag[l.feed] = (s.bag[l.feed] ?? 0) + batches.reduce((sum, p) => sum + p.feed, 0);
  return run(s, [...batches.map(() => ({ type: 'buy_animal', building }) as FarmCommand),
    ...Array.from({ length: n }, () => ({ type: 'place_animal', building }) as FarmCommand)], now);
}
/** 井在这一格（C-151 的测试用位置，离其它测试用的格子都远）。 */
const WELL_AT = { x: 30, y: 30 };
/** SEN-C-776：先把盖一座 type 要的木石放进背包（盖完背包和放之前一样，测别的东西时用）。 */
function withPrice(state: ParcelFarmState, type: string, coins = 0): ParcelFarmState {
  const s = structuredClone(state);
  for (const [item, n] of Object.entries(rules.buildings[type].materials ?? {})) s.bag[item] = (s.bag[item] ?? 0) + n;
  s.coins += coins;
  return s;
}
/**
 * C-151：浇 cells 这几格。没有井就先领补发（水桶）、把井盖在 WELL_AT（SEN-C-776：井的木石先补进背包，盖完背包不变）；每 3 格打一次水。
 */
function watered(state: ParcelFarmState, cells: string[], now = T0): ParcelFarmState {
  let s = state.buildings?.some(b => b.type === 'well') ? state
    : run(withPrice(grant(rules, state, now)?.state ?? state, 'well'), [{ type: 'place_building', building: 'well', ...WELL_AT, rotation: 0 }], now);
  const well = s.buildings.find(b => b.type === 'well')!.id;
  for (let i = 0; i < cells.length; i += 3)
    s = run(s, [{ type: 'draw_water', building: well }, ...cells.slice(i, i + 3).map(cell => ({ type: 'water', cell }) as FarmCommand)], now);
  return s;
}

describe('dynamic_farm.json', () => {
  it('ships the owner-approved numbers: Q-39 (C-34#14) and Q-40 (C-33#14)', () => {
    // Q-39: 1 hoe and 3 carrot seeds on first entry, carrots ripe 60 s after sowing by server time.
    // SEN-C-776 (R25, final plan §9): the cottage, well and coop blueprints come from the start (economy.blueprints), with one
    // well's and one coop's Timber and Stone in the gift (2 + 8 Timber, 4 + 4 Stone); the 3×3 cottage (C-30#12) needs none.
    expect(rules.welcome_gift).toEqual({ hoe_starter: 1, seed_carrot: 3, wood: 10, stone: 8 });
    // C-150: the cottage, at most one per parcel, as Q-40's single first house; C-154 adds the 7×5 coop (its own describe).
    // C-151: the well (well.glb, SEN-C-151's goal) on one cell as P0's well (modules/p0/p0_garden.gd). SEN-C-776 (R23, R24):
    // as many wells as the land holds, each 2 Timber and 4 Stone, never ×1.25.
    expect(rules.buildings.cottage).toEqual({ model: 'cottage', blueprint: 'blueprint_cottage', width: 3, depth: 3, max: 1 });
    expect(rules.buildings.well).toEqual({ model: 'well', blueprint: 'blueprint_well', width: 1, depth: 1, materials: { wood: 2, stone: 4 } });
    // C-181: the barn (its own describe; C-202: 11×6 less a 2×2); C-182: the sheep pen (its own describe).
    // SEN-C-775: the three fruit trees (2×2, their saplings the blueprints; farm2.test.ts).
    // SEN-C-777: the seven processing buildings and the workbench (C-748 final §8, R27's prices).
    expect(Object.keys(rules.buildings)).toEqual(['cottage', 'coop', 'barn', 'sheep_pen', 'well', 'lemon_tree', 'apple_tree', 'avocado_tree',
      'mill', 'workbench', 'oven', 'jam_pot', 'dairy', 'loom', 'tea_house', 'press']);
    // C-151 (owner SEN-C-137#6, #15): a pail holds 3 waterings, filled at a well; every farm gets one well blueprint and one pail, once.
    expect(rules.watering).toEqual({ well: 'well', pail: 'pail', pail_uses: 3, big: { item: 'big_can', uses: 6 },   // SEN-C-777: the big watering can
      sprinkler: { item: 'sprinkler', uses: 12 }, pump: { item: 'water_pump' } });   // SEN-C-830: the sprinkler, the water pump
    // SEN-C-776: the well's blueprint is no longer an item (R24); the grant keeps the pail.
    expect(rules.grants).toEqual({ watering: { pail: 1 } });
    // C-148: sowing a carrot costs 3 Energy, P0's carrot (assets/p0/p0_content.json crops.crop_carrot.energy).
    // C-231 (SEN-C-223 report §2, owner SEN-Q-342): five more crops. SEN-C-775 (R12, R14): the ten minute crops unchanged, their seeds
    // sold by Farming level (skills.farming) instead of the farm level, so no crop has min_level any more; the batch-2 crops in farm2.test.ts.
    expect(rules.crops).toMatchObject({
      crop_carrot: { seed: 'seed_carrot', grow_seconds: 60, yield: 1, energy: 3 },
      crop_wheat: { seed: 'seed_wheat', grow_seconds: 40, yield: 2, energy: 2 },
      crop_potato: { seed: 'seed_potato', grow_seconds: 50, yield: 2, energy: 3 },
      crop_cabbage: { seed: 'seed_cabbage', grow_seconds: 60, yield: 1, energy: 3 },
      crop_corn: { seed: 'seed_corn', grow_seconds: 80, yield: 3, energy: 4 },
      crop_pumpkin: { seed: 'seed_pumpkin', grow_seconds: 100, yield: 1, energy: 4 },
      // C-309（0.4.8，SEN-C-306 §4.1，所有者 SEN-Q-468）：四种高级作物。
      crop_pineapple: { seed: 'seed_pineapple', grow_seconds: 120, yield: 1, energy: 4 },
      crop_sweet_potato: { seed: 'seed_sweet_potato', grow_seconds: 80, yield: 2, energy: 4 },
      crop_strawberry: { seed: 'seed_strawberry', grow_seconds: 100, yield: 3, energy: 6 },
      crop_melon: { seed: 'seed_melon', grow_seconds: 120, yield: 1, energy: 6 },
    });
    expect(Object.values(rules.crops).some(c => c.min_level !== undefined)).toBe(false);
    // C-231: the barn owners' one-off corn (SEN-C-223 §3).
    expect(rules.building_grants).toEqual({ barn_corn: { building: 'barn', items: { crop_corn: 10 } } });
    expect(rules.till_tool).toBe('hoe_starter');
    expect(communityOf(rules, 'sf-dynamic-farm-20261118-r4')).toBe('sf');
    expect(communityOf(rules, 'sf-dynamic-farm-20261124-r6')).toBe('sf'); // C-43: r6, r5 without its broken building rings (V-167)
    expect(communityOf(rules, 'sf-dynamic-farm-20261125-r8')).toBe('sf'); // C-113: r8, r6's parcels plus OSM buildings where DataSF has none
    expect(communityOf(rules, 'sf-dynamic-farm-20261124-r5')).toBeNull(); // never shipped
    expect(communityOf(rules, 'nope')).toBeNull();
  });

  it('refuses malformed rules at load time', () => {
    expect(() => parseParcelRules({ ...rules, version: 2 })).toThrow();
    expect(() => parseParcelRules({ ...rules, crops: { crop_carrot: { seed: 'seed_carrot', grow_seconds: 0, yield: 1 } } })).toThrow();
    expect(() => parseParcelRules({ ...rules, communities: [{ id: 'a', datasets: ['d'] }, { id: 'b', datasets: ['d'] }] })).toThrow();
    expect(() => parseParcelRules({ ...rules, buildings: { cottage: { model: 'cottage', width: 3, depth: 3, max: 1 } } })).toThrow();
    // SEN-C-776: a first building's coins are 0–1,000,000.
    expect(() => parseParcelRules({ ...rules, buildings: { ...rules.buildings, barn: { ...rules.buildings.barn, coins: -1 } } })).toThrow();
    expect(() => parseParcelRules({ ...rules, buildings: { cottage: { ...rules.buildings.cottage, max: 0 } } })).toThrow();
    expect(() => parseParcelRules({ ...rules, buildings: { cottage: { ...rules.buildings.cottage, width: 17 } } })).toThrow();
    // The cottage must stay: old saves' house and old clients' place_house are cottages.
    expect(() => parseParcelRules({ ...rules, buildings: { well: { ...rules.buildings.cottage, model: 'well' } } })).toThrow();
    expect(() => parseParcelRules({ ...rules, buildings: undefined })).toThrow();
    expect(() => parseParcelRules({ ...rules, till_tool: undefined })).toThrow();
    expect(() => parseParcelRules({ ...rules, welcome_gift: undefined })).toThrow();
  });
});

describe('first entry gift', () => {
  it('a claimed parcel starts empty; the first entry gives the gift once, never again', () => {
    expect(emptyFarm()).toMatchObject({ bag: {}, welcomed_at: null, house: null });
    const once = welcomed();
    expect(once.bag).toEqual({ hoe_starter: 1, seed_carrot: 3, wood: 10, stone: 8 });
    expect(once.welcomed_at).toBe(T0);
    expect(welcome(rules, once, T0 + 1000)).toBeNull();
    // Spent the gift: entering again still gives nothing back.
    const spent = run(once, [{ type: 'place_house', x: 9, y: 9 }, { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }]);
    expect(welcome(rules, spent, T0 + 2000)).toBeNull();
  });
});

describe('parcel farm commands', () => {
  it('accepts only canonical cells and known command shapes', () => {
    expect(parseCell('0,12')).toEqual([0, 12]);
    for (const bad of ['01,2', '1, 2', '-1,2', '1024,0', '1,2,3', 3]) expect(parseCell(bad)).toBeNull();
    expect(parseFarmCommands([{ type: 'till', cell: '1,2' }])).toEqual([{ type: 'till', cell: '1,2' }]);
    expect(parseFarmCommands([{ type: 'place_house', x: 1, y: 2 }])).toEqual([{ type: 'place_house', x: 1, y: 2, rotation: 0 }]);
    expect(parseFarmCommands([])).toBeNull();
    expect(parseFarmCommands([{ type: 'teleport', cell: '1,2' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'place_house', x: 1, y: 2, rotation: 4 }])).toBeNull();
    expect(parseFarmCommands(Array.from({ length: MAX_BATCH + 1 }, () => ({ type: 'till', cell: '1,2' })))).toBeNull();
  });

  it('runs the first loop: house built at once, clear, till, sow, water, harvest 60 s of server time after watering', () => {
    let s = welcomed();
    s = run(s, [{ type: 'place_house', x: 10, y: 10 }, { type: 'clear_obstacle', cell: '3,3' }, { type: 'till', cell: '3,3' },
      { type: 'sow', cell: '3,3', crop: 'crop_carrot' }]);
    expect(s.house).toEqual({ model: 'cottage', x: 10, y: 10, width: 3, depth: 3, rotation: 0, built_at: T0 });
    expect(s.cleared).toEqual(['3,3']);
    // C-151: sown on dry soil it does not grow until it is watered.
    expect(s.crops['3,3']).toEqual({ crop: 'crop_carrot', planted_at: T0, ripe_at: NEVER, watered_at: null });
    // One seed is used; the cottage's blueprint stays (SEN-C-776 R24) and it takes no materials.
    expect(s.bag).toEqual({ hoe_starter: 1, seed_carrot: 2, wood: 10, stone: 8 });
    expect(applyFarmCommands(rules, s, [{ type: 'harvest', cell: '3,3' }], T0 + 86_400_000)).toEqual({ ok: false, index: 0, code: 'NOT_WATERED' });

    const W = T0 + 30_000;
    s = watered(s, ['3,3'], W);
    expect(s.crops['3,3']).toEqual({ crop: 'crop_carrot', planted_at: T0, ripe_at: W + 60_000, watered_at: W });
    const early = applyFarmCommands(rules, s, [{ type: 'harvest', cell: '3,3' }], W + 59_999);
    expect(early).toEqual({ ok: false, index: 0, code: 'NOT_RIPE', detail: { ripe_at: W + 60_000 } });
    s = run(s, [{ type: 'harvest', cell: '3,3' }], W + 60_000);
    expect(s.crops).toEqual({});
    expect(s.tilled).toEqual(['3,3']);
    expect(s.bag).toEqual({ hoe_starter: 1, seed_carrot: 2, crop_carrot: 1, pail: 1, wood: 10, stone: 8 });
  });

  it('the house goes down once from the start blueprint, and stays off tilled ground; tilling stays off the house', () => {
    // SEN-C-776 (R23): the cottage's blueprint is there from the start, before the first entry too.
    expect(applyFarmCommands(rules, emptyFarm(), [{ type: 'place_house', x: 4, y: 4 }], T0)).toMatchObject({ ok: true });
    const s = run(welcomed(), [{ type: 'till', cell: '5,5' }]);
    expect(applyFarmCommands(rules, s, [{ type: 'place_house', x: 4, y: 4 }], T0)).toMatchObject({ ok: false, code: 'CELL_OCCUPIED', detail: { cells: ['5,5'] } });
    const housed = run(s, [{ type: 'place_house', x: 6, y: 6 }]);
    expect(housed.bag).toEqual(s.bag);
    expect(applyFarmCommands(rules, housed, [{ type: 'till', cell: '8,8' }], T0)).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
    expect(applyFarmCommands(rules, housed, [{ type: 'place_house', x: 20, y: 20 }], T0)).toMatchObject({ ok: false, code: 'HOUSE_PLACED' });
    expect(applyFarmCommands(rules, welcomed(), [{ type: 'place_house', x: 1022, y: 0 }], T0)).toMatchObject({ ok: false, code: 'OUT_OF_BOUNDS' });
  });

  it('needs the hoe, a tilled cell and a seed; a refused batch changes nothing', () => {
    expect(applyFarmCommands(rules, emptyFarm(), [{ type: 'till', cell: '1,1' }], T0)).toMatchObject({ ok: false, code: 'NO_TOOL' });
    const s = welcomed();
    expect(applyFarmCommands(rules, s, [{ type: 'sow', cell: '1,1', crop: 'crop_carrot' }], T0)).toMatchObject({ ok: false, code: 'NOT_TILLED' });
    expect(applyFarmCommands(rules, s, [{ type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_turnip' }], T0))
      .toMatchObject({ ok: false, index: 1, code: 'UNKNOWN_CROP' });
    expect(s).toEqual(welcomed());
    const cells = Array.from({ length: 4 }, (_, i) => `${i},0`);
    const tilled = run(s, cells.map(cell => ({ type: 'till', cell }) as FarmCommand));
    const sown = run(tilled, cells.slice(0, 3).map(cell => ({ type: 'sow', cell, crop: 'crop_carrot' }) as FarmCommand));
    expect(sown.bag.seed_carrot).toBeUndefined();
    expect(applyFarmCommands(rules, sown, [{ type: 'sow', cell: '3,0', crop: 'crop_carrot' }], T0)).toMatchObject({ ok: false, code: 'NO_SEED' });
    expect(applyFarmCommands(rules, sown, [{ type: 'sow', cell: '0,0', crop: 'crop_carrot' }], T0)).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
    expect(applyFarmCommands(rules, sown, [{ type: 'till', cell: '0,0' }], T0)).toMatchObject({ ok: false, code: 'ALREADY_TILLED' });
    expect(applyFarmCommands(rules, sown, [{ type: 'harvest', cell: '9,9' }], T0)).toMatchObject({ ok: false, code: 'NO_CROP' });
    expect(applyFarmCommands(rules, run(s, [{ type: 'clear_obstacle', cell: '2,2' }]), [{ type: 'clear_obstacle', cell: '2,2' }], T0))
      .toMatchObject({ ok: false, code: 'ALREADY_CLEARED' });
  });
});

/** C-58（0.4.3）：地块金币、出售、外围采集、鸡舍蓝图。数值出处 C-30#29 第 3–5 题（C-30#30 按推荐写入）。 */
describe('parcel economy (C-58)', () => {
  /** SEN-C-776：这里数的是采来的木石，开局礼包里那份当已经用掉。 */
  const welcomed = spentStarter;
  const ME = { parcel_id: 'p-3512001' };
  const RECIPE = 'outer-groves-v2';
  const obj = (model: string, cell: string, parcel = ME.parcel_id, recipe = RECIPE, n = 0) => `${parcel}:${recipe}:${model}:${cell}:${n}`;
  const DAY = 24 * 3600 * 1000;
  const runAt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => {
    const out = applyFarmCommands(rules, state, commands, now, ME);
    if (!out.ok) throw new Error(`${out.code} @${out.index}`);
    return out.state;
  };
  /** ctx=null: no server-verified parcel at all. */
  const tryAt = (state: ParcelFarmState, commands: FarmCommand[], now = T0, ctx: { parcel_id: string } | null = ME) =>
    applyFarmCommands(rules, state, commands, now, ctx ?? undefined);
  /** 背包里有 n 个萝卜的农场（经种收得来，不直接改背包）。 */
  const withCarrots = (): ParcelFarmState => {
    let s = run(welcomed(), [{ type: 'till', cell: '1,1' }, { type: 'till', cell: '2,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' },
      { type: 'sow', cell: '2,1', crop: 'crop_carrot' }]);
    s = run(watered(s, ['1,1', '2,1']), [{ type: 'harvest', cell: '1,1' }, { type: 'harvest', cell: '2,1' }], T0 + 60_000);
    expect(s.bag.crop_carrot).toBe(2);
    return s;
  };

  it('ships the C-30#29 prices (carrot 12, timber 2, wild herb 1, stone 2), C-236\'s gather amounts (SEN-Q-342: a tree 2 Timber); 24 h respawn; coop blueprint after the first sale', () => {
    // C-154: the egg (Q-237); C-181: milk, author default awaiting the owner.
    // C-231: the five new crops at P0's prices, wheat newly set (SEN-C-223 §2, SEN-Q-342); C-232: the seven Aquatic Park fish
    // at their P0 prices (SEN-C-223 §6.1, SEN-Q-342); C-310: seven more at P0's (SEN-C-306 §5.1, SEN-Q-468).
    // C-309: the four 0.4.8 crops at P0's prices (SEN-C-306 §4.1, SEN-Q-468).
    // SEN-C-775: the batch-2 crops and the fruit are in farm2.test.ts. SEN-C-779: the lines' crab (20) and raisins (146) in new_plots.test.ts.
    expect(rules.economy.sell_prices).toMatchObject({ crop_carrot: 12, crop_wheat: 3, crop_potato: 6, crop_cabbage: 13, crop_corn: 5, crop_pumpkin: 22,
      crop_pineapple: 25, crop_sweet_potato: 10, crop_strawberry: 8, crop_melon: 27,
      wood: 2, wild_herb: 1, stone: 2, egg: 20, milk: 45, wool: 30,
      fish_crucian: 3, fish_carp: 4, fish_mullet: 4, fish_perch: 7, fish_bass: 7, fish_mackerel: 8, fish_seabass: 14,
      fish_trout: 8, fish_arctic_char: 9, fish_koi: 13, fish_catfish: 14, fish_sturgeon: 28, fish_eel: 30, fish_salmon: 32,
      crab: 20, raisins: 146 });
    expect(rules.economy.gather.respawn_seconds).toBe(24 * 3600);
    expect(Object.fromEntries(Object.entries(rules.economy.gather.sources).map(([k, v]) => [k, [v.item, v.amount]])))
      .toEqual({ tree: ['wood', 2], flower: ['wild_herb', 1], rock: ['stone', 1] });
    // SEN-C-776 (R23–R26, final plan §9): the cottage, well and coop blueprints from the start; the barn's from farm Lv3 and the
    // sheep pen's from Lv5, free at Scott's; their old prices (600, 1,200) are the first building's coins now.
    expect(rules.economy.blueprints).toEqual({ cottage: { start: true }, well: { start: true }, coop: { start: true },
      barn: { min_level: 3 }, sheep_pen: { min_level: 5 },
      // SEN-C-777 (R27): the mill Lv3, workbench 4, oven 5, jam pot 7, dairy 8, loom 9, tea house 11, press 12.
      mill: { min_level: 3 }, workbench: { min_level: 4 }, oven: { min_level: 5 }, jam_pot: { min_level: 7 }, dairy: { min_level: 8 },
      loom: { min_level: 9 }, tea_house: { min_level: 11 }, press: { min_level: 12 } });
    // R28 (owner SEN-Q-1231 "1.5x 改为1.25x"): ×1.25 a building more on one parcel, not for the cottage and wells;
    // demolishing gives back a fifth (owner SEN-Q-1245 rule 8).
    expect(rules.economy.repeat).toEqual({ mult: 1.25, exempt: ['cottage', 'well'] });
    // SEN-C-800 (owner SEN-Q-1296 A): a fruit tree gives back a fifth of its sapling's price.
    expect(rules.economy.demolish).toEqual({ refund: 0.2, sapling: 0.2 });
    // Coins start at 0, separate from the main farm.
    expect(emptyFarm()).toMatchObject({ coins: 0, sales: 0, gathered: {}, blueprints_claimed: {} });
  });

  it('locks the outer-object ids to the art recipe the client places (version and model names)', () => {
    const recipe = JSON.parse(readFileSync(path.resolve(DEFAULT_CONTENT_DIR, '..', '..', 'dynamic_farm', '499-art-recipe.json'), 'utf8'));
    expect(rules.economy.gather.recipe_version).toBe(recipe.outer_groves.version);
    for (const [role, src] of Object.entries(rules.economy.gather.sources)) {
      for (const m of src.models) expect(recipe.roles[role].ids).toContain(m);
      // A parcel never holds more of one kind than the recipe's cap, so neither can one day's gathering.
      expect(src.max_objects).toBe(recipe.outer_groves.targets[role].cap);
    }
    // Main-farm prices the defaults follow (C-30#29 Q3): carrot 12, timber 2, wild herb 1; stone has none there.
    const p0 = JSON.parse(readFileSync(path.resolve(DEFAULT_CONTENT_DIR, '..', '..', 'p0', 'p0_content.json'), 'utf8'));
    expect(p0.crops.find((c: { id: string }) => c.id === 'crop_carrot').price).toBe(rules.economy.sell_prices.crop_carrot);
    expect(p0.materials.wood.price).toBe(rules.economy.sell_prices.wood);
    expect(p0.materials.wild_herb.price).toBe(rules.economy.sell_prices.wild_herb);
    expect(p0.materials.stone.price).toBeNull();
  });

  it('refuses out-of-bounds economy numbers at load time', () => {
    const eco = rules.economy;
    const bad = (economy: unknown) => () => parseParcelRules({ ...rules, economy });
    expect(bad(undefined)).toThrow();
    expect(bad({ ...eco, sell_prices: {} })).toThrow();
    expect(bad({ ...eco, sell_prices: { crop_carrot: 0 } })).toThrow();
    expect(bad({ ...eco, sell_prices: { crop_carrot: 1.5 } })).toThrow();
    expect(bad({ ...eco, sell_prices: { crop_carrot: 100_001 } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, respawn_seconds: 0 } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, respawn_seconds: 31 * 24 * 3600 } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, recipe_version: 'Bad Version' } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, sources: { tree: { item: 'wood', amount: 0, max_objects: 1, models: ['a'] } } } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, sources: { tree: { item: 'wood', amount: 1, max_objects: 1, models: [] } } } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, sources: { tree: { item: 'wood', amount: 1, models: ['a'] } } } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, sources: { tree: { item: 'wood', amount: 1, max_objects: 0, models: ['a'] } } } })).toThrow();
    expect(bad({ ...eco, gather: { ...eco.gather, sources: { a: { item: 'wood', amount: 1, max_objects: 1, models: ['m'] },
      b: { item: 'stone', amount: 1, max_objects: 1, models: ['m'] } } } })).toThrow();
    // The shipped file itself parses.
    expect(() => parseParcelRules(structuredClone(rules))).not.toThrow();
    // SEN-C-776: a blueprint per building type, a level 1–99 or from the start, not both.
    expect(bad({ ...eco, blueprints: { smelter: { min_level: 3 } } })).toThrow();
    expect(bad({ ...eco, blueprints: { coop: { min_level: 0 } } })).toThrow();
    expect(bad({ ...eco, blueprints: { coop: { start: true, min_level: 2 } } })).toThrow();
    expect(bad({ ...eco, blueprints: { coop: { start: 'yes' } } })).toThrow();
    expect(bad({ ...eco, blueprints: undefined })).toThrow();
    expect(bad({ ...eco, repeat: { mult: 0.5, exempt: [] } })).toThrow();
    expect(bad({ ...eco, repeat: { mult: 1.25, exempt: ['smelter'] } })).toThrow();
    expect(bad({ ...eco, demolish: { refund: 1.5 } })).toThrow();
  });

  it('an old C-31 save without economy fields reads as 0 coins, nothing sold, gathered or claimed; existing fields untouched', () => {
    const legacy = { v: 1, house: null, cleared: ['2,2'], tilled: ['1,1'], crops: {}, bag: { hoe_starter: 1, crop_carrot: 1 }, welcomed_at: T0 } as unknown as ParcelFarmState;
    const frozen = structuredClone(legacy);
    expect(withEconomy(legacy)).toEqual({ ...frozen, buildings: [], coins: 0, sales: 0, gathered: {}, blueprints_claimed: {},
      drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 1, board: emptyBoard(), requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen() });
    expect(legacy).toEqual(frozen);
    expect(withEconomy({ ...legacy, coins: 30, sales: 2 } as ParcelFarmState)).toMatchObject({ coins: 30, sales: 2 });
    // And it can sell straight away.
    expect(runAt(legacy, [{ type: 'sell', item: 'crop_carrot', count: 1 }])).toMatchObject({ coins: 12, sales: 1, bag: { hoe_starter: 1 } });
  });

  it('sell: refuses too few or unpriced items; on success the bag shrinks and coins grow by the configured price', () => {
    const s = withCarrots();
    expect(tryAt(s, [{ type: 'sell', item: 'crop_carrot', count: 3 }])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 2, need: 3 } });
    expect(tryAt(s, [{ type: 'sell', item: 'wood', count: 1 }])).toMatchObject({ ok: false, code: 'NOT_ENOUGH', detail: { have: 0 } });
    expect(tryAt(s, [{ type: 'sell', item: 'hoe_starter', count: 1 }])).toMatchObject({ ok: false, code: 'NOT_SELLABLE' });
    expect(tryAt(s, [{ type: 'sell', item: 'blueprint_cottage', count: 1 }])).toMatchObject({ ok: false, code: 'NOT_SELLABLE' });
    expect(tryAt(s, [{ type: 'sell', item: 'constructor', count: 1 }])).toMatchObject({ ok: false, code: 'NOT_SELLABLE' });
    const one = runAt(s, [{ type: 'sell', item: 'crop_carrot', count: 1 }]);
    expect(one).toMatchObject({ coins: 12, sales: 1 });
    expect(one.bag.crop_carrot).toBe(1);
    const two = runAt(one, [{ type: 'sell', item: 'crop_carrot', count: 1 }]);
    expect(two).toMatchObject({ coins: 24, sales: 2 });
    expect(two.bag.crop_carrot).toBeUndefined();
    // A refused batch leaves coins and bag as they were.
    expect(tryAt(s, [{ type: 'sell', item: 'crop_carrot', count: 2 }, { type: 'sell', item: 'crop_carrot', count: 1 }])).toMatchObject({ ok: false, index: 1, code: 'NOT_ENOUGH' });
    expect(s.coins).toBe(0);
    expect(s.bag.crop_carrot).toBe(2);
    // Coins are capped.
    expect(tryAt({ ...s, coins: MAX_COINS - 23 }, [{ type: 'sell', item: 'crop_carrot', count: 2 }])).toMatchObject({ ok: false, code: 'COINS_CAP' });
  });

  it('sell: the request carries no price; counts must be whole and bounded', () => {
    expect(parseFarmCommands([{ type: 'sell', item: 'crop_carrot', count: 2, price: 9999 }])).toEqual([{ type: 'sell', item: 'crop_carrot', count: 2 }]);
    for (const count of [0, -1, 1.5, MAX_SELL_COUNT + 1, '2', undefined]) expect(parseFarmCommands([{ type: 'sell', item: 'crop_carrot', count }])).toBeNull();
    expect(parseFarmCommands([{ type: 'sell', item: 7, count: 1 }])).toBeNull();
  });

  it('gather: gives the configured items; again within 24 h of server time is refused, after that it is back', () => {
    const s = welcomed();
    const tree = obj('wild_pz_tree_20', '41,7');
    const a = runAt(s, [{ type: 'gather', object: tree }, { type: 'gather', object: obj('wild_pz_flower_23', '40,9') },
      { type: 'gather', object: obj('wild_pz_rock_13', '3,30') }]);
    expect(a.bag).toMatchObject({ wood: 2, wild_herb: 1, stone: 1 });
    expect(a.gathered[tree]).toBe(T0);
    expect(tryAt(a, [{ type: 'gather', object: tree }], T0 + DAY - 1)).toEqual({ ok: false, index: 0, code: 'NOT_RESPAWNED', detail: { ready_at: T0 + DAY } });
    // Two objects of one model in one cell are told apart by their ordinal.
    expect(runAt(a, [{ type: 'gather', object: obj('wild_pz_tree_20', '41,7', ME.parcel_id, RECIPE, 1) }]).bag.wood).toBe(4);
    // The same object twice in one batch: the second is refused and nothing lands.
    expect(tryAt(s, [{ type: 'gather', object: tree }, { type: 'gather', object: tree }])).toMatchObject({ ok: false, index: 1, code: 'NOT_RESPAWNED' });
    const b = runAt(a, [{ type: 'gather', object: tree }], T0 + DAY);
    expect(b.bag.wood).toBe(4);
    // Respawned records are dropped when the next gather lands; only live ones are kept.
    expect(b.gathered).toEqual({ [tree]: T0 + DAY });
  });

  it('gather: refuses ids that do not exist, belong to another parcel, an old recipe, or a core cell', () => {
    const s = run(welcomed(), [{ type: 'place_house', x: 10, y: 10 }, { type: 'clear_obstacle', cell: '5,5' }, { type: 'till', cell: '6,6' }]);
    const code = (object: string, ctx: { parcel_id: string } | null = ME) => {
      const out = tryAt(s, [{ type: 'gather', object }], T0, ctx);
      return out.ok ? 'OK' : out.code;
    };
    for (const bad of ['', 'wild_pz_tree_20', `${ME.parcel_id}:${RECIPE}:wild_pz_tree_20:41,7`, `${ME.parcel_id}:${RECIPE}:wild_pz_tree_20:041,7:0`,
      `${ME.parcel_id}:${RECIPE}:wild_pz_tree_20:1024,7:0`, `${ME.parcel_id}:${RECIPE}:wild_pz_tree_20:41,7:100`, `3512001:${RECIPE}:wild_pz_tree_20:41,7:0`])
      expect(code(bad)).toBe('UNKNOWN_OBJECT');
    // Not gatherable: shrubs, groundcover, core obstacles, the house, made-up models.
    for (const model of ['wild_pz_bush_05', 'wild_pz_grass_24', 'cottage', 'gold_tree']) expect(code(obj(model, '41,7'))).toBe('UNKNOWN_OBJECT');
    expect(code(obj('wild_pz_tree_20', '41,7', 'p-3512002'))).toBe('NOT_YOUR_PARCEL');
    expect(code(obj('wild_pz_tree_20', '41,7'), null)).toBe('NOT_YOUR_PARCEL');
    expect(code(obj('wild_pz_tree_20', '41,7', ME.parcel_id, 'outer-groves-v1'))).toBe('STALE_RECIPE');
    // Cells the server knows are core: under the house, cleared obstacles, tilled ground.
    for (const cell of ['11,11', '5,5', '6,6']) expect(code(obj('wild_pz_tree_20', cell))).toBe('NOT_OUTER');
    expect(code(obj('wild_pz_tree_20', '41,7'))).toBe('OK');
    expect(parseFarmCommands([{ type: 'gather', object: 'x'.repeat(257) }])).toBeNull();
  });

  it('gather: within one respawn window no more objects of a kind than the recipe can place (made-up ids gain nothing more)', () => {
    const cap = rules.economy.gather.sources.rock.max_objects;
    const rocks = Array.from({ length: cap }, (_, i) => ({ type: 'gather', object: obj('wild_pz_rock_08', `${i},40`) }) as FarmCommand);
    // Mining already at its cap, so no level gift (SEN-C-797) adds Stone to what is counted here.
    let s: ParcelFarmState = { ...welcomed(), skills: { xp: { mining: 1_000_000 }, firsts: [] } };
    for (let i = 0; i < rocks.length; i += MAX_BATCH) s = runAt(s, rocks.slice(i, i + MAX_BATCH));
    expect(s.bag.stone).toBe(cap);
    expect(tryAt(s, [{ type: 'gather', object: obj('wild_pz_rock_13', '200,40') }])).toEqual({ ok: false, index: 0, code: 'TOO_MANY_OBJECTS', detail: { max: cap } });
    // Other kinds are counted separately; after the respawn the rocks are available again.
    expect(runAt(s, [{ type: 'gather', object: obj('wild_pz_tree_20', '200,40') }]).bag.wood).toBe(2);
    expect(runAt(s, [{ type: 'gather', object: obj('wild_pz_rock_13', '200,40') }], T0 + DAY).bag.stone).toBe(cap + 1);
    expect(parseFarmCommands([{ type: 'gather' }])).toBeNull();
  });

  // C-236（SEN-Q-345 Q3, SEN-Q-342 §5）: a tree takes 3 hits and a rock 2 on the client; only the last hit sends the one
  // `gather`, which charges the whole object's Energy and gives all its drops. Hits before it never reach the server.
  it('C-236 gather: one settlement per object, the whole price at once (tree 3, rock 2, flower 2) and all its drops', () => {
    expect(Object.fromEntries(Object.entries(rules.economy.gather.sources).map(([k, v]) => [k, [v.hits, v.energy, v.amount]])))
      .toEqual({ tree: [3, 3, 2], flower: [1, 2, 1], rock: [2, 2, 1] });
    const s = welcomed();
    const before = maxEnergy(rules, s);
    const a = runAt(s, [{ type: 'gather', object: obj('wild_pz_pine_01', '41,7') }]);
    expect(a.bag.wood).toBe(2);
    expect(a.energy!.value).toBe(before - 3);
    const b = runAt(a, [{ type: 'gather', object: obj('wild_pz_softrock_10', '3,30') }, { type: 'gather', object: obj('wild_pz_flower_20', '40,9') }]);
    expect(b.bag).toMatchObject({ wood: 2, stone: 1, wild_herb: 1 });
    expect(b.energy!.value).toBe(before - 3 - 2 - 2);
  });

  it('C-236 gather: short of the whole object\'s Energy nothing is gathered or charged (after its own checks, as before)', () => {
    const tired = (value: number): ParcelFarmState => ({ ...welcomed(), energy: { value, at: T0, rested_on: null } });
    const tree = obj('wild_pz_tree_20_g', '41,7');
    for (const [object, need] of [[tree, 3], [obj('wild_pz_rock_08', '3,30'), 2], [obj('wild_pz_flower_23', '40,9'), 2]] as const) {
      const s = tired(need - 1);
      const out = tryAt(s, [{ type: 'gather', object }]);
      expect(out).toMatchObject({ ok: false, index: 0, code: 'NO_ENERGY', detail: { need, have: need - 1 } });
      expect(s.gathered).toEqual({});
      expect(s.bag.wood ?? 0).toBe(0);
      expect(runAt(tired(need), [{ type: 'gather', object }]).energy!.value).toBe(0);
    }
    // Its own refusals come first: a regrowing tree is NOT_RESPAWNED even with no Energy left.
    const cut = runAt(tired(3), [{ type: 'gather', object: tree }]);
    expect(tryAt(cut, [{ type: 'gather', object: tree }], T0 + 1)).toMatchObject({ ok: false, code: 'NOT_RESPAWNED' });
  });

  it('C-236 gather: walking off after some hits and coming back charges and drops once; a second settlement is refused', () => {
    // The client keeps the hits; walking away sends nothing, so the farm is untouched until the last hit.
    const s = welcomed();
    const tree = obj('wild_pz_tree_20', '41,7');
    const once = runAt(s, [{ type: 'gather', object: tree }], T0 + 30_000);
    // The same object settled again (a resent last hit, a second device) is refused and changes nothing.
    const again = tryAt(once, [{ type: 'gather', object: tree }], T0 + 31_000);
    expect(again).toMatchObject({ ok: false, code: 'NOT_RESPAWNED' });
    expect(once.bag.wood).toBe(2);
    expect(once.energy!.value).toBe(maxEnergy(rules, s) - 3);
    expect(Object.keys(once.gathered)).toEqual([tree]);
  });

  it('C-236 rules: per-kind Energy 0–1000 and hits 1–20 are checked at load time; a kind without them costs energy.costs.gather', () => {
    const eco = rules.economy;
    const bad = (sources: unknown) => () => parseParcelRules({ ...rules, economy: { ...eco, gather: { ...eco.gather, sources } } });
    const tree = eco.gather.sources.tree;
    for (const change of [{ energy: -1 }, { energy: 1.5 }, { energy: 1001 }, { hits: 0 }, { hits: 21 }, { hits: 2.5 }])
      expect(bad({ ...eco.gather.sources, tree: { ...tree, ...change } })).toThrow();
    const plain = parseParcelRules({ ...structuredClone(rules), economy: { ...structuredClone(eco), gather: { ...structuredClone(eco.gather),
      sources: { ...structuredClone(eco.gather.sources), tree: { item: 'wood', amount: 1, max_objects: 40, models: tree.models } } } } });
    const out = applyFarmCommands(plain, welcomed(), [{ type: 'gather', object: obj('wild_pz_tree_20', '41,7') }], T0, ME);
    expect(out.ok && out.state.energy!.value).toBe(maxEnergy(plain, welcomed()) - rules.energy.costs.gather);
  });

  it('SEN-C-776: Scott gives a blueprint free once its farm level is reached, never again; start blueprints need no claim', () => {
    const s = withCarrots();
    // R23, R25: the cottage, well and coop come from the start; nothing to claim, and no sale is asked for any more.
    for (const blueprint of ['cottage', 'well', 'coop'])
      expect(tryAt(s, [{ type: 'claim_blueprint', blueprint }])).toEqual({ ok: false, index: 0, code: 'BLUEPRINT_CLAIMED' });
    expect(tryAt({ ...s, level: 2 }, [{ type: 'claim_blueprint', blueprint: 'barn' }]))
      .toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 2, min_level: 3 } });
    const got = runAt({ ...s, level: 3 }, [{ type: 'claim_blueprint', blueprint: 'barn' }], T0 + 5);
    // R24: claimed, not an item; no coins taken (the barn's 600 are its first building's price).
    expect(got.blueprints_claimed).toEqual({ barn: T0 + 5 });
    expect(got.bag).toEqual(s.bag);
    expect(got.coins).toBe(s.coins);
    expect(tryAt(got, [{ type: 'claim_blueprint', blueprint: 'barn' }])).toMatchObject({ ok: false, code: 'BLUEPRINT_CLAIMED' });
    expect(tryAt({ ...s, level: 4 }, [{ type: 'claim_blueprint', blueprint: 'sheep_pen' }]))
      .toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 4, min_level: 5 } });
    expect(runAt({ ...s, level: 5 }, [{ type: 'claim_blueprint', blueprint: 'sheep_pen' }]).blueprints_claimed).toEqual({ sheep_pen: T0 });
    expect(tryAt(s, [{ type: 'claim_blueprint', blueprint: 'castle' }])).toMatchObject({ ok: false, code: 'UNKNOWN_BLUEPRINT' });
    expect(tryAt(s, [{ type: 'claim_blueprint', blueprint: '__proto__' }])).toMatchObject({ ok: false, code: 'UNKNOWN_BLUEPRINT' });
  });
});

/** C-149（0.4.5）：Jasmine 卖种子。胡萝卜种子 9 金币照 P0（所有者 C-137#15 第 3 题“照搬p0”）；单价只看服务端配置。 */
describe('parcel buy (C-149)', () => {
  /** 卖过 2 个萝卜、有 24 金币的农场（经种、浇（C-151）、收、卖得来，不直接改金币）。 */
  const with24 = (): ParcelFarmState => {
    let s = run(welcomed(), [{ type: 'till', cell: '1,1' }, { type: 'till', cell: '2,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' },
      { type: 'sow', cell: '2,1', crop: 'crop_carrot' }]);
    s = watered(s, ['1,1', '2,1']);
    s = run(s, [{ type: 'harvest', cell: '1,1' }, { type: 'harvest', cell: '2,1' }, { type: 'sell', item: 'crop_carrot', count: 2 }], T0 + 60_000);
    expect(s).toMatchObject({ coins: 24, bag: { seed_carrot: 1 } });
    return s;
  };

  it('ships carrot seeds at 9 coins, the P0 seed price; C-231 adds the five new seeds (SEN-C-223 §2, SEN-Q-342) and C-232 the rods and baits of SEN-C-223 §6.2; C-309 the four 0.4.8 seeds (SEN-C-306 §4.1, SEN-Q-468)', () => {
    // SEN-C-775: the batch-2 seeds are in farm2.test.ts.
    expect(rules.economy.buy_prices).toMatchObject({ seed_carrot: 9, seed_wheat: 4, seed_potato: 9, seed_cabbage: 10, seed_corn: 11, seed_pumpkin: 17,
      seed_pineapple: 20, seed_sweet_potato: 15, seed_strawberry: 17, seed_melon: 20,
      rod_reed: 80, rod_carbon: 600, bait_worm: 2, bait_lure: 6, wood: 10, stone: 20 });
    const p0 = JSON.parse(readFileSync(path.resolve(DEFAULT_CONTENT_DIR, '..', '..', 'p0', 'p0_content.json'), 'utf8'));
    const carrot = p0.crops.find((c: { id: string }) => c.id === 'crop_carrot');
    expect(carrot.seed).toBe('seed_carrot');
    expect(rules.economy.buy_prices[carrot.seed]).toBe(carrot.seed_price);
    // Selling prices are unchanged by C-149; the egg is C-154 (Q-237), milk C-181, the new crops C-231, the fish C-232.
    expect(rules.economy.sell_prices).toMatchObject({ crop_carrot: 12, crop_wheat: 3, crop_potato: 6, crop_cabbage: 13, crop_corn: 5, crop_pumpkin: 22, egg: 20, milk: 45, wool: 30, wood: 2, wild_herb: 1, stone: 2 });
  });

  it('refuses out-of-bounds buy prices at load time; an economy without buy_prices sells nothing', () => {
    const eco = rules.economy;
    const bad = (economy: unknown) => () => parseParcelRules(structuredClone({ ...rules, economy }));
    expect(bad({ ...eco, buy_prices: { seed_carrot: 0 } })).toThrow();
    expect(bad({ ...eco, buy_prices: { seed_carrot: 1.5 } })).toThrow();
    expect(bad({ ...eco, buy_prices: { seed_carrot: 100_001 } })).toThrow();
    expect(bad({ ...eco, buy_prices: { 'Seed Carrot': 9 } })).toThrow();
    expect(bad({ ...eco, buy_prices: [9] })).toThrow();
    // SEN-C-778: the stalls sell from buy_prices, so they go with it.
    const { buy_prices: _, shops: _shops, ...without } = eco;
    // C-197：种子兜底用 Jasmine 的种子价判断“没钱”，什么都不卖时也不送。
    const none = parseParcelRules(structuredClone({ ...rules, economy: without, seed_aid: undefined }));
    expect(none.economy.buy_prices).toEqual({});
    const out = applyFarmCommands(none, with24(), [{ type: 'buy', item: 'seed_carrot', count: 1 }], T0 + 60_000);
    expect(out).toMatchObject({ ok: false, code: 'NOT_FOR_SALE' });
  });

  it('a purchase takes 9 coins a seed and adds the seeds to the bag; sales and other fields stay', () => {
    const s = with24();
    const after = run(s, [{ type: 'buy', item: 'seed_carrot', count: 2 }], T0 + 60_000);
    expect(after).toEqual({ ...s, coins: 6, bag: { ...s.bag, seed_carrot: 3 } });
    // The seeds bought can be sown; sown, they are dry soil like any seed and need water (C-151).
    const resown = run(after, [{ type: 'sow', cell: '1,1', crop: 'crop_carrot' }], T0 + 60_000);
    expect(resown.bag.seed_carrot).toBe(2);
    expect(resown.crops['1,1']).toMatchObject({ ripe_at: NEVER, watered_at: null });
    expect(watered(resown, ['1,1'], T0 + 120_000).crops['1,1']).toMatchObject({ ripe_at: T0 + 180_000, watered_at: T0 + 120_000 });
  });

  it('too few coins: refused, the whole batch unchanged; spending exactly all coins is allowed', () => {
    const s = with24();
    const frozen = structuredClone(s);
    const out = applyFarmCommands(rules, s, [{ type: 'buy', item: 'seed_carrot', count: 1 }, { type: 'buy', item: 'seed_carrot', count: 2 }], T0 + 60_000);
    expect(out).toEqual({ ok: false, index: 1, code: 'NOT_ENOUGH_COINS', detail: { coins: 15, need: 18 } });
    expect(s).toEqual(frozen);
    expect(applyFarmCommands(rules, emptyFarm(), [{ type: 'buy', item: 'seed_carrot', count: 1 }], T0))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 0, need: 9 } });
    const legacy = { v: 1, house: null, cleared: [], tilled: [], crops: {}, bag: {}, welcomed_at: T0 } as unknown as ParcelFarmState;
    expect(applyFarmCommands(rules, legacy, [{ type: 'buy', item: 'seed_carrot', count: 1 }], T0)).toMatchObject({ ok: false, code: 'NOT_ENOUGH_COINS' });
    const all = run({ ...s, coins: 27 }, [{ type: 'buy', item: 'seed_carrot', count: 3 }], T0 + 60_000);
    expect(all).toMatchObject({ coins: 0, bag: { seed_carrot: 4 } });
  });

  it('only what Jasmine sells can be bought', () => {
    for (const item of ['crop_carrot', 'hoe_starter', 'blueprint_coop', 'toString', '__proto__'])
      expect(applyFarmCommands(rules, with24(), [{ type: 'buy', item, count: 1 }], T0 + 60_000))
        .toEqual({ ok: false, index: 0, code: 'NOT_FOR_SALE', detail: { item } });
  });

  it('a price in the request is dropped at parse time; the count is bounded', () => {
    expect(parseFarmCommands([{ type: 'buy', item: 'seed_carrot', count: 2, price: 0 }])).toEqual([{ type: 'buy', item: 'seed_carrot', count: 2 }]);
    expect(parseFarmCommands([{ type: 'buy', item: 'seed_carrot', count: MAX_BUY_COUNT }])).not.toBeNull();
    for (const count of [0, -1, 1.5, MAX_BUY_COUNT + 1, '2', undefined])
      expect(parseFarmCommands([{ type: 'buy', item: 'seed_carrot', count }])).toBeNull();
    expect(parseFarmCommands([{ type: 'buy', item: 'x'.repeat(65), count: 1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'buy', count: 1 }])).toBeNull();
  });
});

describe('stalls off the farm (SEN-C-778, final plan §14 R47 / R48)', () => {
  const day = 86_400_000;
  /** 有钱的农场，种植、钓鱼都到 20 级（SEN-C-775 起种子按种植等级、渔具按钓鱼等级卖）。 */
  const rich = (): ParcelFarmState => ({ ...spentStarter(), coins: 5000, level: 4,
    skills: { xp: { farming: rules.skills!.list.farming.xp.at(-1)!, fishing: rules.skills!.list.fishing.xp.at(-1)! }, firsts: [] } });

  it('the rules table: the home stall sells only the three starter seeds and a little Timber and Stone, at the final plan\'s prices', () => {
    expect(rules.economy.shops).toEqual({
      home_stall: { goods: ['seed_carrot', 'seed_wheat', 'seed_potato', 'wood', 'stone'], daily: { wood: 20, stone: 20 } },
      tackle_stall: { goods: ['rod_reed', 'rod_carbon', 'bait_worm', 'bait_lure'] },
    });
    const price = (ids: string[]) => Object.fromEntries(ids.map(id => [id, rules.economy.buy_prices[id]]));
    expect(price(rules.economy.shops!.home_stall.goods)).toEqual({ seed_carrot: 9, seed_wheat: 4, seed_potato: 9, wood: 10, stone: 20 });
    // R48: Jasmine keeps the seeds from Farming 2 on (and, until the farmers market, the ones past 8); the tackle is the pier's.
    const market = Object.keys(rules.economy.buy_prices).filter(id => shopOf(rules, id) === MARKET_SHOP);
    expect(market).toEqual(['seed_cabbage', 'seed_corn', 'seed_pumpkin', 'seed_pineapple', 'seed_sweet_potato', 'seed_strawberry', 'seed_melon',
      'seed_pea', 'seed_lettuce', 'seed_beet', 'seed_tomato', 'seed_soybean', 'seed_onion', 'seed_cotton', 'seed_grape', 'seed_chili', 'seed_tea',
      'seed_sunflower', 'seed_artichoke', 'copper_ingot', 'iron_ingot']);   // SEN-C-777 (R21): the ingots at Jasmine's counter
    for (const id of market.filter(m => m.startsWith('seed_'))) expect(seedSkill(rules, id)).toBeGreaterThanOrEqual(2);
    for (const id of rules.economy.shops!.home_stall.goods.filter(g => g.startsWith('seed_'))) expect(seedSkill(rules, id)).toBe(1);
    expect(shopOf(rules, 'rod_carbon')).toBe('tackle_stall');
    expect(shopDaily(rules, 'wood')).toBe(20);
    expect(shopDaily(rules, 'seed_carrot')).toBeUndefined();
    expect(shopDaily(rules, 'bait_worm')).toBeUndefined();   // the bait's own day limit stays fishing.goods'
  });

  it('saplings stay Jasmine\'s: a sapling bought at a stall is not for sale', () => {
    const s = { ...rich(), level: 20 };
    expect(applyFarmCommands(rules, s, [{ type: 'buy', item: 'sapling_lemon', count: 1, shop: 'home_stall' }], T0))
      .toEqual({ ok: false, index: 0, code: 'NOT_FOR_SALE', detail: { item: 'sapling_lemon', shop: 'home_stall' } });
    expect(applyFarmCommands(rules, s, [{ type: 'buy', item: 'sapling_lemon', count: 1, shop: 'market' }], T0).ok).toBe(true);
  });

  it('a buy that names its stall must be sold there; one without a stall (an older client) is judged by price alone', () => {
    const s = rich();
    for (const [item, shop] of [['seed_carrot', 'home_stall'], ['wood', 'home_stall'], ['rod_reed', 'tackle_stall'], ['seed_corn', 'market']])
      expect(applyFarmCommands(rules, s, [{ type: 'buy', item, count: 1, shop }], T0).ok).toBe(true);
    for (const [item, shop] of [['seed_carrot', 'market'], ['seed_corn', 'home_stall'], ['bait_worm', 'home_stall'], ['wood', 'tackle_stall'],
      ['rod_reed', 'market'], ['seed_carrot', 'nowhere']])
      expect(applyFarmCommands(rules, s, [{ type: 'buy', item, count: 1, shop }], T0)).toEqual({ ok: false, index: 0, code: 'NOT_FOR_SALE', detail: { item, shop } });
    expect(run(s, [{ type: 'buy', item: 'seed_carrot', count: 2 }])).toMatchObject({ coins: 4982, bag: { seed_carrot: (s.bag.seed_carrot ?? 0) + 2 } });
  });

  it('Timber and Stone: 20 of each a player day at the home stall, the day\'s count kept with the player; the next day starts again', () => {
    const s = rich();
    const bought = run(s, [{ type: 'buy', item: 'wood', count: 15, shop: 'home_stall' }, { type: 'buy', item: 'wood', count: 5, shop: 'home_stall' },
      { type: 'buy', item: 'stone', count: 3, shop: 'home_stall' }]);
    expect(bought).toMatchObject({ coins: 5000 - 200 - 60, bag: { wood: 20, stone: 3 } });
    expect(bought.shop_bought).toEqual({ day: dayKey(rules, T0), counts: { wood: 20, stone: 3 } });
    expect(applyFarmCommands(rules, bought, [{ type: 'buy', item: 'wood', count: 1, shop: 'home_stall' }], T0 + 60_000))
      .toEqual({ ok: false, index: 0, code: 'DAILY_LIMIT', detail: { item: 'wood', limit: 20, bought: 20 } });
    expect(applyFarmCommands(rules, bought, [{ type: 'buy', item: 'stone', count: 18, shop: 'home_stall' }], T0))
      .toEqual({ ok: false, index: 0, code: 'DAILY_LIMIT', detail: { item: 'stone', limit: 20, bought: 3 } });
    // Without a stall named the limit holds all the same; the seeds have none.
    expect(applyFarmCommands(rules, bought, [{ type: 'buy', item: 'wood', count: 1 }], T0)).toMatchObject({ ok: false, code: 'DAILY_LIMIT' });
    expect(run(bought, [{ type: 'buy', item: 'seed_wheat', count: 99, shop: 'home_stall' }]).bag.seed_wheat).toBe(99);
    const next = run(bought, [{ type: 'buy', item: 'wood', count: 20, shop: 'home_stall' }], T0 + day);
    expect(next.shop_bought).toEqual({ day: dayKey(rules, T0 + day), counts: { wood: 20 } });
    expect(next.bag.wood).toBe(40);
  });

  it('a refused batch leaves the day\'s count as it was; too few coins after the limit is NOT_ENOUGH_COINS', () => {
    const s = { ...rich(), coins: 15 };
    const frozen = structuredClone(s);
    expect(applyFarmCommands(rules, s, [{ type: 'buy', item: 'wood', count: 1, shop: 'home_stall' }, { type: 'buy', item: 'stone', count: 1, shop: 'home_stall' }], T0))
      .toEqual({ ok: false, index: 1, code: 'NOT_ENOUGH_COINS', detail: { coins: 5, need: 20 } });
    expect(s).toEqual(frozen);
  });

  it('the tackle stall keeps the tackle\'s own limits (one rod each, the bait\'s day, the Fishing level)', () => {
    const low = { ...rich(), skills: { xp: { fishing: 0 }, firsts: [] } };
    expect(applyFarmCommands(rules, low, [{ type: 'buy', item: 'rod_carbon', count: 1, shop: 'tackle_stall' }], T0))
      .toMatchObject({ ok: false, index: 0, code: 'SKILL_LOW' });
    const s = run(rich(), [{ type: 'buy', item: 'rod_reed', count: 1, shop: 'tackle_stall' }, { type: 'buy', item: 'bait_worm', count: 30, shop: 'tackle_stall' }]);
    expect(applyFarmCommands(rules, s, [{ type: 'buy', item: 'rod_reed', count: 1, shop: 'tackle_stall' }], T0)).toMatchObject({ ok: false, code: 'ALREADY_OWNED' });
    expect(applyFarmCommands(rules, s, [{ type: 'buy', item: 'bait_worm', count: 1, shop: 'tackle_stall' }], T0)).toMatchObject({ ok: false, code: 'DAILY_LIMIT' });
    expect(s.shop_bought).toBeUndefined();
  });

  it('the save\'s day count is read leniently: a malformed one is dropped, bad entries go', () => {
    const odd = { ...rich(), shop_bought: { day: 'yesterday', counts: { wood: 3 } } } as unknown as ParcelFarmState;
    expect(run(odd, [{ type: 'buy', item: 'seed_carrot', count: 1 }]).shop_bought).toBeUndefined();
    const mixed = { ...rich(), shop_bought: { day: dayKey(rules, T0), counts: { wood: 19, stone: -2, x: 1.5 } } } as unknown as ParcelFarmState;
    const out = run(mixed, [{ type: 'buy', item: 'stone', count: 20, shop: 'home_stall' }]);
    expect(out.shop_bought).toEqual({ day: dayKey(rules, T0), counts: { wood: 19, stone: 20 } });
    expect(applyFarmCommands(rules, out, [{ type: 'buy', item: 'wood', count: 2, shop: 'home_stall' }], T0)).toMatchObject({ ok: false, code: 'DAILY_LIMIT' });
  });

  it('parses the stall: a short lower-case id or none; anything else refuses the batch', () => {
    expect(parseFarmCommands([{ type: 'buy', item: 'wood', count: 2, shop: 'home_stall' }])).toEqual([{ type: 'buy', item: 'wood', count: 2, shop: 'home_stall' }]);
    for (const shop of [1, '', 'Home Stall', 'x'.repeat(65), null, {}])
      expect(parseFarmCommands([{ type: 'buy', item: 'wood', count: 2, shop }])).toBeNull();
  });

  it('refuses a malformed shops table at load time', () => {
    const eco = rules.economy;
    const bad = (shops: unknown) => () => parseParcelRules(structuredClone({ ...rules, economy: { ...eco, shops } }));
    expect(bad([])).toThrow();
    expect(bad({ market: { goods: ['seed_carrot'] } })).toThrow();   // Jasmine's is not a stall
    expect(bad({ home_stall: { goods: [] } })).toThrow();
    expect(bad({ home_stall: { goods: ['crop_carrot'] } })).toThrow();   // not for sale
    expect(bad({ a: { goods: ['wood'] }, b: { goods: ['wood'] } })).toThrow();   // one stall each
    expect(bad({ home_stall: { goods: ['wood'], daily: { stone: 20 } } })).toThrow();   // not this stall's
    expect(bad({ home_stall: { goods: ['wood'], daily: { wood: 0 } } })).toThrow();
    expect(bad({ home_stall: { goods: ['wood'], daily: { wood: 1000 } } })).toThrow();
    const { shops: _, ...without } = eco;
    const none = parseParcelRules(structuredClone({ ...rules, economy: without }));
    expect(shopOf(none, 'seed_carrot')).toBe(MARKET_SHOP);
    expect(applyFarmCommands(none, rich(), [{ type: 'buy', item: 'wood', count: 30, shop: 'market' }], T0).ok).toBe(true);
  });
});

describe('rebase onto a newer dataset (C-136, Q-168)', () => {
  const R4 = 'sf-dynamic-farm-20261118-r4', R6 = 'sf-dynamic-farm-20261124-r6';

  it('only to a later registered dataset of the same community, never back', () => {
    expect(isNewerDataset(rules, R4, R6)).toBe(true);
    expect(isNewerDataset(rules, R6, R4)).toBe(false);
    expect(isNewerDataset(rules, R6, R6)).toBe(false);
    expect(isNewerDataset(rules, R4, 'sf-dynamic-farm-20261124-r5')).toBe(false); // not registered
    expect(isNewerDataset(rules, 'nope', R6)).toBe(false);
    const R8 = 'sf-dynamic-farm-20261125-r8'; // C-113
    expect(isNewerDataset(rules, R6, R8)).toBe(true);
    expect(isNewerDataset(rules, R4, R8)).toBe(true);
    expect(isNewerDataset(rules, R8, R6)).toBe(false);
    const two = parseParcelRules({ ...rules, communities: [...rules.communities, { id: 'ny', datasets: ['ny-1', 'ny-2'] }] });
    expect(isNewerDataset(two, R4, 'ny-2')).toBe(false); // another community
    expect(isNewerDataset(two, 'ny-1', 'ny-2')).toBe(true);
  });

  it('clears what sits on cells and gives back a seed per crop and what the buildings cost; keeps bag, coins, sales, blueprints, gift', () => {
    let s = run({ ...welcomed(), level: 3 }, [{ type: 'place_house', x: 9, y: 9 }, { type: 'clear_obstacle', cell: '3,3' }, { type: 'till', cell: '1,1' },
      { type: 'till', cell: '2,1' }, { type: 'till', cell: '3,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }]);
    s = run(watered(s, ['1,1']), [{ type: 'harvest', cell: '1,1' }, { type: 'sell', item: 'crop_carrot', count: 1 }, { type: 'claim_blueprint', blueprint: 'barn' },
      { type: 'sow', cell: '1,1', crop: 'crop_carrot' }, { type: 'sow', cell: '2,1', crop: 'crop_carrot' }], T0 + 60_000);
    s = watered(s, ['2,1'], T0 + 60_000);
    const tree = 'p-3512001:outer-groves-v2:wild_pz_tree_20:41,7:0';
    const out = applyFarmCommands(rules, s, [{ type: 'gather', object: tree }], T0 + 61_000, { parcel_id: 'p-3512001' });
    if (!out.ok) throw new Error(out.code);
    s = out.state;
    // One crop is dry, one watered and growing: both are in the ground and each gives its seed back. SEN-C-776: blueprints are
    // kept for good (the barn's stays claimed); the well gives back its 2 Timber and 4 Stone, the cottage cost nothing.
    expect(s).toMatchObject({ coins: 12, sales: 1, bag: { hoe_starter: 1, wood: 12, stone: 8, pail: 1 }, blueprints_claimed: { barn: T0 + 60_000 },
      welcomed_at: T0, pail_water: 2 });
    expect(s.bag.seed_carrot).toBeUndefined();
    const before = structuredClone(s);
    const moved = rebaseFarm(rules, s, T0);
    // The pail and what is left in it are not on cells: they stay, as do the one-off grants already given.
    // C-307: the empty-since times of tilled cells go with the cells.
    const { idle: _idle, ...kept } = before;
    expect(moved).toEqual({ ...kept, buildings: [], house: null, cleared: [], tilled: [], crops: {}, gathered: {},
      bag: { hoe_starter: 1, wood: 14, stone: 12, pail: 1, seed_carrot: 2 } });
    expect(s).toEqual(before); // the input is untouched
    // The cottage goes back up on the new cells from its start blueprint.
    expect(run(moved, [{ type: 'place_house', x: 2, y: 2 }]).house).toMatchObject({ x: 2, y: 2 });
  });

  it('an empty or never-entered farm stays as it is; a crop no longer in the rules gives nothing back', () => {
    expect(rebaseFarm(rules, emptyFarm(), T0)).toEqual(emptyFarm());
    expect(rebaseFarm(rules, welcomed(), T0)).toEqual(welcomed());
    const odd = { ...welcomed(), tilled: ['1,1'], crops: { '1,1': { crop: 'crop_gone', planted_at: T0, ripe_at: T0 + 1 } } };
    expect(rebaseFarm(rules, odd, T0).bag).toEqual(welcomed().bag);
    // A C-31 era save without the economy fields comes out with them.
    const legacy = { v: 1, house: null, cleared: ['1,2'], tilled: [], crops: {}, bag: { hoe_starter: 1 }, welcomed_at: T0 } as unknown as ParcelFarmState;
    expect(rebaseFarm(rules, legacy, T0)).toEqual({ ...legacy, buildings: [], cleared: [], coins: 0, sales: 0, gathered: {}, blueprints_claimed: {},
      drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 1, board: emptyBoard(), requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen() });
  });
});

/**
 * C-150（0.4.5）：多栋建筑、按类型配置、四个朝向（所有者 SEN-C-134#22 第 3 题）。发布的规则只有小屋；
 * 这里在规则副本里加两种测试用类型（不是新建筑）：1×1、最多 3 口的 well，4×2、最多 1 栋的 coop。
 */
describe('buildings (C-150)', () => {
  const multi = parseParcelRules({ ...structuredClone(rules), farm_levels: [], buildings: { ...rules.buildings,
    well: { model: 'well', blueprint: 'blueprint_well', width: 1, depth: 1, max: 3 },
    coop: { model: 'coop', blueprint: 'blueprint_coop', width: 4, depth: 2, max: 1 } } });
  const stocked = (): ParcelFarmState => {
    const s = welcomed();
    s.bag = { ...s.bag, blueprint_well: 5, blueprint_coop: 2 };
    return s;
  };
  const place = (building: string, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building, x, y, rotation });
  const go = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => {
    const out = applyFarmCommands(multi, state, commands, now);
    if (!out.ok) throw new Error(`${out.code} @${out.index}`);
    return out.state;
  };
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[]) => applyFarmCommands(multi, state, commands, T0);

  it('parses place_building: a type, a cell and a rotation of 0–3 quarter turns (default 0)', () => {
    expect(parseFarmCommands([{ type: 'place_building', building: 'well', x: 3, y: 4 }]))
      .toEqual([{ type: 'place_building', building: 'well', x: 3, y: 4, rotation: 0 }]);
    expect(parseFarmCommands([{ type: 'place_building', building: 'well', x: 3, y: 4, rotation: 3 }])).toMatchObject([{ rotation: 3 }]);
    for (const bad of [{ building: 'well', x: 3, y: 4, rotation: 4 }, { building: 'well', x: 3, y: 4, rotation: 1.5 }, { x: 3, y: 4 },
      { building: 7, x: 3, y: 4 }, { building: 'w'.repeat(65), x: 3, y: 4 }, { building: 'well', x: -1, y: 4 }, { building: 'well', x: 3, y: 1024 }])
      expect(parseFarmCommands([{ type: 'place_building', ...bad }])).toBeNull();
  });

  it('saves several buildings with their own type, spot, rotation and footprint; ids count up; house mirrors the cottage; no blueprint is used (SEN-C-776)', () => {
    const s = go(stocked(), [place('well', 2, 2), place('cottage', 10, 10, 2), place('coop', 20, 5, 1), place('well', 4, 2, 3)]);
    expect(s.buildings).toEqual([
      { id: 1, type: 'well', model: 'well', x: 2, y: 2, width: 1, depth: 1, rotation: 0, built_at: T0 },
      { id: 2, type: 'cottage', model: 'cottage', x: 10, y: 10, width: 3, depth: 3, rotation: 2, built_at: T0 },
      { id: 3, type: 'coop', model: 'coop', x: 20, y: 5, width: 4, depth: 2, rotation: 1, built_at: T0 },
      { id: 4, type: 'well', model: 'well', x: 4, y: 2, width: 1, depth: 1, rotation: 3, built_at: T0 },
    ]);
    expect(s.house).toEqual({ model: 'cottage', x: 10, y: 10, width: 3, depth: 3, rotation: 2, built_at: T0 });
    // SEN-C-776 (R24): blueprints are a list kept for good; the old bag ones were read as owned and left the bag.
    expect(s.bag).toEqual({ hoe_starter: 1, seed_carrot: 3, wood: 10, stone: 8 });
    expect(s.blueprints_claimed).toEqual({});
    // A server round trip (JSON) keeps them all.
    expect(withEconomy(JSON.parse(JSON.stringify(s)))).toEqual(s);
  });

  it('refuses a building on another one, naming the shared cells; the rotated footprint counts', () => {
    const s = go(stocked(), [place('cottage', 10, 10)]); // cells 10–12 × 10–12
    expect(tryIt(s, [place('well', 12, 12)])).toEqual({ ok: false, index: 0, code: 'BUILDING_OVERLAP', detail: { cells: ['12,12'] } });
    // The coop unturned is 4 wide, 2 deep: at 6,9 it covers x 6–9, y 9–10 and stops short of the cottage.
    const beside = go(s, [place('coop', 6, 9)]);
    expect(beside.buildings).toHaveLength(2);
    // Turned a quarter it is 2 wide, 4 deep: at 9,7 it covers x 9–10, y 7–10 and reaches into the cottage's corner.
    expect(tryIt(s, [place('coop', 9, 7, 1)])).toEqual({ ok: false, index: 0, code: 'BUILDING_OVERLAP', detail: { cells: ['10,10'] } });
    expect(tryIt(s, [place('coop', 9, 7, 3)])).toMatchObject({ ok: false, code: 'BUILDING_OVERLAP' });
    // Unturned (or turned half) the same spot covers x 9–12, y 7–8, clear of it.
    expect(go(s, [place('coop', 9, 7, 0)]).buildings).toHaveLength(2);
    expect(go(s, [place('coop', 9, 7, 2)]).buildings).toHaveLength(2);
    // Two buildings in one batch may not overlap each other either; the refused batch changes nothing.
    const before = structuredClone(s);
    expect(tryIt(s, [place('well', 1, 1), place('well', 1, 1)])).toMatchObject({ ok: false, index: 1, code: 'BUILDING_OVERLAP', detail: { cells: ['1,1'] } });
    expect(s).toEqual(before);
  });

  it('refuses a building on tilled ground or crops, the rotated footprint as well; tilling and gathering stay off every building', () => {
    const s = go(stocked(), [{ type: 'till', cell: '5,8' }, { type: 'till', cell: '7,4' }, { type: 'sow', cell: '7,4', crop: 'crop_carrot' }]);
    // Turned, the coop at 5,5 covers x 5–6, y 5–8: the tilled cell 5,8 is under it.
    expect(tryIt(s, [place('coop', 5, 5, 1)])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: ['5,8'] } });
    // Unturned it covers x 5–8, y 5–6: clear.
    expect(go(s, [place('coop', 5, 5)]).buildings).toHaveLength(1);
    // Unturned at 4,3 it covers x 4–7, y 3–4: the sown cell 7,4 (tilled too) is under it.
    expect(tryIt(s, [place('coop', 4, 3)])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: ['7,4'] } });
    const built = go(s, [place('coop', 5, 5), place('well', 12, 12)]);
    for (const cell of ['8,6', '12,12'])
      expect(tryIt(built, [{ type: 'till', cell }])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: [cell] } });
    const tree = 'p-3512001:outer-groves-v2:wild_pz_tree_20:12,12:0';
    expect(applyFarmCommands(multi, built, [{ type: 'gather', object: tree }], T0, { parcel_id: 'p-3512001' })).toMatchObject({ ok: false, code: 'NOT_OUTER' });
  });

  it('checks the type, its limit, the blueprint and the bounds', () => {
    const s = stocked();
    expect(tryIt(s, [place('silo', 1, 1)])).toEqual({ ok: false, index: 0, code: 'UNKNOWN_BUILDING', detail: { building: 'silo' } });
    expect(tryIt(s, [place('constructor', 1, 1)])).toMatchObject({ code: 'UNKNOWN_BUILDING' }); // not an inherited key
    const wells = go(s, [place('well', 1, 1), place('well', 3, 1), place('well', 5, 1)]);
    expect(tryIt(wells, [place('well', 7, 1)])).toEqual({ ok: false, index: 0, code: 'BUILDING_LIMIT', detail: { building: 'well', max: 3 } });
    // SEN-C-776: the barn's blueprint is not claimed yet (the coop's comes from the start).
    expect(tryIt({ ...s, level: 3, coins: 600 }, [place('barn', 1, 1)])).toEqual({ ok: false, index: 0, code: 'NO_BLUEPRINT', detail: { item: 'blueprint_barn' } });
    // A 4×2 coop at x 1020 reaches x 1023, the last cell; at 1021 it would leave the grid; turned it is only 2 wide.
    expect(go(s, [place('coop', 1020, 0)]).buildings).toHaveLength(1);
    expect(tryIt(s, [place('coop', 1021, 0)])).toMatchObject({ code: 'OUT_OF_BOUNDS' });
    expect(go(s, [place('coop', 1021, 0, 1)]).buildings).toHaveLength(1);
    expect(tryIt(s, [place('coop', 0, 1021, 1)])).toMatchObject({ code: 'OUT_OF_BOUNDS' });
  });

  it('place_house (0.4.4 and older clients) is the cottage: one only, HOUSE_PLACED for a second either way', () => {
    const viaOld = go(stocked(), [{ type: 'place_house', x: 9, y: 9, rotation: 1 }]);
    expect(viaOld.buildings).toEqual([{ id: 1, type: 'cottage', model: 'cottage', x: 9, y: 9, width: 3, depth: 3, rotation: 1, built_at: T0 }]);
    expect(tryIt({ ...viaOld, bag: { ...viaOld.bag, blueprint_cottage: 1 } }, [place('cottage', 20, 20)]))
      .toEqual({ ok: false, index: 0, code: 'BUILDING_LIMIT', detail: { building: 'cottage', max: 1 } });
    const viaNew = go(stocked(), [place('well', 1, 1), place('cottage', 9, 9)]);
    expect(tryIt({ ...viaNew, bag: { ...viaNew.bag, blueprint_cottage: 1 } }, [{ type: 'place_house', x: 20, y: 20 }])).toMatchObject({ code: 'HOUSE_PLACED' });
    // An old client's house lands beside the new buildings under the same overlap rule.
    expect(tryIt(go(stocked(), [place('well', 10, 10)]), [{ type: 'place_house', x: 9, y: 9 }])).toMatchObject({ code: 'BUILDING_OVERLAP', detail: { cells: ['10,10'] } });
  });

  it('an old save with one house reads it as cottage 1 where it stood and facing as it did, still solid to tilling and new buildings', () => {
    for (const rotation of [0, 1, 2, 3]) {
      const house = { model: 'cottage', x: 6, y: 6, width: 3, depth: 3, rotation, built_at: T0 - 5 };
      const legacy = { v: 1, house, cleared: [], tilled: ['1,1'], crops: {}, bag: { hoe_starter: 1, blueprint_well: 1 }, welcomed_at: T0 } as unknown as ParcelFarmState;
      const frozen = structuredClone(legacy);
      const read = withEconomy(legacy);
      expect(read.buildings).toEqual([{ id: 1, type: 'cottage', ...house }]);
      expect(read.house).toEqual(house);
      expect(legacy).toEqual(frozen);
      expect(tryIt(legacy, [{ type: 'till', cell: '8,8' }])).toMatchObject({ code: 'CELL_OCCUPIED' });
      expect(tryIt(legacy, [place('well', 7, 7)])).toMatchObject({ code: 'BUILDING_OVERLAP', detail: { cells: ['7,7'] } });
      const more = go(legacy, [place('well', 9, 6)]);
      expect(more.buildings.map(b => [b.id, b.type])).toEqual([[1, 'cottage'], [2, 'well']]);
      expect(more.house).toEqual(house);
      expect(tryIt(legacy, [{ type: 'place_house', x: 20, y: 20 }])).toMatchObject({ code: 'HOUSE_PLACED' });
    }
  });

  it('a rebase gives back what the buildings of a known type cost (SEN-C-776: each type\'s 1st to n-th price), the blueprints stay', () => {
    const r = { ...welcomed(), level: 3, coins: 2000, bag: { wood: 100, stone: 100 }, land_steps: 7, blueprints_claimed: { barn: T0 } };
    const s = run(r, [place('cottage', 9, 9), place('well', 1, 1), place('well', 3, 1), place('coop', 20, 20, 1), place('barn', 40, 40), place('barn', 60, 40)]);
    // Spent: wells 2 × (2 Timber, 4 Stone), coop 8 / 4, barns 600 + 750 coins, 20 + 25 Timber, 10 + 13 Stone.
    expect(s).toMatchObject({ coins: 650, bag: { wood: 43, stone: 65 } });
    const moved = rebaseFarm(rules, { ...s, buildings: [...s.buildings, { ...s.buildings[1], id: 9, type: 'gone' }] }, T0);
    expect(moved.buildings).toEqual([]);
    expect(moved.house).toBeNull();
    expect(moved).toMatchObject({ coins: 2000, bag: { wood: 100, stone: 100 }, blueprints_claimed: { barn: T0 } });
  });

});

/**
 * C-154（0.4.5 鸡场）：鸡场整体摆放（7×5，四个朝向，所有者 SEN-C-134#22 第 3 题），喂胡萝卜下蛋（SEN-C-137#15 第 4 题），
 * 蛋掉在地上、走近拾取（所有者 11-25 原话，记在 SEN-C-154#7）。数值是作者默认值，等所有者确认（SEN-C-154#19）。
 */
describe('coop, feeding and drops (C-154)', () => {
  const coopAt = (x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building: 'coop', x, y, rotation });
  const feed = (building = 1): FarmCommand => ({ type: 'feed', building });
  const pick = (drop: number): FarmCommand => ({ type: 'pick_up', drop });
  /**
   * 首次进入、农场 2 级（养殖开了，SEN-C-776 R25 起鸡舍蓝图开局就有、礼包带一座的木石），背包里有 5 根胡萝卜。SEN-C-775：首次进入后 48 小时内一个蛋 2 分钟。
   * SEN-C-816：升 2 级送的那只鸡在背包里（giftAnimals）。
   */
  const ready = (): ParcelFarmState => {
    const s = { ...welcomed(), level: 2, bag_animals: { coop: ['hen_white'] } };
    s.bag = { ...s.bag, crop_carrot: 5 };
    return s;
  };
  /** SEN-C-816：盖下的鸡舍是空的，把背包里送的那只鸡放进去。 */
  const withCoop = (x = 20, y = 20, rotation = 0) => run(ready(), [coopAt(x, y, rotation), { type: 'place_animal', building: 1 }]);
  const LAY = 120_000;
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);

  it('ships 8 Timber + 4 Stone (SEN-C-776 R25), an egg 30 min after a carrot (2 min in the first 48 hours), a 10-hour trough, 20 coins, feeding 1 Energy (P0)', () => {
    const { livestock, ...coop } = rules.buildings.coop;
    // SEN-C-776 (final plan §9 catalogue): the first coop is 4 Stone and 8 Timber, no limit (R24).
    expect(coop).toEqual({ model: 'chicken_yard', blueprint: 'blueprint_coop', width: 7, depth: 5, materials: { wood: 8, stone: 4 } });
    // SEN-C-600（SEN-C-592#3）：新建的只带 1 只，最多买到 6 只。SEN-C-775（R15、R16，C-748 最终版第 7 节）：30 分钟一个蛋，
    // 新手前 48 小时 2 分钟；饲料槽 10 小时（每只 20 份，6 只 120 份）；鸡农场 2 级、养殖 1 级开。
    expect(livestock).toMatchObject({ animals: ['hen_white'], open: { level: 2, ranching: 1 }, feed: 'crop_carrot', product: 'egg', amount: 1,
      produce_seconds: 1800, newbie: { hours: 48, produce_seconds: 120 }, trough_hours: 10, max_ground: 448, capacity: 6,
      buy: { max: 14, animals: ['hen_brown', 'hen_white'] } }); // SEN-C-795: 6 a Lv1 coop, 14 a Lv3 one
    expect(livestock!.spots.length).toBeGreaterThanOrEqual(1);
    expect(rules.energy.costs.feed).toBe(1);
    expect(rules.economy.sell_prices.egg).toBe(20);
    // SEN-C-776 (R25): the coop's blueprint comes from the start.
    expect(rules.economy.blueprints.coop).toEqual({ start: true });
  });

  it('refuses malformed livestock rules at load time', () => {
    const bad = (livestock: unknown, extra: object = {}) =>
      () => parseParcelRules({ ...rules, buildings: { ...rules.buildings, coop: { ...rules.buildings.coop, ...extra, livestock } } });
    const l = rules.buildings.coop.livestock!;
    expect(bad(l)).not.toThrow();
    // SEN-C-775: an empty starter herd only with a first animal to buy.
    expect(bad({ ...l, animals: [] })).not.toThrow();
    expect(bad({ ...l, animals: [], buy: { ...l.buy, first: undefined } })).toThrow();
    expect(bad({ ...l, produce_seconds: 0 })).toThrow();
    expect(bad({ ...l, max_ground: 0 })).toThrow();
    expect(bad({ ...l, spots: [] })).toThrow(); // SEN-C-775: fewer spots than eggs is fine (they share), none is not
    expect(bad({ ...l, newbie: { hours: 48, produce_seconds: 3600 } })).toThrow(); // the newbie meal is not slower
    expect(bad({ ...l, trough_hours: 0 })).toThrow();
    expect(bad({ ...l, open: { level: 0 } })).toThrow();
    expect(bad({ ...l, spots: [[8, 1], ...l.spots] })).toThrow(); // outside the 7 × 5 footprint
    expect(bad(l, { materials: { wood: 0 } })).toThrow();
  });

  it('parses feed and pick_up: positive whole ids only', () => {
    expect(parseFarmCommands([feed(3), pick(7)])).toEqual([{ type: 'feed', building: 3 }, { type: 'pick_up', drop: 7 }]);
    for (const bad of [{ type: 'feed' }, { type: 'feed', building: 0 }, { type: 'feed', building: '1' }, { type: 'pick_up', drop: 1.5 },
      { type: 'pick_up', drop: -1 }, { type: 'pick_up', drop: 2 ** 31 }])
      expect(parseFarmCommands([bad])).toBeNull();
  });

  it('places the 7×5 coop as one building in any of four turns, empty (SEN-C-816: the gift hen waits in the bag), for 8 Timber and 4 Stone (SEN-C-776)', () => {
    for (const rotation of [0, 1, 2, 3]) {
      const built = run(ready(), [coopAt(10, 10, rotation)]);
      expect(built.buildings).toEqual([{ id: 1, type: 'coop', model: 'chicken_yard', x: 10, y: 10, width: 7, depth: 5, rotation, built_at: T0,
        animals: [] }]);
      expect(built.bag_animals).toEqual({ coop: ['hen_white'] });
      const s = withCoop(10, 10, rotation);
      expect(s.buildings[0].animals).toEqual(['hen_white']);
      expect(s.bag_animals).toBeUndefined();
      expect(s.bag).toMatchObject({ wood: 2, stone: 4 });
      expect(s.house).toBeNull();
      // Turned a quarter it is 5 wide and 7 deep.
      const cells = rotation % 2 ? ['14,16', '15,10'] : ['16,14', '10,15'];
      expect(tryIt(s, [{ type: 'till', cell: cells[0] }])).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
      expect(tryIt(s, [{ type: 'till', cell: cells[1] }]).ok).toBe(true);
    }
    // SEN-C-776 (R25): at farm Lv1 (Ranching not open) it goes down empty.
    expect(run(welcomed(), [coopAt(1, 1)]).buildings[0].animals).toEqual([]);
    // R28: a second coop on the same parcel is ×1.25 (10 Timber, 5 Stone); the gift's leftovers are not enough.
    const one = withCoop();
    expect(tryIt(one, [coopAt(1, 1)])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'wood', have: 2, need: 10 } });
    expect(run({ ...one, bag: { ...one.bag, wood: 10, stone: 5 } }, [coopAt(1, 1)]).buildings).toHaveLength(2);
  });

  it('refuses the coop over a building, tilled cells or crops, turned or not, and changes nothing', () => {
    const s = run(ready(), [{ type: 'place_house', x: 10, y: 10 }, { type: 'till', cell: '30,30' }, { type: 'till', cell: '40,40' },
      { type: 'sow', cell: '40,40', crop: 'crop_carrot' }]);
    const before = structuredClone(s);
    // Unturned at 4,8 it covers x 4–10, y 8–12: the cottage's column x 10.
    expect(tryIt(s, [coopAt(4, 8)])).toMatchObject({ ok: false, code: 'BUILDING_OVERLAP', detail: { cells: ['10,10', '10,11', '10,12'] } });
    // Turned a quarter at 6,4 it covers x 6–10, y 4–10: the cottage's corner 10,10.
    expect(tryIt(s, [coopAt(6, 4, 1)])).toMatchObject({ ok: false, code: 'BUILDING_OVERLAP', detail: { cells: ['10,10'] } });
    expect(tryIt(s, [coopAt(6, 4, 0)]).ok).toBe(true);
    expect(tryIt(s, [coopAt(28, 26, 1)])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: ['30,30'] } });
    expect(tryIt(s, [coopAt(36, 38, 2)])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: ['40,40'] } });
    expect(s).toEqual(before);
  });

  it('with no carrot or not enough Energy feeding is refused and the save does not change', () => {
    const s = withCoop();
    const hungry = { ...s, bag: { ...s.bag } };
    delete hungry.bag.crop_carrot;
    const frozen = structuredClone(hungry);
    expect(tryIt(hungry, [feed()])).toEqual({ ok: false, index: 0, code: 'NO_FEED', detail: { item: 'crop_carrot', have: 0, need: 1 } });
    expect(hungry).toEqual(frozen);
    const tired = { ...s, energy: { value: 0, at: T0, rested_on: null } };
    const frozenTired = structuredClone(tired);
    expect(tryIt(tired, [feed()])).toMatchObject({ ok: false, index: 0, code: 'NO_ENERGY', detail: { need: 1, have: 0 } });
    expect(tired).toEqual(frozenTired);
    // Not a coop, or no such building.
    const cottage = run(ready(), [{ type: 'place_house', x: 1, y: 1 }]);
    expect(tryIt(cottage, [feed(1)])).toEqual({ ok: false, index: 0, code: 'NOT_LIVESTOCK', detail: { building: 1 } });
    expect(tryIt(s, [feed(9)])).toEqual({ ok: false, index: 0, code: 'NO_BUILDING', detail: { building: 9 } });
  });

  it('no feeding, no egg; one feeding, one egg on the ground at 120 s, picked once only', () => {
    const s = withCoop();
    // Days later an unfed coop still has nothing on the ground.
    expect(run(s, [{ type: 'till', cell: '0,0' }], T0 + 3 * 86_400_000).drops).toEqual([]);
    expect(withEconomy(s).drops).toEqual([]);
    const fed = run(s, [feed()], T0 + 1000);
    expect(fed.bag.crop_carrot).toBe(4);
    expect(fed.energy!.value).toBe(maxEnergy(rules, s) - 1); // 209 at level 2
    expect(fed.drops).toEqual([{ id: 1, item: 'egg', amount: 1, building: 1, animal: 0, spot: expect.any(Number), ready_at: T0 + 1000 + LAY }]);
    expect(fed.drop_seq).toBe(1);
    // Before it is laid it cannot be picked up.
    expect(tryIt(fed, [pick(1)], T0 + LAY)).toEqual({ ok: false, index: 0, code: 'NOT_READY', detail: { ready_at: T0 + 1000 + LAY } });
    const picked = run(fed, [pick(1)], T0 + 1000 + LAY);
    expect(picked.bag.egg).toBe(1);
    expect(picked.drops).toEqual([]);
    // The same egg a second time: gone, nothing more in the bag.
    expect(tryIt(picked, [pick(1)], T0 + 1000 + LAY)).toEqual({ ok: false, index: 0, code: 'NO_DROP', detail: { drop: 1 } });
    expect(tryIt(fed, [pick(1), pick(1)], T0 + 1000 + LAY)).toMatchObject({ ok: false, index: 1, code: 'NO_DROP' });
    // A laid egg sells at Jasmine's for 20.
    expect(run(picked, [{ type: 'sell', item: 'egg', count: 1 }])).toMatchObject({ coins: 20, sales: 1 });
  });

  it('SEN-C-775: the trough queues meals: each hen eats the next as she lays; full at 20 meals a hen (laid eggs count); ids are never reused', () => {
    // Two hens bought at Scott's (SEN-C-600): three as the coop had before.
    let s = buyAnimals(withCoop(), 1, 2);
    expect(s.buildings[0].animals).toEqual(['hen_white', 'hen_brown', 'hen_white']);
    s.bag.crop_carrot = 100;
    s = run(s, [feed(), feed(), feed()]);
    expect(s.drops.map(d => d.animal)).toEqual([0, 1, 2]);
    expect(new Set(s.drops.map(d => d.spot)).size).toBe(3); // three different spots
    // A fourth meal waits in the trough for the first hen to lay, then she eats it at once.
    s = run(s, [feed()]);
    expect(s.drops[3]).toMatchObject({ animal: 0, ready_at: T0 + 2 * LAY });
    // One press for many: 1 Energy and a carrot each; 60 meals for three hens, laid or not.
    const energy = s.energy!.value;
    s = run(s, [{ type: 'feed', building: 1, count: 56 }]);
    expect(s.drops).toHaveLength(60);
    expect(s.energy!.value).toBe(energy - 56);
    expect(s.drops.filter(d => d.animal === 0).map(d => d.ready_at).slice(0, 3)).toEqual([T0 + LAY, T0 + 2 * LAY, T0 + 3 * LAY]);
    expect(tryIt(s, [feed()])).toEqual({ ok: false, index: 0, code: 'TROUGH_FULL', detail: { max: 60, have: 60 } });
    // Laid but not picked up still fills it; picking two up makes room for two.
    expect(tryIt(s, [feed()], T0 + 30 * LAY)).toMatchObject({ code: 'TROUGH_FULL' });
    s = run(s, [pick(1), pick(2)], T0 + LAY);
    s = run(s, [feed(), feed()], T0 + LAY);
    expect(s.drops.map(d => d.id).slice(-2)).toEqual([61, 62]);
    expect(tryIt(s, [feed()], T0 + LAY)).toMatchObject({ code: 'TROUGH_FULL' });
    expect(s.bag.egg).toBe(2);
  });

  it('drops survive a JSON round trip (the database) and a later read; a save from before C-154 reads with none', () => {
    const fed = run(withCoop(), [feed()]);
    const reread = withEconomy(JSON.parse(JSON.stringify(fed)));
    expect(reread).toEqual(fed);
    expect(run(reread, [pick(1)], T0 + LAY).bag.egg).toBe(1);
    // A C-150 save with the claimed coop blueprint and a cottage: nothing about it changes.
    const old = { v: 1, buildings: [{ id: 1, type: 'cottage', model: 'cottage', x: 6, y: 6, width: 3, depth: 3, rotation: 0, built_at: T0 }],
      house: { model: 'cottage', x: 6, y: 6, width: 3, depth: 3, rotation: 0, built_at: T0 }, cleared: [], tilled: [], crops: {},
      bag: { blueprint_coop: 1, wood: 8, stone: 4 }, welcomed_at: T0, coins: 12, sales: 1, gathered: {}, blueprints_claimed: { coop: T0 } } as unknown as ParcelFarmState;
    const frozen = structuredClone(old);
    const read = withEconomy(old);
    expect(read).toEqual({ ...frozen, drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 1, board: emptyBoard(), requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen() });
    expect(old).toEqual(frozen);
    // It builds the coop (SEN-C-776: its old bag blueprint is read as owned, the coop's is a start one); nothing to claim.
    expect(run(old, [coopAt(20, 20)]).buildings.map(b => b.type)).toEqual(['cottage', 'coop']);
    expect(tryIt(old, [{ type: 'claim_blueprint', blueprint: 'coop' }])).toMatchObject({ code: 'BLUEPRINT_CLAIMED' });
    // Malformed drops are dropped; the id counter never goes below the drops kept.
    const odd = { ...fed, drops: [...fed.drops, { id: 'x' }, { ...fed.drops[0], id: 9 }], drop_seq: 2 } as unknown as ParcelFarmState;
    expect(withEconomy(odd).drops.map(d => d.id)).toEqual([1, 9]);
    expect(withEconomy(odd).drop_seq).toBe(9);
  });

  it('a rebase empties the ground: laid eggs go into the bag, eggs not yet laid give their carrot back', () => {
    let s = withCoop();
    s = run(s, [feed()]);
    s = run(s, [feed()], T0 + LAY);
    const moved = rebaseFarm(rules, s, T0 + LAY);
    expect(moved.drops).toEqual([]);
    expect(moved.buildings).toEqual([]);
    // SEN-C-776: the coop's 8 Timber and 4 Stone come back (the gift's 10 and 8 again).
    expect(moved.bag).toMatchObject({ egg: 1, crop_carrot: 4, wood: 10, stone: 8 });
    expect(moved.drop_seq).toBe(2);
  });
});

/**
 * C-154：客户端和服务端同一套鸡场规则。tests/dynamic_farm/fixtures/coop_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_coop.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-154 the client runs the same coop cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'coop_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(15));
  for (const c of shared.cases) {
    it(c.name, () => {
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag, energy: r.state.energy }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
    });
  }
});

/**
 * C-181（0.4.6）：牛棚。照鸡场：在 Scott 处花 600 金币买蓝图（第一次用金币买蓝图，农场 2 级起），盖的时候再扣 20 木材 + 10 石头，整块摆放、
 * 四个朝向；喂 2 根胡萝卜（1 体力），15 分钟后产 1 份牛奶，掉在地上走近捡，地上最多 2 份；牛奶卖 45。数值是所有者在 SEN-Q-282 定的（C-192）。
 * SEN-C-776（最终版第 9 节 R23–R28）：蓝图农场 3 级在 Scott 处免费领，领过一直能建；600 金币并进第一座的价钱（连同 20 木 10 石），
 * 同一块地上再盖 ×1.25。
 */
describe('barn, milk and its blueprint (C-181, SEN-C-776)', () => {
  const barnAt = (x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building: 'barn', x, y, rotation });
  const buy: FarmCommand = { type: 'claim_blueprint', blueprint: 'barn' };
  const feed = (building = 1): FarmCommand => ({ type: 'feed', building });
  const pick = (drop: number): FarmCommand => ({ type: 'pick_up', drop });
  const LAY = 7_200_000;
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);
  /**
   * 首次进入后农场 4 级、养殖 5 级（SEN-C-775：牛棚蓝图 3 级、奶牛 4 级加养殖 3 级、第 2–4 头养殖 5 级），有 650 金币、24 木材、14 石头、
   * 15 根玉米（C-231：牛改吃玉米），开垦区扩满（SEN-C-776，地不是这里要测的）。
   */
  const rich = (): ParcelFarmState => {
    const s = welcomed();
    s.coins = 650;
    s.level = 4;
    s.land_steps = 7;
    s.skills = { xp: { ranching: rules.skills!.list.ranching.xp[3] }, firsts: [] };
    s.bag = { ...s.bag, wood: 24, stone: 14, crop_corn: 15 };
    return s;
  };
  /** 盖好的牛棚（SEN-C-775：盖下是空的），在 Scott 处买了第一头牛（200 金币，另给的）。 */
  const withBarn = (rotation = 0) => buyAnimals(run(rich(), [buy, barnAt(20, 20, rotation)]), 1, 1);

  it('ships the blueprint from farm Lv3, 600 coins + 20 Timber + 10 Stone (SEN-C-776), built empty, the first cow 200 at farm Lv4 and Ranching 3, 5 corn give a milk in 2 hours, 5 meals a cow in the trough, 45 coins (SEN-C-775)', () => {
    const { livestock, ...barn } = rules.buildings.barn;
    // C-202: SEN-C-179's yard, 11×6 less its rear-left 2×2 (owner SEN-Q-300). SEN-C-776: no limit (R24), 600 coins the first.
    expect(barn).toEqual({ model: 'cow_barn', blueprint: 'blueprint_barn', width: 11, depth: 6, cutouts: [[0, 0, 2, 2]], coins: 600, materials: { wood: 20, stone: 10 } });
    // SEN-C-775（R15、R16，C-748 最终版第 7 节）：建筑 3 级开、奶牛 4 级加养殖 3 级；2 小时一份奶；饲料槽 10 小时（每头 5 份）。
    expect(livestock).toMatchObject({ animals: [], open: { level: 4, ranching: 3 }, feed: 'crop_corn', feed_amount: 5, product: 'milk', amount: 1,
      produce_seconds: 7200, trough_hours: 10, max_ground: 64, capacity: 4, buy: { max: 8, animals: ['cow'], first: { coins: 200, feed: 0 } } });
    expect(livestock!.buy!.batches.map(p => [p.to, p.ranching])).toEqual([[4, 5], [6, 12], [8, 15]]); // SEN-C-825 (R15): cows 2–4, 5–6, 7–8
    expect(rules.economy.blueprints.barn).toEqual({ min_level: 3 });
    expect(rules.economy.sell_prices.milk).toBe(45);
    // The coop's blueprint comes from the start (R25); its hens still eat one carrot.
    expect(rules.economy.blueprints.coop).toEqual({ start: true });
    expect(rules.buildings.coop.livestock!.feed_amount).toBeUndefined();
  });

  it('refuses a malformed building price, blueprint level or feed amount at load time', () => {
    // SEN-C-776: the first building's coins, 0–1,000,000.
    const price = (coins: unknown) => () => parseParcelRules({ ...rules, buildings: { ...rules.buildings, barn: { ...rules.buildings.barn, coins } } });
    expect(price(150)).not.toThrow();
    expect(price(0)).not.toThrow();
    for (const bad of [-1, 1.5, '150', 1_000_001]) expect(price(bad)).toThrow();
    const level = (min_level: unknown) => () => parseParcelRules({ ...rules, economy: { ...rules.economy,
      blueprints: { ...rules.economy.blueprints, barn: { ...rules.economy.blueprints.barn, min_level } } } });
    expect(level(1)).not.toThrow();
    expect(level(99)).not.toThrow();
    for (const bad of [0, 100, 1.5, '2', null]) expect(level(bad)).toThrow();
    const portion = (feed_amount: unknown) => () => parseParcelRules({ ...rules, buildings: { ...rules.buildings,
      barn: { ...rules.buildings.barn, livestock: { ...rules.buildings.barn.livestock!, feed_amount } } } });
    expect(portion(2)).not.toThrow();
    for (const bad of [0, 100, 1.5, '2']) expect(portion(bad)).toThrow();
    // C-202: cutouts are whole-cell rects inside the footprint that leave some of it; no milk spot inside one.
    const cut = (cutouts: unknown) => () => parseParcelRules({ ...rules, buildings: { ...rules.buildings, barn: { ...rules.buildings.barn, cutouts } } });
    expect(cut([[0, 0, 2, 2]])).not.toThrow();
    expect(cut([])).not.toThrow();
    expect(cut([[9, 4, 2, 2], [0, 0, 1, 6]])).not.toThrow();
    for (const bad of [[[0, 0, 0, 2]], [[10, 0, 2, 1]], [[0, 5, 1, 2]], [[-1, 0, 1, 1]], [[0, 0, 1.5, 1]], [[0, 0, 11, 6]], [[0, 0, 2]], {}, '0,0,2,2',
      Array.from({ length: 9 }, () => [0, 0, 1, 1])]) expect(cut(bad)).toThrow();
    expect(() => parseParcelRules({ ...rules, buildings: { ...rules.buildings, barn: { ...rules.buildings.barn,
      livestock: { ...rules.buildings.barn.livestock!, spots: [[1, 1], ...rules.buildings.barn.livestock!.spots] } } } })).toThrow(/spots/);
    // SEN-C-775: an empty barn needs a first cow to buy and her looks.
    const empty = (buy: unknown) => () => parseParcelRules({ ...rules, buildings: { ...rules.buildings, barn: { ...rules.buildings.barn,
      livestock: { ...rules.buildings.barn.livestock!, buy } } } });
    const b = rules.buildings.barn.livestock!.buy!;
    expect(empty(b)).not.toThrow();
    expect(empty({ ...b, first: undefined })).toThrow();
    expect(empty({ ...b, animals: undefined })).toThrow();
    expect(empty({ ...b, first: { coins: 200, feed: 0, ranching: 3 } })).toThrow();
    expect(empty({ ...b, batches: b.batches.map(p => ({ ...p, ranching: 0 })) })).toThrow();
  });

  it('SEN-C-776: Scott gives the blueprint free from farm level 3, once; below it nothing changes', () => {
    const s = { ...welcomed(), coins: 600, level: 3 };
    const got = run(s, [buy]);
    expect(got.coins).toBe(600);
    expect(got.bag).toEqual(s.bag);
    expect(got.blueprints_claimed.barn).toBe(T0);
    expect(got.sales).toBe(0);
    expect(tryIt(got, [buy])).toEqual({ ok: false, index: 0, code: 'BLUEPRINT_CLAIMED' });
    const low = { ...s, coins: 999, level: 2 };
    const lowFrozen = structuredClone(low);
    expect(tryIt(low, [buy])).toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 2, min_level: 3 } });
    expect(low).toEqual(lowFrozen);
    expect(run({ ...s, level: 4 }, [buy]).blueprints_claimed.barn).toBe(T0);
  });

  it('building needs the blueprint, 20 Timber, 10 Stone and 600 coins (SEN-C-776); short of any, nothing changes and the blueprint stays', () => {
    const s = run(rich(), [buy]);
    expect(tryIt({ ...s, blueprints_claimed: {} }, [barnAt(20, 20)])).toMatchObject({ code: 'NO_BLUEPRINT' });
    for (const [item, have] of [['wood', 19], ['stone', 9]] as const) {
      const short = { ...s, bag: { ...s.bag, [item]: have } };
      const frozen = structuredClone(short);
      expect(tryIt(short, [barnAt(20, 20)])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item, have, need: item === 'wood' ? 20 : 10 } });
      expect(short).toEqual(frozen);
    }
    expect(tryIt({ ...s, coins: 599 }, [barnAt(20, 20)])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 599, need: 600 } });
    const built = run(s, [barnAt(20, 20)]);
    expect(built.bag).toMatchObject({ wood: 4, stone: 4 });
    expect(built.blueprints_claimed.barn).toBe(T0);
    expect(built.coins).toBe(50);
  });

  it('places the 11×6 barn less its rear-left 2×2 in any of four turns, empty (SEN-C-775: the first cow bought), off other buildings, tilled cells and crops', () => {
    for (const rotation of [0, 1, 2, 3]) {
      const s = run(rich(), [buy, barnAt(20, 20, rotation)]);
      expect(s.buildings).toEqual([{ id: 1, type: 'barn', model: 'cow_barn', x: 20, y: 20, width: 11, depth: 6, rotation, built_at: T0,
        animals: [], cutouts: [[0, 0, 2, 2]] }]);
      // Turned a quarter it is 6 wide and 11 deep; the cutout turns with it (unturned the entry row is the lowest y, so
      // the rear-left corner is the lowest x, highest y).
      const [inside, outside] = rotation % 2 ? ['23,30', '26,20'] : ['30,25', '31,20'];
      const corner = ['20,25', '20,20', '30,20', '25,30'][rotation];
      expect(tryIt(s, [{ type: 'till', cell: inside }])).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
      expect(tryIt(s, [{ type: 'till', cell: outside }]).ok).toBe(true);
      expect(tryIt(s, [{ type: 'till', cell: corner }]).ok).toBe(true);
    }
    const s = run(rich(), [buy, { type: 'place_house', x: 10, y: 10 }, { type: 'till', cell: '40,40' }, { type: 'sow', cell: '40,40', crop: 'crop_carrot' }]);
    const frozen = structuredClone(s);
    expect(tryIt(s, [barnAt(5, 8)])).toMatchObject({ ok: false, code: 'BUILDING_OVERLAP', detail: { cells: ['10,10', '10,11', '10,12', '11,10', '11,11', '11,12', '12,10', '12,11', '12,12'] } });
    expect(tryIt(s, [barnAt(36, 33, 1)])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: ['40,40'] } });
    expect(s).toEqual(frozen);
    // SEN-C-776 (R28): a second barn on this parcel is 750 coins, 25 Timber, 13 Stone.
    const two = withBarn();
    expect(tryIt({ ...two, coins: 750, bag: { ...two.bag, wood: 25, stone: 12 } }, [barnAt(1, 1)]))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'stone', have: 12, need: 13 } });
    const second = run({ ...two, coins: 750, bag: { ...two.bag, wood: 25, stone: 13 } }, [barnAt(1, 1)]);
    expect(second.buildings.filter(b => b.type === 'barn')).toHaveLength(2);
    expect(second.coins).toBe(0);
  });

  it('without five corn or without Energy feeding is refused and the save does not change; carrots no longer feed the cows (C-231)', () => {
    const s = withBarn();
    for (const corn of [0, 4]) {
      const hungry = { ...s, bag: { ...s.bag, crop_corn: corn, crop_carrot: 20 } };
      const frozen = structuredClone(hungry);
      expect(tryIt(hungry, [feed()])).toEqual({ ok: false, index: 0, code: 'NO_FEED', detail: { item: 'crop_corn', have: corn, need: 5 } });
      expect(hungry).toEqual(frozen);
    }
    const tired = { ...s, energy: { value: 0, at: T0, rested_on: null } };
    const frozen = structuredClone(tired);
    expect(tryIt(tired, [feed()])).toMatchObject({ ok: false, index: 0, code: 'NO_ENERGY', detail: { need: 1, have: 0 } });
    expect(tired).toEqual(frozen);
  });

  it('no feeding, no milk; one feeding takes 5 corn and 1 Energy and gives one milk at 2 hours (SEN-C-775), picked once only, sold for 45', () => {
    const s = withBarn();
    expect(run(s, [{ type: 'till', cell: '0,0' }], T0 + 3 * 86_400_000).drops).toEqual([]);
    const fed = run(s, [feed()], T0 + 1000);
    expect(fed.bag.crop_corn).toBe(10);
    expect(fed.energy!.value).toBe(maxEnergy(rules, s) - 1); // 244 at level 4
    expect(fed.drops).toEqual([{ id: 1, item: 'milk', amount: 1, building: 1, animal: 0, spot: expect.any(Number), ready_at: T0 + 1000 + LAY }]);
    expect(tryIt(fed, [pick(1)], T0 + LAY)).toEqual({ ok: false, index: 0, code: 'NOT_READY', detail: { ready_at: T0 + 1000 + LAY } });
    const picked = run(fed, [pick(1)], T0 + 1000 + LAY);
    expect(picked.bag.milk).toBe(1);
    expect(picked.drops).toEqual([]);
    expect(tryIt(picked, [pick(1)], T0 + 1000 + LAY)).toEqual({ ok: false, index: 0, code: 'NO_DROP', detail: { drop: 1 } });
    expect(tryIt(fed, [pick(1), pick(1)], T0 + 1000 + LAY)).toMatchObject({ ok: false, index: 1, code: 'NO_DROP' });
    expect(run(picked, [{ type: 'sell', item: 'milk', count: 1 }])).toMatchObject({ coins: 50 + 45 });
  });

  it('SEN-C-775: four cows hold 20 meals (laid milk counts); the fifth meal of a round queues behind the first cow; the milk survives a JSON round trip', () => {
    // Three cows bought at Scott's (SEN-C-600): the barn full at 4.
    let s = buyAnimals(withBarn(), 1, 3);
    expect(s.buildings[0].animals).toEqual(['cow', 'cow', 'cow', 'cow']);
    s.bag.crop_corn = 200;
    s = run(s, [feed(), feed(), feed(), feed(), feed()]);
    expect(s.drops.map(d => d.animal)).toEqual([0, 1, 2, 3, 0]);
    expect(new Set(s.drops.slice(0, 4).map(d => d.spot)).size).toBe(4);
    expect(s.drops[4].ready_at).toBe(T0 + 2 * LAY);
    s = run(s, [{ type: 'feed', building: 1, count: 15 }]);
    expect(s.drops).toHaveLength(20);
    expect(tryIt(s, [feed()])).toEqual({ ok: false, index: 0, code: 'TROUGH_FULL', detail: { max: 20, have: 20 } });
    expect(tryIt(s, [feed()], T0 + 30 * LAY)).toEqual({ ok: false, index: 0, code: 'TROUGH_FULL', detail: { max: 20, have: 20 } });
    expect(s.bag.crop_corn).toBe(100);
    const reread = withEconomy(JSON.parse(JSON.stringify(s)));
    expect(reread).toEqual(s);
    const one = run(reread, [pick(1)], T0 + LAY);
    expect(one.bag.milk).toBe(1);
    const again = run(one, [feed()], T0 + LAY);
    expect(again.drops.map(d => d.id).at(-1)).toBe(21);
    expect(tryIt(again, [feed()], T0 + LAY)).toMatchObject({ ok: false, code: 'TROUGH_FULL' });
    // C-186#8: with the trough full and no corn in hand the refusal is the trough, not the feed (pick up first).
    const empty = { ...s, bag: { ...s.bag, crop_corn: 0 } };
    expect(tryIt(empty, [feed()], T0 + 30 * LAY)).toEqual({ ok: false, index: 0, code: 'TROUGH_FULL', detail: { max: 20, have: 20 } });
  });

  it('an older save (coop, eggs, claimed coop blueprint) reads and plays as before; Scott gives it the barn blueprint once at level 3 (SEN-C-776)', () => {
    const old = { v: 1, buildings: [{ id: 1, type: 'coop', model: 'chicken_yard', x: 6, y: 6, width: 7, depth: 5, rotation: 0, built_at: T0,
      animals: ['hen_white', 'hen_brown', 'hen_white'] }], house: null, cleared: [], tilled: [], crops: {},
      bag: { crop_carrot: 3 }, welcomed_at: T0, coins: 160, sales: 3, gathered: {}, blueprints_claimed: { coop: T0 },
      drops: [{ id: 4, item: 'egg', amount: 1, building: 1, animal: 0, spot: 2, ready_at: T0 }], drop_seq: 4 } as unknown as ParcelFarmState;
    const frozen = structuredClone(old);
    expect(withEconomy(old)).toEqual({ ...frozen, pail_water: 0, grants: {}, level: 1, board: emptyBoard(), requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen() });
    // A hen still eats one carrot.
    expect(run(old, [{ type: 'feed', building: 1 }]).bag.crop_carrot).toBe(2);
    expect(run(old, [pick(4)]).bag.egg).toBe(1);
    // Read as level 1 (no level in the save): the barn blueprint waits for level 3 (SEN-C-776, final plan §9).
    expect(tryIt(old, [buy])).toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 3 } });
    expect(run({ ...old, coins: 610, level: 3 }, [buy])).toMatchObject({ coins: 610, bag: { crop_carrot: 3 }, blueprints_claimed: { coop: T0, barn: T0 } });
    expect(old).toEqual(frozen);
  });

  it('a rebase gives back what the barn cost (SEN-C-776: 600 coins, 20 Timber, 10 Stone; the blueprint stays claimed), milk given and five corn per milk not yet given', () => {
    let s = withBarn();
    s = run(s, [feed()]);
    s = run(s, [feed()], T0 + LAY);
    const moved = rebaseFarm(rules, s, T0 + LAY);
    expect(moved.buildings).toEqual([]);
    expect(moved.drops).toEqual([]);
    expect(moved.bag).toMatchObject({ milk: 1, crop_corn: 10, wood: 24, stone: 14 });
    expect(moved.coins).toBe(650);
    expect(moved.blueprints_claimed.barn).toBe(T0);
  });
});

/**
 * C-182（0.4.6）：羊圈。照牛棚：累计交过 15 张委托单、并且农场 3 级后，在 Scott 处花 1,200 金币买蓝图；盖的时候再扣 15 木材 + 15 石头，
 * 6×6 整块摆放、四个朝向；4 只羊，喂 3 份野草药（1 体力），30 分钟后产 1 份羊毛，掉在地上走近捡，地上最多 4 份；羊毛卖 30。
 * 解锁条件、蓝图价、羊的只数和地上上限是所有者在 SEN-Q-282 定的；材料、饲料、产毛时间和售价按 C-176 草案。
 */
describe('sheep pen, wool and its unlock (C-182, SEN-C-776)', () => {
  const penAt = (x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building: 'sheep_pen', x, y, rotation });
  const buy: FarmCommand = { type: 'claim_blueprint', blueprint: 'sheep_pen' };
  const feed = (building = 1): FarmCommand => ({ type: 'feed', building });
  const pick = (drop: number): FarmCommand => ({ type: 'pick_up', drop });
  const LAY = 14_400_000;
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);
  /**
   * 首次进入后农场 8 级、养殖 8 级（SEN-C-775：羊圈蓝图 5 级、绵羊 6 级加养殖 6 级、第 2–8 只养殖 8 级），有 1,250 金币、20 木材、18 石头、
   * 12 份野草药，开垦区扩满（SEN-C-776，地不是这里要测的）。
   */
  const rich = (): ParcelFarmState => {
    const s = welcomed();
    s.coins = 1250;
    s.level = 8;
    s.land_steps = 7;
    s.skills = { xp: { ranching: rules.skills!.list.ranching.xp[6] }, firsts: [] };
    s.bag = { ...s.bag, wood: 20, stone: 18, wild_herb: 12 };
    return s;
  };
  /** 盖好的羊圈（SEN-C-775：盖下是空的），在 Scott 处买了第一只羊（100 金币，另给的）。 */
  const withPen = (rotation = 0) => buyAnimals(run(rich(), [buy, penAt(20, 20, rotation)]), 1, 1);

  it('ships the blueprint from farm Lv5, 1,200 coins + 15 Timber + 15 Stone (SEN-C-776), built empty, the first sheep 100 at farm Lv6 and Ranching 6, 4 Wild Herbs give a wool in 4 hours, 2 meals a sheep in the trough, 30 coins (SEN-C-775)', () => {
    const { livestock, ...pen } = rules.buildings.sheep_pen;
    // SEN-C-180's 6×6 fold (owner SEN-C-180#99), no cutout; SEN-C-776: no limit, 1,200 coins the first.
    expect(pen).toEqual({ model: 'sheep_pen', blueprint: 'blueprint_sheep_pen', width: 6, depth: 6, coins: 1200, materials: { wood: 15, stone: 15 } });
    // SEN-C-775（R15、R16，C-748 最终版第 7 节）：绵羊 6 级加养殖 6 级；野草药 4 份；4 小时一份毛；饲料槽 10 小时（每只 2 份）。
    expect(livestock).toMatchObject({ animals: [], open: { level: 6, ranching: 6 }, buy: { max: 16, animals: ['sheep'], first: { coins: 100, feed: 0 } }, capacity: 8,
      feed: 'wild_herb', feed_amount: 4, product: 'wool', amount: 1, produce_seconds: 14_400, trough_hours: 10, max_ground: 64 });
    expect(livestock!.buy!.batches.map(p => [p.to, p.ranching])).toEqual([[8, 8], [12, 14], [16, 15]]); // SEN-C-825 (R15): sheep 2–8, 9–12, 13–16
    expect(rules.economy.blueprints.sheep_pen).toEqual({ min_level: 5 });
    expect(rules.economy.sell_prices.wool).toBe(30);
    expect(rules.energy.costs.feed).toBe(1);
  });

  it('refuses a malformed blueprint level at load time', () => {
    const level = (min_level: unknown) => () => parseParcelRules({ ...rules, economy: { ...rules.economy,
      blueprints: { ...rules.economy.blueprints, sheep_pen: { min_level } } } });
    expect(level(1)).not.toThrow();
    expect(level(99)).not.toThrow();
    for (const bad of [0, -1, 1.5, '5', null, 100]) expect(level(bad)).toThrow();
  });

  it('SEN-C-776: Scott gives the blueprint free from farm level 5, once, with no requests asked; below it nothing changes', () => {
    const s = { ...rich(), requests_done: 0 };
    const got = run(s, [buy]);
    expect(got.coins).toBe(1250);
    expect(got.bag).toEqual(s.bag);
    expect(got.blueprints_claimed.sheep_pen).toBe(T0);
    expect(tryIt(got, [buy])).toEqual({ ok: false, index: 0, code: 'BLUEPRINT_CLAIMED' });
    const low = { ...s, level: 4, requests_done: 40 };
    const frozen = structuredClone(low);
    expect(tryIt(low, [buy])).toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 4, min_level: 5 } });
    expect(low).toEqual(frozen);
  });

  it('building needs the blueprint, 15 Timber, 15 Stone and 1,200 coins (SEN-C-776); short of any, nothing changes and the blueprint stays', () => {
    const s = run(rich(), [buy]);
    expect(tryIt({ ...s, blueprints_claimed: {} }, [penAt(20, 20)])).toMatchObject({ code: 'NO_BLUEPRINT' });
    for (const [item, have] of [['wood', 14], ['stone', 14]] as const) {
      const short = { ...s, bag: { ...s.bag, [item]: have } };
      const frozen = structuredClone(short);
      expect(tryIt(short, [penAt(20, 20)])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item, have, need: 15 } });
      expect(short).toEqual(frozen);
    }
    expect(tryIt({ ...s, coins: 1199 }, [penAt(20, 20)])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 1199, need: 1200 } });
    const built = run(s, [penAt(20, 20)]);
    expect(built.bag).toMatchObject({ wood: 5, stone: 3 });
    expect(built.coins).toBe(50);
    expect(built.blueprints_claimed.sheep_pen).toBe(T0);
  });

  it('places the 6×6 pen in any of four turns, empty (SEN-C-775: the first sheep bought), off other buildings, tilled cells and crops; a second one ×1.25 (SEN-C-776)', () => {
    for (const rotation of [0, 1, 2, 3]) {
      const s = run(rich(), [buy, penAt(20, 20, rotation)]);
      expect(s.buildings).toEqual([{ id: 1, type: 'sheep_pen', model: 'sheep_pen', x: 20, y: 20, width: 6, depth: 6, rotation, built_at: T0,
        animals: [] }]);
      expect(tryIt(s, [{ type: 'till', cell: '25,25' }])).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
      expect(tryIt(s, [{ type: 'till', cell: '26,25' }]).ok).toBe(true);
    }
    const s = run(rich(), [buy, { type: 'place_house', x: 10, y: 10 }, { type: 'till', cell: '40,40' }, { type: 'sow', cell: '40,40', crop: 'crop_carrot' }]);
    const frozen = structuredClone(s);
    expect(tryIt(s, [penAt(8, 8)])).toMatchObject({ ok: false, code: 'BUILDING_OVERLAP' });
    expect(tryIt(s, [penAt(36, 36, 1)])).toEqual({ ok: false, index: 0, code: 'CELL_OCCUPIED', detail: { cells: ['40,40'] } });
    expect(s).toEqual(frozen);
    // R28: the second pen on this parcel is 1,500 coins, 19 Timber, 19 Stone.
    const two = withPen();
    expect(tryIt({ ...two, coins: 1499, bag: { ...two.bag, wood: 19, stone: 19 } }, [penAt(1, 1)]))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 1499, need: 1500 } });
    expect(run({ ...two, coins: 1500, bag: { ...two.bag, wood: 19, stone: 19 } }, [penAt(1, 1)]).buildings).toHaveLength(2);
  });

  it('without four Wild Herbs or without Energy feeding is refused and the save does not change', () => {
    const s = withPen();
    for (const herbs of [0, 1, 2, 3]) {
      const hungry = { ...s, bag: { ...s.bag, wild_herb: herbs } };
      const frozen = structuredClone(hungry);
      expect(tryIt(hungry, [feed()])).toEqual({ ok: false, index: 0, code: 'NO_FEED', detail: { item: 'wild_herb', have: herbs, need: 4 } });
      expect(hungry).toEqual(frozen);
    }
    const tired = { ...s, energy: { value: 0, at: T0, rested_on: null } };
    const frozen = structuredClone(tired);
    expect(tryIt(tired, [feed()])).toMatchObject({ ok: false, index: 0, code: 'NO_ENERGY', detail: { need: 1, have: 0 } });
    expect(tired).toEqual(frozen);
  });

  it('no feeding, no wool; one feeding takes 4 Wild Herbs and 1 Energy and gives one wool at 4 hours (SEN-C-775), picked once only, sold for 30', () => {
    const s = withPen();
    expect(run(s, [{ type: 'till', cell: '0,0' }], T0 + 3 * 86_400_000).drops).toEqual([]);
    const fed = run(s, [feed()], T0 + 1000);
    expect(fed.bag.wild_herb).toBe(8);
    expect(fed.energy!.value).toBe(maxEnergy(rules, s) - 1); // 304 at level 8
    expect(fed.drops).toEqual([{ id: 1, item: 'wool', amount: 1, building: 1, animal: 0, spot: expect.any(Number), ready_at: T0 + 1000 + LAY }]);
    expect(tryIt(fed, [pick(1)], T0 + LAY)).toEqual({ ok: false, index: 0, code: 'NOT_READY', detail: { ready_at: T0 + 1000 + LAY } });
    const picked = run(fed, [pick(1)], T0 + 1000 + LAY);
    expect(picked.bag.wool).toBe(1);
    expect(picked.drops).toEqual([]);
    expect(tryIt(picked, [pick(1)], T0 + 1000 + LAY)).toEqual({ ok: false, index: 0, code: 'NO_DROP', detail: { drop: 1 } });
    expect(tryIt(fed, [pick(1), pick(1)], T0 + 1000 + LAY)).toMatchObject({ ok: false, index: 1, code: 'NO_DROP' });
    expect(run(picked, [{ type: 'sell', item: 'wool', count: 1 }])).toMatchObject({ coins: 50 + 30 });
  });

  it('SEN-C-775: eight sheep hold 16 meals (laid wool counts), two each one after the other; the wool survives a JSON round trip', () => {
    // Seven sheep bought at Scott's (SEN-C-600): the pen full at 8.
    let s = buyAnimals(withPen(), 1, 7);
    expect(s.buildings[0].animals).toEqual(Array(8).fill('sheep'));
    s.bag.wild_herb = 70;
    s = run(s, [{ type: 'feed', building: 1, count: 16 }]);
    expect(s.drops.map(d => d.animal)).toEqual([0, 1, 2, 3, 4, 5, 6, 7, 0, 1, 2, 3, 4, 5, 6, 7]);
    expect(s.drops.map(d => d.ready_at)).toEqual([...Array(8).fill(T0 + LAY), ...Array(8).fill(T0 + 2 * LAY)]);
    expect(new Set(s.drops.slice(0, 8).map(d => d.spot)).size).toBe(8);
    expect(s.bag.wild_herb).toBe(6);
    expect(tryIt(s, [feed()])).toEqual({ ok: false, index: 0, code: 'TROUGH_FULL', detail: { max: 16, have: 16 } });
    expect(tryIt(s, [feed()], T0 + 3 * LAY)).toEqual({ ok: false, index: 0, code: 'TROUGH_FULL', detail: { max: 16, have: 16 } });
    const reread = withEconomy(JSON.parse(JSON.stringify(s)));
    expect(reread).toEqual(s);
    const one = run(reread, [pick(2)], T0 + LAY);
    expect(one.bag.wool).toBe(1);
    // A meal fits again; every sheep has a wool coming at 2 × LAY, so the first one eats it after hers.
    const again = run(one, [feed()], T0 + LAY);
    expect(again.drops.at(-1)).toMatchObject({ id: 17, animal: 0, ready_at: T0 + 3 * LAY });
    expect(tryIt(again, [feed()], T0 + LAY)).toMatchObject({ ok: false, code: 'TROUGH_FULL' });
  });

  it('a rebase gives back what the pen cost (SEN-C-776: 1,200 coins, 15 Timber, 15 Stone; the blueprint stays claimed), wool given and four Wild Herbs per wool not yet given', () => {
    let s = withPen();
    s = run(s, [feed()]);
    s = run(s, [feed()], T0 + LAY);
    const moved = rebaseFarm(rules, s, T0 + LAY);
    expect(moved.buildings).toEqual([]);
    expect(moved.drops).toEqual([]);
    expect(moved.bag).toMatchObject({ wool: 1, wild_herb: 8, wood: 20, stone: 18 });
    expect(moved.coins).toBe(1250);
    expect(moved.blueprints_claimed.sheep_pen).toBe(T0);
  });
});

/**
 * C-209：SEN-C-192 时期盖下的 8×6 牛棚（存档里没有 cutouts）读档时拆掉，蓝图、材料和它的奶（下没下都算）进背包，按新占地重新摆。
 * 旧存档用当时的规则（8×6、没有缺口）真的盖、真的喂出来。
 */
describe('an old 8×6 barn from before its cutout is taken down and given back (C-209)', () => {
  const { cutouts: _cutouts, ...barn } = rules.buildings.barn;
  // C-192's barn: 8×6, no cutout, one cow on placing, its cows fed 2 carrots (before C-231 changed the feed to corn), a milk in 15 minutes,
  // 4 on the ground (before SEN-C-775's empty barn, 2-hour milk and trough).
  const { open: _open, trough_hours: _trough, ...livestock } = barn.livestock!;
  const c192 = { ...rules, buildings: { ...rules.buildings, barn: { ...barn, width: 8, livestock: { ...livestock, animals: ['cow'], feed: 'crop_carrot',
    feed_amount: 2, produce_seconds: 900, max_ground: 4 } } } };
  const LAY = 900_000;
  /**
   * C-192 的规则下：小屋、井、8×6 牛棚（id 3），喂过两次，一份奶已经下了、一份还没下；背包里剩 4 木材、4 石头、2 根胡萝卜，50 金币。
   * SEN-C-776：农场 3 级领牛棚蓝图，盖的时候扣 600 金币和 20 木 10 石，井扣 2 木 4 石。
   */
  const old = (): ParcelFarmState => {
    const s = grant(rules, welcomed(), T0)!.state;
    s.coins = 650;
    s.level = 3;
    s.bag = { ...s.bag, wood: 26, stone: 18, crop_carrot: 6 };
    const built = applyFarmCommands(c192, s, [{ type: 'place_house', x: 2, y: 2 }, { type: 'place_building', building: 'well', ...WELL_AT, rotation: 0 },
      { type: 'claim_blueprint', blueprint: 'barn' }, { type: 'place_building', building: 'barn', x: 20, y: 20, rotation: 0 }], T0);
    if (!built.ok) throw new Error(built.code);
    // C-192's barn came with its cow (SEN-C-816: a house now goes down empty), so the old save has her in it.
    built.state.buildings[2].animals = ['cow'];
    const first = applyFarmCommands(c192, built.state, [{ type: 'feed', building: 3 }], T0);
    if (!first.ok) throw new Error(first.code);
    const fed = applyFarmCommands(c192, first.state, [{ type: 'feed', building: 3 }], T0 + LAY);
    if (!fed.ok) throw new Error(fed.code);
    expect(fed.state.buildings[2]).toMatchObject({ type: 'barn', width: 8, depth: 6 });
    expect(fed.state.buildings[2].cutouts).toBeUndefined();
    return fed.state;
  };

  it('takes the barn down: its first price back (SEN-C-776: 600 coins, 20 Timber, 10 Stone; the blueprint stays claimed), both milks (laid or not) in the bag; the rest stays', () => {
    const saved = old();
    const frozen = structuredClone(saved);
    const s = withEconomy(saved);
    expect(retireDraftBuildings(rules, s)).toBe(true);
    expect(s.buildings.map(b => b.type)).toEqual(['cottage', 'well']);
    expect(s.house).toEqual(frozen.house);
    expect(s.drops).toEqual([]);
    expect(s.drop_seq).toBe(2);
    expect(s.bag).toEqual({ ...frozen.bag, wood: 24, stone: 14, milk: 2 });
    expect(s.coins).toBe(650);
    expect(s.blueprints_claimed).toEqual({ barn: T0 });
    // SEN-C-816: its cow goes into the bag (SEN-C-775: the barn's rules no longer bring one).
    expect(s.bag_animals).toEqual({ barn: ['cow'] });
    const { bag_animals: _inBag, ...rest } = s;
    expect({ ...rest, buildings: frozen.buildings, drops: frozen.drops, bag: frozen.bag, coins: frozen.coins }).toEqual(withEconomy(frozen));
    expect(saved).toEqual(frozen);
    // Once only: the save as written back has nothing more to take down.
    expect(retireDraftBuildings(rules, s)).toBe(false);
  });

  it('every command batch sees it gone first: the 11×6 goes down where it stood, its cow placed from the bag (SEN-C-816) and she eats (corn, C-231); the old milk is not on the ground', () => {
    const before = old();
    const s = run({ ...before, bag: { ...before.bag, crop_corn: 5 } }, [{ type: 'place_building', building: 'barn', x: 20, y: 20, rotation: 1 },
      { type: 'place_animal', building: 3 }, { type: 'feed', building: 3 }], T0 + LAY);
    expect(s.bag_animals).toBeUndefined();
    expect(s.buildings[2]).toMatchObject({ id: 3, type: 'barn', width: 11, depth: 6, rotation: 1, cutouts: [[0, 0, 2, 2]], animals: ['cow'] });
    expect(s.drops).toEqual([expect.objectContaining({ id: 3, building: 3, animal: 0 })]);
    expect(s.bag).toMatchObject({ wood: 4, stone: 4, milk: 2, crop_carrot: 2 });
    expect(s.bag.crop_corn).toBeUndefined();
    expect(applyFarmCommands(rules, old(), [{ type: 'pick_up', drop: 1 }], T0 + LAY)).toEqual({ ok: false, index: 0, code: 'NO_DROP', detail: { drop: 1 } });
  });

  it('leaves alone a barn placed with its cutout, every other type, and everything under rules without cutouts', () => {
    const s = withEconomy(old());
    const kept = structuredClone(s);
    expect(retireDraftBuildings(c192, s)).toBe(false);
    expect(s).toEqual(kept);
    expect(retireDraftBuildings(rules, s)).toBe(true);
    const placed = run(s, [{ type: 'place_building', building: 'barn', x: 20, y: 20, rotation: 0 }]);
    const again = structuredClone(placed);
    expect(retireDraftBuildings(rules, placed)).toBe(false);
    expect(placed).toEqual(again);
  });
});

/**
 * C-182：客户端和服务端同一套羊圈规则。tests/dynamic_farm/fixtures/sheep_pen_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_sheep_pen.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-182 the client runs the same sheep pen cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'sheep_pen_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(30));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag, energy: r.state.energy,
        coins: r.state.coins, blueprints_claimed: r.state.blueprints_claimed, requests_done: r.state.requests_done }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});

/**
 * C-181：客户端和服务端同一套牛棚规则。tests/dynamic_farm/fixtures/barn_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_barn.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-181 the client runs the same barn cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'barn_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(25));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag, energy: r.state.energy,
        coins: r.state.coins, blueprints_claimed: r.state.blueprints_claimed }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});

/**
 * C-151（0.4.5）：井和水桶浇水，没浇水的作物不长（所有者 SEN-C-137#6、#15）。打一桶水 2 体力，一桶 3 次，每浇一格用一次；
 * 服务端核实桶里的次数、格子播下了还没浇、体力；“人在井边”由客户端限定。
 */
describe('watering (C-151)', () => {
  const ME = { parcel_id: 'p-3512001' };
  const MIN = 60_000, DAY = 86_400_000;
  /** 领了补发、盖好小屋和井、开垦并播下 cells 的农场（都还没浇）。 */
  const sown = (cells: string[]): ParcelFarmState => {
    const s = grant(rules, welcomed(), T0)!.state;
    s.bag.seed_carrot = cells.length;
    return run(s, [{ type: 'place_house', x: 10, y: 10 }, { type: 'place_building', building: 'well', ...WELL_AT, rotation: 0 },
      ...cells.map(cell => ({ type: 'till', cell }) as FarmCommand), ...cells.map(cell => ({ type: 'sow', cell, crop: 'crop_carrot' }) as FarmCommand)]);
  };
  const wellOf = (s: ParcelFarmState) => s.buildings.find(b => b.type === 'well')!.id;
  const draw = (s: ParcelFarmState): FarmCommand => ({ type: 'draw_water', building: wellOf(s) });
  const water = (cell: string): FarmCommand => ({ type: 'water', cell });
  const tryAt = (s: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, s, commands, now, ME);

  it('parses draw_water (a building id) and water (a cell)', () => {
    expect(parseFarmCommands([{ type: 'draw_water', building: 2 }, { type: 'water', cell: '3,4' }]))
      .toEqual([{ type: 'draw_water', building: 2 }, { type: 'water', cell: '3,4' }]);
    for (const building of [0, -1, 1.5, '2', undefined, 2 ** 30 + 1]) expect(parseFarmCommands([{ type: 'draw_water', building }])).toBeNull();
    for (const cell of ['03,4', '1024,0', 7, undefined]) expect(parseFarmCommands([{ type: 'water', cell }])).toBeNull();
  });

  it('without water a sown crop does not count time; watered, it grows from that moment', () => {
    const s = sown(['1,1']);
    expect(s.crops['1,1']).toEqual({ crop: 'crop_carrot', planted_at: T0, ripe_at: NEVER, watered_at: null });
    // A day later it is still not growing: harvest is refused and nothing changes.
    expect(tryAt(s, [{ type: 'harvest', cell: '1,1' }], T0 + DAY)).toEqual({ ok: false, index: 0, code: 'NOT_WATERED' });
    const later = T0 + DAY;
    const wet = run(s, [draw(s), water('1,1')], later);
    expect(wet.crops['1,1']).toEqual({ crop: 'crop_carrot', planted_at: T0, ripe_at: later + MIN, watered_at: later });
    expect(tryAt(wet, [{ type: 'harvest', cell: '1,1' }], later + MIN - 1)).toMatchObject({ ok: false, code: 'NOT_RIPE', detail: { ripe_at: later + MIN } });
    expect(run(wet, [{ type: 'harvest', cell: '1,1' }], later + MIN).bag.crop_carrot).toBe(1);
  });

  it('drawing a pail costs 2 Energy and fills it to 3; watering costs none and uses one', () => {
    const s = sown(['1,1', '2,1', '3,1', '4,1']);
    const before = s.energy!.value;
    const filled = run(s, [draw(s)]);
    expect(filled.pail_water).toBe(3);
    expect(filled.energy!.value).toBe(before - 2);
    const one = run(filled, [water('1,1')]);
    expect(one.pail_water).toBe(2);
    expect(one.energy!.value).toBe(before - 2);
    // Short of 2 Energy the well gives nothing: NO_ENERGY, the pail stays as it was.
    const tired = { ...structuredClone(s), energy: { value: 1, at: T0, rested_on: null } };
    expect(tryAt(tired, [draw(tired)])).toMatchObject({ ok: false, index: 0, code: 'NO_ENERGY', detail: { need: 2, have: 1 } });
    // Watering needs no Energy at all.
    expect(run({ ...structuredClone(filled), energy: { value: 0, at: T0, rested_on: null } }, [water('1,1')]).pail_water).toBe(2);
  });

  it('an empty pail cannot water: after 3 cells it has to go back to the well', () => {
    const s = sown(['1,1', '2,1', '3,1', '4,1']);
    expect(tryAt(s, [water('1,1')])).toEqual({ ok: false, index: 0, code: 'PAIL_EMPTY' });
    const three = run(s, [draw(s), water('1,1'), water('2,1'), water('3,1')]);
    expect(three.pail_water).toBe(0);
    expect(tryAt(three, [water('4,1')])).toEqual({ ok: false, index: 0, code: 'PAIL_EMPTY' });
    // A fourth in the same batch is refused whole: none of the three lands.
    expect(tryAt(s, [draw(s), water('1,1'), water('2,1'), water('3,1'), water('4,1')])).toMatchObject({ ok: false, index: 4, code: 'PAIL_EMPTY' });
    expect(run(three, [draw(three), water('4,1')]).pail_water).toBe(2);
  });

  it('the same cell cannot be watered twice, nor a cell with nothing sown', () => {
    const s = run(sown(['1,1']), [{ type: 'till', cell: '5,5' }]);
    const once = run(s, [draw(s), water('1,1')]);
    expect(tryAt(once, [water('1,1')])).toEqual({ ok: false, index: 0, code: 'ALREADY_WATERED' });
    expect(tryAt(s, [draw(s), water('1,1'), water('1,1')])).toMatchObject({ ok: false, index: 2, code: 'ALREADY_WATERED' });
    // Tilled but not sown, or not even tilled: nothing to water.
    expect(tryAt(once, [water('5,5')])).toEqual({ ok: false, index: 0, code: 'NO_CROP' });
    expect(tryAt(once, [water('9,9')])).toEqual({ ok: false, index: 0, code: 'NO_CROP' });
    // Ripe and harvested, the cell is dry soil again: sown again, it needs water again.
    const harvested = run(once, [{ type: 'harvest', cell: '1,1' }], T0 + MIN);
    const regrown = run({ ...harvested, bag: { ...harvested.bag, seed_carrot: 1 } }, [{ type: 'sow', cell: '1,1', crop: 'crop_carrot' }], T0 + MIN);
    expect(regrown.crops['1,1']).toMatchObject({ watered_at: null, ripe_at: NEVER });
  });

  it('the well: a built well of the watering type, with the pail in the bag; a full pail is not drawn again', () => {
    const s = sown(['1,1']);
    const home = s.buildings.find(b => b.type === 'cottage')!.id;
    expect(tryAt(s, [{ type: 'draw_water', building: home }])).toEqual({ ok: false, index: 0, code: 'NO_WELL', detail: { building: home } });
    expect(tryAt(s, [{ type: 'draw_water', building: 99 }])).toEqual({ ok: false, index: 0, code: 'NO_WELL', detail: { building: 99 } });
    const full = run(s, [draw(s)]);
    expect(tryAt(full, [draw(full)])).toEqual({ ok: false, index: 0, code: 'PAIL_FULL', detail: { water: 3 } });
    const { pail: _pail, ...rest } = full.bag;
    const noPail = { ...structuredClone(full), bag: rest };
    expect(tryAt(noPail, [water('1,1')])).toEqual({ ok: false, index: 0, code: 'NO_PAIL', detail: { item: 'pail' } });
    expect(tryAt({ ...noPail, pail_water: 0 }, [draw(noPail)])).toEqual({ ok: false, index: 0, code: 'NO_PAIL', detail: { item: 'pail' } });
    // SEN-C-776 (R23, R24): no well limit; a second one at level 1 takes another 2 Timber and 4 Stone (never ×1.25).
    const second = run(s, [{ type: 'place_building', building: 'well', x: 40, y: 40, rotation: 0 }]);
    expect(second.buildings.filter(b => b.type === 'well')).toHaveLength(2);
    expect(second.bag).toMatchObject({ wood: s.bag.wood! - 2 });
    expect(second.bag.stone).toBeUndefined();
  });

  it('a crop sown before watering existed (no watered_at) counts as watered and ripens at its own time', () => {
    const legacy = { v: 1, house: null, cleared: [], tilled: ['1,1', '2,1'], bag: { hoe_starter: 1 }, welcomed_at: T0 - DAY,
      crops: { '1,1': { crop: 'crop_carrot', planted_at: T0 - DAY, ripe_at: T0 - DAY + MIN }, '2,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: T0 + MIN } } } as unknown as ParcelFarmState;
    expect(tryAt(legacy, [{ type: 'harvest', cell: '2,1' }], T0 + MIN - 1)).toMatchObject({ code: 'NOT_RIPE', detail: { ripe_at: T0 + MIN } });
    const out = run(legacy, [{ type: 'harvest', cell: '1,1' }, { type: 'harvest', cell: '2,1' }], T0 + MIN);
    expect(out.bag.crop_carrot).toBe(2);
    // It cannot be watered again either.
    const pailed = { ...grant(rules, legacy, T0)!.state, pail_water: 3 };
    expect(tryAt(pailed, [water('2,1')])).toEqual({ ok: false, index: 0, code: 'ALREADY_WATERED' });
  });

  it('a dry crop is stored as a whole number that JSON and older clients read (never ripe), not null', () => {
    expect(Number.isSafeInteger(NEVER)).toBe(true);
    expect(new Date(NEVER).getTime()).toBe(NEVER);
    const s = sown(['1,1']);
    expect(JSON.parse(JSON.stringify(s)).crops['1,1']).toEqual({ crop: 'crop_carrot', planted_at: T0, ripe_at: NEVER, watered_at: null });
  });

  it('the one-off grant: the pail (SEN-C-776: the well\'s blueprint is a start one, not an item), once per farm, the first entry or the next one for older farms', () => {
    // A new player: entering grants it with the first-entry gift.
    const first = grant(rules, welcomed(), T0)!;
    expect(first.gift).toEqual({ pail: 1 });
    expect(first.state.bag).toEqual({ hoe_starter: 1, seed_carrot: 3, wood: 10, stone: 8, pail: 1 });
    // C-231: the barn owners' corn is noted on the same entry, none given (no barn), so building one later gives none either.
    expect(first.state.grants).toEqual({ watering: T0, barn_corn: T0 });
    expect(grant(rules, first.state, T0 + 1)).toBeNull();
    // Used up (the well built, the pail kept), entering again still gives nothing more.
    expect(grant(rules, watered(first.state, []), T0 + 2)).toBeNull();
    // An older farm (from before watering, no grants field) gets it once on its next entry; the rest of the save stays.
    const old = { v: 1, house: null, cleared: ['2,2'], tilled: ['1,1'], crops: {}, bag: { hoe_starter: 1, crop_carrot: 4 }, welcomed_at: T0 - DAY } as unknown as ParcelFarmState;
    const frozen = structuredClone(old);
    const topped = grant(rules, old, T0)!;
    expect(topped.state).toEqual({ ...withEconomy(old), bag: { hoe_starter: 1, crop_carrot: 4, pail: 1 }, grants: { watering: T0, barn_corn: T0 } });
    expect(old).toEqual(frozen);
    expect(grant(rules, topped.state, T0 + DAY)).toBeNull();
    // Moving to a newer dataset keeps the record: nothing is granted twice.
    expect(grant(rules, rebaseFarm(rules, topped.state, T0 + DAY), T0 + DAY)).toBeNull();
  });

  /**
   * 客户端和服务端同一套浇水规则：tests/dynamic_farm/fixtures/watering_cases.json 的每个用例在这里按服务端跑，
   * 在 tests/dynamic_farm/test_parcel_farming.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
   */
  describe('the client runs the same watering cases (shared fixture)', () => {
    const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'watering_cases.json'), 'utf8'));
    for (const c of shared.cases) {
      it(c.name, () => {
        const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: shared.parcel_id });
        expect(r.ok ? { ok: true, crops: r.state.crops, pail_water: r.state.pail_water, bag: r.state.bag, energy: r.state.energy }
          : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      });
    }
  });

  it('refuses malformed watering rules or grants at load time', () => {
    const bad = (patch: object) => () => parseParcelRules({ ...structuredClone(rules), ...patch });
    expect(bad({ watering: undefined })).toThrow();
    expect(bad({ watering: { ...rules.watering, well: 'castle' } })).toThrow();   // not a building type
    expect(bad({ watering: { ...rules.watering, pail_uses: 0 } })).toThrow();
    expect(bad({ watering: { ...rules.watering, pail: 'Pail!' } })).toThrow();
    expect(bad({ grants: undefined })).toThrow();
    expect(bad({ grants: { watering: {} } })).toThrow();
    expect(bad({ grants: { watering: { pail: 0 } } })).toThrow();
    expect(bad({ energy: { ...rules.energy, costs: { ...rules.energy.costs, water: 1 } } })).toThrow();   // watering stays free
  });
});

/**
 * C-152（0.4.5）：农场等级，照 P0 家园等级，在 Scott 处升级；井 1 级 1 口、3 级 2 口、5 级 3 口（3 级、5 级各送一张井的蓝图）；
 * 开垦格数不设上限（所有者 SEN-C-137#10）。
 * SEN-C-754（动态农场第 1 批，C-748 最终版第 4 节 R7、R8、R10，第 11 节 R39）：2–15 级交金币、4 级起交木石、交别的技能的产物
 * （@fish 任意一种鱼），技能到级；东西 → 技能 → 金币的先后拒绝；体力上限每级 +15；15 级封顶。
 */
describe('farm levels (C-152, SEN-C-754)', () => {
  const UP: FarmCommand = { type: 'upgrade_farm' };
  const xpAt = (id: SkillId, level: number) => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
  /** level 级、背包里另有 bag、金币 coins、技能 skills 的农场（首次进入后）。 */
  const at = (level: number, bag: Record<string, number> = {}, coins = 0, skills: Partial<Record<SkillId, number>> = {}): ParcelFarmState => {
    const s = welcomed();
    return { ...s, level, coins, bag: { ...s.bag, ...bag },
      skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] } };
  };
  const goods = (level: number) => Object.fromEntries(Object.entries(nextFarmLevel(rules, level)!.items).map(([id, n]) => [id === '@fish' ? 'fish_carp' : id, n]));
  const enough = (level: number) => {
    const next = nextFarmLevel(rules, level)!;
    return at(level, goods(level), next.coins, next.skills ?? {});
  };
  const wellAt = (x: number): FarmCommand => ({ type: 'place_building', building: 'well', x, y: 30, rotation: 0 });

  it('ships the final plan\'s Lv2–15 (farm-levels-v9): coins, Timber and Stone from Lv4, goods of other skills, skill levels; no well limit or gift (SEN-C-776 R23); Max Energy 200 + 15 a level', () => {
    const coins = rules.farm_levels.map(l => l.coins);
    expect(coins).toEqual([100, 310, 350, 380, 1100, 1400, 1400, 2600, 4100, 5100, 11000, 17000, 21000, 27000]);
    expect(rules.farm_levels.map(l => [l.items.wood ?? 0, l.items.stone ?? 0])).toEqual([[0, 0], [0, 0], [15, 11], [22, 17], [29, 23], [36, 29],
      [43, 35], [50, 41], [57, 47], [64, 53], [71, 59], [78, 65], [85, 71], [92, 77]]);
    const goodsOf = (l: typeof rules.farm_levels[number]) => Object.fromEntries(Object.entries(l.items).filter(([id]) => id !== 'wood' && id !== 'stone'));
    expect(rules.farm_levels.map(goodsOf)).toEqual([
      { crop_carrot: 5, crop_wheat: 5 }, { egg: 6, '@fish': 3 }, { crop_corn: 6, egg: 10 }, { milk: 4, beet_sugar: 6 },
      { dish_lettuce_salad: 4, bread: 6 }, { '@fish': 5, wool: 6 }, { lemon_jam: 4, ketchup: 6 }, { honey: 6, cheese: 6 },
      { lemon_jam: 12, cotton_cloth: 6 }, { duck_egg: 81, '@fish': 10 }, { tea_cake: 6, raisins: 10 }, { goat_milk: 48, apple_juice: 17 },
      { guacamole: 7, honey_cake: 6 }, { alpaca_wool: 6, '@fish': 15, juice: 6 }]);
    expect(rules.farm_levels.map(l => l.skills ?? {})).toEqual([{}, { farming: 2, ranching: 2 }, { ranching: 3 }, { cooking: 2, farming: 4 },
      { cooking: 5, foraging: 7, ranching: 7 }, { farming: 5, fishing: 5, ranching: 8 }, { cooking: 9, farming: 6, mining: 4 }, { farming: 7 },
      { crafting: 5, foraging: 10, ranching: 10 }, { cooking: 10, farming: 8, fishing: 8 }, { cooking: 13, farming: 12, ranching: 12 },
      { cooking: 14, foraging: 12 }, { cooking: 15, farming: 13, ranching: 14 }, { fishing: 10 }]);
    const levels = Array.from({ length: 15 }, (_, i) => i + 1);
    expect(levels.map(l => maxEnergy(rules, at(l)))).toEqual(levels.map(l => 200 + 15 * (l - 1)));
    expect(maxEnergy(rules, at(15))).toBe(410);
    // SEN-C-776 (R23, R24): wells are not a level reward any more; only the parcel's land and the 64-building cap limit them.
    expect([1, 2, 3, 4, 5, 6, 7].map(l => buildingMax(rules, 'well', l))).toEqual(Array(7).fill(64));
    // SEN-C-775 (R14): the only level gifts are the fruit tree saplings.
    expect(rules.farm_levels.every(l => l.buildings === undefined && Object.keys(l.gift ?? {}).every(id => id.startsWith('sapling_')))).toBe(true);
    expect([1, 3, 5, 15].map(l => buildingMax(rules, 'cottage', l))).toEqual([1, 1, 1, 1]);
    expect(nextFarmLevel(rules, 15)).toBeNull();
  });

  it('an old save has no level and reads as Lv1; a new farm starts at Lv1; moving datasets keeps the level', () => {
    expect(emptyFarm().level).toBe(1);
    const legacy = { ...welcomed() } as Partial<ParcelFarmState>;
    delete legacy.level;
    expect(withEconomy(legacy as ParcelFarmState).level).toBe(1);
    expect(maxEnergy(rules, legacy as ParcelFarmState)).toBe(200);
    expect(withEconomy({ ...welcomed(), level: 0 }).level).toBe(1);   // malformed: Lv1
    expect(rebaseFarm(rules, at(4), T0).level).toBe(4);
  });

  it('upgrading takes the next level\'s coins and goods, leaves the skills\' experience, costs no Energy and raises Max Energy by 15', () => {
    const out = applyFarmCommands(rules, enough(1), [UP], T0);
    expect(out.ok).toBe(true);
    if (!out.ok) return;
    expect(out.state).toMatchObject({ level: 2, coins: 0, energy: { value: 200, at: T0 } });
    expect(out.state.bag).toEqual(welcomed().bag);
    expect(maxEnergy(rules, out.state)).toBe(215);
    const three = run(enough(2), [UP]);
    expect(three).toMatchObject({ level: 3, skills: { xp: { farming: 72, ranching: 40 } } });
    // SEN-C-776 (R23): no well blueprint any more at Lv3 or Lv5; the bag is what was left.
    expect(three.bag).toEqual(welcomed().bag);
    expect(run(enough(4), [UP]).bag).toEqual({ hoe_starter: 1, seed_carrot: 3 });
  });

  it('goods short, a skill short, coins short: refused whole in that order and the save untouched; Lv15 is the top', () => {
    const refuse = (s: ParcelFarmState, commands: FarmCommand[] = [UP]) => {
      const frozen = structuredClone(s);
      const out = applyFarmCommands(rules, s, commands, T0);
      expect(s).toEqual(frozen);
      return out;
    };
    expect(refuse(at(1))).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: 5 } });
    expect(refuse(at(2, { egg: 6 }, 310, { farming: 2, ranching: 2 }))).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: '@fish', have: 0, need: 3 } });
    // any fish counts together; the skills come after the goods, in the rules' order
    expect(refuse(at(2, { egg: 6, fish_perch: 1, fish_salmon: 2 }, 310, {}))).toEqual({ ok: false, index: 0, code: 'SKILL_LOW', detail: { skill: 'farming', level: 1, need: 2 } });
    expect(refuse(at(2, goods(2), 310, { farming: 2 }))).toEqual({ ok: false, index: 0, code: 'SKILL_LOW', detail: { skill: 'ranching', level: 1, need: 2 } });
    expect(refuse(at(2, goods(2), 309, { farming: 2, ranching: 2 }))).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 309, need: 310 } });
    // Two upgrades in one batch pay for both; with only Lv2's price the second is refused and the first is undone.
    expect(refuse(enough(1), [UP, UP])).toEqual({ ok: false, index: 1, code: 'NOT_ENOUGH', detail: { item: 'egg', have: 0, need: 6 } });
    expect(refuse(at(15, { wood: 99, stone: 99 }, 99999))).toEqual({ ok: false, index: 0, code: 'MAX_LEVEL', detail: { level: 15 } });
  });

  it('any fish: the cheapest go first (Jasmine\'s price, then the fishing table\'s order); dearer fish stay', () => {
    const s = run(at(2, { egg: 6, fish_salmon: 1, fish_perch: 2, fish_mullet: 1, fish_crucian: 1 }, 310, { farming: 2, ranching: 2 }), [UP]);
    const cheap = Object.keys(rules.fishing!.fish).sort((a, b) => rules.economy.sell_prices[a] - rules.economy.sell_prices[b]);
    expect(cheap.slice(0, 2).every(f => ['fish_crucian', 'fish_mullet', 'fish_carp'].includes(f))).toBe(true);
    expect(s.level).toBe(3);
    expect(['fish_salmon', 'fish_perch', 'fish_mullet', 'fish_crucian'].reduce((n, f) => n + (s.bag[f] ?? 0), 0)).toBe(2);
    expect(s.bag.fish_salmon).toBe(1);
  });

  it('wells (SEN-C-776 R23, R24): as many as Timber and Stone allow from Lv1, each 2 Timber and 4 Stone; the cottage stays one', () => {
    const five = run(at(1, { wood: 10, stone: 20 }), [wellAt(30), wellAt(32), wellAt(34), wellAt(36), wellAt(38)]);
    expect(five.buildings.filter(b => b.type === 'well')).toHaveLength(5);
    expect(applyFarmCommands(rules, five, [wellAt(40)], T0)).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'wood', have: 0, need: 2 } });
    // Upgrading does not give one: the next is paid like the others.
    const lv2 = enough(2);
    const one = run({ ...lv2, bag: { ...lv2.bag, wood: 2, stone: 4 } }, [wellAt(30)]);
    expect(one.bag.wood).toBeUndefined();
    expect(applyFarmCommands(rules, one, [UP, wellAt(32)], T0)).toMatchObject({ ok: false, index: 1, code: 'NOT_ENOUGH' });
    // The cottage stays one at every level.
    expect(applyFarmCommands(rules, at(5), [{ type: 'place_house', x: 1, y: 20 }, { type: 'place_house', x: 6, y: 20 }], T0))
      .toMatchObject({ ok: false, index: 1, code: 'HOUSE_PLACED' });
  });

  it('parses upgrade_farm without fields; refuses malformed farm levels at load time', () => {
    expect(parseFarmCommands([{ type: 'upgrade_farm', level: 9, coins: 0 }])).toEqual([{ type: 'upgrade_farm' }]);
    const bad = (farm_levels: unknown) => () => parseParcelRules({ ...structuredClone(rules), farm_levels });
    const lv2 = rules.farm_levels[0];
    expect(parseParcelRules({ ...structuredClone(rules), farm_levels: undefined }).farm_levels).toEqual([]);   // only Lv1
    expect(bad({})).toThrow();
    expect(bad([{ ...lv2, level: 3 }])).toThrow();                                   // not from Lv2
    expect(bad([lv2, lv2])).toThrow();                                               // not one level each
    expect(bad([{ ...lv2, coins: -1 }])).toThrow();
    expect(bad([{ ...lv2, items: { wood: 0 } }])).toThrow();
    expect(bad([{ ...lv2, items: undefined }])).toThrow();
    expect(bad([{ ...lv2, items: { '@fish': 0 } }])).toThrow();
    expect(bad([{ ...lv2, items: { '@fishes': 1 } }])).toThrow();
    expect(bad([{ ...lv2, skills: { baking: 2 } }])).toThrow();                     // not a skill
    expect(bad([{ ...lv2, skills: { farming: 0 } }])).toThrow();
    expect(bad([{ ...lv2, skills: [] }])).toThrow();
    expect(bad([{ ...lv2, gift: { 'Well!': 1 } }])).toThrow();
    expect(bad([{ ...lv2, buildings: { castle: 2 } }])).toThrow();                   // not a building type
    expect(bad([{ ...lv2, buildings: { well: 0 } }])).toThrow();                     // below the base limit
    expect(bad([{ ...lv2, buildings: { well: 3 } }, { ...rules.farm_levels[1], buildings: { well: 2 } }])).toThrow();   // goes down
    expect(() => parseParcelRules({ ...structuredClone(rules), fishing: undefined })).toThrow(/@fish/);   // any fish needs fishing
  });

  /**
   * 客户端和服务端同一套等级规则：tests/dynamic_farm/fixtures/level_cases.json（server/tools/gen_level_cases.ts 生成）的每个用例在这里按服务端跑，
   * 在 tests/dynamic_farm/test_parcel_farming.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
   */
  describe('the client runs the same level cases (shared fixture)', () => {
    const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'level_cases.json'), 'utf8'));
    it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(20));
    for (const c of shared.cases) {
      it(c.name, () => {
        const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: shared.parcel_id });
        expect(r.ok ? { ok: true, level: r.state.level, coins: r.state.coins, bag: r.state.bag, buildings: r.state.buildings.map(b => b.type),
          energy: r.state.energy } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      });
    }
  });
});

/**
 * C-228（0.4.7 蓝图册）：左下角不再按规则表顺序只给一种建筑，包里有的蓝图想先盖哪个就盖哪个，四个朝向都行。
 * 服务端本来就不看顺序；这里把“任意顺序都能盖”和三种拒绝（没有蓝图、占地冲突、材料不够）时存档一点不变钉住。
 */
describe('blueprint book: any blueprint in any order (C-228)', () => {
  const at = (building: string, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building, x, y, rotation });
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);
  /**
   * 首次进入后，5 级，牛棚、羊圈的蓝图领过（SEN-C-776：小屋、井、鸡舍的开局就有），金币、木材、石头正好够五种各盖一座，
   * 开垦区扩满（五种合计 143 格，地不是这里要测的）。
   */
  const stocked = (): ParcelFarmState => {
    const s = welcomed();
    s.level = 5;
    s.land_steps = 7;
    s.coins = 1800;
    s.blueprints_claimed = { barn: T0, sheep_pen: T0 };
    s.bag = { ...s.bag, wood: 45, stone: 33 };
    return s;
  };
  /** 各建筑互不相压的位置（牛棚 11×6、羊圈 6×6、鸡场 7×5、小屋 3×3、井 1×1）。 */
  const SPOTS: Record<string, [number, number]> = { barn: [20, 20], sheep_pen: [40, 20], coop: [20, 40], cottage: [40, 40], well: [50, 50] };
  const orders = [
    ['sheep_pen', 'well', 'barn', 'coop', 'cottage'],
    ['well', 'barn', 'cottage', 'sheep_pen', 'coop'],
    ['coop', 'cottage', 'well', 'sheep_pen', 'barn'],
  ];

  for (const order of orders) {
    it(`places ${order.join(' → ')}: each takes its own coins and materials, keeps its blueprint (SEN-C-776), none waits for another`, () => {
      let s = stocked();
      order.forEach((type, i) => {
        const before = structuredClone(s);
        s = run(s, [at(type, ...SPOTS[type], i % 4)]);
        const rule = rules.buildings[type];
        expect(s.blueprints_claimed).toEqual(before.blueprints_claimed);
        expect(s.coins).toBe(before.coins - (rule.coins ?? 0));
        for (const [item, need] of Object.entries(rule.materials ?? {})) expect(s.bag[item] ?? 0).toBe((before.bag[item] ?? 0) - need);
        expect(s.buildings.at(-1)).toMatchObject({ type, x: SPOTS[type][0], y: SPOTS[type][1], rotation: i % 4 });
      });
      expect(s.buildings.map(b => b.type)).toEqual(order);
      expect(s.house).toMatchObject({ x: SPOTS.cottage[0], y: SPOTS.cottage[1] });
      expect([s.bag.wood ?? 0, s.bag.stone ?? 0, s.coins]).toEqual([0, 0, 0]);
    });
  }

  it('a barn before the cottage and the well: the farm without a home still feeds and its other blueprints still wait', () => {
    const s = run(stocked(), [at('barn', 20, 20, 3)]);
    expect(s.house).toBeNull();
    for (const type of ['cottage', 'well', 'coop', 'sheep_pen'])
      expect(run(s, [at(type, ...SPOTS[type])]).buildings.map(b => b.type)).toEqual(['barn', type]);
  });

  /** 拒绝时：整批不生效、给出原因，传进去的存档一点没变。 */
  const refusedUnchanged = (farm: ParcelFarmState, commands: FarmCommand[], expected: Record<string, unknown>) => {
    const frozen = structuredClone(farm);
    expect(tryIt(farm, commands)).toMatchObject({ ok: false, ...expected });
    expect(farm).toEqual(frozen);
  };

  it('without the blueprint nothing is built and the save does not change, whichever type comes first', () => {
    // SEN-C-776: only the barn and the pen are claimed; the cottage, well and coop come from the start.
    for (const type of ['barn', 'sheep_pen']) {
      const s = stocked();
      delete s.blueprints_claimed[type];
      refusedUnchanged(s, [at(type, ...SPOTS[type])], { index: 0, code: 'NO_BLUEPRINT', detail: { item: rules.buildings[type].blueprint } });
    }
    // A later command in the batch refused: the earlier building is not kept either.
    const s = stocked();
    delete s.blueprints_claimed.barn;
    refusedUnchanged(s, [at('well', ...SPOTS.well), at('barn', ...SPOTS.barn)], { index: 1, code: 'NO_BLUEPRINT' });
  });

  it('on another building, tilled soil or a crop nothing is built and the save does not change', () => {
    const withPen = run(stocked(), [at('sheep_pen', 40, 20)]);
    refusedUnchanged(withPen, [at('cottage', 42, 22)], { code: 'BUILDING_OVERLAP' });
    refusedUnchanged(withPen, [at('barn', 36, 18, 1)], { code: 'BUILDING_OVERLAP' });
    const tilled = run(stocked(), [{ type: 'till', cell: '51,50' }]);
    refusedUnchanged(tilled, [at('cottage', 50, 49)], { code: 'CELL_OCCUPIED', detail: { cells: ['51,50'] } });
    refusedUnchanged(tilled, [at('well', 51, 50)], { code: 'CELL_OCCUPIED' });
    // The barn's missing 2×2 corner (C-202; unturned it is cells 20–21 × 24–25) is free: the well stands there, the
    // barn's real cells refuse it.
    const barn = run(stocked(), [at('barn', 20, 20)]);
    expect(tryIt(barn, [at('well', 20, 25)]).ok).toBe(true);
    refusedUnchanged(barn, [at('well', 22, 20)], { code: 'BUILDING_OVERLAP' });
  });

  it('short of Timber, Stone or coins nothing is built, the blueprint stays and the save does not change', () => {
    for (const type of ['barn', 'sheep_pen']) {
      for (const item of ['wood', 'stone']) {
        const s = stocked();
        const need = rules.buildings[type].materials![item];
        s.bag[item] = need - 1;
        refusedUnchanged(s, [at(type, ...SPOTS[type])], { code: 'NOT_ENOUGH', detail: { item, have: need - 1, need } });
      }
      const need = rules.buildings[type].coins!;
      refusedUnchanged({ ...stocked(), coins: need - 1 }, [at(type, ...SPOTS[type])], { code: 'NOT_ENOUGH_COINS', detail: { coins: need - 1, need } });
    }
  });
});

/**
 * C-231（0.4.7）：新作物和玉米喂牛。数值照 SEN-C-223 报告第 2、3 节（attachment-2132，所有者 SEN-Q-342 采纳）：
 * 小麦、土豆 1 级，卷心菜、玉米 2 级，南瓜 4 级起 Jasmine 卖种子；照胡萝卜种、浇、收、卖。牛喂 5 根玉米，不再吃胡萝卜；
 * 已有牛棚的老存档 0.4.7 第一次进农场送 10 根玉米。
 */
describe('0.4.7 crops and corn for the cows (C-231)', () => {
  /** 报告第 2 节的表：种子价、售价、产量、播种体力、生长秒数（P0 小时 × 5 秒）、几级起卖（SEN-C-775：种植几级，C-748 最终版第 6 节）。 */
  const TABLE = [
    { crop: 'crop_carrot', seed: 'seed_carrot', buy: 9, sell: 12, yield: 1, energy: 3, grow: 60, level: 1 },
    { crop: 'crop_wheat', seed: 'seed_wheat', buy: 4, sell: 3, yield: 2, energy: 2, grow: 40, level: 1 },
    { crop: 'crop_potato', seed: 'seed_potato', buy: 9, sell: 6, yield: 2, energy: 3, grow: 50, level: 1 },
    { crop: 'crop_cabbage', seed: 'seed_cabbage', buy: 10, sell: 13, yield: 1, energy: 3, grow: 60, level: 2 },
    { crop: 'crop_corn', seed: 'seed_corn', buy: 11, sell: 5, yield: 3, energy: 4, grow: 80, level: 2 },
    { crop: 'crop_pumpkin', seed: 'seed_pumpkin', buy: 17, sell: 22, yield: 1, energy: 4, grow: 100, level: 5 },
    // C-309（0.4.8）：SEN-C-306 §4.1 的高级作物（所有者 SEN-Q-468），种子价、售价、产量、体力照 P0，生长 = P0 小时 × 5 秒。
    { crop: 'crop_pineapple', seed: 'seed_pineapple', buy: 20, sell: 25, yield: 1, energy: 4, grow: 120, level: 6 },
    { crop: 'crop_sweet_potato', seed: 'seed_sweet_potato', buy: 15, sell: 10, yield: 2, energy: 4, grow: 80, level: 6 },
    { crop: 'crop_strawberry', seed: 'seed_strawberry', buy: 17, sell: 8, yield: 3, energy: 6, grow: 100, level: 8 },
    { crop: 'crop_melon', seed: 'seed_melon', buy: 20, sell: 27, yield: 1, energy: 6, grow: 120, level: 10 },
  ];
  const tryAt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);
  /** 首次进入、领过补发、井盖在 WELL_AT、开垦了 1,1 的农场，种植 level 级（SEN-C-775：种子按种植等级卖），有 coins 金币。 */
  const farmAt = (level: number, coins = 100): ParcelFarmState => {
    const s = watered(run(welcomed(), [{ type: 'till', cell: '1,1' }]), []);
    return { ...s, coins, skills: { xp: { farming: level > 1 ? rules.skills!.list.farming.xp[level - 2] : 0 }, firsts: [] } };
  };

  for (const row of TABLE) {
    it(`${row.crop}: seeds ${row.buy} from Farming ${row.level}, sowing ${row.energy} Energy, ripe ${row.grow} s after watering, ${row.yield} a harvest, sold ${row.sell}`, () => {
      expect(rules.crops[row.crop]).toMatchObject({ seed: row.seed, grow_seconds: row.grow, yield: row.yield, energy: row.energy });
      expect(rules.economy.buy_prices[row.seed]).toBe(row.buy);
      expect(rules.economy.sell_prices[row.crop]).toBe(row.sell);
      let s = farmAt(row.level);
      const before = s.energy?.value ?? maxEnergy(rules, s);
      const seeds = s.bag[row.seed] ?? 0;   // the welcome gift's 3 carrot seeds
      s = run(s, [{ type: 'buy', item: row.seed, count: 1 }, { type: 'sow', cell: '1,1', crop: row.crop }]);
      expect(s.coins).toBe(100 - row.buy);
      expect(s.energy!.value).toBe(before - row.energy);
      expect(s.bag[row.seed] ?? 0).toBe(seeds);
      expect(s.crops['1,1']).toEqual({ crop: row.crop, planted_at: T0, ripe_at: NEVER, watered_at: null });
      s = watered(s, ['1,1'], T0 + 1000);
      expect(s.crops['1,1']).toMatchObject({ watered_at: T0 + 1000, ripe_at: T0 + 1000 + row.grow * 1000 });
      expect(tryAt(s, [{ type: 'harvest', cell: '1,1' }], T0 + 999 + row.grow * 1000)).toMatchObject({ ok: false, code: 'NOT_RIPE' });
      s = run(s, [{ type: 'harvest', cell: '1,1' }], T0 + 1000 + row.grow * 1000);
      expect(s.bag[row.crop]).toBe(row.yield);
      expect(s.crops['1,1']).toBeUndefined();
      expect(s.tilled).toContain('1,1');
      s = run(s, [{ type: 'sell', item: row.crop, count: row.yield }], T0 + 1000 + row.grow * 1000);
      expect(s.coins).toBe(100 - row.buy + row.sell * row.yield);
    });
  }

  it('below a crop\'s Farming level Jasmine does not sell its seeds (SEN-C-775: SKILL_LOW), coins and bag unchanged; at the level she does', () => {
    for (const row of TABLE.filter(r => r.level > 1)) {
      const low = farmAt(row.level - 1);
      const frozen = structuredClone(low);
      expect(tryAt(low, [{ type: 'buy', item: row.seed, count: 1 }])).toEqual({ ok: false, index: 0, code: 'SKILL_LOW',
        detail: { skill: 'farming', level: row.level - 1, need: row.level } });
      expect(low).toEqual(frozen);
      // A batch with an allowed purchase first changes nothing either.
      expect(tryAt(low, [{ type: 'buy', item: 'seed_wheat', count: 1 }, { type: 'buy', item: row.seed, count: 1 }])).toMatchObject({ ok: false, index: 1 });
      expect(run(farmAt(row.level), [{ type: 'buy', item: row.seed, count: 2 }]).bag[row.seed]).toBe(2);
      expect(run(farmAt(10), [{ type: 'buy', item: row.seed, count: 1 }]).bag[row.seed]).toBe(1);
    }
    // An older save without skills reads as Farming 1: wheat and potato yes, cabbage no.
    const legacy = { v: 1, house: null, cleared: [], tilled: [], crops: {}, bag: {}, welcomed_at: T0, coins: 50 } as unknown as ParcelFarmState;
    expect(run(legacy, [{ type: 'buy', item: 'seed_wheat', count: 1 }, { type: 'buy', item: 'seed_potato', count: 1 }]).bag).toEqual({ seed_wheat: 1, seed_potato: 1 });
    expect(tryAt(legacy, [{ type: 'buy', item: 'seed_cabbage', count: 1 }])).toMatchObject({ code: 'SKILL_LOW', detail: { skill: 'farming', level: 1, need: 2 } });
    // The level only gates buying: a seed already in the bag sows at any level.
    const pumpkin = farmAt(1);
    pumpkin.bag.seed_pumpkin = 1;
    expect(run(pumpkin, [{ type: 'sow', cell: '1,1', crop: 'crop_pumpkin' }]).crops['1,1']).toMatchObject({ crop: 'crop_pumpkin' });
  });

  it('refuses a malformed crop level or barn grant at load time', () => {
    const crop = (min_level: unknown) => () => parseParcelRules(structuredClone({ ...rules, crops: { ...rules.crops, crop_corn: { ...rules.crops.crop_corn, min_level } } }));
    for (const ok of [1, 2, 99]) expect(crop(ok)).not.toThrow();
    for (const bad of [0, 100, 1.5, '2', null]) expect(crop(bad)).toThrow();
    const grantOf = (building_grants: unknown) => () => parseParcelRules(structuredClone({ ...rules, building_grants }));
    expect(grantOf(undefined)).not.toThrow();
    expect(grantOf({ x: { building: 'coop', items: { egg: 1 } } })).not.toThrow();
    for (const bad of [[], 'barn', { x: { building: 'tower', items: { crop_corn: 1 } } }, { x: { building: 'barn', items: {} } },
      { x: { building: 'barn', items: { crop_corn: 0 } } }, { x: { building: 'barn', items: { crop_corn: 1000 } } }, { x: { building: 'barn' } },
      { watering: { building: 'barn', items: { crop_corn: 1 } } }, { 'Bad Id': { building: 'barn', items: { crop_corn: 1 } } }])
      expect(grantOf(bad)).toThrow();
  });

  /** 0.4.6 的老存档：小屋、井、牛棚（id 3），领过补发（watering），手里 4 根胡萝卜；一头牛喂过、奶还没下。 */
  const barnSave = (): ParcelFarmState => {
    const s = watered(run(welcomed(), [{ type: 'place_house', x: 2, y: 2 }]), []);
    const barn = { id: 3, type: 'barn', model: 'cow_barn', x: 10, y: 10, width: 11, depth: 6, rotation: 0, built_at: T0 - DAY, animals: ['cow', 'cow'],
      cutouts: [[0, 0, 2, 2]] as Cutout[] };
    return { ...s, level: 3, coins: 40, blueprints_claimed: { barn: T0 - DAY }, buildings: [...s.buildings, barn], bag: { ...s.bag, crop_carrot: 4 },
      drops: [{ id: 1, item: 'milk', amount: 1, building: 3, animal: 0, spot: 2, ready_at: T0 + 600_000 }], drop_seq: 1, grants: { watering: T0 - DAY } };
  };
  const DAY = 86_400_000;

  it('a 0.4.6 save with a barn gets 10 corn on its first 0.4.7 entry, once; the rest of the save is as it was', () => {
    const old = barnSave();
    const frozen = structuredClone(old);
    const topped = grant(rules, old, T0)!;
    expect(topped.gift).toEqual({ crop_corn: 10 });
    expect(topped.state).toEqual({ ...withEconomy(old), bag: { ...old.bag, crop_corn: 10 }, grants: { watering: T0 - DAY, barn_corn: T0 } });
    expect(old).toEqual(frozen);
    expect(grant(rules, topped.state, T0 + 1)).toBeNull();
    // The milk fed with carrots under 0.4.6 comes as due; the next feeding takes 5 of the corn, the carrots stay for the hens and selling.
    expect(tryAt(topped.state, [{ type: 'pick_up', drop: 1 }], T0 + 599_999)).toMatchObject({ code: 'NOT_READY', detail: { ready_at: T0 + 600_000 } });
    const s = run(topped.state, [{ type: 'pick_up', drop: 1 }, { type: 'feed', building: 3 }], T0 + 600_000);
    expect(s.bag).toMatchObject({ milk: 1, crop_carrot: 4, crop_corn: 5 });
    // Sowing and selling the old carrots goes on as before.
    expect(run(s, [{ type: 'sell', item: 'crop_carrot', count: 4 }], T0 + 600_000).coins).toBe(40 + 48);
  });

  it('the barn\'s blueprint claimed but not placed (or taken down by C-209) counts as a barn; no barn: noted, nothing given, nor once one is built', () => {
    // SEN-C-776: the blueprint is kept in blueprints_claimed (barnSave's), not as a bag item.
    const unplaced = { ...barnSave(), buildings: barnSave().buildings.filter(b => b.type !== 'barn'), drops: [] };
    expect(grant(rules, unplaced, T0)!.gift).toEqual({ crop_corn: 10 });
    const none = { ...barnSave(), buildings: barnSave().buildings.filter(b => b.type !== 'barn'), drops: [], blueprints_claimed: {} };
    const noted = grant(rules, none, T0)!;
    expect(noted.gift).toEqual({});
    expect(noted.state.bag).toEqual(none.bag);
    expect(noted.state.grants).toEqual({ watering: T0 - DAY, barn_corn: T0 });
    const built = run({ ...noted.state, level: 3, coins: 600, bag: { ...noted.state.bag, wood: 20, stone: 10 } },
      [{ type: 'claim_blueprint', blueprint: 'barn' }, { type: 'place_building', building: 'barn', x: 10, y: 10, rotation: 0 }]);
    expect(grant(rules, built, T0 + DAY)).toBeNull();
    // A new player: noted on the first entry with the pail, so a barn built later brings no corn.
    const first = grant(rules, welcomed(), T0)!;
    expect(first.gift).toEqual({ pail: 1 });
    expect(first.state.grants).toEqual({ watering: T0, barn_corn: T0 });
  });

  it('an older save with carrots in the ground and in the bag reads and plays on unchanged', () => {
    const old = { v: 1, house: null, cleared: [], tilled: ['1,1', '2,1'], bag: { hoe_starter: 1, crop_carrot: 2, seed_carrot: 1 }, welcomed_at: T0 - DAY,
      crops: { '1,1': { crop: 'crop_carrot', planted_at: T0 - DAY, ripe_at: T0 - DAY + 60_000, watered_at: T0 - DAY } }, coins: 12, level: 1 } as unknown as ParcelFarmState;
    const frozen = structuredClone(old);
    const reread = withEconomy(JSON.parse(JSON.stringify(old)));
    expect(reread).toEqual(withEconomy(frozen));
    const s = run(old, [{ type: 'harvest', cell: '1,1' }, { type: 'sow', cell: '2,1', crop: 'crop_carrot' }, { type: 'sell', item: 'crop_carrot', count: 3 }]);
    expect(s).toMatchObject({ coins: 48, bag: { hoe_starter: 1 } });
    expect(old).toEqual(frozen);
  });

  it('a rebase gives back a seed of each crop in the ground, the new crops too', () => {
    let s = run(farmAt(5), [{ type: 'till', cell: '2,1' }, { type: 'till', cell: '3,1' }, { type: 'buy', item: 'seed_pumpkin', count: 1 },
      { type: 'buy', item: 'seed_wheat', count: 1 }, { type: 'sow', cell: '1,1', crop: 'crop_pumpkin' }, { type: 'sow', cell: '2,1', crop: 'crop_wheat' }]);
    s = rebaseFarm(rules, s, T0 + 1000);
    expect(s.crops).toEqual({});
    expect(s.bag).toMatchObject({ seed_pumpkin: 1, seed_wheat: 1 });
  });
});

/**
 * C-231：客户端和服务端同一套 0.4.7 作物规则。tests/dynamic_farm/fixtures/crop_cases.json（tools/dev/dynamic_farm/crop_cases.ts 生成）
 * 的每个用例在这里按服务端跑，在 tests/dynamic_farm/test_crops.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-231 the client runs the same crop cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'crop_cases.json'), 'utf8'));
  it('has the cases', () => {
    expect(shared.cases.length).toBeGreaterThanOrEqual(20);
    expect(shared.grants.length).toBeGreaterThanOrEqual(5);
  });
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, crops: r.state.crops, bag: r.state.bag, coins: r.state.coins, energy: r.state.energy, pail_water: r.state.pail_water,
        drops: r.state.drops } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
  for (const g of shared.grants) {
    it(`grant: ${g.name}`, () => {
      const r = grant(rules, g.farm, g.now);
      expect(r ? { gift: r.gift, bag: r.state.bag, grants: r.state.grants } : null).toEqual(g.expect);
    });
  }
});

/**
 * C-229（0.4.7 已盖建筑的移动，设计稿 SEN-C-227 D-555 README §5，所有者 SEN-Q-344 D1–D3）：
 * move_building 挪位置和朝向，占地校验同 place_building（不算它自己原来的格），动物、掉落物、计时都跟着建筑。
 * SEN-C-776（所有者 SEN-Q-1245：“不能收起”“拆掉退1/5 原价和材料”）：拆掉退再盖回来的价的 1/5（四舍五入），蓝图一直留着。
 * SEN-C-800（编辑模式，设计稿 SEN-C-783 第 3 版，所有者 SEN-Q-1264、SEN-Q-1254 A）：store_building 下线，Save 一条 save_layout
 * 发这块地全部改动，按最终布局整体判；正在产的那份没了、照样能拆；小屋不能拆。SEN-C-816：棚里有动物也能拆，动物进背包。
 */
describe('moving and demolishing a building (C-229, SEN-C-776, SEN-C-800)', () => {
  const at = (building: string, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building, x, y, rotation });
  const move = (building: number, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'move_building', building, x, y, rotation });
  const layout = (moves: [number, number, number, number?][], demolish: number[] = []): FarmCommand =>
    ({ type: 'save_layout', moves: moves.map(([building, x, y, rotation]) => ({ building, x, y, rotation: rotation ?? 0 })), demolish });
  const demolish = (...ids: number[]): FarmCommand => layout([], ids);
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);
  const MIN = 60_000;
  /** 8 级、养殖 8 级，小屋、鸡场、牛棚、羊圈、井都盖好（id 1–5，金币木石正好用完），开垦区扩满，包里有饲料。 */
  const yard = (): ParcelFarmState => {
    const s = welcomed();
    s.level = 8;
    s.land_steps = 7;
    s.coins = 1800;
    s.blueprints_claimed = { barn: T0, sheep_pen: T0 };
    s.skills = { xp: { ranching: rules.skills!.list.ranching.xp[6] }, firsts: [] };
    s.bag = { ...s.bag, wood: 45, stone: 33, crop_carrot: 10, crop_corn: 10, wild_herb: 9 };
    // SEN-C-816: every house goes down empty; the Lv2 gift hen (in the bag) is placed, then two hens bought at Scott's (SEN-C-600);
    // SEN-C-775: the barn and the pen get their first cow and sheep bought.
    s.bag_animals = { coop: ['hen_white'] };
    const built = run(s, [at('cottage', 40, 40), at('coop', 20, 40), at('barn', 20, 20), at('sheep_pen', 40, 20), at('well', 50, 50),
      { type: 'place_animal', building: 2 }]);
    return buyAnimals(buyAnimals(buyAnimals(built, 2, 2), 3, 1), 4, 1);
  };
  const ID = { cottage: 1, coop: 2, barn: 3, sheep_pen: 4, well: 5 };
  const refusedUnchanged = (farm: ParcelFarmState, commands: FarmCommand[], expected: Record<string, unknown>, now = T0) => {
    const frozen = structuredClone(farm);
    expect(tryIt(farm, commands, now)).toMatchObject({ ok: false, ...expected });
    expect(farm).toEqual(frozen);
  };

  it('parses only well-formed commands; store_building is gone (SEN-C-800)', () => {
    expect(parseFarmCommands([move(3, 1, 2, 3), layout([[3, 1, 2, 3], [4, 5, 6]], [5])])).toEqual([move(3, 1, 2, 3),
      { type: 'save_layout', moves: [{ building: 3, x: 1, y: 2, rotation: 3 }, { building: 4, x: 5, y: 6, rotation: 0 }], demolish: [5] }]);
    // Only the fields it knows are kept.
    expect(parseFarmCommands([{ type: 'save_layout', moves: [{ building: 2, x: 1, y: 1, rotation: 0, parcel: 'p-other' }], demolish: [], parcel: 'p' }]))
      .toEqual([layout([[2, 1, 1, 0]])]);
    const many = Array.from({ length: 65 }, (_, i) => i + 1);
    for (const bad of [{ type: 'move_building', building: 0, x: 1, y: 1, rotation: 0 }, { type: 'move_building', building: 1, x: -1, y: 1, rotation: 0 },
      { type: 'move_building', building: 1, x: 1, y: 1, rotation: 4 }, { type: 'move_building', building: 1, x: 1, y: 1 },
      { type: 'move_building', building: '1', x: 1, y: 1, rotation: 0 }, { type: 'store_building', building: 1 },
      { type: 'save_layout', moves: [], demolish: [] }, { type: 'save_layout', moves: [] }, { type: 'save_layout', demolish: [1] },
      { type: 'save_layout', moves: [{ building: 1, x: 1, y: 1 }], demolish: [] }, { type: 'save_layout', moves: [{ building: 1, x: 1024, y: 1, rotation: 0 }], demolish: [] },
      { type: 'save_layout', moves: [null], demolish: [] }, { type: 'save_layout', moves: [], demolish: [0] }, { type: 'save_layout', moves: [], demolish: [1.5] },
      { type: 'save_layout', moves: [], demolish: [2 ** 31] }, { type: 'save_layout', moves: [], demolish: [2, 2] },
      { type: 'save_layout', moves: [{ building: 2, x: 1, y: 1, rotation: 0 }], demolish: [2] },
      { type: 'save_layout', moves: [{ building: 2, x: 1, y: 1, rotation: 0 }, { building: 2, x: 5, y: 1, rotation: 0 }], demolish: [] },
      { type: 'save_layout', moves: [], demolish: many }])
      expect(parseFarmCommands([bad])).toBeNull();
  });

  it('moves and turns any building, the cottage too; its own old cells do not count; nothing is spent', () => {
    const s = yard();
    for (const commands of [[move(ID.coop, 21, 41, 1), move(ID.cottage, 41, 40, 3), move(ID.well, 60, 60, 2)],
      [layout([[ID.coop, 21, 41, 1], [ID.cottage, 41, 40, 3], [ID.well, 60, 60, 2]])]]) {
      const moved = run(s, commands);
      expect(moved.buildings.find(b => b.id === ID.coop)).toMatchObject({ type: 'coop', x: 21, y: 41, rotation: 1, width: 7, depth: 5, built_at: T0,
        animals: ['hen_white', 'hen_brown', 'hen_white'] });
      expect(moved.house).toMatchObject({ x: 41, y: 40, rotation: 3 });
      expect(moved.buildings.map(b => b.id)).toEqual([1, 2, 3, 4, 5]);
      expect(moved.bag).toEqual(s.bag);
      expect(moved.coins).toBe(s.coins);
      expect(moved.energy).toEqual(s.energy);
    }
    // The barn keeps its cutout (C-202) where it goes.
    const barn = run(s, [layout([[ID.barn, 22, 22, 2]])]).buildings.find(b => b.id === ID.barn)!;
    expect(barn).toMatchObject({ x: 22, y: 22, rotation: 2, cutouts: [[0, 0, 2, 2]] });
  });

  it('judges the final layout as a whole: two buildings swap places, one moves into another\'s old or demolished spot (SEN-C-800)', () => {
    const s = yard();
    // The cottage (3×3 at 40,40) and the well (1×1 at 50,50) swap: one by one the cottage would land on the well.
    refusedUnchanged(s, [move(ID.cottage, 49, 49)], { code: 'BUILDING_OVERLAP', detail: { cells: ['50,50'] } });
    const swapped = run(s, [layout([[ID.cottage, 49, 49], [ID.well, 41, 41]])]);
    expect(swapped.buildings.find(b => b.id === ID.cottage)).toMatchObject({ x: 49, y: 49 });
    expect(swapped.buildings.find(b => b.id === ID.well)).toMatchObject({ x: 41, y: 41 });
    expect(swapped.house).toMatchObject({ x: 49, y: 49 });
    // The well goes where the demolished coop stood, in the same Save.
    const over = run(s, [layout([[ID.well, 22, 42]], [ID.coop])]);
    expect(over.buildings.map(b => b.id)).toEqual([1, 3, 4, 5]);
    expect(over.buildings.find(b => b.id === ID.well)).toMatchObject({ x: 22, y: 42 });
  });

  it('a final layout with any building on another, tilled soil, a crop or off the grid is refused whole, naming that building', () => {
    const s = run(yard(), [{ type: 'till', cell: '60,60' }]);
    refusedUnchanged(s, [layout([[ID.well, 41, 41]])], { index: 0, code: 'BUILDING_OVERLAP', detail: { cells: ['41,41'], building: ID.well } });
    refusedUnchanged(s, [layout([[ID.cottage, 58, 58]])], { code: 'CELL_OCCUPIED', detail: { cells: ['60,60'], building: ID.cottage } });
    refusedUnchanged(s, [layout([[ID.coop, 1020, 10]])], { code: 'OUT_OF_BOUNDS', detail: { building: ID.coop } });
    refusedUnchanged(s, [layout([[99, 70, 70]])], { code: 'NO_BUILDING', detail: { building: 99 } });
    refusedUnchanged(s, [layout([], [98])], { code: 'NO_BUILDING', detail: { building: 98 } });
    // Two moved onto each other; a good move and a demolish in the same Save are not kept either.
    refusedUnchanged(s, [layout([[ID.well, 70, 70], [ID.cottage, 69, 69]])], { code: 'BUILDING_OVERLAP' });
    refusedUnchanged(s, [layout([[ID.well, 70, 70], [ID.cottage, 19, 19]], [ID.coop])], { index: 0, code: 'BUILDING_OVERLAP',
      detail: { building: ID.cottage } });
    // The old command still checks one by one: an earlier move in the batch is not kept when a later one is refused.
    refusedUnchanged(s, [move(ID.well, 70, 70), move(ID.cottage, 19, 19)], { index: 1, code: 'BUILDING_OVERLAP' });
  });

  it('animals, drops on the ground and drops on their way go with the building; the timer runs on; they are picked up there', () => {
    const fed = run(yard(), [{ type: 'feed', building: ID.coop }, { type: 'feed', building: ID.sheep_pen }]);
    const laid = run(fed, [{ type: 'feed', building: ID.coop }], T0 + 3 * MIN);
    const moved = run(laid, [layout([[ID.coop, 60, 30, 2], [ID.sheep_pen, 70, 40, 1]])], T0 + 3 * MIN);
    expect(moved.drops).toEqual(laid.drops);
    expect(moved.drop_seq).toBe(laid.drop_seq);
    expect(moved.buildings.find(b => b.id === ID.sheep_pen)!.animals).toEqual(laid.buildings.find(b => b.id === ID.sheep_pen)!.animals);
    const egg = moved.drops.find(d => d.building === ID.coop && d.ready_at <= T0 + 3 * MIN)!;
    const picked = run(moved, [{ type: 'pick_up', drop: egg.id }], T0 + 3 * MIN);
    expect(picked.bag.egg).toBe(1);
    const wool = moved.drops.find(d => d.building === ID.sheep_pen)!;
    expect(tryIt(moved, [{ type: 'pick_up', drop: wool.id }], T0 + 239 * MIN)).toMatchObject({ ok: false, code: 'NOT_READY', detail: { ready_at: T0 + 240 * MIN } });
    expect(run(moved, [{ type: 'pick_up', drop: wool.id }], T0 + 240 * MIN).bag.wool).toBe(1);
  });

  it('demolishing gives back a fifth of what building it again costs (SEN-C-776); the blueprint stays; the animals go into the bag (SEN-C-816)', () => {
    const s = yard();
    const gone = run(s, [demolish(ID.barn, ID.sheep_pen, ID.coop, ID.well)]);
    expect(gone.buildings.map(b => b.type)).toEqual(['cottage']);
    // A fifth, .5 up: barn 120 coins, 4 Timber, 2 Stone; pen 240, 3, 3; coop 2 Timber, 1 Stone; well 1 Stone.
    expect(gone.coins - s.coins).toBe(120 + 240);
    expect((gone.bag.wood ?? 0) - (s.bag.wood ?? 0)).toBe(4 + 3 + 2);
    expect((gone.bag.stone ?? 0) - (s.bag.stone ?? 0)).toBe(2 + 3 + 1 + 1);
    expect(gone.blueprints_claimed).toEqual(s.blueprints_claimed);
    expect(gone.house).toEqual(s.house);
    // SEN-C-816 (SEN-Q-1254 A): every animal of the houses taken down is in the bag, the pen's one sheep too.
    expect(gone.bag_animals).toEqual(Object.fromEntries(s.buildings.filter(b => b.animals?.length).map(b => [b.type, b.animals])));
    expect(gone.stored_animals).toBeUndefined();
    // Again, anywhere, at the full price: the new houses go down empty (no animal for building, SEN-C-816), the animals stay in
    // the bag until placed.
    const again = run({ ...gone, coins: 1800, bag: { ...gone.bag, wood: 45, stone: 33 } },
      [at('barn', 60, 20, 1), at('sheep_pen', 80, 20), at('coop', 60, 40), at('well', 20, 60)]);
    expect(again.buildings.find(b => b.type === 'sheep_pen')!.animals).toEqual([]);
    expect(again.buildings.find(b => b.type === 'coop')!.animals).toEqual([]);
    expect(again.bag_animals).toEqual(gone.bag_animals);
    expect(again.coins).toBe(0);
    expect([again.bag.wood, again.bag.stone]).toEqual([undefined, undefined]);
  });

  it('cannot farm coins or materials: demolish / build / move over and over only ever costs (SEN-C-776)', () => {
    let s: ParcelFarmState = { ...yard(), coins: 50_000, bag: { ...yard().bag, wood: 500, stone: 500 } };
    const worth = (f: ParcelFarmState) => [f.coins, f.bag.wood ?? 0, f.bag.stone ?? 0];
    let last = worth(s);
    for (let i = 0; i < 5; i++) {
      s = run(s, [demolish(s.buildings.find(b => b.type === 'barn')!.id)]);
      s = run(s, [at('barn', 60 + i, 20, i % 4)]);
      s = run(s, [layout([[s.buildings.find(b => b.type === 'barn')!.id, 70, 30 + i, (i + 1) % 4]])]);
      // Each round: the barn back for 600, 20, 10 against 120, 4, 2 given.
      const now = worth(s);
      expect(now).toEqual([last[0] - 480, last[1] - 16, last[2] - 8]);
      last = now;
    }
    // Demolished, it cannot be moved after.
    refusedUnchanged(s, [demolish(ID.coop), move(ID.coop, 80, 80)], { index: 1, code: 'NO_BUILDING' });
  });

  it('laid drops go into the bag; a drop still on its way is lost and does not stop it (SEN-Q-1254 A)', () => {
    const fed = run(yard(), [{ type: 'feed', building: ID.coop }, { type: 'feed', building: ID.barn }]);
    const twice = run(fed, [{ type: 'feed', building: ID.coop }], T0 + MIN);
    // T0 + 2 min: the coop's first egg laid, the second on its way; the barn's milk (2 h, SEN-C-775) on its way.
    const gone = run(twice, [demolish(ID.coop, ID.barn)], T0 + 2 * MIN);
    expect(gone.bag.egg).toBe(1);
    expect(gone.bag.milk).toBeUndefined();
    expect(gone.drops).toEqual([]);
    expect(gone.drop_seq).toBe(twice.drop_seq);
    // The feed it ate is not given back.
    expect(gone.bag.crop_carrot).toBe(twice.bag.crop_carrot);
    expect(gone.bag.crop_corn).toBe(twice.bag.crop_corn);
    // All laid by then: everything into the bag.
    const later = run(twice, [demolish(ID.coop, ID.barn)], T0 + 120 * MIN);
    expect([later.bag.egg, later.bag.milk]).toEqual([2, 1]);
    // SEN-C-816: the hens back into a new coop from the bag.
    const placed = run({ ...later, bag: { ...later.bag, wood: 8, stone: 4 } }, [at('coop', 20, 40), { type: 'place_animal', building: 6 },
      { type: 'feed', building: 6 }], T0 + 120 * MIN);
    expect(placed.drops.map(d => d.id)).toEqual([twice.drop_seq + 1]);
  });

  it('the cottage is never demolished; a house with animals is, its animals into the bag (SEN-C-816); an unknown building or type is refused', () => {
    const s = yard();
    refusedUnchanged(s, [demolish(ID.cottage)], { code: 'CANNOT_DEMOLISH', detail: { building: ID.cottage } });
    // C-800's HAS_ANIMALS is gone: three hens, and the pen's one sheep (SEN-Q-1254 A), go into the bag.
    expect(run(s, [demolish(ID.well, ID.coop)]).bag_animals).toEqual({ coop: ['hen_white', 'hen_brown', 'hen_white'] });
    expect(run(s, [demolish(ID.sheep_pen)]).bag_animals).toEqual({ sheep_pen: ['sheep'] });
    refusedUnchanged(s, [demolish(42)], { code: 'NO_BUILDING', detail: { building: 42 } });
    const odd = structuredClone(s);
    odd.buildings.push({ id: 9, type: 'silo', model: 'silo', x: 90, y: 90, width: 2, depth: 2, rotation: 0, built_at: T0 });
    refusedUnchanged(odd, [demolish(9)], { code: 'UNKNOWN_BUILDING', detail: { building: 'silo' } });
  });

  it('moving and demolishing cost no Energy, even at 0', () => {
    const s = yard();
    s.energy = { value: 0, at: T0, rested_on: null };
    const out = run(s, [move(ID.well, 70, 70), layout([[ID.cottage, 60, 60, 1]], [ID.well])]);
    expect(out.energy!.value).toBe(0);
  });

  it('a demolished well takes the watering with it: no well, no water; the pail keeps what it holds', () => {
    let s = yard();
    s.bag.pail = 1;
    s = run(s, [{ type: 'draw_water', building: ID.well }]);
    s = run(s, [demolish(ID.well)]);
    expect(s.pail_water).toBe(3);
    expect(tryIt(s, [{ type: 'draw_water', building: ID.well }])).toMatchObject({ ok: false, code: 'NO_WELL' });
  });
});

/**
 * C-229：客户端和服务端同一套移动和拆掉规则（SEN-C-800：编辑模式的 save_layout）。tests/dynamic_farm/fixtures/arrange_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_building_arrange.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-229 the client runs the same move and demolish cases (shared fixture, SEN-C-776)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'arrange_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(12));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      // SEN-C-776: demolishing gives coins back, so the coins are compared too.
      expect(r.ok ? { ok: true, buildings: r.state.buildings, house: r.state.house, drops: r.state.drops, drop_seq: r.state.drop_seq, bag: r.state.bag,
        energy: r.state.energy, coins: r.state.coins } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});

/**
 * C-292（所有者 SEN-C-277#9）：拿锄头把开垦过的格子铲回空地，种着作物的也能铲。铲平不花体力、不退开垦的体力；作物没了、不退种子，
 * 有作物时要带 crop: true（客户端弹过确认）。铲平后的空地可以再开垦。
 */
describe('C-292 flatten: tilled soil back to plain ground', () => {
  const tryIt = (state: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, state, commands, now);

  it('parses the cell and an optional crop flag, nothing else', () => {
    expect(parseFarmCommands([{ type: 'flatten', cell: '1,2' }])).toEqual([{ type: 'flatten', cell: '1,2' }]);
    expect(parseFarmCommands([{ type: 'flatten', cell: '1,2', crop: true }])).toEqual([{ type: 'flatten', cell: '1,2', crop: true }]);
    expect(parseFarmCommands([{ type: 'flatten', cell: '1,2', crop: false, extra: 1 }])).toEqual([{ type: 'flatten', cell: '1,2', crop: false }]);
    for (const bad of [{ type: 'flatten' }, { type: 'flatten', cell: '01,2' }, { type: 'flatten', cell: '1,2', crop: 'yes' }, { type: 'flatten', cell: '1,2', crop: 1 }])
      expect(parseFarmCommands([bad])).toBeNull();
  });

  it('an empty tilled cell goes back to ground for no Energy, the tilling\'s 2 not given back; it can be tilled again', () => {
    const tilled = run(welcomed(), [{ type: 'till', cell: '4,4' }, { type: 'till', cell: '5,4' }]);
    expect(tilled.energy!.value).toBe(maxEnergy(rules, tilled) - 4);
    const flat = run(tilled, [{ type: 'flatten', cell: '4,4' }]);
    expect(flat.tilled).toEqual(['5,4']);
    expect(flat.energy).toEqual(tilled.energy);
    expect(flat.bag).toEqual(tilled.bag);
    const again = run(flat, [{ type: 'till', cell: '4,4' }, { type: 'sow', cell: '4,4', crop: 'crop_carrot' }]);
    expect(again.tilled).toEqual(['5,4', '4,4']);
    expect(again.crops['4,4']).toMatchObject({ crop: 'crop_carrot' });
  });

  it('a sown cell needs the crop flag; with it the crop goes, no seed back; dry, growing and ripe crops alike', () => {
    let s = run(welcomed(), ['1,1', '2,1', '3,1'].flatMap(cell => [{ type: 'till', cell }, { type: 'sow', cell, crop: 'crop_carrot' }] as FarmCommand[]));
    const W = T0 + 10_000;
    s = watered(s, ['2,1', '3,1'], W);
    const ripe = W + 60_000;
    for (const [cell, now] of [['1,1', T0 + 20_000], ['2,1', W + 1000], ['3,1', ripe]] as const) {
      const crop = s.crops[cell];
      expect(tryIt(s, [{ type: 'flatten', cell }], now)).toEqual({ ok: false, index: 0, code: 'HAS_CROP', detail: { crop: 'crop_carrot' } });
      expect(tryIt(s, [{ type: 'flatten', cell, crop: false }], now)).toMatchObject({ ok: false, code: 'HAS_CROP' });
      const before = s;
      s = run(s, [{ type: 'flatten', cell, crop: true }], now);
      expect(s.crops[cell]).toBeUndefined();
      expect(s.tilled).not.toContain(cell);
      expect(s.bag).toEqual(before.bag);
      expect(s.bag.seed_carrot).toBeUndefined();
      expect(s.bag.crop_carrot).toBeUndefined();
      expect(crop).toBeDefined();
    }
    expect(s.tilled).toEqual([]);
    expect(s.crops).toEqual({});
  });

  it('needs the hoe and tilled soil; a refused batch changes nothing', () => {
    const s = run(welcomed(), [{ type: 'till', cell: '6,6' }]);
    expect(tryIt(s, [{ type: 'flatten', cell: '7,7' }])).toEqual({ ok: false, index: 0, code: 'NOT_TILLED' });
    expect(tryIt(s, [{ type: 'flatten', cell: '6,6' }, { type: 'flatten', cell: '6,6' }])).toEqual({ ok: false, index: 1, code: 'NOT_TILLED' });
    const noHoe = { ...s, bag: { seed_carrot: 3 } };
    expect(tryIt(noHoe, [{ type: 'flatten', cell: '6,6' }])).toEqual({ ok: false, index: 0, code: 'NO_TOOL', detail: { item: 'hoe_starter' } });
    expect(s.tilled).toEqual(['6,6']);
  });

  it('is free even at 0 Energy, and frees the cell for a building', () => {
    const s = run(welcomed(), [{ type: 'till', cell: '10,10' }]);
    const tired = { ...s, energy: { value: 0, at: T0, rested_on: null } };
    expect(applyFarmCommands(rules, tired, [{ type: 'place_house', x: 9, y: 9 }], T0)).toMatchObject({ ok: false, code: 'CELL_OCCUPIED' });
    const flat = run(tired, [{ type: 'flatten', cell: '10,10' }, { type: 'place_house', x: 9, y: 9 }]);
    expect(flat.energy!.value).toBe(0);
    expect(flat.tilled).toEqual([]);
    expect(flat.buildings.map(b => b.type)).toEqual(['cottage']);
  });
});

/**
 * C-292：客户端和服务端同一套铲平规则。tests/dynamic_farm/fixtures/flatten_cases.json（tools/dev/dynamic_farm/flatten_cases.ts 生成）
 * 的每个用例在这里按服务端跑，在 tests/dynamic_farm/test_flatten.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-292 the client runs the same flatten cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'flatten_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(8));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, tilled: r.state.tilled, crops: r.state.crops, bag: r.state.bag, energy: r.state.energy }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});
