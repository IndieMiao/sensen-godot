/**
 * 驿站委托板（C-191，0.4.6）：照搬 P0 系统委托板。抽单、交单（扣物品、加金币）、交完补位、放弃后补位、过期换单、
 * 每天 6 单和完成奖 100 的上限；物品不够时不能交，存档不变；累计单数存档。报酬和每单件数按所有者 SEN-Q-281
 * （采纳 SEN-C-189 第 4.1 节，C-197）：售价 × 件数 + 完成奖，件数和完成奖按物品、按农场 3 级及以下 / 4 级起分档。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { dayKey, nextRollover } from '../../src/parcels/energy.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, rebaseFarm, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { emptyFishing } from '../../src/parcels/fishing.js';
import { boardOf, floorPrice, goodsBuildings, habitMet, hash32, membersOf, partsOf, settleBoard, templateItem, tierFor, weekOf, WEEKLY_ID_BASE,
  type BoardRequest } from '../../src/parcels/requests.js';
import { makeableGoods } from '../../src/parcels/processing.js';
import { loadParcelRules, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';
import type { SkillId } from '../../src/parcels/skills.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
/** C-696 之前的规则（没有组合单）：只看普通单的抽法时用它，4 级起不会有 20% 抽成组合单。 */
const noCombo = parseParcelRules({ ...structuredClone(rules), requests: { ...structuredClone(rules.requests!), combo: undefined } });
/** SEN-C-844 之前的规则（没有每周订单）。 */
const noWeekly = parseParcelRules({ ...structuredClone(rules), requests: { ...structuredClone(rules.requests!), weekly: undefined } });
const H = 3_600_000;
/** 太平洋时间 11-23 早上 8 点（玩家日 4 点换，离换日还远）。 */
const T0 = Date.UTC(2026, 10, 23, 16);

