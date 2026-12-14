/**
 * 驿站委托板（C-191，0.4.6）：照搬 P0 的系统委托板（server/src/p0/boards.ts，方案 §9.6、§9.13.2），去掉跨城和地区、探索类，
 * 挂在华盛顿广场驿站。数值都在 dynamic_farm.json 的 requests；报酬和每单件数按所有者 SEN-Q-281（推翻 Q-278，
 * 采纳数值评审 SEN-C-189 第 4.1 节）改过（C-197）：
 * - slots 个单子格；交完 done_refill_seconds 后补（默认立即），放弃 drop_refill_seconds 后补（8 小时），
 *   开着没人接 expire_seconds 后换一张（72 小时）；接了（accept_request）不过期，但占着格。
 * - 交单（deliver_request）不要求先接：背包里够数就扣物品、加金币。报酬 = 地板价 × 件数 + 完成奖；
 *   地板价是 Jasmine 的售价 × floor_percent%（向下取整；C-197 起 100，即售价），件数和完成奖按抽单时的农场等级取一档：
 *   模板自己写了 tiers 用它的，否则用这种物品在 item_tiers 里的（C-197：胡萝卜、木材、石头完成奖 10，蛋、奶、羊毛 20），
 *   都没有用公共的 tiers。
 * - 每个玩家日（同体力，energy.day）最多交 daily_max 单，完成奖合计不超过 daily_bonus_max；到上限后照常能接、
 *   能放弃，交单被拒（DAILY_LIMIT）。
 * - 单子只按玩家已有的出：模板写了 building 的（鸡蛋要鸡场），玩家有这类建筑才抽得到（SEN-C-779 起任一块地上有都算，
 *   别的地块的记在 other_buildings）；两格尽量不重样。
 * - 累计完成的单数存在 requests_done（羊圈解锁要用，SEN-C-176）。
 * - 菜和鱼的单（C-237，数值表 SEN-C-223 第 7 节，所有者 SEN-Q-342）：模板不写 item，写 group（kitchen.groups 里的一组，
 *   “任意普通鱼”）或 dish_tier（这一档的任意一道菜，任意品质）；单子的 item 记成 @组名 或 @dish_tier_<档>。交单从背包里
 *   这一组的物品凑够件数：先交品质低的，再先交便宜的，再按组里的先后（照 P0 requests.ts pick）；报酬是交上去的每件按自己的
 *   售价（菜按品质的售价）加起来，再加完成奖。模板写了 habit 的，近 recent_seconds 内钓到过鱼（fishing）或做出过菜（cooking），
 *   并且累计钓到 / 做出 min 条（道）才出：没去过码头、没有厨房的农场自然抽不到。
 *
 * - 组合单（C-696，所有者 SEN-Q-1096、Q-1104、Q-1107，PM 规则 C-696、C-695#120）：requests.combo。农场 min_level 级起，每张新单有
 *   chance_percent% 机会是组合单，每个玩家日（按抽单时刻算）最多 daily_max 张，板上同时最多一张。一单要 min_kinds 到
 *   min(可抽的模板数, max_kinds) 种（均匀），从可抽的模板里挑、互不相同，先挑别的格没在要的；每样件数照 combo.qty（按模板），
 *   没写的照这个模板当前等级的分档。单子的 template 是 combo.template，item 是 @combo，qty 是件数合计，parts 是各样
 *   [{template, item, qty}]（按配置里模板的先后）；完成奖是 combo.bonus（不论几种），照样计入每天的额度。交单要每样都够，
 *   一次交清；报酬 = 交上去的每件按自己的售价加起来 + 完成奖。别的格抽单时也先避开组合单要的模板。
 *   当天抽了几张组合单记在 board.combo_day / combo_today（只在抽到过组合单后才有，旧存档没有按 0 读）。
 *
 * - 加工品（SEN-C-831，最终版 SEN-C-748 第 8 节 R18“日常委托和组合单开始要加工品”，等级不够做的不出）：模板写 goods: true 的，抽到时
 *   从这个农场现在做得出的加工品里（processing.ts makeableGoods：加工建筑盖着、技能到配方等级、原料有来源）按 hash32(…:g) 挑一样，
 *   单子的 item 就是那样加工品；一样都做不出时这个模板不出。组合单里的这一样按 hash32(…:g:<模板>) 挑。件数、完成奖照模板的分档。
 *
 * - 每周订单（SEN-C-844，最终版 SEN-C-748 第 8 节 R18“每周订单（农场 6 级开）按你已有的设施出单：1–2 座时要 1 件加工品加原料，3 座以上再要
 *   3–5 种”；最终版没写的数按 SEN-Q-1363）：requests.weekly。不占日常格，存在 board.weekly = { week, req }：week 是这一周第一天的玩家日
 *   （weekday，1 = 周一，按玩家日的换日时刻换周），req 是这周的单，交掉后为 null（这周不再出）。农场 min_level 级起、现在做得出加工品时，
 *   哪次补板就在那次抽这周的单（抽单时刻记这周开始的时刻）；换周时没交的单消失，够条件就抽新一周的。设施数 = 做得出的加工品所在的
 *   加工建筑种数，取 sizes 里 buildings 不超过它的最后一档：goods 种加工品（每样 goods_qty 件），再加 raw 种原料（raw_qty 里的模板，
 *   要符合模板的建筑等条件，每样照 raw_qty 的件数）；种数不超过能挑的。加工品按 hash32(…:g:<物品>)、原料按 hash32(…:r:<模板>) 排先后
 *   取前几样，列出时加工品在前（按配方先后）、原料在后（按配置先后）；件数按 hash32(…:q:<物品或模板>)。种子只有首次进入时间和这一周
 *   （${welcomed_at}:w:<week>），不看 board.seq：读档后日常格补位、换单都不改它。编号是 WEEKLY_ID_BASE + 这周第一天的玩家日序号，
 *   不取 board.seq，日常单的编号（从 1 起递增）碰不到它，接单、交单不会落到日常单上。单子的 template 是
 *   weekly.template，加工品那几样的 template 也是它；不到 2 样时是一张普通单（没有 parts）。交单同组合单一次交清，报酬 = 每件售价
 *   + weekly.bonus；不看、也不计入每天的单数和完成奖额度，不算进 requests_done；不能放弃（CANNOT_DROP）。
 *
 * 抽单不用随机数：每次抽单由（首次进入时间、格子、抽单时刻、单号）的 32 位哈希决定，抽单时刻是这一格的补位时刻
 * 或换单时刻，不是读档的时刻，所以读档（在副本上补位）看到的单子和下一条命令补位抽到的是同一张、同一个编号。
 * 客户端 modules/dynamic_farm/parcel_farm.gd 照同一套规则和哈希再算一遍，两边按 tests/dynamic_farm/fixtures/request_cases.json 对账。
 *
 * 存档 farm.board = { slots: [{ req, refill_at }], seq, day, done_today, bonus_today, weekly? }：req 为 null 是空格，refill_at 之后补；
 * seq 是上一张单子的编号（新单取 +1，不复用）；day 是 done_today / bonus_today 记的那个玩家日。都是在 v1 上追加的字段，
 * 旧存档没有时按空板、0 单读，首次进入过的农场下次读档时两格从 welcomed_at 起补上。
 */
