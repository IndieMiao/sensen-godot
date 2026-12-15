/**
 * 北滩披萨店（SEN-C-437，方案 docs/plans/C-434.md 第四节）：服务端生成订单，交付时按提交的成品描述判分、定档、发奖。
 * 数值在 dynamic_farm.json 的 pizza，按所有者 SEN-Q-697 批复：订单留 24 小时、农场 2 级开放、不设每天金币上限；四档基准金币
 * 完美 26 / 满意 18 / 一般 10 / 不满意 4；完美时 10% 多给 10 金币（小费）。分数线、性格和事件倍率照方案第 2、3 节。
 * SEN-Q-741：切出的块数不对的一单最高只给“满意”（wrong_slices_tier，可去掉）。
 * SEN-Q-810（所有者选 cap_on_mistake，SEN-C-501）：有明显错误的一单不管总分多少最高只给“满意”（mistake_tier，可去掉），
 *   结算记下是哪一项（last.mistake），客户端评价对白指出它。明显错误：烤焦（砖炉单平均熟度超过目标 × BURNT_OVER，
 *   和客户端出 “Burnt!” 同一条线）；配料、调料某半边完全没放订单要的一种，或某半边放了 2 颗及以上订单没要的同一种。
 * SEN-C-478 改版（所有者 SEN-Q-762 第 1～3 条、SEN-Q-763，方案 docs/plans/C-478.md）：开店一次扣 open_energy（40）接一组
 * shift_size（5）位顾客，交单或放走后 arrival_ms 来下一位；放走不退体力、算进 5 位；结算只给金币和小费，不掉物品
 * （energy_back 留着、默认 0）；半边订单不分左右，左右互换都算对；没酱或没芝士的订单只按 bare_chance 出；订单带菜名；
 * 调料和配料一样按颗数计分；订单不再要求烤几次，烤 bake_right（1）次满分；记下每单从顾客到柜台到交单的用时。
 * SEN-C-483（所有者 SEN-Q-768 选 plan1_recommended，方案 SEN-C-477 attachment-4798 第 2、6 节，docs/plans/C-483.md）：
 *   砖炉转饼：订单带本单炉况 oven（火在哪一侧、多旺、熟度满分宽度、目标时长、窜火、换边，按段位由服务端种子生成）；
 *   客户端交 bake = {in_ms, out_ms, turns}，服务端按同一个 8 扇区模型重算熟度 12 分 + 均匀 8 分，仍占 20 分；
 *   小费按交单时顾客心情（已用时间占耐心 patience_ms 的比例）× 档位查 patience.tips，取代“完美 10% 概率 +10”；
 *   耐心 = 105 秒 + 每种配料 6 秒 + 半边 10 秒，急性子 × 0.7、小费 × 1.5 向上取整，不再扣总分；时间只影响小费。
 *
 * 命令（都走 POST /v1/parcels/mine/commands，整批原子、base_version 防重放）：
 *   pizza_open {short?}      结算体力，扣 open_energy，开一组（pizza.shift），第 1 位顾客写进 pizza.order。
 *                            SEN-C-774（LOCK-16 复议 SEN-Q-1231，方案最终版 SEN-C-748 R45）：short: true 开短班，按 short_shift
 *                            扣 energy（24）、来 size（3）位顾客（第一次进店、10 级起也是 3 位），猜单和变体单最多 mystery_per_shift（1）张；
 *                            每单的金币、小费、经验和整班一样按单算。规则表没有 short_shift 时 short 开班是 NO_SHORT_SHIFT。
 *                            已开着一组（SHIFT_OPEN）、还有改版前的单（ORDER_OPEN）都不能再开。
 *   pizza_close {shift_id}   确认退出：当前单和剩下的顾客作废，体力不退，已交的单照常；写收店汇总 pizza.last_shift。
 *   pizza_ask   {order_id}   含糊订单点了 What?：记 asked，之后不再有含糊倍率。不花体力。
 *   pizza_talk  {order_id, at_ms, first_ms?}  顾客说完点单（SEN-C-504，所有者 SEN-Q-811 选 start_on_talk；SEN-C-637 起是
 *                            最后一句出现）：客户端报出这一刻和顾客走到柜台、说出第一句的时刻（都是到柜台后的毫秒）。
 *                            SEN-C-647：talk_max_ms 从第一句算，不含走路；第一句最多算到 patience.walk_max_ms。服务端记
 *                            order.talk_ms = min(at_ms, 现在 − 到柜台, 第一句 + talk_max_ms)，第一句 = min(first_ms, walk_max_ms,
 *                            at_ms, 现在 − 到柜台)（不带 first_ms 的旧客户端按 0，即从到柜台算），每单只记第一次。耐心从这一刻起算；
 *                            没报过的单按 grace_ms 的旧规则。不花体力。
 *   pizza_serve {order_id, pizza}  校验成品描述（PIZZA_INPUT）、服务端时钟最短用时（TOO_FAST），判分、定档、发金币，写 pizza.last，
 *                            然后来下一位；第 shift_size 位交完收店。
 *   pizza_drop  {order_id}   放走：不退体力、没有金币、算进这一组，然后来下一位（同上）。
 * 订单过了 order_ttl_ms 没交（按顾客到柜台算），下一批命令开头（settlePizza）这一组按过期收店，体力不退。
 * 改版前存档里还在做的单（没有 shift、订单带 bake）：照旧交或放走，按旧的烤几次和调料规则判分，不扣也不退体力，交完回到开店。
 *
 * 防刷（方案 4.6）：订单种子和结算时的掷数都按存档里服务端定的钥匙算（SEN-C-848，rolls.ts：keyedRoll(钥匙, pizza:<call|serve>:<单号>)，
 * 客户端看不到钥匙，事先算不出；同一份存档重发同一批结果相同，不能靠整批失败重掷），
 * 小费、回体力在结算时才掷，玩家不能先看到这单的奖励再决定放走；客户端报的分数、档位、金币一律不收；单号只增不减，
 * 结算后订单换成下一位，再交旧单号是 ORDER_MISMATCH（没有下一位时 NO_ORDER）；客户端报的时刻只用来查顺序和每次烤的时长，
 * 最短用时只信服务端时钟。没有钥匙（本地替身、单元测试）时按地块、时间、单号算可预测的种子。
 *
 * 饼面格（给客户端，SEN-C-439）：酱和芝士各 36 格，第 i 格是第 floor(i / 12) 圈（0 最里）的第 i % 12 个扇区；第 k 个扇区是
 * 从 +x 轴逆时针 [30k°, 30k+30°)。左半（x < 0）是扇区 3–8，右半是 9–11、0–2。配料坐标在单位圆里，|x| < 0.06 算压线、两半各算一次。
 * 切块的角度是过圆心的直线和 +x 轴的夹角（0–180°），分界线是 90°。订单的 halves.L / R 只是两半各要什么，不定哪边在左。
 *
 * 存档字段 pizza（v1 上追加的可选字段，没来过披萨店的存档没有，版本号不变）：见 PizzaState。
 */
import { dayKey, maxEnergy, nextTickIn, settleEnergy } from './energy.js';
import type { ParcelFarmState } from './farm.js';
import { hash32 } from './requests.js';
import { keyedRoll } from './rolls.js';
import type { ParcelRules } from './rules.js';
import { afterOf, crustOf, decayOf, fixedCount, isLine, itemLevel, judgeKinds, knows, levelOfXp, moreClue, parseSkillRules, pickVariant,
  placementOf, recipeHalf, shiftSizeAt, strokeMid, strokePlacement, wholeOnly, type LookRule, type OrderKind, type OrderMix, type Piece,
  type PlacementRules, type RecipeLog, type RecipeRule, type SkillRules, type Stroke } from './pizza_skill.js';

export const PIZZA_STEPS = ['toppings', 'sauce', 'cheese', 'bake', 'slices', 'box'] as const;
export type PizzaStep = typeof PIZZA_STEPS[number];
export const TIER_NAMES = ['perfect', 'great', 'okay', 'bad'] as const;
export type TierName = typeof TIER_NAMES[number];
export const AMOUNTS = ['few', 'normal', 'lots'] as const;
export type Amount = typeof AMOUNTS[number];
export type HalfKey = 'L' | 'R';
export const MOVES = ['split', 'topping', 'amount', 'sauce', 'cheese', 'season', 'slices', 'after', 'crust'] as const;
export type Move = typeof MOVES[number];

/** 饼面格数（12 扇区 × 3 圈）、每半边几格。 */
export const GRID_CELLS = 36;
export const HALF_CELLS = 18;
/** 一格被一种酱涂到这么多就算涂满（SEN-C-505：刷子边缘发虚，看着涂满的格子不扣分）。 */
export const FULL_SHARE = 0.9;
/** 压线：|x| 小于它的配料两半各算一次。 */
export const EDGE_X = 0.06;
/** 坐标在单位圆里的余量（x² + y² 不超过它）。 */
export const MAX_R2 = 1.02;
/** 客户端时刻、烤的时长比服务端时钟宽限多少毫秒（时钟取整、请求排队）。 */
export const TIME_SLACK_MS = 250;
/** 最多烤几次、切几刀；相差几度以内算同一刀。 */
export const MAX_BAKES = 4;
export const MAX_CUTS = 8;
export const SAME_CUT_DEG = 3;
/** 形状检查的上限（超过就是 400 SCHEMA，不到它但超过规则上限的是 PIZZA_INPUT too_many）。 */
const SHAPE_ITEMS = 200;
const SHAPE_CELLS = 64;
const SHAPE_TURNS = 4000;
/** SEN-C-781：拖线最多几笔、一笔最多几个点。 */
const SHAPE_LINES = 32;
const SHAPE_LINE_PTS = 64;
const MAX_MS = 2 ** 31 - 1;

export interface PersonalityRule {
  weight: number;
  /** 档位门槛加减几分（随和 −5、挑剔 +5）。 */
  shift: number;
  /** 金币倍率（不写为 1）；mult_great_up 只在满意及以上乘（大方 1.4）。 */
  mult?: number;
  mult_great_up?: number;
  /** SEN-Q-768：耐心倍率（急性子 0.7）、小费倍率（急性子 1.5，向上取整）；不写为 1。 */
  patience_mult?: number;
  tip_mult?: number;
  /** 从哪一段起出现（不写为一直有）。 */
  band?: string;
  /** 难度分（方案 2.4：急性子、挑剔 +1）。 */
  difficulty?: number;
}
export interface HalfOrder {
  sauce: string | null;
  cheese: boolean;
  toppings: Record<string, Amount>;
  season: string[];
  /** SEN-C-781：烤后料（烤后那一步加）和芝士饼边；没有就不写。 */
  after?: Record<string, Amount>;
  crust?: boolean;
}
export interface TutorialOrder { split: boolean; halves: Record<HalfKey, HalfOrder>; slices: number }
/** 菜名用词（GEN-002）：没有配料时叫 plain；调料、非默认的酱、没酱、没芝士是配料名前面的修饰词。 */
export interface PizzaNames {
  plain: string;
  no_sauce: string;
  no_cheese: string;
  sauces: Record<string, string>;
  toppings: Record<string, string>;
  seasonings: Record<string, string>;
  /** SEN-C-781：烤后料的词（接在配料后面）、芝士饼边的修饰词。 */
  after?: Record<string, string>;
  crust?: Record<string, string>;
}
export interface ShortShiftRules { size: number; energy: number; mystery_per_shift: number }
export interface PizzaRules {
  min_level: number;
  /** SEN-C-478：开店一次扣几点体力、一组几位顾客、交单或放走后过多久下一位到柜台。 */
  open_energy: number;
  shift_size: number;
  /** SEN-C-774（R45）：3 人短班扣几点体力、几位顾客、最多几张猜单和变体单；没有这一项就没有短班。 */
  short_shift?: ShortShiftRules;
  arrival_ms: number;
  order_ttl_ms: number;
  bake_ms: number;
  min_serve_base_ms: number;
  slice_extra_ms: number;
  /** 订单不再要求烤几次：烤这么多次满分，差 1 次 0.4，差更多 0（新烤炉上线前）。 */
  bake_right: number;
  /** 判分开放的步骤（SEN-C-439 阶段 toppings / sauce / cheese / bake；SEN-C-440 再开 slices / box）。 */
  steps: PizzaStep[];
  weights: Record<PizzaStep, number>;
  /** [档, 基准门槛, 基准金币]，按 perfect / great / okay / bad 排，最后一档门槛 0。 */
  tiers: [TierName, number, number][];
  /** 完美门槛加上性格、评论家后最高到几分。 */
  perfect_cap: number;
  /** SEN-Q-741：切出的块数和订单不一样时，这一单最高只给这一档（分数照算，金币按封顶后的档）；不写这一项就不封顶。 */
  wrong_slices_tier?: TierName;
  /** SEN-Q-810：有明显错误（烤焦、少放或放错一种料，见 PizzaMistake）时这一单最高只给这一档；不写这一项就不封顶。 */
  mistake_tier?: TierName;
  /** SEN-Q-768：顾客耐心和小费（只影响小费，Q-763）。 */
  patience: PatienceRules;
  /** SEN-Q-768：砖炉转饼的炉子和判分参数。 */
  oven: OvenRules;
  /** SEN-Q-697：每交一单 chance 概率恢复 amount 体力（不超过上限）。SEN-C-478 起默认 0（结算只给金币和小费）。 */
  energy_back: { chance: number; amount: number };
  /** 份量 → 每半边颗数区间 [少, 多]。 */
  amounts: Record<Amount, [number, number]>;
  /** 要的每种调料按这个份量的颗数计分（T-01：和配料同一套）。 */
  season_amount: Amount;
  max_toppings: number;
  max_season: number;
  /**
   * 材料 → 从披萨几级起开放（SEN-C-753：每级 1 样，原来按段位）；sauces 的先后定饼面格的值（第一种 1、第二种 2……）。
   * 店里的料只在店里用，不读背包和仓库（R44）。
   */
  ingredients: { sauces: Record<string, number>; toppings: Record<string, number>; seasonings: Record<string, number>;
    /** SEN-C-781：烤后料、芝士饼边（第二批；老规则表没有）。 */
    after?: Record<string, number>; crust?: Record<string, number> };
  /** SEN-C-753：披萨等级和经验、订单类型、食谱、特征词、摆法（pizza_skill.ts）。 */
  skill: SkillRules;
  orders: OrderMix;
  recipes: Record<string, RecipeRule>;
  traits: Record<string, string[]>;
  placement: PlacementRules;
  /** SEN-C-781：图鉴满几道给的店面外观（客户端按会了几道显示）。 */
  looks?: LookRule[];
  personalities: Record<string, PersonalityRule>;
  /** hidden_level（SEN-C-781）：评论家从披萨几级起点隐藏食谱。 */
  critic: { chance: number; min_level: number; hidden_level?: number; band: string; daily: number; shift: number; mult: number; difficulty: number };
  vague: { chance: Record<string, number>; mult: number; difficulty: number };
  twist: { chance: number; band: string; amount: Amount; difficulty: number };
  special: { weight_mult: number; bonus: number };
  /** [段, 披萨几级起（SEN-C-753；原来是已服务几位起）, 难度下限, 难度上限]，按等级从小到大。 */
  bands: [string, number, number, number][];
  /** 订单生成时各种加难度的做法的权重。 */
  moves: Record<Move, number>;
  /** 已服务这么多位起才出半边不同。 */
  split_min_served: number;
  /** 不是 8 块时改成 4 块的概率（不加难度）。 */
  four_slices: number;
  /** 新手段允许全是默认值（纯芝士）的概率。 */
  plain_chance: number;
  /** GEN-010：没酱或没芝士（半边订单哪一边都算）的订单只在这个概率下才可能出，其余都有酱有芝士。 */
  bare_chance: number;
  names: PizzaNames;
  adjust: { recent: number; below: number; minus: number; floor: number; streak: number; plus: number };
  tutorial: TutorialOrder[];
  tutorial_personality: string;
}

