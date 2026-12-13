/**
 * 北滩披萨店第一批（SEN-C-753；所有者 SEN-Q-1201 选 A，C-748 最终版第 13 节、SEN-C-745 的 24 件）：披萨等级和经验、
 * 按等级开的料、食谱和猜单 / 点名单 / 变体单、图鉴记录、前 3 次提示的次数、摆法判分、一班扣 40 体力、农场的东西进不了店。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, welcome, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { bakeModel, contentLevel, emptyPizza, GRID_CELLS, leftCell, openOf, orderCoins, orderXp, scorePizza, type BakeRecord,
  type HalfKey, type Oven, type PizzaOrder, type PizzaRules, type PizzaState, type PizzaSubmission } from '../../src/parcels/pizza.js';
import { decayOf, judgeKinds, levelOfXp, moreClue, pickVariant, placementOf, shiftSizeAt, strokePlacement, strokeSweep, wholeOnly, withWord,
  type Piece, type RecipeLog, type Stroke } from '../../src/parcels/pizza_skill.js';
import { loadParcelRules, parseParcelRules, RULES_FILE, type ParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const RAW = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, RULES_FILE), 'utf8'));
const p = rules.pizza as PizzaRules;
const T0 = Date.UTC(2026, 11, 12, 20);
const DAY = 86_400_000;
const PARCEL = 'p-3512001';

const withPizza = (patch: Record<string, unknown>): ParcelRules =>
  parseParcelRules({ ...structuredClone(RAW), pizza: { ...structuredClone(RAW.pizza), ...patch } });
/** 只出某一类订单（mystery = 猜单或变体单），小费全 0。 */
const only = (kind: 'plain' | 'named' | 'mystery', extra: Record<string, unknown> = {}): ParcelRules => withPizza({
  orders: { ...RAW.pizza.orders, kinds: { plain: kind === 'plain' ? 1 : 0.000001, named: kind === 'named' ? 1 : 0, mystery: kind === 'mystery' ? 1 : 0 },
    ...extra },
  patience: { ...RAW.pizza.patience, tips: { happy: [0, 0, 0, 0], calm: [0, 0, 0, 0], impatient: [0, 0, 0, 0], angry: [0, 0, 0, 0] } },
});
const farm = (pizza: Partial<PizzaState> = {}): ParcelFarmState =>
  ({ ...welcome(rules, emptyFarm(), T0 - 30 * DAY)!, level: 2, energy: { value: 100, at: T0, rested_on: null }, pizza: { ...emptyPizza(), served: 3, shifts: 1, ...pizza } });
function run(s: ParcelFarmState, commands: FarmCommand[], now: number, r: ParcelRules = rules): ParcelFarmState {
  const out = applyFarmCommands(r, s, commands, now, { parcel_id: PARCEL });
  if (!out.ok) throw new Error(`${out.code} ${JSON.stringify(out.detail ?? {})}`);
  return out.state;
}
const order = (s: ParcelFarmState): PizzaOrder => s.pizza!.order!;

/** 照摆法放好的 n 块（这一半里均匀，半径 0.42 / 0.62 交替；芝士下的料带 1）。 */
function placed(id: string, half: HalfKey, n: number): Piece[] {
  const under = p.placement.by[id]?.layer === 'under' ? 1 : 0;
  return Array.from({ length: n }, (_, k) => {
    const a = (((half === 'L' ? 90 : 270) + ((k + 0.5) * 180) / n) * Math.PI) / 180, r = k % 2 ? 0.62 : 0.42;
    return [id, Math.round(r * Math.cos(a) * 1000) / 1000, Math.round(r * Math.sin(a) * 1000) / 1000, under] as Piece;
  });
}
function idealBake(oven: Oven, inMs = 1000, dps = 150): BakeRecord {
  let best = { dur: 0, off: Infinity };
  const turns = (dur: number) => Array.from({ length: Math.floor(dur / 100) }, (_, i) => [(i + 1) * 100, ((i + 1) * dps) / 10] as [number, number]);
  for (let dur = p.oven.min_ms; dur <= p.oven.max_ms; dur += 50) {
    const off = Math.abs(bakeModel(p.oven, oven, turns(dur), dur).mean - 100);
    if (off < best.off) best = { dur, off };
    else if (off > best.off + 5) break;
  }
  return { in_ms: inMs, out_ms: inMs + best.dur, turns: turns(best.dur) };
}
/** 一张整张披萨：酱、芝士涂满，items 每样一半 4 颗（调料 3 撮），照摆法放。 */
function pizza(o: PizzaOrder, sauce: string, items: string[]): PizzaSubmission {
  const code = Object.keys(p.ingredients.sauces).indexOf(sauce) + 1;
  const toppings: Piece[] = [], season: Piece[] = [];
  for (const half of ['L', 'R'] as HalfKey[]) for (const id of items) {
    if (Object.hasOwn(p.ingredients.toppings, id)) toppings.push(...placed(id, half, 4));
    else season.push(...placed(id, half, 3));
  }
  const bake = idealBake(o.oven!);
  const cuts = Array.from({ length: o.slices / 2 }, (_, j) => (90 + (j * 180) / (o.slices / 2)) % 180);
  return { sauce: Array(GRID_CELLS).fill(code), cheese: Array(GRID_CELLS).fill(1), toppings, season, bakes: [], bake, cuts,
    box: { slices: o.slices, sealed: true }, t: { topped: 1000, served: bake.out_ms + 100 } };
}
const serve = (s: ParcelFarmState, sauce: string, items: string[], r: ParcelRules, at = order(s).at + 40_000) =>
  run(s, [{ type: 'pizza_serve', order_id: order(s).id, pizza: pizza(order(s), sauce, items) }], at, r);
