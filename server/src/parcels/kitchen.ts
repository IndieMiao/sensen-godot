/**
 * 小屋室内厨房（C-224，0.4.7）：在自家小屋里开锅做菜、玩烹饪小游戏、出锅、吃菜回体力。
 * 依据：所有者 SEN-Q-342 批的数值表（SEN-C-223 attachment-2132 第 4 节）、SEN-Q-343 批的室内厨房设计稿（SEN-C-220 D-552）、
 * SEN-Q-350（三种小游戏都保留，按菜配置）和 SEN-Q-360 批的小游戏设计稿（SEN-C-222 D-587）。数值在 dynamic_farm.json 的 kitchen。
 * - 小屋自带厨房，起步 1 口灶，厨房扩建后 2 口（stoves）。做菜不花体力，只花时间：小游戏时长 + 出锅时间（一档 5 秒、二档 15 秒、三档 30 秒）。
 * - cook：在第 stove 口空灶开一锅 recipe，扣原料（“任意普通鱼”这类按组的原料，pick 指定用哪一种，不指定就挑售价最低、
 *   其次背包里最多的），服务端生成种子和这一局的局面（cook_games.ts），存在锅上。
 * - cook_inputs：上报这一锅小游戏的输入，只收一次；中途离开时已上报的照算，没做的算失误；不报就按没有输入判。
 *   输入的时刻（开局后第几毫秒）不能晚于服务端此刻离开锅的时间，晚于的丢掉：开锅后马上报一整局“正好压点”的输入拿不到完美。
 * - collect_dish：到时间后出锅，按锅上的局面和输入重放判定品质（0 普通、1 好、2 完美），菜进背包：
 *   物品编号照 P0，dish_<菜>、dish_<菜>@good、dish_<菜>@perfect。
 * - eat：吃背包里的一份菜。体力满时不能吃；回的体力按菜档和品质（tiers.energy），同一道菜当天第 2 份回一半（向上取整）、
 *   第 3 份起不回（照 P0 mealValue）；当天吃回的合计不超过 meals.daily_cap（有保温柜 cabinet_cap），一次最多吃到体力上限 + over_max。
 *   超出上限那部分照 P0 仍计入当天的量。
 * - 菜的售价照数值表 4.2 每道菜按品质写死（recipes.<菜>.sell），在 Jasmine 那里照常 sell。
 * - 厨房升级（调料架、保温柜、厨房扩建）按存档 kitchen.upgrades 里有没有生效：
 *   调料架放宽三种小游戏的判定区、解锁 unlock=spice_rack 的菜；保温柜把吃菜上限提到 cabinet_cap；扩建多一口灶、解锁 unlock=extension 的菜。
 * - 购买（SEN-C-225，数值照数值表 4.3，规则 upgrades）：buy_kitchen_upgrade 在 Scott 处一次装好，不进背包、不用摆放。要有小屋，
 *   每样只能买一次；先核等级（min_level），再按规则先后核材料，最后核金币，不够整批拒绝。三样互不依赖。
 * - 保温柜存菜（SEN-C-225，C-220 设计说明 §4，照 P0 的收菜顺序）：有保温柜后出锅的菜先进柜（kitchen.cabinet，最多 cabinet 份），
 *   柜满进背包。eat 带 from: 'cabinet' 吃柜里的；cabinet_take 把柜里的一份拿进背包（卖菜、交委托都从背包）。
 * - 委托板的菜单（C-237）要近期做过菜：出锅时 kitchen.cooked（累计出锅几道）+1，kitchen.cooked_at 记出锅时间。
 * “人在灶前”由客户端限定，服务端核实有小屋。存档 farm.kitchen 是在 v1 上追加的可选字段：旧存档没有时按空厨房读（kitchenOf），版本号不变。
 */
import { onDish, openRefusal, skillLevel } from './skills.js';
import { dayKey, maxEnergy } from './energy.js';
import type { ParcelFarmState } from './farm.js';
import { GAME_KINDS, inputShape, judgeGame, planGame, type CookPlan, type CookResult, type GameKind, type GameRules } from './cook_games.js';
import { hash32 } from './requests.js';
import type { ParcelRules } from './rules.js';

export const KITCHEN_UPGRADES = ['spice_rack', 'warming_cabinet', 'extension'] as const;
export type KitchenUpgrade = typeof KITCHEN_UPGRADES[number];
/** 灶最多几口；一锅上报的输入最多几条（各玩法自己的上限更低）。 */
export const MAX_STOVES = 8;
export const MAX_INPUTS = 200;

/**
 * 一道菜：菜档 1–3、原料（物品编号或 @组名 → 个数）、菜式（没写 game 时按 styles 选玩法）、玩法和这一局的内容
 * （order 的步骤：原料或常备料，@组名指放进锅的那种；heat 的段名；chop 每小节切的料）、解锁要的厨房升级、三档售价。
 */
