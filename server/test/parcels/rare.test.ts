/**
 * SEN-C-780 动态农场第 7 批（C-748 最终版第 12 节 R41；所有者 SEN-Q-1201 选 A）：高等级行动掉稀有材料（内容 8 级 1% … 20 级 4%）、150 次之内必掉、
 * 5 种稀有材料、金南瓜、工作台反复做的高级产物和一次性工具。客户端用同一份 rare_cases.json（tests/dynamic_farm/test_rare.gd）。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, withEconomy, type BuildingState, type FarmCommand, type FarmContext,
  type ParcelFarmState } from '../../src/parcels/farm.js';
import { farmFor, saveFor } from '../../src/parcels/plots.js';
import { makeableGoods } from '../../src/parcels/processing.js';
import { basisPoints, isRare, rareItem, rareOf, rollRare, untilSure } from '../../src/parcels/rare.js';
import { rollsView, withRollKey } from '../../src/parcels/rolls.js';
import { loadParcelRules, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';
import { SKILLS, type SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const q = rules.rare!;
const T0 = Date.UTC(2026, 11, 14, 4);
const HOUR = 3_600_000;
/** SEN-C-848: a fixed 32-byte roll key (rolls.ts) numbered n, for repeatable tests. */
const KEY = (n: number) => createHash('sha256').update(`test-key-${n}`).digest('hex');
const xpAt = (id: SkillId, level: number) => level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2];
const at = (skills: Partial<Record<SkillId, number>>, bag: Record<string, number> = {}, change: Partial<ParcelFarmState> = {}): ParcelFarmState => ({
  ...welcome(rules, emptyFarm(), T0 - HOUR)!, level: 12, coins: 500, bag: { hoe_starter: 1, pail: 1, ...bag }, tilled: ['1,1', '2,1', '3,1'], pail_water: 3,
  skills: { xp: Object.fromEntries(Object.entries(skills).map(([id, n]) => [id, xpAt(id as SkillId, n!)])), firsts: [] }, ...change });
