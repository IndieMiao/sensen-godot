/**
 * 资源自动刷新（C-307，0.4.8，SEN-C-215）。数值是 SEN-C-306 数值表（docs/plans/C-306.md）的默认值，所有者在 SEN-Q-468
 * 选了“按默认值执行，加草丛单独上限 10%”。都在 dynamic_farm.json 的 regrow，客户端 modules/dynamic_farm/parcel_regrow.gd
 * 照同一份规则一字不差地再算一遍（两边共用 tests/dynamic_farm/fixtures/regrow_cases.json）。
 *
 * 时段：农场日钟（energy.day：UTC−8、04:00 换日）上每 every_hours 小时一个时段，默认 8 小时，起点 04:00、12:00、20:00。
 * 时段编号 = floor((服务端时间 + (utc_offset_hours − rollover_hour) 小时) / every_hours 小时)。
 *
 * 院子格局（yard）：客户端进农场时（/mine/enter）把它报上来存进存档；C-354 起有地块几何时存的是服务端按几何自己摆的
 * （yard.ts，与客户端逐件一致），客户端报的只在没有几何来源的测试和 QA 服务上采用。内容：核心区格子、入口到出生点的
 * 保护通道（parcel_space.gd protected_path）、院子原有杂物（farm_core_obstacles.gd：位置、几格见方、挡不挡路、类别）。
 * 刷新只在有格局的存档上做；没报过格局（0.4.7 及更早的客户端）只做耕地退回。
 *
 * 一次结算（settleRegrow）把没算过的时段按顺序补上，最多补最近 catch_up 个（3 天），超出的直接跳过；第一次结算（0.4.8 上线后
 * 这份存档第一次被读写）只记下当前时段，不往回补。认领后 claim_grace_hours（72 小时）内开始的时段不冒新东西。
 * 每个时段按 C-306 §2.3 的顺序：
 *   1. 长大：stage 满 after 个时段的长成 grow（树苗 6 → 小树，小树 9 → 大树）；
 *   2. 空耕地退回：开垦过、空着没种的耕地，空满 tilled_revert_hours（72 小时）退回普通地；
 *   3. 撒种：带 seed 的（大树）每个时段 seed 的机会往 seed_radius 格内（5×5）一块空地撒一个 seed_kind（树苗）；
 *   4. 蔓延：带 spread 的（草丛）每个时段 spread 的机会往上下左右一块空地长一个同类；
 *   5. 新冒出来：可刷空地各掷一次，按 spawn 里的先后累加 chance 决定冒什么；按另一个掷数的先后放，放满就停。
 * 3–5 共用上限：这次最多新出 max_new 个；可刷空地被占满 max_share（院子原有杂物、刷出来的都算）就停；树（含院子原有的树）
 * 不超过 max(trees_min, floor(核心区格数 / trees_per_cells))；某一类写了 max_share 的（草丛 10%）不超过可刷空地的这么多。
 *
 * 可刷空地：核心区里不在保护通道上、不在建筑占地和耕地上、离建筑和耕地不到 1 格（四周 8 格）也不算。
 * 冒出来的那一格还要空着（没有没清的原有杂物、没有刷出来的东西）。edge_only 的（石头、树枝）只在离核心区边缘 edge_cells 格以内
 * （这一格周围 edge_cells 格内有不是核心区的格）。挡路的（solid：石头、树枝、小树、大树）和会长成挡路的（树苗）四周 8 格都要是
 * 核心区、不压建筑和挡路的原有杂物、不挨别的挡路或会挡路的刷新物：这样每个挡路物四周都是一圈能走的格，放下后不会把任何格子隔断。
 * 树苗长成小树时再核一遍，旁边盖了建筑就先不长。
 *
 * 掷数：hash32("<地块编号>:<时段>:<用途>:<x>,<y>") / 2^32（hash32 见 requests.ts，与客户端逐位一致）。
 * 刷出来的东西存在 wild：格 → {k 类, at 这一段从哪个时段开始}；清掉用 clear_wild（farm.ts），体力和掉落按这一类的 clear
 * （economy.clear_drops 的类别，C-290），不占 C-290 的“每类最多给几次”。
 */
