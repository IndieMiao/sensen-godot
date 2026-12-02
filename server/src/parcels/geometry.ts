/**
 * 服务端持有的地块几何（C-37）。以前服务端没有地块几何，核心区、外围、保护通道和地块编号都只由客户端（C-33、C-34、C-60）判断；
 * 现在服务端从自家服务器托管的地块数据集（C-48、C-49，r6/r8）读到每块地的 schema-4 农场数据，自己校验：
 *   - 认领：parcel_id 要在数据集里（数据集 manifest 有它的农场文件），地块中心点由服务端从农场数据算；
 *   - 放建筑、挪建筑：整栋在核心区内、不压保护通道和没清的院子原有杂物（Q-40）；
 *   - 开垦：只在核心区的合法空格，外围、保护通道和没清的原有杂物上拒绝（Q-39）；
 *   - 外围采集：物件所在格要是外围里能摆物件的格（外围、不在步行保留区），玩家报的位置要在地块上、离物件够近。
 *
 * 数据来源和信任链：dynamic_farm_datasets.json 给每个数据集钉死托管地址和 client-manifest.json 的 SHA-256（与客户端
 * modules/dynamic_farm/map/config.json 的 manifest_sha256 是同一个值）。服务端下载 client-manifest.json 核对它，按其中的
 * source_manifest_sha256 下载核对 manifest.json，再按 manifest 里每个农场文件的 SHA-256 核对 farms/<地块编号>.json。
 * 任何一步对不上都当作取不到（GeometryUnavailable），不会把没核对过的内容当成地块几何。
 * 取不到时（网络、托管故障）需要几何的请求回 503 GEOMETRY_UNAVAILABLE，客户端重试；不会放开校验。
 *
 * 院子原有杂物（farm_core_obstacles.gd）由客户端按种子、模型尺寸摆放，服务端没有复算（浮点和美术清单）：放建筑和开垦按
 * 存档里客户端进农场时报的院子格局（yard.props，C-307）判断，见 farm.ts。
 *
 * 格子坐标与客户端一致：网格本地格 (x, y)，即 zones 的 runs 里的 [y, x, 连续几格]，也是存档里 "x,y" 的那个网格。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { ParcelRules } from './rules.js';

export const DATASETS_FILE = 'dynamic_farm_datasets.json';
/** 与客户端 farm_data.gd 一致：网格一边最多几格、一块地最多几格、游戏里一格几米。 */
export const MAX_AXIS = 544;
export const MAX_GROUND = 8192;
export const GAME_CELL_M = 0.8;
/** 与 routes.ts 的 PARCEL_ID_RE 一致。 */
const PARCEL_ID_RE = /^p-[A-Za-z0-9_*-]{1,98}$/;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const SHA_RE = /^[0-9a-f]{64}$/;

/** 一格的标记（ParcelGeometry.cells）。 */
export const CORE = 1;
export const EXTENSION = 2;
/** 步行保留区（walk_reserve.no_solid_decor_runs）：核心区、外面一圈和入口通道，外围物件不摆在这里。 */
export const RESERVE = 4;
/** 保护通道（parcel_space.gd protected_path）：入口到出生点的最短路加宽一格、出生点周围一格，只在核心区。 */
export const PATH = 8;

export interface DatasetSource { base_url: string; client_manifest_sha256: string }
export interface ParcelDatasets {
  /** 有几何来源的数据集：认领和需要几何的命令都按它校验。 */
  sources: Map<string, DatasetSource>;
  /** 已经下线、没有几何来源的旧数据集（r4）：不再接受新认领；还停在它上面的旧存档照旧，不做几何校验。 */
  legacy: Set<string>;
}