import { dayIndex, dayKey, nextRollover } from './energy.js';
import type { ParcelFarmState } from './farm.js';
import { dishId, parseDish, sellPrice } from './kitchen.js';
import { makeableGoods } from './processing.js';
import type { ParcelRules } from './rules.js';

/**
 * 一种单子：要的物品（必须是 Jasmine 收的，sell_prices 里有），或 group（C-237：kitchen.groups 里的一组，组里都是 Jasmine 收的），
 * 或 dish_tier（C-237：这一档的任意一道菜），或 goods: true（SEN-C-831：现在做得出的任意一样加工品），四者写一个；building：这块地上有这类建筑才出（鸡蛋要鸡场）；
 * habit：近期钓过鱼、做过菜才出（C-237）；tiers：这种单子自己的件数和完成奖分档（可选，没有就看 requests.item_tiers 里
 * 这种物品的，再没有用 requests.tiers）。
 */
export interface RequestTemplate {
  item?: string; group?: string; dish_tier?: number; goods?: true; building?: string; habit?: RequestHabit; tiers?: RequestTier[];
}
/** C-237：抽单时刻往前 recent_seconds 内钓到过鱼 / 出锅过菜，并且累计钓到 / 出锅 min 条（道）。 */
export interface RequestHabit { of: 'fishing' | 'cooking'; min: number; recent_seconds: number }
export const HABITS = ['fishing', 'cooking'] as const;
/** dish_tier 模板的单子记的 item：@dish_tier_<档>。 */
export const DISH_TIER_PREFIX = '@dish_tier_';
/** 农场 level 级起的一档：每单 qty[0]–qty[1] 件，完成奖 bonus。 */
export interface RequestTier { level: number; qty: [number, number]; bonus: number }
/**
 * C-696 组合单：template 是单子上记的模板编号（不能和 templates 重名）；min_level 级起出；每张新单 chance_percent% 机会；
 * 每个玩家日最多 daily_max 张；min_kinds–max_kinds 种；完成奖 bonus；qty 按模板写每样件数 [下限, 上限]（可选，没写的照分档）。
 */
export interface ComboRules {
  template: string; min_level: number; chance_percent: number; daily_max: number; min_kinds: number; max_kinds: number; bonus: number;
  qty?: Record<string, [number, number]>;
}
/**
 * SEN-C-844 每周订单的一档：做得出加工品的加工建筑有 buildings 种起，要 goods 种加工品（每样 goods_qty 件）加 raw 种原料。
 */
export interface WeeklySize { buildings: number; goods: [number, number]; goods_qty: [number, number]; raw: [number, number] }
/**
 * SEN-C-844 每周订单：template 是单子上记的模板编号（不能和 templates、combo.template 重名）；min_level 级起出；weekday 是每周哪天换周
 * （1 = 周一 … 7 = 周日，按玩家日）；bonus 完成奖；sizes 按设施种数分档；raw_qty 是能当原料的模板（templates 里写 item 的）和每样件数。
 */
export interface WeeklyRules {
  template: string; min_level: number; weekday: number; bonus: number; sizes: WeeklySize[]; raw_qty: Record<string, [number, number]>;
}
export interface RequestRules {
  slots: number;
  done_refill_seconds: number;
  drop_refill_seconds: number;
  expire_seconds: number;
  daily_max: number;
  daily_bonus_max: number;
  floor_percent: number;
  tiers: RequestTier[];
  /**
   * C-197：按物品分档（物品编号 → 分档），可选。按物品而不是按模板写，以后加的模板（牛奶、羊毛）要的物品在这里有就照它，
   * 不用再改；物品不必已经在 sell_prices 里（还没上线的产物先写着）。
   */
  item_tiers?: Record<string, RequestTier[]>;
  templates: Record<string, RequestTemplate>;
  combo?: ComboRules;
  weekly?: WeeklyRules;
}

