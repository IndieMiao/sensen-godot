/**
 * 聊天安全底座（C-521；方案 docs/plans/C-514.md 第 2.4 节）：私聊（C-523）和房间频道（C-529）发言前都问 ChatGuard.check。
 *
 * 依次核对，第一项不过就拒绝，消息不发：
 * 1. 禁言（MUTED，附解除时间 until）：parcel_chat_mutes 里还没到期的一行。运维命令（src/ops/chat_mutes.ts）直接写库，
 *    这里每条发言都查库，不缓存，所以禁言和解除马上生效。好友申请、表情、走动不受禁言影响。连着的客户端由 MuteWatch
 *    告诉（SEN-C-581：自动禁言马上推，运维命令写的每 MUTE_WATCH_MS 查一次），聊天条不等下一句被拒就锁上。
 * 2. 长短（EMPTY / TOO_LONG）：见 chat_filter.ts 的 shape。
 * 3. 重复（TOO_FAST，附 retry_after 秒）：repeat_ms 内和自己在同一处（scope：同一层频道、同一个私聊对象）上一条一样的不发。
 * 4. 限流（TOO_FAST，附 retry_after 秒）：按账号、按种类（频道 channel / 私聊 direct）的令牌桶，外加时间窗里的条数上限。
 *    拦下的（第 5 步）也算一条，免得有人连发试词表。房间连接原有的令牌桶（40 条突发、每秒 20 条）照旧在外层兜着。
 * 5. 过滤（FILTERED）：词表和联系方式，见 chat_filter.ts。原因不回给客户端。
 *
 * 限流和重复只记在内存里（房间服务只能单进程跑，见 docs/architecture/online-spaces.md）；重启后从零算，私聊每天的条数也一样。
 * 默认值都在 CHAT_DEFAULTS，buildApp 的 chat 参数可以改。
 *
 * 举报取原文（RecentChat）：频道发言不存库，服务端在内存里留每层最近 keep_ms 的发言（最多 max 条），举报时从这里取，
 * 不收客户端传来的文字。只取举报人和被举报人两个人的话（见 ParcelSafety.report）。
 * 多人举报自动禁言（SEN-Q-835 D3，所有者选推荐，C-515#70）：window_ms 内有 reporters 个不同的人以 reasons 里的理由举报同一人，
 * 禁言 duration_ms，等人看（见 ParcelSafety.record）。
 */
import type pg from 'pg';
import { chatProbe, CHAT_FILTER_DEFAULTS, type ChatFilter } from './chat_filter.js';

const DAY_MS = 24 * 60 * 60 * 1000;

export type ChatKind = 'channel' | 'direct';
/** 令牌桶：每 every_ms 补一条，最多攒 burst 条；windows 是时间窗里的条数上限（ms 毫秒内最多 max 条）。 */
export interface ChatRate { every_ms: number; burst: number; windows: { ms: number; max: number }[] }
export interface ChatLimits { channel: ChatRate; direct: ChatRate; repeat_ms: number }
export interface AutoMuteConfig {
  /** 这么多个不同的人举报就自动禁言；0 为不自动禁言。 */
  reporters: number;
  window_ms: number;
  duration_ms: number;
  reasons: readonly string[];
}
export interface RecentChatConfig {
  /** 每层发言在内存里留多久、最多几条。 */
  keep_ms: number;
  max: number;
  /** 举报时最多附几条原文。 */
  context: number;
}

export const CHAT_DEFAULTS = {
  filter: CHAT_FILTER_DEFAULTS,
  limits: {
    // 频道：每 2 秒 1 条，最多攒 3 条；每分钟最多 15 条
    channel: { every_ms: 2000, burst: 3, windows: [{ ms: 60_000, max: 15 }] },
    // 私聊：每秒 1 条，最多攒 5 条；每天（滚动 24 小时）最多 500 条
    direct: { every_ms: 1000, burst: 5, windows: [{ ms: DAY_MS, max: 500 }] },
    // 30 秒内和自己上一条一样的不发
    repeat_ms: 30_000,
  } satisfies ChatLimits as ChatLimits,
  autoMute: { reporters: 3, window_ms: DAY_MS, duration_ms: DAY_MS, reasons: ['harassment', 'offensive_message'] } satisfies AutoMuteConfig as AutoMuteConfig,
  recent: { keep_ms: 10 * 60_000, max: 100, context: 5 } satisfies RecentChatConfig as RecentChatConfig,
};

