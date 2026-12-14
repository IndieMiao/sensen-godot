/**
 * C-191：生成 tests/dynamic_farm/fixtures/request_cases.json（驿站委托板的共用用例）。每个用例按服务端规则算出 expect，
 * server/test/parcels/requests.test.ts 和 tests/dynamic_farm/test_parcel_board.gd 各跑一遍，两边都要等于它。
 * 改了 requests.ts 或 dynamic_farm.json 的 requests 后重新生成，再逐条核对差异：
 *   pnpm --dir server exec tsx tools/gen_request_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../src/parcels/farm.js';
import { emptyFishing } from '../src/parcels/fishing.js';
import { emptyKitchen } from '../src/parcels/kitchen.js';
import { settleBoard, type BoardRequest } from '../src/parcels/requests.js';
import { loadParcelRules } from '../src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = 1795406400000;
const H = 3_600_000;
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'request_cases.json');

const view = (s: ParcelFarmState, now: number): ParcelFarmState => {
  const v = withEconomy(s);
  settleBoard(rules, v, now);
  return v;
};
const run = (s: ParcelFarmState, commands: FarmCommand[], now: number): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
};
/** 存档里的样子（JSON 往返）。 */
const saved = (s: ParcelFarmState): ParcelFarmState => JSON.parse(JSON.stringify(s));
/** 首次进入后的农场；SEN-C-776（R25）开局礼包里井和鸡舍的木石当已经用掉（委托单数的是另外攒的木石）。 */
const welcomed = (extra: Partial<ParcelFarmState> = {}): ParcelFarmState => {
  const s = welcome(rules, emptyFarm(), T0)!;
  delete s.bag.wood;
  delete s.bag.stone;
  return { ...s, ...extra };
};
const coop = { id: 2, type: 'coop', model: 'chicken_yard', x: 10, y: 10, width: 7, depth: 5, rotation: 0, built_at: T0,
  animals: ['hen_white', 'hen_brown', 'hen_white'] };
const req = (s: ParcelFarmState, slot: number) => s.board.slots[slot].req!;
const stock = (s: ParcelFarmState, slot: number, short = 0): ParcelFarmState => {
  const out = saved(s), r = req(out, slot);
  out.bag[r.item] = (out.bag[r.item] ?? 0) + r.qty - short;
  return out;
};

interface Case { name: string; farm: ParcelFarmState; commands?: FarmCommand[]; now: number }
const cases: Case[] = [];
const add = (name: string, farm: ParcelFarmState, now: number, commands?: FarmCommand[]) => cases.push({ name, farm: saved(farm), now, commands });

const fresh = welcomed();
add('the first read after entering fills both slots from the entry time', fresh, T0 + 5000);
const old = saved(welcomed()) as Partial<ParcelFarmState>;
delete old.board;
delete old.requests_done;
add('a save from before the board, entered 40 days ago: both slots drawn, swapped to the latest 72 h period', old as ParcelFarmState, T0 + 40 * 24 * H);
add('with a coop eggs may be drawn; at Lv4 each kind draws from its own Lv4 band', welcomed({ buildings: [coop], level: 4 }), T0 + 1000);
const shown = view(fresh, T0);
add('accepting the first request keeps it, now tracked', shown, T0 + H, [{ type: 'accept_request', request: 1 }]);
add('accepting it twice is refused', shown, T0 + H, [{ type: 'accept_request', request: 1 }, { type: 'accept_request', request: 1 }]);
add('an unknown request is refused', shown, T0 + H, [{ type: 'deliver_request', request: 9 }]);
add('delivering an open request pays Jasmine\'s price × count + 10 and refills the slot at once', stock(shown, 0), T0 + 2 * H,
  [{ type: 'deliver_request', request: 1 }]);
const eggs = view(welcomed({ buildings: [coop] }), T0);
eggs.board.slots[1].req = { id: 2, template: 'egg_basket', item: 'egg', qty: 2, bonus: 20, drawn_at: T0, status: 'accepted' };
add('delivering a tracked egg request: 2 eggs pay 2 × 20 + 20', stock(eggs, 1), T0 + 3 * H, [{ type: 'deliver_request', request: 2 }]);
add('one item short: refused, nothing changes', stock(shown, 1, 1), T0 + 2 * H,
  [{ type: 'accept_request', request: 2 }, { type: 'deliver_request', request: 2 }]);