/** 组合单的一样：哪个模板、要的 item（同普通单）、件数。 */
export interface RequestPart { template: string; item: string; qty: number }
export interface BoardRequest {
  id: number; template: string; item: string; qty: number;
  /** C-696：组合单的各样（2–8 样，按配置里模板的先后）；普通单没有。 */
  parts?: RequestPart[];
  /** 抽单时定下的完成奖（那时农场等级的一档）；实发还看当天剩下的额度。 */
  bonus: number;
  /** 抽单时刻：这一格的补位或换单时刻。开着没人接的单子 drawn_at + expire_seconds 后换掉。 */
  drawn_at: number;
  status: 'open' | 'accepted';
}
export interface BoardSlot { req: BoardRequest | null; refill_at: number }
export interface BoardState {
  slots: BoardSlot[]; seq: number; day: string | null; done_today: number; bonus_today: number;
  /** C-696：combo_today 是 combo_day 那个玩家日抽到的组合单张数；抽到过组合单才有。 */
  combo_day?: string; combo_today?: number;
  /** SEN-C-844：这一周（week 是这周第一天的玩家日）的每周订单，交掉后 req 为 null；这周还没出过时没有。 */
  weekly?: WeeklyState;
}
export interface WeeklyState { week: string; req: BoardRequest | null }

export const MAX_SLOTS = 8;
/** C-696：组合单最多几样；单子上记的 item。 */
export const MAX_KINDS = 8;
export const COMBO_ITEM = '@combo';
const MAX_ID = 2 ** 31 - 1;
/**
 * SEN-C-844：每周订单的编号 = 它加上这周第一天的玩家日序号（1970 年起第几天，现在约 2 万），不占 board.seq。日常单编号从 1 起每张 +1，
 * 要抽二十亿张才会到这里。
 */
export const WEEKLY_ID_BASE = 2_000_000_000;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
/** 单子上记的 item：物品编号，或 @组名、@dish_tier_<档>（C-237）。 */
const ITEM_RE = /^@?[a-z0-9_-]{1,64}$/;
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);

export const emptyBoard = (): BoardState => ({ slots: [], seq: 0, day: null, done_today: 0, bonus_today: 0 });

/**
 * requests 的边界：1–8 格，补位 0 秒–30 天，换单 1 小时–30 天，每天 1–100 单、完成奖 0–100000，地板价 1–100%；
 * 档从 1 级起、等级递增，件数 1–999 且下限不大于上限（公共、按物品、按模板的都一样）；模板至少一个，物品是 Jasmine 收的，
 * building 是已有的建筑类型。C-237：item、group、dish_tier 只写一个，group 是 kitchen.groups 里的、组里都是 Jasmine 收的，
 * dish_tier 是 1–9 且有这一档的菜；habit 的 of 是 fishing 或 cooking，min 0–100000，recent_seconds 1 小时–30 天。SEN-C-831：goods 只能写 true
 * （没有 processing 时它抽不到）。没有 requests 等于没有委托板。
 */
export function parseRequestRules(r: ParcelRules, fail: (what: string) => never): void {
  const q = r.requests;
  if (q === undefined) return;
  if (!isMap(q) || !count(q.slots, 1, MAX_SLOTS) || !count(q.done_refill_seconds, 0, 30 * 86400) || !count(q.drop_refill_seconds, 0, 30 * 86400)
    || !count(q.expire_seconds, 3600, 30 * 86400) || !count(q.daily_max, 1, 100) || !count(q.daily_bonus_max, 0, 100_000)
    || !count(q.floor_percent, 1, 100)) fail('requests 不对');
  parseTiers(q.tiers, fail, 'requests.tiers');
  if (q.item_tiers !== undefined) {
    if (!isMap(q.item_tiers)) fail('requests.item_tiers 不对');
    for (const [item, tiers] of Object.entries(q.item_tiers)) {
      if (!isId(item)) fail(`requests.item_tiers.${item} 不对`);
      parseTiers(tiers, fail, `requests.item_tiers.${item}`);
    }
  }
  if (!isMap(q.templates) || !Object.keys(q.templates).length) fail('requests.templates 不能为空');
  for (const [id, t] of Object.entries(q.templates)) {
    if (!isId(id) || !isMap(t) || [t.item, t.group, t.dish_tier, t.goods].filter(x => x !== undefined).length !== 1) fail(`requests.templates.${id} 不对`);
    if (t.goods !== undefined && t.goods !== true) fail(`requests.templates.${id}.goods 不对`);
    if (t.item !== undefined && !(isId(t.item) && Object.hasOwn(r.economy.sell_prices, t.item))) fail(`requests.templates.${id} 不对`);
    if (t.group !== undefined && !(isId(t.group) && !`@${t.group}`.startsWith(DISH_TIER_PREFIX) && isMap(r.kitchen?.groups)
      && Array.isArray(r.kitchen.groups[t.group]) && r.kitchen.groups[t.group].every(x => isId(x) && Object.hasOwn(r.economy.sell_prices, x))))
      fail(`requests.templates.${id}.group 不对`);
    if (t.dish_tier !== undefined && !(count(t.dish_tier, 1, 9) && isMap(r.kitchen?.recipes)
      && Object.values(r.kitchen.recipes).some(rec => isMap(rec) && rec.tier === t.dish_tier))) fail(`requests.templates.${id}.dish_tier 不对`);
    if (t.building !== undefined && !(isId(t.building) && Object.hasOwn(r.buildings, t.building))) fail(`requests.templates.${id}.building 不对`);
    if (t.habit !== undefined && !isHabit(t.habit)) fail(`requests.templates.${id}.habit 不对`);
    if (t.tiers !== undefined) parseTiers(t.tiers as RequestTier[], fail, `requests.templates.${id}.tiers`);
    if (t.group !== undefined && `@${t.group}` === COMBO_ITEM) fail(`requests.templates.${id}.group 不对`);
  }
  if (q.combo !== undefined) parseCombo(q, fail);
  if (q.weekly !== undefined) parseWeekly(q, fail);
}