export interface RecipeRule {
  tier: number; items: Record<string, number>; style: string; game?: GameKind;
  steps?: string[]; stages?: string[]; bars?: string[]; unlock?: KitchenUpgrade; sell: [number, number, number];
  /** SEN-C-777：这道菜三档品质回的体力（甜菜汤回 30），不写按菜档的 tiers.energy。 */
  energy?: [number, number, number];
}
/**
 * 一项厨房升级的价格（SEN-C-225）：金币、材料（物品 → 个数）、要农场几级。SEN-C-777（最终版第 8 节）：cooking 是要烹饪几级
 * （调料架 3、保温柜 6、扩建 10），不写不看。
 */
export interface UpgradeRule { coins: number; items: Record<string, number>; min_level: number; cooking?: number }
export interface KitchenRules {
  stoves: { base: number; extension: number };
  meals: { daily_cap: number; cabinet_cap: number; over_max: number };
  /** SEN-C-225：在 Scott 处买的厨房升级；没写的那项买不了。 */
  upgrades?: Partial<Record<KitchenUpgrade, UpgradeRule>>;
  /** SEN-C-225：保温柜存几份菜；没有这一项（或 0）就不存，菜照常进背包。 */
  cabinet?: number;
  /** 菜档 → 出锅秒数、三档品质回的体力。 */
  tiers: Record<string, { cook_seconds: number; energy: [number, number, number] }>;
  /** 按组的原料：组名 → 能用的物品（“任意普通鱼”等）。 */
  groups: Record<string, string[]>;
  /** 菜式 → 默认玩法，给以后没写 game 的新菜兜底（C-221 的规则）。 */
  styles: Record<string, GameKind>;
  games: GameRules;
  recipes: Record<string, RecipeRule>;
}

/** 灶上的一锅：第几口灶、什么菜、扣了哪些原料、开锅和出锅时间、这一局的局面、上报的输入（没报为 null）。 */
export interface PotState {
  stove: number; recipe: string; items: Record<string, number>; started_at: number; ready_at: number;
  game: CookPlan; inputs: unknown[] | null;
}
/** 当天吃菜的记录：哪个玩家日、计入上限的体力、每道菜吃了几份（同一道菜递减用）。 */
export interface MealsState { day: string | null; energy: number; eaten: Record<string, number> }
export interface KitchenState {
  pots: PotState[];
  /** 已有的厨房升级 → 得到的时间（SEN-C-225 写入）。 */
  upgrades: Record<string, number>;
  /** 上一锅的序号，新锅的种子用它和开锅时间算。 */
  cook_seq: number;
  meals: MealsState;
  /** SEN-C-225：保温柜里的菜，物品编号（dish_<菜>[@品质]）→ 份数。 */
  cabinet: Record<string, number>;
  /** C-237：累计出锅几道菜、上一次出锅的时间（null 是没出过锅；委托板菜单要用）。 */
  cooked: number;
  cooked_at: number | null;
}

export type KitchenCommand =
  | { type: 'cook'; stove: number; recipe: string; pick?: Record<string, string> }
  | { type: 'cook_inputs'; stove: number; inputs: unknown[] }
  | { type: 'collect_dish'; stove: number }
  | { type: 'eat'; item: string; from?: 'cabinet' }
  | { type: 'buy_kitchen_upgrade'; upgrade: string }
  | { type: 'cabinet_take'; item: string };
export const KITCHEN_COMMANDS = ['cook', 'cook_inputs', 'collect_dish', 'eat', 'buy_kitchen_upgrade', 'cabinet_take'] as const;

type Refusal = { code: string; detail?: Record<string, unknown> };

export const emptyKitchen = (): KitchenState => ({ pots: [], upgrades: {}, cook_seq: 0, meals: { day: null, energy: 0, eaten: {} }, cabinet: {},
  cooked: 0, cooked_at: null });

const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const DISH_RE = /^dish_([a-z0-9_-]{1,64}?)(?:@(good|perfect))?$/;
const QUALITY_SUFFIX = ['', '@good', '@perfect'];

/** 菜的物品编号：dish_<菜>，好的加 @good，完美加 @perfect（照 P0 content.ts dishId）。 */
export const dishId = (recipe: string, quality: number): string => `dish_${recipe}${QUALITY_SUFFIX[quality] ?? ''}`;
/** 物品编号拆成菜和品质；不是菜返回 null。 */
export function parseDish(id: string): { recipe: string; quality: number } | null {
  const m = DISH_RE.exec(id);
  return m ? { recipe: m[1], quality: m[2] === 'perfect' ? 2 : m[2] === 'good' ? 1 : 0 } : null;
}

