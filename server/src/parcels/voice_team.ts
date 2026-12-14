/**
 * 动态农场的好友组队语音（SEN-C-541；方案 docs/plans/C-534.md 第二节，需求 SEN-C-520，规则照 LOCK-30）。
 *
 * 队伍：一个队长加队员，最多 teamMax 人（默认 8，LOCK-30）。只为语音存在，**只放在本进程内存里，不存库**；进程重启后队伍没了，
 * 语音本来也会断。和社交连接（SEN-C-523）在同一个进程里，推送都经它的 notifier。
 * - 邀请：队长（还没有队时，任何人邀请第一个好友就自动建队、自己当队长）邀请**自己的好友**（Q-871 第 4 点推荐：队员之间不要求互为
 *   好友）。对方要在线（社交连接连着）；队没满；双方都过了年龄门、同意过聊天条款（C-526）、没被禁语音。对方收到
 *   `{t:'team_invite', team, from, name, members, expires}`，invite_ttl_ms（60 秒）内有效。对方和队里任何人之间有屏蔽时，
 *   邀请照样回成功，但对方收不到（看不出谁屏蔽了谁）。限流：每人每分钟 invites_per_minute 次，同一个人 same_invitee_ms 内一次。
 * - 接受：邀请还有效、发邀请的人还在队里而且还是好友、队没满、自己的检查再做一遍；已经在别的队里时要带 switch（客户端先问一句），
 *   服务端先让他退出原来的队。拒绝和过期不告诉邀请人。
 * - 退出、移出（队长）、转让队长（队长）：队长走了由进队最早的人接任；只剩 1 个人时队伍解散（刚建、还有邀请没答的队除外）。
 *   队伍变了全队收到 `{t:'team', id, leader, members, max}`（members 每人 {handle, name, avatar}：avatar 是账号头像图的
 *   sha256，没有为 null；图本身按句柄另取，只给同队的人和收到这支队邀请的人，SEN-C-824）；离开的人收到 `{t:'team', id: null, reason}`
 *   （left 自己退出、removed 被移出、away 后台超时、ended 队伍解散或因屏蔽离队）。
 * - 后台：社交连接断开后位置保留 away_grace_ms（3 分钟），回来时还在队里；超时自动离队。回前台不自动重连语音、不开麦（客户端）。
 * - 登出、改密、删号：立刻离队，收回语音证。
 * - 屏蔽（房间里的，或队里按句柄屏蔽队员）：两人同队时，屏蔽的人是队长就把对方移出，不是就自己退出（玩法方案 §12.1.6）；
 *   被屏蔽的人只看到 ended，看不出被屏蔽。
 * - 举报：按句柄举报队友，理由 offensive_voice 等（不录音，没有原文；Offensive chat 照收，不计入自动禁语音）。place 写 `df-voice:<队伍编号>`，layer 写对方这次在队里
 *   待了多少秒。多人举报自动禁语音（Q-871 第 5 点推荐：24 小时内 3 个不同的人以 offensive_voice 或 harassment 举报，禁 24 小时），
 *   见 safety.ts。
 *
 * 语音证：改造后的 PartyVoice（realtime/voice.ts），队伍来源换成这里（partyOf），LiveKit 身份是单向句柄（publicPlayer），显示名是
 * 昵称。成员一变就换房间代际，离队、被移出的人手里的旧 token 进不了新房间。禁语音的队员只拿得到收听的证（canSpeak 为 false，
 * 证里 canPublish 为 false，回包 can_speak: false，SEN-C-638）：禁语音开始或到期后，下一次心跳（5 秒内）旧证作废、房间换代际，
 * 他重新拿证。没拿着语音证的人（不在队里、退了队）没有心跳：每 ban_watch_ms（30 秒）查一次连着社交连接的人的禁语音，变了
 * （运维 ban / unban、到期）就推 voice_changed，客户端重读 status，好友页的邀请图标不用重进就回来（SEN-C-763）。
 * 禁语音表 parcel_voice_bans（运维命令 ops.sh voice）、年龄答案 parcel_age_answers 随 players 级联删除。
 * 对外只用单向句柄（handle）和队伍编号，不暴露账号编号。
 */
import { randomBytes } from 'node:crypto';
import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { tokenHash } from '../http/auth.js';
import type { AgeStore } from './age.js';
import type { PlayerRow, Store } from '../http/store.js';
import { publicPlayer } from '../p0/online/hub.js';
import { PartyVoice, voiceConfig, type VoiceConfig, type VoiceMedia, type VoiceParties } from '../realtime/voice.js';
import { MUTE_WATCH_MS, MuteWatch, type AutoMuteConfig, type ChatMuteStore } from './chat_safety.js';
import type { ParcelFriends } from './friends.js';
import { DAY_MS, type ParcelSafety, type ReportReason } from './safety.js';
import type { SocialNotifier } from './social.js';