const isRange = (r: unknown, min: number, max: number): r is [number, number] =>
  Array.isArray(r) && r.length === 2 && count(r[0], min, max) && count(r[1], r[0], max);

/**
 * SEN-C-844 requests.weekly 的边界：template 是编号，不和 templates、combo.template 重名；min_level 1–999；weekday 1–7；bonus 0–10000；
 * sizes 至少一档，buildings 从 1 起递增（不超过 16），goods 1–8 种、goods_qty 1–999 件、raw 0–8 种（下限不大于上限），goods + raw 上限不超过 8；
 * raw_qty 的键是 templates 里写 item 的模板，件数 1–999 且下限不大于上限。
 */
function parseWeekly(q: RequestRules, fail: (what: string) => never): void {
  const w = q.weekly as unknown;
  if (!isMap(w) || !isId(w.template) || Object.hasOwn(q.templates, w.template) || w.template === q.combo?.template
    || !count(w.min_level, 1, 999) || !count(w.weekday, 1, 7) || !count(w.bonus, 0, 10_000) || !Array.isArray(w.sizes) || !w.sizes.length
    || !isMap(w.raw_qty)) fail('requests.weekly 不对');
  const sizes = w.sizes as unknown[];
  sizes.forEach((z, i) => {
    if (!isMap(z) || !count(z.buildings, i === 0 ? 1 : (sizes[i - 1] as WeeklySize).buildings + 1, 16) || (i === 0 && z.buildings !== 1)
      || !isRange(z.goods, 1, MAX_KINDS) || !isRange(z.goods_qty, 1, 999) || !isRange(z.raw, 0, MAX_KINDS) || z.goods[1] + z.raw[1] > MAX_KINDS)
      fail(`requests.weekly.sizes[${i}] 不对`);
  });
  for (const [id, r] of Object.entries(w.raw_qty as Record<string, unknown>)) {
    if (!Object.hasOwn(q.templates, id) || q.templates[id].item === undefined || !isRange(r, 1, 999)) fail(`requests.weekly.raw_qty.${id} 不对`);
  }
}

/**
 * C-696 requests.combo 的边界：template 是编号且不和 templates 重名；min_level 1–999；chance_percent 0–100；daily_max 1–100；
 * min_kinds 2–8，max_kinds 不小于它、不大于 8；bonus 0–10000；qty 的键是 templates 里的，件数 1–999 且下限不大于上限。
 */
function parseCombo(q: RequestRules, fail: (what: string) => never): void {
  const c = q.combo as unknown;
  if (!isMap(c) || !isId(c.template) || Object.hasOwn(q.templates, c.template) || !count(c.min_level, 1, 999)
    || !count(c.chance_percent, 0, 100) || !count(c.daily_max, 1, 100) || !count(c.min_kinds, 2, MAX_KINDS)
    || !count(c.max_kinds, c.min_kinds as number, MAX_KINDS) || !count(c.bonus, 0, 10_000)) fail('requests.combo 不对');
  if (c.qty === undefined) return;
  if (!isMap(c.qty)) fail('requests.combo.qty 不对');
  for (const [id, r] of Object.entries(c.qty)) {
    if (!Object.hasOwn(q.templates, id) || !Array.isArray(r) || r.length !== 2 || !count(r[0], 1, 999) || !count(r[1], r[0], 999))
      fail(`requests.combo.qty.${id} 不对`);
  }
}

/** 这种单子的单子上记的 item：物品编号，或 @组名、@dish_tier_<档>（C-237）。加工品模板（SEN-C-831）的 item 抽单时才定，见 drawnItem。 */
export const templateItem = (t: RequestTemplate): string =>
  t.item ?? (t.group !== undefined ? `@${t.group}` : `${DISH_TIER_PREFIX}${t.dish_tier}`);

/** 抽到的这种单子记的 item：加工品模板（SEN-C-831）从现在做得出的加工品里按 hash32(key) 挑一样，别的照 templateItem。 */
function drawnItem(rules: ParcelRules, s: ParcelFarmState, t: RequestTemplate, key: string): string {
  if (!t.goods) return templateItem(t);
  const goods = makeableGoods(rules, s);
  return goods[hash32(key) % goods.length];
}

/**
 * 能交这张单的物品，按交的先后：物品编号就是它自己；@组名 是 kitchen.groups 里那一组（按组里的先后）；@dish_tier_<档> 是这一档的
 * 每道菜（按菜谱的先后）的普通、好、完美。
 */
export function membersOf(rules: ParcelRules, item: string): string[] {
  if (item.startsWith(DISH_TIER_PREFIX)) {
    const tier = Number(item.slice(DISH_TIER_PREFIX.length));
    return Object.entries(rules.kitchen?.recipes ?? {}).filter(([, rec]) => rec.tier === tier).flatMap(([id]) => [0, 1, 2].map(q => dishId(id, q)));
  }
  if (item.startsWith('@')) return rules.kitchen?.groups[item.slice(1)]?.slice() ?? [];
  return [item];
}