/** 不合法就抛错（启动时发现）。规则里登记的每个数据集必须要么有来源，要么列为 legacy，免得新数据集悄悄不校验。 */
export function parseParcelDatasets(raw: unknown, rules: ParcelRules): ParcelDatasets {
  const fail = (what: string): never => { throw new Error(`${DATASETS_FILE}: ${what}`); };
  const r = raw as { version?: unknown; datasets?: unknown; legacy?: unknown } | null;
  if (!r || typeof r !== 'object' || r.version !== 1) fail('version 必须为 1');
  if (!r!.datasets || typeof r!.datasets !== 'object' || Array.isArray(r!.datasets)) fail('datasets 必须是对象');
  if (!Array.isArray(r!.legacy) || !r!.legacy.every(d => typeof d === 'string' && ID_RE.test(d))) fail('legacy 必须是数据集编号的数组');
  const sources = new Map<string, DatasetSource>();
  for (const [id, s] of Object.entries(r!.datasets as Record<string, Record<string, unknown>>)) {
    if (!ID_RE.test(id) || !s || typeof s !== 'object') fail(`datasets.${id} 不对`);
    const base = s.base_url, sha = s.client_manifest_sha256;
    if (typeof base !== 'string' || !/^https:\/\/[^\s?#]+\/$/.test(base) || base.length > 512) fail(`datasets.${id}.base_url 要是以 / 结尾的 https 地址`);
    if (typeof sha !== 'string' || !SHA_RE.test(sha)) fail(`datasets.${id}.client_manifest_sha256 不对`);
    sources.set(id, { base_url: base as string, client_manifest_sha256: sha as string });
  }
  const legacy = new Set(r!.legacy as string[]);
  for (const d of legacy) if (sources.has(d)) fail(`${d} 不能既有来源又是 legacy`);
  const known = new Set(rules.communities.flatMap(c => c.datasets));
  for (const d of [...sources.keys(), ...legacy]) if (!known.has(d)) fail(`${d} 不在 dynamic_farm.json 的 communities 里`);
  for (const d of known) if (!sources.has(d) && !legacy.has(d)) fail(`${d} 既没有来源也没有列为 legacy`);
  return { sources, legacy };
}

export function loadParcelDatasets(contentDir: string, rules: ParcelRules): ParcelDatasets {
  return parseParcelDatasets(JSON.parse(readFileSync(path.join(contentDir, DATASETS_FILE), 'utf8')), rules);
}

/** 一块地的几何，从核对过的 schema-4 农场数据解出来。 */
export interface ParcelGeometry {
  dataset_version: string;
  /** 地块编号（block_id，p-...），即认领里的 parcel_id。 */
  parcel_id: string;
  width: number;
  height: number;
  /** 每格的标记（CORE / EXTENSION / RESERVE / PATH），下标 y * width + x。 */
  cells: Uint8Array;
  spawn: [number, number];
  entry: [number, number];
  core_count: number;
  /** 地块中心点（全部格子的重心，WGS84）：认领存它，按区域查询用。 */
  center: { lng: number; lat: number };
}

const isNum = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
const isInt = (v: unknown): v is number => Number.isInteger(v);

/** 格子 "x,y" 的标记；不在网格上为 0。 */
export function flagsAt(g: ParcelGeometry, x: number, y: number): number {
  return x >= 0 && y >= 0 && x < g.width && y < g.height ? g.cells[y * g.width + x] : 0;
}
export function cellFlags(g: ParcelGeometry, cell: string): number {
  const [x, y] = cell.split(',').map(Number);
  return isInt(x) && isInt(y) ? flagsAt(g, x, y) : 0;
}
/** 外围里能摆物件的格：外围、不在步行保留区（farm_walk.gd try_box）。 */
export const outerPool = (flags: number): boolean => (flags & EXTENSION) !== 0 && (flags & RESERVE) === 0;

/**
 * 解出并核对一块地的 schema-4 农场数据（检查与客户端 farm_data.gd decode 的几何部分一致）；不合法返回 null。
 * dataset、parcelId 是要的那一块：文件里写的对不上也算不合法。
 */
export function decodeFarmGeometry(raw: unknown, dataset: string, parcelId: string): ParcelGeometry | null {
  const d = raw as Record<string, any> | null;
  if (!d || typeof d !== 'object' || d.schema !== 4 || d.dataset_version !== dataset || d.block_id !== parcelId
    || d.selection_unit !== 'parcel' || `p-${d.parcel_id}` !== parcelId) return null;
  if (!isNum(d.game_cell_m) || Math.abs(d.game_cell_m - GAME_CELL_M) > 1e-6 || !isNum(d.source_cell_m) || d.source_cell_m <= 0) return null;
  const t = d.source_transform;
  if (!t || typeof t !== 'object' || !isNum(t.rotation_deg) || !Array.isArray(t.origin_m) || t.origin_m.length !== 2
    || !t.origin_m.every(isNum)) return null;
  const grid = d.grid;
  if (!grid || !isInt(grid.width) || !isInt(grid.height) || grid.width < 1 || grid.height < 1 || grid.width > MAX_AXIS || grid.height > MAX_AXIS) return null;
  const width = grid.width as number, height = grid.height as number;
  const cells = new Uint8Array(width * height);
  let ground = 0, core = 0, sumX = 0, sumY = 0;
  for (const [zone, flag] of [['core', CORE], ['extension', EXTENSION]] as const) {
    const runs = d.zones?.[zone]?.runs;
    if (!Array.isArray(runs) || !runs.length || runs.length > MAX_GROUND) return null;
    let lastY = -1, lastEnd = -1;
    for (const run of runs) {
      if (!Array.isArray(run) || run.length !== 4 || !run.every(isInt)) return null;
      const [y, x, n, surface] = run as number[];
      if (y < 0 || y >= height || x < 0 || x >= width || n < 1 || n > width - x || surface < 0 || surface > 2) return null;
      if (y < lastY || (y === lastY && x < lastEnd)) return null;
      if (ground + n > MAX_GROUND) return null;
      for (let i = 0; i < n; i++) {
        const at = y * width + x + i;
        if (cells[at]) return null;
        cells[at] = flag;
        sumX += x + i + 0.5;
        sumY += y + 0.5;
      }
      ground += n;
      if (flag === CORE) core += n;
      lastY = y;
      lastEnd = x + n;
    }
  }
  const reserve = d.walk_reserve;
  if (!reserve || !Array.isArray(reserve.no_solid_decor_runs) || reserve.no_solid_decor_runs.length > MAX_GROUND) return null;
  for (const run of reserve.no_solid_decor_runs) {
    if (!Array.isArray(run) || run.length !== 3 || !run.every(isInt)) return null;
    const [y, x, n] = run as number[];
    if (y < 0 || y >= height || x < 0 || x >= width || n < 1 || n > width - x) return null;
    for (let i = 0; i < n; i++) {
      const at = y * width + x + i;
      if (!cells[at]) return null;
      cells[at] |= RESERVE;
    }
  }
  const anchor = (v: unknown): [number, number] | null =>
    Array.isArray(v) && v.length === 2 && isInt(v[0]) && isInt(v[1]) ? [v[0], v[1]] : null;
  const spawn = anchor(reserve.spawn_cell), entry = anchor(reserve.entry_cell);
  if (!spawn || !entry) return null;
  const sf = flagsAt({ width, height, cells } as ParcelGeometry, spawn[0], spawn[1]);
  const ef = flagsAt({ width, height, cells } as ParcelGeometry, entry[0], entry[1]);
  if (!(sf & CORE) || !(sf & RESERVE) || !(ef & EXTENSION) || !(ef & RESERVE)) return null;
  const g: ParcelGeometry = { dataset_version: dataset, parcel_id: parcelId, width, height, cells, spawn, entry, core_count: core,
    center: gridToLngLat([sumX / ground, sumY / ground], t.origin_m as [number, number], t.rotation_deg as number, d.source_cell_m as number) };
  markProtectedPath(g);
  return g;
}

const NEIGHBORS: [number, number][] = [[-1, 0], [1, 0], [0, -1], [0, 1]];
/** 与 parcel_space.gd 的 PATH_HALF_WIDTH、SPAWN_CLEARANCE 一致。 */
const PATH_HALF_WIDTH = 1;
const SPAWN_CLEARANCE = 1;

/**
 * 保护通道（照 parcel_space.gd protected_path 一字不差）：从入口按 左、右、上、下 的顺序在地块格子上广度优先找到出生点，
 * 沿找到的那条路往回，每格周围 PATH_HALF_WIDTH 格内的核心格，加上出生点周围 SPAWN_CLEARANCE 格内的核心格。
 * 找的顺序决定走哪一条最短路，所以顺序不能改。
 */
function markProtectedPath(g: ParcelGeometry): void {
  const { width } = g;
  const idx = (x: number, y: number) => y * width + x;
  const start = idx(g.entry[0], g.entry[1]), goal = idx(g.spawn[0], g.spawn[1]);
  const previous = new Int32Array(g.cells.length).fill(-1);
  previous[start] = start;
  const queue = [start];
  for (let i = 0; i < queue.length && previous[goal] < 0; i++) {
    const at = queue[i], x = at % width, y = (at - x) / width;
    for (const [dx, dy] of NEIGHBORS) {
      const nx = x + dx, ny = y + dy;
      if (!flagsAt(g, nx, ny)) continue;
      const next = idx(nx, ny);
      if (previous[next] >= 0) continue;
      previous[next] = at;
      queue.push(next);
    }
  }
  const mark = (at: number, radius: number) => {
    const x = at % width, y = (at - x) / width;
    for (let dy = -radius; dy <= radius; dy++)
      for (let dx = -radius; dx <= radius; dx++)
        if (flagsAt(g, x + dx, y + dy) & CORE) g.cells[idx(x + dx, y + dy)] |= PATH;
  };
  if (previous[goal] >= 0) {
    for (let at = goal; at !== start; at = previous[at]) mark(at, PATH_HALF_WIDTH);
    mark(start, PATH_HALF_WIDTH);
  }
  mark(goal, SPAWN_CLEARANCE);
}

// ---- UTM 10N（EPSG:32610）→ WGS84：Krüger 级数（Karney 2011，六阶），与生成器 tools/dynamic_farm_gen/src/geo.ts 的正算互逆。
const A = 6378137;
const F = 1 / 298.257223563;
const K0 = 0.9996;
const LON0 = -123;
const FALSE_EASTING = 500000;
const N = F / (2 - F);
const N2 = N * N, N3 = N2 * N, N4 = N3 * N, N5 = N4 * N, N6 = N5 * N;
const A_HAT = (A / (1 + N)) * (1 + N2 / 4 + N4 / 64 + N6 / 256);
const BETA = [
  N / 2 - (2 * N2) / 3 + (37 * N3) / 96 - N4 / 360 - (81 * N5) / 512 + (96199 * N6) / 604800,
  N2 / 48 + N3 / 15 - (437 * N4) / 1440 + (46 * N5) / 105 - (1118711 * N6) / 3870720,
  (17 * N3) / 480 - (37 * N4) / 840 - (209 * N5) / 4480 + (5569 * N6) / 90720,
  (4397 * N4) / 161280 - (11 * N5) / 504 - (830251 * N6) / 7257600,
  (4583 * N5) / 161280 - (108847 * N6) / 3991680,
  (20648693 * N6) / 638668800,
];
const E = Math.sqrt(F * (2 - F));

/** UTM 10N 东坐标、北坐标（米）→ [经度, 纬度]（度）。 */
export function fromUtm(easting: number, northing: number): [number, number] {
  const xi = northing / (K0 * A_HAT), eta = (easting - FALSE_EASTING) / (K0 * A_HAT);
  let xiP = xi, etaP = eta;
  for (let j = 1; j <= 6; j++) {
    xiP -= BETA[j - 1] * Math.sin(2 * j * xi) * Math.cosh(2 * j * eta);
    etaP -= BETA[j - 1] * Math.cos(2 * j * xi) * Math.sinh(2 * j * eta);
  }
  const tauP = Math.sin(xiP) / Math.hypot(Math.sinh(etaP), Math.cos(xiP));
  const lambda = Math.atan2(Math.sinh(etaP), Math.cos(xiP));
  // 由 τ′ 解 τ（牛顿法，几步就到机器精度）。
  let tau = tauP;
  for (let i = 0; i < 8; i++) {
    const s1 = Math.sqrt(1 + tau * tau);
    const sigma = Math.sinh(E * Math.atanh((E * tau) / s1));
    const tp = tau * Math.sqrt(1 + sigma * sigma) - sigma * s1;
    const dtau = ((tauP - tp) / Math.sqrt(1 + tp * tp)) * ((1 + (1 - E * E) * tau * tau) / ((1 - E * E) * s1));
    tau += dtau;
    if (Math.abs(dtau) < 1e-14) break;
  }
  return [LON0 + (lambda * 180) / Math.PI, (Math.atan(tau) * 180) / Math.PI];
}

/** 网格坐标（格，可带小数）→ 经纬度：先乘格子边长，按 rotation_deg 转回去（生成器的 unrotate），再加网格原点的 UTM 坐标。 */
export function gridToLngLat(at: [number, number], originM: [number, number], rotationDeg: number, cellM: number): { lng: number; lat: number } {
  const u = at[0] * cellM, v = at[1] * cellM;
  const t = (-rotationDeg * Math.PI) / 180;
  const c = Math.cos(t), s = Math.sin(t);
  const [lng, lat] = fromUtm(originM[0] + u * c + v * s, originM[1] - u * s + v * c);
  const q = (n: number) => Math.round(n * 1e7) / 1e7;
  return { lng: q(lng), lat: q(lat) };
}

/** 取不到可信的地块几何（网络、托管故障或内容核对不上）。 */
export class GeometryUnavailable extends Error {}

export type Fetcher = (url: string) => Promise<Uint8Array>;
/** 默认下载：60 秒超时（manifest.json 约 15 MB，压缩后约 6 MB），非 2xx 算失败。 */
export const httpFetcher: Fetcher = async (url) => {
  const res = await fetch(url, { signal: AbortSignal.timeout(60_000) });
  if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
  return new Uint8Array(await res.arrayBuffer());
};

const sha256 = (bytes: Uint8Array): string => createHash('sha256').update(bytes).digest('hex');

export interface GeometrySourceOptions {
  fetch?: Fetcher;
  /** 缓存几块地的几何（默认 2048 块，一块几到几十 KB）。 */
  cacheSize?: number;
  /** manifest 取不到后多久才再试（毫秒，默认 30 秒），免得每个请求都去拉 15 MB。 */
  retryMs?: number;
  now?: () => number;
  log?: (msg: string) => void;
}

/**
 * 地块几何的来源：按数据集懒加载并核对 manifest（每个数据集只留农场文件的编号和 SHA-256），按地块下载、核对、解出几何并缓存。
 * 同一块地并发要几次只下载一次。
 */
export class ParcelGeometrySource {
  private readonly fetcher: Fetcher;
  private readonly cacheSize: number;
  private readonly retryMs: number;
  private readonly now: () => number;
  private readonly log: (msg: string) => void;
  private readonly manifests = new Map<string, Promise<Map<string, string>>>();
  private readonly manifestFailedAt = new Map<string, number>();
  private readonly cache = new Map<string, ParcelGeometry>();
  private readonly pending = new Map<string, Promise<ParcelGeometry | null>>();

  constructor(readonly datasets: ParcelDatasets, opts: GeometrySourceOptions = {}) {
    this.fetcher = opts.fetch ?? httpFetcher;
    this.cacheSize = opts.cacheSize ?? 2048;
    this.retryMs = opts.retryMs ?? 30_000;
    this.now = opts.now ?? Date.now;
    this.log = opts.log ?? (msg => console.warn(msg));
  }

  /** 这个数据集有几何来源。 */
  covers(dataset: string): boolean { return this.datasets.sources.has(dataset); }
  /** 已下线的旧数据集（不接受新认领）。 */
  retired(dataset: string): boolean { return this.datasets.legacy.has(dataset); }

  /**
   * 启动时预取各数据集的 manifest（失败只记日志，用到时再取）。一个接一个取，新的数据集先：解析 15 MB 的 manifest 时内存会
   * 临时涨一两百 MB，不要几个同时涨；常驻的只是农场编号和 SHA-256（r6 加 r8 约 45 MB）。
   */
  warm(): void {
    void [...this.datasets.sources.keys()].reverse()
      .reduce((chain, d) => chain.then(() => this.manifest(d).then(() => {}, () => {})), Promise.resolve());
  }

  /**
   * 一块地的几何；数据集里没有这块地返回 null。数据集没有来源、或取不到可信内容时抛 GeometryUnavailable。
   */
  async parcel(dataset: string, parcelId: string): Promise<ParcelGeometry | null> {
    if (!this.covers(dataset)) throw new GeometryUnavailable(`${dataset} has no geometry source`);
    if (!PARCEL_ID_RE.test(parcelId)) return null;
    const key = `${dataset}|${parcelId}`;
    const hit = this.cache.get(key);
    if (hit) {
      this.cache.delete(key);
      this.cache.set(key, hit);
      return hit;
    }
    const inflight = this.pending.get(key);
    if (inflight) return inflight;
    const job = this.load(dataset, parcelId).finally(() => this.pending.delete(key));
    this.pending.set(key, job);
    return job;
  }

  private async load(dataset: string, parcelId: string): Promise<ParcelGeometry | null> {
    const files = await this.manifest(dataset);
    const sha = files.get(parcelId);
    if (sha === undefined) return null;
    const src = this.datasets.sources.get(dataset)!;
    let bytes: Uint8Array;
    try {
      bytes = await this.fetcher(`${src.base_url}farms/${encodeURIComponent(parcelId)}.json`);
    } catch (e) {
      throw new GeometryUnavailable(`${dataset} ${parcelId}: ${(e as Error).message}`);
    }
    if (sha256(bytes) !== sha) throw new GeometryUnavailable(`${dataset} ${parcelId}: farm file does not match the manifest`);
    let raw: unknown;
    try { raw = JSON.parse(Buffer.from(bytes).toString('utf8')); } catch { raw = null; }
    const g = decodeFarmGeometry(raw, dataset, parcelId);
    if (!g) throw new GeometryUnavailable(`${dataset} ${parcelId}: farm file is not a valid schema-4 farm`);
    this.cache.set(`${dataset}|${parcelId}`, g);
    if (this.cache.size > this.cacheSize) this.cache.delete(this.cache.keys().next().value!);
    return g;
  }

  /** 数据集的农场文件清单：地块编号 → SHA-256。核对不上或取不到时 retryMs 内不再试。 */
  private manifest(dataset: string): Promise<Map<string, string>> {
    const have = this.manifests.get(dataset);
    if (have) return have;
    const failed = this.manifestFailedAt.get(dataset);
    if (failed !== undefined && this.now() - failed < this.retryMs)
      return Promise.reject(new GeometryUnavailable(`${dataset}: manifest unavailable, retry later`));
    const job = this.fetchManifest(dataset).catch((e: Error) => {
      this.manifests.delete(dataset);
      this.manifestFailedAt.set(dataset, this.now());
      this.log(`parcel geometry: ${dataset} manifest failed: ${e.message}`);
      throw e instanceof GeometryUnavailable ? e : new GeometryUnavailable(`${dataset}: ${e.message}`);
    });
    this.manifests.set(dataset, job);
    return job;
  }

  private async fetchManifest(dataset: string): Promise<Map<string, string>> {
    const src = this.datasets.sources.get(dataset)!;
    const client = await this.fetcher(`${src.base_url}client-manifest.json`);
    if (sha256(client) !== src.client_manifest_sha256) throw new GeometryUnavailable(`${dataset}: client-manifest.json does not match the pinned SHA-256`);
    const c = JSON.parse(Buffer.from(client).toString('utf8')) as { dataset_version?: unknown; source_manifest_sha256?: unknown };
    if (c.dataset_version !== dataset || typeof c.source_manifest_sha256 !== 'string' || !SHA_RE.test(c.source_manifest_sha256))
      throw new GeometryUnavailable(`${dataset}: client-manifest.json names another dataset or no manifest`);
    const full = await this.fetcher(`${src.base_url}manifest.json`);
    if (sha256(full) !== c.source_manifest_sha256) throw new GeometryUnavailable(`${dataset}: manifest.json does not match client-manifest.json`);
    const m = JSON.parse(Buffer.from(full).toString('utf8')) as { dataset_version?: unknown; files?: Record<string, unknown> };
    if (m.dataset_version !== dataset || !m.files || typeof m.files !== 'object') throw new GeometryUnavailable(`${dataset}: manifest.json is not this dataset's`);
    const out = new Map<string, string>();
    for (const [file, sha] of Object.entries(m.files)) {
      const hit = /^farms\/(p-[A-Za-z0-9_*-]{1,98})\.json$/.exec(file);
      if (hit && typeof sha === 'string' && SHA_RE.test(sha)) out.set(hit[1], sha);
    }
    if (!out.size) throw new GeometryUnavailable(`${dataset}: manifest.json lists no farms`);
    this.manifestFailedAt.delete(dataset);
    this.log(`parcel geometry: ${dataset} manifest ready, ${out.size} farms`);
    return out;
  }
}