import type { ParcelFarmState } from './farm.js';
import { hash32 } from './requests.js';
import type { ParcelRules } from './rules.js';

export interface RegrowKind {
  /** 每次刷新、每块符合条件的空地冒出它的机会（0–1）；不写的不会自己冒出来（小树、大树只由长大得到）。 */
  chance?: number;
  /** 只在离核心区边缘 edge_cells 格以内冒。 */
  edge_only?: boolean;
  /** 清理按 economy.clear_drops 的哪一类（weed / bush / tree / stone）；那里没配的清了不给东西、按 costs.clear_obstacle 收体力。 */
  clear: string;
  /** 挡路。 */
  solid?: boolean;
  /** 算进树的总数。 */
  tree?: boolean;
  /** 满 after 个时段长成 grow。 */
  grow?: string;
  after?: number;
  /** 每个时段往上下左右蔓延的机会。 */
  spread?: number;
  /** 每个时段往 seed_radius 格内撒一个 seed_kind 的机会。 */
  seed?: number;
  seed_radius?: number;
  seed_kind?: string;
  /** 这一类最多占可刷空地的几成（草丛 0.1，SEN-Q-468）。 */
  max_share?: number;
}
export interface RegrowRules {
  every_hours: number;
  catch_up: number;
  claim_grace_hours: number;
  max_share: number;
  max_new: number;
  edge_cells: number;
  trees_per_cells: number;
  trees_min: number;
  tilled_revert_hours: number;
  /** 新冒出来时按这个顺序累加各类的 chance。 */
  spawn: string[];
  kinds: Record<string, RegrowKind>;
}

/** 一格刷出来的东西：类和这一段（树苗、小树）从哪个时段开始。 */
export interface WildState { k: string; at: number }
/** 结算进度：at 最近结算到的时段；from 从这个时段起才冒新东西（认领后 72 小时）。 */
export interface RegrowState { at: number; from: number }
/** 一行格子：[y, x, 连续几格]。 */
export type YardRun = [number, number, number];
/** 院子原有的一件杂物：[x, y（几格见方的左下格，即杂物编号的那一格）, 几格见方, 挡路 1 / 不挡 0, 类别]。 */
export type YardProp = [number, number, number, 0 | 1, string];
export interface YardMap { v: 1; core: YardRun[]; keep: YardRun[]; props: YardProp[] }

/** 与 farm.ts 一致（这里单独写一份，免得两个模块互相引用常量）。 */
const MAX_COORD = 1024;
const MAX_CELLS = 8192;
const MAX_PROP_SIDE = 4;
/** 原有杂物里算作树的类别（farm_core_obstacles.gd 的 tree）。 */
export const PROP_TREE = 'tree';
const HOUR = 3_600_000;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
const int = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const share = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v) && v >= 0 && v <= 1;

