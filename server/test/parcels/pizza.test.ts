/**
 * 北滩披萨店（SEN-C-437，方案 docs/plans/C-434.md 第四节，数值按所有者 SEN-Q-697）：服务端生成订单、按成品描述判分、
 * 四档 26 / 18 / 10 / 4、完美 10% 小费 10、防重放、防刷。
 * SEN-C-478（所有者 SEN-Q-762 第 1～3 条、SEN-Q-763）：开店 40 体力接一组 5 位、放走不退、确认退出作废剩下的、意外中断续做、
 * 每组 #1～#5、收店汇总；结算只给金币和小费；半边不分左右；九成以上有酱有芝士；菜名；按颗数计分；烤一次满分；记下用时。
 * SEN-C-483（所有者 SEN-Q-768 plan1_recommended）：砖炉转饼按 8 扇区重算火候（熟度 12 + 均匀 8），小费按交单心情 × 档位查表，
 * 急性子耐心 × 0.7、小费 × 1.5，不再扣总分。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { maxEnergy } from '../../src/parcels/energy.js';
import { applyFarmCommands, emptyFarm, MAX_COINS, parseFarmCommands, welcome, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { bakeModel, bakeScore, bandIndex, cellArea, cutDeviation, distinctCuts, emptyPizza, FACE, generateOrder, GRID_CELLS, leftCell, mirrored, openOf, orderDifficulty,
  orderSig, ovenFor, patienceMs, pizzaName, pizzaOf, scorePizza, sliceScore, tierLines, toppingScore, type BakeRecord, type HalfKey, type HalfOrder,
  type Oven, type PizzaOrder, type PizzaRules, type PizzaState, type PizzaSubmission, type ShiftEntry } from '../../src/parcels/pizza.js';
import type { Piece } from '../../src/parcels/pizza_skill.js';
import { loadParcelRules, parseParcelRules, RULES_FILE, type ParcelRules } from '../../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const RAW = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, RULES_FILE), 'utf8'));
const p = rules.pizza as PizzaRules;
const T0 = Date.UTC(2026, 11, 4, 20);
const PARCEL = 'p-3512001';
const DAY = 86_400_000;

/** 改过 pizza 段的规则（测概率、步骤）。 */
const withPizza = (patch: Record<string, unknown>): ParcelRules =>
  parseParcelRules({ ...structuredClone(RAW), pizza: { ...structuredClone(RAW.pizza), ...patch } });
/** 小费表全 0（定额测金币；SEN-Q-768 起小费按心情查表，不再随机）。 */
const NO_TIP = { ...RAW.pizza.patience, tips: { happy: [0, 0, 0, 0], calm: [0, 0, 0, 0], impatient: [0, 0, 0, 0], angry: [0, 0, 0, 0] } };
const NO_LUCK = withPizza({ patience: NO_TIP });
/** SEN-C-753：摆法不计分（只测颗数的用）。 */
/** SEN-C-753：只出明单（测明单的难度、评论家）。 */
const PLAIN_ONLY = withPizza({ orders: { ...RAW.pizza.orders, kinds: { plain: 1, named: 0, mystery: 0 } } });
const COUNT_ONLY = withPizza({ placement: { ...RAW.pizza.placement, weight: 0 } }).pizza!;

/** 进过农场、2 级、体力满的农场（过了新手期）。 */
const level2 = (level = 2): ParcelFarmState => ({ ...welcome(rules, emptyFarm(), T0 - 30 * DAY)!, level });