export const VOICE_PATHS = {
  /** GET：自己的队伍、收到的邀请、年龄答案、禁语音到什么时候。 */
  team: '/v1/parcels/voice/team',
  /** POST {handle}：邀请一个好友（没有队时自动建队）。 */
  invite: '/v1/parcels/voice/team/invite',
  /** POST {team, switch?}：接受邀请。 */
  accept: '/v1/parcels/voice/team/accept',
  /** POST {team}：拒绝邀请（不告诉邀请人）。 */
  decline: '/v1/parcels/voice/team/decline',
  /** POST：退出。 */
  leave: '/v1/parcels/voice/team/leave',
  /** POST {handle}：队长移出一个队员。 */
  kick: '/v1/parcels/voice/team/kick',
  /** POST {handle}：队长转让给一个队员。 */
  leader: '/v1/parcels/voice/team/leader',
  /** POST {handle}：屏蔽一个队员（会拆队）。 */
  block: '/v1/parcels/voice/team/block',
  /** POST {handle, reason}：举报一个队员。 */
  report: '/v1/parcels/voice/team/report',
  /** POST {ok}：年龄页的答案（满 14 岁过了 / 没过）。 */
  age: '/v1/parcels/voice/age',
  /** GET /:handle：一个队友（或收到的邀请里那支队的人）的头像图 {handle, png_base64, sha256}（SEN-C-824）。 */
  avatar: '/v1/parcels/voice/team/avatar/:handle',
  /** POST {request_id} / {lease_id}：语音证（格式同 Journey 的 /v1/online/voice/*）。 */
  join: '/v1/parcels/voice/join',
  heartbeat: '/v1/parcels/voice/heartbeat',
  voiceLeave: '/v1/parcels/voice/leave',
};

/** 默认值（方案 SEN-C-534 第五节末，作者给的可配默认值）。 */
export const VOICE_TEAM_DEFAULTS = {
  /** 每队最多几人（LOCK-30）。 */
  team_max: 8,
  /** 邀请多久有效。 */
  invite_ttl_ms: 60_000,
  /** 每人每分钟最多邀请几次。 */
  invites_per_minute: 10,
  /** 同一个人这么久里只邀请一次。 */
  same_invitee_ms: 60_000,
  /** 社交连接断开后队里的位置保留多久。 */
  away_grace_ms: 3 * 60_000,
  /** 多久清一次过期的邀请、后台超时的人。 */
  sweep_ms: 5000,
  /** 多久查一次连着社交连接、没拿着语音证的人的禁语音（运维命令直接写库，SEN-C-763）。 */
  ban_watch_ms: MUTE_WATCH_MS,
  /** 自动禁语音（Q-871 第 5 点推荐，照 SEN-Q-835 D3）。 */
  auto_ban: { reporters: 3, window_ms: DAY_MS, duration_ms: DAY_MS, reasons: ['offensive_voice', 'harassment'] } satisfies AutoMuteConfig as AutoMuteConfig,
};
/**
 * 队员能用的举报理由。举报抽屉的 `Offensive chat`（offensive_message）在队里也收、照原理由记（不附原文），但不计入自动禁语音：
 * 所有者 SEN-Q-871 批的是以“不当语音”（offensive_voice）或“骚扰”举报才计（SEN-C-638 合并边界确认）。
 */
const TEAM_REPORT_REASONS: readonly ReportReason[] = ['offensive_voice', 'offensive_message', 'harassment', 'offensive_name', 'cheating', 'other'];

export interface DfVoiceConfig {
  voice: VoiceConfig;
  /** 年龄门：开着时没答“过”的拿不到语音证、不能邀请或进队（Q-871 第 6 点推荐，服务端记一份）。 */
  ageGate: boolean;
  /** 自动禁语音要几个不同的举报人；0 为不自动禁语音。 */
  autoBanReporters: number;
}

/**
 * 动态农场语音自己的配置（和 Journey 的 LIVEKIT_* 分开，SEN-C-536 / SEN-C-556）：
 * DF_VOICE（不设、空、0 或 off 为关，1 或 on 为开）；开着时要 DF_LIVEKIT_URL、DF_LIVEKIT_API_KEY、DF_LIVEKIT_API_SECRET、
 * DF_VOICE_NAMESPACE，DF_LIVEKIT_ADMIN_URL 选填（正式服内网 http://，测试服 https://，SEN-C-558；不填按 DF_LIVEKIT_URL 换成 http(s)）；
 * DF_VOICE_TEAM_MAX（每队人数，2–8，默认 8）、DF_VOICE_MAX_TOTAL（全局语音席位，默认 32）、DF_VOICE_AGE_GATE（默认 1，0 关）、
 * DF_VOICE_AUTO_BAN_REPORTERS（默认 3，0–100，0 为不自动禁语音）。
 * 关着返回 null；有一项不对返回说明，进程拒绝启动。
 */
export function dfVoiceFromEnv(env: Record<string, string | undefined>): DfVoiceConfig | null | string {
  const sw = (env.DF_VOICE ?? '').trim();
  if (['', '0', 'off'].includes(sw)) return null;
  if (!['1', 'on'].includes(sw)) return 'DF_VOICE 只能是 1/on 或 0/off（不设为关）';
  if (!env.DF_LIVEKIT_URL || !env.DF_LIVEKIT_API_KEY || !env.DF_LIVEKIT_API_SECRET || !env.DF_VOICE_NAMESPACE)
    return 'DF_VOICE 开着时 DF_LIVEKIT_URL、DF_LIVEKIT_API_KEY、DF_LIVEKIT_API_SECRET、DF_VOICE_NAMESPACE 都要填';
  let voice: VoiceConfig | undefined;
  try {
    voice = voiceConfig({ LIVEKIT_URL: env.DF_LIVEKIT_URL, LIVEKIT_API_KEY: env.DF_LIVEKIT_API_KEY, LIVEKIT_API_SECRET: env.DF_LIVEKIT_API_SECRET,
      LIVEKIT_ADMIN_URL: env.DF_LIVEKIT_ADMIN_URL || undefined, LIVEKIT_MODE: 'self-hosted', VOICE_NAMESPACE: env.DF_VOICE_NAMESPACE,
      VOICE_MAX_PARTICIPANTS: env.DF_VOICE_TEAM_MAX || String(VOICE_TEAM_DEFAULTS.team_max),
      VOICE_MAX_TOTAL_PARTICIPANTS: env.DF_VOICE_MAX_TOTAL || '32' });
  } catch (error) {
    return `动态农场语音配置不对（DF_LIVEKIT_* / DF_VOICE_*）：${(error as Error).message}`;
  }
  if (!voice) return 'DF_LIVEKIT_* 不完整';
  const gate = (env.DF_VOICE_AGE_GATE ?? '').trim();
  if (!['', '0', '1'].includes(gate)) return 'DF_VOICE_AGE_GATE 只能是 0 或 1（不设为 1）';
  const rawBan = (env.DF_VOICE_AUTO_BAN_REPORTERS ?? '').trim();
  const ban = rawBan === '' ? VOICE_TEAM_DEFAULTS.auto_ban.reporters : /^\d{1,3}$/.test(rawBan) && Number(rawBan) <= 100 ? Number(rawBan) : null;
  if (ban === null) return 'DF_VOICE_AUTO_BAN_REPORTERS 只能是 0–100 的整数（不设为 3，0 = 不自动禁语音）';
  return { voice, ageGate: gate !== '0', autoBanReporters: ban };
}

