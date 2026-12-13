/**
 * 北滩披萨店第一批（SEN-C-753；所有者 SEN-Q-1201 选 A，规则按 C-748 最终版第 13 节、SEN-C-745 的 24 件）：
 * 披萨自己的等级和经验、按等级开的店内食材、食谱（开局会 2 道，其余听顾客线索试出来）、点名单 / 猜单 / 变体单、
 * 每样料的摆法判分、前 3 次提示的使用次数。数值都在规则表 pizza 段（skill、orders、recipes、traits、placement），
 * 这里只有算法。pizza.ts 生成订单、判分时调用。
 *
 * 等级：经验表 skill.xp[i] 是到 i + 2 级的累计经验；本批 max_level 10 封顶（经验照攒，第二批放开后按表升）。
 *   每单经验 = order_xp[档] × 1 ÷ (1 + (差 ÷ decay)²)，差 = 披萨等级 − 这单内容等级（明单是最高的食材等级，点名单、
 *   猜单、变体单是食谱等级），差不到 0 按 0。第一次做出一道食谱再加 first_xp + 食谱等级，不打折。放走、过期 0。
 *   经验当单记，等级在收店时结算（新料格下一班加入）。
 * 订单类型：明单 plain（照旧，先放一样最近 recent_levels 级开的料）、点名单 named（会的食谱，新解出的 new_recipes 道权重
 *   ×new_weight，金币 × (1 + named_step × (食谱等级 − 1))）、猜单 guess（还没解出的、等级不超过披萨等级的食谱，先点
 *   等级最低的）、变体单 variant（没有可猜的时 variant_chance 的概率：会的食谱换一样，用那样的特征词说）。猜单、变体单
 *   每班最多 mystery_per_shift 张；猜错后隔一位（或下一位）再点同一道，同一班同一道最多点两次。
 * 做对的标准：酱对（芝士都要），配料和调料的种类和食谱一样；份量和摆法只影响分。猜错按“少放了一样”判：要的那样 0 分，
 *   多放的不另扣（只多放时补一个 0 分），算明显错误（最高满意）。
 * 摆法（placement.by）：均匀 even（这一半的每块扇面至少 1 块）、内圈 inner（半径 ≤ inner + 半个料块）、外圈 outer
 *   （≥ outer − 半个料块）；芝士上 / 下（客户端交每块料交单时有没有被芝士盖住）；不重叠（同种中心距 ≥ apart 个料块）。
 *   摆法分 = 摆对的块数占比（均匀再乘扇面覆盖比例；放的块数比扇面少时，几块各占一块扇面就算匀）；
 *   这样料的分 × (1 − weight × (1 − 摆法分))。
 * 提示：一样料出现在交出去的披萨上算用了一次（一张上多少颗都只算一次），服务端按玩家记；前 hint_uses 次客户端画虚线。
 *
 * 第二批（SEN-C-781；规则仍按 C-748 最终版第 13 节）：11–20 级的 10 样新料、烤后加料、拖线手势、隐藏食谱和图鉴的店面外观。
 *   新料分到 ingredients 的两组新的里：after 是烤后料（只在烤后那一步加，客户端交在 submission.after），crust 是芝士饼边
 *   （涂酱前拖一圈）；培根条、虾仁进 toppings，青酱进 sauces。摆法 placement.by 多了：正中 center（≤ center + 半个料块）、
 *   中间一堆 pile（≤ pile + 半个料块）、每块一片 slices（按订单的块数从 90° 起分扇面，每块扇面正好一片）、平行条纹 stripes
 *   （每条和多数方向差 ≤ stripe_deg）、之字形 zigzag（每道都穿过正中）、饼边 ring（拖过的角度 ≥ ring_deg）；手势 gesture：
 *   点 dot（不写）、抹 spread、拖线 line（拖线的料交在 submission.lines，一条一笔）；count 是固定份量（[少, 多] 或
 *   "slices" = 那一半的块数），不看订单的份量。正中、中间一堆、之字形、饼边是整张的形状（wholeOnly），不出现在半边单里，
 *   判分时整张算一次、两半各记一次。layer 是 after 的料只在烤后那一步出现，不判芝士上下。
 *   隐藏食谱（hidden）只有美食评论家会点（critic.hidden_level 级起；评论家照旧每单 chance、每天 daily 位）；普通顾客的点名单、
 *   猜单、变体单不点它。图鉴满 looks 道（regular 是常规食谱，hidden 是隐藏食谱，开局会的两道也算）给一样店面外观，
 *   只看会了几道，服务端不另记。
 */
