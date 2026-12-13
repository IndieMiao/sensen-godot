/**
 * 动态农场的社交连接和私聊（SEN-C-523；方案 docs/plans/C-514.md 第 2.2 节、第 3.3 节，需求 SEN-C-513）。
 *
 * 社交连接：WebSocket `/v1/parcels/social`，和房间服务（online.ts）在同一个进程里，单开一条，房间那边不动。App 在前台、已登录时
 * 一直连着，切后台就断。身份照搬 online.ts：握手头 `authorization: Bearer`，只认正式账号；每 60 秒复查一次 token，失效就断开；
 * 登出、改密、删号立刻断开（closePlayer）。一个账号同时只有一条社交连接，新的连上旧的断（4001 SESSION_REPLACED）。
 * 连接数上限默认 2000（PARCEL_SOCIAL_MAX_CONNECTIONS），超过的回 503，客户端照常玩，好友列表和历史消息走 HTTP。
 *
 * 在线状态（SEN-Q-835 D1，所有者选推荐，C-515#70）：社交连接连着 = 在线。只有好友看得到：在线时带所在地点 place——码头、驿站给
 * 房间编号（df-pier:… / df-post:…，客户端显示地名），自家农场 home，在别人农场里只写 visiting（不说是谁家，那是第三个人的隐私），
 * 其余（地图、厨房、披萨店）不带；不在线时带最后在线时间 last_seen（社交连接断开时记下，parcel_social_seen）。陌生人什么都看不到。
 * 好友上线、下线马上推 `{t:'presence', handle, online, place?, last_seen?}`；只换地点的同一人 presence_ms（5 秒）内最多推一次，
 * 免得进出房间时刷屏，最后的状态总会推到。
 *
 * 私聊：只在好友之间。社交连接上发 `{t:'dm', to: handle, text, nonce}`，服务端依次查：是好友、年龄页答过而且过了（SEN-C-720，
 * 没有记录或没过回 `code: 'AGE_GATE'`，消息不存不发）、同意过当前版本的聊天条款（C-526，
 * 没同意回 `code: 'TERMS_REQUIRED', version`，消息不存不发）、收件人的年龄页答过而且过了（SEN-C-782，没有记录或没过回
 * `code: 'AGE_GATE', recipient: true`，消息不存不推；开关 PARCEL_CHAT_AGE_GATE 关着时和发件人的一样不查）、ChatGuard（禁言、长短、重复、限流、过滤，C-521）、写库（在好友锁里再核对一次是好友，删好友、屏蔽和发消息不会交错）；回 `{t:'dm_result', nonce, ok, id, at, text}`
 * 或 `{t:'dm_result', nonce, ok: false, code, until? | retry_after?}`。对方连着就推 `{t:'dm', from: handle, id, text, at}`，没连着
 * 只记在库里。同一个 nonce 重发不会重复写，回第一次的结果；首发还没答完时到的重发（首发卡住、客户端 10 秒后标没发出、玩家点了重发）
 * 等首发答完再按 nonce 查到它，不会走到 ChatGuard 的重复规则回 TOO_FAST（SEN-C-581，取证 V-2035 第 2 条）。历史里自己的消息带
 * 发送时的 nonce，客户端据此认出重连前没收到回执的那条已经发出去了。
 * 读（SEN-C-785）：没有年龄记录或没过的账号读一个会话的历史（GET /v1/parcels/dms）回 403 AGE_GATE，好友面板里不带最近一条 last
 * （不给原文，在线、未读数照常）；和发消息同一个开关 PARCEL_CHAT_AGE_GATE，关着时不查。存库的旧私聊（C-782 之前发给未满龄账号的）由此读不到。
 * 未读按会话记“读到哪一条”（parcel_dm_reads.last_read_id）。社交连接一连上就发 `{t:'unread', dms: {handle: n}, requests: n}`；
 * 之后每来一条消息推那条 dm，收到的申请数变了推 `{t:'requests', count}`。离线只记未读，不做手机系统推送（C-513 第 4 题）。
 * 删好友、屏蔽之后会话对两人都隐藏（hidden_before_id），不能再发；行留到保留期到了再删，供运维查后来的举报。
 * 保留期 PARCEL_DM_RETENTION_DAYS 天（默认 30，SEN-Q-835 D2），服务端每小时删一次到期的。删号时两人之间的消息全部删掉（级联）。
 * 举报：私聊窗口里按句柄举报好友，原文由服务端从这个会话里取（两个人的话，最多 5 条，或客户端勾选的消息编号里属于这个会话的），
 * 经 ParcelSafety.record 记下（place 写 dm），自动禁言照旧。
 * 屏蔽（SEN-C-525）：私聊窗口里按句柄屏蔽好友，不要求两人同房；和房间里的屏蔽同一个 ParcelSafety.blockPlayer（同一张表、同样的钩子：
 * 不再是好友、会话隐藏、两人在房间里互相看不见），解除照旧在设置页的屏蔽名单里。
 *
 * 推送都经过 SocialNotifier：第一版就在这个进程的内存里按玩家找连接；以后社交连接拆成多个进程时换成 PostgreSQL LISTEN / NOTIFY
 * 转发（方案第 3.3 节），调用方不用改。
 */
import type { IncomingMessage } from 'node:http';
import type { Duplex } from 'node:stream';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import type pg from 'pg';
import { WebSocket, WebSocketServer } from 'ws';
import { tokenHash } from '../http/auth.js';
import type { PlayerRow } from '../http/store.js';
import { upgradeRefusal, type P0Gate } from '../p0/gate.js';
import { publicPlayer } from '../p0/online/hub.js';
import type { OutpostRooms } from '../p0/online/rooms.js';
import type { ChatGuard, ReportLine } from './chat_safety.js';
import { lockFriendPlayers, type ParcelFriends } from './friends.js';
import { CONTEXT_REASONS, REPORT_REASONS, VOICE_ONLY_REASONS, type ParcelSafety, type ReportReason } from './safety.js';
import type { ParcelVisits } from './visits.js';

export const SOCIAL_PATH = '/v1/parcels/social';
export const DM_PATHS = {
  /** GET ?with=<handle>&before=<id>：一个会话的消息，一页 page 条，往前翻。 */
  list: '/v1/parcels/dms',
  /** POST {with, id}：读到这一条。 */
  read: '/v1/parcels/dms/read',
  /** GET：各会话的未读数和待处理申请数（社交连接连不上时用）。 */
  unread: '/v1/parcels/dms/unread',
  /** POST {with, reason, messages?}：在私聊里举报这个好友。 */
  report: '/v1/parcels/dms/report',
  /** POST {with}：在私聊里屏蔽这个好友（SEN-C-525，设计稿 SEN-C-515 图 3G）。 */
  block: '/v1/parcels/dms/block',
};

