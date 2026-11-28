/**
 * 烹饪小游戏（C-224，0.4.7）：三种玩法的局面生成和判定，服务端凭种子和输入重放判品质。
 * 玩法照 SEN-C-221 原型（D-548，judge/cook_judge.ts），所有者 SEN-Q-350 定三种都保留、按菜配置；画面按 SEN-C-222 定稿（D-587，Q-360）。
 *   order 按顺序下料：照菜谱步骤，在提示点把对的料下锅；料盘里混一个干扰料。
 *   heat  分段火力：Off / Low / Med / High 四档，让锅温停在每段的区间里；油爆、加汤打乱锅温。
 *   chop  切配节奏：音符到刀线时切一刀；附近没有音符的一刀是空刀。
 * 判定参数在 dynamic_farm.json 的 kitchen.games（小游戏登记表），客户端 modules/dynamic_farm/cook_games.gd 逐行对应、读同一份。
 * 局面（plan）在开锅时生成并存进锅里，带上判定要用的全部参数，出锅时按存下的局面判定，以后改登记表不影响已开的锅。
 * 只用整数：随机数是 xorshift32；除法向零取整；时间是毫秒整数。品质 0 普通、1 好、2 完美。
 * 新增一种玩法：加一个 kind 的 plan / judge（两端逐行对应、只用整数），在登记表加一组参数，菜谱的 game 指向它，结算不用改。
 */

export type Tier = 0 | 1 | 2;
export interface CookResult { score: number; max: number; tier: Tier; detail: Record<string, unknown> }

/** 一种玩法每档菜的参数和调料架的放宽（增量，在菜档参数之后加，C-222#28 ②）。 */
export interface OrderRules {
  max_inputs: number; lead_ms: number; tail_ms: number; cue_jitter_ms: number;
  perfect_ms: number; good_ms: number; perfect_pct: number; good_pct: number;
  /** 干扰料从这些常备料里抽（不在本道菜步骤里的）。 */
  decoys: string[];
  tiers: Record<string, { gap_ms: number; perfect_ms?: number; good_ms?: number }>;
  rack: { perfect_ms: number; good_ms: number };
}
export interface HeatStageRule { ms: number; mid: number }
export interface HeatRules {
  max_inputs: number; tick_ms: number; start_temp: number; approach_pct: number; targets: number[];
  stage_jitter: number; stage_step_ms: number; band_jitter: number; band_step: number; grace_ticks: number;
  flare_temp: number; splash_temp: number; perfect_pct: number; good_pct: number;
  /** 段名 → 默认时长、区间中点；菜谱的 stages 按段名引用。 */
  stages: Record<string, HeatStageRule>;
  tiers: Record<string, { band_width: number; flares: number }>;
  rack: { band_width: number };
}
export interface ChopRules {
  max_inputs: number; count_in_beats: number; tail_ms: number; bar_slots: number;
  perfect_ms: number; good_ms: number; perfect_pct: number; good_pct: number;
  /** 节奏型库：每小节 bar_slots 个八分音符格，1 是一刀。 */
  patterns: number[][];
  /** 每档菜的八分音符时长和每小节刀数范围 [少, 多]。 */
  tiers: Record<string, { eighth_ms: number; notes: [number, number] }>;
  rack: { perfect_ms: number; good_ms: number };
}
export interface GameRules { order: OrderRules; heat: HeatRules; chop: ChopRules }
export const GAME_KINDS = ['order', 'heat', 'chop'] as const;
export type GameKind = typeof GAME_KINDS[number];

/** 开锅时给小游戏的内容：菜档、有没有调料架，以及按玩法的步骤（已把“任意鱼”换成实际放进锅的料）、段名或每小节的料。 */
export interface GameContent { tier: number; rack: boolean; steps?: string[]; stages?: string[]; bars?: string[] }

