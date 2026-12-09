/**
 * 动态农场房间里的屏蔽和举报（C-330；方案 docs/plans/C-305.md 第 4.3 节，C-299#9 第 2 题推荐值，界面 C-327 D-819）。
 *
 * 屏蔽：两人互相看不见。C-326 的房间服务（P0OnlineHub）在名单、快照帧和钓鱼广播里都问 `hides(a, b)`，只要有一方屏蔽了
 * 另一方就互相滤掉；屏蔽当下两人同房，各自立刻从对方的名单和画面里消失（hub.seenChanged），解除后再出现。屏蔽存库，
 * 进房前（连接握手时）把这个人相关的屏蔽读进内存，hides 只查内存。
 * 举报：只能选固定理由（REPORT_REASONS，好友开关关着、也没有房间开频道时不含 offensive_message，SEN-C-551、SEN-C-557），不收自由文字。同一人对同一对象 24 小时一次（再报回 already，不再记一行），
 * 每人 24 小时最多 20 次（超过回 429 REPORT_LIMIT）。存库，保留 retention_days 天后自动删除，由运维命令导出
 * （src/ops/parcel_reports.ts），不发邮件。
 * 举报带原文（C-521）：理由是 offensive_message 或 harassment 时，服务端从自己记下的发言里取举报人和被举报人两个人的话
 * （最多 5 条），存进 context 列；客户端只能传想附带的消息编号（messages），不能传文字。房间里的从 roomChat（每层最近
 * 10 分钟）取，私聊（C-523）由调用方从私聊记录里取好再交给 record。
 * 自动禁言（C-521，SEN-Q-835 D3）：24 小时内有 3 个不同的人以这两个理由举报同一人，禁言 24 小时（chat_safety.ts）。
 * 删号：这个账号的屏蔽（它屏蔽的、屏蔽它的）、它提交的举报和针对它的举报一并删除（PostgreSQL 随 players 级联，
 * 内存实现由 forgetPlayer 删）；内存里记下的它的发言也去掉。
 * 对外只用房间里的编号（peer，快照帧和名单的 id）和单向句柄（handle，名单的 `player`），不暴露账号编号。
 */
import type { FastifyInstance, FastifyRequest } from 'fastify';
import type pg from 'pg';
import type { PlayerRow } from '../http/store.js';
import { publicPlayer, type P0OnlineHub } from '../p0/online/hub.js';
import type { OutpostRooms } from '../p0/online/rooms.js';
import { lockFriendPlayers, unlinkFriends } from './friends.js';
import { RecentChat, roomChatKey, type AutoMuteConfig, type ChatMuteStore, type ReportLine } from './chat_safety.js';

/**
 * 举报理由：P0 q(315) 的列表去掉语音一项，`Offensive name or bio` 改成 `Offensive name`（C-327#33 定稿）；
 * C-521 加 `Offensive message`（聊天内容，附原文）；SEN-C-541 加 `Offensive voice chat`（只在组队语音里按队员举报，不录音、
 * 没有原文；语音关着时不收，app.ts）。
 */
export const REPORT_REASONS = ['offensive_name', 'harassment', 'cheating', 'other', 'offensive_message', 'offensive_voice'] as const;
export type ReportReason = typeof REPORT_REASONS[number];
/** 这些理由附原文（C-521）。 */
export const CONTEXT_REASONS: readonly ReportReason[] = ['offensive_message', 'harassment'];
/** 只在组队语音里举报（SEN-C-541）：房间和私聊的举报不收。 */
export const VOICE_ONLY_REASONS: readonly ReportReason[] = ['offensive_voice'];
/** 客户端最多传几个想附带的消息编号（多的不看）。 */
const MAX_MESSAGE_IDS = 20;

