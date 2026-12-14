/**
 * 动态农场（C-31）的可调数值：社区与数据集、首次进入自家地块的赠品、各类建筑的占地与蓝图（C-150）、作物成熟时间；
 * 以及地块经济（C-58）：出售价格、外围采集与刷新时间、领蓝图条件；买入价格（C-149：Jasmine 卖种子，胡萝卜种子 9 照 P0，
 * 所有者 C-137#15 第 3 题“照搬p0”）；体力（C-148，照搬 P0）：上限、恢复、休息和各动作的价；
 * 浇水（C-151）：哪类建筑是井、水桶和一桶浇几格，以及进农场时各发一次的补发（井的蓝图和水桶）；
 * 农场等级（C-152）：在 Scott 处升到下一级花的金币和材料、升到这一级后各类建筑最多几栋、升级时送的物品；
 * 驿站委托板（C-191）：单子格、补位和换单时间、每天上限、地板价和完成奖、出哪些单（见 requests.ts）；
 * 种子兜底（C-197）：没钱、没种子、没作物时 Jasmine 每天送的种子（见 seed_aid.ts）；
 * Coffee（SEN-C-628）：Jasmine 免费给的 Coffee 的冷却、背包里最多几杯、喝一杯回多少体力（见 coffee.ts）；
 * 0.4.7 新作物（C-231，数值照 SEN-C-223 报告，所有者 SEN-Q-342 采纳）：小麦、土豆、卷心菜、玉米、南瓜，种子在 Jasmine 处买，
 * 卷心菜和玉米 2 级、南瓜 4 级起才卖（crops.<作物>.min_level）；牛棚改喂 5 根玉米，已有牛棚的老存档进农场时送一次 10 根玉米
 * （building_grants）；
 * 0.4.8 高级作物（C-309，数值照 SEN-C-306 §4，所有者 SEN-Q-468 批）：菠萝、甘薯 5 级，草莓 6 级，甜瓜 7 级起 Jasmine 卖种子；
 * 农场等级加到 7 级（6 级 1,500 金币 + 26 木 + 20 石，7 级 2,000 金币 + 32 木 + 24 石）；
 * 小屋室内厨房（C-224）：灶、菜谱、烹饪小游戏登记表、吃菜回体力（见 kitchen.ts）。
 * 码头钓鱼（C-232）：鱼和档次、投竿体力、鱼竿和鱼饵、收线小游戏（见 fishing.ts）。
 * 地图微缩模型（C-312）：地块范围查询里列哪些建筑、开垦档位分界（见 map_mini.ts）。
 * 北滩披萨店（SEN-C-437，方案 docs/plans/C-434.md，数值按所有者 SEN-Q-697）：召唤体力、订单生成、判分、档位和奖励（见 pizza.ts）。
 * 资源自动刷新（C-307，数值照 SEN-C-306，所有者 SEN-Q-468）：每 8 小时刷杂草、草丛、树苗、石头和树枝，树分段长大、撒种，
 * 草丛蔓延，空耕地 72 小时退回（见 regrow.ts）。
 * 装扮部件（SEN-C-507，规则 SEN-C-497#4）：在售部件和单价（wardrobe.prices，见 wardrobe.ts）。
 * 动态农场第 2 批（SEN-C-775，C-748 最终版第 6、7、12 节，所有者 SEN-Q-1201 选 A）：作物按种植等级卖种子（skills.farming，不再看
 * crops.<作物>.min_level）、新作物 12 种、施肥（fertilizer）、果树（buildings 里带 fruit、sapling 的 2×2 建筑）、养殖动物按农场等级和
 * 养殖等级开放（livestock.open、buy.batches[].ranching、buy.first）、鸡 30 分钟一个蛋加新手期、饲料槽（trough_hours），见 farm.ts。
 * 动态农场第 4 批（SEN-C-777，C-748 最终版第 8、11 节）：7 种加工建筑和工作台（buildings，蓝图 3–12 级）、37 个配方和工作台的工具、
 * 鱼笼、鱼饵、加工排队上限和自动喂料器（processing，见 processing.ts）；加工品的售价、铜锭和铁锭（Jasmine 卖）在 economy。
 * 动态农场第 7 批（SEN-C-780，C-748 最终版第 12 节 R41）：稀有材料的掉率和保底（rare，见 rare.ts）、金南瓜（crops，金种子当种子）、
 * 工作台能反复做的琥珀灯、铃铛风铃、珍珠发簪（processing.crafts，售价在 economy）。
 * 默认值按所有者拍板 Q-39（C-34#14）与 Q-40（C-33#14），经济按 C-30#29 第 3–5 题（C-30#30 写入的推荐）。
 * 来源是 assets/farm/data/dynamic_farm.json；它不在 content_version 的指纹里，改它不影响旧农场存档。
 */
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { parseEnergyRules, type EnergyRules } from './energy.js';
import { parseRequestRules, type RequestRules } from './requests.js';
import { parseSeedAidRules, type SeedAidRules } from './seed_aid.js';
import { parseCoffeeRules, type CoffeeRules } from './coffee.js';
import { parseKitchenRules, type KitchenRules } from './kitchen.js';
import { parseFishingRules, parseFishingSpots, type FishingRules } from './fishing.js';
import { parseMapMini, type MapMiniRules } from './map_mini.js';
import { parseRegrowRules, type RegrowRules } from './regrow.js';
import { parsePizzaRules, type PizzaRules } from './pizza.js';
import { parseWardrobeRules, type WardrobeRules } from './wardrobe.js';
import { parseSkillRules, SKILLS, type SkillId, type SkillRules } from './skills.js';
import { parseLandRules, type LandRules } from './land.js';
import { parseProcessingRules, type ProcessingRules } from './processing.js';
import { parseNewPlotRules, type NewPlotRules } from './new_plots.js';
import { parseRareRules, type RareRules } from './rare.js';

/**
 * energy：播一格这种作物花的体力（C-148，照 P0 作物表：胡萝卜 3）。
 * min_level（C-231，可选，默认 1）：农场到这一级 Jasmine 才卖它的种子（卷心菜、玉米 2 级，南瓜 4 级，SEN-Q-342）；
 * 只管买种子，背包里已有的种子照常能播。
 */
export interface CropRule { seed: string; grow_seconds: number; yield: number; energy: number; min_level?: number }
/**
 * 按建筑发的一次性补发（C-231）：进农场时这一项还没记下的，先记下（不论发没发），农场这时“有这类建筑”才发 items。
 * “有”是地上盖着一栋，或者它的蓝图已经买过（blueprints_claimed 里有发这张蓝图的那一项）：C-209 读档时拆掉的旧牛棚、
 * 买了蓝图还没摆的也算。新玩家第一次进入就记下，以后盖了也不发。和 grants 共用存档 grants 记录，编号不能重。
 */
export interface BuildingGrantRule { building: string; items: Record<string, number> }
/**
 * 外围一类物件（树、花丛、石堆）：采一次得 amount 个 item；models 是美术配方里该类的模型名；
 * max_objects 是一块地上该类最多摆多少个（等于配方 outer_groves.targets.<类>.cap），刷新期内最多采这么多个不同物件。
 * C-236（SEN-Q-342 数值表第 5 节，SEN-Q-345 Q3）：energy 是采完这一个物件的全部体力（只在最后一下结算一次），
 * 不写时用 energy.costs.gather；hits 是客户端要打几下（树 3、石 2、花 1），只管表现，服务端只校验范围、不记下数。
 */
export interface GatherSource { item: string; amount: number; max_objects: number; models: string[]; energy?: number; hits?: number }
/**
 * C-290（SEN-C-285 G13）：清掉院子里一类杂物（核心区障碍物的 role：weed 杂草、bush 灌木枝条、tree 树、stone 碎石）
 * 得 amount 个 item，花 energy 体力（只在最后一下结算一次，同外围采集）。服务端没有地块几何（C-37），不知道格上真是哪类：
 * 种类由客户端在 clear_obstacle 里报；每格仍只能清一次，max_objects 是这一类一块地一辈子最多给几次（按核心区最多
 * 8192 格、配方 core_obstacles 的覆盖率和占比算的上限），超过了照样清、不再给。
 */
