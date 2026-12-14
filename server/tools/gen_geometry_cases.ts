/**
 * C-37：服务端地块几何与客户端的对照表 tests/dynamic_farm/fixtures/geometry_cases.json。
 * 用服务端 geometry.ts 解 tests/dynamic_farm/fixtures/ 下的 r8 农场（r8/、yard/，都是钉过 SHA-256 的原样数据），写下每块地的
 * 核心区、保护通道、外围能摆物件的格（[y, x, 连续几格]）和中心点，以及规则里的采集距离 reach_m。
 * C-354：每块地另写服务端摆的院子原有杂物（yard.ts planYard 的 props：[x, y, 几格见方, 挡路, 类别]），并加上 r4/ 的四块
 * （几何的算法与数据集无关，多几块地多核对几种院子）。
 * SEN-C-793：每块地另写开垦区的范围（farm.ts landZoneOf：买了 0–7 块扩地各一份，每块长方形 [x0, y0, x1, y1]，右、下不含），
 * 客户端 parcel_land.gd zone 核对。
 * 服务端 test/parcels/geometry.test.ts 核对重算结果和表一致；客户端 tests/dynamic_farm/test_server_geometry.gd 核对
 * parcel_space.gd 的保护通道、外围物件的格、采集距离，以及 farm_core_obstacles.gd 摆出的杂物（parcel_regrow.gd map_of）
 * 和表一致。改了 geometry.ts、yard.ts、dynamic_farm_yard.json 或换了农场文件时重跑：
 *
 *   cd server && pnpm exec tsx tools/gen_geometry_cases.ts
 */
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { CORE, decodeFarmGeometry, outerPool, PATH, type ParcelGeometry } from '../src/parcels/geometry.js';
import { loadParcelRules } from '../src/parcels/rules.js';
import { loadYardRecipe, planYard } from '../src/parcels/yard.js';
import { landZoneOf } from '../src/parcels/farm.js';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..');
export const CASES_FILE = path.join(ROOT, 'tests', 'dynamic_farm', 'fixtures', 'geometry_cases.json');
/** 仓库里的农场（相对 tests/dynamic_farm/fixtures/）：r8 的三块，C-354 加 r4 的四块。 */
export const FARMS = ['r8/p-0078042.json', 'r8/p-0147008.json', 'yard/p-0178001.json',
  'r4/p-3139010.json', 'r4/p-3139019.json', 'r4/p-4591A011-star.json', 'r4/p-5402049.json'];

type Run = [number, number, number];
/** 满足 keep 的格按行写成 [y, x, 连续几格]。 */
export function runsOf(g: ParcelGeometry, keep: (flags: number) => boolean): Run[] {
  const out: Run[] = [];
  for (let y = 0; y < g.height; y++) {
    let start = -1;
    for (let x = 0; x <= g.width; x++) {
      const on = x < g.width && keep(g.cells[y * g.width + x]);
      if (on && start < 0) start = x;
      if (!on && start >= 0) { out.push([y, start, x - start]); start = -1; }
    }
  }
  return out;
}

export function buildCases() {
  const rules = loadParcelRules(path.join(ROOT, 'assets', 'farm', 'data'));
  const recipe = loadYardRecipe(path.join(ROOT, 'assets', 'farm', 'data'));
  const farms: Record<string, unknown> = {};
  for (const file of FARMS) {
    const raw = JSON.parse(readFileSync(path.join(ROOT, 'tests', 'dynamic_farm', 'fixtures', file), 'utf8'));
    const g = decodeFarmGeometry(raw, raw.dataset_version, raw.block_id);
    if (!g) throw new Error(`${file} does not decode`);
    farms[file] = { block_id: g.parcel_id, core: runsOf(g, f => (f & CORE) !== 0), path: runsOf(g, f => (f & PATH) !== 0),
      outer: runsOf(g, outerPool), center: [g.center.lng, g.center.lat], yard: planYard(g, recipe).props,
      land: Array.from({ length: (rules.land?.steps.length ?? 0) + 1 }, (_, steps) =>
        (landZoneOf(rules, { land_steps: steps } as Parameters<typeof landZoneOf>[1], g) ?? []).map(r => [r.x0, r.y0, r.x1, r.y1])) };
  }
  return { generator: 'server/tools/gen_geometry_cases.ts', reach_m: rules.economy.gather.reach_m, farms };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  writeFileSync(CASES_FILE, `${JSON.stringify(buildCases())}\n`);
  console.log(`wrote ${CASES_FILE}`);
}
