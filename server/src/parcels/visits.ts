/**
 * 动态农场拜访的服务端（C-390；方案 docs/plans/C-305.md 第 2.3 节，C-299#9 第 1 题：默认允许拜访，能一键关）。
 *
 * 进入：访客先读只读视图 `GET /v1/parcels/visit?dataset_version=…&parcel_id=…`，拿到农场里画面要的东西（建筑、田、作物、
 * 地上的掉落物、外围物件采过没有、院子里刷出来的东西、农场等级）和房间编号；再用联机连接 join 这个房间（C-326 的房间服务）。
 * 视图里**没有**背包、金币、体力、委托板、厨房、钓鱼和补发记录（VISIT_FARM_FIELDS 是全部字段）。
 * 房间：每块地一个 `df-farm:<社区>:<地块>`，只有一层；访客最多 online.farm.visitors 个（默认 8），农场主另算、总能进自家的。
 * 满了不开第 2 层（第 2 层看不到农场主）。
 * 谁能进：这块地有人认领；访客是正式账号；农场主没关拜访；两人之间没有屏蔽（任一方向）；访客没满。
 * 被屏蔽、关了拜访（以及没人认领、地块编号不对）对访客一律是同一个结果：HTTP 403 `{ok:false, code:'VISIT_UNAVAILABLE'}`，
 * 房间 join 回 `{t:'error', code:'VISIT_UNAVAILABLE'}`，看不出是哪一种。这几种都不是、只是人满时，才单独回
 * `VISIT_FULL`（同样 403；设计稿满员和不能拜访是两句提示，C-390#13）：先判屏蔽和开关，所以被屏蔽的人永远看不到满员。
 * 送走：农场主关掉拜访、两人之间加了屏蔽、农场主放弃地块（C-397）或删号时，正在拜访的人被移出房间，
 * 收到 `{t:'departed', code:'VISIT_ENDED'}`，连接保留（客户端回地图）。
 * 只能看：本模块只读地块，不写。改农场的接口仍全是 `/v1/parcels/mine/…`，按登录 token 找这个人自己的那块地（routes.ts），
 * 拜访不新增任何写别人农场的路径。
 * 开关：`GET` / `PUT /v1/parcels/visits/settings` `{allow_visits}`，每个玩家一个，没存过就是开；存在 parcel_visit_settings，
 * 删号随 players 级联删除（内存实现由 forget 删）。
 */
import type { FastifyInstance, FastifyRequest } from 'fastify';
import type pg from 'pg';
import type { PlayerRow } from '../http/store.js';
import { publicPlayer, type P0OnlineHub } from '../p0/online/hub.js';
import type { OutpostRooms, OutpostSpec } from '../p0/online/rooms.js';
import { retireDraftBuildings, settleFarm, withEconomy, type ParcelFarmState } from './farm.js';
import type { FarmRoomConfig } from './online.js';
import { PARCEL_ID_RE } from './routes.js';
import { communityOf, type ParcelRules } from './rules.js';
import type { ParcelSafety } from './safety.js';
import { DEFAULT_LAYER, type OwnedParcel, type ParcelStore } from './store.js';

/** 不能拜访时的结果：被屏蔽（两个方向）、关了拜访、没人认领（含农场主刚放弃）都是它，对访客看起来一样；只是人满时回 VISIT_FULL。 */
export const VISIT_UNAVAILABLE = 'VISIT_UNAVAILABLE';
/** 能拜访、只是访客满了（先排除了被屏蔽和关了拜访）。 */
export const VISIT_FULL = 'VISIT_FULL';
/** 拜访被结束（关了拜访、屏蔽、放弃地块、删号）时 departed 带的 code。 */
export const VISIT_ENDED = 'VISIT_ENDED';
export const FARM_ROOM_PREFIX = 'df-farm:';

/** 访客视图里农场存档的全部字段；其余（bag、coins、energy、board、kitchen、fishing……）一律不给。 */
export const VISIT_FARM_FIELDS = ['v', 'level', 'buildings', 'house', 'cleared', 'tilled', 'crops', 'drops', 'gathered', 'yard', 'wild'] as const;
export type VisitorFarm = Partial<Pick<ParcelFarmState, typeof VISIT_FARM_FIELDS[number]>>;

/** 访客房间没人以后，它的农场主记录留这么久（刚拿到视图、还没 join 的访客要用）。 */
const ROOM_KEEP_MS = 10 * 60 * 1000;