/** 规则里 regrow 的边界；没有这一项等于不刷新、不退耕地。不合法时调用 fail。 */
export function parseRegrowRules(r: ParcelRules, fail: (what: string) => never): void {
  const g = r.regrow;
  if (g === undefined) return;
  if (!g || typeof g !== 'object' || Array.isArray(g)) fail('regrow 不对');
  if (![1, 2, 3, 4, 6, 8, 12, 24].includes(g!.every_hours)) fail('regrow.every_hours 要能整除 24');
  if (!int(g!.catch_up, 0, 1000) || !int(g!.claim_grace_hours, 0, 24 * 365) || !share(g!.max_share) || !int(g!.max_new, 0, MAX_CELLS)
    || !int(g!.edge_cells, 0, 64) || !int(g!.trees_per_cells, 1, MAX_CELLS) || !int(g!.trees_min, 0, MAX_CELLS)
    || !int(g!.tilled_revert_hours, 1, 24 * 365)) fail('regrow 数值不对');
  const kinds = g!.kinds;
  if (!kinds || typeof kinds !== 'object' || Array.isArray(kinds) || !Object.keys(kinds).length) fail('regrow.kinds 不对');
  for (const [id, k] of Object.entries(kinds)) {
    const bad = (what: string) => fail(`regrow.kinds.${id}.${what} 不对`);
    if (!isId(id) || !k || typeof k !== 'object') bad('');
    // 清理类别在 economy.clear_drops 里没配的，清了不给东西、按 energy.costs.clear_obstacle 收体力（同 C-290 不报种类）。
    if (!isId(k.clear)) bad('clear');
    for (const f of ['chance', 'spread', 'seed', 'max_share'] as const) if (k[f] !== undefined && !share(k[f])) bad(f);
    for (const f of ['edge_only', 'solid', 'tree'] as const) if (k[f] !== undefined && typeof k[f] !== 'boolean') bad(f);
    if ((k.grow === undefined) !== (k.after === undefined)) bad('grow/after');
    if (k.grow !== undefined && (!Object.hasOwn(kinds, k.grow) || k.grow === id || !int(k.after, 1, 10_000))) bad('grow');
    if ((k.seed === undefined) !== (k.seed_kind === undefined) || (k.seed === undefined) !== (k.seed_radius === undefined)) bad('seed');
    if (k.seed_kind !== undefined && (!Object.hasOwn(kinds, k.seed_kind) || !int(k.seed_radius, 1, 8))) bad('seed_kind');
  }
  if (!Array.isArray(g!.spawn) || new Set(g!.spawn).size !== g!.spawn.length
    || !g!.spawn.every(id => Object.hasOwn(kinds, id) && share(kinds[id].chance))) fail('regrow.spawn 要是写了 chance 的不重复的类');
  const total = g!.spawn.reduce((sum, id) => sum + kinds[id].chance!, 0);
  if (total > 1) fail('regrow.spawn 的 chance 加起来不能超过 1');
  // 长大的链不能绕回来（树苗 → 小树 → 大树）。
  for (const id of Object.keys(kinds)) {
    const seen = new Set<string>();
    for (let k: string | undefined = id; k !== undefined; k = kinds[k].grow) {
      if (seen.has(k)) fail(`regrow.kinds.${id} 的 grow 绕回来了`);
      seen.add(k);
    }
  }
}

/** 时段编号（农场日钟上每 every_hours 小时一个）。 */
export function periodOf(rules: ParcelRules, t: number): number {
  const d = rules.energy.day;
  return Math.floor((t + (d.utc_offset_hours - d.rollover_hour) * HOUR) / (rules.regrow!.every_hours * HOUR));
}

/** 时段 p 开始的服务端时间。 */
export function periodStart(rules: ParcelRules, p: number): number {
  const d = rules.energy.day;
  return p * rules.regrow!.every_hours * HOUR - (d.utc_offset_hours - d.rollover_hour) * HOUR;
}

const runOk = (v: unknown): v is YardRun => Array.isArray(v) && v.length === 3 && int(v[0], 0, MAX_COORD - 1) && int(v[1], 0, MAX_COORD - 1)
  && int(v[2], 1, MAX_COORD) && v[1] + v[2] <= MAX_COORD;
const propOk = (v: unknown): v is YardProp => Array.isArray(v) && v.length === 5 && int(v[0], 0, MAX_COORD - 1) && int(v[1], 0, MAX_COORD - 1)
  && int(v[2], 1, MAX_PROP_SIDE) && v[0] + v[2] <= MAX_COORD && v[1] + v[2] <= MAX_COORD && (v[3] === 0 || v[3] === 1) && isId(v[4]);
const runsOk = (v: unknown): v is YardRun[] => Array.isArray(v) && v.length <= MAX_CELLS && v.every(runOk)
  && (v as YardRun[]).reduce((n, r) => n + r[2], 0) <= MAX_CELLS;