export const DAY_MS = 24 * 60 * 60 * 1000;
export const SAFETY_LIMITS = {
  /** 同一人对同一对象：这么久里只记一次。 */
  same_target_ms: DAY_MS,
  /** 每人这么久里最多举报几次。 */
  per_reporter: 20,
  per_reporter_ms: DAY_MS,
  /** 举报保留天数的默认值（C-299#9 第 2 题：1 年）。 */
  retention_days: 365,
  /** 到期举报多久清一次。 */
  purge_interval_ms: 60 * 60 * 1000,
};

export interface ReportRow {
  id: string;
  reporter_id: string;
  target_id: string;
  reason: ReportReason;
  /** 房间编号（df-pier:… / df-post:… / 农场拜访 df-farm:…，最长 64）和层号。 */
  place: string;
  layer: number;
  /** 举报时对方的昵称（“Offensive name” 要看当时的名字；之后改名不影响这条）。 */
  target_name: string | null;
  /** 服务端记下的原文（C-521）；没有为 null。 */
  context: ReportLine[] | null;
  created_at: number;
}
/** 运维导出的一行：加上双方的账号编号（users.id）和对方现在的昵称，方便“重置昵称”“停用账号”。 */
export interface ReportExport extends ReportRow { reporter_user_id: string | null; target_user_id: string | null; target_name_now: string | null }

export type ReportOutcome = { kind: 'recorded' | 'already' } | { kind: 'limit' };
/** 记一条举报时交给存储的：编号和对方昵称由存储填，原文可以不给。 */
export type ReportInput = Omit<ReportRow, 'id' | 'target_name' | 'context'> & { context?: ReportLine[] | null };

export interface SafetyStore {
  /** a 屏蔽了的人。 */
  blockedBy(player: string): Promise<string[]>;
  /** 和这个人有屏蔽关系的人（它屏蔽的、屏蔽它的），进房时读进内存。 */
  hiddenWith(player: string): Promise<string[]>;
  /** 加一条屏蔽；已有就不变。PostgreSQL 在同一个事务里删掉两人的好友、申请和拒绝记录（SEN-C-522，friends.ts）。 */
  block(blocker: string, blocked: string, now: number): Promise<void>;
  /** 删一条屏蔽；返回删前有没有。 */
  unblock(blocker: string, blocked: string): Promise<boolean>;
  /** 这些人现在的昵称（没设的不在结果里）。 */
  names(players: string[]): Promise<Map<string, string>>;
  /** 按频率限制记一条举报：同一对象 sameTargetMs 内已有回 already，reporter 在 windowMs 内已满 perReporter 条回 limit。 */
  report(row: ReportInput, limits: { sameTargetMs: number; perReporter: number; windowMs: number }): Promise<ReportOutcome>;
  /** since 之后（不含）以 reasons 里的理由举报过 target 的不同的人数（自动禁言用，C-521）。 */
  reportersOf(target: string, since: number, reasons: readonly string[]): Promise<number>;
  /** created_at 早于 before 的举报删掉，返回删了几条。 */
  purgeReports(before: number): Promise<number>;
  /** created_at 不早于 since 的举报，按时间先后。 */
  exportReports(since: number): Promise<ReportExport[]>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

export class MemorySafetyStore implements SafetyStore {
  readonly blocks = new Map<string, Map<string, number>>();   // blocker → blocked → created_at
  readonly reports: ReportRow[] = [];
  private seq = 0;
  /** nameOf：昵称从哪里来（测试里是 MemoryStore 的 users）。 */
  constructor(private nameOf: (player: string) => Promise<string | null> = async () => null,
    private userOf: (player: string) => Promise<string | null> = async () => null) {}

