/**
 * SEN-C-754：生成技能经验的共用用例 tests/dynamic_farm/fixtures/skill_cases.json，两端各跑一遍，都要等于文件里记的结果
 * （server/test/parcels/skills.test.ts、tests/dynamic_farm/test_parcel_skills.gd）：收获、外围采集、清院子杂物和刷出来的东西、
 * 捡蛋给的经验，统一衰减、卡在下一级农场门槛上 ×3、第一次另给 10、等级和上限、升级后门槛跟着变、旧存档没有技能。
 * SEN-C-775：种子按种植等级卖（不再看农场等级），新作物、果树（农场到树苗的等级才算“能做”）进了种植的内容；牛棚蓝图 3 级、羊圈 5 级。
 * 改了 skills.ts、farm.ts 的经验来源或 dynamic_farm.json 的 skills、farm_levels 后重新生成，再逐条核对差异：
 *   pnpm --dir server exec tsx tools/gen_skill_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, type FarmCommand, type ParcelFarmState } from '../src/parcels/farm.js';
import { loadParcelRules } from '../src/parcels/rules.js';
import type { SkillId } from '../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const PARCEL = 'p-3512001';
const T0 = 1797192000000;
const FIXTURES = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures');
const saved = <T>(x: T): T => JSON.parse(JSON.stringify(x));
const xpAt = (id: SkillId, level: number): number => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const obj = (model: string, cell: string) => `${PARCEL}:outer-groves-v2:${model}:${cell}:0`;

/** level 级、技能 skills（各在那一级的门槛上）的农场，背包里另有 bag。 */
function farm(level: number, skills: Partial<Record<SkillId, number>> = {}, bag: Record<string, number> = {}): ParcelFarmState {
  const s = welcome(rules, emptyFarm(), T0)!;
  s.level = level;
  s.bag = { ...s.bag, ...bag };
  s.energy = { value: 400, at: T0, rested_on: null };
  if (Object.keys(skills).length) s.skills = { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] };
  return saved(s);
}
/** 这几格种着 crop、已经熟了。 */
function ripe(s: ParcelFarmState, crop: string, cells: string[]): ParcelFarmState {
  for (const cell of cells) {
    s.tilled.push(cell);
    s.crops[cell] = { crop, planted_at: T0 - 600_000, ripe_at: T0 - 1, watered_at: T0 - 600_000 };
  }
  return s;
}
const harvest = (...cells: string[]): FarmCommand[] => cells.map(cell => ({ type: 'harvest', cell }));

interface Case { name: string; farm: ParcelFarmState; commands: FarmCommand[]; now: number; expect?: unknown }
const cases: Case[] = [];
const add = (name: string, f: ParcelFarmState, commands: FarmCommand[], now = T0) => cases.push({ name, farm: saved(f), commands, now });

add('the first carrot: its 3 sowing Energy and 10 for the first; an old save has no skills yet', ripe(farm(1), 'crop_carrot', ['1,1']), harvest('1,1'));
add('two carrots: the first bonus once', ripe(farm(1), 'crop_carrot', ['1,1', '2,1']), harvest('1,1', '2,1'));
add('stuck below the next level\'s Farming 2 (farm Lv2): ×3, not discounted', ripe(farm(2), 'crop_wheat', ['1,1', '2,1']), harvest('1,1', '2,1'));
add('Farming 3 at farm Lv15: a carrot is two below the newest reachable crop (lettuce, Lv3, SEN-C-775): 50 %',
  (() => { const s = ripe(farm(15, { farming: 3 }), 'crop_carrot', ['1,1']); s.skills!.firsts = ['crop_carrot']; return s; })(), harvest('1,1'));
add('Farming 6 at farm Lv15: the newest reachable crop is the pineapple (Lv6): a carrot is five below, 1 ÷ 7.25; the pineapple 100 %',
  (() => { const s = ripe(ripe(farm(15, { farming: 6 }), 'crop_carrot', ['1,1']), 'crop_pineapple', ['2,1']); s.skills!.firsts = ['crop_carrot', 'crop_pineapple']; return s; })(),
  harvest('1,1', '2,1'));
add('R3: Farming 8 on a farm at Lv4: seeds sell by Farming level (SEN-C-775), so the strawberry (Lv8) is reachable: a pumpkin is three below (31 %)',
  (() => { const s = ripe(farm(4, { farming: 8 }), 'crop_pumpkin', ['1,1']); s.skills!.firsts = ['crop_pumpkin']; return s; })(), harvest('1,1'));
add('R3: Farming 13 on a farm at Lv12: the avocado tree (Lv13) waits for farm Lv13, so tea (Lv12) is the newest: not discounted',
  (() => { const s = ripe(farm(12, { farming: 13 }), 'crop_tea', ['1,1']); s.skills!.firsts = ['crop_tea']; return s; })(), harvest('1,1'));
add('R3: the same at farm Lv13: the avocado tree is reachable, tea one below (80 %)',
  (() => { const s = ripe(farm(13, { farming: 13 }), 'crop_tea', ['1,1']); s.skills!.firsts = ['crop_tea']; return s; })(), harvest('1,1'));
