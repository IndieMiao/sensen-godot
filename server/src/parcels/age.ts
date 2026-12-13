/**
 * 年龄页的答案存在服务端，聊天在服务端也查年龄（SEN-C-720；年龄页 SEN-C-531，服务端记年龄 SEN-Q-871 第 6 点，
 * 报告 docs/plans/C-717.md 第七节第 4 条）。
 *
 * - 存：`POST /v1/parcels/age {ok}` 记下年龄页的答案（true 过了、false 没过），`GET /v1/parcels/age` 读回来
 *   `{ok: true, age_ok: true | false | null}`（null 为没答过）。和语音开不开无关：语音关着时 `/v1/parcels/voice/*` 回 503，
 *   之前年龄答案只能经 `POST /v1/parcels/voice/age` 存，语音关着时服务端就不知道聊天账号的年龄。
 *   旧的 `/v1/parcels/voice/age` 照旧收（语音开着时），两边写同一张表 parcel_age_answers。
 * - 答过“没过”的改不成“过”（和语音那边同一条规则，AgeStore.set）；只存是或否，不存出生年份。删号随 players 级联删除。
 * - 查：私聊（social.ts 的 dm）和房间频道发言（online.ts 的 say）发之前先调 `check`：没有记录或没过回 403 AGE_GATE，
 *   消息不发、不存，也不算进限流。查在条款（C-526）之前。开关 PARCEL_CHAT_AGE_GATE（不设或 1 为开，0 为关），
 *   关着时 check 一律放行（存照样存）；年龄门本身的规则（满 14 岁，客户端 P0AgeCard.ok_for）不变。
 * - 收也查（SEN-C-782）：进开着频道的房间时查，没有记录或没过的这次进房不给频道（joined 回 chat: false，同层的发言不推给他）；
 *   私聊发给没有记录或没过的账号不存不推，发件人收到 AGE_GATE 和 recipient: true。同一个开关。
 * - check 不缓存：答案能从“过”改成“没过”（只跑 HTTP 的副本也能写），每条消息查一次库（主键）。
 * - 只认正式账号（游客和没登录回 401），和聊天本身一样。
 */
import type { FastifyInstance, FastifyRequest } from 'fastify';
import type pg from 'pg';
import type { PlayerRow } from '../http/store.js';

export const AGE_PATH = '/v1/parcels/age';
/** 没有年龄记录或没过时，发消息的路径回的 code（HTTP 403；WebSocket 上同样的 code，语音那边也是这个）。 */
export const AGE_GATE = 'AGE_GATE';

export interface AgeStore {
  /** 这个人答过的年龄页（true 过了、false 没过）；没答过为 null。 */
  get(player: string): Promise<boolean | null>;
  /** 记下答案；答过“没过”的不能改成“过”。返回存着的答案。 */
  set(player: string, ok: boolean, now: number): Promise<boolean>;
  /** 删号（内存实现用；PostgreSQL 随 players 级联）。 */
  forgetPlayer?(player: string): Promise<void>;
}

export class MemoryAgeStore implements AgeStore {
  readonly rows = new Map<string, { age_ok: boolean; answered_at: number }>();
  async get(player: string) { return this.rows.get(player)?.age_ok ?? null; }
  async set(player: string, ok: boolean, now: number) {
    const had = this.rows.get(player);
    if (had && !had.age_ok) return false;
    if (!had || had.age_ok !== ok) this.rows.set(player, { age_ok: ok, answered_at: now });
    return ok;
  }
  async forgetPlayer(player: string) { this.rows.delete(player); }
}