  async blockedBy(player: string) { return [...this.blocks.get(player)?.keys() ?? []]; }
  async hiddenWith(player: string) {
    const out = new Set(this.blocks.get(player)?.keys() ?? []);
    for (const [blocker, list] of this.blocks) if (list.has(player)) out.add(blocker);
    return [...out];
  }
  async block(blocker: string, blocked: string, now: number) {
    const list = this.blocks.get(blocker) ?? new Map<string, number>();
    if (!list.has(blocked)) list.set(blocked, now);
    this.blocks.set(blocker, list);
  }
  async unblock(blocker: string, blocked: string) {
    const list = this.blocks.get(blocker);
    const had = !!list?.delete(blocked);
    if (list && !list.size) this.blocks.delete(blocker);
    return had;
  }
  async names(players: string[]) {
    const out = new Map<string, string>();
    for (const p of players) { const n = await this.nameOf(p); if (n) out.set(p, n); }
    return out;
  }
  async report(row: ReportInput, limits: { sameTargetMs: number; perReporter: number; windowMs: number }): Promise<ReportOutcome> {
    const mine = this.reports.filter(r => r.reporter_id === row.reporter_id);
    if (mine.some(r => r.target_id === row.target_id && r.created_at > row.created_at - limits.sameTargetMs)) return { kind: 'already' };
    if (mine.filter(r => r.created_at > row.created_at - limits.windowMs).length >= limits.perReporter) return { kind: 'limit' };
    this.reports.push({ ...row, context: row.context?.length ? row.context : null, id: String(++this.seq), target_name: await this.nameOf(row.target_id) });
    return { kind: 'recorded' };
  }
  async reportersOf(target: string, since: number, reasons: readonly string[]) {
    return new Set(this.reports.filter(r => r.target_id === target && r.created_at > since && reasons.includes(r.reason)).map(r => r.reporter_id)).size;
  }
  async purgeReports(before: number) {
    const keep = this.reports.filter(r => r.created_at >= before);
    const n = this.reports.length - keep.length;
    this.reports.splice(0, this.reports.length, ...keep);
    return n;
  }
  async exportReports(since: number) {
    const rows = this.reports.filter(r => r.created_at >= since).sort((a, b) => a.created_at - b.created_at || Number(a.id) - Number(b.id));
    return Promise.all(rows.map(async r => ({ ...r, reporter_user_id: await this.userOf(r.reporter_id), target_user_id: await this.userOf(r.target_id),
      target_name_now: await this.nameOf(r.target_id) })));
  }
  async forgetPlayer(player: string) {
    this.blocks.delete(player);
    for (const [blocker, list] of [...this.blocks]) { list.delete(player); if (!list.size) this.blocks.delete(blocker); }
    const keep = this.reports.filter(r => r.reporter_id !== player && r.target_id !== player);
    this.reports.splice(0, this.reports.length, ...keep);
  }
}

/** 表结构见 db/schema.sql 的 parcel_blocks、parcel_reports（外键随 players 级联删除）。 */
export class PgSafetyStore implements SafetyStore {
  constructor(private pool: pg.Pool) {}

