/**
 * Aquatic Park 码头钓鱼（C-232，0.4.7）。数值照 SEN-C-223 数值表第 6 节（所有者 SEN-Q-342 adopt），都在 dynamic_farm.json 的 fishing：
 * 7 种鱼（普通 / 优良 / 稀有 60 : 30 : 10）、投竿 5 体力、脱钩退 3、新手竿第一次到码头送、芦苇竿 / 碳素竿、蚯蚓 / 亮片。
 * 0.4.8 高级鱼（C-310，数值表 SEN-C-306 第 5 节，所有者 SEN-Q-468 approve_with_grass_cap）：加 P0 旧金山剩下的 7 种鱼和传说档
 * （档权重 60 : 30 : 10 : 4），有的鱼要好鱼竿或某种鱼饵（fish_needs），档内按 fish_weights 挑（海鲈 2）。投竿时先去掉这一竿
 * （背包里最好的鱼竿、挂的饵）钓不到的鱼，一条都不剩的档权重算 0，再抽档；上钩时在同一竿能钓的鱼里按权重挑（catchable）。
 * 收线小游戏照 P0（modules/fishing/fishing_model.gd、scenes/p0/p0_fishing_panel.gd 的 reel_tier）：鱼在条里上下游，按住往上、
 * 松开往下，鱼在绿条里进度涨、在外面掉，涨满上钩，掉光或到时脱钩。
 *
 * 服务端定结果：投竿（cast_line）时定这一竿的随机种子、鱼的档次、咬钩时刻；收线（reel_line）时客户端只交
 * 提竿离咬钩多少毫秒和每 step_ms 一位的按键记录（1 按住、0 松开），服务端用同一个种子、同一套模拟重放，涨满才给鱼，
 * 鱼种按种子在这一档里挑。结算完这一竿就清掉：同一竿不能再领（NO_CAST），整批重发由 base_version 挡住。
 * 按键记录的时长不能长过服务端从咬钩到现在的时间（加 REPLAY_SLACK_MS），快进、编造提前交的记录被拒（REEL_INPUT）。
 * 客户端 modules/dynamic_farm/parcel_fishing.gd 照同一份规则一字不差地再算一遍（tests/dynamic_farm/fixtures/fishing_cases.json）。
 *
 * 防刷（C-241）：咬钩前收线全退体力、不扣鱼饵，所以咬钩前客户端不能知道这一竿是什么鱼，否则改过的客户端可以“不是稀有就收线重投”。
 *   - 正式服的种子是服务端的密码学随机数（routes.ts 经 FarmContext.cast_seed 传进来），不能从地块编号、投竿时间、第几竿推出来；
 *     咬钩时刻由种子算出，只泄露种子的一小部分位，看不出档次。没有 cast_seed（客户端本地替身、共用用例）时仍按 castSeed 算。
 *   - 回给客户端的存档（routes.ts farmView → castView）在服务端时间到咬钩之前不带这一竿的 rarity 和 seed；到了咬钩时刻
 *     客户端再读一次存档（GET /parcels/mine）拿到它们，照旧在本机玩收线、交按键记录。存进库的存档照旧完整，重放判定不变。
 *
 * 就近钓鱼（C-297，所有者 SEN-C-291 第 3 条）：码头和岛的任何边缘只要离水够近都能钓，不再有固定点位。
 *   - 码头几何在 dynamic_farm.json 的 fishing.pier（走道 walk_polygon、水面 water_polygon，码头模型本地 x/z 米，和
 *     SEN-C-233 模型的 metadata 一致，tests/dynamic_farm/test_parcel_pier.gd 核对）。cast_line 带站的位置 spot [x, z]：
 *     在走道里、不在水里、离水面边界不超过 reach_m 才能钓（fishableSpot），不然 SPOT_FAR；require_spot 时不带位置 NO_SPOT。
 *   - 两人之间不约定间隔（所有者 SEN-Q-465：“不需要刻意约定两人要间隔一米”），站得很近、重叠都行，服务端不记谁占着哪里。
 *   - 客户端 parcel_pier.gd 用同一条规则挑离自己走得最近的可钓位置（tap_weight 只用来在两边一样近时偏向点的那一边）。
 *   - 站的位置不改鱼、体力和结果，现有防刷（C-241、C-252、C-260）不变；存档的 cast 里记下 spot。
 *
 * 存档字段 fishing（v1 上追加的可选字段，没有时按没钓过读，版本号不变）：
 *   cast      正在水里的一竿；null 是没有
 *   casts     投过几竿（种子用）
 *   caught    钓到过的鱼 → 条数（委托板鱼单 C-237 要用）
 *   landed_at 上一次钓到鱼的时间；null 是没钓到过，或是 C-237 以前钓到的（委托板鱼单看近期钓过没有）
 *   gifted_at 第一次到码头送新手竿的时间；null 是还没送
 *   bought    今天（玩家日）买了几个限量的鱼饵
 *   last      上一竿的结果，客户端拿来说话
 *   bites     咬钩过几次（C-252）：咬钩后结算的每一竿都算一次（上鱼、脱钩都算），咬钩前收线不算；没有时按 casts 算（见 fishingOf）
 *
 * 新手规则（C-252，所有者 SEN-Q-375 newbie_two，照 P0）：
 *   前两口必上钩（P0 q(219)，server/src/p0/fishing.ts SURE_BITES / sureBite）：bites < sure_bites 的一竿，咬钩后交来的 reel_line
 *     只要形状对、不快过服务端时钟就按上鱼结算，不看提竿窗口、不重放按键（客户端只是表现：窗口不过期、进度不掉到零）；
 *     咬钩前 TOO_EARLY，咬钩后自己收竿（cancel_line）、线放过最晚时刻再投，照 P0 算脱钩。
 *   新手期失败全退（P0 §6.1.3 第 3 行的动态农场版）：结算时在新手期（energy.ts blessed，首次进地块后 blessing.days 天）里脱钩，
 *     退这一竿的全部 cast_energy，过了退 refund_fail。动态农场没有钓鱼等级，不用 P0 的 Lv1–3 / 每日 10 次。
 *
 * 按钓鱼等级开（SEN-C-775，R40，C-748 最终版第 12 节）：一条鱼要钓鱼等级到它的内容等级（skills.fishing.fish：码头三种 1 级、鲈鱼黑鲈 3 级……
 *   三文鱼 19 级）才钓得上，没到的和要的竿饵不在手上的一样不进这一竿的鱼池（FishGate，客户端同一套）；5 级起的新鱼（鲭鱼、鳟鱼、北极红点鲑、
 *   海鲈）要碳素竿（fish_needs）。竿和饵按钓鱼等级卖（goods.<物品>.fishing：亮片 3、碳素竿 5、苇竿 11、蚯蚓 13，SKILL_LOW）。
 *   （C-775 时钓点只在码头一处、钓点等级就是鱼的内容等级；SEN-C-796 起按下面的独立钓点算。）
 *
 * 独立钓点和每竿金币倍率（SEN-C-796，R40 / R50，C-748 最终版第 12 节的表）：码头沿边分成 fishing.spots 里的 10 个钓点，按钓鱼等级开
 *   （1 码头、3、5……19，各钓点的新鱼是 skills.fishing.fish 里等级等于它的那几条）。站在哪个钓点由 cast_line 带的位置 spot 定：
 *   落在哪个钓点的 zone（码头本地米的多边形）里就是哪个，都不在为第一个（码头）；没带位置也按码头。
 *   - 门槛：钓鱼等级没到这个钓点的 fishing，或背包里最好的鱼竿差过它的 rod（5 级起要碳素竿，好竿也算），投竿拒绝 SPOT_LOCKED，不扣体力。
 *   - 鱼：这个钓点和比它低的钓点的鱼（内容等级不超过钓点等级）里，这一竿的竿饵钓得到的那些（FishGate.top = 钓点等级）；
 *     所以 4 档出现的权重照旧，码头只有 1 档鱼，越往高越多。
 *   - 经验：钓上一条按钓点给 skills.fishing.xp_by_level[钓点等级]，内容等级就是钓点等级（衰减差 = 钓鱼等级 − 钓点等级，
 *     按现在能去的最高钓点封顶，见 skills.ts contentLevels）。
 *   - 每竿金币：钓上一条另给 售价 × (coins − 1) 金币（码头 ×1 不给，三文鱼钓点 ×1.45 给 0.45 倍售价），零头记在 fishing.carry，
 *     攒满 1 金再给，所以长期正好是倍率；给了多少记在 last.coins。鱼照旧进背包按原价卖。
 *   - 水里那一竿记下钓点 site，结算按它（中途升级、换竿不改这一竿）。没有 fishing.spots 的规则表照 C-775。
 *
 * 咬钩后自己收竿不退（C-260，所有者 SEN-Q-395 cancel_zero_always）：C-241 以后客户端咬钩时才看得到档次，新手期又全退，
 *   改过的客户端会“咬钩后看档次、不是稀有就收竿”。所以咬钩后的 cancel_line（点停止、收线中途切走或卡顿）和放过最晚时刻
 *   没交结果、下次投竿时收掉的线，都算自己收竿：新手期内外一律退 0（鱼饵照用、咬钩照记）。真正失败只有 reel_line：
 *   重放判定脱钩、提竿晚过窗口（客户端错过咬钩时交 hook_ms 大过窗口的一条）、过了最晚时刻才交，新手期退 cast_energy、
 *   过了退 refund_fail。声称提竿晚过窗口时，服务端时钟也要真的过了窗口（REEL_INPUT），不然一咬钩就能报晚拿全退。
 *
 * 稀有材料（SEN-C-780，R41，见 rare.ts）：在钓点咬钩后结算的一竿（上鱼、脱钩、自己收竿都算，咬钩前收线不算）按钓点等级掷珍珠，
 *   夜钓（9 级）起才掉；掷数按存档里服务端定的钥匙（FarmContext.keyed_rolls、rolls.ts，客户端看不到钥匙），所以投竿时客户端看不出这一竿掉不掉。
 *
 * 珍珠钓竿（SEN-C-846，R20“每竿金币 +30%”，所有者 SEN-Q-1401 选 A）：背包里有 coin_bonus 的那件东西（rod_pearl）时，钓上一条的
 *   每竿金币倍率是钓点倍率 × (1 + percent%)（码头 ×1.3、夜钓 ×1.56、三文鱼钓点 ×1.885），照上面另给 售价 × (倍率 − 1)、零头攒着；
 *   没有钓点的规则表按 ×1 算。它不是抛的那根竿（不在 rods 里），脱钩、收竿、鱼笼不给。
 */
