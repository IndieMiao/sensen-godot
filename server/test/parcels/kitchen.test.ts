/**
 * C-224（0.4.7）：小屋室内厨房。开锅扣原料、三种小游戏都在出锅时由服务端按锅上的局面和上报的输入重放判品质、
 * 吃菜回体力（每天上限 100，有保温柜 150；同一道菜第 2 份回一半、第 3 份起不回；一次最多吃到上限 + 50）、卖菜、存档读回一致。
 * 数值按所有者 SEN-Q-342 批的 SEN-C-223 数值表；玩法按 SEN-Q-350、SEN-Q-360。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { FastifyInstance } from 'fastify';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { judgeGame, type CookPlan } from '../../src/parcels/cook_games.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { cabinetCap, dishId, gameOf, kitchenOf, mealValue, parseDish, sellPrice, upgradeRefusal } from '../../src/parcels/kitchen.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { botInputs } from '../../tools/cook_bot.js';

/** 规则表原样（SEN-C-754：烹饪农场 3 级开）。 */
const shipped = loadParcelRules(DEFAULT_CONTENT_DIR);
/**
 * 下面的用例只看厨房本身，用的是 1 级农场：规则里把烹饪改成农场 1 级就开（SEN-C-754 R6 的开放等级在 skills.test.ts 里测）。
 * 共用用例（kitchen_cases.json）按原样的规则生成、在 3 级农场上做菜，用原样的规则跑。
 */
const rules = (() => { const r = structuredClone(shipped); r.skills!.list.cooking.open = 1; return r; })();
const k = rules.kitchen!;
const T0 = 1795406400000;
const raw = () => JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));

/** SEN-C-777：菜谱按档次开（烹饪 1 / 3 / 10）、厨房升级按烹饪等级开；这里的农场默认烹饪 cooking（10）级，三档都能做。 */
const cookingXp = (level: number): number => level <= 1 ? 0 : rules.skills!.list.cooking.xp[level - 2];
function home(bag: Record<string, number> = {}, energy = 200, cooking = 10): ParcelFarmState {
  const s = welcome(rules, emptyFarm(), T0 - 3_600_000)!;
  const placed = applyFarmCommands(rules, s, [{ type: 'place_building', building: 'cottage', x: 10, y: 10, rotation: 0 }], T0 - 3_600_000);
  if (!placed.ok) throw new Error(placed.code);
  return { ...placed.state, bag: { ...bag }, energy: { value: energy, at: T0, rested_on: null }, skills: { xp: { cooking: cookingXp(cooking) }, firsts: [] } };
}
const run = (s: ParcelFarmState, commands: FarmCommand[], now: number): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now);
  if (!out.ok) throw new Error(`${out.code} ${JSON.stringify(out.detail)}`);
  return out.state;
};
const cook = (recipe: string, stove = 1): FarmCommand => ({ type: 'cook', stove, recipe });