  async blockedBy(player: string) {
    const r = await this.pool.query('SELECT blocked_id FROM parcel_blocks WHERE blocker_id = $1 ORDER BY created_at, blocked_id', [player]);
    return r.rows.map(row => row.blocked_id as string);
  }
  async hiddenWith(player: string) {
    const r = await this.pool.query(
      'SELECT blocked_id AS id FROM parcel_blocks WHERE blocker_id = $1 UNION SELECT blocker_id AS id FROM parcel_blocks WHERE blocked_id = $1', [player]);
    return r.rows.map(row => row.id as string);
  }
  async block(blocker: string, blocked: string, now: number) {
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      // 和发申请、同意同一把锁：屏蔽和同意不会交错成“屏蔽了还是好友”
      await lockFriendPlayers(client, [blocker, blocked]);
      await client.query('INSERT INTO parcel_blocks (blocker_id, blocked_id, created_at) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING',
        [blocker, blocked, now]);
      await unlinkFriends(client, blocker, blocked);
      await client.query('COMMIT');
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally { client.release(); }
  }
  async unblock(blocker: string, blocked: string) {
    const r = await this.pool.query('DELETE FROM parcel_blocks WHERE blocker_id = $1 AND blocked_id = $2', [blocker, blocked]);
    return (r.rowCount ?? 0) > 0;
  }
  async names(players: string[]) {
    const out = new Map<string, string>();
    if (!players.length) return out;
    const r = await this.pool.query(
      'SELECT p.id, u.display_name FROM players p JOIN users u ON u.id = p.user_id WHERE p.id = ANY($1::uuid[]) AND u.display_name IS NOT NULL', [players]);
    for (const row of r.rows) out.set(row.id as string, row.display_name as string);
    return out;
  }
  async report(row: ReportInput, limits: { sameTargetMs: number; perReporter: number; windowMs: number }): Promise<ReportOutcome> {
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      // 同一举报人的检查和写入排队做，两次并发的点按不会都算“第一次”。
      await client.query("SELECT pg_advisory_xact_lock(hashtext('parcel_reports:' || $1))", [row.reporter_id]);
      const same = await client.query('SELECT 1 FROM parcel_reports WHERE reporter_id = $1 AND target_id = $2 AND created_at > $3 LIMIT 1',
        [row.reporter_id, row.target_id, row.created_at - limits.sameTargetMs]);
      if (same.rowCount) { await client.query('ROLLBACK'); return { kind: 'already' }; }
      const count = await client.query('SELECT count(*)::int AS n FROM parcel_reports WHERE reporter_id = $1 AND created_at > $2',
        [row.reporter_id, row.created_at - limits.windowMs]);
      if (Number(count.rows[0].n) >= limits.perReporter) { await client.query('ROLLBACK'); return { kind: 'limit' }; }
      await client.query(
        `INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, target_name, context, created_at)
         SELECT $1, $2, $3, $4, $5, (SELECT u.display_name FROM players p JOIN users u ON u.id = p.user_id WHERE p.id = $2), $6::jsonb, $7`,
        [row.reporter_id, row.target_id, row.reason, row.place, row.layer, row.context?.length ? JSON.stringify(row.context) : null, row.created_at]);
      await client.query('COMMIT');
      return { kind: 'recorded' };
    } catch (e) {
      await client.query('ROLLBACK');
      throw e;
    } finally { client.release(); }
  }
  async reportersOf(target: string, since: number, reasons: readonly string[]) {
    const r = await this.pool.query(
      'SELECT count(DISTINCT reporter_id)::int AS n FROM parcel_reports WHERE target_id = $1 AND created_at > $2 AND reason = ANY($3::text[])',
      [target, since, [...reasons]]);
    return Number(r.rows[0].n);
  }
  async purgeReports(before: number) {
    const r = await this.pool.query('DELETE FROM parcel_reports WHERE created_at < $1', [before]);
    return r.rowCount ?? 0;
  }
  async exportReports(since: number): Promise<ReportExport[]> {
    const r = await this.pool.query(
      `SELECT r.*, rp.user_id AS reporter_user_id, tp.user_id AS target_user_id, tu.display_name AS target_name_now
       FROM parcel_reports r
       LEFT JOIN players rp ON rp.id = r.reporter_id
       LEFT JOIN players tp ON tp.id = r.target_id LEFT JOIN users tu ON tu.id = tp.user_id
       WHERE r.created_at >= $1 ORDER BY r.created_at, r.id`, [since]);
    return r.rows.map(row => ({
      id: String(row.id), reporter_id: row.reporter_id as string, target_id: row.target_id as string, reason: row.reason as ReportReason,
      place: row.place as string, layer: Number(row.layer), target_name: (row.target_name ?? null) as string | null,
      context: (row.context ?? null) as ReportLine[] | null, created_at: Number(row.created_at),
      reporter_user_id: (row.reporter_user_id ?? null) as string | null, target_user_id: (row.target_user_id ?? null) as string | null,
      target_name_now: (row.target_name_now ?? null) as string | null,
    }));
  }
}