const DAY_MS = 24 * 60 * 60 * 1000;

/** 默认值（方案 SEN-C-514 第 2.2 节）。max_connections、retention_days 用环境变量改（socialFromEnv）。 */
export const SOCIAL_DEFAULTS = {
  /** 同时连着的社交连接上限，超过的新连接回 503。 */
  max_connections: 2000,
  /** 私聊保留天数（SEN-Q-835 D2）。 */
  retention_days: 30,
  /** 到期私聊多久清一次。 */
  purge_interval_ms: 60 * 60 * 1000,
  /** 一页几条消息。 */
  page: 50,
  /** 只换地点的在线状态，同一人这么久里最多推一次。 */
  presence_ms: 5000,
  /** 这么久没收到客户端任何消息就断开（客户端每十几秒一个 ping）。 */
  idle_ms: 60_000,
  /** token 复查间隔，同房间连接。 */
  recheck_ms: 60_000,
  /** 客户端一条消息最大字节数（一条私聊不超过 800 字节，加上外壳）。 */
  payload: 2048,
  /** 每条连接的令牌桶：最多攒 burst 条，每秒补 refill_per_s 条；超过就断开（4002）。私聊自己的限流在 ChatGuard。 */
  burst: 20, refill_per_s: 5,
  /** 举报最多附几条原文。 */
  report_context: 5,
};

export interface DmRow { id: number; from_id: string; to_id: string; body: string; created_at: number; nonce?: string | null }
export type SendOutcome = { kind: 'sent' | 'dup'; row: DmRow } | { kind: 'not_friends' };

/** 私聊、读到哪一条和最后在线时间的存储。 */
export interface SocialStore {
  /** from 用 nonce 写过的那条（重发用）；没有为 null。 */
  byNonce(from: string, nonce: string): Promise<DmRow | null>;
  /** 写一条：此刻两人还是好友才写（PostgreSQL 在好友锁里核对）；同一个 nonce 已写过回 dup 和那一条。 */
  send(from: string, to: string, body: string, now: number, nonce: string | null): Promise<SendOutcome>;
  /** player 和 peer 的会话里 player 看得到的（hidden_before_id 之后的），id 小于 before 的最新 limit 条，按 id 从新到旧。 */
  page(player: string, peer: string, before: number | null, limit: number): Promise<DmRow[]>;
  /** player 读到 peer 发来的第 id 条（只往后挪，不超过 peer 发来的最后一条）；返回改后的 last_read_id。 */
  read(player: string, peer: string, id: number): Promise<number>;
  /** player 读到的位置（没有为 0）。 */
  lastRead(player: string, peer: string): Promise<number>;
  /** peers 发给 player 的未读条数（读到的位置和隐藏位置之后的）；没有未读的不在结果里。 */
  unread(player: string, peers: string[]): Promise<Map<string, number>>;
  /** player 和每个 peer 的会话里 player 看得到的（隐藏位置之后的）最新一条，任一方向；没有的不在结果里（SEN-C-582：好友行第二行）。 */
  latest(player: string, peers: string[]): Promise<Map<string, DmRow>>;
  /** 两人之间到现在为止的消息对两人都隐藏（删好友、屏蔽）。 */
  hide(a: string, b: string): Promise<void>;
  /** 举报原文：reporter 看得到的、两人之间的消息；ids 非空时只要这些编号里的，否则取最新的；最多 limit 条，按 id 从旧到新。 */
  context(reporter: string, target: string, ids: readonly number[], limit: number): Promise<DmRow[]>;
  /** created_at 早于 before 的删掉，返回删了几条。 */
  purge(before: number): Promise<number>;
  /** 记下 player 最后在线的时间。 */
  seen(player: string, at: number): Promise<void>;
  /** 这些人最后在线的时间（没记过的不在结果里）。 */
  lastSeen(players: string[]): Promise<Map<string, number>>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

const pairOf = (row: DmRow, a: string, b: string) => (row.from_id === a && row.to_id === b) || (row.from_id === b && row.to_id === a);

export class MemorySocialStore implements SocialStore {
  readonly dms: (DmRow & { nonce: string | null })[] = [];
  readonly reads = new Map<string, { last_read_id: number; hidden_before_id: number }>();   // `${player}>${peer}`
  readonly seenAt = new Map<string, number>();
  private seq = 0;
  /** isFriend：两人此刻是不是好友（测试里是 MemoryFriendStore）。 */
  constructor(private isFriend: (a: string, b: string) => Promise<boolean>) {}

  private mark(player: string, peer: string) { return this.reads.get(`${player}>${peer}`) ?? { last_read_id: 0, hidden_before_id: 0 }; }
  private plain(r: DmRow): DmRow { return { id: r.id, from_id: r.from_id, to_id: r.to_id, body: r.body, created_at: r.created_at, nonce: r.nonce ?? null }; }