import type { HalfKey, HalfOrder, PizzaRules, TierName } from './pizza.js';

export interface SkillRules {
  max_level: number;
  /** 到 2、3……级的累计经验（严格递增）。 */
  xp: number[];
  /** 完美、满意、一般、不满意各给几点。 */
  order_xp: [number, number, number, number];
  first_xp: number;
  decay: number;
  /** [从几级起, 一班几位]，按等级从小到大；没写到的用 shift_size。第一次进店的那一班固定 shift_size。 */
  shift_sizes: [number, number][];
  hint_uses: number;
  recent_levels: number;
}
export interface OrderMix {
  kinds: { plain: number; named: number; mystery: number };
  variant_chance: number;
  mystery_per_shift: number;
  named_step: number;
  mystery_mult: number;
  new_recipes: number;
  new_weight: number;
  named_split_level: number;
  named_split_chance: number;
  eight_slices: number;
  tries_kept: number;
}
export interface RecipeRule {
  name: string;
  level: number;
  sauce: string;
  /** 配料和调料（不含酱和芝士，每道都放马苏里拉），份量一律普通。 */
  items: string[];
  /** 第一次点时每样料说的特征词，和 items 一一对应。 */
  clues: string[];
  /** 开局就会。 */
  start?: boolean;
  /** SEN-C-781：隐藏食谱，只有美食评论家会点。 */
  hidden?: boolean;
}
/** SEN-C-781：图鉴的店面外观：会了 regular 道常规食谱（或 hidden 道隐藏食谱）给一样，不加数值。 */
export interface LookRule { id: string; regular?: number; hidden?: number }
export const WHERES = ['even', 'inner', 'outer', 'center', 'pile', 'slices', 'stripes', 'zigzag', 'ring'] as const;
export type Where = typeof WHERES[number];
/** 整张的形状（不出现在半边单里，整张判一次）。 */
const WHOLE: readonly Where[] = ['center', 'pile', 'zigzag', 'ring'];
/** 拖线手势的形状。 */
const LINE_SHAPES: readonly Where[] = ['stripes', 'zigzag', 'ring'];
export interface PlacementRule {
  where: Where;
  layer?: 'under' | 'over' | 'after';
  apart?: boolean;
  /** SEN-C-781：手势（不写是点）；拖线的料交在 lines。 */
  gesture?: 'spread' | 'line';
  /** SEN-C-781：固定份量（每半边；整张的形状是整张）[少, 多]，或 "slices"：那一半的块数（每块一片）。 */
  count?: [number, number] | 'slices';
}
export interface PlacementRules {
  weight: number;
  inner: number;
  outer: number;
  /** SEN-C-781：正中、中间一堆的半径；条纹和多数方向差多少度以内；饼边拖过多少度。 */
  center: number;
  pile: number;
  stripe_deg: number;
  ring_deg: number;
  /** 一个料块的宽（饼半径 = 1）。 */
  piece: number;
  apart: number;
  /** 整张分几块扇面（半边是一半）。 */
  sectors: number;
  by: Record<string, PlacementRule>;
}
export type OrderKind = 'plain' | 'named' | 'guess' | 'variant';
/** 一道食谱的记录：解出没有、被当猜单点过几次、做过几次（点名单交了的）、最好的档、最近试过的组合和对了几样。 */
export interface RecipeLog {
  learned?: boolean;
  /** 解出的时刻（新解出的几道点名单权重高）。 */
  at?: number;
  asked?: number;
  made?: number;
  best?: TierName;
  tries?: { items: string[]; right: number }[];
}

