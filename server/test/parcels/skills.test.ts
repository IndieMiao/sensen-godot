/**
 * SEN-C-754 动态农场第 1 批（C-748 最终版第 3–5、11 节；所有者 SEN-Q-1201 选 A）：9 个技能各攒各的经验、各自升级，统一衰减
 * 1 ÷ (1 + (差 ÷ 2)²)，卡在下一级农场门槛上的技能不衰减再 ×3，第一次另给 10，开放顺序 R6（skills.ts）。
 * 农场升级要的东西和技能等级在 farm.test.ts 的 farm levels 里，客户端用同一份 level_cases.json、skill_cases.json。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { loadParcelRules, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';
import { decayGap, earn, levelOfXp, onClear, onDish, onGather, onHarvest, onLanded, onPickUp, openRefusal, SKILLS, skillLevel, skillsOf, xpFor,
  type SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const k = rules.skills!;
const T0 = Date.UTC(2026, 11, 13, 20);
const PARCEL = 'p-3512001';
const welcomed = (): ParcelFarmState => welcome(rules, emptyFarm(), T0)!;
const xpAt = (id: SkillId, level: number) => level <= 1 ? 0 : k.list[id].xp[level - 2];
/** level 级的农场，技能 skills（各在那一级的门槛上）。 */
const farm = (level: number, skills: Partial<Record<SkillId, number>> = {}): ParcelFarmState => ({ ...welcomed(), level,
  skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] } });
const xp = (s: ParcelFarmState, id: SkillId) => skillsOf(s.skills).xp[id] ?? 0;
const near = (a: number, b: number) => expect(Math.abs(a - b)).toBeLessThan(0.001);

