/**
 * 多块地的存档结构（SEN-C-752，动态农场方案最终版 SEN-C-748 第 0 节“前置 3”，所有者 SEN-Q-1201 选 A）。
 *
 * 以后每人最多同时持有 3 块地（MAX_PLOTS；第二块农场 6 级、第三块 14 级是第 6 批买地时的门槛，R32）。最终版第 10 节：
 * “金币、背包、体力、等级、委托、厨房随人走，地块只存地上的东西；回家键回第一块”。R28 规定同一块地上的同一种建筑每多一座贵 ×1.5，
 * 换一块地从原价算，所以每座建筑要记在哪块地上（plotBuildingCount）。
 *
 * 存档（parcel_claims 里玩家第一块地那一行的 farm_state）的样子：
 * - 顶层是人身上的东西：金币、背包、体力、等级、委托板、厨房、钓鱼、披萨、衣柜、水桶、收回的动物、各种领取和补发记录……
 *   也就是 ParcelFarmState 里除 PLOT_FIELDS 和 house 以外的全部字段（以后新加的字段默认跟人走）。
 * - plots 是地上的东西，每块地一项，按拿到的先后排，第一项就是第一块地（回家回它）：parcel_id 和 PLOT_FIELDS
 *   （建筑、已清障碍、开垦格、作物、采集冷却、掉落物和编号、清障掉落次数、院子格局、刷出来的东西、刷新进度、空耕地计时）。
 *   每座建筑带 parcel，记它在哪块地上（和它所在的那一项相同）。
 * - 没有 house：它只是 buildings 里那栋小屋的镜像（C-150），读出时重算。
 *
 * 命令、进入、拜访、地图微缩用的仍是一块地的扁平农场（ParcelFarmState，和以前逐字段相同，客户端拿到的也是它）：
 * 存储层（store.ts、pg_store.ts）读出时用 farmFor 按这一行的地块拼出来，写回时用 saveFor 拆回按块存。
 * 旧格式（C-752 之前，没有 plots，地上的东西都在顶层）原样就是第一块地的扁平农场：读的时候照旧，下次写入时存成新格式，
 * 地上的东西全部归第一块地，字段一个不丢。
 *
 * 只改存档结构：玩家看到的、玩到的和以前完全一样，一块地的玩家只有 plots 里一项。不做买地入口、跨地块搬动和 ×1.5 计价。
 *
 * SEN-C-779（第 6 批）：买来的第二、三块地接在 plots 后面（addPlot），放弃时整项去掉（dropPlot，第一块不能去掉）。
 * 存档里没有要读写的那块地时 farmFor / saveFor 直接报错（PlotMissing），不再回落到第一块地。拼扁平农场时把别的地块上有的
 * 建筑类型放进 other_buildings（委托板看所有地块），写回时丢掉。
 */
import { HOME_BUILDING } from './rules.js';
import { emptyFarm, homeOf, type BuildingState, type HouseState, type ParcelFarmState } from './farm.js';

/** 每人最多同时持有的地块数（最终版第 0 节第 4 条③：按同时持有算）。 */
export const MAX_PLOTS = 3;

/** 存在地块上的字段（地上的东西）；其余字段都跟人走。house 是 buildings 的镜像，不存。 */
export const PLOT_FIELDS = ['buildings', 'cleared', 'tilled', 'crops', 'gathered', 'drops', 'drop_seq', 'cleared_drops', 'yard', 'wild', 'regrow', 'idle',
  // SEN-C-776：这块地买了几块扩地、开垦区上限（land.ts）。
  'land_steps', 'land_cap',
  // SEN-C-779：买来的地（new_plots.ts）。
  'bought'] as const;
/** 拼扁平农场时临时加上的字段（别的地块上的建筑类型、SEN-C-816 别的地块上的棚里各种动物几只），写回时丢掉。 */
const DERIVED = new Set<string>(['house', 'plots', 'other_buildings', 'other_animals']);

/** 存档里没有要读写的那块地（SEN-C-779：不再回落到第一块地）。 */
export class PlotMissing extends Error {
  constructor(readonly parcelId: string) { super(`farm save has no plot ${parcelId}`); }
}
export type PlotField = typeof PLOT_FIELDS[number];

/** 存在地块上的一座建筑：parcel 是它所在地块的编号。 */
export type PlotBuilding = BuildingState & { parcel: string };
/** 一块地上的东西。 */
export type PlotState = { parcel_id: string; buildings: PlotBuilding[] } & Partial<Omit<Pick<ParcelFarmState, PlotField>, 'buildings'>>;
/** 按块存的存档：人身上的东西在顶层，地上的东西在 plots。 */
export type FarmSave = Omit<ParcelFarmState, PlotField | 'house'> & { plots: PlotState[] };

