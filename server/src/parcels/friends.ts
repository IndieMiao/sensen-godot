/**
 * 动态农场的好友（SEN-C-522；方案 docs/plans/C-514.md 第 2.1 节，需求 SEN-C-513）。
 *
 * 申请制：在房间里点别人发申请（`peer` 是房间里的编号，对方要在同一房间而且看得见，同 C-330 的屏蔽），对方同意才算好友。
 * 双方互相申请时，第二个申请直接算同意。好友一对存两行（每个方向一行），在同一个事务里写、删。
 * 申请可以同意、拒绝、撤回；好友可以删。
 * 拒绝（SEN-C-564，按设计稿 SEN-C-515）：不通知发的人。申请对拒绝的人立即消失，对发的人仍是“已申请”（存成 hidden，
 * declined_until = 拒绝时刻 + FriendLimits.declineMs，默认 7 天，PARCEL_FRIEND_DECLINED_DAYS 可改），到期后才删掉；
 * 期间同一人再申请仍回“已发出”、不新建，这条仍计入发出的待处理上限。到期后（定时清理还没跑也一样）可以重新发，对方看得到。
 * 拒绝记录同样到期：期间发的人撤回再申请，新申请也存成 hidden、同一时刻到期。拒绝的人自己反过来申请时两人直接成好友。
 * 其它申请 FRIEND_LIMITS.request_ttl_ms 没处理由服务端定时删除（scheduleFriendPurge）。
 *
 * 和屏蔽联动（safety.ts）：任一方屏蔽另一方时，在加屏蔽的同一个事务里删掉两人的好友关系、两个方向的申请和拒绝记录
 * （unlinkFriends）。两人之间有屏蔽时发的申请照样回“已发出”、发的人的“发出的申请”里也有，但存成 hidden：对方永远看不到，
 * 也同意不了，看不出被屏蔽了。被拒绝的申请和拒绝期内再发的申请同样存成 hidden，看不出被拒绝了。解除屏蔽不恢复好友。
 * 上限（可配，FriendLimits）：好友数、发出的待处理申请数、每人每天发出的申请数；超过时回明确的错误码。
 * 删号：好友、申请、拒绝记录和每天的计数随 players 级联删除（内存实现由 forget 删）。
 * 进房选层（OutpostRooms 的 together）：先找有好友、又没满的层。好友表在握手时读进内存（load）。
 * 开关（SEN-C-551，parcelFriendsFromEnv）：PARCEL_FRIENDS 不设为关，关着时以上都不挂。
 * 对外只用房间里的编号和单向句柄（handle，publicPlayer），不暴露账号编号。
 * 社交连接（SEN-C-523，social.ts）：好友关系或收到的申请变了时经 changed / requests 通知它（推给连着的人，删好友、屏蔽时把私聊
 * 会话对两人隐藏）；好友面板每个好友多给的在线、地点、最后在线和未读数由它的 describe 填。
 */
import type { FastifyInstance, FastifyRequest } from 'fastify';
import type pg from 'pg';
import type { PlayerRow } from '../http/store.js';
import { publicPlayer, type P0OnlineHub } from '../p0/online/hub.js';
import type { ParcelSafety } from './safety.js';

const DAY = 24 * 60 * 60 * 1000;

/** 默认值（方案 SEN-C-514 第 2.1 节，PM 在 SEN-C-522#12 确认）：前四项用环境变量改（friendLimitsFromEnv）。 */
export const FRIEND_LIMITS = {
  /** 每人最多几个好友。 */
  max_friends: 200,
  /** 每人发出的、还没处理的申请最多几个。 */
  max_pending: 50,
  /** 每人每 24 小时最多发几个申请（从这一窗口的第一个申请算起）。 */
  per_day: 20,
  /** 被拒绝的申请对发的人保留这么久（仍显示已申请），这期间同一人撤回再申请，对方也看不到。 */
  decline_ms: 7 * DAY,
  /** 申请这么久没处理就删掉。 */
  request_ttl_ms: 30 * DAY,
  /** 到期的申请、拒绝记录多久清一次。 */
  purge_interval_ms: 60 * 60 * 1000,
};

export interface FriendLimits { maxFriends: number; maxPending: number; perDay: number; declineMs: number; requestTtlMs: number }
export const DEFAULT_FRIEND_LIMITS: FriendLimits = { maxFriends: FRIEND_LIMITS.max_friends, maxPending: FRIEND_LIMITS.max_pending,
  perDay: FRIEND_LIMITS.per_day, declineMs: FRIEND_LIMITS.decline_ms, requestTtlMs: FRIEND_LIMITS.request_ttl_ms };