describe('dynamic_farm.json skills (SEN-C-754)', () => {
  it('ships the nine skills with the final plan\'s experience tables (skill-tables-v9), 20 levels, Mining 5 until the mine', () => {
    expect(Object.keys(k.list)).toEqual([...SKILLS]);
    expect(SKILLS).toEqual(['farming', 'ranching', 'foraging', 'fishing', 'cooking', 'pizza', 'crafting', 'mining', 'smelting']);
    expect(k.max_level).toBe(20);
    expect([k.decay, k.stuck_mult, k.first_xp]).toEqual([2, 3, 10]);
    // levels 2, 3, 5, 8, 10, 12, 15, 18, 20 as printed in §5 of the final plan
    const printed = (id: SkillId) => [2, 3, 5, 8, 10, 12, 15, 18, 20].map(l => k.list[id].xp[l - 2]);
    expect(printed('farming')).toEqual([72, 160, 430, 1200, 2100, 3600, 7900, 17000, 28000]);
    expect(printed('ranching')).toEqual([40, 91, 240, 670, 1200, 2100, 4500, 9500, 15000]);
    expect(printed('foraging')).toEqual([10, 23, 60, 160, 290, 500, 1100, 2300, 3900]);
    expect(printed('fishing')).toEqual([16, 37, 98, 270, 480, 820, 1800, 3800, 6300]);
    expect(printed('cooking')).toEqual([47, 110, 290, 790, 1400, 2400, 5200, 11000, 18000]);
    expect(printed('crafting')).toEqual([18, 41, 110, 300, 530, 920, 2100, 4300, 7000]);
    expect(printed('mining')).toEqual(printed('foraging'));
    expect(printed('smelting')).toEqual([30, 70, 180, 480, 800, 1250, 2300, 4100, 5800]);
    for (const id of SKILLS) expect(k.list[id].xp).toHaveLength(19);
    // R6: opening farm levels; Foraging and Mining earn from day one and show from 5 and 7; Smelting waits for the mine
    expect(Object.fromEntries(SKILLS.map(id => [id, [k.list[id].open ?? null, k.list[id].shown ?? null]]))).toEqual({
      farming: [1, null], ranching: [2, null], foraging: [1, 5], fishing: [2, null], cooking: [3, null], pizza: [1, null], crafting: [4, null],
      mining: [1, 7], smelting: [null, null] });
    expect(k.list.mining.max_level).toBe(5);
  });

  it('content levels and base experience: crops by the Farming graph, egg / milk / wool 3 / 6 / 6, a point a point of Energy, a fish 8, a dish 10', () => {
    // SEN-C-775 (R14): the twelve batch-2 crops join the graph (C-748 final §5–6).
    expect(k.farming).toEqual({ crop_carrot: 1, crop_wheat: 1, crop_potato: 1, crop_cabbage: 2, crop_corn: 2, crop_pumpkin: 5, crop_pineapple: 6,
      crop_sweet_potato: 6, crop_strawberry: 8, crop_melon: 10, crop_pea: 2, crop_lettuce: 3, crop_beet: 4, crop_tomato: 4, crop_soybean: 4,
      crop_onion: 5, crop_cotton: 7, crop_grape: 9, crop_chili: 11, crop_tea: 12, crop_sunflower: 14, crop_artichoke: 16,
      // SEN-C-780 (R41): the golden pumpkin, Farming 11.
      crop_golden_pumpkin: 11 });
    expect(k.products).toEqual({ egg: [1, 3], milk: [3, 6], wool: [6, 6] });
    // LOCK-02 review (SEN-Q-1231 / SEN-Q-1232): gathering is Foraging, breaking stone is Mining
    expect(k.gather).toEqual({ tree: ['foraging', 1], flower: ['foraging', 1], rock: ['mining', 1] });
    expect(k.clear).toEqual({ weed: ['foraging', 1], bush: ['foraging', 1], tree: ['foraging', 1], stone: ['mining', 1] });
    expect(k.fishing.xp).toBe(8);
    expect(Object.keys(k.fishing.fish)).toEqual(Object.keys(rules.fishing!.fish));
    expect(k.cooking).toEqual({ xp: 10, daily: 12, tiers: { 1: 1, 2: 3, 3: 10 } });
  });

  it('refuses malformed skills at load time', () => {
    const bad = (patch: (r: ParcelRules) => void) => () => { const r = structuredClone(rules); patch(r); return parseParcelRules(r); };
    expect(bad(r => { r.skills!.decay = 0; })).toThrow(/skills/);
    expect(bad(r => { delete (r.skills!.list as Partial<Record<SkillId, unknown>>).pizza; })).toThrow(/pizza/);
    expect(bad(r => { (r.skills!.list as Record<string, unknown>).baking = r.skills!.list.farming; })).toThrow(/skills.list/);
    expect(bad(r => { r.skills!.list.farming.xp = r.skills!.list.farming.xp.slice(0, 10); })).toThrow(/farming/);
    expect(bad(r => { r.skills!.list.farming.xp[3] = 1; })).toThrow(/farming/);   // not rising
    expect(bad(r => { r.skills!.list.mining.max_level = 30; })).toThrow(/mining/);
    expect(bad(r => { r.skills!.farming.crop_turnip = 1; })).toThrow(/crop_turnip/);
    expect(bad(r => { r.skills!.gather.tree = ['baking' as SkillId, 1]; })).toThrow(/gather/);
    expect(bad(r => { r.skills!.cooking.tiers.x = 1; })).toThrow(/tiers/);
    const { skills: _, ...none } = structuredClone(rules);
    // SEN-C-796: the fishing spots go by Fishing level, so they need skills; without them the pier is one spot.
    expect(() => parseParcelRules(none)).toThrow(/fishing\.spots/);
    delete none.fishing!.spots;
    const plain = parseParcelRules(none);
    // Without skills nothing is counted and no level needs a skill.
    const s = welcomed();
    onHarvest(plain, s, 'crop_carrot');
    expect(s.skills).toBeUndefined();
  });
});