const PLOT_SET: ReadonlySet<string> = new Set<string>(PLOT_FIELDS);
const isObject = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);

/** 是不是按块存的存档（有 plots 列表）。旧格式和不成形的都不是。 */
export const isPlotSave = (raw: unknown): raw is FarmSave => isObject(raw) && Array.isArray(raw.plots);

/** 这块地在 plots 里的位置：编号对上的那一项；没有为 -1。 */
function plotIndex(save: FarmSave, parcelId: string): number {
  return save.plots.findIndex(p => isObject(p) && p.parcel_id === parcelId);
}

/** 扁平农场里的建筑：C-150 之前只有 house 的，按 farm.ts withBuildings 的读法当成 1 号小屋，位置、朝向、占地原样。 */
function flatBuildings(flat: Record<string, unknown>): BuildingState[] {
  if (Array.isArray(flat.buildings)) return flat.buildings as BuildingState[];
  return isObject(flat.house) ? [{ id: 1, type: HOME_BUILDING, ...(flat.house as unknown as HouseState) }] : [];
}

/** 把一块地的扁平农场拆成这块地上的东西；建筑带上 parcel。没出现的字段不补（读的时候按 withEconomy 的默认值）。 */
function plotOf(flat: Record<string, unknown>, parcelId: string): PlotState {
  const plot: Record<string, unknown> = { parcel_id: parcelId };
  for (const key of PLOT_FIELDS) if (key !== 'buildings' && flat[key] !== undefined) plot[key] = structuredClone(flat[key]);
  plot.buildings = flatBuildings(flat).map(b => ({ ...structuredClone(b), parcel: parcelId }));
  return plot as PlotState;
}

/** 扁平农场里跟人走的部分（去掉地上的东西和 house）。 */
function personOf(flat: Record<string, unknown>): Record<string, unknown> {
  return Object.fromEntries(Object.entries(flat).filter(([key]) => !PLOT_SET.has(key) && !DERIVED.has(key)).map(([k, v]) => [k, structuredClone(v)]));
}

/**
 * 存档按块存的样子。旧格式：地上的东西全部归第一块地 homeParcelId（C-150 之前只有 house 的，当成 1 号小屋）。
 * 已是新格式的原样返回副本。不成形的（不是对象）返回 null。不改入参。
 */
export function saveOf(raw: unknown, homeParcelId: string): FarmSave | null {
  if (!isObject(raw)) return null;
  if (isPlotSave(raw)) return structuredClone(raw);
  return { ...personOf(raw), plots: [plotOf(raw, homeParcelId)] } as unknown as FarmSave;
}

/**
 * 存档里一块地的扁平农场：人身上的东西加这块地上的东西，建筑去掉 parcel，house 按建筑重算；别的地块上有建筑的，类型记进
 * other_buildings，棚里的动物按种数进 other_animals（SEN-C-816 名额按人算）。旧格式原样返回副本（它本来就是第一块地的扁平农场）；不成形的原样返回。一块地都没有时地上是空的；
 * 有地但没有这块（SEN-C-779）抛 PlotMissing。不改入参。
 */
export function farmFor(raw: unknown, parcelId: string): ParcelFarmState {
  if (!isPlotSave(raw)) return structuredClone(raw) as ParcelFarmState;
  const i = plotIndex(raw, parcelId);
  if (i < 0 && raw.plots.length) throw new PlotMissing(parcelId);
  const plot: Record<string, unknown> = i >= 0 && isObject(raw.plots[i]) ? raw.plots[i] as unknown as Record<string, unknown> : plotOf(emptyFarm() as unknown as Record<string, unknown>, parcelId);
  const flat: Record<string, unknown> = personOf(raw as unknown as Record<string, unknown>);
  for (const key of PLOT_FIELDS) if (key !== 'buildings' && plot[key] !== undefined) flat[key] = structuredClone(plot[key]);
  const buildings = (Array.isArray(plot.buildings) ? plot.buildings : []).map(b => {
    if (!isObject(b)) return b;
    const { parcel: _parcel, ...rest } = structuredClone(b);
    return rest;
  }) as BuildingState[];
  flat.buildings = buildings;
  flat.house = homeOf(buildings.filter(isObject));
  const elsewhere = new Set<string>();
  const animals: Record<string, number> = {};
  for (const [j, other] of raw.plots.entries())
    if (j !== i && isObject(other) && Array.isArray(other.buildings))
      for (const b of other.buildings) if (isObject(b) && typeof b.type === 'string') {
        elsewhere.add(b.type);
        if (Array.isArray(b.animals) && b.animals.length) animals[b.type] = (animals[b.type] ?? 0) + b.animals.length;
      }
  if (elsewhere.size) flat.other_buildings = [...elsewhere].sort();
  if (Object.keys(animals).length) flat.other_animals = animals;
  return flat as unknown as ParcelFarmState;
}

