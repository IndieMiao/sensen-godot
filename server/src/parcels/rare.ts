/**
 * 动态农场第 7 批（SEN-C-780；所有者 SEN-Q-1201 选 A，规则按 C-748 最终版第 12 节 R41）：高等级行动掉稀有材料、150 次之内必掉。
 * 数值都在规则表 rare 段（dynamic_farm.json），这里只有算法；客户端 modules/dynamic_farm/parcel_rare.gd 一字不差地照算
 * （共用用例 tests/dynamic_farm/fixtures/rare_cases.json，tools/dev/dynamic_farm/rare_cases.ts 生成）。
 *
 * - 一个技能对应一种稀有材料（rare.items：种植 → 金种子、钓鱼 → 珍珠、采集 → 琥珀、养殖 → 幸运铃铛、挖矿 → 宝石原石）。披萨不掉
 *   （SEN-C-745 拍板 5），烹饪、制造、冶炼没有。
 * - “一次”是这个技能的一次行动或产出（skills.ts 的钩子）：收一格作物、一个果子、捡一份动物产物、外围采一个东西或清一件院子杂物、
 *   在钓点咬钩后结算的一竿（fishing.ts settle；咬钩前收线全退体力，不算）。内容等级就是技能衰减用的那个（作物、果子、产物、采集类、钓点）。
 * - 内容等级不到 min_content（8）的不掷、不数保底。到了的每次掉 1 个的概率 = base_percent + step_percent × (内容等级 − min_content)，
 *   内容等级按 skills.max_level（20）封顶，20 级 4%。按万分之一取整（basisPoints），掷数 % 10000 小于它就掉。
 * - 保底（pity 150）：每种稀有材料各数各的，since 是从上次掉（或开始）起没掉的次数；since 到 pity − 1（连续 149 次没掉），下一次必掉。
 *   掉了 since 归 0。界面显示离保底还差几次 = pity − since（untilSure）。
 * - 掷数：同一份存档上可以复现（V-2962：命令整批成败，每次请求新取随机数的话，改过的客户端可以在会掉的命令后面跟一条“只有掉了才成功”
 *   的命令，整批被拒、存档还原，再发一次就是重掷）。所以第 n 次掷数 = hash32("<盐>:rare:<rolls>")：盐 salt 是服务端进农场时
 *   （routes.ts enter，withRareSalt）用密码学随机数定下、存在存档里的 32 位数，回给客户端的存档里去掉（rareView），客户端事先算不出；
 *   重发同一批得到同样的结果。正式服（FarmContext.rare_salted）存档里还没有盐时不掷、不数（客户端总是先进农场）。
 *   客户端本地替身、共用用例没有盐，按地块编号代替盐，两端一样。
 * - 稀有材料不卖钱（不在 economy.sell_prices 里，规则表校验）。
 * 存档 rare = { since: {稀有材料: 次数}, rolls }，是 v1 上追加的可选字段（跟人走，不在 plots.ts PLOT_FIELDS 里）：没有时按都没掷过读。
 */
import { hash32 } from './requests.js';
import type { ParcelFarmState } from './farm.js';
import type { ParcelRules } from './rules.js';
import type { SkillId } from './skills.js';

export interface RareRules {
  /** 内容等级到这一级才掷（8）。 */
  min_content: number;
  /** min_content 那一级的掉率，百分数（1）。 */
  base_percent: number;
  /** 每高一级加的百分数（0.25）。 */
  step_percent: number;
  /** 连续 pity − 1 次没掉，下一次必掉（150）。 */
  pity: number;
  /** 技能 → 它掉的稀有材料。 */
  items: Partial<Record<SkillId, string>>;
}
export interface RareState {
  /** 稀有材料 → 从上次掉起没掉的次数（没写为 0）。 */
  since: Record<string, number>;
  /** 一共掷过几次（第几次掷数）。 */
  rolls: number;
  /** 服务端定下的盐（0 到 2^32-1），只在库里，不回给客户端；本地替身没有。 */
  salt?: number;
}
/** 掷数的来源：地块编号（没有盐时代替盐）；salted 为 true（正式服）时必须有盐，没有就不掷。 */
export interface RareRoll {
  parcel: string;
  salted?: boolean;
}

const RARE_SKILLS: readonly SkillId[] = ['farming', 'ranching', 'foraging', 'fishing', 'mining'];
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const MAX_COUNT = 1_000_000_000;
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const real = (v: unknown, min: number, max: number): v is number => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;