export type ChatRefusal =
  | { ok: false; code: 'MUTED'; until: number }
  | { ok: false; code: 'TOO_FAST'; retry_after: number }
  | { ok: false; code: 'EMPTY' | 'TOO_LONG' | 'FILTERED' };
export type ChatVerdict = { ok: true; text: string } | ChatRefusal;

const seconds = (ms: number) => Math.max(1, Math.ceil(ms / 1000));

interface Bucket { tokens: number; at: number; sent: number[] }

/** 发言限流和重复：只在内存里，按账号。 */
export class ChatRateLimiter {
  private buckets = new Map<string, Bucket>();
  private last = new Map<string, { text: string; at: number }>();
  private calls = 0;
  constructor(readonly limits: ChatLimits = CHAT_DEFAULTS.limits) {}

  /** 还要等多少毫秒才能在 scope 里再发这句（和上一条一样时）；0 为不用等。 */
  repeatWait(player: string, kind: ChatKind, scope: string, text: string, now: number): number {
    const prev = this.last.get(`${player}|${kind}|${scope}`);
    return prev && prev.text === same(text) ? Math.max(0, prev.at + this.limits.repeat_ms - now) : 0;
  }

  /** 发了一句（通过了过滤）：记下来给 repeatWait 比。 */
  remember(player: string, kind: ChatKind, scope: string, text: string, now: number): void {
    this.last.set(`${player}|${kind}|${scope}`, { text: same(text), at: now });
  }

  /** 占一条额度；返回还要等多少毫秒，0 为已经占上。 */
  take(player: string, kind: ChatKind, now: number): number {
    if (++this.calls % 1000 === 0) this.sweep(now);
    const rate = this.limits[kind];
    const key = `${kind}|${player}`;
    const b = this.buckets.get(key) ?? { tokens: rate.burst, at: now, sent: [] };
    b.tokens = Math.min(rate.burst, b.tokens + Math.max(0, now - b.at) / rate.every_ms);
    b.at = now;
    const longest = Math.max(0, ...rate.windows.map(w => w.ms));
    b.sent = b.sent.filter(t => t > now - longest);
    let wait = b.tokens >= 1 ? 0 : (1 - b.tokens) * rate.every_ms;
    for (const w of rate.windows) {
      const inside = b.sent.filter(t => t > now - w.ms);
      if (inside.length >= w.max) wait = Math.max(wait, inside[inside.length - w.max]! + w.ms - now);
    }
    this.buckets.set(key, b);
    if (wait > 0) return wait;
    b.tokens -= 1;
    b.sent.push(now);
    return 0;
  }

  forget(player: string): void {
    for (const kind of ['channel', 'direct'] as const) this.buckets.delete(`${kind}|${player}`);
    for (const key of [...this.last.keys()]) if (key.startsWith(`${player}|`)) this.last.delete(key);
  }

  /** 桶满了、时间窗里也没有记录的人去掉；过了 repeat_ms 的上一条也去掉。 */
  private sweep(now: number): void {
    for (const [key, b] of this.buckets) {
      const rate = this.limits[key.startsWith('channel|') ? 'channel' : 'direct'];
      const longest = Math.max(0, ...rate.windows.map(w => w.ms));
      if (b.tokens + (now - b.at) / rate.every_ms >= rate.burst && !b.sent.some(t => t > now - longest)) this.buckets.delete(key);
    }
    for (const [key, v] of this.last) if (v.at + this.limits.repeat_ms <= now) this.last.delete(key);
  }
}
/** 比重复时不分大小写、全角半角和多余空白（按比对用的样子，见 chat_filter.ts 的 chatProbe）。 */
const same = (text: string) => chatProbe(text).toLowerCase();

// ———— 禁言 ————

