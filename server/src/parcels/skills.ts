/**
 * 动态农场第 1 批（SEN-C-754；所有者 SEN-Q-1201 选 A，规则按 C-748 最终版第 3–5、11 节，初值取打包的 skill-tables-v9.csv、
 * farm-levels-v9.csv）：9 个技能、每种行动攒各自技能的经验、统一经验衰减、卡在升级门槛上的技能不衰减再 ×3、开放顺序。
 * 数值都在规则表 skills 段（dynamic_farm.json），这里只有算法；农场升级要的技能等级在 farm_levels[].skills（farm.ts upgrade_farm）。
 *
 * - R1、R2：技能 SKILLS 9 个，每个按自己的经验表（list.<技能>.xp：到 2、3……级的累计经验）升级，最高 max_level（20，R11）；
 *   一个技能可以另有更低的上限（挖矿在矿洞上线前 5 级，list.mining.max_level）。经验到顶照攒，等级不再涨。
 * - R3 统一衰减：拿到的经验 = 基础经验 × 1 ÷ (1 + (差 ÷ decay)²)，差 = min(技能等级, 这个技能现在能做的最高内容) − 内容等级，
 *   小于 0 按 0。“现在能做的最高内容”是这个技能的来源里内容等级不超过技能等级、规则表里真有、这个农场现在拿得到的那些里最高的
 *   一档（新内容还没做、被农场等级、建筑、钓竿、厨房升级挡着的不算，最新那档不打折，见 contentLevels；SEN-C-853：要用的稀有材料现在
 *   没有来源的配方也不算，见 raresSourced）。
 * - R4：技能低于下一级农场升级要的等级（farm_levels[].skills）时按差 0 算，再 × stuck_mult（3），一样东西最多给基础的 3 倍。
 * - R2：第一次收某种作物、第一次做某道菜另给 first_xp（10），不衰减、不乘 3；记在 firsts（作物编号、cook:菜谱）。
 * - 经验带小数：存档里直接记小数（保留 3 位），显示取整（本卡对“按概率取整”的落法，期望值相同、没有随机，见 SEN-C-754#22）。
 * - 来源（衰减前的基础经验）：
 *   种植：收一格给这种作物播一格的体力（crops.<作物>.energy），内容等级 farming[作物]；浇水、开垦不给。
 *   养殖：捡起一份产物给 products[产物][1]，内容等级 products[产物][0]（蛋 3、牛奶 6、羊毛 6）；喂不给。
 *   采集、挖矿：花 1 点体力给 1 点；外围采集按 gather[类]（树、花归采集，石堆归挖矿），清院子杂物、刷出来的东西按清理类别
 *   clear[类]（杂草、灌木、树归采集，碎石归挖矿；LOCK-02 复议 SEN-Q-1231 / SEN-Q-1232：采集归采集、敲石块归挖矿）。
 *   钓鱼：钓上一条给 fishing.xp（8，现在只有码头一个钓点），内容等级 fishing.fish[鱼]；SEN-C-796 起按钓点：经验
 *   xp_by_level[钓点等级]、内容等级是钓点等级，“现在能做的最高内容”是现在能去的最高钓点（onLanded、contentLevels）。
 *   烹饪：出锅一道给 cooking.xp（10），每个玩家日前 cooking.daily 道（12），内容等级按菜谱档 cooking.tiers（一档 1、二档 3、三档 10）。
 *   披萨的经验和等级是披萨店自己的（SEN-C-753 pizza.ts），这里只有它的经验表给个人页显示；冶炼现在没有来源。
 *   SEN-C-777（R5）：加工（processing.ts）收一件给 2，每 30 分钟机时加 1，内容等级是配方的等级（食品加工记烹饪，织布、工作台记制造）；
 *   工作台当场做的工具、鱼笼、鱼饵给规则里的 xp，内容等级是它的制造等级。“现在能做”里算上建筑有了（或到了蓝图等级）的配方。
 * - R6 开放顺序：list.<技能>.open 是农场到几级开这个技能（种植、采集、挖矿、披萨 1；养殖、钓鱼 2；烹饪 3；制造 4；冶炼不写，
 *   等矿洞上线）；没到的 openRefusal 拒绝 CONDITION_NOT_MET {level, min_level, skill}。shown 是个人页从农场几级起显示
 *   （采集 5、挖矿 7），之前照攒经验、显示时一次补上。
 * 动态农场第 2 批（SEN-C-775）：果树每个果子给 fruit.xp（2）点种植经验，内容等级 fruit.farming（onFruit）；钓上一条按鱼的内容等级给
 * skills.fishing.xp_by_level；竿饵按钓鱼等级卖（goods.fishing），“现在能做”跟着看钓鱼等级。R2 升级礼物：level_gifts["技能:级"] 是升到
 * 这一级时放进背包的东西（攒经验跨过几级就给几份），没写的级不给；级数不超过这个技能的上限。
 * SEN-C-797：规则表里的礼物只放在第 5 节图谱上“什么都不开”的等级（清单见 SEN-C-797#6，所有者批在 SEN-Q-1300）。
 * SEN-C-780（R41）：onHarvest、onFruit（每个果子）、onPickUp、onGather、onClear 也是稀有材料的“一次”，按同一个内容等级掷（rare.ts rollRare）；
 * 钓鱼的那一次在 fishing.ts settle（咬钩后结算的一竿）。
 * 存档 skills = { xp: {技能: 累计经验}, firsts: [...], cook_day?, cooked_today? }，是在 v1 上追加的可选字段：没有时按都没攒过读。
 * 动态农场第 1 批按清档后的新档设计，不给旧存档迁移。客户端 modules/dynamic_farm/parcel_skills.gd 照同一套算。
 */
