/**
 * 动态农场地块接口（C-31）。身份沿用 /v1/auth 的 Bearer token：读接口游客也能用，
 * 认领、地块内命令和放弃需要账号（开发服 GUEST_WRITES=1 时游客也可写），与 /v1/farms 一致。
 * 装上即建号（C-100，PARCEL_GUEST_WRITES=1）只放开认领、进入（发赠品）和地块内命令（存档、市场、木匠）给游客；
 * 放弃重选和 Journey 其它写接口不变。接口与表结构说明见 docs/plans/C-31.md、docs/plans/C-100.md。
 * 第二、三块地（SEN-C-779，docs/plans/C-779.md）：进入、命令、读农场都可以带 parcel_id 指定玩家的哪块地（不带为第一块地）；
 * 买地 POST /v1/parcels/mine/plots、报价 GET /v1/parcels/mine/plots/offer、放弃新地 POST /v1/parcels/mine/plots/abandon。
 */
import { randomBytes, randomInt } from 'node:crypto';
import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import type { PlayerRow } from '../http/store.js';
import { EVENTS, farmCommandEvents } from '../analytics/events.js';
import { NO_ANALYTICS, type Analytics } from '../analytics/mixpanel.js';
import { energyOf } from './energy.js';
import { landCap } from './land.js';
import { abandonPlotFarm, applyFarmCommands, emptyFarm, grant, parseFarmCommands, rebaseFarm, retireDraftBuildings, settleFarm, SPATIAL_COMMANDS, welcome, withEconomy, type FarmOutcome } from './farm.js';
import { GeometryUnavailable, type ParcelGeometry, type ParcelGeometrySource } from './geometry.js';
import { parseYard, type YardMap } from './regrow.js';
import { planYard, type YardRecipe } from './yard.js';
import { castView } from './fishing.js';
import { rollKeyOf, rollsView, withRollKey } from './rolls.js';
import { settlePizza } from './pizza.js';
import { mapMini } from './map_mini.js';
import { settleBoard } from './requests.js';
import { communityOf, isNewerDataset, publishRules, type ParcelRules, type PublishedRules } from './rules.js';
import { activeZone, zoneView, type StarterZones } from './starter_zone.js';
import { closeRepick, repickOpen } from './repick.js';
import { DEFAULT_LAYER, sameParcel, type OwnedParcel, type ParcelClaim, type ParcelStore } from './store.js';
import { boughtOf, lineCarryStart, lineReady, linePerDay, plotOffer, type PlotOffer } from './new_plots.js';
import { partPrice, partsBoughtOf, wardrobeView, type WardrobeCatalog } from './wardrobe.js';

export interface ParcelRouteDeps {
  store: ParcelStore;
  rules: ParcelRules;
  /**
   * C-750：发给客户端的规则表（loadPublishedRules：规则文件原文和它的版本号），和 rules 是同一份文件。不传时按 rules 序列化一份
   * （publishRules），版本号和客户端包里那份对不上，客户端会下载一次。
   */
  published?: PublishedRules;
  now: () => number;
  /** “放弃并重选”只在内部测试服打开（DYNAMIC_FARM_RESELECT=1）；正式配置不设，调用被拒。 */
  reselect: boolean;
  /** 装上即建号（C-100，PARCEL_GUEST_WRITES=1）：游客也能认领、进入和存档；默认关，对外开放由所有者另定。 */
  guestWrites?: boolean;
  /** 起步区（C-130）：开着时新玩家只能认领区内地块；不传等于不限制。 */
  starterZones?: StarterZones;
  /** 放弃地块成功后（C-397）：拜访那边送走这块地上的访客。不传就不管。 */
  abandoned?: (playerId: string, parcel: OwnedParcel) => void | Promise<void>;
  /** SEN-C-779 放弃一块买来的地之后：拜访那边只送走这块地上的访客（玩家别的地照旧）。不传就不管。 */
  plotAbandoned?: (playerId: string, parcel: OwnedParcel) => void | Promise<void>;
  /** 产品分析上报（C-203）；不传不上报。 */
  analytics?: Analytics;
  /** 投竿种子（C-241）：0 到 2^32-1；不传用密码学随机数，客户端推不出来。测试可以换成固定的。 */
  castSeed?: () => number;
  /**
   * SEN-C-848：存档的掷数钥匙（rolls.ts）：64 个十六进制字符；不传用 node:crypto 的 32 字节随机数。测试可以换成固定的。
   */
  rollKey?: () => string;
  /**
   * 地块几何（C-37，geometry.ts）：认领时核对地块编号在数据集里、中心点由服务端算；放建筑、开垦、外围采集按地块几何校验。
   * 正式服务（index.ts）总是传；不传（旧测试、没接数据集的 QA 服务）时与以前一样，用客户端报的中心点、不做几何校验。
   */
  geometry?: ParcelGeometrySource;
  /**
   * C-354：院子原有杂物的配方（yard.ts，assets/farm/data/dynamic_farm_yard.json）。有 geometry 时必须传：服务端按几何自己摆
   * 院子杂物，进农场时存进存档、放建筑、开垦和清杂物按它；客户端报的 yard 只核格式、不再采用。
   */
  yardRecipe?: YardRecipe;
  /**
   * SEN-C-507：玩家能穿的部件（wardrobe.ts，assets/avatar）。正式服务（index.ts）总是传：查询拥有、保存穿搭要它，注册时按它核对
   * 规则里的在售清单（不对就抛错）。不传时查询接口 404 WARDROBE_UNAVAILABLE、save_outfit 命令被拒；买部件只看规则，照常。
   */
  wardrobe?: WardrobeCatalog;
  /**
   * SEN-C-509：调试加金币（地块命令 debug_coins）只在内部测试服打开（DYNAMIC_FARM_DEBUG_COINS=1）；正式配置不设，
   * 带这条命令的请求整批 403 DEBUG_COINS_DISABLED，存档不动。
   */
  debugCoins?: boolean;
  /**
   * SEN-C-509：买到装扮部件之后（整批成功）：联机房间马上接受这几件（ParcelOnline.bought），别的玩家能看到。不传就不管。
   */
  partsBought?: (playerId: string, parts: string[]) => void;
}

/** 投竿种子的默认来源（C-241）：node:crypto 的随机整数，0 到 2^32-1。 */
const randomCastSeed = (): number => randomInt(0x1_0000_0000);
/** 掷数钥匙的默认来源（SEN-C-848）：node:crypto 的 32 字节随机数。 */
const randomRollKey = (): string => randomBytes(32).toString('hex');
/** SEN-C-848：命令执行时存档还没有掷数钥匙（applyFarmCommands 之前查到，整批不执行，路由写入钥匙后重来）。 */
const NEEDS_ROLL_KEY = 'NEEDS_ROLL_KEY';