describe('kitchen rules (C-224)', () => {
  it('the shipped rules: 15 recipes from the owner’s table, 6 Add in Order, 6 Heat Control, 3 Chop Rhythm (SEN-Q-360 table ⑤); SEN-C-777 three more', () => {
    const by = (kind: string) => Object.keys(k.recipes).filter(id => gameOf(k, k.recipes[id]) === kind);
    expect(by('order')).toEqual(['cabbage_potato_stew', 'corn_cake', 'creamy_carrot_soup', 'fresh_fish_soup', 'pumpkin_pie', 'creamy_sea_bass_pot',
      'pea_soup', 'beet_soup']);
    expect(by('heat')).toEqual(['egg_pancake', 'grilled_fish', 'herbal_tea', 'custard_roll', 'herb_grilled_fish', 'pan_fried_fish']);
    expect(by('chop')).toEqual(['carrot_cake', 'herb_roast_potatoes', 'harvest_bake', 'lettuce_salad']);
    // SEN-C-777 (C-748 final §8): Lettuce Salad (1 lettuce, 20 Energy), Pea Soup (2 peas, 20), Beet Soup (2 beets, 30), all tier 1; sold at
    // what their produce sells for, Good and Perfect as the shipped dishes (×1.08, ×1.25).
    expect([k.recipes.lettuce_salad, k.recipes.pea_soup, k.recipes.beet_soup].map(r => [r.tier, r.items, r.energy ?? null, r.sell])).toEqual([
      [1, { crop_lettuce: 1 }, null, [14, 15, 18]], [1, { crop_pea: 2 }, null, [12, 13, 15]], [1, { crop_beet: 2 }, [30, 35, 40], [16, 17, 20]]]);
    // SEN-C-223 4.1 / 4.2 (Q-342): energy by tier and quality, cook time, the day's cap, 50 over Max.
    expect(k.tiers).toEqual({ 1: { cook_seconds: 5, energy: [20, 25, 30] }, 2: { cook_seconds: 15, energy: [40, 45, 50] }, 3: { cook_seconds: 30, energy: [70, 80, 90] } });
    expect(k.meals).toEqual({ daily_cap: 100, cabinet_cap: 150, over_max: 50 });
    expect(k.stoves).toEqual({ base: 1, extension: 2 });
    expect(k.recipes.custard_roll.sell).toEqual([85, 93, 106]);
    expect(Object.keys(k.recipes).filter(id => k.recipes[id].unlock === 'spice_rack')).toEqual(['herb_roast_potatoes', 'herb_grilled_fish', 'pan_fried_fish']);
    expect(Object.keys(k.recipes).filter(id => k.recipes[id].unlock === 'extension')).toEqual(['harvest_bake', 'pumpkin_pie', 'creamy_sea_bass_pot']);
    // The spice rack's widening, as increments after the tier (C-222#28 ②).
    expect([k.games.order.rack, k.games.heat.rack, k.games.chop.rack]).toEqual([{ perfect_ms: 50, good_ms: 100 }, { band_width: 40 }, { perfect_ms: 20, good_ms: 30 }]);
    // Pan-fried Fish's stages per table ⑤ (Sear → Fry → Crisp, C-224#9 ①).
    expect(k.recipes.pan_fried_fish.stages).toEqual(['sear', 'fry', 'crisp']);
  });

  it('malformed kitchen rules are refused at start-up', () => {
    const bad = (edit: (r: any) => void) => { const r = raw(); edit(r); return () => parseParcelRules(r); };
    expect(bad(r => { r.kitchen.recipes.carrot_cake.items = { '@nope': 1 }; })).toThrow(/carrot_cake/);
    expect(bad(r => { r.kitchen.recipes.carrot_cake.game = 'juggle'; })).toThrow(/carrot_cake/);
    expect(bad(r => { r.kitchen.recipes.egg_pancake.stages = ['simmer']; })).toThrow(/egg_pancake/);
    expect(bad(r => { r.kitchen.recipes.corn_cake.steps = ['water', 'water']; })).toThrow(/corn_cake/);
    expect(bad(r => { r.kitchen.recipes.carrot_cake.bars = ['crop_potato']; })).toThrow(/carrot_cake/);
    expect(bad(r => { r.kitchen.recipes.carrot_cake.unlock = 'oven'; })).toThrow(/carrot_cake/);
    expect(bad(r => { r.kitchen.games.chop.tiers['1'].notes = [7, 8]; })).toThrow(/chop/);
    expect(bad(r => { r.kitchen.meals.cabinet_cap = 50; })).toThrow(/meals/);
    expect(bad(r => { r.kitchen.games.order.good_pct = 99; })).toThrow(/order/);
    // C-237：委托板的菜单、鱼单按 kitchen 里的组和菜档出，没有 kitchen 时它们不成立；连它们一起去掉才是没有厨房的规则。
    expect(() => parseParcelRules((() => { const r = raw(); delete r.kitchen; return r; })())).toThrow(/fresh_catch/);
    expect(() => parseParcelRules((() => {
      const r = raw();
      delete r.kitchen;
      delete r.requests.templates.fresh_catch;
      delete r.requests.templates.home_cooking;
      return r;
    })())).not.toThrow();
  });
});