export const farmRoomId = (community: string, parcelId: string): string => `${FARM_ROOM_PREFIX}${community}:${parcelId}`;

/** `df-farm:<社区>:<地块>` → 社区和地块编号；社区不在规则里、编号不成形为 null。 */
export function parseFarmRoom(rules: ParcelRules, id: string): { community: string; parcel_id: string } | null {
  if (!id.startsWith(FARM_ROOM_PREFIX)) return null;
  const rest = id.slice(FARM_ROOM_PREFIX.length), cut = rest.indexOf(':');
  const community = rest.slice(0, cut), parcel = rest.slice(cut + 1);
  return cut > 0 && rules.communities.some(c => c.id === community) && PARCEL_ID_RE.test(parcel) ? { community, parcel_id: parcel } : null;
}

/**
 * 访客看到的农场：按现在补齐（和农场主进自家时看到的一样：旧牛棚已拆、刷新补到现在），只留 VISIT_FARM_FIELDS；
 * 地上的掉落物只给已经落地的（ready_at 已过）。
 */
export function visitorFarm(rules: ParcelRules, p: OwnedParcel, at: number): VisitorFarm {
  const f = withEconomy(p.farm);
  retireDraftBuildings(rules, f);
  settleFarm(rules, f, at, p.parcel_id, p.claimed_at);
  f.drops = f.drops.filter(d => d.ready_at <= at);
  const out: Record<string, unknown> = {};
  for (const key of VISIT_FARM_FIELDS) if (f[key] !== undefined) out[key] = f[key];
  return out as VisitorFarm;
}

export interface VisitStore {
  /** 这个玩家允许别人来拜访吗；没存过为 true（默认开）。 */
  allows(player: string): Promise<boolean>;
  setAllows(player: string, allow: boolean, now: number): Promise<void>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

export class MemoryVisitStore implements VisitStore {
  readonly settings = new Map<string, { allow_visits: boolean; updated_at: number }>();
  async allows(player: string) { return this.settings.get(player)?.allow_visits ?? true; }
  async setAllows(player: string, allow: boolean, now: number) { this.settings.set(player, { allow_visits: allow, updated_at: now }); }
  async forgetPlayer(player: string) { this.settings.delete(player); }
}

/** 表结构见 db/schema.sql 的 parcel_visit_settings（外键随 players 级联删除）。 */
export class PgVisitStore implements VisitStore {
  constructor(private pool: pg.Pool) {}
  async allows(player: string) {
    const r = await this.pool.query('SELECT allow_visits FROM parcel_visit_settings WHERE player_id = $1', [player]);
    return r.rows[0] ? r.rows[0].allow_visits === true : true;
  }
  async setAllows(player: string, allow: boolean, now: number) {
    await this.pool.query(
      `INSERT INTO parcel_visit_settings (player_id, allow_visits, updated_at) VALUES ($1, $2, $3)
       ON CONFLICT (player_id) DO UPDATE SET allow_visits = EXCLUDED.allow_visits, updated_at = EXCLUDED.updated_at`, [player, allow, now]);
  }
}

export interface ParcelVisitsDeps {
  parcels: ParcelStore;
  store: VisitStore;
  rules: ParcelRules;
  config: FarmRoomConfig;
  /** 屏蔽（C-330）：房间里用 hides（内存），视图用存库的屏蔽关系。不传就没有屏蔽。 */
  safety?: ParcelSafety;
  now: () => number;
}

interface FarmRoom { owner: string; allow: boolean; at: number }
type ViewAnswer = { status: number; body: Record<string, unknown> };
const refused = (code: string = VISIT_UNAVAILABLE): ViewAnswer => ({ status: 403, body: { ok: false, code } });

/**
 * 农场拜访的房间准入和只读视图。房间服务（registerParcelOnline）用它的 spec / admit / pass，屏蔽用 blocked；
 * 接口用 view / allows / setAllow；放弃地块调 abandoned，删号调 forget。
 */
export class ParcelVisits {
  /** 访客房间 → 农场主和读到的拜访开关（有人拿视图或进房时读）。 */
  private farms = new Map<string, FarmRoom>();
  /** 这个进程里改过开关的玩家 → 改后的值：比读到的新（读和改同时发生时以改的为准）。 */
  private toggled = new Map<string, boolean>();
  private hub?: P0OnlineHub;
  private rooms?: OutpostRooms;

