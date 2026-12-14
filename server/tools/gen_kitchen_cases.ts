/**
 * C-224：生成厨房和烹饪小游戏的共用用例，两端各跑一遍，都要等于文件里记的结果：
 * - tests/dynamic_farm/fixtures/kitchen_cases.json：开锅、上报输入、出锅、吃菜、卖菜的命令用例，SEN-C-225 买厨房升级、保温柜存菜
 *   （server/test/parcels/kitchen.test.ts、tests/dynamic_farm/test_kitchen.gd）；
 * - tests/dynamic_farm/fixtures/cook_game_cases.json：15 道菜 × 有无调料架 × 种子的局面，各配三档自动玩家的输入和判定结果
 *   （server/test/parcels/cook_games.test.ts、tests/dynamic_farm/test_kitchen.gd），用来核对客户端和服务端生成的局面、判定逐条一致。
 * 改了 kitchen.ts、cook_games.ts 或 dynamic_farm.json 的 kitchen 后重新生成，再逐条核对差异：
 *   pnpm --dir server exec tsx tools/gen_kitchen_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { judgeGame, planGame } from '../src/parcels/cook_games.js';
import { nextRollover } from '../src/parcels/energy.js';
import { applyFarmCommands, emptyFarm, welcome, type FarmCommand, type ParcelFarmState } from '../src/parcels/farm.js';
import { gameOf, type KitchenRules } from '../src/parcels/kitchen.js';
import { hash32 } from '../src/parcels/requests.js';
import { loadParcelRules } from '../src/parcels/rules.js';
import { botInputs } from './cook_bot.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const k = rules.kitchen as KitchenRules;
/** 太平洋时间 11-22 晚 8 点（玩家日 2026-11-22，凌晨 4 点换日）。 */
const T0 = 1795406400000;
const FIXTURES = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures');

const saved = <T>(x: T): T => JSON.parse(JSON.stringify(x));
/**
 * 进过农场、盖了小屋的农场；bag 里加 extra，kitchen 可以覆盖。SEN-C-754（R6）：烹饪农场 3 级开，所以是 3 级的农场，
 * 体力默认满（3 级 230）。SEN-C-777：菜谱按档次开（烹饪 1 / 3 / 10），默认烹饪 10 级，三档都能做。
 */
const HOME_LEVEL = 3;
const FULL = rules.energy.max_base + rules.energy.per_level * (HOME_LEVEL - 1);
/** 烹饪到 level 级要的累计经验。 */
const cookingXp = (level: number): number => level <= 1 ? 0 : rules.skills!.list.cooking.xp[level - 2];
function home(bag: Record<string, number> = {}, kitchen: Partial<ParcelFarmState['kitchen']> = {}, energy = FULL, cooking = 10): ParcelFarmState {
  const s = welcome(rules, emptyFarm(), T0 - 3_600_000)!;
  const placed = applyFarmCommands(rules, s, [{ type: 'place_building', building: 'cottage', x: 10, y: 10, rotation: 0 }], T0 - 3_600_000);
  if (!placed.ok) throw new Error(placed.code);
  const out = placed.state;
  out.level = HOME_LEVEL;
  out.bag = { hoe_starter: 1, ...bag };
  out.energy = { value: energy, at: T0, rested_on: null };
  out.kitchen = { ...out.kitchen, ...kitchen };
  out.skills = { xp: { cooking: cookingXp(cooking) }, firsts: [] };
  return saved(out);
}
const run = (s: ParcelFarmState, commands: FarmCommand[], now: number): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now);
  if (!out.ok) throw new Error(`${out.code} ${JSON.stringify(out.detail)}`);
  return out.state;
};
const UP = (...ups: string[]) => Object.fromEntries(ups.map(u => [u, T0 - 86_400_000]));

interface Case { name: string; farm: ParcelFarmState; commands: FarmCommand[]; now: number; expect?: unknown }
const cases: Case[] = [];
const add = (name: string, farm: ParcelFarmState, commands: FarmCommand[], now: number) => cases.push({ name, farm: saved(farm), commands, now });

