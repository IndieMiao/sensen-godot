/**
 * 动态农场第 4 批（SEN-C-777；方案最终版 SEN-C-748 attachment-8902 第 8 节 R18–R22、第 11 节 R37，所有者 SEN-Q-1201 选 A；做法见
 * docs/plans/C-777.md）：加工、制造和离线。数值都在规则表 processing 段（dynamic_farm.json），这里只有算法。
 *
 * - 加工（R18、R19）：processing.buildings 里的建筑类型（7 种加工建筑和工作台）各有一个队列，排在建筑自己身上（BuildingState.jobs，
 *   随地块走，plots.ts）。process 在一座加工建筑里排 count 件配方 recipe：扣原料（每件 items），接在队尾一件接一件做，每件 seconds 秒。
 *   排的那一刻就算好每件的完工时刻，你不在也照做（R37“离线照做”），不用结算。配方要这座建筑的技能（烹饪或制造）开了、到配方的等级。
 * - 排队上限（R22）：排下去以后，这座建筑的活从现在起算不超过 queue_hours（10）小时；买了加工排队上限（upgrades.queue）是 16 小时，
 *   一次买、所有加工建筑都生效（buy_farm_upgrade，在 Scott 处，记进存档 farm_upgrades，跟人走）。
 * - 收货（collect_goods）：做好的件按队列先后进背包，每件给这座建筑的技能经验：xp.base（2），每 xp.per_seconds（1,800 秒）机时再加 1
 *   （R5），内容等级是配方的等级（R3 衰减，skills.ts）；第一次做这个配方另给 first_xp（R2，记号 make:配方）。没做好的留在队里。
 * - 拆掉（farm.ts demolish，save_layout）：做好的照收货进背包，正在做的那件没了，还没开始的退原料（demolishJobs）。换数据集（rebaseFarm）：
 *   做好的进背包（不给经验），没做好的退原料。
 * - 工作台（R20）：crafts 里的东西在 crafts_at 那类建筑当场做（规则没写机时）：工具、鱼笼、豌豆鱼饵。要农场到 min_level、制造到 crafting，
 *   扣材料、进背包，给 xp 点制造经验（内容等级 crafting，第一次另给 first_xp，记号 craft:编号）。写了 nth 的是第几件（工具 1，鱼笼 1–3）：
 *   一次一件，只做一次、经验只给一次。SEN-C-830（V-2898 第 2 条）：做没做过看首次制作记录（skills.firsts 里的 craft:编号），不看背包件数，
 *   工具以后离开背包也不能再做；第 n 件要先做过第 n − 1 件。C-830 以前的存档背包里有的也算做过。
 * - 工具的效果（R20，SEN-C-830）：镰刀、撒种袋、洒水器一按几格见 tools；大水壶、洒水器一桶几格、水泵水管不用桶里的水见 rules.ts watering；
 *   喂料桶见 feeding（energy.ts feedEnergy）；金铃项圈见 sell_bonus（kitchen.ts sellPrice）；珍珠钓竿见 fishing.coin_bonus
 *   （SEN-C-846，fishing.ts castCoins）。
 * - 自动喂料器（R37）：upgrades.feeder 买了以后，写了 trough_hours 的饲料槽按 feeder.hours（16）小时算（rules.ts troughCap）。
 * - 码头鱼笼（R20、R37，最终版第 8 节“鱼笼最多 3 个，放码头，装 1 个鱼饵，8 小时收 3 条鱼”）：背包里有几个鱼笼（traps.item）就有几格，
 *   在码头 set_trap 一格：扣 1 个鱼饵（traps.bait），这一刻就定下它的 fish 条鱼（钓鱼等级到了、不要竿饵的鱼里，每条按服务端随机数
 *   均匀挑），seconds（8 小时）后 collect_trap 收进背包；每条给钓鱼 traps.xp（4），内容等级按能挑到的鱼里最高的（R3“鱼笼按你现在能去的
 *   最高钓点”）。钓鱼农场 2 级开。存档 traps（跟人走，鱼笼在码头）：每格一项 {set_at, fish}，空格为 null。
 *   SEN-C-857：正式服的“服务端随机数”是存档钥匙的掷数 trap:<第几次放鱼笼>:<第几条>（farm.ts、rolls.ts，存档 trap_sets 数第几次），
 *   整批失败后重发同一批得到同样的鱼。
 * 客户端 modules/dynamic_farm/parcel_processing.gd 照同一套算；共用用例 tests/dynamic_farm/fixtures/processing_cases.json。
 */
import type { BuildingState, ParcelFarmState } from './farm.js';
import { earn, openRefusal, skillLevel, skillShort, skillsOf, SKILLS, type SkillId } from './skills.js';
import { isRare } from './rare.js';
import type { ParcelRules } from './rules.js';