const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const real = (v: unknown, min: number, max: number): v is number => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const WORD_RE = /^[A-Za-z][A-Za-z' -]{0,39}$/;

/** skill、orders、recipes、traits、placement 的边界（parsePizzaRules 里调用；食材已经按等级校验过）。 */
export function parseSkillRules(p: PizzaRules, fail: (what: string) => never): void {
  const k = p.skill;
  if (!isMap(k) || !count(k.max_level, 1, 99) || !Array.isArray(k.xp) || k.xp.length < k.max_level - 1
    || !k.xp.every((x, i) => count(x, 1, 10_000_000) && (i === 0 || x > k.xp[i - 1]))
    || !Array.isArray(k.order_xp) || k.order_xp.length !== 4 || !k.order_xp.every(x => real(x, 0, 1000))
    || !real(k.first_xp, 0, 10_000) || !real(k.decay, 0.01, 100) || !count(k.hint_uses, 0, 100) || !count(k.recent_levels, 1, 99)
    || !Array.isArray(k.shift_sizes) || !k.shift_sizes.every((x, i) => Array.isArray(x) && x.length === 2 && count(x[0], 1, 99)
      && count(x[1], 1, 50) && (i === 0 || x[0] > k.shift_sizes[i - 1][0]))) fail('pizza.skill 不对');
  const o = p.orders;
  if (!isMap(o) || !isMap(o.kinds) || !(['plain', 'named', 'mystery'] as const).every(x => real(o.kinds[x], 0, 10_000))
    || !(o.kinds.plain > 0) || !real(o.variant_chance, 0, 1) || !count(o.mystery_per_shift, 0, 50) || !real(o.named_step, 0, 10)
    || !real(o.mystery_mult, 0, 10) || !count(o.new_recipes, 0, 100) || !real(o.new_weight, 0, 100) || !count(o.named_split_level, 1, 99)
    || !real(o.named_split_chance, 0, 1) || !real(o.eight_slices, 0, 1) || !count(o.tries_kept, 0, 50)) fail('pizza.orders 不对');
  const all = { ...p.ingredients.toppings, ...p.ingredients.seasonings, ...afterOf(p), ...crustOf(p) };
  if (!isMap(p.traits)) fail('pizza.traits 不对');
  for (const [id, words] of Object.entries(p.traits))
    if (!Object.hasOwn(all, id) || !Array.isArray(words) || !words.length || !words.every(w => typeof w === 'string' && WORD_RE.test(w))
      || new Set(words).size !== words.length) fail(`pizza.traits.${id} 不对`);
  if (!isMap(p.recipes) || !Object.keys(p.recipes).length) fail('pizza.recipes 不对');
  const combos = new Set<string>();
  for (const [id, r] of Object.entries(p.recipes)) {
    if (!ID_RE.test(id) || !isMap(r) || typeof r.name !== 'string' || !WORD_RE.test(r.name) || !count(r.level, 1, 99)
      || !Object.hasOwn(p.ingredients.sauces, r.sauce) || !Array.isArray(r.items) || r.items.length > 8
      || new Set(r.items).size !== r.items.length || !r.items.every(x => Object.hasOwn(all, x) && itemLevel(p, x) <= r.level)
      || p.ingredients.sauces[r.sauce] > r.level || !Array.isArray(r.clues) || r.clues.length !== r.items.length
      || !r.clues.every((w, i) => (p.traits[r.items[i]] ?? []).includes(w)) || (r.start !== undefined && typeof r.start !== 'boolean')
      || (r.hidden !== undefined && typeof r.hidden !== 'boolean') || (r.hidden && (r.start || r.level < (p.critic.hidden_level ?? 99))))
      fail(`pizza.recipes.${id} 不对`);
    const sig = comboKey(r.sauce, r.items);
    if (combos.has(sig)) fail(`pizza.recipes.${id} 和别的食谱一样`);
    combos.add(sig);
  }
  if (!Object.values(p.recipes).some(r => r.start)) fail('pizza.recipes 没有开局就会的');
  const pl = p.placement;
  if (!isMap(pl) || !real(pl.weight, 0, 1) || !real(pl.inner, 0, 1) || !real(pl.outer, 0, 1) || !real(pl.piece, 0, 1)
    || !real(pl.apart, 0, 5) || !count(pl.sectors, 2, 24) || pl.sectors % 2 !== 0 || !isMap(pl.by)
    || !real(pl.center ?? 0.25, 0, 1) || !real(pl.pile ?? 0.45, 0, 1) || !real(pl.stripe_deg ?? 20, 1, 90)
    || !real(pl.ring_deg ?? 300, 1, 360)) fail('pizza.placement 不对');
  for (const [id, x] of Object.entries(pl.by))
    if (!Object.hasOwn(all, id) || !isMap(x) || !(WHERES as readonly string[]).includes(x.where as string)
      || (x.layer !== undefined && !['under', 'over', 'after'].includes(x.layer as string)) || (x.apart !== undefined && typeof x.apart !== 'boolean')
      || ((x.layer === 'after') !== Object.hasOwn(afterOf(p), id))
      || (x.gesture !== undefined && x.gesture !== 'spread' && x.gesture !== 'line')
      || ((x.gesture === 'line') !== LINE_SHAPES.includes(x.where)) || (Object.hasOwn(crustOf(p), id) && x.where !== 'ring')
      || (x.count !== undefined && x.count !== 'slices' && !(Array.isArray(x.count) && x.count.length === 2 && count(x.count[0], 1, 60)
        && count(x.count[1], x.count[0], 60)))) fail(`pizza.placement.by.${id} 不对`);
  // 拖线、整张形状、烤后的料要写摆法（客户端按它给手势和步骤）。
  for (const id of [...Object.keys(afterOf(p)), ...Object.keys(crustOf(p))]) if (!pl.by[id]) fail(`pizza.placement.by.${id} 没写`);
  if (p.looks !== undefined) {
    const seen = new Set<string>();
    if (!Array.isArray(p.looks) || p.looks.length > 20 || !p.looks.every(l => isMap(l) && ID_RE.test(l.id as string) && !seen.has(l.id)
      && (seen.add(l.id), true) && ((l.regular !== undefined) !== (l.hidden !== undefined))
      && (l.regular === undefined || count(l.regular, 1, 999)) && (l.hidden === undefined || count(l.hidden, 1, 999)))) fail('pizza.looks 不对');
  }
}

/** SEN-C-781：烤后料、芝士饼边两组（老规则表没有就是空的）。 */
export const afterOf = (p: PizzaRules): Record<string, number> => p.ingredients.after ?? {};
export const crustOf = (p: PizzaRules): Record<string, number> => p.ingredients.crust ?? {};
/** 整张的形状（正中、中间一堆、之字形、饼边）：不出现在半边单里。 */
export const wholeOnly = (p: PizzaRules, id: string): boolean => WHOLE.includes(p.placement.by[id]?.where as Where);
/** 拖线手势的料（交在 lines）。 */
export const isLine = (p: PizzaRules, id: string): boolean => p.placement.by[id]?.gesture === 'line';
/** 固定份量的料（不按订单的份量）。 */
export const fixedCount = (p: PizzaRules, id: string): boolean => p.placement.by[id]?.count !== undefined;

const comboKey = (sauce: string, items: string[]): string => `${sauce}|${[...items].sort().join(',')}`;

// ───────────────────────────── 等级和经验 ─────────────────────────────

/** 累计经验 xp 时的等级（1 起，不超过 max_level）。 */
export function levelOfXp(p: PizzaRules, xp: number): number {
  let lv = 1;
  while (lv < p.skill.max_level && xp >= p.skill.xp[lv - 1]) lv++;
  return lv;
}
/** 一样料（配料、调料、酱）从几级起开；不认得的 99。 */
export function itemLevel(p: PizzaRules, id: string): number {
  const g = p.ingredients;
  return g.toppings[id] ?? g.seasonings[id] ?? g.sauces[id] ?? afterOf(p)[id] ?? crustOf(p)[id] ?? 99;
}
/** 统一衰减（v4 第 3 件，SEN-C-745 拍板 2）：1 ÷ (1 + (差 ÷ decay)²)，差不到 0 按 0。 */
export const decayOf = (p: PizzaRules, diff: number): number => 1 / (1 + (Math.max(0, diff) / p.skill.decay) ** 2);
/** 这一级一班几位顾客（第一次进店另按 shift_size）。 */
export function shiftSizeAt(p: PizzaRules, level: number): number {
  let n = p.shift_size;
  for (const [from, size] of p.skill.shift_sizes) if (level >= from) n = size;
  return n;
}
/** 开局就会的食谱。 */
export const startRecipes = (p: PizzaRules): string[] => Object.entries(p.recipes).filter(([, r]) => r.start).map(([id]) => id);
/** 会不会这道（开局就会的不用记）。 */
export const knows = (p: PizzaRules, logs: Record<string, RecipeLog>, id: string): boolean =>
  Boolean(p.recipes[id]?.start || logs[id]?.learned);

// ───────────────────────────── 订单内容 ─────────────────────────────

/** 一道食谱做成的半边：它的酱、芝士，配料、烤后料都是普通份量，调料照列；有芝士饼边的 crust。 */
export function recipeHalf(p: PizzaRules, id: string, swap?: { from: string; to: string }): HalfOrder {
  const r = p.recipes[id];
  const items = r.items.filter(x => x !== swap?.from).concat(swap ? [swap.to] : []);
  const h: HalfOrder = { sauce: r.sauce, cheese: true, toppings: {}, season: [] };
  for (const x of Object.keys(p.ingredients.toppings)) if (items.includes(x)) h.toppings[x] = 'normal';
  for (const x of Object.keys(p.ingredients.seasonings)) if (items.includes(x)) h.season.push(x);
  for (const x of Object.keys(afterOf(p))) if (items.includes(x)) (h.after ??= {})[x] = 'normal';
  if (Object.keys(crustOf(p)).some(x => items.includes(x))) h.crust = true;
  return h;
}
/** 和 it 同一步的料（配料和配料、调料和调料、烤后料和烤后料）；芝士饼边没有同一步的。 */
const sameGroup = (p: PizzaRules, id: string): Record<string, number> =>
  Object.hasOwn(p.ingredients.toppings, id) ? p.ingredients.toppings : Object.hasOwn(afterOf(p), id) ? afterOf(p)
    : Object.hasOwn(crustOf(p), id) ? {} : p.ingredients.seasonings;
/** 这一级开了、和 id 同一步、带这个特征词的料。 */
export function withWord(p: PizzaRules, level: number, id: string, word: string): string[] {
  return Object.entries(sameGroup(p, id)).filter(([x, lv]) => lv <= level && (p.traits[x] ?? []).includes(word)).map(([x]) => x);
}
/**
 * 点 What? 时多说的一个词（SEN-C-745 拍板 9）：线索最模糊的那样料（同一步、已开、带这个词的料最多），再说它另一个
 * 特征词，挑和原来的词一起能排除最多的那个。没有能多说的返回 undefined。
 */
export function moreClue(p: PizzaRules, level: number, recipe: string): [string, string] | undefined {
  const r = p.recipes[recipe];
  let best: [string, string] | undefined, wide = 1;
  r.items.forEach((x, i) => {
    const said = withWord(p, level, x, r.clues[i]);
    if (said.length <= wide) return;
    const others = (p.traits[x] ?? []).filter(w => w !== r.clues[i]);
    if (!others.length) return;
    const narrow = others.map(w => [w, said.filter(y => (p.traits[y] ?? []).includes(w)).length] as [string, number])
      .sort((a, b) => a[1] - b[1])[0];
    wide = said.length;
    best = [x, narrow[0]];
  });
  return best;
}

/**
 * 变体单（拍板 12）：会的食谱换一样。从食谱里挑一样特征词能单独认出它的料 from（说“把 X 的换成……”），换成同一步、
 * 已开、不在食谱里的料，用它的一个特征词说（挑带这个词的料最少的）；带这个词的同一步料都算对。r 是随机数。
 */
export function pickVariant(p: PizzaRules, level: number, recipe: string, r: () => number):
  { from: string; from_word: string; word: string; to: string } | undefined {
  const rec = p.recipes[recipe];
  const choices: { from: string; from_word: string; word: string; to: string }[] = [];
  for (const from of rec.items) {
    if (Object.hasOwn(crustOf(p), from)) continue;
    const fromWord = (p.traits[from] ?? []).find(w => rec.items.every(y => y === from || !(p.traits[y] ?? []).includes(w)));
    if (!fromWord) continue;
    const group = sameGroup(p, from);
    const free = Object.entries(group).filter(([x, lv]) => lv <= level && !rec.items.includes(x)).map(([x]) => x);
    for (const to of free) {
      const words = (p.traits[to] ?? []).filter(w => !(p.traits[from] ?? []).includes(w));
      if (!words.length) continue;
      const word = words.map(w => [w, free.filter(y => (p.traits[y] ?? []).includes(w)).length] as [string, number])
        .sort((a, b) => a[1] - b[1])[0][0];
      // 换成的这一样和别的食谱撞上也没关系（不解锁东西）；但不能和原食谱一样（换了等于没换）。
      choices.push({ from, from_word: fromWord, word, to });
    }
  }
  return choices.length ? choices[Math.floor(r() * choices.length)] : undefined;
}

// ───────────────────────────── 判分 ─────────────────────────────

/** 交上来的一块料：[id, x, y] 或 [id, x, y, 1 = 交单时被芝士盖住]。 */
export type Piece = [string, number, number] | [string, number, number, number];

/** 第 k 块扇面（从 90° 起逆时针，整张 n 块；左半是前一半）。 */
const sectorOf = (n: number, x: number, y: number): number => {
  const deg = (((Math.atan2(y, x) * 180) / Math.PI - 90) % 360 + 360) % 360;
  return Math.min(n - 1, Math.floor(deg / (360 / n)));
};
const halfSectors = (n: number, half: HalfKey | null): number[] =>
  half === null ? Array.from({ length: n }, (_, i) => i) : Array.from({ length: n / 2 }, (_, i) => (half === 'L' ? i : i + n / 2));

/**
 * 一样料在一半里（half 为 null 是整张）的摆法：分（0–1）和错在哪（where 位置 / 扇面 / 重叠，layer 芝士上下）。pieces 是这一半
 * 里这样料的块；layered 是这张披萨交了芝士上下（老客户端不交，就不判上下）；slices 是订单要切几块（每块一片的料按它分扇面）。
 * 没写摆法的料满分。拖线的料见 strokePlacement。
 */
export function placementOf(p: PizzaRules, id: string, half: HalfKey | null, pieces: Piece[], layered: boolean, slices = 6):
  { score: number; where: boolean; layer: boolean } {
  const pl = p.placement, rule = pl.by[id];
  if (!rule || !pieces.length) return { score: 1, where: false, layer: false };
  const slack = pl.piece / 2, gap = pl.apart * pl.piece;
  const wedge = (a: Piece) => sectorOf(slices, a[1], a[2]);
  let ok = 0, whereBad = false, layerBad = false;
  pieces.forEach((a, i) => {
    const r = Math.hypot(a[1], a[2]);
    let good = true;
    if ((rule.where === 'inner' && r > pl.inner + slack) || (rule.where === 'outer' && r < pl.outer - slack)
      || (rule.where === 'center' && r > pl.center + slack) || (rule.where === 'pile' && r > pl.pile + slack)
      || (rule.where === 'slices' && pieces.some((b, j) => j !== i && wedge(b) === wedge(a)))) { good = false; whereBad = true; }
    if (rule.apart && pieces.some((b, j) => j !== i && Math.hypot(a[1] - b[1], a[2] - b[2]) < gap)) { good = false; whereBad = true; }
    if (layered && (rule.layer === 'under' || rule.layer === 'over')) {
      const under = a[3] === 1;
      if (under !== (rule.layer === 'under')) { good = false; layerBad = true; }
    }
    if (good) ok++;
  });
  let score = ok / pieces.length;
  if (rule.where === 'even' || rule.where === 'slices') {
    const n = rule.where === 'even' ? pl.sectors : slices;
    const want = halfSectors(n, half);
    const hit = new Set(pieces.map(a => sectorOf(n, a[1], a[2])));
    // 份量少于扇面数（少量 2 颗）时，放到几块不同的扇面就算匀（每块各占一块扇面）。
    const covered = want.filter(k => hit.has(k)).length / Math.min(want.length, pieces.length);
    if (covered < 1) whereBad = true;
    score *= covered;
  }
  return { score, where: whereBad, layer: layerBad };
}

/** SEN-C-781：拖线的一笔（饼面坐标，点和点之间是直线）；under = 1 是交单时被芝士盖住。 */
export interface Stroke { id: string; pts: [number, number][]; under?: 0 | 1 }
/** 一笔的中点（各点平均），定它算在哪一半。 */
export const strokeMid = (s: Stroke): [number, number] =>
  [s.pts.reduce((a, q) => a + q[0], 0) / s.pts.length, s.pts.reduce((a, q) => a + q[1], 0) / s.pts.length];
/** 一笔的方向（首尾连线和 +x 的夹角，0–180°）。 */
const strokeDeg = (s: Stroke): number => {
  const a = s.pts[0], b = s.pts[s.pts.length - 1];
  return (((Math.atan2(b[1] - a[1], b[0] - a[0]) * 180) / Math.PI) % 180 + 180) % 180;
};
const lineGap = (a: number, b: number): number => { const d = Math.abs(a - b) % 180; return Math.min(d, 180 - d); };
/** 圆心到一笔（折线）最近多远。 */
const strokeReach = (s: Stroke): number => {
  let best = Math.hypot(...s.pts[0]);
  for (let i = 1; i < s.pts.length; i++) {
    const [ax, ay] = s.pts[i - 1], [bx, by] = s.pts[i];
    const dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy;
    const t = len > 0 ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len)) : 0;
    best = Math.min(best, Math.hypot(ax + dx * t, ay + dy * t));
  }
  return best;
};
/** 一笔绕圆心拖过了多少度（来回抵消）。 */
export const strokeSweep = (s: Stroke): number => {
  let sum = 0;
  for (let i = 1; i < s.pts.length; i++) {
    let d = Math.atan2(s.pts[i][1], s.pts[i][0]) - Math.atan2(s.pts[i - 1][1], s.pts[i - 1][0]);
    if (d > Math.PI) d -= 2 * Math.PI;
    if (d < -Math.PI) d += 2 * Math.PI;
    sum += d;
  }
  return Math.abs((sum * 180) / Math.PI);
};
/**
 * SEN-C-781：拖线的料的摆法（同 placementOf 的返回）：平行条纹每条和多数方向（最多条落在 stripe_deg 以内的那个方向）差
 * ≤ stripe_deg；之字形每道都穿过正中（圆心到这一道 ≤ center + 半个料块）；饼边拖过的角度 ≥ ring_deg（不到按比例给分）。
 * 芝士上的料（培根条）被芝士盖住算摆错。
 */