/** 客户端报上来（或存档里）的院子格局；不成形返回 null。返回只含规定字段的新对象。 */
export function parseYard(raw: unknown): YardMap | null {
  const y = raw as YardMap | null;
  if (!y || typeof y !== 'object' || y.v !== 1 || !runsOk(y.core) || !runsOk(y.keep) || !y.core.length
    || !Array.isArray(y.props) || y.props.length > MAX_CELLS || !y.props.every(propOk)) return null;
  return { v: 1, core: y.core.map(r => [...r] as YardRun), keep: y.keep.map(r => [...r] as YardRun),
    props: y.props.map(p => [...p] as YardProp) };
}

const key = (x: number, y: number): string => `${x},${y}`;
const xyOf = (cell: string): [number, number] => cell.split(',').map(Number) as [number, number];
/** 格子按 y、再按 x 从小到大。 */
const byRow = (a: string, b: string): number => {
  const [ax, ay] = xyOf(a), [bx, by] = xyOf(b);
  return ay - by || ax - bx;
};
const AROUND: [number, number][] = [[-1, -1], [0, -1], [1, -1], [-1, 0], [1, 0], [-1, 1], [0, 1], [1, 1]];

interface Prop { anchor: string; cells: string[]; solid: boolean; role: string }
interface Yard { core: Set<string>; keep: Set<string>; band: Set<string>; props: Prop[]; coreCount: number }
/** 展开过的格局，按内容缓存（每次读档都是新对象）；最近用过的 YARD_CACHE 份。 */
const derived = new Map<string, Yard>();
const YARD_CACHE = 64;

/**
 * 格局展开成格子集合；edge_cells 格以内的一圈另算：从“旁边 8 格里有非核心区格”的核心格（距离 1）起在核心区里往 8 个方向
 * 一圈圈扩，到 edge_cells 圈为止，就是离最近的非核心区格的切比雪夫距离不超过 edge_cells 的格。
 */
export function yardOf(map: YardMap, edgeCells: number): Yard {
  const id = `${edgeCells}:${JSON.stringify(map)}`;
  const cached = derived.get(id);
  if (cached) {
    derived.delete(id);
    derived.set(id, cached);
    return cached;
  }
  const cells = (runs: YardRun[]) => {
    const out = new Set<string>();
    for (const [y, x, n] of runs) for (let i = 0; i < n; i++) out.add(key(x + i, y));
    return out;
  };
  const core = cells(map.core), keep = cells(map.keep), band = new Set<string>();
  let ring: string[] = [];
  for (const cell of core) {
    const [x, y] = xyOf(cell);
    if (AROUND.some(([dx, dy]) => !core.has(key(x + dx, y + dy)))) { band.add(cell); ring.push(cell); }
  }
  for (let d = 2; d <= edgeCells && ring.length; d++) {
    const next: string[] = [];
    for (const cell of ring) {
      const [x, y] = xyOf(cell);
      for (const [dx, dy] of AROUND) {
        const n = key(x + dx, y + dy);
        if (core.has(n) && !band.has(n)) { band.add(n); next.push(n); }
      }
    }
    ring = next;
  }
  if (edgeCells <= 0) band.clear();
  const props = map.props.map(([x, y, size, solid, role]) => {
    const own: string[] = [];
    for (let dy = 0; dy < size; dy++) for (let dx = 0; dx < size; dx++) own.push(key(x + dx, y + dy));
    return { anchor: key(x, y), cells: own, solid: solid === 1, role };
  });
  const out = { core, keep, band, props, coreCount: core.size };
  derived.set(id, out);
  if (derived.size > YARD_CACHE) derived.delete(derived.keys().next().value!);
  return out;
}

/** 一类刷新物会不会挡路，或者会长成挡路的（树苗）。 */
export function spaced(rules: RegrowRules, kind: string): boolean {
  for (let k: string | undefined = kind; k !== undefined; k = rules.kinds[k]?.grow) if (rules.kinds[k]?.solid) return true;
  return false;
}