/** 加工记哪个技能（R1：食品加工归烹饪，织布、工作台归制造）。 */
export const PROCESSING_SKILLS = ['cooking', 'crafting'] as const;
export type ProcessingSkill = typeof PROCESSING_SKILLS[number];
/** 在 Scott 处买的两样（R22）：加工排队上限、自动喂料器。 */
export const FARM_UPGRADES = ['queue', 'feeder'] as const;
export type FarmUpgrade = typeof FARM_UPGRADES[number];
/** 一条 process / craft 最多几件；一座建筑的队里最多几项（每项是连着的同一个配方）。 */
export const MAX_PROCESS_COUNT = 999;
export const MAX_JOBS = 400;

/** 一个加工配方：在哪类建筑做、每件扣的原料、每件几秒、要这座建筑的技能几级。配方编号就是做出来的物品编号，一次一件。 */
export interface ProcessRecipe { building: string; items: Record<string, number>; seconds: number; level: number }
/** 工作台上当场做的一样东西：item（不写为编号本身）、材料、要农场几级和制造几级、给几点制造经验；nth 是第几件（见文件头）。 */
export interface CraftRule { item?: string; items: Record<string, number>; min_level: number; crafting: number; xp: number; nth?: number }
/** 在 Scott 处买的一样升级：买了以后是几小时；金币、材料、要农场几级和哪些技能几级。 */
export interface FarmUpgradeRule { hours: number; coins: number; items: Record<string, number>; min_level: number; skills?: Partial<Record<SkillId, number>> }
export interface ProcessingRules {
  /** 一座加工建筑排的活从现在起最多几小时（没买排队上限）。 */
  queue_hours: number;
  /** 收一件给的经验：base，每 per_seconds 秒机时再加 1。 */
  xp: { base: number; per_seconds: number };
  /** 加工建筑类型 → 记哪个技能。 */
  buildings: Record<string, ProcessingSkill>;
  recipes: Record<string, ProcessRecipe>;
  /** 工作台的建筑类型（crafts 在这里做）；没有就做不了。 */
  crafts_at?: string;
  crafts?: Record<string, CraftRule>;
  upgrades?: Partial<Record<FarmUpgrade, FarmUpgradeRule>>;
  /**
   * 工作台做的范围工具（R20）：harvest 是镰刀（范围镰刀 3 格、Ⅱ 4 格、铜 5 格、金 9 格），sow 是撒种袋（3 格），water 是洒水器（SEN-C-830：
   * 点中那格为中心的 3×3，9 格）；背包里有就一按做这么多格，用最好的那一件。服务端不看它：客户端把一按拆成这么多条 harvest / sow / water
   * 命令一起发（每格照常校验、照常扣体力和桶里的水）。
   */
  tools?: Partial<Record<ToolVerb, { item: string; cells: number }[]>>;
  /** SEN-C-830（R20 喂料桶“一次喂同一棚的 3 只”）：背包里有 item 时往饲料槽加的每 portions 份只花一份的体力（energy.ts feedEnergy）。 */
  feeding?: { item: string; portions: number };
  /** SEN-C-830（R20 金铃项圈“牛奶售价 +15%”）：背包里有 item 时 goods 卖给 Jasmine 每件加 percent%（kitchen.ts sellPrice）。 */
  sell_bonus?: { item: string; goods: string[]; percent: number }[];
  /** 码头鱼笼：哪件物品是鱼笼、装哪种鱼饵、几秒收、一次几条、每条几点钓鱼经验（见文件头）。没有这一项等于没有鱼笼。 */
  traps?: { item: string; bait: string; seconds: number; fish: number; xp: number };
}
/** 范围工具管的命令（tools 的键）。 */
export const TOOL_VERBS = ['harvest', 'sow', 'water'] as const;
export type ToolVerb = typeof TOOL_VERBS[number];
/** 码头上放下的一个鱼笼：放下的时刻、定下的鱼。 */
export interface TrapState { set_at: number; fish: string[] }
/** 一个人最多几个鱼笼格。 */
export const MAX_TRAPS = 8;
/**
 * 一座加工建筑队里的一项：配方 recipe 做 count 件，每件 seconds 秒（排的时候照规则记下，以后改规则不影响已排的），
 * 从 start_at 起一件接一件；items 是每件扣的原料（换数据集退原料用）。
 */
export interface JobState { recipe: string; count: number; seconds: number; start_at: number; items: Record<string, number> }

export type ProcessingCommand =
  | { type: 'process'; building: number; recipe: string; count: number }
  | { type: 'collect_goods'; building: number }
  | { type: 'craft'; building: number; craft: string; count: number }
  | { type: 'buy_farm_upgrade'; upgrade: string }
  | { type: 'set_trap' | 'collect_trap'; trap: number };
export const PROCESSING_COMMANDS = ['process', 'collect_goods', 'craft', 'buy_farm_upgrade', 'set_trap', 'collect_trap'] as const;

type Refusal = { code: string; detail?: Record<string, unknown> };

const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const MAX_ID = 2 ** 31 - 1;