export interface ClearDrop { item: string; amount: number; energy: number; max_objects: number }
/**
 * 一种可摆放的建筑（C-150）：模型名、蓝图编号、未转向时的占地（宽沿格 x、深沿格 y）和一块地上最多几栋。
 * 转 90°/270° 时宽深互换。客户端按同一个类型编号取模型和碰撞（modules/dynamic_farm/farm_building.gd）。
 * SEN-C-776（R23、R24）：蓝图是“领过一直能建”的清单（economy.blueprints、存档 blueprints_claimed），不再是背包里放一次少一张的物品；
 * blueprint 只是蓝图的名字和图（客户端），旧存档背包里剩的蓝图读档时记成领过（farm.ts bagBlueprintsToClaimed）。max 可选，不写不限（只受
 * MAX_BUILDINGS 和地限制），小屋写 1。
 */
export interface BuildingRule {
  model: string; blueprint: string; width: number; depth: number; max?: number;
  /** SEN-C-776（R27、建筑图谱）：盖第一座要的金币（可选，默认 0）；同一块地上再盖按 economy.repeat 涨（blueprints.ts buildingPrice）。 */
  coins?: number;
  /** SEN-C-775（R14）：果树。没有就不是果树。 */
  fruit?: FruitRule;
  /** SEN-C-775（R14）：树苗（blueprint）在 Jasmine 那里的价钱和开放等级；没有就买不到这种树苗。 */
  sapling?: SaplingRule;
  /** 放下时要扣的材料（C-154，可选，默认不扣）：物品编号 → 个数；同一块地上再盖按 economy.repeat 涨。 */
  materials?: Record<string, number>;
  /** 养殖建筑（C-154 鸡场）：里面的动物、喂什么、产什么、多久产、地上最多留几个。没有就是普通建筑。 */
  livestock?: LivestockRule;
  /**
   * 占地里不算这栋建筑的格（C-202 牛棚：11×6 缺左后 2×2，可选，默认不缺）：每项 [x, z, 宽, 深]，按未转向的自身坐标
   * （同 livestock.spots：原点在占地后左角，x 向右，z 向入口），转向时跟着建筑一起转。这些格可以放别的建筑、开垦、种地。
   */
  cutouts?: Cutout[];
}
/**
 * 果树（SEN-C-775，R14，C-748 最终版第 6 节“果树和金南瓜”）：每 every_days 个玩家日（04:00 换日，energy.day）熟一次，一次 amount 个 item，
 * 最多挂 max_hang 次；收一棵（pick_fruit）花 energy.costs.pick_fruit 体力，每个果子给 xp 点种植经验，内容等级 farming。
 */
export interface FruitRule { item: string; amount: number; every_days: number; max_hang: number; farming: number; xp: number }
/**
 * 树苗（SEN-C-775）：Jasmine 卖，一次一棵；第一棵 coins，这块地上这种树（种着的加背包里的树苗）每多一棵价钱 × growth，四舍五入。
 * 农场到 min_level 级、种植到 farming 级才卖（柠檬树 6 / 6、苹果树 10 / 10、牛油果树 13 / 13）；农场升到那一级送一棵（farm_levels[].gift）。
 */
export interface SaplingRule { coins: number; growth: number; min_level: number; farming: number }
/**
 * 施肥（SEN-C-775，R14：种植 6 级开，每格 5 金，收成多 25%）：在种下还没收的一格上施一次（fertilize），花 coins 金币、不花体力；
 * 收的时候多 bonus_percent%：整数部分照给，零头按格子和种下时刻掷（hash32，客户端同一套），期望值正好多这么多。
 */
export interface FertilizerRule { coins: number; bonus_percent: number; farming: number }
/** 未转向占地里的一块矩形 [x, z, 宽, 深]（C-202）。 */
export type Cutout = [number, number, number, number];
/** 一类建筑最多几块缺口（C-202）。 */
export const MAX_CUTOUTS = 8;
/**
 * 养殖建筑的规则（C-154）：animals 是开局的动物（按序号区分，类型只决定外观；SEN-C-816 起盖下的棚是空的，农场升到 open.level 时这些进背包）。在建筑里喂一次 feed（1 个），
 * 体力按 energy.costs.feed，喂过 produce_seconds 秒后，这只动物在建筑里的一个落点 spots[i] 下 amount 个 product，
 * 掉在地上，人走近拾取（pick_up）。每只动物同时只等一个产物；这栋建筑地上的产物（含还没产出的）到 max_ground 就不能再喂。
 * spots 是落点，按建筑未转向的自身坐标（[x, z]，单位为格，原点在占地后左角，x 向右，z 向入口），服务端只用它的个数，
 * 位置给客户端画；落点数不少于 max_ground。牛奶、羊毛等以后的产物同样按这份配置，换物品不改代码。
 * feed_amount（C-181 牛棚，可选，默认 1）：喂一次扣几个 feed（牛：5 根玉米，C-231），体力仍是 energy.costs.feed，一次仍只产一份。
 * SEN-C-600（所有者 SEN-C-592#3）：新建的鸡棚、牛棚、羊圈各只带 1 只；buy 是在 Scott 处给已建的这栋加动物的规则（见 AnimalBuyRule），
 * 没有这一项等于不能买。
 * SEN-C-775（R15–R17，C-748 最终版第 7 节）：
 * - open：这种动物从农场几级、养殖几级开（鸡 2 / 1、奶牛 4 / 3、绵羊 6 / 6）；建筑先开（蓝图的 min_level），动物下一级。没到时盖下的棚是空的
 *   （animals 不带），到了在 Scott 处买第一只（buy.first）。animals 可以是空的（牛棚、羊圈不带动物，第一只要买）。
 * - newbie：首次进入后 hours 小时内（welcomed_at 起）一份产出只要 produce_seconds（鸡 48 小时内 2 分钟一个）；按开始吃的时刻算。
 * - trough_hours：饲料槽装几个小时的量（10）：每只按正常周期能吃几份（trough_hours × 3600 ÷ produce_seconds，取整），这栋地上的产物
 *   （喂了还没下的加已经下了没捡的）不超过只数 × 每只份数。喂一份就排进最早空下来的那只的队，吃完马上接着吃下一份，你不在也照产。
 * - max_ground：这栋地上的产物最多几份（等于最多只数 × 每只份数，存档大小的上限）；落点可以比它少，多出的叠在已有落点上。
 */
export interface LivestockRule {
  animals: string[];
  open?: { level: number; ranching?: number };
  /**
   * SEN-C-795（R17 每栋单独升，所有者 SEN-Q-1231、SEN-Q-1254 A；SEN-C-771 第 2 版细则 1–3、6）：一级这一座住得下几只（鸡舍 6、牛棚 4、羊圈 8）；
   * 不写按 buy.max（没有 buy 按开局带的只数）。
   */
  capacity?: number;
  /** SEN-C-795：二级起每一级（levels[0] 是二级），见 HouseLevelRule；没有这一项的建筑不能升级。 */
  levels?: HouseLevelRule[];
  newbie?: { hours: number; produce_seconds: number };
  trough_hours?: number;
  buy?: AnimalBuyRule;
  feed: string;
  feed_amount?: number;
  product: string;
  amount: number;
  produce_seconds: number;
  max_ground: number;
  spots: [number, number][];
}
/**
 * 养殖建筑升到某一级（SEN-C-795，方案最终版 R17 的表，SEN-C-771 第 2 版第 3.2 节）：每座单独升、单独付钱，不随座数涨（不乘 economy.repeat），
 * 不加占地；要农场到 farm_level 级，花 coins 金币和 materials（物品编号 → 个数，先核材料再核金币，同 upgrade_farm）。升完这一座住得下
 * capacity 只，这一座的产物多 bonus_percent%（零头按一份一掷，同施肥）。要升三级这座先得是二级（按顺序升）。
 */