/** 照明单做对：每半边自己的酱、芝士，配料按份量下限颗、调料 3 撮，照摆法放。 */
function exact(o: PizzaOrder): PizzaSubmission {
  const codes = Object.keys(p.ingredients.sauces);
  const half = (i: number): HalfKey => (leftCell(i) ? 'L' : 'R');
  const toppings: Piece[] = [], season: Piece[] = [];
  for (const h of ['L', 'R'] as HalfKey[]) {
    for (const [id, a] of Object.entries(o.halves[h].toppings)) toppings.push(...placed(id, h, p.amounts[a][0]));
    for (const id of o.halves[h].season) season.push(...placed(id, h, 3));
  }
  const bake = idealBake(o.oven!);
  const cuts = Array.from({ length: o.slices / 2 }, (_, j) => (90 + (j * 180) / (o.slices / 2)) % 180);
  return { sauce: Array.from({ length: GRID_CELLS }, (_, i) => { const x = o.halves[half(i)].sauce; return x ? codes.indexOf(x) + 1 : 0; }),
    cheese: Array.from({ length: GRID_CELLS }, (_, i) => (o.halves[half(i)].cheese ? 1 : 0)), toppings, season, bakes: [], bake, cuts,
    box: { slices: o.slices, sealed: true }, t: { topped: 1000, served: bake.out_ms + 100 } };
}
const serveExact = (s: ParcelFarmState, r: ParcelRules) =>
  run(s, [{ type: 'pizza_serve', order_id: order(s).id, pizza: exact(order(s)) }], order(s).at + 40_000, r);
const recipeOf = (o: PizzaOrder) => p.recipes[o.recipe!];

describe('rules table (SEN-C-753, SEN-C-781): pizza levels, ingredients, recipes as the final plan section 13', () => {
  it('levels 1–20 (SEN-C-781: the second batch opens 11–20), the XP table to 20, 5 then 6 customers from level 10, hints for 3 uses, Energy 40 a shift', () => {
    expect(p.skill.max_level).toBe(20);
    expect(p.skill.xp).toEqual([40, 85, 130, 195, 260, 325, 410, 495, 595, 735, 895, 1065, 1265, 1465, 1685, 1935, 2205, 2495, 2845]);
    expect(p.skill.order_xp).toEqual([6, 5, 3, 1]);
    expect([p.skill.first_xp, p.skill.decay, p.skill.hint_uses]).toEqual([10, 2, 3]);
    expect([shiftSizeAt(p, 1), shiftSizeAt(p, 9), shiftSizeAt(p, 10)]).toEqual([5, 5, 6]);
    expect(p.open_energy).toBe(40);
    // LOCK-19 复议（SEN-Q-1231）：图钉和开店不再要农场等级，开局就开。
    expect(p.min_level).toBe(1);
    expect(p.bands.map(b => [b[0], b[1]])).toEqual([['novice', 1], ['skilled', 3], ['veteran', 8]]);
  });

  it('each level opens one ingredient (level 1 four), only by level, nothing from the farm; 11–20 the ten new ones', () => {
    const at = (lv: number) => [...openOf(p.ingredients.sauces, lv), ...openOf(p.ingredients.toppings, lv), ...openOf(p.ingredients.seasonings, lv),
      ...openOf(p.ingredients.after!, lv), ...openOf(p.ingredients.crust!, lv)];
    expect(at(1).sort()).toEqual(['mushroom', 'pepperoni', 'tomato']);
    const opened = Array.from({ length: 19 }, (_, i) => at(i + 2).filter(x => !at(i + 1).includes(x)));
    expect(opened).toEqual([['corn'], ['pepper'], ['chili'], ['cream'], ['onion'], ['pineapple'], ['herbs'], ['olive'], ['tomato_slice'],
      ['basil'], ['bacon'], ['pesto'], ['cheese_crust'], ['shrimp'], ['parmesan'], ['arugula'], ['burrata'], ['balsamic'], ['truffle']]);
    // 烤后料、手势、份量照第 13 节的料表。
    expect(Object.keys(p.ingredients.after!)).toEqual(['basil', 'parmesan', 'arugula', 'burrata', 'balsamic', 'truffle']);
    expect(Object.entries(p.placement.by).filter(([, x]) => x.gesture === 'line').map(([id]) => id)).toEqual(['bacon', 'balsamic', 'cheese_crust']);
    expect(Object.keys(p.placement.by).filter(id => wholeOnly(p, id))).toEqual(['arugula', 'burrata', 'balsamic', 'cheese_crust']);
    expect([p.placement.by.bacon.count, p.placement.by.basil.count, p.placement.by.balsamic.count, p.placement.by.burrata.count])
      .toEqual([[2, 2], 'slices', [3, 6], [1, 1]]);
  });

  it('45 recipes: 42 regular, two a level (level 1 four with the two known at the start), and 3 hidden at 13, 16, 19; every clue a trait', () => {
    const ids = Object.keys(p.recipes);
    expect(ids).toHaveLength(45);
    const regular = ids.filter(id => !p.recipes[id].hidden);
    expect(regular).toHaveLength(42);
    for (let lv = 2; lv <= 20; lv++) expect(regular.filter(id => p.recipes[id].level === lv)).toHaveLength(2);
    expect(ids.filter(id => p.recipes[id].hidden).map(id => [id, p.recipes[id].level])).toEqual([['critics_fire', 13], ['harbor_night', 16], ['grand_finale', 19]]);
    expect(p.recipes.grand_finale).toMatchObject({ sauce: 'tomato', items: ['tomato_slice', 'burrata', 'balsamic', 'cheese_crust'] });
    // 店面外观：图鉴满 10、20、30、42 道常规和 3 道隐藏各一样。
    expect(p.looks).toEqual([{ id: 'neon_sign', regular: 10 }, { id: 'patio', regular: 20 }, { id: 'stone_oven', regular: 30 },
      { id: 'menu_board', regular: 42 }, { id: 'critic_award', hidden: 3 }]);
    expect(() => withPizza({ recipes: { ...RAW.pizza.recipes, seaside: { ...RAW.pizza.recipes.seaside, hidden: true, level: 12 } } })).toThrow(/recipes.seaside/);
    expect(ids.filter(id => p.recipes[id].start)).toEqual(['margherita', 'pepperoni']);
    expect(p.recipes.rustic).toEqual({ name: 'Rustic', level: 6, sauce: 'tomato', items: ['mushroom', 'onion', 'pepper'],
      clues: ['from the forest', 'sharp', 'crunchy'] });
    expect(() => withPizza({ recipes: { ...RAW.pizza.recipes, rustic: { ...RAW.pizza.recipes.rustic, clues: ['sweet', 'sharp', 'crunchy'] } } }))
      .toThrow(/recipes.rustic/);
    expect(() => withPizza({ recipes: { ...RAW.pizza.recipes, rustic: { ...RAW.pizza.recipes.rustic, level: 5 } } })).toThrow(/recipes.rustic/);
  });
});