/** 表结构见 db/schema.sql 的 parcel_age_answers（随 players 级联删除）。 */
export class PgAgeStore implements AgeStore {
  constructor(private pool: pg.Pool) {}
  async get(player: string) {
    const r = await this.pool.query('SELECT age_ok FROM parcel_age_answers WHERE player_id = $1', [player]);
    return r.rows[0] ? Boolean(r.rows[0].age_ok) : null;
  }
  async set(player: string, ok: boolean, now: number) {
    // 已有“没过”时不改（WHERE 不成立，不返回行），再读一次存着的
    const r = await this.pool.query(
      `INSERT INTO parcel_age_answers (player_id, age_ok, answered_at) VALUES ($1, $2, $3)
       ON CONFLICT (player_id) DO UPDATE SET age_ok = EXCLUDED.age_ok, answered_at = EXCLUDED.answered_at
       WHERE parcel_age_answers.age_ok AND parcel_age_answers.age_ok <> EXCLUDED.age_ok
       RETURNING age_ok`, [player, ok, now]);
    if (r.rows[0]) return Boolean(r.rows[0].age_ok);
    return (await this.get(player)) ?? ok;
  }
}

export interface AgeRefusal { status: number; code: string }

/** 年龄答案：接口用 status / answer，发消息的路径用 check。 */
export class ParcelAges {
  /**
   * 答案存下以后（新接口和语音的旧接口都走这里）：语音开着时，存着的是“没过”就离队、收回语音证（app.ts 接上 VoiceTeams）。
   * 出错只记日志，不影响回包。
   */
  answered?: (player: string, stored: boolean) => Promise<void>;

  /** chatGate：聊天查不查年龄（PARCEL_CHAT_AGE_GATE，默认开）。 */
  constructor(readonly store: AgeStore, readonly chatGate = true, private now: () => number = Date.now,
    private log?: (line: string) => void) {}

  async status(player: string): Promise<{ ok: true; age_ok: boolean | null }> {
    return { ok: true, age_ok: await this.store.get(player) };
  }

  /** 记下年龄页的答案，回存着的（答过“没过”的改不成“过”）。 */
  async answer(player: string, ok: boolean): Promise<{ ok: true; age_ok: boolean }> {
    const stored = await this.store.set(player, ok, this.now());
    await this.answered?.(player, stored).catch(e => this.log?.(`age answer hook failed: ${(e as Error).message}`));
    return { ok: true, age_ok: stored };
  }

  /** 发消息前：过了为 null（放行），没有记录或没过回 403 AGE_GATE。开关关着时一律放行。 */
  async check(player: string): Promise<AgeRefusal | null> {
    if (!this.chatGate) return null;
    return (await this.store.get(player)) === true ? null : { status: 403, code: AGE_GATE };
  }

  /** 删号（存库的由 PostgreSQL 级联删，内存的由 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    await this.store.forgetPlayer?.(player);
  }
}

/** PARCEL_CHAT_AGE_GATE：不设、空或 1 为开，0 为关；别的值返回 null，进程拒绝启动。 */
export function chatAgeGateFromEnv(env: Record<string, string | undefined>): boolean | null {
  const raw = (env.PARCEL_CHAT_AGE_GATE ?? '').trim();
  if (raw === '' || raw === '1') return true;
  if (raw === '0') return false;
  return null;
}

/**
 * GET 这个人存着的年龄答案；POST {ok} 记下年龄页的答案。只认正式账号。
 * 拒绝时回 HTTP 错误码和 {ok: false, code}：UNAUTHENTICATED 401、SCHEMA 400。
 */
export function registerParcelAges(app: FastifyInstance, ages: ParcelAges, account: (req: FastifyRequest) => Promise<PlayerRow | null>): void {
  const limit = { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } };
  app.get(AGE_PATH, limit, async (req, reply) => {
    reply.header('cache-control', 'no-store');
    const p = await account(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    return reply.send(await ages.status(p.id));
  });
  app.post(AGE_PATH, limit, async (req, reply) => {
    reply.header('cache-control', 'no-store');
    const p = await account(req);
    if (!p) return reply.code(401).send({ ok: false, code: 'UNAUTHENTICATED' });
    const b = req.body as { ok?: unknown } | null | undefined;
    if (!b || typeof b !== 'object' || typeof b.ok !== 'boolean') return reply.code(400).send({ ok: false, code: 'SCHEMA' });
    return reply.send(await ages.answer(p.id, b.ok));
  });
}
