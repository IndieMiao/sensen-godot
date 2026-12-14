/**
 * SEN-C-776（动态农场第 3 批，方案最终版 SEN-C-748 attachment-8902 第 9、10 节 R23–R31）：蓝图领过一直能建、同一块地上
 * 每多一座 ×1.25、拆掉退 1/5、开垦区和扩地、养殖开放前的空棚。
 * SEN-C-793（R29、R31）：开垦区在地块上的范围（一块长方形的底，每块扩地贴一块 6 格深的长方形）、范围外拒绝、扩地后的范围。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, landAreaOf, landUsed, landZoneOf, parseFarmCommands, retireDraftBuildings, welcome, withEconomy,
  type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { blueprintOwned, buildingPrice, buildingsCost, demolishRefund } from '../../src/parcels/blueprints.js';
import { inLandZone, landArea, landCap, landOffers, landZone, nextLandOffer, type LandRect } from '../../src/parcels/land.js';
import { CORE, decodeFarmGeometry, flagsAt, PATH, type ParcelGeometry } from '../../src/parcels/geometry.js';
import { loadYardRecipe, planYard } from '../../src/parcels/yard.js';
import { addPlot, farmFor, saveFor, type FarmSave } from '../../src/parcels/plots.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { plotCells } from '../../src/parcels/new_plots.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const land = rules.land!;
const T0 = Date.UTC(2026, 11, 14, 4);
const ME = { parcel_id: 'p-3512001' };

const run = (s: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now, ME);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail ?? {})}`);
  return out.state;
};
const tryAt = (s: ParcelFarmState, commands: FarmCommand[], now = T0) => applyFarmCommands(rules, s, commands, now, ME);
/** 进过农场、到 level 级、背包和金币给足、开垦区扩满（测价钱时不让地挡着）的农场。 */
const rich = (level = 5, extra: Partial<ParcelFarmState> = {}): ParcelFarmState => {
  const s = welcome(rules, emptyFarm(), T0)!;
  s.level = level;
  s.coins = 100_000;
  s.bag.wood = 900;
  s.bag.stone = 900;
  s.land_steps = land.steps.length;
  return { ...s, ...extra };
};
const place = (building: string, x: number, y: number, rotation = 0): FarmCommand => ({ type: 'place_building', building, x, y, rotation });
const spent = (a: ParcelFarmState, b: ParcelFarmState) => ({ coins: a.coins - b.coins, wood: (a.bag.wood ?? 0) - (b.bag.wood ?? 0),
  stone: (a.bag.stone ?? 0) - (b.bag.stone ?? 0) });

describe('blueprints you keep (R23–R26)', () => {
  it('the cottage, well and coop come from the start; the barn and pen from Scott at Lv3 / Lv5, then for good', () => {
    for (const type of ['cottage', 'well', 'coop']) expect(blueprintOwned(rules, {}, type)).toBe(true);
    for (const type of ['barn', 'sheep_pen']) expect(blueprintOwned(rules, {}, type)).toBe(false);
    const s = rich(3);
    expect(tryAt(s, [place('barn', 20, 20)])).toMatchObject({ ok: false, code: 'NO_BLUEPRINT', detail: { item: 'blueprint_barn' } });
    const claimed = run(s, [{ type: 'claim_blueprint', blueprint: 'barn' }]);
    // Built again and again with the one blueprint (R24): nothing is used up.
    const two = run(claimed, [place('barn', 20, 20), place('barn', 40, 20)]);
    expect(two.buildings.filter(b => b.type === 'barn')).toHaveLength(2);
    expect(two.blueprints_claimed).toEqual({ barn: T0 });
  });

  it('the welcome gift brings one well and one coop worth of Timber and Stone (R25); the well goes down from it', () => {
    const s = welcome(rules, emptyFarm(), T0)!;
    expect(s.bag).toEqual({ hoe_starter: 1, seed_carrot: 3, wood: 10, stone: 8 });
    const built = run(s, [{ type: 'place_house', x: 4, y: 4 }, place('well', 10, 4), place('coop', 12, 4)]);
    expect(built.bag).toEqual({ hoe_starter: 1, seed_carrot: 3 });
    expect(built.coins).toBe(0);
  });

  it('wells are not a level reward any more and have no limit; the cottage stays one (R23, R24)', () => {
    // SEN-C-775 (R14): the only level gifts are the fruit tree saplings (Lv6, 10, 13).
    expect(rules.farm_levels.every(l => !l.buildings && Object.keys(l.gift ?? {}).every(id => id.startsWith('sapling_')))).toBe(true);
    const s = run(rich(1), [place('well', 1, 1), place('well', 3, 1), place('well', 5, 1), place('well', 7, 1)]);
    expect(s.buildings.filter(b => b.type === 'well')).toHaveLength(4);
    expect(tryAt(run(s, [{ type: 'place_house', x: 20, y: 20 }]), [{ type: 'place_house', x: 30, y: 30 }]))
      .toMatchObject({ ok: false, code: 'HOUSE_PLACED' });
  });

  it('an old save\'s bag blueprints are read as claimed and leave the bag; start blueprints just leave it', () => {
    const old = { ...welcome(rules, emptyFarm(), T0)!, level: 2 };
    old.bag = { ...old.bag, blueprint_cottage: 1, blueprint_well: 2, blueprint_barn: 1 };
    const s = withEconomy(old);
    expect(retireDraftBuildings(rules, s)).toBe(true);
    expect(s.bag.blueprint_cottage).toBeUndefined();
    expect(s.bag.blueprint_well).toBeUndefined();
    expect(s.bag.blueprint_barn).toBeUndefined();
    expect(s.blueprints_claimed).toEqual({ barn: 0 });
    // A command batch reads it the same way: the bought barn blueprint builds below its level now.
    const after = run({ ...old, coins: 600, bag: { ...old.bag, wood: 20, stone: 10 } }, [place('barn', 20, 20)]);
    expect(after.buildings.map(b => b.type)).toEqual(['barn']);
    expect(after.bag).toEqual({ hoe_starter: 1, seed_carrot: 3 });
    // Nothing to move: false, the save untouched.
    const plain = withEconomy(welcome(rules, emptyFarm(), T0)!);
    expect(retireDraftBuildings(rules, plain)).toBe(false);
  });
});