/** processing 的边界（parseParcelRules 里调用，在 buildings、skills 之后）。没有这一项等于不能加工。 */
export function parseProcessingRules(r: ParcelRules, fail: (what: string) => never): void {
  const p = r.processing;
  if (p === undefined) return;
  const items = (v: unknown, at: string) => {
    if (!isMap(v) || !Object.keys(v).length || Object.keys(v).length > 8) fail(`${at} 不对`);
    for (const [item, n] of Object.entries(v as Record<string, unknown>)) if (!isId(item) || !count(n, 1, 999)) fail(`${at}.${item} 不对`);
  };
  if (!isMap(p) || !count(p.queue_hours, 1, 24 * 7) || !isMap(p.xp) || !count(p.xp.base, 0, 1000) || !count(p.xp.per_seconds, 60, 86_400)
    || !isMap(p.buildings) || !isMap(p.recipes) || !Object.keys(p.recipes).length) fail('processing 不对');
  for (const [type, skill] of Object.entries(p.buildings))
    if (!Object.hasOwn(r.buildings, type) || !(PROCESSING_SKILLS as readonly string[]).includes(skill) || r.buildings[type].livestock
      || r.buildings[type].fruit) fail(`processing.buildings.${type} 不对`);
  for (const [id, rec] of Object.entries(p.recipes)) {
    if (!isId(id) || !isMap(rec) || !Object.hasOwn(p.buildings, rec.building) || !count(rec.seconds, 1, 86_400) || !count(rec.level, 1, 99))
      fail(`processing.recipes.${id} 不对`);
    items(rec.items, `processing.recipes.${id}.items`);
    if (Object.hasOwn(rec.items, id)) fail(`processing.recipes.${id} 用自己做原料`);
  }
  if (p.crafts_at !== undefined && !Object.hasOwn(p.buildings, p.crafts_at)) fail('processing.crafts_at 不对');
  if (p.crafts !== undefined) {
    if (!isMap(p.crafts) || p.crafts_at === undefined) fail('processing.crafts 不对');
    for (const [id, c] of Object.entries(p.crafts!)) {
      if (!isId(id) || !isMap(c) || (c.item !== undefined && !isId(c.item)) || !count(c.min_level, 1, 99) || !count(c.crafting, 1, 99)
        || !count(c.xp, 0, 10_000) || (c.nth !== undefined && !count(c.nth, 1, 99))) fail(`processing.crafts.${id} 不对`);
      items(c.items, `processing.crafts.${id}.items`);
    }
  }
  if (p.tools !== undefined) {
    if (!isMap(p.tools)) fail('processing.tools 不对');
    for (const [verb, list] of Object.entries(p.tools))
      if (!(TOOL_VERBS as readonly string[]).includes(verb) || !Array.isArray(list) || !list.length
        || !list.every(t => isMap(t) && isId(t.item) && count(t.cells, 2, 9))) fail(`processing.tools.${verb} 不对`);
  }
  if (p.feeding !== undefined && (!isMap(p.feeding) || !isId(p.feeding.item) || !count(p.feeding.portions, 2, 99))) fail('processing.feeding 不对');
  if (p.sell_bonus !== undefined) {
    if (!Array.isArray(p.sell_bonus)) fail('processing.sell_bonus 不对');
    for (const [i, b] of p.sell_bonus.entries())
      if (!isMap(b) || !isId(b.item) || !Array.isArray(b.goods) || !b.goods.length
        || !b.goods.every(g => isId(g) && Object.hasOwn(r.economy?.sell_prices ?? {}, g)) || !count(b.percent, 1, 1000))
        fail(`processing.sell_bonus.${i} 不对`);
  }
  if (p.traps !== undefined) {
    const t = p.traps;
    if (!isMap(t) || !isId(t.item) || !isId(t.bait) || !count(t.seconds, 60, 7 * 86_400) || !count(t.fish, 1, 20) || !count(t.xp, 0, 1000))
      fail('processing.traps 不对');
  }
  if (p.upgrades !== undefined) {
    if (!isMap(p.upgrades)) fail('processing.upgrades 不对');
    for (const [u, rule] of Object.entries(p.upgrades)) {
      if (!(FARM_UPGRADES as readonly string[]).includes(u) || !isMap(rule) || !count(rule.hours, 1, 24 * 7) || !count(rule.coins, 0, 1_000_000)
        || !count(rule.min_level, 1, 99)) fail(`processing.upgrades.${u} 不对`);
      items(rule.items, `processing.upgrades.${u}.items`);
      if (rule.skills !== undefined && (!isMap(rule.skills)
        || !Object.entries(rule.skills).every(([s, n]) => (SKILLS as readonly string[]).includes(s) && count(n, 1, 99)))) fail(`processing.upgrades.${u}.skills 不对`);
    }
  }
}

