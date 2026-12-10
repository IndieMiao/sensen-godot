/**
 * 第一次聊天前同意使用条款（C-526；方案 docs/plans/C-514.md 第 4.4 节，C-513 第一批）。
 *
 * Play 的用户生成内容政策要求玩家发内容前先同意使用条款。客户端第一次打开好友面板、私聊或频道输入框时弹一张卡，
 * 玩家勾选 `I agree to the Terms of Service` 后调 `POST /v1/parcels/chat/terms {version}`，服务端记下时间和条款版本。
 * - 存在服务端、按玩家记（parcel_chat_terms），换设备、重装不用再同意；删号随 players 级联删除（内存实现由 forget 删）。
 * - 条款版本和链接地址可配（CHAT_TERMS_VERSION、CHAT_TERMS_URL；正文和地址由合规卡 C-527 定）。版本升上去以后，
 *   同意过旧版本的人算没同意，客户端再问一次；每个版本各记一行，旧版本的记录留着（谁在什么时候同意了哪一版）。
 * - 发消息的路径（私聊 C-523、房间频道 C-529）发之前先调 `ChatTerms.check`：没同意当前版本回 403 TERMS_REQUIRED，
 *   消息不发、不存。客户端也会先拦，但以服务端为准。
 * - 只认正式账号（游客和没登录回 401），和聊天本身一样。
 */
import type { FastifyInstance, FastifyRequest } from 'fastify';
import type pg from 'pg';
import type { PlayerRow } from '../http/store.js';

export const CHAT_TERMS_PATH = '/v1/parcels/chat/terms';
/** 没同意当前版本时，发消息的路径回的 code（HTTP 403；WebSocket 上同样的 code）。 */
export const TERMS_REQUIRED = 'TERMS_REQUIRED';
/** 客户端同意的不是当前版本（看卡的时候服务端升了版本）：回 409，带上当前版本，客户端重新弹卡。 */
export const TERMS_OUTDATED = 'TERMS_OUTDATED';
/** 版本号上限（环境变量的校验）。 */
export const MAX_TERMS_VERSION = 9999;

export interface ChatTermsConfig {
  /** 当前条款版本，正整数；升上去以后所有人要再同意一次。 */
  version: number;
  /** 条款页面地址（https）；空串表示还没有页面，客户端只显示文字、不带链接。 */
  url: string;
}
export const DEFAULT_CHAT_TERMS: ChatTermsConfig = { version: 1, url: '' };
/**
 * 第一个写了组队语音的条款版本（SEN-C-559，docs/legal/dynamic-farm-terms.md 第 2 版）。条款跟语音一起上线：
 * 开着语音（DF_VOICE=1）时不设 CHAT_TERMS_VERSION 就是这一版，设了也不能更低；语音关着时仍是第 1 版，不让玩家在语音上线前重新同意。
 */
export const VOICE_CHAT_TERMS_VERSION = 2;

export interface Agreement { version: number; agreed_at: number }

export interface ChatTermsStore {
  /** 这个人同意过的最高版本；没同意过为 null。 */
  latest(player: string): Promise<Agreement | null>;
  /** 记一条同意；同一版本已有就不变，返回存着的那条（agreed_at 是第一次同意的时间）。 */
  agree(player: string, version: number, now: number): Promise<Agreement>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

export class MemoryChatTermsStore implements ChatTermsStore {
  /** 玩家 → 版本 → 同意时间。 */
  readonly rows = new Map<string, Map<number, number>>();
  async latest(player: string) {
    const mine = this.rows.get(player);
    if (!mine?.size) return null;
    const version = Math.max(...mine.keys());
    return { version, agreed_at: mine.get(version)! };
  }
  async agree(player: string, version: number, now: number) {
    const mine = this.rows.get(player) ?? new Map<number, number>();
    if (!mine.has(version)) mine.set(version, now);
    this.rows.set(player, mine);
    return { version, agreed_at: mine.get(version)! };
  }
  async forgetPlayer(player: string) { this.rows.delete(player); }
}

/** 表结构见 db/schema.sql 的 parcel_chat_terms（外键随 players 级联删除）。 */
export class PgChatTermsStore implements ChatTermsStore {
  constructor(private pool: pg.Pool) {}
  async latest(player: string) {
    const r = await this.pool.query('SELECT version, agreed_at FROM parcel_chat_terms WHERE player_id = $1 ORDER BY version DESC LIMIT 1', [player]);
    return r.rows[0] ? { version: Number(r.rows[0].version), agreed_at: Number(r.rows[0].agreed_at) } : null;
  }
  async agree(player: string, version: number, now: number) {
    await this.pool.query('INSERT INTO parcel_chat_terms (player_id, version, agreed_at) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING',
      [player, version, now]);
    const r = await this.pool.query('SELECT agreed_at FROM parcel_chat_terms WHERE player_id = $1 AND version = $2', [player, version]);
    return { version, agreed_at: Number(r.rows[0].agreed_at) };
  }
}

export interface Refusal { status: number; code: string; version?: number }
export interface TermsStatus { ok: true; version: number; url: string; agreed: boolean; agreed_version: number | null; agreed_at: number | null }

/**
 * 条款同意：接口用 status / agree，发消息的路径用 check。
 * check 只缓存“已同意”（同意只会往上加，删号时 forget）；没同意的每次都读库，别的进程（只跑 HTTP 的副本）
 * 记下的同意下一次就能看到。
 */
export class ChatTerms {
  /** 玩家 → 已知同意过的最高版本（只放已同意当前版本的人）。 */
  private agreed = new Map<string, number>();