interface Auth {
  auth: (req: FastifyRequest) => Promise<PlayerRow | null>;
  writer: (req: FastifyRequest, reply: FastifyReply) => Promise<PlayerRow | null>;
}

/** 只有显式 DYNAMIC_FARM_RESELECT=1 才打开“放弃并重选”；没设、设成别的值都按正式配置关闭。 */
export const parcelReselectFromEnv = (env: Record<string, string | undefined>): boolean => env.DYNAMIC_FARM_RESELECT === '1';

/** SEN-C-509：只有显式 DYNAMIC_FARM_DEBUG_COINS=1 才打开调试加金币；没设、设成别的值都按正式配置关闭。 */
export const parcelDebugCoinsFromEnv = (env: Record<string, string | undefined>): boolean => env.DYNAMIC_FARM_DEBUG_COINS === '1';

/** PARCEL_GUEST_WRITES：不设、空或 0 为关，1 为开；其它值返回 null，进程拒绝启动，免得拼错后悄悄开放。 */
export function parcelGuestWritesFromEnv(env: Record<string, string | undefined>): boolean | null {
  const raw = env.PARCEL_GUEST_WRITES ?? '';
  return raw === '1' ? true : raw === '' || raw === '0' ? false : null;
}

export const PARCEL_ID_RE = /^p-[A-Za-z0-9_*-]{1,98}$/;
export const MAX_IDS = 200;
/** 区域查询的范围与条数上限：够一屏地图，又不至于一次拉出整座城的认领名单。 */
export const MAX_BBOX_SPAN_DEG = 0.25;
export const BBOX_LIMIT = 500;

const isNum = (v: unknown): v is number => typeof v === 'number' && Number.isFinite(v);
/** SEN-C-779：请求里指定玩家的哪块地：不带为 undefined（第一块地），带了要是地块编号，不对为 null。 */
const parcelArg = (v: unknown): string | undefined | null => v === undefined ? undefined : typeof v === 'string' && PARCEL_ID_RE.test(v) ? v : null;
/** 与客户端 parcel_metadata 一致：GeoJSON 顺序 [lng, lat]。 */
const parseCenter = (v: unknown): { lat: number; lng: number } | null =>
  Array.isArray(v) && v.length === 2 && isNum(v[0]) && isNum(v[1]) && Math.abs(v[0]) <= 180 && Math.abs(v[1]) <= 85
    ? { lng: v[0], lat: v[1] } : null;

function parseBbox(raw: unknown): [number, number, number, number] | null {
  if (typeof raw !== 'string' || raw.length > 120) return null;
  const parts = raw.split(',').map(Number);
  if (parts.length !== 4 || !parts.every(Number.isFinite)) return null;
  const [w, s, e, n] = parts;
  if (Math.abs(w) > 180 || Math.abs(e) > 180 || Math.abs(s) > 85 || Math.abs(n) > 85 || w >= e || s >= n) return null;
  if (e - w > MAX_BBOX_SPAN_DEG || n - s > MAX_BBOX_SPAN_DEG) return null;
  return [w, s, e, n];
}

/**
 * 农场按当前字段补齐后给客户端：缺的经济字段补开局值，缺的体力补满（C-148，energyOf）；委托板补到现在（C-191，settleBoard：
 * 到点的空格抽上单子、过期的换掉，抽到的和下一条命令补位抽到的是同一张）；C-202 之前的旧牛棚拆掉退还（C-209，retireDraftBuildings，
 * 进入时写回）。只补显示，不写回。
 * C-241：水里那一竿到咬钩时刻之前不带 rarity 和 seed（fishing.ts castView），客户端到咬钩时再读一次拿到。
 * C-307：资源刷新和空耕地退回也补到现在（settleFarm，和下一条命令开头补到的一样）。
 * SEN-C-437：过期没交的披萨订单按放弃显示（settlePizza，和下一条命令开头补到的一样）。
 * SEN-C-848：掷数钥匙（roll_key，rolls.ts）不给客户端；认领时定下，进农场时还没有钥匙的存档在 enter 的写入里定下。
 */
const farmView = (rules: ParcelRules, p: OwnedParcel, at: number) => {
  const f = withEconomy(p.farm);
  retireDraftBuildings(rules, f);
  f.energy = energyOf(rules, f, at);
  settleBoard(rules, f, at);
  settleFarm(rules, f, at, p.parcel_id, p.claimed_at);
  if (f.fishing !== undefined) f.fishing = castView(f.fishing, at);
  // SEN-C-848：掷数钥匙不回给客户端（rolls.ts）。C-780 的旧盐 rare.salt 读档时已经丢掉（rare.ts rareOf）。
  rollsView(f);
  settlePizza(rules, f, at);
  return f;
};