export interface HouseLevelRule { farm_level: number; coins: number; materials: Record<string, number>; capacity: number; bonus_percent: number }
/**
 * 买动物（SEN-C-600，所有者 SEN-C-592#3 按推荐：金币 + 这种动物的饲料，上限约是原来默认数的 2 倍）：
 * max 是这一种的名额（按人算，SEN-C-816；不超过 MAX_ANIMALS，不少于放下时带的只数）。animals 是买来的动物的样子，
 * 第 n 只（从第 2 只起）取 animals[(n − 2) % 长度]，不写按 livestock.animals 轮；样子只管外观。
 * SEN-C-825（设计 SEN-C-784 v5 §3，所有者 SEN-Q-1283 A；SEN-C-771 细则 4）：第 2 只起按批买，batches 照方案最终版 SEN-C-748 R15 的表
 * （所有者 SEN-Q-1201 A）：每一批是“第 上一批的 to + 1 到 to 只”（第一批从第 2 只起），一次买下整批，花 coins 金币加 feed 个
 * livestock.feed（R15 只写金币；饲料是 SEN-Q-957 每只的数乘这一批的只数），要养殖到 ranching 级；最后一批的 to 是 max。
 * 鸡：第 2–3 只 140、第 4–6 只 360、第 7–10 只 720、第 11–14 只 1,000；牛：第 2–4 头 900、第 5–6 头 1,000、第 7–8 头 1,200；
 * 羊：第 2–8 只 1,330、第 9–12 只 1,600、第 13–16 只 2,000（SEN-C-795 拆成的每只价合计正好是这些数，已去掉）。
 */
export interface AnimalBuyRule {
  max: number;
  /** SEN-C-825：第 2 只起的各批，见上。 */
  batches: AnimalBatchRule[];
  /** SEN-C-775：棚是空的（animals 为空、或开放前盖的）时买第一只的价；要的等级是 livestock.open。没有这一项空棚买不了。 */
  first?: { coins: number; feed: number };
  animals?: string[];
}
/** SEN-C-825：一批动物：买到第 to 只为止，整批 coins 金币、feed 个饲料，要养殖 ranching 级（不写不看）。 */
export interface AnimalBatchRule { to: number; coins: number; feed: number; ranching?: number }
/**
 * 浇水（C-151，所有者 SEN-C-137#6、#15）：在 well 类建筑旁打水，水桶（背包里的 pail）装满 pail_uses 次，每浇一格用一次。
 * 打一桶水的体力在 energy.costs.draw_water，浇水不花体力。
 */
export interface WateringRules {
  well: string; pail: string; pail_uses: number;
  /** SEN-C-777（R20，C-748 最终版第 8 节“大水壶：一壶浇 6 格，少回井”）：背包里有 item（工作台做的大水壶）时一桶装 uses 次。没有这一项等于没有。 */
  big?: { item: string; uses: number };
  /**
   * SEN-C-830（R20 洒水器；最终版第 6 节“浇水另扣体力……洒水器 ¼”）：背包里有 item 时一桶装 uses 次（打一桶的体力照旧，每格 ¼）。
   * 一按浇几格在 processing.tools.water（客户端拆命令）。没有这一项等于没有。
   */
  sprinkler?: { item: string; uses: number };
  /** SEN-C-830（R20 水泵水管；第 6 节“水泵水管不扣”）：背包里有 item 时浇水不用桶里的水，不用回井打水。没有这一项等于没有。 */
  pump?: { item: string };
}
/**
 * 农场升到 level 级（C-152，照 P0 家园等级）：花 coins 金币和 items 里的材料（按列出的先后核对，先缺的先报）。
 * buildings：从这一级起这类建筑最多几栋（盖过 buildings.<类>.max）；gift：升到这一级时放进背包的物品（多出的井的蓝图）。
 * 体力上限每级加 energy.per_level，不在这里。
 * SEN-C-754（R7、R8、R10，C-748 最终版第 4 节）：items 里还有要交的别的技能的产物（按列出的先后核对），FISH_ANY（@fish）是任意一种鱼
 * （fishing.fish 里的，交的时候先交最便宜的）；skills 是升到这一级要的技能等级（skills.ts），在东西之后、金币之前核对。
 */
export interface FarmLevelRule {
  level: number;
  coins: number;
  items: Record<string, number>;
  skills?: Partial<Record<SkillId, number>>;
  buildings?: Record<string, number>;
  gift?: Record<string, number>;
}
/** 农场升级要交的“任意一种鱼”（SEN-C-754，最终版第 4 节“要交的‘鱼’是任意鱼”）。 */
export const FISH_ANY = '@fish';
/**
 * 一种建筑的蓝图（SEN-C-776，R23–R26，最终版第 9 节）：键是建筑类型。start 为 true 的开局就有（小屋、井、鸡舍，R23、R25），
 * 不用领、不记存档；其余农场到 min_level 级（可选，默认 1）在 Scott 处免费领一次（claim_blueprint），记进存档 blueprints_claimed，
 * 领过一直能建。不再卖钱、不看卖过几次和交过几单（C-58、C-181、C-182 的 min_sales、coins、min_requests 去掉；售价并进第一座的价钱）。
 */
export interface BlueprintRule { min_level?: number; start?: boolean }
/**
 * SEN-C-776（R28，所有者 SEN-Q-1201、SEN-Q-1231“1.5x 改为1.25x”）：同一块地上同一种建筑每多一座，金币和材料都 × mult（四舍五入，
 * .5 进一）；exempt 里的类型（井、小屋）不涨。没有这一项等于不涨。
 */
export interface RepeatRule { mult: number; exempt: string[] }
/**
 * SEN-C-776（所有者 SEN-Q-1245 细则 8“拆掉退1/5 原价和材料 进背包”）：拆掉一座退“把它盖回来要的金币和材料”的 refund（四舍五入）。
 * “原价”按哪个价在 SEN-Q-1254 待批，这里按推荐 A（再盖回来的价）。没有这一项等于不退。
 */
/** SEN-C-776：拆建筑退再盖回来的价的 refund；SEN-C-800（所有者 SEN-Q-1296 A）：拆果树退当时树苗价的 sapling（不写按 0）。 */
export interface DemolishRule { refund: number; sapling?: number }
/**
 * SEN-C-778（最终版第 14 节 R47、R48，所有者 SEN-Q-1201、SEN-Q-1231 复议 LOCK-17、LOCK-19）：农场外的无人小摊，键是摊位编号
 * （home_stall 自家门口的小摊、tackle_stall 码头的渔具摊）。goods 是这个摊卖的东西，都要在 buy_prices 里，一样东西只在一个摊上；
 * daily 是其中每个玩家日最多买几个（玩家日同体力的 day）。不在任何摊上的在售东西（装扮部件除外）都是驿站 Jasmine 卖的（MARKET_SHOP）。
 */
