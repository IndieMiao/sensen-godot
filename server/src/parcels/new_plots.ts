/**
 * 第二、三块地（SEN-C-779，方案最终版 SEN-C-748 attachment-8902 第 10 节 R31–R35，所有者 SEN-Q-1201 选 A）。
 *
 * - 买地（R32）：农场 levels[0] 级（6）能买第二块，levels[1] 级（14）能买第三块；同时最多持有 3 块（plots.ts MAX_PLOTS）。
 *   是第几块按买的时候手上有几块算（所有者 SEN-Q-1254 细则 9“再买地按当时有几块定价”）。
 * - 买下就整块开好（所有者 SEN-Q-1249 选 C）：开垦区 = 这块地的核心格 × core_ratio（0.28），取整到 round_to（10），限在 min–max
 *   （160–400，R31），买下就是这么多格，不能扩地（Scott 的扩地只扩第一块地，LOCK-16）。
 * - 价钱（R31、R32）：prices[第几块] 写的是 ref_cells（200）格那块地的金币和木石，别的大小按格数同比例，四舍五入。
 * - 特色产线（R33；所有者 SEN-Q-1233 ④：买地时玩家从三种里自选一种；产物和算法按策划清单 SEN-C-815 attachment-9378 第 3、5 节）：
 *   每天出一批 lines.<产线>.item（蟹笼螃蟹、葡萄架葡萄干、大棚番茄），这块地每天的货值 = line_value[第几块]（ref_cells 格时第二块 400 金、
 *   第三块 500 金）× 格数 ÷ ref_cells；一批 =（货值 + 这块地记着的零头）÷ 售价取整，余下不到一个的金币记作零头（bought.carry），
 *   买地时零头从半个售价起算。全部整数运算。离线也产；收货不花体力、不给经验；攒不过 line_batches 批（初值 2，SEN-Q-1299 待批）。
 * - 新地只在起步区以外、和第一块地同一座城（R34）；核心格不到 min_core（与地图 min_core_cells 同一口径）的不卖。
 * - 新地不刷杂草、耕地不退回（R34，farm.ts settleFarm）；不能盖小屋（家只在第一块地）。
 * - 放弃新地（所有者 SEN-Q-1254 选 A，细则 8、9）：每座建筑按拆掉算，退再盖回来的价的 demolish.refund（1/5），已下的产物进背包，
 *   正在产的那份没了，动物记下（再盖这一类时带回）；作物、果树不赔；地价也退 refund（1/5），再买要全价。主农场不能放弃。
 * - 地形资源点（R35）：只搭接口。resource_points 按地形写每天出什么，地块数据集里还没有地形字段（数据来源和许可待核），
 *   所以现在谁都没有资源点（resourcePointOf 返回 null）。定量和数据定了再填。
 *
 * 存档：买来的地记在这块地上的 bought（plots.ts PLOT_FIELDS，地上的东西）：第几块、格数、付了多少、产线和上次收的时间。
 * v1 上追加的可选字段，第一块地没有。
 */
import type { ParcelRules } from './rules.js';

/** 一块新地的价钱：金币和材料。 */
export interface PlotPrice { coins: number; items: Record<string, number> }
export interface NewPlotRules {
  /** 第二、三块地各要农场几级（按第几块排）。 */
  levels: number[];
  core_ratio: number;
  round_to: number;
  min: number;
  max: number;
  /** 没有地块几何时按这么多核心格算。 */
  default_core: number;
  /** 核心格少于这么多的地不卖（和地图 min_core_cells 同一口径，太小的地客户端打不开）。 */
  min_core: number;
  /** prices、line_value 写的是这么多格那块地的。 */
  ref_cells: number;
  /** 第二、三块地 ref_cells 格时的价钱（按第几块排，和 levels 一样长）。 */
  prices: PlotPrice[];
  /** 第二、三块地 ref_cells 格时特色产线每天的货值（金币，按第几块排）。 */
  line_value: number[];
  /** 产线最多攒几批（每批一天）。 */
  line_batches: number;
  /** 产线编号 → 出什么（要是 economy.sell_prices 里的东西）。 */
  lines: Record<string, { item: string }>;
  /** 放弃时地价退几成（建筑按 economy.demolish.refund）。 */
  refund: number;
  /** R35 地形资源点：地形 → 每天出什么、最多攒几天。先空着。 */
  resource_points: Record<string, { item: string; per_day: number; max_days: number }>;
}