  async byNonce(from: string, nonce: string) {
    const r = this.dms.find(d => d.from_id === from && d.nonce === nonce);
    return r ? this.plain(r) : null;
  }
  async send(from: string, to: string, body: string, now: number, nonce: string | null): Promise<SendOutcome> {
    const had = nonce === null ? null : await this.byNonce(from, nonce);
    if (had) return { kind: 'dup', row: had };
    if (!await this.isFriend(from, to)) return { kind: 'not_friends' };
    const row = { id: ++this.seq, from_id: from, to_id: to, body, created_at: now, nonce };
    this.dms.push(row);
    return { kind: 'sent', row: this.plain(row) };
  }
  async page(player: string, peer: string, before: number | null, limit: number) {
    const hidden = this.mark(player, peer).hidden_before_id;
    return this.dms.filter(d => pairOf(d, player, peer) && d.id > hidden && (before === null || d.id < before))
      .sort((a, b) => b.id - a.id).slice(0, limit).map(d => this.plain(d));
  }
  async read(player: string, peer: string, id: number) {
    const last = Math.max(0, ...this.dms.filter(d => d.from_id === peer && d.to_id === player).map(d => d.id));
    const m = this.mark(player, peer);
    const next = { ...m, last_read_id: Math.max(m.last_read_id, Math.min(id, last)) };
    this.reads.set(`${player}>${peer}`, next);
    return next.last_read_id;
  }
  async lastRead(player: string, peer: string) { return this.mark(player, peer).last_read_id; }
  async unread(player: string, peers: string[]) {
    const out = new Map<string, number>();
    for (const peer of peers) {
      const m = this.mark(player, peer), from = Math.max(m.last_read_id, m.hidden_before_id);
      const n = this.dms.filter(d => d.from_id === peer && d.to_id === player && d.id > from).length;
      if (n) out.set(peer, n);
    }
    return out;
  }
  async latest(player: string, peers: string[]) {
    const out = new Map<string, DmRow>();
    for (const peer of peers) {
      const hidden = this.mark(player, peer).hidden_before_id;
      let top: DmRow | null = null;
      for (const d of this.dms) if (pairOf(d, player, peer) && d.id > hidden && (!top || d.id > top.id)) top = d;
      if (top) out.set(peer, this.plain(top));
    }
    return out;
  }
  async hide(a: string, b: string) {
    const last = Math.max(0, ...this.dms.filter(d => pairOf(d, a, b)).map(d => d.id));
    if (!last) return;
    for (const [x, y] of [[a, b], [b, a]] as const) {
      const m = this.mark(x, y);
      this.reads.set(`${x}>${y}`, { last_read_id: Math.max(m.last_read_id, last), hidden_before_id: Math.max(m.hidden_before_id, last) });
    }
  }
  async context(reporter: string, target: string, ids: readonly number[], limit: number) {
    const hidden = this.mark(reporter, target).hidden_before_id, wanted = new Set(ids);
    const mine = this.dms.filter(d => pairOf(d, reporter, target) && d.id > hidden && (!ids.length || wanted.has(d.id))).sort((a, b) => a.id - b.id);
    return mine.slice(-limit).map(d => this.plain(d));
  }
  async purge(before: number) {
    const keep = this.dms.filter(d => d.created_at >= before), n = this.dms.length - keep.length;
    this.dms.splice(0, this.dms.length, ...keep);
    return n;
  }
  async seen(player: string, at: number) { this.seenAt.set(player, Math.max(at, this.seenAt.get(player) ?? at)); }
  async lastSeen(players: string[]) {
    const out = new Map<string, number>();
    for (const p of players) { const at = this.seenAt.get(p); if (at !== undefined) out.set(p, at); }
    return out;
  }
  async forgetPlayer(player: string) {
    const keep = this.dms.filter(d => d.from_id !== player && d.to_id !== player);
    this.dms.splice(0, this.dms.length, ...keep);
    for (const key of [...this.reads.keys()]) if (key.split('>').includes(player)) this.reads.delete(key);
    this.seenAt.delete(player);
  }
}

const dmRow = (row: Record<string, unknown>): DmRow => ({ id: Number(row.id), from_id: row.from_id as string, to_id: row.to_id as string,
  body: row.body as string, created_at: Number(row.created_at), nonce: (row.nonce ?? null) as string | null });
/** 两人之间的消息（任一方向）。 */
const PAIR = '((from_id = $1 AND to_id = $2) OR (from_id = $2 AND to_id = $1))';
/** $1 看 $2 的会话时隐藏位置之前的不算。 */
const HIDDEN = 'COALESCE((SELECT hidden_before_id FROM parcel_dm_reads WHERE player_id = $1 AND peer_id = $2), 0)';

/** 表结构见 db/schema.sql 的 parcel_dms、parcel_dm_reads、parcel_social_seen（外键随 players 级联删除）。 */
export class PgSocialStore implements SocialStore {
  constructor(private pool: pg.Pool) {}