/** kitchen 的边界：不合法就调用 fail。没有这一项等于没有厨房。 */
export function parseKitchenRules(r: ParcelRules, fail: (what: string) => never): void {
  const k = r.kitchen as KitchenRules | undefined;
  if (k === undefined) return;
  if (!isMap(k)) fail('kitchen 不对');
  if (!isMap(k.stoves) || !count(k.stoves.base, 1, MAX_STOVES) || !count(k.stoves.extension, k.stoves.base, MAX_STOVES)) fail('kitchen.stoves 不对');
  const m = k.meals;
  if (!isMap(m) || !count(m.daily_cap, 0, 10_000) || !count(m.cabinet_cap, m.daily_cap, 10_000) || !count(m.over_max, 0, 10_000)) fail('kitchen.meals 不对');
  if (k.upgrades !== undefined) {
    if (!isMap(k.upgrades)) fail('kitchen.upgrades 不对');
    for (const [u, rule] of Object.entries(k.upgrades))
      if (!(KITCHEN_UPGRADES as readonly string[]).includes(u) || !isMap(rule) || !count(rule.coins, 0, 1_000_000_000) || !count(rule.min_level, 1, 1000)
        || (rule.cooking !== undefined && !count(rule.cooking, 1, 99))
        || !isMap(rule.items) || Object.keys(rule.items).length > 8 || !Object.entries(rule.items).every(([item, n]) => isId(item) && count(n, 1, 100_000)))
        fail(`kitchen.upgrades.${u} 不对`);
  }
  if (k.cabinet !== undefined && !count(k.cabinet, 0, 1000)) fail('kitchen.cabinet 不对');
  if (!isMap(k.tiers) || !Object.keys(k.tiers).length) fail('kitchen.tiers 不对');
  for (const [tier, t] of Object.entries(k.tiers))
    if (!/^[1-9]$/.test(tier) || !isMap(t) || !count(t.cook_seconds, 0, 3600) || !Array.isArray(t.energy) || t.energy.length !== 3
      || !t.energy.every(e => count(e, 0, 10_000))) fail(`kitchen.tiers.${tier} 不对`);
  if (!isMap(k.groups)) fail('kitchen.groups 不对');
  for (const [g, items] of Object.entries(k.groups))
    if (!isId(g) || !Array.isArray(items) || !items.length || items.length > 32 || !items.every(isId)) fail(`kitchen.groups.${g} 不对`);
  if (!isMap(k.styles)) fail('kitchen.styles 不对');
  for (const [style, kind] of Object.entries(k.styles)) if (!isId(style) || !GAME_KINDS.includes(kind)) fail(`kitchen.styles.${style} 不对`);
  parseGames(k, fail);
  if (!isMap(k.recipes) || !Object.keys(k.recipes).length) fail('kitchen.recipes 不能为空');
  for (const [id, rec] of Object.entries(k.recipes)) parseRecipe(k, id, rec, fail);
}

function parseGames(k: KitchenRules, fail: (what: string) => never): void {
  const g = k.games;
  if (!isMap(g)) fail('kitchen.games 缺失');
  const tiers = Object.keys(k.tiers);
  const pct = (x: { perfect_pct: number; good_pct: number }) => count(x.perfect_pct, 1, 100) && count(x.good_pct, 0, x.perfect_pct);
  const o = g.order;
  if (!isMap(o) || !count(o.max_inputs, 1, MAX_INPUTS) || !count(o.lead_ms, 0, 60_000) || !count(o.tail_ms, 0, 60_000)
    || !count(o.cue_jitter_ms, 0, 5000) || !count(o.perfect_ms, 0, 5000) || !count(o.good_ms, o.perfect_ms, 5000) || !pct(o)
    || !Array.isArray(o.decoys) || !o.decoys.every(isId) || !isMap(o.rack) || !count(o.rack.perfect_ms, 0, 5000) || !count(o.rack.good_ms, 0, 5000)
    || !isMap(o.tiers) || !tiers.every(t => isMap(o.tiers[t]) && count(o.tiers[t].gap_ms, 2 * o.cue_jitter_ms + 1, 60_000)
      && (o.tiers[t].perfect_ms === undefined || count(o.tiers[t].perfect_ms, 0, 5000))
      && (o.tiers[t].good_ms === undefined || count(o.tiers[t].good_ms, 0, 5000)))) fail('kitchen.games.order 不对');
  const h = g.heat;
  if (!isMap(h) || !count(h.max_inputs, 1, MAX_INPUTS) || !count(h.tick_ms, 10, 1000) || !count(h.start_temp, 0, 1000) || !count(h.approach_pct, 1, 100)
    || !Array.isArray(h.targets) || h.targets.length !== 4 || !h.targets.every(t => count(t, 0, 1000)) || !count(h.stage_jitter, 0, 100)
    || !count(h.stage_step_ms, 0, 10_000) || !count(h.band_jitter, 0, 100) || !count(h.band_step, 0, 1000) || !count(h.grace_ticks, 0, 1000)
    || !count(h.flare_temp, 0, 1000) || !count(h.splash_temp, -1000, 0) || !pct(h) || !isMap(h.rack) || !count(h.rack.band_width, 0, 1000)
    || !isMap(h.stages) || !Object.keys(h.stages).length
    || !Object.entries(h.stages).every(([n, st]) => isId(n) && isMap(st) && count(st.ms, h.stage_jitter * h.stage_step_ms + h.tick_ms, 60_000) && count(st.mid, 0, 1000))
    || !isMap(h.tiers) || !tiers.every(t => isMap(h.tiers[t]) && count(h.tiers[t].band_width, 1, 1000) && count(h.tiers[t].flares, 0, 8)))
    fail('kitchen.games.heat 不对');
  const c = g.chop;
  if (!isMap(c) || !count(c.max_inputs, 1, MAX_INPUTS) || !count(c.count_in_beats, 0, 16) || !count(c.tail_ms, 0, 10_000) || !count(c.bar_slots, 1, 32)
    || !count(c.perfect_ms, 0, 1000) || !count(c.good_ms, c.perfect_ms, 1000) || !pct(c) || !isMap(c.rack) || !count(c.rack.perfect_ms, 0, 1000)
    || !count(c.rack.good_ms, 0, 1000) || !Array.isArray(c.patterns) || !c.patterns.length
    || !c.patterns.every(p => Array.isArray(p) && p.length === c.bar_slots && p.every(x => x === 0 || x === 1))
    || !isMap(c.tiers) || !tiers.every(t => {
      const ct = c.tiers[t];
      return isMap(ct) && count(ct.eighth_ms, 50, 2000) && Array.isArray(ct.notes) && ct.notes.length === 2 && count(ct.notes[0], 1, c.bar_slots)
        && count(ct.notes[1], ct.notes[0], c.bar_slots)
        && c.patterns.some(p => { const n = p.reduce((a, b) => a + b, 0); return n >= ct.notes[0] && n <= ct.notes[1]; });
    })) fail('kitchen.games.chop 不对');
}