const roll = (key: string): number => hash32(key) / 4_294_967_296;

/** 存档里的 wild / regrow / idle 读成规定的形状；不成形的条目丢掉。就地修改 s（withEconomy 之后的副本）。 */
export function regrowFieldsOf(s: ParcelFarmState): void {
  if (s.yard !== undefined) {
    const yard = parseYard(s.yard);
    if (yard) s.yard = yard; else delete s.yard;
  }
  if (s.wild !== undefined) {
    const raw = s.wild && typeof s.wild === 'object' && !Array.isArray(s.wild) ? s.wild : {};
    s.wild = Object.fromEntries(Object.entries(raw).filter(([cell, w]) => /^(0|[1-9]\d{0,3}),(0|[1-9]\d{0,3})$/.test(cell)
      && w && typeof w === 'object' && isId((w as WildState).k) && Number.isInteger((w as WildState).at))
      .map(([cell, w]) => [cell, { k: (w as WildState).k, at: (w as WildState).at }]));
  }
  if (s.regrow !== undefined) {
    const g = s.regrow as RegrowState | null;
    if (g && typeof g === 'object' && Number.isInteger(g.at) && Number.isInteger(g.from)) s.regrow = { at: g.at, from: g.from };
    else delete s.regrow;
  }
  if (s.idle !== undefined) {
    const raw = s.idle && typeof s.idle === 'object' && !Array.isArray(s.idle) ? s.idle : {};
    s.idle = Object.fromEntries(Object.entries(raw).filter(([, t]) => Number.isFinite(t)));
  }
}

/** 一格开垦后空着（开垦、收获、作物没了）从 now 起算；播种后不算。 */
export function markIdle(s: ParcelFarmState, cell: string, now: number): void {
  (s.idle ??= {})[cell] = now;
}

/**
 * 结算到 now（见文件头）。buildings 是建筑占的格（farm.ts buildingCells）。claimedAt 是认领时间，只在这份存档第一次结算时
 * 用来定“从哪个时段起冒新东西”；不知道时（客户端本地）按下一个时段起。改了存档返回 true。就地修改 s。
 */
export function settleRegrow(rules: ParcelRules, s: ParcelFarmState, now: number, parcelId: string, buildings: Set<string>,
  claimedAt?: number): boolean {
  const R = rules.regrow;
  if (!R) return false;
  let changed = tidyIdle(s, now);
  const cur = periodOf(rules, now);
  if (!s.regrow) {
    const grace = claimedAt === undefined ? cur + 1
      : Math.ceil((claimedAt + R.claim_grace_hours * HOUR + (rules.energy.day.utc_offset_hours - rules.energy.day.rollover_hour) * HOUR)
        / (R.every_hours * HOUR));
    s.regrow = { at: cur, from: Math.max(cur + 1, grace) };
    return true;
  }
  const yard = s.yard ? yardOf(s.yard, R.edge_cells) : null;
  if (yard && pruneWild(s, yard, buildings)) changed = true;
  if (cur <= s.regrow.at) return changed;
  for (let p = Math.max(s.regrow.at + 1, cur - R.catch_up + 1); p <= cur; p++) step(rules, R, s, p, parcelId, yard, buildings);
  s.regrow.at = cur;
  return true;
}

/** 空耕地的起算时间：没记过的（老存档、旧客户端开垦的）从 now 记起；不再是空耕地的去掉。 */
function tidyIdle(s: ParcelFarmState, now: number): boolean {
  let changed = false;
  const idle = s.idle ?? {};
  const tilled = new Set(s.tilled);
  for (const cell of Object.keys(idle)) if (!tilled.has(cell) || s.crops[cell]) { delete idle[cell]; changed = true; }
  for (const cell of s.tilled) if (!s.crops[cell] && idle[cell] === undefined) { idle[cell] = now; changed = true; }
  if (Object.keys(idle).length || s.idle !== undefined) s.idle = idle;
  return changed;
}

