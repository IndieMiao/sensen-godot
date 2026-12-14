/**
 * 开垦区和扩地（SEN-C-776，方案最终版 SEN-C-748 attachment-8902 第 10 节 R29–R31，所有者 SEN-Q-1201 选 A）。
 *
 * 能用的地 = 开垦区：开垦格和建筑占地都算用掉的格（最终版第 10 节“每级放下必需建筑后还剩多少格”就是这么数的），
 * 加起来不超过这块地的开垦区。没开垦的地照样能采集、清杂物。开局 start（120）格；农场 2–8 级每级在 Scott 处买一块扩地
 * （expand_land，按 steps 的先后，到级才能买，金币和木石），扩满到这块地的上限。
 * 上限按真实地块大小（R30）：核心格 × core_ratio（0.42），取整到 round_to（10）格，限在 min–max（240–600）。steps 写的是中位地块
 * （上限 300）的格数和价钱；别的大小按（上限 − start）÷（steps 格数合计）同比例放大缩小，格数四舍五入、最后一块补齐到正好扩满，
 * 金币和材料按这块实际格数同比例（每格单价各级固定，R31）。
 * 格数额度之外，SEN-C-793（R29“每块按长方形往外扩、至少 6 格深”）在地块上划出开垦区的范围（landZone，做法见
 * docs/plans/C-793.md）：一块长方形的底装下 start 个能开垦格，每买一块扩地贴一块 depth（6）格深的长方形；开垦、放建筑、挪建筑
 * 只能在范围里（farm.ts OUTSIDE_LAND）。范围由地块几何和买了几块算出来，不进存档。长方形取整，能开垦格比额度多几格，额度照旧按格数。
 * 没有地块几何（数据集已下线、没接数据集的测试和 QA 服务）时按 default_core（中位 717 格）算上限，也不划范围。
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
  /** SEN-C-793：每块扩地的长方形往外扩几格深（R29 至少 6 格）。 */
  depth: number;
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
    || !int(l.default_core, 1, 8192) || !int(l.depth, 1, 64) || typeof l.core_ratio !== 'number' || !(l.core_ratio > 0 && l.core_ratio <= 1)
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

/** SEN-C-793：开垦区的一块长方形，网格格 [x0, x1) × [y0, y1)（右、下不含）。 */
export interface LandRect { x0: number; y0: number; x1: number; y1: number }
/** 划范围要的网格：宽高、能开垦格（核心区、不在保护通道上；没清的杂物也算）、出生点。 */
export interface LandGrid { width: number; height: number; usable: (x: number, y: number) => boolean; spawn: [number, number] }

/** 四个方向，按这个先后比：+x、+y、−x、−y。 */
const SIDES = ['east', 'south', 'west', 'north'] as const;

/**
 * SEN-C-793（R29）：开垦区的范围，客户端 parcel_land.gd zone 一步不差地照算（tests/dynamic_farm/fixtures/geometry_cases.json 的
 * land 核对两边一致）。targets[0] 是底要装下的能开垦格数，后面每项是买过的一块扩地的格数（0 的跳过）。
 *   - 底：离出生点最近的能开垦格（距离平方最小，同样近的先小 y 再小 x）起一格，每次往一边加一行或一列：宽不大于高时先看
 *     左右两边，否则先看上下两边；这一对里加得多的那边（一样多先补离起点近的那边，再一样先 +x / +y），这一对加不到能开垦格而另一对加得到时换另一对；
 *     四边都出了网格就停。装下 targets[0] 个能开垦格就停。
 *   - 扩地：贴着范围里某块长方形的一边往外放一块 depth 格深、L 格长的长方形，沿那一边至少挨着一格，整块在网格里，不压范围里
 *     的长方形。先找装得下这块格数的最短 L；同样短的，挑拼上以后整个范围的外框长边最短的，再挑外框面积最小的（往缺角里补），再挑多出来的格最少的，再挑离贴着的
 *     那一边中点最近的，再按 +x、+y、−x、−y，最后挑深度方向、沿边方向坐标小的。L 最长到 3 × ⌈格数 ÷ depth⌉。
 *     这块要装的格数 = 到这一块为止 targets 的合计减去范围里已有的能开垦格（前面多出来的抵掉、装不下的补上），至少 1 格。哪一边都装不下时挑装得最多的（同样多再按上面的先后）；一格都装不下就不贴。
 */