const dropped = run(shown, [{ type: 'drop_request', request: 2 }], T0 + H);
add('dropping empties the slot for 8 h', shown, T0 + H, [{ type: 'drop_request', request: 2 }]);
add('a dropped slot is still empty just before 8 h', dropped, T0 + 9 * H - 1);
add('a dropped slot is drawn again at 8 h, read later', dropped, T0 + 11 * H);
const tracked = run(shown, [{ type: 'accept_request', request: 2 }], T0 + H);
add('an open request is swapped 72 h after it was drawn; the tracked one stays', tracked, T0 + 72 * H + 1);
let six = shown;
for (let n = 0; n < 6; n++) six = run(stock(six, 0), [{ type: 'deliver_request', request: req(six, 0).id }], T0 + (n + 1) * 60_000);
add('the seventh delivery of a player day is refused', stock(six, 0), T0 + 10 * 60_000, [{ type: 'deliver_request', request: req(six, 0).id }]);
add('the next player day it goes and the day counts restart', stock(six, 0), T0 + 24 * H, [{ type: 'deliver_request', request: req(six, 0).id }]);
const lv4 = view(welcomed({ buildings: [coop], level: 4 }), T0);
lv4.board = { ...lv4.board, day: '2026-11-22', done_today: 4, bonus_today: 90 };
lv4.board.slots[0].req = { id: 1, template: 'egg_basket', item: 'egg', qty: 4, bonus: 20, drawn_at: T0, status: 'open' };
add('with 10 of the day\'s 100 left a +20 egg request pays 10 of it (Lv4)', stock(lv4, 0), T0 + H, [{ type: 'deliver_request', request: 1 }]);
add('a delivery that would pass the coin cap is refused', { ...stock(shown, 0), coins: 1_000_000_000 - 5 }, T0 + H,
  [{ type: 'deliver_request', request: 1 }]);
add('delivering both in one batch refills both slots', stock(stock(shown, 0), 1), T0 + H,
  [{ type: 'deliver_request', request: 1 }, { type: 'deliver_request', request: 2 }]);

// C-237：菜和鱼的单。钓到过 5 条、近 3 天钓过才出鱼单，做出过 5 道、近 3 天做过才出菜单；交单按组凑数，各按自己的售价。
const habits = (at: number, fish = 5, dishes = 5): Partial<ParcelFarmState> => ({
  fishing: { ...emptyFishing(), caught: { fish_carp: fish }, landed_at: at },
  kitchen: { ...emptyKitchen(), cooked: dishes, cooked_at: at },
});
add('fished and cooked an hour before the 72 h swap (5 each): a dish and a fish request are drawn (Lv4 bands)',
  welcomed({ ...habits(T0 + 71 * H), level: 4 }), T0 + 72 * H + 1000);
add('4 fish and 4 dishes are not enough: the same swap draws farm requests', welcomed({ ...habits(T0 + 71 * H, 4, 4), level: 4 }), T0 + 72 * H + 1000);
add('the last catch and dish exactly 72 h before the swap: no fish or dish requests', welcomed({ ...habits(T0), level: 4 }), T0 + 72 * H + 1000);
const catchBoard = view(welcomed(habits(T0)), T0);
catchBoard.board.slots[0].req = { id: 1, template: 'fresh_catch', item: '@common_fish', qty: 3, bonus: 10, drawn_at: T0, status: 'open' };
catchBoard.board.slots[1].req = { id: 2, template: 'home_cooking', item: '@dish_tier_1', qty: 2, bonus: 20, drawn_at: T0, status: 'accepted' };
add('a fish request takes the cheapest common fish first: 3 + 4 + 4 + 10; a dish request the lowest quality first: 3 + 14 + 20',
  { ...catchBoard, bag: { ...catchBoard.bag, fish_crucian: 1, fish_carp: 1, fish_mullet: 2, fish_perch: 1, dish_herbal_tea: 1,
    'dish_herb_roast_potatoes@good': 1, 'dish_carrot_cake@perfect': 1, dish_custard_roll: 2 } }, T0 + H,
  [{ type: 'deliver_request', request: 1 }, { type: 'deliver_request', request: 2 }]);