/**
 * 发申请的结果：requested 已发出（含 hidden）；friends 已经是好友，或对方也申请过、这次直接成了好友；
 * limit 自己的好友满了；peer_limit 互相申请时对方的好友满了；pending_limit 发出的待处理申请满了；daily_limit 今天发满了。
 */
export type RequestOutcome = 'requested' | 'friends' | 'limit' | 'peer_limit' | 'pending_limit' | 'daily_limit';
/** 同意的结果：none 没有这个申请（或对方看不到的 hidden 申请）。 */
export type AcceptOutcome = 'friends' | 'none' | 'limit' | 'peer_limit';

export interface FriendView {
  friends: { id: string; since: number }[];
  /** 收到的申请（不含 hidden）。 */
  incoming: { id: string; at: number }[];
  /** 发出的申请（含 hidden 和被拒绝、还没到期的：发的人看起来和普通申请一样）。 */
  outgoing: { id: string; at: number }[];
}

export interface FriendStore {
  request(from: string, to: string, now: number, limits: FriendLimits): Promise<RequestOutcome>;
  /** player 同意 from 的申请。 */
  accept(player: string, from: string, now: number, limits: FriendLimits): Promise<AcceptOutcome>;
  /** player 拒绝 from 的申请（hidden 的不算）：对 player 消失，对 from 保留到 now + declineMs；返回有没有这个申请。 */
  decline(player: string, from: string, now: number, limits: FriendLimits): Promise<boolean>;
  /** player 撤回发给 to 的申请；返回有没有。 */
  cancel(player: string, to: string): Promise<boolean>;
  /** 删好友（两行一起删）；返回删前是不是好友。 */
  remove(player: string, friend: string): Promise<boolean>;
  /** 好友、收到的、发出的申请，各按时间先后；被拒绝、到 now 已到期的申请不算。 */
  view(player: string, now: number): Promise<FriendView>;
  friendIds(player: string): Promise<string[]>;
  /** 删掉过期的申请（没被拒绝、created_at 不晚于 now − requestTtlMs；或 declined_until 不晚于 now）、到期的拒绝记录和用完的每天计数；
   * 返回删掉的申请数。 */
  purge(now: number, limits: FriendLimits): Promise<number>;
  /** 屏蔽时删掉两人之间的好友、申请、拒绝记录（内存实现用；PostgreSQL 在加屏蔽的同一个事务里删，见 unlinkFriends）。 */
  unlinkPair?(a: string, b: string): Promise<void>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

/** declined_until：被拒绝（或拒绝期内再发）的申请到这一刻删掉；null 按 requestTtlMs。 */
interface MemoryRequest { from: string; to: string; hidden: boolean; created_at: number; declined_until: number | null }
/** 被拒绝的申请到期了没有（到期后定时清理还没跑，也当作没有这条申请）。 */
const lapsed = (declinedUntil: number | null, now: number) => declinedUntil !== null && declinedUntil <= now;

export class MemoryFriendStore implements FriendStore {
  readonly friends = new Map<string, Map<string, number>>();   // player → friend → since
  readonly requests = new Map<string, MemoryRequest>();          // `${from}>${to}`
  readonly declines = new Map<string, number>();                  // `${from}>${to}`（from 被 to 拒绝）→ until
  readonly quota = new Map<string, { window_start: number; sent: number }>();
  /** blocked：两人之间有没有屏蔽（任一方向）。 */
  constructor(private blocked: (a: string, b: string) => Promise<boolean> = async () => false) {}

  private isFriend(a: string, b: string) { return !!this.friends.get(a)?.has(b); }
  private count(player: string) { return this.friends.get(player)?.size ?? 0; }
  private befriend(a: string, b: string, now: number) {
    for (const [x, y] of [[a, b], [b, a]] as const) {
      const list = this.friends.get(x) ?? new Map<string, number>();
      if (!list.has(y)) list.set(y, now);
      this.friends.set(x, list);
    }
    this.clearRequests(a, b);
  }
  private clearRequests(a: string, b: string) {
    for (const key of [`${a}>${b}`, `${b}>${a}`]) { this.requests.delete(key); this.declines.delete(key); }
  }