import { onLanded, skillLevel } from './skills.js';
import { rollRare, type RareRoll } from './rare.js';
import { blessed, dayKey, maxEnergy, nextTickIn, settleEnergy } from './energy.js';
import { MAX_COINS } from './farm.js';
import { hash32 } from './requests.js';
import type { ParcelFarmState } from './farm.js';
import type { ParcelRules } from './rules.js';

export interface ReelTier { bar_size: number; fish_speed: number; turn_steps: number; gain: number; loss: number }
export interface ReelRules {
  step_ms: number; max_steps: number; bar_acceleration: number; bar_max_speed: number; initial_progress: number;
  /** 鱼竿加宽后的绿条最多占多宽（P0 reel_tier 的 0.45）；条外损耗最少多少（0.04 / 秒）。 */
  max_band: number; min_loss: number;
  /** 档次 "1" "2" "3" → 收线手感（P0 fishing.json 的 Common / Fine / Rare）。 */
  tiers: Record<string, ReelTier>;
}
/** 一根鱼竿：提竿窗口加多少毫秒、绿条加宽多少（0.03 = 3 个百分点）、条外损耗乘多少。rods 按好坏排，后面的好。 */
export interface RodRule { id: string; hook_bonus_ms: number; band_bonus: number; loss_mult: number }
/** 一种鱼饵：各档权重加减（[普通, 优良, 稀有, 传说]），咬钩等待乘多少（蚯蚓 0.5 = 快一倍）。 */
export interface BaitRule { shift: number[]; wait: number }
/**
 * Jasmine 柜台限量的渔具（价格在 economy.buy_prices，不在那里的买不到）：最多拥有几个、每个玩家日最多买几个、要农场几级；
 * SEN-C-775：fishing 是要钓鱼几级（SKILL_LOW）。
 */
export interface GoodsRule { max_owned?: number; daily?: number; min_level?: number; fishing?: number }
/** SEN-C-775：这一竿按钓鱼等级能钓哪些鱼：鱼 → 要的钓鱼等级（levels，没写为 1），top 是现在的钓鱼等级。 */
export interface FishGate { levels: Record<string, number>; top: number }
/** 一种鱼的出现条件（C-310）：rod 是最差要哪根鱼竿（rods 里排在它后面的也行），bait 是要挂哪种饵；不满足就钓不到。 */
export interface FishNeed { rod?: string; bait?: string }
/**
 * SEN-C-796：一个钓点。fishing 是要钓鱼几级（也是它的内容等级），coins 是每竿金币倍率（1 = 不加），rod 是最差要哪根鱼竿，
 * zone 是码头本地米的多边形（站在里面就在这个钓点钓）。spots 按 fishing 从低到高排，第一个是 1 级的码头。
 */
