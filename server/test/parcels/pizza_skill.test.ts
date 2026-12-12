/**
 * 北滩披萨店第一批（SEN-C-753；所有者 SEN-Q-1201 选 A，C-748 最终版第 13 节、SEN-C-745 的 24 件）：披萨等级和经验、
 * 按等级开的料、食谱和猜单 / 点名单 / 变体单、图鉴记录、前 3 次提示的次数、摆法判分、一班扣 40 体力、农场的东西进不了店。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { bakeModel, contentLevel, emptyPizza, GRID_CELLS, leftCell, openOf, orderCoins, orderXp, scorePizza, type BakeRecord,
  type HalfKey, type Oven, type PizzaOrder, type PizzaRules, type PizzaState, type PizzaSubmission } from '../../src/parcels/pizza.js';
import { decayOf, judgeKinds, levelOfXp, moreClue, pickVariant, placementOf, shiftSizeAt, withWord, type Piece, type RecipeLog } from '../../src/parcels/pizza_skill.js';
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

describe('rules table (SEN-C-753): pizza levels, ingredients, recipes as the final plan section 13', () => {
  it('levels 1–10 this batch, the XP table to 20, 5 then 6 customers from level 10, hints for 3 uses, Energy 40 a shift', () => {
    expect(p.skill.max_level).toBe(10);
    expect(p.skill.xp).toEqual([40, 85, 130, 195, 260, 325, 410, 495, 595, 735, 895, 1065, 1265, 1465, 1685, 1935, 2205, 2495, 2845]);
    expect(p.skill.order_xp).toEqual([6, 5, 3, 1]);
    expect([p.skill.first_xp, p.skill.decay, p.skill.hint_uses]).toEqual([10, 2, 3]);
    expect([shiftSizeAt(p, 1), shiftSizeAt(p, 9), shiftSizeAt(p, 10)]).toEqual([5, 5, 6]);
    expect(p.open_energy).toBe(40);
    // LOCK-19 复议前图钉和开店仍要农场 Lv2（SEN-Q-1206 定了改成 1）。
    expect(p.min_level).toBe(2);
    expect(p.bands.map(b => [b[0], b[1]])).toEqual([['novice', 1], ['skilled', 3], ['veteran', 8]]);
  });

  it('each level opens one of the 13 current ingredients (level 1 four), only by level, nothing from the farm', () => {
    const at = (lv: number) => [...openOf(p.ingredients.sauces, lv), ...openOf(p.ingredients.toppings, lv), ...openOf(p.ingredients.seasonings, lv)];
    expect(at(1).sort()).toEqual(['mushroom', 'pepperoni', 'tomato']);
    const opened = Array.from({ length: 9 }, (_, i) => at(i + 2).filter(x => !at(i + 1).includes(x)));
    expect(opened).toEqual([['corn'], ['pepper'], ['chili'], ['cream'], ['onion'], ['pineapple'], ['herbs'], ['olive'], ['tomato_slice']]);
  });

  it('22 recipes for levels 1–10, two a level (level 1 four with the two known at the start), every clue a trait of its ingredient', () => {
    const ids = Object.keys(p.recipes);
    expect(ids).toHaveLength(22);
    for (let lv = 2; lv <= 10; lv++) expect(ids.filter(id => p.recipes[id].level === lv)).toHaveLength(2);
    expect(ids.filter(id => p.recipes[id].start)).toEqual(['margherita', 'pepperoni']);
    expect(p.recipes.rustic).toEqual({ name: 'Rustic', level: 6, sauce: 'tomato', items: ['mushroom', 'onion', 'pepper'],
      clues: ['from the forest', 'sharp', 'crunchy'] });
    expect(() => withPizza({ recipes: { ...RAW.pizza.recipes, rustic: { ...RAW.pizza.recipes.rustic, clues: ['sweet', 'sharp', 'crunchy'] } } }))
      .toThrow(/recipes.rustic/);
    expect(() => withPizza({ recipes: { ...RAW.pizza.recipes, rustic: { ...RAW.pizza.recipes.rustic, level: 5 } } })).toThrow(/recipes.rustic/);
  });
});

describe('XP and levels (SEN-C-745 calls 2–4)', () => {
  it('level by the cumulative table, capped at 10 this batch', () => {
    expect([0, 39, 40, 84, 85, 594, 595, 2845, 99_999].map(x => levelOfXp(p, x))).toEqual([1, 1, 2, 2, 3, 9, 10, 10, 10]);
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
