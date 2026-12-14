/**
 * SEN-C-775 动态农场第 2 批（C-748 最终版第 6、7、12 节；所有者 SEN-Q-1201 选 A）：作物、果树、施肥（R12–R14），养殖按农场等级和
 * 养殖等级开放、鸡 30 分钟一个蛋和饲料槽（R15–R17），钓鱼按钓鱼等级开鱼和竿饵（R40），技能升级礼物（R2）。
 * 老的作物、养殖、钓鱼用例在 farm.test.ts、livestock_buy.test.ts、fishing.test.ts 里按新数改过；这里是第 2 批的规则表初值和新命令，
 * 客户端用同一份 orchard_cases.json（tests/dynamic_farm/test_orchard.gd）。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, fertilizerBonus, parseFarmCommands, saplingPrice, welcome, type FarmCommand,
  type ParcelFarmState } from '../../src/parcels/farm.js';
import { dayIndex, energyCost } from '../../src/parcels/energy.js';
import { loadParcelRules, parseParcelRules, troughCap, type ParcelRules } from '../../src/parcels/rules.js';
import { keyedRoll } from '../../src/parcels/rolls.js';
import { onLanded, skillsOf, type SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 11, 14, 4);
/** SEN-C-848：一把固定的 32 字节掷数钥匙（rolls.ts），按编号取。 */
const FERT_KEY = (n: number) => createHash('sha256').update(`fertilizer-key-${n}`).digest('hex');
const HOUR = 3_600_000;
const welcomed = (): ParcelFarmState => welcome(rules, emptyFarm(), T0)!;
const xpAt = (id: SkillId, level: number) => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const at = (level: number, skills: Partial<Record<SkillId, number>> = {}, coins = 0): ParcelFarmState => ({ ...welcomed(), level, coins,
  skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] } });
