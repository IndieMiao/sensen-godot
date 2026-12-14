/**
 * SEN-C-754：生成农场升级的共用用例 tests/dynamic_farm/fixtures/level_cases.json（C-152 起两端共用：
 * server/test/parcels/farm.test.ts、tests/dynamic_farm/test_parcel_farming.gd 各跑一遍，都要等于文件里记的结果）。
 * 第 1 批的升级（C-748 最终版第 4 节，R7、R8、R10）：交金币、4 级起交木石、交别的技能的产物（@fish 任意一种鱼，先交最便宜的）、
 * 技能到级；按东西 → 技能 → 金币的先后拒绝，缺一样整批不动。体力上限每级 +15（R39）。
 * SEN-C-776（R23）：升级不再送井的蓝图，井不随等级限数；开局礼包里的木石在这里当已经用掉（只数升级要交的）。
 * 改了升级规则或 dynamic_farm.json 的 farm_levels、skills、energy 后重新生成，再逐条核对差异：
 *   pnpm --dir server exec tsx tools/gen_level_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, type FarmCommand, type ParcelFarmState } from '../src/parcels/farm.js';
import { loadParcelRules, nextFarmLevel } from '../src/parcels/rules.js';
import type { SkillId } from '../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const PARCEL = 'p-3512001';
const T0 = 1795665600000;
const FIXTURES = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures');
const UP: FarmCommand = { type: 'upgrade_farm' };
const saved = <T>(x: T): T => JSON.parse(JSON.stringify(x));

/** 刚到某几级的技能经验（经验表里那一级的门槛）。 */
const xpAt = (id: SkillId, level: number): number => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
/** level 级、背包里另有 bag、金币 coins、技能 skills 的农场（首次进入后，开局礼包的木石已用掉）。 */
function at(level: number, bag: Record<string, number> = {}, coins = 0, skills: Partial<Record<SkillId, number>> = {}): ParcelFarmState {
  const s = welcome(rules, emptyFarm(), T0)!;
  delete s.bag.wood;
  delete s.bag.stone;
  s.level = level;
  s.coins = coins;
  s.bag = { ...s.bag, ...bag };
  const max = rules.energy.max_base + rules.energy.per_level * (level - 1);
  s.energy = { value: max, at: T0, rested_on: null };
  if (Object.keys(skills).length) s.skills = { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] };
  return saved(s);
}
/** 下一级要交的东西（@fish 换成 fish 那种鱼）。 */
function goods(level: number, fish = 'fish_crucian'): Record<string, number> {
  const next = nextFarmLevel(rules, level)!;
  return Object.fromEntries(Object.entries(next.items).map(([id, n]) => [id === '@fish' ? fish : id, n]));
}
/** 正好够升到下一级：东西、技能、金币都正好。 */
const enough = (level: number): ParcelFarmState => {
  const next = nextFarmLevel(rules, level)!;
  return at(level, goods(level), next.coins, next.skills ?? {});
};

interface Case { name: string; farm: ParcelFarmState; commands: FarmCommand[]; now: number; expect?: unknown }
const cases: Case[] = [];
const add = (name: string, farm: ParcelFarmState, commands: FarmCommand[] = [UP], now = T0) => cases.push({ name, farm: saved(farm), commands, now });

add('Lv1 -> Lv2: 100 coins, 5 carrots and 5 wheat, no skill: all taken, no Energy spent, Max Energy 215', enough(1));
add('Lv2 -> Lv3: 6 eggs, 3 of any fish, Farming 2 and Ranching 2, 310 coins; no well blueprint any more (SEN-C-776); leftovers stay',
  (() => { const s = enough(2); s.bag.egg += 2; s.coins += 5; return s; })());
add('any fish: the cheapest go first, then the next', at(2, { egg: 6, fish_perch: 2, fish_crucian: 1, fish_carp: 1 }, 310, { farming: 2, ranching: 2 }));
add('any fish short: refused naming @fish with the fish counted together', at(2, { egg: 6, fish_perch: 1, fish_carp: 1 }, 310, { farming: 2, ranching: 2 }));
add('a skill short: refused naming the first skill short, its level and the need', at(2, goods(2), 310, { farming: 2, ranching: 1 }));
add('two skills short: Farming is named first (the rules\' order)', at(2, goods(2), 310, {}));
add('a skill one point of experience short is still the level below',
  (() => { const s = at(2, goods(2), 310, { farming: 2, ranching: 2 }); s.skills!.xp.ranching! -= 1; return s; })());