/** 交单时顾客的心情（按已用时间占耐心的比例），定小费。 */
export const MOODS = ['happy', 'calm', 'impatient', 'angry'] as const;
export type Mood = typeof MOODS[number];
export interface PatienceRules {
  /** 耐心 = base_ms + 每种配料 per_topping_ms + 半边订单 split_ms，再乘性格的 patience_mult。 */
  base_ms: number;
  per_topping_ms: number;
  split_ms: number;
  /** SEN-C-753：猜单、变体单多给的耐心（拍板：+15 秒）；不写为 0。 */
  mystery_ms?: number;
  /** SEN-C-781：每样烤后料多给的耐心（+8 秒）；不写为 0。 */
  after_ms?: number;
  /**
   * 同一组第 2 位起，心情从 order.at 之后这么多毫秒才开始算（SEN-C-483#12：服务端记的到柜台时刻是交单后 arrival_ms，
   * 客户端还要停结果卡、等上一位离场，下一位实际晚约 3.6 秒进门）；不写为 0。只影响心情和小费，served_ms 照记原值。
   */
  grace_ms?: number;
  /**
   * SEN-C-504（SEN-Q-811 start_on_talk）：pizza_talk 报的说完时刻最多算到顾客说出第一句后这么多毫秒（防客户端拖延起点；
   * SEN-C-647 起从第一句算，之前从到柜台算）；不写这一项就不收 pizza_talk（NO_TALK），耐心照 grace_ms 的旧规则。
   */
  talk_max_ms?: number;
  /**
   * SEN-C-647：pizza_talk 报的第一句时刻（顾客走到柜台、开口）最多算到 order.at 之后这么多毫秒：服务端的到柜台是交单或放走后
   * arrival_ms，客户端还要停评价和结果卡、等上一位走出去、下一位走进来；不写为 0（talk_max_ms 从到柜台算）。
   * 只是校验上限，不是耐心数值：客户端乱报第一句最多多出这么多耐心。和 talk_max_ms 加起来不超过 60 秒（存档里 talk_ms 的上限）。
   */
  walk_max_ms?: number;
  /** 开心、平静、不耐烦的上限（已用时间 / 耐心），超过最后一个是生气。 */
  moods: [number, number, number];
  /** 心情 → 四档（完美、满意、一般、不满意）的小费金币。 */
  tips: Record<Mood, [number, number, number, number]>;
}
/** 一个段位的炉况（方案 2.2 节）。 */
export interface OvenBand {
  /** 炉火偏向强度：靠火一侧的扇区烤得快 (1 + strength × cos) 倍。 */
  strength: number;
  /** 熟度满分宽度（平均熟度偏离目标的比例），也是火候条绿区的半宽。 */
  width: number;
  /** 不转饼时平均熟度到目标的时长。 */
  target_ms: number;
  /** 窜火：flare_chance 的单有 flares[0]～flares[1] 次。 */
  flare_chance: number;
  flares: [number, number];
  /** 换边：shift_chance 的单有 1 次，火转 shift_deg[0]～shift_deg[1] 度。 */
  shift_chance: number;
  shift_deg: [number, number];
}
export interface OvenRules {
  /** 在炉时长上下限；判分模型每步多少毫秒、几个扇区。 */
  min_ms: number;
  max_ms: number;
  step_ms: number;
  sectors: number;
  /** 客户端手势转饼最快几度/秒（服务端不用）；服务端收的转速上限（度/秒，手势上限加容差）；转动记录最多几个点。 */
  hand_dps?: number;
  max_turn_dps: number;
  max_points: number;
  /** 熟度分、均匀分（相加四舍五入，占 bake 一项）。 */
  done_points: number;
  even_points: number;
  /** 平均熟度偏离目标到这个比例时熟度分为 0。 */
  zero_off: number;
  /** 饼边差异（最熟扇区 − 最生扇区）/ 平均熟度：不超过 even_full 满分，到 even_zero 为 0。 */
  even_full: number;
  even_zero: number;
  /** 窜火每次多长、火那一侧快几倍、最早什么时候起。 */
  flare_ms: number;
  flare_mult: number;
  flare_from_ms: number;
  /** 段位名 → 炉况。 */
  bands: Record<string, OvenBand>;
}
/** 本单炉况（服务端生成，随订单下发；客户端画火、算火候条也用它）。side、shift 的角度和饼面一样从 +x 逆时针。 */
export interface Oven {
  side: number;
  strength: number;
  width: number;
  ms: number;
  /** 窜火 [起始毫秒, 时长]，从进炉算。 */
  flares: [number, number][];
  /** 换边 [起始毫秒, 转几度]。 */
  shift?: [number, number];
}
/** 客户端交的烤：进炉、出炉时刻（顾客到柜台后的毫秒）和转动记录 [进炉后毫秒, 累计角度]。 */
export interface BakeRecord { in_ms: number; out_ms: number; turns: [number, number][] }
/** 平均熟度的目标值。 */
export const OVEN_TARGET = 100;
/** 平均熟度超过 OVEN_TARGET × 它算烤焦（客户端 pizza_shop.gd look_of 的 burnt，出 “Burnt!”）。 */
export const BURNT_OVER = 1.25;

/** 一位顾客的订单（服务端生成，原样下发给客户端显示）。 */
export interface PizzaOrder {
  id: number;
  /** 这一组的第几位（1 起，SEN-C-478）；改版前的单没有。 */
  no?: number;
  /** 顾客到柜台的服务端时间（交单下一位是交单时刻 + arrival_ms），用时和最短用时都从这里算。 */
  at: number;
  look_seed: number;
  personality: string;
  critic: boolean;
  vague: boolean;
  asked: boolean;
  split: boolean;
  halves: Record<HalfKey, HalfOrder>;
  twist?: { after: 'sauce'; half: HalfKey; topping: string; amount: Amount };
  /** 菜名（GEN-002，按配料组合生成，左右互换同名）；改版前的单没有。 */
  name?: string;
  /** 改版前的单才有：要烤几次（照旧判分）。 */
  bake?: number;
  slices: number;
  /** 当天招牌配料。 */
  special: string;
  difficulty: number;
  /** SEN-C-483：本单炉况、耐心毫秒（SEN-C-483 之前生成的单没有：按次数判烤、耐心按现在的规则算）。 */
  oven?: Oven;
  patience_ms?: number;
  /** SEN-C-504：顾客说完点单的时刻（到柜台后的毫秒，pizza_talk 记下，不超过第一句 + talk_max_ms）；耐心从 at + talk_ms 起算。 */
  talk_ms?: number;
  /**
   * SEN-C-753：订单类型（不写是明单）和食谱：点名单 recipe（两道各半时 recipes = [左, 右]）；猜单 recipe 是还没解出的，
   * retry 是猜错后再点；told 是第 3 次被点起直接说出名字的料；more 是点 What? 时多说的 [料, 特征词]；变体单 swap 是
   * 换掉的料和换成的那样的特征词（带这个词的同一步料都算对；halves 里是其中一样）。
   */
  kind?: OrderKind;
  recipe?: string;
  recipes?: [string, string];
  retry?: boolean;
  told?: string[];
  more?: [string, string];
  swap?: { from: string; from_word: string; word: string };
}
export type PizzaParts = Partial<Record<PizzaStep, number>>;
/** SEN-Q-810 的明显错误：burnt 烤焦；toppings 某半边少放（一颗没放）或放错（2 颗及以上）一种配料或调料。都有时记 burnt。 */
export type PizzaMistake = 'burnt' | 'toppings';
/** 一单怎么结束的（no 是这一组的第几位；served_ms 是顾客到柜台到交单的用时）。 */
export type PizzaLast =
  | { order_id: number; no?: number; result: 'served'; at: number; score: number; tier: TierName; parts: PizzaParts; coins: number;
    tip: number; mood: Mood; energy: number; served_ms: number; mistake?: PizzaMistake; xp?: number; learned?: string;
    guess?: { right: number; of: number; extra: boolean }; wrong?: [string, 'where' | 'layer' | 'count'][] }
  | { order_id: number; no?: number; result: 'dropped' | 'expired'; at: number };
/** 一组里已经结束的一位：交了（金币含小费）或放走了。 */
export interface ShiftEntry {
  no: number;
  order_id: number;
  result: 'served' | 'dropped';
  tier?: TierName;
  coins?: number;
  tip?: number;
  mood?: Mood;
  served_ms?: number;
  /** SEN-C-753：这一单的经验（含第一次做出的奖励），猜对的食谱。 */
  xp?: number;
  learned?: string;
}
/**
 * 开着的一组（SEN-C-478）：开店时间、几位、结束了的各位（当前这位是 results.length + 1）。SEN-C-753：开班时的等级 level，
 * 这一班的经验 xp，出过几张猜单和变体单 mystery，每道食谱这一班被当猜单点了几次 asked，猜错后等着再点的 retry（第几位猜错的）。
 */
export interface PizzaShift {
  id: number; opened_at: number; size: number; results: ShiftEntry[];
  level?: number; xp?: number; mystery?: number; asked?: Record<string, number>; retry?: { recipe: string; no: number };
  /** SEN-C-774：3 人短班（扣 short_shift.energy）。 */
  short?: true;
}
/** 收店汇总：done 五位做完，closed 确认退出，expired 订单放过期。金币含小费。 */
export interface ShiftSummary {
  id: number;
  opened_at: number;
  closed_at: number;
  end: 'done' | 'closed' | 'expired';
  size: number;
  coins: number;
  tip: number;
  results: ShiftEntry[];
  /** SEN-C-753：这一班的经验（取整显示）、开班时和收店后的等级（升级在收店时结算）、这一班解出的食谱。 */
  xp?: number;
  level_from?: number;
  level?: number;
  learned?: string[];
  /** SEN-C-774：这一班是 3 人短班。 */
  short?: true;
}
export interface PizzaState {
  /** 上一位顾客的单号；新单取它 + 1。 */
  seq: number;
  order: PizzaOrder | null;
  /** 交过几单（定段位、教学单）。 */
  served: number;
  perfect_streak: number;
  /** 最近几单的分数（adjust.recent 条，旧的在前）。 */
  recent: number[];
  /** 当天（玩家日）来过几位评论家。 */
  day: { key: string | null; critic: number };
  last: PizzaLast | null;
  /** 上一单内容的指纹，不连着出一模一样的。 */
  sig: number;
  /** 开过几组（组号只增）；开着的一组；上一组的收店汇总。 */
  shifts: number;
  shift: PizzaShift | null;
  last_shift: ShiftSummary | null;
  /**
   * SEN-C-753：披萨经验（累计，两位小数）和等级（收店时按经验表结算，新料下一班加入）；每道食谱的记录（解出、试过的组合）；
   * 每样料用过几次（出现在交出去的披萨上算一次；前 hint_uses 次有提示）。酱按 id、芝士记 cheese。
   */
  xp: number;
  level: number;
  recipes: Record<string, RecipeLog>;
  uses: Record<string, number>;
}

export interface PizzaSubmission {
  sauce: number[];
  /** SEN-C-753：每块料可带第 4 个数，1 = 交单时被芝士盖住（判芝士上下）；老客户端只交 3 个。 */
  /** SEN-C-505：每种酱（按 ingredients.sauces 的先后）各占每格多少（0–1）；之前的客户端不交，按 sauce 里的格值算整格。 */
  sauce_share?: number[][];
  cheese: number[];
  toppings: Piece[];
  season: Piece[];
  /** SEN-C-781：烤后那一步加的料（点、抹的）；拖线的料（培根条、黑醋汁、芝士饼边）一笔一条。之前的客户端不交。 */
  after?: Piece[];
  lines?: Stroke[];
  /** SEN-C-483 之前的客户端：每次烤的 [进, 出]；新客户端交 bake。 */
  bakes: [number, number][];
  bake?: BakeRecord;
  cuts?: number[];
  box?: { slices: number; sealed: boolean };
  t: { topped: number; served: number; sliced?: number; boxed?: number };
}
export type PizzaCommand =
  | { type: 'pizza_open'; short?: boolean }
  | { type: 'pizza_close'; shift_id: number }
  | { type: 'pizza_ask' | 'pizza_drop'; order_id: number }
  | { type: 'pizza_talk'; order_id: number; at_ms: number; first_ms?: number }
  | { type: 'pizza_serve'; order_id: number; pizza: PizzaSubmission };
export const PIZZA_COMMANDS = ['pizza_open', 'pizza_close', 'pizza_ask', 'pizza_talk', 'pizza_serve', 'pizza_drop'] as const;

const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const real = (v: unknown, min: number, max: number): v is number => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;
const chance = (v: unknown): v is number => real(v, 0, 1);

// ───────────────────────────── 规则 ─────────────────────────────