describe('XP and levels (SEN-C-745 calls 2–4)', () => {
  it('level by the cumulative table, capped at 20', () => {
    expect([0, 39, 40, 84, 85, 594, 595, 734, 735, 2494, 2845, 99_999].map(x => levelOfXp(p, x))).toEqual([1, 1, 2, 2, 3, 9, 10, 10, 11, 18, 20, 20]);
  });

  it('an order gives 6 / 5 / 3 / 1 × 1 ÷ (1 + (diff ÷ 2)²); a first-time recipe adds 10 + its level, not decayed', () => {
    expect([0, 1, 2, 4, -3].map(d => decayOf(p, d))).toEqual([1, 0.8, 0.5, 0.2, 1]);
    const named = { kind: 'named', recipe: 'rustic' } as PizzaOrder;
    expect(contentLevel(p, named)).toBe(6);
    expect(orderXp(p, named, 0, 6)).toBe(6);
    expect(orderXp(p, named, 1, 8)).toBe(2.5);
    expect(orderXp(p, { kind: 'guess', recipe: 'rustic' } as PizzaOrder, 0, 6, 'rustic')).toBe(6 + 16);
    // 明单的内容等级是最高的食材等级（芝士、番茄酱 1 级）。
    const plain = { kind: 'plain', halves: { L: { sauce: 'cream', cheese: true, toppings: { corn: 'normal' }, season: [] },
      R: { sauce: 'tomato', cheese: true, toppings: {}, season: ['chili'] } } } as unknown as PizzaOrder;
    expect(contentLevel(p, plain)).toBe(5);
  });

  it('XP counts by the order, the level settles when the shop closes: new ingredients from the next shift; level 10 has six customers', () => {
    const r = only('plain');
    let s = run(farm({ xp: 38 }), [{ type: 'pizza_open' }], T0, r);
    expect(s.pizza!.shift).toMatchObject({ level: 1, size: 5, xp: 0 });
    // 第 1 单完美：经验 6 × 衰减 1，攒到 44，等级照旧 1 级（收店才结算）。
    s = serveExact(s, r);
    expect(s.pizza!.last).toMatchObject({ result: 'served', tier: 'perfect', xp: 6 });
    expect([s.pizza!.xp, s.pizza!.level]).toEqual([44, 1]);
    s = run(s, [{ type: 'pizza_close', shift_id: s.pizza!.shift!.id }], T0 + 60_000, r);
    expect(s.pizza!.last_shift).toMatchObject({ xp: 6, level_from: 1, level: 2, end: 'closed' });
    expect(s.pizza!.level).toBe(2);
    // 10 级起一班 6 位（不是第一次进店）。
    const ten = run(farm({ xp: 600, level: 10 }), [{ type: 'pizza_open' }], T0, r);
    expect(ten.pizza!.shift!.size).toBe(6);
    // 第一次进店固定 5 位。
    const first = run({ ...farm(), pizza: { ...emptyPizza(), xp: 600, level: 10 } }, [{ type: 'pizza_open' }], T0, r);
    expect(first.pizza!.shift!.size).toBe(5);
  });

  it('opening a shift still takes 40 Energy (shared with the farm), short of it NO_ENERGY; dropped customers give no XP', () => {
    const r = only('plain');
    const s0 = farm();
    const e0 = s0.energy!.value;
    let s = run(s0, [{ type: 'pizza_open' }], T0, r);
    expect(s.energy!.value).toBe(e0 - 40);
    s = run(s, [{ type: 'pizza_drop', order_id: order(s).id }], T0 + 1000, r);
    expect(s.pizza!.xp).toBe(0);
    const tired = { ...farm(), energy: { value: 39, at: T0, rested_on: null } };
    expect(applyFarmCommands(r, tired, [{ type: 'pizza_open' }], T0, { parcel_id: PARCEL })).toMatchObject({ ok: false, code: 'NO_ENERGY' });
  });
});