export interface SpotRule { id: string; fishing: number; coins: number; rod?: string; zone: [number, number][] }
export interface FishingRules {
  cast_energy: number;
  /** 咬钩后收线失败（脱钩、提竿晚过窗口）退的体力；咬钩前收线全退 cast_energy，咬钩后自己收竿退 0（C-260）。 */
  refund_fail: number;
  bite_min_ms: number; bite_spread_ms: number; hook_window_ms: number;
  /** 收线小游戏最长 max_steps × step_ms，再宽限这么久还没交结果，这一竿按脱钩算。 */
  settle_grace_ms: number;
  starter_rod: string;
  /** 账号前几次咬钩必上钩（P0 q(219) 的 SURE_BITES = 2）；没有这一项为 0。 */
  sure_bites?: number;
  /** 档次权重 [普通, 优良, 稀有, 传说]。 */
  weights: number[];
  /** 鱼 → 档次（1 起）。售价在 economy.sell_prices。同一档里的先后就是挑鱼的先后。 */
  fish: Record<string, number>;
  /** C-310：鱼在档内的权重，没写的为 1。 */
  fish_weights?: Record<string, number>;
  /** C-310：鱼的出现条件，没写的不要条件。 */
  fish_needs?: Record<string, FishNeed>;
  rods: RodRule[];
  baits: Record<string, BaitRule>;
  goods: Record<string, GoodsRule>;
  reel: ReelRules;
  /** C-297 码头就近钓鱼；没有这一项时不看站的位置。 */
  pier?: PierRules;
  /** SEN-C-796 独立钓点；没有这一项时整个码头一个钓点（C-775）。 */
  spots?: SpotRule[];
  /** SEN-C-846（R20 珍珠钓竿“每竿金币 +30%”）：背包里有 item 时钓上一条的每竿金币倍率再乘 (1 + percent%)（castCoins）。 */
  coin_bonus?: { item: string; percent: number }[];
}

/**
 * C-297：码头哪里能钓（fishableSpot），坐标是码头模型本地 x/z 米。
 * tap_weight 只给客户端挑位置用（走的路 + tap_weight × 离点的那一处水多远，取最小），服务端不看。
 */
export interface PierRules {
  reach_m: number; tap_weight: number; require_spot: boolean;
  walk_polygon: [number, number][]; water_polygon: [number, number][];
}

export interface CastState {
  at: number; bite_at: number;
  /** 咬钩后多久内提竿有效（hook_window_ms + 鱼竿加成）。 */
  hook_ms: number;
  rarity: number; seed: number; bait: string | null; rod: string;
  /** C-297：投竿时站的位置 [x, z]（码头本地米）；C-297 以前的存档、不带位置的旧客户端没有。 */
  spot?: [number, number];
  /** SEN-C-796：这一竿在哪个钓点（fishing.spots 的 id）；SEN-C-796 以前的存档、没有钓点的规则表没有。 */
  site?: string;
}
export type CastResult = 'landed' | 'escaped' | 'cancelled';
export interface FishingState {
  cast: CastState | null;
  casts: number;
  caught: Record<string, number>;
  /** C-237：上一次钓到鱼的时间（委托板鱼单要近期钓过）。 */
  landed_at: number | null;
  gifted_at: number | null;
  bought: { day: string | null; counts: Record<string, number> };
  /** coins 是 SEN-C-796 每竿金币倍率另给的金币（没有时为 0）。 */
  last: { result: CastResult; at: number; fish: string | null; refund: number; coins?: number } | null;
  bites: number;
  /** SEN-C-796：每竿金币倍率还没给出去的零头（大于 0 小于 1，千分之一为单位）；没有零头时不写。 */
  carry?: number;
}

/** 按键记录的时长最多比服务端算的“咬钩到现在”长这么多（时钟取整、请求排队的余量）。 */
export const REPLAY_SLACK_MS = 250;
const ID_RE = /^[a-z0-9_-]{1,64}$/;
const isId = (v: unknown): v is string => typeof v === 'string' && ID_RE.test(v);
const isMap = (v: unknown): v is Record<string, unknown> => Boolean(v) && typeof v === 'object' && !Array.isArray(v);
const count = (v: unknown, min: number, max: number): v is number => Number.isInteger(v) && (v as number) >= min && (v as number) <= max;
const real = (v: unknown, min: number, max: number): v is number => typeof v === 'number' && Number.isFinite(v) && v >= min && v <= max;
/** 码头坐标的边界（米）。 */
export const MAX_PIER_M = 10_000;
const isSpot = (v: unknown): v is [number, number] => Array.isArray(v) && v.length === 2 && v.every(n => real(n, -MAX_PIER_M, MAX_PIER_M));
const isPolygon = (v: unknown): v is [number, number][] => Array.isArray(v) && v.length >= 3 && v.length <= 4096 && v.every(isSpot);