export interface ShopRule { goods: string[]; daily?: Record<string, number> }
/** SEN-C-778：驿站 Jasmine 的柜台；economy.shops 不能用这个编号。 */
export const MARKET_SHOP = 'market';
export interface EconomyRules {
  /** 能卖的物品与单价（金币）；不在表里的不能卖。 */
  sell_prices: Record<string, number>;
  /** C-149：能买的物品与单价（金币）；不在表里的不能买。没有这一项等于什么都不卖。SEN-C-778 起在哪买见 shops。 */
  buy_prices: Record<string, number>;
  /** SEN-C-778：无人小摊各卖什么、每天限量；没有这一项等于都在 Jasmine 那里卖、不限量。 */
  shops?: Record<string, ShopRule>;
  gather: {
    /** 锁定的外围美术配方版本（499-art-recipe.json 的 outer_groves.version）；编号里的版本不同就拒收。 */
    recipe_version: string;
    /** 采过后按服务端时间多少秒重新可采。 */
    respawn_seconds: number;
    sources: Record<string, GatherSource>;
    /**
     * C-37：服务端有地块几何时，采集命令里玩家站的位置离物件所在格中心最多几米（0.5–50）。客户端在离物件模型外框 1.2 米内
     * 才发采集（parcel_farming.gd GATHER_REACH_M），外框角离所在格中心最远约 2.6 米（r8 起步区 63 块地实测），所以默认 5。
     * 不写不限距离。
     */
    reach_m?: number;
    /** C-37：服务端有地块几何时，不带位置的采集（旧客户端）拒绝（NO_POSITION）；不写或 false 时不带位置照收。 */
    require_position?: boolean;
  };
  blueprints: Record<string, BlueprintRule>;
  /** SEN-C-776：同一块地上同种建筑再盖的倍率（R28）。 */
  repeat?: RepeatRule;
  /** SEN-C-776：拆掉退多少（SEN-Q-1245 细则 8）。 */
  demolish?: DemolishRule;
  /** C-290：清理院子杂物的掉落，键是核心区障碍物的 role；没有这一项（或没有这一类）等于清了不给东西、按 energy.costs.clear_obstacle 收体力。 */
  clear_drops?: Record<string, ClearDrop>;
  /**
   * SEN-C-818（设计 SEN-C-799 v4，所有者 SEN-Q-1290 选 A）：玩家给一样东西锁定的个数最多多少（1–99999，不看拥有数）；不写为 LOCK_MAX_DEFAULT。
   * 只有 sell_prices 里的东西能锁，锁住的部分只挡卖出（farm.ts set_lock、sell）。
   */
  lock_max?: number;
}
/** SEN-C-818：economy.lock_max 不写时的锁定上限（设计稿 SEN-C-799 v4 的 0–999）。 */
export const LOCK_MAX_DEFAULT = 999;
/** SEN-C-818：一样东西最多能锁几个（economy.lock_max）。 */
export const lockMax = (rules: ParcelRules): number => rules.economy.lock_max ?? LOCK_MAX_DEFAULT;
export interface ParcelRules {
  version: 1;
  /** 地块数据集归哪个社区：社区编号由服务端按数据集推出，客户端不能自报。datasets 按发布先后排列，新的在后（C-136）。 */
  communities: { id: string; datasets: string[] }[];
  /** 首次进入自己的地块发一次（锄头、种子、首栋住宅蓝图）；重开、重试不重发。 */
  welcome_gift: Record<string, number>;
  till_tool: string;
  /**
   * 可摆放的建筑，键是类型编号（C-150）。放一栋消耗一张对应 blueprint，放下即建成。
   * 必须有 cottage（首栋住宅，Q-40）：旧存档的 house 和旧客户端的 place_house 都按它算。
   */
  buildings: Record<string, BuildingRule>;
  crops: Record<string, CropRule>;
  /** C-148 体力：上限、恢复、新手期、玩家日和各动作的价（见 energy.ts）。 */
  energy: EnergyRules;
  /** C-151 浇水。 */
  watering: WateringRules;
  /**
   * C-151 一次性补发：编号 → 物品和个数。每个农场进入自家地块时，没发过的各发一次（新玩家随首次进入的赠品一起拿到，
   * 老玩家下次进入时拿到），发过的记在存档 grants 里，不再发。
   */
  grants: Record<string, Record<string, number>>;
  /** C-231 按建筑的一次性补发（已有牛棚的老存档送 10 根玉米）；没有这一项等于不发。 */
  building_grants?: Record<string, BuildingGrantRule>;
  /** C-152 农场等级：2 级起每一级一项，按级排列、连续；1 级是起点不收钱。没有这一项等于只有 1 级。 */
  farm_levels: FarmLevelRule[];
  economy: EconomyRules;
  /** C-191 驿站委托板；没有这一项等于没有委托板。 */
  requests?: RequestRules;
  /** C-197 种子兜底；没有这一项等于不送。 */
  seed_aid?: SeedAidRules;
  /** SEN-C-628 Jasmine 的 Coffee（替代农舍门口的休息）；没有这一项等于不给、也不能喝。 */
  coffee?: CoffeeRules;
  /** C-224 小屋室内厨房：灶、菜谱、烹饪小游戏登记表、吃菜回体力（见 kitchen.ts）；没有这一项等于没有厨房。 */
  kitchen?: KitchenRules;
  /** C-232 码头钓鱼（见 fishing.ts）；没有这一项等于不能钓鱼。 */
  fishing?: FishingRules;
  /** C-312 地图微缩模型的精简字段：地图显示类型名单、开垦档位分界（见 map_mini.ts）；没写时读规则补默认值。 */
  map_mini?: MapMiniRules;
  /** C-307 资源自动刷新和空耕地退回（见 regrow.ts）；没有这一项等于不刷新、耕地不退回。 */
  regrow?: RegrowRules;
  /** SEN-C-437 北滩披萨店（见 pizza.ts）；没有这一项等于没有披萨店。 */
  pizza?: PizzaRules;
  /** SEN-C-507 装扮部件在售清单和单价（见 wardrobe.ts）；没有这一项等于什么都不卖，内置部件照样默认拥有。 */
  wardrobe?: WardrobeRules;
  /** SEN-C-754 9 个技能、经验和衰减、开放顺序（见 skills.ts）；没有这一项等于没有技能。 */
  skills?: SkillRules;
  /** SEN-C-775 施肥；没有这一项等于不能施肥。 */
  fertilizer?: FertilizerRule;
  /** SEN-C-776 开垦区和扩地（R29–R31，见 land.ts）；没有这一项等于不限能用的地。 */
  land?: LandRules;
  /** SEN-C-777 加工建筑、配方、工作台、排队上限和自动喂料器（R18–R22、R37，见 processing.ts）；没有这一项等于不能加工。 */
  processing?: ProcessingRules;
  /** SEN-C-779 第二、三块地：门槛、开垦区、价钱、特色产线、放弃退多少（R31–R35，见 new_plots.ts）；没有这一项等于不卖新地。 */
  new_plots?: NewPlotRules;
  /** SEN-C-780 稀有材料：内容 8 级起的掉率、150 次保底、每个技能掉哪种（R41，见 rare.ts）；没有这一项等于不掉稀有材料。 */
  rare?: RareRules;
}

export const RULES_FILE = 'dynamic_farm.json';
/** 首栋住宅的建筑类型：C-150 之前存档里唯一的 house、旧客户端 place_house 放的都是它。 */
export const HOME_BUILDING = 'cottage';
/** 一块地上所有建筑合计最多几栋；单类的 max 也不超过它。 */
export const MAX_BUILDINGS = 64;
/** SEN-C-776：一座建筑第一座最多要多少金币。 */
export const MAX_BUILDING_COINS = 1_000_000;
/** 农场最高能配到几级（C-152 先做到 5 级）。 */
export const MAX_FARM_LEVEL = 99;
/** 建筑一边最多几格。 */
export const MAX_BUILDING_SIDE = 16;
/** 一栋养殖建筑最多几只动物、地上最多留几个产物（C-154）。 */
export const MAX_ANIMALS = 16;
export const MAX_GROUND_DROPS = 512;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;