  async byNonce(from: string, nonce: string) {
    const r = await this.pool.query('SELECT * FROM parcel_dms WHERE from_id = $1 AND nonce = $2', [from, nonce]);
    return r.rows[0] ? dmRow(r.rows[0]) : null;
  }
  async send(from: string, to: string, body: string, now: number, nonce: string | null): Promise<SendOutcome> {
    const c = await this.pool.connect();
    try {
      await c.query('BEGIN');
      // 和删好友、屏蔽（friends.ts、safety.ts）同一把锁：写的时候还是好友，写完之后删好友才隐藏得到它
      await lockFriendPlayers(c, [from, to]);
      if (nonce !== null) {
        const had = await c.query('SELECT * FROM parcel_dms WHERE from_id = $1 AND nonce = $2', [from, nonce]);
        if (had.rows[0]) { await c.query('COMMIT'); return { kind: 'dup', row: dmRow(had.rows[0]) }; }
      }
      if (!(await c.query('SELECT 1 FROM parcel_friends WHERE player_id = $1 AND friend_id = $2', [from, to])).rowCount) {
        await c.query('COMMIT');
        return { kind: 'not_friends' };
      }
      const r = await c.query('INSERT INTO parcel_dms (from_id, to_id, body, nonce, created_at) VALUES ($1, $2, $3, $4, $5) RETURNING *',
        [from, to, body, nonce, now]);
      await c.query('COMMIT');
      return { kind: 'sent', row: dmRow(r.rows[0]) };
    } catch (e) {
      await c.query('ROLLBACK');
      throw e;
    } finally { c.release(); }
  }
  async page(player: string, peer: string, before: number | null, limit: number) {
    const r = await this.pool.query(
      `SELECT * FROM parcel_dms WHERE ${PAIR} AND id > ${HIDDEN} AND ($3::bigint IS NULL OR id < $3) ORDER BY id DESC LIMIT $4`,
      [player, peer, before, limit]);
    return r.rows.map(dmRow);
  }
  async read(player: string, peer: string, id: number) {
    const r = await this.pool.query(
      `INSERT INTO parcel_dm_reads (player_id, peer_id, last_read_id)
       VALUES ($1::uuid, $2::uuid, LEAST($3::bigint, (SELECT COALESCE(max(id), 0) FROM parcel_dms WHERE from_id = $2::uuid AND to_id = $1::uuid)))
       ON CONFLICT (player_id, peer_id) DO UPDATE SET last_read_id = GREATEST(parcel_dm_reads.last_read_id, EXCLUDED.last_read_id)
       RETURNING last_read_id`, [player, peer, id]);
    return Number(r.rows[0].last_read_id);
  }
  async lastRead(player: string, peer: string) {
    const r = await this.pool.query('SELECT last_read_id FROM parcel_dm_reads WHERE player_id = $1 AND peer_id = $2', [player, peer]);
    return Number(r.rows[0]?.last_read_id ?? 0);
  }
  async unread(player: string, peers: string[]) {
    const out = new Map<string, number>();
    if (!peers.length) return out;
    const r = await this.pool.query(
      `SELECT d.from_id, count(*)::int AS n FROM parcel_dms d
       LEFT JOIN parcel_dm_reads m ON m.player_id = $1 AND m.peer_id = d.from_id
       WHERE d.to_id = $1 AND d.from_id = ANY($2::uuid[]) AND d.id > GREATEST(COALESCE(m.last_read_id, 0), COALESCE(m.hidden_before_id, 0))
       GROUP BY d.from_id`, [player, peers]);
    for (const row of r.rows) out.set(row.from_id as string, Number(row.n));
    return out;
  }
  async latest(player: string, peers: string[]) {
    const out = new Map<string, DmRow>();
    if (!peers.length) return out;
    // 每个会话取一条：两个方向各按 parcel_dms_pair 倒着取隐藏位置（player 看 peer 的）之后的最新一条，再取较新的
    const r = await this.pool.query(
      `SELECT d.* FROM unnest($2::uuid[]) AS p(peer)
       CROSS JOIN LATERAL (SELECT COALESCE((SELECT hidden_before_id FROM parcel_dm_reads WHERE player_id = $1 AND peer_id = p.peer), 0) AS h) m
       CROSS JOIN LATERAL (SELECT * FROM (
         (SELECT * FROM parcel_dms WHERE to_id = p.peer AND from_id = $1 AND id > m.h ORDER BY id DESC LIMIT 1)
         UNION ALL
         (SELECT * FROM parcel_dms WHERE to_id = $1 AND from_id = p.peer AND id > m.h ORDER BY id DESC LIMIT 1)) x
         ORDER BY id DESC LIMIT 1) d`, [player, peers]);
    for (const row of r.rows) { const m = dmRow(row); out.set(m.from_id === player ? m.to_id : m.from_id, m); }
    return out;
  }
  async hide(a: string, b: string) {
    await this.pool.query(
      `INSERT INTO parcel_dm_reads (player_id, peer_id, last_read_id, hidden_before_id)
       SELECT x.p, x.q, m.last, m.last FROM (SELECT max(id) AS last FROM parcel_dms WHERE ${PAIR}) m,
         (VALUES ($1::uuid, $2::uuid), ($2::uuid, $1::uuid)) AS x(p, q)
       WHERE m.last IS NOT NULL
       ON CONFLICT (player_id, peer_id) DO UPDATE SET last_read_id = GREATEST(parcel_dm_reads.last_read_id, EXCLUDED.last_read_id),
         hidden_before_id = GREATEST(parcel_dm_reads.hidden_before_id, EXCLUDED.hidden_before_id)`, [a, b]);
  }
  async context(reporter: string, target: string, ids: readonly number[], limit: number) {
    const r = await this.pool.query(
      `SELECT * FROM (SELECT * FROM parcel_dms WHERE ${PAIR} AND id > ${HIDDEN} AND (cardinality($3::bigint[]) = 0 OR id = ANY($3::bigint[]))
       ORDER BY id DESC LIMIT $4) t ORDER BY id`, [reporter, target, [...ids], limit]);
    return r.rows.map(dmRow);
  }
  async purge(before: number) {
    const r = await this.pool.query('DELETE FROM parcel_dms WHERE created_at < $1', [before]);
    return r.rowCount ?? 0;
  }
  async seen(player: string, at: number) {
    await this.pool.query(`INSERT INTO parcel_social_seen (player_id, last_seen_at) SELECT $1::uuid, $2::bigint WHERE EXISTS (SELECT 1 FROM players WHERE id = $1::uuid)
      ON CONFLICT (player_id) DO UPDATE SET last_seen_at = GREATEST(parcel_social_seen.last_seen_at, EXCLUDED.last_seen_at)`, [player, at]);
  }
  async lastSeen(players: string[]) {
    const out = new Map<string, number>();
    if (!players.length) return out;
    const r = await this.pool.query('SELECT player_id, last_seen_at FROM parcel_social_seen WHERE player_id = ANY($1::uuid[])', [players]);
    for (const row of r.rows) out.set(row.player_id as string, Number(row.last_seen_at));
    return out;
  }
}

/** 推给某一个玩家（第一版在本进程内存里找连接；多进程时换成 LISTEN / NOTIFY 转发，方案第 3.3 节）。 */
export interface SocialNotifier { tell(player: string, payload: object): void }

/** 好友看到的一个人的在线状态。place：码头、驿站的房间编号，自家农场 home，别人农场 visiting；不在房间里没有。 */
export interface FriendPresence { online: boolean; place?: string; last_seen?: number }

interface SocialConn {
  ws: WebSocket; player: string; credential?: string; still?: () => Promise<boolean>; checkedAt: number;
  lastSeen: number; tokens: number; tokenAt: number;
}
interface Pushed { at: number; online: boolean; place: string | null }

export interface ParcelSocialDeps {
  store: SocialStore;
  friends: ParcelFriends;
  safety: ParcelSafety;
  chat: ChatGuard;
  /** 聊天条款（C-526 ChatTerms.check）：没同意当前版本的不让发。不传就不查（只有 buildApp 没配 parcels 时）。 */
  terms?: { check(player: string): Promise<{ code: string; version?: number } | null> };
  /** 年龄（SEN-C-720 ParcelAges.check）：没有记录或没过的不让发，回 AGE_GATE。在条款之前查。不传就不查。
   * SEN-C-782：收件人也查（条款之后、ChatGuard 之前），没有记录或没过回 AGE_GATE 和 recipient: true。 */
  age?: { check(player: string): Promise<{ code: string } | null> };
  now: () => number;
  /** Bearer token 对应的正式账号玩家；游客、过期或没登录为 null。 */
  account: (authorization: string | undefined) => Promise<PlayerRow | null>;
  maxConnections?: number;
  /** 测试用：改 SOCIAL_DEFAULTS 里的时间。 */
  timing?: Partial<Pick<typeof SOCIAL_DEFAULTS, 'presence_ms' | 'idle_ms' | 'recheck_ms'>>;
  log?: (line: string) => void;
  /** 最低版本门（SEN-C-749，version_gate.ts）：版本低于最低版本的握手回 426 update_required，不升级。不传就不查。 */
  gate?: Pick<P0Gate, 'check'>;
}

/** 握手认出的人和连上时要发的（helloFor）；muted：见面消息里告诉的禁言，null 为查不出来、没告诉。 */
interface Hello { player: string; credential: string; still: () => Promise<boolean>; hello: object[]; muted: number | null }
type Refusal = { status: number; code: string };
const refuse = (code: string, status: number): Refusal => ({ code, status });
const isRefusal = (r: unknown): r is Refusal => !!r && typeof r === 'object' && 'status' in r && 'code' in r;
const HANDLE_RE = /^[0-9a-f]{16}$/;
const NONCE_RE = /^[A-Za-z0-9_-]{1,64}$/;

/**
 * 社交连接、在线状态和私聊。房间服务建好后 attach 房间表和拜访（算地点）；好友关系变了由 ParcelFriends 的钩子通知（watch）。
 * 内存里只放连着社交连接的人的好友表（握手时读）。
 */
export class ParcelSocial implements SocialNotifier {
  /** 玩家 → 他的社交连接。 */
  private conns = new Map<string, SocialConn>();
  /** 连着（或正在握手）的人 → 他的好友。 */
  private friendsOf = new Map<string, Set<string>>();
  /** 上一次推给好友的在线状态，和只换地点时等着补推的定时器。 */
  private pushed = new Map<string, Pushed>();
  private timers = new Map<string, ReturnType<typeof setTimeout>>();
  private pending = 0;
  private closed = false;
  /** 玩家|nonce → 这个 nonce 正在处理的那一次：同一个 nonce 的重发排在它后面（SEN-C-581）。 */
  private sending = new Map<string, Promise<void>>();
  private wss = new WebSocketServer({ noServer: true, maxPayload: SOCIAL_DEFAULTS.payload, perMessageDeflate: false });
  private timer: ReturnType<typeof setInterval>;
  private rooms?: OutpostRooms;
  private visits?: ParcelVisits;
  private readonly timing: Pick<typeof SOCIAL_DEFAULTS, 'presence_ms' | 'idle_ms' | 'recheck_ms'>;
  /** 推送出口：默认就是自己（本进程内存）。 */
  notifier: SocialNotifier = this;
  /** 这个人的社交连接连上（true，含顶替旧连接）或断开（false）之后（SEN-C-541 组队语音：后台离队的宽限、连上时推队伍）。 */
  onlineChanged?: (player: string, online: boolean) => void;