/** 存档里一座建筑的队；没有或不成形的项丢掉（原料已扣）。返回新数组；不是数组为 undefined。 */
export function jobsOf(raw: unknown): JobState[] | undefined {
  if (!Array.isArray(raw)) return undefined;
  return raw.filter((j): j is JobState => isMap(j) && isId(j.recipe) && count(j.count, 1, MAX_PROCESS_COUNT) && count(j.seconds, 1, 86_400)
    && Number.isFinite(j.start_at) && isMap(j.items) && Object.entries(j.items).every(([item, n]) => isId(item) && count(n, 1, 999)))
    .slice(0, MAX_JOBS).map(j => structuredClone(j));
}

/** 这一项最后一件的完工时刻。 */
export const jobEnd = (j: JobState): number => j.start_at + j.count * j.seconds * 1000;
/** 到 now 这一项做好了几件。 */
export const jobDone = (j: JobState, now: number): number => Math.max(0, Math.min(j.count, Math.floor((now - j.start_at) / (j.seconds * 1000))));
/** 这座建筑的队什么时候做完（空队为 now）。 */
export const queueEnd = (b: BuildingState, now: number): number => (b.jobs ?? []).reduce((t, j) => Math.max(t, jobEnd(j)), now);
/** 下一件做好的时刻；都做好了或空队为 null。 */
export function nextReadyAt(b: BuildingState, now: number): number | null {
  for (const j of b.jobs ?? []) if (jobDone(j, now) < j.count) return j.start_at + (jobDone(j, now) + 1) * j.seconds * 1000;
  return null;
}
/** 这座建筑里做好了等着收的件数。 */
export const goodsReady = (b: BuildingState, now: number): number => (b.jobs ?? []).reduce((n, j) => n + jobDone(j, now), 0);

/** 存档里的鱼笼格；不成形的格按空的读。返回新数组；不是数组为 undefined。 */
export function trapsOf(raw: unknown): (TrapState | null)[] | undefined {
  if (!Array.isArray(raw)) return undefined;
  return raw.slice(0, MAX_TRAPS).map(t => isMap(t) && Number.isFinite(t.set_at) && Array.isArray(t.fish) && t.fish.length <= 20 && t.fish.every(isId)
    ? { set_at: t.set_at as number, fish: [...t.fish] as string[] } : null);
}

/**
 * 鱼笼能捕到的鱼（R20）：钓鱼规则里有、钓鱼等级到了这条鱼的等级（skills.fishing.fish）、不要竿和饵（fishing.fish_needs）的鱼，按钓鱼规则的先后。
 */
export function trapPool(rules: ParcelRules, s: ParcelFarmState): string[] {
  const f = rules.fishing;
  if (!f) return [];
  const level = skillLevel(rules, s, 'fishing');
  return Object.keys(f.fish).filter(fish => (rules.skills?.fishing.fish[fish] ?? 1) <= level && !f.fish_needs?.[fish]);
}

/** 这一样升级买过没有。 */
export const hasFarmUpgrade = (s: ParcelFarmState, u: FarmUpgrade): boolean => Object.hasOwn(s.farm_upgrades ?? {}, u);
/** 存档里买过的升级；不成形的条目丢掉。返回新对象；没有一项为 undefined。 */
export function farmUpgradesOf(raw: unknown): Record<string, number> | undefined {
  if (!isMap(raw)) return undefined;
  const kept = Object.entries(raw).filter(([u, at]) => (FARM_UPGRADES as readonly string[]).includes(u) && Number.isFinite(at));
  return kept.length ? Object.fromEntries(kept) as Record<string, number> : undefined;
}

/** 一座加工建筑排的活最多几小时（R22）：买了排队上限按它的 hours。 */
export function queueHours(rules: ParcelRules, s: ParcelFarmState): number {
  const p = rules.processing!;
  const up = p.upgrades?.queue;
  return up && hasFarmUpgrade(s, 'queue') ? up.hours : p.queue_hours;
}

/** 写了 trough_hours 的饲料槽装几小时（R37）：买了自动喂料器按它的 hours。 */
export function troughHours(rules: ParcelRules, s: ParcelFarmState, base: number | undefined): number | undefined {
  const up = rules.processing?.upgrades?.feeder;
  return base !== undefined && up && hasFarmUpgrade(s, 'feeder') ? up.hours : base;
}

/** 收一件 recipe 的基础经验（R5）：base，每 per_seconds 秒机时加 1。 */
export function recipeXp(p: ProcessingRules, rec: ProcessRecipe): number {
  return p.xp.base + Math.floor(rec.seconds / p.xp.per_seconds);
}

/** 加工建筑这一类记哪个技能；不是加工建筑为 null。 */
export function workshopSkill(rules: ParcelRules, type: string): ProcessingSkill | null {
  const b = rules.processing?.buildings;
  return b && Object.hasOwn(b, type) ? b[type] : null;
}

/** 一样 craft 做出来是什么物品。 */
export const craftItem = (id: string, c: CraftRule): string => c.item ?? id;