export interface Refusal { status: number; code: string }
const refuse = (code: string, status: number): Refusal => ({ code, status });
/** 读入后这么久还没连上（握手失败、断开）的人，在别人握手时清掉。 */
const PRUNE_AFTER_MS = 60_000;
const isRefusal = (r: unknown): r is Refusal => !!r && typeof r === 'object' && 'status' in r && 'code' in r;

/**
 * 房间服务和屏蔽、举报之间的一层：hides 给 hub 用（只查内存），block / unblock / report 给接口用。
 * 内存里只放连着房间的人（hiddenWith 在握手时读入），断开的人在下一次有人握手时清掉。
 */
export class ParcelSafety {
  /** 玩家 → 和他有屏蔽关系的人（任一方向）。只有握手过、还连着的人在这里。 */
  private hidden = new Map<string, Set<string>>();
  /** 什么时候读入的：刚读入、还在握手的人不清。 */
  private loadedAt = new Map<string, number>();
  private hub?: P0OnlineHub;
  private rooms?: OutpostRooms;
  /** 握手时看到的昵称（没有 PostgreSQL 时，内存实现的屏蔽名单从这里取名字）。 */
  seen?: (player: string, name: string | null) => void;
  /** 加了一条屏蔽之后（C-390：两人一个在对方的农场里时送走；SEN-C-522：不再是好友）。 */
  blocked?: (blocker: string, target: string) => void | Promise<void>;
  /** 每层频道最近的发言（C-521）：房间频道（C-529）发言时 add，举报时从这里取原文。 */
  readonly roomChat = new RecentChat();
  /** 多人举报自动禁言（C-521）；不设为不自动禁言。 */
  autoMute?: { mutes: ChatMuteStore; config: AutoMuteConfig };
  /**
   * 多人举报自动禁语音（SEN-C-541，照 SEN-Q-835 D3 的口径）：禁语音表和规则；banned 在写上之后调用（收回语音证）。
   * 不设为不自动禁语音（语音关着时）。
   */
  autoVoiceBan?: { bans: ChatMuteStore; config: AutoMuteConfig; banned?: (player: string) => void | Promise<void> };
  /** 自动禁言写进去之后（SEN-C-581：连着的客户端马上锁聊天条，MuteWatch.muted）。 */
  muted?: (player: string, until: number) => void;
  /** 服务端日志（自动禁言没写进去时记一行）。 */
  log: (line: string) => void = line => console.error(line);
  /** 收哪些举报理由；不在这里的回 400 SCHEMA。好友开关关着、也没有房间开频道时去掉 offensive_message（SEN-C-551、SEN-C-557，app.ts）。 */
  reasons: readonly ReportReason[] = REPORT_REASONS;

  constructor(readonly store: SafetyStore, private now: () => number = Date.now,
    readonly limits = { sameTargetMs: SAFETY_LIMITS.same_target_ms, perReporter: SAFETY_LIMITS.per_reporter, windowMs: SAFETY_LIMITS.per_reporter_ms }) {}

  /** registerParcelOnline 建好房间服务后接上。 */
  attach(hub: P0OnlineHub, rooms: OutpostRooms): void { this.hub = hub; this.rooms = rooms; }

  /** 握手时：这个人的屏蔽关系读进内存（hub 的 identify 里调用，读不出来就拒绝这次连接）。顺手清掉已断开的人。 */
  async load(player: string): Promise<void> {
    const set = new Set(await this.store.hiddenWith(player));
    const now = Date.now(), connected = new Set([...this.hub?.conns ?? []].map(c => c.player));
    for (const p of [...this.hidden.keys()])
      if (!connected.has(p) && now - (this.loadedAt.get(p) ?? 0) > PRUNE_AFTER_MS) { this.hidden.delete(p); this.loadedAt.delete(p); }
    this.hidden.set(player, set);
    this.loadedAt.set(player, now);
  }

  /** hub 的钩子：a、b 之间有屏蔽（任一方向）就互相看不见。 */
  hides(a: string, b: string): boolean { return !!this.hidden.get(a)?.has(b) || !!this.hidden.get(b)?.has(a); }