export function landZone(grid: LandGrid, targets: number[], depth: number): LandRect[] {
  const W = grid.width, H = grid.height;
  const sum = new Int32Array((W + 1) * (H + 1));
  let anchor: [number, number] | null = null, near = Infinity;
  for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
    const on = grid.usable(x, y) ? 1 : 0;
    sum[(y + 1) * (W + 1) + x + 1] = on + sum[y * (W + 1) + x + 1] + sum[(y + 1) * (W + 1) + x] - sum[y * (W + 1) + x];
    if (on) {
      const d = (x - grid.spawn[0]) ** 2 + (y - grid.spawn[1]) ** 2;
      if (d < near) { near = d; anchor = [x, y]; }
    }
  }
  if (!anchor || !targets.length) return [];
  /** [x0, x1) × [y0, y1) 里的能开垦格，超出网格的部分不算。 */
  const count = (x0: number, y0: number, x1: number, y1: number): number => {
    x0 = Math.max(0, x0); y0 = Math.max(0, y0); x1 = Math.min(W, x1); y1 = Math.min(H, y1);
    if (x0 >= x1 || y0 >= y1) return 0;
    return sum[y1 * (W + 1) + x1] - sum[y0 * (W + 1) + x1] - sum[y1 * (W + 1) + x0] + sum[y0 * (W + 1) + x0];
  };
  const r: LandRect = { x0: anchor[0], y0: anchor[1], x1: anchor[0] + 1, y1: anchor[1] + 1 };
  let have = 1;
  /** gain：加上去多几个能开垦格；reach：这一边现在离起点几格（一样多时先补近的那边，底围着起点长）。 */
  type Grow = { gain: number; reach: number; apply: () => void };
  const [ax, ay] = anchor;
  while (have < targets[0]) {
    const east: Grow | null = r.x1 < W ? { gain: count(r.x1, r.y0, r.x1 + 1, r.y1), reach: r.x1 - 1 - ax, apply: () => { r.x1++; } } : null;
    const west: Grow | null = r.x0 > 0 ? { gain: count(r.x0 - 1, r.y0, r.x0, r.y1), reach: ax - r.x0, apply: () => { r.x0--; } } : null;
    const south: Grow | null = r.y1 < H ? { gain: count(r.x0, r.y1, r.x1, r.y1 + 1), reach: r.y1 - 1 - ay, apply: () => { r.y1++; } } : null;
    const north: Grow | null = r.y0 > 0 ? { gain: count(r.x0, r.y0 - 1, r.x1, r.y0), reach: ay - r.y0, apply: () => { r.y0--; } } : null;
    const pick = (a: Grow | null, b: Grow | null): Grow | null =>
      !a ? b : !b ? a : b.gain > a.gain || (b.gain === a.gain && b.reach < a.reach) ? b : a;
    const wide = r.x1 - r.x0 > r.y1 - r.y0;
    const first = wide ? pick(south, north) : pick(east, west);
    const second = wide ? pick(east, west) : pick(south, north);
    const choice = !first ? second : first.gain === 0 && second && second.gain > 0 ? second : first;
    if (!choice) break;
    choice.apply();
    have += choice.gain;
  }
  const rects: LandRect[] = [{ ...r }];
  let wanted = targets[0];
  for (const cells of targets.slice(1)) {
    if (cells <= 0) continue;
    // 这块要装的格：到这一块为止的格数合计减去范围里已有的能开垦格（前面多出来的抵掉，前面装不下的补上），至少 1 格。
    wanted += cells;
    const target = Math.max(1, wanted - have);
    const bx0 = Math.min(...rects.map(q => q.x0)), by0 = Math.min(...rects.map(q => q.y0));
    const bx1 = Math.max(...rects.map(q => q.x1)), by1 = Math.max(...rects.map(q => q.y1));
    type Option = { rect: LandRect; cells: number; key: number[] };
    let best = null as Option | null;
    const better = (a: Option, b: Option): boolean => {
      const ra = a.cells >= target, rb = b.cells >= target;
      if (ra !== rb) return ra;
      if (!ra && a.cells !== b.cells) return a.cells > b.cells;
      for (let k = 0; k < a.key.length; k++) if (a.key[k] !== b.key[k]) return a.key[k] < b.key[k];
      return false;
    };
    // 最长到装满时最短长度的 3 倍（再长就是一长条伸到地块别处），也不超过网格。
    const longest = Math.min(Math.max(W, H), 3 * Math.ceil(target / depth));
    for (let length = 1; length <= longest; length++) {
      for (const [side, name] of SIDES.entries()) {
        const across = name === 'east' || name === 'west';
        const along = across ? H : W;
        if (length > along) continue;
        for (const q of rects) {
          // 贴着这块长方形的这一边往外 depth 格，沿着这一边和它至少挨着一格；整块在网格里，不压范围里的长方形。
          const d0 = name === 'east' ? q.x1 : name === 'west' ? q.x0 - depth : name === 'south' ? q.y1 : q.y0 - depth;
          if (d0 < 0 || d0 + depth > (across ? W : H)) continue;
          const lo = across ? q.y0 : q.x0, hi = across ? q.y1 : q.x1;
          for (let at = Math.max(0, lo - length + 1); at <= Math.min(along - length, hi - 1); at++) {
            const rect: LandRect = across ? { x0: d0, x1: d0 + depth, y0: at, y1: at + length }
              : { x0: at, x1: at + length, y0: d0, y1: d0 + depth };
            if (rects.some(o => rect.x0 < o.x1 && o.x0 < rect.x1 && rect.y0 < o.y1 && o.y0 < rect.y1)) continue;
            const cells = count(rect.x0, rect.y0, rect.x1, rect.y1);
            const w = Math.max(bx1, rect.x1) - Math.min(bx0, rect.x0), h = Math.max(by1, rect.y1) - Math.min(by0, rect.y0);
            const option: Option = { rect, cells, key: [length, Math.max(w, h), w * h, Math.max(0, cells - target),
              Math.abs(2 * at + length - lo - hi), side, d0, at] };
            if (!best || better(option, best)) best = option;
          }
        }
      }
      if (best && best.cells >= target) break;
    }
    if (best && best.cells > 0) { rects.push(best.rect); have += best.cells; }
  }
  return rects;
}

/** 格 (x, y) 在不在范围里。 */
export const inLandZone = (zone: LandRect[], x: number, y: number): boolean =>
  zone.some(q => x >= q.x0 && x < q.x1 && y >= q.y0 && y < q.y1);

/** 这块地买了 steps 块扩地时 landZone 的 targets：开局的格数，加上买过的每一块的格数。 */
export function landTargets(l: LandRules, cap: number, steps: number): number[] {
  return [l.start, ...landOffers(l, cap).slice(0, steps).map(o => o.cells)];
}