describe('×1.25 a building more on the same parcel (R28)', () => {
  it('prices the n-th of a kind: coins and materials × 1.25^(n−1), .5 up; wells and the cottage never rise', () => {
    // SEN-C-771 v2 table §2.
    expect([0, 1, 2, 3].map(n => buildingPrice(rules, 'coop', n))).toEqual([
      { coins: 0, materials: { wood: 8, stone: 4 } }, { coins: 0, materials: { wood: 10, stone: 5 } },
      { coins: 0, materials: { wood: 13, stone: 6 } }, { coins: 0, materials: { wood: 16, stone: 8 } }]);
    expect([0, 1, 2, 3].map(n => buildingPrice(rules, 'barn', n))).toEqual([
      { coins: 600, materials: { wood: 20, stone: 10 } }, { coins: 750, materials: { wood: 25, stone: 13 } },
      { coins: 938, materials: { wood: 31, stone: 16 } }, { coins: 1172, materials: { wood: 39, stone: 20 } }]);
    expect([0, 1, 2, 3].map(n => buildingPrice(rules, 'sheep_pen', n))).toEqual([
      { coins: 1200, materials: { wood: 15, stone: 15 } }, { coins: 1500, materials: { wood: 19, stone: 19 } },
      { coins: 1875, materials: { wood: 23, stone: 23 } }, { coins: 2344, materials: { wood: 29, stone: 29 } }]);
    expect(buildingPrice(rules, 'well', 5)).toEqual({ coins: 0, materials: { wood: 2, stone: 4 } });
    expect(buildingPrice(rules, 'cottage', 3)).toEqual({ coins: 0, materials: {} });
    // The jam pot's row in the table (1,500 coins, 12 Timber, 12 Stone; not on the farm yet) works the same way.
    const jam = parseParcelRules({ ...structuredClone(rules), buildings: { ...structuredClone(rules.buildings),
      jam: { model: 'jam', blueprint: 'blueprint_jam', width: 3, depth: 3, coins: 1500, materials: { wood: 12, stone: 12 } } } });
    expect([0, 1, 2, 3].map(n => buildingPrice(jam, 'jam', n).coins)).toEqual([1500, 1875, 2344, 2930]);
    expect(buildingPrice(jam, 'jam', 3).materials).toEqual({ wood: 23, stone: 23 });
    expect(buildingsCost(rules, 'barn', 3)).toEqual({ coins: 2288, materials: { wood: 76, stone: 39 } });
  });

  it('placing takes the price the parcel\'s count asks; short of a material or coins nothing changes', () => {
    let s = run(rich(3), [{ type: 'claim_blueprint', blueprint: 'barn' }]);
    for (const [n, x] of [[0, 1], [1, 15], [2, 30]] as const) {
      const next = run(s, [place('barn', x, 20)]);
      const p = buildingPrice(rules, 'barn', n);
      expect(spent(s, next)).toEqual({ coins: p.coins, wood: p.materials.wood, stone: p.materials.stone });
      s = next;
    }
    // The 4th: 1,172 coins, 39 Timber, 20 Stone. Materials are checked before coins, in the rules' order.
    const short = { ...s, coins: 1171, bag: { ...s.bag, wood: 39, stone: 20 } };
    expect(tryAt(short, [place('barn', 45, 20)])).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 1171, need: 1172 } });
    expect(tryAt({ ...short, bag: { ...short.bag, wood: 38 } }, [place('barn', 45, 20)]))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'wood', have: 38, need: 39 } });
    expect(run({ ...short, coins: 1172 }, [place('barn', 45, 20)]).coins).toBe(0);
  });

  it('counts each parcel on its own: another parcel starts from the first price again', () => {
    const home = run(rich(3), [{ type: 'claim_blueprint', blueprint: 'barn' }, place('barn', 1, 20), place('barn', 15, 20)]);
    // The same player's second parcel (SEN-C-752 save by plot): no barn there yet, so the first price.
    const added = addPlot(saveFor(undefined, 'p-home', home), 'p-home', 'p-second');
    if (!added.ok) throw new Error(added.code);
    const second = farmFor(added.save, 'p-second');
    expect(second.buildings).toEqual([]);
    const built = run(second, [place('barn', 1, 20)]);
    expect(spent(second, built)).toEqual({ coins: 600, wood: 20, stone: 10 });
    // And the home parcel still asks for its third.
    expect(spent(home, run(home, [place('barn', 30, 20)]))).toEqual({ coins: 938, wood: 31, stone: 16 });
  });

  it('moving stays on the parcel and costs nothing (no command moves a building to another parcel)', () => {
    const s = run(rich(1), [place('coop', 1, 1)]);
    const moved = run(s, [{ type: 'move_building', building: s.buildings[0].id, x: 20, y: 20, rotation: 1 }]);
    expect(spent(s, moved)).toEqual({ coins: 0, wood: 0, stone: 0 });
    expect(parseFarmCommands([{ type: 'move_building', building: 1, x: 1, y: 1, rotation: 0, parcel: 'p-other' }]))
      .toEqual([{ type: 'move_building', building: 1, x: 1, y: 1, rotation: 0 }]);
  });
});