/** 这个农场哪块地上盖着这类建筑（SEN-C-779：别的地块的记在 other_buildings）。 */
const builtAnywhere = (s: ParcelFarmState, type: string): boolean =>
  s.buildings.some(x => x.type === type) || Boolean(s.other_buildings?.includes(type));

/**
 * SEN-C-831（最终版 R18“日常委托和组合单开始要加工品”，等级不够做的不出）：这个农场现在做得出的加工品，按配方先后。做得出 = 哪块地上
 * 盖着它的加工建筑、这座建筑的技能开了并且到了配方的等级，每样原料都有来源：别的配方做的照这一条算，作物要种植到它的等级
 * （skills.farming），果子要盖着那种果树，动物产物要盖着出它的养殖建筑；规则里没有来源的（蜂蜜、鸭蛋……还没上线）都不算。
 * 客户端 parcel_processing.gd makeable_goods 同一套算。
 */
export function makeableGoods(rules: ParcelRules, s: ParcelFarmState): string[] {
  const p = rules.processing;
  if (!p) return [];
  const memo = new Map<string, boolean>();
  const sourced = (item: string, depth: number): boolean => {
    if (Object.hasOwn(p.recipes, item)) return depth < 8 && can(item, depth + 1);
    // SEN-C-780：拿稀有材料当种子的作物（金南瓜）不算有来源：金种子只靠低概率掉，委托不能指望它。
    if (Object.hasOwn(rules.crops, item)) return !isRare(rules, rules.crops[item].seed) && skillLevel(rules, s, 'farming') >= (rules.skills?.farming[item] ?? 1);
    return Object.entries(rules.buildings).some(([type, b]) => (b.fruit?.item === item || b.livestock?.product === item) && builtAnywhere(s, type));
  };
  const can = (id: string, depth: number): boolean => {
    const known = memo.get(id);
    if (known !== undefined) return known;
    const rec = p.recipes[id], skill = p.buildings[rec.building];
    const ok = builtAnywhere(s, rec.building) && !openRefusal(rules, s, skill) && skillLevel(rules, s, skill) >= rec.level
      && Object.keys(rec.items).every(x => sourced(x, depth));
    memo.set(id, ok);
    return ok;
  };
  return Object.keys(p.recipes).filter(id => can(id, 0));
}

/** 请求体里的加工命令只做形状检查；不是加工命令返回 undefined，形状不对返回 null。 */
export function parseProcessingCommand(c: Record<string, unknown>): ProcessingCommand | null | undefined {
  const building = () => count(c.building, 1, MAX_ID);
  switch (c.type) {
    case 'process':
      return building() && isId(c.recipe) && count(c.count, 1, MAX_PROCESS_COUNT)
        ? { type: 'process', building: c.building as number, recipe: c.recipe, count: c.count as number } : null;
    case 'collect_goods':
      return building() ? { type: 'collect_goods', building: c.building as number } : null;
    case 'craft':
      return building() && isId(c.craft) && count(c.count, 1, MAX_PROCESS_COUNT)
        ? { type: 'craft', building: c.building as number, craft: c.craft, count: c.count as number } : null;
    case 'buy_farm_upgrade':
      return typeof c.upgrade === 'string' && c.upgrade.length <= 64 ? { type: 'buy_farm_upgrade', upgrade: c.upgrade } : null;
    case 'set_trap': case 'collect_trap':
      return count(c.trap, 0, MAX_TRAPS - 1) ? { type: c.type, trap: c.trap as number } : null;
    default:
      return undefined;
  }
}

/**
 * 能不能在 b 里排 n 件 recipe，能排返回 null。先后：不是加工建筑 NOT_WORKSHOP、配方 UNKNOWN_RECIPE、不是这类建筑做的 WRONG_BUILDING
 * {building}、技能没开 CONDITION_NOT_MET {level, min_level, skill}、技能不到级 SKILL_LOW {skill, level, need}、队满 QUEUE_FULL
 * {hours, free_seconds}、原料按配方先后 NOT_ENOUGH {item, have, need}。客户端 parcel_processing.gd process_refusal 同序。
 */
export function processRefusal(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, recipe: string, n: number, now: number): Refusal | null {
  const p = rules.processing;
  const skill = workshopSkill(rules, b.type);
  if (!p || !skill) return { code: 'NOT_WORKSHOP', detail: { building: b.id } };
  const rec = Object.hasOwn(p.recipes, recipe) ? p.recipes[recipe] : undefined;
  if (!rec) return { code: 'UNKNOWN_RECIPE', detail: { recipe } };
  if (rec.building !== b.type) return { code: 'WRONG_BUILDING', detail: { building: rec.building } };
  const locked = openRefusal(rules, s, skill);
  if (locked) return locked;
  const level = skillLevel(rules, s, skill);
  if (level < rec.level) return { code: 'SKILL_LOW', detail: { skill, level, need: rec.level } };
  const hours = queueHours(rules, s);
  const free = Math.max(0, Math.floor((now + hours * 3_600_000 - queueEnd(b, now)) / 1000));
  if (rec.seconds * n > free || (b.jobs?.length ?? 0) >= MAX_JOBS) return { code: 'QUEUE_FULL', detail: { hours, free_seconds: free } };
  for (const [item, need] of Object.entries(rec.items)) {
    const have = s.bag[item] ?? 0;
    if (have < need * n) return { code: 'NOT_ENOUGH', detail: { item, have, need: need * n } };
  }
  return null;
}