// ------------------------------------------------------------------ 开锅
const cook = (recipe: string, stove = 1, pick?: Record<string, string>): FarmCommand =>
  ({ type: 'cook', stove, recipe, ...(pick ? { pick } : {}) }) as FarmCommand;
add('Carrot Cake on the one stove: two carrots taken, the pot has the chop plan from the server seed', home({ crop_carrot: 3 }), [cook('carrot_cake')], T0);
add('one carrot is not enough for Carrot Cake: refused, nothing taken', home({ crop_carrot: 1 }), [cook('carrot_cake')], T0);
add('no cottage, no kitchen: refused', (() => { const s = home({ crop_carrot: 2 }); s.buildings = []; s.house = null; return s; })(), [cook('carrot_cake')], T0);
add('a spice-rack dish without the spice rack is locked', home({ crop_potato: 2, wild_herb: 1 }), [cook('herb_roast_potatoes')], T0);
add('with the spice rack it cooks, and its chop windows are wider', home({ crop_potato: 2, wild_herb: 1 }, { upgrades: UP('spice_rack') }), [cook('herb_roast_potatoes')], T0);
add('stove 2 needs the kitchen extension', home({ crop_carrot: 4 }), [cook('carrot_cake', 2)], T0);
add('with the extension two pots cook at once', home({ crop_carrot: 4, egg: 1, crop_wheat: 1 }, { upgrades: UP('extension') }),
  [cook('carrot_cake', 1), cook('egg_pancake', 2)], T0);
add('a busy stove is refused with its ready time', home({ crop_carrot: 4 }), [cook('carrot_cake'), cook('carrot_cake')], T0);
add('an extension dish without the extension is locked', home({ crop_pumpkin: 1, egg: 1, crop_wheat: 1 }), [cook('pumpkin_pie')], T0);
add('Pumpkin Pie with the extension: Add in Order with five steps, the tier-3 windows', home({ crop_pumpkin: 1, egg: 1, crop_wheat: 1 }, { upgrades: UP('extension') }),
  [cook('pumpkin_pie')], T0);
add('any common fish: the one asked for is used', home({ fish_crucian: 1, fish_carp: 2 }), [cook('grilled_fish', 1, { '@common_fish': 'fish_carp' })], T0);
add('any common fish, none asked for: the cheapest that is there', home({ fish_carp: 1, fish_mullet: 3 }), [cook('grilled_fish')], T0);
add('a fine fish is not a common fish', home({ fish_perch: 1 }), [cook('grilled_fish', 1, { '@common_fish': 'fish_perch' })], T0);
add('no common fish at all: refused naming the group', home({ fish_perch: 1 }), [cook('grilled_fish')], T0);
add('Fresh Fish Soup: the fish and the vegetable become steps of the order game', home({ fish_crucian: 1, crop_potato: 1, crop_carrot: 1 }),
  [cook('fresh_fish_soup', 1, { '@vegetable': 'crop_potato' })], T0);
add('an unknown recipe is refused', home({ crop_carrot: 2 }), [cook('mystery_stew')], T0);
add('cooking costs no Energy, even with none left', home({ wild_herb: 3 }, {}, 0), [cook('herbal_tea')], T0);
add('SEN-C-754: below farm Lv3 there is no cooking yet', (() => { const s = home({ crop_carrot: 3 }); s.level = 2; return s; })(), [cook('carrot_cake')], T0);
// SEN-C-777（最终版第 8 节）：菜谱按档次开，二档烹饪 3 级、三档 10 级；新菜生菜沙拉、豌豆汤、甜菜汤是一档。
add('SEN-C-777: Cooking 2 cooks a tier-1 dish', home({ crop_carrot: 2 }, {}, FULL, 2), [cook('carrot_cake')], T0);
add('SEN-C-777: Cooking 2: a tier-2 dish is refused (SKILL_LOW, Cooking 3)', home({ egg: 2, milk: 1 }, {}, FULL, 2), [cook('custard_roll')], T0);
add('SEN-C-777: Cooking 3 cooks a tier-2 dish', home({ egg: 2, milk: 1 }, {}, FULL, 3), [cook('custard_roll')], T0);
add('SEN-C-777: Cooking 9: a tier-3 dish is refused even with the extension (SKILL_LOW, Cooking 10)',
  home({ crop_pumpkin: 1, egg: 1, crop_wheat: 1 }, { upgrades: UP('extension') }, FULL, 9), [cook('pumpkin_pie')], T0);