/** 刷出来的东西压在格局外、保护通道上、建筑、耕地或没清的原有杂物上的（格局换过、旧客户端放了建筑）去掉。 */
function pruneWild(s: ParcelFarmState, yard: Yard, buildings: Set<string>): boolean {
  if (!s.wild) return false;
  const props = propCells(s, yard);
  const tilled = new Set(s.tilled);
  let changed = false;
  for (const cell of Object.keys(s.wild))
    if (!yard.core.has(cell) || yard.keep.has(cell) || buildings.has(cell) || tilled.has(cell) || props.has(cell)) {
      delete s.wild[cell];
      changed = true;
    }
  return changed;
}

/**
 * C-37：存档里院子格局（yard）的原有杂物中还没清的占的格（清掉的按杂物编号那一格记在 cleared）；没报过格局的存档为空。
 * 放建筑、开垦不能压这些格（farm.ts groundRefusal）。C-354：有地块几何时 farm.ts 传服务端摆的 yard，不用存档里的。
 */
export function obstacleCells(s: ParcelFarmState, yard: YardMap | undefined = s.yard): Set<string> {
  const out = new Set<string>();
  if (!yard) return out;
  const cleared = new Set(s.cleared);
  for (const [x, y, size] of yard.props) {
    if (cleared.has(key(x, y))) continue;
    for (let dy = 0; dy < size; dy++) for (let dx = 0; dx < size; dx++) out.add(key(x + dx, y + dy));
  }
  return out;
}

/** 没清的原有杂物占的格 → 那件杂物。 */
function propCells(s: ParcelFarmState, yard: Yard): Map<string, Prop> {
  const cleared = new Set(s.cleared);
  const out = new Map<string, Prop>();
  for (const p of yard.props) if (!cleared.has(p.anchor)) for (const c of p.cells) out.set(c, p);
  return out;
}