/** fishing 规则的边界；没有这一项等于不能钓鱼。 */
export function parseFishingRules(r: ParcelRules, fail: (what: string) => never): void {
  const f = r.fishing;
  if (f === undefined) return;
  if (!isMap(f) || !count(f.cast_energy, 0, 1000) || !count(f.refund_fail, 0, f.cast_energy) || !count(f.bite_min_ms, 0, 60_000)
    || !count(f.bite_spread_ms, 1, 60_000) || !count(f.hook_window_ms, 100, 60_000) || !count(f.settle_grace_ms, 0, 600_000)
    || !isId(f.starter_rod) || (f.sure_bites !== undefined && !count(f.sure_bites, 0, 100))) fail('fishing 不对');
  if (!Array.isArray(f.weights) || f.weights.length < 1 || f.weights.length > 9 || !f.weights.every(w => count(w, 0, 10_000))
    || !f.weights.some(w => w > 0)) fail('fishing.weights 不对');
  if (!isMap(f.fish) || !Object.keys(f.fish).length) fail('fishing.fish 不能为空');
  for (const [id, tier] of Object.entries(f.fish)) {
    if (!isId(id) || !count(tier, 1, f.weights.length)) fail(`fishing.fish.${id} 不对`);
    if (!Object.hasOwn(r.economy.sell_prices, id)) fail(`fishing.fish.${id} 没有售价`);
  }
  for (let t = 1; t <= f.weights.length; t++) if (f.weights[t - 1] > 0 && !Object.values(f.fish).includes(t)) fail(`fishing 第 ${t} 档没有鱼`);
  if (!Array.isArray(f.rods) || !f.rods.length) fail('fishing.rods 不能为空');
  const rods = new Set<string>();
  for (const rod of f.rods) {
    if (!isMap(rod) || !isId(rod.id) || rods.has(rod.id) || !count(rod.hook_bonus_ms, 0, 60_000) || !real(rod.band_bonus, 0, 1)
      || !real(rod.loss_mult, 0, 10)) fail(`fishing.rods.${rod?.id} 不对`);
    rods.add(rod.id);
  }
  if (!rods.has(f.starter_rod)) fail('fishing.starter_rod 不在 rods 里');
  if (!isMap(f.baits)) fail('fishing.baits 不对');
  for (const [id, b] of Object.entries(f.baits))
    if (!isId(id) || rods.has(id) || !isMap(b) || !Array.isArray(b.shift) || b.shift.length !== f.weights.length
      || !b.shift.every(n => count(n, -10_000, 10_000)) || !real(b.wait, 0.05, 10)) fail(`fishing.baits.${id} 不对`);
  if (f.fish_weights !== undefined) {
    if (!isMap(f.fish_weights)) fail('fishing.fish_weights 不对');
    for (const [id, n] of Object.entries(f.fish_weights))
      if (!Object.hasOwn(f.fish, id) || !count(n, 1, 10_000)) fail(`fishing.fish_weights.${id} 不对`);
  }
  if (f.fish_needs !== undefined) {
    if (!isMap(f.fish_needs)) fail('fishing.fish_needs 不对');
    for (const [id, need] of Object.entries(f.fish_needs))
      if (!Object.hasOwn(f.fish, id) || !isMap(need) || Object.keys(need).some(k => k !== 'rod' && k !== 'bait')
        || (need.rod !== undefined && !(typeof need.rod === 'string' && rods.has(need.rod)))
        || (need.bait !== undefined && !(typeof need.bait === 'string' && Object.hasOwn(f.baits, need.bait))))
        fail(`fishing.fish_needs.${id} 不对`);
  }
  // 每根鱼竿、挂什么饵（或不挂）都要有能抽的档，不然这一竿无鱼可钓。
  for (const rod of f.rods) for (const bait of [null, ...Object.keys(f.baits)])
    if (!tierWeights(f, bait, rod.id).some(w => w > 0)) fail(`fishing：${rod.id}${bait ? ` 挂 ${bait}` : ''} 什么鱼都钓不到`);
  if (!isMap(f.goods)) fail('fishing.goods 不对');
  for (const [id, g] of Object.entries(f.goods))
    if (!isId(id) || !isMap(g)
      || (g.max_owned !== undefined && !count(g.max_owned, 1, 999)) || (g.daily !== undefined && !count(g.daily, 1, 999))
      || (g.min_level !== undefined && !count(g.min_level, 1, 99)) || (g.fishing !== undefined && !count(g.fishing, 1, 99)))
      fail(`fishing.goods.${id} 不对`);
  if (f.coin_bonus !== undefined && (!Array.isArray(f.coin_bonus)
    || !f.coin_bonus.every(b => isMap(b) && isId(b.item) && !rods.has(b.item) && count(b.percent, 1, 1000)))) fail('fishing.coin_bonus 不对');
  const q = f.reel;
  if (!isMap(q) || !count(q.step_ms, 10, 1000) || !count(q.max_steps, 1, 10_000) || !real(q.bar_acceleration, 0, 100)
    || !real(q.bar_max_speed, 0, 100) || !real(q.initial_progress, 0.01, 0.99) || !real(q.max_band, 0.01, 1) || !real(q.min_loss, 0, 100)
    || !isMap(q.tiers)) fail('fishing.reel 不对');
  for (let t = 1; t <= f.weights.length; t++) {
    const tier = q.tiers[String(t)];
    if (!isMap(tier) || !real(tier.bar_size, 0.01, 1) || !real(tier.fish_speed, 0, 100) || !count(tier.turn_steps, 1, 10_000)
      || !real(tier.gain, 0, 100) || !real(tier.loss, 0, 100)) fail(`fishing.reel.tiers.${t} 不对`);
  }
  const p = f.pier;
  if (p !== undefined && (!isMap(p) || !real(p.reach_m, 0.01, 100) || !real(p.tap_weight, 0, 100) || typeof p.require_spot !== 'boolean'
    || !isPolygon(p.walk_polygon) || !isPolygon(p.water_polygon)))
    fail('fishing.pier 不对');
  if (f.spots !== undefined) {
    if (!Array.isArray(f.spots) || !f.spots.length || f.spots.length > 99) fail('fishing.spots 不对');
    const ids = new Set<string>();
    let last = 0;
    for (const sp of f.spots) {
      if (!isMap(sp) || !isId(sp.id) || ids.has(sp.id) || !count(sp.fishing, last + 1, 99) || !real(sp.coins, 1, 10)
        || (sp.rod !== undefined && !(typeof sp.rod === 'string' && rods.has(sp.rod))) || !isPolygon(sp.zone)
        || Object.keys(sp).some(k => !['id', 'fishing', 'coins', 'rod', 'zone'].includes(k))) fail(`fishing.spots.${sp?.id} 不对`);
      if (!ids.size && sp.fishing !== 1) fail('fishing.spots 第一个要是 1 级');
      ids.add(sp.id);
      last = sp.fishing;
    }
  }
}

/** SEN-C-796：钓点和技能表对得上（rules.ts 在 parseSkillRules 之后调用）：要有 skills，每个钓点至少一条新鱼，每条鱼的等级都有钓点。 */
export function parseFishingSpots(r: ParcelRules, fail: (what: string) => never): void {
  const spots = r.fishing?.spots;
  if (!spots) return;
  if (!r.skills) fail('fishing.spots 要有 skills');
  const levels = new Set(spots.map(sp => sp.fishing));
  for (const sp of spots)
    if (!Object.values(r.skills.fishing.fish).includes(sp.fishing)) fail(`fishing.spots.${sp.id} 没有 ${sp.fishing} 级的鱼`);
  for (const [fish, lv] of Object.entries(r.skills.fishing.fish))
    if (Object.hasOwn(r.fishing!.fish, fish) && !levels.has(lv)) fail(`skills.fishing.fish.${fish} 的 ${lv} 级没有钓点`);
}

/** SEN-C-796：站在 (x, z) 是哪个钓点：第一个 zone 包含它的；都不在、没带位置为第一个（码头）。没有钓点的规则表为 undefined。 */
export function spotAt(f: FishingRules, at: [number, number] | null | undefined): SpotRule | undefined {
  if (!f.spots) return undefined;
  if (at) for (const sp of f.spots) if (insidePolygon(at[0], at[1], sp.zone)) return sp;
  return f.spots[0];
}

/** SEN-C-796：在这个钓点投竿差什么：钓鱼等级没到为 {need: 等级}，鱼竿差为 {rod}；都够为 null。 */
export function spotLack(f: FishingRules, sp: SpotRule, level: number, rod: string): { need?: number; rod?: string } | null {
  if (level < sp.fishing) return { need: sp.fishing };
  if (sp.rod !== undefined && f.rods.findIndex(r => r.id === rod) < f.rods.findIndex(r => r.id === sp.rod)) return { rod: sp.rod };
  return null;
}

/** 点 (x, z) 在多边形里（射线法，边上的点按哪一侧算由这条公式定；客户端 parcel_fishing.gd inside 一字不差）。 */
export function insidePolygon(x: number, z: number, poly: [number, number][]): boolean {
  let inside = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const [xi, zi] = poly[i], [xj, zj] = poly[j];
    if ((zi > z) !== (zj > z) && x < (xj - xi) * (z - zi) / (zj - zi) + xi) inside = !inside;
  }
  return inside;
}