/** pizza 规则的边界；没有这一项等于没有披萨店。 */
export function parsePizzaRules(r: ParcelRules, fail: (what: string) => never): void {
  const p = r.pizza;
  if (p === undefined) return;
  if (!isMap(p) || !count(p.min_level, 1, 99) || !count(p.open_energy, 0, 1000) || !count(p.shift_size, 1, 50)
    || !count(p.arrival_ms, 0, 60_000) || !count(p.order_ttl_ms, 60_000, 30 * 86_400_000) || !count(p.bake_ms, 0, 600_000)
    || !count(p.min_serve_base_ms, 0, 3_600_000) || !count(p.slice_extra_ms, 0, 600_000) || !count(p.bake_right, 1, MAX_BAKES)
    || !count(p.perfect_cap, 1, 100) || !count(p.max_toppings, 1, SHAPE_ITEMS) || !count(p.max_season, 0, SHAPE_ITEMS)) fail('pizza 不对');
  if (!Array.isArray(p.steps) || !p.steps.length || new Set(p.steps).size !== p.steps.length
    || !p.steps.every(s => (PIZZA_STEPS as readonly string[]).includes(s))) fail('pizza.steps 不对');
  if (!isMap(p.weights) || !PIZZA_STEPS.every(s => count(p.weights[s], 0, 1000)) || !p.steps.some(s => p.weights[s] > 0))
    fail('pizza.weights 不对');
  if (!Array.isArray(p.tiers) || p.tiers.length !== TIER_NAMES.length) fail('pizza.tiers 要正好四档');
  p.tiers.forEach((t, i) => {
    if (!Array.isArray(t) || t.length !== 3 || t[0] !== TIER_NAMES[i] || !count(t[1], 0, 100) || !count(t[2], 0, 10_000)
      || (i > 0 && t[1] >= p.tiers[i - 1][1]) || (i === TIER_NAMES.length - 1 && t[1] !== 0)) fail(`pizza.tiers[${i}] 不对`);
  });
  if (p.wrong_slices_tier !== undefined && !(TIER_NAMES as readonly string[]).includes(p.wrong_slices_tier)) fail('pizza.wrong_slices_tier 不对');
  if (p.mistake_tier !== undefined && !(TIER_NAMES as readonly string[]).includes(p.mistake_tier)) fail('pizza.mistake_tier 不对');
  if (!isMap(p.energy_back) || !chance(p.energy_back.chance) || !count(p.energy_back.amount, 0, 1000)) fail('pizza.energy_back 不对');
  const ss = p.short_shift;
  if (ss !== undefined && (!isMap(ss) || !count(ss.size, 1, 50) || !count(ss.energy, 0, 1000) || !count(ss.mystery_per_shift, 0, 50)))
    fail('pizza.short_shift 不对');
  if (!isMap(p.amounts) || !AMOUNTS.every(a => Array.isArray(p.amounts[a]) && p.amounts[a].length === 2
    && count(p.amounts[a][0], 1, 60) && count(p.amounts[a][1], p.amounts[a][0], 60))) fail('pizza.amounts 不对');
  if (!(AMOUNTS as readonly string[]).includes(p.season_amount)) fail('pizza.season_amount 不对');
  if (!Array.isArray(p.bands) || !p.bands.length) fail('pizza.bands 不对');
  const bands = new Set<string>();
  p.bands.forEach((b, i) => {
    if (!Array.isArray(b) || b.length !== 4 || !isId(b[0]) || bands.has(b[0]) || !count(b[1], 1, 99) || !count(b[2], 0, 50)
      || !count(b[3], b[2], 50) || (i === 0 ? b[1] !== 1 : b[1] <= p.bands[i - 1][1])) fail(`pizza.bands[${i}] 不对`);
    bands.add(b[0]);
  });
  const band = (v: unknown) => typeof v === 'string' && bands.has(v);
  const pt = p.patience;
  if (!isMap(pt) || !count(pt.base_ms, 1000, 3_600_000) || !count(pt.per_topping_ms, 0, 600_000) || !count(pt.split_ms, 0, 600_000)
    || (pt.grace_ms !== undefined && !count(pt.grace_ms, 0, 60_000)) || (pt.talk_max_ms !== undefined && !count(pt.talk_max_ms, 0, 60_000))
    || (pt.walk_max_ms !== undefined && (!count(pt.walk_max_ms, 0, 60_000) || pt.walk_max_ms + (pt.talk_max_ms ?? 0) > 60_000))
    || !Array.isArray(pt.moods) || pt.moods.length !== 3 || !pt.moods.every((x, i) => real(x, 0.01, 10) && (i === 0 || x > pt.moods[i - 1]))
    || !isMap(pt.tips) || !MOODS.every(m => Array.isArray(pt.tips[m]) && pt.tips[m].length === TIER_NAMES.length
      && pt.tips[m].every(x => count(x, 0, 10_000)))) fail('pizza.patience 不对');
  const ov = p.oven;
  if (!isMap(ov) || !count(ov.min_ms, 500, 600_000) || !count(ov.max_ms, ov.min_ms, 600_000) || !count(ov.step_ms, 10, 1000)
    || !count(ov.sectors, 4, 36) || (ov.hand_dps !== undefined && !real(ov.hand_dps, 1, 3600)) || !real(ov.max_turn_dps, 1, 3600) || !count(ov.max_points, 2, 2000) || !count(ov.done_points, 0, 100)
    || !count(ov.even_points, 0, 100) || ov.done_points + ov.even_points <= 0 || !real(ov.zero_off, 0.01, 10)
    || !real(ov.even_full, 0, 10) || !real(ov.even_zero, ov.even_full + 0.001, 10) || !count(ov.flare_ms, 0, 60_000)
    || !real(ov.flare_mult, 1, 10) || !count(ov.flare_from_ms, 0, 600_000) || !isMap(ov.bands)) fail('pizza.oven 不对');
  for (const [b] of p.bands) {
    const x = ov.bands[b];
    if (!isMap(x) || !real(x.strength, 0, 5) || !real(x.width, 0, ov.zero_off - 0.001) || !count(x.target_ms, ov.min_ms, ov.max_ms)
      || !chance(x.flare_chance) || !Array.isArray(x.flares) || x.flares.length !== 2 || !count(x.flares[0], 0, 5)
      || !count(x.flares[1], x.flares[0], 5) || !chance(x.shift_chance) || !Array.isArray(x.shift_deg) || x.shift_deg.length !== 2
      || !real(x.shift_deg[0], 0, 360) || !real(x.shift_deg[1], x.shift_deg[0], 360)) fail(`pizza.oven.bands.${b} 不对`);
  }
  const ing = p.ingredients;
  if (!isMap(ing) || !isMap(ing.sauces) || !isMap(ing.toppings) || !isMap(ing.seasonings) || (ing.after !== undefined && !isMap(ing.after))
    || (ing.crust !== undefined && (!isMap(ing.crust) || Object.keys(ing.crust).length > 1))) fail('pizza.ingredients 不对');
  const names = new Set<string>();
  for (const group of [ing.sauces, ing.toppings, ing.seasonings, ing.after ?? {}, ing.crust ?? {}])
    for (const [id, lv] of Object.entries(group)) {
      if (!isId(id) || id === 'cheese' || names.has(id) || !count(lv, 1, 99)) fail(`pizza.ingredients.${id} 不对`);
      names.add(id);
    }
  const firstBand = p.bands[0][0];
  if (!Object.keys(ing.sauces).length || Object.keys(ing.sauces).length > 9 || ing.sauces[Object.keys(ing.sauces)[0]] !== 1)
    fail('pizza.ingredients.sauces 第一种要 1 级就开');
  if (!Object.values(ing.toppings).includes(1)) fail('pizza.ingredients.toppings 1 级没有配料');
  if (!isMap(p.personalities) || !Object.keys(p.personalities).length) fail('pizza.personalities 不对');
  for (const [id, x] of Object.entries(p.personalities))
    if (!isId(id) || !isMap(x) || !count(x.weight, 0, 10_000) || !count(x.shift, -50, 50)
      || (x.mult !== undefined && !real(x.mult, 0, 10)) || (x.mult_great_up !== undefined && !real(x.mult_great_up, 0, 10))
      || (x.patience_mult !== undefined && !real(x.patience_mult, 0.1, 10)) || (x.tip_mult !== undefined && !real(x.tip_mult, 0, 10))
      || (x.band !== undefined && !band(x.band))
      || (x.difficulty !== undefined && !count(x.difficulty, 0, 10))) fail(`pizza.personalities.${id} 不对`);
  if (!Object.entries(p.personalities).some(([, x]) => x.weight > 0 && (x.band === undefined || x.band === firstBand)))
    fail('pizza.personalities 第一段没有能出的性格');
  if (!Object.hasOwn(p.personalities, 'regular')) fail('pizza.personalities 要有 regular（评论家用）');
  if (!Object.hasOwn(p.personalities, p.tutorial_personality)) fail('pizza.tutorial_personality 不在 personalities 里');
  const c = p.critic;
  if (!isMap(c) || !chance(c.chance) || !count(c.min_level, 1, 99) || (c.hidden_level !== undefined && !count(c.hidden_level, 1, 99)) || !band(c.band) || !count(c.daily, 0, 100) || !count(c.shift, -50, 50)
    || !real(c.mult, 0, 10) || !count(c.difficulty, 0, 10)) fail('pizza.critic 不对');
  const v = p.vague;
  if (!isMap(v) || !isMap(v.chance) || !Object.entries(v.chance).every(([b, x]) => band(b) && chance(x)) || !real(v.mult, 0, 10)
    || !count(v.difficulty, 0, 10)) fail('pizza.vague 不对');
  const t = p.twist;
  if (!isMap(t) || !chance(t.chance) || !band(t.band) || !(AMOUNTS as readonly string[]).includes(t.amount) || !count(t.difficulty, 0, 10))
    fail('pizza.twist 不对');
  if (!isMap(p.special) || !real(p.special.weight_mult, 0, 100) || !count(p.special.bonus, 0, 10_000)) fail('pizza.special 不对');
  // SEN-C-781 的 after、crust 两种做法可以不写（为 0）。
  if (!isMap(p.moves) || !MOVES.every(m => count(p.moves[m] ?? ((m === 'after' || m === 'crust') ? 0 : -1), 0, 10_000))) fail('pizza.moves 不对');
  if (!count(p.split_min_served, 0, 1_000_000) || !chance(p.four_slices) || !chance(p.plain_chance) || !chance(p.bare_chance))
    fail('pizza 订单生成参数不对');
  const a = p.adjust;
  if (!isMap(a) || !count(a.recent, 1, 50) || !count(a.below, 0, 100) || !count(a.minus, 0, 50) || !count(a.floor, 0, 50)
    || !count(a.streak, 1, 1000) || !count(a.plus, 0, 50)) fail('pizza.adjust 不对');
  // 菜名用词：每种配料、调料、非默认的酱都有，词各不相同（不同配料组合菜名不同），不含连接用的 , & /。
  const n = p.names;
  const word = (v: unknown) => typeof v === 'string' && /^[A-Za-z][A-Za-z' -]{0,39}$/.test(v);
  if (!isMap(n) || !isMap(n.sauces) || !isMap(n.toppings) || !isMap(n.seasonings) || !word(n.plain) || !word(n.no_sauce) || !word(n.no_cheese)
    || !Object.keys(ing.sauces).slice(1).every(id => word(n.sauces[id])) || !Object.keys(ing.toppings).every(id => word(n.toppings[id]))
    || !Object.keys(ing.seasonings).every(id => word(n.seasonings[id])) || !Object.keys(ing.after ?? {}).every(id => word(n.after?.[id]))
    || !Object.keys(ing.crust ?? {}).every(id => word(n.crust?.[id]))) fail('pizza.names 不对');
  const words = [n.plain, n.no_sauce, n.no_cheese, ...Object.keys(ing.sauces).slice(1).map(id => n.sauces[id]),
    ...Object.keys(ing.toppings).map(id => n.toppings[id]), ...Object.keys(ing.seasonings).map(id => n.seasonings[id]),
    ...Object.keys(ing.after ?? {}).map(id => n.after![id]), ...Object.keys(ing.crust ?? {}).map(id => n.crust![id])];
  if (new Set(words).size !== words.length) fail('pizza.names 有重复的词');
  if (!Array.isArray(p.tutorial) || p.tutorial.length > 20) fail('pizza.tutorial 不对');
  p.tutorial.forEach((o, i) => { if (!isTutorial(p, o)) fail(`pizza.tutorial[${i}] 不对`); });
  if (pt.mystery_ms !== undefined && !count(pt.mystery_ms, 0, 600_000)) fail('pizza.patience.mystery_ms 不对');
  if (pt.after_ms !== undefined && !count(pt.after_ms, 0, 600_000)) fail('pizza.patience.after_ms 不对');
  parseSkillRules(p, fail);
}

const isHalf = (p: PizzaRules, h: unknown): h is HalfOrder => {
  const x = h as HalfOrder;
  return isMap(x) && (x.sauce === null || (typeof x.sauce === 'string' && Object.hasOwn(p.ingredients.sauces, x.sauce)))
    && typeof x.cheese === 'boolean' && isMap(x.toppings) && Object.keys(x.toppings).length <= 8
    && Object.entries(x.toppings).every(([id, a]) => Object.hasOwn(p.ingredients.toppings, id) && (AMOUNTS as readonly string[]).includes(a as string))
    && Array.isArray(x.season) && x.season.length <= 8 && new Set(x.season).size === x.season.length
    && x.season.every(s => typeof s === 'string' && Object.hasOwn(p.ingredients.seasonings, s))
    && (x.after === undefined || (isMap(x.after) && Object.keys(x.after).length <= 8 && Object.entries(x.after)
      .every(([id, a]) => Object.hasOwn(afterOf(p), id) && (AMOUNTS as readonly string[]).includes(a as string))))
    && (x.crust === undefined || (typeof x.crust === 'boolean' && Object.keys(crustOf(p)).length > 0));
};
const isTutorial = (p: PizzaRules, o: unknown): o is TutorialOrder => {
  const x = o as TutorialOrder;
  return isMap(x) && typeof x.split === 'boolean' && isMap(x.halves) && isHalf(p, x.halves.L) && isHalf(p, x.halves.R)
    && [2, 4, 6, 8, 10, 12, 14, 16].includes(x.slices);
};

// ───────────────────────────── 存档 ─────────────────────────────

export function emptyPizza(): PizzaState {
  return { seq: 0, order: null, served: 0, perfect_streak: 0, recent: [], day: { key: null, critic: 0 }, last: null, sig: 0,
    shifts: 0, shift: null, last_shift: null, xp: 0, level: 1, recipes: {}, uses: {} };
}

const isLooseHalf = (h: unknown): h is HalfOrder => {
  const x = h as HalfOrder;
  return isMap(x) && (x.sauce === null || isId(x.sauce)) && typeof x.cheese === 'boolean' && isMap(x.toppings)
    && Object.entries(x.toppings).every(([id, a]) => isId(id) && (AMOUNTS as readonly string[]).includes(a as string))
    && Array.isArray(x.season) && x.season.every(isId)
    && (x.after === undefined || (isMap(x.after) && Object.entries(x.after).every(([id, a]) => isId(id) && (AMOUNTS as readonly string[]).includes(a as string))))
    && (x.crust === undefined || typeof x.crust === 'boolean');
};
const isPair = (v: unknown, a: (x: unknown) => boolean, b: (x: unknown) => boolean): boolean =>
  Array.isArray(v) && v.length === 2 && a(v[0]) && b(v[1]);
/** 存档里订单的炉况（SEN-C-483）：形状对、数在范围里。 */
export const isOven = (v: unknown): v is Oven => {
  const x = v as Oven;
  const ms = (n: unknown) => count(n, 0, 600_000);
  return isMap(x) && real(x.side, -1e6, 1e6) && real(x.strength, 0, 5) && real(x.width, 0, 10) && count(x.ms, 1, 600_000)
    && Array.isArray(x.flares) && x.flares.length <= 5 && x.flares.every(f => isPair(f, ms, ms))
    && (x.shift === undefined || isPair(x.shift, ms, (n: unknown) => real(n, -360, 360)));
};
const isOrder = (o: unknown): o is PizzaOrder => {
  const x = o as PizzaOrder;
  return isMap(x) && count(x.id, 1, MAX_MS) && Number.isFinite(x.at) && count(x.look_seed, 0, 0xFFFFFFFF) && isId(x.personality)
    && typeof x.critic === 'boolean' && typeof x.vague === 'boolean' && typeof x.asked === 'boolean' && typeof x.split === 'boolean'
    && isMap(x.halves) && isLooseHalf(x.halves.L) && isLooseHalf(x.halves.R) && (x.bake === undefined || count(x.bake, 1, MAX_BAKES))
    && count(x.slices, 2, 2 * MAX_CUTS) && isId(x.special) && count(x.difficulty, 0, 100) && (x.no === undefined || count(x.no, 1, 50))
    && (x.name === undefined || (typeof x.name === 'string' && x.name.length <= 200))
    && (x.oven === undefined || isOven(x.oven)) && (x.patience_ms === undefined || count(x.patience_ms, 1000, 36_000_000))
    && (x.talk_ms === undefined || count(x.talk_ms, 0, 60_000))
    && (x.twist === undefined || (isMap(x.twist) && x.twist.after === 'sauce' && (x.twist.half === 'L' || x.twist.half === 'R')
      && isId(x.twist.topping) && (AMOUNTS as readonly string[]).includes(x.twist.amount)))
    && (x.kind === undefined || ['plain', 'named', 'guess', 'variant'].includes(x.kind)) && (x.recipe === undefined || isId(x.recipe))
    && (x.recipes === undefined || isPair(x.recipes, isId, isId)) && (x.retry === undefined || typeof x.retry === 'boolean')
    && (x.told === undefined || (Array.isArray(x.told) && x.told.length <= 8 && x.told.every(isId)))
    && (x.more === undefined || isPair(x.more, isId, isWord))
    && (x.swap === undefined || (isMap(x.swap) && isId(x.swap.from) && isWord(x.swap.from_word) && isWord(x.swap.word)));
};
const isWord = (v: unknown): boolean => typeof v === 'string' && v.length >= 1 && v.length <= 40;

const isEntry = (e: unknown): e is ShiftEntry => {
  const x = e as ShiftEntry;
  return isMap(x) && count(x.no, 1, 50) && count(x.order_id, 1, MAX_MS) && (x.result === 'served' || x.result === 'dropped');
};
const isShift = (v: unknown): v is PizzaShift => {
  const x = v as PizzaShift;
  return isMap(x) && count(x.id, 1, MAX_MS) && Number.isFinite(x.opened_at) && count(x.size, 1, 50) && Array.isArray(x.results)
    && x.results.length < x.size && x.results.every(isEntry) && (x.level === undefined || count(x.level, 1, 99))
    && (x.xp === undefined || real(x.xp, 0, 1e9)) && (x.mystery === undefined || count(x.mystery, 0, 50))
    && (x.asked === undefined || (isMap(x.asked) && Object.entries(x.asked).every(([k, n]) => isId(k) && count(n, 0, 50))))
    && (x.retry === undefined || (isMap(x.retry) && isId(x.retry.recipe) && count(x.retry.no, 1, 50)))
    && (x.short === undefined || x.short === true);
};
const isLog = (v: unknown): v is RecipeLog => {
  const x = v as RecipeLog;
  return isMap(x) && (x.learned === undefined || typeof x.learned === 'boolean') && (x.asked === undefined || count(x.asked, 0, MAX_MS))
    && (x.made === undefined || count(x.made, 0, MAX_MS)) && (x.at === undefined || Number.isFinite(x.at)) && (x.best === undefined || (TIER_NAMES as readonly string[]).includes(x.best as string))
    && (x.tries === undefined || (Array.isArray(x.tries) && x.tries.length <= 50 && x.tries.every(t => isMap(t) && Array.isArray(t.items)
      && t.items.length <= 16 && t.items.every(isId) && count(t.right, 0, 16))));
};

/** 存档里的 pizza：不成形的部分丢掉（订单不成形就当没有；开着的一组没有当前这位也当没有）。返回新对象。 */
export function pizzaOf(raw: unknown): PizzaState {
  const out = emptyPizza();
  if (!isMap(raw)) return out;
  if (count(raw.seq, 0, MAX_MS)) out.seq = raw.seq;
  if (isOrder(raw.order)) out.order = structuredClone(raw.order);
  if (out.order && out.order.id > out.seq) out.seq = out.order.id;
  if (count(raw.served, 0, MAX_MS)) out.served = raw.served;
  if (count(raw.perfect_streak, 0, MAX_MS)) out.perfect_streak = raw.perfect_streak;
  if (Array.isArray(raw.recent)) out.recent = raw.recent.filter(n => count(n, 0, 100)).slice(-50);
  const d = raw.day;
  if (isMap(d) && typeof d.key === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d.key) && count(d.critic, 0, 100_000))
    out.day = { key: d.key, critic: d.critic };
  if (isMap(raw.last) && count(raw.last.order_id, 1, MAX_MS) && Number.isFinite(raw.last.at)
    && ['served', 'dropped', 'expired'].includes(raw.last.result as string)) out.last = structuredClone(raw.last) as unknown as PizzaLast;
  if (count(raw.sig, 0, 0xFFFFFFFF)) out.sig = raw.sig;
  if (count(raw.shifts, 0, MAX_MS)) out.shifts = raw.shifts;
  if (isShift(raw.shift) && out.order) out.shift = structuredClone(raw.shift);
  if (out.shift && out.shift.id > out.shifts) out.shifts = out.shift.id;
  if (isMap(raw.last_shift) && count(raw.last_shift.id, 1, MAX_MS) && Array.isArray(raw.last_shift.results))
    out.last_shift = structuredClone(raw.last_shift) as unknown as ShiftSummary;
  if (real(raw.xp, 0, 1e9)) out.xp = raw.xp;
  if (count(raw.level, 1, 99)) out.level = raw.level;
  if (isMap(raw.recipes)) for (const [id, log] of Object.entries(raw.recipes)) if (isId(id) && isLog(log)) out.recipes[id] = structuredClone(log);
  if (isMap(raw.uses)) for (const [id, n] of Object.entries(raw.uses)) if (isId(id) && count(n, 0, MAX_MS)) out.uses[id] = n;
  return out;
}