describe('demolishing gives back a fifth (owner SEN-Q-1245 rule 8)', () => {
  /** SEN-C-800：拆掉走编辑模式的 Save（save_layout）。 */
  const demolish = (...ids: number[]): FarmCommand => ({ type: 'save_layout', moves: [], demolish: ids });
  /** 棚里有动物的先不让拆（SEN-C-784 之前，HAS_ANIMALS）：这里按空棚算钱。 */
  const emptied = (s: ParcelFarmState): ParcelFarmState => ({ ...s, buildings: s.buildings.map(b => b.animals ? { ...b, animals: [] } : b) });

  it('a fifth of what building it again would cost, whichever one goes; the parcel\'s count drops by one', () => {
    let s = emptied(run(rich(3), [{ type: 'claim_blueprint', blueprint: 'barn' }, place('barn', 1, 20), place('barn', 15, 20), place('barn', 30, 20)]));
    const ids = s.buildings.map(b => b.id);
    // 3 barns: building it again is the 3rd's price (938, 31, 16) → 188 coins, 6 Timber, 3 Stone.
    expect(demolishRefund(rules, 'barn', 3)).toEqual({ coins: 188, materials: { wood: 6, stone: 3 } });
    const one = run(s, [demolish(ids[0])]);
    expect(spent(one, s)).toEqual({ coins: 188, wood: 6, stone: 3 });
    // Then the 2nd's price (750, 25, 13) → 150, 5, 3; then the 1st's (600, 20, 10) → 120, 4, 2.
    const two = run(one, [demolish(ids[2])]);
    expect(spent(two, one)).toEqual({ coins: 150, wood: 5, stone: 3 });
    const three = run(two, [demolish(ids[1])]);
    expect(spent(three, two)).toEqual({ coins: 120, wood: 4, stone: 2 });
    // All three in one Save (SEN-C-800) give back the same, one after another.
    expect(spent(run(s, [demolish(...ids)]), s)).toEqual({ coins: 188 + 150 + 120, wood: 6 + 5 + 4, stone: 3 + 3 + 2 });
    // Built again it asks for the first price: demolishing never makes the next one cheaper than its place in the count.
    expect(spent(three, run(three, [place('barn', 1, 20)]))).toEqual({ coins: 600, wood: 20, stone: 10 });
    s = three;
  });

  it('a well gives back 1 Stone, an empty coop 2 Timber and 1 Stone; the cottage is never demolished', () => {
    const s = run(rich(1), [{ type: 'place_house', x: 40, y: 40 }, place('well', 1, 1), place('coop', 5, 5)]);
    const well = s.buildings.find(b => b.type === 'well')!.id, coop = s.buildings.find(b => b.type === 'coop')!.id;
    // Lv1: Ranching not open, the coop stands empty (R25).
    expect(s.buildings.find(b => b.id === coop)!.animals).toEqual([]);
    expect(spent(run(s, [demolish(well)]), s)).toEqual({ coins: 0, wood: 0, stone: 1 });
    expect(spent(run(s, [demolish(coop)]), s)).toEqual({ coins: 0, wood: 2, stone: 1 });
    const cottage = s.buildings.find(b => b.type === 'cottage')!.id;
    expect(tryAt(s, [demolish(cottage)])).toEqual({ ok: false, index: 0, code: 'CANNOT_DEMOLISH', detail: { building: cottage } });
  });
});