// ———— 年龄答案 ————
// 存储挪到 age.ts（SEN-C-720：语音关着时也存，聊天也查）；这里照旧导出，语音用同一个存储。
export { MemoryAgeStore, PgAgeStore, type AgeStore } from './age.js';

// ———— 队伍 ————

export interface Refusal { status: number; code: string; until?: number; version?: number; retry_after?: number }
const refuse = (code: string, status: number, more: Partial<Refusal> = {}): Refusal => ({ code, status, ...more });
export const isRefusal = (r: unknown): r is Refusal => !!r && typeof r === 'object' && 'status' in r && 'code' in r;

interface Team { id: string; leader: string; members: Map<string, number> /* 玩家 → 进队时间（Map 按进队先后） */ }
interface Invite { team: string; from: string; to: string; expires: number }
/** 队伍里的一个人：句柄、昵称、账号头像图的 sha256（SEN-C-824；游客或没有头像为 null）。 */
export interface TeamMemberView { handle: string; name: string | null; avatar: string | null }

export interface VoiceTeamDeps {
  friends: ParcelFriends;
  safety: ParcelSafety;
  /** 社交连接：在不在线、推送；players 为连着的人（有它才查没拿语音证的人的禁语音，SEN-C-763）。 */
  social: { online(player: string): boolean; notifier: SocialNotifier; players?(): Iterable<string> };
  bans: ChatMuteStore;
  ages: AgeStore;
  /** 聊天条款（C-526）：没同意当前版本的不能用语音。 */
  terms?: { check(player: string): Promise<{ code: string; version?: number } | null> };
  store: Store;
  config: DfVoiceConfig;
  now: () => number;
  /** 测试用：替代 LiveKit 管理接口。 */
  media?: VoiceMedia;
  /** 测试用：改 VOICE_TEAM_DEFAULTS 里的时间和次数。 */
  limits?: Partial<Pick<typeof VOICE_TEAM_DEFAULTS, 'invite_ttl_ms' | 'invites_per_minute' | 'same_invitee_ms' | 'away_grace_ms' | 'sweep_ms' | 'ban_watch_ms'>>;
  log?: (line: string) => void;
}

export class VoiceTeams {
  private teams = new Map<string, Team>();
  private teamOf = new Map<string, string>();
  /** `${team}>${被邀请的人}` → 邀请。 */
  private invites = new Map<string, Invite>();
  /** 邀请人 → 最近一分钟邀请的时间；`${邀请人}>${被邀请的人}` → 上次邀请的时间。 */
  private sent = new Map<string, number[]>();
  private lastInvite = new Map<string, number>();
  /** 社交连接断开的人 → 到这个时间还没回来就离队。 */
  private away = new Map<string, number>();
  private pending: Promise<unknown> = Promise.resolve();
  private timer?: ReturnType<typeof setInterval>;
  /** 没拿着语音证的人中途被禁语音、解除时推 voice_changed（SEN-C-763）；start() 时建。 */
  private banWatch?: MuteWatch;
  /** 启动时清掉上一个进程留下的本命名空间语音房间（队伍编号每次进程都是新的，PartyVoice 按队伍找不到它们）。 */
  private ready: Promise<void> = Promise.resolve();
  readonly voice: PartyVoice;
  readonly limits: Required<NonNullable<VoiceTeamDeps['limits']>>;
  readonly teamMax: number;

  constructor(readonly deps: VoiceTeamDeps) {
    this.limits = { invite_ttl_ms: VOICE_TEAM_DEFAULTS.invite_ttl_ms, invites_per_minute: VOICE_TEAM_DEFAULTS.invites_per_minute,
      same_invitee_ms: VOICE_TEAM_DEFAULTS.same_invitee_ms, away_grace_ms: VOICE_TEAM_DEFAULTS.away_grace_ms,
      sweep_ms: VOICE_TEAM_DEFAULTS.sweep_ms, ban_watch_ms: VOICE_TEAM_DEFAULTS.ban_watch_ms, ...deps.limits };
    this.teamMax = deps.config.voice.maxParticipants;
    const parties: VoiceParties = {
      partyOf: async player => {
        const team = this.teamFor(player);
        return team ? { id: team.id, members: [...team.members.keys()] } : null;
      },
      // 被禁语音的队员只发收听的证（设计稿 SEN-C-540 第 2 版图 5“能听不能说”，SEN-C-638）
      canSpeak: async player => !await deps.bans.active(player, deps.now()),
      authorized: async (player, hash) => (await deps.store.playerByToken(hash, deps.now()))?.id === player,
      identity: async player => ({ identity: publicPlayer(player), name: (await deps.safety.store.names([player])).get(player) ?? '' }),
      publicId: publicPlayer,
    };
    this.voice = new PartyVoice(deps.config.voice, deps.store, deps.now,
      players => { for (const p of players) deps.social.notifier.tell(p, { t: 'voice_changed' }); }, deps.media, parties);
  }