export interface MuteRow {
  player_id: string;
  /** 到这个时间（毫秒）解除。 */
  muted_until: number;
  reason: string;
  created_at: number;
  /** 运维操作人的缩写；自动禁言写 auto。 */
  created_by: string;
}
/** 运维列表的一行：加上账号编号和现在的昵称。 */
export interface MuteExport extends MuteRow { user_id: string | null; name: string | null }

export interface ChatMuteStore {
  /** 这个人还没到期的禁言；没有为 null。 */
  active(player: string, now: number): Promise<MuteRow | null>;
  /** 这些人里还在禁言中的 → 解除时间（毫秒）；没禁言的不在结果里（SEN-C-581 MuteWatch 一次查一批）。 */
  activeFor(players: readonly string[], now: number): Promise<Map<string, number>>;
  /** 禁言（已有一行就改写）。longerOnly：已有的比这次晚解除时不改（自动禁言用，不缩短运维定的）。返回改完后的那一行。 */
  mute(row: MuteRow, longerOnly?: boolean): Promise<MuteRow>;
  /** 解除：删掉这一行；返回删前是不是还在禁言中。 */
  unmute(player: string, now: number): Promise<boolean>;
  /** 还在禁言中的（all 为 true 时含已到期、还没删的），按解除时间先后。 */
  list(now: number, all?: boolean): Promise<MuteExport[]>;
  /** 玩家编号或账号编号 → 玩家编号；找不到为 null。 */
  resolve(id: string): Promise<string | null>;
  /** muted_until 早于 before 的删掉，返回删了几条。 */
  purge(before: number): Promise<number>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export class MemoryChatMuteStore implements ChatMuteStore {
  readonly rows = new Map<string, MuteRow>();
  constructor(private nameOf: (player: string) => Promise<string | null> = async () => null,
    private userOf: (player: string) => Promise<string | null> = async () => null,
    private playerOf: (id: string) => Promise<string | null> = async id => (UUID.test(id) ? id : null)) {}

  async active(player: string, now: number) {
    const row = this.rows.get(player);
    return row && row.muted_until > now ? { ...row } : null;
  }
  async activeFor(players: readonly string[], now: number) {
    const out = new Map<string, number>();
    for (const p of players) { const row = this.rows.get(p); if (row && row.muted_until > now) out.set(p, row.muted_until); }
    return out;
  }
  async mute(row: MuteRow, longerOnly = false) {
    const had = this.rows.get(row.player_id);
    if (!(longerOnly && had && had.muted_until >= row.muted_until)) this.rows.set(row.player_id, { ...row });
    return { ...this.rows.get(row.player_id)! };
  }
  async unmute(player: string, now: number) {
    const had = this.rows.get(player);
    this.rows.delete(player);
    return !!had && had.muted_until > now;
  }
  async list(now: number, all = false) {
    const rows = [...this.rows.values()].filter(r => all || r.muted_until > now).sort((a, b) => a.muted_until - b.muted_until);
    return Promise.all(rows.map(async r => ({ ...r, user_id: await this.userOf(r.player_id), name: await this.nameOf(r.player_id) })));
  }
  async resolve(id: string) { return this.playerOf(id); }
  async purge(before: number) {
    let n = 0;
    for (const [p, r] of this.rows) if (r.muted_until < before) { this.rows.delete(p); n++; }
    return n;
  }
  async forgetPlayer(player: string) { this.rows.delete(player); }
}

const muteRow = (row: Record<string, unknown>): MuteRow => ({
  player_id: row.player_id as string, muted_until: Number(row.muted_until), reason: row.reason as string,
  created_at: Number(row.created_at), created_by: row.created_by as string,
});

/**
 * 表结构见 db/schema.sql 的 parcel_chat_mutes（随 players 级联删除）。禁语音（SEN-C-541）是同样结构的另一张表 parcel_voice_bans，
 * 用 table 换表，其余照旧（行的 muted_until 在那张表里就是禁语音到什么时候）。
 */
export class PgChatMuteStore implements ChatMuteStore {
  constructor(private pool: pg.Pool, private table: 'parcel_chat_mutes' | 'parcel_voice_bans' = 'parcel_chat_mutes') {}