describe('the land you can use (R29–R31)', () => {
  it('ships the final plan\'s numbers: 120 to start, a step a level from Lv2 to Lv8, a cap of 42% of the core cells in 240–600', () => {
    expect(land).toMatchObject({ start: 120, core_ratio: 0.42, round_to: 10, min: 240, max: 600, default_core: 717, depth: 6 });
    expect(land.steps.map(st => [st.level, st.cells, st.coins, st.items.wood, st.items.stone])).toEqual([
      [2, 30, 100, 6, 4], [3, 40, 300, 10, 6], [4, 15, 450, 12, 8], [5, 40, 800, 16, 12], [6, 15, 1100, 18, 14], [7, 20, 1500, 20, 16],
      [8, 20, 2200, 24, 20]]);
  });

  it('scales the steps with the parcel (final plan §10 table): smallest tenth, median, largest tenth', () => {
    expect([455, 538, 717, 1141, 2137, 100, 9000].map(core => landCap(land, core))).toEqual([240, 240, 300, 480, 600, 240, 600]);
    const cells = (cap: number) => landOffers(land, cap).map(o => o.cells);
    const coins = (cap: number) => landOffers(land, cap).reduce((n, o) => n + o.coins, 0);
    expect(cells(240)).toEqual([20, 27, 10, 27, 10, 13, 13]);
    expect(cells(300)).toEqual([30, 40, 15, 40, 15, 20, 20]);
    expect(cells(480)).toEqual([60, 80, 30, 80, 30, 40, 40]);
    expect(cells(600)).toEqual([80, 107, 40, 107, 40, 53, 53]);
    // R31: each step's price per cell is fixed, so the rounded cells set the price (the plan's §10 totals 4,300 / 17,200 assume
    // unrounded cells; "上下会差几格").
    expect([240, 300, 480, 600].map(coins)).toEqual([4248, 6450, 12900, 17148]);
    for (const cap of [240, 300, 370, 480, 600]) expect(landArea(land, cap, land.steps.length)).toBe(cap);
    expect(nextLandOffer(land, 300, 7)).toBeNull();
  });

  it('tilled cells and building footprints use the land; past it tilling and building are refused with NO_LAND', () => {
    let s = rich(1, { land_steps: undefined });
    delete s.land_steps;
    s = run(s, [{ type: 'place_house', x: 40, y: 40 }, place('coop', 50, 40)]);
    expect(landUsed(s)).toBe(9 + 35);
    expect(landAreaOf(rules, s)).toBe(120);
    const cells = Array.from({ length: 76 }, (_, i) => `${i % 20},${Math.floor(i / 20)}`);
    s = run(s, cells.slice(0, 50).map(cell => ({ type: 'till', cell }) as FarmCommand));
    s = run(s, cells.slice(50).map(cell => ({ type: 'till', cell }) as FarmCommand));
    expect(landUsed(s)).toBe(120);
    expect(tryAt(s, [{ type: 'till', cell: '0,10' }])).toEqual({ ok: false, index: 0, code: 'NO_LAND', detail: { need: 1, free: 0, area: 120 } });
    expect(tryAt(s, [place('well', 0, 12)])).toEqual({ ok: false, index: 0, code: 'NO_LAND', detail: { need: 1, free: 0, area: 120 } });
    // Flattening a cell gives it back.
    const freed = run(s, [{ type: 'flatten', cell: '0,0' }, place('well', 0, 12)]);
    expect(landUsed(freed)).toBe(120);
    // A barn's cutout (2×2 of its 11×6) is not its land.
    const barn = run({ ...s, level: 3 }, [{ type: 'claim_blueprint', blueprint: 'barn' }, { type: 'expand_land' }, { type: 'expand_land' }]);
    expect(landAreaOf(rules, barn)).toBe(190);
    const withBarn = run(barn, [place('barn', 0, 20)]);
    expect(landUsed(withBarn)).toBe(120 + 62);
    expect(tryAt(withBarn, [place('coop', 30, 30)])).toEqual({ ok: false, index: 0, code: 'NO_LAND', detail: { need: 35, free: 8, area: 190 } });
  });

  it('expand_land at Scott\'s: in order, from its level, Timber and Stone before coins, no Energy; the last one tops it up', () => {
    const s = { ...welcome(rules, emptyFarm(), T0)!, coins: 10_000, bag: { wood: 500, stone: 500 } };
    expect(tryAt(s, [{ type: 'expand_land' }])).toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 2 } });
    const two = run({ ...s, level: 2 }, [{ type: 'expand_land' }]);
    expect(spent({ ...s, level: 2 }, two)).toEqual({ coins: 100, wood: 6, stone: 4 });
    expect(two.land_steps).toBe(1);
    expect(landAreaOf(rules, two)).toBe(150);
    expect(two.energy!.value).toBe(s.energy?.value ?? two.energy!.value);
    // Lv3's step waits for Lv3.
    expect(tryAt(two, [{ type: 'expand_land' }])).toMatchObject({ ok: false, code: 'CONDITION_NOT_MET', detail: { level: 2, min_level: 3 } });
    expect(tryAt({ ...two, level: 3, bag: { wood: 9, stone: 6 } }, [{ type: 'expand_land' }]))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'wood', have: 9, need: 10 } });
    expect(tryAt({ ...two, level: 3, coins: 299 }, [{ type: 'expand_land' }]))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH_COINS', detail: { coins: 299, need: 300 } });
    const full = run({ ...two, level: 8 }, Array.from({ length: 6 }, () => ({ type: 'expand_land' }) as FarmCommand));
    expect(full.land_steps).toBe(7);
    expect(landAreaOf(rules, full)).toBe(300);
    expect(tryAt(full, [{ type: 'expand_land' }])).toEqual({ ok: false, index: 0, code: 'LAND_MAX', detail: { area: 300 } });
    expect(parseFarmCommands([{ type: 'expand_land', cells: 999 }])).toEqual([{ type: 'expand_land' }]);
  });

  it('the land steps stay with the parcel (SEN-C-752 plot fields); a bad count reads as none', () => {
    const s = run({ ...welcome(rules, emptyFarm(), T0)!, level: 2, coins: 100, bag: { wood: 6, stone: 4 } }, [{ type: 'expand_land' }]);
    const save = saveFor(undefined, 'p-home', s);
    expect(save.plots[0].land_steps).toBe(1);
    expect((save as unknown as Record<string, unknown>).land_steps).toBeUndefined();
    const added = addPlot(save, 'p-home', 'p-second');
    if (!added.ok) throw new Error(added.code);
    expect(farmFor(added.save as FarmSave, 'p-second').land_steps).toBeUndefined();
    expect(farmFor(added.save as FarmSave, 'p-home').land_steps).toBe(1);
    for (const bad of [0, -1, 1.5, 99, '2']) expect(withEconomy({ ...s, land_steps: bad } as unknown as ParcelFarmState).land_steps).toBeUndefined();
  });

  it('without land rules nothing is limited', () => {
    const open = parseParcelRules({ ...structuredClone(rules), land: undefined });
    const s = welcome(open, emptyFarm(), T0)!;
    let t = s;
    for (let r = 0; r < 4; r++) {
      t = { ...t, energy: { ...t.energy!, value: 200 } };
      const out = applyFarmCommands(open, t, Array.from({ length: 50 }, (_, i) => ({ type: 'till', cell: `${i},${r}` }) as FarmCommand), T0);
      if (!out.ok) throw new Error(out.code);
      t = out.state;
    }
    expect(t.tilled).toHaveLength(200);
    expect(applyFarmCommands(open, t, [{ type: 'expand_land' }], T0)).toMatchObject({ ok: false, code: 'NO_LAND_RULES' });
  });
});