/** 这座建筑现在最多还能排几件 recipe（队的时间和原料都算；排不了为 0）。“排满”用它。 */
export function processRoom(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, recipe: string, now: number): number {
  const rec = rules.processing?.recipes[recipe];
  if (!rec || processRefusal(rules, s, b, recipe, 1, now)) return 0;
  const free = Math.floor((now + queueHours(rules, s) * 3_600_000 - queueEnd(b, now)) / 1000);
  let most = Math.min(MAX_PROCESS_COUNT, Math.floor(free / rec.seconds));
  for (const [item, need] of Object.entries(rec.items)) most = Math.min(most, Math.floor((s.bag[item] ?? 0) / need));
  return Math.max(0, most);
}

/**
 * 收 b 里做好的件进背包（按队的先后），每件给经验；没做好的留着（做了一半的那项往后挪）。返回收了几件。就地修改 s 和 b。
 * withXp 为 false 时不给经验（换数据集）。
 */
export function collectGoods(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, now: number, withXp = true): number {
  const p = rules.processing;
  const skill = workshopSkill(rules, b.type);
  let got = 0;
  const left: JobState[] = [];
  for (const j of b.jobs ?? []) {
    const done = jobDone(j, now);
    if (done > 0) {
      s.bag[j.recipe] = (s.bag[j.recipe] ?? 0) + done;
      got += done;
      const rec = p?.recipes[j.recipe];
      if (withXp && p && skill && rec) for (let i = 0; i < done; i++) earn(rules, s, skill, recipeXp(p, rec), rec.level, `make:${j.recipe}`);
    }
    if (done < j.count) left.push({ ...j, count: j.count - done, start_at: j.start_at + done * j.seconds * 1000 });
  }
  if (left.length) b.jobs = left;
  else delete b.jobs;
  return got;
}

/**
 * 拆掉加工建筑时（farm.ts demolish，SEN-C-800 的 save_layout；照所有者 SEN-Q-1254 A“正在产的那份没了”）：做好的照收货进背包（给经验），
 * 正在做的那一件没了，还没开始的退每件的原料。就地修改 s，b 的队清掉。
 */
export function demolishJobs(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, now: number): void {
  collectGoods(rules, s, b, now);
  for (const [k, j] of (b.jobs ?? []).entries()) {
    const lost = k === 0 && j.start_at <= now ? 1 : 0;
    for (const [item, n] of Object.entries(j.items)) s.bag[item] = (s.bag[item] ?? 0) + n * (j.count - lost);
  }
  delete b.jobs;
}

/** 换数据集时：做好的件进背包（不给经验），没做好的退每件的原料。就地修改 s，b 的队清掉。 */
export function refundJobs(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, now: number): void {
  for (const j of b.jobs ?? []) {
    const done = jobDone(j, now);
    if (done > 0) s.bag[j.recipe] = (s.bag[j.recipe] ?? 0) + done;
    for (const [item, n] of Object.entries(j.items)) s.bag[item] = (s.bag[item] ?? 0) + n * (j.count - done);
  }
  delete b.jobs;
}

/**
 * SEN-C-830（V-2898 第 2 条）：写了 nth 的 craft 做过没有：首次制作记录里有 craft:编号，或背包里已有 nth 件（C-830 以前的存档）。
 * 客户端 parcel_processing.gd crafted 同一套。
 */
export function crafted(rules: ParcelRules, s: ParcelFarmState, craft: string): boolean {
  const c = rules.processing?.crafts?.[craft];
  if (!c || c.nth === undefined) return false;
  return skillsOf(s.skills).firsts.includes(`craft:${craft}`) || (s.bag[craftItem(craft, c)] ?? 0) >= c.nth;
}

/** 同一件物品的第 nth 件是哪个 craft（没有为 undefined）。 */
function nthCraft(rules: ParcelRules, item: string, nth: number): string | undefined {
  return Object.entries(rules.processing?.crafts ?? {}).find(([id, c]) => c.nth === nth && craftItem(id, c) === item)?.[0];
}

/**
 * 能不能在 b 里做 n 件 craft，能做返回 null。先后：不是工作台 NOT_WORKBENCH、UNKNOWN_CRAFT、制造没开 CONDITION_NOT_MET、农场不到级
 * CONDITION_NOT_MET {level, min_level}、制造不到级 SKILL_LOW、写了 nth 的一次一件 BAD_COUNT、做过了 ALREADY_OWNED {item}、
 * 前一件还没做 NEED_PREVIOUS {item, have, need}（have 是做过的件数）、材料 NOT_ENOUGH。客户端 craft_refusal 同序。
 */