  constructor(readonly store: ChatTermsStore, readonly config: ChatTermsConfig = DEFAULT_CHAT_TERMS, private now: () => number = Date.now) {}

  async status(player: string): Promise<TermsStatus> {
    const latest = await this.store.latest(player);
    const agreed = !!latest && latest.version >= this.config.version;
    if (agreed) this.agreed.set(player, latest!.version);
    return { ok: true, version: this.config.version, url: this.config.url, agreed,
      agreed_version: latest?.version ?? null, agreed_at: latest?.agreed_at ?? null };
  }

  /** 同意 version（客户端卡上显示的版本）；不是当前版本回 409 TERMS_OUTDATED 和当前版本。 */
  async agree(player: string, version: number): Promise<Refusal | { ok: true; version: number; agreed_at: number }> {
    if (version !== this.config.version) return { status: 409, code: TERMS_OUTDATED, version: this.config.version };
    const row = await this.store.agree(player, version, this.now());
    this.agreed.set(player, Math.max(this.agreed.get(player) ?? 0, version));
    return { ok: true, version: row.version, agreed_at: row.agreed_at };
  }

  /** 发消息前：同意过当前版本为 null（放行），否则 403 TERMS_REQUIRED（带当前版本，客户端据此弹卡）。 */
  async check(player: string): Promise<Refusal | null> {
    if ((this.agreed.get(player) ?? 0) >= this.config.version) return null;
    const latest = await this.store.latest(player);
    if (latest && latest.version >= this.config.version) { this.agreed.set(player, latest.version); return null; }
    return { status: 403, code: TERMS_REQUIRED, version: this.config.version };
  }

  /** 删号：缓存去掉（存库的由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    this.agreed.delete(player);
    await this.store.forgetPlayer?.(player);
  }
}

/**
 * CHAT_TERMS_VERSION：1–9999 的整数，不设为 1；开着语音（voice）时不设为 VOICE_CHAT_TERMS_VERSION，设了不能比它低。
 * CHAT_TERMS_URL：不设为空（还没有条款页面），设了必须是 https 地址。有一项不对返回 null，进程拒绝启动。
 */
export function chatTermsFromEnv(env: Record<string, string | undefined>, voice = false): ChatTermsConfig | null {
  const rawVersion = env.CHAT_TERMS_VERSION ?? '';
  const least = voice ? VOICE_CHAT_TERMS_VERSION : DEFAULT_CHAT_TERMS.version;
  const version = rawVersion === '' ? least : /^\d{1,4}$/.test(rawVersion) ? Number(rawVersion) : NaN;
  if (!Number.isInteger(version) || version < least || version > MAX_TERMS_VERSION) return null;
  const url = (env.CHAT_TERMS_URL ?? '').trim();
  if (url !== '' && !isHttpsUrl(url)) return null;
  return { version, url };
}

function isHttpsUrl(s: string): boolean {
  if (s.length > 512) return false;
  try { const u = new URL(s); return u.protocol === 'https:' && u.hostname !== ''; } catch { return false; }
}

/**
 * GET 当前版本、地址和这个人同意过没有；POST {version} 记一条同意。只认正式账号。
 * 拒绝时回 HTTP 错误码和 {ok: false, code}：UNAUTHENTICATED 401、SCHEMA 400、TERMS_OUTDATED 409（带 version）。
 */
export function registerChatTerms(app: FastifyInstance, terms: ChatTerms, account: (req: FastifyRequest) => Promise<PlayerRow | null>): void {
  const limit = { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } };
  app.get(CHAT_TERMS_PATH, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    return reply.send(await terms.status(p.id));
  });
  app.post(CHAT_TERMS_PATH, limit, async (req, reply) => {
    const p = await account(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    const b = req.body as { version?: unknown } | null | undefined;
    const version = b && typeof b === 'object' ? b.version : undefined;
    if (!Number.isSafeInteger(version) || Number(version) < 1 || Number(version) > MAX_TERMS_VERSION) return reply.code(400).send({ ok: false, code: 'SCHEMA' });
    const out = await terms.agree(p.id, Number(version));
    if ('status' in out) return reply.code(out.status).send({ ok: false, code: out.code, version: out.version });
    return reply.send(out);
  });
}