import { dayKey } from './energy.js';
import type { ParcelFarmState } from './farm.js';
import { blueprintLevel } from './blueprints.js';
import type { ParcelRules } from './rules.js';
import { basisPoints, isRare, rollRare, type RareRoll } from './rare.js';

export const SKILLS = ['farming', 'ranching', 'foraging', 'fishing', 'cooking', 'pizza', 'crafting', 'mining', 'smelting'] as const;
export type SkillId = typeof SKILLS[number];

export interface SkillDef {
  /** 农场到这一级开放（R6）；不写是还没开放（冶炼等矿洞上线）。 */
  open?: number;
  /** 个人页从农场几级起显示（采集 5、挖矿 7）；不写同 open。 */
  shown?: number;
  /** 这个技能最高几级（矿洞上线前挖矿 5）；不写为 skills.max_level。 */
  max_level?: number;
  /** 到 2、3……级的累计经验，严格递增，至少 max_level − 1 项。 */
  xp: number[];
}
export interface SkillRules {
  max_level: number;
  decay: number;
  stuck_mult: number;
  first_xp: number;
  list: Record<SkillId, SkillDef>;
  /** 作物 → 种植内容等级（第 5 节种植图谱）。 */
  farming: Record<string, number>;
  /** 动物产物 → [养殖内容等级, 捡一份的经验]。 */
  products: Record<string, [number, number]>;
  /** 外围采集的类（economy.gather.sources 的键）→ [技能, 内容等级]。 */
  gather: Record<string, [SkillId, number]>;
  /** 清院子杂物的类（economy.clear_drops 的键）→ [技能, 内容等级]。 */
  clear: Record<string, [SkillId, number]>;
  /** SEN-C-775：xp_by_level 是钓上一条按这条鱼的内容等级给的经验（码头 1 级 8 … 19 级 17），没写的等级按 xp。 */
  fishing: { xp: number; xp_by_level?: Record<string, number>; fish: Record<string, number> };
  cooking: { xp: number; daily: number; tiers: Record<string, number> };
  /** SEN-C-775（R2）：“技能:级” → 升到这一级时进背包的东西；没写的级不给。 */
  level_gifts?: Record<string, Record<string, number>>;
}
export interface SkillState {
  xp: Partial<Record<SkillId, number>>;
  /** 拿过第一次奖励的：作物编号、cook:菜谱。 */
  firsts: string[];
  /** 烹饪经验数到哪个玩家日、这一天出锅几道（每天前 daily 道给经验）。 */
  cook_day?: string;
  cooked_today?: number;
}

const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const real = (v: unknown, min: number, max: number): v is number => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;
const isSkill = (v: unknown): v is SkillId => typeof v === 'string' && (SKILLS as readonly string[]).includes(v);
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const MAX_XP = 1e9;
const DAY_RE = /^\d{4}-\d{2}-\d{2}$/;