describe('recipes: named orders, guessing from the clues, the codex (SEN-C-745 calls 7–12)', () => {
  it('a named order is a known recipe at normal amounts, priced × (1 + 0.03 × (level − 1)); done counts in the codex', () => {
    const r = only('named');
    let s = run(farm({ level: 6, xp: 260, recipes: { rustic: { learned: true, at: T0 - DAY } } }), [{ type: 'pizza_open' }], T0, r);
    let o = order(s);
    for (let i = 0; i < 20 && o.recipe !== 'rustic'; i++) {
      s = run(s, [{ type: 'pizza_drop', order_id: o.id }], T0 + i * 1000, r);
      if (!s.pizza!.shift) s = run(s, [{ type: 'pizza_open' }], T0 + i * 1000 + 500, r);
      o = order(s);
    }
    expect(o).toMatchObject({ kind: 'named', recipe: 'rustic', name: 'Rustic', split: false });
    expect(o.halves.L).toEqual({ sauce: 'tomato', cheese: true, toppings: { mushroom: 'normal', onion: 'normal', pepper: 'normal' }, season: [] });
    expect(orderCoins(p, { ...o, personality: 'regular' }, 0)).toBe(Math.round(26 * 1.15) + (['mushroom', 'onion', 'pepper'].includes(o.special) ? 2 : 0));
    s = serve(s, 'tomato', ['mushroom', 'onion', 'pepper'], r);
    expect(s.pizza!.recipes.rustic).toMatchObject({ learned: true, made: 1, best: 'perfect' });
  });

  it('a guess order asks for the lowest unlearned recipe by its clues; wrong is judged as one left out (great at best), retried two customers on', () => {
    const r = only('mystery');
    let s = run(farm(), [{ type: 'pizza_open' }], T0, r);
    let o = order(s);
    expect(o).toMatchObject({ kind: 'guess', name: expect.any(String) });
    expect(recipeOf(o).level).toBe(1);
    expect(['forest_floor', 'old_friends']).toContain(o.recipe);
    expect(o.patience_ms).toBeGreaterThanOrEqual(105_000 + 15_000);
    const recipe = o.recipe!;
    const want = recipeOf(o).items;
    // 猜错：少放一样（或换成别的）。
    const wrongItems = recipe === 'forest_floor' ? ['pepperoni'] : ['mushroom'];
    s = serve(s, 'tomato', wrongItems, r);
    const last = s.pizza!.last as Record<string, unknown>;
    expect(last).toMatchObject({ result: 'served', mistake: 'toppings', guess: { of: want.length } });
    expect(['great', 'okay', 'bad']).toContain(last.tier);
    expect(last).not.toHaveProperty('learned');
    expect(s.pizza!.recipes[recipe]).toMatchObject({ tries: [{ items: [...wrongItems].sort() }] });
    expect(s.pizza!.recipes[recipe].learned).toBeUndefined();
    // 第 2 位一半概率、第 3 位一定再点同一道（拍板 10）；这一班最多 2 张猜单，之后是别的单。
    o = order(s);
    if (!(o.kind === 'guess' && o.recipe === recipe)) {
      expect(s.pizza!.shift!.retry).toEqual({ recipe, no: 1 });
      s = run(s, [{ type: 'pizza_drop', order_id: o.id }], o.at + 1000, r);
      o = order(s);
    }
    expect(s.pizza!.recipes[recipe].asked).toBe(2);
    expect(s.pizza!.shift!.retry).toBeUndefined();
    expect(o).toMatchObject({ kind: 'guess', recipe, retry: true });
    s = serve(s, 'tomato', want, r, o.at + 40_000);
    expect(s.pizza!.last).toMatchObject({ result: 'served', tier: 'perfect', learned: recipe, guess: { right: want.length, of: want.length, extra: false } });
    expect((s.pizza!.last as { xp: number }).xp).toBe(6 + 11);
    expect(s.pizza!.recipes[recipe]).toMatchObject({ learned: true, made: 1, best: 'perfect' });
    expect(s.pizza!.shift!.mystery).toBe(2);
    // 名额用完：这一班剩下的都不是猜单、变体单。
    while (s.pizza!.shift) {
      o = order(s);
      expect(['plain', 'named']).toContain(o.kind);
      s = run(s, [{ type: 'pizza_drop', order_id: o.id }], o.at + 1000, r);
    }
    expect(s.pizza!.last_shift!.learned).toEqual([recipe]);
  });

  it('the third time a recipe is asked the customer names an ingredient; What? adds one word to the vaguest clue', () => {
    const r = only('mystery');
    const known: Record<string, RecipeLog> = Object.fromEntries(Object.keys(p.recipes).filter(id => p.recipes[id].level < 6).map(id => [id, { learned: true }]));
    const s = run(farm({ level: 6, xp: 260, recipes: { ...known, ring_ring: { learned: true }, rustic: { asked: 2 } } }), [{ type: 'pizza_open' }], T0, r);
    expect(order(s)).toMatchObject({ kind: 'guess', recipe: 'rustic', told: ['mushroom'] });
    // 6 级时“脆”有玉米、青椒、洋葱三样：最模糊，多说一个词。
    expect(withWord(p, 6, 'pepper', 'crunchy').sort()).toEqual(['corn', 'onion', 'pepper']);
    expect(moreClue(p, 6, 'rustic')).toEqual(['pepper', 'green']);
  });

  it('with nothing left to guess a variant swaps one ingredient, said by a trait; any open one of that step with the word is right', () => {
    const v = pickVariant(p, 6, 'rustic', () => 0)!;
    expect(p.recipes.rustic.items).toContain(v.from);
    expect(p.traits[v.from]).toContain(v.from_word);
    const ok = withWord(p, 6, v.from, v.word).filter(x => !p.recipes.rustic.items.includes(x));
    expect(ok).toContain(v.to);
    const present = new Set([...p.recipes.rustic.items.filter(x => x !== v.from), v.to]);
    expect(judgeKinds(p, 6, 'rustic', present, v)).toMatchObject({ exact: true, right: 3, of: 3, to: v.to });
    expect(judgeKinds(p, 6, 'rustic', new Set(p.recipes.rustic.items), v)).toMatchObject({ exact: false, right: 2 });
    const r = only('mystery', { variant_chance: 1 });
    const all = Object.fromEntries(Object.keys(p.recipes).filter(id => p.recipes[id].level <= 3).map(id => [id, { learned: true }]));
    const s = run(farm({ level: 3, xp: 85, recipes: all }), [{ type: 'pizza_open' }], T0, r);
    const o = order(s);
    expect(o.kind).toBe('variant');
    expect(o.swap).toBeDefined();
    expect(o.patience_ms).toBeGreaterThanOrEqual(120_000);
  });
});