/** 背包里能交这张单的件数。 */
export const haveFor = (rules: ParcelRules, bag: Record<string, number>, item: string): number =>
  membersOf(rules, item).reduce((n, x) => n + (bag[x] ?? 0), 0);

/**
 * 交 qty 件要扣的物品 [物品, 件数]：先品质低的（不是菜算普通），再售价低的，再按 membersOf 的先后（照 P0 requests.ts pick）；
 * 不够返回 null。
 */
export function pickFor(rules: ParcelRules, bag: Record<string, number>, item: string, qty: number): [string, number][] | null {
  const members = membersOf(rules, item).filter(x => (bag[x] ?? 0) > 0);
  const quality = (x: string) => parseDish(x)?.quality ?? 0;
  members.sort((a, b) => quality(a) - quality(b) || floorPrice(rules, a) - floorPrice(rules, b));
  const out: [string, number][] = [];
  let left = qty;
  for (const x of members) {
    if (left === 0) break;
    const n = Math.min(left, bag[x]);
    out.push([x, n]);
    left -= n;
  }
  return left === 0 ? out : null;
}

const isHabit = (h: unknown): h is RequestHabit => isMap(h) && (HABITS as readonly unknown[]).includes(h.of) && count(h.min, 0, 100_000)
  && count(h.recent_seconds, 3600, 30 * 86400);

/** 分档：从 1 级起、等级递增，件数 1–999 且下限不大于上限，完成奖 0–10000。 */
function parseTiers(tiers: RequestTier[], fail: (what: string) => never, at: string): void {
  if (!Array.isArray(tiers) || !tiers.length || tiers[0]?.level !== 1) fail(`${at} 要从 1 级起`);
  tiers.forEach((t, i) => {
    if (!isMap(t) || !count(t.level, 1, 999) || (i > 0 && t.level <= tiers[i - 1].level) || !Array.isArray(t.qty) || t.qty.length !== 2
      || !count(t.qty[0], 1, 999) || !count(t.qty[1], t.qty[0], 999) || !count(t.bonus, 0, 10_000)) fail(`${at}[${i}] 不对`);
  });
}

/** 存档里的委托板；没有或不成形时为空板。不成形的格子、单子丢掉，编号至少是现有最大编号。返回新对象。 */
export function boardOf(raw: unknown): BoardState {
  if (!isMap(raw)) return emptyBoard();
  const slots = Array.isArray(raw.slots) ? raw.slots.filter(isSlot).map(sl => structuredClone(sl)) : [];
  const seq = Math.max(count(raw.seq, 0, MAX_ID) ? raw.seq : 0, ...slots.map(sl => sl.req?.id ?? 0));
  const day = typeof raw.day === 'string' && isDay(raw.day) ? raw.day : null;
  const out: BoardState = { slots, seq, day, done_today: day && count(raw.done_today, 0, 10_000) ? raw.done_today : 0,
    bonus_today: day && count(raw.bonus_today, 0, 1_000_000) ? raw.bonus_today : 0 };
  if (typeof raw.combo_day === 'string' && isDay(raw.combo_day) && count(raw.combo_today, 1, 10_000)) {
    out.combo_day = raw.combo_day;
    out.combo_today = raw.combo_today;
  }
  // SEN-C-844：这一周的每周订单；不成形的整条丢掉。它的编号不在 seq 里（WEEKLY_ID_BASE 起）。
  if (isMap(raw.weekly) && typeof raw.weekly.week === 'string' && isDay(raw.weekly.week)
    && (raw.weekly.req === null || isRequest(raw.weekly.req))) {
    out.weekly = { week: raw.weekly.week, req: raw.weekly.req === null ? null : structuredClone(raw.weekly.req) };
  }
  return out;
}

const isDay = (v: string) => /^\d{4}-\d{2}-\d{2}$/.test(v);

const isSlot = (v: unknown): v is BoardSlot => {
  const sl = v as BoardSlot;
  return isMap(sl) && Number.isFinite(sl.refill_at) && (sl.req === null || isRequest(sl.req));
};
const isRequest = (v: unknown): v is BoardRequest => {
  const r = v as BoardRequest;
  return isMap(r) && count(r.id, 1, MAX_ID) && isId(r.template) && typeof r.item === 'string' && ITEM_RE.test(r.item) && count(r.qty, 1, 999) && count(r.bonus, 0, 10_000)
    && Number.isFinite(r.drawn_at) && (r.status === 'open' || r.status === 'accepted')
    && (r.parts === undefined || (Array.isArray(r.parts) && r.parts.length >= 2 && r.parts.length <= MAX_KINDS && r.parts.every(isPart)));
};
const isPart = (v: unknown): v is RequestPart => {
  const p = v as RequestPart;
  return isMap(p) && isId(p.template) && typeof p.item === 'string' && ITEM_RE.test(p.item) && count(p.qty, 1, 999);
};

/** 一张单子要的各样：组合单的 parts，普通单就是它自己那一样。 */
export const partsOf = (r: BoardRequest): RequestPart[] => r.parts ?? [{ template: r.template, item: r.item, qty: r.qty }];

/** 32 位哈希（FNV-1a 加 murmur3 的收尾），客户端 parcel_farm.gd hash32 一字不差地照算。 */
export function hash32(key: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < key.length; i++) h = Math.imul(h ^ key.charCodeAt(i), 0x01000193);
  h ^= h >>> 16;
  h = Math.imul(h, 0x85ebca6b);
  h ^= h >>> 13;
  h = Math.imul(h, 0xc2b2ae35);
  h ^= h >>> 16;
  return h >>> 0;
}