/** skills 的边界（parseParcelRules 里调用）。没有这一项等于没有技能：不攒经验，升级不看技能。 */
export function parseSkillRules(r: ParcelRules, fail: (what: string) => never): void {
  const k = r.skills;
  if (k === undefined) return;
  if (!isMap(k) || !count(k.max_level, 1, 99) || !real(k.decay, 0.01, 100) || !real(k.stuck_mult, 1, 100) || !real(k.first_xp, 0, 10_000)
    || !isMap(k.list)) fail('skills 不对');
  for (const id of SKILLS) {
    const d = k.list[id];
    if (!isMap(d) || (d.open !== undefined && !count(d.open, 1, 99)) || (d.shown !== undefined && !count(d.shown, 1, 99))
      || (d.max_level !== undefined && !count(d.max_level, 1, k.max_level)) || !Array.isArray(d.xp) || d.xp.length < k.max_level - 1
      || !d.xp.every((x, i) => count(x, 1, 10_000_000) && (i === 0 || x > d.xp[i - 1]))) fail(`skills.list.${id} 不对`);
  }
  if (Object.keys(k.list).some(id => !isSkill(id))) fail('skills.list 有认不出的技能');
  const levels = (v: unknown, where: string) => {
    if (!isMap(v)) fail(`skills.${where} 不对`);
    for (const [id, n] of Object.entries(v as Record<string, unknown>)) if (!ID_RE.test(id) || !count(n, 1, 99)) fail(`skills.${where}.${id} 不对`);
  };
  levels(k.farming, 'farming');
  for (const id of Object.keys(k.farming)) if (!Object.hasOwn(r.crops, id)) fail(`skills.farming.${id} 不是作物`);
  if (!isMap(k.products)) fail('skills.products 不对');
  for (const [id, p] of Object.entries(k.products))
    if (!ID_RE.test(id) || !Array.isArray(p) || p.length !== 2 || !count(p[0], 1, 99) || !real(p[1], 0, 10_000)) fail(`skills.products.${id} 不对`);
  for (const where of ['gather', 'clear'] as const) {
    const m = k[where];
    if (!isMap(m)) fail(`skills.${where} 不对`);
    for (const [id, p] of Object.entries(m))
      if (!ID_RE.test(id) || !Array.isArray(p) || p.length !== 2 || !isSkill(p[0]) || !count(p[1], 1, 99)) fail(`skills.${where}.${id} 不对`);
  }
  if (!isMap(k.fishing) || !real(k.fishing.xp, 0, 10_000)) fail('skills.fishing 不对');
  levels(k.fishing.fish, 'fishing.fish');
  if (k.fishing.xp_by_level !== undefined) {
    if (!isMap(k.fishing.xp_by_level)) fail('skills.fishing.xp_by_level 不对');
    for (const [lv, n] of Object.entries(k.fishing.xp_by_level))
      if (!/^[1-9]\d?$/.test(lv) || !real(n, 0, 10_000)) fail(`skills.fishing.xp_by_level.${lv} 不对`);
  }
  if (!isMap(k.cooking) || !real(k.cooking.xp, 0, 10_000) || !count(k.cooking.daily, 0, 1000)) fail('skills.cooking 不对');
  if (!isMap(k.cooking.tiers)) fail('skills.cooking.tiers 不对');
  if (k.level_gifts !== undefined) {
    if (!isMap(k.level_gifts)) fail('skills.level_gifts 不对');
    for (const [key, items] of Object.entries(k.level_gifts as Record<string, unknown>)) {
      const parts = key.split(':');
      const [skill, lv] = parts;
      if (parts.length !== 2 || !isSkill(skill) || !/^([2-9]|[1-9]\d)$/.test(lv ?? '') || Number(lv) > skillCap(k, skill)
        || !isMap(items) || !Object.keys(items).length) fail(`skills.level_gifts.${key} 不对`);
      for (const [id, n] of Object.entries(items as Record<string, unknown>)) if (!ID_RE.test(id) || !count(n, 1, 999)) fail(`skills.level_gifts.${key}.${id} 不对`);
    }
  }
  for (const [tier, n] of Object.entries(k.cooking.tiers)) if (!/^[1-9]\d?$/.test(tier) || !count(n, 1, 99)) fail(`skills.cooking.tiers.${tier} 不对`);
}

