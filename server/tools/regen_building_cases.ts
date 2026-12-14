/**
 * SEN-C-776：按服务端规则重算手写共用用例的 expect（用例的名字、输入和命令按文件里写的不动）：
 * tests/dynamic_farm/fixtures/ 的 coop_cases、barn_cases、sheep_pen_cases、arrange_cases、crop_cases（含 grants）、coffee_cases。
 * 每个文件的 expect 取的字段和 server/test/parcels 里跑这个文件的那条测试一样（见 PROJECTIONS），客户端
 * tests/dynamic_farm/test_coop.gd、test_barn.gd、test_sheep_pen.gd、test_building_arrange.gd、test_parcel_farming.gd 也按同样的字段比。
 * 改了建筑、蓝图、价钱、拆掉、作物或 Coffee 的规则（farm.ts、blueprints.ts、dynamic_farm.json）后重新生成，再逐条核对差异：
 *   pnpm --dir server exec tsx tools/regen_building_cases.ts
 * 输入本身（加、改用例）在文件里手改，这里只重算结果；不认得的文件或输入跑不通时报错退出，什么都不写。
 */
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { applyFarmCommands, grant, type FarmCommand, type FarmOutcome, type ParcelFarmState } from '../src/parcels/farm.js';
import { loadParcelRules } from '../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const FIXTURES = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures');

type State = ParcelFarmState;
const refusal = (r: Extract<FarmOutcome, { ok: false }>) => ({ ok: false, index: r.index, code: r.code, detail: r.detail ?? {} });
/** 每个文件成功时记哪些字段（和对应的服务端测试一样）。 */
const PROJECTIONS: Record<string, (s: State) => Record<string, unknown>> = {
  coop_cases: s => ({ ok: true, buildings: s.buildings, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy }),
  barn_cases: s => ({ ok: true, buildings: s.buildings, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy, coins: s.coins,
    blueprints_claimed: s.blueprints_claimed }),
  sheep_pen_cases: s => ({ ok: true, buildings: s.buildings, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy, coins: s.coins,
    blueprints_claimed: s.blueprints_claimed, requests_done: s.requests_done }),
  // SEN-C-776：拆掉退金币，加上 coins。
  arrange_cases: s => ({ ok: true, buildings: s.buildings, house: s.house, drops: s.drops, drop_seq: s.drop_seq, bag: s.bag, energy: s.energy, coins: s.coins }),
  crop_cases: s => ({ ok: true, crops: s.crops, bag: s.bag, coins: s.coins, energy: s.energy, pail_water: s.pail_water, drops: s.drops }),
  coffee_cases: s => ({ ok: true, bag: s.bag, energy: s.energy, coffee_at: s.coffee_at ?? null }),
};
/** 这几个文件的服务端测试带本人地块（ctx）。 */
const WITH_PARCEL = new Set(['coffee_cases']);

interface Case { name: string; farm: State; commands: FarmCommand[]; now: number; expect?: unknown }
interface GrantCase { name: string; farm: State; now: number; expect?: unknown }

for (const [file, project] of Object.entries(PROJECTIONS)) {
  const where = path.join(FIXTURES, `${file}.json`);
  const text = readFileSync(where, 'utf8');
  const data = JSON.parse(text) as { parcel_id?: string; cases: Case[]; grants?: GrantCase[] };
  const ctx = WITH_PARCEL.has(file) ? { parcel_id: data.parcel_id! } : undefined;
  for (const c of data.cases) {
    const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, ctx);
    c.expect = r.ok ? project(r.state) : refusal(r);
  }
  for (const g of data.grants ?? []) {
    const r = grant(rules, structuredClone(g.farm), g.now);
    g.expect = r ? { gift: r.gift, bag: r.state.bag, grants: r.state.grants } : null;
  }
  // 原文件的缩进（每层几个空格）。
  const indent = /^\{\n( +)"/.exec(text)?.[1].length ?? 1;
  writeFileSync(where, `${JSON.stringify(data, null, indent)}\n`);
  console.log(`${file}: ${data.cases.length} cases${data.grants ? `, ${data.grants.length} grants` : ''}`);
}