/** 不合法就抛错：启动时发现，而不是在第一次认领时。 */
export function parseParcelRules(raw: unknown): ParcelRules {
  const r = raw as ParcelRules;
  const fail = (what: string): never => { throw new Error(`${RULES_FILE}: ${what}`); };
  if (!r || r.version !== 1) fail('version 必须为 1');
  if (!Array.isArray(r.communities) || !r.communities.length) fail('communities 不能为空');
  const datasets = new Set<string>();
  for (const c of r.communities) {
    if (!isId(c?.id) || !Array.isArray(c.datasets) || !c.datasets.length) fail('社区格式不对');
    for (const d of c.datasets) {
      if (!isId(d) || datasets.has(d)) fail(`数据集 ${d} 格式不对或重复`);
      datasets.add(d);
    }
  }
  if (!r.welcome_gift || typeof r.welcome_gift !== 'object') fail('welcome_gift 缺失');
  for (const [id, n] of Object.entries(r.welcome_gift)) if (!isId(id) || !count(n, 1, 999)) fail(`welcome_gift.${id} 不对`);
  if (!isId(r.till_tool)) fail('till_tool 缺失');
  if (!r.buildings || typeof r.buildings !== 'object' || Array.isArray(r.buildings)) fail('buildings 缺失');
  for (const [id, b] of Object.entries(r.buildings)) {
    if (!isId(id) || !b || !isId(b.model) || !isId(b.blueprint) || !count(b.width, 1, MAX_BUILDING_SIDE) || !count(b.depth, 1, MAX_BUILDING_SIDE)
      || (b.max !== undefined && !count(b.max, 1, MAX_BUILDINGS)) || (b.coins !== undefined && !count(b.coins, 0, MAX_BUILDING_COINS)))
      fail(`buildings.${id} 不对`);
    if (b.materials !== undefined) {
      if (!b.materials || typeof b.materials !== 'object' || Array.isArray(b.materials)) fail(`buildings.${id}.materials 不对`);
      for (const [item, n] of Object.entries(b.materials)) if (!isId(item) || !count(n, 1, 999)) fail(`buildings.${id}.materials.${item} 不对`);
    }
    if (b.cutouts !== undefined) parseCutouts(b, fail, `buildings.${id}.cutouts`);
    if (b.livestock !== undefined) parseLivestock(b.livestock, b, fail, `buildings.${id}.livestock`);
    if (b.fruit !== undefined) {
      const f = b.fruit;
      if (!f || typeof f !== 'object' || !isId(f.item) || !count(f.amount, 1, 99) || !count(f.every_days, 1, 30) || !count(f.max_hang, 1, 10)
        || !count(f.farming, 1, 99) || !count(f.xp, 0, 1000) || b.livestock !== undefined) fail(`buildings.${id}.fruit 不对`);
    }
    if (b.sapling !== undefined) {
      const p = b.sapling;
      if (!p || typeof p !== 'object' || !count(p.coins, 1, 100_000) || typeof p.growth !== 'number' || !(p.growth >= 1 && p.growth <= 10)
        || !count(p.min_level, 1, MAX_FARM_LEVEL) || !count(p.farming, 1, 99) || b.fruit === undefined) fail(`buildings.${id}.sapling 不对`);
    }
  }
  if (r.fertilizer !== undefined) {
    const f = r.fertilizer;
    if (!f || typeof f !== 'object' || !count(f.coins, 0, 100_000) || !count(f.bonus_percent, 0, 1000) || !count(f.farming, 1, 99))
      fail('fertilizer 不对');
  }
  if (!Object.hasOwn(r.buildings, HOME_BUILDING)) fail(`buildings 缺少 ${HOME_BUILDING}`);
  if (!r.crops || !Object.keys(r.crops).length) fail('crops 不能为空');
  for (const [id, c] of Object.entries(r.crops))
    if (!isId(id) || !isId(c?.seed) || !count(c.grow_seconds, 1, 30 * 24 * 3600) || !count(c.yield, 1, 99) || !count(c.energy, 0, 1000)
      || (c.min_level !== undefined && !count(c.min_level, 1, MAX_FARM_LEVEL)))
      fail(`crops.${id} 不对`);
  parseEnergyRules(r.energy, fail);
  const w = r.watering;
  if (!w || !isId(w.well) || !isId(w.pail) || !count(w.pail_uses, 1, 99)) fail('watering 不对');
  if (w.big !== undefined && (!w.big || typeof w.big !== 'object' || !isId(w.big.item) || !count(w.big.uses, w.pail_uses, 99))) fail('watering.big 不对');
  if (w.sprinkler !== undefined && (!w.sprinkler || typeof w.sprinkler !== 'object' || !isId(w.sprinkler.item)
    || !count(w.sprinkler.uses, w.pail_uses, 99))) fail('watering.sprinkler 不对');
  if (w.pump !== undefined && (!w.pump || typeof w.pump !== 'object' || !isId(w.pump.item))) fail('watering.pump 不对');
  if (!Object.hasOwn(r.buildings, w.well)) fail(`watering.well ${w.well} 不在 buildings 里`);
  if (!r.grants || typeof r.grants !== 'object' || Array.isArray(r.grants)) fail('grants 缺失');
  for (const [id, items] of Object.entries(r.grants)) {
    if (!isId(id) || !items || typeof items !== 'object' || Array.isArray(items) || !Object.keys(items).length) fail(`grants.${id} 不对`);
    for (const [item, n] of Object.entries(items)) if (!isId(item) || !count(n, 1, 999)) fail(`grants.${id}.${item} 不对`);
  }
  parseBuildingGrants(r, fail);
  parseFarmLevels(r, fail);
  parseEconomy(r.economy, fail, r.buildings);
  parseRequestRules(r, fail);
  parseSeedAidRules(r, fail);
  parseCoffeeRules(r, fail);
  parseKitchenRules(r, fail);
  parseFishingRules(r, fail);
  parseMapMini(r, fail);
  parseRegrowRules(r, fail);
  parsePizzaRules(r, fail);
  parseWardrobeRules(r, fail);
  parseSkillRules(r, fail);
  parseFishingSpots(r, fail);
  parseLandRules(r, fail);
  parseProcessingRules(r, fail);
  parseNewPlotRules(r, fail);
  parseRareRules(r, fail);
  return r;
}

/** 按建筑补发的边界（C-231）：编号不和 grants 重，建筑是已有类型，物品每样 1–999、至少一样。没有这一项等于不发。 */
function parseBuildingGrants(r: ParcelRules, fail: (what: string) => never): void {
  const g = r.building_grants;
  if (g === undefined) return;
  if (!g || typeof g !== 'object' || Array.isArray(g)) fail('building_grants 不对');
  for (const [id, rule] of Object.entries(g!)) {
    if (!isId(id) || Object.hasOwn(r.grants, id) || !rule || typeof rule !== 'object' || !isId(rule.building)
      || !Object.hasOwn(r.buildings, rule.building) || !rule.items || typeof rule.items !== 'object' || Array.isArray(rule.items)
      || !Object.keys(rule.items).length) fail(`building_grants.${id} 不对`);
    for (const [item, n] of Object.entries(rule.items)) if (!isId(item) || !count(n, 1, 999)) fail(`building_grants.${id}.${item} 不对`);
  }
}

/** SEN-C-778：在售的 item 在哪个摊卖：economy.shops 里的摊位编号，不在任何摊上的是 MARKET_SHOP（Jasmine）。 */
export function shopOf(rules: ParcelRules, item: string): string {
  for (const [id, shop] of Object.entries(rules.economy.shops ?? {})) if (shop.goods.includes(item)) return id;
  return MARKET_SHOP;
}

/** SEN-C-778：item 每个玩家日最多买几个（它所在的摊的 daily）；不限量为 undefined。 */
export function shopDaily(rules: ParcelRules, item: string): number | undefined {
  const shop = rules.economy.shops?.[shopOf(rules, item)];
  return shop?.daily && Object.hasOwn(shop.daily, item) ? shop.daily[item] : undefined;
}

/** Jasmine 卖的 item 是哪种作物的种子、要几级（C-231）：不是种子或没写等级为 1。 */
export function seedLevel(rules: ParcelRules, item: string): number {
  let level = 1;
  for (const c of Object.values(rules.crops)) if (c.seed === item) level = Math.max(level, c.min_level ?? 1);
  return level;
}

/** SEN-C-775（R14）：Jasmine 卖的 item 是哪种作物的种子、要种植几级（skills.farming）：不是种子、没有技能规则为 1。 */
export function seedSkill(rules: ParcelRules, item: string): number {
  let level = 1;
  for (const [id, c] of Object.entries(rules.crops)) if (c.seed === item) level = Math.max(level, rules.skills?.farming[id] ?? 1);
  return level;
}

/** SEN-C-775：item 是哪种果树的树苗（这种树的建筑类型）；不是为 null。 */
export function saplingTree(rules: ParcelRules, item: string): string | null {
  for (const [type, b] of Object.entries(rules.buildings)) if (b.sapling && b.blueprint === item) return type;
  return null;
}