describe('placement (SEN-C-745 calls 15–18, 21) and the first-three-uses hint count', () => {
  const at = (deg: number, r: number) => [Math.cos((deg * Math.PI) / 180) * r, Math.sin((deg * Math.PI) / 180) * r] as const;
  it('even means every sector of the half; inner and outer by radius with half a piece of slack; under or over the cheese; no overlap', () => {
    const left = (id: string, spots: [number, number][], under = 0): Piece[] => spots.map(([d, r]) => [id, ...at(d, r), under] as Piece);
    expect(placementOf(p, 'pepperoni', 'L', left('pepperoni', [[120, 0.5], [180, 0.5], [240, 0.5]]), true).score).toBe(1);
    // 三块扇面只占一块：均匀 1/3。
    expect(placementOf(p, 'pepperoni', 'L', left('pepperoni', [[100, 0.3], [110, 0.6], [140, 0.8]]), true)).toMatchObject({ score: 1 / 3, where: true });
    // 蘑菇要在芝士下：露在上面算摆错。
    expect(placementOf(p, 'mushroom', 'L', left('mushroom', [[120, 0.5], [180, 0.5], [240, 0.5]], 0), true)).toMatchObject({ score: 0, layer: true });
    // 老客户端不交芝士上下就不判。
    expect(placementOf(p, 'mushroom', 'L', left('mushroom', [[120, 0.5], [180, 0.5], [240, 0.5]], 0), false).score).toBe(1);
    // 菠萝内圈（≤ 0.55 + 0.135）、橄榄外圈（≥ 0.45 − 0.135）。
    expect(placementOf(p, 'pineapple', 'L', left('pineapple', [[120, 0.4], [180, 0.9]]), true).score).toBe(0.5);
    expect(placementOf(p, 'olive', 'L', left('olive', [[120, 0.2], [180, 0.9], [240, 0.9]]), true).score).toBeCloseTo(2 / 3);
    // 同种叠在一起（中心距不到 0.8 个料块）两块都不算。
    expect(placementOf(p, 'pepperoni', 'L', left('pepperoni', [[120, 0.5], [122, 0.5], [180, 0.5], [240, 0.5]]), true).score).toBe(0.5);
  });

  it('a wrongly placed ingredient keeps 1 − 0.8 × (1 − placement) of its score, is no obvious mistake, and is named on the result', () => {
    const o = { id: 1, at: T0, look_seed: 1, personality: 'regular', critic: false, vague: false, asked: false, split: false, kind: 'plain',
      halves: { L: { sauce: 'tomato', cheese: true, toppings: { mushroom: 'normal' }, season: [] },
        R: { sauce: 'tomato', cheese: true, toppings: { mushroom: 'normal' }, season: [] } }, slices: 6, special: 'olive', difficulty: 1 } as PizzaOrder;
    const base = { sauce: Array(GRID_CELLS).fill(1), cheese: Array(GRID_CELLS).fill(1), season: [], bakes: [[1000, 5000]] as [number, number][],
      cuts: [90, 30, 150], box: { slices: 6, sealed: true }, t: { topped: 1000, served: 9000 } };
    const good = [...placed('mushroom', 'L', 4), ...placed('mushroom', 'R', 4)];
    expect(scorePizza(p, o, { ...base, toppings: good })).toMatchObject({ score: 100, wrong: [] });
    const over = good.map(([id, x, y]) => [id, x, y, 0] as Piece);
    const scored = scorePizza(p, o, { ...base, toppings: over });
    expect(scored.parts.toppings).toBeCloseTo(0.2);
    expect(scored.mistake).toBeUndefined();
    expect(scored.wrong).toEqual([['mushroom', 'layer']]);
    expect(leftCell(5)).toBe(true);
  });

  it('every ingredient on a served pizza counts one use (however many pieces); dropped pizzas do not', () => {
    const r = only('plain');
    let s = run(farm(), [{ type: 'pizza_open' }], T0, r);
    const o = order(s);
    const items = [...new Set([o.halves.L, o.halves.R].flatMap(h => [...Object.keys(h.toppings), ...h.season]))];
    s = serveExact(s, r);
    const uses = s.pizza!.uses;
    expect(uses.cheese).toBe(1);
    expect(uses.tomato).toBe(1);
    for (const id of items) expect(uses[id]).toBe(1);
    s = run(s, [{ type: 'pizza_drop', order_id: order(s).id }], T0 + 100_000, r);
    expect(s.pizza!.uses).toEqual(uses);
  });
});

// ───────────────────────────── 第二批（SEN-C-781） ─────────────────────────────