  async request(from: string, to: string, now: number, limits: FriendLimits): Promise<RequestOutcome> {
    if (this.isFriend(from, to)) return 'friends';
    const live = (key: string) => { const r = this.requests.get(key); return !!r && !lapsed(r.declined_until, now); };
    if (!live(`${from}>${to}`)) this.requests.delete(`${from}>${to}`);   // 被拒绝、已到期（定时清理还没跑）：按没有申请处理
    if (this.requests.has(`${from}>${to}`)) return 'requested';
    const blocked = await this.blocked(from, to);
    if (!blocked && live(`${to}>${from}`)) {
      if (this.count(from) >= limits.maxFriends) return 'limit';
      if (this.count(to) >= limits.maxFriends) return 'peer_limit';
      this.befriend(from, to, now);
      return 'friends';
    }
    if (this.count(from) >= limits.maxFriends) return 'limit';
    if ([...this.requests.values()].filter(r => r.from === from && !lapsed(r.declined_until, now)).length >= limits.maxPending) return 'pending_limit';
    const q = this.quota.get(from);
    const window = q && now - q.window_start < DAY ? q : { window_start: now, sent: 0 };
    if (window.sent >= limits.perDay) return 'daily_limit';
    const until = this.declines.get(`${from}>${to}`) ?? 0;
    const declined = until > now;
    this.requests.set(`${from}>${to}`, { from, to, hidden: blocked || declined, created_at: now, declined_until: declined ? until : null });
    this.quota.set(from, { window_start: window.window_start, sent: window.sent + 1 });
    return 'requested';
  }
  async accept(player: string, from: string, now: number, limits: FriendLimits): Promise<AcceptOutcome> {
    const r = this.requests.get(`${from}>${player}`);
    if (!r || r.hidden) return 'none';
    if (this.count(player) >= limits.maxFriends) return 'limit';
    if (this.count(from) >= limits.maxFriends) return 'peer_limit';
    this.befriend(player, from, now);
    return 'friends';
  }
  async decline(player: string, from: string, now: number, limits: FriendLimits) {
    const r = this.requests.get(`${from}>${player}`);
    if (!r || r.hidden) return false;
    const until = now + limits.declineMs;
    this.requests.set(`${from}>${player}`, { ...r, hidden: true, declined_until: until });
    this.declines.set(`${from}>${player}`, until);
    return true;
  }
  async cancel(player: string, to: string) { return this.requests.delete(`${player}>${to}`); }
  async remove(player: string, friend: string) {
    const had = this.isFriend(player, friend);
    for (const [x, y] of [[player, friend], [friend, player]] as const) {
      const list = this.friends.get(x);
      list?.delete(y);
      if (list && !list.size) this.friends.delete(x);
    }
    return had;
  }
  async view(player: string, now: number): Promise<FriendView> {
    const byTime = <T extends { id: string }>(key: (x: T) => number) => (a: T, b: T) => key(a) - key(b) || a.id.localeCompare(b.id);
    const requests = [...this.requests.values()].filter(r => !lapsed(r.declined_until, now));
    return {
      friends: [...this.friends.get(player)?.entries() ?? []].map(([id, since]) => ({ id, since })).sort(byTime(x => x.since)),
      incoming: requests.filter(r => r.to === player && !r.hidden).map(r => ({ id: r.from, at: r.created_at })).sort(byTime(x => x.at)),
      outgoing: requests.filter(r => r.from === player).map(r => ({ id: r.to, at: r.created_at })).sort(byTime(x => x.at)),
    };
  }
  async friendIds(player: string) { return [...this.friends.get(player)?.keys() ?? []]; }
  async purge(now: number, limits: FriendLimits) {
    let n = 0;
    for (const [key, r] of this.requests)
      if (r.declined_until === null ? r.created_at <= now - limits.requestTtlMs : r.declined_until <= now) { this.requests.delete(key); n++; }
    for (const [key, until] of this.declines) if (until <= now) this.declines.delete(key);
    for (const [player, q] of this.quota) if (now - q.window_start >= DAY) this.quota.delete(player);
    return n;
  }
  async unlinkPair(a: string, b: string) { await this.remove(a, b); this.clearRequests(a, b); }
  async forgetPlayer(player: string) {
    for (const friend of await this.friendIds(player)) await this.remove(player, friend);
    for (const [key, r] of this.requests) if (r.from === player || r.to === player) this.requests.delete(key);
    for (const key of this.declines.keys()) if (key.split('>').includes(player)) this.declines.delete(key);
    this.quota.delete(player);
  }
}

/**
 * 同一对人（或同一个人）的好友操作排队做：发申请、同意、屏蔽都先锁住涉及的两个人（按编号先后，免得互相等），
 * 好友数、待处理申请数和每天的计数不会被两次并发的点按都算成“还没满”，屏蔽和同意也不会交错成“屏蔽了还是好友”。
 */
export async function lockFriendPlayers(c: pg.PoolClient, players: string[]): Promise<void> {
  for (const p of [...new Set(players)].sort())
    await c.query("SELECT pg_advisory_xact_lock(hashtext('parcel_friends:' || $1))", [p]);
}

/** 两人之间的好友（两行）、两个方向的申请和拒绝记录全部删掉（屏蔽时，PgSafetyStore.block 的事务里调用，已锁住两人）。 */
export async function unlinkFriends(c: pg.PoolClient, a: string, b: string): Promise<void> {
  await c.query('DELETE FROM parcel_friends WHERE (player_id = $1 AND friend_id = $2) OR (player_id = $2 AND friend_id = $1)', [a, b]);
  await c.query('DELETE FROM parcel_friend_requests WHERE (from_id = $1 AND to_id = $2) OR (from_id = $2 AND to_id = $1)', [a, b]);
  await c.query('DELETE FROM parcel_friend_declines WHERE (from_id = $1 AND to_id = $2) OR (from_id = $2 AND to_id = $1)', [a, b]);
}

/** 表结构见 db/schema.sql 的 parcel_friend_requests、parcel_friends、parcel_friend_declines、parcel_friend_quota（外键随 players 级联删除）。 */
export class PgFriendStore implements FriendStore {
  constructor(private pool: pg.Pool) {}