export function strokePlacement(p: PizzaRules, id: string, strokes: Stroke[], layered: boolean):
  { score: number; where: boolean; layer: boolean } {
  const pl = p.placement, rule = pl.by[id];
  if (!rule || !strokes.length) return { score: 1, where: false, layer: false };
  let whereBad = false, layerBad = false;
  const fit = strokes.map(s => {
    if (layered && (rule.layer === 'under' || rule.layer === 'over') && ((s.under === 1) !== (rule.layer === 'under'))) {
      layerBad = true;
      return 0;
    }
    return 1;
  });
  let shape = strokes.map(() => 1);
  if (rule.where === 'stripes') {
    const dirs = strokes.map(strokeDeg);
    const most = dirs.map(d => dirs.filter(e => lineGap(d, e) <= pl.stripe_deg).length);
    const main = dirs[most.indexOf(Math.max(...most))];
    shape = dirs.map(d => (lineGap(d, main) <= pl.stripe_deg ? 1 : 0));
  } else if (rule.where === 'zigzag') shape = strokes.map(s => (strokeReach(s) <= pl.center + pl.piece / 2 ? 1 : 0));
  else if (rule.where === 'ring') shape = strokes.map(s => Math.min(1, strokeSweep(s) / pl.ring_deg));
  if (shape.some(x => x < 1)) whereBad = true;
  const score = strokes.reduce((a, _, i) => a + fit[i] * shape[i], 0) / strokes.length;
  return { score, where: whereBad, layer: layerBad };
}

/**
 * 猜单、变体单做得对不对（拍板 11）：交上来的料种类（两半合起来，配料和调料）和要的一样；变体单换成的那一样，带那个词的
 * 同一步料都算。返回 { right, of, extra, exact, used }：对了几样、一共几样、有没有多放、做没做对、实际算作“换成”的那一样。
 */
export function judgeKinds(p: PizzaRules, level: number, recipe: string, present: Set<string>,
  swap?: { from: string; word: string }): { right: number; of: number; extra: boolean; exact: boolean; to?: string } {
  const rec = p.recipes[recipe];
  const want = rec.items.filter(x => x !== swap?.from);
  let to: string | undefined;
  if (swap) {
    const ok = withWord(p, level, swap.from, swap.word).filter(x => !want.includes(x) && x !== swap.from);
    to = ok.find(x => present.has(x));
  }
  const right = want.filter(x => present.has(x)).length + (to ? 1 : 0);
  const of = want.length + (swap ? 1 : 0);
  const extra = [...present].some(x => !want.includes(x) && x !== to);
  return { right, of, extra, exact: right === of && !extra, ...(to ? { to } : {}) };
}