/** 一样料照摆法做对：点的料照 placed，每块一片的每块扇面中间一片，正中、中间一堆一颗；拖线的料一笔一条（条纹横着、之字形穿过正中、饼边一圈）。 */
function laid(id: string, half: HalfKey | null, n: number, slices: number): { pts: Piece[]; lines: Stroke[] } {
  const rule = p.placement.by[id];
  const halves: HalfKey[] = half ? [half] : ['L', 'R'];
  switch (rule?.where) {
    case 'center': return { pts: [[id, 0, 0]], lines: [] };
    case 'pile': return { pts: [[id, 0.1, 0.1]], lines: [] };
    case 'slices': return { pts: halves.flatMap(h => Array.from({ length: slices / 2 }, (_, k) => {
      const a = ((90 + (k + (h === 'L' ? 0 : slices / 2) + 0.5) * (360 / slices)) * Math.PI) / 180;
      return [id, Math.round(0.6 * Math.cos(a) * 1000) / 1000, Math.round(0.6 * Math.sin(a) * 1000) / 1000] as Piece;
    })), lines: [] };
    case 'stripes': return { pts: [], lines: halves.flatMap(h => Array.from({ length: n }, (_, k) => ({ id, under: 0 as const,
      pts: [[h === 'L' ? -0.85 : 0.2, -0.3 + k * 0.6], [h === 'L' ? -0.2 : 0.85, -0.3 + k * 0.6]] as [number, number][] }))) };
    case 'zigzag': return { pts: [], lines: Array.from({ length: n }, (_, k) => {
      const a = ((60 + k * 30) * Math.PI) / 180;
      return { id, pts: [[-0.7 * Math.cos(a), -0.7 * Math.sin(a)], [0.7 * Math.cos(a), 0.7 * Math.sin(a)]] as [number, number][] };
    }) };
    case 'ring': return { pts: [], lines: [{ id, pts: Array.from({ length: 34 }, (_, k) => [0.96 * Math.cos((k * 10 * Math.PI) / 180),
      0.96 * Math.sin((k * 10 * Math.PI) / 180)] as [number, number]) }] };
  }
  return { pts: halves.flatMap(h => placed(id, h, n)), lines: [] };
}
/** 照订单做对（第二批的料也照摆法）：每半边自己的酱、芝士；配料、烤后料按份量下限（固定份量的按 count），调料 3 撮；整张形状的料只做一次。 */
function made(o: PizzaOrder): PizzaSubmission {
  const codes = Object.keys(p.ingredients.sauces);
  const half = (i: number): HalfKey => (leftCell(i) ? 'L' : 'R');
  const toppings: Piece[] = [], season: Piece[] = [], after: Piece[] = [], lines: Stroke[] = [];
  const done = new Set<string>();
  const put = (id: string, h: HalfKey, amount: string) => {
    if (wholeOnly(p, id) && done.has(id)) return;
    done.add(id);
    const c = p.placement.by[id]?.count;
    const n = Array.isArray(c) ? c[0] : id in p.ingredients.seasonings ? 3 : p.amounts[amount as 'normal'][0];
    const m = laid(id, wholeOnly(p, id) ? null : h, n, o.slices);
    lines.push(...m.lines);
    (id in p.ingredients.toppings ? toppings : id in p.ingredients.seasonings ? season : after).push(...m.pts);
  };
  for (const h of ['L', 'R'] as HalfKey[]) {
    const w = o.halves[h];
    for (const [id, a] of Object.entries(w.toppings)) put(id, h, a);
    for (const id of w.season) put(id, h, 'few');
    for (const [id, a] of Object.entries(w.after ?? {})) put(id, h, a);
    if (w.crust) put('cheese_crust', h, 'normal');
  }
  const bake = idealBake(o.oven!);
  const cuts = Array.from({ length: o.slices / 2 }, (_, j) => (90 + (j * 180) / (o.slices / 2)) % 180);
  return { sauce: Array.from({ length: GRID_CELLS }, (_, i) => { const x = o.halves[half(i)].sauce; return x ? codes.indexOf(x) + 1 : 0; }),
    cheese: Array.from({ length: GRID_CELLS }, (_, i) => (o.halves[half(i)].cheese ? 1 : 0)), toppings, season, after, lines, bakes: [], bake, cuts,
    box: { slices: o.slices, sealed: true }, t: { topped: 1000, served: bake.out_ms + 100 } };
}
const serveMade = (s: ParcelFarmState, r: ParcelRules, pz = made(order(s))) =>
  run(s, [{ type: 'pizza_serve', order_id: order(s).id, pizza: pz }], order(s).at + 40_000, r);
/** 会到 lv 级为止的常规食谱（隐藏的不算）。 */
const knownTo = (lv: number): Record<string, RecipeLog> =>
  Object.fromEntries(Object.keys(p.recipes).filter(id => p.recipes[id].level <= lv && !p.recipes[id].hidden).map(id => [id, { learned: true }]));
/** 放走这一位，这一班满了就补足体力再开一班（第 i 次）。 */
function next(s: ParcelFarmState, i: number, r: ParcelRules, t0 = T0): ParcelFarmState {
  s = run(s, [{ type: 'pizza_drop', order_id: order(s).id }], t0 + i * 1000, r);
  return s.pizza!.shift ? s : run({ ...s, energy: { value: 200, at: t0 + i * 1000, rested_on: null } }, [{ type: 'pizza_open' }], t0 + i * 1000 + 500, r);
}
/** 一道食谱的点名单（掉到它为止）。 */
function namedOrder(recipe: string, lv: number, r: ParcelRules): ParcelFarmState {
  let s = run(farm({ level: lv, xp: p.skill.xp[lv - 2], recipes: knownTo(lv) }), [{ type: 'pizza_open' }], T0, r);
  for (let i = 0; i < 400 && !(order(s).recipe === recipe && !order(s).recipes); i++) s = next(s, i, r);
  expect(order(s)).toMatchObject({ kind: 'named', recipe });
  return s;
}