describe('levels and the one decay rule (R2, R3, R11)', () => {
  it('each skill levels on its own table; 20 is the top, Mining stops at 5', () => {
    expect([0, 71.999, 72, 159, 160, 28000, 1e8].map(x => levelOfXp(k, 'farming', x))).toEqual([1, 1, 2, 2, 3, 20, 20]);
    expect([9, 10, 60, 3900].map(x => levelOfXp(k, 'mining', x))).toEqual([1, 2, 5, 5]);
    expect([9, 10, 60, 3900].map(x => levelOfXp(k, 'foraging', x))).toEqual([1, 2, 5, 20]);
    const s = farm(1, { farming: 3, ranching: 2 });
    expect(SKILLS.map(id => skillLevel(rules, s, id))).toEqual([3, 2, 1, 1, 1, 1, 1, 1, 1]);
  });

  it('1 ÷ (1 + (gap ÷ 2)²): 100 %, 80 %, 50 %, 31 %, 20 %, 10 % at gaps 0, 1, 2, 3, 4, 6; never more for higher content', () => {
    // All 20 levels of Farming content, as the full game will have them; a Lv15 farm (no next level, nothing stuck) sows them all.
    const full = structuredClone(rules);
    full.skills!.farming = { ...Object.fromEntries(Object.keys(rules.crops).map(id => [id, 1])), crop_carrot: 1, crop_wheat: 2, crop_potato: 3,
      crop_cabbage: 4, crop_corn: 5, crop_pumpkin: 7, crop_pineapple: 9, crop_sweet_potato: 1, crop_strawberry: 1, crop_melon: 20 };
    for (const [gap, share] of [[0, 1], [1, 0.8], [2, 0.5], [3, 1 / 3.25], [4, 0.2], [6, 0.1], [8, 1 / 17], [19, 1 / (1 + 90.25)]] as const) {
      const level = 1 + gap;
      const s = farm(15, { farming: level });
      expect(decayGap(full, s, 'farming', level, 1)).toBe(gap);
      near(xpFor(full, s, 'farming', 10, 1), 10 * share);
    }
    // doing higher content than one's level is no bonus: the gap is 0
    expect(decayGap(full, farm(15), 'farming', 2, 20)).toBe(0);
  });

  it('the gap counts only up to the newest content there is: nothing newer, the newest tier is not discounted', () => {
    // Farming content here (SEN-C-775): every level 1–12, 14 and 16 has a crop, the fruit trees 6, 10, 13 on a Lv15 farm. At Farming 4 the
    // newest is Lv4 (beet, tomato, soybean): a carrot is gap 3, corn 2, a beet 0.
    const top = farm(15);
    expect(decayGap(rules, top, 'farming', 4, 1)).toBe(3);
    expect(decayGap(rules, top, 'farming', 4, 2)).toBe(2);
    expect(decayGap(rules, top, 'farming', 4, 4)).toBe(0);
    expect(decayGap(rules, top, 'farming', 5, 1)).toBe(4);
    // Foraging and Mining have only level-1 content on the farm for now: never discounted.
    expect(decayGap(rules, top, 'foraging', 12, 1)).toBe(0);
    expect(decayGap(rules, top, 'mining', 5, 1)).toBe(0);
    // Fishing at 6: the newest fish below it are Lv5 (mackerel, trout; SEN-C-775: on the Carbon Rod, sold from Fishing 5).
    expect(decayGap(rules, farm(15, { fishing: 6 }), 'fishing', 6, 1)).toBe(4);
    // Below Fishing 5 the Carbon Rod is not sold, so a save at Fishing 4 has perch and bass (3) as its newest.
    expect(decayGap(rules, farm(15, { fishing: 4 }), 'fishing', 6, 1)).toBe(2);
    // Cooking tiers 1 / 3 / 10, with the kitchen upgrades bought (a Lv2 farm: no processing building's blueprint yet, SEN-C-777).
    const lv2 = farm(2);
    const kitchen = { ...lv2, kitchen: { ...lv2.kitchen, upgrades: { spice_rack: T0, extension: T0 } } };
    expect(decayGap(rules, kitchen, 'cooking', 4, 1)).toBe(2);
    expect(decayGap(rules, kitchen, 'cooking', 12, 3)).toBe(7);
    // SEN-C-777 (R3): processing recipes are cooking content too: on a Lv15 farm every level 1–17 but 16's has one (Cooking 4: the flour
    // sack, 4), so Cooking 4 doing Lv1 is gap 3 and Cooking 12 doing Lv3 gap 9.
    expect(decayGap(rules, top, 'cooking', 4, 1)).toBe(3);
    expect(decayGap(rules, top, 'cooking', 12, 3)).toBe(9);
  });

  it('R3: content the farm cannot do yet (its level, a building, a rod, a kitchen upgrade) does not count; the newest it can is not discounted', () => {
    // SEN-C-775: seeds sell by Farming level, so the farm level no longer holds a crop back: Farming 8 on a Lv4 farm has the strawberry (8).
    expect(decayGap(rules, farm(4, { farming: 8 }), 'farming', 8, 5)).toBe(3);
    // A fruit tree waits for its farm level: Farming 13 on a Lv12 farm, the avocado tree (13) is not yet there, tea (12) is the newest.
    const lv12 = farm(12, { farming: 13 });
    expect(decayGap(rules, lv12, 'farming', 13, 12)).toBe(0);
    const tea = { ...lv12, skills: { ...lv12.skills!, firsts: ['crop_tea'] } };
    onHarvest(rules, tea, 'crop_tea');
    expect(xp(tea, 'farming')).toBe(xpAt('farming', 13) + 7);   // its 7 sowing Energy, not 80 %
    expect(decayGap(rules, farm(13, { farming: 13 }), 'farming', 13, 12)).toBe(1);
    // An avocado tree standing on a lower farm counts.
    const planted = { ...lv12, buildings: [...lv12.buildings, { id: 9, type: 'avocado_tree', model: 'avocado_tree', x: 30, y: 30, width: 2, depth: 2,
      rotation: 0, built_at: T0 }] };
    expect(decayGap(rules, planted, 'farming', 13, 12)).toBe(1);
    // Ranching 6 on a Lv2 farm: the barn's and sheep pen's blueprints wait for Lv3 and Lv5 (SEN-C-775), so the egg (1) is the newest and
    // milk (3) is not discounted; once the pen stands, wool is the newest.
    const lv2 = farm(2, { ranching: 6 });
    expect(decayGap(rules, lv2, 'ranching', 6, 3)).toBe(0);
    const pen = { ...lv2, buildings: [...lv2.buildings, { id: 9, type: 'sheep_pen', model: 'sheep_pen', x: 30, y: 30, width: 6, depth: 6, rotation: 0, built_at: T0 }] };
    expect(decayGap(rules, pen, 'ranching', 6, 3)).toBe(3);
    // Fishing 19 on a Lv1 farm (SEN-C-775: tackle sells by Fishing level, not the farm level): the salmon (19) on a Carbon Rod with a
    // Spinner is the newest. Without the skill for the tackle (a save at Fishing 4 asked about level 19) only what needs none counts.
    const angler = farm(1, { fishing: 19 });
    expect(decayGap(rules, angler, 'fishing', 19, 13)).toBe(6);
    expect(decayGap(rules, farm(1, { fishing: 4 }), 'fishing', 19, 3)).toBe(0);
    // Cooking 12 without the kitchen wing: tier 3 (10) waits for it, tier 2 (3) is the newest (a Lv2 farm: no processing yet, SEN-C-777).
    expect(decayGap(rules, farm(2), 'cooking', 12, 3)).toBe(0);
    // SEN-C-777: a processing building counts from its blueprint's level or once it stands: a Lv3 farm has the mill's recipes (1–6) but not
    // the oven's (5–13); Cooking 6 doing Lv1 is gap 5. Crafting on a Lv4 farm: the workbench's tools at Crafting 1 and 2 (the loom waits for
    // Lv9, the candle is Crafting 10), so Crafting 5 doing Lv1 is gap 1; once a loom stands its yarn (4) and cloth (5) count.
    expect(decayGap(rules, farm(3), 'cooking', 6, 1)).toBe(5);
    expect(decayGap(rules, farm(4), 'crafting', 5, 1)).toBe(1);
    const loom = { ...farm(4), buildings: [{ id: 9, type: 'loom', model: 'loom', x: 30, y: 30, width: 3, depth: 3, rotation: 0, built_at: T0 }] };
    expect(decayGap(rules, loom, 'crafting', 5, 1)).toBe(4);
  });

  it('SEN-C-853 (R3): a recipe needing a rare material with no source now does not count; it counts again once one exists', () => {
    // A Lv4 farm with its workbench blueprint: the amber lamp (9), bell chime (10) and pearl hairpin (11) are open from farm Lv4, but
    // Foraging and Ranching have no content at Lv8 or up (where amber and the lucky bell drop), and at Fishing 1 the Carbon Rod is not
    // sold, so no spot from Lv8 (pearls) is in reach. Crafting 9 doing Lv1: the newest is the fish trap (2), so the gap is 1, not 8 from
    // the amber lamp. At Crafting 13 the beeswax candle (10, a workbench recipe, not a rare material) is the newest, not the hairpin (11).
    const lv4 = farm(4, { crafting: 13 });
    expect(decayGap(rules, lv4, 'crafting', 9, 1)).toBe(1);
    expect(decayGap(rules, lv4, 'crafting', 13, 1)).toBe(9);
    // Fishing 9: the Carbon Rod is sold, the Lv9 spot drops pearls, so the hairpin (11) counts again.
    expect(decayGap(rules, farm(4, { crafting: 13, fishing: 9 }), 'crafting', 13, 1)).toBe(10);
    // Foraging content at Lv8 (here a flower, in a copy of the rules) gives amber a source: the amber lamp (9) counts again.
    const amber = structuredClone(rules);
    amber.skills!.gather = { ...amber.skills!.gather, flower: ['foraging', 8] };
    expect(decayGap(amber, lv4, 'crafting', 9, 1)).toBe(8);
    // Without rare rules nothing is held back.
    const plain = structuredClone(rules);
    delete plain.rare;
    expect(decayGap(plain, lv4, 'crafting', 13, 1)).toBe(10);
    // XP follows the same gap: Crafting 13 making a Lv1 tool gets 10 ÷ (1 + (9 ÷ 2)²), not 10 ÷ (1 + (10 ÷ 2)²).
    near(xpFor(rules, lv4, 'crafting', 10, 1), 10 / (1 + (9 / 2) ** 2));
  });

  it('R4: below the next farm level\'s need the skill is not discounted and earns ×3; at the need it decays again', () => {
    // Lv2 → Lv3 needs Farming 2: at Farming 1 a carrot earns 3 × 3.
    near(xpFor(rules, farm(2, { farming: 1 }), 'farming', 3, 1), 9);
    // Lv4 → 5 needs Farming 4: at Farming 3 a carrot is gap 0 ×3 even though Farming 3 would discount it.
    near(xpFor(rules, farm(4, { farming: 3 }), 'farming', 3, 1), 9);
    // at the need: back to the decay (Farming 4, newest reachable Lv4 since SEN-C-775: carrot gap 3, 1 ÷ 3.25)
    near(xpFor(rules, farm(4, { farming: 4 }), 'farming', 3, 1), 3 / 3.25);
    // a skill the next level does not ask for is not stuck
    near(xpFor(rules, farm(2, { foraging: 1 }), 'foraging', 2, 1), 2);
  });

  it('R2: the first harvest of a crop and the first dish of a recipe give 10 more, once, not decayed or tripled', () => {
    const s = farm(1);
    onHarvest(rules, s, 'crop_carrot');
    expect(xp(s, 'farming')).toBe(3 + 10);   // Lv1 → 2 needs no skill: 3 for the carrot (sow 3 Energy), 10 for the first
    onHarvest(rules, s, 'crop_carrot');
    expect(xp(s, 'farming')).toBe(16);
    onHarvest(rules, s, 'crop_wheat');
    expect(xp(s, 'farming')).toBe(16 + 2 + 10);
    expect(skillsOf(s.skills).firsts).toEqual(['crop_carrot', 'crop_wheat']);
    const stuck = farm(2);
    onHarvest(rules, stuck, 'crop_potato');
    expect(xp(stuck, 'farming')).toBe(3 * 3 + 10);
  });

  it('experience keeps three decimals (no random rounding), and a save reads malformed parts as nothing', () => {
    const s = farm(15, { farming: 3 });
    onHarvest(rules, s, 'crop_carrot');   // newest reachable Lv3 (lettuce, SEN-C-775): gap 2 → 3 × 0.5 + 10
    expect(xp(s, 'farming')).toBe(160 + 11.5);
    earn(rules, s, 'farming', 1, 1);
    expect(xp(s, 'farming')).toBe(172);
    expect(skillsOf({ xp: { farming: -1, fishing: 'a', mining: 4.5, baking: 3 }, firsts: ['x', 'x', 3], cook_day: 'bad', cooked_today: 2 }))
      .toEqual({ xp: { mining: 4.5 }, firsts: ['x'] });
    expect(skillsOf(null)).toEqual({ xp: {}, firsts: [] });
    expect(withEconomy({ ...welcomed(), skills: { xp: { farming: 5 }, firsts: [] } }).skills).toEqual({ xp: { farming: 5 }, firsts: [] });
    expect(withEconomy(welcomed()).skills).toBeUndefined();
  });
});