/**
 * 农场 level 级时这种单子（template，不给就看公共分档）的那一档：level 不低于它的最后一档。
 * 分档先看模板自己的，再看它要的物品在 item_tiers 里的（C-197），都没有用公共的。
 */
export function tierFor(q: RequestRules, level: number, template?: string): RequestTier {
  const t = template !== undefined && Object.hasOwn(q.templates, template) ? q.templates[template] : undefined;
  const tiers = t?.tiers ?? (t?.item !== undefined && q.item_tiers && Object.hasOwn(q.item_tiers, t.item) ? q.item_tiers[t.item] : undefined) ?? q.tiers;
  let tier = tiers[0];
  for (const t of tiers) if (level >= t.level) tier = t;
  return tier;
}

/** 一件 item 的地板价：Jasmine 的售价（C-237：菜按品质的售价）× floor_percent%，向下取整。 */
export function floorPrice(rules: ParcelRules, item: string): number {
  return Math.floor(((sellPrice(rules, item) ?? 0) * rules.requests!.floor_percent) / 100);
}

/**
 * C-237：at 时刻够不够 habit：累计钓到的鱼（fishing.caught 合计）/ 出锅的菜（kitchen.cooked）不少于 min，并且上一次钓到
 * （fishing.landed_at）/ 出锅（kitchen.cooked_at）离 at 不到 recent_seconds（晚于 at 也算：补位抽单的时刻可能早于它）。
 */
export function habitMet(s: ParcelFarmState, h: RequestHabit, at: number): boolean {
  const [total, last] = h.of === 'fishing'
    ? [Object.values(s.fishing?.caught ?? {}).reduce((a, b) => a + b, 0), s.fishing?.landed_at ?? null]
    : [s.kitchen.cooked, s.kitchen.cooked_at];
  return total >= h.min && last !== null && at - last < h.recent_seconds * 1000;
}

/**
 * at 时刻能抽的模板，按配置先后：没写 building 的或玩家哪块地上有这类建筑的，并且没写 habit 的或够 habit 的（C-237）；
 * 加工品模板（SEN-C-831）要现在至少做得出一样加工品。
 */
export function eligibleTemplates(rules: ParcelRules, s: ParcelFarmState, at: number): string[] {
  const q = rules.requests!;
  let goods: boolean | undefined;
  return Object.keys(q.templates).filter(id => {
    const { building: b, habit: h, goods: g } = q.templates[id];
    if (g) goods ??= makeableGoods(rules, s).length > 0;
    return (b === undefined || s.buildings.some(x => x.type === b) || Boolean(s.other_buildings?.includes(b))) && (h === undefined || habitMet(s, h, at))
      && (!g || goods === true);
  });
}

/**
 * 第 slot 格在 at 时刻抽一张：可抽的模板里先去掉别的格（含这一格刚过期的那张）正挂着的，都去掉了就不去；
 * 件数和完成奖按现在的农场等级；加工品模板按 hash32(…:g) 挑一样（SEN-C-831）。没有可抽的模板返回 null（这一格空着，等有了再抽）。编号取 board.seq + 1。
 */
function draw(rules: ParcelRules, s: ParcelFarmState, slot: number, at: number): BoardRequest | null {
  const q = rules.requests!, b = s.board;
  const open = eligibleTemplates(rules, s, at);
  if (!open.length) return null;
  // 别的格（含这一格刚过期的那张）正在要的模板；组合单的每一样都算（C-696）。
  const taken = new Set(b.slots.flatMap(sl => (sl.req ? partsOf(sl.req).map(p => p.template) : [])));
  const seed = `${s.welcomed_at}:${slot}:${at}:${b.seq + 1}`;
  const combo = drawCombo(rules, s, slot, at, open, taken, seed);
  if (combo) return combo;
  const fresh = open.filter(id => !taken.has(id));
  const pool = fresh.length ? fresh : open;
  const template = pool[hash32(`${seed}:t`) % pool.length];
  const tier = tierFor(q, s.level, template);
  const qty = tier.qty[0] + (hash32(`${seed}:q`) % (tier.qty[1] - tier.qty[0] + 1));
  b.seq += 1;
  return { id: b.seq, template, item: drawnItem(rules, s, q.templates[template], `${seed}:g`), qty, bonus: tier.bonus, drawn_at: at, status: 'open' };
}

/**
 * C-696：这一张抽不抽成组合单，抽成就返回它（编号取 board.seq + 1，记下当天抽了几张），否则 null（照普通单抽）。
 * 要农场到 combo.min_level 级、可抽的模板至少 min_kinds 种、别的格没有组合单、抽单时刻那个玩家日还没抽满 daily_max 张，
 * 再看 hash32(…:c) % 100 < chance_percent。种数 k 在 min_kinds 到 min(可抽种数, max_kinds) 之间按 hash32(…:k) 取；
 * 每个模板按 hash32(…:p:<模板>) 排先后（相同按配置先后），先排别的格没在要的，再排在要的，取前 k 个，按配置先后列出；
 * 每样件数照 combo.qty，没写的照这个模板现在等级的分档，按 hash32(…:q:<模板>) 取；加工品那一样按 hash32(…:g:<模板>) 挑（SEN-C-831）。
 */