/** SEN-C-848：一把固定的 32 字节掷数钥匙（rolls.ts），按编号取。 */
const KEY = (n: number) => createHash('sha256').update(`pizza-key-${n}`).digest('hex');
/** key 是存档的掷数钥匙：给了就按正式服（keyed_rolls）掷；不给按 pizzaSeed。 */
function apply(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules, key?: string) {
  return applyFarmCommands(r, key ? { ...state, roll_key: key } : state, commands, now, { parcel_id: PARCEL, ...(key ? { keyed_rolls: true } : {}) });
}
function run(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules, key?: string): ParcelFarmState {
  const out = apply(state, commands, now, r, key);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail ?? {})}`);
  return out.state;
}
const OPEN: FarmCommand = { type: 'pizza_open' };

/** 一张整张番茄酱加芝士加辣肠的订单（普通顾客，过了教学单）。 */
function order(patch: Partial<PizzaOrder> = {}): PizzaOrder {
  const half = { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' as const }, season: [] };
  return { id: 5, at: T0, look_seed: 1, personality: 'regular', critic: false, vague: false, asked: false, split: false,
    halves: { L: structuredClone(half), R: structuredClone(half) }, slices: 6, special: 'olive', difficulty: 3, ...patch };
}
/** 把订单直接放进存档（已服务 served 位，没有开着的一组：交完不来下一位）。 */
const withOrder = (o: PizzaOrder, served = 20, s = level2()): ParcelFarmState =>
  ({ ...s, pizza: { ...emptyPizza(), seq: o.id, order: o, served, sig: orderSig(o), ...ALL_OPEN } });
/** SEN-C-753：披萨 10 级（这一批的料全开），收店不再升级。 */
const ALL_OPEN = { level: 10, xp: 595 };
/** 把订单放进开着的一组，它是第 results.length + 1 位。 */
const inShift = (o: PizzaOrder, results: ShiftEntry[] = [], s = level2()): ParcelFarmState =>
  ({ ...s, pizza: { ...emptyPizza(), seq: o.id, order: { ...o, no: results.length + 1 }, served: 20, sig: orderSig(o), shifts: 1, ...ALL_OPEN,
    shift: { id: 1, opened_at: T0, size: 5, results } } });

/**
 * 烤得正好的一次（SEN-C-483）：从进炉起一直匀速转（每 100 毫秒一个点，dps 度/秒），找平均熟度最接近目标的出炉时刻。
 * 窜火、换边都在，匀速转够快就烤得匀。
 */
function idealBake(oven: Oven, inMs = 1000, dps = 150, r: PizzaRules = p): BakeRecord {
  let best = { dur: 0, off: Infinity };
  for (let dur = r.oven.min_ms; dur <= r.oven.max_ms; dur += 50) {
    const turns = Array.from({ length: Math.floor(dur / 100) }, (_, i) => [(i + 1) * 100, ((i + 1) * dps) / 10] as [number, number]);
    const off = Math.abs(bakeModel(r.oven, oven, turns, dur).mean - 100);
    if (off < best.off) best = { dur, off };
    else if (off > best.off + 5) break;
  }
  const turns = Array.from({ length: Math.floor(best.dur / 100) }, (_, i) => [(i + 1) * 100, ((i + 1) * dps) / 10] as [number, number]);
  return { in_ms: inMs, out_ms: inMs + best.dur, turns };
}
/** 测试用的炉况：火在左边（180°）、新手段强度，没有窜火和换边。 */
const NOVICE_OVEN: Oven = { side: 180, strength: 0.4, width: 0.15, ms: 10_000, flares: [] };

/**
 * SEN-C-753：照摆法放好的 n 块料（这一半里均匀、半径 0.42 / 0.62 交替，内圈外圈都算、同种不重叠；芝士下的料带 1）。
 */
function placed(id: string, half: HalfKey, n: number, r: PizzaRules = p): Piece[] {
  const under = r.placement.by[id]?.layer === 'under' ? 1 : 0;
  return Array.from({ length: n }, (_, k) => {
    const deg = (half === 'L' ? 90 : 270) + ((k + 0.5) * 180) / n, rad = k % 2 ? 0.62 : 0.42;
    const a = (deg * Math.PI) / 180;
    return [id, Math.round(rad * Math.cos(a) * 1000) / 1000, Math.round(rad * Math.sin(a) * 1000) / 1000, under] as Piece;
  });
}
/**
 * 照订单做得完全对的成品：酱、芝士涂满对的半边，配料每种放区间下限颗，调料放 season_amount 的下限颗，烤够次数
 * （改版后 bake_right 次，改版前的单按它的 bake）。
 */
function perfect(o: PizzaOrder, r: PizzaRules = p): PizzaSubmission {
  const codes = Object.keys(r.ingredients.sauces);
  const halfOf = (i: number): HalfKey => (leftCell(i) ? 'L' : 'R');
  const sauce = Array.from({ length: GRID_CELLS }, (_, i) => { const s = o.halves[halfOf(i)].sauce; return s === null ? 0 : codes.indexOf(s) + 1; });
  const cheese = Array.from({ length: GRID_CELLS }, (_, i) => (o.halves[halfOf(i)].cheese ? 1 : 0));
  const toppings: Piece[] = [], season: Piece[] = [];
  for (const half of ['L', 'R'] as HalfKey[]) {
    const want = { ...o.halves[half].toppings, ...(o.twist?.half === half ? { [o.twist.topping]: o.twist.amount } : {}) };
    for (const [id, amount] of Object.entries(want)) toppings.push(...placed(id, half, r.amounts[amount][0], r));
    // 调料至少 3 撮，才能每块扇面都有（SEN-C-753 摆法）。
    const pinches = o.bake === undefined ? Math.max(3, r.amounts[r.season_amount][0]) : 1;
    for (const s of o.halves[half].season) season.push(...placed(s, half, pinches, r));
  }
  const cuts = Array.from({ length: o.slices / 2 }, (_, j) => (90 + (j * 180) / (o.slices / 2)) % 180);
  // 带炉况的单（SEN-C-483 起生成的）交一次转饼记录；之前的单交每次烤的时刻。
  if (o.oven) {
    const bake = idealBake(o.oven, 1000, 150, r);
    return { sauce, cheese, toppings, season, bakes: [], bake, cuts, box: { slices: o.slices, sealed: true }, t: { topped: 1000, served: bake.out_ms + 100 } };
  }
  const bakes: [number, number][] = [];
  let at = 1000;
  for (let i = 0; i < (o.bake ?? r.bake_right); i++, at += r.bake_ms + 100) bakes.push([at, at + r.bake_ms]);
  return { sauce, cheese, toppings, season, bakes, cuts, box: { slices: o.slices, sealed: true }, t: { topped: 1000, served: at + 100 } };
}
/** 交得出去的时刻：过了最短用时。 */
const serveAt = (o: PizzaOrder) => o.at + 30_000;
const serve = (o: PizzaOrder, pizza: PizzaSubmission): FarmCommand => ({ type: 'pizza_serve', order_id: o.id, pizza });
/** 存档里开着的这一位（没有就报错）。 */
const current = (s: ParcelFarmState): PizzaOrder => { if (!s.pizza?.order) throw new Error('no order'); return s.pizza.order; };
/** 把当前这位做对交掉，返回交单后的存档。 */
const servePerfect = (s: ParcelFarmState, r: ParcelRules = NO_LUCK): ParcelFarmState => {
  const o = current(s);
  return run(s, [serve(o, perfect(o))], serveAt(o), r);
};

describe('dynamic_farm.json pizza (SEN-Q-697, SEN-C-478)', () => {
  it('ships the owner-approved numbers: open 40 for 5, 24 h, farm Lv2, 26 / 18 / 10 / 4, no Energy back, no items', () => {
    expect([p.open_energy, p.shift_size, p.order_ttl_ms, p.min_level]).toEqual([40, 5, 24 * 3600 * 1000, 1]);
    // 5 位 × 原来每位 8 点 = 40（C-473#17 第 4 题），金币档位不变。
    expect(p.tiers).toEqual([['perfect', 90, 26], ['great', 72, 18], ['okay', 45, 10], ['bad', 0, 4]]);
    // SEN-Q-768：完美 10% 概率 +10 的小费去掉了。
    expect(Object.keys(p)).not.toContain('perfect_tip');
    // Q-762 第 1 条“只给金币和小费”：回体力的配置项留着，默认 0（C-478#12 a）；没有掉落池和评论家礼物。
    expect(p.energy_back.chance).toBe(0);
    expect(Object.keys(p)).not.toContain('drops');
    expect(Object.keys(p.critic)).not.toContain('gift_amount');
    expect(Object.keys(p)).not.toContain('daily_coins');
    expect(Object.keys(p)).not.toContain('call_energy');
    // 下一位 1.5 秒后到柜台；烤一次满分；调料按“少量”的颗数；没酱或没芝士的订单最多 8%。
    expect([p.arrival_ms, p.bake_right, p.season_amount, p.bare_chance]).toEqual([1500, 1, 'few', 0.08]);
    expect(p.steps).toEqual(['toppings', 'sauce', 'cheese', 'bake', 'slices', 'box']);
    expect(p.wrong_slices_tier).toBe('great');
    // SEN-Q-810：有明显错误最高只给“满意”。
    expect(p.mistake_tier).toBe('great');
  });

  it('refuses out-of-bounds pizza rules at startup; a file without pizza has no shop', () => {
    expect(() => withPizza({ shift_size: 0 })).toThrow(/pizza 不对/);
    expect(() => withPizza({ open_energy: -1 })).toThrow(/pizza 不对/);
    expect(() => withPizza({ bake_right: 0 })).toThrow(/pizza 不对/);
    expect(() => withPizza({ tiers: [['perfect', 90, 26], ['great', 95, 18], ['okay', 45, 10], ['bad', 0, 4]] })).toThrow(/tiers\[1\]/);
    expect(() => withPizza({ tiers: [['perfect', 90, 26, 0.25], ['great', 72, 18, 0.1], ['okay', 45, 10, 0], ['bad', 0, 4, 0]] })).toThrow(/tiers\[0\]/);
    expect(() => withPizza({ patience: { ...RAW.pizza.patience, moods: [0.75, 0.5, 1] } })).toThrow(/patience/);
    expect(() => withPizza({ patience: { ...RAW.pizza.patience, tips: { ...RAW.pizza.patience.tips, angry: [0, 0, 0] } } })).toThrow(/patience/);
    expect(() => withPizza({ oven: { ...RAW.pizza.oven, even_zero: 0.1 } })).toThrow(/pizza.oven 不对/);
    const { veteran: _v, ...bands } = RAW.pizza.oven.bands;
    expect(() => withPizza({ oven: { ...RAW.pizza.oven, bands } })).toThrow(/oven.bands.veteran/);
    expect(() => withPizza({ personalities: { ...RAW.pizza.personalities, hurry: { ...RAW.pizza.personalities.hurry, patience_mult: 0 } } }))
      .toThrow(/personalities.hurry/);
    expect(() => withPizza({ wrong_slices_tier: 'superb' })).toThrow(/wrong_slices_tier/);
    expect(() => withPizza({ mistake_tier: 'superb' })).toThrow(/mistake_tier/);
    expect(() => withPizza({ steps: ['toppings', 'glaze'] })).toThrow(/steps/);
    expect(() => withPizza({ season_amount: 'heaps' })).toThrow(/season_amount/);
    expect(() => withPizza({ bare_chance: 2 })).toThrow(/订单生成参数/);
    expect(() => withPizza({ names: { ...RAW.pizza.names, toppings: { ...RAW.pizza.names.toppings, corn: 'Pepperoni' } } })).toThrow(/重复/);
    expect(() => withPizza({ names: { ...RAW.pizza.names, toppings: { ...RAW.pizza.names.toppings, corn: 'Corn & Co' } } })).toThrow(/names/);
    const { pizza: _gone, ...raw } = structuredClone(RAW);
    const none = parseParcelRules(raw);
    expect(none.pizza).toBeUndefined();
    expect(apply(level2(), [OPEN], T0, none)).toMatchObject({ ok: false, code: 'NO_PIZZA' });
  });
});

describe('pizza_open: 40 Energy for a shift of 5 (SEN-Q-763)', () => {
  it('takes 40 Energy and opens shift 1 with customer #1; open from farm Lv1; opening again (a double tap, a replay) is SHIFT_OPEN', () => {
    // LOCK-19 复议（SEN-Q-1231）：规则表 min_level 为 1，农场 1 级就能开；表里写高了仍按它拒收。
    expect(apply(level2(1), [OPEN])).toMatchObject({ ok: true });
    expect(apply(level2(1), [OPEN], T0, withPizza({ min_level: 2 }))).toMatchObject({ ok: false, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 2 } });
    const s0 = level2();
    const max = maxEnergy(rules, s0);
    const s = run(s0, [OPEN]);
    expect(s.energy!.value).toBe(max - 40);
    expect(s.pizza).toMatchObject({ seq: 1, served: 0, shifts: 1, shift: { id: 1, opened_at: T0, size: 5, results: [] },
      order: { id: 1, no: 1, at: T0, personality: 'easygoing' } });
    expect(s.pizza!.order!.bake).toBeUndefined();
    expect(apply(s, [OPEN], T0 + 1000)).toMatchObject({ ok: false, code: 'SHIFT_OPEN', detail: { shift_id: 1 } });
    // 一批里连点两下：整批拒收，体力一点没扣。
    expect(apply(s0, [OPEN, OPEN])).toMatchObject({ ok: false, index: 1, code: 'SHIFT_OPEN' });
  });

  it('without 40 Energy the shop does not open (39 is not enough), with need / have / next_in, nothing changes', () => {
    const s = { ...level2(), energy: { value: 39, at: T0, rested_on: null } };
    const out = apply(s, [OPEN]);
    expect(out).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 40, have: 39 } });
    expect(!out.ok && (out.detail as { next_in: number }).next_in).toBeGreaterThan(0);
    expect(run({ ...s, energy: { value: 40, at: T0, rested_on: null } }, [OPEN]).energy!.value).toBe(0);
  });

  it('five customers, served or let go, each next one 1.5 s after; #1–#5; the fifth closes with a summary; the next shift is #1 again', () => {
    const s0 = level2();
    const max = maxEnergy(rules, s0);
    let s = run(s0, [OPEN]);
    const coins0 = s.coins;
    // #1 交了：#2 在交单 1.5 秒后到柜台，同一组。
    let o = current(s);
    s = servePerfect(s);
    expect(s.pizza).toMatchObject({ shift: { id: 1, results: [{ no: 1, order_id: o.id, result: 'served', tier: 'perfect', coins: 26, tip: 0 }] },
      order: { id: 2, no: 2, at: serveAt(o) + 1500 }, last: { order_id: 1, no: 1, result: 'served', served_ms: 30_000 } });
    // #2 放走：不退体力、没有金币，算进 5 位，#3 来。
    o = current(s);
    const before = s.energy!.value;
    s = run(s, [{ type: 'pizza_drop', order_id: o.id }], o.at + 5000);
    expect(s.energy!.value).toBe(before);
    expect(s.pizza).toMatchObject({ order: { id: 3, no: 3, at: o.at + 5000 + 1500 }, last: { order_id: 2, no: 2, result: 'dropped' } });
    expect(s.pizza!.last).not.toHaveProperty('refund');
    expect(s.pizza!.shift!.results.map(r => [r.no, r.result])).toEqual([[1, 'served'], [2, 'dropped']]);
    s = servePerfect(s);
    s = servePerfect(s);
    expect(current(s).no).toBe(5);
    o = current(s);
    s = servePerfect(s);
    // 第 5 位交完收店：没有下一位，汇总是这一组的金币、小费和每位的结果。
    expect(s.pizza!.order).toBeNull();
    expect(s.pizza!.shift).toBeNull();
    const sum = s.pizza!.last_shift!;
    expect(sum).toMatchObject({ id: 1, opened_at: T0, closed_at: serveAt(o), end: 'done', size: 5, tip: 0 });
    expect(sum.results.map(r => [r.no, r.result])).toEqual([[1, 'served'], [2, 'dropped'], [3, 'served'], [4, 'served'], [5, 'served']]);
    expect(sum.coins).toBe(s.coins - coins0);
    expect(sum.results.every(r => r.result === 'dropped' || r.served_ms === 30_000)).toBe(true);
    // 交完了再交、再放走：NO_ORDER。
    expect(apply(s, [serve(o, perfect(o))], serveAt(o) + 1000)).toMatchObject({ ok: false, code: 'NO_ORDER' });
    // 再开一组：又扣 40，编号从 #1 起（单号接着涨）。
    const t1 = serveAt(o) + 60_000;
    const next = run({ ...s, energy: { value: max, at: t1, rested_on: null } }, [OPEN], t1);
    expect(next.energy!.value).toBe(max - 40);
    expect(next.pizza).toMatchObject({ shifts: 2, shift: { id: 2, results: [] }, order: { id: 6, no: 1, at: t1 } });
  });

  it('closing (after the confirm): the current order and the rest void, no Energy back, what was served stays paid', () => {
    let s = run(level2(), [OPEN]);
    s = servePerfect(s);
    const o = current(s);
    const [coins, energy] = [s.coins, s.energy!.value];
    expect(apply(s, [{ type: 'pizza_close', shift_id: 2 }], o.at + 1000)).toMatchObject({ ok: false, code: 'SHIFT_MISMATCH', detail: { shift_id: 1 } });
    const closed = run(s, [{ type: 'pizza_close', shift_id: 1 }], o.at + 1000);
    expect([closed.coins, closed.energy!.value]).toEqual([coins, energy]);
    expect(closed.pizza).toMatchObject({ order: null, shift: null, last_shift: { id: 1, end: 'closed', closed_at: o.at + 1000, coins: 26 } });
    expect(closed.pizza!.last_shift!.results).toHaveLength(1);
    // 作废的那一单交不了，也不能再收一次店。
    expect(apply(closed, [serve(o, perfect(o))], serveAt(o))).toMatchObject({ ok: false, code: 'NO_ORDER' });
    expect(apply(closed, [{ type: 'pizza_close', shift_id: 1 }], o.at + 2000)).toMatchObject({ ok: false, code: 'NO_SHIFT' });
  });

  it('an interruption (background, network, crash) changes nothing: the save read back has the same shift and the same order', () => {
    let s = run(level2(), [OPEN]);
    s = servePerfect(s);
    const saved = JSON.parse(JSON.stringify(s.pizza));
    expect(pizzaOf(saved)).toEqual(s.pizza);
    // 隔了 3 小时回来，别的命令照常，这一组、这一单都还在。
    const later = run({ ...s, pizza: saved }, [{ type: 'pizza_ask', order_id: current(s).id }], T0 + 3 * 3600_000);
    expect(later.pizza!.shift).toEqual(s.pizza!.shift);
    expect({ ...later.pizza!.order, asked: false }).toEqual({ ...current(s), asked: false });
  });

  it('an order left 24 h after it arrived closes the shift as expired, no Energy back; then the shop can open again', () => {
    let s = run(level2(), [OPEN]);
    s = servePerfect(s);
    const o = current(s);
    s = { ...s, energy: { value: 0, at: o.at, rested_on: null } };
    expect(apply(s, [OPEN], o.at + DAY - 60_000)).toMatchObject({ ok: false, code: 'SHIFT_OPEN' });
    const later = run({ ...s, energy: { value: 100, at: o.at + DAY, rested_on: null } }, [OPEN], o.at + DAY);
    expect(later.pizza).toMatchObject({ shift: { id: 2 }, order: { no: 1 }, last: { order_id: o.id, no: 2, result: 'expired' },
      last_shift: { id: 1, end: 'expired', closed_at: o.at + DAY, coins: 26 } });
    expect(later.pizza!.last).not.toHaveProperty('refund');
    expect(later.energy!.value).toBe(100 - 40);
  });
});

describe('pizza_serve: tiers and rewards (SEN-Q-697, SEN-Q-762)', () => {
  const serveWith = (o: PizzaOrder, pz: PizzaSubmission, r = NO_LUCK, s = withOrder(o)) => run(s, [serve(o, pz)], serveAt(o), r);

  it('perfect pays 26, great 18, okay 10, bad 4 for a regular customer; one bake is the right bake', () => {
    const o = order();
    const right = perfect(o);
    expect(right.bakes).toHaveLength(1);
    expect(serveWith(o, right).pizza!.last).toMatchObject({ result: 'served', score: 100, tier: 'perfect', coins: 26, tip: 0 });
    // 多烤一次：35 + 15 + 15 + 20 × 0.4 + 10 + 5 = 88 分，满意。
    const great = { ...right, bakes: [[1000, 5000], [5100, 9100]] as [number, number][], t: { topped: 1000, served: 9200 } };
    expect(serveWith(o, great).pizza!.last).toMatchObject({ score: 88, tier: 'great', coins: 18 });
    // 烤 4 次（差 3）、芝士没撒：35 + 15 + 10 + 5 = 65 分，一般。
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

  it('settles coins and the tip only: no item in the bag or in pizza.last, a first perfect and the critic\'s perfect included (T-04)', () => {
    const o = order();
    const s = { ...withOrder(o), bag: { wood: 1 } };
    const out = run(s, [serve(o, perfect(o))], serveAt(o), rules, KEY(0));
    expect(out.bag).toEqual({ wood: 1 });
    expect(out.pizza!.last).not.toHaveProperty('item');
    const critic = order({ critic: true });
    const c = run({ ...withOrder(critic, 60, level2(5)), bag: {} }, [serve(critic, perfect(critic))], serveAt(critic), NO_LUCK);
    expect(c.pizza!.last).toMatchObject({ tier: 'perfect', coins: 52 });
    expect(c.bag).toEqual({});
    // 存档里不再有掉落计数、第一次完美的记录。
    expect(out.pizza).not.toHaveProperty('first_perfect');
    expect(out.pizza!.day).not.toHaveProperty('drops');
  });

  it('the time from the customer reaching the counter to the serve is kept (served_ms), in pizza.last and the shift', () => {
    const o = order();
    expect(run(withOrder(o), [serve(o, perfect(o))], o.at + 42_345, NO_LUCK).pizza!.last).toMatchObject({ served_ms: 42_345 });
    const s = run(inShift(o), [serve(o, perfect(o))], o.at + 51_000, NO_LUCK);
    expect(s.pizza!.shift!.results[0]).toMatchObject({ no: 1, served_ms: 51_000 });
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
    // 封顶只压高不抬低：块数错又多烤一次（80 分）仍是“满意”，更低的照分数线。
    const twice = { ...short, bakes: [[1000, 5000], [5100, 9100]] as [number, number][], t: { topped: 1000, served: 9200 } };
    expect(serveWith(o, twice).pizza!.last).toMatchObject({ score: 80, tier: 'great', coins: 18 });
    // 被封顶的单子按“满意”查小费（开心时 3），不按完美的 4。
    expect(serveWith(o, short, rules).pizza!.last).toMatchObject({ tier: 'great', coins: 21, tip: 3, mood: 'happy' });
  });

  it('SEN-Q-741 without wrong_slices_tier a wrong slice count scores as before: regular 92 is perfect for 26', () => {
    const { wrong_slices_tier: _cap, ...raw } = structuredClone(RAW.pizza);
    const off = parseParcelRules({ ...structuredClone(RAW), pizza: { ...raw, patience: NO_TIP } });
    expect((off.pizza as PizzaRules).wrong_slices_tier).toBeUndefined();
    const o = order(), right = perfect(o);
    const short = { ...right, cuts: [90, 0], box: { slices: 4, sealed: true } };
    expect(serveWith(o, short, off)).toMatchObject({ coins: 26, pizza: { perfect_streak: 1, last: { score: 92, tier: 'perfect', coins: 26 } } });
    expect(serveWith(order({ personality: 'picky' }), short, off).pizza!.last).toMatchObject({ tier: 'great', coins: 23 });
    expect(serveWith(o, right, off).pizza!.last).toMatchObject({ score: 100, tier: 'perfect', coins: 26 });
  });

  describe('SEN-Q-810 an obvious mistake (burnt, a topping left off or a wrong one) caps the tier at great, whatever the score', () => {
    /** 照订单转着烤，在平均熟度到目标的 k 倍时出炉（新手炉况没有窜火、换边，熟度随时间线性涨）。 */
    const bakedTo = (o: PizzaOrder, k: number): PizzaSubmission => {
      const right = perfect(o), b = right.bake!;
      const dur = Math.round((b.out_ms - b.in_ms) * k / 50) * 50;
      const turns = Array.from({ length: Math.floor(dur / 100) }, (_, i) => [(i + 1) * 100, ((i + 1) * 150) / 10] as [number, number]);
      return { ...right, bake: { in_ms: b.in_ms, out_ms: b.in_ms + dur, turns }, t: { topped: 1000, served: b.in_ms + dur + 100 } };
    };
    const ovenOrder = (patch: Partial<PizzaOrder> = {}) => order({ oven: NOVICE_OVEN, ...patch });

    it('burnt (the client\'s Burnt!: mean doneness over 1.25 × the target): 93 for an easygoing customer is great, not perfect', () => {
      const o = ovenOrder({ personality: 'easygoing' });
      const burnt = bakedTo(o, 1.3);
      expect(bakeModel(p.oven, o.oven!, burnt.bake!.turns, burnt.bake!.out_ms - burnt.bake!.in_ms).mean).toBeGreaterThan(125);
      const last = serveWith(o, burnt).pizza!.last;
      expect(last).toMatchObject({ result: 'served', tier: 'great', coins: 18, mistake: 'burnt' });
      expect((last as { score: number }).score).toBeGreaterThanOrEqual(90);
      // 普通顾客（档位线 90）一样封顶；小费按“满意”查（开心 3）。
      expect(serveWith(ovenOrder(), burnt, rules).pizza!.last).toMatchObject({ tier: 'great', tip: 3, coins: 21, mistake: 'burnt' });
      // 烤过头但没焦（1.2 倍，客户端 over）不算明显错误。
      const over = serveWith(o, bakedTo(o, 1.2)).pizza!.last;
      expect(over).toMatchObject({ tier: 'perfect', coins: 26 });
      expect(over).not.toHaveProperty('mistake');
    });

    it('a topping left off one half (toppings 0.75, 91) or two of an unwanted one on a half is great; the shift entry agrees', () => {
      const o = order({ personality: 'easygoing', halves: { L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal', mushroom: 'normal' }, season: [] },
        R: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal', mushroom: 'normal' }, season: [] } } });
      const right = perfect(o);
      expect(serveWith(o, right).pizza!.last).toMatchObject({ score: 100, tier: 'perfect' });
      const leftOff = { ...right, toppings: right.toppings.filter(([id, x]) => !(id === 'mushroom' && x > 0)) };
      expect(serveWith(o, leftOff).pizza!.last).toMatchObject({ score: 91, tier: 'great', coins: 18, parts: { toppings: 0.75 }, mistake: 'toppings' });
      const wrong = { ...right, toppings: [...right.toppings, ['corn', 0.5, 0.3], ['corn', 0.5, 0.4]] as [string, number, number][] };
      expect(serveWith(o, wrong).pizza!.last).toMatchObject({ score: 91, tier: 'great', mistake: 'toppings' });
      // 结算记录（一组里的这一位）和 pizza.last 同一档、同样金币。
      const shift = run(inShift(o), [serve(o, leftOff)], serveAt(o), rules);
      const last = shift.pizza!.last as { tier: string; coins: number; tip: number };
      expect(shift.pizza!.shift!.results[0]).toMatchObject({ tier: 'great', coins: last.coins, tip: last.tip });
      // 一颗没要的（扣 0.25，96 分）或份量少一颗（区间外一颗 0.75）不算明显错误，照分数线。
      const one = { ...right, toppings: [...right.toppings, ['corn', 0.5, 0.3]] as [string, number, number][] };
      expect(serveWith(o, one).pizza!.last).toMatchObject({ score: 96, tier: 'perfect' });
      const fewer = { ...right, toppings: right.toppings.filter((t, i) => !(t[0] === 'mushroom' && t[1] > 0 && i === right.toppings.findIndex(u => u[0] === 'mushroom' && u[1] > 0))) };
      const short = serveWith(o, fewer).pizza!.last;
      expect(short).toMatchObject({ tier: 'perfect' });
      expect(short).not.toHaveProperty('mistake');
      // 一种调料一撮没放也算少放一种料。
      const herbs = order({ personality: 'easygoing', halves: { L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: ['herbs'] },
        R: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: ['herbs'] } } });
      const noHerbs = { ...perfect(herbs), season: perfect(herbs).season.filter(([, x]) => x < 0) };
      expect(serveWith(herbs, noHerbs).pizza!.last).toMatchObject({ tier: 'great', mistake: 'toppings' });
    });

    it('half and half judges the mistake on the same matching as the score: swapped halves are no mistake', () => {
      const L: HalfOrder = { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: [] };
      const R: HalfOrder = { sauce: 'tomato', cheese: true, toppings: { mushroom: 'normal' }, season: [] };
      const o = order({ personality: 'easygoing', split: true, halves: { L, R } });
      const swapped = perfect(order({ split: true, halves: { L: R, R: L } }));
      const last = serveWith(o, swapped).pizza!.last;
      expect(last).toMatchObject({ score: 100, tier: 'perfect' });
      expect(last).not.toHaveProperty('mistake');
    });

    it('no mistake: easygoing still perfect from 85, the others unchanged; burnt with a topping left off says burnt', () => {
      const o = ovenOrder({ personality: 'easygoing' });
      // 芝士没撒（85 分）不算明显错误：随和顾客仍是完美，挑剔顾客照分数线。
      const right = perfect(o);
      const still = { ...right, cheese: Array(GRID_CELLS).fill(0) };
      const last = serveWith(o, still).pizza!.last as { score: number; tier: string };
      expect(last.score).toBeGreaterThanOrEqual(85);
      expect(last.score).toBeLessThan(90);
      expect(last).toMatchObject({ tier: 'perfect' });
      expect(last).not.toHaveProperty('mistake');
      expect(serveWith(ovenOrder({ personality: 'picky' }), still).pizza!.last).toMatchObject({ tier: 'great' });
      const both = { ...bakedTo(o, 1.3), toppings: [] };
      expect(serveWith(o, both).pizza!.last).toMatchObject({ mistake: 'burnt' });
    });

    it('without mistake_tier the mistake is still named but the score decides the tier, as before', () => {
      const { mistake_tier: _cap, ...raw } = structuredClone(RAW.pizza);
      const off = parseParcelRules({ ...structuredClone(RAW), pizza: { ...raw, patience: NO_TIP } });
      expect((off.pizza as PizzaRules).mistake_tier).toBeUndefined();
      const o = ovenOrder({ personality: 'easygoing' });
      expect(serveWith(o, bakedTo(o, 1.3), off).pizza!.last).toMatchObject({ tier: 'perfect', coins: 26, mistake: 'burnt' });
    });
  });

  it('personality moves the tier lines and multiplies coins; picky needs 95, easygoing 85; the critic doubles', () => {
    expect(tierLines(p, order({ personality: 'picky' }))).toEqual([95, 77, 50, 0]);
    expect(tierLines(p, order({ personality: 'easygoing' }))).toEqual([85, 67, 40, 0]);
    expect(tierLines(p, order({ critic: true }))).toEqual([98, 80, 53, 0]);
    const o = order();
    const right = perfect(o);
    const great = { ...right, bakes: [[1000, 5000], [5100, 9100]] as [number, number][], t: { topped: 1000, served: 9200 } }; // 88 分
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

  it('SEN-Q-768 an in-a-hurry customer: patience × 0.7, tip × 1.5 rounded up, coins × 1.2; time never takes points off', () => {
    const o = order({ personality: 'hurry' });
    const right = perfect(o);
    // 满张一种配料：耐心 (105 + 6) × 0.7 = 77.7 秒。开心（≤ 50%）完美 4 × 1.5 = 6，金币 26 × 1.2 = 31。
    expect(patienceMs(p, o)).toBe(77_700);
    expect(run(withOrder(o), [serve(o, right)], o.at + 38_000, rules).pizza!.last)
      .toMatchObject({ score: 100, tier: 'perfect', mood: 'happy', tip: 6, coins: 37 });
    // 80 秒过了耐心（生气）：分数、档位、基础金币不变，只是没有小费（原来的“75 秒扣 10 分”取消）。
    expect(run(withOrder(o), [serve(o, right)], o.at + 80_000, rules).pizza!.last)
      .toMatchObject({ score: 100, tier: 'perfect', mood: 'angry', tip: 0, coins: 31 });
    // 平静时满意 2 × 1.5 = 3，不耐烦时满意 1 × 1.5 = 1.5 → 2。
    const short = { ...right, cuts: [90, 0], box: { slices: 4, sealed: true } };
    expect(run(withOrder(o), [serve(o, short)], o.at + 50_000, rules).pizza!.last).toMatchObject({ tier: 'great', mood: 'calm', tip: 3 });
    expect(run(withOrder(o), [serve(o, short)], o.at + 70_000, rules).pizza!.last).toMatchObject({ tier: 'great', mood: 'impatient', tip: 2 });
  });

  it('SEN-Q-768 the tip is the mood at the serve × the tier, from the table, never random; time only changes the tip', () => {
    // 耐心 T：105 秒 + 每种配料 6 秒 + 半边 10 秒；满张一种 111 秒，半边两种 127 秒（方案 6.1 的例子）。
    const o = order();
    expect(patienceMs(p, o)).toBe(111_000);
    const halfTwo = order({ split: true, halves: { L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: [] },
      R: { sauce: 'tomato', cheese: true, toppings: { mushroom: 'few' }, season: ['chili'] } } });
    expect(patienceMs(p, halfTwo)).toBe(127_000);
    const right = perfect(o);
    const short = { ...right, cuts: [90, 0], box: { slices: 4, sealed: true } }; // 92 分，满意
    const okay = { ...right, sauce: Array(GRID_CELLS).fill(0), cheese: Array(GRID_CELLS).fill(0) }; // 70 分，一般
    const at = (pz: PizzaSubmission, ms: number) => run(withOrder(o), [serve(o, pz)], o.at + ms, rules).pizza!.last;
    // 开心 ≤ 55.5 秒、平静 ≤ 83.25 秒、不耐烦 ≤ 111 秒、之后生气；表：开心 4/3/1/0，平静 2/2/1/0，不耐烦 1/1/0/0，生气 0。
    expect(at(right, 55_500)).toMatchObject({ tier: 'perfect', mood: 'happy', tip: 4, coins: 30 });
    expect(at(right, 55_501)).toMatchObject({ tier: 'perfect', mood: 'calm', tip: 2, coins: 28 });
    expect(at(short, 70_000)).toMatchObject({ tier: 'great', mood: 'calm', tip: 2, coins: 20 });
    expect(at(right, 100_000)).toMatchObject({ tier: 'perfect', mood: 'impatient', tip: 1, coins: 27 });
    expect(at(right, 111_001)).toMatchObject({ score: 100, tier: 'perfect', mood: 'angry', tip: 0, coins: 26 });
    expect(at(okay, 30_000)).toMatchObject({ score: 70, tier: 'okay', mood: 'happy', tip: 1, coins: 11 });
    // 同一单不管种子怎么掷，小费都一样。
    const tips = new Set(Array.from({ length: 50 }, (_, i) =>
      (run(withOrder(o), [serve(o, right)], o.at + 30_000, rules, KEY(i)).pizza!.last as { tip: number }).tip));
    expect([...tips]).toEqual([4]);
    // SEN-C-483#12：同一组第 2 位起扣 3.6 秒宽限（客户端停结果卡、上一位离场、下一位进门），第 1 位不扣；served_ms 照记原值。
    expect(p.patience.grace_ms).toBe(3600);
    const second = { ...o, no: 2 };
    const inShiftAt = (oo: PizzaOrder, ms: number) => run(inShift(oo, [{ no: 1, order_id: 4, result: 'dropped' }]), [serve(oo, right)], oo.at + ms, rules)
      .pizza!.last as { mood: string; tip: number; served_ms: number };
    expect(inShiftAt(second, 59_100)).toMatchObject({ mood: 'happy', tip: 4, served_ms: 59_100 });
    expect(inShiftAt(second, 59_101)).toMatchObject({ mood: 'calm', tip: 2 });
    expect(at(right, 59_100)).toMatchObject({ mood: 'calm' });
    // 存了耐心的单按存的算（配置以后变了也不影响已经下发的单）。
    expect(run(withOrder({ ...o, patience_ms: 200_000 }), [serve(o, right)], o.at + 100_000, rules).pizza!.last).toMatchObject({ mood: 'happy', tip: 4 });
  });

  it('SEN-C-504 (SEN-Q-811 start_on_talk): the patience runs from when the customer starts ordering (pizza_talk), served or let go before', () => {
    const o = order(), right = perfect(o);
    expect(p.patience.talk_max_ms).toBe(12_000);
    const talk = (oo: PizzaOrder, at_ms: number): FarmCommand => ({ type: 'pizza_talk', order_id: oo.id, at_ms });
    const after = (results: ShiftEntry[]) => inShift(o, results);
    const served: ShiftEntry[] = [{ no: 1, order_id: 4, result: 'served', tier: 'perfect', coins: 30, tip: 4 }];
    const dropped: ShiftEntry[] = [{ no: 1, order_id: 4, result: 'dropped' }];
    // 交单后、放走后的下一位，开口 8 秒 / 3.5 秒：开心到开口后 55.5 秒，和到柜台后多久开口无关；served_ms 照记从到柜台起。
    for (const [results, spoke] of [[served, 8_000], [dropped, 3_500], [[], 1_200]] as [ShiftEntry[], number][]) {
      const s = run(after(results), [talk(o, spoke)], o.at + spoke);
      expect(current(s).talk_ms).toBe(spoke);
      const last = (ms: number) => run(s, [serve(o, right)], o.at + spoke + ms, rules).pizza!.last as { mood: string; tip: number; served_ms: number };
      expect(last(55_500)).toMatchObject({ mood: 'happy', tip: 4, served_ms: spoke + 55_500 });
      expect(last(55_501)).toMatchObject({ mood: 'calm', tip: 2 });
    }
    // 在同一批里先报开口再交单也一样（客户端没发出去的开口和下一条命令一起来）。
    expect(run(after(served), [talk(o, 8_000), serve(o, right)], o.at + 63_500, rules).pizza!.last).toMatchObject({ mood: 'happy' });
    expect(run(after(served), [talk(o, 8_000), serve(o, right)], o.at + 63_501, rules).pizza!.last).toMatchObject({ mood: 'calm' });
    // 只记第一次：后来再报（重进、重发）不改起点。
    const once = run(after(served), [talk(o, 5_000)], o.at + 5_000);
    expect(current(run(once, [talk(o, 11_000)], o.at + 20_000)).talk_ms).toBe(5_000);
    // 拖不出更多耐心：报得比服务端现在晚按现在算，最多 talk_max_ms；早于到柜台按 0。
    expect(current(run(after(served), [talk(o, 9_000)], o.at + 6_000)).talk_ms).toBe(6_000);
    expect(current(run(after(served), [talk(o, 40_000)], o.at + 60_000)).talk_ms).toBe(12_000);
    expect(current(run(after(served), [talk(o, 0)], o.at - 1_000)).talk_ms).toBe(0);
    // 换了单（已结算、别的单号）是 ORDER_MISMATCH / NO_ORDER；报开口不花体力；规则里没有 talk_max_ms 就不收（NO_TALK）。
    expect(apply(after(served), [talk({ ...o, id: 4 }, 1000)], o.at + 1000)).toMatchObject({ ok: false, code: 'ORDER_MISMATCH' });
    expect(apply({ ...level2(), pizza: emptyPizza() }, [talk(o, 1000)], o.at + 1000)).toMatchObject({ ok: false, code: 'NO_ORDER' });
    const s0 = after(served);
    expect(run(s0, [talk(o, 1000)], o.at + 1000).energy!.value).toBe(s0.energy?.value ?? maxEnergy(rules, s0));
    const noTalk = withPizza({ patience: { ...RAW.pizza.patience, talk_max_ms: undefined } });
    expect(apply(s0, [talk(o, 1000)], o.at + 1000, noTalk)).toMatchObject({ ok: false, code: 'NO_TALK' });
    // 没报过开口（旧客户端）照旧：第 2 位起扣 grace_ms。
    expect(run(after(served), [serve(o, right)], o.at + 59_100, rules).pizza!.last).toMatchObject({ mood: 'happy' });
    // 存档里带着开口时刻的单读得回来；不成形的丢掉整单。
    expect(pizzaOf({ ...emptyPizza(), seq: 5, order: { ...o, talk_ms: 8000 }, sig: orderSig(o) }).order?.talk_ms).toBe(8000);
    expect(pizzaOf({ ...emptyPizza(), seq: 5, order: { ...o, talk_ms: -1 }, sig: orderSig(o) }).order).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5, at_ms: 1200 }])).toEqual([{ type: 'pizza_talk', order_id: 5, at_ms: 1200 }]);
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5, at_ms: -1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5, at_ms: 1.5 }])).toBeNull();
  });

  it('SEN-C-647: talk_max_ms counts from the first line (first_ms), the walk in not counted; the first line at most walk_max_ms', () => {
    const o = order(), right = perfect(o);
    expect(p.patience.talk_max_ms).toBe(12_000);
    expect(p.patience.walk_max_ms).toBe(20_000);
    const talk = (at_ms: number, first_ms?: number): FarmCommand =>
      ({ type: 'pizza_talk', order_id: o.id, at_ms, ...(first_ms === undefined ? {} : { first_ms }) });
    const s0 = inShift(o, [{ no: 1, order_id: 4, result: 'served', tier: 'perfect', coins: 30, tip: 4 }]);
    const kept = (cmd: FarmCommand, now: number, r: ParcelRules = rules) => current(run(s0, [cmd], o.at + now, r)).talk_ms;
    // C-637#29 的情形：走过来、开口 10.3 秒，读了 3 秒：说完在 13.3 秒，照记（改前封顶 12 秒）；耐心从这里起算。
    expect(kept(talk(13_300, 10_300), 13_300)).toBe(13_300);
    const s = run(s0, [talk(13_300, 10_300)], o.at + 13_300);
    const last = (ms: number) => run(s, [serve(o, right)], o.at + 13_300 + ms, rules).pizza!.last as { mood: string; served_ms: number };
    expect(last(55_500)).toMatchObject({ mood: 'happy', served_ms: 68_800 });
    expect(last(55_501)).toMatchObject({ mood: 'calm' });
    // 开口以后仍有完整的 12 秒：读太久按第一句 + 12 秒算，12 秒这个数不变。
    expect(kept(talk(40_000, 10_300), 40_000)).toBe(22_300);
    // 乱报第一句拖不出更多：第一句最多 walk_max_ms，也不晚于说完和服务端现在。
    expect(kept(talk(59_000, 45_000), 59_000)).toBe(32_000);
    expect(kept(talk(5_000, 9_000), 5_000)).toBe(5_000);
    expect(kept(talk(30_000, 15_000), 8_000)).toBe(8_000);
    expect(kept(talk(30_000, 15_000), 20_000)).toBe(20_000);
    // 不带 first_ms 的旧客户端、规则没有 walk_max_ms：还是从到柜台算。
    expect(kept(talk(21_000), 21_000)).toBe(12_000);
    expect(kept(talk(21_000, 10_000), 21_000, withPizza({ patience: { ...RAW.pizza.patience, walk_max_ms: undefined } }))).toBe(12_000);
    // 只记第一次。
    expect(current(run(s, [talk(25_000, 20_000)], o.at + 25_000)).talk_ms).toBe(13_300);
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5, at_ms: 1200, first_ms: 900 }]))
      .toEqual([{ type: 'pizza_talk', order_id: 5, at_ms: 1200, first_ms: 900 }]);
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5, at_ms: 1200, first_ms: -1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_talk', order_id: 5, at_ms: 1200, first_ms: 0.5 }])).toBeNull();
    // 加起来超过存档里 talk_ms 的上限（60 秒）的配置不收。
    expect(() => withPizza({ patience: { ...RAW.pizza.patience, walk_max_ms: 50_000 } })).toThrow(/patience/);
    expect(() => withPizza({ patience: { ...RAW.pizza.patience, walk_max_ms: -1 } })).toThrow(/patience/);
  });

  it('no Energy back on the shipped rules; the setting still works when turned on, up to the cap', () => {
    const o = order(), right = perfect(o);
    const low = { ...withOrder(o), energy: { value: 50, at: serveAt(o), rested_on: null } };
    const shipped = run(low, [serve(o, right)], serveAt(o), rules, KEY(0));
    expect(shipped.energy!.value).toBe(50);
    expect(shipped.pizza!.last).toMatchObject({ energy: 0 });
    const on = withPizza({ patience: NO_TIP, energy_back: { chance: 1, amount: 4 } });
    expect(run(low, [serve(o, right)], serveAt(o), on)).toMatchObject({ energy: { value: 54 }, pizza: { last: { energy: 4 } } });
    const full = run(withOrder(o), [serve(o, right)], serveAt(o), on);
    expect(full.energy!.value).toBe(maxEnergy(rules, full));
    expect(full.pizza!.last).toMatchObject({ energy: 0 });
  });

  it('coins never pass the balance cap (COINS_CAP), nothing changes', () => {
    const o = order();
    const s = { ...withOrder(o), coins: MAX_COINS - 10 };
    expect(apply(s, [serve(o, perfect(o))], serveAt(o), NO_LUCK)).toMatchObject({ ok: false, code: 'COINS_CAP' });
  });
});

describe('pizza_serve: replay and cheating', () => {
  it('the same order is settled once: a resend in the batch or later is ORDER_MISMATCH (the next customer is there) or NO_ORDER', () => {
    const o = order();
    const right = perfect(o);
    expect(apply(inShift(o), [serve(o, right), serve(o, right)], serveAt(o), NO_LUCK)).toMatchObject({ ok: false, index: 1, code: 'ORDER_MISMATCH' });
    const once = run(inShift(o), [serve(o, right)], serveAt(o), NO_LUCK);
    expect(once.coins).toBe(26);
    expect(apply(once, [serve(o, right)], serveAt(o) + 1000, NO_LUCK)).toMatchObject({ ok: false, code: 'ORDER_MISMATCH', detail: { order_id: 6 } });
    expect(apply(once, [{ type: 'pizza_drop', order_id: o.id }], serveAt(o) + 1000)).toMatchObject({ ok: false, code: 'ORDER_MISMATCH' });
    const alone = run(withOrder(o), [serve(o, right)], serveAt(o), NO_LUCK);
    expect(apply(alone, [serve(o, right)], serveAt(o) + 1000, NO_LUCK)).toMatchObject({ ok: false, code: 'NO_ORDER' });
    expect(apply(withOrder(o), [{ ...serve(o, right), order_id: 4 } as FarmCommand], serveAt(o))).toMatchObject({ ok: false, code: 'ORDER_MISMATCH' });
  });

  it('SEN-C-848 (V-2962 probe): [serve, open a shift with exactly the Energy back] resent again and again lands the same each time', () => {
    // The batch succeeds only when the serve rolls the Energy back (36 + 4 = 40 opens the shop), so a refused batch, unwritten, used
    // to be a free reroll. Now the roll is the save key's and the order number's: 40 resends over 40 ms, one answer, for each of 40 keys.
    const on = withPizza({ patience: NO_TIP, energy_back: { chance: 0.5, amount: 4 } });
    const o = order();
    const batch = [serve(o, perfect(o)), OPEN];
    let landed = 0;
    for (let k = 0; k < 40; k++) {
      const s0 = { ...withOrder(o), energy: { value: 36, at: serveAt(o), rested_on: null } };
      const frozen = structuredClone(s0);
      const answers = new Set(Array.from({ length: 40 }, (_, i) => apply(s0, batch, serveAt(o) + i, on, KEY(k)).ok));
      expect(answers.size, `key ${k}`).toBe(1);
      expect(s0).toEqual(frozen);
      if ([...answers][0]) landed += 1;
    }
    // About half the keys land (the chance is 50 %), never all or none.
    expect(landed).toBeGreaterThan(8);
    expect(landed).toBeLessThan(32);
  });

  it('SEN-C-848: the next customer is the save key\'s and the order number\'s too, not the time; another key another customer', () => {
    const o = order();
    const next = (key: string, at: number) => {
      const s = run(inShift(o), [serve(o, perfect(o))], at, NO_LUCK, key);
      const { at: _at, ...rest } = current(s);
      return JSON.stringify(rest);
    };
    expect(new Set(Array.from({ length: 20 }, (_, i) => next(KEY(1), serveAt(o) + i * 997))).size).toBe(1);
    expect(new Set(Array.from({ length: 20 }, (_, k) => next(KEY(k), serveAt(o)))).size).toBeGreaterThan(1);
    // On the live server a save without its key yet cannot open, serve or let go (the route writes the key first); it can still close.
    const live = { parcel_id: PARCEL, keyed_rolls: true };
    expect(applyFarmCommands(rules, inShift(o), [serve(o, perfect(o))], serveAt(o), live)).toMatchObject({ ok: false, code: 'NO_ROLL_KEY' });
    expect(applyFarmCommands(rules, inShift(o), [{ type: 'pizza_drop', order_id: o.id }], serveAt(o), live)).toMatchObject({ ok: false, code: 'NO_ROLL_KEY' });
    expect(applyFarmCommands(rules, level2(), [OPEN], T0, live)).toMatchObject({ ok: false, code: 'NO_ROLL_KEY' });
    expect(applyFarmCommands(rules, inShift(o), [{ type: 'pizza_close', shift_id: 1 }], serveAt(o), live).ok).toBe(true);
  });

  it('serving before 8 s + 4 s per bake + 2 s for slicing on the server clock is TOO_FAST, whatever the client times say', () => {
    const o = order();
    const right = perfect(o);
    expect(apply(withOrder(o), [serve(o, right)], o.at + 13_999)).toMatchObject({ ok: false, code: 'TOO_FAST', detail: { min_ms: 14_000 } });
    expect(apply(withOrder(o), [serve(o, right)], o.at + 14_000).ok).toBe(true);
    // 下一位还没走到柜台（交单后 1.5 秒内）就交，一样 TOO_FAST。
    const next = current(run(inShift(o), [serve(o, right)], serveAt(o), NO_LUCK));
    expect(next.at).toBe(serveAt(o) + 1500);
    expect(apply(run(inShift(o), [serve(o, right)], serveAt(o), NO_LUCK), [serve(next, perfect(next))], serveAt(o) + 1000))
      .toMatchObject({ ok: false, code: 'TOO_FAST' });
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
    // SEN-C-781：第三种酱（青酱）是 3，4 不认得。
    expect(reason({ ...right, sauce: right.sauce.map(() => 4) })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, cheese: right.cheese.map(() => 0.5) })).toBe('PIZZA_INPUT:bad_grid');
    // SEN-C-505：每种酱一行 36 格，0–1，同一格几种酱加起来不过 1。
    const full = Array<number>(GRID_CELLS).fill(1), bare = Array<number>(GRID_CELLS).fill(0);
    expect(reason({ ...right, sauce_share: [full, bare, bare] })).toBe('ok');
    expect(reason({ ...right, sauce_share: [full, bare] })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, sauce_share: [full.slice(1), bare, bare] })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, sauce_share: [full.map(() => 1.2), bare, bare] })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, sauce_share: [full.map(() => -0.1), bare, bare] })).toBe('PIZZA_INPUT:bad_grid');
    expect(reason({ ...right, sauce_share: [full.map(() => 0.6), full.map(() => 0.6), bare] })).toBe('PIZZA_INPUT:bad_grid');
    // 老手段的黑橄榄，这位玩家（已服务 20 位，熟手段）还没开放。
    // SEN-C-753：料格只有披萨这一级开了的料（橄榄 9 级开），农场的东西和没开的料都不收。
    const low = (pz: PizzaSubmission) => {
      const s = withOrder(o);
      const out = apply({ ...s, pizza: { ...s.pizza!, level: 8, xp: 410 } }, [serve(o, pz)], serveAt(o));
      return out.ok ? 'ok' : `${out.code}:${(out.detail as { reason?: string } | undefined)?.reason ?? ''}`;
    };
    expect(low(right)).toBe('ok');
    expect(low({ ...right, toppings: [...right.toppings, ['olive', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    expect(reason({ ...right, toppings: [...right.toppings, ['olive', 0.1, 0.1]] })).toBe('ok');
    expect(reason({ ...right, toppings: [...right.toppings, ['carrot', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    expect(reason({ ...right, season: [['salt', 0.1, 0.1]] })).toBe('PIZZA_INPUT:bad_topping');
    // 超过上限不静默截掉，整单拒收。
    expect(reason({ ...right, toppings: Array.from({ length: 61 }, () => ['pepperoni', 0.2, 0.2] as [string, number, number]) })).toBe('PIZZA_INPUT:too_many');
    expect(reason({ ...right, toppings: [['pepperoni', 0.8, 0.8]] })).toBe('PIZZA_INPUT:off_pizza');
    expect(reason({ ...right, bakes: [] })).toBe('PIZZA_INPUT:bad_bake');
    expect(reason({ ...right, bakes: [[1000, 4000], [4100, 8100]] })).toBe('PIZZA_INPUT:bad_bake'); // 3 秒不够
    expect(reason({ ...right, bakes: [[1000, 5000], [4900, 8900]] })).toBe('PIZZA_INPUT:bad_bake'); // 重叠
    expect(reason({ ...right, bakes: [[500, 4500]] })).toBe('PIZZA_INPUT:bad_bake'); // 早于加完料
    expect(reason({ ...right, t: { topped: 1000, served: 4000 } })).toBe('PIZZA_INPUT:bad_time'); // 交付早于出炉
    expect(reason({ ...right, t: { topped: 1000, served: 40_000 } })).toBe('PIZZA_INPUT:bad_time'); // 晚于服务端时钟
    const slicing = withPizza({ steps: ['toppings', 'sauce', 'cheese', 'bake', 'slices', 'box'] });
    expect(reason(right, slicing)).toBe('ok');
    expect(reason({ ...right, cuts: undefined }, slicing)).toBe('PIZZA_INPUT:bad_cut');
    expect(reason({ ...right, cuts: [0, 30, 60, 90, 120, 150, 170, 175, 179] }, slicing)).toBe('PIZZA_INPUT:bad_cut');
    expect(reason({ ...right, cuts: [180] }, slicing)).toBe('PIZZA_INPUT:bad_cut');
    expect(reason({ ...right, box: undefined }, slicing)).toBe('PIZZA_INPUT:bad_box');
    expect(reason({ ...right, box: { slices: -1, sealed: true } }, slicing)).toBe('PIZZA_INPUT:bad_box');
  });

  it('malformed commands are SCHEMA (parseFarmCommands null); the old pizza_call is gone', () => {
    const o = order();
    const right = perfect(o);
    expect(parseFarmCommands([{ type: 'pizza_open' }])).toEqual([{ type: 'pizza_open' }]);
    expect(parseFarmCommands([{ type: 'pizza_close', shift_id: 3 }])).toEqual([{ type: 'pizza_close', shift_id: 3 }]);
    expect(parseFarmCommands([{ type: 'pizza_close' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_call' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_drop' }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_ask', order_id: 0 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1 }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, t: { topped: 1 } } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, toppings: [['x', 'a', 0]] } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, sauce: Array(65).fill(0) } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, sauce_share: Array(36).fill(1) } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, sauce_share: [['1']] } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: right }])).toHaveLength(1);
    const shared = parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: { ...right, sauce_share: [Array(36).fill(0.5)] } }])!;
    expect((shared[0] as { pizza: PizzaSubmission }).pizza.sauce_share).toEqual([Array(36).fill(0.5)]);
    expect((parseFarmCommands([{ type: 'pizza_serve', order_id: 1, pizza: right }])![0] as { pizza: PizzaSubmission }).pizza).not.toHaveProperty('sauce_share');
  });

  it('pizza_ask marks a vague order as asked (no Energy)', () => {
    const o = order({ vague: true });
    const s = withOrder(o);
    const asked = run(s, [{ type: 'pizza_ask', order_id: o.id }]);
    expect(asked.pizza!.order!.asked).toBe(true);
    expect(asked.energy!.value).toBe(s.energy?.value ?? maxEnergy(rules, s));
  });
});

describe('scoring rules (plan §1.4, SEN-C-478)', () => {
  it('toppings: count in range 1, k off 1 − 0.25k, unwanted −0.25 / −0.5, on-the-line counts for both halves', () => {
    const o = order({ split: true, halves: {
      L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: [] },
      R: { sauce: 'tomato', cheese: true, toppings: {}, season: [] } } });
    const right = perfect(o);
    expect(scorePizza(p, o, right).parts.toppings).toBe(1);
    // 左边少 2 颗：0.5；右边多放 1 颗蘑菇：1 − 0.25（摆法另算，这里不计）。
    const few = right.toppings.slice(2);
    expect(scorePizza(COUNT_ONLY, o, { ...right, toppings: [...few, ['mushroom', 0.5, 0]] }).parts.toppings).toBe((0.5 + 0.75) / 2);
    // 压线的辣肠两半各算一次：右边多出一种不要的。
    expect(scorePizza(COUNT_ONLY, o, { ...right, toppings: [...right.toppings.slice(1), ['pepperoni', 0.02, 0]] }).parts.toppings).toBe((1 + 0.75) / 2);
  });

  it('every piece counts as put down (T-01, GEN-009): 8 pineapple are 8, one taken off is 7; seasonings count the same way', () => {
    const lots = order({ halves: { L: { sauce: 'tomato', cheese: true, toppings: { pineapple: 'lots' }, season: [] },
      R: { sauce: 'tomato', cheese: true, toppings: { pineapple: 'lots' }, season: [] } } });
    const pine = (n: number): [string, number, number][] => Array.from({ length: n }, (_, k) => ['pineapple', -0.5, -0.8 + 0.1 * k]);
    const right = (n: number) => [...pine(n), ...pine(n).map(([id, x, y]) => [id, -x, y] as [string, number, number])];
    // 要“很多”（7–9 颗）：8 颗、拿掉一颗 7 颗都对；6 颗差 1；12 颗差 3（不封顶、不截掉）。
    expect([8, 7, 6, 12].map(n => toppingScore(COUNT_ONLY, lots, { toppings: right(n), season: [] }))).toEqual([1, 1, 0.75, 0.25]);
    // 调料按 season_amount（少量 2–3 颗）计：2 颗对、4 颗差 1、1 颗差 1、0 颗差 2。
    const herbs = order({ halves: { L: { sauce: 'tomato', cheese: true, toppings: {}, season: ['herbs'] },
      R: { sauce: 'tomato', cheese: true, toppings: {}, season: ['herbs'] } } });
    const pinch = (n: number): [string, number, number][] => [-0.5, 0.5].flatMap(x => Array.from({ length: n }, (_, k) => ['herbs', x, 0.1 * k] as [string, number, number]));
    expect([2, 3, 4, 1, 0].map(n => toppingScore(COUNT_ONLY, herbs, { toppings: [], season: pinch(n) }))).toEqual([1, 1, 0.75, 0.75, 0.5]);
    // 改版前还在做的单（带 bake）照旧：放了就算对。
    expect(toppingScore(COUNT_ONLY, { ...herbs, bake: 2 }, { toppings: [], season: pinch(1) })).toBe(1);
  });

  it('half and half has no sides (GEN-011): the mirror scores the same; the twist goes with its half; half right each way is not right', () => {
    const o = order({ split: true, twist: { after: 'sauce', half: 'L', topping: 'corn', amount: 'few' }, halves: {
      L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: [] },
      R: { sauce: 'cream', cheese: true, toppings: { mushroom: 'normal' }, season: [] } } });
    const asked = perfect(o), swapped = perfect(mirrored(o));
    expect(scorePizza(p, o, asked).score).toBe(100);
    expect(scorePizza(p, o, swapped)).toEqual(scorePizza(p, o, asked));
    expect(pizzaName(p, mirrored(o))).toBe(pizzaName(p, o));
    expect(orderSig(mirrored(o))).toBe(orderSig(o));
    // 酱照原样、配料照对调：两边各对一半，不是满分。
    const mixed = { ...swapped, sauce: asked.sauce };
    expect(scorePizza(p, o, mixed).score).toBeLessThan(100);
    // 改主意加的玉米跟着它那一半：放在对调后的另一边不算对。
    const corn = asked.toppings.filter(t => t[0] === 'corn').map(([id, x, y]) => [id, -x, y] as [string, number, number]);
    expect(scorePizza(p, o, { ...asked, toppings: [...asked.toppings.filter(t => t[0] !== 'corn'), ...corn] }).score).toBeLessThan(100);
  });

  it('a whole pizza\'s change of mind on one half (SEN-C-480: the customer names no side) is right on either half', () => {
    const o = order({ twist: { after: 'sauce', half: 'L', topping: 'corn', amount: 'few' } });
    const asked = perfect(o);
    expect(scorePizza(p, o, asked).score).toBe(100);
    const corn = asked.toppings.map(([id, x, y]) => [id, id === 'corn' ? -x : x, y] as [string, number, number]);
    expect(scorePizza(p, o, { ...asked, toppings: corn }).score).toBe(100);
    // 两半都放：多放的那一半扣分。
    const both = [...asked.toppings, ...corn.filter(t => t[0] === 'corn')];
    expect(scorePizza(p, o, { ...asked, toppings: both }).score).toBeLessThan(100);
  });

  it('bake: one bake is right on the new rules (0.4 one off, 0 more); an order from before keeps its own count', () => {
    expect([1, 2, 3].map(n => bakeScore(p, order(), n))).toEqual([1, 0.4, 0]);
    expect([1, 2, 3].map(n => bakeScore(p, order({ bake: 2 }), n))).toEqual([0.4, 1, 0.4]);
  });

  it('cheese coverage: ≥ 80% is 1, 40–80% linear, "no cheese" 1 up to 10%', () => {
    const o = order();
    const right = perfect(o);
    const leftOnly = right.cheese.map((v, i) => (leftCell(i) ? v : 0));
    expect(scorePizza(p, o, { ...right, cheese: leftOnly }).parts.cheese).toBe(0.5);
    // 右边 18 格里 11 格（61%）：(0.611 − 0.4) / 0.4。
    let k = 0;
    const partial = right.cheese.map((v, i) => (leftCell(i) || k++ < 11 ? v : 0));
    expect(scorePizza(p, o, { ...right, cheese: partial }).parts.cheese).toBeCloseTo((1 + (11 / 18 - 0.4) / 0.4) / 2, 3);
    const noCheese = order({ halves: { L: { ...o.halves.L, cheese: false }, R: { ...o.halves.R, cheese: false } } });
    expect(scorePizza(p, noCheese, perfect(noCheese)).parts.cheese).toBe(1);
    expect(scorePizza(p, noCheese, { ...perfect(noCheese), cheese: right.cheese }).parts.cheese).toBe(0);
  });

  describe('sauce by the area painted (SEN-C-505, SEN-Q-812 area_weighted)', () => {
    const o = order();
    const right = perfect(o);
    const sauceOf = (pz: Partial<PizzaSubmission>, x: PizzaOrder = o) => scorePizza(p, x, { ...right, ...pz }).parts.sauce!;
    /** 客户端的取样（pizza_work.gd：[-1, 1]² 上 48 × 48 个点、三圈等宽 12 扇区，只数面团面 FACE 以内的点）。 */
    const SAMPLES: { x: number; y: number; cell: number }[] = [];
    for (let row = 0; row < 48; row++)
      for (let col = 0; col < 48; col++) {
        const x = -1 + ((col + 0.5) * 2) / 48, y = 1 - ((row + 0.5) * 2) / 48, r = Math.hypot(x, y);
        if (r > FACE) continue;
        const deg = ((Math.atan2(y, x) * 180) / Math.PI + 360) % 360;
        SAMPLES.push({ x, y, cell: Math.min(2, Math.floor(r * 3)) * 12 + Math.min(11, Math.floor(deg / 30)) });
      }
    /** sauce `code` 涂在 painted(x, y) 的点上时，客户端交的 sauce_share。 */
    const shares = (painted: (x: number, y: number) => boolean, code = 1): number[][] => {
      const hit = Array<number>(GRID_CELLS).fill(0), all = Array<number>(GRID_CELLS).fill(0);
      for (const s of SAMPLES) { all[s.cell]++; if (painted(s.x, s.y)) hit[s.cell]++; }
      const mine = hit.map((h, c) => Math.round((h / all[c]) * 1000) / 1000);
      return Object.keys(p.ingredients.sauces).map((_, k) => (k + 1 === code ? mine : Array<number>(GRID_CELLS).fill(0)));
    };
    /** 画面上的答案：面团面上涂到的点占两半各自的比例，两半平均。 */
    const seen = (painted: (x: number, y: number) => boolean): number => {
      const half = (left: boolean) => {
        const on = SAMPLES.filter(s => leftCell(s.cell) === left);
        return on.filter(s => painted(s.x, s.y)).length / on.length;
      };
      return (half(true) + half(false)) / 2;
    };
    const disc = (radius: number) => (x: number, y: number) => Math.hypot(x, y) < radius;
    const FACE_AREA = FACE * FACE;

    it('only the centre ring (1/9 of the pizza, about 1/8 of its face) scores what is painted, not a third', () => {
      expect(sauceOf({ sauce_share: shares(disc(1 / 3)) })).toBeCloseTo(seen(disc(1 / 3)), 1);
      expect(sauceOf({ sauce_share: shares(disc(1 / 3)) })).toBeCloseTo(1 / 9 / FACE_AREA, 1);
      // 只交格值的客户端：中心一圈 12 格按面积也是 (1/9) / FACE²。
      expect(sauceOf({ sauce: right.sauce.map((v, i) => (i < 12 ? v : 0)) })).toBeCloseTo(1 / 9 / FACE_AREA, 3);
    });

    it('about 2/3 of the face painted is about 0.67, wherever it is; the face painted to its light edge is 1', () => {
      const twoThirds = disc(Math.sqrt((2 / 3) * FACE_AREA));
      expect(sauceOf({ sauce_share: shares(twoThirds) })).toBeCloseTo(2 / 3, 1);
      for (const painted of [twoThirds, disc(0.8), disc(0.5), (x: number) => x < 0.27, (x: number, y: number) => x + y < 0.4])
        expect(Math.abs(sauceOf({ sauce_share: shares(painted) }) - seen(painted))).toBeLessThan(0.03);
      // V-1790：涂到浅色面团的边（面团边那一圈不涂）就是满分，刷过面团边也是。
      expect(sauceOf({ sauce_share: shares(disc(FACE + 0.01)) })).toBe(1);
      expect(sauceOf({ sauce_share: shares(disc(2)) })).toBe(1);
      expect(sauceOf({})).toBe(1);
      // 每格涂到九成算满：刷子边缘发虚不扣分。
      expect(sauceOf({ sauce_share: shares(disc(2)).map(g => g.map(s => s && 0.9)) })).toBe(1);
      expect(sauceOf({ sauce_share: shares(disc(2)).map(g => g.map(s => s && 0.8)) })).toBeCloseTo(0.8, 3);
    });

    it('half the pizza is half the score; the cells weigh by their rings\' areas on the face', () => {
      expect(sauceOf({ sauce_share: shares((x) => x < 0) })).toBeCloseTo(0.5, 2);
      expect([0, 12, 24].map(cellArea)).toEqual([1 / 9 / 12, 3 / 9 / 12, (FACE_AREA - 4 / 9) / 12]);
      // 右半只涂外圈：(1 + 外圈 / 面) / 2。
      const ringed = right.sauce.map((v, i) => (leftCell(i) || i >= 24 ? v : 0));
      expect(sauceOf({ sauce: ringed })).toBeCloseTo((1 + (FACE_AREA - 4 / 9) / FACE_AREA) / 2, 3);
    });

    it('the wrong sauce over ≥ 20% of a half is 0 for that half; "no sauce" is 1 up to 10% of the area, 0 from 40%', () => {
      const outer = cellArea(24) / (FACE_AREA / 2);
      // 右半外圈 3 格白酱（约 25%）：右边 0。
      let k = 0;
      const wrong = right.sauce.map((v, i) => (!leftCell(i) && i >= 24 && k++ < 3 ? 2 : v));
      expect(3 * outer).toBeGreaterThan(0.2);
      expect(sauceOf({ sauce: wrong })).toBe(0.5);
      // 右半外圈 2 格白酱（约 17%）：右半是剩下的番茄酱。
      k = 0;
      const some = right.sauce.map((v, i) => (!leftCell(i) && i >= 24 && k++ < 2 ? 2 : v));
      expect(sauceOf({ sauce: some })).toBeCloseTo((1 + 1 - 2 * outer) / 2, 3);
      const none = order({ halves: { L: { ...o.halves.L, sauce: null }, R: { ...o.halves.R, sauce: null } } });
      expect(sauceOf({ sauce_share: shares(disc(0.25)) }, none)).toBe(1);
      expect(sauceOf({ sauce_share: shares(disc(0.5)) }, none)).toBeCloseTo(1 - (seen(disc(0.5)) - 0.1) / 0.3, 1);
      expect(sauceOf({ sauce_share: shares(disc(0.7)) }, none)).toBe(0);
      // 中心一圈 12 格在格值里只占面的 (1/9) / FACE²（之前按格数是 1/3，0 分）。
      expect(sauceOf({ sauce: right.sauce.map((v, i) => (i < 12 ? v : 0)) }, none)).toBeCloseTo(1 - (1 / 9 / FACE_AREA - 0.1) / 0.3, 3);
    });

    it('a half and half: each half by its own sauce\'s share', () => {
      const split = order({ split: true, halves: { L: { ...o.halves.L, sauce: 'tomato' }, R: { ...o.halves.R, sauce: 'cream' } } });
      const two = [shares((x, y) => x < 0 && Math.hypot(x, y) < 0.8, 1)[0], shares((x) => x > 0, 2)[1]];
      expect(scorePizza(p, split, { ...perfect(split), sauce_share: two }).parts.sauce).toBeCloseTo((0.64 / FACE_AREA + 1) / 2, 1);
    });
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

describe('order generation (plan §2, SEN-C-478)', () => {
  const ps = (patch: Partial<PizzaState> = {}): PizzaState => ({ ...emptyPizza(), ...patch });
  const bothBases = (o: PizzaOrder) => (o.split ? [o.halves.L, o.halves.R] : [o.halves.L]).every(h => h.sauce !== null && h.cheese);

  it('the first three orders are the fixed tutorial ones, easygoing, all with sauce and cheese, no bakes asked', () => {
    for (let i = 0; i < 3; i++) {
      const o = generateOrder(rules, ps({ served: i }), 2, T0, 1234 + i, i + 1);
      expect({ split: o.split, halves: o.halves, slices: o.slices }).toEqual(p.tutorial[i]);
      expect(o.personality).toBe('easygoing');
      expect(o.bake).toBeUndefined();
      expect(bothBases(o)).toBe(true);
    }
    expect(generateOrder(rules, ps({ served: 2 }), 2, T0, 1, 3).name).toBe('Margherita / Pepperoni');
  });

  it('the same seed makes the same order; orders only use what the pizza level has opened and stay near its difficulty', () => {
    expect(generateOrder(rules, ps({ served: 30 }), 3, T0, 77, 31)).toEqual(generateOrder(rules, ps({ served: 30 }), 3, T0, 77, 31));
    for (const level of [1, 3, 8, 10]) {
      const served = 30;
      const band = bandIndex(p, level);
      const [, , lo, hi] = p.bands[band];
      const toppings = new Set(openOf(p.ingredients.toppings, level)), sauces = new Set(openOf(p.ingredients.sauces, level));
      const seasons = new Set(openOf(p.ingredients.seasonings, level));
      for (let seed = 0; seed < 300; seed++) {
        const o = generateOrder(rules, ps({ served }), level, T0, seed * 7919, served + 1);
        for (const h of [o.halves.L, o.halves.R]) {
          for (const t of Object.keys(h.toppings)) expect(toppings.has(t)).toBe(true);
          expect(h.sauce === null || sauces.has(h.sauce)).toBe(true);
          for (const z of h.season) expect(seasons.has(z)).toBe(true);
        }
        if (o.twist) expect(toppings.has(o.twist.topping)).toBe(true);
        expect(o.difficulty).toBe(orderDifficulty(p, o));
        expect(o.bake).toBeUndefined();
        if (band === 0) {
          expect(o.personality).not.toBe('hurry');
          expect([o.critic, o.vague, Boolean(o.twist)]).toEqual([false, false, false]);
          expect([4, 6]).toContain(o.slices);
        }
        // 点名单、猜单、变体单照食谱做（份量普通），名字是食谱名；明单照旧按难度区间加料、按配料拼名字。
        if (o.kind !== 'plain') {
          for (const id of o.recipes ?? [o.recipe!]) expect(p.recipes[id].level).toBeLessThanOrEqual(level);
          continue;
        }
        expect(o.difficulty).toBeLessThanOrEqual(hi + 1);
        expect(o.name).toBe(pizzaName(p, o));
        expect(o.difficulty).toBeGreaterThanOrEqual(lo);
        // 半边不同时两边真的不一样。
        if (o.split) expect(JSON.stringify(o.halves.L)).not.toBe(JSON.stringify(o.halves.R));
      }
    }
  });

  it('GEN-010: in 10,000 seeded orders over every band at least 90% have sauce and cheese (both halves of a half and half); exceptions remain', () => {
    let both = 0, bare = 0;
    const N = 10_000;
    for (let i = 0; i < N; i++) {
      const served = 3 + (i % 120);
      const o = generateOrder(rules, ps({ served, recent: i % 7 === 0 ? [20, 30, 40] : [] }), 3 + (i % 3), T0 + (i % 5) * DAY, (i * 2654435761) >>> 0, served + 1);
      if (bothBases(o)) both++;
      else bare++;
    }
    expect(both / N).toBeGreaterThanOrEqual(0.9);
    expect(bare).toBeGreaterThan(0);
  });

  it('GEN-002: the name follows the ingredients; every different combination has a different name; mirrored halves the same', () => {
    const half = (patch: Partial<HalfOrder> = {}): HalfOrder => ({ sauce: 'tomato', cheese: true, toppings: {}, season: [], ...patch });
    const whole = (h: HalfOrder) => ({ split: false, halves: { L: h, R: h } });
    expect(pizzaName(p, whole(half()))).toBe('Margherita');
    expect(pizzaName(p, whole(half({ toppings: { pepperoni: 'few' } })))).toBe('Pepperoni');
    expect(pizzaName(p, whole(half({ toppings: { corn: 'normal', mushroom: 'lots', pepperoni: 'normal' } })))).toBe('Pepperoni, Mushroom & Corn');
    expect(pizzaName(p, whole(half({ sauce: 'cream', season: ['chili'], toppings: { olive: 'normal' } })))).toBe('Spicy White Olive');
    expect(pizzaName(p, whole(half({ sauce: null, cheese: false })))).toBe('Sauceless Cheeseless Margherita');
    expect(pizzaName(p, { split: true, halves: { L: half({ toppings: { onion: 'normal' } }), R: half() } })).toBe('Margherita / Onion');
    // 份量不同还是同一种组合。
    expect(pizzaName(p, whole(half({ toppings: { corn: 'lots' } })))).toBe(pizzaName(p, whole(half({ toppings: { corn: 'few' } }))));
    // 每一种半边组合（酱 × 芝士 × 配料 × 调料）的名字都不一样。
    const sauces = [...Object.keys(p.ingredients.sauces), null], tops = Object.keys(p.ingredients.toppings), seas = Object.keys(p.ingredients.seasonings);
    const names = new Set<string>();
    let n = 0;
    for (const sauce of sauces) for (const cheese of [true, false]) for (let t = 0; t < 1 << tops.length; t++) for (let z = 0; z < 1 << seas.length; z++) {
      const toppings = Object.fromEntries(tops.filter((_, i) => t & (1 << i)).map(id => [id, 'normal' as const]));
      names.add(pizzaName(p, whole(half({ sauce, cheese, toppings, season: seas.filter((_, i) => z & (1 << i)) }))));
      n++;
    }
    expect(names.size).toBe(n);
    // 半边订单：两边名字拼起来，不同组合也不同。
    const some = [...names].slice(0, 40);
    const pairs = new Set(some.flatMap((a, i) => some.slice(i + 1).map(b => [a, b].sort().join(' / '))));
    expect(pairs.size).toBe((some.length * (some.length - 1)) / 2);
    for (const name of pairs) expect(names.has(name)).toBe(false);
  });

  it('never repeats the previous order exactly; at most one critic a day; one special event per order', () => {
    const first = generateOrder(rules, ps({ served: 20 }), 3, T0, 5, 21);
    for (let seed = 0; seed < 200; seed++) {
      const o = generateOrder(rules, ps({ served: 20, sig: orderSig(first) }), 3, T0, seed, 22);
      if (seed === 5) expect(orderSig(o)).not.toBe(orderSig(first));
      expect([o.critic, o.vague, Boolean(o.twist)].filter(Boolean).length).toBeLessThanOrEqual(1);
    }
    const critics = withPizza({ critic: { ...p.critic, chance: 1 }, orders: PLAIN_ONLY.pizza!.orders });
    let s: ParcelFarmState = { ...level2(3), pizza: { ...emptyPizza(), served: 60, level: 8, xp: 410 } };
    s = run(s, [OPEN], T0, critics);
    expect(s.pizza!.order!.critic).toBe(true);
    expect(s.pizza!.day.critic).toBe(1);
    // 放走评论家，同一组的下一位不再是评论家。
    s = run(s, [{ type: 'pizza_drop', order_id: s.pizza!.order!.id }], T0 + 1000, critics);
    expect(s.pizza!.order!.critic).toBe(false);
    // 评论家要披萨 8 级（SEN-C-753：原来是农场 3 级）。
    const lv2 = run({ ...level2(3), pizza: { ...emptyPizza(), served: 60, level: 7, xp: 325 } }, [OPEN], T0, critics);
    expect(lv2.pizza!.order!.critic).toBe(false);
  });

  it('three poor orders in a row lower the next target; the server random source decides the order, not the clock', () => {
    const lows = Array.from({ length: 300 }, (_, i) => generateOrder(PLAIN_ONLY, ps({ served: 60, recent: [20, 30, 40] }), 8, T0, i, 61).difficulty);
    const normal = Array.from({ length: 300 }, (_, i) => generateOrder(PLAIN_ONLY, ps({ served: 60 }), 8, T0, i, 61).difficulty);
    const avg = (xs: number[]) => xs.reduce((a, b) => a + b, 0) / xs.length;
    expect(avg(lows)).toBeLessThan(avg(normal) - 1);
    // 同一时刻、同一存档，两把钥匙出不同的单（SEN-C-848：routes.ts 认领、进农场时定的 32 字节随机钥匙）。
    const s = { ...level2(), pizza: { ...emptyPizza(), served: 30 } };
    const a = run(s, [OPEN], T0, rules, KEY(1)), b = run(s, [OPEN], T0, rules, KEY(2));
    expect(a.pizza!.order!.look_seed).not.toBe(b.pizza!.order!.look_seed);
  });
});

describe('SEN-C-483 brick oven: turn the pizza, pull it out by its colour (SEN-Q-768 plan1)', () => {
  const ov = p.oven;
  /** 每 100 毫秒一个点：angle(t) 给出累计角度。 */
  const record = (dur: number, angle: (t: number) => number): [number, number][] =>
    Array.from({ length: Math.floor(dur / 100) }, (_, i) => [(i + 1) * 100, angle((i + 1) * 100)] as [number, number]);
  const oven = (patch: Partial<Oven> = {}): Oven => ({ ...NOVICE_OVEN, ...patch });

  it('the 8-sector model gives the plan\'s edge spreads for a 10 s bake: still 36 / 64 / 88 %, half a turn midway 18 / 32 / 44 %', () => {
    const at = (strength: number, turns: [number, number][]) => bakeModel(ov, oven({ strength }), turns, 10_000);
    const still = [0.4, 0.8, 1.2].map(s => at(s, []).spread);
    expect(still.map(x => Math.round(x * 100))).toEqual([36, 64, 88]);
    // 第 5 秒前后 0.7 秒里转半圈（180°/0.7 s，在手势上限 270°/s 以内；方案按瞬间转完算，转的这 0.7 秒让差异再小 1 个点）。
    const half: [number, number][] = [[4650, 0], [5350, 180]];
    const halves = [0.4, 0.8, 1.2].map(s => at(s, half).spread * 100);
    [18, 32, 44].forEach((plan, i) => expect(Math.abs(halves[i] - plan)).toBeLessThan(1.5));
    // 每 2.5 秒转 1/4 圈：差异都在 12% 以内（均匀分满分）。
    const quarters = record(10_000, t => 90 * Math.min(3, Math.floor(t / 2500)) + (t % 2500 >= 2200 ? (90 * (t % 2500 - 2200)) / 300 : 0));
    expect([0.4, 0.8, 1.2].every(s => at(s, quarters).spread < 0.12)).toBe(true);
    // 和客户端 tests/dynamic_farm/test_pizza_shop.gd 同一例子（窜火、换边、转动都有），两边结果要一样。
    const shared = bakeModel(ov, { side: 180, strength: 0.8, width: 0.1, ms: 9000, flares: [[3000, 2000]], shift: [5000, -120] },
      [[100, 10], [500, 60], [2000, 200], [4000, 200], [4600, 350]], 9500);
    expect(shared.mean).toBeCloseTo(115.185709, 5);
    expect(shared.spread).toBeCloseTo(0.281694, 5);
    expect([shared.points, shared.sectors[0], shared.sectors[4]].map(x => Math.round(x * 1e4) / 1e4)).toEqual([15, 131.8876, 100.6992]);
    // 不转时平均熟度在目标时长到 100 附近（8 个扇区和连续模型差一点）。
    expect(at(0.8, []).mean).toBeGreaterThan(97);
    expect(at(0.8, []).mean).toBeLessThan(103);
  });

  it('bake points: doneness 12 (full within the band\'s width, 0 at 40 % off) + evenness 8 (full ≤ 12 %, 0 at ≥ 50 %), rounded', () => {
    const o = oven();
    const ideal = idealBake(o);
    const best = bakeModel(ov, o, ideal.turns, ideal.out_ms - ideal.in_ms);
    expect(best).toMatchObject({ done: 1, even: 1, points: 20, score: 1 });
    // 新手不转也拿一半以上的均匀分：差异 36% → 8 × (0.5 − 0.36) / 0.38 = 2.9 → 共 15 分。
    expect(bakeModel(ov, o, [], 10_000)).toMatchObject({ done: 1, points: 15, score: 0.75 });
    // 拉早了（5 秒，平均熟度约 50）熟度 0；烤太久（14 秒，约 140）熟度 0；8 秒（约 80，偏 20%）熟度 12 × (1 − 0.05 / 0.25) = 9.6。
    expect(bakeModel(ov, o, record(5000, t => t * 0.15), 5000).done).toBe(0);
    expect(bakeModel(ov, o, record(14_000, t => t * 0.15), 14_000).done).toBe(0);
    const early = bakeModel(ov, o, record(8000, t => t * 0.15), 8000);
    expect(early.mean).toBeGreaterThan(78);
    expect(early.mean).toBeLessThan(82);
    expect(early.done).toBeGreaterThan(0.7);
    expect(early.done).toBeLessThan(0.9);
    // 熟手、老手不转就拿不到均匀分。
    expect(bakeModel(ov, oven({ strength: 0.8, width: 0.1, ms: 9000 }), [], 9000).even).toBe(0);
    expect(bakeModel(ov, oven({ strength: 1.2, width: 0.07, ms: 8000 }), [], 8000).even).toBe(0);
  });

  it('a flare doubles the fire side for 2 s and a fire shift moves it: the same still pizza bakes unevenly and darker', () => {
    const o = oven({ strength: 0.8, ms: 9000 });
    const calm = bakeModel(ov, o, [], 6000);
    const flared = bakeModel(ov, { ...o, flares: [[2000, 2000]] }, [], 6000);
    expect(flared.mean).toBeGreaterThan(calm.mean);
    expect(flared.spread).toBeGreaterThan(calm.spread);
    // 火那一侧（第 4 扇区，180°）多出来的正好是窜火 2 秒里翻倍的部分；背对火的扇区不变。
    expect(flared.sectors[0]).toBeCloseTo(calm.sectors[0], 6);
    expect(flared.sectors[4] - calm.sectors[4]).toBeCloseTo(calm.sectors[4] / 3, 6);
    // 换边 180°：两边都烤到，不转也比不换边匀。
    expect(bakeModel(ov, { ...o, shift: [3000, 180] }, [], 6000).spread).toBeLessThan(calm.spread);
    // 跟着窜火把饼转开（火边的扇区挪走），比不管它匀。
    const away = record(6000, t => (t < 2000 ? 0 : Math.min(180, ((t - 2000) * 270) / 1000)));
    expect(bakeModel(ov, { ...o, flares: [[2000, 2000]] }, away, 6000).spread).toBeLessThan(flared.spread);
  });

  it('every new order carries its oven by band and its patience; the same seed makes the same oven; flares never overlap', () => {
    const ps = (served: number): PizzaState => ({ ...emptyPizza(), served });
    const novice = generateOrder(rules, ps(5), 2, T0, 1234, 9);
    expect(novice.oven).toMatchObject({ strength: 0.4, width: 0.15, ms: 10_000, flares: [] });
    expect(novice.oven!.shift).toBeUndefined();
    expect(novice.patience_ms).toBe(patienceMs(p, novice));
    expect(generateOrder(rules, ps(5), 2, T0, 1234, 9)).toEqual(novice);
    // SEN-C-753：段位按披萨等级（3 级起熟手的炉子）。
    expect(generateOrder(rules, ps(5), 3, T0, 1234, 9).oven).toMatchObject({ strength: 0.8 });
    // 教学单也带炉况和耐心（新手段）。
    expect(generateOrder(rules, ps(0), 1, T0, 77, 1)).toMatchObject({ oven: { strength: 0.4 }, patience_ms: expect.any(Number) });
    let skilledFlares = 0, veteranShifts = 0;
    const N = 2000;
    for (let i = 0; i < N; i++) {
      const sk = ovenFor(p, 1, i * 2654435761);
      expect(sk).toMatchObject({ strength: 0.8, width: 0.1, ms: 9000 });
      expect(sk.flares.length).toBeLessThanOrEqual(1);
      expect(sk.shift).toBeUndefined();
      skilledFlares += sk.flares.length;
      const vt = ovenFor(p, 2, i * 2654435761);
      expect(vt.flares.length).toBeGreaterThanOrEqual(1);
      expect(vt.flares.length).toBeLessThanOrEqual(2);
      for (const [at, len] of [...sk.flares, ...vt.flares]) {
        expect(at).toBeGreaterThanOrEqual(ov.flare_from_ms);
        expect(len).toBe(2000);
      }
      if (vt.flares.length === 2) expect(vt.flares[1][0]).toBeGreaterThanOrEqual(vt.flares[0][0] + vt.flares[0][1]);
      expect(vt.flares.every(([at, len]) => at + len <= 8000 - 1000)).toBe(true);
      if (vt.shift) {
        veteranShifts++;
        expect(Math.abs(vt.shift[1])).toBeGreaterThanOrEqual(90);
        expect(Math.abs(vt.shift[1])).toBeLessThanOrEqual(180);
      }
      expect(Number.isInteger(vt.side) && vt.side >= 0 && vt.side < 360).toBe(true);
    }
    expect(skilledFlares / N).toBeGreaterThan(0.35);
    expect(skilledFlares / N).toBeLessThan(0.45);
    expect(veteranShifts / N).toBeGreaterThan(0.25);
    expect(veteranShifts / N).toBeLessThan(0.35);
  });

  it('the server recomputes the bake from the record and the order\'s own oven: the client cannot claim the points', () => {
    const o = order({ oven: oven({ strength: 0.8, width: 0.1, ms: 9000, flares: [[3000, 2000]] }) });
    const right = perfect(o);
    expect(right.bake).toBeDefined();
    const served = run(withOrder(o), [serve(o, right)], serveAt(o), NO_LUCK).pizza!.last;
    expect(served).toMatchObject({ score: 100, tier: 'perfect', parts: { bake: 1 } });
    // 不转：熟手段均匀分 0，熟度还在 → 火候约 12 / 20，总分 100 − 8 = 92。
    const still = { ...right, bake: { ...right.bake!, turns: [] } };
    const r = bakeModel(p.oven, o.oven!, [], right.bake!.out_ms - right.bake!.in_ms);
    const last = run(withOrder(o), [serve(o, { ...still, score: 100, parts: { bake: 1 } } as PizzaSubmission)], serveAt(o), NO_LUCK).pizza!.last;
    expect(last).toMatchObject({ parts: { bake: r.score } });
    expect((last as { score: number }).score).toBe(Math.round(100 - 20 * (1 - r.score)));
    // 同一份记录换一张炉况（火在另一侧）结果不同：分数跟着本单的炉况走。
    const flipped = order({ oven: { ...o.oven!, side: o.oven!.side + 90 } });
    expect(run(withOrder(flipped), [serve(flipped, still)], serveAt(flipped), NO_LUCK).pizza!.last).toMatchObject({
      parts: { bake: bakeModel(p.oven, flipped.oven!, [], right.bake!.out_ms - right.bake!.in_ms).score } });
  });

  it('PIZZA_INPUT bad_bake for an oven order: no record, too short or long, out of order, too many points, turning too fast', () => {
    const o = order({ oven: oven() });
    const right = perfect(o);
    const reason = (pz: PizzaSubmission, now = serveAt(o)) => {
      const out = apply(withOrder(o), [serve(o, pz)], now, rules);
      return out.ok ? 'ok' : `${out.code}:${(out.detail as { reason?: string } | undefined)?.reason ?? ''}`;
    };
    const bake = right.bake!;
    expect(reason(right)).toBe('ok');
    // 只交旧的每次烤的时刻不行（这一单有炉况）。
    expect(reason({ ...right, bake: undefined, bakes: [[1000, 11_000]] })).toBe('PIZZA_INPUT:bad_bake');
    expect(reason({ ...right, bake: { in_ms: 1000, out_ms: 3500, turns: [] }, t: { topped: 1000, served: 3600 } })).toBe('PIZZA_INPUT:bad_bake'); // 不到 3 秒
    expect(reason({ ...right, bake: { in_ms: 1000, out_ms: 62_000, turns: [] }, t: { topped: 1000, served: 62_100 } }, o.at + 90_000))
      .toBe('PIZZA_INPUT:bad_bake'); // 超过 60 秒
    expect(reason({ ...right, bake: { ...bake, in_ms: 500 } })).toBe('PIZZA_INPUT:bad_bake'); // 早于加完料
    expect(reason({ ...right, bake: { ...bake, turns: [[200, 10], [100, 20]] } })).toBe('PIZZA_INPUT:bad_bake'); // 时刻倒退
    expect(reason({ ...right, bake: { ...bake, turns: [[100, 10], [100, 20]] } })).toBe('PIZZA_INPUT:bad_bake'); // 时刻重复
    expect(reason({ ...right, bake: { ...bake, turns: [[bake.out_ms - bake.in_ms + 1, 0]] } })).toBe('PIZZA_INPUT:bad_bake'); // 出炉之后
    expect(reason({ ...right, bake: { ...bake, turns: [[100, 40]] } })).toBe('PIZZA_INPUT:bad_bake'); // 100 毫秒转 40°（400°/s）
    expect(reason({ ...right, bake: { ...bake, turns: [[100, 27]] } })).toBe('ok'); // 270°/s 正好
    expect(reason({ ...right, bake: { ...bake, turns: [[0, 0], [100, 20]] } })).toBe('ok'); // 进炉那一刻记一个 [0, 0] 也行
    expect(reason({ ...right, bake: { ...bake, turns: [[0, 5]] } })).toBe('PIZZA_INPUT:bad_bake');
    const many = Array.from({ length: 301 }, (_, i) => [(i + 1) * 30, 0] as [number, number]);
    expect(reason({ ...right, bake: { in_ms: 1000, out_ms: 11_000, turns: many }, t: { topped: 1000, served: 11_100 } })).toBe('PIZZA_INPUT:bad_bake');
    // 出炉要在交付之前、不晚于服务端时钟。
    expect(reason({ ...right, t: { topped: 1000, served: bake.out_ms - 10 } })).toBe('PIZZA_INPUT:bad_time');
    // 形状不对是 SCHEMA。
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 5, pizza: { ...right, bake: { in_ms: 1000, out_ms: 'x', turns: [] } } }])).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_serve', order_id: 5, pizza: { ...right, bake: { in_ms: 1000, out_ms: 9000, turns: [[1, 2, 3]] } } }])).toBeNull();
  });

  it('the shortest serve with the oven is 8 s + 3 s in the oven + 2 s for slicing on the server clock (TOO_FAST)', () => {
    const o = order({ oven: oven() });
    const quick = { ...perfect(o), bake: { in_ms: 1000, out_ms: 4000, turns: [] }, t: { topped: 1000, served: 4100 } };
    expect(apply(withOrder(o), [serve(o, quick)], o.at + 12_999, rules)).toMatchObject({ ok: false, code: 'TOO_FAST', detail: { min_ms: 13_000 } });
    expect(apply(withOrder(o), [serve(o, quick)], o.at + 13_000, rules)).toMatchObject({ ok: true });
  });

  it('an order made before this card (no oven) still takes the new client\'s single bake as one bake', () => {
    const o = order();
    const right = perfect(o);
    const one = { ...right, bakes: [], bake: { in_ms: 1000, out_ms: 9000, turns: [] }, t: { topped: 1000, served: 9100 } };
    expect(run(withOrder(o), [serve(o, one)], serveAt(o), NO_LUCK).pizza!.last).toMatchObject({ score: 100, parts: { bake: 1 } });
  });

  it('saves keep the oven and patience; a malformed oven drops the order like any malformed order', () => {
    const o = order({ oven: oven({ flares: [[2000, 2000]], shift: [3000, -120] }), patience_ms: 111_000 });
    expect(pizzaOf(JSON.parse(JSON.stringify({ ...emptyPizza(), seq: 5, order: o }))).order).toEqual(o);
    expect(pizzaOf({ ...emptyPizza(), seq: 5, order: { ...o, oven: { ...o.oven, flares: 'x' } } }).order).toBeNull();
    expect(pizzaOf({ ...emptyPizza(), seq: 5, order: { ...o, patience_ms: -1 } }).order).toBeNull();
  });
});

describe('old saves and old play', () => {
  it('a farm that never opened the shop gets no pizza field from other commands; pizzaOf drops malformed parts', () => {
    const s = level2();
    const sold = run({ ...s, bag: { wood: 2 } }, [{ type: 'sell', item: 'wood', count: 2 }]);
    expect(sold.pizza).toBeUndefined();
    expect(sold.coins).toBe(4);
    expect(pizzaOf({ seq: 'x', order: { id: 1 }, served: 3, day: { key: 'bad' } })).toEqual({ ...emptyPizza(), served: 3 });
    // 开着的一组没有当前这位：当没开（能重新开店）。
    expect(pizzaOf({ seq: 2, shifts: 1, shift: { id: 1, opened_at: T0, size: 5, results: [] } })).toMatchObject({ shifts: 1, shift: null });
  });

  // C-478#12 c：改版前存档里还在做的单（照 8 点那一套扣过体力）保留，按旧规则结算，不扣也不退体力；交完回到开店。
  const legacy = (): ParcelFarmState => {
    const o = { ...order({ id: 7, halves: { L: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: ['chili'] },
      R: { sauce: 'tomato', cheese: true, toppings: { pepperoni: 'normal' }, season: ['chili'] } } }), bake: 2 };
    const old = { seq: 7, order: o, served: 20, perfect_streak: 0, recent: [], first_perfect: true, day: { key: '2026-12-04', drops: 2, critic: 0 },
      last: { order_id: 6, result: 'served', at: T0 - 60_000, score: 90, tier: 'perfect', parts: {}, coins: 26, tip: 0, item: ['wood', 5], energy: 0 }, sig: 0 };
    return { ...level2(), energy: { value: 30, at: T0, rested_on: null }, pizza: old as unknown as PizzaState };
  };

  it('an order from before the revamp is served by its own bakes and pinches: no Energy, no next customer; then the shop opens', () => {
    const s = legacy();
    const o = current({ ...s, pizza: pizzaOf(s.pizza) });
    expect(o).toMatchObject({ id: 7, bake: 2 });
    expect(apply(s, [OPEN])).toMatchObject({ ok: false, code: 'ORDER_OPEN', detail: { order_id: 7 } });
    const right = perfect(o);
    expect(right.bakes).toHaveLength(2);
    const done = run(s, [serve(o, right)], serveAt(o), NO_LUCK);
    expect(done.energy!.value).toBe(30);
    expect(done.pizza).toMatchObject({ order: null, shift: null, last: { order_id: 7, result: 'served', score: 100, coins: 26 } });
    expect(done.pizza!.last).not.toHaveProperty('no');
    const again = run({ ...done, energy: { value: 40, at: serveAt(o), rested_on: null } }, [OPEN], serveAt(o));
    expect(again.pizza).toMatchObject({ shifts: 1, shift: { id: 1 }, order: { id: 8, no: 1 } });
  });

  it('an order from before let go or run out gives no Energy back', () => {
    const s = legacy();
    const dropped = run(s, [{ type: 'pizza_drop', order_id: 7 }]);
    expect(dropped.energy!.value).toBe(30);
    expect(dropped.pizza).toMatchObject({ order: null, shift: null, last: { order_id: 7, result: 'dropped' } });
    const expired = run({ ...s, bag: { wood: 1 }, energy: { value: 30, at: T0 + DAY, rested_on: null } }, [{ type: 'sell', item: 'wood', count: 1 }], T0 + DAY);
    expect(expired.energy!.value).toBe(30);
    expect(expired.pizza).toMatchObject({ order: null, last: { order_id: 7, result: 'expired', at: T0 + DAY } });
  });
});

/** 最后一单的经验（交了的单才有）。 */
const lastXp = (s: ParcelFarmState): number => { const l = s.pizza!.last!; return 'xp' in l && l.xp !== undefined ? l.xp : NaN; };

describe('pizza_open short: the 3-customer short shift for 24 Energy (SEN-C-774, LOCK-16 复议 SEN-Q-1231, R45)', () => {
  const SHORT: FarmCommand = { type: 'pizza_open', short: true };
  /** 进过店（过了教学单、开过一班）、披萨 1 级的存档。 */
  const regular = (patch: Partial<PizzaState> = {}): ParcelFarmState =>
    ({ ...level2(), pizza: { ...emptyPizza(), served: 20, shifts: 1, ...patch } });

  it('the rules table holds the final plan’s values: 3 customers, 24 Energy, 1 guess order; the full shift stays 40 for 5', () => {
    expect(p.short_shift).toEqual({ size: 3, energy: 24, mystery_per_shift: 1 });
    expect([p.open_energy, p.shift_size, p.orders.mystery_per_shift]).toEqual([40, 5, 2]);
    expect(() => withPizza({ short_shift: { size: 0, energy: 24, mystery_per_shift: 1 } })).toThrow(/pizza.short_shift 不对/);
    expect(() => withPizza({ short_shift: { size: 3, energy: -1, mystery_per_shift: 1 } })).toThrow(/pizza.short_shift 不对/);
    expect(() => withPizza({ short_shift: { size: 3, energy: 24 } })).toThrow(/pizza.short_shift 不对/);
    expect(() => withPizza({ short_shift: [3, 24] })).toThrow(/pizza.short_shift 不对/);
  });

  it('takes 24 Energy and opens a shift of 3 marked short; the full shift still takes 40 for 5', () => {
    const s0 = regular();
    const max = maxEnergy(rules, s0);
    const s = run(s0, [SHORT]);
    expect(s.energy!.value).toBe(max - 24);
    expect(s.pizza).toMatchObject({ shifts: 2, shift: { id: 2, size: 3, short: true, results: [] }, order: { no: 1 } });
    expect(apply(s, [OPEN], T0 + 1000)).toMatchObject({ ok: false, code: 'SHIFT_OPEN', detail: { shift_id: 2 } });
    expect(apply(s, [SHORT], T0 + 1000)).toMatchObject({ ok: false, code: 'SHIFT_OPEN', detail: { shift_id: 2 } });
    const full = run(s0, [OPEN]);
    expect(full.energy!.value).toBe(max - 40);
    expect(full.pizza!.shift).toMatchObject({ size: 5 });
    expect(full.pizza!.shift).not.toHaveProperty('short');
    // short: false 就是整班。
    expect(run(s0, [{ type: 'pizza_open', short: false }]).energy!.value).toBe(max - 40);
  });

  it('3 customers whatever the visit or the level: the first visit (its tutorial orders) and level 10 (6 a full shift) alike', () => {
    const first = run(level2(), [SHORT]);
    expect(first.pizza).toMatchObject({ shifts: 1, shift: { size: 3, short: true }, order: { personality: 'easygoing' } });
    const ten = regular({ level: 10, xp: 595 });
    expect(run(ten, [SHORT]).pizza!.shift).toMatchObject({ size: 3, short: true });
    expect(run(ten, [OPEN]).pizza!.shift).toMatchObject({ size: 6 });
  });

  it('short of 24 Energy (23) it does not open and nothing changes: NO_ENERGY with need 24 (the same Energy card); 24 opens to 0', () => {
    const s = { ...regular(), energy: { value: 23, at: T0, rested_on: null } };
    const out = apply(s, [SHORT]);
    expect(out).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 24, have: 23 } });
    expect(!out.ok && (out.detail as { next_in: number }).next_in).toBeGreaterThan(0);
    expect(run({ ...s, energy: { value: 24, at: T0, rested_on: null } }, [SHORT]).energy!.value).toBe(0);
    // 30 点够短班、不够整班。
    const thirty = { ...s, energy: { value: 30, at: T0, rested_on: null } };
    expect(apply(thirty, [OPEN])).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 40, have: 30 } });
    expect(run(thirty, [SHORT]).energy!.value).toBe(6);
  });

  it('settles as a full shift per order (coins, tips, XP each order) and closes after the third with a short summary', () => {
    let s = run(regular(), [SHORT], T0, NO_LUCK);
    const [coins0, xp0] = [s.coins, s.pizza!.xp];
    const perOrder: number[] = [];
    for (let i = 0; i < 3; i++) {
      expect(current(s).no).toBe(i + 1);
      const before = s.pizza!.xp;
      s = servePerfect(s);
      perOrder.push(lastXp(s));
      expect(s.pizza!.xp - before).toBeCloseTo(lastXp(s), 2);
    }
    expect(s.pizza!.order).toBeNull();
    expect(s.pizza!.shift).toBeNull();
    const sum = s.pizza!.last_shift!;
    expect(sum).toMatchObject({ id: 2, end: 'done', size: 3, short: true });
    expect(sum.results.map(r => r.no)).toEqual([1, 2, 3]);
    expect(sum.coins).toBe(s.coins - coins0);
    expect(sum.xp).toBe(Math.round(s.pizza!.xp - xp0));
    // 同样做对的单，短班和整班给的金币、经验一样（第 13 节按单算，3 人短班约整班 3/5）。
    let f = run(regular(), [OPEN], T0, NO_LUCK);
    const fullCoins: number[] = [], fullXp: number[] = [];
    for (let i = 0; i < 3; i++) {
      const c = f.coins;
      f = servePerfect(f);
      fullCoins.push(f.coins - c);
      fullXp.push(lastXp(f));
    }
    expect(sum.results.map(r => r.coins)).toEqual(fullCoins);
    expect(perOrder).toEqual(fullXp);
    expect(f.pizza!.shift).toMatchObject({ size: 5, results: { length: 3 } });
    // 整班的汇总不带 short。
    expect(run(regular(), [OPEN, { type: 'pizza_close', shift_id: 2 }], T0).pizza!.last_shift).not.toHaveProperty('short');
  });

  it('a short shift gives at most 1 guess or variant order, a full shift 2 (第 13 节“每班最多 2 张猜单（短班 1 张）”)', () => {
    const MYSTERY = withPizza({ orders: { ...RAW.pizza.orders, kinds: { plain: 0.0001, named: 0, mystery: 10_000 } } });
    const kinds = (cmd: FarmCommand, seed: number): string[] => {
      let s = run(regular(), [cmd], T0, MYSTERY, KEY(seed));
      const out: string[] = [];
      for (let i = 0; s.pizza!.order; i++) {
        const o = current(s);
        out.push(o.kind ?? 'plain');
        s = run(s, [{ type: 'pizza_drop', order_id: o.id }], o.at + 1000, MYSTERY, KEY(seed));
      }
      return out;
    };
    for (const seed of [1, 7, 42]) {
      const short = kinds(SHORT, seed), full = kinds(OPEN, seed);
      expect(short).toHaveLength(3);
      expect(short.filter(k => k === 'guess' || k === 'variant')).toHaveLength(1);
      expect(full).toHaveLength(5);
      expect(full.filter(k => k === 'guess' || k === 'variant')).toHaveLength(2);
    }
  });

  it('keeps the short mark through the save; a bad short is SCHEMA; rules without a short shift refuse it (NO_SHORT_SHIFT)', () => {
    const s = run(regular(), [SHORT]);
    expect(pizzaOf(JSON.parse(JSON.stringify(s.pizza))).shift).toMatchObject({ size: 3, short: true });
    expect(pizzaOf({ ...s.pizza, shift: { ...s.pizza!.shift, short: 'yes' } }).shift).toBeNull();
    expect(parseFarmCommands([{ type: 'pizza_open', short: true }])).toEqual([{ type: 'pizza_open', short: true }]);
    expect(parseFarmCommands([{ type: 'pizza_open' }])).toEqual([{ type: 'pizza_open' }]);
    expect(parseFarmCommands([{ type: 'pizza_open', short: 1 }])).toBeNull();
    const { short_shift: _gone, ...noShort } = structuredClone(RAW.pizza);
    const without = parseParcelRules({ ...structuredClone(RAW), pizza: noShort });
    expect(apply(regular(), [SHORT], T0, without)).toMatchObject({ ok: false, code: 'NO_SHORT_SHIFT' });
    expect(apply(regular(), [OPEN], T0, without)).toMatchObject({ ok: true });
  });
});