const ripe = (crop: string, cells: string[]) => Object.fromEntries(cells.map(cell => [cell, { crop, planted_at: T0 - 9 * HOUR, ripe_at: T0 - HOUR, watered_at: T0 - 9 * HOUR }]));
function run(state: ParcelFarmState, commands: FarmCommand[], ctx?: FarmContext, now = T0): ParcelFarmState {
  const out = applyFarmCommands(rules, state, commands, now, ctx);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
}
describe('dynamic_farm.json rare materials (SEN-C-780, R41)', () => {
  it('content Lv8 1%, a quarter point a level, Lv20 4%; the 150th try always gives one; five materials, one a skill', () => {
    expect(q).toEqual({ min_content: 8, base_percent: 1, step_percent: 0.25, pity: 150,
      items: { farming: 'gold_seed', fishing: 'pearl', foraging: 'amber', ranching: 'lucky_bell', mining: 'gem_rough' } });
    // §12's table, in basis points.
    expect([8, 10, 12, 14, 16, 18, 20].map(c => basisPoints(q, 20, c))).toEqual([100, 150, 200, 250, 300, 350, 400]);
    expect([1, 7].map(c => basisPoints(q, 20, c))).toEqual([0, 0]);
    expect(basisPoints(q, 20, 25)).toBe(400);
    // Pizza (SEN-C-745 decision 5), cooking, crafting and smelting drop none.
    expect(SKILLS.filter(id => rareItem(rules, id) !== undefined)).toEqual(['farming', 'ranching', 'foraging', 'fishing', 'mining']);
    // Rare materials do not sell and are not sold.
    for (const item of Object.values(q.items)) {
      expect(isRare(rules, item!)).toBe(true);
      expect(rules.economy.sell_prices[item!], item).toBeUndefined();
      expect(rules.economy.buy_prices[item!], item).toBeUndefined();
    }
  });

  it('what drops them today: gold seeds from the Farming content of Lv8 and up, pearls from the spots of Lv9 and up', () => {
    const k = rules.skills!;
    // §12: strawberry, grape, melon, chili, tea, sunflower, artichoke, golden pumpkin, apple, avocado.
    const crops = Object.entries(k.farming).filter(([, n]) => n >= q.min_content).map(([id]) => id).sort();
    expect(crops).toEqual(['crop_artichoke', 'crop_chili', 'crop_golden_pumpkin', 'crop_grape', 'crop_melon', 'crop_strawberry', 'crop_sunflower',
      'crop_tea']);
    const trees = Object.entries(rules.buildings).filter(([, b]) => (b.fruit?.farming ?? 0) >= q.min_content).map(([id]) => id);
    expect(trees).toEqual(['apple_tree', 'avocado_tree']);
    // The night rail (Lv9) and up: all of them need the carbon rod.
    const spots = rules.fishing!.spots!.filter(s => s.fishing >= q.min_content);
    expect(spots.map(s => s.id)).toEqual(['night_rail', 'reed_corner', 'worm_bank', 'deep_channel', 'eel_rocks', 'salmon_point']);
    expect(spots.every(s => s.rod === 'rod_carbon')).toBe(true);
    // Eggs, milk and wool, the outer trees, flowers, rocks and the yard are below Lv8: no amber, lucky bell or rough gem yet.
    expect(Object.values(k.products).every(([n]) => n < q.min_content)).toBe(true);
    expect([...Object.values(k.gather), ...Object.values(k.clear)].every(([, n]) => n < q.min_content)).toBe(true);
  });

  it('the golden pumpkin and what the rare materials make (§6, §12)', () => {
    expect(rules.crops.crop_golden_pumpkin).toEqual({ seed: 'gold_seed', grow_seconds: 4 * 3600, yield: 1, energy: 5 });
    expect(rules.skills!.farming.crop_golden_pumpkin).toBe(11);
    expect(rules.economy.sell_prices.crop_golden_pumpkin).toBe(300);
    expect(rules.processing!.recipes.golden_pumpkin_pie).toEqual({ building: 'oven', items: { egg: 1, crop_golden_pumpkin: 1, wheat_flour: 1 },
      seconds: 7200, level: 12 });
    const c = rules.processing!.crafts!;
    // Made again and again (no `nth`): one rare material each.
    expect(c.amber_lamp).toEqual({ items: { amber: 1 }, min_level: 4, crafting: 9, xp: 2 });
    expect(c.bell_chime).toEqual({ items: { lucky_bell: 1 }, min_level: 4, crafting: 10, xp: 2 });
    expect(c.pearl_hairpin).toEqual({ items: { pearl: 1 }, min_level: 4, crafting: 11, xp: 2 });
    expect([rules.economy.sell_prices.amber_lamp, rules.economy.sell_prices.bell_chime, rules.economy.sell_prices.pearl_hairpin]).toEqual([260, 240, 280]);
    // Once only (batch 4's tool table).
    expect(c.gold_bell_collar).toEqual({ items: { stone: 10, lucky_bell: 3 }, min_level: 8, crafting: 10, xp: 300, nth: 1 });
    expect(c.rod_pearl).toEqual({ items: { wood: 20, pearl: 4 }, min_level: 8, crafting: 12, xp: 350, nth: 1 });
    expect(c.gold_sickle).toEqual({ items: { wood: 20, iron_ingot: 10, gold_seed: 4 }, min_level: 11, crafting: 13, xp: 400, nth: 1 });
  });

  it('refuses malformed rare rules at load time', () => {
    const bad = (change: (r: ParcelRules) => void) => () => {
      const r = structuredClone(rules);
      change(r);
      return parseParcelRules(r);
    };
    expect(bad(() => {})).not.toThrow();
    expect(bad(r => { r.rare!.min_content = 0; })).toThrow(/rare/);
    expect(bad(r => { r.rare!.min_content = 21; })).toThrow(/rare/);
    expect(bad(r => { r.rare!.pity = 0; })).toThrow(/rare/);
    expect(bad(r => { r.rare!.base_percent = -1; })).toThrow(/rare/);
    expect(bad(r => { r.rare!.step_percent = 10; })).toThrow(/100%/);
    expect(bad(r => { r.rare!.items = {}; })).toThrow(/rare/);
    expect(bad(r => { (r.rare!.items as Record<string, string>).pizza = 'cheese_gem'; })).toThrow(/rare\.items\.pizza/);
    expect(bad(r => { r.rare!.items.fishing = 'gold_seed'; })).toThrow(/rare\.items\.fishing/);
    expect(bad(r => { r.economy.sell_prices.pearl = 50; })).toThrow(/不能卖钱/);
    const { rare: _, ...none } = structuredClone(rules);
    const plain = parseParcelRules(none);
    const s = at({ farming: 8 }, {}, { crops: ripe('crop_strawberry', ['1,1']) });
    // Without `rare` nothing is rolled or counted.
    const out = applyFarmCommands(plain, s, [{ type: 'harvest', cell: '1,1' }], T0);
    expect(out.ok && out.state.rare).toBeUndefined();
    expect(run(s, [{ type: 'harvest', cell: '1,1' }]).rare).toEqual({ since: { gold_seed: 1 }, rolls: 1 });
  });
});