describe('each action trains its own skill (R1, R2, R5)', () => {
  const ME = { parcel_id: PARCEL };
  const obj = (model: string, cell: string) => `${PARCEL}:outer-groves-v2:${model}:${cell}:0`;
  const run = (s: ParcelFarmState, commands: FarmCommand[], now = T0) => {
    const out = applyFarmCommands(rules, s, commands, now, ME);
    if (!out.ok) throw new Error(`${out.code} ${JSON.stringify(out.detail)}`);
    return out.state;
  };

  it('Farming: a harvested cell gives its crop\'s sowing Energy; tilling, sowing and watering give none', () => {
    let s = run(farm(1), [{ type: 'till', cell: '1,1' }, { type: 'till', cell: '2,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' },
      { type: 'sow', cell: '2,1', crop: 'crop_carrot' }]);
    expect(xp(s, 'farming')).toBe(0);
    s.crops['1,1'] = { ...s.crops['1,1'], watered_at: T0, ripe_at: T0 };
    s.crops['2,1'] = { ...s.crops['2,1'], watered_at: T0, ripe_at: T0 };
    s = run(s, [{ type: 'harvest', cell: '1,1' }, { type: 'harvest', cell: '2,1' }]);
    expect(xp(s, 'farming')).toBe(3 + 10 + 3);
    expect(SKILLS.filter(id => id !== 'farming').every(id => xp(s, id) === 0)).toBe(true);
  });

  it('Foraging and Mining (LOCK-02 review): trees and flowers are Foraging, rocks and yard stones Mining, a point a point of Energy', () => {
    const s = run(farm(1), [{ type: 'gather', object: obj('wild_pz_tree_20', '41,7') }, { type: 'gather', object: obj('wild_pz_flower_23', '40,9') },
      { type: 'gather', object: obj('wild_pz_rock_08', '42,9') }]);
    expect([xp(s, 'foraging'), xp(s, 'mining')]).toEqual([3 + 2, 2]);
    const y = run(farm(1), [{ type: 'clear_obstacle', cell: '2,2', role: 'weed' }, { type: 'clear_obstacle', cell: '3,2', role: 'tree' },
      { type: 'clear_obstacle', cell: '4,2', role: 'stone' }, { type: 'clear_obstacle', cell: '5,2' }]);
    // an old client's clearing names no kind: no experience (and its plain 2 Energy)
    expect([xp(y, 'foraging'), xp(y, 'mining')]).toEqual([2 + 3, 2]);
    const t = farm(1);
    onGather(rules, t, 'rock', 2);
    onClear(rules, t, 'bush', 2);
    onClear(rules, t, undefined, 2);
    expect([xp(t, 'foraging'), xp(t, 'mining')]).toEqual([2, 2]);
  });

  it('Ranching: a laid egg picked up gives 3, a milk 6, wool 6; feeding gives none', () => {
    const s = farm(4);
    onPickUp(rules, s, 'egg');
    expect(xp(s, 'ranching')).toBe(3);   // Lv4 → 5 asks no Ranching: not stuck, the egg is the newest content (no decay)
    const lv3 = farm(3);
    onPickUp(rules, lv3, 'egg');
    expect(xp(lv3, 'ranching')).toBe(9);   // Lv3 → 4 asks Ranching 3: stuck, ×3
    const lv5 = farm(5, { ranching: 2 });
    onPickUp(rules, lv5, 'milk');
    // Lv5 → 6 needs Ranching 7: stuck, 6 × 3
    expect(xp(lv5, 'ranching')).toBe(xpAt('ranching', 2) + 18);
    onPickUp(rules, lv5, 'crop_carrot');
    expect(xp(lv5, 'ranching')).toBe(xpAt('ranching', 2) + 18);
  });

  it('Fishing: a landed fish gives 8; Cooking: a dish 10, the first 12 of a player day; the first of each recipe 10 more', () => {
    const s = farm(15);
    onLanded(rules, s, 'fish_crucian');
    expect(xp(s, 'fishing')).toBe(8);
    for (let i = 0; i < 13; i++) onDish(rules, s, i === 0 ? 'carrot_cake' : 'grilled_fish', 1, T0 + i);
    // carrot cake first (10 + 10), grilled fish first (10 + 10), 10 more at full rate until 12, the 13th only counts
    expect(skillLevel(rules, s, 'cooking')).toBeGreaterThan(1);
    const c = skillsOf(s.skills);
    expect(c.cooked_today).toBe(13);
    expect(c.firsts).toEqual(['cook:carrot_cake', 'cook:grilled_fish']);
    const total = xp(s, 'cooking');
    onDish(rules, s, 'grilled_fish', 1, T0 + 100);
    expect(xp(s, 'cooking')).toBe(total);
    onDish(rules, s, 'grilled_fish', 1, T0 + 86_400_000);   // the next player day counts again
    expect(xp(s, 'cooking')).toBeGreaterThan(total);
    expect(skillsOf(s.skills).cooked_today).toBe(1);
  });
});