/** rare 的边界（parseParcelRules 里调用，在 skills 之后）。没有这一项等于不掉稀有材料；没有技能规则时也不掉（没有内容等级）。 */
export function parseRareRules(r: ParcelRules, fail: (what: string) => never): void {
  const q = r.rare;
  if (q === undefined) return;
  const top = r.skills?.max_level ?? 99;
  if (!isMap(q) || !count(q.min_content, 1, top) || !real(q.base_percent, 0, 100) || !real(q.step_percent, 0, 100)
    || !count(q.pity, 1, 100_000) || !isMap(q.items) || !Object.keys(q.items).length) fail('rare 不对');
  if (basisPoints(q, top) > 10_000) fail('rare 掉率超过 100%');
  const seen = new Set<string>();
  for (const [skill, item] of Object.entries(q.items)) {
    if (!(RARE_SKILLS as readonly string[]).includes(skill) || typeof item !== 'string' || !ID_RE.test(item) || seen.has(item))
      fail(`rare.items.${skill} 不对`);
    seen.add(item as string);
    if (Object.hasOwn(r.economy.sell_prices, item as string)) fail(`rare.items.${skill} 不能卖钱`);
  }
}

/** 内容等级 content 每次掉的概率，万分之几（不到 min_content 为 0；按 maxLevel 封顶）。 */
export function basisPoints(q: RareRules, maxLevel: number, content = maxLevel): number {
  if (content < q.min_content) return 0;
  return Math.round((q.base_percent + q.step_percent * (Math.min(content, maxLevel) - q.min_content)) * 100);
}

/** 存档里的 rare；没有或不成形的部分按没掷过读。返回新对象。 */
export function rareOf(raw: unknown): RareState {
  const out: RareState = { since: {}, rolls: 0 };
  if (!isMap(raw)) return out;
  if (isMap(raw.since)) for (const [id, n] of Object.entries(raw.since)) if (ID_RE.test(id) && count(n, 1, MAX_COUNT)) out.since[id] = n;
  if (count(raw.rolls, 0, MAX_COUNT)) out.rolls = raw.rolls;
  if (count(raw.salt, 0, 0xFFFF_FFFF)) out.salt = raw.salt;
  return out;
}

/** 进农场时（routes.ts enter）给还没有盐的存档定下盐（就地改 s，seed 是服务端密码学随机数）；加了返回 true（要写回）。没有稀有规则不加。 */
export function withRareSalt(rules: ParcelRules, s: ParcelFarmState, seed: () => number): boolean {
  if (!rules.rare) return false;
  const st = rareOf(s.rare);
  if (st.salt !== undefined) return false;
  st.salt = seed() >>> 0;
  s.rare = st;
  return true;
}

/** 回给客户端的 rare：去掉盐（客户端不能事先算出掷数）。不改传入的对象；没有 rare 返回 undefined。 */
export function rareView(raw: RareState | undefined): RareState | undefined {
  if (!raw) return raw;
  const { salt: _salt, ...shown } = rareOf(raw);
  return shown;
}

/** item 是不是稀有材料（rare.items 里的一种）。 */
export const isRare = (rules: ParcelRules, item: string): boolean => Boolean(rules.rare && Object.values(rules.rare.items).includes(item));

/** 这个技能掉的稀有材料；不掉为 undefined。 */
export const rareItem = (rules: ParcelRules, skill: SkillId): string | undefined =>
  rules.rare && Object.hasOwn(rules.rare.items, skill) ? rules.rare.items[skill] : undefined;

/** 离保底还差几次（下一次必掉为 1）：这种稀有材料不在规则里为 null。 */
export function untilSure(rules: ParcelRules, s: ParcelFarmState, item: string): number | null {
  const q = rules.rare;
  if (!q || !Object.values(q.items).includes(item)) return null;
  return q.pity - Math.min(q.pity - 1, rareOf(s.rare).since[item] ?? 0);
}

/**
 * 这个技能内容等级 content 的 times 次行动各掷一次（就地改 s.rare 和背包）；返回掉了几个。没有稀有规则、这个技能不掉、
 * 内容等级不到的什么都不改。
 */
export function rollRare(rules: ParcelRules, s: ParcelFarmState, skill: SkillId, content: number, times = 1, roll?: RareRoll): number {
  const q = rules.rare;
  const item = rareItem(rules, skill);
  const chance = q && item && rules.skills ? basisPoints(q, rules.skills.max_level, content) : 0;
  if (!q || !item || chance <= 0 || times < 1) return 0;
  const st = rareOf(s.rare);
  if (roll?.salted && st.salt === undefined) return 0;
  const salt = st.salt ?? roll?.parcel ?? '';
  let got = 0;
  for (let i = 0; i < times; i++) {
    const n = hash32(`${salt}:rare:${st.rolls}`);
    st.rolls = Math.min(MAX_COUNT, st.rolls + 1);
    const since = st.since[item] ?? 0;
    if (since + 1 >= q.pity || n % 10_000 < chance) {
      got += 1;
      delete st.since[item];
    } else st.since[item] = since + 1;
  }
  s.rare = st;
  if (got > 0) s.bag[item] = (s.bag[item] ?? 0) + got;
  return got;
}