describe('the rolls and the pity (R41)', () => {
  /** A save with the roll key numbered `salt` (the server's, SEN-C-848 rolls.ts). */
  const salted = (salt: number) => ({ ...withEconomy(emptyFarm()), roll_key: KEY(salt) }) as ParcelFarmState;
  const SERVER = { parcel: 'p-1', keyed: true };
  /** n tries at content `content` on a save keyed with `salt`: drops, and the longest run of tries up to and including a drop. */
  function tries(content: number, n: number, salt: number, r: ParcelRules = rules) {
    const s = salted(salt);
    let drops = 0, run = 0, longest = 0;
    for (let i = 0; i < n; i++) {
      run += 1;
      if (rollRare(r, s, 'farming', content, 1, SERVER)) {
        drops += 1;
        longest = Math.max(longest, run);
        run = 0;
      }
    }
    return { drops, longest, bag: s.bag.gold_seed ?? 0, state: rareOf(s.rare) };
  }
  /** Drops a try with the pity: 1 / E[tries to a drop], E = (1 − (1 − p)^N) / p. */
  const withPity = (p: number, n: number) => p / (1 - (1 - p) ** n);
  /** The shipped rules with a try's chance set to `percent` at every level. */
  const flat = (percent: number) => {
    const r = structuredClone(rules);
    r.rare!.base_percent = percent;
    r.rare!.step_percent = 0;
    return r;
  };

  it('fixed salts, 200,000 tries a level: the rate is §12\'s, with the pity on top, never past 150', () => {
    for (const [content, p] of [[8, 0.01], [12, 0.02], [16, 0.03], [20, 0.04]] as const) {
      const n = 200_000;
      const { drops, longest, bag } = tries(content, n, 780 + content);
      const expected = withPity(p, q.pity) * n;
      // Three standard deviations of a binomial count around the expectation.
      expect(Math.abs(drops - expected), `content ${content}: ${drops} vs ${expected.toFixed(0)}`).toBeLessThan(3 * Math.sqrt(expected));
      expect(longest).toBeLessThanOrEqual(150);
      expect(bag).toBe(drops);
    }
    // Without the pity (made unreachable) the rate is the table's, exactly within the same bounds.
    const free = structuredClone(rules);
    free.rare!.pity = 100_000;
    const { drops } = tries(14, 200_000, 99, free);
    expect(Math.abs(drops - 5000)).toBeLessThan(3 * Math.sqrt(5000));
  });

  it('the pity: at 0.01% a try, still one every 150th', () => {
    const r = flat(0.01);
    const s = salted(7);
    expect(untilSure(r, s, 'gold_seed')).toBe(150);
    let got = 0;
    for (let i = 1; i <= 149; i++) got += rollRare(r, s, 'farming', 8, 1, SERVER);
    // This salt rolls nothing below 1 of 10,000 in its first 149 tries.
    expect(got).toBe(0);
    expect(rareOf(s.rare).since.gold_seed).toBe(149);
    expect(untilSure(r, s, 'gold_seed')).toBe(1);
    expect(rollRare(r, s, 'farming', 8, 1, SERVER)).toBe(1);
    expect(rareOf(s.rare)).toEqual({ since: {}, rolls: 150 });
    expect(untilSure(r, s, 'gold_seed')).toBe(150);
    // At 100% every try gives one; below Lv8 and for Cooking nothing is rolled or counted.
    const all = flat(100);
    expect(rollRare(all, s, 'fishing', 9, 3, SERVER)).toBe(3);
    expect(rollRare(all, s, 'fishing', 7, 3, SERVER)).toBe(0);
    expect(rollRare(all, s, 'cooking', 12, 3, SERVER)).toBe(0);
    expect(s.bag.pearl).toBe(3);
    expect(rareOf(s.rare).rolls).toBe(153);
    expect(untilSure(rules, s, 'wood')).toBeNull();
  });

  it('V-2962: a roll is the save\'s, so sending the same batch again rolls the same; the server rolls nothing before the salt', () => {
    // The same save and roll count give the same roll; another salt another.
    const a = salted(12345), b = salted(12345), c = salted(54321);
    const seq = (s: ParcelFarmState) => Array.from({ length: 2000 }, () => rollRare(rules, s, 'farming', 20, 1, SERVER)).join('');
    expect(seq(a)).toBe(seq(b));
    expect(seq(a)).not.toBe(seq(c));
    // On the live server (keyed_rolls) a save without its key yet rolls and counts nothing; the stand-in without a key uses the parcel.
    const unsalted = withEconomy(emptyFarm());
    expect(rollRare(flat(100), unsalted, 'farming', 8, 5, SERVER)).toBe(0);
    expect(unsalted.rare).toBeUndefined();
    expect(rollRare(flat(100), unsalted, 'farming', 8, 1, { parcel: 'p-1' })).toBe(1);
  });

  it('SEN-C-848 the key: set once, kept, never shown to the client; C-780\'s 32-bit salt is no longer read', () => {
    const s = withEconomy(emptyFarm());
    expect(withRollKey(s, () => KEY(1))).toBe(true);
    expect(s.roll_key).toBe(KEY(1));
    expect(withRollKey(s, () => KEY(2))).toBe(false);
    expect(s.roll_key).toBe(KEY(1));
    expect(rollsView(structuredClone(s)).roll_key).toBeUndefined();
    expect(s.roll_key).toBe(KEY(1));
    // A malformed key is replaced; a source giving a malformed one is a bug.
    const bad = { ...withEconomy(emptyFarm()), roll_key: 'abc' } as ParcelFarmState;
    expect(withRollKey(bad, () => KEY(3))).toBe(true);
    expect(bad.roll_key).toBe(KEY(3));
    expect(() => withRollKey(withEconomy(emptyFarm()), () => 'ABC')).toThrow();
    expect(rareOf({ since: {}, rolls: 3 })).toEqual({ since: {}, rolls: 3 });
  });

  it('a malformed save reads as nothing rolled yet', () => {
    expect(rareOf(undefined)).toEqual({ since: {}, rolls: 0 });
    expect(rareOf({ since: { gold_seed: 12, pearl: -1, amber: 1.5, 'BAD ID': 3, lucky_bell: 0 }, rolls: 'x' })).toEqual({ since: { gold_seed: 12 }, rolls: 0 });
    expect(withEconomy({ ...emptyFarm(), rare: { since: { pearl: 3 }, rolls: 9, salt: 4 } } as ParcelFarmState).rare).toEqual({ since: { pearl: 3 }, rolls: 9 });
    expect(withEconomy({ ...emptyFarm(), roll_key: KEY(1) }).roll_key).toBe(KEY(1));
    expect(withEconomy({ ...emptyFarm(), roll_key: KEY(1).toUpperCase() }).roll_key).toBeUndefined();
    expect(withEconomy({ ...emptyFarm(), roll_key: 7 } as unknown as ParcelFarmState).roll_key).toBeUndefined();
    expect(withEconomy({ ...emptyFarm(), rare: 'x' } as unknown as ParcelFarmState).rare).toEqual({ since: {}, rolls: 0 });
    expect(withEconomy(emptyFarm()).rare).toBeUndefined();
  });

  it('the pity and the roll key go with the player, not the parcel (plots.ts PLOT_FIELDS)', () => {
    const s = { ...at({ farming: 8 }), rare: { since: { gold_seed: 77 }, rolls: 200 }, roll_key: KEY(9) } as ParcelFarmState;
    const save = saveFor(null, 'p-1', s);
    expect((save as unknown as Record<string, unknown>).rare).toEqual({ since: { gold_seed: 77 }, rolls: 200 });
    expect((save as unknown as Record<string, unknown>).roll_key).toBe(KEY(9));
    expect(save.plots[0]).not.toHaveProperty('roll_key');
    expect(farmFor(save, 'p-1')).toMatchObject({ rare: { since: { gold_seed: 77 }, rolls: 200 }, roll_key: KEY(9) });
  });
});