describe('kitchen commands (C-224)', () => {
  it('not enough ingredients: refused whole, nothing taken, no pot', () => {
    const s = home({ crop_carrot: 1 });
    const r = applyFarmCommands(rules, s, [cook('carrot_cake')], T0);
    expect(r).toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 1, need: 2 } });
    expect(s.bag).toEqual({ crop_carrot: 1 });
    // A batch that would need four carrots for two cakes on two stoves is refused whole as well.
    const two = home({ crop_carrot: 3 });
    two.kitchen.upgrades.extension = T0;
    expect(applyFarmCommands(rules, two, [cook('carrot_cake', 1), cook('carrot_cake', 2)], T0)).toMatchObject({ ok: false, index: 1, code: 'NOT_ENOUGH' });
  });

  it('all three minigames: the server judges the quality by replaying the reported inputs on the pot’s plan; nothing the client says about quality counts', () => {
    for (const [recipe, bag] of [['cabbage_potato_stew', { crop_cabbage: 1, crop_potato: 1 }], ['herbal_tea', { wild_herb: 3 }], ['carrot_cake', { crop_carrot: 2 }]] as const) {
      const started = run(home(bag), [cook(recipe)], T0);
      const pot = started.kitchen.pots[0];
      expect(pot.game.kind).toBe(gameOf(k, k.recipes[recipe]));
      const tiers = new Set<number>();
      for (let i = 0; i < 40; i++) {
        const inputs = botInputs(pot.game, i / 39, 1000 + i);
        const want = judgeGame(pot.game, inputs).tier;
        tiers.add(want);
        // A client field claiming Perfect is not part of the command and changes nothing.
        const sent = parseFarmCommands([{ type: 'cook_inputs', stove: 1, inputs, quality: 2 }, { type: 'collect_dish', stove: 1, quality: 2 }])!;
        const done = run(started, sent, pot.ready_at);
        expect(done.bag).toEqual({ [dishId(recipe, want)]: 1 });
        expect(done.kitchen.pots).toEqual([]);
      }
      expect([...tiers].sort()).toEqual([0, 1, 2]);
    }
  });

  it('the pot’s plan comes from the server: a seed per pot, the same seed gives the same plan, and the inputs are replayed on the saved plan even if the rules change later', () => {
    const a = run(home({ wild_herb: 6 }), [cook('herbal_tea')], T0).kitchen.pots[0];
    const b = run(home({ wild_herb: 6 }), [cook('herbal_tea')], T0 + 1).kitchen.pots[0];
    expect(a.game.seed).not.toBe(b.game.seed);
    expect(run(home({ wild_herb: 6 }), [cook('herbal_tea')], T0).kitchen.pots[0]).toEqual(a);
    const started = run(home({ wild_herb: 3 }), [cook('herbal_tea')], T0);
    const inputs = botInputs(started.kitchen.pots[0].game, 0, 7);
    const withInputs = run(started, [{ type: 'cook_inputs', stove: 1, inputs }], started.kitchen.pots[0].ready_at);
    const harder = structuredClone(rules);
    harder.kitchen!.games.heat.perfect_pct = 100;
    harder.kitchen!.games.heat.good_pct = 100;
    const out = applyFarmCommands(harder, withInputs, [{ type: 'collect_dish', stove: 1 }], started.kitchen.pots[0].ready_at);
    expect(out.ok && out.state.bag).toEqual({ [dishId('herbal_tea', judgeGame(started.kitchen.pots[0].game, inputs).tier)]: 1 });
  });

  it('eating stops at the day’s cap of 100 (150 with the warming cabinet), the same dish halves, and a meal goes at most 50 over Max', () => {
    const plates = { 'dish_harvest_bake@perfect': 2, 'dish_pumpkin_pie@perfect': 1, dish_herbal_tea: 3 };
    let s = home(plates, 0);
    s = run(s, [{ type: 'eat', item: 'dish_harvest_bake@perfect' }], T0);
    expect([s.energy!.value, s.kitchen.meals.energy]).toEqual([90, 90]);
    s = run(s, [{ type: 'eat', item: 'dish_harvest_bake@perfect' }], T0);   // the second Harvest Bake is worth 45, 10 are left today
    expect([s.energy!.value, s.kitchen.meals.energy]).toEqual([100, 100]);
    s = run(s, [{ type: 'eat', item: 'dish_herbal_tea' }], T0);               // eaten, worth nothing today
    expect([s.energy!.value, s.kitchen.meals.energy, s.bag.dish_herbal_tea]).toEqual([100, 100, 2]);
    // The warming cabinet raises the day to 150.
    let c = home(plates, 0);
    c.kitchen.upgrades.warming_cabinet = T0;
    c = run(c, ['dish_harvest_bake@perfect', 'dish_pumpkin_pie@perfect', 'dish_herbal_tea'].map(item => ({ type: 'eat', item }) as FarmCommand), T0);
    expect(c.kitchen.meals.energy).toBe(150);
    // Near full: counted whole against the day, but the Energy stops 50 over Max.
    const full = run(home({ 'dish_harvest_bake@perfect': 1 }, 190), [{ type: 'eat', item: 'dish_harvest_bake@perfect' }], T0);
    expect([full.energy!.value, full.kitchen.meals.energy]).toEqual([250, 90]);
    expect(applyFarmCommands(rules, home({ dish_carrot_cake: 1 }, 200), [{ type: 'eat', item: 'dish_carrot_cake' }], T0)).toMatchObject({ code: 'ENERGY_FULL' });
    // P0's mealValue: the second of a dish is half rounded up, the third nothing; Normal and Good are one dish.
    const t = home({}, 0);
    t.kitchen.meals = { day: '2026-11-22', energy: 0, eaten: { custard_roll: 1 } };
    expect(mealValue(rules, t, 'dish_custard_roll@good', T0)).toBe(23);
    t.kitchen.meals.eaten.custard_roll = 2;
    expect(mealValue(rules, t, 'dish_custard_roll@perfect', T0)).toBe(0);
  });

  it('dish ids and prices follow P0 and the owner’s table', () => {
    expect(dishId('carrot_cake', 0)).toBe('dish_carrot_cake');
    expect(dishId('carrot_cake', 2)).toBe('dish_carrot_cake@perfect');
    expect(parseDish('dish_cabbage_potato_stew@good')).toEqual({ recipe: 'cabbage_potato_stew', quality: 1 });
    expect(parseDish('crop_carrot')).toBeNull();
    expect([0, 1, 2].map(q => sellPrice(rules, dishId('creamy_sea_bass_pot', q)))).toEqual([72, 79, 90]);
    expect(sellPrice(rules, 'crop_carrot')).toBe(12);
    expect(sellPrice(rules, 'dish_ghost')).toBeUndefined();
  });

  it('save and reload: a pot mid-cook, its inputs and the day’s meals survive a JSON round trip and read the same; a malformed kitchen reads as empty', () => {
    let s = run(home({ crop_carrot: 2, 'dish_herbal_tea@good': 1 }, 100), [cook('carrot_cake'), { type: 'eat', item: 'dish_herbal_tea@good' }], T0);
    const pot = s.kitchen.pots[0];
    s = run(s, [{ type: 'cook_inputs', stove: 1, inputs: botInputs(pot.game, 0.3, 5) }], T0 + 4000);
    const reread = withEconomy(JSON.parse(JSON.stringify(s)));
    expect(reread).toEqual(withEconomy(s));
    const a = run(s, [{ type: 'collect_dish', stove: 1 }], pot.ready_at);
    const b = run(reread, [{ type: 'collect_dish', stove: 1 }], pot.ready_at);
    expect(b).toEqual(a);
    expect(kitchenOf(null)).toEqual(kitchenOf({ pots: 'x', meals: { day: 'today' }, upgrades: { oven: 1 }, cook_seq: -1 }));
    const old = { ...emptyFarm() } as Partial<ParcelFarmState>;
    delete old.kitchen;
    expect(withEconomy(old as ParcelFarmState).kitchen).toEqual({ pots: [], upgrades: {}, cook_seq: 0, meals: { day: null, energy: 0, eaten: {} },
      cabinet: {}, cooked: 0, cooked_at: null });
  });

  it('the command shapes: stove 1–8, an id recipe, picks of groups; anything else is refused before it runs', () => {
    expect(parseFarmCommands([{ type: 'cook', stove: 1, recipe: 'carrot_cake', pick: { '@common_fish': 'fish_carp' } }])).toEqual(
      [{ type: 'cook', stove: 1, recipe: 'carrot_cake', pick: { '@common_fish': 'fish_carp' } }]);
    for (const bad of [{ type: 'cook', stove: 0, recipe: 'x' }, { type: 'cook', stove: 9, recipe: 'x' }, { type: 'cook', stove: 1, recipe: 'X!' },
      { type: 'cook', stove: 1, recipe: 'x', pick: { common_fish: 'fish_carp' } }, { type: 'cook_inputs', stove: 1, inputs: 'x' },
      { type: 'cook_inputs', stove: 1, inputs: Array(201).fill(1) }, { type: 'collect_dish' }, { type: 'eat' }])
      expect(parseFarmCommands([bad])).toBeNull();
  });
});