export interface OrderPlan {
  kind: 'order'; seed: number; duration_ms: number; steps: string[]; cues: number[]; decoy: string; tray: string[];
  perfect_ms: number; good_ms: number; perfect_pct: number; good_pct: number; max_inputs: number;
}
export interface HeatStage { name: string; from_tick: number; lo: number; hi: number }
export interface HeatPlan {
  kind: 'heat'; seed: number; duration_ms: number; ticks: number; stages: HeatStage[]; flares: number[];
  tick_ms: number; start_temp: number; approach_pct: number; targets: number[]; grace_ticks: number;
  flare_temp: number; splash_temp: number; perfect_pct: number; good_pct: number; max_inputs: number;
}
export interface ChopBar { item: string; from_ms: number }
export interface ChopPlan {
  kind: 'chop'; seed: number; duration_ms: number; notes: number[]; bars: ChopBar[]; beat_ms: number; lead_ms: number;
  perfect_ms: number; good_ms: number; perfect_pct: number; good_pct: number; max_inputs: number;
}
export type CookPlan = OrderPlan | HeatPlan | ChopPlan;

// ------------------------------------------------------------------ 共用
type Rng = { x: number };
export function rng(seed: number): Rng {
  const x = (seed ^ 0x9e3779b9) >>> 0;
  return { x: x !== 0 ? x : 1 };
}
export function rngNext(s: Rng): number {
  let x = s.x;
  x ^= x << 13; x >>>= 0;
  x ^= x >>> 17;
  x ^= x << 5; x >>>= 0;
  s.x = x;
  return x;
}
const rngInt = (s: Rng, n: number) => rngNext(s) % n;
function shuffle<T>(s: Rng, a: T[]): T[] {
  const out = a.slice();
  for (let i = out.length - 1; i > 0; i--) {
    const j = rngInt(s, i + 1);
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}
const idiv = (a: number, b: number) => Math.trunc(a / b);
export function tierOf(score: number, best: number, perfectPct: number, goodPct: number): Tier {
  if (best <= 0) return 0;
  if (score * 100 >= perfectPct * best) return 2;
  if (score * 100 >= goodPct * best) return 1;
  return 0;
}
const tierKey = (tier: number) => String(tier);

// ------------------------------------------------------------------ order · 按顺序下料
export function planOrder(r: OrderRules, content: GameContent, seed: number): OrderPlan {
  const t = r.tiers[tierKey(content.tier)];
  const steps = (content.steps ?? []).slice();
  const s = rng(seed);
  const cues = steps.map((_, i) => r.lead_ms + i * t.gap_ms + rngInt(s, r.cue_jitter_ms * 2 + 1) - r.cue_jitter_ms);
  const pool = r.decoys.filter(d => !steps.includes(d));
  const decoy = pool.length ? pool[rngInt(s, pool.length)] : '';
  const tray = shuffle(s, decoy ? [...steps, decoy] : steps);
  const add = content.rack ? r.rack : { perfect_ms: 0, good_ms: 0 };
  return { kind: 'order', seed, duration_ms: r.lead_ms + Math.max(0, steps.length - 1) * t.gap_ms + r.tail_ms, steps, cues, decoy, tray,
    perfect_ms: (t.perfect_ms ?? r.perfect_ms) + add.perfect_ms, good_ms: (t.good_ms ?? r.good_ms) + add.good_ms,
    perfect_pct: r.perfect_pct, good_pct: r.good_pct, max_inputs: r.max_inputs };
}

/** inputs：[[第几毫秒, 料], …]，按发生先后。每个料只算第一次下锅；时间倒退、超出时长、不在料盘里的丢掉。 */
export function judgeOrder(plan: OrderPlan, inputs: unknown[]): CookResult {
  const added = new Map<string, number>();
  const order: string[] = [];
  let decoys = 0, last = -1;
  for (const inp of inputs.slice(0, plan.max_inputs)) {
    if (!Array.isArray(inp) || inp.length !== 2) continue;
    const t = Math.trunc(Number(inp[0])), item = String(inp[1]);
    if (!Number.isFinite(t) || t < last || t < 0 || t > plan.duration_ms) continue;
    last = t;
    if (added.has(item) || !plan.tray.includes(item)) continue;
    added.set(item, t);
    order.push(item);
    if (item === plan.decoy) decoys += 1;
  }
  const grades: string[] = [];
  let score = 0;
  plan.steps.forEach((item, i) => {
    let g = 'miss';
    if (added.has(item)) {
      let inOrder = true;
      for (let j = 0; j < i; j++) if (!added.has(plan.steps[j]) || order.indexOf(plan.steps[j]) > order.indexOf(item)) inOrder = false;
      const dt = Math.abs(added.get(item)! - plan.cues[i]);
      if (inOrder && dt <= plan.perfect_ms) g = 'perfect';
      else if (inOrder && dt <= plan.good_ms) g = 'good';
    }
    grades.push(g);
    score += g === 'perfect' ? 2 : g === 'good' ? 1 : 0;
  });
  score = Math.max(0, score - decoys);
  const best = plan.steps.length * 2;
  return { score, max: best, tier: tierOf(score, best, plan.perfect_pct, plan.good_pct), detail: { grades, decoys } };
}

// ------------------------------------------------------------------ heat · 分段火力
export function planHeat(r: HeatRules, content: GameContent, seed: number): HeatPlan {
  const t = r.tiers[tierKey(content.tier)];
  const width = t.band_width + (content.rack ? r.rack.band_width : 0);
  const s = rng(seed);
  const stages: HeatStage[] = [];
  let at = 0;
  for (const name of content.stages ?? []) {
    const st = r.stages[name];
    const ms = st.ms + (rngInt(s, r.stage_jitter * 2 + 1) - r.stage_jitter) * r.stage_step_ms;
    const mid = st.mid + (rngInt(s, r.band_jitter * 2 + 1) - r.band_jitter) * r.band_step;
    const lo = mid - idiv(width, 2);
    stages.push({ name, from_tick: idiv(at, r.tick_ms), lo, hi: lo + width });
    at += ms;
  }
  const ticks = idiv(at, r.tick_ms);
  const flares: number[] = [];
  if (t.flares > 0) {
    const gap = idiv(ticks, t.flares);
    for (let i = 0; i < t.flares; i++) flares.push(i * gap + 30 + rngInt(s, Math.max(1, gap - 40)));
  }
  return { kind: 'heat', seed, duration_ms: at, ticks, stages, flares, tick_ms: r.tick_ms, start_temp: r.start_temp,
    approach_pct: r.approach_pct, targets: r.targets.slice(), grace_ticks: r.grace_ticks, flare_temp: r.flare_temp,
    splash_temp: r.splash_temp, perfect_pct: r.perfect_pct, good_pct: r.good_pct, max_inputs: r.max_inputs };
}

export function heatStage(plan: HeatPlan, tick: number): number {
  let k = 0;
  plan.stages.forEach((st, i) => { if (tick >= st.from_tick) k = i; });
  return k;
}

/** 锅在第 tick 拍（从 1 起）、火力 h 时的新温度；画面和判定共用。 */
export function heatStep(plan: HeatPlan, temp: number, h: number, tick: number): number {
  temp += idiv((plan.targets[h] - temp) * plan.approach_pct, 100);
  if (plan.flares.includes(tick)) temp += plan.flare_temp;
  const k = heatStage(plan, tick);
  if (k > 0 && plan.stages[k].from_tick === tick) temp += plan.splash_temp;
  return Math.min(1000, Math.max(0, temp));
}

/** inputs：[[第几毫秒, 火力 0–3], …]；第 t 毫秒的换挡从第 floor(t / tick_ms) + 1 拍起生效。 */
export function judgeHeat(plan: HeatPlan, inputs: unknown[]): CookResult {
  const ins: [number, number][] = [];
  let last = -1;
  for (const inp of inputs.slice(0, plan.max_inputs)) {
    if (!Array.isArray(inp) || inp.length !== 2) continue;
    const t = Math.trunc(Number(inp[0])), h = Math.trunc(Number(inp[1]));
    if (!Number.isFinite(t) || !Number.isFinite(h) || t < last || t < 0 || t > plan.duration_ms || h < 0 || h > 3) continue;
    last = t;
    ins.push([idiv(t, plan.tick_ms) + 1, h]);
  }
  let temp = plan.start_temp, h = 0, p = 0, inside = 0, judged = 0;
  const perStage = plan.stages.map(() => [0, 0]);
  for (let tick = 1; tick <= plan.ticks; tick++) {
    while (p < ins.length && ins[p][0] <= tick) { h = ins[p][1]; p += 1; }
    temp = heatStep(plan, temp, h, tick);
    const k = heatStage(plan, tick);
    if (tick - plan.stages[k].from_tick < plan.grace_ticks) continue;
    judged += 1;
    perStage[k][1] += 1;
    if (temp >= plan.stages[k].lo && temp <= plan.stages[k].hi) { inside += 1; perStage[k][0] += 1; }
  }
  const pct = idiv(inside * 100, Math.max(1, judged));
  return { score: pct, max: 100, tier: tierOf(pct, 100, plan.perfect_pct, plan.good_pct),
    detail: { in: inside, judged, stages: perStage.map(([a, b]) => idiv(a * 100, Math.max(1, b))), end_temp: temp } };
}

// ------------------------------------------------------------------ chop · 切配节奏
export function planChop(r: ChopRules, content: GameContent, seed: number): ChopPlan {
  const t = r.tiers[tierKey(content.tier)];
  const fits = r.patterns.filter(p => {
    const n = p.reduce((a, b) => a + b, 0);
    return n >= t.notes[0] && n <= t.notes[1];
  });
  const lead = r.count_in_beats * 2 * t.eighth_ms;
  const s = rng(seed);
  const notes: number[] = [];
  const bars: ChopBar[] = [];
  (content.bars ?? []).forEach((item, bar) => {
    const pat = fits[rngInt(s, fits.length)];
    bars.push({ item, from_ms: lead + bar * r.bar_slots * t.eighth_ms });
    pat.forEach((on, i) => { if (on === 1) notes.push(lead + (bar * r.bar_slots + i) * t.eighth_ms); });
  });
  const add = content.rack ? r.rack : { perfect_ms: 0, good_ms: 0 };
  return { kind: 'chop', seed, duration_ms: lead + bars.length * r.bar_slots * t.eighth_ms + r.tail_ms, notes, bars,
    beat_ms: t.eighth_ms * 2, lead_ms: lead, perfect_ms: r.perfect_ms + add.perfect_ms, good_ms: r.good_ms + add.good_ms,
    perfect_pct: r.perfect_pct, good_pct: r.good_pct, max_inputs: r.max_inputs };
}

/** 第 t 毫秒的一刀落在哪个音符：好的窗口里最早一个还没切的，没有为 -1。 */
export function chopMatch(plan: ChopPlan, taken: Set<number>, t: number): number {
  return plan.notes.findIndex((n, k) => !taken.has(k) && Math.abs(t - n) <= plan.good_ms);
}

/** inputs：[第几毫秒, …]。没落在音符上的一刀是空刀，扣 1 分。 */
export function judgeChop(plan: ChopPlan, inputs: unknown[]): CookResult {
  const taken = new Set<number>();
  let perfect = 0, good = 0, slips = 0, last = -1;
  for (const inp of inputs.slice(0, plan.max_inputs)) {
    const t = Math.trunc(Number(inp));
    if (typeof inp !== 'number' || !Number.isFinite(t) || t < last || t < 0 || t > plan.duration_ms) continue;
    last = t;
    const i = chopMatch(plan, taken, t);
    if (i < 0) { slips += 1; continue; }
    taken.add(i);
    if (Math.abs(t - plan.notes[i]) <= plan.perfect_ms) perfect += 1; else good += 1;
  }
  const best = plan.notes.length * 2;
  const score = Math.max(0, perfect * 2 + good - slips);
  return { score, max: best, tier: tierOf(score, best, plan.perfect_pct, plan.good_pct),
    detail: { perfect, good, miss: plan.notes.length - perfect - good, slips } };
}

// ------------------------------------------------------------------ 分派
export function planGame(games: GameRules, kind: GameKind, content: GameContent, seed: number): CookPlan {
  if (kind === 'order') return planOrder(games.order, content, seed);
  if (kind === 'heat') return planHeat(games.heat, content, seed);
  return planChop(games.chop, content, seed);
}

export function judgeGame(plan: CookPlan, inputs: unknown[]): CookResult {
  if (plan.kind === 'order') return judgeOrder(plan, inputs);
  if (plan.kind === 'heat') return judgeHeat(plan, inputs);
  return judgeChop(plan, inputs);
}

/**
 * 存档里的一条输入在这种玩法下形状对不对（存之前过一遍，判定时再按局面丢掉不合规的）：
 * order [毫秒, 料名]，heat [毫秒, 0–3]，chop 毫秒。
 */
export function inputShape(kind: GameKind, v: unknown): boolean {
  const ms = (x: unknown) => Number.isInteger(x) && (x as number) >= 0 && (x as number) <= 600_000;
  if (kind === 'chop') return ms(v);
  if (!Array.isArray(v) || v.length !== 2 || !ms(v[0])) return false;
  return kind === 'order' ? typeof v[1] === 'string' && v[1].length <= 64 : Number.isInteger(v[1]) && v[1] >= 0 && v[1] <= 3;
}