// ───────────────────────────── 随机 ─────────────────────────────

/** 没有钥匙时的种子（本地替身、单元测试）：按地块、时间、第几单算。 */
export const pizzaSeed = (parcel: string, now: number, seq: number, what: string): number => hash32(`${parcel}:pizza:${what}:${now}:${seq}`);

/** 一个种子派生出的一串 [0, 1) 随机数（按序号哈希，客户端不用复算）。 */
export function rng(seed: number): () => number {
  let n = 0;
  return () => hash32(`${seed >>> 0}:${n++}`) / 0x1_0000_0000;
}
const pickWeighted = <T>(r: () => number, items: [T, number][]): T | null => {
  const total = items.reduce((a, [, w]) => a + w, 0);
  if (!(total > 0)) return null;
  let x = r() * total;
  for (const [it, w] of items) {
    if (x < w) return it;
    x -= w;
  }
  return items.filter(([, w]) => w > 0).at(-1)![0];
};

// ───────────────────────────── 段位、开放内容 ─────────────────────────────

/** 披萨 level 级时在哪一段（bands 的序号；SEN-C-753：1–2 新手、3–7 熟手、8 起老手）。 */
export function bandIndex(p: PizzaRules, level: number): number {
  let at = 0;
  p.bands.forEach((b, i) => { if (level >= b[1]) at = i; });
  return at;
}
const bandRank = (p: PizzaRules, name: string): number => p.bands.findIndex(b => b[0] === name);
/** 披萨 level 级开了的某类材料，按配置先后。 */
export function openOf(group: Record<string, number>, level: number): string[] {
  return Object.entries(group).filter(([, lv]) => lv <= level).map(([id]) => id);
}
/** 这个存档的披萨等级（收店时结算的那个）。 */
export const pizzaLevel = (p: PizzaRules, ps: PizzaState): number => Math.max(1, Math.min(p.skill.max_level, ps.level));
/**
 * 当天的招牌配料（玩家日）：从这位玩家已开的配料里按日子挑（SEN-C-753：原来从全部配料里挑，人人一样）。
 */
export function specialOf(rules: ParcelRules, now: number, level = 99): string {
  const all = openOf(rules.pizza!.ingredients.toppings, level);
  return all[hash32(`pizza-special:${dayKey(rules, now)}`) % all.length];
}

// ───────────────────────────── 订单生成 ─────────────────────────────

const plainHalf = (sauce: string): HalfOrder => ({ sauce, cheese: true, toppings: {}, season: [] });
const cloneHalf = (h: HalfOrder): HalfOrder => ({ sauce: h.sauce, cheese: h.cheese, toppings: { ...h.toppings }, season: [...h.season],
  ...(h.after && Object.keys(h.after).length ? { after: { ...h.after } } : {}), ...(h.crust ? { crust: true } : {}) });
const sameHalf = (a: HalfOrder, b: HalfOrder): boolean => JSON.stringify(normHalf(a)) === JSON.stringify(normHalf(b));
const normHalf = (h: HalfOrder) => ({ s: h.sauce, c: h.cheese, t: Object.entries(h.toppings).sort(), z: [...h.season].sort(),
  ...(h.after && Object.keys(h.after).length ? { a: Object.entries(h.after).sort() } : {}), ...(h.crust ? { k: true } : {}) });
/** SEN-C-781：一半里的料（配料、调料、烤后料、芝士饼边）。 */
const halfItems = (p: PizzaRules, h: HalfOrder): string[] =>
  [...Object.keys(h.toppings), ...h.season, ...Object.keys(h.after ?? {}), ...(h.crust ? Object.keys(crustOf(p)) : [])];

/** 订单的难度分（方案 2.4 节）：整张的配料、份量、酱、芝士、调味只算一次，半边不同每边各算。 */
export function orderDifficulty(p: PizzaRules, o: Pick<PizzaOrder, 'split' | 'halves' | 'slices' | 'personality' | 'critic' | 'vague' | 'twist'>): number {
  const firstSauce = Object.keys(p.ingredients.sauces)[0];
  let d = 0;
  for (const h of o.split ? [o.halves.L, o.halves.R] : [o.halves.L]) {
    for (const a of [...Object.values(h.toppings), ...Object.values(h.after ?? {})]) d += 1 + (a === 'normal' ? 0 : 1);
    if (h.sauce !== firstSauce) d += 1;
    if (!h.cheese) d += 1;
    if (h.crust) d += 1;
    d += h.season.length;
  }
  if (o.split) d += 2;
  if (o.slices === 8) d += 1;
  d += p.personalities[o.personality]?.difficulty ?? 0;
  if (o.critic) d += p.critic.difficulty;
  if (o.vague) d += p.vague.difficulty;
  if (o.twist) d += p.twist.difficulty;
  return d;
}

/** 订单内容的指纹（不含单号、时间、外观；左右互换算同一单）：连着两单不一样。 */
export const orderSig = (o: Pick<PizzaOrder, 'split' | 'halves' | 'slices'>): number =>
  hash32(JSON.stringify([o.split, [JSON.stringify(normHalf(o.halves.L)), JSON.stringify(normHalf(o.halves.R))].sort(), o.slices]));

/** 一边的菜名：调料、非默认的酱（或没酱）、没芝士的修饰词在前，配料按配置先后连起来（A, B & C）；没有配料是 plain。 */
function halfName(p: PizzaRules, h: HalfOrder): string {
  const n = p.names;
  const words = Object.keys(p.ingredients.seasonings).filter(id => h.season.includes(id)).map(id => n.seasonings[id]);
  if (h.sauce === null) words.push(n.no_sauce);
  else if (h.sauce !== Object.keys(p.ingredients.sauces)[0]) words.push(n.sauces[h.sauce]);
  if (!h.cheese) words.push(n.no_cheese);
  if (h.crust) words.push(...Object.keys(crustOf(p)).map(id => n.crust![id]));
  const tops = [...Object.keys(p.ingredients.toppings).filter(id => Object.hasOwn(h.toppings, id)).map(id => n.toppings[id]),
    ...Object.keys(afterOf(p)).filter(id => Object.hasOwn(h.after ?? {}, id)).map(id => n.after![id])];
  words.push(!tops.length ? n.plain : tops.length === 1 ? tops[0] : `${tops.slice(0, -1).join(', ')} & ${tops.at(-1)}`);
  return words.join(' ');
}
/** 菜名（GEN-002）：按配料组合（酱、芝士、配料种类、调料）生成，份量和中途改主意不算；半边不同是“甲 / 乙”，按字母排（不分左右）。 */
export function pizzaName(p: PizzaRules, o: Pick<PizzaOrder, 'split' | 'halves'>): string {
  return o.split ? [halfName(p, o.halves.L), halfName(p, o.halves.R)].sort().join(' / ') : halfName(p, o.halves.L);
}

/**
 * 生成一单（方案 2.4–2.6）。不改 ps。seed 是这一单的随机种子；ps 是交单前的店铺记录（最近成绩、当天评论家数，SEN-C-753 起还有
 * 会的食谱和这一班出过的猜单）；level 是披萨等级（定段位、开了的料和食谱）。教学单之后先定类型（pickKind）：点名单、猜单、
 * 变体单照食谱做（recipeOrder）；明单先抽性格和特殊事件，再在段位区间里抽目标难度并按最近成绩修正，先放一样最近几级开的料，
 * 然后从开放的要素里随机加，加到目标难度为止。
 */
export function generateOrder(rules: ParcelRules, ps: PizzaState, level: number, now: number, seed: number, id: number): PizzaOrder {
  const p = rules.pizza!;
  const special = specialOf(rules, now, level);
  const firstSauce = Object.keys(p.ingredients.sauces)[0];
  const look = hash32(`${seed >>> 0}:look`);
  // 教学单（方案 2.6）：固定内容、随和，照常发奖。
  // SEN-C-483：本单炉况（按段位，用另一串随机数，不改订单内容的抽法）和耐心。
  const finish = (o: PizzaOrder): PizzaOrder => {
    o.oven = ovenFor(p, bandIndex(p, level), seed);
    o.patience_ms = patienceMs(p, o);
    return o;
  };
  if (ps.served < p.tutorial.length) {
    const t = p.tutorial[ps.served];
    const base = { split: t.split, halves: { L: cloneHalf(t.halves.L), R: cloneHalf(t.halves.R) }, slices: t.slices,
      personality: p.tutorial_personality, critic: false, vague: false };
    return finish({ id, at: now, look_seed: look, ...base, asked: false, name: pizzaName(p, base), special, difficulty: orderDifficulty(p, base) });
  }
  // SEN-C-781：hidden_level 级起评论家（每单 chance、每天 daily 位）先抽：点还没会的隐藏食谱（猜单，等级低的先点），都会了点名
  // 一道隐藏的；没有够等级的隐藏食谱就照旧点明单。之后的明单不再另抽评论家。
  let critic: boolean | undefined;
  if (level >= (p.critic.hidden_level ?? 99)) {
    const r = rng(hash32(`${seed >>> 0}:critic`));
    critic = bandIndex(p, level) >= bandRank(p, p.critic.band) && level >= p.critic.min_level
      && (ps.day.key === dayKey(rules, now) ? ps.day.critic : 0) < p.critic.daily && r() < p.critic.chance;
    const hidden = Object.keys(p.recipes).filter(x => p.recipes[x].hidden && p.recipes[x].level <= level);
    if (critic && hidden.length) {
      const unknown = hidden.filter(x => !knows(p, ps.recipes, x));
      const low = Math.min(...unknown.map(x => p.recipes[x].level));
      const pool = unknown.filter(x => p.recipes[x].level === low);
      const kind: KindPick = pool.length ? { kind: 'guess', recipe: pool[Math.floor(r() * pool.length)], retry: false }
        : { kind: 'named', recipes: [hidden[Math.floor(r() * hidden.length)]] };
      return finish(recipeOrder(rules, ps, level, now, seed, id, special, look, kind, true));
    }
  }
  let best: PizzaOrder | null = null;
  for (let attempt = 0; attempt < 8; attempt++) {
    const s = attempt ? hash32(`${seed >>> 0}:again:${attempt}`) : seed;
    const kind = critic ? { kind: 'plain' as const } : pickKind(rules, ps, level, rng(hash32(`${s >>> 0}:kind`)));
    const o = kind.kind === 'plain' ? buildOrder(rules, ps, level, now, s, id, special, firstSauce, look, critic)
      : recipeOrder(rules, ps, level, now, s, id, special, look, kind);
    best = o;
    if (orderSig(o) !== ps.sig) break;
  }
  return finish(best!);
}

/**
 * 顾客耐心（方案 6.1）：base_ms + 每种配料 per_topping_ms（两半和改主意加的合起来算种数，调料不算）+ 半边订单 split_ms，
 * 乘性格的 patience_mult（急性子 0.7），四舍五入到毫秒。
 */
export function patienceMs(p: PizzaRules, o: Pick<PizzaOrder, 'split' | 'halves' | 'twist' | 'personality' | 'kind'>): number {
  const kinds = new Set([...Object.keys(o.halves.L.toppings), ...Object.keys(o.halves.R.toppings), ...(o.twist ? [o.twist.topping] : [])]);
  const mystery = o.kind === 'guess' || o.kind === 'variant' ? p.patience.mystery_ms ?? 0 : 0;
  // SEN-C-781：每样烤后料 +after_ms（两半合起来算样数）。
  const after = new Set([...Object.keys(o.halves.L.after ?? {}), ...Object.keys(o.halves.R.after ?? {})]).size * (p.patience.after_ms ?? 0);
  const t = p.patience.base_ms + kinds.size * p.patience.per_topping_ms + (o.split ? p.patience.split_ms : 0) + mystery + after;
  return Math.round(t * (p.personalities[o.personality]?.patience_mult ?? 1));
}

/**
 * 本单炉况（方案 2.2 节，按段位 band）：火在哪一侧（整数度）、偏向强度、熟度满分宽度、目标时长；按段位的概率抽窜火
 * （flare_from_ms 起到目标时长前 1 秒之间，几次就把这段平分几份、每份里起一次，份够长时不重叠）和换边（2 秒起到目标前 2 秒，
 * 转 shift_deg 之间的整数度，方向随机）。seed 是订单的种子，派生出单独一串随机数。
 */
export function ovenFor(p: PizzaRules, band: number, seed: number): Oven {
  const ov = p.oven, b = ov.bands[p.bands[band][0]];
  const r = rng(hash32(`${seed >>> 0}:oven`));
  const oven: Oven = { side: Math.floor(r() * 360), strength: b.strength, width: b.width, ms: b.target_ms, flares: [] };
  const n = r() < b.flare_chance ? b.flares[0] + Math.floor(r() * (b.flares[1] - b.flares[0] + 1)) : 0;
  const from = ov.flare_from_ms, span = Math.max(0, b.target_ms - 1000 - from) / Math.max(1, n);
  for (let i = 0; i < n; i++) oven.flares.push([Math.round(from + span * i + r() * Math.max(0, span - ov.flare_ms)), ov.flare_ms]);
  if (r() < b.shift_chance) {
    const at = Math.round(2000 + r() * Math.max(0, b.target_ms - 4000));
    const deg = Math.round(b.shift_deg[0] + r() * (b.shift_deg[1] - b.shift_deg[0]));
    oven.shift = [at, r() < 0.5 ? deg : -deg];
  }
  return oven;
}

