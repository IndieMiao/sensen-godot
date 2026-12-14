/**
 * SEN-C-797（R2）：技能升到图谱上“什么都不开”的等级给一份升级礼物。清单见 SEN-C-797#6（所有者 SEN-Q-1300 照批），数值都在
 * dynamic_farm.json 的 skills.level_gifts；跨过的每一级给一次，同一级不再给。客户端 tests/dynamic_farm/test_orchard.gd（_level_gifts）测提示。
 */
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { earn, levelOfXp, onLanded, skillCap, skillsOf, SKILLS, type SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const k = rules.skills!;
const T0 = Date.UTC(2026, 11, 14, 4);
const welcomed = (): ParcelFarmState => welcome(rules, emptyFarm(), T0)!;
const range = (a: number, b: number) => Array.from({ length: b - a + 1 }, (_, i) => a + i);

/** C-748 最终版第 5 节图谱：每个技能哪几级开东西（披萨每级都开料和食谱，第 13 节）。 */
const MAP: Record<SkillId, number[]> = {
  farming: [...range(1, 14), 16],
  ranching: [1, 3, 5, 6, ...range(8, 15)],
  foraging: [1, 3, 5, 8, 11, 14],
  fishing: [1, 3, 5, 7, 9, 11, 13, 15, 17, 19],
  cooking: range(1, 17),
  pizza: range(1, 20),
  crafting: [...range(1, 13), 15],
  mining: [1, 3, 5, 6, 8, 10, 13, 16, 19],
  smelting: [1, 4, 8, 12, 16, 18],
};

/** SEN-C-797#6 的清单（所有者 SEN-Q-1300 照批）。 */
const LIST: Record<string, Record<string, number>> = {
  'farming:15': { seed_sunflower: 5 }, 'farming:17': { seed_artichoke: 5 }, 'farming:18': { seed_sunflower: 10 },
  'farming:19': { seed_artichoke: 10 }, 'farming:20': { sapling_avocado: 1 },
  'ranching:2': { seed_carrot: 5 }, 'ranching:4': { seed_corn: 5 }, 'ranching:7': { wild_herb: 8 }, 'ranching:16': { crop_corn: 15 },
  'ranching:17': { wild_herb: 16 }, 'ranching:18': { crop_carrot: 20 }, 'ranching:19': { crop_corn: 25 }, 'ranching:20': { wild_herb: 24 },
  'foraging:2': { wild_herb: 3 }, 'foraging:4': { wood: 5 }, 'foraging:6': { wild_herb: 5 }, 'foraging:7': { wood: 8 },
  'foraging:9': { wild_herb: 8 }, 'foraging:10': { wood: 10 }, 'foraging:12': { wild_herb: 10 }, 'foraging:13': { wood: 12 },
  'foraging:15': { wild_herb: 12 }, 'foraging:16': { wood: 15 }, 'foraging:17': { wild_herb: 15 }, 'foraging:18': { wood: 20 },
  'foraging:19': { wild_herb: 20 }, 'foraging:20': { wood: 25 },
  'fishing:2': { bait_lure: 3 }, 'fishing:4': { bait_lure: 5 }, 'fishing:6': { bait_lure: 8 }, 'fishing:8': { bait_lure: 10 },
  'fishing:10': { bait_lure: 12 }, 'fishing:12': { bait_lure: 15 }, 'fishing:14': { bait_worm: 10, bait_lure: 10 },
  'fishing:16': { bait_worm: 15, bait_lure: 15 }, 'fishing:18': { bait_worm: 20, bait_lure: 20 }, 'fishing:20': { bait_worm: 30, bait_lure: 30 },
  'cooking:18': { egg: 5, milk: 5 }, 'cooking:19': { crop_pumpkin: 5, crop_corn: 5, crop_potato: 5 },
  'cooking:20': { fish_seabass: 3, milk: 3, crop_cabbage: 3 },
  'crafting:14': { wood: 20, stone: 20 }, 'crafting:16': { wood: 25, stone: 25 }, 'crafting:17': { wood: 30, stone: 30 },
  'crafting:18': { wood: 35, stone: 35 }, 'crafting:19': { wood: 40, stone: 40 }, 'crafting:20': { wood: 50, stone: 50 },
  'mining:2': { stone: 5 }, 'mining:4': { stone: 10 },
};

describe('SEN-C-797 the shipped level gifts', () => {
  it('are the list sent to the owner, all in the rules table', () => expect(k.level_gifts).toEqual(LIST));

  it('every open skill gets one on each level up to its cap that the map opens nothing at, and only there', () => {
    for (const id of SKILLS) {
      const given = Object.keys(LIST).filter(key => key.startsWith(`${id}:`)).map(key => Number(key.split(':')[1])).sort((a, b) => a - b);
      // Smelting waits for the mine (not open); Mining's levels past 5 likewise.
      const empty = k.list[id].open === undefined ? [] : range(2, skillCap(k, id)).filter(lv => !MAP[id].includes(lv));
      expect([id, given]).toEqual([id, empty]);
    }
    expect(LIST['pizza:2']).toBeUndefined();
  });

  it('the map agrees with what the rules open (crops, trees, fertilizer; animals; fish and tackle)', () => {
    const opens: Record<string, number[]> = {
      farming: [...Object.values(k.farming), ...Object.values(rules.buildings).flatMap(b => b.sapling ? [b.sapling.farming] : []),
        rules.fertilizer!.farming],
      ranching: Object.values(rules.buildings).flatMap(b => b.livestock
        ? [b.livestock.open?.ranching ?? 1, ...(b.livestock.buy?.batches ?? []).map(p => p.ranching ?? 1)] : []),
      fishing: [...Object.values(k.fishing.fish), ...Object.values(rules.fishing!.goods ?? {}).flatMap(g => g.fishing ? [g.fishing] : [])],
    };
    for (const [id, levels] of Object.entries(opens)) for (const lv of levels) expect([id, lv, MAP[id as SkillId].includes(lv)]).toEqual([id, lv, true]);
  });

  it('give only items the farm knows (a price, or a sapling)', () => {
    const saplings = Object.values(rules.buildings).flatMap(b => b.sapling && b.blueprint ? [b.blueprint] : []);
    for (const items of Object.values(LIST)) for (const item of Object.keys(items))
      expect([item, Object.hasOwn(rules.economy.buy_prices, item) || Object.hasOwn(rules.economy.sell_prices, item) || saplings.includes(item)])
        .toEqual([item, true]);
  });
});

describe('SEN-C-797 giving them', () => {
  it('a harvest that reaches Farming 15 gives its seeds once; the next harvest at 15 gives none', () => {
    const crop = { crop: 'crop_sunflower', planted_at: T0, ripe_at: T0, watered_at: T0 };
    const s: ParcelFarmState = { ...welcomed(), tilled: ['1,1', '2,1'], crops: { '1,1': { ...crop }, '2,1': { ...crop } },
      skills: { xp: { farming: k.list.farming.xp[13] - 1 }, firsts: [] } };
    const one = applyFarmCommands(rules, s, [{ type: 'harvest', cell: '1,1' }] as FarmCommand[], T0);
    if (!one.ok) throw new Error(one.code);
    expect(levelOfXp(k, 'farming', skillsOf(one.state.skills).xp.farming!)).toBe(15);
    expect(one.state.bag.seed_sunflower).toBe(5);
    const two = applyFarmCommands(rules, one.state, [{ type: 'harvest', cell: '2,1' }] as FarmCommand[], T0);
    if (!two.ok) throw new Error(two.code);
    expect(two.state.bag.seed_sunflower).toBe(5);
    expect(two.state.bag.crop_sunflower).toBeGreaterThan(one.state.bag.crop_sunflower!);
  });

  it('a fish that reaches Fishing 2 gives 3 Spinner Lures', () => {
    const s: ParcelFarmState = { ...welcomed(), level: 2, skills: { xp: { fishing: k.list.fishing.xp[0] - 1 }, firsts: [] } };
    onLanded(rules, s, 'fish_crucian');
    expect(levelOfXp(k, 'fishing', skillsOf(s.skills).xp.fishing!)).toBeGreaterThanOrEqual(2);
    expect(s.bag.bait_lure).toBe(3);
  });

  it('crossing several levels at once gives each crossed level\'s gift, once', () => {
    const s: ParcelFarmState = { ...welcomed(), bag: {}, skills: { xp: {}, firsts: [] } };
    earn(rules, s, 'foraging', 100, 1);
    const after = levelOfXp(k, 'foraging', skillsOf(s.skills).xp.foraging!);
    expect(after).toBeGreaterThanOrEqual(6);
    const want: Record<string, number> = {};
    for (let lv = 2; lv <= after; lv++) for (const [item, n] of Object.entries(LIST[`foraging:${lv}`] ?? {})) want[item] = (want[item] ?? 0) + n;
    expect(s.bag).toEqual(want);
    earn(rules, s, 'foraging', 0.001, 1);
    expect(s.bag).toEqual(want);
  });

  it('at the cap more experience gives nothing more (Mining 5 before the mine)', () => {
    const s: ParcelFarmState = { ...welcomed(), bag: {}, skills: { xp: { mining: k.list.mining.xp[3] }, firsts: [] } };
    earn(rules, s, 'mining', 10_000, 1);
    expect(levelOfXp(k, 'mining', skillsOf(s.skills).xp.mining!)).toBe(5);
    expect(s.bag).toEqual({});
  });

  it('a gift past a skill\'s cap is refused with the rules', () => {
    expect(() => parseParcelRules(structuredClone({ ...rules, skills: { ...k, level_gifts: { 'mining:6': { stone: 1 } } } }))).toThrow(/level_gifts/);
  });
});