/**
 * SEN-C-775（R16）：养殖建筑这栋最多几份产物（喂了没下的加下了没捡的）：只数 × 每只份数；没写饲料槽的（老规则）按 max_ground。
 * SEN-C-777（R37）：hours 是饲料槽装几小时（买了自动喂料器是 16，processing.ts troughHours），不写按规则的 trough_hours。
 */
export function troughCap(l: LivestockRule, animals: number, hours = l.trough_hours): number {
  if (hours === undefined) return l.max_ground;
  return Math.min(l.max_ground, animals * Math.floor(hours * 3600 / l.produce_seconds));
}

/**
 * 养殖规则的边界：1–16 只动物，喂一次 1–99 个饲料（不写为 1），产出 1–99 个、1 秒–7 天，地上 1–64 个，落点不少于地上上限、都在未转向的占地里；
 * 买动物（SEN-C-600）：上限在放下时的只数到 16 之间，价格正好 max − 1 项，每项金币 0–100000、饲料 0–999，样子是编号。
 */
function parseLivestock(l: LivestockRule, b: BuildingRule, fail: (what: string) => never, at: string): void {
  if (!l || typeof l !== 'object' || !Array.isArray(l.animals) || l.animals.length > MAX_ANIMALS
    || !l.animals.every(isId) || !isId(l.feed) || !isId(l.product) || !count(l.amount, 1, 99)
    || !count(l.produce_seconds, 1, 7 * 24 * 3600) || !count(l.max_ground, 1, MAX_GROUND_DROPS)
    || (l.feed_amount !== undefined && !count(l.feed_amount, 1, 99))) fail(`${at} 不对`);
  // SEN-C-775：开放等级、新手期、饲料槽。
  if (l.open !== undefined && (!l.open || typeof l.open !== 'object' || !count(l.open.level, 1, MAX_FARM_LEVEL)
    || (l.open.ranching !== undefined && !count(l.open.ranching, 1, 99)))) fail(`${at}.open 不对`);
  if (l.newbie !== undefined && (!l.newbie || typeof l.newbie !== 'object' || !count(l.newbie.hours, 1, 24 * 365)
    || !count(l.newbie.produce_seconds, 1, l.produce_seconds))) fail(`${at}.newbie 不对`);
  if (l.trough_hours !== undefined && !count(l.trough_hours, 1, 24 * 7)) fail(`${at}.trough_hours 不对`);
  if (l.buy !== undefined) {
    const buy = l.buy;
    const price = (p: unknown) => {
      const x = p as { coins: unknown; feed: unknown; ranching?: unknown };
      return Boolean(x) && typeof x === 'object' && count(x.coins, 0, 100_000) && count(x.feed, 0, 999)
        && (x.ranching === undefined || count(x.ranching, 1, 99));
    };
    // SEN-C-825：各批的 to 从 2 起一批比一批大，最后一批到 max（max 是 1 时没有批）。
    const batches = (bs: unknown, max: number) => Array.isArray(bs) && bs.every((x, i) => price(x)
      && count((x as AnimalBatchRule).to, i ? (bs[i - 1] as AnimalBatchRule).to + 1 : 2, max))
      && (bs.length ? (bs[bs.length - 1] as AnimalBatchRule).to === max : max === 1);
    if (!buy || typeof buy !== 'object' || Array.isArray(buy) || !count(buy.max, Math.max(1, l.animals.length), MAX_ANIMALS)
      || !batches(buy.batches, buy.max)
      || (buy.first !== undefined && (!price(buy.first) || (buy.first as { ranching?: unknown }).ranching !== undefined))
      || (buy.animals !== undefined && (!Array.isArray(buy.animals) || !buy.animals.length || buy.animals.length > MAX_ANIMALS
        || !buy.animals.every(isId)))) fail(`${at}.buy 不对`);
  }
  // SEN-C-795：一级住几只在开局只数到 buy.max 之间；每一级住得下的不比上一级少、不超过 buy.max，开放等级不比上一级低。
  const top = l.buy?.max ?? MAX_ANIMALS;
  if (l.capacity !== undefined && !count(l.capacity, Math.max(1, l.animals.length), top)) fail(`${at}.capacity 不对`);
  if (l.levels !== undefined) {
    if (!Array.isArray(l.levels) || !l.levels.length || l.levels.length > MAX_HOUSE_LEVEL - 1) fail(`${at}.levels 不对`);
    let room = houseCapacity(l, 1), from = 1;
    l.levels.forEach((v, i) => {
      if (!v || typeof v !== 'object' || !count(v.farm_level, from, MAX_FARM_LEVEL) || !count(v.coins, 0, MAX_BUILDING_COINS)
        || !count(v.capacity, room, top) || !count(v.bonus_percent, 0, 1000) || !v.materials || typeof v.materials !== 'object'
        || Array.isArray(v.materials) || !Object.entries(v.materials).every(([item, n]) => isId(item) && count(n, 1, 9999)))
        fail(`${at}.levels[${i}] 不对`);
      room = v.capacity;
      from = v.farm_level;
    });
  }
  // 空棚（不带动物）要能买第一只：有 buy.first，买来的样子另写（buy.animals）。
  if (!l.animals.length && (!l.buy?.first || !l.buy.animals)) fail(`${at} 不带动物时要有 buy.first 和 buy.animals`);
  if (!Array.isArray(l.spots) || l.spots.length < 1 || l.spots.length > MAX_GROUND_DROPS * 4) fail(`${at}.spots 个数不对`);
  for (const p of l.spots)
    if (!Array.isArray(p) || p.length !== 2 || !p.every(v => typeof v === 'number' && Number.isFinite(v))
      || p[0] < 0 || p[0] > b.width || p[1] < 0 || p[1] > b.depth
      || (b.cutouts ?? []).some(([x, z, w, d]) => p[0] > x && p[0] < x + w && p[1] > z && p[1] < z + d)) fail(`${at}.spots 有落点不在占地里`);
}

/** 缺口的边界（C-202）：至多 MAX_CUTOUTS 块，每块是占地里的非空整格矩形，去掉后至少还剩一格。 */
function parseCutouts(b: BuildingRule, fail: (what: string) => never, at: string): void {
  if (!Array.isArray(b.cutouts) || b.cutouts.length > MAX_CUTOUTS) fail(`${at} 不对`);
  for (const r of b.cutouts!)
    if (!Array.isArray(r) || r.length !== 4 || !count(r[0], 0, b.width - 1) || !count(r[1], 0, b.depth - 1)
      || !count(r[2], 1, b.width - r[0]) || !count(r[3], 1, b.depth - r[1])) fail(`${at} 有缺口不在占地里`);
  if (ownCells(b.width, b.depth, b.cutouts).length === 0) fail(`${at} 把占地全缺掉了`);
}

/**
 * 未转向占地 width×depth 去掉缺口后剩下的格，按自身坐标 [x, z]（C-202）。不成形的缺口不算（存档里的只会是放下时规则里的副本）。
 */
export function ownCells(width: number, depth: number, cutouts: unknown): [number, number][] {
  const rects = (Array.isArray(cutouts) ? cutouts : []).filter((r): r is Cutout =>
    Array.isArray(r) && r.length === 4 && r.every(v => Number.isInteger(v)));
  const out: [number, number][] = [];
  for (let z = 0; z < depth; z++)
    for (let x = 0; x < width; x++)
      if (!rects.some(([rx, rz, w, d]) => x >= rx && x < rx + w && z >= rz && z < rz + d)) out.push([x, z]);
  return out;
}