function buildOrder(rules: ParcelRules, ps: PizzaState, level: number, now: number, seed: number, id: number, special: string,
  firstSauce: string, look: number, forceCritic?: boolean): PizzaOrder {
  const p = rules.pizza!;
  const r = rng(seed);
  const band = bandIndex(p, level);
  const [, , lo, hi] = p.bands[band];
  const open = {
    sauces: openOf(p.ingredients.sauces, level),
    toppings: openOf(p.ingredients.toppings, level),
    seasonings: openOf(p.ingredients.seasonings, level),
    after: openOf(afterOf(p), level),
    crust: openOf(crustOf(p), level),
  };
  // 特殊事件一单最多一个：评论家、含糊、改主意按这个先后抽（SEN-C-781：hidden_level 级起评论家在 generateOrder 先抽好）。
  const today = dayKey(rules, now);
  const criticToday = ps.day.key === today ? ps.day.critic : 0;
  const critic = forceCritic ?? (band >= bandRank(p, p.critic.band) && level >= p.critic.min_level && criticToday < p.critic.daily
    && r() < p.critic.chance);
  const vague = !critic && r() < (p.vague.chance[p.bands[band][0]] ?? 0);
  const twisted = !critic && !vague && band >= bandRank(p, p.twist.band) && r() < p.twist.chance;
  // GEN-010：只有这一单抽中 bare_chance，才可能去掉酱或芝士。
  const bare = r() < p.bare_chance;
  // 评论家本身就是一种顾客，不叠性格（按 regular）。
  const personality = critic ? 'regular' : pickWeighted(r, Object.entries(p.personalities)
    .filter(([, x]) => x.band === undefined || band >= bandRank(p, x.band)).map(([k, x]) => [k, x.weight] as [string, number])) ?? 'regular';
  // 目标难度：区间里抽，连着做砸降、连着完美升（方案 2.5）。
  let target = lo + Math.floor(r() * (hi - lo + 1));
  const a = p.adjust;
  const recent = ps.recent.slice(-a.recent);
  if (recent.length >= a.recent && recent.reduce((x, y) => x + y, 0) / recent.length < a.below) target = Math.max(a.floor, target - a.minus);
  else if (ps.perfect_streak >= a.streak) target = Math.min(hi + 1, target + a.plus);
  const o: PizzaOrder = { id, at: now, look_seed: look, personality, critic, vague, asked: false, split: false,
    halves: { L: plainHalf(firstSauce), R: plainHalf(firstSauce) }, slices: 6, special, difficulty: 0, kind: 'plain' };
  const diff = () => orderDifficulty(p, o) + (twisted ? p.twist.difficulty : 0);
  // SEN-C-753（拍板 2）：明单先放一样最近 recent_levels 级开的料（不让开酱、开调料的那几级无故多打折），再随机补。
  const newest = [...open.sauces.slice(1), ...open.toppings, ...open.seasonings, ...open.after, ...open.crust]
    .filter(x => itemLevel(p, x) > level - p.skill.recent_levels);
  if (newest.length) {
    const x = newest[Math.floor(r() * newest.length)];
    for (const h of [o.halves.L, o.halves.R]) {
      if (Object.hasOwn(p.ingredients.sauces, x)) h.sauce = x;
      else if (Object.hasOwn(p.ingredients.toppings, x)) h.toppings[x] = 'normal';
      else if (Object.hasOwn(afterOf(p), x)) h.after = { ...h.after, [x]: 'normal' };
      else if (Object.hasOwn(crustOf(p), x)) h.crust = true;
      else h.season.push(x);
    }
  }
  /** SEN-C-781：有整张形状的料（正中、中间一堆、之字形、饼边）就不能改成半边不同。 */
  const wholeIn = (h: HalfOrder) => halfItems(p, h).some(x => wholeOnly(p, x));
  /** 这一步改哪半边：整张时两半一起改。 */
  const halvesFor = (): HalfOrder[] => o.split ? [r() < 0.5 ? o.halves.L : o.halves.R] : [o.halves.L, o.halves.R];
  const toppingWeight = (t: string) => (t === special ? p.special.weight_mult : 1);
  const tryMove = (m: Move): boolean => {
    switch (m) {
      case 'split':
        if (o.split || ps.served < p.split_min_served || wholeIn(o.halves.L)) return false;
        o.split = true;
        return true;
      case 'topping': {
        const hs = halvesFor();
        const free = open.toppings.filter(t => !Object.hasOwn(hs[0].toppings, t));
        if (Object.keys(hs[0].toppings).length >= 3 || !free.length) return false;
        const t = pickWeighted(r, free.map(x => [x, toppingWeight(x)] as [string, number]));
        if (!t) return false;
        for (const h of hs) h.toppings[t] = 'normal';
        return true;
      }
      case 'amount': {
        // 固定份量的料（培根条、罗勒叶……，SEN-C-781）不改份量；烤后料里按份量的（帕玛森、松露片）也改。
        const hs = halvesFor();
        const normal = [...Object.keys(hs[0].toppings).filter(t => hs[0].toppings[t] === 'normal'),
          ...Object.keys(hs[0].after ?? {}).filter(t => hs[0].after![t] === 'normal')].filter(t => !fixedCount(p, t));
        if (!normal.length) return false;
        const t = normal[Math.floor(r() * normal.length)], to: Amount = r() < 0.5 ? 'few' : 'lots';
        for (const h of hs) {
          if (Object.hasOwn(h.toppings, t)) h.toppings[t] = to;
          else h.after![t] = to;
        }
        return true;
      }
      case 'sauce': {
        const hs = halvesFor();
        if (hs[0].sauce !== firstSauce) return false;
        const choices: (string | null)[] = [...open.sauces.filter(s => s !== firstSauce), ...(bare && (band > 0 || o.split) ? [null] : [])];
        if (!choices.length) return false;
        const to = choices[Math.floor(r() * choices.length)];
        for (const h of hs) h.sauce = to;
        return true;
      }
      case 'cheese': {
        const hs = halvesFor();
        if (!bare || !hs[0].cheese || (!o.split && band === 0)) return false;
        for (const h of hs) h.cheese = false;
        return true;
      }
      case 'season': {
        const hs = halvesFor();
        const free = open.seasonings.filter(s => !hs[0].season.includes(s));
        if (!free.length) return false;
        const s = free[Math.floor(r() * free.length)];
        for (const h of hs) h.season.push(s);
        return true;
      }
      case 'slices':
        if (o.slices === 8 || band === 0) return false;
        o.slices = 8;
        return true;
      case 'after': {
        // SEN-C-781：一样烤后料（半边不同时不放整张形状的）；一半最多两样。
        const hs = halvesFor();
        const free = open.after.filter(x => !Object.hasOwn(hs[0].after ?? {}, x) && !(o.split && wholeOnly(p, x)));
        if (Object.keys(hs[0].after ?? {}).length >= 2 || !free.length) return false;
        const x = free[Math.floor(r() * free.length)];
        for (const h of hs) h.after = { ...h.after, [x]: 'normal' };
        return true;
      }
      case 'crust':
        // 芝士饼边一整圈：只在整张单上。
        if (o.split || !open.crust.length || o.halves.L.crust) return false;
        o.halves.L.crust = true;
        o.halves.R.crust = true;
        return true;
    }
  };
  // 加到目标难度：每次挑一种加了不超过目标 +1 的做法；都加不了就停。刚改成半边不同、两边还一样时接着加（只改一边）。
  const unfinished = () => diff() < target || (o.split && sameHalf(o.halves.L, o.halves.R));
  for (let guard = 0; guard < 40 && unfinished(); guard++) {
    const tried = new Set<Move>();
    let moved = false;
    while (!moved) {
      const m = pickWeighted(r, MOVES.filter(x => !tried.has(x)).map(x => [x, p.moves[x] ?? 0] as [Move, number]));
      if (!m) break;
      tried.add(m);
      const before = structuredClone(o);
      // 半边不同、两边还一样时，至少还要改一边（+1），先算上。
      if (tryMove(m) && diff() + (o.split && sameHalf(o.halves.L, o.halves.R) ? 1 : 0) <= target + 1) moved = true;
      else Object.assign(o, before);
    }
    if (!moved) break;
  }
  // 半边不同却两边一样：收回半边不同。
  if (o.split && sameHalf(o.halves.L, o.halves.R)) o.split = false;
  // 不太水（方案 2.5）：没有配料、整张、6 块的纯芝士披萨，只在新手段按 plain_chance 留着，别的加一种配料。
  const plain = !o.split && !halfItems(p, o.halves.L).filter(x => !o.halves.L.season.includes(x)).length && o.slices === 6;
  if (plain && !(band === 0 && r() < p.plain_chance)) {
    const t = pickWeighted(r, open.toppings.map(x => [x, toppingWeight(x)] as [string, number]))!;
    o.halves.L.toppings[t] = 'normal';
    o.halves.R.toppings[t] = 'normal';
  }
  // 不是 8 块时有时改成 4 块（不加难度）。
  if (o.slices === 6 && r() < p.four_slices) o.slices = 4;
  // 中途改主意（方案 2.3）：涂完酱后补一种少量配料到某半边。
  if (twisted) {
    const half: HalfKey = r() < 0.5 ? 'L' : 'R';
    // 拖线、固定份量的料（培根条）不在改主意里加（SEN-C-781）。
    const free = open.toppings.filter(t => !Object.hasOwn(o.halves[half].toppings, t) && !fixedCount(p, t) && !isLine(p, t));
    if (free.length) o.twist = { after: 'sauce', half, topping: free[Math.floor(r() * free.length)], amount: p.twist.amount };
  }
  o.difficulty = orderDifficulty(p, o);
  o.name = pizzaName(p, o);
  return o;
}

type KindPick =
  | { kind: 'plain' }
  | { kind: 'named'; recipes: string[] }
  | { kind: 'guess'; recipe: string; retry: boolean }
  | { kind: 'variant'; recipe: string; swap: { from: string; from_word: string; word: string; to: string } };

/**
 * 这一单的类型（SEN-C-745 拍板 10、12、13）：猜错后等着再点的那道，下一位一半概率、隔一位一定再点；其余按 orders.kinds 抽，
 * 猜单和变体单（mystery）这一班到了 mystery_per_shift 张就不再出。抽到 mystery：有还没解出的、等级够的食谱就是猜单（先点
 * 等级最低的），没有就 variant_chance 的概率出变体单，否则改抽明单或点名单。
 */
function pickKind(rules: ParcelRules, ps: PizzaState, level: number, r: () => number): KindPick {
  const p = rules.pizza!, mix = p.orders, sh = ps.shift;
  const mystery = sh?.mystery ?? 0, asked = sh?.asked ?? {}, retry = sh?.retry;
  // SEN-C-774：短班最多 short_shift.mystery_per_shift 张（方案最终版第 13 节“短班 1 张”）。
  const cap = sh?.short && p.short_shift ? p.short_shift.mystery_per_shift : mix.mystery_per_shift;
  const no = (sh?.results.length ?? 0) + 1;
  if (retry && mystery < cap && !knows(p, ps.recipes, retry.recipe) && (asked[retry.recipe] ?? 0) < 2) {
    const gap = no - retry.no;
    if (gap >= 2 || (gap === 1 && r() < 0.5)) return { kind: 'guess', recipe: retry.recipe, retry: true };
  }
  // SEN-C-781：隐藏食谱只有评论家点（generateOrder），普通顾客不点。
  const known = Object.keys(p.recipes).filter(id => knows(p, ps.recipes, id) && p.recipes[id].level <= level && !p.recipes[id].hidden);
  const named = (): KindPick => {
    // 新解出的 new_recipes 道权重 × new_weight（拍板 13）；8 级起一部分是两道各半。
    const fresh = known.filter(id => ps.recipes[id]?.at !== undefined).sort((a, b) => ps.recipes[b].at! - ps.recipes[a].at!)
      .slice(0, mix.new_recipes);
    const weigh = (ids: string[]) => ids.map(id => [id, fresh.includes(id) ? mix.new_weight : 1] as [string, number]);
    const first = pickWeighted(r, weigh(known))!;
    // 两道各半：有整张形状的料的食谱（布拉塔、芝士饼边……，SEN-C-781）不做半边。
    const halfable = (id: string) => !p.recipes[id].items.some(x => wholeOnly(p, x));
    const second = known.filter(id => id !== first && halfable(id));
    if (level >= mix.named_split_level && halfable(first) && second.length && r() < mix.named_split_chance)
      return { kind: 'named', recipes: [first, pickWeighted(r, weigh(second))!] };
    return { kind: 'named', recipes: [first] };
  };
  const can = mystery < cap;
  let roll = pickWeighted(r, [['plain', mix.kinds.plain], ['named', known.length ? mix.kinds.named : 0], ['mystery', can ? mix.kinds.mystery : 0]]);
  if (roll === 'mystery') {
    const open = Object.entries(p.recipes)
      .filter(([id, x]) => x.level <= level && !x.hidden && !knows(p, ps.recipes, id) && !(asked[id] ?? 0) && id !== retry?.recipe);
    if (open.length) {
      const low = Math.min(...open.map(([, x]) => x.level));
      const pool = open.filter(([, x]) => x.level === low);
      return { kind: 'guess', recipe: pool[Math.floor(r() * pool.length)][0], retry: false };
    }
    if (r() < mix.variant_chance) {
      const base = known.filter(id => p.recipes[id].items.length > 0);
      if (base.length) {
        const recipe = base[Math.floor(r() * base.length)];
        const swap = pickVariant(p, level, recipe, r);
        if (swap) return { kind: 'variant', recipe, swap };
      }
    }
    roll = pickWeighted(r, [['plain', mix.kinds.plain], ['named', known.length ? mix.kinds.named : 0]]);
  }
  return roll === 'named' ? named() : { kind: 'plain' };
}

/**
 * 点名单、猜单、变体单：照食谱做（份量一律普通），整张（两道各半的点名单是半边）；性格照常抽。评论家点明单，hidden_level 级起
 * 也点隐藏食谱（critic，SEN-C-781）。
 */
function recipeOrder(rules: ParcelRules, ps: PizzaState, level: number, now: number, seed: number, id: number, special: string,
  look: number, k: Exclude<KindPick, { kind: 'plain' }>, critic = false): PizzaOrder {
  const p = rules.pizza!;
  const r = rng(hash32(`${seed >>> 0}:recipe`));
  const band = bandIndex(p, level);
  const picked = pickWeighted(r, Object.entries(p.personalities)
    .filter(([, x]) => x.band === undefined || band >= bandRank(p, x.band)).map(([key, x]) => [key, x.weight] as [string, number])) ?? 'regular';
  // SEN-C-781：评论家点隐藏食谱时本身就是一种顾客，不叠性格（同明单）。
  const personality = critic ? 'regular' : picked;
  const ids = k.kind === 'named' ? k.recipes : [k.recipe];
  const halves = k.kind === 'variant' ? [recipeHalf(p, k.recipe, k.swap)] : ids.map(x => recipeHalf(p, x));
  const split = halves.length === 2;
  const slices = band > 0 && r() < p.orders.eight_slices ? 8 : r() < p.four_slices ? 4 : 6;
  const o: PizzaOrder = { id, at: now, look_seed: look, personality, critic, vague: false, asked: false, split,
    halves: { L: halves[0], R: cloneHalf(halves[split ? 1 : 0]) }, slices, special, difficulty: 0, kind: k.kind };
  if (split) o.recipes = [ids[0], ids[1]];
  else o.recipe = ids[0];
  if (k.kind === 'guess') {
    if (k.retry) o.retry = true;
    // 同一道第 3 次被点起，每次多直接说出一样料名（拍板 9）。
    const times = (ps.recipes[k.recipe]?.asked ?? 0) + 1;
    if (times >= 3) o.told = p.recipes[k.recipe].items.slice(0, times - 2);
    const more = moreClue(p, level, k.recipe);
    if (more) o.more = more;
  }
  if (k.kind === 'variant') o.swap = { from: k.swap.from, from_word: k.swap.from_word, word: k.swap.word };
  o.difficulty = orderDifficulty(p, o);
  o.name = ids.map(x => p.recipes[x].name).sort().join(' / ');
  return o;
}

/** 这一单的内容等级（衰减用）：明单是最高的食材等级（芝士算 1 级），点名单、猜单、变体单是食谱等级（两道各半取高的）。 */
export function contentLevel(p: PizzaRules, o: PizzaOrder): number {
  if (o.kind && o.kind !== 'plain') return Math.max(...(o.recipes ?? [o.recipe!]).map(x => p.recipes[x]?.level ?? 1));
  let lv = 1;
  for (const h of [o.halves.L, o.halves.R])
    for (const x of [...(h.sauce ? [h.sauce] : []), ...halfItems(p, h)]) lv = Math.max(lv, Math.min(99, itemLevel(p, x)));
  if (o.twist) lv = Math.max(lv, itemLevel(p, o.twist.topping));
  return lv;
}

// ───────────────────────────── 判分 ─────────────────────────────

/** 第 i 格在左半（扇区 3–8）。 */
export const leftCell = (i: number): boolean => { const s = i % 12; return s >= 3 && s <= 8; };
/** 这一颗算在哪几个半边。 */
const halvesAt = (x: number): HalfKey[] => (Math.abs(x) < EDGE_X ? ['L', 'R'] : x < 0 ? ['L'] : ['R']);
const clamp01 = (v: number): number => (v < 0 ? 0 : v > 1 ? 1 : v);
/** lo 以下 0、hi 以上 1、中间线性。 */
const ramp = (v: number, lo: number, hi: number): number => clamp01((v - lo) / (hi - lo));

/** 这半边要的东西（订单 + 改主意）。 */
function wanted(o: PizzaOrder, half: HalfKey): HalfOrder {
  const h = cloneHalf(o.halves[half]);
  if (o.twist && o.twist.half === half) h.toppings[o.twist.topping] = o.twist.amount;
  return h;
}

/** 放了 n 颗、要 [lo, hi] 颗：区间里 1，每差一颗扣 0.25。 */
const countScore = (n: number, [lo, hi]: [number, number]): number => Math.max(0, 1 - 0.25 * (n < lo ? lo - n : n > hi ? n - hi : 0));
/** 改版前的单（带 bake）：调料照旧，放了就算对。 */
const legacy = (o: PizzaOrder): boolean => o.bake !== undefined;

/**
 * 配料和调料一项（方案 1.4）：每半边要的各种平均分减不要的扣分，两半平均。每一颗都按实际放下的算（T-01、GEN-009）：
 * 配料按订单份量、调料按 season_amount 的颗数区间计分，不封顶也不截掉。SEN-C-781：烤后料、拖线的料、芝士饼边也在这一项。
 */
export function toppingScore(p: PizzaRules, o: PizzaOrder, pz: Pick<PizzaSubmission, 'toppings' | 'season' | 'after' | 'lines'>): number {
  return toppingCheck(p, o, pz).score;
}
type Laid = Pick<PizzaSubmission, 'toppings' | 'season' | 'after' | 'lines'>;
/** 交上来的料带了芝士上下（第 4 个数，或拖线的 under）：老客户端不交就不判上下。 */
const layered = (pz: Laid): boolean => [...pz.toppings, ...pz.season].some(a => a.length >= 4) || (pz.lines ?? []).some(l => l.under !== undefined);
/** 这张披萨上有的料（点的、抹的、拖线的）。 */
const presentOf = (pz: Laid): Set<string> =>
  new Set([...pz.toppings, ...pz.season, ...(pz.after ?? [])].map(a => a[0]).concat((pz.lines ?? []).map(l => l.id)));
/** 猜单、变体单交上来的料种类对不对（两半合起来）；别的单 undefined。 */
export function mysteryCheck(p: PizzaRules, o: PizzaOrder, pz: Laid): ReturnType<typeof judgeKinds> | undefined {
  if ((o.kind !== 'guess' && o.kind !== 'variant') || !o.recipe || !p.recipes[o.recipe]) return undefined;
  return judgeKinds(p, 99, o.recipe, presentOf(pz), o.kind === 'variant' ? o.swap : undefined);
}
/** 一样料没摆对、错在哪（SEN-C-745 拍板 21：位置、芝士上下、数量），给结果卡。 */
export type Wrong = [string, 'where' | 'layer' | 'count'];
/**
 * 配料一项的分，和有没有明显错误（SEN-Q-810）：某半边要的一种一颗没放，或放了 2 颗及以上没要的同一种。
 * SEN-C-753：每样要的料的分 = 颗数分 × (1 − weight × (1 − 摆法分))（拍板 18，摆法不算明显错误）；wrong 列出没摆对的料。
 * 猜单、变体单的种类不对时按“少放了一样”判（拍板 11）：要的没放那样 0 分，多放的不另扣（只多放时补一个 0 分），算明显错误；
 * 变体单换成的那一样按实际放的算（带那个词的同一步料都对）。
 * SEN-C-781：烤后料和配料一样按份量（固定份量的按 placement.by 的 count：每块一片的是那一半的块数）；拖线的料一笔算一份，
 * 按中点算在哪一半；整张形状的料（正中、中间一堆、之字形、饼边）整张判一次，两半各记这个分。
 */