  /**
   * 每 sweep_ms 清一次过期邀请、后台超时的人，并清理语音租约（PartyVoice.sweep）。
   * 每 ban_watch_ms 查一次连着的人的禁语音：拿着语音证的由心跳换证、推 voice_changed（在队里时照旧），这里只推没拿着的（SEN-C-763）。
   */
  start(): void {
    if (this.timer) return;
    this.ready = this.reclaim();
    this.timer = setInterval(() => { void this.sweep().catch(e => this.deps.log?.(`voice team sweep failed: ${(e as Error).message}`)); },
      this.limits.sweep_ms);
    this.timer.unref();
    const social = this.deps.social;
    if (social.players) this.banWatch = new MuteWatch(this.deps.bans, this.deps.now, () => social.players!(),
      player => { if (!this.voice.holds(player)) social.notifier.tell(player, { t: 'voice_changed' }); },
      line => this.deps.log?.(`voice team: ${line}`), this.limits.ban_watch_ms);
  }

  private async reclaim(): Promise<void> {
    const prefix = `${this.deps.config.voice.namespace}-`;
    try {
      for (const room of await this.voice.media.listRooms())
        if (room.name.startsWith(prefix)) await this.voice.media.deleteRoom(room.name).catch(() => {});
    } catch (e) { this.deps.log?.(`voice team: reclaiming earlier rooms failed: ${(e as Error).message}`); }
  }

  async close(): Promise<void> {
    if (this.timer) clearInterval(this.timer);
    this.timer = undefined;
    this.banWatch?.close();
    this.banWatch = undefined;
    await this.voice.close();
  }

  private serial<T>(fn: () => Promise<T>): Promise<T> {
    const result = this.pending.then(fn);
    this.pending = result.catch(() => {});
    return result;
  }

  private teamFor(player: string): Team | null {
    const id = this.teamOf.get(player);
    return id ? this.teams.get(id) ?? null : null;
  }

  /**
   * 这个人现在能不能用语音（邀请、进队、拿语音证都先过这一关）：禁语音、年龄门、聊天条款。
   * listen：拿语音证时不看禁语音（被禁语音的队员拿只收听的证，SEN-C-638）；邀请、进队仍回 VOICE_BANNED。
   */
  async eligible(player: string, listen = false): Promise<Refusal | null> {
    const ban = listen ? null : await this.deps.bans.active(player, this.deps.now());
    if (ban) return refuse('VOICE_BANNED', 403, { until: ban.muted_until });
    if (this.deps.config.ageGate && (await this.deps.ages.get(player)) !== true) return refuse('AGE_GATE', 403);
    const terms = await this.deps.terms?.check(player);
    if (terms) return refuse(terms.code, 403, terms.version !== undefined ? { version: terms.version } : {});
    return null;
  }

  private async names(ids: string[]): Promise<Map<string, string>> {
    return ids.length ? this.deps.safety.store.names(ids) : new Map();
  }

  private async teamView(team: Team): Promise<{ id: string; leader: string; members: TeamMemberView[]; max: number }> {
    const ids = [...team.members.keys()];
    const [names, avatars] = await Promise.all([this.names(ids), this.deps.store.playerAvatarShas(ids)]);
    return { id: team.id, leader: publicPlayer(team.leader),
      members: ids.map(p => ({ handle: publicPlayer(p), name: names.get(p) ?? null, avatar: avatars.get(p) ?? null })), max: this.teamMax };
  }

  /** 给全队（含刚变化的人）推当前队伍。 */
  private async pushTeam(team: Team): Promise<void> {
    const view = await this.teamView(team);
    for (const p of team.members.keys()) this.deps.social.notifier.tell(p, { t: 'team', ...view });
  }

  private liveInvites(team: string): Invite[] {
    const now = this.deps.now();
    return [...this.invites.values()].filter(i => i.team === team && i.expires > now);
  }

  /** 句柄 → 这个人的好友（查库）。 */
  private async friendBy(player: string, handle: string): Promise<string | null> {
    return (await this.deps.friends.store.friendIds(player)).find(f => publicPlayer(f) === handle) ?? null;
  }

  private memberBy(team: Team, handle: string): string | null {
    return [...team.members.keys()].find(p => publicPlayer(p) === handle) ?? null;
  }

  /** a 和这些人里的任何一个有屏蔽关系（任一方向）。 */
  private async blockedWithAny(a: string, others: Iterable<string>): Promise<boolean> {
    const hidden = new Set(await this.deps.safety.store.hiddenWith(a));
    for (const o of others) if (hidden.has(o)) return true;
    return false;
  }

  // ———— 动作 ————

  /** 自己的队伍和收到的邀请（客户端打开面板、社交连接重连后用）。 */
  async status(player: string): Promise<object> {
    const team = this.teamFor(player);
    const now = this.deps.now();
    const mine = [...this.invites.values()].filter(i => i.to === player && i.expires > now && this.teams.has(i.team));
    const ban = await this.deps.bans.active(player, now);
    this.banWatch?.noted(player, ban?.muted_until ?? 0);   // 客户端从这里知道了，查到一样的不再推
    return {
      ok: true, available: true, max: this.teamMax, team: team ? await this.teamView(team) : null,
      invites: await Promise.all(mine.map(i => this.inviteView(i))),
      age_ok: await this.deps.ages.get(player), age_gate: this.deps.config.ageGate,
      voice_banned_until: ban?.muted_until ?? null,
    };
  }