describe('the actions roll on the live server (FarmContext.keyed_rolls)', () => {
  const live: FarmContext = { parcel_id: 'p-1', keyed_rolls: true };
  /** Every try gives one (100%) or none (0.01% and the pity out of reach). */
  const lucky = (() => { const r = structuredClone(rules); r.rare!.base_percent = 100; r.rare!.step_percent = 0; return r; })();
  const unlucky = (() => { const r = structuredClone(rules); r.rare!.base_percent = 0.01; r.rare!.step_percent = 0; r.rare!.pity = 100_000; return r; })();
  const runWith = (r: ParcelRules, state: ParcelFarmState, commands: FarmCommand[]): ParcelFarmState => {
    const out = applyFarmCommands(r, state, commands, T0, live);
    if (!out.ok) throw new Error(`${out.code} @${out.index}`);
    return out.state;
  };

  it('a harvested cell: one try each; a carrot none', () => {
    const s = at({ farming: 16 }, {}, { crops: { ...ripe('crop_artichoke', ['1,1', '2,1']), ...ripe('crop_carrot', ['3,1']) }, roll_key: KEY(7) });
    const out = runWith(lucky, s, ['1,1', '2,1', '3,1'].map(cell => ({ type: 'harvest', cell })));
    expect(out.bag.gold_seed).toBe(2);
    expect(out.rare).toEqual({ since: {}, rolls: 2 });
    expect(runWith(unlucky, s, ['1,1', '2,1', '3,1'].map(cell => ({ type: 'harvest', cell }))).rare).toEqual({ since: { gold_seed: 2 }, rolls: 2 });
  });

  it('a fruit tree: a try a fruit (four avocados hanging twice, eight)', () => {
    const tree: BuildingState = { id: 9, type: 'avocado_tree', model: 'avocado_tree', x: 20, y: 20, width: 2, depth: 2, rotation: 0,
      built_at: T0 - 30 * 24 * HOUR, fruit_day: Math.floor(T0 / 86_400_000) - 10 };
    const out = runWith(unlucky, at({ farming: 13 }, {}, { buildings: [tree], roll_key: KEY(7) }), [{ type: 'pick_fruit', building: 9 }]);
    expect(out.bag.fruit_avocado).toBe(8);
    expect(out.rare).toEqual({ since: { gold_seed: 8 }, rolls: 8 });
  });

  it('a cast at the night rail: settled after the bite rolls for a pearl, reeled in before it does not', () => {
    const cast = (bite_at: number) => ({ cast: { at: T0 - 60_000, bite_at, hook_ms: 1500, rarity: 1, seed: 1, bait: null, rod: 'rod_carbon',
      spot: [8.5, 1.0] as [number, number], site: 'night_rail' }, casts: 9, caught: {}, landed_at: null, gifted_at: T0 - HOUR,
    bought: { day: null, counts: {} }, last: null, bites: 9 });
    const bitten = runWith(lucky, at({ fishing: 9 }, { rod_carbon: 1 }, { fishing: cast(T0 - 1000) as ParcelFarmState['fishing'], roll_key: KEY(7) }), [{ type: 'cancel_line' }]);
    expect(bitten.bag.pearl).toBe(1);
    const early = runWith(lucky, at({ fishing: 9 }, { rod_carbon: 1 }, { fishing: cast(T0 + 5000) as ParcelFarmState['fishing'], roll_key: KEY(7) }), [{ type: 'cancel_line' }]);
    expect(early.bag.pearl).toBeUndefined();
    expect(early.rare).toBeUndefined();
  });

  it('V-2962: [harvest, sow a gold seed] sent again and again lands the same each time, it cannot be rerolled', () => {
    // The reviewer's probe (attachment-9817): the sow succeeds only when the harvest gave a gold seed, so a refused batch, unwritten,
    // used to be a free reroll. Now the roll is the save's: 40 sends, one answer, for each of 40 salts; about 1% of them land.
    const batch: FarmCommand[] = [{ type: 'harvest', cell: '1,1' }, { type: 'sow', cell: '2,1', crop: 'crop_golden_pumpkin' }];
    let landed = 0;
    for (let salt = 0; salt < 40; salt++) {
      const s0 = at({ farming: 11 }, {}, { crops: ripe('crop_strawberry', ['1,1']), roll_key: KEY(salt) });
      const frozen = structuredClone(s0);
      const answers = new Set(Array.from({ length: 40 }, () => JSON.stringify(applyFarmCommands(rules, s0, batch, T0, live))));
      expect(answers.size).toBe(1);
      expect(s0).toEqual(frozen);
      if (JSON.parse([...answers][0]).ok) landed += 1;
    }
    expect(landed).toBeLessThanOrEqual(3);
  });

  it('a gold seed sows the golden pumpkin from Farming Lv11; other seeds in the bag still sow at any level (C-231)', () => {
    expect(applyFarmCommands(rules, at({ farming: 10 }, { gold_seed: 1 }), [{ type: 'sow', cell: '1,1', crop: 'crop_golden_pumpkin' }], T0))
      .toEqual({ ok: false, index: 0, code: 'SKILL_LOW', detail: { skill: 'farming', level: 10, need: 11 } });
    const sown = run(at({ farming: 11 }, { gold_seed: 1 }), [{ type: 'sow', cell: '1,1', crop: 'crop_golden_pumpkin' }, { type: 'water', cell: '1,1' }]);
    expect(sown.crops['1,1']).toMatchObject({ crop: 'crop_golden_pumpkin', ripe_at: T0 + 4 * HOUR });
    expect(sown.bag.gold_seed).toBeUndefined();
    expect(run(at({ farming: 1 }, { seed_artichoke: 1 }), [{ type: 'sow', cell: '1,1', crop: 'crop_artichoke' }]).crops['1,1']).toMatchObject({ crop: 'crop_artichoke' });
  });

  it('SEN-C-831 goods requests never ask for the golden pumpkin pie: its gold seed only drops now and then', () => {
    const oven = (id: number, type: string): BuildingState => ({ id, type, model: rules.buildings[type].model, x: id * 4, y: 0,
      width: rules.buildings[type].width, depth: rules.buildings[type].depth, rotation: 0, built_at: T0 - HOUR });
    const top = at({ cooking: 20, farming: 20 }, { gold_seed: 9 }, { level: 15, buildings: [oven(2, 'oven'), oven(3, 'mill'), oven(4, 'coop')] });
    const made = makeableGoods(rules, top);
    expect(made).toContain('pumpkin_pie');
    expect(made).not.toContain('golden_pumpkin_pie');
  });

  it('the workbench: pearl hairpins again and again from Crafting 11, a pearl each; Crafting 10 refused', () => {
    const bench: BuildingState = { id: 4, type: 'workbench', model: rules.buildings.workbench.model, x: 8, y: 0, width: rules.buildings.workbench.width,
      depth: rules.buildings.workbench.depth, rotation: 0, built_at: T0 - HOUR };
    const made = run(at({ crafting: 11 }, { pearl: 3 }, { buildings: [bench] }), [{ type: 'craft', building: 4, craft: 'pearl_hairpin', count: 1 },
      { type: 'craft', building: 4, craft: 'pearl_hairpin', count: 1 }]);
    expect([made.bag.pearl, made.bag.pearl_hairpin]).toEqual([1, 2]);
    expect(applyFarmCommands(rules, at({ crafting: 10 }, { pearl: 3 }, { buildings: [bench] }), [{ type: 'craft', building: 4, craft: 'pearl_hairpin', count: 1 }], T0))
      .toMatchObject({ ok: false, code: 'SKILL_LOW', detail: { skill: 'crafting', need: 11 } });
  });
});

describe('SEN-C-780 the client runs the same rare cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'rare_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(20));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, c.farm, c.commands, c.now, { parcel_id: shared.parcel_id });
      expect(r.ok ? { ok: true, bag: r.state.bag, coins: r.state.coins, crops: r.state.crops, rare: r.state.rare ?? null }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});