export function toppingCheck(p: PizzaRules, o: PizzaOrder, pz: Laid): { score: number; mistake: boolean; wrong: Wrong[] } {
  let total = 0, mistake = false;
  const guess = mysteryCheck(p, o, pz);
  const wrong = new Map<string, Wrong[1]>();
  const lay = layered(pz);
  const points = [...pz.toppings, ...pz.season, ...(pz.after ?? [])];
  const lines = pz.lines ?? [];
  const crust = Object.keys(crustOf(p));
  /** 一样料放在 half（null 整张）里的点和笔。 */
  const marks = (id: string, half: HalfKey | null) => ({
    pts: points.filter(a => a[0] === id && (half === null || halvesAt(a[1]).includes(half))),
    lines: lines.filter(l => l.id === id && (half === null || halvesAt(strokeMid(l)[0]).includes(half))),
  });
  /** 一样料的分：颗数（笔数）× 摆法；记下摆错的。 */
  const judge = (id: string, half: HalfKey | null, range: [number, number], legacyOne: boolean): number => {
    const m = marks(id, half);
    const n = m.pts.length + m.lines.length;
    const c = legacyOne ? (n >= 1 ? 1 : 0) : countScore(n, range);
    const pl = isLine(p, id) ? strokePlacement(p, id, m.lines, lay) : placementOf(p, id, half, m.pts, lay, o.slices);
    if (n > 0 && c < 1) wrong.set(id, 'count');
    else if (pl.where) wrong.set(id, wrong.get(id) ?? 'where');
    else if (pl.layer) wrong.set(id, wrong.get(id) ?? 'layer');
    return c * (1 - p.placement.weight * (1 - pl.score));
  };
  /** 要多少：固定份量的按 count（每块一片的是这一半的块数，整张是全部块数），别的按订单份量。 */
  const rangeOf = (id: string, amount: Amount, half: HalfKey | null): [number, number] => {
    const c = p.placement.by[id]?.count;
    if (c === 'slices') { const k = half === null ? o.slices : o.slices / 2; return [k, k]; }
    return c ?? p.amounts[amount];
  };
  const whole = new Map<string, { score: number; missing: boolean }>();
  for (const half of ['L', 'R'] as HalfKey[]) {
    const want = wanted(o, half);
    if (guess?.to && o.swap) {
      const items = p.recipes[o.recipe!].items;
      for (const x of Object.keys(want.toppings)) if (!items.includes(x)) delete want.toppings[x];
      for (const x of Object.keys(want.after ?? {})) if (!items.includes(x)) delete want.after![x];
      want.season = want.season.filter(x => items.includes(x) && x !== o.swap!.from);
      if (Object.hasOwn(p.ingredients.toppings, guess.to)) want.toppings[guess.to] = 'normal';
      else if (Object.hasOwn(afterOf(p), guess.to)) want.after = { ...want.after, [guess.to]: 'normal' };
      else want.season.push(guess.to);
    }
    const asks: [string, Amount, boolean][] = [...Object.entries(want.toppings).map(([id, a]) => [id, a, false] as [string, Amount, boolean]),
      ...want.season.map(id => [id, p.season_amount, legacy(o)] as [string, Amount, boolean]),
      ...Object.entries(want.after ?? {}).map(([id, a]) => [id, a, false] as [string, Amount, boolean]),
      ...(want.crust ? crust.map(id => [id, 'normal', false] as [string, Amount, boolean]) : [])];
    const scores: number[] = [];
    let missing = false;
    for (const [id, amount, legacyOne] of asks) {
      if (wholeOnly(p, id)) {
        if (!whole.has(id)) {
          const m = marks(id, null);
          whole.set(id, { score: judge(id, null, rangeOf(id, amount, null), legacyOne), missing: !m.pts.length && !m.lines.length });
        }
        scores.push(whole.get(id)!.score);
        if (whole.get(id)!.missing) missing = true;
        continue;
      }
      const m = marks(id, half);
      if (!m.pts.length && !m.lines.length) missing = true;
      scores.push(judge(id, half, rangeOf(id, amount, half), legacyOne));
    }
    if (missing) mistake = true;
    const counts = new Map<string, number>();
    for (const a of points) if (halvesAt(a[1]).includes(half)) counts.set(a[0], (counts.get(a[0]) ?? 0) + 1);
    for (const l of lines) if (halvesAt(strokeMid(l)[0]).includes(half)) counts.set(l.id, (counts.get(l.id) ?? 0) + 1);
    let penalty = 0;
    const extras = [...counts].filter(([id]) => !asks.some(([x]) => x === id));
    if (guess && !guess.exact) {
      mistake = true;
      if (!missing && extras.length) scores.push(0);
    } else
      for (const [, n] of extras) {
        penalty += n >= 2 ? 0.5 : 0.25;
        if (n >= 2) mistake = true;
      }
    const base = scores.length ? scores.reduce((a, b) => a + b, 0) / scores.length : 1;
    total += clamp01(base - penalty);
  }
  return { score: total / 2, mistake, wrong: [...wrong] };
}

/** 覆盖一项（芝士）：value 是要的格值，null 是不要；grid 里别的非 0 值是错的。 */
function coverHalf(grid: number[], half: HalfKey, value: number | null): number {
  let mine = 0, other = 0;
  grid.forEach((v, i) => {
    if (leftCell(i) !== (half === 'L') || v === 0) return;
    if (value !== null && v === value) mine++;
    else other++;
  });
  if (value === null) return 1 - ramp((mine + other) / HALF_CELLS, 0.1, 0.4);
  if (other / HALF_CELLS >= 0.2) return 0;
  const c = mine / HALF_CELLS;
  return c >= 0.8 ? 1 : c < 0.4 ? 0 : (c - 0.4) / 0.4;
}
/**
 * 判分的面团面（SEN-C-505 V-1790）：半径 FACE 以内。面团图浅色的面到半径约 0.95，外面一圈是面团边，客户端交的
 * sauce_share 只数面上的取样点（pizza_work.gd 的 FACE）。
 */
export const FACE = 0.95;
/** 三圈（等宽，外圈只算到 FACE）各自的面积，第 i 格是它那圈的 1/12。 */
const RING_AREA = [1 / 9, 3 / 9, FACE * FACE - 4 / 9];
export const cellArea = (i: number): number => RING_AREA[Math.floor(i / 12)] / 12;
/** 每种酱各占每格多少：交了 sauce_share 用它（够 FULL_SHARE 算 1），没交按格值算整格。 */
export function sauceShares(p: PizzaRules, pz: Pick<PizzaSubmission, 'sauce' | 'sauce_share'>): number[][] {
  return Object.keys(p.ingredients.sauces).map((_, k) => {
    const row = pz.sauce_share?.[k];
    return row ? row.map(s => (s >= FULL_SHARE ? 1 : s)) : pz.sauce.map(v => (v === k + 1 ? 1 : 0));
  });
}
/**
 * 酱一项（SEN-C-505，所有者拍板 SEN-Q-812 选 area_weighted）：每半边按面团面上实际涂到的面积算，每格按自身面积加权。
 * 要这种酱：错的酱占半边 ≥ 0.2 得 0，否则得分就是要的酱占半边的面积；不要酱：涂到的面积 ≤ 0.1 得 1，≥ 0.4 得 0，中间线性。
 */
function sauceHalf(shares: number[][], half: HalfKey, value: number | null): number {
  let mine = 0, other = 0, all = 0;
  for (let i = 0; i < GRID_CELLS; i++) if (leftCell(i) === (half === 'L')) all += cellArea(i);
  shares.forEach((cells, k) => cells.forEach((s, i) => {
    if (leftCell(i) !== (half === 'L')) return;
    if (k + 1 === value) mine += s * cellArea(i);
    else other += s * cellArea(i);
  }));
  if (value === null) return 1 - ramp(other / all, 0.1, 0.4);
  if (other / all >= 0.2) return 0;
  return clamp01(mine / all);
}
export function sauceScore(p: PizzaRules, o: PizzaOrder, pz: Pick<PizzaSubmission, 'sauce' | 'sauce_share'>): number {
  const codes = Object.keys(p.ingredients.sauces);
  const code = (s: string | null) => (s === null ? null : codes.indexOf(s) + 1);
  const shares = sauceShares(p, pz);
  return (sauceHalf(shares, 'L', code(o.halves.L.sauce)) + sauceHalf(shares, 'R', code(o.halves.R.sauce))) / 2;
}
export function cheeseScore(o: PizzaOrder, grid: number[]): number {
  return (coverHalf(grid, 'L', o.halves.L.cheese ? 1 : null) + coverHalf(grid, 'R', o.halves.R.cheese ? 1 : null)) / 2;
}
/** 按次数烤（SEN-C-483 之前生成的单）：订单不再要求次数，烤 bake_right 次满分（改版前的单按它的 bake）；差 1 次 0.4，差更多 0。 */
export function bakeScore(p: PizzaRules, o: PizzaOrder, bakes: number): number {
  const d = Math.abs(bakes - (o.bake ?? p.bake_right));
  return d === 0 ? 1 : d === 1 ? 0.4 : 0;
}

/** 砖炉转饼的模型算出来的一次烤（SEN-C-483）：各扇区熟度、平均熟度、饼边差异、熟度和均匀两项（0–1）、火候折成的分。 */
export interface BakeResult { sectors: number[]; mean: number; spread: number; done: number; even: number; points: number; score: number }

/**
 * 砖炉转饼（方案 2.1–2.3）：把饼分成 sectors 个扇区（第 k 个在饼面 360k/sectors 度），从进炉起每 step_ms 一步（最后一步不满），
 * 取这一步中点的饼转角 φ（转动记录前面补 [0, 0]，点之间线性，最后一点之后不动）、火的方向 α（side，换边之后加 shift）。
 * 扇区离火的夹角余弦 c = max(0, cos(360k/sectors + φ − α))，这一步熟度加 R × (1 + strength × c) × 步长，窜火时再乘
 * (1 + (flare_mult − 1) × c)（正对火的那一边翻倍、背对的不变）。R 让不转时平均熟度在 ms 毫秒到 OVEN_TARGET。
 * 熟度分：平均熟度偏离目标不超过 width 满分，到 zero_off 为 0，中间线性；均匀分：饼边差异 (最熟 − 最生) / 平均熟度
 * 不超过 even_full 满分、到 even_zero 为 0。两项按 done_points、even_points 相加四舍五入，score 是占满分的比例。
 * 客户端 pizza_shop.gd 的 Bake 用同一套算法画火候条和饼边颜色。
 */
export function bakeModel(ov: OvenRules, oven: Oven, turns: [number, number][], dur: number): BakeResult {
  const n = ov.sectors, rate = OVEN_TARGET / (oven.ms * (1 + oven.strength / Math.PI));
  const d = new Array<number>(n).fill(0);
  const pts: [number, number][] = [[0, 0], ...turns];
  let at = 0;
  const angle = (t: number): number => {
    while (at + 1 < pts.length && pts[at + 1][0] <= t) at++;
    if (at + 1 >= pts.length) return pts[at][1];
    const [t0, a0] = pts[at], [t1, a1] = pts[at + 1];
    return t1 > t0 ? a0 + ((a1 - a0) * (t - t0)) / (t1 - t0) : a1;
  };
  for (let t0 = 0; t0 < dur; t0 += ov.step_ms) {
    const dt = Math.min(ov.step_ms, dur - t0), tm = t0 + dt / 2;
    const phi = angle(tm);
    const side = oven.side + (oven.shift && tm >= oven.shift[0] ? oven.shift[1] : 0);
    const flare = oven.flares.some(([s, len]) => tm >= s && tm < s + len);
    for (let k = 0; k < n; k++) {
      const c = Math.max(0, Math.cos(((360 * k) / n + phi - side) * Math.PI / 180));
      d[k] += rate * (1 + oven.strength * c) * (flare ? 1 + (ov.flare_mult - 1) * c : 1) * dt;
    }
  }
  const mean = d.reduce((x, y) => x + y, 0) / n;
  const spread = mean > 0 ? (Math.max(...d) - Math.min(...d)) / mean : 1;
  const off = Math.abs(mean - OVEN_TARGET) / OVEN_TARGET;
  const done = off <= oven.width ? 1 : clamp01(1 - (off - oven.width) / (ov.zero_off - oven.width));
  const even = 1 - ramp(spread, ov.even_full, ov.even_zero);
  const points = Math.round(ov.done_points * done + ov.even_points * even);
  return { sectors: d, mean, spread, done, even, points, score: points / (ov.done_points + ov.even_points) };
}

/** 烤一项（0–1）：带炉况的单按砖炉转饼重算；SEN-C-483 之前生成的单按烤的次数（交 bake 时算烤了一次）。 */
export function bakePart(p: PizzaRules, o: PizzaOrder, pz: Pick<PizzaSubmission, 'bakes' | 'bake'>): number {
  return bakeCheck(p, o, pz).score;
}
/** 烤一项的分和烤焦没有（SEN-Q-810：砖炉单平均熟度超过 OVEN_TARGET × BURNT_OVER；按次数烤的旧单不算烤焦）。 */
export function bakeCheck(p: PizzaRules, o: PizzaOrder, pz: Pick<PizzaSubmission, 'bakes' | 'bake'>): { score: number; burnt: boolean } {
  if (o.oven && pz.bake) {
    const r = bakeModel(p.oven, o.oven, pz.bake.turns, pz.bake.out_ms - pz.bake.in_ms);
    return { score: r.score, burnt: r.mean > OVEN_TARGET * BURNT_OVER };
  }
  return { score: bakeScore(p, o, pz.bake ? 1 : pz.bakes.length), burnt: false };
}

/** 0–180° 上的距离（直线方向）。 */
const lineDist = (a: number, b: number): number => { const d = Math.abs(a - b) % 180; return Math.min(d, 180 - d); };
/** 0–180° 上 a − b，取 (−90, 90]。 */
const lineDelta = (a: number, b: number): number => { let d = ((a - b) % 180 + 180) % 180; if (d > 90) d -= 180; return d; };
/** 相差 SAME_CUT_DEG 以内的算同一刀，返回每刀一个角度（0–180），从小到大。 */
export function distinctCuts(cuts: number[]): number[] {
  const out: number[] = [];
  for (const c of [...cuts].map(x => ((x % 180) + 180) % 180).sort((a, b) => a - b))
    if (!out.some(x => lineDist(x, c) <= SAME_CUT_DEG)) out.push(c);
  return out;
}
/** 每刀离理想位置最远偏了多少度：半边不同时理想位置含分界线 90°，整张时取最贴合的转角。 */
export function cutDeviation(lines: number[], split: boolean): number {
  const k = lines.length, step = 180 / k;
  let best = Infinity;
  for (let s = 0; s < k; s++) {
    if (split) {
      const ideal = Array.from({ length: k }, (_, j) => (90 + j * step) % 180).sort((a, b) => a - b);
      best = Math.min(best, Math.max(...lines.map((l, j) => lineDist(l, ideal[(j + s) % k]))));
    } else {
      const d = lines.map((l, j) => lineDelta(l, ((j + s) % k) * step));
      best = Math.min(best, (Math.max(...d) - Math.min(...d)) / 2);
    }
  }
  return best;
}
export function sliceScore(o: PizzaOrder, cuts: number[]): number {
  const lines = distinctCuts(cuts), slices = lines.length * 2;
  if (slices === o.slices) return 0.6 + 0.4 * (1 - ramp(cutDeviation(lines, o.split), 6, 20));
  return Math.abs(slices - o.slices) === 2 ? 0.2 : 0;
}
export function boxScore(cuts: number[], box: { slices: number; sealed: boolean }): number {
  return box.sealed && box.slices === distinctCuts(cuts).length * 2 ? 1 : 0;
}

/** 半边订单两边对调（GEN-011：不指定左右）：要的东西和改主意的那一边一起换。 */
export function mirrored(o: PizzaOrder): PizzaOrder {
  return { ...o, halves: { L: o.halves.R, R: o.halves.L }, ...(o.twist ? { twist: { ...o.twist, half: o.twist.half === 'L' ? 'R' : 'L' } } : {}) };
}

/**
 * 各项得分和总分（已开放项加权折成 100 分，四舍五入；用时只影响小费，不扣分，SEN-Q-763、SEN-Q-768）。半边订单不分左右：按原样和两边对调各判一次，
 * 取总分高的那种对应（各项都按同一种对应，不能两边各对一半）。整张订单中途改主意加在“一半”上（SEN-C-480：对白不说左右）也一样。
 */