  constructor(readonly deps: ParcelSocialDeps) {
    this.timing = { presence_ms: SOCIAL_DEFAULTS.presence_ms, idle_ms: SOCIAL_DEFAULTS.idle_ms, recheck_ms: SOCIAL_DEFAULTS.recheck_ms, ...deps.timing };
    this.timer = setInterval(() => this.step(), 1000);
    this.timer.unref();
  }

  /** registerParcelOnline 建好房间服务后接上（算地点用）。 */
  attach(rooms: OutpostRooms, visits?: ParcelVisits): void { this.rooms = rooms; this.visits = visits; }

  /** 接上好友的钩子：好友关系、收到的申请变了时推给连着的人，好友面板多给在线状态和未读数。 */
  watch(friends: ParcelFriends): void {
    friends.changed = (a, b, on) => this.friendChanged(a, b, on);
    friends.requests = players => { for (const p of players) void this.pushRequests(p); };
    friends.describe = (viewer, ids) => this.describe(viewer, ids);
  }

  online(player: string): boolean { return this.conns.has(player); }

  /** 连着社交连接的人（SEN-C-581 MuteWatch 查他们的禁言）。 */
  players(): string[] { return [...this.conns.keys()]; }

  /** 好友看到的 player 的在线状态（不含最后在线时间）。 */
  presenceOf(player: string): FriendPresence {
    if (!this.conns.has(player)) return { online: false };
    const place = this.placeOf(player);
    return { online: true, ...(place ? { place } : {}) };
  }

  /** 所在地点：码头、驿站给房间编号，农场分自家（home）和别人家（visiting，不说是谁家）；不在房间里为 null。 */
  private placeOf(player: string): string | null {
    const o = this.rooms?.occupant(player);
    if (!o) return null;
    if (this.visits?.isFarmRoom(o.outpost)) return this.visits.ownerOf(o.outpost) === player ? 'home' : 'visiting';
    return o.outpost;
  }

  /** 房间服务的钩子：这个人进了或离开了一个房间。 */
  moved(player: string): void { if (this.conns.has(player)) this.schedulePresence(player); }

  // ———— 连接 ————

  upgrade(req: IncomingMessage, socket: Duplex, head: Buffer): void {
    // 和接口一样的 426 和 JSON（SEN-C-749），在数连接数和认人之前
    const refused = this.deps.gate?.check(req.headers);
    if (refused) { socket.end(upgradeRefusal(refused)); return; }
    if (this.closed || this.conns.size + this.pending >= (this.deps.maxConnections ?? SOCIAL_DEFAULTS.max_connections)) {
      socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n');
      return;
    }
    void this.identified(req, socket, head);
  }

  private async identified(req: IncomingMessage, socket: Duplex, head: Buffer): Promise<void> {
    this.pending++;
    let who: Hello | null;
    let loading: string | null = null;
    try {
      const raw = req.headers.authorization;
      const p = await this.deps.account(raw);
      if (!p) who = null;
      else {
        // 好友表先读进内存：之后好友关系的变化由钩子跟上；读不出来时这次握手回 503，客户端按原节奏重连
        loading = p.id;
        const friends = new Set(await this.deps.friends.store.friendIds(p.id));
        this.friendsOf.set(p.id, friends);
        const { hello, muted } = await this.helloFor(p.id, friends);
        who = { player: p.id, credential: tokenHash(String(raw).slice(7)), hello, muted,
          still: async () => (await this.deps.account(raw))?.id === p.id };
      }
    } catch {
      if (loading !== null && !this.conns.has(loading)) this.friendsOf.delete(loading);
      if (socket.writable) socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n');
      return;
    } finally { this.pending--; }
    if (!who) { socket.end('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n'); return; }
    if (!socket.writable || this.closed) {
      if (!this.conns.has(who.player)) this.friendsOf.delete(who.player);
      socket.destroy();
      return;
    }
    const identity = who;
    this.wss.handleUpgrade(req, socket, head, ws => this.accept(ws, identity));
  }

  /**
   * 连上时发的：好友的在线状态、自己的禁言（SEN-C-590：`{t:'chat_mute', until}`，0 没禁言，断线期间解除的客户端也清掉；查不出来不发）、
   * 各会话的未读数和待处理申请数。
   */
  private async helloFor(player: string, friends: Set<string>): Promise<{ hello: object[]; muted: number | null }> {
    const ids = [...friends];
    const [seen, unread, view, muted] = await Promise.all([this.deps.store.lastSeen(ids.filter(f => !this.conns.has(f))),
      this.deps.store.unread(player, ids), this.deps.friends.store.view(player, this.deps.now()),
      this.deps.chat.mutedUntil(player).then(until => until ?? 0, () => null)]);
    return { muted, hello: [
      { t: 'friends', friends: ids.map(f => ({ handle: publicPlayer(f), ...this.presenceOf(f), ...(seen.has(f) && !this.conns.has(f) ? { last_seen: seen.get(f) } : {}) })) },
      ...(muted !== null ? [{ t: 'chat_mute', until: muted }] : []),
      { t: 'unread', dms: Object.fromEntries([...unread].map(([f, n]) => [publicPlayer(f), n])), requests: view.incoming.length },
    ] };
  }

  private accept(ws: WebSocket, who: Hello): void {
    const now = Date.now(), player = who.player;
    const old = this.conns.get(player);
    const c: SocialConn = { ws, player, credential: who.credential, still: who.still, checkedAt: now, lastSeen: now,
      tokens: SOCIAL_DEFAULTS.burst, tokenAt: now };
    this.conns.set(player, c);
    if (old) old.ws.close(4001, 'SESSION_REPLACED');
    ws.on('error', () => {});
    ws.on('close', () => { if (this.conns.get(player) === c) this.gone(player); });
    ws.on('message', (raw, binary) => this.message(c, raw as Buffer, binary));
    this.send(c, { t: 'hello', protocol: 1 });
    for (const m of who.hello) this.send(c, m);
    this.deps.chat.told(player, who.muted);
    if (!old) this.schedulePresence(player);
    this.onlineChanged?.(player, true);
  }