  private async inviteView(i: Invite): Promise<object> {
    const team = this.teams.get(i.team)!;
    const view = await this.teamView(team);
    const names = await this.names([i.from]);
    return { team: i.team, from: publicPlayer(i.from), name: names.get(i.from) ?? null, members: view.members, expires: i.expires };
  }

  /**
   * SEN-C-824：句柄对应的人的头像图。只给看得到这个人的：同一支队里的人，或收到这支队的邀请、还没过期的人（邀请卡上画着
   * 队里的人）；对谁都看不到的句柄、和自己有屏蔽的人回 NOT_FOUND，没有头像回 NO_AVATAR。自己的也可以取。
   */
  async avatar(player: string, handle: string): Promise<Refusal | object> {
    const now = this.deps.now();
    const teams = [this.teamFor(player), ...[...this.invites.values()].filter(i => i.to === player && i.expires > now)
      .map(i => this.teams.get(i.team) ?? null)];
    let target: string | null = null;
    for (const team of teams) if (team && !target) target = this.memberBy(team, handle);
    if (!target || (target !== player && await this.blockedWithAny(player, [target]))) return refuse('NOT_FOUND', 404);
    const picture = await this.deps.store.playerAvatar(target);
    if (!picture) return refuse('NO_AVATAR', 404);
    return { ok: true, handle, png_base64: picture.png.toString('base64'), sha256: picture.sha256 };
  }

  invite(player: string, handle: string): Promise<Refusal | object> {
    return this.serial(async () => {
      const target = await this.friendBy(player, handle);
      if (!target) return refuse('NOT_FOUND', 404);
      const mine = await this.eligible(player);
      if (mine) return mine;
      let team = this.teamFor(player);
      if (team && team.leader !== player) return refuse('NOT_LEADER', 403);
      if (team?.members.has(target)) return refuse('ALREADY_IN_TEAM', 409);
      if (team && team.members.size >= this.teamMax) return refuse('TEAM_FULL', 409);
      const now = this.deps.now();
      const recent = (this.sent.get(player) ?? []).filter(at => at > now - 60_000);
      const last = this.lastInvite.get(`${player}>${target}`);
      if (last !== undefined && last > now - this.limits.same_invitee_ms)
        return refuse('TOO_FAST', 429, { retry_after: Math.ceil((last + this.limits.same_invitee_ms - now) / 1000) });
      if (recent.length >= this.limits.invites_per_minute)
        return refuse('TOO_FAST', 429, { retry_after: Math.ceil((recent[0]! + 60_000 - now) / 1000) });
      if (!this.deps.social.online(target)) return refuse('NOT_ONLINE', 409);
      // 对方不能用语音（没过年龄门、没同意条款、被禁语音）：不告诉邀请人是哪一种
      if (await this.eligible(target)) return refuse('NOT_AVAILABLE', 409);
      recent.push(now);
      this.sent.set(player, recent);
      this.lastInvite.set(`${player}>${target}`, now);
      if (!team) {
        team = { id: randomBytes(8).toString('hex'), leader: player, members: new Map([[player, now]]) };
        this.teams.set(team.id, team);
        this.teamOf.set(player, team.id);
        this.awayIfOffline(player);
        await this.pushTeam(team);
      }
      const invite: Invite = { team: team.id, from: player, to: target, expires: now + this.limits.invite_ttl_ms };
      // 对方和队里的人有屏蔽：照样回成功，对方收不到
      if (!await this.blockedWithAny(target, team.members.keys())) {
        this.invites.set(`${team.id}>${target}`, invite);
        this.deps.social.notifier.tell(target, { t: 'team_invite', ...await this.inviteView(invite) });
      }
      return { ok: true, team: await this.teamView(team), expires: invite.expires };
    });
  }

  accept(player: string, teamId: string, switchTeam: boolean): Promise<Refusal | object> {
    return this.serial(async () => {
      const key = `${teamId}>${player}`, invite = this.invites.get(key), team = this.teams.get(teamId);
      if (!invite || invite.expires <= this.deps.now() || !team || !team.members.has(invite.from)) {
        this.invites.delete(key);
        return refuse('NOT_FOUND', 404);
      }
      if (team.members.has(player)) { this.invites.delete(key); return { ok: true, team: await this.teamView(team) }; }
      const mine = await this.eligible(player);
      if (mine) return mine;
      if (!(await this.deps.friends.store.friendIds(player)).includes(invite.from) || await this.blockedWithAny(player, team.members.keys())) {
        this.invites.delete(key);
        return refuse('NOT_FOUND', 404);
      }
      if (team.members.size >= this.teamMax) return refuse('TEAM_FULL', 409);
      const current = this.teamFor(player);
      if (current && !switchTeam) return refuse('IN_TEAM', 409);
      if (current) await this.remove(current, player, 'left');
      this.invites.delete(key);
      team.members.set(player, this.deps.now());
      this.teamOf.set(player, team.id);
      this.awayIfOffline(player);
      await this.pushTeam(team);
      await this.voiceChanged([...team.members.keys()]);
      return { ok: true, team: await this.teamView(team) };
    });
  }

  decline(player: string, teamId: string): Promise<Refusal | object> {
    return this.serial(async () => {
      if (!this.invites.delete(`${teamId}>${player}`)) return refuse('NOT_FOUND', 404);
      await this.dropIfAlone(teamId);
      return { ok: true };
    });
  }

  leave(player: string, reason: 'left' | 'away' | 'ended' = 'left'): Promise<Refusal | object> {
    return this.serial(async () => {
      const team = this.teamFor(player);
      if (!team) return refuse('NOT_IN_TEAM', 404);
      await this.remove(team, player, reason);
      return { ok: true };
    });
  }