add('SEN-C-777: Lettuce Salad, one lettuce, a chop game', home({ crop_lettuce: 1 }, {}, FULL, 1), [cook('lettuce_salad')], T0);
add('SEN-C-777: Pea Soup, two peas, an order game', home({ crop_pea: 2 }, {}, FULL, 1), [cook('pea_soup')], T0);
add('SEN-C-777: Beet Soup, two beets, an order game', home({ crop_beet: 2 }, {}, FULL, 1), [cook('beet_soup')], T0);

// ------------------------------------------------------------------ 玩、出锅
/** 开好一锅后的农场，和那一锅三档自动玩家的输入。 */
function cooking(recipe: string, bag: Record<string, number>, kitchen: Partial<ParcelFarmState['kitchen']> = {}) {
  const s = run(home(bag, kitchen), [cook(recipe)], T0);
  const pot = s.kitchen.pots[0];
  return { s, pot, inputs: [0, 0.5, 1].map(skill => botInputs(pot.game, skill, hash32(`case:${recipe}:${skill}`))) };
}
for (const [recipe, bag] of [['carrot_cake', { crop_carrot: 2 }], ['herbal_tea', { wild_herb: 3 }], ['cabbage_potato_stew', { crop_cabbage: 1, crop_potato: 1 }]] as const) {
  const c = cooking(recipe, bag);
  const names = ['a sharp player', 'a fair player', 'a sloppy player'];
  c.inputs.forEach((inputs, i) => add(`${recipe}: ${names[i]}'s inputs are replayed by the server when the pot is collected`, c.s,
    [{ type: 'cook_inputs', stove: 1, inputs } as FarmCommand, { type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at));
  add(`${recipe}: not ready one millisecond early`, c.s, [{ type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at - 1);
  add(`${recipe}: nothing reported (left mid-game) is judged as no inputs`, c.s, [{ type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at + 60_000);
}
{
  const c = cooking('carrot_cake', { crop_carrot: 2 });
  add('inputs are taken once: a second report is refused', c.s,
    [{ type: 'cook_inputs', stove: 1, inputs: c.inputs[0] } as FarmCommand, { type: 'cook_inputs', stove: 1, inputs: [] } as FarmCommand], c.pot.ready_at);
  add('inputs later than the pot has been cooking are dropped (a whole round sent at once right after cooking)', c.s,
    [{ type: 'cook_inputs', stove: 1, inputs: c.inputs[0] } as FarmCommand], T0 + 2500);
  add('inputs of the wrong shape are dropped, the rest kept', c.s,
    [{ type: 'cook_inputs', stove: 1, inputs: [1000, 'x', [1, 2], -5, 2000.5, 3000] } as FarmCommand], T0 + 5000);
  add('no pot on the stove: inputs and collecting are refused', home(), [{ type: 'collect_dish', stove: 1 } as FarmCommand], T0);
}
{
  const c = cooking('herb_roast_potatoes', { crop_potato: 2, wild_herb: 1 }, { upgrades: UP('spice_rack') });
  add('spice rack: the sharp player is judged on the wider windows saved with the pot', c.s,
    [{ type: 'cook_inputs', stove: 1, inputs: c.inputs[0] } as FarmCommand, { type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at);
}

// ------------------------------------------------------------------ 吃菜
const eat = (item: string): FarmCommand => ({ type: 'eat', item }) as FarmCommand;
add('a Normal tier-1 dish gives 20 Energy', home({ dish_carrot_cake: 1 }, {}, 100), [eat('dish_carrot_cake')], T0);
add('SEN-C-777: Lettuce Salad and Pea Soup give 20, Beet Soup 30 (its own Energy)', home({ dish_lettuce_salad: 1, dish_pea_soup: 1, dish_beet_soup: 1 }, {}, 0),
  [eat('dish_lettuce_salad'), eat('dish_pea_soup'), eat('dish_beet_soup')], T0);
add('SEN-C-777: a Perfect Beet Soup gives 40', home({ 'dish_beet_soup@perfect': 1 }, {}, 100), [eat('dish_beet_soup@perfect')], T0);
add('a Perfect tier-3 dish gives 90 Energy, counted 90 of the 100 a day', home({ 'dish_harvest_bake@perfect': 1 }, {}, 100), [eat('dish_harvest_bake@perfect')], T0);
add('the same dish again the same day gives half (rounded up), a third gives nothing but is eaten',
  home({ 'dish_custard_roll@good': 3 }, {}, 0), [eat('dish_custard_roll@good'), eat('dish_custard_roll@good'), eat('dish_custard_roll@good')], T0);
add('Normal and Good of one dish count as the same dish', home({ dish_herbal_tea: 1, 'dish_herbal_tea@good': 1 }, {}, 0),
  [eat('dish_herbal_tea'), eat('dish_herbal_tea@good')], T0);
add('the day stops at 100: a meal past it gives only what is left', home({ 'dish_harvest_bake@perfect': 1, 'dish_pumpkin_pie@good': 1 }, {}, 0),
  [eat('dish_harvest_bake@perfect'), eat('dish_pumpkin_pie@good')], T0);
add('at 100 eaten a dish still goes but gives nothing', home({ 'dish_harvest_bake@perfect': 1, dish_herbal_tea: 1 }, { meals: { day: '2026-11-22', energy: 100, eaten: { grilled_fish: 2 } } }, 50),
  [eat('dish_herbal_tea')], T0);
add('with the warming cabinet the day stops at 150', home({ 'dish_harvest_bake@perfect': 1, 'dish_pumpkin_pie@good': 1 }, { upgrades: UP('warming_cabinet') }, 0),
  [eat('dish_harvest_bake@perfect'), eat('dish_pumpkin_pie@good')], T0);
add('a new player day starts the count again', home({ 'dish_harvest_bake@perfect': 1 }, { meals: { day: '2026-11-22', energy: 100, eaten: { harvest_bake: 2 } } }, 0),
  [eat('dish_harvest_bake@perfect')], nextRollover(rules, T0));
add('a meal may go 50 over Max Energy, no further', home({ 'dish_harvest_bake@perfect': 1 }, {}, FULL - 10), [eat('dish_harvest_bake@perfect')], T0);
add('at full Energy nothing can be eaten', home({ dish_carrot_cake: 1 }, {}, FULL), [eat('dish_carrot_cake')], T0);
add('above Max after a meal: still full, refused', home({ dish_carrot_cake: 2 }, {}, FULL - 10), [eat('dish_carrot_cake'), eat('dish_carrot_cake')], T0);
add('a carrot is not a dish', home({ crop_carrot: 1 }, {}, 100), [eat('crop_carrot')], T0);
add('a dish not in the bag cannot be eaten', home({}, {}, 100), [eat('dish_carrot_cake@perfect')], T0);
add('dish ids that are not recipes are not edible', home({ 'dish_ghost@perfect': 1 }, {}, 100), [eat('dish_ghost@perfect')], T0);

// ------------------------------------------------------------------ 卖菜
const sell = (item: string, count: number): FarmCommand => ({ type: 'sell', item, count }) as FarmCommand;
add('dishes sell at Jasmine’s for the recipe price of their quality', home({ dish_custard_roll: 1, 'dish_custard_roll@good': 1, 'dish_custard_roll@perfect': 2 }),
  [sell('dish_custard_roll', 1), sell('dish_custard_roll@good', 1), sell('dish_custard_roll@perfect', 2)], T0);

// ------------------------------------------------------------------ SEN-C-225 厨房升级（在 Scott 处买）
const buy = (upgrade: string): FarmCommand => ({ type: 'buy_kitchen_upgrade', upgrade }) as FarmCommand;
/** 农场 level 级、手里 coins 金币，bag 里另加的东西（木材、石头），烹饪 cooking 级。 */
function ready(level: number, coins: number, bag: Record<string, number> = {}, kitchen: Partial<ParcelFarmState['kitchen']> = {}, cooking = 10): ParcelFarmState {
  const s = home(bag, kitchen, FULL, cooking);
  s.level = level;
  s.coins = coins;
  return s;
}
add('the spice rack at Lv3: 800 coins, 10 Timber and 10 Stone taken, built at once', ready(3, 900, { wood: 12, stone: 10 }), [buy('spice_rack')], T0);
add('the spice rack below Lv3 is refused naming the level', ready(2, 900, { wood: 12, stone: 10 }), [buy('spice_rack')], T0);
add('short of Timber: refused, nothing taken', ready(3, 900, { wood: 6, stone: 10 }), [buy('spice_rack')], T0);
add('short of Stone after Timber: refused naming Stone', ready(3, 900, { wood: 10, stone: 9 }), [buy('spice_rack')], T0);
add('short of coins: refused after the materials', ready(3, 799, { wood: 10, stone: 10 }), [buy('spice_rack')], T0);
add('a kitchen upgrade can be bought once', ready(3, 900, { wood: 10, stone: 10 }, { upgrades: UP('spice_rack') }), [buy('spice_rack')], T0);
add('bought twice in one batch: the second is refused and the batch with it', ready(3, 2000, { wood: 30, stone: 30 }), [buy('spice_rack'), buy('spice_rack')], T0);
add('no cottage, no kitchen to upgrade', (() => { const s = ready(3, 900, { wood: 10, stone: 10 }); s.buildings = []; s.house = null; return s; })(),
  [buy('spice_rack')], T0);
add('an unknown upgrade is refused', ready(5, 9000, { wood: 99, stone: 99 }), [buy('pantry')], T0);
// SEN-C-777（最终版第 8 节）：厨房升级按烹饪等级开：调料架 3、保温柜 6、扩建 10（还要农场 8 级）。
add('SEN-C-777: the spice rack at Cooking 2 is refused naming Cooking 3', ready(3, 900, { wood: 12, stone: 10 }, {}, 2), [buy('spice_rack')], T0);
add('SEN-C-777: the warming cabinet needs Cooking 6', ready(3, 5000, { wood: 99, stone: 99 }, {}, 5), [buy('warming_cabinet')], T0);
add('SEN-C-777: the warming cabinet at farm Lv3 and Cooking 6', ready(3, 5000, { wood: 99, stone: 99 }, {}, 6), [buy('warming_cabinet')], T0);
add('SEN-C-777: the kitchen wing needs farm Lv8', ready(7, 5000, { wood: 99, stone: 99 }), [buy('extension')], T0);
add('SEN-C-777: the kitchen wing needs Cooking 10 too', ready(8, 5000, { wood: 99, stone: 99 }, {}, 9), [buy('extension')], T0);
add('at Lv8 and Cooking 10 all three in any order: 5,300 coins, 70 Timber, 55 Stone', ready(8, 5300, { wood: 70, stone: 55 }),
  [buy('extension'), buy('spice_rack'), buy('warming_cabinet')], T0);
add('the kitchen wing just bought: the second stove cooks in the same batch', ready(8, 3000, { wood: 40, stone: 30, crop_carrot: 4 }),
  [buy('extension'), cook('carrot_cake', 1), cook('carrot_cake', 2)], T0);

// ------------------------------------------------------------------ SEN-C-225 保温柜存菜
{
  const c = cooking('carrot_cake', { crop_carrot: 2 }, { upgrades: UP('warming_cabinet') });
  add('with the warming cabinet a collected dish goes into the cabinet', c.s,
    [{ type: 'cook_inputs', stove: 1, inputs: c.inputs[0] } as FarmCommand, { type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at);
  const full = saved(c.s);
  full.kitchen.cabinet = { dish_herbal_tea: 4, 'dish_grilled_fish@good': 2 };
  add('a full cabinet (6): the dish goes into the bag', full, [{ type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at);
}
{
  const c = cooking('carrot_cake', { crop_carrot: 2 });
  add('without the warming cabinet the dish goes into the bag as before', c.s, [{ type: 'collect_dish', stove: 1 } as FarmCommand], c.pot.ready_at);
}
const stocked = (energy: number) => home({}, { upgrades: UP('warming_cabinet'), cabinet: { 'dish_custard_roll@good': 2, dish_herbal_tea: 1 } }, energy);
add('eat from the cabinet: one taken from the cabinet, the Energy as from the bag', stocked(100),
  [{ type: 'eat', item: 'dish_custard_roll@good', from: 'cabinet' } as FarmCommand], T0);
add('eating from the cabinet counts against the same day and the same dish', stocked(0),
  [{ type: 'eat', item: 'dish_custard_roll@good', from: 'cabinet' } as FarmCommand, { type: 'eat', item: 'dish_custard_roll@good', from: 'cabinet' } as FarmCommand], T0);
add('a dish only in the bag is not in the cabinet', home({ dish_carrot_cake: 1 }, { upgrades: UP('warming_cabinet') }, 100),
  [{ type: 'eat', item: 'dish_carrot_cake', from: 'cabinet' } as FarmCommand], T0);
add('Take one: a cabinet dish into the bag', stocked(100), [{ type: 'cabinet_take', item: 'dish_herbal_tea' } as FarmCommand], T0);
add('Take one of a dish the cabinet does not hold is refused', stocked(100), [{ type: 'cabinet_take', item: 'dish_carrot_cake' } as FarmCommand], T0);

// ------------------------------------------------------------------ 结果
for (const c of cases) {
  const r = applyFarmCommands(rules, saved(c.farm), c.commands, c.now);
  c.expect = r.ok ? { ok: true, bag: r.state.bag, energy: r.state.energy, coins: r.state.coins, kitchen: r.state.kitchen }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
}
writeFileSync(path.join(FIXTURES, 'kitchen_cases.json'), `${JSON.stringify({
  _note: 'C-224 kitchen: cooking on the cottage stoves, reporting a minigame’s inputs, collecting (the server replays the inputs on the pot’s saved plan), eating (the day’s cap, the same dish halving, 50 over Max), selling dishes; SEN-C-225 buying the kitchen upgrades at Scott’s and the warming cabinet keeping dishes. SEN-C-777: dishes open by tier at Cooking 1 / 3 / 10, the upgrades at Cooking 3 / 6 / 10 (the wing at farm Lv8), Lettuce Salad, Pea Soup and Beet Soup (30 Energy). Each case runs through server/src/parcels/farm.ts (server/test/parcels/kitchen.test.ts) and modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_kitchen.gd); both must give `expect`. Generated by server/tools/gen_kitchen_cases.ts with the owner’s numbers (SEN-Q-342).',
  cases,
}, null, 1)}\n`);

// ------------------------------------------------------------------ 局面和判定
const games: unknown[] = [];
for (const [recipe, rec] of Object.entries(k.recipes)) {
  const kind = gameOf(k, rec)!;
  const put = (x: string) => x.startsWith('@') ? k.groups[x.slice(1)][1] : x;
  for (const rack of [false, true]) {
    for (const n of [0, 1]) {
      const content = { tier: rec.tier, rack, steps: rec.steps?.map(put), stages: rec.stages, bars: rec.bars?.map(put) };
      const seed = hash32(`game:${recipe}:${rack}:${n}`);
      const plan = planGame(k.games, kind, content, seed);
      const runs = [0, 0.5, 1].map(skill => {
        const inputs = botInputs(plan, skill, hash32(`bot:${recipe}:${rack}:${n}:${skill}`));
        return { inputs, result: judgeGame(plan, inputs) };
      });
      games.push({ recipe, kind, content: JSON.parse(JSON.stringify(content)), seed, plan, runs });
    }
  }
}
writeFileSync(path.join(FIXTURES, 'cook_game_cases.json'), `${JSON.stringify({
  _note: 'C-224 cooking minigames: for every recipe, with and without the spice rack, two seeds: the plan made from the seed (server/src/parcels/cook_games.ts planGame) and three bot players’ inputs (sharp, fair, sloppy; server/tools/cook_bot.ts) with the judged result. modules/dynamic_farm/cook_games.gd must make the same plans and results (tests/dynamic_farm/test_kitchen.gd). Generated by server/tools/gen_kitchen_cases.ts.',
  games,
})}\n`);
console.log(`${cases.length} kitchen cases, ${games.length} game plans`);