  /** 这个人的社交连接没了（断开、被踢、登出）：记最后在线时间，告诉好友下线了。 */
  private gone(player: string): void {
    this.conns.delete(player);
    const at = this.deps.now();
    void this.deps.store.seen(player, at).catch(e => this.deps.log?.(`social last seen failed: ${(e as Error).message}`));
    this.pushPresence(player, { online: false, last_seen: at });
    this.friendsOf.delete(player);
    this.pushed.delete(player);
    const t = this.timers.get(player);
    if (t) { clearTimeout(t); this.timers.delete(player); }
    this.onlineChanged?.(player, false);
  }

  private message(c: SocialConn, raw: Buffer, binary: boolean): void {
    const now = Date.now();
    c.tokens = Math.min(SOCIAL_DEFAULTS.burst, c.tokens + (now - c.tokenAt) / 1000 * SOCIAL_DEFAULTS.refill_per_s);
    c.tokenAt = now;
    if (--c.tokens < 0 || binary) { c.ws.close(4002, 'RATE_OR_SCHEMA'); return; }
    c.lastSeen = now;
    let b: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(raw.toString());
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
      b = parsed as Record<string, unknown>;
    } catch { c.ws.close(4002, 'SCHEMA'); return; }
    if (b.t === 'ping') this.send(c, { t: 'pong', at: b.at, time: this.deps.now() });
    else if (b.t === 'dm') void this.dm(c, b);
    // 别的类型（以后的客户端加的）不认，也不断开
  }

  /** 发一条私聊（见文件头）：同一个 nonce 的一次答完才处理下一次。 */
  private dm(c: SocialConn, b: Record<string, unknown>): Promise<void> {
    if (typeof b.nonce !== 'string' || !NONCE_RE.test(b.nonce)) return this.dmOnce(c, b);
    const key = `${c.player}|${b.nonce}`;
    const run = (this.sending.get(key) ?? Promise.resolve()).then(() => this.dmOnce(c, b))
      .catch(e => this.deps.log?.(`social dm failed: ${(e as Error).message}`));
    this.sending.set(key, run);
    void run.finally(() => { if (this.sending.get(key) === run) this.sending.delete(key); });
    return run;
  }

  private async dmOnce(c: SocialConn, b: Record<string, unknown>): Promise<void> {
    const nonce = typeof b.nonce === 'string' && NONCE_RE.test(b.nonce) ? b.nonce : null;
    const answer = (r: object) => this.send(c, { t: 'dm_result', nonce, ...r });
    if ((b.nonce !== undefined && nonce === null) || typeof b.to !== 'string' || !HANDLE_RE.test(b.to)) return answer({ ok: false, code: 'SCHEMA' });
    const handle = b.to;
    const to = [...this.friendsOf.get(c.player) ?? []].find(f => publicPlayer(f) === handle);
    if (!to) return answer({ ok: false, code: 'NOT_FRIEND' });
    try {
      if (nonce !== null) {
        const had = await this.deps.store.byNonce(c.player, nonce);
        if (had) return had.to_id === to ? answer({ ok: true, id: had.id, at: had.created_at, text: had.body }) : answer({ ok: false, code: 'SCHEMA' });
      }
      // 年龄（SEN-C-720）、条款在 ChatGuard 之前查：没过、没同意时这句不算进限流和重复
      const age = await this.deps.age?.check(c.player);
      if (age) return answer({ ok: false, code: age.code });
      const terms = await this.deps.terms?.check(c.player);
      if (terms) return answer({ ok: false, code: terms.code, version: terms.version });
      // SEN-C-782：收件人没有记录或没过：不存、不推给他，也不算进发件人的限流和重复；recipient 告诉客户端拦的是对方
      const peer = await this.deps.age?.check(to);
      if (peer) return answer({ ok: false, code: peer.code, recipient: true });
      const verdict = await this.deps.chat.check(c.player, 'direct', to, b.text);
      if (!verdict.ok) return answer({ ...verdict });
      const out = await this.deps.store.send(c.player, to, verdict.text, this.deps.now(), nonce);
      if (out.kind === 'not_friends') return answer({ ok: false, code: 'NOT_FRIEND' });
      const row = out.row;
      if (out.kind === 'dup' && row.to_id !== to) return answer({ ok: false, code: 'SCHEMA' });
      answer({ ok: true, id: row.id, at: row.created_at, text: row.body });
      if (out.kind === 'sent') this.notifier.tell(to, { t: 'dm', from: publicPlayer(c.player), id: row.id, text: row.body, at: row.created_at });
    } catch (e) {
      this.deps.log?.(`social dm failed: ${(e as Error).message}`);
      answer({ ok: false, code: 'UNAVAILABLE' });
    }
  }

  /** SocialNotifier：本进程里这个人连着就推。 */
  tell(player: string, payload: object): void {
    const c = this.conns.get(player);
    if (c) this.send(c, payload);
  }

  private send(c: SocialConn, payload: object): void {
    if (c.ws.readyState === WebSocket.OPEN) c.ws.send(JSON.stringify(payload));
  }

  /** 每秒：太久没消息的断开；到时候的复查 token。 */
  private step(): void {
    const now = Date.now();
    for (const c of this.conns.values()) {
      if (now - c.lastSeen > this.timing.idle_ms) { c.ws.terminate(); continue; }
      if (!c.still || now - c.checkedAt < this.timing.recheck_ms) continue;
      c.checkedAt = Number.POSITIVE_INFINITY;   // 问着：答之前不再问
      c.still().then(ok => {
        if (ok) c.checkedAt = Date.now();
        else this.end(c, 4003, 'UNAUTHENTICATED');
      }, () => this.end(c, 1013, 'AUTH_UNAVAILABLE'));
    }
  }

  private end(c: SocialConn, code: number, reason: string): void {
    if (this.conns.get(c.player) === c) this.gone(c.player);
    c.ws.close(code, reason);
  }

  /** 从外面断开（登出、改密、删号）：全部，或只断 credential 那个 token 的。 */
  closePlayer(player: string, credential?: string): void {
    const c = this.conns.get(player);
    if (c && (credential === undefined || c.credential === credential)) this.end(c, 4003, 'UNAUTHENTICATED');
  }

  close(): void {
    this.closed = true;
    clearInterval(this.timer);
    for (const t of this.timers.values()) clearTimeout(t);
    this.timers.clear();
    for (const c of this.conns.values()) c.ws.terminate();
    this.conns.clear();
    this.friendsOf.clear();
    this.wss.close();
  }

  // ———— 在线状态 ————