add('goods and a skill both short: the goods are named first', at(2, { egg: 5, fish_crucian: 3 }, 310, { ranching: 1 }));
add('goods and skills enough, a coin short: refused naming the coins', at(2, goods(2), 309, { farming: 2, ranching: 2 }));
add('Lv3 -> Lv4: Timber and Stone from Lv4, 6 corn and 10 eggs, Ranching 3', enough(3));
add('no Timber: refused, naming Timber', at(3, { crop_corn: 6, egg: 10, stone: 11 }, 350, { ranching: 3 }));
add('a Stone short: refused, naming Stone', at(3, { crop_corn: 6, egg: 10, wood: 15, stone: 10 }, 350, { ranching: 3 }));
add('Lv4 -> Lv5 gives no well blueprint (SEN-C-776 R23)', enough(4));
add('Lv5 -> Lv6 asks Foraging 7 (R10)', at(5, goods(5), 1100, { cooking: 5, foraging: 6, ranching: 7 }));
add('Lv7 -> Lv8 asks Mining 4 (R10)', at(7, goods(7), 1400, { cooking: 9, farming: 6, mining: 3 }));
// SEN-C-777：6 级要交的生菜沙拉是厨房的菜，哪种品质都算，先交普通的。
add('Lv5 -> Lv6: Lettuce Salad in any quality, the Normal ones first, then Good',
  (() => { const s = enough(5); delete s.bag.dish_lettuce_salad; s.bag = { ...s.bag, dish_lettuce_salad: 1, 'dish_lettuce_salad@good': 2, 'dish_lettuce_salad@perfect': 5 }; return s; })());
add('Lv5 -> Lv6: Lettuce Salad short counted in all qualities',
  (() => { const s = enough(5); delete s.bag.dish_lettuce_salad; s.bag = { ...s.bag, 'dish_lettuce_salad@good': 1, 'dish_lettuce_salad@perfect': 2 }; return s; })());
add('Lv14 -> Lv15: three goods, one of them any fish', enough(14));
add('Lv15 is the top: refused', at(15, { wood: 999 }, 99999));
add('an old save without a level upgrades from Lv1', (() => { const s = enough(1) as Partial<ParcelFarmState>; delete s.level; return s as ParcelFarmState; })());
add('two upgrades on Lv2 goods only: the second is refused and the batch is undone', enough(1), [UP, UP]);
add('two wells around an upgrade to Lv3 in one batch, 2 Timber and 4 Stone each, no level limit (SEN-C-776)',
  (() => { const s = enough(2); s.bag.wood = 4; s.bag.stone = 8; return s; })(),
  [{ type: 'place_building', building: 'well', x: 30, y: 30, rotation: 0 }, UP, { type: 'place_building', building: 'well', x: 32, y: 30, rotation: 0 }]);
add('full at Lv1, upgraded: 200 of 215, counting from the upgrade', enough(1), [UP], T0 + 60_000);
add('a Coffee at Lv5 fills up to 260', (() => { const s = at(5, { drink_coffee: 1 }); s.energy = { value: 230, at: T0, rested_on: null }; return s; })(),
  [{ type: 'drink_coffee' }]);

for (const c of cases) {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: PARCEL });
  c.expect = r.ok ? { ok: true, level: r.state.level, coins: r.state.coins, bag: r.state.bag, buildings: r.state.buildings.map(b => b.type),
    energy: r.state.energy } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
}
writeFileSync(path.join(FIXTURES, 'level_cases.json'), `${JSON.stringify({
  _note: 'C-152, SEN-C-754: the same farm level cases for server/test/parcels/farm.test.ts and tests/dynamic_farm/test_parcel_farming.gd; parcel p-3512001. Generated by server/tools/gen_level_cases.ts from the server rules.',
  parcel_id: PARCEL,
  cases,
}, null, 1)}\n`);
console.log(`${cases.length} level cases`);