function drawCombo(rules: ParcelRules, s: ParcelFarmState, slot: number, at: number, open: string[], taken: Set<string>, seed: string):
  BoardRequest | null {
  const q = rules.requests!, c = q.combo, b = s.board;
  if (!c || s.level < c.min_level) return null;
  const most = Math.min(open.length, c.max_kinds);
  if (most < c.min_kinds || b.slots.some((sl, i) => i !== slot && sl.req?.parts)) return null;
  const day = dayKey(rules, at);
  const drawn = b.combo_day === day ? b.combo_today ?? 0 : 0;
  if (drawn >= c.daily_max || hash32(`${seed}:c`) % 100 >= c.chance_percent) return null;
  const k = c.min_kinds + (hash32(`${seed}:k`) % (most - c.min_kinds + 1));
  const rank = (id: string) => hash32(`${seed}:p:${id}`);
  const byRank = (x: string, y: string) => rank(x) - rank(y) || open.indexOf(x) - open.indexOf(y);
  const order = [...open.filter(id => !taken.has(id)).sort(byRank), ...open.filter(id => taken.has(id)).sort(byRank)];
  const chosen = new Set(order.slice(0, k));
  const parts = open.filter(id => chosen.has(id)).map(id => {
    const [lo, hi] = c.qty?.[id] ?? tierFor(q, s.level, id).qty;
    return { template: id, item: drawnItem(rules, s, q.templates[id], `${seed}:g:${id}`), qty: lo + (hash32(`${seed}:q:${id}`) % (hi - lo + 1)) };
  });
  b.seq += 1;
  b.combo_day = day;
  b.combo_today = drawn + 1;
  return { id: b.seq, template: c.template, item: COMBO_ITEM, qty: parts.reduce((n, p) => n + p.qty, 0), parts, bonus: c.bonus,
    drawn_at: at, status: 'open' };
}

/**
 * 把委托板补到 now（就地改 s.board）：格数补到 slots（新格从 welcomed_at 起补）；开着没人接、过了 expire_seconds 的单子
 * 换一张，换单时刻是它到期的那一刻（隔了好几期就取最近的一期）；空格到了补位时刻就抽。还没首次进入的农场不补。
 * 读档在副本上补（routes farmView），每批命令前后各补一次；抽单只看格子自己的时刻，所以几次补的结果一样。
 */
export function settleBoard(rules: ParcelRules, s: ParcelFarmState, now: number): void {
  const q = rules.requests;
  if (!q || s.welcomed_at === null) return;
  const b = s.board;
  while (b.slots.length < q.slots) b.slots.push({ req: null, refill_at: s.welcomed_at });
  const expire = q.expire_seconds * 1000;
  for (let i = 0; i < q.slots; i++) {
    const sl = b.slots[i];
    if (!sl.req && now >= sl.refill_at) sl.req = draw(rules, s, i, sl.refill_at);
    // 补上的这张也可能早已过期（补位时刻在很久以前）：同一次补位里就换到最近一期。
    if (sl.req?.status === 'open' && now >= sl.req.drawn_at + expire) {
      const at = sl.req.drawn_at + Math.floor((now - sl.req.drawn_at) / expire) * expire;
      sl.req = draw(rules, s, i, at);
      sl.refill_at = at;
    }
  }
  // 配置减了格数：多出来的空格去掉，挂着单子的留到交掉或放弃。
  b.slots = b.slots.filter((sl, i) => i < q.slots || sl.req);
  settleWeekly(rules, s, now);
}

/** SEN-C-844：now 所在的这一周：week 是这周第一天的玩家日（weekday，1 = 周一），start、end 是这周开始、下周开始的服务端时间。 */
export function weekOf(rules: ParcelRules, weekday: number, now: number): { week: string; start: number; end: number; first: number } {
  const d = dayIndex(rules, now);
  // 1970-01-01 那个玩家日是周四（第 0 天），周一是第 4 天。
  const first = d - ((((d + 4 - weekday) % 7) + 7) % 7);
  const shift = (rules.energy.day.utc_offset_hours - rules.energy.day.rollover_hour) * 3_600_000;
  const start = first * 86_400_000 - shift;
  return { week: new Date(first * 86_400_000).toISOString().slice(0, 10), start, end: start + 7 * 86_400_000, first };
}

/** SEN-C-844：每周订单补到 now（就地改 s.board.weekly）：换周时上一周的（没交的）去掉；这周还没出过、够条件就抽。 */
function settleWeekly(rules: ParcelRules, s: ParcelFarmState, now: number): void {
  const w = rules.requests!.weekly, b = s.board;
  if (!w) {
    delete b.weekly;
    return;
  }
  const { week, start, first } = weekOf(rules, w.weekday, now);
  if (b.weekly && b.weekly.week !== week) delete b.weekly;
  if (b.weekly || s.level < w.min_level) return;
  const req = drawWeekly(rules, s, week, start, WEEKLY_ID_BASE + first);
  if (req) b.weekly = { week, req };
}

/** SEN-C-844：现在做得出加工品的加工建筑有几种（同一种只算一次）。 */
export function goodsBuildings(rules: ParcelRules, s: ParcelFarmState): number {
  const recipes = rules.processing?.recipes ?? {};
  return new Set(makeableGoods(rules, s).map(id => recipes[id].building)).size;
}

/**
 * SEN-C-844：抽这一周（week，start 是这周开始）的每周订单，编号 id，见文件头；做不出加工品或凑不到一样时返回 null。不动 board.seq。
 */
