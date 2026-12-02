/**
 * 院子原有杂物由服务端自己摆（C-354）。以前（C-307、C-37）院子格局由客户端进农场时报上来（/mine/enter 的 yard），
 * 服务端照存照用：改过的客户端报一个空格局，就能在杂物上盖房、开垦，清杂物时也报什么格、什么种类都行。
 * 现在服务端从地块几何（geometry.ts）照客户端 modules/dynamic_farm/farm_core_obstacles.gd 的 plan 一步不差地再摆一遍：
 *   - 种子：sha256("<地块编号>|<core_obstacles.version>") 的前 8 位十六进制，xorshift32（farm_scenery.gd FixedRandom）；
 *   - 候选：核心区格子按 (y, x) 排，去掉出生点、入口周围一格（切比雪夫距离 ≤ 1）；
 *   - 数量：round(核心区格数 × coverage)，按 weed、stone、bush、tree 的 share 分，最后一类拿余数；
 *   - 顺序：tree、weed、stone、bush，每件用部分 Fisher–Yates 抽候选格、抽模型，抽到不能放的停到后面；
 *   - 树占 size×size 一块（从抽到的格往 +x、+y），连同周围一圈记为 taken，后面的杂物不再用；
 *     树冠（模型外框按四分之一转、scale 缩放）不出那一圈；
 *   - 挡路的（模型 collision_proxy.solid）四周一圈都要是空地，放下后空地仍连成一片。
 * 每次抽格、抽模型、定朝向和大小用掉的随机数与客户端一样多（_fit_cell 两次 unit；_fit_block 一次 next、一次 unit，
 * 块不成立时不用），所以后面每一件都摆在同一格。
 *
 * 客户端摆的时候外围树丛已经占了一些格（farm_walk.gd reserved，杂物把它们当作不是空地）。服务端不复算外围（大量任意角度的
 * 浮点外框），结果仍逐件相同，因为杂物的判断碰不到这些格（C-354#36 的疑问，layOutYard 的 reserved 参数和 yard.test.ts 核对）：
 *   1. 树丛只占外围里不在步行保留区的格（farm_walk.gd try_box 拒 data.protected），farm_data.gd 保证核心区周围两格内的地块格
 *      都在保留区；杂物只摆核心区，它的那一圈（_ring）离核心区一格，所以一圈里的“是不是空地”两边相同。
 *   2. 全地块连通（graph.joined，第一件挡路杂物时算一次）：树丛只在地块连通时才放挡路的，放了也保持连通（try_box 先查
 *      connected），所以“去掉树丛格后连通”等于“地块连通”。
 *   3. 之后每件挡路杂物只查它四邻能否互相走到：它那一圈都是空地，一圈本身就连成一个环，四邻沿着环就能走到，答案总是“能”，
 *      和外面哪些格被树丛占了无关；出生点不会被挡（候选去掉了出生点周围一格），所以不会走到整块重算（_floods_all）那一支。
 * 树冠的浮点判断：pine_03 外框半宽 1.048 米 × scale ≤ 1.0，界限 1.6 米，差得远。
 * 客户端与服务端逐件一致由 tests/dynamic_farm/fixtures/geometry_cases.json 的 yard 核对（server/tools/gen_geometry_cases.ts
 * 写表、test_server_geometry.gd 比客户端）。
 *
 * 配方和模型尺寸在 assets/farm/data/dynamic_farm_yard.json（客户端 499-art-recipe.json、499-art-inventory.json 的副本，
 * server/test/parcels/yard.test.ts 核对一致）。结果是存档里 yard 的格式（regrow.ts YardMap）：核心区、保护通道、杂物
 * [x, y（左下格，杂物编号的那一格）, 几格见方, 挡路 1 / 不挡 0, 类别]，与客户端 parcel_regrow.gd map_of 逐字节相同。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { CORE, flagsAt, GAME_CELL_M, PATH, type ParcelGeometry } from './geometry.js';
import type { YardMap, YardProp, YardRun } from './regrow.js';

export const YARD_FILE = 'dynamic_farm_yard.json';
/** 分数量的顺序（最后一类拿余数）和摆的顺序（树最占地方，先摆），同 farm_core_obstacles.gd ROLES、ORDER。 */
export const ROLES = ['weed', 'stone', 'bush', 'tree'] as const;
const ORDER = ['tree', 'weed', 'stone', 'bush'] as const;

export interface YardRole { share?: number; ids: string[]; cells?: number; scale?: [number, number] }
export interface YardRecipe {
  version: string;
  coverage: number;
  roles: Record<(typeof ROLES)[number], YardRole>;
  /** 模型编号 → Godot 坐标的外框（米）和挡不挡路。 */
  assets: Record<string, { bounds: [[number, number, number], [number, number, number]]; solid: boolean }>;
}