  /** 同房间里编号为 peer 的人（不是自己、看得见）；不在房间或找不到为 null。好友申请（friends.ts）也用它。 */
  peer(player: string, peer: number): { target: string; outpost: string; room: number; layout: string } | null {
    const me = this.rooms?.occupant(player);
    if (!me) return null;
    const m = this.rooms!.members(me.outpost, me.room, me.layout).find(o => o.id === peer && o.player !== player);
    return m && !this.hides(player, m.player) ? { target: m.player, outpost: me.outpost, room: me.room, layout: me.layout } : null;
  }

  async block(player: string, peer: number): Promise<Refusal | { ok: true }> {
    const at = this.peer(player, peer);
    if (!at) return refuse('NOT_IN_ROOM', 404);
    return this.blockPlayer(player, at.target);
  }

  /** 屏蔽 target（已经核对过是谁）：房间里的 block、私聊里按句柄屏蔽好友（SEN-C-525，social.ts）和组队语音里的队员（SEN-C-541）共用。 */
  async blockPlayer(player: string, target: string): Promise<{ ok: true }> {
    await this.store.block(player, target, this.now());
    this.link(player, target, true);
    this.hub?.seenChanged(player, target);
    await this.blocked?.(player, target);
    return { ok: true };
  }

  /** 解除屏蔽按句柄（屏蔽名单里的 handle），不要求两人同房。对方也屏蔽了自己时，两人仍然互相看不见。 */
  async unblock(player: string, handle: string): Promise<Refusal | { ok: true; blocked: { handle: string; name: string | null }[] }> {
    const target = (await this.store.blockedBy(player)).find(p => publicPlayer(p) === handle);
    if (!target) return refuse('NOT_BLOCKED', 404);
    await this.store.unblock(player, target);
    if (!(await this.store.blockedBy(target)).includes(player)) {
      this.link(player, target, false);
      this.hub?.seenChanged(player, target);
    }
    return { ok: true, blocked: await this.list(player) };
  }

  /** 屏蔽名单（设置页 Blocked players）：句柄和对方现在的昵称，按屏蔽先后。 */
  async list(player: string): Promise<{ handle: string; name: string | null }[]> {
    const ids = await this.store.blockedBy(player);
    const names = await this.store.names(ids);
    return ids.map(p => ({ handle: publicPlayer(p), name: names.get(p) ?? null }));
  }

  /**
   * 房间里举报同房的 peer。messages：想附带的消息编号（RecentChat 的 id），只认这一层、这两个人的，其余忽略；
   * 不传时附被举报人最近的几句。只有 CONTEXT_REASONS 附原文。
   */
  async report(player: string, peer: number, reason: string, messages: readonly number[] = []): Promise<Refusal | { ok: true; already: boolean }> {
    if (!isReportReason(reason) || !this.reasons.includes(reason) || VOICE_ONLY_REASONS.includes(reason)) return refuse('SCHEMA', 400);
    const at = this.peer(player, peer);
    if (!at) return refuse('NOT_IN_ROOM', 404);
    const context = CONTEXT_REASONS.includes(reason) ? this.roomChat.pick(roomChatKey(at), player, at.target, messages, this.now()) : null;
    // place 最长 64（parcel_reports）：农场的访客房间编号带地块编号，超长的截断
    return this.record(player, at.target, reason, { place: at.outpost.slice(0, 64), layer: at.room }, context);
  }

