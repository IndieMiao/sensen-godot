/**
 * C-307：生成 tests/dynamic_farm/fixtures/regrow_cases.json（资源自动刷新、空耕地退回的共用用例）。每个用例按服务端规则
 * （regrow.ts、farm.ts）一步步算出 expect；server/test/parcels/regrow.test.ts 和 tests/dynamic_farm/test_parcel_regrow.gd
 * 各重放一遍，两边都要等于它。改了 regrow.ts 或 dynamic_farm.json 的 regrow 后重新生成，再逐条核对差异：
 *   pnpm --dir server exec tsx tools/gen_regrow_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, type FarmCommand, type ParcelFarmState } from '../src/parcels/farm.js';
import { hash32 } from '../src/parcels/requests.js';
import { periodStart, periodOf, type YardMap, type YardProp, type YardRun } from '../src/parcels/regrow.js';
import { loadParcelRules } from '../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'regrow_cases.json');
const HOUR = 3_600_000;
const DAY = 24 * HOUR;
/** 2026-12-02 04:00 农场时间（UTC 12:00），一个时段的开头。 */
const T0 = Date.UTC(2026, 11, 2, 12);

export interface RegrowStep { now: number; commands: FarmCommand[]; expect?: Record<string, unknown>; ok?: boolean; code?: string }
export interface RegrowCase { name: string; parcel_id: string; claimed_at: number | null; state: ParcelFarmState; steps: RegrowStep[] }

const saved = <T>(v: T): T => JSON.parse(JSON.stringify(v));
/** 存档里要两边对照的几项。 */
export const picked = (s: ParcelFarmState) => saved({ wild: s.wild ?? {}, tilled: s.tilled, idle: s.idle ?? {}, regrow: s.regrow ?? null,
  bag: s.bag, cleared: s.cleared });

/**
 * 矩形院子：核心区 (x0..x0+w-1, y0..y0+h-1)，出口一边缺一个角（不规则的边）；入口在 y0 一排中间，出生点在中间，通道 3 格宽。
 * 原有杂物按格子的 hash 摆：杂草（不挡路）、碎石、灌木、2×2 的树，彼此不重叠，离通道 1 格以外。
 */
function yard(name: string, x0: number, y0: number, w: number, h: number): YardMap {
  const core: YardRun[] = [];
  for (let y = y0; y < y0 + h; y++) {
    const cut = y >= y0 + h - 3 ? 4 : 0;   // 右上角缺 4×3
    core.push([y, x0, w - cut]);
  }
  const mid = x0 + Math.floor(w / 2), spawnY = y0 + Math.floor(h / 2);
  const keep: YardRun[] = [];
  for (let y = y0; y <= spawnY + 1; y++) keep.push([y, mid - 1, 3]);
  const inCore = (x: number, y: number) => y >= y0 && y < y0 + h && x >= x0 && x < x0 + w - (y >= y0 + h - 3 ? 4 : 0);
  const nearKeep = (x: number, y: number) => x >= mid - 2 && x <= mid + 2 && y <= spawnY + 2;
  const used = new Set<string>();
  const props: YardProp[] = [];
  for (let y = y0; y < y0 + h; y++)
    for (let x = x0; x < x0 + w; x++) {
      if (!inCore(x, y) || nearKeep(x, y) || used.has(`${x},${y}`)) continue;
      const roll = hash32(`${name}:prop:${x},${y}`) % 1000;
      if (roll < 8 && inCore(x + 1, y + 1) && !nearKeep(x + 1, y + 1) && ![[0, 0], [1, 0], [0, 1], [1, 1]].some(([dx, dy]) => used.has(`${x + dx},${y + dy}`))) {
        props.push([x, y, 2, 1, 'tree']);
        for (const [dx, dy] of [[0, 0], [1, 0], [0, 1], [1, 1]]) used.add(`${x + dx},${y + dy}`);
      } else if (roll < 70) { props.push([x, y, 1, 0, 'weed']); used.add(`${x},${y}`); }
      else if (roll < 100) { props.push([x, y, 1, 1, 'stone']); used.add(`${x},${y}`); }
      else if (roll < 120) { props.push([x, y, 1, 1, 'bush']); used.add(`${x},${y}`); }
    }
  return { v: 1, core, keep, props };
}

/** 进过农场、体力定在 value 的存档。 */
const farm = (at: number, extra: Partial<ParcelFarmState> = {}): ParcelFarmState =>
  ({ ...welcome(rules, emptyFarm(), at)!, energy: { value: 200, at, rested_on: null }, ...extra });

/** 每个时段开头过 1 分钟。 */
const tick = (p: number) => periodStart(rules, p) + 60_000;

function play(c: Omit<RegrowCase, 'steps'>, plan: { now: number; commands?: (s: ParcelFarmState) => FarmCommand[]; check?: boolean }[]): RegrowCase {
  let s = saved(c.state);
  const steps: RegrowStep[] = [];
  for (const p of plan) {
    const commands = p.commands ? p.commands(s) : [];
    const ctx = { parcel_id: c.parcel_id, ...(c.claimed_at === null ? {} : { claimed_at: c.claimed_at }) };
    const out = applyFarmCommands(rules, s, commands, p.now, ctx);
    const step: RegrowStep = { now: p.now, commands: saved(commands), ok: out.ok };
    if (out.ok) s = saved(out.state); else step.code = out.code;
    if (p.check !== false) step.expect = picked(s);
    steps.push(step);
  }
  return { ...c, steps };
}