/** 存档里的技能；没有或不成形的部分按没攒过读。返回新对象。 */
export function skillsOf(raw: unknown): SkillState {
  const out: SkillState = { xp: {}, firsts: [] };
  if (!isMap(raw)) return out;
  if (isMap(raw.xp)) for (const id of SKILLS) if (real(raw.xp[id], 0, MAX_XP)) out.xp[id] = raw.xp[id] as number;
  if (Array.isArray(raw.firsts)) out.firsts = [...new Set(raw.firsts.filter((x): x is string => typeof x === 'string' && x.length <= 80))];
  if (typeof raw.cook_day === 'string' && DAY_RE.test(raw.cook_day) && count(raw.cooked_today, 0, 1_000_000)) {
    out.cook_day = raw.cook_day;
    out.cooked_today = raw.cooked_today;
  }
  return out;
}

/** 这个技能的最高等级（R11 20 级；挖矿在矿洞上线前另有上限）。 */
export const skillCap = (k: SkillRules, id: SkillId): number => k.list[id].max_level ?? k.max_level;

/** 累计 xp 时在几级（1 起，不超过上限）。 */
export function levelOfXp(k: SkillRules, id: SkillId, xp: number): number {
  const table = k.list[id].xp;
  let level = 1;
  while (level < skillCap(k, id) && xp >= table[level - 1]) level += 1;
  return level;
}

export const skillXp = (s: ParcelFarmState, id: SkillId): number => skillsOf(s.skills).xp[id] ?? 0;

/** 技能等级；没有技能规则时 1。 */
export function skillLevel(rules: ParcelRules, s: ParcelFarmState, id: SkillId): number {
  return rules.skills ? levelOfXp(rules.skills, id, skillXp(s, id)) : 1;
}

const farmLevelOf = (s: ParcelFarmState): number => Number.isInteger(s.level) && s.level >= 1 ? s.level : 1;

/** 下一级农场升级要这个技能几级（R4、R10）；没有下一级或不要这个技能为 0。 */
export function gateOf(rules: ParcelRules, s: ParcelFarmState, id: SkillId): number {
  const next = rules.farm_levels.find(l => l.level === farmLevelOf(s) + 1);
  return next?.skills?.[id] ?? 0;
}

/**
 * 这件东西现在拿得到（R3 的“现在能做”）：背包里有，或者 Jasmine 卖、而且农场到了它的等级（钓具看 fishing.goods 的 min_level，
 * 种子看作物的 min_level；没写为 1）。
 */
function obtainable(rules: ParcelRules, s: ParcelFarmState, item: string, minLevel = 1): boolean {
  if ((s.bag?.[item] ?? 0) > 0) return true;
  if (!Object.hasOwn(rules.economy.buy_prices, item)) return false;
  const goods = rules.fishing?.goods?.[item];
  // SEN-C-775：竿饵还要钓鱼到级（goods.fishing）。
  if (goods?.fishing !== undefined && skillLevel(rules, s, 'fishing') < goods.fishing) return false;
  return farmLevelOf(s) >= Math.max(minLevel, goods?.min_level ?? 1);
}

/**
 * 产出 item 的养殖建筑这个农场有没有、能不能领它的蓝图（蓝图的 min_level 到了）。SEN-C-776：鸡舍蓝图开局就有（R25），
 * 养殖仍是农场 2 级开（R6），所以还要到养殖开放的等级。
 */
function producerOpen(rules: ParcelRules, s: ParcelFarmState, item: string): boolean {
  return Object.entries(rules.buildings).some(([type, b]) => b.livestock?.product === item
    && ((s.buildings ?? []).some(x => x.type === type)
      || farmLevelOf(s) >= Math.max(blueprintLevel(rules, type) ?? 1, rules.skills ? openLevel(rules, 'ranching') : 1)));
}

/**
 * 这个技能现在能做的来源各是几级内容（R3）：规则表里真有，而且没被农场等级、建筑、钓竿挡着——作物要种子在背包里或已到 Jasmine
 * 卖它的等级；动物产物要有那栋建筑或已到它蓝图的等级；鱼要钓得上（要的竿、饵在背包里或能买）；菜要菜谱的厨房升级已经买了。
 * 采集和挖矿的来源都在地上，都算。
 */
