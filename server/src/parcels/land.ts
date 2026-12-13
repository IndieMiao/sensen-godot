/**
 * 开垦区和扩地（SEN-C-776，方案最终版 SEN-C-748 attachment-8902 第 10 节 R29–R31，所有者 SEN-Q-1201 选 A）。
 *
 * 能用的地 = 开垦区：开垦格和建筑占地都算用掉的格（最终版第 10 节“每级放下必需建筑后还剩多少格”就是这么数的），
 * 加起来不超过这块地的开垦区。没开垦的地照样能采集、清杂物。开局 start（120）格；农场 2–8 级每级在 Scott 处买一块扩地
 * （expand_land，按 steps 的先后，到级才能买，金币和木石），扩满到这块地的上限。
 * 上限按真实地块大小（R30）：核心格 × core_ratio（0.42），取整到 round_to（10）格，限在 min–max（240–600）。steps 写的是中位地块
 * （上限 300）的格数和价钱；别的大小按（上限 − start）÷（steps 格数合计）同比例放大缩小，格数四舍五入、最后一块补齐到正好扩满，
 * 金币和材料按这块实际格数同比例（每格单价各级固定，R31）。
 * 这里按“格数额度”做，不在农场上画矩形边界（实现做法写在 docs/plans/C-776.md）。没有地块几何（数据集已下线、没接数据集的
 * 测试和 QA 服务）时按 default_core（中位 717 格）算上限。
 * 存档：这块地买了几块扩地记在 land_steps（plots.ts PLOT_FIELDS，地上的东西），v1 上追加的可选字段，没买过的存档没有。
 * 已经用掉的格超过开垦区的老存档（清档前的）不动，只是不能再开垦、再盖。
 */
import type { ParcelRules } from './rules.js';

/** 中位地块的一块扩地：到 level 级能买，扩 cells 格，花 coins 金币和 items 里的材料。 */
export interface LandStep { level: number; cells: number; coins: number; items: Record<string, number> }
export interface LandRules {
  /** 开局的开垦区格数。 */
  start: number;
  /** 上限 = 核心格 × core_ratio，取整到 round_to，限在 min–max。 */
  core_ratio: number;
  round_to: number;
  min: number;
  max: number;
  /** 没有地块几何时按这么多核心格算。 */
  default_core: number;
  /** 2–8 级的扩地，按买的先后。 */
  steps: LandStep[];
}
/** 按这块地的上限算出来的一块扩地。 */
export interface LandOffer { index: number; level: number; cells: number; coins: number; items: Record<string, number> }

const ID_RE = /^[a-z0-9_-]{1,64}$/;
const int = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;

export function parseLandRules(r: ParcelRules, fail: (what: string) => never): void {
  const l = r.land;
  if (l === undefined) return;
  const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
  if (!isMap(l) || !int(l.start, 1, 8192) || !int(l.round_to, 1, 1000) || !int(l.min, l.start, 8192) || !int(l.max, l.min, 8192)
    || !int(l.default_core, 1, 8192) || typeof l.core_ratio !== 'number' || !(l.core_ratio > 0 && l.core_ratio <= 1)
    || !Array.isArray(l.steps) || l.steps.length > 32) fail('land 不对');
  let level = 1;
  for (const [i, st] of l!.steps.entries()) {
    if (!isMap(st) || !int(st.level, level, 99) || !int(st.cells, 1, 8192) || !int(st.coins, 0, 1_000_000) || !isMap(st.items))
      fail(`land.steps[${i}] 不对`);
    for (const [item, n] of Object.entries(st.items)) if (!ID_RE.test(item) || !int(n, 1, 9999)) fail(`land.steps[${i}].items.${item} 不对`);
    level = st.level;
  }
}

/** 这块地的开垦区上限（R30）：核心格 coreCount × core_ratio 取整到 round_to，限在 min–max。 */
export function landCap(l: LandRules, coreCount: number): number {
  const raw = Math.round(coreCount * l.core_ratio / l.round_to) * l.round_to;
  return Math.min(l.max, Math.max(l.min, raw));
}

/** 上限为 cap 的地块的各块扩地（R31）：格数按比例四舍五入、最后一块补齐，价钱按这块实际格数同比例。 */
export function landOffers(l: LandRules, cap: number): LandOffer[] {
  const total = l.steps.reduce((n, st) => n + st.cells, 0);
  const extra = Math.max(0, cap - l.start);
  const k = total > 0 ? extra / total : 0;
  let given = 0;
  return l.steps.map((st, index) => {
    const last = index === l.steps.length - 1;
    const cells = Math.max(0, last ? extra - given : Math.min(extra - given, Math.round(st.cells * k)));
    given += cells;
    const scale = (n: number) => Math.round(n * cells / st.cells);
    return { index, level: st.level, cells, coins: scale(st.coins),
      items: Object.fromEntries(Object.entries(st.items).map(([item, n]) => [item, scale(n)]).filter(([, n]) => (n as number) > 0)) };
  });
}

/** 存档里这块地买了几块扩地（land_steps；没有、不成形为 0）。 */
export const landStepsOf = (s: { land_steps?: unknown }): number =>
  Number.isInteger(s.land_steps) && (s.land_steps as number) > 0 && (s.land_steps as number) <= 32 ? s.land_steps as number : 0;

/** 这块地现在的开垦区格数：start 加上买过的扩地。 */
export function landArea(l: LandRules, cap: number, steps: number): number {
  return l.start + landOffers(l, cap).slice(0, steps).reduce((n, o) => n + o.cells, 0);
}

/** 下一块能买的扩地；都买完了为 null。 */
export function nextLandOffer(l: LandRules, cap: number, steps: number): LandOffer | null {
  return landOffers(l, cap)[steps] ?? null;
}

/** 这块地的核心格数：有几何按几何，没有按 default_core。 */
export const coreCountOf = (l: LandRules, geometry?: { core_count: number }): number => geometry?.core_count ?? l.default_core;