function parseRecipe(k: KitchenRules, id: string, rec: RecipeRule, fail: (what: string) => never): void {
  const at = `kitchen.recipes.${id}`;
  if (!isId(id) || !isMap(rec) || !Object.hasOwn(k.tiers, String(rec.tier)) || !isId(rec.style) || !isMap(rec.items) || !Object.keys(rec.items).length
    || !Array.isArray(rec.sell) || rec.sell.length !== 3 || !rec.sell.every(p => count(p, 1, 100_000))
    || (rec.energy !== undefined && (!Array.isArray(rec.energy) || rec.energy.length !== 3 || !rec.energy.every(e => count(e, 0, 10_000)))))
    fail(`${at} 不对`);
  for (const [item, n] of Object.entries(rec.items)) {
    const group = item.startsWith('@') ? item.slice(1) : null;
    if (!count(n, 1, 99) || (group !== null ? !Object.hasOwn(k.groups, group) : !isId(item))) fail(`${at}.items.${item} 不对`);
  }
  if (rec.unlock !== undefined && !KITCHEN_UPGRADES.includes(rec.unlock)) fail(`${at}.unlock 不对`);
  const kind = gameOf(k, rec);
  if (!kind) fail(`${at} 没有玩法`);
  const ref = (x: string) => x.startsWith('@') ? Object.hasOwn(rec.items, x) : isId(x);
  if (kind === 'order' && (!Array.isArray(rec.steps) || !rec.steps.length || rec.steps.length > 8 || !rec.steps.every(ref)
    || new Set(rec.steps).size !== rec.steps.length)) fail(`${at}.steps 不对`);
  if (kind === 'heat' && (!Array.isArray(rec.stages) || !rec.stages.length || rec.stages.length > 6
    || !rec.stages.every(s => Object.hasOwn(k.games.heat.stages, s)))) fail(`${at}.stages 不对`);
  if (kind === 'chop' && (!Array.isArray(rec.bars) || !rec.bars.length || rec.bars.length > 12
    || !rec.bars.every(b => ref(b) && (b.startsWith('@') || Object.hasOwn(rec.items, b))))) fail(`${at}.bars 不对`);
}

/** 这道菜玩哪种：菜谱写的 game，没写按菜式。 */
export function gameOf(k: KitchenRules, rec: RecipeRule): GameKind | null {
  if (rec.game !== undefined) return GAME_KINDS.includes(rec.game) ? rec.game : null;
  return Object.hasOwn(k.styles, rec.style) ? k.styles[rec.style] : null;
}