  private async tx<T>(players: string[], run: (c: pg.PoolClient) => Promise<T>): Promise<T> {
    const c = await this.pool.connect();
    try {
      await c.query('BEGIN');
      await lockFriendPlayers(c, players);
      const out = await run(c);
      await c.query('COMMIT');
      return out;
    } catch (e) {
      await c.query('ROLLBACK');
      throw e;
    } finally { c.release(); }
  }
  private async count(c: pg.PoolClient, player: string) {
    return Number((await c.query('SELECT count(*)::int AS n FROM parcel_friends WHERE player_id = $1', [player])).rows[0].n);
  }
  private async befriend(c: pg.PoolClient, a: string, b: string, now: number) {
    await c.query('INSERT INTO parcel_friends (player_id, friend_id, created_at) VALUES ($1, $2, $3), ($2, $1, $3) ON CONFLICT DO NOTHING', [a, b, now]);
    await c.query('DELETE FROM parcel_friend_requests WHERE (from_id = $1 AND to_id = $2) OR (from_id = $2 AND to_id = $1)', [a, b]);
    await c.query('DELETE FROM parcel_friend_declines WHERE (from_id = $1 AND to_id = $2) OR (from_id = $2 AND to_id = $1)', [a, b]);
  }

  async request(from: string, to: string, now: number, limits: FriendLimits): Promise<RequestOutcome> {
    return this.tx([from, to], async c => {
      if ((await c.query('SELECT 1 FROM parcel_friends WHERE player_id = $1 AND friend_id = $2', [from, to])).rowCount) return 'friends';
      // 被拒绝、已到期的申请（定时清理还没跑）：删掉，按没有申请处理
      await c.query('DELETE FROM parcel_friend_requests WHERE from_id = $1 AND to_id = $2 AND declined_until <= $3', [from, to, now]);
      if ((await c.query('SELECT 1 FROM parcel_friend_requests WHERE from_id = $1 AND to_id = $2', [from, to])).rowCount) return 'requested';
      const blocked = !!(await c.query(
        'SELECT 1 FROM parcel_blocks WHERE (blocker_id = $1 AND blocked_id = $2) OR (blocker_id = $2 AND blocked_id = $1) LIMIT 1', [from, to])).rowCount;
      if (!blocked && (await c.query(`SELECT 1 FROM parcel_friend_requests WHERE from_id = $1 AND to_id = $2
          AND (declined_until IS NULL OR declined_until > $3)`, [to, from, now])).rowCount) {
        if (await this.count(c, from) >= limits.maxFriends) return 'limit';
        if (await this.count(c, to) >= limits.maxFriends) return 'peer_limit';
        await this.befriend(c, from, to, now);
        return 'friends';
      }
      if (await this.count(c, from) >= limits.maxFriends) return 'limit';
      const pending = await c.query(`SELECT count(*)::int AS n FROM parcel_friend_requests WHERE from_id = $1
        AND (declined_until IS NULL OR declined_until > $2)`, [from, now]);
      if (Number(pending.rows[0].n) >= limits.maxPending) return 'pending_limit';
      const q = (await c.query('SELECT window_start, sent FROM parcel_friend_quota WHERE player_id = $1', [from])).rows[0];
      const window = q && now - Number(q.window_start) < DAY ? { start: Number(q.window_start), sent: Number(q.sent) } : { start: now, sent: 0 };
      if (window.sent >= limits.perDay) return 'daily_limit';
      const until = (await c.query('SELECT until FROM parcel_friend_declines WHERE from_id = $1 AND to_id = $2 AND until > $3', [from, to, now])).rows[0]?.until;
      const declinedUntil = until === undefined ? null : Number(until);
      await c.query('INSERT INTO parcel_friend_requests (from_id, to_id, hidden, created_at, declined_until) VALUES ($1, $2, $3, $4, $5)',
        [from, to, blocked || declinedUntil !== null, now, declinedUntil]);
      await c.query(`INSERT INTO parcel_friend_quota (player_id, window_start, sent) VALUES ($1, $2, $3)
        ON CONFLICT (player_id) DO UPDATE SET window_start = EXCLUDED.window_start, sent = EXCLUDED.sent`, [from, window.start, window.sent + 1]);
      return 'requested';
    });
  }
  async accept(player: string, from: string, now: number, limits: FriendLimits): Promise<AcceptOutcome> {
    return this.tx([player, from], async c => {
      const r = await c.query('SELECT 1 FROM parcel_friend_requests WHERE from_id = $1 AND to_id = $2 AND NOT hidden', [from, player]);
      if (!r.rowCount) return 'none';
      if (await this.count(c, player) >= limits.maxFriends) return 'limit';
      if (await this.count(c, from) >= limits.maxFriends) return 'peer_limit';
      await this.befriend(c, player, from, now);
      return 'friends';
    });
  }
  async decline(player: string, from: string, now: number, limits: FriendLimits) {
    return this.tx([player, from], async c => {
      const until = now + limits.declineMs;
      const r = await c.query(`UPDATE parcel_friend_requests SET hidden = true, declined_until = $3
        WHERE from_id = $1 AND to_id = $2 AND NOT hidden`, [from, player, until]);
      if (!r.rowCount) return false;
      await c.query(`INSERT INTO parcel_friend_declines (from_id, to_id, until) VALUES ($1, $2, $3)
        ON CONFLICT (from_id, to_id) DO UPDATE SET until = EXCLUDED.until`, [from, player, until]);
      return true;
    });
  }
  async cancel(player: string, to: string) {
    const r = await this.pool.query('DELETE FROM parcel_friend_requests WHERE from_id = $1 AND to_id = $2', [player, to]);
    return (r.rowCount ?? 0) > 0;
  }
  async remove(player: string, friend: string) {
    return this.tx([player, friend], async c => {
      const r = await c.query('DELETE FROM parcel_friends WHERE (player_id = $1 AND friend_id = $2) OR (player_id = $2 AND friend_id = $1)', [player, friend]);
      return (r.rowCount ?? 0) > 0;
    });
  }
  async view(player: string, now: number): Promise<FriendView> {
    const [friends, incoming, outgoing] = await Promise.all([
      this.pool.query('SELECT friend_id AS id, created_at AS at FROM parcel_friends WHERE player_id = $1 ORDER BY created_at, friend_id', [player]),
      this.pool.query('SELECT from_id AS id, created_at AS at FROM parcel_friend_requests WHERE to_id = $1 AND NOT hidden ORDER BY created_at, from_id', [player]),
      this.pool.query(`SELECT to_id AS id, created_at AS at FROM parcel_friend_requests WHERE from_id = $1
        AND (declined_until IS NULL OR declined_until > $2) ORDER BY created_at, to_id`, [player, now]),
    ]);
    const rows = (r: pg.QueryResult) => r.rows.map(row => ({ id: row.id as string, at: Number(row.at) }));
    return { friends: rows(friends).map(f => ({ id: f.id, since: f.at })), incoming: rows(incoming), outgoing: rows(outgoing) };
  }
  async friendIds(player: string) {
    return (await this.pool.query('SELECT friend_id FROM parcel_friends WHERE player_id = $1', [player])).rows.map(r => r.friend_id as string);
  }
  async purge(now: number, limits: FriendLimits) {
    const r = await this.pool.query(`DELETE FROM parcel_friend_requests
      WHERE (declined_until IS NULL AND created_at <= $1) OR declined_until <= $2`, [now - limits.requestTtlMs, now]);
    await this.pool.query('DELETE FROM parcel_friend_declines WHERE until <= $1', [now]);
    await this.pool.query('DELETE FROM parcel_friend_quota WHERE window_start <= $1', [now - DAY]);
    return r.rowCount ?? 0;
  }
}

export interface Refusal { status: number; code: string }
const refuse = (code: string, status: number): Refusal => ({ code, status });
const isRefusal = (r: unknown): r is Refusal => !!r && typeof r === 'object' && 'status' in r && 'code' in r;
/** 上限的错误码：FRIEND_LIMIT 自己的好友满了，PEER_FRIEND_LIMIT 对方的好友满了，PENDING_LIMIT 发出的待处理申请满了（都是 409），
 * REQUEST_LIMIT 今天发满了（429）。 */
const LIMIT_CODES: Record<string, Refusal> = {
  limit: refuse('FRIEND_LIMIT', 409), peer_limit: refuse('PEER_FRIEND_LIMIT', 409),
  pending_limit: refuse('PENDING_LIMIT', 409), daily_limit: refuse('REQUEST_LIMIT', 429),
};
/** 读入后这么久还没连上（握手失败、断开）的人，在别人握手时清掉。 */
const PRUNE_AFTER_MS = 60_000;

export interface FriendList {
  /** 社交连接接上时（SEN-C-523）每行还有 online、place?、last_seen?、unread（见 social.ts FriendPresence），聊过的还有 last（SEN-C-582）。 */
  friends: ({ handle: string; name: string | null; since: number } & Record<string, unknown>)[];
  incoming: { handle: string; name: string | null; at: number }[];
  outgoing: { handle: string; name: string | null; at: number }[];
  max_friends: number;
}

export interface ParcelFriendsDeps {
  /** 房间里的编号换成人（同房、看得见），和对方的昵称（ParcelSafety.store.names）。 */
  safety: ParcelSafety;
  now: () => number;
  limits?: Partial<FriendLimits>;
}

/**
 * 好友的接口层：request 按房间里的编号，accept / decline / cancel / remove 按句柄（只在这个人自己的申请和好友里找）。
 * 内存里只放连着房间的人的好友表（load 在握手时读），给进房选层用（together）。
 */
export class ParcelFriends {
  private loaded = new Map<string, Set<string>>();
  private loadedAt = new Map<string, number>();
  private hub?: P0OnlineHub;
  readonly limits: FriendLimits;
  /** 两人成了好友（friends true）或不再是好友（删好友、屏蔽）之后（SEN-C-523 社交连接）。 */
  changed?: (a: string, b: string, friends: boolean) => void | Promise<void>;
  /** 这些人收到的申请可能变了之后（SEN-C-523：推新的待处理申请数）。 */
  requests?: (players: string[]) => void;
  /** 好友面板每个好友多给的字段（SEN-C-523：在线、地点、最后在线、未读数；SEN-C-582：最近一条消息），按好友的玩家编号。 */
  describe?: (viewer: string, friends: string[]) => Promise<Map<string, Record<string, unknown>>>;