function contentLevels(rules: ParcelRules, s: ParcelFarmState, id: SkillId): number[] {
  const k = rules.skills!;
  switch (id) {
    case 'farming':
      // SEN-C-775：果树也是种植的内容：地上种着，或者农场到了它树苗开卖的等级。
      return [...Object.entries(k.farming).filter(([crop]) => Object.hasOwn(rules.crops, crop)
        && obtainable(rules, s, rules.crops[crop].seed, rules.crops[crop].min_level ?? 1)).map(([, n]) => n),
      ...Object.entries(rules.buildings).filter(([type, b]) => b.fruit && ((s.buildings ?? []).some(x => x.type === type)
        || (b.sapling !== undefined && farmLevelOf(s) >= b.sapling.min_level))).map(([, b]) => b.fruit!.farming)];
    case 'ranching': return Object.entries(k.products).filter(([item]) => producerOpen(rules, s, item)).map(([, p]) => p[0]);
    case 'foraging': case 'mining':
      return [...Object.values(k.gather), ...Object.values(k.clear)].filter(([skill]) => skill === id).map(([, n]) => n);
    case 'fishing': {
      const f = rules.fishing;
      if (!f) return [];
      const fish = Object.entries(k.fishing.fish).filter(([id]) => {
        if (!Object.hasOwn(f.fish, id)) return false;
        const need = f.fish_needs?.[id];
        return (!need?.rod || obtainable(rules, s, need.rod)) && (!need?.bait || obtainable(rules, s, need.bait));
      }).map(([, n]) => n);
      // SEN-C-796：有钓点时按钓点算——鱼竿够得着（5 级起碳素竿在背包里或能买）、它的新鱼有一条钓得上的钓点。
      if (!f.spots) return fish;
      return f.spots.filter(sp => (!sp.rod || obtainable(rules, s, sp.rod)) && fish.includes(sp.fishing)).map(sp => sp.fishing);
    }
    case 'cooking': {
      const bought = s.kitchen?.upgrades ?? {};
      const tiers = new Set(Object.values(rules.kitchen?.recipes ?? {})
        .filter(r => r.unlock === undefined || Object.hasOwn(bought, r.unlock)).map(r => String(r.tier)));
      return [...Object.entries(k.cooking.tiers).filter(([t]) => tiers.has(t)).map(([, n]) => n), ...workshopLevels(rules, s, 'cooking')];
    }
    case 'crafting': {
      // SEN-C-777：工作台上的东西要农场到级、有工作台（或到了它蓝图的等级）。
      const p = rules.processing;
      const bench = p?.crafts_at !== undefined && workshopOpen(rules, s, p.crafts_at);
      return [...workshopLevels(rules, s, 'crafting'),
        ...Object.values(bench ? p!.crafts ?? {} : {}).filter(c => farmLevelOf(s) >= c.min_level && raresSourced(rules, s, c.items))
          .map(c => c.crafting)];
    }
    default: return [];
  }
}

/** SEN-C-777：这类加工建筑这个农场有没有（地上盖着一座，或者到了它蓝图的等级）。 */
function workshopOpen(rules: ParcelRules, s: ParcelFarmState, type: string): boolean {
  return (s.buildings ?? []).some(x => x.type === type) || farmLevelOf(s) >= (blueprintLevel(rules, type) ?? Infinity);
}

/** SEN-C-777（R3）：记 skill 的加工配方里、建筑这个农场有的那些配方的等级（做中间品也算它自己的等级）。 */
function workshopLevels(rules: ParcelRules, s: ParcelFarmState, skill: SkillId): number[] {
  const p = rules.processing;
  if (!p) return [];
  return Object.values(p.recipes).filter(r => p.buildings[r.building] === skill && workshopOpen(rules, s, r.building)
    && raresSourced(rules, s, r.items)).map(r => r.level);
}