export function craftRefusal(rules: ParcelRules, s: ParcelFarmState, b: BuildingState, craft: string, n: number): Refusal | null {
  const p = rules.processing;
  if (!p?.crafts || p.crafts_at !== b.type) return { code: 'NOT_WORKBENCH', detail: { building: b.id } };
  const c = Object.hasOwn(p.crafts, craft) ? p.crafts[craft] : undefined;
  if (!c) return { code: 'UNKNOWN_CRAFT', detail: { craft } };
  const locked = openRefusal(rules, s, 'crafting');
  if (locked) return locked;
  if (s.level < c.min_level) return { code: 'CONDITION_NOT_MET', detail: { level: s.level, min_level: c.min_level } };
  const level = skillLevel(rules, s, 'crafting');
  if (level < c.crafting) return { code: 'SKILL_LOW', detail: { skill: 'crafting', level, need: c.crafting } };
  const item = craftItem(craft, c);
  if (c.nth !== undefined) {
    if (n !== 1) return { code: 'BAD_COUNT', detail: { craft, max: 1 } };
    if (crafted(rules, s, craft)) return { code: 'ALREADY_OWNED', detail: { item } };
    // SEN-C-830：第 n 件要先做过第 n − 1 件（做过的件数按记录从第 1 件数起）。
    let made = 0;
    while (made < c.nth - 1) {
      const prev = nthCraft(rules, item, made + 1);
      if (prev === undefined || !crafted(rules, s, prev)) break;
      made++;
    }
    if (made < c.nth - 1) return { code: 'NEED_PREVIOUS', detail: { item, have: made, need: c.nth - 1 } };
  }
  for (const [x, need] of Object.entries(c.items)) {
    const have = s.bag[x] ?? 0;
    if (have < need * n) return { code: 'NOT_ENOUGH', detail: { item: x, have, need: need * n } };
  }
  return null;
}

/**
 * 能不能买这一样升级（在 Scott 处），能买返回 null。先后：UNKNOWN_UPGRADE、ALREADY_BUILT、农场不到级 CONDITION_NOT_MET {level, min_level}、
 * 技能 SKILL_LOW {skill, level, need}、材料 NOT_ENOUGH、金币 NOT_ENOUGH_COINS。客户端 upgrade_refusal 同序。
 */
export function farmUpgradeRefusal(rules: ParcelRules, s: ParcelFarmState, upgrade: string): Refusal | null {
  const rule = (FARM_UPGRADES as readonly string[]).includes(upgrade) ? rules.processing?.upgrades?.[upgrade as FarmUpgrade] : undefined;
  if (!rule) return { code: 'UNKNOWN_UPGRADE', detail: { upgrade } };
  if (hasFarmUpgrade(s, upgrade as FarmUpgrade)) return { code: 'ALREADY_BUILT', detail: { upgrade } };
  if (s.level < rule.min_level) return { code: 'CONDITION_NOT_MET', detail: { level: s.level, min_level: rule.min_level } };
  const short = skillShort(rules, s, rule.skills);
  if (short) return { code: 'SKILL_LOW', detail: short };
  for (const [item, need] of Object.entries(rule.items)) {
    const have = s.bag[item] ?? 0;
    if (have < need) return { code: 'NOT_ENOUGH', detail: { item, have, need } };
  }
  if (s.coins < rule.coins) return { code: 'NOT_ENOUGH_COINS', detail: { coins: s.coins, need: rule.coins } };
  return null;
}

const take = (bag: Record<string, number>, item: string, n: number): void => {
  bag[item] -= n;
  if (bag[item] <= 0) delete bag[item];
};

/**
 * 码头鱼笼的一条命令（就地改 s）。seed 给第 i 条鱼掷 0 到 2^32-1 的数（正式服是存档钥匙的掷数，见 farm.ts）。“人在码头”由客户端限定。
 * set_trap：钓鱼没开 CONDITION_NOT_MET、没有这一格 NO_TRAP {trap, owned}、这格放着 TRAP_SET {ready_at}、没鱼饵 NO_BAIT {item}、没鱼可捕
 * NO_FISH；collect_trap：TRAP_EMPTY、NOT_READY {ready_at}。客户端 parcel_processing.gd trap_command 同序。
 */