/**
 * 把一块地的扁平农场写回存档：人身上的东西换成 flat 的，这块地上的东西换成 flat 的，别的地原样。prev 是写之前的存档
 * （旧格式、新格式或没有）；旧格式和没有的，写完只有这一块地。地块的位置和 farmFor 读的那一项相同；有地但没有这块
 * （SEN-C-779）抛 PlotMissing（新地由 addPlot 接上）。不改入参。
 */
export function saveFor(prev: unknown, parcelId: string, flat: ParcelFarmState): FarmSave {
  const before = isPlotSave(prev) ? prev : null;
  const plots = before ? structuredClone(before.plots) : [];
  const i = before ? plotIndex(before, parcelId) : -1;
  if (i < 0 && plots.length) throw new PlotMissing(parcelId);
  const plot = plotOf(flat as unknown as Record<string, unknown>, parcelId);
  if (i >= 0) plots[i] = plot;
  else plots.push(plot);
  return { ...personOf(flat as unknown as Record<string, unknown>), plots } as unknown as FarmSave;
}

/** 存档里有哪些地块，按拿到的先后（第一项是第一块地）。旧格式只有第一块地 homeParcelId。 */
export function plotIds(raw: unknown, homeParcelId: string): string[] {
  return (saveOf(raw, homeParcelId)?.plots ?? []).map(p => p.parcel_id);
}

/**
 * 某块地上某种建筑有几座（R28 按块计价要用）：只数这块地上现在盖着的，收回成蓝图的不算。存档里没有这块地为 0。
 * 旧格式的建筑全部在第一块地 homeParcelId 上。
 */
export function plotBuildingCount(raw: unknown, homeParcelId: string, parcelId: string, type: string): number {
  const plot = saveOf(raw, homeParcelId)?.plots.find(p => p.parcel_id === parcelId);
  return plot && Array.isArray(plot.buildings) ? plot.buildings.filter(b => isObject(b) && b.type === type).length : 0;
}

export type AddPlotOutcome = { ok: true; save: FarmSave } | { ok: false; code: 'PLOT_HELD' | 'PLOT_LIMIT' | 'SCHEMA' };

/**
 * 给存档加一块空地（地上什么都没有，人身上的东西不动），接在 plots 末尾；land 是这块地一开始就有的地上的字段
 * （SEN-C-779：买来的地的 bought）。已经有这块地 PLOT_HELD；已经持有 MAX_PLOTS 块 PLOT_LIMIT（第 4 块拒绝）；存档不成形 SCHEMA。
 * 买地的价钱、等级门槛和认领由买地接口（store.ts buyPlot）先核对，再调用这里。不改入参。
 */
export function addPlot(raw: unknown, homeParcelId: string, parcelId: string, land: Partial<Pick<ParcelFarmState, PlotField>> = {}): AddPlotOutcome {
  const save = saveOf(raw, homeParcelId);
  if (!save) return { ok: false, code: 'SCHEMA' };
  if (save.plots.some(p => p.parcel_id === parcelId)) return { ok: false, code: 'PLOT_HELD' };
  if (save.plots.length >= MAX_PLOTS) return { ok: false, code: 'PLOT_LIMIT' };
  save.plots.push(plotOf({ ...emptyFarm(), ...structuredClone(land) } as unknown as Record<string, unknown>, parcelId));
  return { ok: true, save };
}

/**
 * SEN-C-779：放弃一块买来的地，整项从 plots 去掉；人身上的东西换成 flat 的（flat 是这块地的扁平农场，退的钱和东西已经放进背包）。
 * 第一块地不能去掉（HOME_PLOT），存档里没有这块地 PLOT_MISSING。不改入参。
 */
export function dropPlot(prev: unknown, homeParcelId: string, parcelId: string, flat: ParcelFarmState):
  { ok: true; save: FarmSave } | { ok: false; code: 'HOME_PLOT' | 'PLOT_MISSING' | 'SCHEMA' } {
  const save = saveOf(prev, homeParcelId);
  if (!save) return { ok: false, code: 'SCHEMA' };
  const i = plotIndex(save, parcelId);
  if (i === 0) return { ok: false, code: 'HOME_PLOT' };
  if (i < 0) return { ok: false, code: 'PLOT_MISSING' };
  return { ok: true, save: { ...personOf(flat as unknown as Record<string, unknown>), plots: save.plots.filter((_, j) => j !== i) } as unknown as FarmSave };
}