/**
 * SEN-C-225：三张厨房升级蓝图在 Scott 处买（数值表 4.3，所有者 SEN-Q-342）：条件或金币不够不能买、不能重复买、
 * 买到的效果存进存档，读回（重进）仍在；有保温柜后菜先进柜，柜里的能吃、能拿进背包。
 */
describe('kitchen upgrades bought at Scott’s (SEN-C-225)', () => {
  const at = (level: number, coins: number, bag: Record<string, number>) => ({ ...home(bag), level, coins });
  const buy = (upgrade: string): FarmCommand => ({ type: 'buy_kitchen_upgrade', upgrade });

  it('the shipped prices are table 4.3’s: 800 / 1,500 / 3,000 coins, Timber and Stone; SEN-C-777 at Cooking 3 / 6 / 10 (the wing farm Lv8); the cabinet keeps 6', () => {
    expect(k.upgrades).toEqual({
      spice_rack: { coins: 800, items: { wood: 10, stone: 10 }, min_level: 3, cooking: 3 },
      warming_cabinet: { coins: 1500, items: { wood: 20, stone: 15 }, min_level: 3, cooking: 6 },
      extension: { coins: 3000, items: { wood: 40, stone: 30 }, min_level: 8, cooking: 10 },
    });
    expect(k.cabinet).toBe(6);
  });

  it('malformed upgrade rules are refused at start-up', () => {
    const bad = (edit: (r: any) => void) => { const r = raw(); edit(r); return () => parseParcelRules(r); };
    expect(bad(r => { r.kitchen.upgrades.pantry = { coins: 1, items: {}, min_level: 1 }; })).toThrow(/pantry/);
    expect(bad(r => { r.kitchen.upgrades.spice_rack.coins = -1; })).toThrow(/spice_rack/);
    expect(bad(r => { r.kitchen.upgrades.spice_rack.items = { 'Wood!': 1 }; })).toThrow(/spice_rack/);
    expect(bad(r => { r.kitchen.upgrades.extension.min_level = 0; })).toThrow(/extension/);
    expect(bad(r => { r.kitchen.cabinet = 1.5; })).toThrow(/cabinet/);
  });

  it('short of the level, a material or the coins: refused in that order and nothing taken; bought once only', () => {
    const rich = { wood: 99, stone: 99 };
    for (const [s, upgrade, code] of [
      [at(2, 9000, rich), 'spice_rack', 'CONDITION_NOT_MET'], [{ ...at(3, 9000, rich), skills: home({}, 200, 5).skills }, 'warming_cabinet', 'SKILL_LOW'],
      [at(7, 9000, rich), 'extension', 'CONDITION_NOT_MET'], [{ ...at(8, 9000, rich), skills: home({}, 200, 9).skills }, 'extension', 'SKILL_LOW'],
      [at(8, 9000, { wood: 39, stone: 99 }), 'extension', 'NOT_ENOUGH'],
      [at(8, 9000, { wood: 99, stone: 29 }), 'extension', 'NOT_ENOUGH'], [at(8, 2999, rich), 'extension', 'NOT_ENOUGH_COINS'],
      [at(1, 0, {}), 'oven', 'UNKNOWN_UPGRADE'],
    ] as const) {
      const out = applyFarmCommands(rules, s, [buy(upgrade)], T0);
      expect(out, `${upgrade} at Lv${s.level}`).toMatchObject({ ok: false, code });
    }
    const bought = run(at(3, 800, { wood: 10, stone: 10 }), [buy('spice_rack')], T0);
    expect(bought.coins).toBe(0);
    expect(bought.bag.wood ?? 0).toBe(0);
    expect(bought.kitchen.upgrades).toEqual({ spice_rack: T0 });
    const again = { ...bought, coins: 9000, bag: { ...bought.bag, ...rich } };
    expect(applyFarmCommands(rules, again, [buy('spice_rack')], T0 + 1)).toMatchObject({ ok: false, code: 'ALREADY_BUILT' });
    const noHouse = { ...at(3, 900, rich), buildings: [], house: null };
    expect(upgradeRefusal(k, noHouse, 'spice_rack', false, rules)).toEqual({ code: 'NO_HOUSE' });
  });

  it('the effects are saved with the farm: after a JSON round trip (re-entering) the second stove, the rack dishes, the 150 cap and the cabinet are still there', () => {
    const s = run(at(8, 5300, { wood: 70, stone: 55, crop_potato: 2, wild_herb: 1, crop_carrot: 2 }),
      [buy('spice_rack'), buy('warming_cabinet'), buy('extension')], T0);
    const reread = withEconomy(JSON.parse(JSON.stringify(s)));
    expect(reread.kitchen.upgrades).toEqual({ spice_rack: T0, warming_cabinet: T0, extension: T0 });
    expect(cabinetCap(k, reread)).toBe(6);
    const cooking = run(reread, [cook('herb_roast_potatoes', 1), cook('carrot_cake', 2)], T0 + 1000);
    expect(cooking.kitchen.pots.map(p => [p.stove, p.recipe])).toEqual([[1, 'herb_roast_potatoes'], [2, 'carrot_cake']]);
    expect(cooking.kitchen.pots[0].game).toMatchObject({ kind: 'chop', perfect_ms: k.games.chop.perfect_ms + k.games.chop.rack.perfect_ms });
    // The collected dish goes into the cabinet, and the cabinet survives a round trip too.
    const pot = cooking.kitchen.pots[1];
    const done = run(cooking, [{ type: 'collect_dish', stove: 2 }], pot.ready_at);
    const dish = dishId('carrot_cake', judgeGame(pot.game, []).tier);
    expect(done.kitchen.cabinet).toEqual({ [dish]: 1 });
    expect(done.bag[dish]).toBeUndefined();
    expect(withEconomy(JSON.parse(JSON.stringify(done))).kitchen.cabinet).toEqual({ [dish]: 1 });
    const taken = run(done, [{ type: 'cabinet_take', item: dish }], pot.ready_at);
    expect([taken.kitchen.cabinet, taken.bag[dish]]).toEqual([{}, 1]);
  });

  it('a malformed cabinet reads as empty, dish ids only', () => {
    expect(kitchenOf({ cabinet: { dish_carrot_cake: 2, crop_carrot: 1, 'dish_herbal_tea@good': 0, dish_ghost: 1.5 } }).cabinet).toEqual({ dish_carrot_cake: 2 });
    expect(kitchenOf({ cabinet: [1] }).cabinet).toEqual({});
  });

  it('the command shapes: an upgrade name, eat from the cabinet, Take one; anything else is refused before it runs', () => {
    expect(parseFarmCommands([{ type: 'buy_kitchen_upgrade', upgrade: 'spice_rack', coins: 0 }, { type: 'eat', item: 'dish_x', from: 'cabinet' },
      { type: 'eat', item: 'dish_x', from: 'bag' }, { type: 'cabinet_take', item: 'dish_x' }])).toEqual([{ type: 'buy_kitchen_upgrade', upgrade: 'spice_rack' },
      { type: 'eat', item: 'dish_x', from: 'cabinet' }, { type: 'eat', item: 'dish_x' }, { type: 'cabinet_take', item: 'dish_x' }]);
    for (const bad of [{ type: 'buy_kitchen_upgrade' }, { type: 'buy_kitchen_upgrade', upgrade: 'x'.repeat(65) }, { type: 'eat', item: 'dish_x', from: 'pot' },
      { type: 'cabinet_take' }, { type: 'cabinet_take', item: 3 }])
      expect(parseFarmCommands([bad])).toBeNull();
  });
});