/** 存档里的厨房；没有（旧存档）或不成形的部分按空补上，不成形的锅丢掉（锅里的原料已扣）。返回新对象。 */
export function kitchenOf(raw: unknown): KitchenState {
  const k = emptyKitchen();
  if (!isMap(raw)) return k;
  if (Array.isArray(raw.pots))
    for (const p of raw.pots as PotState[])
      if (isMap(p) && count(p.stove, 1, MAX_STOVES) && isId(p.recipe) && isMap(p.items) && Number.isFinite(p.started_at) && Number.isFinite(p.ready_at)
        && isMap(p.game) && GAME_KINDS.includes((p.game as CookPlan).kind) && (p.inputs === null || Array.isArray(p.inputs))
        && !k.pots.some(x => x.stove === p.stove)) k.pots.push(structuredClone(p));
  if (isMap(raw.upgrades))
    for (const [u, at] of Object.entries(raw.upgrades)) if ((KITCHEN_UPGRADES as readonly string[]).includes(u) && Number.isFinite(at)) k.upgrades[u] = at as number;
  if (count(raw.cook_seq, 0, 2 ** 31 - 1)) k.cook_seq = raw.cook_seq;
  if (count(raw.cooked, 0, 2 ** 31 - 1)) k.cooked = raw.cooked;
  if (Number.isFinite(raw.cooked_at)) k.cooked_at = raw.cooked_at as number;
  const m = raw.meals as Partial<MealsState> | undefined;
  if (isMap(m) && typeof m.day === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(m.day)) {
    k.meals.day = m.day;
    if (count(m.energy, 0, 1_000_000)) k.meals.energy = m.energy;
    if (isMap(m.eaten)) for (const [r, n] of Object.entries(m.eaten)) if (isId(r) && count(n, 1, 1_000_000)) k.meals.eaten[r] = n;
  }
  if (isMap(raw.cabinet)) for (const [item, n] of Object.entries(raw.cabinet)) if (parseDish(item) && count(n, 1, 1_000_000)) k.cabinet[item] = n;
  return k;
}

export const hasUpgrade = (s: ParcelFarmState, u: KitchenUpgrade): boolean => Object.hasOwn(s.kitchen.upgrades, u);
/** 几口灶：扩建后 stoves.extension，否则 stoves.base。 */
export const stoveCount = (k: KitchenRules, s: ParcelFarmState): number => hasUpgrade(s, 'extension') ? k.stoves.extension : k.stoves.base;
/** 当天吃菜最多回多少体力：有保温柜 cabinet_cap，否则 daily_cap。 */
export const mealCap = (k: KitchenRules, s: ParcelFarmState): number => hasUpgrade(s, 'warming_cabinet') ? k.meals.cabinet_cap : k.meals.daily_cap;
/** 这道菜解锁了没有：没写 unlock 的起步就会，写了的要有那项厨房升级。 */
export const unlocked = (s: ParcelFarmState, rec: RecipeRule): boolean => rec.unlock === undefined || hasUpgrade(s, rec.unlock);
/** 保温柜能存几份：有保温柜时规则的 cabinet，否则 0。 */
export const cabinetCap = (k: KitchenRules, s: ParcelFarmState): number => hasUpgrade(s, 'warming_cabinet') ? k.cabinet ?? 0 : 0;
/** 保温柜里现有几份菜。 */
export const cabinetCount = (s: ParcelFarmState): number => Object.values(s.kitchen.cabinet).reduce((a, b) => a + b, 0);

/**
 * 能不能买这项厨房升级（SEN-C-225），能买返回 null。先后：规则里没有 UNKNOWN_UPGRADE、已有 ALREADY_BUILT、没小屋 NO_HOUSE、
 * 不到等级 CONDITION_NOT_MET {level, min_level}、烹饪不到级 SKILL_LOW {skill, level, need}（SEN-C-777）、材料按规则先后
 * NOT_ENOUGH {item, have, need}、金币 NOT_ENOUGH_COINS {coins, need}。
 * 客户端 parcel_kitchen.gd upgrade_refusal 同序。
 */
export function upgradeRefusal(k: KitchenRules, s: ParcelFarmState, upgrade: string, hasHouse: boolean, rules: ParcelRules): Refusal | null {
  const rule = (KITCHEN_UPGRADES as readonly string[]).includes(upgrade) ? k.upgrades?.[upgrade as KitchenUpgrade] : undefined;
  if (!rule) return { code: 'UNKNOWN_UPGRADE', detail: { upgrade } };
  if (hasUpgrade(s, upgrade as KitchenUpgrade)) return { code: 'ALREADY_BUILT', detail: { upgrade } };
  if (!hasHouse) return { code: 'NO_HOUSE' };
  if (s.level < rule.min_level) return { code: 'CONDITION_NOT_MET', detail: { level: s.level, min_level: rule.min_level } };
  // SEN-C-777：厨房升级按烹饪等级开。
  if (rule.cooking !== undefined) {
    const cooking = skillLevel(rules, s, 'cooking');
    if (cooking < rule.cooking) return { code: 'SKILL_LOW', detail: { skill: 'cooking', level: cooking, need: rule.cooking } };
  }
  for (const [item, need] of Object.entries(rule.items)) {
    const have = s.bag[item] ?? 0;
    if (have < need) return { code: 'NOT_ENOUGH', detail: { item, have, need } };
  }
  if (s.coins < rule.coins) return { code: 'NOT_ENOUGH_COINS', detail: { coins: s.coins, need: rule.coins } };
  return null;
}