/** 点 (x, z) 到多边形边界的最短距离（米）。 */
export function edgeDistance(x: number, z: number, poly: [number, number][]): number {
  let best = Infinity;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const [ax, az] = poly[j], [bx, bz] = poly[i];
    const dx = bx - ax, dz = bz - az, len = dx * dx + dz * dz;
    const t = len > 0 ? clamp(((x - ax) * dx + (z - az) * dz) / len, 0, 1) : 0;
    const ex = ax + t * dx - x, ez = az + t * dz - z;
    const d = Math.sqrt(ex * ex + ez * ez);
    if (d < best) best = d;
  }
  return best;
}

/** C-297：站在 (x, z) 能不能钓：在走道里、不在水里、离水面边界不超过 reach_m。码头和岛的任何边缘都一样算。 */
export function fishableSpot(p: PierRules, x: number, z: number): boolean {
  return insidePolygon(x, z, p.walk_polygon) && !insidePolygon(x, z, p.water_polygon) && edgeDistance(x, z, p.water_polygon) <= p.reach_m;
}

export function emptyFishing(): FishingState {
  return { cast: null, casts: 0, caught: {}, landed_at: null, gifted_at: null, bought: { day: null, counts: {} }, last: null, bites: 0 };
}

const isCast = (v: unknown): v is CastState => {
  const c = v as CastState;
  return isMap(c) && Number.isFinite(c.at) && Number.isFinite(c.bite_at) && count(c.hook_ms, 0, 600_000) && count(c.rarity, 1, 9)
    && count(c.seed, 0, 0xFFFFFFFF) && (c.bait === null || isId(c.bait)) && isId(c.rod) && (c.spot === undefined || isSpot(c.spot))
    && (c.site === undefined || isId(c.site));
};

/**
 * 存档里的 fishing：没有（C-232 以前的存档）按没钓过读，不成形的部分丢掉。返回新对象。
 * bites 没有（C-252 以前的存档）时按 casts 减去水里还没结算的一竿算：咬钩前收线的也算进去了，只会少给必上钩、不会多给。
 */
export function fishingOf(raw: unknown): FishingState {
  const out = emptyFishing();
  if (!isMap(raw)) return out;
  if (isCast(raw.cast)) out.cast = { ...raw.cast, ...(raw.cast.spot ? { spot: [raw.cast.spot[0], raw.cast.spot[1]] as [number, number] } : {}) };
  if (count(raw.casts, 0, 2 ** 31 - 1)) out.casts = raw.casts;
  if (isMap(raw.caught)) for (const [id, n] of Object.entries(raw.caught)) if (isId(id) && count(n, 1, 2 ** 31 - 1)) out.caught[id] = n;
  if (Number.isFinite(raw.landed_at)) out.landed_at = raw.landed_at as number;
  if (Number.isFinite(raw.gifted_at)) out.gifted_at = raw.gifted_at as number;
  const b = raw.bought;
  if (isMap(b) && typeof b.day === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(b.day) && isMap(b.counts)) {
    out.bought.day = b.day;
    for (const [id, n] of Object.entries(b.counts)) if (isId(id) && count(n, 1, 100_000)) out.bought.counts[id] = n;
  }
  const l = raw.last as FishingState['last'];
  if (isMap(l) && ['landed', 'escaped', 'cancelled'].includes(l.result as string) && Number.isFinite(l.at)
    && (l.fish === null || isId(l.fish)) && count(l.refund, 0, 10_000)) {
    out.last = { result: l.result, at: l.at, fish: l.fish, refund: l.refund };
    if (count(l.coins, 1, 1_000_000)) out.last.coins = l.coins;
  }
  out.bites = count(raw.bites, 0, 2 ** 31 - 1) ? raw.bites : Math.max(0, out.casts - (out.cast ? 1 : 0));
  if (real(raw.carry, 0.001, 1) && raw.carry < 1) out.carry = Math.round(raw.carry * 1000) / 1000;
  return out;
}

/** 水里这一竿是账号前 sure_bites 次咬钩之一（P0 sureBite）：bites 只在结算时变，水里同时只有一竿。 */
export function sureBite(f: FishingRules, fs: FishingState): boolean {
  return fs.bites < (f.sure_bites ?? 0);
}

/** 背包里最好的一根鱼竿（rods 里排在后面的好）；一根都没有为 null。 */
export function bestRod(f: FishingRules, bag: Record<string, number>): RodRule | null {
  for (let i = f.rods.length - 1; i >= 0; i--) if ((bag[f.rods[i].id] ?? 0) > 0) return f.rods[i];
  return null;
}

/** 这一档鱼在这根鱼竿上的收线手感（P0 reel_tier）：绿条加宽到 max_band 为止，条外损耗乘鱼竿的倍数、不低于 min_loss。 */
export function reelTier(f: FishingRules, rarity: number, rod: RodRule): ReelTier {
  const t = f.reel.tiers[String(rarity)];
  return { ...t, bar_size: Math.min(f.reel.max_band, t.bar_size + rod.band_bonus), loss: Math.max(f.reel.min_loss, t.loss * rod.loss_mult) };
}

export interface ReelSim { step: number; bar: number; velocity: number; fish: number; target: number; rng: number; progress: number;
  outcome: 'playing' | 'caught' | 'escaped' }
export function initialReel(f: FishingRules, seed: number): ReelSim {
  return { step: 0, bar: 0.5, velocity: 0, fish: 0.5, target: 0.5, rng: seed >>> 0, progress: f.reel.initial_progress, outcome: 'playing' };
}
const clamp = (v: number, low: number, high: number): number => v < low ? low : v > high ? high : v;
/** Godot 的 move_toward，逐位相同。 */
const moveToward = (from: number, to: number, delta: number): number => Math.abs(to - from) <= delta ? to : from + Math.sign(to - from) * delta;
/**
 * 收线小游戏走一步（step_ms）。和客户端 parcel_fishing.gd step 的每一步运算、先后都一样，结果逐位相同：
 * 鱼每 turn_steps 步换一个目标（线性同余随机数），朝它游；按住条往上加速、松开往下，碰到头停住；鱼在条里进度涨，不在掉。
 */
export function stepReel(f: FishingRules, s: ReelSim, held: boolean, tier: ReelTier): void {
  if (s.outcome !== 'playing') return;
  const q = f.reel, dt = q.step_ms / 1000;
  if (s.step % tier.turn_steps === 0) {
    s.rng = (Math.imul(s.rng, 1664525) + 1013904223) >>> 0;
    s.target = 0.1 + s.rng / 4294967296 * 0.8;
  }
  s.fish = moveToward(s.fish, s.target, tier.fish_speed * dt);
  s.velocity = clamp(s.velocity + (held ? 1 : -1) * q.bar_acceleration * dt, -q.bar_max_speed, q.bar_max_speed);
  const half = tier.bar_size * 0.5;
  s.bar = clamp(s.bar + s.velocity * dt, half, 1 - half);
  if (s.bar === half || s.bar === 1 - half) s.velocity = 0;
  const inside = Math.abs(s.fish - s.bar) <= half;
  s.progress = clamp(s.progress + (inside ? tier.gain : -tier.loss) * dt, 0, 1);
  s.step += 1;
  if (s.progress >= 1) s.outcome = 'caught';
  else if (s.progress <= 0 || s.step >= q.max_steps) s.outcome = 'escaped';
}