add('R3: Ranching 6 on a Lv2 farm, no barn or sheep pen and their blueprints at Lv3 and Lv5 (SEN-C-775): milk is not discounted',
  (() => { const s = farm(2, { ranching: 6 }); s.drops = [{ id: 3, item: 'milk', amount: 1, building: 1, animal: 0, spot: 0, ready_at: T0 - 1 }]; s.drop_seq = 3; return s; })(),
  [{ type: 'pick_up', drop: 3 }]);
add('enough to level up: Farming 1 → 2 at 72', (() => { const s = ripe(farm(1), 'crop_melon', ['1,1']); s.skills = { xp: { farming: 60 }, firsts: [] }; return s; })(),
  harvest('1,1'));
add('trees and flowers are Foraging, rocks Mining (LOCK-02 review): a point a point of Energy',
  farm(1), [{ type: 'gather', object: obj('wild_pz_tree_20', '41,7') }, { type: 'gather', object: obj('wild_pz_flower_23', '40,9') },
    { type: 'gather', object: obj('wild_pz_rock_08', '42,9') }]);
add('Foraging stuck at farm Lv5 (Lv6 needs Foraging 7): a tree ×3', farm(5, { foraging: 6 }), [{ type: 'gather', object: obj('wild_pz_tree_20', '41,7') }]);
add('yard clearing: weeds, bushes and trees Foraging, stones Mining; a clearing naming no kind gives none',
  farm(1), [{ type: 'clear_obstacle', cell: '2,2', role: 'weed' }, { type: 'clear_obstacle', cell: '3,2', role: 'bush' },
    { type: 'clear_obstacle', cell: '4,2', role: 'tree' }, { type: 'clear_obstacle', cell: '5,2', role: 'stone' }, { type: 'clear_obstacle', cell: '6,2' }]);
add('cleared regrowth by its clearing kind: a big tree Foraging 3, a stone Mining 2',
  (() => { const s = farm(1); s.wild = { '7,7': { k: 'tree_big', at: T0 - 1 }, '8,7': { k: 'stone', at: T0 - 1 } }; return s; })(),
  [{ type: 'clear_wild', cell: '7,7', kind: 'tree_big' }, { type: 'clear_wild', cell: '8,7', kind: 'stone' }]);
add('Mining stops at 5 until the mine (experience still counts)', farm(1, { mining: 5 }), [{ type: 'gather', object: obj('wild_pz_rock_08', '42,9') }]);
add('an egg picked up: Ranching 3 (stuck at farm Lv2: Lv3 needs Ranching 2, ×3)',
  (() => { const s = farm(2, {}, {}); s.drops = [{ id: 1, item: 'egg', amount: 1, building: 1, animal: 0, spot: 0, ready_at: T0 - 1 }]; s.drop_seq = 1; return s; })(),
  [{ type: 'pick_up', drop: 1 }]);
add('a milk at farm Lv4 (Lv5 asks no Ranching): content Lv3 at Ranching 1, not discounted',
  (() => { const s = farm(4, {}, {}); s.drops = [{ id: 2, item: 'milk', amount: 1, building: 1, animal: 0, spot: 0, ready_at: T0 - 1 }]; s.drop_seq = 2; return s; })(),
  [{ type: 'pick_up', drop: 2 }]);
add('upgrade to Lv2, then the harvest in the same batch is stuck below Lv3\'s Farming 2',
  (() => { const s = ripe(farm(1, {}, { crop_carrot: 5, crop_wheat: 5 }), 'crop_carrot', ['1,1']); s.coins = 100; return s; })(),
  [{ type: 'upgrade_farm' }, ...harvest('1,1')]);
add('a skill short of the level: SKILL_LOW, the batch undone', ripe(farm(2, { farming: 2 }, { egg: 6, fish_carp: 3 }), 'crop_carrot', ['1,1']),
  [...harvest('1,1'), { type: 'upgrade_farm' }]);
add('farming up to the need in the same batch, then the upgrade goes through',
  (() => { const s = ripe(farm(2, { ranching: 2 }, { egg: 6, fish_carp: 3 }), 'crop_corn', ['1,1', '2,1', '3,1']); s.coins = 310; s.skills!.xp.farming = 40; return s; })(),
  [...harvest('1,1', '2,1', '3,1'), { type: 'upgrade_farm' }]);
add('malformed parts of skills in a save read as none', (() => { const s = ripe(farm(1), 'crop_carrot', ['1,1']);
  (s as unknown as { skills: unknown }).skills = { xp: { farming: 'x', baking: 4, fishing: -2, mining: 1.5 }, firsts: 'all' }; return s; })(), harvest('1,1'));
add('casting before farm Lv2 is refused (Fishing opens at Lv2)', farm(1, {}, { rod_starter: 1 }), [{ type: 'cast_line', bait: null, spot: [14.23, 2.75] }]);

for (const c of cases) {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: PARCEL });
  c.expect = r.ok ? { ok: true, level: r.state.level, skills: r.state.skills ?? null, bag: r.state.bag }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
}
writeFileSync(path.join(FIXTURES, 'skill_cases.json'), `${JSON.stringify({
  _note: 'SEN-C-754: the same skill experience cases for server/test/parcels/skills.test.ts and tests/dynamic_farm/test_parcel_skills.gd; parcel p-3512001. Generated by server/tools/gen_skill_cases.ts from the server rules.',
  parcel_id: PARCEL,
  cases,
}, null, 1)}\n`);
console.log(`${cases.length} skill cases`);