  constructor(readonly store: FriendStore, private deps: ParcelFriendsDeps) {
    this.limits = { ...DEFAULT_FRIEND_LIMITS, ...deps.limits };
  }

  /** registerParcelOnline 建好房间服务后接上。 */
  attach(hub: P0OnlineHub): void { this.hub = hub; }

  /** 握手时：这个人的好友读进内存。顺手清掉已断开的人。 */
  async load(player: string): Promise<void> {
    const set = new Set(await this.store.friendIds(player));
    const now = Date.now(), connected = new Set([...this.hub?.conns ?? []].map(c => c.player));
    for (const p of [...this.loaded.keys()])
      if (!connected.has(p) && now - (this.loadedAt.get(p) ?? 0) > PRUNE_AFTER_MS) { this.loaded.delete(p); this.loadedAt.delete(p); }
    this.loaded.set(player, set);
    this.loadedAt.set(player, now);
  }

  /** 进房选层：a 和 b 是好友（只查内存）。 */
  together(a: string, b: string): boolean { return !!this.loaded.get(a)?.has(b); }

  async request(player: string, peer: number): Promise<Refusal | { ok: true; state: 'requested' | 'friends' }> {
    const at = this.deps.safety.peer(player, peer);
    if (!at) return refuse('NOT_IN_ROOM', 404);
    const out = await this.store.request(player, at.target, this.deps.now(), this.limits);
    if (out !== 'requested' && out !== 'friends') return LIMIT_CODES[out]!;
    if (out === 'friends') await this.became(player, at.target, true);
    this.requests?.(out === 'friends' ? [player, at.target] : [at.target]);
    return { ok: true, state: out };
  }

