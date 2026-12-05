/**
 * 北滩披萨店（SEN-C-437，方案 docs/plans/C-434.md 第四节，数值按所有者 SEN-Q-697）：召唤扣体力、服务端生成订单、按成品描述判分、
 * 四档 26 / 18 / 10 / 4、完美 10% 小费 10、每单 10% 回 4 体力、防重放、防刷。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { maxEnergy } from '../../src/parcels/energy.js';
import { applyFarmCommands, emptyFarm, MAX_COINS, parseFarmCommands, welcome, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { bandIndex, cutDeviation, distinctCuts, emptyPizza, generateOrder, GRID_CELLS, leftCell, openOf, orderDifficulty, orderSig, pizzaOf,
  scorePizza, sliceScore, tierLines, type HalfKey, type PizzaOrder, type PizzaRules, type PizzaState, type PizzaSubmission } from '../../src/parcels/pizza.js';
import { loadParcelRules, parseParcelRules, RULES_FILE, type ParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const RAW = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, RULES_FILE), 'utf8'));
const p = rules.pizza as PizzaRules;
const T0 = Date.UTC(2026, 11, 4, 20);
const PARCEL = 'p-3512001';
const DAY = 86_400_000;

/** 改过 pizza 段的规则（测概率、步骤）。 */
const withPizza = (patch: Partial<PizzaRules>): ParcelRules => parseParcelRules({ ...structuredClone(RAW), pizza: { ...structuredClone(RAW.pizza), ...patch } });
/** 两个概率奖励都不出（定额测金币）。 */
const NO_LUCK = withPizza({ perfect_tip: { chance: 0, coins: 10 }, energy_back: { chance: 0, amount: 4 } });

/** 进过农场、2 级、体力满的农场（过了新手期）。 */
const level2 = (level = 2): ParcelFarmState => ({ ...welcome(rules, emptyFarm(), T0 - 30 * DAY)!, level });