const isNum = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
const vec3 = (v: unknown): v is [number, number, number] => Array.isArray(v) && v.length === 3 && v.every(isNum);

/** 不合法就抛错（启动时发现）。 */
export function parseYardRecipe(raw: unknown): YardRecipe {
  const fail = (what: string): never => { throw new Error(`${YARD_FILE}: ${what}`); };
  const r = raw as { version?: unknown; core_obstacles?: any; assets?: any } | null;
  if (!r || typeof r !== 'object' || r.version !== 1) fail('version 必须为 1');
  const c = r!.core_obstacles;
  if (!c || typeof c !== 'object' || typeof c.version !== 'string' || !c.version || !isNum(c.coverage) || c.coverage < 0 || c.coverage > 1)
    fail('core_obstacles 不对');
  const assets: YardRecipe['assets'] = {};
  const roles = {} as YardRecipe['roles'];
  for (const role of ROLES) {
    const s = c.roles?.[role];
    if (!s || typeof s !== 'object' || !Array.isArray(s.ids) || !s.ids.length || !s.ids.every((id: unknown) => typeof id === 'string'))
      fail(`core_obstacles.roles.${role} 不对`);
    if (role !== ROLES[ROLES.length - 1] && (!isNum(s.share) || s.share < 0 || s.share > 1)) fail(`core_obstacles.roles.${role}.share 不对`);
    const cells = s.cells ?? 1;
    if (!Number.isInteger(cells) || cells < 1 || cells > 4) fail(`core_obstacles.roles.${role}.cells 不对`);
    if (cells > 1 && !(Array.isArray(s.scale) && s.scale.length === 2 && s.scale.every(isNum))) fail(`core_obstacles.roles.${role}.scale 不对`);
    roles[role] = { ...(s.share !== undefined ? { share: s.share } : {}), ids: [...s.ids], cells, ...(cells > 1 ? { scale: [s.scale[0], s.scale[1]] } : {}) };
    for (const id of s.ids as string[]) {
      const a = r!.assets?.[id];
      if (!a || !Array.isArray(a.bounds_godot_m) || a.bounds_godot_m.length !== 2 || !a.bounds_godot_m.every(vec3) || typeof a.solid !== 'boolean')
        fail(`assets.${id} 不对`);
      assets[id] = { bounds: [[...a.bounds_godot_m[0]], [...a.bounds_godot_m[1]]] as YardRecipe['assets'][string]['bounds'], solid: a.solid };
    }
  }
  return { version: c.version, coverage: c.coverage, roles, assets };
}

export function loadYardRecipe(contentDir: string): YardRecipe {
  return parseYardRecipe(JSON.parse(readFileSync(path.join(contentDir, YARD_FILE), 'utf8')));
}

/** farm_scenery.gd FixedRandom：xorshift32，种子取十六进制串前 8 位，0 换成 0x6d2b79f5。 */
export class FixedRandom {
  private value: number;
  constructor(seedHex: string) {
    this.value = Number.parseInt(seedHex.slice(0, 8), 16) >>> 0;
    if (this.value === 0) this.value = 0x6d2b79f5;
  }
  next(): number {
    let v = this.value;
    v = (v ^ (v << 13)) >>> 0;
    v = (v ^ (v >>> 17)) >>> 0;
    v = (v ^ (v << 5)) >>> 0;
    this.value = v;
    return v;
  }
  unit(): number { return this.next() / 4294967296; }
}

const NEIGHBORS: [number, number][] = [[-1, 0], [1, 0], [0, -1], [0, 1]];

/** 按地块几何摆院子原有杂物，返回存档里 yard 的格式（见文件头）。同一块几何只算一次。 */
export function planYard(g: ParcelGeometry, recipe: YardRecipe): YardMap {
  const cached = planned.get(g);
  if (cached?.recipe === recipe) return cached.yard;
  const yard = layOutYard(g, recipe);
  planned.set(g, { recipe, yard });
  return yard;
}
const planned = new WeakMap<ParcelGeometry, { recipe: YardRecipe; yard: YardMap }>();
const NONE: ReadonlySet<number> = new Set();

/**
 * 摆一遍（planYard 不带缓存的那一步）。reserved 是当作“不是空地”的格（下标 y * width + x），对应客户端外围树丛占的
 * farm_walk.gd reserved；服务端总是传空（见文件头），测试用它核对“树丛占了哪些外围格都不影响结果”。
 */