/** 按 inputs 从头重放：每一位走一步。记录走完时还在玩、或走完前已经分出结果（多交了位）都算不成形，返回 null。 */
export function replayReel(f: FishingRules, seed: number, tier: ReelTier, inputs: string): ReelSim | null {
  const s = initialReel(f, seed);
  for (const bit of inputs) {
    if (s.outcome !== 'playing') return null;
    stepReel(f, s, bit === '1', tier);
  }
  return s.outcome === 'playing' ? null : s;
}

/** 没有服务端随机数时这一竿的种子：本块地、投竿时间、第几竿（客户端本地替身、共用用例用同一个算法）。正式服不用它（C-241）。 */
export const castSeed = (parcel: string, now: number, casts: number): number => hash32(`${parcel}:${now}:${casts}`);

/**
 * SEN-C-775：这个存档现在的钓鱼门槛；没有技能规则为 undefined（不按等级挡）。
 * SEN-C-796：在钓点 site（id）钓时，top 是那个钓点的等级（钓点和比它低的钓点的鱼）。
 */
export function fishGate(rules: ParcelRules, s: ParcelFarmState, site?: string): FishGate | undefined {
  if (!rules.skills) return undefined;
  const sp = site === undefined ? undefined : rules.fishing?.spots?.find(x => x.id === site);
  return { levels: rules.skills.fishing.fish, top: sp ? sp.fishing : skillLevel(rules, s, 'fishing') };
}

/**
 * 这条鱼这一竿能不能钓到（C-310）：rod 是这一竿用的鱼竿（背包里最好的一根），bait 是挂的饵。
 * SEN-C-775：gate 给了时钓鱼等级还要到这条鱼的等级。
 */
export function catchable(f: FishingRules, fish: string, rod: string, bait: string | null, gate?: FishGate): boolean {
  if (gate && (gate.levels[fish] ?? 1) > gate.top) return false;
  const need = f.fish_needs?.[fish];
  if (!need) return true;
  if (need.bait !== undefined && need.bait !== bait) return false;
  if (need.rod !== undefined) {
    const at = f.rods.findIndex(r => r.id === rod);
    if (at < 0 || at < f.rods.findIndex(r => r.id === need.rod)) return false;
  }
  return true;
}

/** 这一档里这一竿能钓到的鱼，按配置先后，带档内权重。 */
function tierPool(f: FishingRules, rarity: number, rod: string, bait: string | null, gate?: FishGate): [string, number][] {
  return Object.keys(f.fish).filter(id => f.fish[id] === rarity && catchable(f, id, rod, bait, gate)).map(id => [id, f.fish_weights?.[id] ?? 1]);
}

/** 这一竿各档的权重：档权重加上鱼饵的加减（不低于 0），这一竿一条都钓不到的档为 0。 */
function tierWeights(f: FishingRules, bait: string | null, rod: string, gate?: FishGate): number[] {
  const shift = bait ? f.baits[bait]?.shift ?? [] : [];
  return f.weights.map((w, i) => (tierPool(f, i + 1, rod, bait, gate).length ? Math.max(0, w + (shift[i] ?? 0)) : 0));
}

/** 按种子抽档次：权重加上鱼饵的加减（不低于 0），这一竿（rod 鱼竿、bait 饵）钓不到鱼的档不抽。 */
export function rollRarity(f: FishingRules, seed: number, bait: string | null, rod: string, gate?: FishGate): number {
  const weights = tierWeights(f, bait, rod, gate);
  const total = weights.reduce((a, b) => a + b, 0);
  let roll = hash32(`${seed}:r`) % total;
  for (let i = 0; i < weights.length; i++) {
    if (roll < weights[i]) return i + 1;
    roll -= weights[i];
  }
  return weights.findIndex(w => w > 0) + 1;
}

/**
 * 上钩时这一档里给哪条鱼：按种子在这一竿（rod、bait）能钓到的这一档鱼里按 fish_weights 挑（按配置先后）。
 * 都钓不到（只在水里的线投下后规则改了时）就在这一档全部鱼里挑。
 */
export function pickFish(f: FishingRules, seed: number, rarity: number, rod: string, bait: string | null, gate?: FishGate): string {
  let pool = tierPool(f, rarity, rod, bait, gate);
  if (!pool.length) pool = Object.keys(f.fish).filter(id => f.fish[id] === rarity).map(id => [id, f.fish_weights?.[id] ?? 1]);
  let roll = hash32(`${seed}:f`) % pool.reduce((a, [, w]) => a + w, 0);
  for (const [id, w] of pool) {
    if (roll < w) return id;
    roll -= w;
  }
  return pool[0][0];
}

/** 这一竿最晚什么时候还能交结果：咬钩 + 提竿窗口 + 整局收线 + 宽限。过了按脱钩结算。 */
export const castDeadline = (f: FishingRules, c: CastState): number =>
  c.bite_at + c.hook_ms + f.reel.max_steps * f.reel.step_ms + f.settle_grace_ms;

export type FishingCommand =
  /** 第一次到码头：送一根新手竿（只送一次）。 */
  | { type: 'visit_pier' }
  /** 投竿；bait 是要挂的鱼饵（背包里要有），不挂为 null。用背包里最好的一根鱼竿。spot 是站的位置（C-297），旧客户端不带为 null。 */
  | { type: 'cast_line'; bait: string | null; spot?: [number, number] | null }
  /** 收线：hook_ms 是提竿时离咬钩多少毫秒，inputs 是从提竿起每 step_ms 一位的按键记录。 */
  | { type: 'reel_line'; hook_ms: number; inputs: string }
  /** 不钓了：咬钩前收线全退体力、鱼饵不用；咬钩后收线（半途放弃）按脱钩算、体力不退（C-260）。 */
  | { type: 'cancel_line' };
export const FISHING_COMMANDS = ['visit_pier', 'cast_line', 'reel_line', 'cancel_line'] as const;