/** 存档里一块买来的地（ParcelFarmState.bought）。 */
export interface BoughtPlot {
  /** 第几块新地：1 是第二块地，2 是第三块。 */
  nth: number;
  /** 买的服务端时间。 */
  at: number;
  /** 开垦区格数（买下就整块开好）。 */
  cells: number;
  /** 买的时候付的钱（放弃时按它退）。 */
  paid: PlotPrice;
  /** 特色产线编号和上次收（或买下）的服务端时间。 */
  line: string;
  line_at: number;
  /** 产线的零头：不到一个产物的金币，下一批补上（SEN-C-815 第 3 节）；买地时是半个售价。 */
  carry: number;
}

/** 买一块新地的报价。 */
export interface PlotOffer { nth: number; min_level: number; cells: number; price: PlotPrice; lines: Record<string, { item: string; per_day: number }> }

export const DAY_MS = 86_400_000;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const int = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const fraction = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v) && v >= 0 && v <= 1;

export function parseNewPlotRules(r: ParcelRules, fail: (what: string) => never): void {
  const p = r.new_plots as unknown;
  if (p === undefined) return;
  if (!isMap(p) || !Array.isArray(p.levels) || !p.levels.length || p.levels.length > 8 || !p.levels.every((l, i, a) => int(l, i ? a[i - 1] : 1, 99))
    || typeof p.core_ratio !== 'number' || !(p.core_ratio > 0 && p.core_ratio <= 1) || !int(p.round_to, 1, 1000) || !int(p.min, 1, 8192)
    || !int(p.max, p.min as number, 8192) || !int(p.default_core, 1, 8192) || !int(p.min_core, 0, 8192) || !int(p.ref_cells, 1, 8192)
    || !Array.isArray(p.prices) || p.prices.length !== p.levels.length || !Array.isArray(p.line_value) || p.line_value.length !== p.levels.length
    || !p.line_value.every(v => int(v, 0, 1_000_000)) || !int(p.line_batches, 1, 30) || !fraction(p.refund) || !isMap(p.lines)
    || !isMap(p.resource_points)) fail('new_plots 不对');
  const plots = p as unknown as NewPlotRules;
  for (const [i, price] of plots.prices.entries()) {
    if (!isMap(price) || !int(price.coins, 0, 10_000_000) || !isMap(price.items)) fail(`new_plots.prices[${i}] 不对`);
    for (const [item, n] of Object.entries(price.items)) if (!ID_RE.test(item) || !int(n, 1, 9999)) fail(`new_plots.prices[${i}].items.${item} 不对`);
  }
  if (!Object.keys(plots.lines).length) fail('new_plots.lines 不能为空');
  for (const [id, line] of Object.entries(plots.lines))
    if (!ID_RE.test(id) || !isMap(line) || typeof line.item !== 'string' || !Object.hasOwn(r.economy.sell_prices, line.item))
      fail(`new_plots.lines.${id} 不对（item 要能卖）`);
  for (const [terrain, point] of Object.entries(plots.resource_points))
    if (!ID_RE.test(terrain) || !isMap(point) || !ID_RE.test(String(point.item)) || !int(point.per_day, 1, 999) || !int(point.max_days, 1, 30))
      fail(`new_plots.resource_points.${terrain} 不对`);
}

/** 核心格 coreCount 的新地买下时的开垦区格数（R31）。 */
export function plotCells(p: NewPlotRules, coreCount: number): number {
  const raw = Math.round(coreCount * p.core_ratio / p.round_to) * p.round_to;
  return Math.min(p.max, Math.max(p.min, raw));
}

/** 按格数同比例（四舍五入）。 */
const scaled = (p: NewPlotRules, n: number, cells: number): number => Math.round(n * cells / p.ref_cells);

/** 这块地产线每天的货值（金币，取整）；规则里没有这一档或这条产线（改过规则）为 0。 */
export function lineValue(rules: ParcelRules, nth: number, cells: number, line: string): number {
  const p = rules.new_plots!;
  if (!(nth >= 1 && nth <= p.line_value.length) || !Object.hasOwn(p.lines, line)) return 0;
  return Math.floor(p.line_value[nth - 1] * cells / p.ref_cells);
}

/** 产线产物的售价（至少 1）。 */
const linePrice = (rules: ParcelRules, line: string): number => Math.max(1, rules.economy.sell_prices[rules.new_plots!.lines[line].item] ?? 1);

/** 界面上的“每天约几个”：货值 ÷ 售价四舍五入，整数算式 (2 × 货值 + 售价) ÷ (2 × 售价) 取整（SEN-C-815 第 3 节）。 */
export function linePerDay(rules: ParcelRules, nth: number, cells: number, line: string): number {
  const value = lineValue(rules, nth, cells, line);
  if (value <= 0) return 0;
  const price = linePrice(rules, line);
  return Math.floor((2 * value + price) / (2 * price));
}