/**
 * SEN-C-853（R3，口径同 SEN-C-831 makeableGoods 的“原料有来源”、SEN-C-780 对金南瓜的处理）：配方原料里的稀有材料现在都有来源。
 * 一种稀有材料有来源 = 掉它的那个技能（rare.items）在这个农场现在能做的来源里，有内容等级会掉它的（到了 rare.min_content）。
 * 没有来源的（琥珀、幸运铃铛、宝石原石：采集、养殖、挖矿现在最高的内容都不到 8 级）只靠它们的配方不算“现在能做”；
 * 以后这些技能有了 8 级以上的内容，自动算回。不是稀有材料的原料照旧不看。
 */
function raresSourced(rules: ParcelRules, s: ParcelFarmState, items: Record<string, number>): boolean {
  const q = rules.rare, k = rules.skills;
  return Object.keys(items).every(item => {
    if (!q || !k || !isRare(rules, item)) return true;
    const skill = (Object.keys(q.items) as SkillId[]).find(id => q.items[id] === item)!;
    return contentLevels(rules, s, skill).some(n => basisPoints(q, k.max_level, n) > 0);
  });
}

/** R3：差 = min(技能等级, 这个农场现在能做的最高内容) − 内容等级（不到 0 按 0）。 */
export function decayGap(rules: ParcelRules, s: ParcelFarmState, id: SkillId, level: number, content: number): number {
  const reachable = contentLevels(rules, s, id).filter(n => n <= level);
  const top = reachable.length ? Math.max(...reachable) : level;
  return Math.max(0, Math.min(level, top) - content);
}

/** R3 / R4：基础经验 base、内容等级 content 时这一次拿到多少（不含第一次的奖励）。 */
export function xpFor(rules: ParcelRules, s: ParcelFarmState, id: SkillId, base: number, content: number): number {
  const k = rules.skills!;
  const level = skillLevel(rules, s, id);
  if (level < gateOf(rules, s, id)) return base * k.stuck_mult;
  const r = decayGap(rules, s, id, level, content) / k.decay;
  return base / (1 + r * r);
}

const round3 = (x: number): number => Math.round(x * 1000) / 1000;

/** 记 amount 点经验（就地改 s.skills）；跨过的每一级有升级礼物（R2，level_gifts）就放进背包。 */
function add(rules: ParcelRules, s: ParcelFarmState, id: SkillId, amount: number): void {
  if (!(amount > 0)) return;
  const st = skillsOf(s.skills);
  const before = st.xp[id] ?? 0;
  st.xp[id] = Math.min(MAX_XP, round3(before + amount));
  s.skills = st;
  const k = rules.skills!;
  const gifts = k.level_gifts;
  if (!gifts) return;
  for (let lv = levelOfXp(k, id, before) + 1; lv <= levelOfXp(k, id, st.xp[id]!); lv++)
    for (const [item, n] of Object.entries(gifts[`${id}:${lv}`] ?? {})) s.bag[item] = (s.bag[item] ?? 0) + n;
}

/** 按 R3 / R4 给一次经验；first 是第一次奖励的记号（作物编号、cook:菜谱），没拿过就另给 first_xp。 */
export function earn(rules: ParcelRules, s: ParcelFarmState, id: SkillId, base: number, content: number, first?: string): void {
  const k = rules.skills;
  if (!k) return;
  let amount = xpFor(rules, s, id, base, content);
  if (first !== undefined) {
    const st = skillsOf(s.skills);
    if (!st.firsts.includes(first)) {
      st.firsts.push(first);
      s.skills = st;
      amount += k.first_xp;
    }
  }
  add(rules, s, id, amount);
}

/**
 * 收一格作物（种植）。SEN-C-780（R41）：下面这些钩子也是稀有材料的“一次”（rare.ts rollRare，内容等级同衰减）；roll 是掷数的来源
 * （地块编号、服务端随机数），不传按空地块编号算哈希。
 */
export function onHarvest(rules: ParcelRules, s: ParcelFarmState, crop: string, roll?: RareRoll): void {
  const k = rules.skills;
  if (!k || !Object.hasOwn(rules.crops, crop)) return;
  earn(rules, s, 'farming', rules.crops[crop].energy, k.farming[crop] ?? 1, crop);
  rollRare(rules, s, 'farming', k.farming[crop] ?? 1, 1, roll);
}