/** 请求体里钓鱼命令的形状检查；不是钓鱼命令返回 undefined，形状不对返回 null。 */
export function parseFishingCommand(c: Record<string, unknown>, maxSteps = 10_000): FishingCommand | null | undefined {
  switch (c.type) {
    case 'visit_pier': case 'cancel_line':
      return { type: c.type };
    case 'cast_line':
      if (c.bait !== undefined && c.bait !== null && (typeof c.bait !== 'string' || c.bait.length > 64)) return null;
      if (c.spot !== undefined && c.spot !== null && !isSpot(c.spot)) return null;
      return { type: 'cast_line', bait: typeof c.bait === 'string' ? c.bait : null, spot: isSpot(c.spot) ? [c.spot[0], c.spot[1]] : null };
    case 'reel_line':
      if (!count(c.hook_ms, 0, 600_000) || typeof c.inputs !== 'string' || c.inputs.length < 1 || c.inputs.length > maxSteps
        || !/^[01]+$/.test(c.inputs)) return null;
      return { type: 'reel_line', hook_ms: c.hook_ms, inputs: c.inputs };
    default:
      return undefined;
  }
}

type Fail<R> = (code: string, detail?: Record<string, unknown>) => R;

/**
 * 回给客户端的 fishing（C-241）：服务端时间 at 还没到这一竿的咬钩时刻时，去掉 rarity 和 seed（能推出鱼档次和鱼种的只有这两项），
 * 别的照旧；到了咬钩时刻原样给。不改传入的对象；没有 fishing 返回 undefined。
 */
export function castView(raw: FishingState | undefined, at: number): FishingState | undefined {
  if (!raw || !raw.cast || at >= raw.cast.bite_at) return raw;
  const { rarity: _rarity, seed: _seed, ...hidden } = raw.cast;
  return { ...raw, cast: hidden as CastState };
}

/** 退体力（脱钩 3、新手期脱钩和咬钩前收线 5、咬钩后自己收竿 0）：先结算到 now，加到上限为止；到上限时计时停在 now。 */
function refund(rules: ParcelRules, s: ParcelFarmState, now: number, n: number): number {
  const e = settleEnergy(rules, s, now), max = maxEnergy(rules, s);
  const back = Math.max(0, Math.min(n, max - e.value));
  e.value += back;
  if (e.value >= max) e.at = now;
  return back;
}

/**
 * 收掉水里这一竿：上钩给 fish，脱钩退 refund_fail（新手期里全退 cast_energy），咬钩前收线全退；gaveUp 是咬钩后自己收竿
 * （C-260），按脱钩记、体力不退。咬钩后结算的用掉鱼饵、记一次咬钩（bites）。
 */
function settle(rules: ParcelRules, s: ParcelFarmState, fs: FishingState, now: number, result: CastResult, fish: string | null,
  gaveUp = false, rare?: RareRoll): void {
  const f = rules.fishing!, c = fs.cast!;
  fs.cast = null;
  let back = 0, coins = 0;
  if (result === 'landed' && fish) {
    s.bag[fish] = (s.bag[fish] ?? 0) + 1;
    fs.caught[fish] = (fs.caught[fish] ?? 0) + 1;
    fs.landed_at = now;
    // SEN-C-754：钓上一条给钓鱼经验；SEN-C-796：在钓点钓的按钓点的等级给，再按钓点的每竿金币倍率另给金币；SEN-C-846：珍珠钓竿再乘。
    const sp = c.site === undefined ? undefined : f.spots?.find(x => x.id === c.site);
    onLanded(rules, s, fish, sp?.fishing);
    const mult = castCoins(f, s.bag, sp?.coins ?? 1);
    if (mult > 1) coins = spotCoins(rules, s, fs, fish, mult);
  } else back = refund(rules, s, now, result === 'cancelled' ? f.cast_energy : gaveUp ? 0 : blessed(rules, s, now) ? f.cast_energy : f.refund_fail);
  if (result !== 'cancelled') fs.bites += 1;
  // SEN-C-780（R41）：在钓点咬钩后结算的一竿（上鱼、脱钩、自己收竿）是“抛一竿”，按钓点等级掷珍珠；咬钩前收线全退体力，不算。
  const site = c.site === undefined ? undefined : f.spots?.find(x => x.id === c.site);
  if (result !== 'cancelled' && site) rollRare(rules, s, 'fishing', site.fishing, 1, rare);
  if (result !== 'cancelled' && c.bait && (s.bag[c.bait] ?? 0) > 0) {
    s.bag[c.bait] -= 1;
    if (s.bag[c.bait] <= 0) delete s.bag[c.bait];
  }
  fs.last = { result, at: now, fish: result === 'landed' ? fish : null, refund: back, ...(coins > 0 ? { coins } : {}) };
}

/**
 * SEN-C-846：钓上一条的每竿金币倍率：钓点倍率 spot 乘上背包里有的 coin_bonus 东西的 (1 + percent%)（几样都有时百分比加起来）；
 * 都没有时就是 spot。客户端 parcel_fishing.gd cast_coins 一字不差（同样先乘后除，浮点结果逐位相同）。
 */
export function castCoins(f: FishingRules, bag: Record<string, number>, spot: number): number {
  let percent = 0;
  for (const b of f.coin_bonus ?? []) if ((bag[b.item] ?? 0) > 0) percent += b.percent;
  return percent > 0 ? spot * (100 + percent) / 100 : spot;
}

/**
 * SEN-C-796 每竿金币：售价 × (倍率 − 1) 加上次的零头，整数部分给金币（金币到上限为止），零头留到下一条。返回给了多少。
 * 先乘 1000 取整再算，客户端 parcel_fishing.gd 一字不差（浮点误差不会让两边差一金）。
 */
function spotCoins(rules: ParcelRules, s: ParcelFarmState, fs: FishingState, fish: string, mult: number): number {
  const milli = Math.round((rules.economy.sell_prices[fish] ?? 0) * (mult - 1) * 1000) + Math.round((fs.carry ?? 0) * 1000);
  const whole = Math.floor(milli / 1000);
  if (milli > whole * 1000) fs.carry = (milli - whole * 1000) / 1000;
  else delete fs.carry;
  const paid = Math.max(0, Math.min(whole, MAX_COINS - s.coins));
  s.coins += paid;
  return paid;
}

/**
 * 一条钓鱼命令（farm.ts applyFarmCommands 里调用，体力已结算到 now）。成功返回 null 并改 s.fishing，拒绝返回原因、不改存档。
 * randomSeed 是服务端的随机种子来源（C-241，0 到 2^32-1）；不传时按 castSeed 算（客户端本地替身、共用用例）。
 */