function run(state: ParcelFarmState, commands: FarmCommand[], now = T0, r: ParcelRules = rules): ParcelFarmState {
  const out = applyFarmCommands(r, state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
}

describe('dynamic_farm.json batch 2 (SEN-C-775)', () => {
  it('R12–R14: the ten minute crops as they were, twelve more at the final plan\'s table (C-748 §6), every seed by Farming level', () => {
    const table: [string, number, number, number, number, number, number][] = [
      // crop, Farming level, seconds, seed price, yield, price, sowing Energy
      ['crop_pea', 2, 180, 7, 2, 6, 4], ['crop_lettuce', 3, 300, 8, 1, 14, 5], ['crop_beet', 4, 480, 9, 2, 8, 6],
      ['crop_tomato', 4, 600, 8, 2, 6, 3], ['crop_soybean', 4, 1200, 8, 3, 4, 4], ['crop_onion', 5, 3600, 10, 3, 5, 4],
      ['crop_cotton', 7, 14_400, 12, 3, 6, 5], ['crop_grape', 9, 28_800, 14, 4, 6, 8], ['crop_chili', 11, 1800, 12, 3, 6, 5],
      ['crop_tea', 12, 7200, 15, 3, 8, 7], ['crop_sunflower', 14, 21_600, 20, 4, 8, 9], ['crop_artichoke', 16, 43_200, 25, 2, 20, 12],
    ];
    for (const [crop, level, grow, seed, amount, price, energy] of table) {
      const id = crop.replace('crop_', 'seed_');
      expect(rules.crops[crop]).toEqual({ seed: id, grow_seconds: grow, yield: amount, energy });
      expect(rules.skills!.farming[crop]).toBe(level);
      expect(rules.economy.buy_prices[id]).toBe(seed);
      expect(rules.economy.sell_prices[crop]).toBe(price);
    }
    // SEN-C-780 (R41, C-748 §6 / §12): the golden pumpkin is the 23rd, sown with a gold seed (rare.test.ts).
    expect(Object.keys(rules.crops)).toHaveLength(23);
    expect(rules.fertilizer).toEqual({ coins: 5, bonus_percent: 25, farming: 6 });
  });

  it('R14: three fruit trees, 2×2, their saplings at Jasmine\'s from the farm and Farming level, one given at farm Lv6, 10 and 13', () => {
    const tree = (type: string) => rules.buildings[type];
    expect(tree('lemon_tree')).toEqual({ model: 'lemon_tree', blueprint: 'sapling_lemon', width: 2, depth: 2, max: 16,
      fruit: { item: 'fruit_lemon', amount: 3, every_days: 1, max_hang: 2, farming: 6, xp: 2 },
      sapling: { coins: 800, growth: 1.1, min_level: 6, farming: 6 } });
    expect(tree('apple_tree')).toMatchObject({ blueprint: 'sapling_apple', fruit: { item: 'fruit_apple', amount: 5, every_days: 2 },
      sapling: { coins: 1500, min_level: 10, farming: 10 } });
    expect(tree('avocado_tree')).toMatchObject({ blueprint: 'sapling_avocado', fruit: { item: 'fruit_avocado', amount: 4, every_days: 3 },
      sapling: { coins: 2400, min_level: 13, farming: 13 } });
    expect([rules.economy.sell_prices.fruit_lemon, rules.economy.sell_prices.fruit_apple, rules.economy.sell_prices.fruit_avocado]).toEqual([10, 15, 40]);
    // A sapling is not on the plain price list: its price grows with the trees (saplingPrice).
    expect(rules.economy.buy_prices.sapling_lemon).toBeUndefined();
    expect(rules.farm_levels.filter(l => l.gift && Object.keys(l.gift).some(k => k.startsWith('sapling_'))).map(l => [l.level, l.gift]))
      .toEqual([[6, { sapling_lemon: 1 }], [10, { sapling_apple: 1 }], [13, { sapling_avocado: 1 }]]);
    expect(rules.energy.costs.pick_fruit).toBe(1);
  });

  it('R15–R17: the buildings open a level before their animals; hens 30 min (2 in the first 48 hours), cows 2 h, sheep 4 h; a 10-hour trough', () => {
    const l = (type: string) => rules.buildings[type].livestock!;
    // SEN-C-776: the coop's blueprint from the start (its hens at Lv2), the barn's from Lv3, the pen's from Lv5.
    expect([rules.economy.blueprints.coop.start, rules.economy.blueprints.barn.min_level, rules.economy.blueprints.sheep_pen.min_level]).toEqual([true, 3, 5]);
    expect([l('coop').open, l('barn').open, l('sheep_pen').open]).toEqual([{ level: 2, ranching: 1 }, { level: 4, ranching: 3 }, { level: 6, ranching: 6 }]);
    expect([l('coop').produce_seconds, l('barn').produce_seconds, l('sheep_pen').produce_seconds]).toEqual([1800, 7200, 14_400]);
    expect(l('coop').newbie).toEqual({ hours: 48, produce_seconds: 120 });
    expect([l('coop').feed_amount ?? 1, l('barn').feed_amount, l('sheep_pen').feed_amount]).toEqual([1, 5, 4]);
    // 10 hours: 20 meals a hen, 5 a cow, 2 a sheep (whole meals); the ground holds a full pen's trough.
    expect([troughCap(l('coop'), 6), troughCap(l('barn'), 4), troughCap(l('sheep_pen'), 8)]).toEqual([120, 20, 16]);
    // SEN-C-795: a Lv3 building holds 14 / 8 / 16, its 10-hour trough 280 / 40 / 32 meals; SEN-C-777 (R37): the ground has room for
    // the auto feeder's 16 hours of a Lv3 one (14 hens × 32, 8 cows × 8, 16 sheep × 4).
    expect([troughCap(l('coop'), 14), troughCap(l('barn'), 8), troughCap(l('sheep_pen'), 16)]).toEqual([280, 40, 32]);
    expect([troughCap(l('coop'), 14, 16), troughCap(l('barn'), 8, 16), troughCap(l('sheep_pen'), 16, 16)]).toEqual([448, 64, 64]);
    expect([l('coop').max_ground, l('barn').max_ground, l('sheep_pen').max_ground]).toEqual([448, 64, 64]);
    expect(troughCap(l('coop'), 1)).toBe(20);
  });

  it('R40: fish by Fishing level, the level-5-and-up fish on the Carbon Rod, tackle by Fishing level, experience 8 to 17 by the fish', () => {
    const f = rules.fishing!;
    expect(f.fish_needs).toEqual({ fish_mackerel: { rod: 'rod_carbon' }, fish_trout: { rod: 'rod_carbon' }, fish_arctic_char: { rod: 'rod_carbon' },
      fish_seabass: { rod: 'rod_carbon' }, fish_koi: { rod: 'rod_reed' }, fish_catfish: { bait: 'bait_worm' }, fish_sturgeon: { rod: 'rod_carbon' },
      fish_eel: { rod: 'rod_carbon', bait: 'bait_worm' }, fish_salmon: { rod: 'rod_carbon', bait: 'bait_lure' } });
    expect(Object.fromEntries(Object.entries(f.goods).map(([id, g]) => [id, g.fishing]))).toEqual({ rod_reed: 11, rod_carbon: 5, bait_worm: 13, bait_lure: 3 });
    expect(rules.skills!.fishing.xp_by_level).toEqual({ 1: 8, 3: 9, 5: 10, 7: 11, 9: 12, 11: 13, 13: 14, 15: 15, 17: 16, 19: 17 });
    // A perch (Lv3) at Fishing 3: 9; a carp at Fishing 1: 8.
    const s = at(15, { fishing: 3 });
    onLanded(rules, s, 'fish_perch');
    expect(skillsOf(s.skills).xp.fishing).toBe(xpAt('fishing', 3) + 9);
    const t = at(15);
    onLanded(rules, t, 'fish_carp');
    expect(skillsOf(t.skills).xp.fishing).toBe(8);
  });

  it('refuses malformed fruit, sapling, fertilizer, open, newbie, trough or level gift rules at load time', () => {
    const tree = (change: object) => () => parseParcelRules(structuredClone({ ...rules, buildings: { ...rules.buildings,
      lemon_tree: { ...rules.buildings.lemon_tree, ...change } } }));
    expect(tree({})).not.toThrow();
    for (const fruit of [{ ...rules.buildings.lemon_tree.fruit, every_days: 0 }, { ...rules.buildings.lemon_tree.fruit, max_hang: 11 },
      { ...rules.buildings.lemon_tree.fruit, item: 'Lemon!' }, { ...rules.buildings.lemon_tree.fruit, amount: 0 }, null])
      expect(tree({ fruit })).toThrow(/fruit/);
    for (const sapling of [{ coins: 0, growth: 1.1, min_level: 6, farming: 6 }, { coins: 800, growth: 0.9, min_level: 6, farming: 6 },
      { coins: 800, growth: 1.1, min_level: 0, farming: 6 }, 'x'])
      expect(tree({ sapling })).toThrow(/sapling/);
    expect(tree({ fruit: undefined })).toThrow(/sapling/);   // a sapling needs a fruit tree
    const fz = (fertilizer: unknown) => () => parseParcelRules(structuredClone({ ...rules, fertilizer }));
    expect(fz(undefined)).not.toThrow();
    for (const bad of [{ coins: -1, bonus_percent: 25, farming: 6 }, { coins: 5, bonus_percent: 25, farming: 0 }, { coins: 5, farming: 6 }, 5])
      expect(fz(bad)).toThrow(/fertilizer/);
    const gifts = (level_gifts: unknown) => () => parseParcelRules(structuredClone({ ...rules, skills: { ...rules.skills!, level_gifts } }));
    expect(gifts({ 'farming:15': { seed_artichoke: 3 } })).not.toThrow();
    for (const bad of [{ 'baking:3': { egg: 1 } }, { 'farming:1': { egg: 1 } }, { 'farming:3': {} }, { 'farming:3': { egg: 0 } }, { farming: { egg: 1 } },
      { 'farming:3:x': { egg: 1 } }, { 'mining:6': { stone: 1 } }, { 'farming:21': { egg: 1 } }])   // SEN-C-797: not past the skill's cap
      expect(gifts(bad)).toThrow(/level_gifts/);
    const xp = (xp_by_level: unknown) => () => parseParcelRules(structuredClone({ ...rules, skills: { ...rules.skills!,
      fishing: { ...rules.skills!.fishing, xp_by_level } } }));
    expect(xp({ 1: 8 })).not.toThrow();
    for (const bad of [{ 0: 8 }, { 1: -1 }, [8]]) expect(xp(bad)).toThrow(/xp_by_level/);
  });
});

describe('fertilizer, fruit trees and saplings (SEN-C-775, R14)', () => {
  it('parses feed counts, fertilize and pick_fruit', () => {
    expect(parseFarmCommands([{ type: 'feed', building: 2, count: 12 }, { type: 'fertilize', cell: '3,4' }, { type: 'pick_fruit', building: 5 }]))
      .toEqual([{ type: 'feed', building: 2, count: 12 }, { type: 'fertilize', cell: '3,4' }, { type: 'pick_fruit', building: 5 }]);
    for (const bad of [{ type: 'feed', building: 2, count: 0 }, { type: 'feed', building: 2, count: 513 }, { type: 'feed', building: 2, count: 1.5 },
      { type: 'fertilize', cell: '03,4' }, { type: 'fertilize' }, { type: 'pick_fruit', building: 0 }])
      expect(parseFarmCommands([bad])).toBeNull();
    // A press of n meals costs n Energy.
    expect(energyCost(rules, { type: 'feed', building: 1, count: 7 })).toBe(7);
    expect(energyCost(rules, { type: 'pick_fruit', building: 1 })).toBe(1);
    expect(energyCost(rules, { type: 'fertilize', cell: '1,1' })).toBe(0);
  });

  it('the fertilized share of a fruit is the cell\'s throw: over many cells it comes to 25 % more', () => {
    let more = 0;
    const cells = 4000;
    for (let i = 0; i < cells; i++) more += fertilizerBonus(rules, `${i % 64},${Math.floor(i / 64)}`, { crop: 'crop_carrot', planted_at: T0, ripe_at: T0, fertilized: true });
    expect(Math.abs(more / cells - 0.25)).toBeLessThan(0.03);
    // Whole parts are given outright: a sunflower (4) always gives 5.
    expect(fertilizerBonus(rules, '1,1', { crop: 'crop_sunflower', planted_at: T0, ripe_at: T0, fertilized: true })).toBe(1);
    expect(fertilizerBonus(rules, '1,1', { crop: 'crop_sunflower', planted_at: T0, ripe_at: T0 })).toBe(0);
  });

  it('C-775#48 / SEN-C-848: the fertilizer\'s share is thrown by the server\'s key when it is spread, and the throw decides the harvest', () => {
    const s = { ...at(6, { farming: 6 }, 20), tilled: ['1,1', '2,1'], crops: {
      '1,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: T0 + 60_000, watered_at: T0 },
      '2,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: T0 + 60_000, watered_at: T0 } } };
    // The throw is HMAC(key, fertilizer:<parcel>:<cell>:<planted_at>) % 100 (rolls.ts): pick a key giving one under and one over a carrot's 25.
    const throwOf = (key: string, cell: string) => keyedRoll(key, `fertilizer:p-1:${cell}:${T0}`) % 100;
    const key = Array.from({ length: 200 }, (_, n) => FERT_KEY(n)).find(k => throwOf(k, '1,1') < 25 && throwOf(k, '2,1') >= 25)!;
    const keyed = { ...s, roll_key: key };
    const out = applyFarmCommands(rules, keyed, [{ type: 'fertilize', cell: '1,1' }, { type: 'fertilize', cell: '2,1' }], T0,
      { parcel_id: 'p-1', keyed_rolls: true });
    if (!out.ok) throw new Error(out.code);
    expect(out.state.crops['1,1']).toMatchObject({ fertilized: true, fertilizer_roll: throwOf(key, '1,1') });
    expect(out.state.crops['2,1']).toMatchObject({ fertilized: true, fertilizer_roll: throwOf(key, '2,1') });
    const picked = run(out.state, [{ type: 'harvest', cell: '1,1' }, { type: 'harvest', cell: '2,1' }], T0 + 60_000);
    expect(picked.bag.crop_carrot).toBe(3);
    // The same crop on the same save throws the same whenever it is spread and in whatever order; another key throws otherwise.
    const later = applyFarmCommands(rules, keyed, [{ type: 'fertilize', cell: '2,1' }, { type: 'fertilize', cell: '1,1' }], T0 + 45_000,
      { parcel_id: 'p-1', keyed_rolls: true });
    expect(later.ok && [later.state.crops['1,1'].fertilizer_roll, later.state.crops['2,1'].fertilizer_roll])
      .toEqual([throwOf(key, '1,1'), throwOf(key, '2,1')]);
    expect(new Set(Array.from({ length: 30 }, (_, n) => throwOf(FERT_KEY(n), '1,1'))).size).toBeGreaterThan(10);
    // On the live server a save without its key yet is refused (the route writes the key first) and nothing changes.
    expect(applyFarmCommands(rules, s, [{ type: 'fertilize', cell: '1,1' }], T0, { parcel_id: 'p-1', keyed_rolls: true }))
      .toEqual({ ok: false, index: 0, code: 'NO_ROLL_KEY' });
    // Without a server source (the local stand-in) the throw also takes the spreading time, so the cell and planting alone do not tell it.
    const a = run(s, [{ type: 'fertilize', cell: '1,1' }], T0).crops['1,1'].fertilizer_roll;
    const b = run(s, [{ type: 'fertilize', cell: '1,1' }], T0 + 1).crops['1,1'].fertilizer_roll;
    expect([a, b].every(n => Number.isInteger(n) && n! >= 0 && n! < 100)).toBe(true);
  });

  it('SEN-C-848 (V-2962 probe): [fertilize, harvest, sell one more than the yield] resent again and again lands the same each time', () => {
    // The sell succeeds only when the fertilizer's share gave a carrot, so a refused batch, unwritten, used to be a free reroll (each
    // request threw anew). Now the throw is the save key's and the crop's: 40 resends over 40 s, one answer, for each of 40 keys.
    const batch: FarmCommand[] = [{ type: 'fertilize', cell: '1,1' }, { type: 'harvest', cell: '1,1' }, { type: 'sell', item: 'crop_carrot', count: 2 }];
    let landed = 0;
    for (let k = 0; k < 40; k++) {
      const s0 = { ...at(6, { farming: 6 }, 20), tilled: ['1,1'], roll_key: FERT_KEY(k),
        crops: { '1,1': { crop: 'crop_carrot', planted_at: T0 - 120_000, ripe_at: T0 - 60_000, watered_at: T0 - 120_000 } } };
      const frozen = structuredClone(s0);
      const answers = new Set(Array.from({ length: 40 }, (_, i) =>
        JSON.stringify(applyFarmCommands(rules, s0, batch, T0 + i * 1000, { parcel_id: 'p-1', keyed_rolls: true }).ok)));
      expect(answers.size, `key ${k}`).toBe(1);
      expect(s0).toEqual(frozen);
      if ([...answers][0] === 'true') landed += 1;
    }
    // A carrot's share is 25 %: about a quarter of the keys land, never all or none.
    expect(landed).toBeGreaterThan(2);
    expect(landed).toBeLessThan(22);
  });

  it('C-775#48: a sapling (the level\'s gift too) goes down only from its Farming level', () => {
    const low = { ...at(6, { farming: 5 }), bag: { sapling_lemon: 1 } };
    const out = applyFarmCommands(rules, low, [{ type: 'place_building', building: 'lemon_tree', x: 10, y: 10, rotation: 0 }], T0);
    expect(out.ok ? null : [out.code, out.detail]).toEqual(['SKILL_LOW', { skill: 'farming', level: 5, need: 6 }]);
    expect(run({ ...at(6, { farming: 6 }), bag: { sapling_lemon: 1 } },
      [{ type: 'place_building', building: 'lemon_tree', x: 10, y: 10, rotation: 0 }]).buildings).toHaveLength(1);
  });

  it('a sapling is ×1.1 for every tree of its kind on the parcel or in the bag; trees of another kind do not count', () => {
    const s = at(13, { farming: 13 }, 100_000);
    expect(saplingPrice(rules, s, 'lemon_tree')).toBe(800);
    const two = run(s, [{ type: 'buy', item: 'sapling_lemon', count: 1 }, { type: 'buy', item: 'sapling_lemon', count: 1 },
      { type: 'buy', item: 'sapling_apple', count: 1 }]);
    expect(two.coins).toBe(100_000 - 800 - 880 - 1500);
    expect(saplingPrice(rules, two, 'lemon_tree')).toBe(968);
    const planted = run(two, [{ type: 'place_building', building: 'lemon_tree', x: 10, y: 10, rotation: 0 }]);
    expect(saplingPrice(rules, planted, 'lemon_tree')).toBe(968);
    expect(planted.buildings[0]).toMatchObject({ type: 'lemon_tree', width: 2, depth: 2, fruit_day: dayIndex(rules, T0) });
  });

  it('upgrading to farm Lv6 gives a lemon sapling with the rest of the level', () => {
    const next = rules.farm_levels.find(l => l.level === 6)!;
    const s = at(5, Object.fromEntries(Object.entries(next.skills ?? {})) as Partial<Record<SkillId, number>>, next.coins);
    s.bag = { ...s.bag, ...next.items };
    expect(run(s, [{ type: 'upgrade_farm' }]).bag.sapling_lemon).toBe(1);
  });

  it('R2: a level gift (when the rules have one) goes into the bag on every level crossed, once', () => {
    const gifted = structuredClone(rules);
    gifted.skills!.level_gifts = { 'farming:2': { seed_pea: 2 }, 'farming:3': { seed_lettuce: 1 } };
    const s = { ...at(1), tilled: ['1,1'], crops: { '1,1': { crop: 'crop_artichoke', planted_at: T0, ripe_at: T0, watered_at: T0 } } };
    // An artichoke at Farming 1: 12 + 10 for the first, then enough to cross 2 and 3 with the skills set just under.
    s.skills = { xp: { farming: 150 }, firsts: [] };
    const out = run(s, [{ type: 'harvest', cell: '1,1' }], T0, gifted);
    expect(out.bag).toMatchObject({ seed_lettuce: 1, crop_artichoke: 2 });
    expect(out.bag.seed_pea).toBeUndefined();   // level 2 was crossed before this harvest
    const low = { ...s, skills: { xp: { farming: 60 }, firsts: [] } };
    expect(run(low, [{ type: 'harvest', cell: '1,1' }], T0, gifted).bag).toMatchObject({ seed_pea: 2 });
    // SEN-C-797: the shipped rules give nothing at Farming 2 and 3 (each opens crops; the shipped gifts: level_gifts.test.ts).
    expect(run(low, [{ type: 'harvest', cell: '1,1' }]).bag.seed_pea).toBeUndefined();
  });
});

describe('SEN-C-775 the client runs the same orchard cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'orchard_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(30));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now);
      expect(r.ok ? { ok: true, buildings: r.state.buildings, crops: r.state.crops, bag: r.state.bag, coins: r.state.coins, energy: r.state.energy,
        skills: r.state.skills ?? null } : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});