/** 一行里按格子顺序（y、再 x）的第一个刷出来的东西。 */
const firstWild = (s: ParcelFarmState, kinds?: string[]): [string, string] | null => {
  const cells = Object.keys(s.wild ?? {}).filter(c => !kinds || kinds.includes(s.wild![c].k))
    .sort((a, b) => { const [ax, ay] = a.split(',').map(Number), [bx, by] = b.split(',').map(Number); return ay - by || ax - bx; });
  return cells.length ? [cells[0], s.wild![cells[0]].k] : null;
};

export function regrowCases(): RegrowCase[] {
  const cases: RegrowCase[] = [];
  const p0 = periodOf(rules, T0);
  // 1. 新认领的小院子：前 3 天不刷；小屋、6 格耕地（种 2 格），之后一个月每个时段结算一次；中途清掉几个、在刷出来的格上开垦被拒。
  {
    const y = yard('small', 2, 2, 33, 14);
    const state = farm(T0, { yard: y });
    const plan: Parameters<typeof play>[1] = [
      { now: T0 + 60_000, commands: () => [{ type: 'place_house', x: 4, y: 3 }, ...['20,10', '21,10', '22,10', '23,10', '24,10', '25,10']
        .map(cell => ({ type: 'till', cell }) as FarmCommand), { type: 'sow', cell: '20,10', crop: 'crop_carrot' }, { type: 'sow', cell: '21,10', crop: 'crop_carrot' }] },
    ];
    for (let p = p0 + 1; p <= p0 + 90; p++) {
      const k = p - p0;
      plan.push({ now: tick(p), check: k <= 12 || k % 6 === 0 || (k >= 39 && k <= 42), commands: s => {
        if (k % 15 === 0) {
          const w = firstWild(s);
          return w ? [{ type: 'clear_wild', cell: w[0], kind: w[1] }] : [];
        }
        if (k === 40) {
          const w = firstWild(s);
          return w ? [{ type: 'till', cell: w[0] }] : [];
        }
        if (k === 41) {
          // 客户端看到的类不对（报成别的）：拒绝，不收体力。
          const w = firstWild(s);
          return w ? [{ type: 'clear_wild', cell: w[0], kind: w[1] === 'weed' ? 'grass' : 'weed' }] : [];
        }
        return [];
      } });
    }
    cases.push(play({ name: 'new claim, small yard, a month', parcel_id: 'p-0132028', claimed_at: T0, state }, plan));
  }
  // 2. 老存档（认领 100 天前）：第一次结算只记下时段、不往回补，耕地从这时起算；离开 10 天回来只补 9 个时段；种着的不退。
  {
    const y = yard('legacy', 0, 0, 40, 20);
    const old = farm(T0 - 100 * DAY, { yard: y, tilled: ['5,5', '6,5', '7,5'], crops: { '7,5': { crop: 'crop_carrot', planted_at: T0 - 99 * DAY, ripe_at: T0 - 99 * DAY + 60_000, watered_at: T0 - 99 * DAY } } });
    delete old.regrow;
    delete old.idle;
    const plan: Parameters<typeof play>[1] = [{ now: T0 + 5 * 60_000 }];
    for (let p = p0 + 1; p <= p0 + 9; p++) plan.push({ now: tick(p) });
    plan.push({ now: tick(p0 + 39) });
    plan.push({ now: tick(p0 + 39) + 30_000, commands: () => [{ type: 'harvest', cell: '7,5' }] });
    for (let p = p0 + 40; p <= p0 + 50; p++) plan.push({ now: tick(p) });
    cases.push(play({ name: 'legacy save, ten days away', parcel_id: 'p-0131009', claimed_at: T0 - 100 * DAY, state: old }, plan));
  }
  // 3. 大院子，没有建筑和耕地：树苗长成小树、大树，大树撒种，草丛蔓延；40 天，每 3 个时段来一次。
  {
    const y = yard('big', 1, 1, 60, 40);
    const state = farm(T0 - 30 * DAY, { yard: y });
    delete state.regrow;
    const plan: Parameters<typeof play>[1] = [{ now: T0 }];
    for (let p = p0 + 3; p <= p0 + 120; p += 3) plan.push({ now: tick(p), check: (p - p0) % 27 === 0 || p - p0 >= 117 });
    cases.push(play({ name: 'big yard, trees grow and seed, grass spreads', parcel_id: 'p-0115019', claimed_at: T0 - 30 * DAY, state }, plan));
  }
  // 4. 没报过格局（旧客户端）：不刷东西，只做空耕地退回；收获后从收获时起算、播种后不算。
  {
    const state = farm(T0, { tilled: ['3,3', '4,3'], crops: {} });
    delete state.regrow;
    const plan: Parameters<typeof play>[1] = [
      { now: T0 + 60_000 },
      { now: T0 + 2 * DAY, commands: () => [{ type: 'sow', cell: '3,3', crop: 'crop_carrot' }] },
      { now: tick(p0 + 9) },
      { now: tick(p0 + 10) },
    ];
    cases.push(play({ name: 'no yard: only tilled soil goes back', parcel_id: 'p-0132046', claimed_at: T0, state }, plan));
  }
  return cases;
}

if (process.argv[1]?.endsWith('gen_regrow_cases.ts')) {
  writeFileSync(OUT, `${JSON.stringify({ note: 'C-307 regrow cases; generated by server/tools/gen_regrow_cases.ts', cases: regrowCases() })}\n`);
  console.log(`wrote ${OUT}`);
}