  /** 上线、下线马上推；只换地点时同一人 presence_ms 内最多推一次，最后的状态等时间到了补推。 */
  private schedulePresence(player: string): void {
    if (this.timers.has(player)) return;
    // 推送的间隔按真实时间算（deps.now 是业务时间，测试里会停住）
    const now = Date.now(), state = this.presenceOf(player), last = this.pushed.get(player);
    const place = state.place ?? null;
    if (last && last.online === state.online && last.place === place) return;
    if (!last || last.online !== state.online || now - last.at >= this.timing.presence_ms) { this.pushPresence(player, state); return; }
    const t = setTimeout(() => {
      this.timers.delete(player);
      if (this.conns.has(player)) this.schedulePresence(player);
    }, last.at + this.timing.presence_ms - now);
    t.unref();
    this.timers.set(player, t);
  }

  /** 推给 player 连着的好友（两边的好友表里都有对方）。 */
  private pushPresence(player: string, state: FriendPresence): void {
    this.pushed.set(player, { at: Date.now(), online: state.online, place: state.place ?? null });
    const handle = publicPlayer(player);
    for (const f of this.friendsOf.get(player) ?? [])
      if (this.friendsOf.get(f)?.has(player)) this.notifier.tell(f, { t: 'presence', handle, ...state });
  }

  // ———— 好友的钩子 ————

  /** 两人成了好友或不再是好友：内存好友表跟着改；连着的一方收到 friend；不再是好友时会话对两人隐藏。 */
  private async friendChanged(a: string, b: string, on: boolean): Promise<void> {
    for (const [x, y] of [[a, b], [b, a]] as const) {
      const set = this.friendsOf.get(x);
      if (!set) continue;
      const had = set.has(y);
      if (on) set.add(y); else set.delete(y);
      if (had === on) continue;
      if (on) {
        const seen = this.conns.has(y) ? undefined : (await this.deps.store.lastSeen([y]).catch(() => new Map<string, number>())).get(y);
        this.notifier.tell(x, { t: 'friend', handle: publicPlayer(y), state: 'added', ...this.presenceOf(y), ...(seen !== undefined ? { last_seen: seen } : {}) });
      } else this.notifier.tell(x, { t: 'friend', handle: publicPlayer(y), state: 'removed' });
    }
    if (!on) await this.deps.store.hide(a, b).catch(e => this.deps.log?.(`social hide failed: ${(e as Error).message}`));
  }

  /** 收到的待处理申请数变了：连着的推 `{t:'requests', count}`（被屏蔽、被拒绝后存成 hidden 的申请不算，看不出来）。 */
  private async pushRequests(player: string): Promise<void> {
    if (!this.conns.has(player)) return;
    try {
      const count = (await this.deps.friends.store.view(player, this.deps.now())).incoming.length;
      this.notifier.tell(player, { t: 'requests', count });
    } catch (e) { this.deps.log?.(`social requests failed: ${(e as Error).message}`); }
  }

  /** 好友面板每行多给的：在线、地点、最后在线、未读数，和两人最近一条消息 last {id, mine, text, at}（SEN-C-582；没聊过不带）。
   * SEN-C-785：看的人没有年龄记录或没过时不带 last（不给消息原文，好友面板照常）；查年龄出错也不带。 */
  async describe(viewer: string, ids: string[]): Promise<Map<string, Record<string, unknown>>> {
    const [seen, unread, latest] = await Promise.all([this.deps.store.lastSeen(ids.filter(f => !this.conns.has(f))),
      this.deps.store.unread(viewer, ids), this.readable(viewer).then(ok => ok ? this.deps.store.latest(viewer, ids) : new Map<string, DmRow>())]);
    return new Map(ids.map(f => {
      const last = latest.get(f);
      return [f, { ...this.presenceOf(f), ...(seen.has(f) && !this.conns.has(f) ? { last_seen: seen.get(f) } : {}),
        unread: unread.get(f) ?? 0, ...(last ? { last: { id: last.id, mine: last.from_id === viewer, text: last.body, at: last.created_at } } : {}) }];
    }));
  }

  // ———— HTTP ————

  /** 句柄 → 这个人现在的好友（查库，不要求连着社交连接）；不是好友为 null。 */
  private async friendBy(player: string, handle: string): Promise<string | null> {
    return (await this.deps.friends.store.friendIds(player)).find(f => publicPlayer(f) === handle) ?? null;
  }

  /** SEN-C-785：这个人能不能读私聊原文（年龄，和发消息同一个 check、同一个开关）；查不出来按不能。 */
  private async readable(player: string): Promise<boolean> {
    const refused = await this.deps.age?.check(player).catch(() => ({ code: 'ONLINE_UNAVAILABLE' }));
    return !refused;
  }

  /** 一个会话的历史。SEN-C-785：没有年龄记录或没过回 403 AGE_GATE，不给原文（开关 PARCEL_CHAT_AGE_GATE 关着时不查）；
   * 在找好友之前查。查年龄出错照常抛出（500），不给原文。 */
  async history(player: string, handle: string, before: number | null): Promise<Refusal | object> {
    const age = await this.deps.age?.check(player);
    if (age) return refuse(age.code, 403);
    const peer = await this.friendBy(player, handle);
    if (!peer) return refuse('NOT_FOUND', 404);
    const limit = SOCIAL_DEFAULTS.page;
    const [rows, read] = await Promise.all([this.deps.store.page(player, peer, before, limit + 1), this.deps.store.lastRead(player, peer)]);
    return { ok: true, messages: rows.slice(0, limit).reverse().map(r => ({ id: r.id, mine: r.from_id === player, text: r.body, at: r.created_at,
      ...(r.from_id === player && r.nonce ? { nonce: r.nonce } : {}) })),
      more: rows.length > limit, last_read: read };
  }

  async markRead(player: string, handle: string, id: number): Promise<Refusal | object> {
    const peer = await this.friendBy(player, handle);
    if (!peer) return refuse('NOT_FOUND', 404);
    return { ok: true, last_read: await this.deps.store.read(player, peer, id) };
  }

  async unread(player: string): Promise<object> {
    const ids = await this.deps.friends.store.friendIds(player);
    const [unread, view] = await Promise.all([this.deps.store.unread(player, ids), this.deps.friends.store.view(player, this.deps.now())]);
    return { ok: true, dms: Object.fromEntries([...unread].map(([f, n]) => [publicPlayer(f), n])), requests: view.incoming.length };
  }