export function registerParcelRoutes(app: FastifyInstance, deps: ParcelRouteDeps, { auth, writer }: Auth): void {
  const now = deps.now;
  const analytics = deps.analytics ?? NO_ANALYTICS;
  const castSeed = deps.castSeed ?? randomCastSeed;
  const rollKey = deps.rollKey ?? randomRollKey;
  if (deps.geometry && !deps.yardRecipe) throw new Error('parcel routes: geometry needs yardRecipe (C-354)');
  deps.wardrobe?.check(deps.rules.wardrobe);
  const parcelView = (p: OwnedParcel) => ({
    community_id: p.community_id, layer: p.layer, parcel_id: p.parcel_id, dataset_version: p.dataset_version,
    center: [p.center.lng, p.center.lat], claimed_at: p.claimed_at, farm_version: p.farm_version, farm: farmView(deps.rules, p, now()),
  });
  /**
   * SEN-C-779：玩家的每块地一行（第一块地在前）：编号、数据集、中心点、第几块（0 是第一块地）；买来的地另带特色产线 line：产线编号、
   * 出什么、每天几个、什么时候有货可收（ready_at，已经有货的是现在）。地图给自家的楼上色、地块卡写“你的第二块地”、收产线用它。不带农场。
   */
  const plotsView = (plots: OwnedParcel[]) => plots.map(p => {
    const bought = boughtOf(p.farm.bought);
    const at = now();
    const line = bought && deps.rules.new_plots && Object.hasOwn(deps.rules.new_plots.lines, bought.line) ? (() => {
      const ready = lineReady(deps.rules, bought, at);
      return { id: bought.line, item: deps.rules.new_plots!.lines[bought.line].item, per_day: linePerDay(deps.rules, bought.nth, bought.cells, bought.line),
        ready_at: ready.batches > 0 ? at : ready.next_at, batches: ready.batches };
    })() : null;
    return { parcel_id: p.parcel_id, dataset_version: p.dataset_version, center: [p.center.lng, p.center.lat], claimed_at: p.claimed_at,
      nth: bought?.nth ?? 0, ...(bought ? { cells: bought.cells } : {}), ...(line ? { line } : {}) };
  });
  /** 认领、进入、地块内命令用它：装上即建号打开时游客也能写自己的地块；关着时与其它写接口一样要账号。 */
  const parcelWriter: Auth['writer'] = !deps.guestWrites ? writer : async (req, reply) => {
    const p = await auth(req);
    if (!p) { reply.code(401).send({ code: 'UNAUTHENTICATED' }); return null; }
    return p;
  };

  /**
   * SEN-C-779：带 parcel_id 时读玩家的这块地（不是玩家的为 null）；plots 是玩家的全部地块（plotsView）。
   * SEN-C-805：repick 为 true 时玩家还有清档后那一次免费重选起步地的机会（repick.ts；只一块地时才有）。
   */
  app.get('/v1/parcels/mine', async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    const which = parcelArg((req.query as { parcel_id?: unknown }).parcel_id);
    if (which === null) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const plots = await deps.store.plots(p.id);
    const mine = which === undefined ? plots[0] : plots.find(x => x.parcel_id === which);
    return reply.send({ parcel: mine ? parcelView(mine) : null, plots: plotsView(plots), repick: plots.length === 1 && repickOpen(plots[0].farm),
      server_time: now() });
  });

  /**
   * 认领和重选（SEN-C-805）共用的判定：请求体成形、数据集登记过、起步区开着时在区内且不太小、地块在数据集里，算好中心点。
   * 不对时 refuse 为 true 的是“这块不能新认领”（认领里已有地块的玩家照旧拿到自己的，见下），false 的直接回。
   */
  type Target = { ok: true; claim: ParcelClaim; community: string; zone: ReturnType<typeof activeZone> }
    | { ok: false; status: number; body: Record<string, unknown>; refuse: boolean };
  const claimTarget = async (req: FastifyRequest): Promise<Target> => {
    const b = req.body as { dataset_version?: unknown; parcel_id?: unknown; center?: unknown } | undefined;
    const geo = deps.geometry;
    const center = b?.center === undefined ? null : parseCenter(b.center);
    if (typeof b?.dataset_version !== 'string' || typeof b.parcel_id !== 'string' || !PARCEL_ID_RE.test(b.parcel_id)
      || (b.center !== undefined && !center) || (!center && !geo))
      return { ok: false, status: 400, body: { code: 'SCHEMA' }, refuse: false };
    const community = communityOf(deps.rules, b.dataset_version);
    if (!community) return { ok: false, status: 422, body: { code: 'UNKNOWN_DATASET' }, refuse: false };
    const claim = { community_id: community, layer: DEFAULT_LAYER, parcel_id: b.parcel_id, dataset_version: b.dataset_version, center: center ?? { lng: 0, lat: 0 } };
    // C-130 起步区：区外地块不进存储层，所以绝不会为它新建认领；区内认领存数据集里的中心点。
    // C-143：区内太小的地块（客户端不给认领键）同样不进存储层。
    const zone = activeZone(deps.starterZones, community);
    if (zone) {
      const inZone = zone.parcels.get(b.parcel_id);
      if (!inZone || zone.too_small.has(b.parcel_id))
        return { ok: false, status: 403, body: { code: inZone ? 'PARCEL_TOO_SMALL' : 'OUTSIDE_STARTER_ZONE', starter_zone: zone.id }, refuse: true };
      claim.center = { lng: inZone[0], lat: inZone[1] };
    }
    // C-37：地块编号要在数据集里；中心点起步区内用清单的（上面已设），否则用农场数据算的。
    if (geo) {
      if (!geo.covers(b.dataset_version)) return { ok: false, status: 422, body: { code: 'DATASET_RETIRED' }, refuse: true };
      let geometry: ParcelGeometry | null;
      try {
        geometry = await geo.parcel(b.dataset_version, b.parcel_id);
      } catch (e) {
        if (!(e instanceof GeometryUnavailable)) throw e;
        req.log.warn({ err: e.message }, 'parcel geometry unavailable');
        return { ok: false, status: 503, body: { code: 'GEOMETRY_UNAVAILABLE' }, refuse: false };
      }
      if (!geometry) return { ok: false, status: 422, body: { code: 'UNKNOWN_PARCEL' }, refuse: true };
      if (!zone) claim.center = { ...geometry.center };
    }
    return { ok: true, claim, community, zone };
  };

  /** 认领：每人一块免费地，只能认领无主地块，认领后永久归属。重复认领自己那块返回 200。
   * 起步区开着时（C-130），没有地块的玩家只能认领区内地块，区外 403 OUTSIDE_STARTER_ZONE，
   * 区内太小的 403 PARCEL_TOO_SMALL（C-143）。
   * C-37（有地块几何时）：地块编号要在这个数据集里，否则 422 UNKNOWN_PARCEL；已下线的数据集（r4）不再接受新认领，422
   * DATASET_RETIRED；取不到数据集 503 GEOMETRY_UNAVAILABLE（重试）。中心点由服务端算（起步区内用清单里的，否则用农场数据
   * 全部格子的重心），请求里的 center 可以不带，带了也不用（形状不对仍 400）。没有地块几何时 center 必须带，存它。
   * 这几种拒绝和起步区一样：已有地块的玩家重试认领自己那块仍 200，换一块仍 409 ALREADY_CLAIMED。
   * 认领只建空农场；赠品在首次进入（/mine/enter）时发。 */
  app.post('/v1/parcels/claim', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const at = now();
    const target = await claimTarget(req);
    if (!target.ok) {
      // 这块不能新认领时：已有地块的玩家照旧拿到自己的（重试认领自己那块 200，换一块 409），没有的按 status、body 拒绝。
      if (target.refuse) {
        const b = req.body as { dataset_version: string; parcel_id: string };
        const own = await deps.store.mine(p.id);
        const community = communityOf(deps.rules, b.dataset_version)!;
        if (own && sameParcel(own, { community_id: community, layer: DEFAULT_LAYER, parcel_id: b.parcel_id })) return reply.send({ parcel: parcelView(own), server_time: at });
        if (own) return reply.code(409).send({ code: 'ALREADY_CLAIMED', parcel: parcelView(own), server_time: at });
      }
      return reply.code(target.status).send({ ...target.body, server_time: at });
    }
    const { claim, community, zone } = target;
    // SEN-C-848：新存档认领时就定下掷数钥匙。
    const out = await deps.store.claim(p.id, claim, { ...emptyFarm(), roll_key: rollKey() }, at);
    if (out.kind === 'claimed')
      analytics.track(EVENTS.parcelClaimed, p.user_id, { community_id: community, dataset_version: claim.dataset_version, starter_zone: zone?.id ?? null }, { time: at });
    switch (out.kind) {
      case 'claimed': return reply.code(201).send({ parcel: parcelView(out.parcel), server_time: at });
      case 'already_mine': return reply.send({ parcel: parcelView(out.parcel), server_time: at });
      case 'player_has_parcel': return reply.code(409).send({ code: 'ALREADY_CLAIMED', parcel: parcelView(out.parcel), server_time: at });
      default: return reply.code(409).send({ code: 'PARCEL_TAKEN', server_time: at });
    }
  });

  /**
   * SEN-C-805 清档后老玩家一次免费重选起步地（repick.ts）：{dataset_version, parcel_id, center?}，判定和认领一样（起步区、太小、数据集、
   * 地块几何，拒绝码也一样）。有机会时把第一块地搬到这块：原来那块回到没人占、上面的访客送走，回 201 {parcel, plots}；机会记成用掉。
   * 要换的就是现在的第一块地（搬完后重试）200 原样；没有地块 404 NO_PARCEL；没有机会（新玩家、用过、放弃过、清档后进过农场、有买来的地）
   * 409 REPICK_UNAVAILABLE 带现在的第一块地；新地块已有人 409 PARCEL_TAKEN，什么都不动。
   */
  app.post('/v1/parcels/mine/repick', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const at = now();
    const target = await claimTarget(req);
    if (!target.ok) return reply.code(target.status).send({ ...target.body, server_time: at });
    const { claim, community, zone } = target;
    const out = await deps.store.repick(p.id, claim, home => repickOpen(home.farm) ? closeRepick(home.farm, 'moved', at) : null, at);
    switch (out.kind) {
      case 'moved': {
        analytics.track(EVENTS.parcelClaimed, p.user_id, { community_id: community, dataset_version: claim.dataset_version, starter_zone: zone?.id ?? null }, { time: at });
        req.log.info({ from: out.gone.parcel_id, to: out.parcel.parcel_id }, 'parcel repicked after the farm wipe');
        await deps.plotAbandoned?.(p.id, out.gone);
        return reply.code(201).send({ parcel: parcelView(out.parcel), plots: plotsView(await deps.store.plots(p.id)), server_time: at });
      }
      case 'already_mine': return reply.send({ parcel: parcelView(out.parcel), plots: plotsView(await deps.store.plots(p.id)), server_time: at });
      case 'unavailable': return reply.code(409).send({ code: 'REPICK_UNAVAILABLE', parcel: parcelView(out.parcel), server_time: at });
      case 'parcel_taken': return reply.code(409).send({ code: 'PARCEL_TAKEN', server_time: at });
      default: return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    }
  });

  /**
   * SEN-C-805 放弃重选：留在原来的第一块地，机会记成放弃（以后不再出现）。回 {parcel, repick: false}；已经没有机会时也是 200（重试不报错）；
   * 没有地块 404 NO_PARCEL。
   */
  app.post('/v1/parcels/mine/repick/decline', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const at = now();
    // 借进入的那把锁（锁住第一块地那一行，按需写回）：只记重选结果，不发赠品、不换数据集。
    const out = await deps.store.enter(p.id, parcel => repickOpen(parcel.farm)
      ? { farm: closeRepick(parcel.farm, 'kept', at), dataset_version: parcel.dataset_version, granted: false } : null, at);
    if (out.kind === 'no_parcel') return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    return reply.send({ parcel: parcelView(out.parcel), repick: false, server_time: at });
  });

  /**
   * C-750 规则下发：GET /v1/parcels/rules?have=<客户端手上的版本>。回 {version, rules}：rules 是服务端判定用的规则文件原文；
   * have 和当前版本相同时只回 {version}，不再发一遍。公开配置（包里也有一份），不要账号。客户端登录后查一次，版本变了才下载
   * 并缓存（modules/dynamic_farm/parcel_rules_source.gd）；取不到就用包里那份。服务端判定始终用自己的 rules，与客户端拿没拿到无关。
   */
  const published = deps.published ?? publishRules(deps.rules);
  if (!/^[0-9a-f]{64}$/.test(published.version)) throw new Error('parcel routes: published rules version must be a SHA-256 hex');
  const rulesBody = `{"version":"${published.version}","rules":${published.text}}`;
  const sameBody = `{"version":"${published.version}"}`;
  app.get('/v1/parcels/rules', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    const have = (req.query as { have?: unknown }).have;
    return reply.type('application/json; charset=utf-8').send(have === published.version ? sameBody : rulesBody);
  });

  /**
   * 起步区（C-130）：地图默认落点、标识边界和区内地块编号。公开配置，不要账号；关闭或该数据集所属社区没有起步区时
   * enabled=false、zone=null，地图照旧落在数据集中心，认领不限制。
   */
  app.get('/v1/parcels/starter-zone', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    const q = req.query as { dataset_version?: unknown };
    if (typeof q.dataset_version !== 'string') return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const community = communityOf(deps.rules, q.dataset_version);
    if (!community) return reply.code(422).send({ code: 'UNKNOWN_DATASET', server_time: now() });
    const zone = activeZone(deps.starterZones, community);
    return reply.send({ enabled: zone !== null, zone: zone ? zoneView(zone) : null, server_time: now() });
  });

  /**
   * 地块归属：ids=p-1,p-2（逐个回答 mine / other / none）或 bbox=西,南,东,北（只列出已被认领的）。
   * 别人的地块带对方昵称；游客或未设昵称时为 null。
   * C-312：bbox 的每一行另带 mini（开垦档位和主要建筑的类型、位置、朝向，见 map_mini.ts），供地图微缩模型用；
   * 只加字段，旧客户端按原字段读不受影响。ids 查询不变。
   */
  app.get('/v1/parcels', { config: { rateLimit: { max: 240, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    const q = req.query as { dataset_version?: unknown; ids?: unknown; bbox?: unknown };
    if (typeof q.dataset_version !== 'string' || (q.ids === undefined) === (q.bbox === undefined))
      return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const community = communityOf(deps.rules, q.dataset_version);
    if (!community) return reply.code(422).send({ code: 'UNKNOWN_DATASET', server_time: now() });
    const ownerOf = (playerId: string) => playerId === p.id ? 'mine' : 'other';
    const base = { dataset_version: q.dataset_version, community_id: community, layer: DEFAULT_LAYER };
    if (q.ids !== undefined) {
      const ids = typeof q.ids === 'string' && q.ids.length <= MAX_IDS * 101 ? [...new Set(q.ids.split(','))] : [];
      if (!ids.length || ids.length > MAX_IDS || !ids.every(id => PARCEL_ID_RE.test(id))) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
      const found = new Map((await deps.store.owners(community, DEFAULT_LAYER, { ids })).map(o => [o.parcel_id, o]));
      return reply.send({ ...base, parcels: ids.map(id => {
        const o = found.get(id);
        return o ? { parcel_id: id, owner: ownerOf(o.player_id), nickname: o.nickname } : { parcel_id: id, owner: 'none', nickname: null };
      }), server_time: now() });
    }
    const bbox = parseBbox(q.bbox);
    if (!bbox) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const rows = await deps.store.owners(community, DEFAULT_LAYER, { bbox, limit: BBOX_LIMIT + 1 });
    return reply.send({ ...base, parcels: rows.slice(0, BBOX_LIMIT).map(o => ({ parcel_id: o.parcel_id, owner: ownerOf(o.player_id), nickname: o.nickname,
      ...(o.mini ? { mini: mapMini(deps.rules, o.mini, q.dataset_version as string) } : {}) })),
      truncated: rows.length > BBOX_LIMIT, server_time: now() });
  });

  /**
   * 进入自家地块（客户端每次打开自己的地块都调用）：第一次发 welcome_gift（Q-39 锄头与萝卜种子、Q-40 首栋住宅蓝图），
   * granted=true；之后重开、重试都只返回当前状态，granted=false，不重发。
   * C-136（Q-168 rebase）：请求体可带 dataset_version（客户端这次打开农场用的数据集）。认领的数据集比它旧、同属这块地的社区、
   * 两个都已登记时，在同一次加锁写入里把认领换到这个数据集，按格子记的进度清空并退还（rebaseFarm）；
   * 换过之后认领已是新版本，重试、并发请求都不会再换一次。不带或条件不满足时与以前一样。
   * C-151：同一次写入里补上还没发过的一次性补发（grant：井的蓝图和水桶），每个农场只发一次。
   * gift 是这次进入发的全部物品（首次进入的赠品加补发），什么都没发为 {}；granted 仍只表示首次进入的赠品。
   * C-209：同一次写入里拆掉 C-202 之前的旧牛棚并退还（retireDraftBuildings），退的东西不算进 gift。
   * C-307：请求体可带 yard（院子格局，regrow.ts）：和这次写入后认领所在的数据集一致（dataset_version 就是它）时存进存档，
   * 和存档里的不一样才换；同一次写入里把资源刷新和空耕地退回补到现在（settleFarm）。不成形的 yard 400 SCHEMA。
   * C-354：有地块几何时不再采用请求里的 yard（仍核格式），存的是服务端按这次写入后认领所在数据集的几何自己摆的（yard.ts），
   * 只在请求带了 yard 或存档里已有格局时存（不报格局的旧客户端存档不刷新，C-307）；取不到几何（503 那种故障）或数据集里没有
   * 这块地时这次不动存档里的格局，下次进入再换。没有几何来源时与以前一样。
   */
  app.post('/v1/parcels/mine/enter', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const body = req.body as { dataset_version?: unknown; yard?: unknown; parcel_id?: unknown } | undefined | null;
    const want = body?.dataset_version;
    if (want !== undefined && (typeof want !== 'string' || want.length > 128)) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    // SEN-C-779：进玩家的哪块地（不带为第一块地）。
    const which = parcelArg(body?.parcel_id);
    if (which === null) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const yard = body?.yard === undefined ? undefined : parseYard(body.yard);
    if (yard === null || (yard && want === undefined)) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const at = now();
    // C-37：换到的数据集里要有这块地才换（有地块几何时先查好；查不到这次不换，下次进入再试）。
    let rebaseTo: string | null = null;
    /** C-354：这次写入后认领所在数据集的几何，用来存服务端摆的院子格局；取不到为 null。 */
    let landed: ParcelGeometry | null = null;
    const geo = deps.geometry;
    const own = geo ? await deps.store.mine(p.id, which) : null;
    if (geo && own) {
      let to = own.dataset_version;
      if (want !== undefined && geo.covers(want) && own.dataset_version !== want && isNewerDataset(deps.rules, own.dataset_version, want)) {
        try {
          const there = await geo.parcel(want, own.parcel_id);
          if (there) { rebaseTo = own.parcel_id; to = want; landed = there; }
          else req.log.warn({ parcel_id: own.parcel_id, to: want }, 'parcel not in the newer dataset, not rebased');
        } catch (e) {
          if (!(e instanceof GeometryUnavailable)) throw e;
          req.log.warn({ err: e.message }, 'parcel geometry unavailable, not rebased this time');
        }
      }
      if (!landed && geo.covers(to)) {
        try {
          landed = await geo.parcel(to, own.parcel_id);
        } catch (e) {
          if (!(e instanceof GeometryUnavailable)) throw e;
          req.log.warn({ err: e.message }, 'parcel geometry unavailable, yard kept this time');
        }
      }
    }
    const serverYard: YardMap | null = landed ? planYard(landed, deps.yardRecipe!) : null;
    let rebased = null as { from: string; buildings: number; cleared: number; tilled: number; crops: number } | null;
    let gift: Record<string, number> = {};
    const out = await deps.store.enter(p.id, parcel => {
      rebased = null;
      gift = {};
      let farm = parcel.farm, dataset = parcel.dataset_version;
      if (want !== undefined && communityOf(deps.rules, want) === parcel.community_id && isNewerDataset(deps.rules, dataset, want)
        && (!deps.geometry?.covers(want) || rebaseTo === parcel.parcel_id)) {
        rebased = { from: dataset, buildings: withEconomy(farm).buildings.length, cleared: farm.cleared.length, tilled: farm.tilled.length, crops: Object.keys(farm.crops).length };
        farm = rebaseFarm(deps.rules, farm, at);
        dataset = want;
      }
      // C-209：C-202 之前的旧牛棚在这次写入里拆掉退还；拆过之后存档里就没有了，重试、并发进入都不会再退。
      const retired = withEconomy(farm);
      const tookDown = retireDraftBuildings(deps.rules, retired);
      if (tookDown) farm = retired;
      const gifted = welcome(deps.rules, farm, at);
      if (gifted) for (const [id, n] of Object.entries(deps.rules.welcome_gift)) gift[id] = (gift[id] ?? 0) + n;
      const topped = grant(deps.rules, gifted ?? farm, at);
      if (topped) for (const [id, n] of Object.entries(topped.gift)) gift[id] = (gift[id] ?? 0) + n;
      // C-307：格局按这次的数据集存；刷新和空耕地退回补到现在。
      // C-354：有地块几何时只存服务端摆的（几何就是这次写入后这块地所在数据集的那一份才存），客户端报的不用；而且只在这次报了
      // 格局（0.4.8 起的客户端）或存档里已有格局时存，0.4.7 及更早的客户端不报，存档照旧没有格局、不刷新（C-307）。
      const settled = withEconomy(topped?.state ?? gifted ?? farm);
      let regrown = false;
      const keep = geo ? (landed && dataset === landed.dataset_version && parcel.parcel_id === landed.parcel_id && (yard || settled.yard) ? serverYard : null)
        : yard && dataset === want ? yard : null;
      if (keep && JSON.stringify(settled.yard) !== JSON.stringify(keep)) {
        settled.yard = parseYard(keep)!;
        regrown = true;
      }
      if (settleFarm(deps.rules, settled, at, parcel.parcel_id, parcel.claimed_at)) regrown = true;
      // SEN-C-776（R30）：按这次写入后这块地所在数据集的几何记下开垦区上限（客户端和没有几何的命令读它）；变了才写。
      // 买来的地（SEN-C-779）的开垦区买下就定了，不记。
      if (deps.rules.land && !settled.bought && landed && dataset === landed.dataset_version && parcel.parcel_id === landed.parcel_id) {
        const cap = landCap(deps.rules.land, landed.core_count);
        if (settled.land_cap !== cap) { settled.land_cap = cap; regrown = true; }
      }
      // SEN-C-848：还没有掷数钥匙的存档在这次写入里定下（之后的命令按它掷，重发同一批结果相同）。
      if (withRollKey(settled, rollKey)) regrown = true;
      const next = regrown ? settled : topped?.state ?? gifted;
      return next || rebased || tookDown ? { farm: next ?? farm, dataset_version: dataset, granted: Boolean(gifted) } : null;
    }, at, which);
    if (out.kind === 'no_parcel') return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    if (rebased) req.log.info({ parcel_id: out.parcel.parcel_id, to: out.parcel.dataset_version, ...rebased }, 'parcel rebased to a newer dataset');
    analytics.track(EVENTS.parcelEnter, p.user_id, { community_id: out.parcel.community_id, welcome_gift: out.granted, rebased: rebased !== null }, { time: at });
    return reply.send({ granted: out.granted, gift, parcel: parcelView(out.parcel), server_time: at });
  });

  /**
   * 地块内命令：{base_version, commands:[...]}，整批成功才写入，版本不符返回当前状态。
   * 同一请求重发（或同时发多次）时只有第一次的 base_version 对得上，其余 409，不会重复加钱或重复发放（C-58）。
   * 采集的“是否自家地块”按行锁内那一行的 parcel_id 判断，不看请求体。
   * C-37：批里有放建筑、挪建筑、开垦、外围采集或清院子杂物（C-354）时，先取这块地的几何（取不到 503 GEOMETRY_UNAVAILABLE，地块不在它的数据集里
   * 422 UNKNOWN_PARCEL），按它校验（farm.ts）。取几何和行锁之间地块换了数据集的，整批 422 PARCEL_CHANGED，客户端按回的状态重来。
   * C-354（Q-583）：停在已下线数据集（r4）上的旧地块没有几何，批里这几类命令 422 DATASET_RETIRED（按行锁内那一行的数据集），
   * 其它命令照旧。
   */
  app.post('/v1/parcels/mine/commands', { config: { rateLimit: { max: 240, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const b = req.body as { base_version?: unknown; commands?: unknown; parcel_id?: unknown } | undefined;
    const commands = parseFarmCommands(b?.commands);
    // SEN-C-779：命令做在玩家的哪块地上（不带为第一块地）。
    const which = parcelArg(b?.parcel_id);
    if (!Number.isInteger(b?.base_version) || !commands || which === null) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    if (!deps.debugCoins && commands.some(c => c.type === 'debug_coins'))
      return reply.code(403).send({ code: 'DEBUG_COINS_DISABLED', server_time: now() });
    const at = now();
    const geo = deps.geometry && commands.some(c => SPATIAL_COMMANDS.includes(c.type)) ? deps.geometry : undefined;
    let geometry: ParcelGeometry | undefined;
    if (geo) {
      const own = await deps.store.mine(p.id, which);
      if (!own) return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
      if (geo.covers(own.dataset_version)) {
        try {
          geometry = await geo.parcel(own.dataset_version, own.parcel_id) ?? undefined;
        } catch (e) {
          if (!(e instanceof GeometryUnavailable)) throw e;
          req.log.warn({ err: e.message }, 'parcel geometry unavailable');
          return reply.code(503).send({ code: 'GEOMETRY_UNAVAILABLE', server_time: at });
        }
        if (!geometry) return reply.code(422).send({ code: 'UNKNOWN_PARCEL', parcel: parcelView(own), server_time: at });
      }
    }
    const run = (base: number) => deps.store.updateFarm(p.id, base, (farm, parcel): FarmOutcome => {
      if (geo && (geometry ? parcel.dataset_version !== geometry.dataset_version || parcel.parcel_id !== geometry.parcel_id
        : geo.covers(parcel.dataset_version))) return { ok: false, index: 0, code: 'PARCEL_CHANGED' };
      // SEN-C-848：还没有掷数钥匙的存档（没进过农场的老存档）不在这批里定：整批失败时它写不进去，重发就换了钥匙，等于重掷。
      if (!rollKeyOf(farm)) return { ok: false, index: 0, code: NEEDS_ROLL_KEY };
      return applyFarmCommands(deps.rules, farm, commands, at, { parcel_id: parcel.parcel_id, cast_seed: castSeed, keyed_rolls: true, claimed_at: parcel.claimed_at,
        geometry, ...(geometry ? { yard: planYard(geometry, deps.yardRecipe!) } : {}), retired: geo?.retired(parcel.dataset_version) ?? false,
        ...(deps.wardrobe ? { wardrobe: deps.wardrobe } : {}), debug_coins: deps.debugCoins === true });
    }, at, which);
    const base = b!.base_version as number;
    let out = await run(base);
    if (out.kind === 'rejected' && out.code === NEEDS_ROLL_KEY) {
      // 先单独写入钥匙（存档版本加一，只在版本还是这批的 base_version 时写），再按新版本执行这批，客户端看到的是一次成功的写入。
      // 期间别的请求写过的，按版本冲突回 409，和平常一样。
      let wrote = false;
      const keyed = await deps.store.enter(p.id, parcel => {
        wrote = false;
        if (parcel.farm_version !== base) return null;
        const farm = structuredClone(parcel.farm);
        if (!withRollKey(farm, rollKey)) return null;
        wrote = true;
        return { farm, dataset_version: parcel.dataset_version, granted: false };
      }, at, which);
      out = await run(keyed.kind === 'entered' && wrote ? base + 1 : base);
    }
    if (out.kind !== 'no_parcel')
      for (const e of farmCommandEvents(deps.rules, commands, out, out.parcel.community_id, out.kind === 'applied' ? out.parcel.farm.bag : undefined))
        analytics.track(e.event, p.user_id, e.props, { time: at });
    if (out.kind === 'applied' && deps.partsBought) {
      const parts = commands.flatMap(c => c.type === 'buy' && partPrice(deps.rules.wardrobe, c.item) !== undefined ? [c.item] : []);
      if (parts.length) deps.partsBought(p.id, parts);
    }
    switch (out.kind) {
      case 'applied': return reply.send({ parcel: parcelView(out.parcel), server_time: at });
      case 'rejected': return reply.code(422).send({ code: out.code, index: out.index, ...(out.detail ? { detail: out.detail } : {}),
        parcel: parcelView(out.parcel), server_time: at });
      case 'version_conflict': return reply.code(409).send({ code: 'VERSION_CONFLICT', parcel: parcelView(out.parcel), server_time: at });
      default: return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    }
  });

  /**
   * SEN-C-507 装扮部件：拥有哪些（内置的默认拥有，加上用金币买过的）、在售清单（单价、是否已拥有）、地块金币余额和服务端存的穿搭。
   * 没有地块的玩家只拥有内置部件，coins、outfit、farm_version 为 null。购买和保存穿搭走地块命令（buy / save_outfit）。
   */
  app.get('/v1/parcels/mine/wardrobe', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    if (!deps.wardrobe) return reply.code(404).send({ code: 'WARDROBE_UNAVAILABLE', server_time: now() });
    const mine = await deps.store.mine(p.id);
    const farm = mine ? withEconomy(mine.farm) : null;
    return reply.send({ ...wardrobeView(deps.wardrobe, deps.rules.wardrobe, partsBoughtOf(farm?.parts_bought)),
      coins: farm?.coins ?? null, outfit: farm?.outfit ?? null, farm_version: mine?.farm_version ?? null, server_time: now() });
  });

  /**
   * SEN-C-779：要买的那块地能不能卖、核心格多少（报价和买地共用）：数据集要登记过、和第一块地同一座城（OTHER_COMMUNITY）；不在起步区里
   * （403 IN_STARTER_ZONE，R34，不和新玩家抢）；有地块几何时编号要在数据集里（422 UNKNOWN_PARCEL；已下线 422 DATASET_RETIRED；
   * 取不到 503 GEOMETRY_UNAVAILABLE），中心点和核心格按几何；核心格不到 new_plots.min_core 的不卖（403 PARCEL_TOO_SMALL）。
   * 没有地块几何时核心格按 default_core，中心点用请求里的 center（买地时必须带）。
   */
  type Quote = { ok: true; claim: ParcelClaim; core: number } | { ok: false; status: number; body: Record<string, unknown> };
  const quote = async (req: FastifyRequest, home: OwnedParcel, dataset: unknown, parcelId: unknown, center: { lat: number; lng: number } | null): Promise<Quote> => {
    const rules = deps.rules.new_plots!;
    if (typeof dataset !== 'string' || dataset.length > 128 || typeof parcelId !== 'string' || !PARCEL_ID_RE.test(parcelId))
      return { ok: false, status: 400, body: { code: 'SCHEMA' } };
    const community = communityOf(deps.rules, dataset);
    if (!community) return { ok: false, status: 422, body: { code: 'UNKNOWN_DATASET' } };
    if (community !== home.community_id) return { ok: false, status: 422, body: { code: 'OTHER_COMMUNITY' } };
    const zone = activeZone(deps.starterZones, community);
    if (zone?.parcels.has(parcelId)) return { ok: false, status: 403, body: { code: 'IN_STARTER_ZONE', starter_zone: zone.id } };
    const claim: ParcelClaim = { community_id: community, layer: DEFAULT_LAYER, parcel_id: parcelId, dataset_version: dataset, center: center ?? { lng: 0, lat: 0 } };
    let core = rules.default_core;
    const geo = deps.geometry;
    if (geo) {
      if (!geo.covers(dataset)) return { ok: false, status: 422, body: { code: 'DATASET_RETIRED' } };
      let geometry: ParcelGeometry | null;
      try {
        geometry = await geo.parcel(dataset, parcelId);
      } catch (e) {
        if (!(e instanceof GeometryUnavailable)) throw e;
        req.log.warn({ err: e.message }, 'parcel geometry unavailable');
        return { ok: false, status: 503, body: { code: 'GEOMETRY_UNAVAILABLE' } };
      }
      if (!geometry) return { ok: false, status: 422, body: { code: 'UNKNOWN_PARCEL' } };
      claim.center = { ...geometry.center };
      core = geometry.core_count;
    }
    if (core < rules.min_core) return { ok: false, status: 403, body: { code: 'PARCEL_TOO_SMALL' } };
    return { ok: true, claim, core };
  };
  const offerView = (o: PlotOffer) => ({ nth: o.nth, min_level: o.min_level, cells: o.cells, coins: o.price.coins, items: o.price.items, lines: o.lines });

  /**
   * SEN-C-779 买地报价（地图上点一块别人没占的楼时读）：GET /v1/parcels/mine/plots/offer?dataset_version=&parcel_id=。
   * 回 {offer: {nth, min_level, cells, coins, items, lines: {产线: {item, per_day}}}, level}：nth 1 是第二块地；level 是现在的农场等级。
   * 不能买时回原因：没有第一块地 404 NO_PARCEL；已经是自己的 409 PLOT_HELD；别人的 409 PARCEL_TAKEN；已经 3 块 409 PLOT_LIMIT；
   * 其余同买地（quote）。规则里没有 new_plots 404 NO_NEW_PLOTS。等级、金币、材料够不够不在这里拒绝，客户端按 offer 和 level 显示。
   */
  app.get('/v1/parcels/mine/plots/offer', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    const at = now();
    if (!deps.rules.new_plots) return reply.code(404).send({ code: 'NO_NEW_PLOTS', server_time: at });
    const q = req.query as { dataset_version?: unknown; parcel_id?: unknown };
    const plots = await deps.store.plots(p.id);
    if (!plots.length) return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    if (plots.some(x => x.parcel_id === q.parcel_id)) return reply.code(409).send({ code: 'PLOT_HELD', server_time: at });
    const got = await quote(req, plots[0], q.dataset_version, q.parcel_id, null);
    if (!got.ok) return reply.code(got.status).send({ ...got.body, server_time: at });
    const [owner] = await deps.store.owners(got.claim.community_id, DEFAULT_LAYER, { ids: [got.claim.parcel_id] });
    if (owner) return reply.code(409).send({ code: 'PARCEL_TAKEN', server_time: at });
    const offer = plotOffer(deps.rules, plots.length, got.core);
    if (!offer) return reply.code(409).send({ code: 'PLOT_LIMIT', server_time: at });
    return reply.send({ offer: offerView(offer), level: withEconomy(plots[0].farm).level, server_time: at });
  });

  /**
   * SEN-C-779 买一块新地（R32–R34）：{dataset_version, parcel_id, line, center?}。line 是 new_plots.lines 里的特色产线（玩家自选，SEN-Q-1233 ④）。
   * 在第一块地那一行的锁里（store.buyPlot）数已有几块、按报价核对等级（CONDITION_NOT_MET {level, min_level}）、先材料后金币
   * （NOT_ENOUGH / NOT_ENOUGH_COINS），扣钱、接上新地（买下就整块开好）、记下这块地的归属。成功 201 {parcel: 新地, plots}；
   * 重试同一块（已经是自己的）200；被别人占了 409 PARCEL_TAKEN（不扣钱）；已经 3 块 422 PLOT_LIMIT；不能卖的同报价。
   */
  app.post('/v1/parcels/mine/plots', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const at = now();
    const rules = deps.rules.new_plots;
    if (!rules) return reply.code(404).send({ code: 'NO_NEW_PLOTS', server_time: at });
    const b = req.body as { dataset_version?: unknown; parcel_id?: unknown; line?: unknown; center?: unknown } | undefined | null;
    const center = b?.center === undefined ? null : parseCenter(b.center);
    if (typeof b?.line !== 'string' || (b.center !== undefined && !center) || (!center && !deps.geometry))
      return reply.code(400).send({ code: 'SCHEMA', server_time: at });
    if (!Object.hasOwn(rules.lines, b.line)) return reply.code(422).send({ code: 'UNKNOWN_LINE', server_time: at });
    const line = b.line;
    const home = await deps.store.mine(p.id);
    if (!home) return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    const got = await quote(req, home, b.dataset_version, b.parcel_id, center);
    if (!got.ok) {
      // 已经是自己的（重试）照旧 200。
      const own = typeof b.parcel_id === 'string' ? await deps.store.mine(p.id, b.parcel_id) : null;
      if (own) return reply.send({ parcel: parcelView(own), plots: plotsView(await deps.store.plots(p.id)), server_time: at });
      return reply.code(got.status).send({ ...got.body, server_time: at });
    }
    const out = await deps.store.buyPlot(p.id, got.claim, (owner, held) => {
      const offer = plotOffer(deps.rules, held, got.core);
      if (!offer) return { code: 'PLOT_LIMIT' };
      const f = withEconomy(owner.farm);
      if (f.level < offer.min_level) return { code: 'CONDITION_NOT_MET', detail: { level: f.level, min_level: offer.min_level } };
      for (const [item, need] of Object.entries(offer.price.items))
        if ((f.bag[item] ?? 0) < need) return { code: 'NOT_ENOUGH', detail: { item, have: f.bag[item] ?? 0, need } };
      if (f.coins < offer.price.coins) return { code: 'NOT_ENOUGH_COINS', detail: { coins: f.coins, need: offer.price.coins } };
      for (const [item, need] of Object.entries(offer.price.items)) {
        f.bag[item] -= need;
        if (f.bag[item] <= 0) delete f.bag[item];
      }
      f.coins -= offer.price.coins;
      return { farm: f, land: { bought: { nth: offer.nth, at, cells: offer.cells, paid: offer.price, line, line_at: at, carry: lineCarryStart(deps.rules, line) } } };
    }, at);
    switch (out.kind) {
      case 'bought': case 'already_mine':
        return reply.code(out.kind === 'bought' ? 201 : 200).send({ parcel: parcelView(out.parcel), plots: plotsView(await deps.store.plots(p.id)), server_time: at });
      case 'rejected': return reply.code(422).send({ code: out.code, ...(out.detail ? { detail: out.detail } : {}), parcel: parcelView(out.parcel), server_time: at });
      case 'parcel_taken': return reply.code(409).send({ code: 'PARCEL_TAKEN', server_time: at });
      default: return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    }
  });

  /**
   * SEN-C-779 放弃一块买来的地：{parcel_id}。地上的建筑按拆掉退 1/5、已下的产物进背包、动物进背包（SEN-C-816），作物不赔，地价退 1/5
   * （farm.ts abandonPlotFarm，所有者 SEN-Q-1254 选 A）；这块地回到没人占。回 {abandoned, refund: {coins, items}, parcel: 第一块地, plots}。
   * 第一块地（主农场）不能放弃：403 HOME_PLOT（SEN-Q-1245）；不是自己的地 404 NO_PARCEL。
   */
  app.post('/v1/parcels/mine/plots/abandon', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await parcelWriter(req, reply);
    if (!p) return;
    const which = parcelArg((req.body as { parcel_id?: unknown } | undefined | null)?.parcel_id);
    if (!which) return reply.code(400).send({ code: 'SCHEMA', server_time: now() });
    const at = now();
    let refund = { coins: 0, materials: {} as Record<string, number> };
    const out = await deps.store.abandonPlot(p.id, which, plot => {
      const settled = abandonPlotFarm(deps.rules, plot.farm, at);
      refund = settled.refund;
      return settled.state;
    }, at);
    if (out.kind === 'home_plot') return reply.code(403).send({ code: 'HOME_PLOT', server_time: at });
    if (out.kind === 'no_parcel') return reply.code(404).send({ code: 'NO_PARCEL', server_time: at });
    await deps.plotAbandoned?.(p.id, out.gone);
    return reply.send({ abandoned: { community_id: out.gone.community_id, layer: out.gone.layer, parcel_id: out.gone.parcel_id },
      refund: { coins: refund.coins, items: refund.materials }, parcel: parcelView(out.parcel), plots: plotsView(await deps.store.plots(p.id)), server_time: at });
  });

  /** 放弃并重选：只在测试配置开放；正式配置一律 403，地块不动。 */
  app.post('/v1/parcels/mine/abandon', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await writer(req, reply);
    if (!p) return;
    if (!deps.reselect) return reply.code(403).send({ code: 'RESELECT_DISABLED', server_time: now() });
    const gone = await deps.store.abandon(p.id);
    if (!gone) return reply.code(404).send({ code: 'NO_PARCEL', server_time: now() });
    await deps.abandoned?.(p.id, gone);
    return reply.send({ abandoned: { community_id: gone.community_id, layer: gone.layer, parcel_id: gone.parcel_id }, server_time: now() });
  });
}