/** 当天的吃菜记录；换了玩家日就清零（就地改 s.kitchen.meals）。 */
export function mealsToday(rules: ParcelRules, s: ParcelFarmState, now: number): MealsState {
  const today = dayKey(rules, now);
  if (s.kitchen.meals.day !== today) s.kitchen.meals = { day: today, energy: 0, eaten: {} };
  return s.kitchen.meals;
}

/** 这份菜现在吃回多少（不算上限）：菜档按品质的体力，当天第 2 份回一半（向上取整），第 3 份起 0（照 P0 mealValue）。 */
export function mealValue(rules: ParcelRules, s: ParcelFarmState, item: string, now: number): number {
  const k = rules.kitchen;
  const dish = parseDish(item);
  const rec = k && dish && Object.hasOwn(k.recipes, dish.recipe) ? k.recipes[dish.recipe] : undefined;
  if (!k || !dish || !rec) return 0;
  const full = (rec.energy ?? k.tiers[String(rec.tier)].energy)[dish.quality];
  const eaten = s.kitchen.meals.day === dayKey(rules, now) ? s.kitchen.meals.eaten[dish.recipe] ?? 0 : 0;
  return eaten === 0 ? full : eaten === 1 ? Math.ceil(full / 2) : 0;
}

/** SEN-C-777：这一档菜要烹饪几级（skills.cooking.tiers，没有技能规则或没写为 1）。 */
export const tierLevel = (rules: ParcelRules, tier: number): number => rules.skills?.cooking.tiers[String(tier)] ?? 1;

/**
 * 物品的售价：sell_prices 里的，菜按菜谱的三档售价；卖不了为 undefined。
 * SEN-C-830（R20“金铃项圈：牛奶售价 +15%”）：给了 bag（卖给 Jasmine 时的背包）且里面有 processing.sell_bonus 的那件东西时，
 * 它的 goods 每件按 percent 加价、四舍五入到整数（几样都有时加起来）；不给 bag 是原价（委托单底价等）。
 */
export function sellPrice(rules: ParcelRules, item: string, bag?: Record<string, number>): number | undefined {
  if (Object.hasOwn(rules.economy.sell_prices, item)) {
    const base = rules.economy.sell_prices[item];
    const percent = bag ? sellBonusPercent(rules, item, bag) : 0;
    return percent > 0 ? Math.round((base * (100 + percent)) / 100) : base;
  }
  const dish = parseDish(item);
  const rec = dish && rules.kitchen && Object.hasOwn(rules.kitchen.recipes, dish.recipe) ? rules.kitchen.recipes[dish.recipe] : undefined;
  return rec && dish ? rec.sell[dish.quality] : undefined;
}

/** SEN-C-830：背包里有的加价工具给 item 加的百分比（processing.sell_bonus，没有为 0）。 */
export function sellBonusPercent(rules: ParcelRules, item: string, bag: Record<string, number>): number {
  let percent = 0;
  for (const b of rules.processing?.sell_bonus ?? []) if ((bag[b.item] ?? 0) > 0 && b.goods.includes(item)) percent += b.percent;
  return percent;
}

/**
 * 做这道菜要扣的原料：{ take: 物品 → 个数, chosen: @组名 → 用的物品 }，或拒绝。按菜谱原料的先后：
 * 指名的原料就是它；按组的用 pick 指定的（不在组里 BAD_PICK），没指定挑够数的里售价最低、其次背包里最多、再其次组里靠前的。
 * 不够 NOT_ENOUGH {item, have, need}（按组的 item 是 @组名，have 是组里最多的一种）。客户端 parcel_kitchen.gd 照同一套。
 */
export function ingredientsFor(rules: ParcelRules, s: ParcelFarmState, rec: RecipeRule, pick: Record<string, string> = {}):
  { take: Record<string, number>; chosen: Record<string, string> } | Refusal {
  const k = rules.kitchen!;
  const take: Record<string, number> = {};
  const chosen: Record<string, string> = {};
  const left = (item: string) => (s.bag[item] ?? 0) - (take[item] ?? 0);
  for (const [key, need] of Object.entries(rec.items)) {
    let item = key;
    if (key.startsWith('@')) {
      const members = k.groups[key.slice(1)];
      if (Object.hasOwn(pick, key)) {
        if (!members.includes(pick[key])) return { code: 'BAD_PICK', detail: { group: key, item: pick[key] } };
        item = pick[key];
      } else {
        const price = (x: string) => rules.economy.sell_prices[x] ?? Number.MAX_SAFE_INTEGER;
        const ok = members.filter(x => left(x) >= need)
          .sort((a, b) => price(a) - price(b) || left(b) - left(a) || members.indexOf(a) - members.indexOf(b));
        if (!ok.length) return { code: 'NOT_ENOUGH', detail: { item: key, have: Math.max(0, ...members.map(left)), need } };
        item = ok[0];
      }
      chosen[key] = item;
    }
    if (left(item) < need) return { code: 'NOT_ENOUGH', detail: { item, have: Math.max(0, left(item)), need } };
    take[item] = (take[item] ?? 0) + need;
  }
  return { take, chosen };
}