  kick(player: string, handle: string): Promise<Refusal | object> {
    return this.serial(async () => {
      const team = this.teamFor(player);
      if (!team) return refuse('NOT_IN_TEAM', 404);
      if (team.leader !== player) return refuse('NOT_LEADER', 403);
      const target = this.memberBy(team, handle);
      if (!target || target === player) return refuse('NOT_FOUND', 404);
      await this.remove(team, target, 'removed');
      return { ok: true, team: this.teams.has(team.id) ? await this.teamView(team) : null };
    });
  }

  transfer(player: string, handle: string): Promise<Refusal | object> {
    return this.serial(async () => {
      const team = this.teamFor(player);
      if (!team) return refuse('NOT_IN_TEAM', 404);
      if (team.leader !== player) return refuse('NOT_LEADER', 403);
      const target = this.memberBy(team, handle);
      if (!target || target === player) return refuse('NOT_FOUND', 404);
      team.leader = target;
      // 只有队长能邀请：之前队长发出的邀请照样有效（发邀请的人还在队里）
      await this.pushTeam(team);
      return { ok: true, team: await this.teamView(team) };
    });
  }

  /** 在队里按句柄屏蔽一个队员：存屏蔽（会解除好友），再按屏蔽的规则拆队（blocked 钩子）。 */
  async block(player: string, handle: string): Promise<Refusal | object> {
    const team = this.teamFor(player);
    const target = team && this.memberBy(team, handle);
    if (!target || target === player) return refuse('NOT_FOUND', 404);
    await this.deps.safety.blockPlayer(player, target);
    return { ok: true };
  }

  /** 按句柄举报一个队员：不录音，place 写队伍编号，layer 写对方这次在队里待了多少秒。 */
  async report(player: string, handle: string, chosen: string): Promise<Refusal | object> {
    const reason = chosen as ReportReason;
    if (!TEAM_REPORT_REASONS.includes(reason) || !this.deps.safety.reasons.includes(reason)) return refuse('SCHEMA', 400);
    const team = this.teamFor(player);
    const target = team && this.memberBy(team, handle);
    if (!team || !target || target === player) return refuse('NOT_FOUND', 404);
    const seconds = Math.min(2 ** 31 - 1, Math.max(0, Math.floor((this.deps.now() - team.members.get(target)!) / 1000)));
    return this.deps.safety.record(player, target, reason, { place: `df-voice:${team.id}`, layer: seconds }, null);
  }

  /** 年龄页的答案：存下，回存着的（答过“没过”的改不成“过”）。改成没过时离队、收回语音证。 */
  async answerAge(player: string, ok: boolean): Promise<object> {
    const stored = await this.deps.ages.set(player, ok, this.deps.now());
    // SEN-C-785: the room hook runs even when leaving the team fails (that failure still answers as before)
    try { await this.ageAnswered(player, stored); }
    finally { await this.ageStored?.(player, stored).catch(e => this.deps.log?.(`age answer hook failed: ${(e as Error).message}`)); }
    return { ok: true, age_ok: stored };
  }

  /** SEN-C-782：经这条旧接口存下年龄答案以后（app.ts 接上房间：存着的是“没过”就马上收回频道，SEN-C-791 不再读库）。出错只记日志。 */
  ageStored?: (player: string, stored: boolean) => Promise<void>;

  /** 存着的年龄答案是“没过”（语音的旧接口，或 SEN-C-720 的 POST /v1/parcels/age）：年龄门开着时离队、收回语音证。 */
  async ageAnswered(player: string, stored: boolean): Promise<void> {
    if (!stored && this.deps.config.ageGate) await this.drop(player, 'ended');
  }

  // ———— 语音证 ————

  async join(player: string, hash: string, request: string): Promise<Refusal | object> {
    await this.ready;
    const no = await this.eligible(player, true);
    if (no) return no;
    return this.voice.join(player, hash, request);
  }

  // ———— 钩子 ————

  /** 社交连接连上（回到前台）：取消后台离队，推当前队伍（没有队为 id null）。断开：开始算宽限。 */
  onlineChanged(player: string, online: boolean): void {
    if (!online) {
      if (this.teamOf.has(player)) this.away.set(player, this.deps.now() + this.limits.away_grace_ms);
      return;
    }
    this.away.delete(player);
    const team = this.teamFor(player);
    void (team ? this.teamView(team).then(v => this.deps.social.notifier.tell(player, { t: 'team', ...v }))
      : Promise.resolve(this.deps.social.notifier.tell(player, { t: 'team', id: null }))).catch(() => {});
  }

  /** 屏蔽（ParcelSafety.blocked 之后）：两人同队时，屏蔽的人是队长就移出对方，不是就自己退出；两人之间的邀请作废。 */
  blocked(blocker: string, target: string): Promise<void> {
    return this.serial(async () => {
      for (const [key, i] of [...this.invites]) {
        const team = this.teams.get(i.team);
        if ((i.to === target && team?.members.has(blocker)) || (i.to === blocker && team?.members.has(target))) this.invites.delete(key);
      }
      const team = this.teamFor(blocker);
      if (!team || !team.members.has(target)) return;
      if (team.leader === blocker) await this.remove(team, target, 'ended');
      else await this.remove(team, blocker, 'left');
    });
  }

  /** 被禁语音（自动禁语音写上之后）：马上收回语音证（房间换代际）。队里的位置保留，重新拿到的是只收听的证。 */
  async banned(player: string): Promise<void> {
    await this.voice.revoke(player).catch(() => {});
    this.deps.social.notifier.tell(player, { t: 'voice_changed' });
  }