describe('a coop built before Ranching opens stays empty (R25)', () => {
  it('at Lv1 the coop goes down with no hen; feeding and buying say so; Lv2 gives its hen into the bag (SEN-C-816), placed from there', () => {
    const s = run(welcome(rules, emptyFarm(), T0)!, [place('coop', 5, 5)]);
    const coop = s.buildings[0];
    expect(coop.animals).toEqual([]);
    expect(tryAt({ ...s, bag: { ...s.bag, crop_carrot: 1 } }, [{ type: 'feed', building: coop.id }]))
      .toEqual({ ok: false, index: 0, code: 'NO_ANIMALS', detail: { building: coop.id } });
    expect(tryAt(s, [{ type: 'buy_animal', building: coop.id }]))
      .toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 2, skill: 'ranching' } });
    const up = run({ ...s, coins: 100, bag: { ...s.bag, crop_carrot: 5, crop_wheat: 5 } }, [{ type: 'upgrade_farm' }]);
    expect(up.level).toBe(2);
    // SEN-C-816 (design SEN-C-784 §3, SEN-C-771 rule 5): the Lv2 hen goes into the bag, the coop stays empty until she is placed.
    expect(up.buildings[0].animals).toEqual([]);
    expect(up.bag_animals).toEqual({ coop: ['hen_white'] });
    expect(run(up, [{ type: 'place_animal', building: coop.id }]).buildings[0].animals).toEqual(['hen_white']);
    // From Lv2 a new coop still goes down empty, with a chicken or without.
    expect(run({ ...up, bag: { ...up.bag, wood: 10, stone: 5 } }, [place('coop', 20, 5)]).buildings[1].animals).toEqual([]);
    const none = { ...up, bag_animals: undefined, buildings: up.buildings.filter(b => b.type !== 'coop'), bag: { ...up.bag, wood: 10, stone: 5 } };
    expect(run(none, [place('coop', 20, 5)]).buildings.find(b => b.type === 'coop')!.animals).toEqual([]);
  });
});