function trapCommand(rules: ParcelRules, s: ParcelFarmState, c: { type: 'set_trap' | 'collect_trap'; trap: number }, now: number,
  seed: (i: number) => number): Refusal | null {
  const t = rules.processing?.traps;
  if (!t) return { code: 'NO_TRAPS' };
  const traps = trapsOf(s.traps) ?? [];
  const slot = traps[c.trap] ?? null;
  if (c.type === 'set_trap') {
    const locked = openRefusal(rules, s, 'fishing');
    if (locked) return locked;
    const owned = s.bag[t.item] ?? 0;
    if (c.trap >= owned) return { code: 'NO_TRAP', detail: { trap: c.trap, owned } };
    if (slot) return { code: 'TRAP_SET', detail: { ready_at: slot.set_at + t.seconds * 1000 } };
    if (!((s.bag[t.bait] ?? 0) > 0)) return { code: 'NO_BAIT', detail: { item: t.bait } };
    const pool = trapPool(rules, s);
    if (!pool.length) return { code: 'NO_FISH' };
    take(s.bag, t.bait, 1);
    while (traps.length <= c.trap) traps.push(null);
    traps[c.trap] = { set_at: now, fish: Array.from({ length: t.fish }, (_, i) => pool[seed(i) % pool.length]) };
    s.traps = traps;
    return null;
  }
  if (!slot) return { code: 'TRAP_EMPTY', detail: { trap: c.trap } };
  if (now < slot.set_at + t.seconds * 1000) return { code: 'NOT_READY', detail: { ready_at: slot.set_at + t.seconds * 1000 } };
  const top = Math.max(1, ...trapPool(rules, s).map(fish => rules.skills?.fishing.fish[fish] ?? 1));
  for (const fish of slot.fish) {
    s.bag[fish] = (s.bag[fish] ?? 0) + 1;
    earn(rules, s, 'fishing', t.xp, top);
  }
  traps[c.trap] = null;
  while (traps.length && traps[traps.length - 1] === null) traps.pop();
  if (traps.length) s.traps = traps;
  else delete s.traps;
  return null;
}

/**
 * 执行一条加工命令（就地改 s，s 是 applyFarmCommands 里的副本）。成功返回 null，拒绝返回拒绝码。“人在建筑前”“在 Scott 那里”由客户端限定。
 * 都不花体力（R5）。码头鱼笼也在这里（trapCommand），seed 是给鱼掷数的服务端随机来源。
 */
export function processingCommand(rules: ParcelRules, s: ParcelFarmState, c: ProcessingCommand, now: number,
  seed: (i: number) => number = () => 0): Refusal | null {
  if (!rules.processing) return { code: 'NO_PROCESSING' };
  if ('trap' in c) return trapCommand(rules, s, c, now, seed);
  if (c.type === 'buy_farm_upgrade') {
    const refusal = farmUpgradeRefusal(rules, s, c.upgrade);
    if (refusal) return refusal;
    const rule = rules.processing.upgrades![c.upgrade as FarmUpgrade]!;
    for (const [item, n] of Object.entries(rule.items)) take(s.bag, item, n);
    s.coins -= rule.coins;
    s.farm_upgrades = { ...s.farm_upgrades, [c.upgrade]: now };
    return null;
  }
  const b = s.buildings.find(x => x.id === c.building);
  if (!b) return { code: 'NO_BUILDING', detail: { building: c.building } };
  switch (c.type) {
    case 'process': {
      const refusal = processRefusal(rules, s, b, c.recipe, c.count, now);
      if (refusal) return refusal;
      const rec = rules.processing.recipes[c.recipe];
      for (const [item, n] of Object.entries(rec.items)) take(s.bag, item, n * c.count);
      const jobs = b.jobs ?? [];
      const last = jobs[jobs.length - 1];
      // 接在队尾；队尾正好是同一个配方、同样的秒数和原料、并起来不超过一项的上限时并成一项（还是一件接一件）。
      if (last && last.recipe === c.recipe && last.seconds === rec.seconds && jobEnd(last) >= now && last.count + c.count <= MAX_PROCESS_COUNT
        && JSON.stringify(last.items) === JSON.stringify(rec.items)) last.count += c.count;
      else jobs.push({ recipe: c.recipe, count: c.count, seconds: rec.seconds, start_at: queueEnd(b, now), items: { ...rec.items } });
      b.jobs = jobs;
      return null;
    }
    case 'collect_goods': {
      if (!workshopSkill(rules, b.type)) return { code: 'NOT_WORKSHOP', detail: { building: b.id } };
      if (goodsReady(b, now) < 1) return { code: 'NOTHING_READY', detail: { ready_at: nextReadyAt(b, now) } };
      collectGoods(rules, s, b, now);
      return null;
    }
    case 'craft': {
      const refusal = craftRefusal(rules, s, b, c.craft, c.count);
      if (refusal) return refusal;
      const rule = rules.processing.crafts![c.craft];
      for (const [item, n] of Object.entries(rule.items)) take(s.bag, item, n * c.count);
      const item = craftItem(c.craft, rule);
      s.bag[item] = (s.bag[item] ?? 0) + c.count;
      for (let i = 0; i < c.count; i++) earn(rules, s, 'crafting', rule.xp, rule.crafting, `craft:${c.craft}`);
      // SEN-C-830：首次制作记录（没有技能规则时 earn 不记，这里补上），工具只做一次按它判断。
      const st = skillsOf(s.skills);
      if (!st.firsts.includes(`craft:${c.craft}`)) s.skills = { ...st, firsts: [...st.firsts, `craft:${c.craft}`] };
      return null;
    }
  }
}