  /** 私聊里举报好友：原文只从这个会话里取（两个人的话），客户端只能传想附带的消息编号。 */
  async report(player: string, handle: string, reason: string, messages: readonly number[]): Promise<Refusal | object> {
    if (!(REPORT_REASONS as readonly string[]).includes(reason) || VOICE_ONLY_REASONS.includes(reason as ReportReason)) return refuse('SCHEMA', 400);
    const target = await this.friendBy(player, handle);
    if (!target) return refuse('NOT_FOUND', 404);
    let context: ReportLine[] | null = null;
    if (CONTEXT_REASONS.includes(reason as ReportReason)) {
      const n = SOCIAL_DEFAULTS.report_context;
      let rows = messages.length ? await this.deps.store.context(player, target, messages, n) : [];
      if (!rows.length) rows = await this.deps.store.context(player, target, [], n);
      context = rows.map(r => ({ from: r.from_id === target ? 'target' : 'reporter', text: r.body, at: r.created_at }));
    }
    return this.deps.safety.record(player, target, reason as ReportReason, { place: 'dm', layer: 0 }, context);
  }

  /** 私聊里屏蔽好友（SEN-C-525）：只认自己现在的好友，屏蔽之后照房间里的屏蔽处理。 */
  async block(player: string, handle: string): Promise<Refusal | object> {
    const target = await this.friendBy(player, handle);
    if (!target) return refuse('NOT_FOUND', 404);
    return this.deps.safety.blockPlayer(player, target);
  }

  /** 删号：内存里的一并去掉（存库的由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    const c = this.conns.get(player);
    if (c) this.end(c, 4003, 'UNAUTHENTICATED');
    this.friendsOf.delete(player);
    for (const set of this.friendsOf.values()) set.delete(player);
    await this.deps.store.forgetPlayer?.(player);
  }
}

/** 到期私聊定时删除（每小时一次，启动时先跑一次）。 */
export function scheduleDmPurge(store: SocialStore, days: number, now: () => number, log: (line: string) => void,
  intervalMs = SOCIAL_DEFAULTS.purge_interval_ms): () => void {
  let running = false;
  const tick = async () => {
    if (running) return;
    running = true;
    try {
      const n = await store.purge(now() - days * DAY_MS);
      if (n > 0) log(`parcel dm purge: ${n} message(s) older than ${days} days deleted`);
    } catch (error) {
      log(`parcel dm purge failed: ${(error as Error).message}`);
    } finally { running = false; }
  };
  void tick();
  const timer = setInterval(() => { void tick(); }, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}

/**
 * PARCEL_DM_RETENTION_DAYS（私聊保留天数，默认 30，1–3650）、PARCEL_SOCIAL_MAX_CONNECTIONS（社交连接上限，默认 2000，1–100000）。
 * 不设用默认值；有一项不是范围内的整数时返回那一项的说明，进程拒绝启动。
 */
export function socialFromEnv(env: Record<string, string | undefined>): { retentionDays: number; maxConnections: number } | string {
  const out = { retentionDays: SOCIAL_DEFAULTS.retention_days, maxConnections: SOCIAL_DEFAULTS.max_connections };
  const items: [string, keyof typeof out, number][] = [['PARCEL_DM_RETENTION_DAYS', 'retentionDays', 3650],
    ['PARCEL_SOCIAL_MAX_CONNECTIONS', 'maxConnections', 100_000]];
  for (const [name, key, max] of items) {
    const raw = env[name] ?? '';
    if (raw === '') continue;
    if (!/^\d{1,6}$/.test(raw) || Number(raw) < 1 || Number(raw) > max) return `${name} 只能是 1–${max} 的整数`;
    out[key] = Number(raw);
  }
  return out;
}

/**
 * 挂上社交连接的 WebSocket 升级、私聊的 HTTP 接口，以及登出时立刻断开社交连接。只认正式账号（游客和没登录回 401）。
 * 拒绝时回 HTTP 错误码和 {ok: false, code}：NOT_FOUND 404（自己的好友里没有这个句柄）、SCHEMA 400、REPORT_LIMIT 429。
 */
export function registerParcelSocial(app: FastifyInstance, social: ParcelSocial, account: (req: FastifyRequest) => Promise<PlayerRow | null>): void {
  app.server.on('upgrade', (req, socket, head) => {
    if (req.url?.split('?')[0] === SOCIAL_PATH) social.upgrade(req, socket, head);
  });
  const body = (b: unknown) => (b && typeof b === 'object' && !Array.isArray(b) ? b : {}) as Record<string, unknown>;
  const answer = (reply: { code(n: number): { send(b: object): unknown } }, r: unknown) =>
    isRefusal(r) ? reply.code(r.status).send({ ok: false, code: r.code }) : reply.code(200).send(r as object);
  const idOf = (v: unknown): number | null => Number.isSafeInteger(v) && Number(v) > 0 ? Number(v) : null;
  const limit = { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } };
  app.get(DM_PATHS.list, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const q = (req.query ?? {}) as Record<string, unknown>;
    const before = q.before === undefined ? null : /^\d{1,15}$/.test(String(q.before)) ? idOf(Number(q.before)) : null;
    if (typeof q.with !== 'string' || !HANDLE_RE.test(q.with) || (q.before !== undefined && before === null)) return answer(reply, refuse('SCHEMA', 400));
    return answer(reply, await social.history(p.id, q.with, before));
  });
  app.post(DM_PATHS.read, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const b = body(req.body), id = idOf(b.id);
    if (typeof b.with !== 'string' || !HANDLE_RE.test(b.with) || id === null) return answer(reply, refuse('SCHEMA', 400));
    return answer(reply, await social.markRead(p.id, b.with, id));
  });
  app.get(DM_PATHS.unread, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    return answer(reply, await social.unread(p.id));
  });
  app.post(DM_PATHS.report, { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const b = body(req.body);
    if (typeof b.with !== 'string' || !HANDLE_RE.test(b.with) || typeof b.reason !== 'string') return answer(reply, refuse('SCHEMA', 400));
    const messages = Array.isArray(b.messages) ? b.messages.slice(0, 20).filter((m): m is number => idOf(m) !== null) : [];
    return answer(reply, await social.report(p.id, b.with, b.reason, messages));
  });
  app.post(DM_PATHS.block, { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const b = body(req.body);
    if (typeof b.with !== 'string' || !HANDLE_RE.test(b.with)) return answer(reply, refuse('SCHEMA', 400));
    return answer(reply, await social.block(p.id, b.with));
  });
  // 登出（本 token / 全部 token）：响应成功后立刻断开对应的社交连接，不等 60 秒复查（同 online.ts）。
  const signOuts = new WeakMap<FastifyRequest, string>();
  app.addHook('preHandler', async req => {
    if (req.method === 'DELETE' && (req.url === '/v1/auth/token' || req.url === '/v1/auth/tokens')) {
      const p = await account(req);
      if (p) signOuts.set(req, p.id);
    }
  });
  app.addHook('onResponse', async (req, reply) => {
    const player = signOuts.get(req);
    if (!player || reply.statusCode >= 300) return;
    social.closePlayer(player, req.url === '/v1/auth/token' ? tokenHash(String(req.headers.authorization).slice(7)) : undefined);
  });
  app.addHook('preClose', async () => social.close());
}