describe('R6 the opening order', () => {
  const SPOT: [number, number] = [2.21, 6.3];   // SEN-C-796: on the Dock (Fishing 1)
  it('Fishing opens at farm Lv2: below it a cast is refused CONDITION_NOT_MET and nothing changes', () => {
    const s = { ...farm(1), bag: { rod_starter: 1 } };
    expect(applyFarmCommands(rules, s, [{ type: 'cast_line', bait: null, spot: SPOT }], T0, { parcel_id: PARCEL }))
      .toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 2, skill: 'fishing' } });
    expect(applyFarmCommands(rules, { ...s, level: 2 }, [{ type: 'cast_line', bait: null, spot: SPOT }], T0, { parcel_id: PARCEL }).ok).toBe(true);
  });

  it('Cooking opens at farm Lv3; the coop\'s hens (Ranching) at Lv2; Smelting not yet', () => {
    const home = applyFarmCommands(rules, { ...farm(2), bag: { crop_carrot: 2 } },
      [{ type: 'place_house', x: 9, y: 9 }], T0);
    if (!home.ok) throw new Error(home.code);
    expect(applyFarmCommands(rules, home.state, [{ type: 'cook', stove: 1, recipe: 'carrot_cake' }], T0))
      .toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 2, min_level: 3, skill: 'cooking' } });
    expect(applyFarmCommands(rules, { ...home.state, level: 3 }, [{ type: 'cook', stove: 1, recipe: 'carrot_cake' }], T0).ok).toBe(true);
    // SEN-C-776 (R25): the coop's blueprint comes from the start; a coop built at Lv1 stays empty until Ranching opens at Lv2.
    const coop = applyFarmCommands(rules, { ...farm(1), bag: { wood: 8, stone: 4 } }, [{ type: 'place_building', building: 'coop', x: 20, y: 20, rotation: 0 }], T0);
    if (!coop.ok) throw new Error(coop.code);
    expect(coop.state.buildings[0].animals).toEqual([]);
    expect(applyFarmCommands(rules, coop.state, [{ type: 'buy_animal', building: 1 }], T0))
      .toEqual({ ok: false, index: 0, code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 2, skill: 'ranching' } });
    // At Lv2 the hens are open: the coop can buy (SEN-C-816: it still goes down empty; Lv2's hen comes into the bag, livestock_bag.test.ts).
    const two = applyFarmCommands(rules, { ...farm(2), bag: { wood: 8, stone: 4 } }, [{ type: 'place_building', building: 'coop', x: 20, y: 20, rotation: 0 },
      { type: 'buy_animal', building: 1 }], T0);
    expect(two.ok && two.state.bag_animals).toEqual({ coop: ['hen_brown'] });
    expect(openRefusal(rules, farm(15), 'smelting')).toEqual({ code: 'CONDITION_NOT_MET', detail: { level: 15, min_level: null, skill: 'smelting' } });
    expect(openRefusal(rules, farm(1), 'foraging')).toBeNull();
    expect(openRefusal(rules, farm(1), 'mining')).toBeNull();
  });
});

/**
 * 客户端和服务端同一套技能规则：tests/dynamic_farm/fixtures/skill_cases.json（server/tools/gen_skill_cases.ts 生成）的每个用例在这里
 * 按服务端跑，在 tests/dynamic_farm/test_parcel_skills.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('the client runs the same skill cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'skill_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(15));
  for (const c of shared.cases) {
    it(c.name, () => {
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: shared.parcel_id });
      expect(r.ok ? { ok: true, level: r.state.level, skills: r.state.skills ?? null, bag: r.state.bag }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
    });
  }
});