  async active(player: string, now: number) {
    const r = await this.pool.query(`SELECT * FROM ${this.table} WHERE player_id = $1 AND muted_until > $2`, [player, now]);
    return r.rows[0] ? muteRow(r.rows[0]) : null;
  }
  async activeFor(players: readonly string[], now: number) {
    const out = new Map<string, number>();
    if (!players.length) return out;
    const r = await this.pool.query(`SELECT player_id, muted_until FROM ${this.table} WHERE player_id = ANY($1::uuid[]) AND muted_until > $2`,
      [[...players], now]);
    for (const row of r.rows) out.set(row.player_id as string, Number(row.muted_until));
    return out;
  }
  async mute(row: MuteRow, longerOnly = false) {
    const r = await this.pool.query(
      `INSERT INTO ${this.table} (player_id, muted_until, reason, created_at, created_by) VALUES ($1, $2, $3, $4, $5)
       ON CONFLICT (player_id) DO UPDATE SET muted_until = EXCLUDED.muted_until, reason = EXCLUDED.reason,
         created_at = EXCLUDED.created_at, created_by = EXCLUDED.created_by
       ${longerOnly ? `WHERE ${this.table}.muted_until < EXCLUDED.muted_until` : ''}
       RETURNING *`, [row.player_id, row.muted_until, row.reason, row.created_at, row.created_by]);
    if (r.rows[0]) return muteRow(r.rows[0]);
    return muteRow((await this.pool.query(`SELECT * FROM ${this.table} WHERE player_id = $1`, [row.player_id])).rows[0]);
  }
  async unmute(player: string, now: number) {
    const r = await this.pool.query(`DELETE FROM ${this.table} WHERE player_id = $1 RETURNING muted_until`, [player]);
    return r.rows.some(row => Number(row.muted_until) > now);
  }
  async list(now: number, all = false): Promise<MuteExport[]> {
    const r = await this.pool.query(
      `SELECT m.*, p.user_id, u.display_name FROM ${this.table} m
       JOIN players p ON p.id = m.player_id LEFT JOIN users u ON u.id = p.user_id
       WHERE $1 OR m.muted_until > $2 ORDER BY m.muted_until, m.player_id`, [all, now]);
    return r.rows.map(row => ({ ...muteRow(row), user_id: (row.user_id ?? null) as string | null, name: (row.display_name ?? null) as string | null }));
  }
  async resolve(id: string) {
    if (!UUID.test(id)) return null;
    const r = await this.pool.query('SELECT id FROM players WHERE id = $1 OR user_id = $1 LIMIT 1', [id]);
    return (r.rows[0]?.id ?? null) as string | null;
  }
  async purge(before: number) {
    const r = await this.pool.query(`DELETE FROM ${this.table} WHERE muted_until < $1`, [before]);
    return r.rowCount ?? 0;
  }
}

// ———— 发言前的总关口 ————

export interface ChatGuardDeps {
  filter: ChatFilter;
  mutes: ChatMuteStore;
  now: () => number;
  limits?: Partial<ChatLimits>;
}

export class ChatGuard {
  readonly limiter: ChatRateLimiter;
  readonly filter: ChatFilter;
  readonly mutes: ChatMuteStore;
  /** SEN-C-590：告诉了客户端 player 的禁言（解除时间，0 没禁言；null 查不出来、没告诉）。buildApp 接到 MuteWatch.noted。 */
  onTold?: (player: string, until: number | null) => void;
  private now: () => number;
  constructor(deps: ChatGuardDeps) {
    this.filter = deps.filter;
    this.mutes = deps.mutes;
    this.now = deps.now;
    this.limiter = new ChatRateLimiter({ ...CHAT_DEFAULTS.limits, ...deps.limits });
  }