/** 农场等级的边界：从 2 级起连续，金币 0–100000，材料和赠品每样 1–999，建筑上限是已有类型、不低于前一级。 */
function parseFarmLevels(r: ParcelRules, fail: (what: string) => never): void {
  if (r.farm_levels === undefined) r.farm_levels = [];
  if (!Array.isArray(r.farm_levels) || r.farm_levels.length > MAX_FARM_LEVEL - 1) fail('farm_levels 不对');
  const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
  const items = (v: unknown, where: string) => {
    if (!isMap(v)) fail(`${where} 不对`);
    for (const [id, n] of Object.entries(v as Record<string, unknown>)) if (!isId(id) || !count(n, 1, 999)) fail(`${where}.${id} 不对`);
  };
  const most: Record<string, number> = Object.fromEntries(Object.entries(r.buildings).map(([id, b]) => [id, b.max ?? MAX_BUILDINGS]));
  for (const [i, l] of r.farm_levels.entries()) {
    const where = `farm_levels[${i}]`;
    if (!isMap(l) || l.level !== i + 2 || !count(l.coins, 0, 100_000)) fail(`${where} 不对`);
    // SEN-C-754：@fish 是任意一种鱼，要有钓鱼规则。
    const { [FISH_ANY]: fish, ...rest } = (isMap(l.items) ? l.items : {}) as Record<string, unknown>;
    if (fish !== undefined && (!count(fish, 1, 999) || !isMap(r.fishing) || !isMap((r.fishing as { fish?: unknown }).fish)))
      fail(`${where}.items.${FISH_ANY} 不对`);
    items(isMap(l.items) ? rest : l.items, `${where}.items`);
    if (l.skills !== undefined) {
      if (!isMap(l.skills)) fail(`${where}.skills 不对`);
      for (const [id, n] of Object.entries(l.skills as Record<string, unknown>))
        if (!(SKILLS as readonly string[]).includes(id) || !count(n, 1, 99)) fail(`${where}.skills.${id} 不对`);
    }
    if (l.gift !== undefined) items(l.gift, `${where}.gift`);
    if (l.buildings !== undefined) {
      if (!isMap(l.buildings)) fail(`${where}.buildings 不对`);
      for (const [type, n] of Object.entries(l.buildings)) {
        if (!Object.hasOwn(r.buildings, type) || !count(n, most[type], MAX_BUILDINGS)) fail(`${where}.buildings.${type} 不对`);
        most[type] = n;
      }
    }
  }
}

/** 价格、采集、蓝图条件的边界：卖出和买入单价 1–100000，蓝图售价 0–100000（不写为 0），刷新 1 秒–30 天，每次 1–99 个，模型名不跨类重复；采一个物件 0–1000 体力、1–20 下（C-236）。 */
function parseEconomy(e: EconomyRules | undefined, fail: (what: string) => never, buildings: Record<string, BuildingRule>): void {
  if (!e || typeof e !== 'object') fail('economy 缺失');
  const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
  if (!isMap(e!.sell_prices) || !Object.keys(e!.sell_prices).length) fail('economy.sell_prices 不能为空');
  for (const [id, price] of Object.entries(e!.sell_prices)) if (!isId(id) || !count(price, 1, 100_000)) fail(`economy.sell_prices.${id} 不对`);
  if (e!.buy_prices === undefined) e!.buy_prices = {};
  if (!isMap(e!.buy_prices)) fail('economy.buy_prices 不对');
  for (const [id, price] of Object.entries(e!.buy_prices)) if (!isId(id) || !count(price, 1, 100_000)) fail(`economy.buy_prices.${id} 不对`);
  const g = e!.gather;
  if (!isMap(g) || !isId(g.recipe_version) || !count(g.respawn_seconds, 1, 30 * 24 * 3600) || !isMap(g.sources) || !Object.keys(g.sources).length)
    fail('economy.gather 不对');
  if (g.reach_m !== undefined && !(typeof g.reach_m === 'number' && Number.isFinite(g.reach_m) && g.reach_m >= 0.5 && g.reach_m <= 50))
    fail('economy.gather.reach_m 要在 0.5–50 米');
  if (g.require_position !== undefined && typeof g.require_position !== 'boolean') fail('economy.gather.require_position 要是 true 或 false');
  const models = new Set<string>();
  for (const [kind, src] of Object.entries(g.sources)) {
    if (!isId(kind) || !isMap(src) || !isId(src.item) || !count(src.amount, 1, 99) || !count(src.max_objects, 1, 1000)
      || !Array.isArray(src.models) || !src.models.length
      || (src.energy !== undefined && !count(src.energy, 0, 1000)) || (src.hits !== undefined && !count(src.hits, 1, 20)))
      fail(`economy.gather.sources.${kind} 不对`);
    for (const m of src.models) {
      if (!isId(m) || models.has(m)) fail(`economy.gather 模型 ${m} 格式不对或重复`);
      models.add(m);
    }
  }
  if (e!.clear_drops !== undefined) {
    if (!isMap(e!.clear_drops)) fail('economy.clear_drops 不对');
    for (const [role, d] of Object.entries(e!.clear_drops!))
      if (!isId(role) || !isMap(d) || !isId(d.item) || !count(d.amount, 1, 99) || !count(d.energy, 0, 1000) || !count(d.max_objects, 1, 8192))
        fail(`economy.clear_drops.${role} 不对`);
  }
  if (!isMap(e!.blueprints)) fail('economy.blueprints 缺失');
  // SEN-C-776：每种建筑一张，键是建筑类型；开局就有的不写等级。
  for (const [id, b] of Object.entries(e!.blueprints))
    if (!Object.hasOwn(buildings, id) || !isMap(b) || (b.start !== undefined && typeof b.start !== 'boolean')
      || (b.min_level !== undefined && (!count(b.min_level, 1, MAX_FARM_LEVEL) || b.start))) fail(`economy.blueprints.${id} 不对`);
  const rep = e!.repeat;
  if (rep !== undefined && (!isMap(rep) || typeof rep.mult !== 'number' || !Number.isFinite(rep.mult) || rep.mult < 1 || rep.mult > 4
    || !Array.isArray(rep.exempt) || !rep.exempt.every(t => Object.hasOwn(buildings, t)))) fail('economy.repeat 不对');
  const dem = e!.demolish;
  const share = (v: unknown) => typeof v === 'number' && Number.isFinite(v) && v >= 0 && v <= 1;
  if (dem !== undefined && (!isMap(dem) || !share(dem.refund) || (dem.sapling !== undefined && !share(dem.sapling))))
    fail('economy.demolish 不对');
  // SEN-C-818：锁定上限 1–99999。
  if (e!.lock_max !== undefined && !count(e!.lock_max, 1, 99_999)) fail('economy.lock_max 不对');
  // SEN-C-778：每个摊至少卖一样、都在 buy_prices 里、一样东西只在一个摊上；限量 1–999 个、只限这个摊卖的东西。
  if (e!.shops !== undefined) {
    if (!isMap(e!.shops)) fail('economy.shops 不对');
    const sold = new Set<string>();
    for (const [id, shop] of Object.entries(e!.shops!)) {
      const where = `economy.shops.${id}`;
      if (!isId(id) || id === MARKET_SHOP || !isMap(shop) || !Array.isArray(shop.goods) || !shop.goods.length) fail(`${where} 不对`);
      for (const item of shop.goods) {
        if (!isId(item) || !Object.hasOwn(e!.buy_prices, item) || sold.has(item)) fail(`${where}.goods ${String(item)} 不对`);
        sold.add(item);
      }
      if (shop.daily !== undefined) {
        if (!isMap(shop.daily)) fail(`${where}.daily 不对`);
        for (const [item, n] of Object.entries(shop.daily!))
          if (!shop.goods.includes(item) || !count(n, 1, 999)) fail(`${where}.daily.${item} 不对`);
      }
    }
  }
}

/**
 * SEN-C-825（R15 按批买）：这一种动物你现在有 have 只时下一次买的那一批：几只（count）、整批的金币和饲料、买来的样子（animals，
 * 第 n 只取 buy.animals[(n − 2) % 长度]，没写按 livestock.animals 轮）、要的养殖等级（ranching，没有为 0）。规则不让买（没有 buy）、
 * 已到名额时为 null。
 * - have 为 0：第一只（buy.first，一只一批），样子取 buy.animals 第一个（没写取 animals 第一个），等级看 livestock.open；没有 first 为 null。
 * - 否则是第 have + 1 只所在的那一批。只有不按批买过的老存档（SEN-C-825 之前一只一只买的）会停在一批中间：这时买下这一批剩下的几只，
 *   金币和饲料按剩下的只数占这一批的比例取（四舍五入），整批合计不变。
 */