  /**
   * 记一条举报（房间里的 report 和私聊 C-523 都走这里）。context 必须是服务端自己记下的原文，不能是客户端传来的文字。
   * 记上之后按 autoMute 看要不要自动禁言；自动禁言出错只记日志，举报照常回已记录。
   */
  async record(reporter: string, target: string, reason: ReportReason, where: { place: string; layer: number },
    context: ReportLine[] | null = null): Promise<Refusal | { ok: true; already: boolean }> {
    if (!this.reasons.includes(reason)) return refuse('SCHEMA', 400);
    const now = this.now();
    const outcome = await this.store.report({ reporter_id: reporter, target_id: target, reason, place: where.place, layer: where.layer,
      context: CONTEXT_REASONS.includes(reason) ? context : null, created_at: now }, this.limits);
    if (outcome.kind === 'limit') return refuse('REPORT_LIMIT', 429);
    // 举报已经记上：自动禁言出错（写禁言表失败等）只记日志，照常回已记录（C-535），不让举报人以为没报上又重报。
    if (outcome.kind === 'recorded') await this.muteIfReported(target, reason, now).catch((err: unknown) =>
      this.log(`parcel safety: auto mute of ${target} failed after report: ${err instanceof Error ? err.message : String(err)}`));
    if (outcome.kind === 'recorded') await this.voiceBanIfReported(target, reason, now).catch((err: unknown) =>
      this.log(`parcel safety: auto voice ban of ${target} failed after report: ${err instanceof Error ? err.message : String(err)}`));
    return { ok: true, already: outcome.kind === 'already' };
  }

  /** 自动禁言：window_ms 内 reporters 个不同的人以 reasons 里的理由举报了 target，禁言 duration_ms（已有更长的不缩短）。 */
  private async muteIfReported(target: string, reason: ReportReason, now: number): Promise<void> {
    const auto = this.autoMute;
    if (!auto || auto.config.reporters <= 0 || !auto.config.reasons.includes(reason)) return;
    const n = await this.store.reportersOf(target, now - auto.config.window_ms, auto.config.reasons);
    if (n < auto.config.reporters) return;
    const row = await auto.mutes.mute({ player_id: target, muted_until: now + auto.config.duration_ms, reason: `auto: reported by ${n} players`,
      created_at: now, created_by: 'auto' }, true);
    this.muted?.(target, row.muted_until);
  }

  /**
   * 自动禁语音（SEN-C-541）：window_ms 内 reporters 个不同的人以 reasons 里的理由（默认 offensive_voice、harassment）举报了 target，
   * 禁语音 duration_ms（已有更长的不缩短），再收回他的语音证。和自动禁言分开记：harassment 两边都会触发。
   */
  private async voiceBanIfReported(target: string, reason: ReportReason, now: number): Promise<void> {
    const auto = this.autoVoiceBan;
    if (!auto || auto.config.reporters <= 0 || !auto.config.reasons.includes(reason)) return;
    const n = await this.store.reportersOf(target, now - auto.config.window_ms, auto.config.reasons);
    if (n < auto.config.reporters) return;
    await auto.bans.mute({ player_id: target, muted_until: now + auto.config.duration_ms, reason: `auto: reported by ${n} players`,
      created_at: now, created_by: 'auto' }, true);
    await auto.banned?.(target);
  }

