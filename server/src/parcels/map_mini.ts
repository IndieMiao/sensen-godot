/**
 * 地图微缩模型的精简字段（C-312，SEN-C-200 报告第四节 3b/3c，所有者 SEN-C-303#3 第 3 题）：
 * GET /v1/parcels?bbox= 给每块已认领的地带一个 mini：
 *   { "tier": 1–3, "buildings": [[类型, x, y, 朝向], ...] }
 * - tier：开垦档位，按已开垦格数（存档 tilled 的个数）分 3 档，分界是 dynamic_farm.json map_mini.tier_min_tilled
 *   （到第 2、3 档至少要几格）。
 * - buildings：只列“地图显示类型”名单（map_mini.types，默认主屋、鸡舍、牛棚、羊圈）里的建筑；次要建筑（井等）、田块、作物、
 *   植被、背包、金币一概不给。x、y 是这栋建筑占地中心的格坐标（和存档 buildings 同一套格子，即农场 JSON 的格网，
 *   格 (x, y) 占 [x, x+1)×[y, y+1)，所以可能是 .5）；朝向是存档里转了几个 90°（0–3）。换到经纬度要用这块地农场 JSON 的
 *   source_transform，服务端没有数据集，不在这里换算。
 * - dataset_version：只在这块地的存档还停在别的数据集（玩家换数据集后还没进过农场，C-136）时才带，表示 x、y 是那个数据集的格子；
 *   和查询的数据集一样时不带，省字节。
 * 以后加建筑类型：在 map_mini.types 里登记，客户端有对应零件才显示。每块地最多列 max_buildings 栋，保证字段大小有上限。
 */
import type { ParcelRules } from './rules.js';

/** 同 rules.ts 的 HOME_BUILDING（rules.ts 引用本文件，这里不反向引用它的值，免得循环引用时取到未初始化的常量）。 */
const HOME_BUILDING = 'cottage';

export interface MapMiniRules {
  /** 地图上显示的建筑类型（规则 buildings 里的编号），按显示优先顺序；超出 max_buildings 时靠前的先列。 */
  types: string[];
  /** 到第 2 档、第 3 档至少要开垦几格（严格递增）；少于第一个数是第 1 档。 */
  tier_min_tilled: [number, number];
  /** 每块地最多列几栋。 */
  max_buildings: number;
}

/** 规则文件没写 map_mini 时用的默认值（与 assets/farm/data/dynamic_farm.json 里写的一致）。 */
export const DEFAULT_MAP_MINI: MapMiniRules = { types: [HOME_BUILDING, 'coop', 'barn', 'sheep_pen'], tier_min_tilled: [9, 36], max_buildings: 5 };
/** 名单和上限的边界：类型不超过 16 种、每块地不超过 16 栋，开垦分界 1–8192（存档最多 8192 格）。 */
export const MAX_MINI_TYPES = 16;
export const MAX_MINI_BUILDINGS = 16;
const MAX_TILLED = 8192;

/** 地图上的一栋：[类型, 占地中心 x, 占地中心 y, 转了几个 90°]。 */
export type MiniBuilding = [string, number, number, number];
export interface MapMini { tier: 1 | 2 | 3; buildings: MiniBuilding[]; dataset_version?: string }
/** 存储层给的原料：这块地的数据集、已开垦格数、存档里的 buildings 和旧存档的 house（C-150 之前只有 house）。 */
export interface MiniSource { dataset_version: string; tilled: number; buildings: unknown; house: unknown }

const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;

/** 校验规则里的 map_mini；没写就补默认值（只取规则里有的类型）。不合法抛错，进程不启动。 */
export function parseMapMini(r: ParcelRules & { map_mini?: unknown }, fail: (what: string) => never): void {
  if (r.map_mini === undefined) {
    r.map_mini = { ...DEFAULT_MAP_MINI, types: DEFAULT_MAP_MINI.types.filter(t => Object.hasOwn(r.buildings, t)) };
    return;
  }
  const m = r.map_mini as MapMiniRules;
  if (!m || typeof m !== 'object' || Array.isArray(m)) fail('map_mini 不对');
  if (!Array.isArray(m.types) || m.types.length > MAX_MINI_TYPES || new Set(m.types).size !== m.types.length
    || !m.types.every(t => typeof t === 'string' && Object.hasOwn(r.buildings, t))) fail('map_mini.types 要是不重复的已有建筑类型');
  const t = m.tier_min_tilled;
  if (!Array.isArray(t) || t.length !== 2 || !count(t[0], 1, MAX_TILLED) || !count(t[1], 1, MAX_TILLED) || t[1] <= t[0])
    fail('map_mini.tier_min_tilled 要是两个递增的 1–8192 整数');
  if (!count(m.max_buildings, 1, MAX_MINI_BUILDINGS)) fail(`map_mini.max_buildings 要在 1–${MAX_MINI_BUILDINGS}`);
}

export function miniTier(rules: MapMiniRules, tilled: number): 1 | 2 | 3 {
  const [two, three] = rules.tier_min_tilled;
  return tilled >= three ? 3 : tilled >= two ? 2 : 1;
}

const coord = (v: unknown): v is number => Number.isInteger(v) && (v as number) >= 0 && (v as number) < 10_000;

/**
 * 一块地的 mini。存档里不成形的建筑跳过；C-202 之前的旧牛棚（规则写了缺口、它自己没有，读档时会被拆掉退还，见
 * farm.ts retireDraftBuildings）也不列，和玩家进农场看到的一致。
 */
export function mapMini(rules: ParcelRules, src: MiniSource, queryDataset: string): MapMini {
  const mini = rules.map_mini ?? DEFAULT_MAP_MINI;
  const order = new Map(mini.types.map((t, i) => [t, i]));
  const raw: unknown[] = Array.isArray(src.buildings) ? src.buildings
    : src.house && typeof src.house === 'object' ? [{ ...src.house, type: HOME_BUILDING }] : [];
  const shown: { at: number; b: MiniBuilding }[] = [];
  for (const [i, item] of raw.entries()) {
    const b = item as { type?: unknown; x?: unknown; y?: unknown; width?: unknown; depth?: unknown; rotation?: unknown; cutouts?: unknown };
    if (!b || typeof b !== 'object' || typeof b.type !== 'string' || !order.has(b.type)) continue;
    if (!coord(b.x) || !coord(b.y) || !count(b.width, 1, 64) || !count(b.depth, 1, 64) || !count(b.rotation, 0, 3)) continue;
    const rule = rules.buildings[b.type];
    if (rule?.cutouts?.length && !(Array.isArray(b.cutouts) && b.cutouts.length)) continue;
    const [w, d] = b.rotation % 2 ? [b.depth, b.width] : [b.width, b.depth];
    shown.push({ at: order.get(b.type)! * 1000 + i, b: [b.type, b.x + w / 2, b.y + d / 2, b.rotation] });
  }
  shown.sort((a, b) => a.at - b.at);
  const out: MapMini = { tier: miniTier(mini, src.tilled), buildings: shown.slice(0, mini.max_buildings).map(s => s.b) };
  if (src.dataset_version !== queryDataset) out.dataset_version = src.dataset_version;
  return out;
}