  /**
   * player 要在 scope（频道：房间编号和层号；私聊：对方的玩家编号）里发 raw。通过时回整理后的文字，调用方发这一份。
   * 拒绝时 FILTERED 不带原因；MUTED 带解除时间（毫秒），TOO_FAST 带还要等几秒。
   */
  async check(player: string, kind: ChatKind, scope: string, raw: unknown): Promise<ChatVerdict> {
    const now = this.now();
    const muted = await this.mutes.active(player, now);
    if (muted) {
      this.told(player, muted.muted_until);   // 回给客户端的 MUTED 带着解除时间
      return { ok: false, code: 'MUTED', until: muted.muted_until };
    }
    const shaped = this.filter.shape(raw);
    if (!shaped.ok) return shaped;
    const again = this.limiter.repeatWait(player, kind, scope, shaped.text, now);
    if (again > 0) return { ok: false, code: 'TOO_FAST', retry_after: seconds(again) };
    const wait = this.limiter.take(player, kind, now);
    if (wait > 0) return { ok: false, code: 'TOO_FAST', retry_after: seconds(wait) };
    if (this.filter.screen(shaped.text)) return { ok: false, code: 'FILTERED' };
    this.limiter.remember(player, kind, scope, shaped.text, now);
    return shaped;
  }

  /** 这个人的禁言什么时候解除（毫秒）；没在禁言中为 null。进有频道的房间时随 joined 告诉客户端（SEN-C-568）。 */
  async mutedUntil(player: string): Promise<number | null> {
    return (await this.mutes.active(player, this.now()))?.muted_until ?? null;
  }

  /** SEN-C-590：房间的 joined、社交连接的见面消息告诉了客户端禁言状态（until，0 没禁言；null 查不出来、没告诉）。 */
  told(player: string, until: number | null): void { this.onTold?.(player, until); }

  /** 删号：内存里的限流记录去掉（禁言由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    this.limiter.forget(player);
    await this.mutes.forgetPlayer?.(player);
  }
}

// ———— 中途禁言的推送 ————

/** MuteWatch 多久查一次连着的人的禁言（运维命令直接写库，本进程不知道）。 */
export const MUTE_WATCH_MS = 30_000;
/** MuteWatch 不知道客户端以为怎样（查不出来的时候）：和哪个解除时间都不同，下一次查时一定告诉。 */
const UNKNOWN = -1;

/**
 * SEN-C-581（SEN-C-568 的已知缺口）：连着的人中途被禁言、提前解除时告诉客户端，聊天条不用等下一句被拒或重新进房才换。
 * - 本进程里的禁言（多人举报自动禁言，ParcelSafety.muted）马上告诉：muted(player, until)。
 * - 运维命令（src/ops/chat_mutes.ts）直接写库：每 intervalMs 一次查一批连着的人（who()）的禁言，和上次告诉的比，变了就告诉。
 * tell(player, until)：until 为解除时间（毫秒），0 为没在禁言（解除了、到期了）。
 * SEN-C-590：别处告诉了客户端的也记下（noted：私聊、频道回的 MUTED，房间 joined 的 muted_until，社交连接见面时的 chat_mute），
 * 同一个查询周期里禁言又解除、客户端只从 MUTED 得知的，下一次查到没禁言也会告诉。第一次看到的人（之前没记下的，或查不出来的）
 * 下一次查时照告诉当前状态（含 0），断线期间解除的重连后也能清掉。
 */
export class MuteWatch {
  /** 连着的人 → 上次告诉他的解除时间（0 没禁言；UNKNOWN 不知道客户端以为怎样）。 */
  private told = new Map<string, number>();
  private timer: ReturnType<typeof setInterval>;
  private sweeping = false;

  constructor(private mutes: ChatMuteStore, private now: () => number, private who: () => Iterable<string>,
    private tell: (player: string, until: number) => void, private log: (line: string) => void = () => undefined, intervalMs = MUTE_WATCH_MS) {
    this.timer = setInterval(() => { void this.sweep(); }, intervalMs);
    this.timer.unref();
  }

  /** 本进程里刚禁言了 player（解除时间 until）：连着的话马上告诉。 */
  muted(player: string, until: number): void {
    if (![...this.who()].includes(player)) return;
    this.told.set(player, until);
    this.tell(player, until);
  }

  /** SEN-C-590：别处已经告诉了 player 的客户端（until；null 查不出来，下一次查时照告诉）：记下，不再推。 */
  noted(player: string, until: number | null): void {
    this.told.set(player, until ?? UNKNOWN);
  }