export function layOutYard(g: ParcelGeometry, recipe: YardRecipe, reserved: ReadonlySet<number> = NONE): YardMap {
  const W = g.width;
  const idx = (x: number, y: number) => y * W + x;
  /** 空地（farm_walk.gd clear_cell：地块上、不是树丛占的格）。 */
  const ground = (x: number, y: number) => flagsAt(g, x, y) !== 0 && !reserved.has(idx(x, y));
  const core = (x: number, y: number) => (flagsAt(g, x, y) & CORE) !== 0;
  const nearArrival = (x: number, y: number) =>
    Math.max(Math.abs(x - g.spawn[0]), Math.abs(y - g.spawn[1])) <= 1 || Math.max(Math.abs(x - g.entry[0]), Math.abs(y - g.entry[1])) <= 1;

  const candidates: number[] = [];
  for (let y = 0; y < g.height; y++) for (let x = 0; x < W; x++) if (core(x, y) && !nearArrival(x, y)) candidates.push(idx(x, y));
  const target = Math.round(g.core_count * recipe.coverage);
  const wanted: Record<string, number> = {};
  let assigned = 0;
  for (const role of ROLES) {
    wanted[role] = role === ROLES[ROLES.length - 1] ? target - assigned : Math.round(target * recipe.roles[role].share!);
    assigned += wanted[role];
  }
  const rng = new FixedRandom(createHash('sha256').update(`${g.parcel_id}|${recipe.version}`, 'utf8').digest('hex'));
  const blocking = new Set<number>();
  const taken = new Set<number>();
  let joined: boolean | null = null;
  const props: YardProp[] = [];

  /** cells 周围一圈（八个方向），不含 cells 自己。 */
  const ring = (cells: number[]): number[] => {
    const inside = new Set(cells), out: number[] = [], seen = new Set<number>();
    for (const c of cells) {
      const cx = c % W, cy = (c - cx) / W;
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) {
        const nx = cx + dx, ny = cy + dy;
        // 网格外的格当作不在地块上（客户端用 Vector2i 记，网格外也只是“不在地块上”）。
        const n = nx < 0 || ny < 0 || nx >= W || ny >= g.height ? -1 - ((ny + 1) * (W + 2) + nx + 1) : idx(nx, ny);
        if (!inside.has(n) && !seen.has(n)) { seen.add(n); out.push(n); }
      }
    }
    return out;
  };
  const groundAt = (n: number) => n >= 0 && ground(n % W, (n - (n % W)) / W);
  const coreAt = (n: number) => n >= 0 && core(n % W, (n - (n % W)) / W);
  /** 全地块空地从出生点连成一片（_floods_all），blocking 加上 cells。 */
  const floodsAll = (cells: number[]): boolean => {
    const blocked = new Set([...blocking, ...cells]);
    let open = 0;
    for (let i = 0; i < g.cells.length; i++) if (g.cells[i] && !reserved.has(i) && !blocked.has(i)) open++;
    const start = idx(g.spawn[0], g.spawn[1]);
    const seen = new Set([start]);
    const queue = [start];
    for (let i = 0; i < queue.length; i++) {
      const at = queue[i], x = at % W, y = (at - x) / W;
      for (const [dx, dy] of NEIGHBORS) {
        const nx = x + dx, ny = y + dy;
        if (!ground(nx, ny)) continue;
        const n = idx(nx, ny);
        if (!blocked.has(n) && !seen.has(n)) { seen.add(n); queue.push(n); }
      }
    }
    return seen.size === open;
  };
  /** 挡路的放在 cells 上：四周一圈都是空地，剩下的空地仍连成一片（_keeps_open）。 */
  const keepsOpen = (cells: number[]): boolean => {
    for (const n of ring(cells)) if (!groundAt(n) || blocking.has(n)) return false;
    const spawn = idx(g.spawn[0], g.spawn[1]);
    if (blocking.has(spawn) || cells.includes(spawn)) return floodsAll(cells);
    if (joined === null) joined = floodsAll([]);
    if (!joined) return false;
    const inside = new Set(cells);
    const targets = new Set<number>();
    for (const c of cells) {
      const cx = c % W, cy = (c - cx) / W;
      for (const [dx, dy] of NEIGHBORS) {
        const nx = cx + dx, ny = cy + dy;
        if (!ground(nx, ny)) continue;
        const n = idx(nx, ny);
        if (!inside.has(n) && !blocking.has(n)) targets.add(n);
      }
    }
    if (targets.size <= 1) return true;
    const start = targets.values().next().value!;
    const seen = new Set([start]);
    const queue = [start];
    let found = 1;
    for (let i = 0; i < queue.length; i++) {
      const at = queue[i], x = at % W, y = (at - x) / W;
      for (const [dx, dy] of NEIGHBORS) {
        const nx = x + dx, ny = y + dy;
        if (!ground(nx, ny)) continue;
        const n = idx(nx, ny);
        if (seen.has(n) || inside.has(n) || blocking.has(n)) continue;
        seen.add(n);
        queue.push(n);
        if (targets.has(n) && ++found === targets.size) return true;
      }
    }
    return false;
  };
  /** 从 at 往 +x、+y 的 size×size 核心格；有一格不能用就空（_block）。 */
  const blockAt = (at: number, size: number): number[] => {
    const ax = at % W, ay = (at - ax) / W, out: number[] = [];
    for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
      const cx = ax + x, cy = ay + y;
      if (!ground(cx, cy) || !core(cx, cy) || taken.has(idx(cx, cy)) || nearArrival(cx, cy)) return [];
      out.push(idx(cx, cy));
    }
    return out;
  };
  /** 网格格子在 Godot 场景里的 x、z（farm_walk.gd point）。 */
  const point = (c: number): [number, number] => {
    const x = c % W, y = (c - x) / W;
    return [(x + 0.5 - W * 0.5) * GAME_CELL_M, -(y + 0.5 - g.height * 0.5) * GAME_CELL_M];
  };
  /** 树冠按 quarter 个四分之一转、scale 缩放后不出那一圈，那一圈都是核心区的空地（_inside_ring）。 */
  const insideRing = (asset: string, quarter: number, scale: number, cells: number[]): boolean => {
    let lowX = Infinity, lowZ = Infinity, highX = -Infinity, highZ = -Infinity;
    for (const c of cells) {
      const [px, pz] = point(c);
      lowX = Math.min(lowX, px); lowZ = Math.min(lowZ, pz); highX = Math.max(highX, px); highZ = Math.max(highZ, pz);
    }
    const [a, b] = [point(cells[0]), point(cells[cells.length - 1])];
    const cx = (a[0] + b[0]) * 0.5, cz = (a[1] + b[1]) * 0.5;
    const t = quarter * Math.PI * 0.5, cos = Math.cos(t), sin = Math.sin(t);
    const [lo, hi] = recipe.assets[asset].bounds;
    let bx0 = Infinity, bz0 = Infinity, bx1 = -Infinity, bz1 = -Infinity;
    for (const x of [lo[0], hi[0]]) for (const z of [lo[2], hi[2]]) {
      // Basis(UP, t)：x' = x cos + z sin，z' = −x sin + z cos。
      const wx = cx + scale * (x * cos + z * sin), wz = cz + scale * (-x * sin + z * cos);
      bx0 = Math.min(bx0, wx); bz0 = Math.min(bz0, wz); bx1 = Math.max(bx1, wx); bz1 = Math.max(bz1, wz);
    }
    const reach = GAME_CELL_M * 1.5;
    if (bx0 < lowX - reach || bz0 < lowZ - reach || bx1 > highX + reach || bz1 > highZ + reach) return false;
    for (const n of ring(cells)) if (!groundAt(n) || !coreAt(n)) return false;
    return true;
  };

  for (const role of ORDER) {
    const spec = recipe.roles[role];
    const size = spec.cells ?? 1;
    let limit = candidates.length;
    for (let i = 0; i < wanted[role]; i++) {
      const index = props.length;
      let at = 0, asset = '', cells: number[] = [];
      while (index < limit) {
        const pick = index + (rng.next() % (limit - index));
        at = candidates[pick];
        asset = spec.ids[rng.next() % spec.ids.length];
        let fits: boolean;
        if (size === 1) {
          cells = [at];
          rng.unit();
          rng.unit();
          fits = !taken.has(at);
        } else {
          cells = blockAt(at, size);
          let quarter = 0, scale = 1;
          if (cells.length) {
            quarter = rng.next() % 4;
            scale = spec.scale![0] + (spec.scale![1] - spec.scale![0]) * rng.unit();
          }
          fits = cells.length > 0 && !taken.has(at) && insideRing(asset, quarter, scale, cells);
        }
        if (fits && (!recipe.assets[asset].solid || keepsOpen(cells))) {
          candidates[pick] = candidates[index];
          candidates[index] = at;
          break;
        }
        limit--;
        candidates[pick] = candidates[limit];
        candidates[limit] = at;
      }
      if (index >= limit) break;
      const solid = recipe.assets[asset].solid;
      if (solid) for (const c of cells) blocking.add(c);
      if (size > 1) for (const c of [...cells, ...ring(cells)]) taken.add(c);
      const low = Math.min(...cells);
      props.push([low % W, (low - (low % W)) / W, size, solid ? 1 : 0, role]);
    }
  }
  return { v: 1, core: rows(g, CORE), keep: rows(g, PATH), props };
}

/** 带 flag 的格按行写成 [y, x, 连续几格]（parcel_regrow.gd _rows）。 */
function rows(g: ParcelGeometry, flag: number): YardRun[] {
  const out: YardRun[] = [];
  for (let y = 0; y < g.height; y++) {
    let start = -1;
    for (let x = 0; x <= g.width; x++) {
      const on = x < g.width && (g.cells[y * g.width + x] & flag) !== 0;
      if (on && start < 0) start = x;
      if (!on && start >= 0) { out.push([y, start, x - start]); start = -1; }
    }
  }
  return out;
}