const FIXTURES = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures');
const geometryOf = (file: string): ParcelGeometry => {
  const raw = JSON.parse(readFileSync(path.join(FIXTURES, file), 'utf8'));
  return decodeFarmGeometry(raw, raw.dataset_version, raw.block_id)!;
};
/** 能开垦格：核心区、不在保护通道上。 */
const usable = (g: ParcelGeometry, x: number, y: number) => { const f = flagsAt(g, x, y); return (f & CORE) !== 0 && (f & PATH) === 0; };
const usableIn = (g: ParcelGeometry, zone: LandRect[]) =>
  zone.reduce((n, r) => { for (let y = r.y0; y < r.y1; y++) for (let x = r.x0; x < r.x1; x++) n += usable(g, x, y) ? 1 : 0; return n; }, 0);
const overlap = (a: LandRect, b: LandRect) => a.x0 < b.x1 && b.x0 < a.x1 && a.y0 < b.y1 && b.y0 < a.y1;
const touching = (a: LandRect, b: LandRect) =>
  ((a.x1 === b.x0 || b.x1 === a.x0) && a.y0 < b.y1 && b.y0 < a.y1) || ((a.y1 === b.y0 || b.y1 === a.y0) && a.x0 < b.x1 && b.x0 < a.x1);

describe('where the land lies on the parcel (SEN-C-793, R29)', () => {
  const FARMS = ['r8/p-0078042.json', 'r8/p-0147008.json', 'yard/p-0178001.json', 'r4/p-3139010.json', 'r4/p-4591A011-star.json'];

  it('a rectangle holding the start, then per step a 6-deep rectangle against it; each holds the land with a few to spare', () => {
    for (const file of FARMS) {
      const g = geometryOf(file);
      const cap = landCap(land, g.core_count);
      let before: LandRect[] = [];
      for (let steps = 0; steps <= land.steps.length; steps++) {
        const zone = landZoneOf(rules, { land_steps: steps } as ParcelFarmState, g)!;
        const short = file === 'r8/p-0078042.json' && steps === land.steps.length;
        expect(zone, `${file} ${steps}`).toHaveLength(steps + 1);
        // The zone only grows: the rectangles before stay as they were.
        expect(zone.slice(0, before.length)).toEqual(before);
        if (steps === 0) {
          expect(usableIn(g, zone)).toBeGreaterThanOrEqual(land.start);
        } else {
          const piece = zone[steps];
          const deep = Math.min(piece.x1 - piece.x0, piece.y1 - piece.y0) === land.depth
            || [piece.x1 - piece.x0, piece.y1 - piece.y0].includes(land.depth);
          expect(deep, `${file} step ${steps} ${JSON.stringify(piece)}`).toBe(true);
          expect(before.some(r => overlap(r, piece))).toBe(false);
          expect(before.some(r => touching(r, piece)), `${file} step ${steps} touches`).toBe(true);
          // It holds this step's cells less what the rectangles before had to spare (p-0078042: see below).
          if (!short) expect(usableIn(g, [piece]), `${file} step ${steps}`).toBeGreaterThanOrEqual(landArea(land, cap, steps) - usableIn(g, before));
        }
        // The land count (C-776's table) fits in the rectangles, with a few cells to spare. p-0078042's core is two lobes
        // apart (walk-only ground between): its last rectangles fill the lobe the spawn is in, a few cells short of its cap.
        if (short) {
          expect(landArea(land, cap, steps) - usableIn(g, zone)).toBeLessThan(15);
          continue;
        }
        expect(usableIn(g, zone), `${file} ${steps}`).toBeGreaterThanOrEqual(landArea(land, cap, steps));
        expect(usableIn(g, zone) - landArea(land, cap, steps), `${file} ${steps}`).toBeLessThan(20);
        before = zone;
      }
    }
  });

  it('starts from the farmable cell nearest the spawn and grows square; a narrow strip grows along it', () => {
    // A 30×30 all-farmable grid, spawn at (10, 10): 11×11 round (10, 10), then steps against it, the box kept square.
    const open = { width: 30, height: 30, spawn: [10, 10] as [number, number], usable: () => true };
    const zone = landZone(open, [120, 30, 40], 6);
    expect(zone[0]).toEqual({ x0: 5, y0: 5, x1: 16, y1: 16 });
    expect(zone[1]).toEqual({ x0: 16, y0: 8, x1: 22, y1: 13 });
    expect(zone[2].y1 - zone[2].y0 === 6 || zone[2].x1 - zone[2].x0 === 6).toBe(true);
    // A strip 3 tall: the base runs along it; steps go on along it, 6 deep across.
    const strip = { width: 80, height: 3, spawn: [2, 1] as [number, number], usable: () => true };
    const along = landZone(strip, [120, 15], 6);
    expect(along[0]).toEqual({ x0: 0, y0: 0, x1: 40, y1: 3 });
    expect(along[1]).toEqual({ x0: 40, y0: 0, x1: 46, y1: 3 });
    // Nothing farmable: no zone.
    expect(landZone({ ...open, usable: () => false }, [120], 6)).toEqual([]);
  });

  it('tilling and building outside it are refused (OUTSIDE_LAND); after expand_land the new rectangle tills', () => {
    const g = geometryOf('yard/p-0178001.json');
    const yard = planYard(g, loadYardRecipe(DEFAULT_CONTENT_DIR));
    const ctx = { parcel_id: g.parcel_id, claimed_at: T0, geometry: g, yard };
    const props = new Set(yard.props.flatMap(([x, y, n]) => Array.from({ length: n * n }, (_, i) => `${x + (i % n)},${y + Math.floor(i / n)}`)));
    const free = (x: number, y: number) => usable(g, x, y) && !props.has(`${x},${y}`);
    const s = { ...rich(2, { land_steps: undefined, coins: 1000 }), energy: { value: 200, at: T0, rested_on: null } };
    delete s.land_steps;
    const zone = landZoneOf(rules, s, g)!;
    const cellOf = (ok: (x: number, y: number) => boolean) => {
      for (let y = 0; y < g.height; y++) for (let x = 0; x < g.width; x++) if (ok(x, y)) return `${x},${y}`;
      throw new Error('no cell');
    };
    const inside = cellOf((x, y) => free(x, y) && inLandZone(zone, x, y));
    const outside = cellOf((x, y) => free(x, y) && !inLandZone(zone, x, y));
    const apply = (st: ParcelFarmState, c: FarmCommand[]) => applyFarmCommands(rules, st, c, T0, ctx);
    expect(apply(s, [{ type: 'till', cell: inside }]).ok).toBe(true);
    expect(apply(s, [{ type: 'till', cell: outside }])).toEqual({ ok: false, index: 0, code: 'OUTSIDE_LAND', detail: { cells: [outside] } });
    const [ox, oy] = outside.split(',').map(Number);
    expect(apply(s, [place('well', ox, oy)])).toMatchObject({ ok: false, code: 'OUTSIDE_LAND', detail: { cells: [outside] } });
    // A building inside may not move out of it.
    const [ix, iy] = inside.split(',').map(Number);
    const built = apply(s, [place('well', ix, iy)]);
    if (!built.ok) throw new Error(built.code);
    expect(apply(built.state, [{ type: 'move_building', building: built.state.buildings[0].id, x: ox, y: oy, rotation: 0 }]))
      .toMatchObject({ ok: false, code: 'OUTSIDE_LAND' });
    // Clearing the yard is not land: a prop outside it clears.
    const away = yard.props.find(([x, y]) => !inLandZone(zone, x, y))!;
    expect(apply(s, [{ type: 'clear_obstacle', cell: `${away[0]},${away[1]}`, role: away[4] }]).ok).toBe(true);
    // Lv2's step: a cell of its new rectangle tills.
    const expanded = apply(s, [{ type: 'expand_land' }]);
    if (!expanded.ok) throw new Error(expanded.code);
    const grown = landZoneOf(rules, expanded.state, g)!;
    expect(grown.slice(0, 1)).toEqual(zone);
    const fresh = cellOf((x, y) => free(x, y) && inLandZone([grown[1]], x, y));
    expect(apply(s, [{ type: 'till', cell: fresh }])).toMatchObject({ ok: false, code: 'OUTSIDE_LAND' });
    expect(apply(expanded.state, [{ type: 'till', cell: fresh }]).ok).toBe(true);
  });

  it('a bought second or third parcel is open whole (SEN-C-779): one base holding its cells, past the start\'s', () => {
    const g = geometryOf('yard/p-0178001.json');
    const yard = planYard(g, loadYardRecipe(DEFAULT_CONTENT_DIR));
    const ctx = { parcel_id: g.parcel_id, claimed_at: T0, geometry: g, yard };
    const props = new Set(yard.props.flatMap(([x, y, n]) => Array.from({ length: n * n }, (_, i) => `${x + (i % n)},${y + Math.floor(i / n)}`)));
    const free = (x: number, y: number) => usable(g, x, y) && !props.has(`${x},${y}`);
    const cells = plotCells(rules.new_plots!, g.core_count);
    expect(cells).toBeGreaterThan(land.start);
    const s: ParcelFarmState = { ...rich(6), energy: { value: 200, at: T0, rested_on: null },
      bought: { nth: 1, at: T0, cells, paid: { coins: 0, items: {} }, line: 'crab_pots', line_at: T0, carry: 0 } };
    delete s.land_steps;
    const zone = landZoneOf(rules, s, g)!;
    expect(zone).toHaveLength(1);
    expect(usableIn(g, zone)).toBeGreaterThanOrEqual(cells);
    expect(usableIn(g, zone) - cells).toBeLessThan(20);
    // A cell the first parcel's start would leave out tills here; one past the whole parcel's base does not.
    const start = landZoneOf(rules, { ...s, bought: undefined }, g)!;
    const cellOf = (ok: (x: number, y: number) => boolean) => {
      for (let y = 0; y < g.height; y++) for (let x = 0; x < g.width; x++) if (ok(x, y)) return `${x},${y}`;
      throw new Error('no cell');
    };
    const wider = cellOf((x, y) => free(x, y) && inLandZone(zone, x, y) && !inLandZone(start, x, y));
    const outside = cellOf((x, y) => free(x, y) && !inLandZone(zone, x, y));
    expect(applyFarmCommands(rules, s, [{ type: 'till', cell: wider }], T0, ctx).ok).toBe(true);
    expect(applyFarmCommands(rules, s, [{ type: 'till', cell: outside }], T0, ctx)).toMatchObject({ ok: false, code: 'OUTSIDE_LAND' });
  });

  it('the claim card\'s "up to N" is the cap the server keeps for the parcel (R31)', () => {
    for (const file of FARMS) {
      const g = geometryOf(file);
      expect(landArea(land, landCap(land, g.core_count), land.steps.length)).toBe(landCap(land, g.core_count));
    }
    // The plan's median parcel (717 core cells): 300.
    expect(landCap(land, land.default_core)).toBe(300);
  });
});