add('tier-2 dishes do not count for a dish request: one short', { ...catchBoard, bag: { ...catchBoard.bag, dish_corn_cake: 1, dish_custard_roll: 2 } },
  T0 + H, [{ type: 'deliver_request', request: 2 }]);

// C-696：组合单（所有者 SEN-Q-1096、Q-1104、Q-1107）。4 级起每张新单 20%，每天最多 1 张，2–8 样，完成奖 40。
const barn = { id: 3, type: 'barn', model: 'cow_barn', x: 20, y: 10, width: 11, depth: 6, rotation: 0, built_at: T0, animals: ['cow', 'cow'],
  cutouts: [[0, 0, 2, 2]] as [number, number, number, number][] };
const pen = { id: 4, type: 'sheep_pen', model: 'sheep_pen', x: 2, y: 20, width: 6, depth: 6, rotation: 0, built_at: T0, animals: ['sheep', 'sheep'] };
/** 8 种都能出：三种养殖建筑都有，近 3 天钓过、做过菜（在 at）。 */
const all8 = (level: number, at: number) => welcomed({ buildings: [coop, barn, pen], level, ...habits(at) });
// 72 h 换一期：找第一期抽到组合单的（按服务端规则；规则或哈希不变时总是同一期）。
let swap = 0;
for (let n = 1; n < 200 && !swap; n++) {
  const at = T0 + n * 72 * H + 1000;
  if (view(all8(4, at - H), at).board.slots.some(sl => sl.req?.parts)) swap = at;
}
if (!swap) throw new Error('no combo drawn in 200 swaps');
add('Lv4 with all 8 kinds open: the first 72 h swap drawing a combo order (kinds in the rules\' order, +40, the day\'s combo count)',
  all8(4, swap - H), swap);
add('the same swap at Lv3: no combo order', all8(3, swap - H), swap);
const comboBoard = view(all8(4, T0), T0);
comboBoard.board.slots[0].req = { id: 1, template: 'combo_order', item: '@combo', qty: 10, bonus: 40, drawn_at: T0, status: 'accepted',
  parts: [{ template: 'fresh_greens', item: 'crop_carrot', qty: 5 }, { template: 'fresh_catch', item: '@common_fish', qty: 3 },
    { template: 'home_cooking', item: '@dish_tier_1', qty: 2 }] };
comboBoard.board.slots[1].req = { id: 2, template: 'fresh_greens', item: 'crop_carrot', qty: 5, bonus: 10, drawn_at: T0, status: 'open' };
comboBoard.board.seq = 2;
comboBoard.board.combo_day = '2026-11-22';
comboBoard.board.combo_today = 1;
const comboBag = { crop_carrot: 5, fish_crucian: 1, fish_carp: 2, dish_herbal_tea: 1, 'dish_carrot_cake@perfect': 1 };
add('delivering a combo order takes every kind at once: 5 × 12 + 3 + 4 + 4 + 3 + 30 + 40, and refills the slot at once',
  { ...comboBoard, bag: { ...comboBoard.bag, ...comboBag } }, T0 + H, [{ type: 'deliver_request', request: 1 }]);
add('a combo order one dish short is refused whole: nothing taken', { ...comboBoard, bag: { ...comboBoard.bag, ...comboBag, 'dish_carrot_cake@perfect': 0 } },
  T0 + H, [{ type: 'deliver_request', request: 1 }]);
add('both slots ask for carrots: the plain one delivered first takes them and the combo order is then refused',
  { ...comboBoard, bag: { ...comboBoard.bag, ...comboBag } }, T0 + H, [{ type: 'deliver_request', request: 2 }, { type: 'deliver_request', request: 1 }]);
add('with 80 of the day\'s 100 paid a combo order pays its +40 as 20', { ...comboBoard, bag: { ...comboBoard.bag, ...comboBag },
  board: { ...comboBoard.board, day: '2026-11-22', done_today: 3, bonus_today: 80 } }, T0 + H, [{ type: 'deliver_request', request: 1 }]);
const refill = structuredClone(comboBoard);
refill.board.slots[1] = { req: null, refill_at: T0 + H };
add('a combo order up and already one today: the other slot refills with a plain request avoiding its kinds', refill, T0 + 2 * H);
const oldCombo = saved(comboBoard) as ParcelFarmState & { board: Record<string, unknown> };
delete oldCombo.board.combo_day;
delete oldCombo.board.combo_today;
(oldCombo.board.slots as { req: Record<string, unknown> }[])[0].req.parts = [{ template: 'fresh_greens', item: 'crop_carrot', qty: 5 }];
add('a save whose combo order has one kind left drops it (malformed); without the day\'s combo count none was drawn', oldCombo, T0 + 2 * H);