function drawWeekly(rules: ParcelRules, s: ParcelFarmState, week: string, start: number, id: number): BoardRequest | null {
  const q = rules.requests!, w = q.weekly!;
  const goods = makeableGoods(rules, s);
  const kinds = goodsBuildings(rules, s);
  if (!kinds) return null;
  let size = w.sizes[0];
  for (const z of w.sizes) if (kinds >= z.buildings) size = z;
  const seed = `${s.welcomed_at}:w:${week}`;
  const pick = <T extends string>(pool: T[], [lo, hi]: [number, number], tag: string): Set<T> => {
    const n = Math.min(pool.length, lo + (hash32(`${seed}:${tag}`) % (hi - lo + 1)));
    const rank = (id: string) => hash32(`${seed}:${tag}:${id}`);
    return new Set([...pool].sort((x, y) => rank(x) - rank(y) || pool.indexOf(x) - pool.indexOf(y)).slice(0, n));
  };
  const qtyOf = ([lo, hi]: [number, number], id: string) => lo + (hash32(`${seed}:q:${id}`) % (hi - lo + 1));
  const chosenGoods = pick(goods, size.goods, 'g');
  const open = eligibleTemplates(rules, s, start).filter(id => Object.hasOwn(w.raw_qty, id));
  const raws = Object.keys(w.raw_qty).filter(id => open.includes(id));
  const chosenRaw = pick(raws, size.raw, 'r');
  const parts: RequestPart[] = [
    ...goods.filter(id => chosenGoods.has(id)).map(id => ({ template: w.template, item: id, qty: qtyOf(size.goods_qty, id) })),
    ...raws.filter(id => chosenRaw.has(id)).map(id => ({ template: id, item: q.templates[id].item!, qty: qtyOf(w.raw_qty[id], id) })),
  ];
  if (!parts.length) return null;
  const req: BoardRequest = { id, template: w.template, item: parts[0].item, qty: parts.reduce((n, p) => n + p.qty, 0), bonus: w.bonus,
    drawn_at: start, status: 'open' };
  if (parts.length >= 2) {
    req.item = COMBO_ITEM;
    req.parts = parts;
  }
  return req;
}

/** 今天（当前玩家日）已交几单、已发多少完成奖。 */
export function today(rules: ParcelRules, b: BoardState, now: number): { done: number; bonus: number } {
  return b.day === dayKey(rules, now) ? { done: b.done_today, bonus: b.bonus_today } : { done: 0, bonus: 0 };
}

export type RequestCommand =
  | { type: 'accept_request'; request: number }
  | { type: 'deliver_request'; request: number }
  | { type: 'drop_request'; request: number };

type Fail = (code: string, detail?: Record<string, unknown>) => { ok: false; index: number; code: string; detail?: Record<string, unknown> };

/**
 * 接单、交单、放弃（就地改 s，失败时返回拒绝、s 不变）。交单：NO_REQUEST、DAILY_LIMIT {max, resets_at}、NOT_ENOUGH {item, have, need}、
 * COINS_CAP；成功扣物品、加地板价 × 件数和完成奖（不超过当天剩下的额度），今天的单数、额度和累计单数 +1，这一格按交完补位。
 * 放弃：这一格空出来，drop_refill_seconds 后补；物品留在背包里。
 */
export function requestCommand(rules: ParcelRules, s: ParcelFarmState, c: RequestCommand, now: number, fail: Fail, maxCoins: number):
  ReturnType<Fail> | null {
  const q = rules.requests;
  const slot = q ? s.board.slots.find(sl => sl.req?.id === c.request) : undefined;
  // SEN-C-844：每周订单不在格子里，在 board.weekly。
  const weekly = q && !slot && s.board.weekly?.req?.id === c.request ? s.board.weekly : undefined;
  if (!q || (!slot && !weekly)) return fail('NO_REQUEST', { request: c.request });
  const r = slot ? slot.req! : weekly!.req!;
  if (c.type === 'accept_request') {
    if (r.status === 'accepted') return fail('ALREADY_ACCEPTED', { request: r.id });
    r.status = 'accepted';
    return null;
  }
  if (c.type === 'drop_request') {
    if (!slot) return fail('CANNOT_DROP', { request: r.id });
    slot.req = null;
    slot.refill_at = now + q.drop_refill_seconds * 1000;
    return null;
  }
  const done = today(rules, s.board, now);
  if (slot && done.done >= q.daily_max) return fail('DAILY_LIMIT', { max: q.daily_max, resets_at: nextRollover(rules, now) });
  // C-696：每一样都要够（组合单一次交清）；各样从背包里依次扣，第一样不够的报 NOT_ENOUGH。
  const left = { ...s.bag }, take: [string, number][] = [];
  for (const p of partsOf(r)) {
    const t = pickFor(rules, left, p.item, p.qty);
    if (!t) return fail('NOT_ENOUGH', { item: p.item, have: haveFor(rules, left, p.item), need: p.qty });
    for (const [x, k] of t) left[x] -= k;
    take.push(...t);
  }
  // 每周订单的完成奖不看、也不占每天的额度（SEN-C-844）。
  const bonus = slot ? Math.max(0, Math.min(r.bonus, q.daily_bonus_max - done.bonus)) : r.bonus;
  const coins = take.reduce((n, [x, k]) => n + floorPrice(rules, x) * k, 0) + bonus;
  if (s.coins + coins > maxCoins) return fail('COINS_CAP', { coins: s.coins, max: maxCoins });
  for (const [x, k] of take) {
    s.bag[x] -= k;
    if (s.bag[x] <= 0) delete s.bag[x];
  }
  s.coins += coins;
  if (!slot) {
    weekly!.req = null;
    return null;
  }
  s.board.day = dayKey(rules, now);
  s.board.done_today = done.done + 1;
  s.board.bonus_today = done.bonus + bonus;
  s.requests_done += 1;
  slot.req = null;
  slot.refill_at = now + q.done_refill_seconds * 1000;
  return null;
}