  /** 删号：内存里的关系一并去掉（存库的由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    this.roomChat.forget(player);
    this.hidden.delete(player);
    this.loadedAt.delete(player);
    for (const set of this.hidden.values()) set.delete(player);
    await this.store.forgetPlayer?.(player);
  }

  private link(a: string, b: string, on: boolean): void {
    for (const [x, y] of [[a, b], [b, a]]) {
      const set = this.hidden.get(x);
      if (set) { if (on) set.add(y); else set.delete(y); }
    }
  }
}

/** 到期举报定时删除（每小时一次，启动时先跑一次）。days <= 0 不删。 */
export function scheduleReportPurge(store: SafetyStore, days: number, now: () => number, log: (line: string) => void,
  intervalMs = SAFETY_LIMITS.purge_interval_ms): () => void {
  return schedulePurge('parcel report purge', 'report(s)', before => store.purgeReports(before), days, now, log, intervalMs);
}

/** 定时删掉 days 天前的记录（每小时一次，启动时先跑一次）；days <= 0 不删。举报和到期的禁言（C-521）共用。 */
export function schedulePurge(label: string, what: string, purge: (before: number) => Promise<number>, days: number, now: () => number,
  log: (line: string) => void, intervalMs = SAFETY_LIMITS.purge_interval_ms): () => void {
  if (days <= 0) return () => undefined;
  let running = false;
  const tick = async () => {
    if (running) return;
    running = true;
    try {
      const n = await purge(now() - days * DAY_MS);
      if (n > 0) log(`${label}: ${n} ${what} older than ${days} days deleted`);
    } catch (error) {
      log(`${label} failed: ${(error as Error).message}`);
    } finally { running = false; }
  };
  void tick();
  const timer = setInterval(() => { void tick(); }, intervalMs);
  timer.unref();
  return () => clearInterval(timer);
}

/** PARCEL_REPORT_RETENTION_DAYS：不设为 365；0–3650 的整数；其它值返回 null，进程拒绝启动。 */
export function reportRetentionFromEnv(env: Record<string, string | undefined>): number | null {
  const raw = env.PARCEL_REPORT_RETENTION_DAYS ?? '';
  if (raw === '') return SAFETY_LIMITS.retention_days;
  return /^\d{1,4}$/.test(raw) && Number(raw) <= 3650 ? Number(raw) : null;
}

export const SAFETY_PATHS = {
  block: '/v1/parcels/online/block',
  unblock: '/v1/parcels/online/unblock',
  blocks: '/v1/parcels/online/blocks',
  report: '/v1/parcels/online/report',
};

const isReportReason = (r: string): r is ReportReason => (REPORT_REASONS as readonly string[]).includes(r);

/**
 * POST block {peer} / unblock {handle} / report {peer, reason, messages?}，GET blocks。messages 是想附带的消息编号（C-521），
 * 不是数组时当没传，数组里不是编号的忽略。只认正式账号（游客和没登录回 401）。
 * 拒绝时回 HTTP 错误码和 {ok: false, code}：NOT_IN_ROOM 404（对方不在同一房间）、NOT_BLOCKED 404、REPORT_LIMIT 429、SCHEMA 400。
 */
export function registerParcelSafety(app: FastifyInstance, safety: ParcelSafety, account: (req: FastifyRequest) => Promise<PlayerRow | null>): void {
  const body = (b: unknown) => (b && typeof b === 'object' && !Array.isArray(b) ? b : {}) as Record<string, unknown>;
  const peerOf = (v: unknown): number | null => Number.isSafeInteger(v) && Number(v) >= 0 && Number(v) <= 0xffff ? Number(v) : null;
  const answer = (reply: { code(n: number): { send(b: object): unknown } }, r: unknown) =>
    isRefusal(r) ? reply.code(r.status).send({ ok: false, code: r.code }) : reply.code(200).send(r as object);
  const limit = { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } };
  app.post(SAFETY_PATHS.block, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const peer = peerOf(body(req.body).peer);
    if (peer === null) return answer(reply, refuse('SCHEMA', 400));
    return answer(reply, await safety.block(p.id, peer));
  });
  app.post(SAFETY_PATHS.unblock, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const handle = body(req.body).handle;
    if (typeof handle !== 'string' || !/^[0-9a-f]{16}$/.test(handle)) return answer(reply, refuse('SCHEMA', 400));
    return answer(reply, await safety.unblock(p.id, handle));
  });
  app.get(SAFETY_PATHS.blocks, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    return { ok: true, blocked: await safety.list(p.id) };
  });
  app.post(SAFETY_PATHS.report, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const b = body(req.body), peer = peerOf(b.peer);
    if (peer === null || typeof b.reason !== 'string') return answer(reply, refuse('SCHEMA', 400));
    const messages = Array.isArray(b.messages) ? b.messages.slice(0, MAX_MESSAGE_IDS).filter((m): m is number => Number.isSafeInteger(m) && m > 0) : [];
    return answer(reply, await safety.report(p.id, peer, b.reason, messages));
  });
}