  /** 登出、改密、删号：离队，收回语音证，作废发给他的邀请。 */
  signedOut(player: string): Promise<void> {
    return this.drop(player, 'ended');
  }

  private drop(player: string, reason: 'ended' | 'left'): Promise<void> {
    return this.serial(async () => {
      for (const [key, i] of [...this.invites]) if (i.to === player) this.invites.delete(key);
      this.away.delete(player);
      const team = this.teamFor(player);
      if (team) await this.remove(team, player, reason);
      await this.voice.revoke(player).catch(() => {});
    });
  }

  /** 删号：内存里的一并去掉（存库的由 PostgreSQL 级联或 store.forgetPlayer 删）。 */
  async forget(player: string): Promise<void> {
    await this.signedOut(player);
    this.sent.delete(player);
    for (const key of [...this.lastInvite.keys()]) if (key.split('>').includes(player)) this.lastInvite.delete(key);
    await this.deps.bans.forgetPlayer?.(player);
    await this.deps.ages.forgetPlayer?.(player);
  }

  /** 过期邀请、只剩一个人又没有邀请在等的队、后台超时的人，再清理语音租约。 */
  sweep(): Promise<void> {
    return this.serial(async () => {
      const now = this.deps.now();
      for (const [key, i] of [...this.invites]) if (i.expires <= now) this.invites.delete(key);
      for (const [p, until] of [...this.away]) {
        if (until > now) continue;
        this.away.delete(p);
        const team = this.teamFor(p);
        if (team) await this.remove(team, p, 'away');
      }
      for (const team of [...this.teams.values()]) await this.dropIfAlone(team.id);
      for (const [p, at] of [...this.sent]) {
        const keep = at.filter(t => t > now - 60_000);
        if (keep.length) this.sent.set(p, keep); else this.sent.delete(p);
      }
      for (const [key, at] of [...this.lastInvite]) if (at <= now - this.limits.same_invitee_ms) this.lastInvite.delete(key);
    }).then(() => this.voice.sweep());
  }

  // ———— 内部 ————

  /** 不连着社交连接就进了队（只走了 HTTP）：同样按后台算宽限，免得一直占着位置。 */
  private awayIfOffline(player: string): void {
    if (!this.deps.social.online(player) && !this.away.has(player)) this.away.set(player, this.deps.now() + this.limits.away_grace_ms);
  }

  /** 把 player 移出 team：队长走了由进队最早的人接任，剩 1 个人时解散。离开的人收到 {t:'team', id: null, reason}。 */
  private async remove(team: Team, player: string, reason: 'left' | 'removed' | 'away' | 'ended'): Promise<void> {
    if (!team.members.delete(player)) return;
    this.teamOf.delete(player);
    this.away.delete(player);
    this.deps.social.notifier.tell(player, { t: 'team', id: null, reason });
    const affected = [player, ...team.members.keys()];
    if (team.members.size <= 1) this.disband(team);
    else {
      if (team.leader === player) team.leader = team.members.keys().next().value!;
      await this.pushTeam(team);
    }
    await this.voiceChanged(affected);
  }

  /** 只剩一个人、又没有邀请在等：解散。 */
  private async dropIfAlone(teamId: string): Promise<void> {
    const team = this.teams.get(teamId);
    if (!team || team.members.size > 1 || this.liveInvites(teamId).length) return;
    const left = [...team.members.keys()];
    this.disband(team);
    await this.voiceChanged(left);
  }

  private disband(team: Team): void {
    this.teams.delete(team.id);
    for (const [key, i] of [...this.invites]) if (i.team === team.id) this.invites.delete(key);
    for (const p of team.members.keys()) {
      this.teamOf.delete(p);
      this.away.delete(p);
      this.deps.social.notifier.tell(p, { t: 'team', id: null, reason: 'ended' });
    }
    team.members.clear();
  }

  /** 成员变了：语音房间换代际（离开的人旧 token 失效），连着的人收到 voice_changed 重新拿证。语音出错不回滚队伍。 */
  private async voiceChanged(players: string[]): Promise<void> {
    await this.voice.membershipChanged(players).catch(e => this.deps.log?.(`voice team: rotate failed: ${(e as Error).message}`));
  }
}

/**
 * 挂上组队语音的接口。只认正式账号（游客和没登录回 401）。teams 为 null（DF_VOICE 不设）时 /v1/parcels/voice/* 一律回 503
 * VOICE_UNAVAILABLE，客户端不显示入口。拒绝时回 HTTP 错误码和 {ok: false, code, until? | version? | retry_after?}：
 * SCHEMA 400、NOT_FOUND 404、NOT_IN_TEAM 404、NO_AVATAR 404（头像图，SEN-C-824）、NOT_LEADER 403、VOICE_BANNED 403（带 until）、AGE_GATE 403、TERMS_REQUIRED 403
 * （带 version）、TEAM_FULL / ALREADY_IN_TEAM / IN_TEAM / NOT_ONLINE / NOT_AVAILABLE 409、TOO_FAST 429（带 retry_after）、
 * REPORT_LIMIT 429；语音证另有 VOICE_NO_PARTY / VOICE_BUSY / VOICE_FULL / VOICE_EXPIRED 409、VOICE_UNAVAILABLE 503（同 Journey）。
 */