export function fishingCommand<R>(rules: ParcelRules, s: ParcelFarmState, c: FishingCommand, now: number, parcel: string, fail: Fail<R>,
  randomSeed?: () => number, rare?: RareRoll): R | null {
  const f = rules.fishing;
  if (!f) return fail('NO_FISHING');
  const fs = fishingOf(s.fishing);
  const active = fs.cast;
  switch (c.type) {
    case 'visit_pier': {
      if (fs.gifted_at !== null) return fail('PIER_GIFTED');
      fs.gifted_at = now;
      s.bag[f.starter_rod] = (s.bag[f.starter_rod] ?? 0) + 1;
      break;
    }
    case 'cast_line': {
      if (active && now <= castDeadline(f, active)) return fail('ALREADY_CASTING', { bite_at: active.bite_at });
      // C-297：站的位置要能钓（离水不超过 reach_m）。
      if (f.pier) {
        if (!c.spot) {
          if (f.pier.require_spot) return fail('NO_SPOT');
        } else if (!fishableSpot(f.pier, c.spot[0], c.spot[1])) return fail('SPOT_FAR', { reach_m: f.pier.reach_m });
      }
      const rod = bestRod(f, s.bag);
      if (!rod) return fail('NO_ROD', { item: f.starter_rod });
      // SEN-C-796：站的钓点要钓鱼到级、鱼竿够好（5 级起碳素竿）。
      const site = spotAt(f, c.spot);
      if (site) {
        const level = skillLevel(rules, s, 'fishing');
        const lack = spotLack(f, site, level, rod.id);
        if (lack) return fail('SPOT_LOCKED', { spot: site.id, fishing: site.fishing, level, ...(site.rod ? { rod: site.rod } : {}), ...lack });
      }
      if (c.bait !== null && (!Object.hasOwn(f.baits, c.bait) || !((s.bag[c.bait] ?? 0) > 0))) return fail('NO_BAIT', { item: c.bait });
      // 上一竿放过了最晚交结果的时刻还没交：算自己收竿（C-260，退 0、用掉它的饵），再看体力够不够这一竿。
      if (active) settle(rules, s, fs, now, 'escaped', null, true, rare);
      if (c.bait !== null && !((s.bag[c.bait] ?? 0) > 0)) return fail('NO_BAIT', { item: c.bait });
      const e = s.energy!;
      if (e.value < f.cast_energy) return fail('NO_ENERGY', { need: f.cast_energy, have: e.value, next_in: nextTickIn(rules, s, now) });
      if (e.value >= maxEnergy(rules, s)) e.at = now;
      e.value -= f.cast_energy;
      const seed = randomSeed ? randomSeed() >>> 0 : castSeed(parcel, now, fs.casts);
      fs.casts += 1;
      const wait = c.bait ? f.baits[c.bait].wait : 1;
      const bite = Math.round((f.bite_min_ms + (hash32(`${seed}:b`) % f.bite_spread_ms)) * wait);
      fs.cast = { at: now, bite_at: now + bite, hook_ms: f.hook_window_ms + rod.hook_bonus_ms,
        rarity: rollRarity(f, seed, c.bait, rod.id, fishGate(rules, s, site?.id)), seed,
        bait: c.bait, rod: rod.id, ...(f.pier && c.spot ? { spot: c.spot } : {}), ...(site ? { site: site.id } : {}) };
      break;
    }
    case 'reel_line': {
      if (!active) return fail('NO_CAST');
      if (now < active.bite_at) return fail('TOO_EARLY', { bite_at: active.bite_at });
      // 前两口必上钩（P0 q(219)）：提竿窗口不过期，按键不重放，收上来就是这一档里按种子挑的鱼；只挡快过服务端时钟的记录。
      if (sureBite(f, fs)) {
        if (active.bite_at + c.hook_ms + c.inputs.length * f.reel.step_ms > now + REPLAY_SLACK_MS) return fail('REEL_INPUT', { reason: 'too_fast' });
        settle(rules, s, fs, now, 'landed', pickFish(f, active.seed, active.rarity, active.rod, active.bait, fishGate(rules, s, active.site)), false, rare);
        break;
      }
      // 过了最晚交结果的时刻，或提竿晚过窗口：没钩上，按脱钩算。报提竿晚过窗口时，服务端时钟也要过了那一刻（C-260）。
      if (now > castDeadline(f, active)) {
        settle(rules, s, fs, now, 'escaped', null, false, rare);
        break;
      }
      if (c.hook_ms > active.hook_ms) {
        if (active.bite_at + c.hook_ms > now + REPLAY_SLACK_MS) return fail('REEL_INPUT', { reason: 'too_fast' });
        settle(rules, s, fs, now, 'escaped', null, false, rare);
        break;
      }
      // 记录的时长不能长过服务端从咬钩到现在的时间：客户端的咬钩时刻只会比服务端晚（收到回复才开始数）。
      if (active.bite_at + c.hook_ms + c.inputs.length * f.reel.step_ms > now + REPLAY_SLACK_MS)
        return fail('REEL_INPUT', { reason: 'too_fast' });
      const rod = f.rods.find(r => r.id === active.rod) ?? f.rods[0];
      const sim = replayReel(f, active.seed, reelTier(f, active.rarity, rod), c.inputs);
      if (!sim) return fail('REEL_INPUT', { reason: 'unfinished' });
      settle(rules, s, fs, now, sim.outcome === 'caught' ? 'landed' : 'escaped', sim.outcome === 'caught' ? pickFish(f, active.seed, active.rarity, active.rod, active.bait, fishGate(rules, s, active.site)) : null, false, rare);
      break;
    }
    case 'cancel_line': {
      if (!active) return fail('NO_CAST');
      settle(rules, s, fs, now, now < active.bite_at ? 'cancelled' : 'escaped', null, now >= active.bite_at, rare);
      break;
    }
  }
  s.fishing = fs;
  return null;
}

/**
 * 在 Jasmine 柜台买限量的渔具（farm.ts buy 里调用，单价已核过）：鱼竿每种最多一根，鱼饵每个玩家日限量；SEN-C-775 起按钓鱼等级开（goods.fishing）。
 * 不限量的物品返回 null；够条件时把今天买的数记上（买成了才记，farm.ts 扣金币前调用、失败整批不写）。
 */
export function goodsRefusal<R>(rules: ParcelRules, s: ParcelFarmState, item: string, n: number, now: number, fail: Fail<R>): R | null {
  const g = rules.fishing && Object.hasOwn(rules.fishing.goods, item) ? rules.fishing.goods[item] : undefined;
  if (!g) return null;
  const level = Number.isInteger(s.level) && s.level >= 1 ? s.level : 1;
  if (g.min_level !== undefined && level < g.min_level) return fail('CONDITION_NOT_MET', { level, min_level: g.min_level });
  // SEN-C-775（R40）：竿饵按钓鱼等级卖。
  if (g.fishing !== undefined) {
    const have = skillLevel(rules, s, 'fishing');
    if (have < g.fishing) return fail('SKILL_LOW', { skill: 'fishing', level: have, need: g.fishing });
  }
  if (g.max_owned !== undefined && (s.bag[item] ?? 0) + n > g.max_owned) return fail('ALREADY_OWNED', { item, max: g.max_owned });
  if (g.daily !== undefined) {
    const fs = fishingOf(s.fishing), day = dayKey(rules, now);
    if (fs.bought.day !== day) fs.bought = { day, counts: {} };
    const had = fs.bought.counts[item] ?? 0;
    if (had + n > g.daily) return fail('DAILY_LIMIT', { item, limit: g.daily, bought: had });
    fs.bought.counts[item] = had + n;
    s.fishing = fs;
  }
  return null;
}

