/**
 * C-224：用自动玩家（cook_bot.ts）校准三种烹饪小游戏的分档线，并和 SEN-C-223 数值表（Q-342）估计的品质分布对照：
 * 没有调料架 普通 / 好 / 完美 = 30 / 50 / 20%，有调料架 15 / 50 / 35%。
 * 玩家群体的假设：手生程度 k 在 0（熟手）到 1（手生）之间均匀分布；每种玩法用到它的每道菜各跑 N 局，种子固定，结果可复现。
 *   pnpm --dir server exec tsx tools/cook_calibrate.ts            # 用 dynamic_farm.json 现在的分档线出对照表
 *   pnpm --dir server exec tsx tools/cook_calibrate.ts --fit      # 另外按没有调料架时 30 / 50 / 20 反推每种玩法的分档线
 * 结果是比较用的估计，不是真人难度；分档线和时间窗都在 kitchen.games 里可调。
 */
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { judgeGame, planGame, type CookPlan, type GameKind } from '../src/parcels/cook_games.js';
import { gameOf, type KitchenRules } from '../src/parcels/kitchen.js';
import { hash32 } from '../src/parcels/requests.js';
import { loadParcelRules } from '../src/parcels/rules.js';
import { botInputs, mulberry32 } from './cook_bot.js';

const N = Number(process.env.COOK_RUNS ?? 2000);
const TARGET = { plain: [30, 50, 20], rack: [15, 50, 35] };
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const k = rules.kitchen as KitchenRules;

/** 这道菜的一局：步骤里的组用组里第一种。 */
function plan(recipe: string, rack: boolean, seed: number): CookPlan {
  const rec = k.recipes[recipe];
  const put = (x: string) => x.startsWith('@') ? k.groups[x.slice(1)][0] : x;
  return planGame(k.games, gameOf(k, rec)!, { tier: rec.tier, rack, steps: rec.steps?.map(put), stages: rec.stages, bars: rec.bars?.map(put) }, seed);
}

/** 每局的得分率（0–100，整数除法前的分数）和用现在的分档线判出的品质。 */
function runs(recipe: string, rack: boolean): { pct: number; tier: number }[] {
  const draw = mulberry32(hash32(`calibrate:${recipe}`));
  const out: { pct: number; tier: number }[] = [];
  for (let i = 0; i < N; i++) {
    const skill = draw();
    const p = plan(recipe, rack, hash32(`seed:${recipe}:${i}`));
    const r = judgeGame(p, botInputs(p, skill, hash32(`bot:${recipe}:${i}`)));
    out.push({ pct: r.max > 0 ? (r.score * 100) / r.max : 0, tier: r.tier });
  }
  return out;
}

const share = (xs: { tier: number }[]) => [0, 1, 2].map(t => Math.round((xs.filter(x => x.tier === t).length * 1000) / xs.length) / 10);
/** 让“得分率 ≥ p”的占比最接近 want% 的整数 p。 */
function line(pcts: number[], want: number): number {
  let best = 1, err = Infinity;
  for (let p = 1; p <= 100; p++) {
    const e = Math.abs((pcts.filter(x => x >= p).length * 100) / pcts.length - want);
    if (e < err) { err = e; best = p; }
  }
  return best;
}

const fit = process.argv.includes('--fit');
const kinds: GameKind[] = ['order', 'heat', 'chop'];
console.log(`| 玩法 | 菜 | 没有调料架 普通/好/完美 % | 有调料架 普通/好/完美 % |`);
console.log(`|---|---|---|---|`);
for (const kind of kinds) {
  const dishes = Object.keys(k.recipes).filter(id => gameOf(k, k.recipes[id]) === kind);
  const plain = dishes.flatMap(d => runs(d, false));
  const rack = dishes.flatMap(d => runs(d, true));
  for (const d of dishes) console.log(`| ${kind} | ${d} | ${share(runs(d, false)).join(' / ')} | ${share(runs(d, true)).join(' / ')} |`);
  console.log(`| **${kind}** | 合计（${dishes.length} 道 × ${N} 局） | **${share(plain).join(' / ')}** | **${share(rack).join(' / ')}** |`);
  if (fit) {
    const pcts = plain.map(x => x.pct);
    console.error(`${kind}: perfect_pct ${line(pcts, TARGET.plain[2])}, good_pct ${line(pcts, TARGET.plain[1] + TARGET.plain[2])}`);
  }
}
console.log(`\n目标（SEN-C-223 估计，Q-342）：没有调料架 ${TARGET.plain.join(' / ')}，有调料架 ${TARGET.rack.join(' / ')}。`);