/** 请求体里的厨房命令只做形状检查；不是厨房命令返回 undefined，形状不对返回 null。 */
export function parseKitchenCommand(c: Record<string, unknown>): KitchenCommand | null | undefined {
  const stove = () => count(c.stove, 1, MAX_STOVES);
  switch (c.type) {
    case 'cook': {
      if (!stove() || !isId(c.recipe)) return null;
      const out: KitchenCommand = { type: 'cook', stove: c.stove as number, recipe: c.recipe };
      if (c.pick !== undefined) {
        if (!isMap(c.pick) || Object.keys(c.pick).length > 8) return null;
        for (const [g, item] of Object.entries(c.pick)) if (!g.startsWith('@') || !isId(g.slice(1)) || !isId(item)) return null;
        out.pick = { ...(c.pick as Record<string, string>) };
      }
      return out;
    }
    case 'cook_inputs': {
      if (!stove() || !Array.isArray(c.inputs) || c.inputs.length > MAX_INPUTS) return null;
      // 只留一层的数和字符串（[毫秒, 料或火力] 或 毫秒），嵌套再深的不复制，形状在执行时按玩法再核。
      const flat = (v: unknown) => typeof v === 'number' || typeof v === 'string';
      const inputs = c.inputs.map(v => Array.isArray(v) ? (v.length === 2 && flat(v[0]) && flat(v[1]) ? [v[0], v[1]] : null) : flat(v) ? v : null);
      return { type: 'cook_inputs', stove: c.stove as number, inputs };
    }
    case 'collect_dish':
      return stove() ? { type: 'collect_dish', stove: c.stove as number } : null;
    case 'eat':
      if (typeof c.item !== 'string' || c.item.length > 80 || (c.from !== undefined && c.from !== 'bag' && c.from !== 'cabinet')) return null;
      return c.from === 'cabinet' ? { type: 'eat', item: c.item, from: 'cabinet' } : { type: 'eat', item: c.item };
    case 'buy_kitchen_upgrade':
      return typeof c.upgrade === 'string' && c.upgrade.length <= 64 ? { type: 'buy_kitchen_upgrade', upgrade: c.upgrade } : null;
    case 'cabinet_take':
      return typeof c.item === 'string' && c.item.length <= 80 ? { type: 'cabinet_take', item: c.item } : null;
    default:
      return undefined;
  }
}

/**
 * 执行一条厨房命令（就地改 s，s 是 applyFarmCommands 里的副本，体力已结算到 now）。成功返回 null，拒绝返回拒绝码。
 * “在灶前”“在屋里”由客户端限定；服务端核实有小屋、灶在、锅在、到时间、原料够。
 */