function step(rules: ParcelRules, R: RegrowRules, s: ParcelFarmState, p: number, pid: string, yard: Yard | null, buildings: Set<string>): void {
  const wild = s.wild ?? {};
  const props = yard ? propCells(s, yard) : new Map<string, Prop>();
  /** 四周 8 格都是核心区、不压建筑和挡路的原有杂物、不挨别的挡路或会挡路的刷新物。 */
  const roomy = (cell: string): boolean => {
    const [x, y] = xyOf(cell);
    return AROUND.every(([dx, dy]) => {
      const n = key(x + dx, y + dy);
      const w = wild[n];
      return yard!.core.has(n) && !buildings.has(n) && !props.get(n)?.solid && !(w && spaced(R, w.k));
    });
  };
  // 1. 长大。
  if (yard) for (const cell of Object.keys(wild).sort(byRow)) {
    const w = wild[cell], rule = R.kinds[w.k];
    if (!rule?.grow || p - w.at < rule.after!) continue;
    if (spaced(R, rule.grow) && !roomy(cell)) continue;
    w.k = rule.grow;
    w.at = p;
  }
  // 2. 空耕地退回。
  const t = periodStart(rules, p), idle = s.idle ?? {};
  const back = s.tilled.filter(cell => !s.crops[cell] && idle[cell] !== undefined && t - idle[cell] >= R.tilled_revert_hours * HOUR);
  if (back.length) {
    const gone = new Set(back);
    s.tilled = s.tilled.filter(cell => !gone.has(cell));
    for (const cell of back) delete idle[cell];
  }
  if (!yard || p < s.regrow!.from) return;
  // 可刷空地。
  const tilled = new Set(s.tilled), near = new Set<string>();
  for (const cell of [...buildings, ...tilled]) {
    const [x, y] = xyOf(cell);
    for (const [dx, dy] of AROUND) near.add(key(x + dx, y + dy));
  }
  const elig = new Set<string>();
  for (const cell of yard.core)
    if (!yard.keep.has(cell) && !buildings.has(cell) && !tilled.has(cell) && !near.has(cell)) elig.add(cell);
  let occupied = Object.keys(wild).length;
  for (const cell of elig) if (props.has(cell)) occupied++;
  const cap = Math.floor(elig.size * R.max_share);
  const treeCap = Math.max(R.trees_min, Math.floor(yard.coreCount / R.trees_per_cells));
  const cleared = new Set(s.cleared);
  let trees = Object.values(wild).filter(w => R.kinds[w.k]?.tree).length
    + yard.props.filter(q => q.role === PROP_TREE && !cleared.has(q.anchor)).length;
  const counts: Record<string, number> = {};
  for (const w of Object.values(wild)) counts[w.k] = (counts[w.k] ?? 0) + 1;
  let added = 0;
  const room = () => occupied < cap && added < R.max_new;
  const fits = (cell: string, kind: string): boolean => {
    const k = R.kinds[kind];
    if (!elig.has(cell) || props.has(cell) || wild[cell]) return false;
    if (k.edge_only && !yard.band.has(cell)) return false;
    if (k.tree && trees >= treeCap) return false;
    if (k.max_share !== undefined && (counts[kind] ?? 0) >= Math.floor(elig.size * k.max_share)) return false;
    return !spaced(R, kind) || roomy(cell);
  };
  const place = (cell: string, kind: string) => {
    wild[cell] = { k: kind, at: p };
    occupied++;
    added++;
    counts[kind] = (counts[kind] ?? 0) + 1;
    if (R.kinds[kind].tree) trees++;
    s.wild = wild;
  };
  const tag = (what: string, cell: string) => `${pid}:${p}:${what}:${cell}`;
  // 3. 撒种。
  for (const cell of Object.keys(wild).filter(c => R.kinds[wild[c].k]?.seed !== undefined).sort(byRow)) {
    const k = R.kinds[wild[cell].k];
    if (!(roll(tag('seed', cell)) < k.seed!) || !room()) continue;
    const [x, y] = xyOf(cell), r = k.seed_radius!, cand: string[] = [];
    for (let dx = -r; dx <= r; dx++)
      for (let dy = -r; dy <= r; dy++) {
        const n = key(x + dx, y + dy);
        if ((dx || dy) && fits(n, k.seed_kind!)) cand.push(n);
      }
    if (cand.length) place(cand[hash32(tag('seedcell', cell)) % cand.length], k.seed_kind!);
  }
  // 4. 蔓延（这一步开始时就有的）。
  for (const cell of Object.keys(wild).filter(c => R.kinds[wild[c].k]?.spread !== undefined).sort(byRow)) {
    const kind = wild[cell].k, k = R.kinds[kind];
    if (!(roll(tag('spread', cell)) < k.spread!) || !room()) continue;
    const [x, y] = xyOf(cell);
    const cand = [key(x + 1, y), key(x - 1, y), key(x, y + 1), key(x, y - 1)].filter(n => fits(n, kind));
    if (cand.length) place(cand[hash32(tag('spreadcell', cell)) % cand.length], kind);
  }
  // 5. 新冒出来：先按各格的掷数定冒什么，再按另一个掷数的先后放。
  const born: [string, string, number][] = [];
  for (const cell of elig) {
    if (props.has(cell) || wild[cell]) continue;
    const r = roll(tag('spawn', cell));
    let acc = 0;
    for (const kind of R.spawn) {
      if (R.kinds[kind].edge_only && !yard.band.has(cell)) continue;
      acc += R.kinds[kind].chance!;
      if (r < acc) { born.push([cell, kind, hash32(tag('order', cell))]); break; }
    }
  }
  born.sort((a, b) => a[2] - b[2] || byRow(a[0], b[0]));
  for (const [cell, kind] of born) {
    if (!room()) break;
    if (fits(cell, kind)) place(cell, kind);
  }
}

/** 一格刷出来的东西的清理类别（economy.clear_drops 的键）；没有返回 null。 */
export function wildClearOf(rules: ParcelRules, kind: string): string | null {
  const k = rules.regrow?.kinds[kind];
  return k ? k.clear : null;
}