  /** 查一遍连着的人（定时器调用，测试直接调）。 */
  async sweep(): Promise<void> {
    if (this.sweeping) return;
    this.sweeping = true;
    try {
      const players = [...new Set(this.who())];
      for (const p of [...this.told.keys()]) if (!players.includes(p)) this.told.delete(p);
      if (!players.length) return;
      const before = new Map(players.map(p => [p, this.told.get(p)]));
      const now = this.now(), active = await this.mutes.activeFor(players, now);
      for (const p of players) {
        const until = active.get(p) ?? 0, last = this.told.get(p);
        // 查的时候别处刚告诉过（muted、noted）：以那次为准，下一次再比
        if (last !== before.get(p) || until === last) continue;
        this.told.set(p, until);
        this.tell(p, until);
      }
    } catch (e) {
      this.log(`chat mute watch failed: ${(e as Error).message}`);
    } finally { this.sweeping = false; }
  }

  close(): void { clearInterval(this.timer); }
}

// ———— 举报取原文 ————

/** 服务端记下的一句话。id 发给客户端（C-529 的频道消息带上），举报时客户端勾选附带哪几条就传 id。 */
export interface ChatLine { id: number; from: string; text: string; at: number }
/** 存进举报的一条原文：谁说的（被举报人 target / 举报人 reporter）、原文、时间。 */
export interface ReportLine { from: 'target' | 'reporter'; text: string; at: number }

/** 每层频道最近的发言，只在内存里（不存库）。键由调用方定（roomChatKey）。 */
export class RecentChat {
  private lines = new Map<string, ChatLine[]>();
  private seq = 0;
  constructor(readonly config: RecentChatConfig = CHAT_DEFAULTS.recent) {}

  add(key: string, from: string, text: string, at: number): ChatLine {
    const line = { id: ++this.seq, from, text, at };
    const list = this.trim(key, at);
    list.push(line);
    if (list.length > this.config.max) list.splice(0, list.length - this.config.max);
    this.lines.set(key, list);
    if (this.seq % 1000 === 0) for (const k of [...this.lines.keys()]) if (!this.trim(k, at).length) this.lines.delete(k);
    return line;
  }

  /**
   * 举报原文：只取 reporter 和 target 两人在 keep_ms 内说的话，最多 config.context 条，按时间先后。
   * ids 里只认属于这两人、还在记录里的，其余忽略；一条都不认（或没传）时取被举报人最近的几条。
   */
  pick(key: string, reporter: string, target: string, ids: readonly number[], now: number): ReportLine[] {
    const mine = this.trim(key, now).filter(l => l.from === target || l.from === reporter);
    const wanted = new Set(ids), picked = mine.filter(l => wanted.has(l.id));
    const chosen = picked.length ? picked : mine.filter(l => l.from === target);
    return chosen.slice(-this.config.context).map(l => ({ from: l.from === target ? 'target' : 'reporter', text: l.text, at: l.at }));
  }

  /** 删号：这个人说过的话从记录里去掉。 */
  forget(player: string): void {
    for (const [key, list] of this.lines) {
      const keep = list.filter(l => l.from !== player);
      if (keep.length) this.lines.set(key, keep); else this.lines.delete(key);
    }
  }

  private trim(key: string, now: number): ChatLine[] {
    const list = (this.lines.get(key) ?? []).filter(l => l.at > now - this.config.keep_ms);
    if (list.length) this.lines.set(key, list); else this.lines.delete(key);
    return list;
  }
}

/** 一层频道的键：房间编号、房间样式和层号（同 OutpostRooms 的分组）。 */
export const roomChatKey = (o: { outpost: string; layout?: string; room: number }) => `${o.outpost}|${o.layout ?? ''}|${o.room}`;

/** CHAT_AUTO_MUTE_REPORTERS：不设为 3；0 为不自动禁言；0–100 的整数；其它值返回 null，进程拒绝启动。 */
export function autoMuteReportersFromEnv(env: Record<string, string | undefined>): number | null {
  const raw = env.CHAT_AUTO_MUTE_REPORTERS ?? '';
  if (raw === '') return CHAT_DEFAULTS.autoMute.reporters;
  return /^\d{1,3}$/.test(raw) && Number(raw) <= 100 ? Number(raw) : null;
}