/** SEN-C-775：收一棵果树的 fruits 个果子（种植，每个 fruit.xp）；第一次收这种果子另给。SEN-C-780：每个果子掷一次。 */
export function onFruit(rules: ParcelRules, s: ParcelFarmState, type: string, fruits: number, roll?: RareRoll): void {
  const f = rules.buildings[type]?.fruit;
  if (!rules.skills || !f) return;
  earn(rules, s, 'farming', f.xp * fruits, f.farming, f.item);
  rollRare(rules, s, 'farming', f.farming, fruits, roll);
}

/** 捡起一份动物产物（养殖；一份不论几个）。 */
export function onPickUp(rules: ParcelRules, s: ParcelFarmState, item: string, roll?: RareRoll): void {
  const p = rules.skills?.products[item];
  if (!p) return;
  earn(rules, s, 'ranching', p[1], p[0]);
  rollRare(rules, s, 'ranching', p[0], 1, roll);
}

/** 外围采集一个物件（树、花归采集，石堆归挖矿），花了 energy 点体力。 */
export function onGather(rules: ParcelRules, s: ParcelFarmState, kind: string, energy: number, roll?: RareRoll): void {
  const g = rules.skills?.gather[kind];
  if (!g) return;
  earn(rules, s, g[0], energy, g[1]);
  rollRare(rules, s, g[0], g[1], 1, roll);
}

/** 清掉一件院子杂物或刷出来的东西（按清理类别），花了 energy 点体力。 */
export function onClear(rules: ParcelRules, s: ParcelFarmState, role: string | undefined, energy: number, roll?: RareRoll): void {
  const c = role === undefined ? undefined : rules.skills?.clear[role];
  if (!c) return;
  earn(rules, s, c[0], energy, c[1]);
  rollRare(rules, s, c[0], c[1], 1, roll);
}

/** 钓上一条鱼；SEN-C-796：spot 是在几级的钓点钓的（经验和内容等级都按钓点），没有钓点时按鱼的等级。 */
export function onLanded(rules: ParcelRules, s: ParcelFarmState, fish: string, spot?: number): void {
  const k = rules.skills;
  if (!k) return;
  const content = spot ?? k.fishing.fish[fish] ?? 1;
  earn(rules, s, 'fishing', k.fishing.xp_by_level?.[String(content)] ?? k.fishing.xp, content);
}

/** 出锅一道菜（tier 是菜谱的档）：每个玩家日前 daily 道给经验，第一次做这道另给 first_xp。 */
export function onDish(rules: ParcelRules, s: ParcelFarmState, recipe: string, tier: number, now: number): void {
  const k = rules.skills;
  if (!k) return;
  const st = skillsOf(s.skills);
  const day = dayKey(rules, now);
  const done = st.cook_day === day ? st.cooked_today ?? 0 : 0;
  st.cook_day = day;
  st.cooked_today = done + 1;
  s.skills = st;
  const base = done < k.cooking.daily ? k.cooking.xp : 0;
  const first = `cook:${recipe}`;
  if (base > 0) earn(rules, s, 'cooking', base, k.cooking.tiers[String(tier)] ?? 1, first);
  else earn(rules, s, 'cooking', 0, 1, first);
}

/** R6：农场到这一级才开放这个技能（没写开放等级的永远不开，冶炼）。 */
export function openLevel(rules: ParcelRules, id: SkillId): number {
  return rules.skills ? rules.skills.list[id].open ?? Infinity : 1;
}

/** R6：技能还没开放时的拒绝（CONDITION_NOT_MET {level, min_level, skill}），开了为 null。 */
export function openRefusal(rules: ParcelRules, s: ParcelFarmState, id: SkillId): { code: string; detail: Record<string, unknown> } | null {
  const need = openLevel(rules, id);
  const level = farmLevelOf(s);
  if (level >= need) return null;
  return { code: 'CONDITION_NOT_MET', detail: { level, min_level: Number.isFinite(need) ? need : null, skill: id } };
}

/** 升级要的技能等级不够时的第一项（按规则里写的先后）：{skill, level, need}；都够为 null。 */
export function skillShort(rules: ParcelRules, s: ParcelFarmState, need: Partial<Record<SkillId, number>> | undefined):
  { skill: SkillId; level: number; need: number } | null {
  for (const [id, n] of Object.entries(need ?? {}) as [SkillId, number][]) {
    const level = skillLevel(rules, s, id);
    if (level < n) return { skill: id, level, need: n };
  }
  return null;
}