export interface Scored { score: number; parts: PizzaParts; mistake?: PizzaMistake; wrong: Wrong[] }
export function scorePizza(p: PizzaRules, o: PizzaOrder, pz: PizzaSubmission): Scored {
  const a = scoreAs(p, o, pz);
  if (!o.split && !o.twist) return a;
  const b = scoreAs(p, mirrored(o), pz);
  return b.exact > a.exact ? b : a;
}

function scoreAs(p: PizzaRules, o: PizzaOrder, pz: PizzaSubmission): Scored & { exact: number } {
  const parts: PizzaParts = {};
  let burnt = false, wrongToppings = false, wrong: Wrong[] = [];
  for (const step of p.steps)
    switch (step) {
      case 'toppings': { const t = toppingCheck(p, o, pz); parts.toppings = t.score; wrongToppings = t.mistake; wrong = t.wrong; break; }
      case 'sauce': parts.sauce = sauceScore(p, o, pz); break;
      case 'cheese': parts.cheese = cheeseScore(o, pz.cheese); break;
      case 'bake': { const b = bakeCheck(p, o, pz); parts.bake = b.score; burnt = b.burnt; break; }
      case 'slices': parts.slices = sliceScore(o, pz.cuts ?? []); break;
      case 'box': parts.box = boxScore(pz.cuts ?? [], pz.box ?? { slices: -1, sealed: false }); break;
    }
  let sum = 0, weight = 0;
  for (const step of p.steps) { sum += p.weights[step] * parts[step]!; weight += p.weights[step]; }
  for (const k of Object.keys(parts) as PizzaStep[]) parts[k] = Math.round(parts[k]! * 1000) / 1000;
  const mistake: PizzaMistake | undefined = burnt ? 'burnt' : wrongToppings ? 'toppings' : undefined;
  return { score: Math.round((sum / weight) * 100), parts, exact: sum / weight, wrong, ...(mistake ? { mistake } : {}) };
}

/** 这位顾客的档位门槛（性格、评论家加减，完美最高 perfect_cap，最后一档 0）。 */
export function tierLines(p: PizzaRules, o: PizzaOrder): number[] {
  const shift = (p.personalities[o.personality]?.shift ?? 0) + (o.critic ? p.critic.shift : 0);
  return p.tiers.map(([, line], i) => (i === p.tiers.length - 1 ? 0 : i === 0 ? Math.min(p.perfect_cap, line + shift) : Math.max(1, line + shift)));
}
/**
 * 按分数线定档；开了切块、块数又不对时，最高只到 wrong_slices_tier（SEN-Q-741）；有明显错误时最高只到 mistake_tier（SEN-Q-810）。
 * 封顶只压高不抬低。
 */
export function tierOf(p: PizzaRules, o: PizzaOrder, score: number, cuts?: number[], mistake?: PizzaMistake): number {
  let tier = tierLines(p, o).findIndex(line => score >= line);
  if (p.wrong_slices_tier !== undefined && p.steps.includes('slices') && distinctCuts(cuts ?? []).length * 2 !== o.slices)
    tier = Math.max(tier, TIER_NAMES.indexOf(p.wrong_slices_tier));
  if (p.mistake_tier !== undefined && mistake) tier = Math.max(tier, TIER_NAMES.indexOf(p.mistake_tier));
  return tier;
}

/** 基准金币 × 性格倍率 × 含糊倍率，四舍五入，加招牌加成（不含小费）。tier 是 tiers 的序号（0 完美）。 */
export function orderCoins(p: PizzaRules, o: PizzaOrder, tier: number, mysteryRight = false): number {
  const x = p.personalities[o.personality];
  const greatUp = tier <= 1;
  let mult = x?.mult ?? 1;
  if (greatUp && x?.mult_great_up !== undefined) mult *= x.mult_great_up;
  if (o.critic) mult *= p.critic.mult;
  // 含糊说法（方案 2.3）：没点 What? 就做对（满意及以上）×1.2。
  if (o.vague && !o.asked && greatUp) mult *= p.vague.mult;
  // SEN-C-753：点名单按食谱等级加价（1 + named_step × (等级 − 1)）；猜单、变体单做对、没点 What? 再 × mystery_mult。
  if (o.kind === 'named') mult *= 1 + p.orders.named_step * (contentLevel(p, o) - 1);
  if (mysteryRight && !o.asked && greatUp) mult *= p.orders.mystery_mult;
  const hasSpecial = [o.halves.L, o.halves.R].some(h => Object.hasOwn(h.toppings, o.special)) || o.twist?.topping === o.special;
  return Math.round(p.tiers[tier][2] * mult) + (greatUp && hasSpecial ? p.special.bonus : 0);
}

// ───────────────────────────── 命令 ─────────────────────────────

const isPoint = (v: unknown): v is Piece =>
  Array.isArray(v) && (v.length === 3 || (v.length === 4 && (v[3] === 0 || v[3] === 1))) && typeof v[0] === 'string' && v[0].length <= 64
  && real(v[1], -1e6, 1e6) && real(v[2], -1e6, 1e6);
const piece = (x: Piece): Piece => (x.length === 4 ? [x[0], x[1], x[2], x[3]] : [x[0], x[1], x[2]]);
const isMs = (v: unknown): v is number => count(v, 0, MAX_MS);

/** 成品描述的形状检查；形状不对返回 null（400 SCHEMA）。内容对不对在 inputRefusal（422 PIZZA_INPUT）。 */
export function parsePizzaSubmission(v: unknown): PizzaSubmission | null {
  if (!isMap(v)) return null;
  const grid = (g: unknown): g is number[] => Array.isArray(g) && g.length <= SHAPE_CELLS && g.every(x => real(x, -1e6, 1e6));
  const points = (g: unknown): g is Piece[] => Array.isArray(g) && g.length <= SHAPE_ITEMS && g.every(isPoint);
  if (!grid(v.sauce) || !grid(v.cheese) || !points(v.toppings) || (v.season !== undefined && !points(v.season))
    || (v.after !== undefined && !points(v.after))) return null;
  // SEN-C-781：拖线一笔 {id, pts: [[x, y], …], under?}。
  const isStroke = (l: unknown): l is Stroke => isMap(l) && typeof l.id === 'string' && l.id.length <= 64 && Array.isArray(l.pts)
    && l.pts.length >= 2 && l.pts.length <= SHAPE_LINE_PTS && l.pts.every(q => Array.isArray(q) && q.length === 2 && real(q[0], -1e6, 1e6)
      && real(q[1], -1e6, 1e6)) && (l.under === undefined || l.under === 0 || l.under === 1);
  if (v.lines !== undefined && !(Array.isArray(v.lines) && v.lines.length <= SHAPE_LINES && v.lines.every(isStroke))) return null;
  if (v.sauce_share !== undefined && !(Array.isArray(v.sauce_share) && v.sauce_share.length <= 16 && v.sauce_share.every(grid))) return null;
  if (v.bakes !== undefined && !(Array.isArray(v.bakes) && v.bakes.length <= 16
    && v.bakes.every(b => Array.isArray(b) && b.length === 2 && isMs(b[0]) && isMs(b[1])))) return null;
  const bake = v.bake;
  if (bake !== undefined && !(isMap(bake) && isMs(bake.in_ms) && isMs(bake.out_ms) && Array.isArray(bake.turns)
    && bake.turns.length <= SHAPE_TURNS && bake.turns.every(x => Array.isArray(x) && x.length === 2 && real(x[0], -MAX_MS, MAX_MS)
      && real(x[1], -1e6, 1e6)))) return null;
  if (v.cuts !== undefined && !(Array.isArray(v.cuts) && v.cuts.length <= 32 && v.cuts.every(x => real(x, -1e6, 1e6)))) return null;
  if (v.box !== undefined && !(isMap(v.box) && count(v.box.slices, -999, 999) && typeof v.box.sealed === 'boolean')) return null;
  const t = v.t;
  if (!isMap(t) || !isMs(t.topped) || !isMs(t.served) || (t.sliced !== undefined && !isMs(t.sliced)) || (t.boxed !== undefined && !isMs(t.boxed)))
    return null;
  return {
    sauce: [...v.sauce], ...(v.sauce_share !== undefined ? { sauce_share: (v.sauce_share as number[][]).map(g => [...g]) } : {}),
    cheese: [...v.cheese], toppings: v.toppings.map(piece),
    season: ((v.season as Piece[] | undefined) ?? []).map(piece),
    ...(v.after !== undefined ? { after: (v.after as Piece[]).map(piece) } : {}),
    ...(v.lines !== undefined ? { lines: (v.lines as Stroke[]).map(l => ({ id: l.id, pts: l.pts.map(q => [q[0], q[1]] as [number, number]),
      ...(l.under !== undefined ? { under: l.under } : {}) })) } : {}),
    bakes: ((v.bakes as [number, number][] | undefined) ?? []).map(b => [b[0], b[1]]),
    ...(isMap(bake) ? { bake: { in_ms: bake.in_ms as number, out_ms: bake.out_ms as number,
      turns: (bake.turns as [number, number][]).map(x => [x[0], x[1]] as [number, number]) } } : {}),
    ...(v.cuts !== undefined ? { cuts: [...(v.cuts as number[])] } : {}),
    ...(v.box !== undefined ? { box: { slices: (v.box as { slices: number }).slices, sealed: (v.box as { sealed: boolean }).sealed } } : {}),
    t: { topped: t.topped, served: t.served, ...(t.sliced !== undefined ? { sliced: t.sliced } : {}), ...(t.boxed !== undefined ? { boxed: t.boxed } : {}) },
  };
}

/** 请求体里披萨店命令的形状检查；不是披萨店命令返回 undefined，形状不对返回 null。 */
export function parsePizzaCommand(c: Record<string, unknown>): PizzaCommand | null | undefined {
  switch (c.type) {
    case 'pizza_open':
      if (c.short === undefined) return { type: 'pizza_open' };
      return typeof c.short === 'boolean' ? { type: 'pizza_open', short: c.short } : null;
    case 'pizza_close':
      return count(c.shift_id, 1, MAX_MS) ? { type: 'pizza_close', shift_id: c.shift_id } : null;
    case 'pizza_ask': case 'pizza_drop':
      return count(c.order_id, 1, MAX_MS) ? { type: c.type, order_id: c.order_id } : null;
    case 'pizza_talk':
      if (!count(c.order_id, 1, MAX_MS) || !count(c.at_ms, 0, MAX_MS)) return null;
      if (c.first_ms === undefined) return { type: 'pizza_talk', order_id: c.order_id, at_ms: c.at_ms };
      return count(c.first_ms, 0, MAX_MS) ? { type: 'pizza_talk', order_id: c.order_id, at_ms: c.at_ms, first_ms: c.first_ms } : null;
    case 'pizza_serve': {
      if (!count(c.order_id, 1, MAX_MS)) return null;
      const pizza = parsePizzaSubmission(c.pizza);
      return pizza ? { type: 'pizza_serve', order_id: c.order_id, pizza } : null;
    }
    default:
      return undefined;
  }
}

/**
 * 成品描述的内容检查（方案 4.4 的 PIZZA_INPUT reason）；能收返回 null。elapsed 是服务端时钟的“现在 − 顾客到柜台”。
 */
export function inputRefusal(p: PizzaRules, level: number, pz: PizzaSubmission, elapsed: number, o?: PizzaOrder): string | null {
  const sauces = Object.keys(p.ingredients.sauces).length;
  if (pz.sauce.length !== GRID_CELLS || pz.cheese.length !== GRID_CELLS || !pz.sauce.every(v => count(v, 0, sauces))
    || !pz.cheese.every(v => count(v, 0, 1))) return 'bad_grid';
  if (pz.sauce_share && (pz.sauce_share.length !== sauces || !pz.sauce_share.every(g => g.length === GRID_CELLS && g.every(s => real(s, 0, 1)))
    || !pz.sauce_share.reduce((sum, g) => sum.map((s, i) => s + g[i]), Array<number>(GRID_CELLS).fill(0)).every(s => s <= 1.001))) return 'bad_grid';
  // 只收这一级开了的料（R44：农场的东西进不了披萨店，料格只有已开的）；订单自己要的（改版前的单）也收。SEN-C-781：烤后料只在
  // after 里、拖线的料只在 lines 里（点的料不收拖线，拖线的料不收点）。
  const asked = o ? [o.halves.L, o.halves.R].flatMap(h => halfItems(p, h)).concat(o.twist ? [o.twist.topping] : []) : [];
  const opened = (g: Record<string, number>) => new Set([...openOf(g, level), ...asked.filter(x => Object.hasOwn(g, x))]);
  const toppings = opened(p.ingredients.toppings), seasonings = opened(p.ingredients.seasonings), after = opened(afterOf(p));
  const drawn = new Set([...toppings, ...after, ...opened(crustOf(p))].filter(x => isLine(p, x)));
  const dots = (list: Piece[], ok: Set<string>) => list.every(([id]) => ok.has(id) && !isLine(p, id));
  const lines = pz.lines ?? [];
  if (!dots(pz.toppings, toppings) || !dots(pz.season, seasonings) || !dots(pz.after ?? [], after) || !lines.every(l => drawn.has(l.id)))
    return 'bad_topping';
  if (pz.toppings.length > p.max_toppings || pz.season.length > p.max_season || (pz.after ?? []).length > p.max_toppings) return 'too_many';
  if (![...pz.toppings, ...pz.season, ...(pz.after ?? [])].every(([, x, y]) => x * x + y * y <= MAX_R2)
    || !lines.every(l => l.pts.every(([x, y]) => x * x + y * y <= MAX_R2))) return 'off_pizza';
  // SEN-C-483：带炉况的单要交 bake（一次进出炉和转动记录）；之前的单交 bake 或旧的 bakes 都行。
  const bake = pz.bake;
  let b: [number, number][];
  if (bake) {
    if (bakeRefusal(p.oven, bake) || bake.in_ms < pz.t.topped) return 'bad_bake';
    b = [[bake.in_ms, bake.out_ms]];
  } else {
    b = pz.bakes;
    if (o?.oven || !b.length || b.length > MAX_BAKES || b.some(([s, e]) => e - s < p.bake_ms - TIME_SLACK_MS)
      || b.some(([s], i) => i > 0 && s < b[i - 1][1]) || b[0][0] < pz.t.topped) return 'bad_bake';
  }
  const slicing = p.steps.includes('slices'), boxing = p.steps.includes('box');
  if (slicing && (!pz.cuts || pz.cuts.length > MAX_CUTS || pz.cuts.some(a => !(a >= 0 && a < 180)))) return 'bad_cut';
  if (boxing && (!pz.box || pz.box.slices < 0)) return 'bad_box';
  // 时刻要按顺序：加完料 → 烤 → （切）→（装盒）→ 交付；都不能晚于服务端时钟。
  const seq = [pz.t.topped, ...b.flat(), ...(slicing && pz.t.sliced !== undefined ? [pz.t.sliced] : []),
    ...(boxing && pz.t.boxed !== undefined ? [pz.t.boxed] : []), pz.t.served];
  if (seq.some((v, i) => i > 0 && v < seq[i - 1]) || seq.some(v => v > elapsed + TIME_SLACK_MS)) return 'bad_time';
  return null;
}

/**
 * 转动记录对不对（方案 2.4 节）：在炉 min_ms～max_ms；最多 max_points 个点；时刻在 [0, 在炉时长] 里严格递增；从 [0, 0] 起
 * 相邻两点的转速不超过 max_turn_dps（多给 1 度容差，取整）。对返回 null。
 */
export function bakeRefusal(ov: OvenRules, bake: BakeRecord): string | null {
  const dur = bake.out_ms - bake.in_ms;
  if (dur < ov.min_ms - TIME_SLACK_MS || dur > ov.max_ms + TIME_SLACK_MS) return 'bad_bake_time';
  if (bake.turns.length > ov.max_points) return 'too_many_turns';
  let [t0, a0] = [0, 0];
  for (const [t, a] of bake.turns) {
    if (t < 0 || t > dur || (t <= t0 && !(t === 0 && t0 === 0 && a === 0))) return 'bad_turn_time';
    if (Math.abs(a - a0) > (ov.max_turn_dps * (t - t0)) / 1000 + 1) return 'too_fast_turn';
    [t0, a0] = [t, a];
  }
  return null;
}

/**
 * 服务端时钟的最短用时：min_serve_base_ms + 在炉最短（交 bake 时 oven.min_ms；旧的 bakes 每次 bake_ms），开了切块再加
 * slice_extra_ms。
 */
export const minServeMs = (p: PizzaRules, pz: Pick<PizzaSubmission, 'bakes' | 'bake'>): number =>
  p.min_serve_base_ms + (pz.bake ? p.oven.min_ms : pz.bakes.length * p.bake_ms) + (p.steps.includes('slices') ? p.slice_extra_ms : 0);

type Fail<R> = (code: string, detail?: Record<string, unknown>) => R;