  /** 句柄 → 这个人自己的列表里的人；找不到为 null。 */
  private async find(player: string, handle: string, from: keyof FriendView): Promise<string | null> {
    return (await this.store.view(player, this.deps.now()))[from].find(x => publicPlayer(x.id) === handle)?.id ?? null;
  }

  async accept(player: string, handle: string): Promise<Refusal | ({ ok: true } & FriendList)> {
    const from = await this.find(player, handle, 'incoming');
    if (!from) return refuse('NOT_FOUND', 404);
    const out = await this.store.accept(player, from, this.deps.now(), this.limits);
    if (out === 'none') return refuse('NOT_FOUND', 404);
    if (out !== 'friends') return LIMIT_CODES[out]!;
    await this.became(player, from, true);
    this.requests?.([player, from]);
    return { ok: true, ...await this.list(player) };
  }

  async decline(player: string, handle: string): Promise<Refusal | ({ ok: true } & FriendList)> {
    const from = await this.find(player, handle, 'incoming');
    if (!from || !await this.store.decline(player, from, this.deps.now(), this.limits)) return refuse('NOT_FOUND', 404);
    this.requests?.([player]);
    return { ok: true, ...await this.list(player) };
  }

  async cancel(player: string, handle: string): Promise<Refusal | ({ ok: true } & FriendList)> {
    const to = await this.find(player, handle, 'outgoing');
    if (!to || !await this.store.cancel(player, to)) return refuse('NOT_FOUND', 404);
    this.requests?.([to]);
    return { ok: true, ...await this.list(player) };
  }