// SEN-C-831（最终版 R18，件数和完成奖 SEN-Q-1349 A）：加工品单从现在做得出的加工品里挑一样；1–7 级 1–2 件、8 级起 2–3 件，完成奖 20。
const xpAt = (id: 'cooking' | 'farming', level: number) => (level <= 1 ? 0 : rules.skills!.list[id].xp[level - 2]);
const mill = { id: 5, type: 'mill', model: 'mill', x: 30, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 };
const oven = { id: 6, type: 'oven', model: 'oven', x: 34, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 };
/** 72 h 换一期：找第一期抽到 test 的（按服务端规则；规则或哈希不变时总是同一期）。 */
const firstSwap = (farm: (at: number) => ParcelFarmState, test: (r: BoardRequest) => boolean): number => {
  for (let n = 1; n < 200; n++) {
    const at = T0 + n * 72 * H + 1000;
    if (view(farm(at), at).board.slots.some(sl => sl.req && test(sl.req))) return at;
  }
  throw new Error('nothing drawn in 200 swaps');
};
const millLv3 = () => welcomed({ buildings: [mill], level: 3 });
add('a mill at Lv3 (Cooking 1): the first 72 h swap drawing a goods request asks for 1–2 wheat flour, +20',
  millLv3(), firstSwap(millLv3, r => r.template === 'workshop_goods'));
add('the same swap without the mill: no goods request', welcomed({ level: 3 }), firstSwap(millLv3, r => r.template === 'workshop_goods'));
const bakery = () => welcomed({ buildings: [mill, oven], level: 8, skills: { xp: { cooking: xpAt('cooking', 4) }, firsts: [] } });
add('a mill and an oven at Lv8 (Cooking 4, no coop): a goods request names only what it can make (no bread), 2–3 of it',
  bakery(), firstSwap(bakery, r => r.template === 'workshop_goods'));
const goodsBoard = view(millLv3(), T0);
goodsBoard.board.slots[0].req = { id: 1, template: 'workshop_goods', item: 'wheat_flour', qty: 2, bonus: 20, drawn_at: T0, status: 'open' };
add('delivering a goods request: 2 wheat flour pay 2 × 12 + 20', { ...goodsBoard, bag: { ...goodsBoard.bag, wheat_flour: 2 } }, T0 + H,
  [{ type: 'deliver_request', request: 1 }]);
const goodsCombo = (at: number) => ({ ...all8(4, at - H), buildings: [coop, barn, pen, mill] });
add('Lv4 with a mill: the first 72 h swap drawing a combo order with goods in it (1–2 wheat flour)',
  goodsCombo(firstSwap(goodsCombo, r => Boolean(r.parts?.some(p => p.template === 'workshop_goods')))),
  firstSwap(goodsCombo, r => Boolean(r.parts?.some(p => p.template === 'workshop_goods'))));

// SEN-C-844（最终版 R18：农场 6 级开，1–2 座设施 1 件加工品加原料，3 座以上 3–5 种；所有者 SEN-Q-1363：每个玩家日一张、完成奖 200，其余照方案 A）：
// 每日订单。T0 是玩家日 11-22 晚上 8 点，T0 + 8 h 换到 11-23。
const DAY_END = T0 + 8 * H;
const millLv6 = () => welcomed({ buildings: [mill], level: 6 });
add('Lv6 with a mill: the read draws the day\'s order (1 wheat flour + 2–3 raw kinds, +200), dated the day\'s start', millLv6(), T0 + 5000);
add('the same at Lv5: no daily order', welcomed({ buildings: [mill], level: 5 }), T0 + 5000);
add('Lv6 with no processing building: no daily order', welcomed({ level: 6 }), T0 + 5000);
const loom = { id: 7, type: 'loom', model: 'loom', x: 40, y: 20, width: 3, depth: 3, rotation: 0, built_at: T0 };
const threeKinds = welcomed({ buildings: [mill, oven, loom, pen], level: 8,
  skills: { xp: { cooking: xpAt('cooking', 4), crafting: rules.skills!.list.crafting.xp[2], farming: xpAt('farming', 4) }, firsts: [] } });