/** 买地时这条产线的零头初值：半个售价（取整）。 */
export const lineCarryStart = (rules: ParcelRules, line: string): number => Math.floor(linePrice(rules, line) / 2);

/**
 * 已持有 held 块地（含第一块）时再买一块核心格 coreCount 的地的报价；已经到 3 块（规则里没有下一块）为 null。
 */
export function plotOffer(rules: ParcelRules, held: number, coreCount: number): PlotOffer | null {
  const p = rules.new_plots;
  if (!p || held < 1 || held > p.levels.length) return null;
  const nth = held;
  const cells = plotCells(p, coreCount);
  const base = p.prices[nth - 1];
  const items = Object.fromEntries(Object.entries(base.items).map(([item, n]) => [item, scaled(p, n, cells)]).filter(([, n]) => (n as number) > 0));
  const lines = Object.fromEntries(Object.keys(p.lines).map(id => [id, { item: p.lines[id].item, per_day: linePerDay(rules, nth, cells, id) }]));
  return { nth, min_level: p.levels[nth - 1], cells, price: { coins: scaled(p, base.coins, cells), items }, lines };
}

/** 存档里的 bought 读成形；不成形为 undefined（按第一块地读）。 */
export function boughtOf(v: unknown): BoughtPlot | undefined {
  if (!isMap(v) || !int(v.nth, 1, 8) || !Number.isFinite(v.at) || !int(v.cells, 1, 8192) || !isMap(v.paid) || !int(v.paid.coins, 0, 1e9)
    || !isMap(v.paid.items) || typeof v.line !== 'string' || !ID_RE.test(v.line) || !Number.isFinite(v.line_at)) return undefined;
  const items = Object.fromEntries(Object.entries(v.paid.items).filter(([item, n]) => ID_RE.test(item) && int(n, 1, 1e6))) as Record<string, number>;
  return { nth: v.nth, at: v.at as number, cells: v.cells, paid: { coins: v.paid.coins, items }, line: v.line, line_at: v.line_at as number,
    carry: int(v.carry, 0, 1e9) ? v.carry : 0 };
}

/** 产线到 now 攒了几批（最多 line_batches）和下一批什么时候好。规则里没有这条产线时为 0 批。 */
export function lineReady(rules: ParcelRules, b: BoughtPlot, now: number): { batches: number; next_at: number } {
  const p = rules.new_plots;
  if (!p || !Object.hasOwn(p.lines, b.line)) return { batches: 0, next_at: b.line_at + DAY_MS };
  const batches = Math.min(p.line_batches, Math.max(0, Math.floor((now - b.line_at) / DAY_MS)));
  return { batches, next_at: b.line_at + (batches + 1) * DAY_MS };
}

/**
 * 收产线：攒了几批给几批的货，进背包；每批 =（货值 + 零头）÷ 售价取整，余数记回零头。攒满了（line_batches 批）收完从现在重新算，
 * 没满的按批往后挪（不丢不到一天的零头）。就地修改 bag 和 b；返回收到的东西，没好的（或这条产线规则里没了）返回 null。
 */
export function collectLine(rules: ParcelRules, b: BoughtPlot, bag: Record<string, number>, now: number): Record<string, number> | null {
  const { batches } = lineReady(rules, b, now);
  const value = batches > 0 ? lineValue(rules, b.nth, b.cells, b.line) : 0;
  if (value <= 0) return null;
  const item = rules.new_plots!.lines[b.line].item;
  const price = linePrice(rules, b.line);
  let n = 0, carry = b.carry % price;
  for (let i = 0; i < batches; i++) {
    n += Math.floor((value + carry) / price);
    carry = (value + carry) % price;
  }
  bag[item] = (bag[item] ?? 0) + n;
  b.carry = carry;
  b.line_at = batches >= rules.new_plots!.line_batches ? now : b.line_at + batches * DAY_MS;
  return { [item]: n };
}

/** 放弃时退的地价：付的 × refund，四舍五入。 */
export function plotRefund(rules: ParcelRules, b: BoughtPlot): PlotPrice {
  const k = rules.new_plots?.refund ?? 0;
  const items = Object.fromEntries(Object.entries(b.paid.items).map(([item, n]) => [item, Math.round(n * k)]).filter(([, n]) => (n as number) > 0));
  return { coins: Math.round(b.paid.coins * k), items };
}

/** R35 这块地的地形资源点；地块数据还没有地形，现在都是 null。 */
export function resourcePointOf(rules: ParcelRules, terrain: string | undefined): NewPlotRules['resource_points'][string] | null {
  const points = rules.new_plots?.resource_points;
  return terrain !== undefined && points && Object.hasOwn(points, terrain) ? points[terrain] : null;
}