describe('second batch (SEN-C-781): levels 11–20, after-the-oven step, drag lines, hidden recipes', () => {
  it('a named order with after-the-oven items, a cheese crust and drag lines made right is perfect; each new item counts a use', () => {
    const r = only('named');
    for (const [recipe, lv] of [['royal_margherita', 11], ['carbonara', 12], ['cheesy_edge', 14], ['green_breeze', 17], ['velvet', 19],
      ['chefs_choice', 20]] as [string, number][]) {
      let s = namedOrder(recipe, lv, r);
      const o = order(s);
      // 烤后料进 halves.after，芝士饼边是 crust；每样烤后料 +8 秒耐心。
      const after = Object.keys(o.halves.L.after ?? {});
      expect(after.sort()).toEqual(p.recipes[recipe].items.filter(x => x in p.ingredients.after!).sort());
      expect(o.halves.L.crust ?? false).toBe(p.recipes[recipe].items.includes('cheese_crust'));
      const tops = p.recipes[recipe].items.filter(x => x in p.ingredients.toppings).length;
      expect(o.patience_ms).toBe(Math.round((105_000 + 6000 * tops + 8000 * after.length)
        * (p.personalities[o.personality].patience_mult ?? 1)));
      s = serveMade(s, r);
      expect(s.pizza!.last).toMatchObject({ result: 'served', tier: 'perfect' });
      expect((s.pizza!.last as { wrong?: unknown }).wrong).toBeUndefined();
      for (const id of p.recipes[recipe].items) expect(s.pizza!.uses[id]).toBe(1);
    }
  });

  it('basil is one a slice of the order, burrata one in the middle, arugula one pile in the middle; wrong ones are named', () => {
    const at = (deg: number, r: number): Piece => ['basil', Math.cos((deg * Math.PI) / 180) * r, Math.sin((deg * Math.PI) / 180) * r];
    // 6 块：左半三块扇面（90–150、150–210、210–270）各一片。
    expect(placementOf(p, 'basil', 'L', [at(120, 0.6), at(180, 0.6), at(240, 0.6)], true, 6).score).toBe(1);
    // 两片挤在一块扇面里：都不算，一块扇面空着。
    expect(placementOf(p, 'basil', 'L', [at(100, 0.6), at(140, 0.4), at(240, 0.6)], true, 6)).toMatchObject({ where: true });
    expect(placementOf(p, 'basil', 'L', [at(100, 0.6), at(140, 0.4), at(240, 0.6)], true, 6).score).toBeCloseTo((1 / 3) * (2 / 3));
    // 8 块：左半四块扇面。
    expect(placementOf(p, 'basil', 'L', [at(112, 0.6), at(157, 0.6), at(202, 0.6), at(247, 0.6)], true, 8).score).toBe(1);
    expect(placementOf(p, 'burrata', null, [['burrata', 0.3, 0]], true).score).toBe(1);
    expect(placementOf(p, 'burrata', null, [['burrata', 0.45, 0]], true)).toMatchObject({ score: 0, where: true });
    expect(placementOf(p, 'arugula', null, [['arugula', 0.5, 0.1]], true).score).toBe(1);
    expect(placementOf(p, 'arugula', null, [['arugula', 0.75, 0]], true).score).toBe(0);
    // 烤后料不判芝士上下（交单时在芝士上面）。
    expect(placementOf(p, 'parmesan', 'L', placed('parmesan', 'L', 4).map(([id, x, y]) => [id, x, y, 1] as Piece), true).layer).toBe(false);
  });

  it('drag lines: bacon parallel stripes on the cheese, balsamic zigzags through the middle, the crust a ring of 300° or more', () => {
    const line = (id: string, a: [number, number], b: [number, number], under?: 0 | 1): Stroke => ({ id, pts: [a, b], ...(under !== undefined ? { under } : {}) });
    expect(strokePlacement(p, 'bacon', [line('bacon', [-0.8, 0.3], [-0.2, 0.35], 0), line('bacon', [-0.8, -0.3], [-0.2, -0.2], 0)], true).score).toBe(1);
    // 一条斜过来（差 45°）：多数方向之外的那条不算。
    expect(strokePlacement(p, 'bacon', [line('bacon', [-0.8, 0.3], [-0.2, 0.3], 0), line('bacon', [-0.8, -0.6], [-0.2, 0], 0)], true))
      .toMatchObject({ score: 0.5, where: true });
    // 培根条在芝士上：被芝士盖住算芝士上下错。
    expect(strokePlacement(p, 'bacon', [line('bacon', [-0.8, 0.3], [-0.2, 0.3], 1), line('bacon', [-0.8, -0.3], [-0.2, -0.3], 0)], true))
      .toMatchObject({ score: 0.5, layer: true });
    expect(strokePlacement(p, 'balsamic', [line('balsamic', [-0.6, -0.6], [0.6, 0.6]), line('balsamic', [-0.6, 0.6], [0.6, -0.6]),
      line('balsamic', [-0.7, 0.5], [0.7, 0.6])], true)).toMatchObject({ score: 2 / 3, where: true });
    const arc = (deg: number): Stroke => ({ id: 'cheese_crust', pts: Array.from({ length: 31 }, (_, k) =>
      [0.96 * Math.cos((k * deg * Math.PI) / 180 / 30), 0.96 * Math.sin((k * deg * Math.PI) / 180 / 30)] as [number, number]) });
    expect(strokeSweep(arc(330))).toBeCloseTo(330);
    expect(strokePlacement(p, 'cheese_crust', [arc(320)], true).score).toBe(1);
    expect(strokePlacement(p, 'cheese_crust', [arc(150)], true)).toMatchObject({ where: true });
    expect(strokePlacement(p, 'cheese_crust', [arc(150)], true).score).toBeCloseTo(0.5);
  });

  it('the server takes after-the-oven items only in `after` and drag-line items only in `lines`; not open yet is bad_topping', () => {
    const r = only('named');
    const s = namedOrder('carbonara', 12, r);
    const o = order(s);
    const pz = made(o);
    const refuse = (x: PizzaSubmission, lv = 12) => {
      const out = applyFarmCommands(r, { ...s, pizza: { ...s.pizza!, level: lv } }, [{ type: 'pizza_serve', order_id: o.id, pizza: x }], o.at + 40_000,
        { parcel_id: PARCEL });
      return out.ok ? 'ok' : `${out.code}:${(out.detail as { reason?: string }).reason}`;
    };
    expect(refuse(pz)).toBe('ok');
    expect(refuse({ ...pz, toppings: [...pz.toppings, ['bacon', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    expect(refuse({ ...pz, lines: [...pz.lines!, { id: 'onion', pts: [[0, 0], [0.2, 0.2]] }] })).toBe('PIZZA_INPUT:bad_topping');
    expect(refuse({ ...pz, after: [['basil', 0.1, 0.1]] })).toBe('ok');
    expect(refuse({ ...pz, toppings: [...pz.toppings, ['basil', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    // 帕玛森 16 级才开。
    expect(refuse({ ...pz, after: [['parmesan', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    expect(refuse({ ...pz, lines: [{ id: 'bacon', pts: [[0.9, 0.9], [0.1, 0.1]] }] })).toBe('PIZZA_INPUT:off_pizza');
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: o.id, pizza: { ...pz, lines: [{ id: 'bacon', pts: [[0, 0]] }] } }])).toBeNull();
    // 没放培根条：明显错误（最高满意）；拖了 3 条（要 2 条一半）：数量不对。
    const noBacon = { ...pz, lines: [] };
    expect(scorePizza(p, o, noBacon).mistake).toBe('toppings');
    const three = { ...pz, lines: [...pz.lines!, { id: 'bacon', under: 0 as const, pts: [[-0.85, 0.7], [-0.4, 0.7]] as [number, number][] }] };
    expect(scorePizza(p, o, three).wrong).toEqual([['bacon', 'count']]);
  });

  it('plain orders from level 11 add after-the-oven items and the crust; whole-pizza shapes never go on a half and half order', () => {
    const r = only('plain');
    let s = run(farm({ level: 20, xp: 2845, served: 50 }), [{ type: 'pizza_open' }], T0, r);
    let withAfter = 0, withCrust = 0;
    for (let i = 0; i < 300; i++) {
      const o = order(s);
      for (const h of ['L', 'R'] as HalfKey[]) {
        if (Object.keys(o.halves[h].after ?? {}).length) withAfter++;
        if (o.halves[h].crust) withCrust++;
        // 固定份量的料（培根条、罗勒叶……）份量总是普通。
        for (const [id, a] of [...Object.entries(o.halves[h].toppings), ...Object.entries(o.halves[h].after ?? {})])
          if (p.placement.by[id]?.count) expect(a).toBe('normal');
      }
      if (o.split) for (const h of ['L', 'R'] as HalfKey[])
        expect([...Object.keys(o.halves[h].after ?? {}), ...(o.halves[h].crust ? ['cheese_crust'] : [])].filter(x => wholeOnly(p, x))).toEqual([]);
      if (o.twist) expect(['bacon']).not.toContain(o.twist.topping);
      s = next(s, i, r);
    }
    expect(withAfter).toBeGreaterThan(20);
    expect(withCrust).toBeGreaterThan(0);
  });

  it('hidden recipes: only a critic orders one (from level 13, once a day), never a regular customer; a wrong one is not asked again that shift', () => {
    const sure = withPizza({ critic: { ...RAW.pizza.critic, chance: 1 }, orders: { ...RAW.pizza.orders, kinds: { plain: 1, named: 1, mystery: 1 } },
      patience: { ...RAW.pizza.patience, tips: { happy: [0, 0, 0, 0], calm: [0, 0, 0, 0], impatient: [0, 0, 0, 0], angry: [0, 0, 0, 0] } } });
    let s = run(farm({ level: 16, xp: 1685, recipes: knownTo(16) }), [{ type: 'pizza_open' }], T0, sure);
    const o = order(s);
    expect(o).toMatchObject({ kind: 'guess', critic: true, recipe: 'critics_fire', personality: 'regular' });
    expect(s.pizza!.shift!.mystery).toBe(0);
    // 猜错：不进 retry；当天不再来评论家，之后的顾客不点隐藏食谱。
    const wrong = { ...recipeHalf('pesto_pop'), after: { basil: 'normal' as const } };
    s = serveMade(s, sure, made({ ...o, halves: { L: wrong, R: wrong } }));
    expect(s.pizza!.shift!.retry).toBeUndefined();
    // 图鉴记下试过的组合，烤后料也在里面。
    expect(s.pizza!.recipes.critics_fire.tries).toEqual([{ items: ['basil', 'corn', 'mushroom'], right: 1 }]);
    expect(s.pizza!.day.critic).toBe(1);
    for (let i = 0; i < 60; i++) {
      const o2 = order(s);
      expect(o2.critic).toBe(false);
      expect(p.recipes[o2.recipe ?? 'margherita']?.hidden ?? false).toBe(false);
      for (const x of o2.recipes ?? []) expect(p.recipes[x].hidden ?? false).toBe(false);
      s = next(s, i + 1, sure);
    }
    // 第二天评论家又来，点的还是没解出的那道；做对就解出、给第一次的经验。
    s = run({ ...s, energy: { value: 200, at: T0 + DAY, rested_on: null }, pizza: { ...s.pizza!, order: null, shift: null } },
      [{ type: 'pizza_open' }], T0 + DAY, sure);
    const again = order(s);
    expect(again).toMatchObject({ kind: 'guess', critic: true, recipe: 'critics_fire' });
    s = serveMade(s, sure);
    expect(s.pizza!.last).toMatchObject({ learned: 'critics_fire' });
    // 12 级还没有隐藏食谱：评论家照旧点明单。
    const twelve = run(farm({ level: 12, xp: 895 }), [{ type: 'pizza_open' }], T0, sure);
    expect(order(twelve)).toMatchObject({ critic: true, kind: 'plain' });
  });

  it('a variant never swaps out the cheese crust; the codex shapes judge on the whole pizza in both halves', () => {
    for (let k = 0; k < 20; k++) {
      const v = pickVariant(p, 20, 'cheesy_edge', () => k / 20);
      expect(v?.from).not.toBe('cheese_crust');
    }
    const o = { id: 1, at: T0, look_seed: 1, personality: 'regular', critic: false, vague: false, asked: false, split: false, kind: 'named', recipe: 'snow_bay',
      halves: { L: recipeHalf('snow_bay'), R: recipeHalf('snow_bay') }, slices: 6, special: 'olive', difficulty: 1 } as PizzaOrder;
    const base = { sauce: Array(GRID_CELLS).fill(2), cheese: Array(GRID_CELLS).fill(1), season: [], bakes: [[1000, 5000]] as [number, number][],
      cuts: [90, 30, 150], box: { slices: 6, sealed: true }, t: { topped: 1000, served: 9000 } };
    const shrimp = [...placed('shrimp', 'L', 4).map(([id, x, y]) => [id, x * 1.3, y * 1.3, 0] as Piece),
      ...placed('shrimp', 'R', 4).map(([id, x, y]) => [id, x * 1.3, y * 1.3, 0] as Piece)];
    // 布拉塔放在正中偏右一点（只算在右半）：整张判一次，左半也不算少放。
    expect(scorePizza(p, o, { ...base, toppings: shrimp, after: [['burrata', 0.1, 0]] })).toMatchObject({ score: 100, wrong: [] });
    expect(scorePizza(p, o, { ...base, toppings: shrimp, after: [] }).mistake).toBe('toppings');
  });
});

function recipeHalf(id: string) {
  const r = p.recipes[id];
  const h: PizzaOrder['halves']['L'] = { sauce: r.sauce, cheese: true, toppings: {}, season: [] };
  for (const x of r.items) {
    if (x in p.ingredients.toppings) h.toppings[x] = 'normal';
    else if (x in p.ingredients.seasonings) h.season.push(x);
    else if (x in p.ingredients.after!) h.after = { ...h.after, [x]: 'normal' };
    else h.crust = true;
  }
  return h;
}