add('Lv8 with a mill, an oven and a loom (3 kinds): 3–5 processed goods, no raw', threeKinds, T0 + 5000);
const orderBoard = view(millLv6(), T0);
const od = orderBoard.board.daily_order!.req!;
const orderStocked = (s: ParcelFarmState, short = 0): ParcelFarmState => {
  const out = saved(s);
  (out.board.daily_order!.req!.parts ?? []).forEach((p, i) => { out.bag[p.item] = (out.bag[p.item] ?? 0) + p.qty - (i === 0 ? short : 0); });
  return out;
};
add('delivering the daily order at the day\'s cap: every piece at its price + 200, the day\'s counts unchanged',
  { ...orderStocked(orderBoard), board: { ...orderBoard.board, day: '2026-11-22', done_today: 6, bonus_today: 100 } }, T0 + H,
  [{ type: 'deliver_request', request: od.id }]);
add('the daily order one piece short is refused whole', orderStocked(orderBoard, 1), T0 + H, [{ type: 'deliver_request', request: od.id }]);
add('the daily order cannot be dropped', orderBoard, T0 + H, [{ type: 'accept_request', request: od.id }, { type: 'drop_request', request: od.id }]);
const orderDone = run(orderStocked(orderBoard), [{ type: 'deliver_request', request: od.id }], T0 + H);
add('delivered: none more before the rollover', orderDone, DAY_END - 1);
add('delivered: after the rollover a new one for the new day', orderDone, DAY_END + 1000);
// 读档在副本上抽出今天的单之后、第一条命令之前第二格补位：补位拿 seq，每日订单的内容和编号（DAILY_ORDER_ID_BASE + 这一天的序号）不变。
const unsaved = view(millLv6(), T0 - H);
delete unsaved.board.daily_order;
unsaved.board.slots[1] = { req: null, refill_at: T0 + 2 * H };
add('read before a slot refills: the daily order drawn on the copy, the slot still empty', unsaved, T0 + H);
add('the first command after the slot refilled tracks the daily order by the id the read showed (same kinds)', unsaved, T0 + 3 * H,
  [{ type: 'accept_request', request: view(unsaved, T0 + H).board.daily_order!.req!.id }]);
add('not delivered by the rollover (tracked): gone, a new one for the new day',
  run(orderBoard, [{ type: 'accept_request', request: od.id }], T0 + H), DAY_END);

const expect = (c: Case) => {
  if (!c.commands) {
    const v = view(structuredClone(c.farm), c.now);
    return { ok: true, board: v.board, bag: v.bag, coins: v.coins, requests_done: v.requests_done };
  }
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
  return r.ok ? { ok: true, board: r.state.board, bag: r.state.bag, coins: r.state.coins, requests_done: r.state.requests_done }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
};
writeFileSync(OUT, `${JSON.stringify({
  _note: 'C-191 request board: each case runs through server/src/parcels/farm.ts (server/test/parcels/requests.test.ts) and '
    + 'modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_parcel_board.gd); both must give `expect`. A case without '
    + '`commands` is a read (the board settled on a copy at `now`). Generated by server/tools/gen_request_cases.ts from the server '
    + 'rules: Jasmine\'s price × count + bonus, count and bonus by item and farm level (owner SEN-Q-281, C-197); fish and dish requests '
    + '(C-237, SEN-C-223 §7, owner SEN-Q-342) take any of their group, each paid at its own price; combo orders (C-696, owner '
    + 'SEN-Q-1096 / Q-1104 / Q-1107) ask for 2–8 kinds at once, paid at their prices plus 40; a goods request (SEN-C-831, final plan R18, '
    + 'SEN-Q-1349) names one processed good the farm can make now; the daily order (SEN-C-844, final plan R18, owner SEN-Q-1363) sits in '
    + '`board.daily_order` from Lv6, one a player day (seeded by entry time and day, its id outside the slots\' seq), by the kinds of processing building that can make something, outside the day\'s counts, and cannot be dropped.',
  cases: cases.map(c => ({ ...c, expect: expect(c) })),
}, null, 1)}\n`);
console.log(`${cases.length} cases → ${OUT}`);