export function kitchenCommand(rules: ParcelRules, s: ParcelFarmState, c: KitchenCommand, now: number, hasHouse: boolean): Refusal | null {
  const k = rules.kitchen;
  if (!k) return { code: 'NO_KITCHEN' };
  const pot = (stove: number) => s.kitchen.pots.find(p => p.stove === stove);
  switch (c.type) {
    case 'cook': {
      if (!hasHouse) return { code: 'NO_HOUSE' };
      // SEN-C-754（R6）：烹饪农场 3 级开。
      const locked = openRefusal(rules, s, 'cooking');
      if (locked) return locked;
      const rec = Object.hasOwn(k.recipes, c.recipe) ? k.recipes[c.recipe] : undefined;
      if (!rec) return { code: 'UNKNOWN_RECIPE', detail: { recipe: c.recipe } };
      // SEN-C-777（最终版第 8 节“菜谱按档次开”）：菜档要的烹饪等级（skills.cooking.tiers：一档 1、二档 3、三档 10）。
      const need = tierLevel(rules, rec.tier);
      const cooking = skillLevel(rules, s, 'cooking');
      if (cooking < need) return { code: 'SKILL_LOW', detail: { skill: 'cooking', level: cooking, need } };
      if (!unlocked(s, rec)) return { code: 'LOCKED', detail: { upgrade: rec.unlock } };
      const stoves = stoveCount(k, s);
      if (c.stove > stoves) return { code: 'NO_STOVE', detail: { stove: c.stove, stoves } };
      const busy = pot(c.stove);
      if (busy) return { code: 'STOVE_BUSY', detail: { stove: c.stove, ready_at: busy.ready_at } };
      const got = ingredientsFor(rules, s, rec, c.pick);
      if ('code' in got) return got;
      for (const [item, n] of Object.entries(got.take)) {
        s.bag[item] -= n;
        if (s.bag[item] <= 0) delete s.bag[item];
      }
      s.kitchen.cook_seq += 1;
      const seed = hash32(`cook:${now}:${s.kitchen.cook_seq}`);
      const put = (x: string) => got.chosen[x] ?? x;
      const game = planGame(k.games, gameOf(k, rec)!, {
        tier: rec.tier, rack: hasUpgrade(s, 'spice_rack'),
        steps: rec.steps?.map(put), stages: rec.stages?.slice(), bars: rec.bars?.map(put),
      }, seed);
      s.kitchen.pots.push({ stove: c.stove, recipe: c.recipe, items: got.take, started_at: now,
        ready_at: now + game.duration_ms + k.tiers[String(rec.tier)].cook_seconds * 1000, game, inputs: null });
      s.kitchen.pots.sort((a, b) => a.stove - b.stove);
      return null;
    }
    case 'cook_inputs': {
      const p = pot(c.stove);
      if (!p) return { code: 'NO_POT', detail: { stove: c.stove } };
      if (p.inputs !== null) return { code: 'INPUTS_SENT', detail: { stove: c.stove } };
      const played = now - p.started_at;
      p.inputs = c.inputs.filter(v => inputShape(p.game.kind, v) && (Array.isArray(v) ? v[0] : v) as number <= played).slice(0, p.game.max_inputs);
      return null;
    }
    case 'collect_dish': {
      const p = pot(c.stove);
      if (!p) return { code: 'NO_POT', detail: { stove: c.stove } };
      if (now < p.ready_at) return { code: 'NOT_READY', detail: { ready_at: p.ready_at } };
      const dish = dishId(p.recipe, cookResult(p).tier);
      // SEN-C-225：有保温柜、柜里还有空，先进柜；否则进背包。
      const into = cabinetCount(s) < cabinetCap(k, s) ? s.kitchen.cabinet : s.bag;
      into[dish] = (into[dish] ?? 0) + 1;
      s.kitchen.pots = s.kitchen.pots.filter(x => x !== p);
      s.kitchen.cooked += 1;
      s.kitchen.cooked_at = now;
      // SEN-C-754：出锅一道给烹饪经验（每个玩家日前 12 道），第一次做这道另给。
      onDish(rules, s, p.recipe, k.recipes[p.recipe]?.tier ?? 1, now);
      return null;
    }
    case 'eat': {
      const dish = parseDish(c.item);
      if (!dish || !Object.hasOwn(k.recipes, dish.recipe)) return { code: 'NOT_EDIBLE', detail: { item: c.item } };
      // SEN-C-225：from: 'cabinet' 吃保温柜里的那份。
      const from = c.from === 'cabinet' ? s.kitchen.cabinet : s.bag;
      if (!((from[c.item] ?? 0) > 0)) return { code: 'NOT_ENOUGH', detail: { item: c.item, have: 0, need: 1, ...(c.from ? { from: c.from } : {}) } };
      const e = s.energy!, top = maxEnergy(rules, s);
      if (e.value >= top) return { code: 'ENERGY_FULL' };
      const value = mealValue(rules, s, c.item, now);
      const meals = mealsToday(rules, s, now);
      const counted = Math.max(0, Math.min(value, mealCap(k, s) - meals.energy));
      const gain = Math.max(0, Math.min(counted, top + k.meals.over_max - e.value));
      from[c.item] -= 1;
      if (from[c.item] <= 0) delete from[c.item];
      meals.eaten[dish.recipe] = (meals.eaten[dish.recipe] ?? 0) + 1;
      meals.energy += counted;
      e.value += gain;
      if (e.value >= top) e.at = now;
      return null;
    }
    case 'buy_kitchen_upgrade': {
      // 在 Scott 处（客户端限定）：服务端核实条件，扣材料和金币，记下得到的时间。
      const refusal = upgradeRefusal(k, s, c.upgrade, hasHouse, rules);
      if (refusal) return refusal;
      const rule = k.upgrades![c.upgrade as KitchenUpgrade]!;
      for (const [item, n] of Object.entries(rule.items)) {
        s.bag[item] -= n;
        if (s.bag[item] <= 0) delete s.bag[item];
      }
      s.coins -= rule.coins;
      s.kitchen.upgrades[c.upgrade] = now;
      return null;
    }
    case 'cabinet_take': {
      // 柜里的一份进背包（在保温柜前，客户端限定）。
      if (!((s.kitchen.cabinet[c.item] ?? 0) > 0)) return { code: 'NOT_ENOUGH', detail: { item: c.item, have: 0, need: 1, from: 'cabinet' } };
      s.kitchen.cabinet[c.item] -= 1;
      if (s.kitchen.cabinet[c.item] <= 0) delete s.kitchen.cabinet[c.item];
      s.bag[c.item] = (s.bag[c.item] ?? 0) + 1;
      return null;
    }
  }
}

/** 一锅按存下的局面和输入重放的判定结果（没上报输入按空）。 */
export const cookResult = (p: PotState): CookResult => judgeGame(p.game, p.inputs ?? []);