const welcomed = (bag: Record<string, number> = {}): ParcelFarmState => {
  const s = welcome(rules, emptyFarm(), T0)!;
  s.bag = { ...s.bag, ...bag };
  return s;
};
/** 读档看到的样子：副本补到 now（routes farmView）。 */
const view = (s: ParcelFarmState, now: number, r: ParcelRules = rules): ParcelFarmState => {
  const v = withEconomy(s);
  settleBoard(r, v, now);
  return v;
};
function run(s: ParcelFarmState, commands: FarmCommand[], now: number, r: ParcelRules = rules): ParcelFarmState {
  const out = applyFarmCommands(r, s, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail)}`);
  return out.state;
}
const reqs = (s: ParcelFarmState): (BoardRequest | null)[] => s.board.slots.map(sl => sl.req);
const req = (s: ParcelFarmState, slot: number): BoardRequest => s.board.slots[slot].req!;
/** 背包里够交这一格的单子。 */
const stocked = (s: ParcelFarmState, ...slots: number[]): ParcelFarmState => {
  const out = structuredClone(s);
  for (const i of slots) out.bag[req(out, i).item] = (out.bag[req(out, i).item] ?? 0) + req(out, i).qty;
  return out;
};
const deliver = (id: number): FarmCommand => ({ type: 'deliver_request', request: id });
/** SEN-Q-281 的分档：物品 → [3 级及以下件数, 4 级起件数, 完成奖]。 */
const Q281: Record<string, [[number, number], [number, number], number]> = {
  crop_carrot: [[3, 5], [5, 8], 10], wood: [[4, 6], [6, 10], 10], stone: [[4, 6], [6, 10], 10],
  egg: [[2, 3], [3, 5], 20], milk: [[1, 2], [2, 3], 20], wool: [[1, 2], [2, 3], 20],
};
/** 这件物品在 level 级时一单的件数范围和完成奖。 */
const band = (item: string, level: number): [number, number, number] => {
  const [low, high, bonus] = Q281[item];
  return [...(level >= 4 ? high : low), bonus];
};
/** 盖好的鸡场（建筑 2），出鸡蛋单要它。 */
const withCoop = (s: ParcelFarmState): ParcelFarmState =>
  ({ ...structuredClone(s), buildings: [...s.buildings, { id: 2, type: 'coop', model: 'chicken_yard', x: 10, y: 10, width: 7, depth: 5, rotation: 0, built_at: T0, animals: ['hen_white'] }] });
/** 盖好的牛棚（建筑 3），出牛奶单要它（C-192）。 */
const withBarn = (s: ParcelFarmState): ParcelFarmState =>
  ({ ...structuredClone(s), buildings: [...s.buildings, { id: 3, type: 'barn', model: 'cow_barn', x: 20, y: 10, width: 11, depth: 6, rotation: 0, built_at: T0, animals: ['cow', 'cow'],
    cutouts: [[0, 0, 2, 2]] }] });

/** 盖好的羊圈（建筑 4），出羊毛单要它（C-182）。 */
const withPen = (s: ParcelFarmState): ParcelFarmState =>
  ({ ...structuredClone(s), buildings: [...s.buildings, { id: 4, type: 'sheep_pen', model: 'sheep_pen', x: 2, y: 20, width: 6, depth: 6, rotation: 0, built_at: T0,
    animals: ['sheep', 'sheep', 'sheep', 'sheep'] }] });

describe('dynamic_farm.json requests (C-191)', () => {
  it('ships SEN-Q-281: 2 slots, at once / 8 h / 72 h, 6 a day, bonus 100 a day, Jasmine\'s price × count + bonus, count by item', () => {
    const tiers = ([low, high, bonus]: (typeof Q281)[string]) => [{ level: 1, qty: low, bonus }, { level: 4, qty: high, bonus }];
    expect(rules.requests).toEqual({
      slots: 2, done_refill_seconds: 0, drop_refill_seconds: 8 * 3600, expire_seconds: 72 * 3600, daily_max: 6, daily_bonus_max: 100,
      floor_percent: 100,
      tiers: tiers(Q281.crop_carrot),
      item_tiers: Object.fromEntries(Object.entries(Q281).map(([item, b]) => [item, tiers(b)])),
      templates: { fresh_greens: { item: 'crop_carrot' }, timber_run: { item: 'wood' }, stone_order: { item: 'stone' },
        egg_basket: { item: 'egg', building: 'coop' }, fresh_milk: { item: 'milk', building: 'barn' },
        wool_bundle: { item: 'wool', building: 'sheep_pen' },
        // C-237（SEN-C-223 第 7 节，SEN-Q-342）：鱼单 2–3 / 3–5 条、完成奖 10，菜单 1–2 / 2–3 份、完成奖 20；钓到 / 做出过 5 条（道）且近 3 天有过。
        fresh_catch: { group: 'common_fish', habit: { of: 'fishing', min: 5, recent_seconds: 72 * 3600 }, tiers: tiers([[2, 3], [3, 5], 10]) },
        home_cooking: { dish_tier: 1, habit: { of: 'cooking', min: 5, recent_seconds: 72 * 3600 }, tiers: tiers([[1, 2], [2, 3], 20]) },
        // SEN-C-831（最终版 R18，件数和完成奖照 SEN-Q-1349 推荐 A）：现在做得出的一样加工品，1–7 级 1–2 件、8 级起 2–3 件，完成奖 20。
        workshop_goods: { goods: true, tiers: [{ level: 1, qty: [1, 2], bonus: 20 }, { level: 8, qty: [2, 3], bonus: 20 }] } },
      // C-696（SEN-Q-1096、Q-281、Q-1104、Q-1107）：组合单 4 级起，每张新单 20%，每天最多 1 张，2–8 样，完成奖 40；
      // Q-281 的 6 种取 4 级档的下半段，鱼和菜没写（照模板 4 级起的分档）。
      combo: { template: 'combo_order', min_level: 4, chance_percent: 20, daily_max: 1, min_kinds: 2, max_kinds: 8, bonus: 40,
        qty: { fresh_greens: [5, 6], timber_run: [6, 8], stone_order: [6, 8], egg_basket: [3, 4], fresh_milk: [2, 2], wool_bundle: [2, 2],
          workshop_goods: [1, 2] } },
      // SEN-C-844（最终版 R18：农场 6 级开，1–2 座设施 1 件加工品加原料，3 座以上 3–5 种；其余数照 SEN-Q-1363 推荐 A）：每周一换，
      // 原料 2–3 样、件数照组合单，3 种设施起加工品每样 1–2 件，完成奖 100。
      weekly: { template: 'weekly_order', min_level: 6, weekday: 1, bonus: 100,
        sizes: [{ buildings: 1, goods: [1, 1], goods_qty: [1, 1], raw: [2, 3] }, { buildings: 3, goods: [3, 5], goods_qty: [1, 2], raw: [0, 0] }],
        raw_qty: { fresh_greens: [5, 6], timber_run: [6, 8], stone_order: [6, 8], egg_basket: [3, 4], fresh_milk: [2, 2], wool_bundle: [2, 2] } },
    });
    // 不再打折：一件的价就是 Jasmine 的售价（胡萝卜 12、木材 2、石头 2、鸡蛋 20、牛奶 45，C-192；羊毛 30，C-182）。
    expect(['crop_carrot', 'wood', 'stone', 'egg', 'milk', 'wool'].map(i => floorPrice(rules, i))).toEqual([12, 2, 2, 20, 45, 30]);
    // 每种单子按它要的物品分档，3 级及以下一档、4 级起一档，再高也不变。
    const at = (template: string, level: number) => { const x = tierFor(rules.requests!, level, template); return [...x.qty, x.bonus]; };
    for (const [template, item] of [['fresh_greens', 'crop_carrot'], ['timber_run', 'wood'], ['stone_order', 'stone'], ['egg_basket', 'egg'], ['fresh_milk', 'milk'],
      ['wool_bundle', 'wool']])
      for (const level of [1, 3, 4, 5, 7, 99]) expect(at(template, level)).toEqual(band(item, level));
  });

  it('refuses malformed request rules at load time; rules without requests have no board', () => {
    const q = rules.requests!;
    const bad = (change: Record<string, unknown>) => () => parseParcelRules({ ...rules, requests: { ...q, ...change } });
    expect(bad({ slots: 0 })).toThrow();
    expect(bad({ slots: 9 })).toThrow();
    expect(bad({ expire_seconds: 60 })).toThrow();
    expect(bad({ daily_max: 0 })).toThrow();
    expect(bad({ floor_percent: 0 })).toThrow();
    expect(bad({ floor_percent: 101 })).toThrow();
    expect(bad({ tiers: [] })).toThrow();
    expect(bad({ tiers: [{ level: 2, qty: [2, 3], bonus: 10 }] })).toThrow();
    expect(bad({ tiers: [{ level: 1, qty: [3, 2], bonus: 10 }] })).toThrow();
    expect(bad({ tiers: [{ level: 1, qty: [2, 3], bonus: 10 }, { level: 1, qty: [2, 3], bonus: 20 }] })).toThrow();
    expect(bad({ templates: {} })).toThrow();
    expect(bad({ templates: { x: { item: 'seed_carrot' } } })).toThrow();   // Jasmine 不收的东西不能出单
    expect(bad({ templates: { x: { item: 'egg', building: 'pen' } } })).toThrow();   // 没有这类建筑（羊圈的类型是 sheep_pen）
    expect(bad({ templates: { x: { item: 'egg', tiers: [{ level: 2, qty: [1, 2], bonus: 20 }] } } })).toThrow();   // 模板自己的分档也从 1 级起
    expect(bad({ item_tiers: [] })).toThrow();
    expect(bad({ item_tiers: { egg: [] } })).toThrow();
    expect(bad({ item_tiers: { egg: [{ level: 1, qty: [3, 2], bonus: 20 }] } })).toThrow();   // 按物品的分档同样的边界
    expect(bad({ item_tiers: { 'Egg!': [{ level: 1, qty: [1, 2], bonus: 20 }] } })).toThrow();
    // 按物品的分档可以写还没上线、Jasmine 还不收的物品（羊毛等羊圈上线）；没有 item_tiers 也行。
    expect(() => parseParcelRules({ ...rules, requests: { ...q, item_tiers: { future_item: [{ level: 1, qty: [1, 1], bonus: 0 }] } } })).not.toThrow();
    expect(() => parseParcelRules({ ...rules, requests: { ...q, item_tiers: undefined } })).not.toThrow();
    const none = parseParcelRules({ ...structuredClone(rules), requests: undefined });
    const s = view(welcomed(), T0, none);
    expect(s.board.slots).toEqual([]);
    expect(applyFarmCommands(none, s, [deliver(1)], T0)).toMatchObject({ ok: false, code: 'NO_REQUEST' });
  });

  it('parses the three commands with a positive whole request id only', () => {
    expect(parseFarmCommands([{ type: 'accept_request', request: 1 }, { type: 'deliver_request', request: 2 }, { type: 'drop_request', request: 3, x: 1 }]))
      .toEqual([{ type: 'accept_request', request: 1 }, { type: 'deliver_request', request: 2 }, { type: 'drop_request', request: 3 }]);
    for (const request of [0, -1, 1.5, '1', undefined, 2 ** 31]) expect(parseFarmCommands([{ type: 'deliver_request', request }])).toBeNull();
  });

  it('the hash is the 32-bit FNV-1a with the murmur3 finish the client copies', () => {
    // tests/dynamic_farm/test_parcel_board.gd checks the same four values.
    expect(['', 'a', 'abc', '1795406400000:0:1795406400000:1:t'].map(hash32)).toEqual([2872998923, 444641715, 482950588, 3549447585]);
  });
});

describe('drawing requests (C-191)', () => {
  it('a farm not entered yet has no board; the first entry fills both slots at once with two different kinds', () => {
    expect(view(emptyFarm(), T0).board.slots).toEqual([]);
    const s = view(welcomed(), T0);
    expect(s.board.slots.map(sl => sl.refill_at)).toEqual([T0, T0]);
    const [a, b] = reqs(s) as BoardRequest[];
    expect([a.id, b.id]).toEqual([1, 2]);
    expect(s.board.seq).toBe(2);
    expect(a.template).not.toBe(b.template);
    for (const r of [a, b]) {
      const [lo, hi, bonus] = band(r.item, 1);
      expect(r).toMatchObject({ status: 'open', drawn_at: T0, bonus });
      expect(r.qty).toBeGreaterThanOrEqual(lo);
      expect(r.qty).toBeLessThanOrEqual(hi);
      expect(rules.requests!.templates[r.template].item).toBe(r.item);
    }
  });

  it('what the view shows is what the next command finds: same ids, same items, written by the command', () => {
    const shown = view(welcomed(), T0 + 5000);
    const after = run(welcomed(), [{ type: 'accept_request', request: 1 }], T0 + 9000);
    expect(reqs(after).map(r => r && { ...r, status: 'open' })).toEqual(reqs(shown));
    expect(req(after, 0).status).toBe('accepted');
    // 两次读档之间没有命令，看到的一样。
    expect(view(welcomed(), T0 + 3 * H)).toEqual(view(welcomed(), T0 + 5000));
  });

  it('only what the farm can make: no eggs without a coop, no milk without a barn, no wool without a sheep pen; with them, they come up among the kinds', () => {
    const kinds = (s: ParcelFarmState) => {
      const seen = new Set<string>();
      // 每次放弃再到点补位换一张，看 60 张单子都出了什么。
      let t = T0, x = view(s, t);
      for (let n = 0; n < 30; n++) {
        for (const r of reqs(x)) seen.add(r!.item);
        x = run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], t);
        t += 8 * H;
        x = view(x, t);
      }
      return [...seen].sort();
    };
    expect(kinds(welcomed())).toEqual(['crop_carrot', 'stone', 'wood']);
    expect(kinds(withCoop(welcomed()))).toEqual(['crop_carrot', 'egg', 'stone', 'wood']);
    expect(kinds(withBarn(welcomed()))).toEqual(['crop_carrot', 'milk', 'stone', 'wood']);
    expect(kinds(withBarn(withCoop(welcomed())))).toEqual(['crop_carrot', 'egg', 'milk', 'stone', 'wood']);
    // C-182：羊毛单（SEN-Q-281 分档 1–2 / 2–3 件，完成奖 20）要先盖羊圈。
    expect(kinds(withPen(welcomed()))).toEqual(['crop_carrot', 'stone', 'wood', 'wool']);
    expect(kinds(withPen(withBarn(withCoop(welcomed()))))).toEqual(['crop_carrot', 'egg', 'milk', 'stone', 'wood', 'wool']);
  });

  it('count and completion bonus follow the item and the farm level when drawn (SEN-Q-281): Lv3 and below one band, Lv4 on the other', () => {
    for (const level of [1, 3, 4, 5, 7]) {
      const qty: Record<string, Set<number>> = {};
      let t = T0, x = view({ ...withCoop(welcomed()), level }, t, noCombo);
      for (let n = 0; n < 60; n++) {
        for (const r of reqs(x)) {
          (qty[r!.item] ??= new Set()).add(r!.qty);
          expect(r!.bonus).toBe(band(r!.item, level)[2]);
        }
        x = view(run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], t, noCombo), t += 8 * H, noCombo);
      }
      // 每种都抽到过，件数恰好铺满这一档的范围。
      expect(Object.keys(qty).sort()).toEqual(['crop_carrot', 'egg', 'stone', 'wood']);
      for (const [item, seen] of Object.entries(qty)) {
        const [lo, hi] = band(item, level);
        expect([...seen].sort((p, q) => p - q), `${item} Lv${level}`).toEqual(Array.from({ length: hi - lo + 1 }, (_, i) => lo + i));
      }
    }
  });

  it('a milk (or any later) template follows its item\'s tiers with no other change: 1–2 for +20, from Lv4 2–3', () => {
    // C-192 的牛奶单合并进来时只加一行模板（和奶的售价）；这里用没有牛棚限定的同样一行代替。
    const raw = structuredClone(rules);
    raw.economy.sell_prices.milk = 45;
    raw.requests!.templates = { fresh_milk: { item: 'milk' } };
    delete raw.requests!.combo;
    delete raw.requests!.weekly;
    const milk = parseParcelRules(raw);
    expect(tierFor(milk.requests!, 3, 'fresh_milk')).toEqual({ level: 1, qty: [1, 2], bonus: 20 });
    expect(tierFor(milk.requests!, 4, 'fresh_milk')).toEqual({ level: 4, qty: [2, 3], bonus: 20 });
    const s = view({ ...welcomed(), level: 4 }, T0, milk);
    const r = req(s, 0);
    expect(r).toMatchObject({ item: 'milk', bonus: 20 });
    expect([2, 3]).toContain(r.qty);
    // 交单：45 × 件数 + 20。
    const out = run(stocked(s, 0), [deliver(r.id)], T0 + 1000, milk);
    expect(out.coins).toBe(45 * r.qty + 20);
  });
});

/** C-237：钓到过 total 条鱼，上一次在 at。 */
const fished = (s: ParcelFarmState, total: number, at: number): ParcelFarmState =>
  ({ ...structuredClone(s), fishing: { ...emptyFishing(), caught: total ? { fish_crucian: total } : {}, landed_at: at } });
/** C-237：出锅过 total 道菜，上一次在 at。 */
const cooked = (s: ParcelFarmState, total: number, at: number): ParcelFarmState => {
  const out = structuredClone(s);
  out.kitchen = { ...out.kitchen, cooked: total, cooked_at: at };
  return out;
};

describe('dish and fish requests (C-237)', () => {
  /** 每 8 小时放弃两格再补，看 n 轮里出了哪些 item；keep 每轮把钓鱼 / 做菜的时间挪到这一刻（一直在钓、在做）。 */
  const items = (s: ParcelFarmState, n: number, keep?: (x: ParcelFarmState, t: number) => ParcelFarmState) => {
    const seen = new Set<string>();
    let t = T0, x = view(s, t);
    for (let i = 0; i < n; i++) {
      for (const r of reqs(x)) if (r) seen.add(r.item);
      x = run(x, x.board.slots.filter(sl => sl.req).map(sl => ({ type: 'drop_request', request: sl.req!.id }) as FarmCommand), t);
      t += 8 * H;
      if (keep) x = keep(x, t);
      x = view(x, t);
    }
    return [...seen].sort();
  };

  it('no fish or dish requests for a farm that never fished or cooked; 5 caught (made) and one in the last 3 days, they come up', () => {
    expect(items(welcomed(), 30)).toEqual(['crop_carrot', 'stone', 'wood']);
    expect(items(fished(welcomed(), 5, T0), 30, (x, t) => fished(x, 5, t))).toEqual(['@common_fish', 'crop_carrot', 'stone', 'wood']);
    expect(items(cooked(welcomed(), 5, T0), 30, (x, t) => cooked(x, 5, t))).toEqual(['@dish_tier_1', 'crop_carrot', 'stone', 'wood']);
    // 4 条、4 道不够；够数但上一次在 3 天前（抽单那一刻往前算）也不出。
    expect(items(fished(welcomed(), 4, T0), 30, (x, t) => fished(x, 4, t))).toEqual(['crop_carrot', 'stone', 'wood']);
    expect(items(cooked(welcomed(), 4, T0), 30, (x, t) => cooked(x, 4, t))).toEqual(['crop_carrot', 'stone', 'wood']);
    expect(items(fished(welcomed(), 50, T0 - 72 * H), 30)).toEqual(['crop_carrot', 'stone', 'wood']);
    expect(items(cooked(welcomed(), 50, T0 - 72 * H), 30)).toEqual(['crop_carrot', 'stone', 'wood']);
  });

  it('the habit is counted at the draw time: 71 h after the last catch it still draws, at 72 h it does not', () => {
    const q = rules.requests!.templates.fresh_catch.habit!;
    const s = fished(welcomed(), 5, T0);
    expect(habitMet(s, q, T0 + 71 * H)).toBe(true);
    expect(habitMet(s, q, T0 + 72 * H)).toBe(false);
    expect(habitMet(s, q, T0 - H)).toBe(true);   // 补位时刻早于上一次钓到：也算近期
    expect(habitMet({ ...s, fishing: undefined }, q, T0)).toBe(false);   // 没去过码头
    expect(habitMet(cooked(welcomed(), 5, T0), rules.requests!.templates.home_cooking.habit!, T0 + H)).toBe(true);
    expect(habitMet(welcomed(), rules.requests!.templates.home_cooking.habit!, T0)).toBe(false);   // 没做过菜
  });

  it('count and bonus by farm level: fish 2–3 (+10), from Lv4 3–5; dishes 1–2 (+20), from Lv4 2–3', () => {
    for (const level of [1, 3, 4, 6]) {
      const qty: Record<string, Set<number>> = {};
      let t = T0, x = view({ ...cooked(fished(welcomed(), 5, T0), 5, T0), level }, t, noCombo);
      for (let n = 0; n < 80; n++) {
        for (const r of reqs(x)) {
          if (!r!.item.startsWith('@')) continue;
          (qty[r!.item] ??= new Set()).add(r!.qty);
          expect(r!.bonus).toBe(r!.item === '@common_fish' ? 10 : 20);
        }
        x = run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], t, noCombo);
        t += 8 * H;
        x = view(cooked(fished(x, 5, t), 5, t), t, noCombo);
      }
      const want = (lo: number, hi: number) => Array.from({ length: hi - lo + 1 }, (_, i) => lo + i);
      expect([...qty['@common_fish']].sort((a, b) => a - b), `fish Lv${level}`).toEqual(level >= 4 ? want(3, 5) : want(2, 3));
      expect([...qty['@dish_tier_1']].sort((a, b) => a - b), `dish Lv${level}`).toEqual(level >= 4 ? want(2, 3) : want(1, 2));
    }
  });

  it('a fish request takes any common fish, cheapest first, and pays each at its own price: 3 + 4 + 4 + 10', () => {
    const s = view(welcomed(), T0);
    s.board.slots[0].req = { id: 1, template: 'fresh_catch', item: '@common_fish', qty: 3, bonus: 10, drawn_at: T0, status: 'open' };
    s.bag = { ...s.bag, fish_crucian: 1, fish_carp: 1, fish_mullet: 2, fish_perch: 3 };
    const out = run(s, [deliver(1)], T0 + 1000);
    expect(out.coins).toBe(3 + 4 + 4 + 10);
    expect(out.bag).toMatchObject({ fish_mullet: 1, fish_perch: 3 });
    expect(out.bag.fish_crucian ?? 0).toBe(0);
    expect(out.bag.fish_carp ?? 0).toBe(0);
    expect(out.requests_done).toBe(1);
    expect(membersOf(rules, '@common_fish')).toEqual(['fish_crucian', 'fish_carp', 'fish_mullet']);
  });

  it('a dish request takes any tier-1 dish, lowest quality first, and pays each at its quality\'s price; tier-2 dishes do not count', () => {
    const s = view(welcomed(), T0);
    s.board.slots[0].req = { id: 1, template: 'home_cooking', item: '@dish_tier_1', qty: 2, bonus: 20, drawn_at: T0, status: 'accepted' };
    s.bag = { ...s.bag, 'dish_carrot_cake@perfect': 1, dish_herbal_tea: 1, dish_custard_roll: 3, 'dish_herb_roast_potatoes@good': 1 };
    const out = run(s, [deliver(1)], T0 + 1000);
    // 普通的草药茶（3）、好的香草烤土豆（14）先交，完美的胡萝卜蛋糕和二档的蛋奶卷留下。
    expect(out.coins).toBe(3 + 14 + 20);
    expect(out.bag).toMatchObject({ 'dish_carrot_cake@perfect': 1, dish_custard_roll: 3 });
    expect(out.bag.dish_herbal_tea ?? 0).toBe(0);
    expect(floorPrice(rules, 'dish_carrot_cake@perfect')).toBe(30);
    const short = view(welcomed(), T0);
    short.board.slots[0].req = { id: 1, template: 'home_cooking', item: '@dish_tier_1', qty: 2, bonus: 20, drawn_at: T0, status: 'open' };
    short.bag = { ...short.bag, dish_custard_roll: 3, dish_corn_cake: 1 };
    expect(applyFarmCommands(rules, short, [deliver(1)], T0 + 1000))
      .toEqual({ ok: false, index: 0, code: 'NOT_ENOUGH', detail: { item: '@dish_tier_1', have: 1, need: 2 } });
  });

  it('refuses malformed dish and fish templates at load time', () => {
    const q = rules.requests!;
    const bad = (t: Record<string, unknown>) => () => parseParcelRules({ ...rules, requests: { ...q, templates: { ...q.templates, x: t } } });
    expect(bad({ group: 'rare_fish' })).toThrow(/x\.group/);   // 不是 kitchen 里的组
    expect(bad({ dish_tier: 7 })).toThrow(/x\.dish_tier/);    // 没有这一档的菜
    expect(bad({ item: 'egg', group: 'common_fish' })).toThrow(/x/);   // 只能写一个
    expect(bad({})).toThrow(/x/);
    expect(bad({ group: 'common_fish', habit: { of: 'hunting', min: 5, recent_seconds: 3600 } })).toThrow(/x\.habit/);
    expect(bad({ group: 'common_fish', habit: { of: 'fishing', min: 5, recent_seconds: 60 } })).toThrow(/x\.habit/);
    const raw = structuredClone(rules);
    raw.kitchen!.groups.common_fish = ['fish_crucian', 'seed_carrot'];   // 组里有 Jasmine 不收的
    expect(() => parseParcelRules(raw)).toThrow(/fresh_catch\.group/);
    expect(() => parseParcelRules({ ...rules, requests: { ...q, templates: { ...q.templates, x: { group: 'vegetable' } } } })).not.toThrow();
  });

  it('a save keeps when the farm last landed a fish and cooked a dish; older saves have neither', () => {
    const s = cooked(fished(welcomed(), 5, T0), 6, T0 + H);
    const read = withEconomy(JSON.parse(JSON.stringify(s)));
    expect(read.fishing!.landed_at).toBe(T0);
    expect(read.kitchen).toMatchObject({ cooked: 6, cooked_at: T0 + H });
    const old = JSON.parse(JSON.stringify(s));
    delete old.fishing.landed_at;
    delete old.kitchen.cooked;
    delete old.kitchen.cooked_at;
    const was = withEconomy(old);
    expect([was.fishing!.landed_at, was.kitchen.cooked, was.kitchen.cooked_at]).toEqual([null, 0, null]);
  });
});

describe('delivering (C-191)', () => {
  it('takes the items and pays floor × count + bonus; the slot is refilled at once with a new request; the count is saved', () => {
    const s0 = stocked(view(welcomed(), T0), 0);
    const r = req(s0, 0), other = req(s0, 1);
    const pay = floorPrice(rules, r.item) * r.qty + 10;
    const s1 = run(s0, [deliver(r.id)], T0 + H);
    expect(s1.coins).toBe(pay);
    expect(s1.bag[r.item] ?? 0).toBe((s0.bag[r.item] ?? 0) - r.qty);
    expect(s1.requests_done).toBe(1);
    expect(s1.board).toMatchObject({ day: dayKey(rules, T0 + H), done_today: 1, bonus_today: 10, seq: 3 });
    expect(req(s1, 0)).toMatchObject({ id: 3, drawn_at: T0 + H, status: 'open' });
    expect(req(s1, 1)).toEqual(other);
    // 交单不花体力，接没接都能交。
    expect(s1.energy).toEqual(s0.energy ?? s1.energy);
    // 再读一次存档，看到的就是存下的。
    expect(view(JSON.parse(JSON.stringify(s1)), T0 + 2 * H)).toEqual(s1);
  });

  it('a carrot request: 3 carrots pay 3 × 12 + 10 = 46; an egg request: 2 eggs pay 2 × 20 + 20 = 60 (never less than selling them)', () => {
    const s = view(withCoop(welcomed()), T0);
    s.board.slots[0].req = { id: 1, template: 'fresh_greens', item: 'crop_carrot', qty: 3, bonus: 10, drawn_at: T0, status: 'open' };
    s.board.slots[1].req = { id: 2, template: 'egg_basket', item: 'egg', qty: 2, bonus: 20, drawn_at: T0, status: 'accepted' };
    s.bag.crop_carrot = 4;
    s.bag.egg = 2;
    const out = run(s, [deliver(1), deliver(2)], T0 + 1000);
    expect(out.coins).toBe(46 + 60);
    expect(out.board).toMatchObject({ done_today: 2, bonus_today: 30 });
    expect(out.bag).toMatchObject({ crop_carrot: 1 });
    expect(out.bag.egg).toBeUndefined();
    expect(out.requests_done).toBe(2);
    expect(reqs(out).map(r => r!.id)).toEqual([3, 4]);
  });

  it('too few items: refused with what is missing, the whole batch and the save unchanged', () => {
    const s = view(welcomed(), T0);
    const r = req(s, 0);
    s.bag[r.item] = r.qty - 1;
    const frozen = structuredClone(s);
    const out = applyFarmCommands(rules, s, [{ type: 'accept_request', request: r.id }, deliver(r.id)], T0 + 1000);
    expect(out).toEqual({ ok: false, index: 1, code: 'NOT_ENOUGH', detail: { item: r.item, have: r.qty - 1, need: r.qty } });
    expect(s).toEqual(frozen);
  });

  it('an unknown or gone request is refused; a second accept says it is taken', () => {
    const s = view(welcomed(), T0);
    expect(applyFarmCommands(rules, s, [deliver(99)], T0)).toEqual({ ok: false, index: 0, code: 'NO_REQUEST', detail: { request: 99 } });
    const taken = run(s, [{ type: 'accept_request', request: 1 }], T0);
    expect(applyFarmCommands(rules, taken, [{ type: 'accept_request', request: 1 }], T0)).toMatchObject({ ok: false, code: 'ALREADY_ACCEPTED' });
    const done = run(stocked(taken, 0), [deliver(1)], T0);
    expect(applyFarmCommands(rules, done, [deliver(1)], T0)).toMatchObject({ ok: false, code: 'NO_REQUEST' });
  });

  it('at most 6 a player day: the 7th is refused (DAILY_LIMIT, when it resets) and changes nothing; the next day it goes', () => {
    let s = view(welcomed(), T0), t = T0;
    for (let n = 0; n < 6; n++) {
      s = run(stocked(s, 0), [deliver(req(s, 0).id)], t += 60_000);
    }
    expect(s.board).toMatchObject({ done_today: 6, bonus_today: 60 });
    expect(s.requests_done).toBe(6);
    const full = stocked(s, 0, 1), frozen = structuredClone(full);
    expect(applyFarmCommands(rules, full, [deliver(req(full, 1).id)], t + 1000))
      .toEqual({ ok: false, index: 0, code: 'DAILY_LIMIT', detail: { max: 6, resets_at: nextRollover(rules, t + 1000) } });
    expect(full).toEqual(frozen);
    // 接和放弃照常。
    expect(applyFarmCommands(rules, full, [{ type: 'accept_request', request: req(full, 1).id }], t + 1000).ok).toBe(true);
    const tomorrow = nextRollover(rules, t);
    const next = run(full, [deliver(req(full, 1).id)], tomorrow);
    expect(next.board).toMatchObject({ day: dayKey(rules, tomorrow), done_today: 1, bonus_today: 10 });
    expect(next.requests_done).toBe(7);
  });

  it('completion bonuses stop at 100 a day: with +20 each the sixth pays its price only; the next day the bonus is back', () => {
    // 现在只有蛋（还有以后的奶、羊毛）是 +20；这里让每种单子都 +20，看上限。
    const all20 = parseParcelRules({ ...structuredClone(rules), requests: { ...rules.requests!, item_tiers: undefined, combo: undefined,
      tiers: [{ level: 1, qty: [2, 3], bonus: 20 }] } });
    let s = view({ ...welcomed(), level: 4 }, T0, all20), t = T0;
    const paid: number[] = [];
    for (let n = 0; n < 6; n++) {
      const r = req(s, 0), before = s.coins;
      s = run(stocked(s, 0), [deliver(r.id)], t += 60_000, all20);
      paid.push(s.coins - before - floorPrice(all20, r.item) * r.qty);
    }
    expect(paid).toEqual([20, 20, 20, 20, 20, 0]);
    expect(s.board.bonus_today).toBe(100);
    const r = req(s, 0), before = s.coins;
    s = run(stocked(s, 0), [deliver(r.id)], nextRollover(rules, t), all20);
    expect(s.coins - before).toBe(floorPrice(all20, r.item) * r.qty + 20);
  });

  it('a template with its own tiers draws its own count and bonus; the others keep their item\'s tiers', () => {
    const own = parseParcelRules({ ...structuredClone(rules), requests: { ...rules.requests!, templates: {
      ...rules.requests!.templates, egg_basket: { item: 'egg', building: 'coop', tiers: [{ level: 1, qty: [1, 1], bonus: 20 }, { level: 4, qty: [3, 3], bonus: 25 }] },
    } } });
    expect(tierFor(own.requests!, 1, 'egg_basket')).toEqual({ level: 1, qty: [1, 1], bonus: 20 });
    expect(tierFor(own.requests!, 5, 'egg_basket')).toEqual({ level: 4, qty: [3, 3], bonus: 25 });
    expect(tierFor(own.requests!, 5, 'fresh_greens')).toEqual(rules.requests!.item_tiers!.crop_carrot[1]);
    // 物品没有自己的分档时用公共的。
    const shared = parseParcelRules({ ...structuredClone(rules), requests: { ...rules.requests!, item_tiers: { egg: rules.requests!.item_tiers!.egg } } });
    expect(tierFor(shared.requests!, 5, 'timber_run')).toEqual(rules.requests!.tiers[1]);
    expect(tierFor(shared.requests!, 5, 'egg_basket')).toEqual(rules.requests!.item_tiers!.egg[1]);
    let t = T0, x = view(withCoop(welcomed()), t, own);
    for (let n = 0; n < 20; n++) {
      for (const r of reqs(x)) {
        if (r!.item === 'egg') expect([r!.qty, r!.bonus]).toEqual([1, 20]);
        else {
          const [lo, hi, bonus] = band(r!.item, 1);
          expect(r!.bonus).toBe(bonus);
          expect(r!.qty >= lo && r!.qty <= hi).toBe(true);
        }
      }
      x = view(run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], t, own), t += 8 * H, own);
    }
  });

  it('a bonus partly left pays what is left: 40-coin requests pay 40, 40, 20, then 0', () => {
    const big = parseParcelRules({ ...structuredClone(rules), requests: { ...rules.requests!, item_tiers: undefined,
      tiers: [{ level: 1, qty: [2, 2], bonus: 40 }] } });
    let s = view(welcomed(), T0, big), t = T0;
    const paid: number[] = [];
    for (let n = 0; n < 4; n++) {
      const r = req(s, 0), before = s.coins;
      s = run(stocked(s, 0), [deliver(r.id)], t += 60_000, big);
      paid.push(s.coins - before - floorPrice(big, r.item) * r.qty);
    }
    expect(paid).toEqual([40, 40, 20, 0]);
  });
});

describe('dropping and swapping (C-191)', () => {
  it('a dropped request leaves its slot empty for 8 h, the items stay in the bag; then a new one is drawn', () => {
    const s0 = stocked(view(welcomed(), T0), 0);
    const r = req(s0, 0);
    const s1 = run(s0, [{ type: 'accept_request', request: r.id }, { type: 'drop_request', request: r.id }], T0 + H);
    expect(s1.board.slots[0]).toEqual({ req: null, refill_at: T0 + 9 * H });
    expect(s1.bag).toEqual(s0.bag);
    expect(s1.requests_done).toBe(0);
    expect(view(s1, T0 + 9 * H - 1).board.slots[0].req).toBeNull();
    const back = view(s1, T0 + 9 * H);
    expect(req(back, 0)).toMatchObject({ id: 3, drawn_at: T0 + 9 * H, status: 'open' });
    // 读档早晚不影响抽到的：12 小时后才回来，单子仍是 9 小时那一刻抽的。
    expect(view(s1, T0 + 12 * H)).toEqual(back);
  });

  it('an open request nobody takes is swapped 72 h after it was drawn, for another kind; a taken one never expires', () => {
    const s0 = view(welcomed(), T0);
    const taken = run(s0, [{ type: 'accept_request', request: req(s0, 1).id }], T0 + H);
    expect(reqs(view(taken, T0 + 72 * H - 1))).toEqual(reqs(taken));
    const later = view(taken, T0 + 72 * H);
    expect(req(later, 0)).toMatchObject({ id: 3, drawn_at: T0 + 72 * H, status: 'open' });
    expect(req(later, 0).template).not.toBe(req(s0, 0).template);
    expect(req(later, 1)).toEqual(req(taken, 1));
    // 隔了很久才回来：只换一次，抽单时刻是最近一期到期的那一刻。
    const long = view(taken, T0 + 31 * 24 * H);
    expect(req(long, 0)).toMatchObject({ id: 3, drawn_at: T0 + 10 * 72 * H });
    expect(req(long, 1)).toEqual(req(taken, 1));
  });
});

describe('saves (C-191)', () => {
  it('an old save has no board and no count: it reads as an empty board and 0 done, then fills from its first entry', () => {
    const old = { ...welcomed() } as Partial<ParcelFarmState>;
    delete old.board;
    delete old.requests_done;
    const read = withEconomy(old as ParcelFarmState);
    expect(read.board).toEqual({ slots: [], seq: 0, day: null, done_today: 0, bonus_today: 0 });
    expect(read.requests_done).toBe(0);
    expect(reqs(view(old as ParcelFarmState, T0 + 10 * H)).map(r => r!.drawn_at)).toEqual([T0, T0]);
  });

  it('malformed slots and requests are left out; the id counter never goes below a request on the board', () => {
    const s = view(welcomed(), T0);
    const odd = JSON.parse(JSON.stringify(s));
    odd.board.slots.push({ req: { id: 'x' }, refill_at: T0 }, 'nope');
    odd.board.seq = 0;
    odd.requests_done = -3;
    const read = withEconomy(odd);
    expect(read.board.slots).toEqual(s.board.slots);
    expect(read.board.seq).toBe(2);
    expect(read.requests_done).toBe(0);
  });

  it('moving to a newer dataset keeps the board and the count', () => {
    const s = run(stocked(view(welcomed(), T0), 0), [deliver(1)], T0);
    const moved = rebaseFarm(rules, s, T0 + H);
    expect(moved.board).toEqual(s.board);
    expect(moved.requests_done).toBe(1);
  });
});

/** C-696：组合单每张新单都抽（规则不变，只把 20% 改成 100%）。 */
const always = parseParcelRules({ ...structuredClone(rules), requests: { ...structuredClone(rules.requests!),
  combo: { ...structuredClone(rules.requests!.combo!), chance_percent: 100 } } });
/** 盖好的磨坊（建筑 5），出加工品单要做得出一样（SEN-C-831）。 */
const withMill = (s: ParcelFarmState): ParcelFarmState =>
  ({ ...structuredClone(s), buildings: [...s.buildings, { id: 5, type: 'mill', model: 'mill', x: 30, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 }] });
/** 9 种都能出：鸡场、牛棚、羊圈、磨坊都有，近 3 天钓过 5 条鱼、做过 5 道菜（在 at）。 */
const everything = (level: number, at = T0): ParcelFarmState =>
  ({ ...cooked(fished(withMill(withPen(withBarn(withCoop(welcomed())))), 5, at), 5, at), level });
/** 背包里够交这一格每一样（组合单的每一样；鱼、菜放这一组的第一样）。 */
const stockedAll = (s: ParcelFarmState, slot: number, short = 0): ParcelFarmState => {
  const out = structuredClone(s);
  (req(out, slot).parts ?? [{ item: req(out, slot).item, qty: req(out, slot).qty }]).forEach((p, i) => {
    const x = membersOf(rules, p.item)[0];
    out.bag[x] = (out.bag[x] ?? 0) + p.qty - (i === 0 ? short : 0);
  });
  return out;
};
const ORDER = Object.keys(rules.requests!.templates);
/** 组合单每样件数的范围（C-696）：Q-281 的 6 种取 4 级档的下半段，鱼 3–5、菜 2–3（模板 4 级起的分档）。 */
const COMBO_QTY: Record<string, [number, number]> = { fresh_greens: [5, 6], timber_run: [6, 8], stone_order: [6, 8], egg_basket: [3, 4],
  fresh_milk: [2, 2], wool_bundle: [2, 2], fresh_catch: [3, 5], home_cooking: [2, 3], workshop_goods: [1, 2] };
const combos = (s: ParcelFarmState) => reqs(s).filter(r => r?.parts);
/**
 * 两格都放弃，放弃的时刻让 8 h 后的补位落在下一个玩家日（换日后 1 小时）：抽单按补位时刻算当天的组合单张数。
 * 返回补完的读档和那一刻（钓鱼、做菜的习惯也续到那一刻）。
 */
const nextDay = (x: ParcelFarmState, t: number, r: ParcelRules, habits = true): [ParcelFarmState, number] => {
  const at = nextRollover(rules, t) + H;
  const out = run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], at - 8 * H, r);
  return [view(habits ? cooked(fished(out, 5, at), 5, at) : out, at, r), at];
};

describe('combo orders (C-696, owner SEN-Q-1096 / Q-1104 / Q-1107)', () => {
  it('the rules refuse a combo out of bounds', () => {
    const bad = (combo: Record<string, unknown>) => () => parseParcelRules({ ...structuredClone(rules),
      requests: { ...structuredClone(rules.requests!), combo: { ...structuredClone(rules.requests!.combo!), ...combo } as never } });
    expect(bad({})).not.toThrow();
    expect(bad({ template: 'fresh_greens' })).toThrow();   // 和普通模板重名
    expect(bad({ min_kinds: 1 })).toThrow();
    expect(bad({ max_kinds: 9 })).toThrow();
    expect(bad({ min_kinds: 5, max_kinds: 4 })).toThrow();
    expect(bad({ chance_percent: 101 })).toThrow();
    expect(bad({ daily_max: 0 })).toThrow();
    expect(bad({ qty: { nothing: [1, 2] } })).toThrow();
    expect(bad({ qty: { fresh_greens: [3, 2] } })).toThrow();
  });

  it('below Lv4 there is never a combo order', () => {
    for (const level of [1, 3]) {
      let t = T0, x = view(everything(level), t, always);
      for (let n = 0; n < 30; n++) {
        expect(combos(x)).toEqual([]);
        x = run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], t, always);
        t += 24 * H;
        x = view(cooked(fished(x, 5, t), 5, t), t, always);
      }
    }
  });

  it('from Lv4 a combo takes 2–8 different kinds from the 9 templates, in the rules\' order, counts in range, +40, item @combo', () => {
    const kinds = new Set<number>();
    const seen = new Set<string>();
    let t = T0, x = view(everything(4), t, always);
    for (let n = 0; n < 120; n++) {
      const [combo, ...more] = combos(x);
      expect(more).toEqual([]);   // 板上最多一张
      expect(combo).toBeDefined();
      const parts = combo!.parts!;
      kinds.add(parts.length);
      expect(parts.length).toBeGreaterThanOrEqual(2);
      expect(parts.length).toBeLessThanOrEqual(8);
      const ids = parts.map(p => p.template);
      expect(new Set(ids).size).toBe(ids.length);
      expect(ids).toEqual(ORDER.filter(id => ids.includes(id)));
      expect(new Set(combo!.parts!.map(p => p.item)).size).toBe(ids.length);
      for (const p of parts) {
        seen.add(p.template);
        // SEN-C-831：加工品那一样是现在做得出的（4 级、烹饪 1 级、有磨坊：只有小麦面粉）。
        expect(p.item).toBe(p.template === 'workshop_goods' ? 'wheat_flour' : templateItem(rules.requests!.templates[p.template]));
        expect(p.qty).toBeGreaterThanOrEqual(COMBO_QTY[p.template][0]);
        expect(p.qty).toBeLessThanOrEqual(COMBO_QTY[p.template][1]);
      }
      expect(combo).toMatchObject({ template: 'combo_order', item: '@combo', bonus: 40, qty: parts.reduce((k, p) => k + p.qty, 0), status: 'open' });
      // 另一格是普通单，尽量不要组合单在要的（9 样全要时才避不开，组合单最多 8 样）。
      const other = reqs(x).find(r => r && !r.parts)!;
      expect(ids).not.toContain(other.template);
      [x, t] = nextDay(x, t, always);
    }
    expect([...kinds].sort()).toEqual([2, 3, 4, 5, 6, 7, 8]);
    expect([...seen].sort()).toEqual([...ORDER].sort());
  });

  it('only templates the farm can be offered: no buildings or habits leaves carrots, timber and stone, so 2–3 kinds', () => {
    const kinds = new Set<number>();
    let t = T0, x = view({ ...welcomed(), level: 5 }, t, always);
    for (let n = 0; n < 40; n++) {
      const combo = combos(x)[0]!;
      kinds.add(combo.parts!.length);
      for (const p of combo.parts!) expect(['fresh_greens', 'timber_run', 'stone_order']).toContain(p.template);
      [x, t] = nextDay(x, t, always, false);
    }
    expect([...kinds].sort()).toEqual([2, 3]);
  });

  it('fewer than 2 kinds to pick: no combo, the slot draws as before', () => {
    const one = parseParcelRules({ ...structuredClone(rules), requests: { ...structuredClone(rules.requests!),
      templates: { fresh_greens: { item: 'crop_carrot' } }, combo: { ...structuredClone(always.requests!.combo!), qty: { fresh_greens: [5, 6] } },
      weekly: undefined } });
    const x = view({ ...welcomed(), level: 6 }, T0, one);
    expect(reqs(x).map(r => [r!.template, r!.parts])).toEqual([['fresh_greens', undefined], ['fresh_greens', undefined]]);
  });

  it('one combo a player day: a combo dropped refills with a plain request that day, the next day it can be a combo again', () => {
    const s = view(everything(4), T0, always);
    const slot = reqs(s).findIndex(r => r?.parts);
    expect(s.board).toMatchObject({ combo_day: dayKey(rules, T0), combo_today: 1 });
    const dropped = run(s, [{ type: 'drop_request', request: req(s, slot).id }], T0 + H, always);
    const later = view(cooked(fished(dropped, 5, T0 + 9 * H), 5, T0 + 9 * H), T0 + 9 * H + 1, always);   // 8 h 后补，还是同一个玩家日
    expect(dayKey(rules, T0 + 9 * H)).toBe(dayKey(rules, T0));
    expect(combos(later)).toEqual([]);
    // 第二天交掉一张普通单，补上的那张又能是组合单。
    const next = nextRollover(rules, T0) + H;
    const fresh = cooked(fished(later, 5, next), 5, next);
    const out = run(stockedAll(fresh, slot), [deliver(req(fresh, slot).id)], next, always);
    expect(combos(out).length).toBe(1);
    expect(out.board).toMatchObject({ combo_day: dayKey(rules, next), combo_today: 1 });
  });

  it('with the shipped 20% about one in five new requests is a combo, never two drawn in a player day', () => {
    let t = T0, x = view(everything(4), t), drawn = 0, total = 0;
    const days = new Map<string, number>();
    for (let n = 0; n < 400; n++) {
      for (const r of reqs(x)) if (r && r.drawn_at >= t - 1) {
        total += 1;
        if (r.parts) { drawn += 1; days.set(dayKey(rules, r.drawn_at), (days.get(dayKey(rules, r.drawn_at)) ?? 0) + 1); }
      }
      x = run(x, [{ type: 'drop_request', request: req(x, 0).id }, { type: 'drop_request', request: req(x, 1).id }], t);
      t += 8 * H;
      x = view(cooked(fished(x, 5, t), 5, t), t);
    }
    expect(total).toBe(800);
    expect(drawn / total).toBeGreaterThan(0.1);
    expect(drawn / total).toBeLessThan(0.2);   // 20% 的机会，再被每天 1 张卡掉一些
    expect(Math.max(...days.values())).toBe(1);
  });

  it('a plain request drawn while a combo is up avoids its kinds when it can', () => {
    let hits = 0;
    let t = T0, x = view(everything(4), t, always);
    for (let n = 0; n < 60; n++) {
      const slot = reqs(x).findIndex(r => r?.parts);
      const other = 1 - slot;
      const parts = req(x, slot).parts!.map(p => p.template);
      const y = view(cooked(fished(run(x, [{ type: 'drop_request', request: req(x, other).id }], t, always), 5, t + 8 * H), 5, t + 8 * H), t + 8 * H + 1, always);
      const plain = req(y, other);
      expect(plain.parts).toBeUndefined();
      if (parts.length < 8) { expect(parts).not.toContain(plain.template); hits += 1; }
      [x, t] = nextDay(x, t, always);
    }
    expect(hits).toBeGreaterThan(10);
  });

  it('delivering a combo takes every kind at once and pays each at its price plus 40; one short of any kind and nothing moves', () => {
    const s = view(everything(4), T0, always);
    const slot = reqs(s).findIndex(r => r?.parts);
    const r = req(s, slot);
    const full = stockedAll(s, slot);
    const out = run(full, [deliver(r.id)], T0 + H, always);
    const price = r.parts!.reduce((k, p) => k + floorPrice(rules, membersOf(rules, p.item)[0]) * p.qty, 0);
    expect(out.coins - full.coins).toBe(price + 40);
    for (const p of r.parts!) expect(out.bag[membersOf(rules, p.item)[0]] ?? 0).toBe(full.bag[membersOf(rules, p.item)[0]] - p.qty);
    expect(out.board).toMatchObject({ done_today: 1, bonus_today: 40 });
    expect(out.requests_done).toBe(1);
    expect(req(out, slot).id).toBeGreaterThan(r.id);   // 交完立即补
    // 背包里本来就有的（开局的木石）不算：第一样正好少一件。
    const short = { ...full, bag: { ...full.bag, [membersOf(rules, r.parts![0].item)[0]]: r.parts![0].qty - 1 } };
    const refused = applyFarmCommands(always, short, [deliver(r.id)], T0 + H);
    expect(refused).toMatchObject({ ok: false, code: 'NOT_ENOUGH', detail: { item: r.parts![0].item, need: r.parts![0].qty, have: r.parts![0].qty - 1 } });
  });

  it('the +40 counts toward the day\'s 100: with 80 paid a combo pays its items plus 20; it counts as one of the day\'s 6', () => {
    const s = view(everything(4), T0, always);
    s.board = { ...s.board, day: dayKey(rules, T0), done_today: 5, bonus_today: 80 };
    const slot = reqs(s).findIndex(r => r?.parts);
    const r = req(s, slot);
    const full = stockedAll(s, slot);
    const out = run(full, [deliver(r.id)], T0 + H, always);
    const price = r.parts!.reduce((k, p) => k + floorPrice(rules, membersOf(rules, p.item)[0]) * p.qty, 0);
    expect(out.coins - full.coins).toBe(price + 20);
    expect(out.board).toMatchObject({ done_today: 6, bonus_today: 100 });
    const other = 1 - slot;
    expect(applyFarmCommands(always, stockedAll(out, other), [deliver(req(out, other).id)], T0 + 2 * H)).toMatchObject({ ok: false, code: 'DAILY_LIMIT' });
  });

  it('both slots may ask for the same kind; each counts the whole bag and the first delivered takes its share', () => {
    const s = view(everything(4), T0, always);
    s.board.slots[0].req = { id: 1, template: 'combo_order', item: '@combo', qty: 11, bonus: 40, drawn_at: T0, status: 'accepted',
      parts: [{ template: 'fresh_greens', item: 'crop_carrot', qty: 5 }, { template: 'timber_run', item: 'wood', qty: 6 }] };
    s.board.slots[1].req = { id: 2, template: 'fresh_greens', item: 'crop_carrot', qty: 5, bonus: 10, drawn_at: T0, status: 'open' };
    const bag = { ...s, bag: { ...s.bag, crop_carrot: 5, wood: 6 } };
    const first = run(bag, [deliver(2)], T0 + H, always);
    expect(first.bag.crop_carrot ?? 0).toBe(0);
    expect(applyFarmCommands(always, first, [deliver(1)], T0 + H)).toMatchObject({ ok: false, code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: 5 } });
    const other = run(bag, [deliver(1)], T0 + H, always);
    expect(other.bag.wood ?? 0).toBe(0);
    expect(applyFarmCommands(always, other, [deliver(2)], T0 + H)).toMatchObject({ ok: false, code: 'NOT_ENOUGH' });
  });

  it('the save keeps a combo\'s kinds and the day\'s combo count; a malformed combo is dropped; an old save reads 0 combos', () => {
    const s = view(everything(4), T0, always);
    expect(boardOf(JSON.parse(JSON.stringify(s.board)))).toEqual(s.board);
    const broken = JSON.parse(JSON.stringify(s.board));
    const slot = reqs(s).findIndex(r => r?.parts);
    broken.slots[slot].req.parts = [broken.slots[slot].req.parts[0]];   // 只剩一样
    expect(boardOf(broken).slots.map(sl => sl.req?.parts)).toEqual([undefined]);
    expect(boardOf(broken).slots.length).toBe(1);
    const old = JSON.parse(JSON.stringify(s.board));
    delete old.combo_day;
    delete old.combo_today;
    expect(boardOf(old)).not.toHaveProperty('combo_day');
    expect(boardOf({ ...old, combo_day: 'x', combo_today: 1 })).not.toHaveProperty('combo_day');
  });
});

/** SEN-C-831：技能到这几级（经验取那一级的门槛）。 */
const skilled = (s: ParcelFarmState, levels: Partial<Record<SkillId, number>>): ParcelFarmState => ({ ...structuredClone(s),
  skills: { xp: Object.fromEntries(Object.entries(levels).map(([id, n]) => [id, n! <= 1 ? 0 : rules.skills!.list[id as SkillId].xp[n! - 2]])),
    firsts: [] } });
const withOven = (s: ParcelFarmState): ParcelFarmState =>
  ({ ...structuredClone(s), buildings: [...s.buildings, { id: 6, type: 'oven', model: 'oven', x: 34, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 }] });
/** 这一路抽下来的普通单（两格都放弃、补到下一个玩家日，n 天）。 */
const plainDraws = (start: ParcelFarmState, days: number): BoardRequest[] => {
  const out: BoardRequest[] = [];
  let t = T0, x = view(start, t);
  for (let n = 0; n < days; n++) {
    out.push(...reqs(x).filter((r): r is BoardRequest => r !== null && !r.parts));
    [x, t] = nextDay(x, t, rules, false);
  }
  return out;
};

describe('workshop goods on the board (SEN-C-831, final plan R18; counts and bonus SEN-Q-1349 A)', () => {
  it('what the farm can make now: its building up, the skill open and at the recipe, every input with a source', () => {
    expect(makeableGoods(rules, { ...welcomed(), level: 4 })).toEqual([]);   // 没有加工建筑
    expect(makeableGoods(rules, { ...withMill(welcomed()), level: 2 })).toEqual([]);   // 烹饪 3 级才开（R6）
    expect(makeableGoods(rules, { ...withMill(welcomed()), level: 3 })).toEqual(['wheat_flour']);
    // 烹饪 4 级、种植 1 级：玉米面粉要种植 2 级的玉米、甜菜糖要 4 级的甜菜，都还种不了。
    expect(makeableGoods(rules, skilled({ ...withMill(welcomed()), level: 3 }, { cooking: 4 }))).toEqual(['wheat_flour', 'potato_starch', 'flour_sack']);
    expect(makeableGoods(rules, skilled({ ...withMill(welcomed()), level: 3 }, { cooking: 4, farming: 4 })))
      .toEqual(['wheat_flour', 'corn_flour', 'beet_sugar', 'potato_starch', 'flour_sack']);
    // 面包要蛋（鸡场）和小麦面粉（磨坊）；只有烤炉时只有薯饼。
    const oven = skilled({ ...withOven(welcomed()), level: 5 }, { cooking: 4 });
    expect(makeableGoods(rules, oven)).toEqual(['hash_browns']);
    expect(makeableGoods(rules, withMill(oven))).toEqual(['wheat_flour', 'potato_starch', 'flour_sack', 'hash_browns']);
    expect(makeableGoods(rules, withCoop(withMill(oven)))).toContain('bread');
    // 别的地块上盖着的也算。
    expect(makeableGoods(rules, { ...welcomed(), level: 3, other_buildings: ['mill'] })).toEqual(['wheat_flour']);
    // 蜂蜜、金南瓜还没有来源：烹饪 20 级也做不出蜂蜜蛋糕、金南瓜派；苹果派要盖着苹果树。
    const top = withCoop(withMill(skilled({ ...withOven(welcomed()), level: 15 }, { cooking: 20, farming: 20 })));
    expect(makeableGoods(rules, top)).toEqual(expect.arrayContaining(['bread', 'corn_tortilla', 'pumpkin_pie', 'sweet_potato_pie']));
    expect(makeableGoods(rules, top).filter(id => ['honey_cake', 'golden_pumpkin_pie', 'apple_pie'].includes(id))).toEqual([]);
  });

  it('the rules refuse a goods template that is not `goods: true` or names an item as well', () => {
    const bad = (t: Record<string, unknown>) => () => parseParcelRules({ ...structuredClone(rules),
      requests: { ...structuredClone(rules.requests!), templates: { ...structuredClone(rules.requests!.templates), workshop_goods: t } } });
    expect(bad({ goods: 1 })).toThrow();
    expect(bad({ goods: true, item: 'egg' })).toThrow();
    expect(bad({ goods: true })).not.toThrow();
  });

  it('no workshop, no goods request; with a mill at Lv3 some requests ask for 1–2 wheat flour, +20', () => {
    expect(plainDraws({ ...welcomed(), level: 3 }, 40).filter(r => r.template === 'workshop_goods')).toEqual([]);
    const goods = plainDraws({ ...withMill(welcomed()), level: 3 }, 40).filter(r => r.template === 'workshop_goods');
    expect(goods.length).toBeGreaterThan(0);
    for (const r of goods) {
      expect(r).toMatchObject({ item: 'wheat_flour', bonus: 20 });
      expect(r.qty).toBeGreaterThanOrEqual(1);
      expect(r.qty).toBeLessThanOrEqual(2);
    }
  });

  it('a goods request only names what the farm can make now (no bread without a coop); from Lv8 it asks for 2–3', () => {
    const farm = skilled({ ...withOven(withMill(welcomed())), level: 8 }, { cooking: 4 });
    const can = makeableGoods(rules, farm);
    const goods = plainDraws(farm, 60).filter(r => r.template === 'workshop_goods');
    expect(goods.length).toBeGreaterThan(0);
    expect(new Set(goods.map(r => r.item)).size).toBeGreaterThan(1);
    for (const r of goods) {
      expect(can).toContain(r.item);
      expect(r.qty).toBeGreaterThanOrEqual(2);
      expect(r.qty).toBeLessThanOrEqual(3);
    }
  });

  it('delivering a goods request pays Jasmine\'s price × count + 20', () => {
    const s = view(withMill({ ...welcomed(), level: 3 }), T0);
    s.board.slots[0].req = { id: 9, template: 'workshop_goods', item: 'wheat_flour', qty: 2, bonus: 20, drawn_at: T0, status: 'open' };
    const out = run(stocked(s, 0), [deliver(9)], T0 + H);
    expect(out.coins - s.coins).toBe(2 * 12 + 20);
    expect(out.bag.wheat_flour ?? 0).toBe(0);
  });
});

/**
 * SEN-C-844 每周订单（最终版 SEN-C-748 第 8 节 R18：农场 6 级开，按做得出加工品的设施种数出单，1–2 座 1 件加工品加原料，3 座以上 3–5 种；
 * 最终版没写的数照 SEN-Q-1363 推荐 A）。T0 是玩家日 11-23（周一）早上 8 点：这周从 11-23 的 4 点起，到 11-30 的 4 点。
 */
describe('weekly orders (SEN-C-844, final plan R18)', () => {
  const W = weekOf(rules, 1, T0);
  const lv = (level: number, s: ParcelFarmState = welcomed()) => ({ ...structuredClone(s), level });
  /** 磨坊、烤炉、织布机（加羊圈）：烹饪、制造、种植 4 级时三种设施都做得出东西。 */
  const three = (level = 8): ParcelFarmState => skilled({ ...withPen(withOven(withMill(welcomed()))), level,
    buildings: [...withPen(withOven(withMill(welcomed()))).buildings, { id: 7, type: 'loom', model: 'loom', x: 40, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 }] },
  { cooking: 4, crafting: 4, farming: 4 });
  const weekly = (s: ParcelFarmState) => s.board.weekly?.req ?? null;
  const parts = (r: BoardRequest) => partsOf(r);
  /** 背包里放够这张每周订单的每一样。 */
  const stockWeekly = (s: ParcelFarmState): ParcelFarmState => {
    const out = structuredClone(s);
    for (const p of parts(weekly(out)!)) out.bag[p.item] = (out.bag[p.item] ?? 0) + p.qty;
    return out;
  };

  it('a week runs from a Monday\'s player-day rollover to the next', () => {
    expect(dayKey(rules, W.start)).toBe(W.week);
    expect(new Date(`${W.week}T12:00:00Z`).getUTCDay()).toBe(1);
    expect(W.end - W.start).toBe(7 * 24 * H);
    expect(W.start).toBeLessThanOrEqual(T0);
    expect(W.end).toBeGreaterThan(T0);
    expect(weekOf(rules, 1, W.end - 1).week).toBe(W.week);
    expect(weekOf(rules, 1, W.end).start).toBe(W.end);
    // weekday 换成周三，周三的换日时刻起算。
    expect(new Date(`${weekOf(rules, 3, T0).week}T12:00:00Z`).getUTCDay()).toBe(3);
  });

  it('none before Lv6, none without a processing building that can make something; the two daily slots are unchanged', () => {
    expect(view(lv(5, withMill(welcomed())), T0).board.weekly).toBeUndefined();
    expect(view(lv(6), T0).board.weekly).toBeUndefined();
    // 有织布机但没有羊圈（毛线没有原料）：做不出，不出。
    const loomOnly = lv(8, skilled({ ...welcomed(), buildings: [{ id: 7, type: 'loom', model: 'loom', x: 40, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 }] },
      { crafting: 4 }));
    expect(goodsBuildings(rules, loomOnly)).toBe(0);
    expect(view(loomOnly, T0).board.weekly).toBeUndefined();
    const withWeekly = view(lv(6, withMill(welcomed())), T0), without = view(lv(6, withMill(welcomed())), T0, noWeekly);
    expect(withWeekly.board.slots.map(sl => sl.req && { ...sl.req, id: 0 })).toEqual(without.board.slots.map(sl => sl.req && { ...sl.req, id: 0 }));
    expect(withWeekly.board.slots.length).toBe(2);
  });

  it('1–2 kinds of facility: 1 processed good the farm can make plus 2–3 raw kinds at the combo counts, +100, drawn at the week\'s start', () => {
    for (const farm of [lv(6, withMill(welcomed())), lv(8, skilled(withOven(withMill(welcomed())), { cooking: 4, farming: 4 }))]) {
      expect(goodsBuildings(rules, farm)).toBeLessThanOrEqual(2);
      const can = makeableGoods(rules, farm);
      for (let n = 0; n < 12; n++) {
        const at = W.start + n * 7 * 24 * H + H;
        const r = weekly(view(farm, at))!;
        expect(r).toMatchObject({ template: 'weekly_order', item: '@combo', bonus: 100, drawn_at: weekOf(rules, 1, at).start, status: 'open' });
        const goods = parts(r).filter(p => p.template === 'weekly_order'), raw = parts(r).filter(p => p.template !== 'weekly_order');
        expect(goods.length).toBe(1);
        expect(can).toContain(goods[0].item);
        expect(goods[0].qty).toBe(1);
        expect([2, 3]).toContain(raw.length);
        for (const p of raw) {
          expect(['fresh_greens', 'timber_run', 'stone_order']).toContain(p.template);   // 没有鸡场、牛棚、羊圈
          const [lo, hi] = rules.requests!.weekly!.raw_qty[p.template];
          expect(p.qty).toBeGreaterThanOrEqual(lo);
          expect(p.qty).toBeLessThanOrEqual(hi);
          expect(p.item).toBe(rules.requests!.templates[p.template].item);
        }
        expect(r.qty).toBe(parts(r).reduce((a, p) => a + p.qty, 0));
      }
    }
  });

  it('with a coop eggs may be one of the raw kinds', () => {
    const items = new Set<string>();
    for (let n = 0; n < 30; n++) for (const p of parts(weekly(view(lv(6, withCoop(withMill(welcomed()))), W.start + n * 7 * 24 * H + H))!)) items.add(p.item);
    expect(items).toContain('egg');
    expect(items).not.toContain('milk');
  });

  it('3 kinds of facility or more: 3–5 different processed goods it can make, 1–2 each, no raw', () => {
    const farm = three();
    expect(goodsBuildings(rules, farm)).toBe(3);
    const can = makeableGoods(rules, farm);
    const sizes = new Set<number>();
    for (let n = 0; n < 20; n++) {
      const r = weekly(view(farm, W.start + n * 7 * 24 * H + H))!;
      const ps = parts(r);
      sizes.add(ps.length);
      expect(ps.length).toBeGreaterThanOrEqual(3);
      expect(ps.length).toBeLessThanOrEqual(5);
      expect(new Set(ps.map(p => p.item)).size).toBe(ps.length);
      for (const p of ps) {
        expect(p.template).toBe('weekly_order');
        expect(can).toContain(p.item);
        expect([1, 2]).toContain(p.qty);
      }
      // 按配方先后列出。
      expect(ps.map(p => can.indexOf(p.item))).toEqual([...ps.map(p => can.indexOf(p.item))].sort((a, b) => a - b));
    }
    expect(sizes.size).toBeGreaterThan(1);
  });

  it('delivering it pays each piece at Jasmine\'s price + 100, outside the day\'s 6 requests and 100 bonus, and no more that week', () => {
    const s = view(lv(6, withMill(welcomed())), T0);
    const r = weekly(s)!;
    // 当天已交满 6 单、完成奖 100 也发完了：日常单交不了，每周订单照交、照发 100。
    const capped = stockWeekly({ ...s, board: { ...s.board, day: dayKey(rules, T0), done_today: 6, bonus_today: 100 } });
    const out = run(capped, [deliver(r.id)], T0 + H);
    const base = parts(r).reduce((a, p) => a + floorPrice(rules, p.item) * p.qty, 0);
    expect(out.coins - capped.coins).toBe(base + 100);
    expect(out.board).toMatchObject({ done_today: 6, bonus_today: 100, weekly: { week: W.week, req: null } });
    expect(out.requests_done).toBe(capped.requests_done);
    for (const p of parts(r)) expect(out.bag[p.item] ?? 0).toBe(capped.bag[p.item] - p.qty);
    expect(out.board.slots.map(sl => sl.req?.id)).toEqual(capped.board.slots.map(sl => sl.req?.id));
    // 这周再读档也不再出；下周一换周后出新的一张。
    expect(view(out, W.end - 1).board.weekly).toEqual({ week: W.week, req: null });
    const next = view(out, W.end + 1).board.weekly!;
    expect(next.week).toBe(weekOf(rules, 1, W.end).week);
    expect(next.req!.id).toBeGreaterThan(r.id);
    expect(next.req!.drawn_at).toBe(W.end);
  });

  it('short of any kind it is refused whole; it can be tracked but never dropped', () => {
    const s = stockWeekly(view(lv(6, withMill(welcomed())), T0));
    const r = weekly(s)!;
    const short = structuredClone(s);
    short.bag[parts(r)[0].item] -= 1;
    const refused = applyFarmCommands(rules, short, [deliver(r.id)], T0 + H);
    expect(refused).toMatchObject({ ok: false, code: 'NOT_ENOUGH', detail: { item: parts(r)[0].item, need: parts(r)[0].qty } });
    expect(applyFarmCommands(rules, s, [{ type: 'drop_request', request: r.id }], T0 + H)).toMatchObject({ ok: false, code: 'CANNOT_DROP' });
    const tracked = run(s, [{ type: 'accept_request', request: r.id }], T0 + H);
    expect(weekly(tracked)!.status).toBe('accepted');
  });

  it('not delivered by the next Monday it is gone (tracked or not); a new one is drawn for the new week', () => {
    const s = run(view(lv(6, withMill(welcomed())), T0), [], T0);
    const r = weekly(s)!;
    const tracked = run(s, [{ type: 'accept_request', request: r.id }], T0 + H);
    expect(weekly(view(tracked, W.end - 1))!.id).toBe(r.id);
    const later = view(tracked, W.end);
    expect(weekly(later)!.id).not.toBe(r.id);
    expect(weekly(later)!.status).toBe('open');
    expect(applyFarmCommands(rules, stockWeekly(tracked), [deliver(r.id)], W.end)).toMatchObject({ ok: false, code: 'NO_REQUEST' });
    // 两周没来：只看到这一周的。
    expect(view(tracked, W.end + 8 * 24 * H).board.weekly!.week).toBe(weekOf(rules, 1, W.end + 8 * 24 * H).week);
    // 新一周不够条件了（规则改到 9 级起）：旧的去掉，不出新的。
    const raised = parseParcelRules({ ...structuredClone(rules), requests: { ...structuredClone(rules.requests!),
      weekly: { ...structuredClone(rules.requests!.weekly!), min_level: 9 } } });
    expect(view(tracked, W.end, raised).board.weekly).toBeUndefined();
  });

  it('its id is WEEKLY_ID_BASE + the week\'s first player day and takes no seq: the slots draw as without it', () => {
    const s = view(lv(6, withMill(welcomed())), T0);
    expect(weekly(s)!.id).toBe(WEEKLY_ID_BASE + W.first);
    const without = view(lv(6, withMill(welcomed())), T0, noWeekly);
    expect(s.board.seq).toBe(without.board.seq);
    expect(s.board.slots).toEqual(without.board.slots);
    expect(weekly(view(s, W.end))!.id).toBe(WEEKLY_ID_BASE + W.first + 7);
  });

  it('a slot refilled between the read and the first command leaves the weekly order as read (same kinds, same id)', () => {
    // 存档里还没有这周的单（例如刚到 6 级），第二格放弃过、T0 + 2 h 补位。
    const saved = view(lv(6, withMill(welcomed())), T0 - H);
    delete saved.board.weekly;
    saved.board.slots[1] = { req: null, refill_at: T0 + 2 * H };
    const read = view(saved, T0 + H);   // 读档：第二格还空着，每周订单在副本上抽出来
    const shown = weekly(read)!;
    expect(read.board.slots[1].req).toBeNull();
    // 第一条命令在第二格补位之后：补位先拿编号，每周订单照样是读档看到的那张。
    const out = run(saved, [{ type: 'accept_request', request: shown.id }], T0 + 3 * H);
    expect(out.board.slots[1].req).not.toBeNull();
    expect(out.board.slots[1].req!.id).not.toBe(shown.id);
    expect(weekly(out)).toEqual({ ...shown, status: 'accepted' });
  });

  it('reaching Lv6 (or building a mill) mid-week draws that week\'s order at once, dated the week\'s start', () => {
    const s = view(lv(5, withMill(welcomed())), T0);
    expect(s.board.weekly).toBeUndefined();
    const up = view({ ...structuredClone(s), level: 6 }, T0 + 2 * 24 * H);
    expect(weekly(up)).toMatchObject({ drawn_at: W.start, template: 'weekly_order' });
    // 读档（副本）和下一条命令补到的是同一张、同一个编号。
    const ran = run({ ...structuredClone(s), level: 6 }, [], T0 + 2 * 24 * H);
    expect(ran.board.weekly).toEqual(up.board.weekly);
  });

  it('an old save without it reads as before; a malformed one is dropped and its id kept out of reuse', () => {
    expect(boardOf({ slots: [], seq: 3, day: null, done_today: 0, bonus_today: 0 }).weekly).toBeUndefined();
    const good = { week: '2026-11-23', req: { id: WEEKLY_ID_BASE + 20415, template: 'weekly_order', item: 'wheat_flour', qty: 1, bonus: 100, drawn_at: 1,
      status: 'open' } };
    // 它的编号不算进 seq（日常单接着从 4 编）。
    expect(boardOf({ slots: [], seq: 3, weekly: good })).toMatchObject({ seq: 3, weekly: good });
    expect(boardOf({ slots: [], seq: 3, weekly: { week: 'monday', req: null } }).weekly).toBeUndefined();
    expect(boardOf({ slots: [], seq: 3, weekly: { week: '2026-11-23', req: { id: 0 } } }).weekly).toBeUndefined();
    expect(boardOf({ slots: [], seq: 3, weekly: { week: '2026-11-23', req: null } }).weekly).toEqual({ week: '2026-11-23', req: null });
  });

  it('refuses malformed weekly rules at load time; rules without it have no weekly order', () => {
    const w = rules.requests!.weekly!;
    const bad = (change: Record<string, unknown>) => () => parseParcelRules({ ...structuredClone(rules),
      requests: { ...structuredClone(rules.requests!), weekly: { ...structuredClone(w), ...change } } });
    expect(bad({})).not.toThrow();
    expect(bad({ template: 'fresh_greens' })).toThrow();
    expect(bad({ template: 'combo_order' })).toThrow();
    expect(bad({ min_level: 0 })).toThrow();
    expect(bad({ weekday: 0 })).toThrow();
    expect(bad({ weekday: 8 })).toThrow();
    expect(bad({ bonus: -1 })).toThrow();
    expect(bad({ sizes: [] })).toThrow();
    expect(bad({ sizes: [{ ...w.sizes[1] }] })).toThrow();   // 要从 1 种起
    expect(bad({ sizes: [w.sizes[0], { ...w.sizes[1], buildings: 1 }] })).toThrow();
    expect(bad({ sizes: [{ ...w.sizes[0], goods: [2, 1] }] })).toThrow();
    expect(bad({ sizes: [{ ...w.sizes[0], goods: [1, 6], raw: [0, 3] }] })).toThrow();   // 合计超过 8 样
    expect(bad({ raw_qty: { workshop_goods: [1, 2] } })).toThrow();
    expect(bad({ raw_qty: { nope: [1, 2] } })).toThrow();
    expect(bad({ raw_qty: { fresh_greens: [3, 2] } })).toThrow();
    expect(view(lv(8, withMill(welcomed())), T0, noWeekly).board.weekly).toBeUndefined();
  });
});

/**
 * 客户端和服务端同一套委托板规则：tests/dynamic_farm/fixtures/request_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_parcel_board.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 * 没有 commands 的用例是读档（在副本上补到 now）。
 */
describe('C-191 the client runs the same request cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'request_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(12));
  for (const c of shared.cases) {
    it(c.name, () => {
      if (!c.commands) {
        const v = view(structuredClone(c.farm), c.now);
        expect({ ok: true, board: v.board, bag: v.bag, coins: v.coins, requests_done: v.requests_done }).toEqual(c.expect);
        return;
      }
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
      expect(r.ok ? { ok: true, board: r.state.board, bag: r.state.bag, coins: r.state.coins, requests_done: r.state.requests_done }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
    });
  }
});