/** 回体力（每交一单的 energy_back）：先结算到 now，加到上限为止；到上限时计时停在 now。返回实际加了多少。 */
function giveEnergy(rules: ParcelRules, s: ParcelFarmState, now: number, n: number): number {
  const e = settleEnergy(rules, s, now), max = maxEnergy(rules, s);
  const back = Math.max(0, Math.min(n, max - e.value));
  e.value += back;
  if (e.value >= max) e.at = now;
  return back;
}

/** 当天的记录：换了玩家日就清零。 */
function today(rules: ParcelRules, ps: PizzaState, now: number): PizzaState['day'] {
  const key = dayKey(rules, now);
  if (ps.day.key !== key) ps.day = { key, critic: 0 };
  return ps.day;
}

/** 这一组的下一位：生成订单写进 ps.order，at 是顾客到柜台的时刻。就地改 ps。 */
function nextCustomer(rules: ParcelRules, ps: PizzaState, level: number, now: number, at: number, seed: number): void {
  const sh = ps.shift!;
  const order = generateOrder(rules, ps, level, now, seed, ps.seq + 1);
  order.no = sh.results.length + 1;
  order.at = at;
  ps.seq = order.id;
  ps.order = order;
  ps.sig = orderSig(order);
  if (order.critic) today(rules, ps, now).critic += 1;
  // SEN-C-753：猜单、变体单记进这一班的名额；猜单记这道被点了几次（第 3 次起直接说料名），再点的那道不再等。
  // SEN-C-781：评论家点的隐藏食谱不占这个名额。
  if ((order.kind === 'guess' || order.kind === 'variant') && !order.critic) sh.mystery = (sh.mystery ?? 0) + 1;
  if (order.kind === 'guess' && order.recipe) {
    sh.asked = { ...(sh.asked ?? {}), [order.recipe]: (sh.asked?.[order.recipe] ?? 0) + 1 };
    const log = ps.recipes[order.recipe] ?? {};
    ps.recipes[order.recipe] = { ...log, asked: (log.asked ?? 0) + 1 };
    if (sh.retry?.recipe === order.recipe) delete sh.retry;
  }
}

/** 收店：开着的这一组写成汇总（pizza.last_shift），当前单（如有）由调用方先清掉。 */
function closeShift(rules: ParcelRules, ps: PizzaState, at: number, end: ShiftSummary['end']): void {
  const sh = ps.shift!;
  const sum = (k: 'coins' | 'tip') => sh.results.reduce((a, r) => a + (r[k] ?? 0), 0);
  // SEN-C-753：升级在收店时结算（经验当单记），新料下一班加入。
  const from = sh.level ?? ps.level;
  ps.level = Math.max(ps.level, levelOfXp(rules.pizza!, ps.xp));
  const learned = sh.results.map(r => r.learned).filter((x): x is string => Boolean(x));
  ps.last_shift = { id: sh.id, opened_at: sh.opened_at, closed_at: at, end, size: sh.size, coins: sum('coins'), tip: sum('tip'),
    results: sh.results, xp: Math.round(sh.xp ?? 0), level_from: from, level: ps.level, learned, ...(sh.short ? { short: true as const } : {}) };
  ps.shift = null;
}

/** 一位结束（交了或放走）：记进这一组，没满就 arrival_ms 后来下一位，满了收店；改版前的单（没有开着的一组）交完就回到开店。 */
function afterCustomer(rules: ParcelRules, ps: PizzaState, level: number, now: number, entry: ShiftEntry, seed: () => number): void {
  ps.order = null;
  const sh = ps.shift;
  if (!sh) return;
  sh.results.push(entry);
  if (sh.results.length >= sh.size) closeShift(rules, ps, now, 'done');
  else nextCustomer(rules, ps, level, now, now + rules.pizza!.arrival_ms, seed());
}

/**
 * 过了 order_ttl_ms（从顾客到柜台算）还没交的订单：这一组按过期收店，当前单和剩下的顾客作废，体力不退（改版前的单也不退），
 * pizza.last 记 expired。就地改 s，改了返回 true。applyFarmCommands 在每批命令开头调用，读档（routes.ts farmView）在副本上调用。
 */
export function settlePizza(rules: ParcelRules, s: ParcelFarmState, now: number): boolean {
  const p = rules.pizza;
  if (!p || s.pizza === undefined) return false;
  const ps = pizzaOf(s.pizza);
  const o = ps.order;
  if (!o || now < o.at + p.order_ttl_ms) return false;
  const at = o.at + p.order_ttl_ms;
  ps.order = null;
  ps.last = { order_id: o.id, ...(o.no ? { no: o.no } : {}), result: 'expired', at };
  if (ps.shift) closeShift(rules, ps, at, 'expired');
  s.pizza = ps;
  return true;
}

/**
 * 算心情用的已用时间（elapsed 是从顾客到柜台算的）：顾客开口点单过（pizza_talk，SEN-C-504）从开口算，扣掉 talk_ms；
 * 没报过开口的单照旧规则，同一组第 2 位起扣掉 grace_ms。不小于 0。
 */
export const patienceElapsed = (p: PizzaRules, o: Pick<PizzaOrder, 'no' | 'talk_ms'>, elapsed: number): number =>
  Math.max(0, elapsed - (o.talk_ms ?? ((o.no ?? 1) > 1 ? p.patience.grace_ms ?? 0 : 0)));
/** 交单时的心情：已用时间（服务端时钟，从顾客开口点单，见 patienceElapsed）占耐心的比例，按 patience.moods 的分界。 */
export function moodOf(p: PizzaRules, o: PizzaOrder, elapsed: number): Mood {
  const share = patienceElapsed(p, o, elapsed) / (o.patience_ms ?? patienceMs(p, o));
  const at = p.patience.moods.findIndex(line => share <= line);
  return MOODS[at < 0 ? MOODS.length - 1 : at];
}
/** 小费：心情 × 档位查 patience.tips，乘性格的 tip_mult（急性子 1.5）向上取整；不乘金币倍率。tier 是 tiers 的序号。 */
export function tipOf(p: PizzaRules, o: PizzaOrder, mood: Mood, tier: number): number {
  return Math.max(0, Math.ceil(p.patience.tips[mood][tier] * (p.personalities[o.personality]?.tip_mult ?? 1) - 1e-9));
}

/** 交付时掷的数（方案 4.5：结算时才掷，不用订单的种子；tip 一项 SEN-C-483 起不用了，留着不改 energy 的掷法）。 */
interface Rolls { tip: number; energy: number }
const rollsOf = (seed: number): Rolls => {
  const r = rng(hash32(`${seed >>> 0}:serve`));
  return { tip: r(), energy: r() };
};

/**
 * 这一单的经验（SEN-C-745 拍板 3）：order_xp[档] × 统一衰减（差 = 披萨等级 − 内容等级），两位小数；第一次做出一道食谱再加
 * first_xp + 食谱等级，不打折。
 */
export function orderXp(p: PizzaRules, o: PizzaOrder, tier: number, level: number, learned?: string): number {
  const base = p.skill.order_xp[tier] * decayOf(p, level - contentLevel(p, o));
  const first = learned ? p.skill.first_xp + p.recipes[learned].level : 0;
  return Math.round((base + first) * 100) / 100;
}

/**
 * 食谱记录（图鉴）：猜单记下这次试的组合和对了几样（最多 tries_kept 条），做对就解出；猜错的这一班隔一位再点（还有名额时）。
 * 点名单交了记做过几次和最好的档。
 */
function logRecipe(p: PizzaRules, ps: PizzaState, o: PizzaOrder, pz: PizzaSubmission, tier: TierName, learned: string | undefined,
  guess: ReturnType<typeof mysteryCheck>, now: number): void {
  const better = (a: TierName | undefined) => (a === undefined || TIER_NAMES.indexOf(tier) < TIER_NAMES.indexOf(a) ? tier : a);
  if (o.kind === 'guess' && o.recipe && guess) {
    const log = { ...(ps.recipes[o.recipe] ?? {}) };
    if (!knows(p, ps.recipes, o.recipe)) {
      const items = [...presentOf(pz)].sort();
      log.tries = [...(log.tries ?? []), { items, right: guess.right }].slice(-p.orders.tries_kept);
    }
    if (learned) { log.learned = true; log.at = now; log.made = (log.made ?? 0) + 1; log.best = better(log.best); }
    ps.recipes[o.recipe] = log;
    // 评论家点的隐藏食谱猜错不再点（只有评论家点它，每天最多一位）。
    if (!learned && !knows(p, ps.recipes, o.recipe) && ps.shift && !o.retry && !o.critic) ps.shift.retry = { recipe: o.recipe, no: o.no ?? 1 };
  }
  if (o.kind === 'named') for (const id of o.recipes ?? [o.recipe!]) {
    const log = { ...(ps.recipes[id] ?? {}) };
    log.made = (log.made ?? 0) + 1;
    log.best = better(log.best);
    ps.recipes[id] = log;
  }
}

/** 前 hint_uses 次提示的次数：这张披萨上有的每样料（酱按格、芝士、配料、调料）各算一次（SEN-C-745 5.5）。 */
function countUses(p: PizzaRules, ps: PizzaState, pz: PizzaSubmission): void {
  const used = presentOf(pz);
  Object.keys(p.ingredients.sauces).forEach((id, k) => { if (pz.sauce.some(v => v === k + 1)) used.add(id); });
  if (pz.cheese.some(v => v === 1)) used.add('cheese');
  for (const id of used) if (isId(id)) ps.uses[id] = Math.min(MAX_MS, (ps.uses[id] ?? 0) + 1);
}

/**
 * 一条披萨店命令（farm.ts applyFarmCommands 里调用，体力已结算到 now）。成功返回 null 并改 s.pizza，拒绝返回原因、不改存档
 * （整批失败时调用方丢掉副本）。key 是存档里服务端定的钥匙（SEN-C-848，rolls.ts）：种子 = keyedRoll(key, pizza:<call|serve>:<单号>)，
 * 单号是掷的时候的 ps.seq（来下一位用上一单的单号，交单用这一单的；单号只增不减，每个标签只掷一次）；不传时按 pizzaSeed 算。
 * maxCoins 是金币余额上限。
 */
export function pizzaCommand<R>(rules: ParcelRules, s: ParcelFarmState, c: PizzaCommand, now: number, parcel: string, fail: Fail<R>,
  maxCoins: number, key?: string): R | null {
  const p = rules.pizza;
  if (!p) return fail('NO_PIZZA');
  const ps = pizzaOf(s.pizza);
  // 农场等级只管能不能开店（min_level；LOCK-19 复议 SEN-Q-1231 后规则表为 1，开局就开）；订单、料格、食谱看披萨自己的等级（SEN-C-753）。
  const farmLevel = Number.isInteger(s.level) && s.level >= 1 ? s.level : 1;
  const level = pizzaLevel(p, ps);
  const seed = (what: string) => (key ? keyedRoll(key, `pizza:${what}:${ps.seq}`) : pizzaSeed(parcel, now, ps.seq, what));
  if (c.type === 'pizza_open') {
    if (farmLevel < p.min_level) return fail('CONDITION_NOT_MET', { level: farmLevel, min_level: p.min_level });
    // 防重复开店、重复扣点：开着一组（连点、另一台设备）或还有改版前的单都不再开。
    if (ps.shift) return fail('SHIFT_OPEN', { shift_id: ps.shift.id });
    if (ps.order) return fail('ORDER_OPEN', { order_id: ps.order.id });
    // SEN-C-774（R45）：短班按 short_shift 扣体力、定人数，不看第一次进店和等级。
    const short = c.short === true ? p.short_shift : undefined;
    if (c.short === true && !short) return fail('NO_SHORT_SHIFT');
    const cost = short ? short.energy : p.open_energy;
    const e = s.energy!;
    if (e.value < cost) return fail('NO_ENERGY', { need: cost, have: e.value, next_in: nextTickIn(rules, s, now) });
    if (e.value >= maxEnergy(rules, s)) e.at = now;
    e.value -= cost;
    // 第一次进店固定 shift_size 位；之后按等级（10 级起 6 位）。
    const size = short ? short.size : ps.shifts === 0 ? p.shift_size : shiftSizeAt(p, level);
    ps.shifts += 1;
    ps.shift = { id: ps.shifts, opened_at: now, size, results: [], level, xp: 0, mystery: 0, ...(short ? { short: true as const } : {}) };
    nextCustomer(rules, ps, level, now, now, seed('call'));
    s.pizza = ps;
    return null;
  }
  if (c.type === 'pizza_close') {
    if (!ps.shift) return fail('NO_SHIFT');
    if (ps.shift.id !== c.shift_id) return fail('SHIFT_MISMATCH', { shift_id: ps.shift.id });
    ps.order = null;
    closeShift(rules, ps, now, 'closed');
    s.pizza = ps;
    return null;
  }
  const o = ps.order;
  if (!o) return fail('NO_ORDER');
  if (o.id !== c.order_id) return fail('ORDER_MISMATCH', { order_id: o.id });
  const no = o.no ? { no: o.no } : {};
  switch (c.type) {
    case 'pizza_ask':
      o.asked = true;
      break;
    case 'pizza_talk': {
      // SEN-C-504：说完的时刻只记第一次；不晚于服务端现在，最多第一句后 talk_max_ms（SEN-C-647：不含走路）。第一句也不晚于
      // 说完和服务端现在，最多 walk_max_ms（客户端拖不出更多耐心）。
      const max = p.patience.talk_max_ms;
      if (max === undefined) return fail('NO_TALK');
      if (o.talk_ms === undefined) {
        const spoke = Math.max(0, Math.min(c.at_ms, now - o.at));
        const first = Math.min(c.first_ms ?? 0, p.patience.walk_max_ms ?? 0, spoke);
        o.talk_ms = Math.min(spoke, first + max);
      }
      break;
    }
    case 'pizza_drop':
      // 放走：不退体力、没有金币，算进这一组。
      ps.last = { order_id: o.id, ...no, result: 'dropped', at: now };
      afterCustomer(rules, ps, level, now, { no: o.no ?? 0, order_id: o.id, result: 'dropped' }, () => seed('call'));
      break;
    case 'pizza_serve': {
      const elapsed = now - o.at;
      const need = minServeMs(p, c.pizza);
      if (elapsed < need) return fail('TOO_FAST', { min_ms: need, elapsed_ms: elapsed });
      const reason = inputRefusal(p, level, c.pizza, elapsed, o);
      if (reason) return fail('PIZZA_INPUT', { reason });
      const scored = scorePizza(p, o, c.pizza);
      const score = scored.score;
      const tier = tierOf(p, o, score, c.pizza.cuts, scored.mistake);
      const perfect = tier === 0;
      const rolls = rollsOf(seed('serve'));
      // SEN-Q-768：小费按交单时的心情和档位查表，不再随机；用时只影响小费，档位和基础金币不变（Q-763）。
      const mood = moodOf(p, o, elapsed);
      const tip = tipOf(p, o, mood, tier);
      // SEN-C-753：猜单、变体单做对（酱对、料的种类对）；猜单做对就解出这道。
      const guess = mysteryCheck(p, o, c.pizza);
      const right = Boolean(guess?.exact) && (scored.parts.sauce ?? 1) >= 0.5;
      const coins = orderCoins(p, o, tier, right) + tip;
      if (s.coins + coins > maxCoins) return fail('COINS_CAP', { coins: s.coins, max: maxCoins });
      // 结算只给金币和小费（Q-762，T-04：不掉物品）；energy_back 默认 0。
      const energy = rolls.energy < p.energy_back.chance ? giveEnergy(rules, s, now, p.energy_back.amount) : 0;
      s.coins += coins;
      ps.served += 1;
      ps.perfect_streak = perfect ? ps.perfect_streak + 1 : 0;
      ps.recent = [...ps.recent, score].slice(-p.adjust.recent);
      const name = p.tiers[tier][0];
      const learned = o.kind === 'guess' && o.recipe && right && !knows(p, ps.recipes, o.recipe) ? o.recipe : undefined;
      const xp = orderXp(p, o, tier, level, learned);
      ps.xp = Math.round((ps.xp + xp) * 100) / 100;
      if (ps.shift) ps.shift.xp = Math.round(((ps.shift.xp ?? 0) + xp) * 100) / 100;
      logRecipe(p, ps, o, c.pizza, name, learned, guess, now);
      countUses(p, ps, c.pizza);
      ps.last = { order_id: o.id, ...no, result: 'served', at: now, score, tier: name, parts: scored.parts, coins, tip, mood, energy,
        served_ms: elapsed, ...(scored.mistake ? { mistake: scored.mistake } : {}), xp,
        ...(learned ? { learned } : {}), ...(guess ? { guess: { right: guess.right, of: guess.of, extra: guess.extra } } : {}),
        ...(scored.wrong.length ? { wrong: scored.wrong } : {}) };
      afterCustomer(rules, ps, level, now, { no: o.no ?? 0, order_id: o.id, result: 'served', tier: name, coins, tip, mood, served_ms: elapsed,
        xp, ...(learned ? { learned } : {}) }, () => seed('call'));
      break;
    }
  }
  s.pizza = ps;
  return null;
}