export function nextAnimals(l: LivestockRule, have: number): { count: number; coins: number; feed: number; animals: string[]; ranching: number } | null {
  const buy = l.buy;
  if (!buy || have >= buy.max) return null;
  const looks = buy.animals ?? l.animals;
  if (have < 1) return buy.first ? { count: 1, coins: buy.first.coins, feed: buy.first.feed, animals: [looks[0]], ranching: l.open?.ranching ?? 0 } : null;
  const at = buy.batches.findIndex(b => b.to > have);
  if (at < 0) return null;
  const batch = buy.batches[at];
  const size = batch.to - (at ? buy.batches[at - 1].to : 1);
  const count = batch.to - have;
  const share = (n: number) => count === size ? n : Math.floor(n * count / size + 0.5 + 1e-9);
  const animals = Array.from({ length: count }, (_, i) => looks[(have + i - 1) % looks.length]);
  return { count, coins: share(batch.coins), feed: share(batch.feed), animals, ranching: batch.ranching ?? 0 };
}

/**
 * SEN-C-816：这一种动物的名额（按人算，所有棚里的加背包里的；buy.max，不卖动物的按开局带的只数）。
 * 一座棚住得下几只另看这座的等级（SEN-C-795 houseCapacity）。
 */
export function animalQuota(l: LivestockRule): number {
  return l.buy?.max ?? l.animals.length;
}

/**
 * SEN-C-777（R20）：这个农场打一桶水能浇几格：背包里有大水壶（watering.big）、洒水器（watering.sprinkler，SEN-C-830）的按其中最多的，
 * 否则 pail_uses。
 */
export function pailUses(rules: ParcelRules, bag: Record<string, number>): number {
  let uses = rules.watering.pail_uses;
  for (const can of [rules.watering.big, rules.watering.sprinkler]) if (can && (bag[can.item] ?? 0) > 0) uses = Math.max(uses, can.uses);
  return uses;
}

/** SEN-C-830（R20）：背包里有水泵水管（watering.pump）：浇水不用桶里的水。 */
export const hasPump = (rules: ParcelRules, bag: Record<string, number>): boolean =>
  Boolean(rules.watering.pump) && (bag[rules.watering.pump!.item] ?? 0) > 0;

/** SEN-C-795：养殖建筑最高几级（一级加 levels 的项数不超过它）。 */
export const MAX_HOUSE_LEVEL = 9;

/** SEN-C-795：存档里一座养殖建筑的等级：没有（老存档、新盖的）或不成形按 1；超过规则里最高一级按最高一级。 */
export function houseLevelOf(l: LivestockRule, b: { level?: unknown }): number {
  const v = b.level;
  const n = Number.isInteger(v) && (v as number) >= 1 ? v as number : 1;
  return Math.min(n, 1 + (l.levels?.length ?? 0));
}

/** SEN-C-795（细则 3）：level 级的这一座住得下几只。 */
export function houseCapacity(l: LivestockRule, level: number): number {
  if (level >= 2 && l.levels?.[level - 2]) return l.levels[level - 2].capacity;
  return l.capacity ?? l.buy?.max ?? Math.max(1, l.animals.length);
}

/** SEN-C-795（细则 6）：level 级的这一座的产物多几成（百分数；一级 0）。 */
export function houseBonus(l: LivestockRule, level: number): number {
  return level >= 2 && l.levels?.[level - 2] ? l.levels[level - 2].bonus_percent : 0;
}

/** SEN-C-795：level 级的一座再升一级的规则；已经最高或不能升为 null。 */
export function nextHouseLevel(l: LivestockRule, level: number): HouseLevelRule | null {
  return l.levels?.[level - 1] ?? null;
}

/** SEN-C-795（细则 8、拍板 3 ②）：一座从一级升到 level 级一共花的金币和材料（照 R17 表，按这座的等级算，不另记）。 */
export function upgradesCost(l: LivestockRule, level: number): { coins: number; materials: Record<string, number> } {
  const out = { coins: 0, materials: {} as Record<string, number> };
  for (const v of (l.levels ?? []).slice(0, Math.max(0, level - 1))) {
    out.coins += v.coins;
    for (const [item, n] of Object.entries(v.materials)) out.materials[item] = (out.materials[item] ?? 0) + n;
  }
  return out;
}

/** 从 level 级升到下一级的规则；已经是配置里最高一级时为 null。 */
export function nextFarmLevel(rules: ParcelRules, level: number): FarmLevelRule | null {
  return rules.farm_levels.find(l => l.level === level + 1) ?? null;
}

/**
 * level 级时这类建筑最多几栋：buildings.<类>.max（不写为 MAX_BUILDINGS），到了某一级的 buildings 写了它就按那一级的
 * （C-152 的井 1/2/3 口，SEN-C-776 R23 起井不再随等级，规则里不写）。
 */
export function buildingMax(rules: ParcelRules, type: string, level: number): number {
  let most = rules.buildings[type].max ?? MAX_BUILDINGS;
  for (const l of rules.farm_levels) if (l.level <= level && l.buildings && Object.hasOwn(l.buildings, type)) most = l.buildings[type];
  return most;
}

/** C-290：清掉 role 这一类院子杂物的掉落；没配（或没报种类）返回 null。 */
export function clearDropOf(rules: ParcelRules, role: string | undefined): ClearDrop | null {
  const drops = rules.economy.clear_drops;
  return role !== undefined && drops && Object.hasOwn(drops, role) ? drops[role] : null;
}

/** 模型名对应的外围物件类别（tree / flower / rock）；不可采的模型返回 null。 */
export function gatherSourceOf(rules: ParcelRules, model: string): GatherSource | null {
  for (const src of Object.values(rules.economy.gather.sources)) if (src.models.includes(model)) return src;
  return null;
}

export function loadParcelRules(contentDir: string): ParcelRules {
  return loadPublishedRules(contentDir).rules;
}

/**
 * C-750 规则下发：客户端拿到的规则表。version 是规则文件原样字节的 SHA-256（十六进制）：包里那份没改过时，客户端算出的
 * 和这里一样，不用下载；改了任何一个字也换一个版本。text 是文件原文，原样发给客户端；服务端判定用同一份解析出的 rules。
 */
export interface PublishedRules {
  version: string;
  text: string;
}

export const rulesVersionOf = (text: string): string => createHash('sha256').update(text, 'utf8').digest('hex');

/** 规则文件读一次：解析出服务端判定用的规则，同一份原文和版本号给客户端（C-750）。不合法就抛错，进程不启动。 */
export function loadPublishedRules(contentDir: string): { rules: ParcelRules; published: PublishedRules } {
  const text = readFileSync(path.join(contentDir, RULES_FILE), 'utf8');
  return { rules: parseParcelRules(JSON.parse(text)), published: { version: rulesVersionOf(text), text } };
}

/** 没有规则文件原文时（测试、只传规则对象的 QA 服务）：按规则对象序列化一份发出去，版本号按这份算。 */
export function publishRules(rules: ParcelRules): PublishedRules {
  const text = JSON.stringify(rules);
  return { version: rulesVersionOf(text), text };
}

/** 数据集所属社区；未登记的数据集返回 null。 */
export function communityOf(rules: ParcelRules, dataset: string): string | null {
  return rules.communities.find(c => c.datasets.includes(dataset))?.id ?? null;
}

/**
 * 认领能否从数据集 from 换到 to（C-136，Q-168 rebase）：两个都已登记、同属一个社区，且 to 比 from 新。
 * 新旧按社区 datasets 里的先后：后登记的是新版本（发新数据集时追加在末尾）。只能往新换，不能换回旧的。
 */
export function isNewerDataset(rules: ParcelRules, from: string, to: string): boolean {
  const c = rules.communities.find(x => x.datasets.includes(from));
  return Boolean(c) && c!.datasets.indexOf(to) > c!.datasets.indexOf(from);
}