  async remove(player: string, handle: string): Promise<Refusal | ({ ok: true } & FriendList)> {
    const friend = await this.find(player, handle, 'friends');
    if (!friend || !await this.store.remove(player, friend)) return refuse('NOT_FOUND', 404);
    await this.became(player, friend, false);
    return { ok: true, ...await this.list(player) };
  }

  /** 好友面板：好友、收到的、发出的申请，句柄和对方现在的昵称，各按时间先后。 */
  async list(player: string): Promise<FriendList> {
    const v = await this.store.view(player, this.deps.now());
    const names = await this.deps.safety.store.names([...new Set([...v.friends, ...v.incoming, ...v.outgoing].map(x => x.id))]);
    const who = (id: string) => ({ handle: publicPlayer(id), name: names.get(id) ?? null });
    const more = await this.describe?.(player, v.friends.map(f => f.id));
    return {
      friends: v.friends.map(f => ({ ...who(f.id), since: f.since, ...more?.get(f.id) })),
      incoming: v.incoming.map(r => ({ ...who(r.id), at: r.at })),
      outgoing: v.outgoing.map(r => ({ ...who(r.id), at: r.at })),
      max_friends: this.limits.maxFriends,
    };
  }

  /** 屏蔽（ParcelSafety.blocked）：两人不再是好友，申请和拒绝记录删掉（存库的已在加屏蔽的事务里删）。 */
  async blocked(a: string, b: string): Promise<void> {
    await this.store.unlinkPair?.(a, b);
    await this.became(a, b, false);
    this.requests?.([a, b]);
  }

  /** 两人成了好友或不再是好友：内存里的好友表跟着改，再告诉社交连接。 */
  private async became(a: string, b: string, friends: boolean): Promise<void> {
    this.link(a, b, friends);
    await this.changed?.(a, b, friends);
  }