export function registerVoiceTeams(app: FastifyInstance, teams: VoiceTeams | null, account: (req: FastifyRequest) => Promise<PlayerRow | null>): void {
  if (!teams) {
    app.all('/v1/parcels/voice/*', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } },
      async (_req, reply) => reply.code(503).send({ ok: false, code: 'VOICE_UNAVAILABLE' }));
    return;
  }
  const body = (b: unknown) => (b && typeof b === 'object' && !Array.isArray(b) ? b : {}) as Record<string, unknown>;
  const answer = (reply: FastifyReply, r: unknown) => {
    if (!isRefusal(r)) return reply.code(200).send(r as object);
    const { status, ...rest } = r;
    return reply.code(status).send({ ok: false, ...rest });
  };
  const HANDLE = /^[0-9a-f]{16}$/;
  const limit = { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } };
  const withPlayer = (fn: (p: PlayerRow, b: Record<string, unknown>) => Promise<unknown>) =>
    async (req: FastifyRequest, reply: FastifyReply) => {
      reply.header('cache-control', 'no-store');
      const p = await account(req);
      if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
      return answer(reply, await fn(p, body(req.body)));
    };
  const byHandle = (fn: (player: string, handle: string, b: Record<string, unknown>) => Promise<unknown>) =>
    withPlayer(async (p, b) => typeof b.handle === 'string' && HANDLE.test(b.handle) ? fn(p.id, b.handle, b) : refuse('SCHEMA', 400));
  const byTeam = (fn: (player: string, team: string, b: Record<string, unknown>) => Promise<unknown>) =>
    withPlayer(async (p, b) => typeof b.team === 'string' && HANDLE.test(b.team) ? fn(p.id, b.team, b) : refuse('SCHEMA', 400));

  app.get(VOICE_PATHS.team, limit, withPlayer(p => teams.status(p.id)));
  app.post(VOICE_PATHS.invite, limit, byHandle((p, h) => teams.invite(p, h)));
  app.post(VOICE_PATHS.accept, limit, byTeam((p, t, b) => b.switch !== undefined && typeof b.switch !== 'boolean'
    ? Promise.resolve(refuse('SCHEMA', 400)) : teams.accept(p, t, b.switch === true)));
  app.post(VOICE_PATHS.decline, limit, byTeam((p, t) => teams.decline(p, t)));
  app.post(VOICE_PATHS.leave, limit, withPlayer(p => teams.leave(p.id)));
  app.post(VOICE_PATHS.kick, limit, byHandle((p, h) => teams.kick(p, h)));
  app.post(VOICE_PATHS.leader, limit, byHandle((p, h) => teams.transfer(p, h)));
  app.post(VOICE_PATHS.block, limit, byHandle((p, h) => teams.block(p, h)));
  app.post(VOICE_PATHS.report, limit, byHandle((p, h, b) => typeof b.reason === 'string' ? teams.report(p, h, b.reason) : Promise.resolve(refuse('SCHEMA', 400))));
  // 头像图：每个队员一张、按 sha256 换了才重取，限流比别的宽一些（8 人的队来回进出）。
  app.get(VOICE_PATHS.avatar, { config: { rateLimit: { max: 240, timeWindow: '1 minute' } } }, async (req, reply) => {
    reply.header('cache-control', 'no-store');
    const p = await account(req);
    if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
    const handle = (req.params as Record<string, unknown> | undefined)?.handle;
    return answer(reply, typeof handle === 'string' && HANDLE.test(handle) ? await teams.avatar(p.id, handle) : refuse('SCHEMA', 400));
  });
  app.post(VOICE_PATHS.age, limit, withPlayer((p, b) => typeof b.ok === 'boolean' ? teams.answerAge(p.id, b.ok) : Promise.resolve(refuse('SCHEMA', 400))));

  // 语音证：请求体只收 request_id / lease_id（同 Journey），不收房间、身份或权限。
  for (const [path, key] of [[VOICE_PATHS.join, 'request_id'], [VOICE_PATHS.heartbeat, 'lease_id'], [VOICE_PATHS.voiceLeave, 'lease_id']] as const) {
    app.post(path, { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
      reply.header('cache-control', 'no-store');
      const p = await account(req);
      if (!p) return answer(reply, refuse('UNAUTHENTICATED', 401));
      const b = req.body as Record<string, unknown> | null;
      if (!b || typeof b !== 'object' || Object.keys(b).some(k => k !== key) || typeof b[key] !== 'string' || !/^[a-zA-Z0-9_-]{8,64}$/.test(b[key] as string))
        return answer(reply, refuse('SCHEMA', 400));
      const hash = tokenHash(String(req.headers.authorization).slice(7));
      try {
        if (path === VOICE_PATHS.join) return answer(reply, await teams.join(p.id, hash, b[key] as string));
        if (path === VOICE_PATHS.heartbeat) return answer(reply, await teams.voice.heartbeat(p.id, hash, b[key] as string));
        return answer(reply, await teams.voice.leave(p.id, b[key] as string));
      } catch (error) {
        const raw = error instanceof Error ? error.message : '';
        const code = /^VOICE_[A-Z_]{2,30}$/.test(raw) ? raw : 'VOICE_UNAVAILABLE';
        return answer(reply, refuse(code, code === 'VOICE_UNAVAILABLE' ? 503 : 409));
      }
    });
  }
  // 登出（本 token / 全部 token）：响应成功后离队、收回语音证（同 social.ts）。改密、删号走 app.ts 的 closeSessions。
  const signOuts = new WeakMap<FastifyRequest, string>();
  app.addHook('preHandler', async req => {
    if (req.method === 'DELETE' && (req.url === '/v1/auth/token' || req.url === '/v1/auth/tokens')) {
      const p = await account(req);
      if (p) signOuts.set(req, p.id);
    }
  });
  app.addHook('onResponse', async (req, reply) => {
    const player = signOuts.get(req);
    if (player && reply.statusCode < 300) await teams.signedOut(player);
  });
  app.addHook('preClose', async () => { await teams.close(); });
}