  constructor(readonly deps: ParcelVisitsDeps) {}

  /** registerParcelOnline 建好房间服务后接上。 */
  attach(hub: P0OnlineHub, rooms: OutpostRooms): void { this.hub = hub; this.rooms = rooms; }

  isFarmRoom(id: string): boolean { return id.startsWith(FARM_ROOM_PREFIX); }

  /** 房间服务的 resolve：读过农场主的访客房间，一层，访客数加农场主一位。 */
  spec(outpost: string, layout: string): OutpostSpec | undefined {
    if (layout || !this.farms.has(outpost)) return undefined;
    const c = this.deps.config;
    return { id: outpost, role: 'farm', capacity: c.visitors + 1, bounds: [...c.bounds], seats: [], max_rooms: 1 };
  }

  /** 房间服务的 admit：访客房间先读这块地的农场主和拜访开关（之后由 pass 判定）；别的房间不管（undefined）。 */
  admit(_player: string, outpost: string): Promise<string | null> | undefined {
    if (!this.isFarmRoom(outpost)) return undefined;
    const at = parseFarmRoom(this.deps.rules, outpost);
    if (!at) return Promise.resolve(VISIT_UNAVAILABLE);
    return this.lookup(outpost, at.community, at.parcel_id).then(found => found ? null : VISIT_UNAVAILABLE);
  }

  /** 房间服务的 pass（进房那一刻，同步）：访客房间按 welcome 判定，别的房间不管。 */
  pass(player: string, outpost: string): string | null {
    if (!this.isFarmRoom(outpost)) return null;
    const room = this.farms.get(outpost);
    return room ? this.welcome(player, outpost, room, this.deps.safety?.hides(player, room.owner) ?? false) : VISIT_UNAVAILABLE;
  }

  /** 能不能进（null 能）：农场主总能；访客先看开着拜访、没有屏蔽（否则 VISIT_UNAVAILABLE），再看没满（否则 VISIT_FULL；
   * 已在房里的不算新进）。 */
  private welcome(player: string, outpost: string, room: FarmRoom, blocked: boolean): string | null {
    if (player === room.owner) return null;
    if (!(this.toggled.get(room.owner) ?? room.allow) || blocked) return VISIT_UNAVAILABLE;
    const members = this.rooms?.members(outpost, 1) ?? [];
    if (members.some(m => m.player === player)) return null;
    return members.filter(m => m.player !== room.owner).length < this.deps.config.visitors ? null : VISIT_FULL;
  }

  /** 读这块地和农场主的拜访开关，记进 farms；没人认领为 null。 */
  private async lookup(id: string, community: string, parcelId: string): Promise<{ parcel: OwnedParcel; room: FarmRoom } | null> {
    const parcel = await this.deps.parcels.byParcel(community, DEFAULT_LAYER, parcelId);
    if (!parcel) return null;
    const allow = await this.deps.store.allows(parcel.player_id);
    const now = this.deps.now();
    this.prune(now);
    const room = { owner: parcel.player_id, allow, at: now };
    this.farms.set(id, room);
    return { parcel, room };
  }

  /** 没人、也很久没人读过的访客房间记录删掉。 */
  private prune(now: number): void {
    for (const [id, r] of this.farms)
      if (now - r.at > ROOM_KEEP_MS && !(this.rooms?.members(id, 1).length)) this.farms.delete(id);
  }

  /** 只读视图：能进时给视图和房间编号；不能进时 403 VISIT_UNAVAILABLE，只是人满时 403 VISIT_FULL。 */
  async view(viewer: string, dataset: string, parcelId: string): Promise<ViewAnswer> {
    const community = communityOf(this.deps.rules, dataset);
    if (!community) return { status: 422, body: { ok: false, code: 'UNKNOWN_DATASET' } };
    const id = farmRoomId(community, parcelId);
    const found = await this.lookup(id, community, parcelId);
    if (!found) return refused();
    const owner = found.parcel.player_id;
    const blocked = viewer !== owner && !!this.deps.safety && (await this.deps.safety.store.hiddenWith(viewer)).includes(owner);
    const no = this.welcome(viewer, id, found.room, blocked);
    if (no) return refused(no);
    const at = this.deps.now();
    const [row] = await this.deps.parcels.owners(community, DEFAULT_LAYER, { ids: [parcelId] });
    const p = found.parcel;
    return { status: 200, body: {
      ok: true, room: id, visitors: this.deps.config.visitors,
      owner: { handle: publicPlayer(owner), name: row?.player_id === owner ? row.nickname : null },
      parcel: { community_id: p.community_id, layer: p.layer, parcel_id: p.parcel_id, dataset_version: p.dataset_version,
        center: [p.center.lng, p.center.lat], farm: visitorFarm(this.deps.rules, p, at) },
      server_time: at,
    } };
  }