  /** 删号：内存里的好友表一并去掉（存库的由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    this.loaded.delete(player);
    this.loadedAt.delete(player);
    for (const set of this.loaded.values()) set.delete(player);
    await this.store.forgetPlayer?.(player);
  }

  private link(a: string, b: string, on: boolean): void {
    for (const [x, y] of [[a, b], [b, a]]) {
      const set = this.loaded.get(x!);
      if (set) { if (on) set.add(y!); else set.delete(y!); }
    }
  }
}

/** 到期的申请（没处理的、被拒绝的）、拒绝记录定时删除（每小时一次，启动时先跑一次）。 */
export function scheduleFriendPurge(store: FriendStore, limits: FriendLimits, now: () => number, log: (line: string) => void,
  intervalMs = FRIEND_LIMITS.purge_interval_ms): () => void {
  let running = false;
  const tick = async () => {
    if (running) return;
    running = true;
    try {
      const n = await store.purge(now(), limits);
      if (n > 0) log(`parcel friend purge: ${n} expired request(s) deleted (unanswered ${Math.round(limits.requestTtlMs / DAY)} days, declined ${Math.round(limits.declineMs / DAY)} days)`);
    } catch (error) {
      log(`parcel friend purge failed: ${(error as Error).message}`);
    } finally { running = false; }
  };
  void tick();
  const timer = setInterval(() => { void tick(); }, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}

/**
 * PARCEL_FRIENDS（SEN-C-551）：好友开关，不设、空或 0 关，1 开；其它值返回 null，进程拒绝启动。关着时不挂好友接口，
 * 进房不读好友表，房间公共频道全当关（SEN-C-654），举报理由 offensive_message 也不收（app.ts）。正式服在客户端入口和隐私政策的好友段落就绪前不设。
 */
export function parcelFriendsFromEnv(env: Record<string, string | undefined>): boolean | null {
  const raw = env.PARCEL_FRIENDS ?? '';
  return raw === '1' ? true : raw === '' || raw === '0' ? false : null;
}

/**
 * PARCEL_FRIENDS_MAX（好友上限，默认 200，1–10000）、PARCEL_FRIEND_PENDING_MAX（发出的待处理申请上限，默认 50，1–1000）、
 * PARCEL_FRIEND_REQUESTS_PER_DAY（每人每天发出的申请，默认 20，1–1000）、PARCEL_FRIEND_DECLINED_DAYS（被拒绝的申请对发的人保留几天，
 * 默认 7，1–365；SEN-C-564）。不设用默认值；有一项不是范围内的整数时返回那一项的名字，进程拒绝启动。
 */
export function friendLimitsFromEnv(env: Record<string, string | undefined>): FriendLimits | string {
  const out = { ...DEFAULT_FRIEND_LIMITS };
  const items: [string, 'maxFriends' | 'maxPending' | 'perDay' | 'declineMs', number, number][] = [
    ['PARCEL_FRIENDS_MAX', 'maxFriends', 10_000, 1], ['PARCEL_FRIEND_PENDING_MAX', 'maxPending', 1000, 1],
    ['PARCEL_FRIEND_REQUESTS_PER_DAY', 'perDay', 1000, 1], ['PARCEL_FRIEND_DECLINED_DAYS', 'declineMs', 365, DAY]];
  for (const [name, key, max, unit] of items) {
    const raw = env[name] ?? '';
    if (raw === '') continue;
    if (!/^\d{1,5}$/.test(raw) || Number(raw) < 1 || Number(raw) > max) return `${name} 只能是 1–${max} 的整数`;
    out[key] = Number(raw) * unit;
  }
  return out;
}

export const FRIEND_PATHS = {
  list: '/v1/parcels/friends',
  request: '/v1/parcels/friends/request',
  accept: '/v1/parcels/friends/accept',
  decline: '/v1/parcels/friends/decline',
  cancel: '/v1/parcels/friends/cancel',
  remove: '/v1/parcels/friends/remove',
};

/**
 * GET friends；POST request {peer} → {ok, state: requested | friends}；POST accept / decline / cancel / remove {handle} → 更新后的列表。
 * 只认正式账号（游客和没登录回 401）。拒绝时回 HTTP 错误码和 {ok: false, code}：NOT_IN_ROOM 404（对方不在同一房间）、
 * NOT_FOUND 404（自己的申请或好友里没有这个句柄）、FRIEND_LIMIT / PEER_FRIEND_LIMIT / PENDING_LIMIT 409、REQUEST_LIMIT 429、SCHEMA 400。
 */
export function registerParcelFriends(app: FastifyInstance, friends: ParcelFriends, account: (req: FastifyRequest) => Promise<PlayerRow | null>): void {
  const body = (b: unknown) => (b && typeof b === 'object' && !Array.isArray(b) ? b : {}) as Record<string, unknown>;
  const answer = (reply: { code(n: number): { send(b: object): unknown } }, r: unknown) =>
    isRefusal(r) ? reply.code(r.status).send({ ok: false, code: r.code }) : reply.code(200).send(r as object);
  const limit = { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } };
  app.get(FRIEND_PATHS.list, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    return { ok: true, ...await friends.list(p.id) };
  });
  app.post(FRIEND_PATHS.request, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const peer = body(req.body).peer;
    if (!Number.isSafeInteger(peer) || Number(peer) < 0 || Number(peer) > 0xffff) return answer(reply, refuse('SCHEMA', 400));
    return answer(reply, await friends.request(p.id, Number(peer)));
  });
  for (const action of ['accept', 'decline', 'cancel', 'remove'] as const) {
    app.post(FRIEND_PATHS[action], limit, async (req, reply) => {
      const p = await account(req);
      if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
      const handle = body(req.body).handle;
      if (typeof handle !== 'string' || !/^[0-9a-f]{16}$/.test(handle)) return answer(reply, refuse('SCHEMA', 400));
      return answer(reply, await friends[action](p.id, handle));
    });
  }
}
