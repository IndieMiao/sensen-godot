/**
 * C-224：烹饪小游戏的自动玩家（只给校准和共用用例用，不进判定）。照 SEN-C-221 原型的 judge/cook_bot.gd，
 * 把“熟手 / 一般 / 手生”三档换成连续的手生程度 k（0 熟手 … 1 手生），各项误差在两头之间按几何插值：
 *   order 下料时刻的误差 σ 60 → 420 ms；k > 0.5 时有机会把相邻两步下反（到 k = 1 为 60%）；有 0.5k 的机会多下一个干扰料。
 *   heat  看到锅温出区间后的反应时间 250 → 1100 ms；有 0.04k 的机会乱换一挡。
 *   chop  每刀的误差 σ 18 → 126 ms；漏切的机会 0.22k^1.5；另有 4k 次乱点。
 * 随机数用 mulberry32，同一个 bot 种子总是同样的输入。
 */
import { heatStage, heatStep, type CookPlan, type HeatPlan } from '../src/parcels/cook_games.js';

export function mulberry32(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const geo = (lo: number, hi: number, k: number) => lo * (hi / lo) ** k;

/** 一局的输入：按局面和手生程度 k，bot 种子决定随机。 */
export function botInputs(plan: CookPlan, k: number, botSeed: number): unknown[] {
  const r = mulberry32(botSeed);
  const gauss = () => {
    const u = Math.max(1e-12, r()), v = r();
    return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * v);
  };
  const ri = (lo: number, hi: number) => lo + Math.floor(r() * (hi - lo + 1));
  if (plan.kind === 'order') {
    const sigma = geo(60, 420, k);
    const steps = plan.steps.slice();
    if (k > 0.5 && steps.length > 1 && r() < (k - 0.5) * 2 * 0.6) {
      const i = ri(0, steps.length - 2);
      [steps[i], steps[i + 1]] = [steps[i + 1], steps[i]];
    }
    const out: [number, string][] = steps.map(item => {
      const cue = plan.cues[plan.steps.indexOf(item)];
      return [Math.min(plan.duration_ms, Math.max(0, Math.round(cue + gauss() * sigma))), item];
    });
    if (plan.decoy && r() < 0.5 * k) out.push([ri(500, plan.duration_ms - 500), plan.decoy]);
    out.sort((a, b) => a[0] - b[0]);
    return out;
  }
  if (plan.kind === 'heat') return heatBot(plan, k, r);
  const miss = 0.22 * k ** 1.5, sigma = geo(18, 126, k);
  const out: number[] = [];
  for (const n of plan.notes) {
    if (r() < miss) continue;
    out.push(Math.max(0, Math.round(n + gauss() * sigma)));
  }
  for (let i = 0; i < Math.round(4 * k); i++) out.push(ri(0, plan.duration_ms));
  out.sort((a, b) => a - b);
  return out;
}

/** 档位里自己的目标温度离 temp 最近的那一挡。 */
function holdFor(plan: HeatPlan, temp: number): number {
  let best = 0;
  for (let i = 0; i < 4; i++) if (Math.abs(plan.targets[i] - temp) < Math.abs(plan.targets[best] - temp)) best = i;
  return best;
}

function heatBot(plan: HeatPlan, k: number, r: () => number): [number, number][] {
  const out: [number, number][] = [];
  const react = geo(250, 1100, k);
  let temp = plan.start_temp, h = 0, nextOk = 0;
  for (let tick = 1; tick <= plan.ticks; tick++) {
    temp = heatStep(plan, temp, h, tick);
    const ms = tick * plan.tick_ms;
    if (ms < nextOk) continue;
    const st = plan.stages[heatStage(plan, tick)];
    const mid = Math.trunc((st.lo + st.hi) / 2);
    let want = h;
    if (temp < st.lo + 20) want = mid - temp > 120 ? 3 : holdFor(plan, mid) + (temp < mid ? 1 : 0);
    else if (temp > st.hi - 20) want = temp - mid > 120 ? 0 : holdFor(plan, mid) - (temp > mid ? 1 : 0);
    else if (Math.abs(temp - mid) < 40) want = holdFor(plan, mid);
    want = Math.min(3, Math.max(0, want));
    if (r() < 0.04 * k) want = Math.floor(r() * 4);
    if (want !== h) {
      h = want;
      out.push([ms, h]);
      nextOk = ms + Math.round(react * (0.6 + r() * 0.8));
    }
  }
  return out;
}