  async allows(player: string): Promise<boolean> { return this.deps.store.allows(player); }

  /** 改自己的拜访开关；关掉时正在拜访的人立刻被送走。 */
  async setAllow(player: string, allow: boolean): Promise<void> {
    await this.deps.store.setAllows(player, allow, this.deps.now());
    this.toggled.set(player, allow);
    if (!allow) this.endVisits(player);
  }

  /** 屏蔽（ParcelSafety.blocked）：a、b 之间加了屏蔽，谁在对方的农场里就被送走。 */
  blocked(a: string, b: string): void {
    for (const [visitor, owner] of [[a, b], [b, a]] as const) {
      const at = this.rooms?.occupant(visitor);
      if (at && this.farms.get(at.outpost)?.owner === owner) this.hub?.evict(visitor, VISIT_ENDED);
    }
  }

  /**
   * 放弃地块（C-397，POST /v1/parcels/mine/abandon 成功后）：和删号同一条路，送走它农场里的访客，删掉它的农场主记录；
   * 这块地没人认领了，之后进房和拿视图都重新读地块，回 VISIT_UNAVAILABLE。开关是人的设置，留着。
   */
  abandoned(owner: string): void { this.leave(owner); }

  /** 删号：送走它农场里的访客，开关一并删除（存库的由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    this.leave(player);
    this.toggled.delete(player);
    await this.deps.store.forgetPlayer?.(player);
  }

  /** 这个人不再是任何农场的农场主：送走访客，删掉它的农场主记录。 */
  private leave(owner: string): void {
    this.endVisits(owner);
    for (const [id, r] of [...this.farms]) if (r.owner === owner) this.farms.delete(id);
  }

  private endVisits(owner: string): void {
    for (const [id, r] of this.farms) {
      if (r.owner !== owner) continue;
      for (const m of this.rooms?.members(id, 1) ?? []) if (m.player !== owner) this.hub?.evict(m.player, VISIT_ENDED);
    }
  }
}

export const VISIT_PATHS = {
  view: '/v1/parcels/visit',
  settings: '/v1/parcels/visits/settings',
};

/**
 * GET visit?dataset_version&parcel_id（只读视图，只认正式账号）；GET / PUT visits/settings `{allow_visits}`（自己的开关，
 * 登录了就能读改）。没登录 401 UNAUTHENTICATED，参数不对 400 SCHEMA。
 */
export function registerParcelVisits(app: FastifyInstance, visits: ParcelVisits,
  auth: { account: (req: FastifyRequest) => Promise<PlayerRow | null>; player: (req: FastifyRequest) => Promise<PlayerRow | null> }): void {
  const limit = { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } };
  app.get(VISIT_PATHS.view, limit, async (req, reply) => {
    const p = await auth.account(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    const q = req.query as { dataset_version?: unknown; parcel_id?: unknown };
    if (typeof q.dataset_version !== 'string' || q.dataset_version.length > 128 || typeof q.parcel_id !== 'string' || !PARCEL_ID_RE.test(q.parcel_id))
      return reply.code(400).send({ ok: false, code: 'SCHEMA' });
    const out = await visits.view(p.id, q.dataset_version, q.parcel_id);
    return reply.code(out.status).send(out.body);
  });
  app.get(VISIT_PATHS.settings, limit, async (req, reply) => {
    const p = await auth.player(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    return reply.send({ ok: true, allow_visits: await visits.allows(p.id) });
  });
  app.put(VISIT_PATHS.settings, limit, async (req, reply) => {
    const p = await auth.player(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    const b = req.body as { allow_visits?: unknown } | null | undefined;
    if (!b || typeof b !== 'object' || typeof b.allow_visits !== 'boolean') return reply.code(400).send({ ok: false, code: 'SCHEMA' });
    await visits.setAllow(p.id, b.allow_visits);
    return reply.send({ ok: true, allow_visits: b.allow_visits });
  });
}
