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
import { dishId, gameOf, kitchenOf, mealValue, parseDish, sellPrice } from '../../src/parcels/kitchen.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { botInputs } from '../../tools/cook_bot.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const k = rules.kitchen!;
const T0 = 1795406400000;
const raw = () => JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));

function home(bag: Record<string, number> = {}, energy = 200): ParcelFarmState {
  const s = welcome(rules, emptyFarm(), T0 - 3_600_000)!;
  const placed = applyFarmCommands(rules, s, [{ type: 'place_building', building: 'cottage', x: 10, y: 10, rotation: 0 }], T0 - 3_600_000);
  if (!placed.ok) throw new Error(placed.code);
  return { ...placed.state, bag: { ...bag }, energy: { value: energy, at: T0, rested_on: null } };
}
const run = (s: ParcelFarmState, commands: FarmCommand[], now: number): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now);
  if (!out.ok) throw new Error(`${out.code} ${JSON.stringify(out.detail)}`);
  return out.state;
};
const cook = (recipe: string, stove = 1): FarmCommand => ({ type: 'cook', stove, recipe });

describe('kitchen rules (C-224)', () => {
  it('the shipped rules: 15 recipes from the owner’s table, 6 Add in Order, 6 Heat Control, 3 Chop Rhythm (SEN-Q-360 table ⑤)', () => {
    const by = (kind: string) => Object.keys(k.recipes).filter(id => gameOf(k, k.recipes[id]) === kind);
    expect(by('order')).toEqual(['cabbage_potato_stew', 'corn_cake', 'creamy_carrot_soup', 'fresh_fish_soup', 'pumpkin_pie', 'creamy_sea_bass_pot']);
    expect(by('heat')).toEqual(['egg_pancake', 'grilled_fish', 'herbal_tea', 'custard_roll', 'herb_grilled_fish', 'pan_fried_fish']);
    expect(by('chop')).toEqual(['carrot_cake', 'herb_roast_potatoes', 'harvest_bake']);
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
      cooked: 0, cooked_at: null });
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
 * 客户端和服务端同一套厨房规则：tests/dynamic_farm/fixtures/kitchen_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_kitchen.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-224 the client runs the same kitchen cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'kitchen_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(45));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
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
  beforeEach(async () => {
    clock = T0;
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: CV });
    app = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock, realtimeEnabled: false,
      parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false } });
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
});