function apply(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules, seed?: () => number) {
  return applyFarmCommands(r, state, commands, now, { parcel_id: PARCEL, ...(seed ? { pizza_seed: seed } : {}) });
}
function run(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules, seed?: () => number): ParcelFarmState {
  const out = apply(state, commands, now, r, seed);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail ?? {})}`);
  return out.state;
}

/** 一张整张番茄酱加芝士的订单（普通顾客，过了教学单）。 */
function order(patch: Partial<PizzaOrder> = {}): PizzaOrder {
  const half = { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' as const }, season: [] };
  return { id: 5, at: T0, look_seed: 1, personality: 'regular', critic: false, vague: false, asked: false, split: false,
    halves: { L: structuredClone(half), R: structuredClone(half) }, bake: 2, slices: 6, special: 'olive', difficulty: 3, ...patch };
}
/** 把订单直接放进存档（已服务 served 位）。 */
const withOrder = (o: PizzaOrder, served = 20, s = level2()): ParcelFarmState =>
  ({ ...s, pizza: { ...emptyPizza(), seq: o.id, order: o, served, first_perfect: true, sig: orderSig(o) } });

/** 照订单做得完全对的成品：酱、芝士涂满对的半边，配料每种放区间下限颗，烤够次数。 */
function perfect(o: PizzaOrder, r: PizzaRules = p): PizzaSubmission {
  const codes = Object.keys(r.ingredients.sauces);
  const halfOf = (i: number): HalfKey => (leftCell(i) ? 'L' : 'R');
  const sauce = Array.from({ length: GRID_CELLS }, (_, i) => { const s = o.halves[halfOf(i)].sauce; return s === null ? 0 : codes.indexOf(s) + 1; });
  const cheese = Array.from({ length: GRID_CELLS }, (_, i) => (o.halves[halfOf(i)].cheese ? 1 : 0));
  const toppings: [string, number, number][] = [], season: [string, number, number][] = [];
  for (const half of ['L', 'R'] as HalfKey[]) {
    const x = half === 'L' ? -0.5 : 0.5;
    const want = { ...o.halves[half].toppings, ...(o.twist?.half === half ? { [o.twist.topping]: o.twist.amount } : {}) };
    let y = -0.8;
    for (const [id, amount] of Object.entries(want))
      for (let k = 0; k < r.amounts[amount][0]; k++, y += 0.05) toppings.push([id, x, y]);
    for (const s of o.halves[half].season) season.push([s, x, 0.7]);
  }
  const bakes: [number, number][] = [];
  let at = 1000;
  for (let i = 0; i < o.bake; i++, at += r.bake_ms + 100) bakes.push([at, at + r.bake_ms]);
  const cuts = Array.from({ length: o.slices / 2 }, (_, j) => (90 + (j * 180) / (o.slices / 2)) % 180);
  return { sauce, cheese, toppings, season, bakes, cuts, box: { slices: o.slices, sealed: true }, t: { topped: 1000, served: at + 100 } };
}
/** 交得出去的时刻：过了最短用时。 */
const serveAt = (o: PizzaOrder) => o.at + 30_000;
const serve = (o: PizzaOrder, pizza: PizzaSubmission): FarmCommand => ({ type: 'pizza_serve', order_id: o.id, pizza });

describe('dynamic_farm.json pizza (SEN-Q-697)', () => {
  it('ships the owner-approved numbers: 8 Energy, 4 back, 24 h, farm Lv2, 26 / 18 / 10 / 4, 10% tip of 10, 10% +4 Energy', () => {
    expect([p.call_energy, p.drop_refund, p.order_ttl_ms, p.min_level]).toEqual([8, 4, 24 * 3600 * 1000, 2]);
    expect(p.tiers.map(t => [t[0], t[2]])).toEqual([['perfect', 26], ['great', 18], ['okay', 10], ['bad', 4]]);
    expect(p.perfect_tip).toEqual({ chance: 0.1, coins: 10 });
    expect(p.energy_back).toEqual({ chance: 0.1, amount: 4 });
    // 分数线、掉落率照方案 3.2；没有每天金币上限这一项（体力就是上限）。
    expect(p.tiers.map(t => [t[1], t[3]])).toEqual([[90, 0.25], [72, 0.1], [45, 0], [0, 0]]);
    expect(Object.keys(p)).not.toContain('daily_coins');
    // SEN-C-440 打开切块、装盒（权重 10、5，方案 1.6 节）。
    expect(p.steps).toEqual(['toppings', 'sauce', 'cheese', 'bake', 'slices', 'box']);
    // SEN-Q-741：块数切错最高只给“满意”，默认打开。
    expect(p.wrong_slices_tier).toBe('great');
  });

  it('refuses out-of-bounds pizza rules at startup; a file without pizza has no shop', () => {
    expect(() => withPizza({ call_energy: 4, drop_refund: 5 })).toThrow(/pizza 不对/);
    expect(() => withPizza({ tiers: [['perfect', 90, 26, 0.25], ['great', 95, 18, 0.1], ['okay', 45, 10, 0], ['bad', 0, 4, 0]] })).toThrow(/tiers\[1\]/);
    expect(() => withPizza({ perfect_tip: { chance: 1.5, coins: 10 } })).toThrow(/perfect_tip/);
    expect(() => withPizza({ wrong_slices_tier: 'superb' as never })).toThrow(/wrong_slices_tier/);
    expect(() => withPizza({ steps: ['toppings', 'glaze' as never] })).toThrow(/steps/);
    const { pizza: _gone, ...raw } = structuredClone(RAW);
    const none = parseParcelRules(raw);
    expect(none.pizza).toBeUndefined();
    expect(apply(level2(), [{ type: 'pizza_call' }], T0, none)).toMatchObject({ ok: false, code: 'NO_PIZZA' });
  });
});

describe('pizza_call / pizza_drop: Energy, one order at a time, 24 h', () => {
  it('takes 8 Energy and writes a server-made order; Lv1 is refused; a second call while one is open is refused', () => {
    expect(apply(level2(1), [{ type: 'pizza_call' }])).toMatchObject({ ok: false, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 2 } });
    const s0 = level2();
    const max = maxEnergy(rules, s0);
    const s = run(s0, [{ type: 'pizza_call' }]);
    expect(s.energy!.value).toBe(max - 8);
    expect(s.pizza).toMatchObject({ seq: 1, served: 0, order: { id: 1, at: T0, personality: 'easygoing' } });
    expect(apply(s, [{ type: 'pizza_call' }], T0 + 1000)).toMatchObject({ ok: false, code: 'ORDER_OPEN', detail: { order_id: 1 } });
  });

  it('without 8 Energy the call is refused with need / have / next_in, nothing changes', () => {
    const s = { ...level2(), energy: { value: 7, at: T0, rested_on: null } };
    const out = apply(s, [{ type: 'pizza_call' }]);
    expect(out).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 8, have: 7 } });
    expect(!out.ok && (out.detail as { next_in: number }).next_in).toBeGreaterThan(0);
  });

  it('dropping gives back 4 (never above the cap) and clears the order; a stale or missing order id is refused', () => {
    const s = run(level2(), [{ type: 'pizza_call' }]);
    expect(apply(s, [{ type: 'pizza_drop', order_id: 2 }])).toMatchObject({ ok: false, code: 'ORDER_MISMATCH', detail: { order_id: 1 } });
    const dropped = run(s, [{ type: 'pizza_drop', order_id: 1 }]);
    expect(dropped.energy!.value).toBe(maxEnergy(rules, s) - 4);
    expect(dropped.pizza).toMatchObject({ order: null, last: { order_id: 1, result: 'dropped', refund: 4 } });
    expect(apply(dropped, [{ type: 'pizza_drop', order_id: 1 }])).toMatchObject({ ok: false, code: 'NO_ORDER' });
    // 体力差 2 点到满：只退 2。
    const nearFull = { ...s, energy: { value: maxEnergy(rules, s) - 2, at: T0, rested_on: null } };
    expect(run(nearFull, [{ type: 'pizza_drop', order_id: 1 }]).pizza!.last).toMatchObject({ refund: 2 });
  });

  it('an order left 24 h is dropped at the next batch (4 back) and the shop can call again', () => {
    const s = { ...run(level2(), [{ type: 'pizza_call' }]), energy: { value: 0, at: T0, rested_on: null } };
    // 23 小时 59 分还在。
    expect(apply(s, [{ type: 'pizza_call' }], T0 + DAY - 60_000)).toMatchObject({ ok: false, code: 'ORDER_OPEN' });
    const later = run({ ...s, energy: { value: 100, at: T0 + DAY, rested_on: null } }, [{ type: 'pizza_call' }], T0 + DAY);
    expect(later.pizza).toMatchObject({ seq: 2, order: { id: 2 }, last: { order_id: 1, result: 'expired', refund: 4 } });
    expect(later.energy!.value).toBe(100 + 4 - 8);
  });
});

describe('pizza_serve: tiers and rewards (SEN-Q-697)', () => {
  const serveWith = (o: PizzaOrder, pz: PizzaSubmission, r = NO_LUCK, s = withOrder(o)) => run(s, [serve(o, pz)], serveAt(o), r);

  it('perfect pays 26, great 18, okay 10, bad 4 for a regular customer', () => {
    const o = order();
    const right = perfect(o);
    expect(serveWith(o, right).pizza!.last).toMatchObject({ result: 'served', score: 100, tier: 'perfect', coins: 26, tip: 0 });
    // 烤差一次：35 + 15 + 15 + 20 × 0.4 + 10 + 5 = 88 分，满意。
    const great = { ...right, bakes: right.bakes.slice(0, 1), t: { ...right.t } };
    expect(serveWith(o, great).pizza!.last).toMatchObject({ score: 88, tier: 'great', coins: 18 });
    // 没芝士、只烤 0 次不行……烤 4 次（差 2）、芝士没撒：35 + 15 + 10 + 5 = 65 分，一般。
    const okayBakes: [number, number][] = [[1000, 5000], [5100, 9100], [9200, 13200], [13300, 17300]];
    const okay = { ...right, cheese: Array(GRID_CELLS).fill(0), bakes: okayBakes, t: { topped: 1000, served: 17400 } };
    expect(serveWith(o, okay).pizza!.last).toMatchObject({ score: 65, tier: 'okay', coins: 10 });
    // 什么都没放，烤 4 次：只剩切块和装盒 15 分，不满意。
    const bad = { ...okay, sauce: Array(GRID_CELLS).fill(0), toppings: [] };
    expect(serveWith(o, bad).pizza!.last).toMatchObject({ score: 15, tier: 'bad', coins: 4 });
    const after = serveWith(o, right);
    expect(after.coins).toBe(26);
    expect(after.pizza).toMatchObject({ order: null, served: 21, perfect_streak: 1, recent: [100] });
  });

  it('slicing and boxing count on the shipped rules (SEN-C-440): a cut short 92, uneven cuts 98, an unsealed box 95, no cuts refused', () => {
    const o = order();
    const right = perfect(o);
    // 少一刀：4 块（差 2 块）切块 0.2：35 + 15 + 15 + 20 + 10 × 0.2 + 5 = 92 分。
    expect(serveWith(o, { ...right, cuts: [90, 0], box: { slices: 4, sealed: true } }).pizza!.last)
      .toMatchObject({ score: 92, parts: { slices: 0.2, box: 1 } });
    // 块数对、最歪的一刀偏 13 度：均匀度一半，切块 0.8 → 98 分。
    expect(serveWith(o, { ...right, cuts: [0, 60, 146] }).pizza!.last).toMatchObject({ score: 98, parts: { slices: 0.8 } });
    // 没封盒，或装进的块数和切出的不一样：装盒 0 → 95 分。
    expect(serveWith(o, { ...right, box: { slices: 6, sealed: false } }).pizza!.last).toMatchObject({ score: 95, parts: { box: 0 } });
    expect(serveWith(o, { ...right, box: { slices: 4, sealed: true } }).pizza!.last).toMatchObject({ score: 95, parts: { box: 0 } });
    // 开了切块、装盒以后，不交切线或装盒就拒收。
    expect(apply(withOrder(o), [serve(o, { ...right, cuts: undefined })], serveAt(o))).toMatchObject({ ok: false, code: 'PIZZA_INPUT', detail: { reason: 'bad_cut' } });
    expect(apply(withOrder(o), [serve(o, { ...right, box: undefined })], serveAt(o))).toMatchObject({ ok: false, code: 'PIZZA_INPUT', detail: { reason: 'bad_box' } });
  });

  it('SEN-Q-741 a wrong slice count caps the tier at great: regular 92 is great for 18, picky stays great, right count unchanged', () => {
    const o = order(), right = perfect(o);
    const short = { ...right, cuts: [90, 0], box: { slices: 4, sealed: true } }; // 92 分，见上一条
    expect(serveWith(o, right).pizza!.last).toMatchObject({ score: 100, tier: 'perfect', coins: 26 });
    expect(serveWith(o, short)).toMatchObject({ coins: 18, pizza: { perfect_streak: 0, recent: [92], last: { score: 92, tier: 'great', coins: 18, tip: 0 } } });
    // 挑剔顾客 92 分本来就是“满意”（门槛 95），封顶后不变：18 × 1.25 = 22.5 → 23。
    const picky = order({ personality: 'picky' });
    expect(serveWith(picky, short).pizza!.last).toMatchObject({ score: 92, tier: 'great', coins: 23 });
    // 多切一刀（8 块）一样封顶；块数对、只是切歪了（98 分）不封顶。
    expect(serveWith(o, { ...right, cuts: [0, 45, 90, 135], box: { slices: 8, sealed: true } }).pizza!.last).toMatchObject({ score: 92, tier: 'great' });
    expect(serveWith(o, { ...right, cuts: [0, 60, 146] }).pizza!.last).toMatchObject({ score: 98, tier: 'perfect', coins: 26 });
    // 封顶只压高不抬低：块数错又少烤一次（80 分）仍是“满意”，更低的照分数线。
    expect(serveWith(o, { ...short, bakes: right.bakes.slice(0, 1) }).pizza!.last).toMatchObject({ score: 80, tier: 'great', coins: 18 });
    // 被封顶的单子不是“完美”，小费不掷。
    const tipping = withPizza({ perfect_tip: { chance: 1, coins: 10 }, energy_back: { chance: 0, amount: 4 } });
    expect(serveWith(o, short, tipping).pizza!.last).toMatchObject({ tier: 'great', coins: 18, tip: 0 });
  });

  it('SEN-Q-741 without wrong_slices_tier a wrong slice count scores as before: regular 92 is perfect for 26', () => {
    const { wrong_slices_tier: _cap, ...raw } = structuredClone(RAW.pizza);
    const off = parseParcelRules({ ...structuredClone(RAW), pizza: { ...raw, perfect_tip: { chance: 0, coins: 10 }, energy_back: { chance: 0, amount: 4 } } });
    expect((off.pizza as PizzaRules).wrong_slices_tier).toBeUndefined();
    const o = order(), right = perfect(o);
    const short = { ...right, cuts: [90, 0], box: { slices: 4, sealed: true } };
    expect(serveWith(o, short, off)).toMatchObject({ coins: 26, pizza: { perfect_streak: 1, last: { score: 92, tier: 'perfect', coins: 26 } } });
    expect(serveWith(order({ personality: 'picky' }), short, off).pizza!.last).toMatchObject({ tier: 'great', coins: 23 });
    expect(serveWith(o, right, off).pizza!.last).toMatchObject({ score: 100, tier: 'perfect', coins: 26 });
  });

  it('personality moves the tier lines and multiplies coins; picky needs 95, easygoing 85; the critic doubles', () => {
    expect(tierLines(p, order({ personality: 'picky' }))).toEqual([95, 77, 50, 0]);
    expect(tierLines(p, order({ personality: 'easygoing' }))).toEqual([85, 67, 40, 0]);
    expect(tierLines(p, order({ critic: true }))).toEqual([98, 80, 53, 0]);
    const o = order();
    const right = perfect(o);
    const great = { ...right, bakes: right.bakes.slice(0, 1) }; // 88 分
    expect(serveWith(order({ personality: 'picky' }), right).pizza!.last).toMatchObject({ tier: 'perfect', coins: 33 }); // 26 × 1.25 = 32.5
    expect(serveWith(order({ personality: 'easygoing' }), great).pizza!.last).toMatchObject({ tier: 'perfect', coins: 26 });
    expect(serveWith(order({ personality: 'generous' }), great).pizza!.last).toMatchObject({ tier: 'great', coins: 25 }); // 18 × 1.4
    expect(serveWith(order({ critic: true }), right).pizza!.last).toMatchObject({ tier: 'perfect', coins: 52 });
    // 招牌配料：满意及以上多 2。
    expect(serveWith(order({ special: 'pepperoni' }), right).pizza!.last).toMatchObject({ coins: 28 });
    // 含糊说法没问就做对 ×1.2；问过了按普通单。
    expect(serveWith(order({ vague: true }), right).pizza!.last).toMatchObject({ coins: 31 });
    expect(serveWith(order({ vague: true, asked: true }), right).pizza!.last).toMatchObject({ coins: 26 });
  });

  it('an in-a-hurry customer takes 10 off after 75 s on the server clock', () => {
    const o = order({ personality: 'hurry' });
    const right = perfect(o);
    expect(run(withOrder(o), [serve(o, right)], o.at + 70_000, NO_LUCK).pizza!.last).toMatchObject({ score: 100, coins: 31 });
    expect(run(withOrder(o), [serve(o, right)], o.at + 80_000, NO_LUCK).pizza!.last).toMatchObject({ score: 90, tier: 'perfect' });
  });

  it('a perfect pizza gets the 10-coin tip when the 10% comes up; never on a lower tier', () => {
    const always = withPizza({ perfect_tip: { chance: 1, coins: 10 }, energy_back: { chance: 0, amount: 4 } });
    const o = order(), right = perfect(o);
    expect(serveWith(o, right, always)).toMatchObject({ coins: 36, pizza: { last: { coins: 36, tip: 10 } } });
    expect(serveWith(o, { ...right, bakes: right.bakes.slice(0, 1) }, always).pizza!.last).toMatchObject({ tier: 'great', coins: 18, tip: 0 });
  });

  it('every pizza brings 4 Energy back when the 10% comes up, up to the cap', () => {
    const always = withPizza({ perfect_tip: { chance: 0, coins: 10 }, energy_back: { chance: 1, amount: 4 } });
    const o = order(), right = perfect(o);
    const low = { ...withOrder(o), energy: { value: 50, at: serveAt(o), rested_on: null } };
    const bad = { ...right, sauce: Array(GRID_CELLS).fill(0), cheese: Array(GRID_CELLS).fill(0), toppings: [] };
    const out = run(low, [serve(o, bad)], serveAt(o), always);
    expect(out.energy!.value).toBe(54);
    expect(out.pizza!.last).toMatchObject({ tier: 'bad', energy: 4 });
    const full = run(withOrder(o), [serve(o, right)], serveAt(o), always);
    expect(full.energy!.value).toBe(maxEnergy(rules, full));
    expect(full.pizza!.last).toMatchObject({ energy: 0 });
  });

  it('with the shipped 10% the tip and the Energy come up about one pizza in ten, from the server random source', () => {
    let tips = 0, perfects = 0, energy = 0;
    const N = 2000;
    for (let i = 0; i < N; i++) {
      const o = order();
      const s = { ...withOrder(o), energy: { value: 50, at: serveAt(o), rested_on: null } };
      const seed = () => (i * 2654435761) >>> 0;
      const last = run(s, [serve(o, perfect(o))], serveAt(o), rules, seed).pizza!.last as { tip: number; energy: number; tier: string };
      perfects += last.tier === 'perfect' ? 1 : 0;
      tips += last.tip === 10 ? 1 : 0;
      energy += last.energy === 4 ? 1 : 0;
    }
    expect(perfects).toBe(N);
    expect(tips / N).toBeGreaterThan(0.08);
    expect(tips / N).toBeLessThan(0.12);
    expect(energy / N).toBeGreaterThan(0.08);
    expect(energy / N).toBeLessThan(0.12);
  });

  it('items: the first perfect always drops; at most 5 a day; the critic\'s perfect gift is extra', () => {
    const drops = withPizza({ perfect_tip: { chance: 0, coins: 10 }, energy_back: { chance: 0, amount: 4 } });
    const o = order();
    const first = run(withOrder(o, 20, level2()), [serve(o, perfect(o))], serveAt(o), drops);
    // withOrder 标了 first_perfect；去掉它看生涯第一次完美。
    const fresh = { ...withOrder(o), pizza: { ...withOrder(o).pizza!, first_perfect: false } };
    const got = run(fresh, [serve(o, perfect(o))], serveAt(o), NO_LUCK).pizza!;
    expect(got.first_perfect).toBe(true);
    expect((got.last as { item: [string, number] | null }).item).not.toBeNull();
    expect(got.day.drops).toBe(1);
    expect(first.pizza!.first_perfect).toBe(true);
    // 掉落率拉满：一天 7 单完美只掉 5 次。
    const sure = withPizza({ perfect_tip: { chance: 0, coins: 10 }, energy_back: { chance: 0, amount: 4 },
      tiers: [['perfect', 90, 26, 1], ['great', 72, 18, 1], ['okay', 45, 10, 0], ['bad', 0, 4, 0]] });
    let s = withOrder(o);
    let items = 0;
    for (let i = 0; i < 7; i++) {
      const next = order({ id: 5 + i, at: T0 + i * 60_000 });
      s = { ...s, pizza: { ...s.pizza!, order: next, seq: next.id } };
      s = run(s, [serve(next, perfect(next))], serveAt(next), sure);
      if ((s.pizza!.last as { item: unknown }).item) items++;
    }
    expect(items).toBe(5);
    expect(s.pizza!.day.drops).toBe(5);
    // 评论家完美：给已解锁最高一档种子 × 3（2 级是卷心菜或玉米），不占当天次数。
    const critic = order({ id: 99, critic: true, at: T0 + 10 * 60_000 });
    s = { ...s, pizza: { ...s.pizza!, order: critic, seq: 99 } };
    const after = run(s, [serve(critic, perfect(critic))], serveAt(critic), sure).pizza!;
    expect((after.last as { item: [string, number] }).item).toEqual([expect.stringMatching(/^seed_(cabbage|corn)$/), 3]);
    expect(after.day.drops).toBe(5);
    // 第二天重新计数。
    const tomorrow = order({ id: 100, at: T0 + DAY });
    const next = run({ ...s, pizza: { ...after, order: tomorrow, seq: 100 } }, [serve(tomorrow, perfect(tomorrow))], serveAt(tomorrow), sure).pizza!;
    expect(next.day.drops).toBe(1);
    // 掉的东西进背包。
    const [id, n] = (next.last as { item: [string, number] }).item;
    expect(n).toBeGreaterThan(0);
    expect(id).toMatch(/^(seed_|bait_worm|wood|stone)/);
  });

  it('coins never pass the balance cap (COINS_CAP), nothing changes', () => {
    const o = order();
    const s = { ...withOrder(o), coins: MAX_COINS - 10 };
    expect(apply(s, [serve(o, perfect(o))], serveAt(o), NO_LUCK)).toMatchObject({ ok: false, code: 'COINS_CAP' });
  });
});

describe('pizza_serve: replay and cheating', () => {
  it('the same order is settled once: a second serve in the batch or later is NO_ORDER; a wrong id ORDER_MISMATCH', () => {
    const o = order();
    const right = perfect(o);
    expect(apply(withOrder(o), [serve(o, right), serve(o, right)], serveAt(o), NO_LUCK)).toMatchObject({ ok: false, index: 1, code: 'NO_ORDER' });
    const once = run(withOrder(o), [serve(o, right)], serveAt(o), NO_LUCK);
    expect(once.coins).toBe(26);
    expect(apply(once, [serve(o, right)], serveAt(o) + 1000, NO_LUCK)).toMatchObject({ ok: false, code: 'NO_ORDER' });
    expect(apply(withOrder(o), [{ ...serve(o, right), order_id: 4 } as FarmCommand], serveAt(o))).toMatchObject({ ok: false, code: 'ORDER_MISMATCH' });
  });

  it('serving before 8 s + 4 s per bake + 2 s for slicing on the server clock is TOO_FAST, whatever the client times say', () => {
    const o = order();
    const right = perfect(o);
    expect(apply(withOrder(o), [serve(o, right)], o.at + 17_999)).toMatchObject({ ok: false, code: 'TOO_FAST', detail: { min_ms: 18_000 } });
    expect(apply(withOrder(o), [serve(o, right)], o.at + 18_000).ok).toBe(true);
  });

  it('client-sent score, tier or coins are ignored', () => {
    const o = order();
    const cmds = parseFarmCommands([{ type: 'pizza_serve', order_id: o.id, pizza: { ...perfect(o), sauce: Array(GRID_CELLS).fill(0), score: 100, tier: 'perfect', coins: 999 } }])!;
    const last = run(withOrder(o), cmds, serveAt(o), NO_LUCK).pizza!.last;
    expect(last).toMatchObject({ score: 85, tier: 'great', coins: 18 });
  });

  it('PIZZA_INPUT reasons', () => {
    const o = order();
    const right = perfect(o);
    const reason = (pz: PizzaSubmission, r: ParcelRules = rules, now = serveAt(o)) => {
      const out = apply(withOrder(o), [serve(o, pz)], now, r);
      return out.ok ? 'ok' : `${out.code}:${(out.detail as { reason?: string } | undefined)?.reason ?? ''}`;
    };
    expect(reason(right)).toBe('ok');
    expect(reason({ ...right, sauce: right.sauce.slice(1) })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, sauce: right.sauce.map(() => 3) })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, cheese: right.cheese.map(() => 0.5) })).toBe('PIZZA_INPUT:bad_grid');
    // 老手段的黑橄榄，这位玩家（已服务 20 位，熟手段）还没开放。
    expect(reason({ ...right, toppings: [...right.toppings, ['olive', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    expect(reason({ ...right, season: [['salt', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    expect(reason({ ...right, toppings: Array.from({ length: 61 }, () => ['pepperoni', 0.2, 0.2] as [string, number, number]) })).toBe('PIZZA_INPUT:too_many');
    expect(reason({ ...right, toppings: [['pepperoni', 0.8, 0.8]] })).toBe('PIZZA_INPUT:off_pizza');
    expect(reason({ ...right, bakes: [] })).toBe('PIZZA_INPUT:bad_bake');
    expect(reason({ ...right, bakes: [[1000, 4000], [4100, 8100]] })).toBe('PIZZA_INPUT:bad_bake'); // 3 秒不够
    expect(reason({ ...right, bakes: [[1000, 5000], [4900, 8900]] })).toBe('PIZZA_INPUT:bad_bake'); // 重叠
    expect(reason({ ...right, bakes: [[500, 4500], [4600, 8600]] })).toBe('PIZZA_INPUT:bad_bake'); // 早于加完料
    expect(reason({ ...right, t: { topped: 1000, served: 9000 } })).toBe('PIZZA_INPUT:bad_time'); // 交付早于出炉
    expect(reason({ ...right, t: { topped: 1000, served: 40_000 } })).toBe('PIZZA_INPUT:bad_time'); // 晚于服务端时钟
    const slicing = withPizza({ steps: ['toppings', 'sauce', 'cheese', 'bake', 'slices', 'box'] });
    expect(reason(right, slicing)).toBe('ok');
    expect(reason({ ...right, cuts: undefined }, slicing)).toBe('PIZZA_INPUT:bad_cut');
    expect(reason({ ...right, cuts: [0, 30, 60, 90, 120, 150, 170, 175, 179] }, slicing)).toBe('PIZZA_INPUT:bad_cut');
    expect(reason({ ...right, cuts: [180] }, slicing)).toBe('PIZZA_INPUT:bad_cut');
    expect(reason({ ...right, box: undefined }, slicing)).toBe('PIZZA_INPUT:bad_box');
    expect(reason({ ...right, box: { slices: -1, sealed: true } }, slicing)).toBe('PIZZA_INPUT:bad_box');
  });

  it('malformed commands are SCHEMA (parseFarmCommands null)', () => {
    const o = order();
    const right = perfect(o);
    expect(parseFarmCommands([{ type: 'pizza_call' }])).toEqual([{ type: 'pizza_call' }]);
    expect(parseFarmCommands([{ type: 'pizza_drop' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_ask', order_id: 0 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, t: { topped: 1 } } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, toppings: [['x', 'a', 0]] } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, sauce: Array(65).fill(0) } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: right }])).toHaveLength(1);
  });

  it('pizza_ask marks a vague order as asked (no Energy)', () => {
    const o = order({ vague: true });
    const s = withOrder(o);
    const asked = run(s, [{ type: 'pizza_ask', order_id: o.id }]);
    expect(asked.pizza!.order!.asked).toBe(true);
    expect(asked.energy!.value).toBe(s.energy?.value ?? maxEnergy(rules, s));
  });
});

describe('scoring rules (plan §1.4)', () => {
  it('toppings: count in range 1, k off 1 − 0.25k, unwanted −0.25 / −0.5, on-the-line counts for both halves', () => {
    const o = order({ split: true, halves: {
      L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: [] },
      R: { sauce: 'tomato', cheese: false, toppings: {}, season: [] } } });
    const right = perfect(o);
    expect(scorePizza(p, o, right).parts.toppings).toBe(1);
    // 左边少 2 颗：0.5；右边多放 1 颗蘑菇：1 − 0.25。
    const few = right.toppings.slice(2);
    expect(scorePizza(p, o, { ...right, toppings: [...few, ['mushroom', 0.5, 0]] }).parts.toppings).toBe((0.5 + 0.75) / 2);
    // 压线的辣肠两半各算一次：右边多出一种不要的。
    expect(scorePizza(p, o, { ...right, toppings: [...right.toppings.slice(1), ['pepperoni', 0.02, 0]] }).parts.toppings).toBe((1 + 0.75) / 2);
  });

  it('sauce and cheese coverage: ≥ 80% is 1, 40–80% linear, wrong sauce ≥ 20% is 0, "no sauce" 1 up to 10%', () => {
    const o = order();
    const right = perfect(o);
    const leftOnly = right.sauce.map((v, i) => (leftCell(i) ? v : 0));
    expect(scorePizza(p, o, { ...right, sauce: leftOnly }).parts.sauce).toBe(0.5);
    // 右边 18 格里 11 格（61%）：(0.611 − 0.4) / 0.4。
    let k = 0;
    const partial = right.sauce.map((v, i) => (leftCell(i) || k++ < 11 ? v : 0));
    expect(scorePizza(p, o, { ...right, sauce: partial }).parts.sauce).toBeCloseTo((1 + (11 / 18 - 0.4) / 0.4) / 2, 3);
    // 右边 4 格白酱（22%）：右边 0。
    k = 0;
    const wrong = right.sauce.map((v, i) => (!leftCell(i) && k++ < 4 ? 2 : v));
    expect(scorePizza(p, o, { ...right, sauce: wrong }).parts.sauce).toBe(0.5);
    const noCheese = order({ halves: { L: { ...o.halves.L, cheese: false }, R: { ...o.halves.R, cheese: false } } });
    expect(scorePizza(p, noCheese, perfect(noCheese)).parts.cheese).toBe(1);
    expect(scorePizza(p, noCheese, { ...perfect(noCheese), cheese: right.cheese }).parts.cheese).toBe(0);
  });

  it('cuts: right count 0.6 + 0.4 × evenness, one cut off 0.2; the split line is fixed at 90°', () => {
    expect(distinctCuts([0, 1, 2, 60, 120, 179])).toEqual([0, 60, 120]);
    expect(cutDeviation([10, 70, 130], false)).toBe(0);
    expect(cutDeviation([10, 70, 130], true)).toBe(20);
    expect(sliceScore(order(), [0, 60, 120])).toBe(1);
    expect(sliceScore(order({ split: true }), [30, 90, 150])).toBe(1);
    expect(sliceScore(order({ split: true }), [10, 70, 130])).toBeCloseTo(0.6, 5);
    expect(sliceScore(order(), [0, 90])).toBe(0.2);
    expect(sliceScore(order(), [0])).toBe(0);
  });
});

describe('order generation (plan §2)', () => {
  const ps = (patch: Partial<PizzaState> = {}): PizzaState => ({ ...emptyPizza(), ...patch });

  it('the first three orders are the fixed tutorial ones, easygoing', () => {
    for (let i = 0; i < 3; i++) {
      const o = generateOrder(rules, ps({ served: i }), 2, T0, 1234 + i, i + 1);
      expect({ split: o.split, halves: o.halves, bake: o.bake, slices: o.slices }).toEqual(p.tutorial[i]);
      expect(o.personality).toBe('easygoing');
    }
  });

  it('the same seed makes the same order; orders only use what the band has opened and stay near its difficulty', () => {
    expect(generateOrder(rules, ps({ served: 30 }), 3, T0, 77, 31)).toEqual(generateOrder(rules, ps({ served: 30 }), 3, T0, 77, 31));
    for (const served of [3, 10, 60]) {
      const band = bandIndex(p, served);
      const [, , lo, hi] = p.bands[band];
      const toppings = new Set(openOf(p, p.ingredients.toppings, band)), sauces = new Set(openOf(p, p.ingredients.sauces, band));
      const seasons = new Set(openOf(p, p.ingredients.seasonings, band));
      for (let seed = 0; seed < 300; seed++) {
        const o = generateOrder(rules, ps({ served }), 5, T0, seed * 7919, served + 1);
        for (const h of [o.halves.L, o.halves.R]) {
          for (const t of Object.keys(h.toppings)) expect(toppings.has(t)).toBe(true);
          expect(h.sauce === null || sauces.has(h.sauce)).toBe(true);
          for (const z of h.season) expect(seasons.has(z)).toBe(true);
        }
        if (o.twist) expect(toppings.has(o.twist.topping)).toBe(true);
        expect(o.difficulty).toBe(orderDifficulty(p, o));
        expect(o.difficulty).toBeLessThanOrEqual(hi + 1);
        if (band === 0) {
          expect(o.personality).not.toBe('hurry');
          expect([o.critic, o.vague, Boolean(o.twist)]).toEqual([false, false, false]);
          expect([1, 2]).toContain(o.bake);
          expect([4, 6]).toContain(o.slices);
        }
        expect(o.difficulty).toBeGreaterThanOrEqual(lo);
        // 半边不同时两边真的不一样。
        if (o.split) expect(JSON.stringify(o.halves.L)).not.toBe(JSON.stringify(o.halves.R));
      }
    }
  });

  it('never repeats the previous order exactly; at most one critic a day; one special event per order', () => {
    const first = generateOrder(rules, ps({ served: 20 }), 3, T0, 5, 21);
    for (let seed = 0; seed < 200; seed++) {
      const o = generateOrder(rules, ps({ served: 20, sig: orderSig(first) }), 3, T0, seed, 22);
      if (seed === 5) expect(orderSig(o)).not.toBe(orderSig(first));
      expect([o.critic, o.vague, Boolean(o.twist)].filter(Boolean).length).toBeLessThanOrEqual(1);
    }
    const critics = withPizza({ critic: { ...p.critic, chance: 1 } });
    let s: ParcelFarmState = { ...level2(3), pizza: { ...emptyPizza(), served: 60 } };
    s = run(s, [{ type: 'pizza_call' }], T0, critics);
    expect(s.pizza!.order!.critic).toBe(true);
    expect(s.pizza!.day.critic).toBe(1);
    s = run(s, [{ type: 'pizza_drop', order_id: s.pizza!.order!.id }, { type: 'pizza_call' }], T0 + 1000, critics);
    expect(s.pizza!.order!.critic).toBe(false);
    // 评论家要农场 3 级。
    const lv2 = run({ ...level2(2), pizza: { ...emptyPizza(), served: 60 } }, [{ type: 'pizza_call' }], T0, critics);
    expect(lv2.pizza!.order!.critic).toBe(false);
  });

  it('three poor orders in a row lower the next target; the server random source decides the order, not the clock', () => {
    const lows = Array.from({ length: 300 }, (_, i) => generateOrder(rules, ps({ served: 60, recent: [20, 30, 40] }), 3, T0, i, 61).difficulty);
    const normal = Array.from({ length: 300 }, (_, i) => generateOrder(rules, ps({ served: 60 }), 3, T0, i, 61).difficulty);
    const avg = (xs: number[]) => xs.reduce((a, b) => a + b, 0) / xs.length;
    expect(avg(lows)).toBeLessThan(avg(normal) - 1);
    // 同一时刻、同一存档，两个随机种子出不同的单（routes.ts 传的是 crypto 随机数）。
    const s = { ...level2(), pizza: { ...emptyPizza(), served: 30 } };
    const a = run(s, [{ type: 'pizza_call' }], T0, rules, () => 1), b = run(s, [{ type: 'pizza_call' }], T0, rules, () => 0xDEADBEEF);
    expect(a.pizza!.order!.look_seed).not.toBe(b.pizza!.order!.look_seed);
  });
});

describe('old saves and old play stay as they were', () => {
  it('a farm that never called a customer gets no pizza field from other commands; pizzaOf drops malformed parts', () => {
    const s = level2();
    const sold = run({ ...s, bag: { wood: 2 } }, [{ type: 'sell', item: 'wood', count: 2 }]);
    expect(sold.pizza).toBeUndefined();
    expect(sold.coins).toBe(4);
    expect(pizzaOf({ seq: 'x', order: { id: 1 }, served: 3, day: { key: 'bad' } })).toEqual({ ...emptyPizza(), served: 3 });
  });
});