/**
 * 客户端和服务端同一套厨房规则：tests/dynamic_farm/fixtures/kitchen_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_kitchen.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-224 the client runs the same kitchen cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'kitchen_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(45));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(shipped, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, bag: r.state.bag, energy: r.state.energy, coins: r.state.coins, kitchen: r.state.kitchen }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});

describe('C-224 every shared minigame plan and judgement (cook_game_cases.json)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'cook_game_cases.json'), 'utf8'));
  it('covers every recipe with and without the spice rack', () => {
    expect(new Set(shared.games.map((g: { recipe: string }) => g.recipe))).toEqual(new Set(Object.keys(k.recipes)));
    expect(shared.games.length).toBe(Object.keys(k.recipes).length * 4);
  });
  it('the plans and results are the server’s', async () => {
    const { planGame } = await import('../../src/parcels/cook_games.js');
    for (const g of shared.games) {
      expect(planGame(k.games, g.kind, g.content, g.seed)).toEqual(g.plan);
      for (const r of g.runs) expect(judgeGame(g.plan as CookPlan, r.inputs)).toEqual(r.result);
    }
  });
});

/** 走 HTTP：开锅、读档（重进）、上报输入、出锅、吃菜都按存下的存档来，重进前后一致。 */
describe('kitchen over HTTP (C-224)', () => {
  const content = loadContent(DEFAULT_CONTENT_DIR);
  const CV = contentVersion(DEFAULT_CONTENT_DIR);
  const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
  const A = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
  let clock = T0;
  let app: FastifyInstance;
  let parcelStore: MemoryParcelStore;
  beforeEach(async () => {
    clock = T0;
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: CV });
    parcelStore = new MemoryParcelStore(id => store.displayNameOf(id));
    app = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock, realtimeEnabled: false,
      parcels: { store: parcelStore, rules, reselect: false } });
  });
  afterEach(async () => { await app.close(); });
  const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

  it('cook, leave and come back, report the inputs, collect: the dish is the one the saved plan and inputs give', async () => {
    const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register', payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
    const token = res.json().token;
    expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: 'sf-dynamic-farm-20261118-r4', ...A } })).statusCode).toBe(201);
    await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) });
    const send = (base_version: number, commands: object[]) =>
      app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token), payload: { base_version, commands } });
    // The welcome gift has no carrots to cook with: refused for the ingredient.
    expect((await send(1, [{ type: 'place_house', x: 9, y: 9 }, { type: 'cook', stove: 1, recipe: 'carrot_cake' }])).json()).toMatchObject({ code: 'NOT_ENOUGH', index: 1 });
    expect((await send(1, [{ type: 'place_house', x: 9, y: 9 }])).statusCode).toBe(200);
    // Herbal Tea with gathered herbs (three flowers).
    let version = 2;
    for (const [i, cell] of ['41,7', '42,9', '40,11'].entries()) {
      const r = await send(version, [{ type: 'gather', object: `${A.parcel_id}:outer-groves-v2:wild_pz_flower_20:${cell}:0` }]);
      expect(r.statusCode, `gather ${i}`).toBe(200);
      version += 1;
    }
    const started = await send(version, [{ type: 'cook', stove: 1, recipe: 'herbal_tea' }]);
    expect(started.statusCode).toBe(200);
    version += 1;
    const reread = (await app.inject({ method: 'GET', url: '/v1/parcels/mine', headers: bearer(token) })).json().parcel;
    expect(reread.farm.kitchen).toEqual(started.json().parcel.farm.kitchen);
    const pot = reread.farm.kitchen.pots[0];
    const inputs = botInputs(pot.game, 0, 3);
    // Reported once the round is over (the server takes no input later than the pot has been on the stove).
    clock = pot.started_at + pot.game.duration_ms;
    expect((await send(version, [{ type: 'cook_inputs', stove: 1, inputs }])).statusCode).toBe(200);
    version += 1;
    clock = pot.ready_at - 1;
    expect((await send(version, [{ type: 'collect_dish', stove: 1 }])).json()).toMatchObject({ code: 'NOT_READY' });
    clock = pot.ready_at;
    const done = await send(version, [{ type: 'collect_dish', stove: 1 }]);
    const dish = dishId('herbal_tea', judgeGame(pot.game, inputs).tier);
    expect(done.json().parcel.farm.bag[dish]).toBe(1);
    expect(done.json().parcel.farm.kitchen.pots).toEqual([]);
  });
  it('SEN-C-225: buy the spice rack at Scott’s, re-read the farm (re-entering): it is still there, and a second buy is refused', async () => {
    const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register', payload: { email: 'bo@example.com', password: 'correct horse', display_name: 'Bo' } });
    const { token, player_id } = res.json();
    expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: 'sf-dynamic-farm-20261118-r4', ...A } })).statusCode).toBe(201);
    await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) });
    const send = (base_version: number, commands: object[]) =>
      app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token), payload: { base_version, commands } });
    expect((await send(1, [{ type: 'place_house', x: 9, y: 9 }])).statusCode).toBe(200);
    // A farm at Lv3 and Cooking 3 (SEN-C-777) with 799 coins and the materials (reaching Lv3 by play is parcels.test.ts's; here the save is
    // set up directly).
    const seeded = await parcelStore.updateFarm(player_id, 2, f => ({ ok: true, state: { ...f, level: 3, coins: 799, bag: { ...f.bag, wood: 10, stone: 10 },
      skills: { xp: { cooking: cookingXp(3) }, firsts: [] } } }), clock);
    expect(seeded.kind).toBe('applied');
    const short = await send(3, [{ type: 'buy_kitchen_upgrade', upgrade: 'spice_rack' }]);
    expect(short.statusCode).toBe(422);
    expect(short.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', detail: { coins: 799, need: 800 }, parcel: { farm_version: 3, farm: { kitchen: { upgrades: {} } } } });
    await parcelStore.updateFarm(player_id, 3, f => ({ ok: true, state: { ...f, coins: 800 } }), clock);
    const bought = await send(4, [{ type: 'buy_kitchen_upgrade', upgrade: 'spice_rack' }]);
    expect(bought.statusCode).toBe(200);
    expect(bought.json().parcel.farm).toMatchObject({ coins: 0, kitchen: { upgrades: { spice_rack: clock } } });
    expect(bought.json().parcel.farm.bag.wood).toBeUndefined();
    clock += 60_000;
    const reread = (await app.inject({ method: 'GET', url: '/v1/parcels/mine', headers: bearer(token) })).json().parcel;
    expect(reread.farm.kitchen.upgrades).toEqual({ spice_rack: T0 });
    await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) });
    const again = await send(reread.farm_version, [{ type: 'buy_kitchen_upgrade', upgrade: 'spice_rack' }]);
    expect(again.json()).toMatchObject({ code: 'ALREADY_BUILT', parcel: { farm: { kitchen: { upgrades: { spice_rack: T0 } } } } });
  });
});
