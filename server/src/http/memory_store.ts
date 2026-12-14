import type { FishingPresenceReader } from '../domain/fishing.js';
/**
 * 内存 Store：HTTP 层测试用。事务语义在单进程里天然满足，所以它只需要如实实现
 * **顺序**（幂等查表先于版本门控等）——这些顺序本身就是被测对象。
 */
import type { PlotLayout } from '../domain/plot.js';
import { randomUUID } from 'node:crypto';
import { changeDirectory } from '../realtime/directory.js';
import { applyEffects } from '../realtime/model.js';
import type { Command, CommandEnvelope } from '../domain/commands.js';
import type { Content } from '../domain/content.js';
import { apply, makeCtx, type Ctx } from '../domain/reducer.js';
import { effectiveNow as qaNow } from '../domain/qa.js';
import { DOMAIN_VERSION, STATE_SCHEMA_VERSION } from '../domain/version.js';
import { currentOwnerFarmView, type FarmRow } from './dto.js';
import { MAX_ACTIVE_TOKENS, TOKEN_IDLE_MS, newToken, tokenHash } from './auth.js';
import type { ApplyOutcome, CommandRecord, ConsumeCodeOutcome, DeletionRecord, PlayerRow, Store, TokenRow, UserAvatar, UserRow } from './store.js';
import { canonicalJson, commandRecordResult, payloadHash } from './hash.js';

export interface MemoryStoreDeps {
  content: Content;
  timezone: string;
  plot: PlotLayout;
  now: () => number;
  contentVersion: string;
}

export class MemoryStore implements Store {
  private realtimeRooms = new Map<string, import('../realtime/model.js').Checkpoint>();
  private realtimePlayers = new Map<string, import('../realtime/model.js').DirectoryPlayer>();
  private realtimeParties = new Map<string, import('../realtime/model.js').Party>();

  async realtimeLoad(key: string) { return structuredClone(this.realtimeRooms.get(key) ?? null); }

  async realtimeDirectory(player: string, action: import('../realtime/model.js').DirectoryAction = 'get', value = '') {
    if (action === 'get') {
      const entry = this.realtimePlayers.get(player), party = this.realtimeParties.get(entry?.party ?? '') ?? null;
      return structuredClone({ instance: entry?.instance ?? '', party, farm_access: Boolean(party && entry?.farm_access === party.id) });
    }
    const players = structuredClone(this.realtimePlayers), parties = structuredClone(this.realtimeParties);
    const result = changeDirectory(players, parties, player, action, value);
    this.realtimePlayers = players;
    this.realtimeParties = parties;
    return result;
  }

  async realtimeHomes(players: string[]) {
    const requested = new Set(players);
    return [...this.farms.values()].filter(f => requested.has(f.owner_id)).map(f => ({ id: f.id, owner_id: f.owner_id,
      region_id: f.region_id, layout_patch_id: f.layout_patch_id, blueprint_revision: f.blueprint_revision,
      visit_access: f.visit_access, party_farm_access: this.realtimePlayers.get(f.owner_id)?.farm_access ?? '' }));
  }

  async realtimeCommit(key: string, expected: number, commit: string,
    mine: import('../realtime/model.js').Expedition, effects: import('../realtime/model.js').Effect[]) {
    const prior = this.realtimeRooms.get(key);
    const owners = new Set(effects.map(e => e.player));
    const farms = [...this.farms.values()].filter(f => owners.has(f.owner_id));
    if (prior?.commit === commit) return structuredClone({ checkpoint: prior, farms });
    if ((prior?.revision ?? 0) !== expected) throw new Error('ROOM_CONFLICT');
    if (farms.length !== owners.size) throw new Error('NO_FARM');
    if (farms.some(f => f.domain_version !== DOMAIN_VERSION || f.content_version !== this.deps.contentVersion)) throw new Error('VERSION_MISMATCH');
    const rescued: string[] = [];
    const changed = farms.map(f => ({ ...f, ...applyEffects(f, effects, this.deps.content, rescued) }));
    const checkpoint = { revision: expected + 1, commit, mine: structuredClone(mine), rescued };
    for (const farm of changed) this.farms.set(farm.id, farm);
    this.realtimeRooms.set(key, checkpoint);
    return structuredClone({ checkpoint, farms: changed });
  }
  private players = new Map<string, PlayerRow>();
  private tokens: TokenRow[] = [];
  private farms = new Map<string, FarmRow & { content_version: string; domain_version: string; state_schema_version: number; created_at: number;
    /** Only a farm saved before SGODOT-304 has it; such a farm takes no new commands. */
    farm_terrain?: unknown }>();
  private creations = new Map<string, { key: string; hash: string; farmId: string }>();
  private commands = new Map<string, Map<string, CommandRecord>>();
  private snapshots = new Map<string, { revision: number; taken_at: number; body: object }>();

  constructor(private deps: MemoryStoreDeps) {}

  async authAnonymous(hmac: string) {
    let player = [...this.players.values()].find(p => p.install_key_hmac === hmac);
    if (!player) {
      player = { id: randomUUID(), install_key_hmac: hmac, user_id: null };
      this.players.set(player.id, player);
    }
    this.seen.set(player.id, this.deps.now());
    return { player, token: this.issue(player.id) };
  }

  async installationKnown(hmac: string) {
    return [...this.players.values()].some(p => p.install_key_hmac === hmac);
  }

  /** players.last_seen_at（登录时刷新，删 token 时记下它们的最后使用时间）。PgStore 存在 players 表里，这里单独记。 */
  private seen = new Map<string, number>();

  /** 与 PgStore 的 deleteTokensSql 同一口径（C-120）：删掉的 token 的最后使用时间记到玩家身上，闲置判定不丢这段活动。 */
  private dropTokens(drop: (t: TokenRow) => boolean) {
    for (const t of this.tokens.filter(drop))
      if ((this.seen.get(t.player_id) ?? 0) < t.last_used_at && this.players.has(t.player_id)) this.seen.set(t.player_id, t.last_used_at);
    this.tokens = this.tokens.filter(t => !drop(t));
  }

  /**
   * 闲置地块回收用（C-100，MemoryParcelStore）：是否游客，以及最后一次登录或用 token 的时间（含已删掉的 token，C-120）。
   * 与 PgParcelStore 的判定同一口径：GREATEST(players.last_seen_at, 该玩家 token 的最大 last_used_at)。
   */
  async playerActivity(playerId: string): Promise<{ guest: boolean; last_active_at: number } | null> {
    const player = this.players.get(playerId);
    if (!player) return null;
    const used = this.tokens.filter(t => t.player_id === playerId).map(t => t.last_used_at);
    return { guest: !player.user_id, last_active_at: Math.max(this.seen.get(playerId) ?? 0, ...used) };
  }

  /** `only`: an account sign-in ends every other token of the player (SEN-C-613, one device per account). */
  private issue(playerId: string, only = false): string {
    const token = newToken();
    if (only) this.dropTokens(t => t.player_id === playerId);
    this.tokens.push({
      id: randomUUID(), player_id: playerId, token_hash: tokenHash(token), last_used_at: this.deps.now(),
    });
    // 超出上限时淘汰最久未用的（Codex 三审 N-I5：不限量会让 token 表无限增长）。
    const mine = this.tokens.filter(t => t.player_id === playerId)
      .sort((a, b) => a.last_used_at - b.last_used_at);
    for (const t of mine.slice(0, Math.max(0, mine.length - MAX_ACTIVE_TOKENS)))
      this.tokens = this.tokens.filter(x => x.id !== t.id);
    return token;
  }

  // —— 账号（SGODOT-135） ——
  private users = new Map<string, UserRow>();
  private emailCodes = new Map<string, { hash: string; expires_at: number; sent_at: number; attempts: number }>();
  /** provider:nonce 哈希 → 可清理时刻（C-132）。 */
  private idTokenNonces = new Map<string, number>();
  /** userId:网络哈希 → 最近一次成功登录（C-132）。 */
  private loginNetworks = new Map<string, number>();
  private deletions = new Map<string, DeletionRecord>();
  private avatars = new Map<string, UserAvatar>();
  private identities = new Map<string, { provider: string; provider_uid: string; user_id: string; refresh_token?: string | null; client_id?: string | null }>();

  async userByIdentity(provider: string, providerUid: string) {
    const row = this.identities.get(provider + '\0' + providerUid);
    return row ? this.userById(row.user_id) : null;
  }
  async linkIdentity(provider: string, providerUid: string, userId: string, _now: number) {
    const key = provider + '\0' + providerUid, prior = this.identities.get(key);
    if (prior) return prior.user_id === userId;
    if (!this.users.has(userId)) return false;
    this.identities.set(key, { provider, provider_uid: providerUid, user_id: userId });
    return true;
  }
  async createIdentityUser(provider: string, providerUid: string, email: string | null, now: number) {
    if (this.identities.has(provider + '\0' + providerUid)) return { kind: 'identity_taken' as const };
    if (email && [...this.users.values()].some(u => u.email === email)) return { kind: 'email_taken' as const };
    const user: UserRow = { id: randomUUID(), email, email_verified: Boolean(email), password_hash: null, created_at: now, last_seen_at: now };
    this.users.set(user.id, user);
    this.identities.set(provider + '\0' + providerUid, { provider, provider_uid: providerUid, user_id: user.id });
    return { kind: 'created' as const, user: structuredClone(user) };
  }
  async identitiesOf(userId: string) {
    return [...this.identities.values()].filter(i => i.user_id === userId)
      .map(({ provider, provider_uid, refresh_token, client_id }) => ({ provider, provider_uid, refresh_token: refresh_token ?? null, client_id: client_id ?? null }));
  }
  async setIdentityToken(provider: string, providerUid: string, refreshToken: string, clientId: string) {
    const row = this.identities.get(provider + '\0' + providerUid);
    if (row) { row.refresh_token = refreshToken; row.client_id = clientId; }
  }

  async createEmailUser(email: string, passwordHash: string, now: number) {
    if ([...this.users.values()].some(u => u.email === email)) return { kind: 'email_taken' as const };
    const user: UserRow = { id: randomUUID(), email, email_verified: false, password_hash: passwordHash, created_at: now, last_seen_at: now };
    this.users.set(user.id, user);
    return { kind: 'created' as const, user: structuredClone(user) };
  }
  async userByEmail(email: string) { const u = [...this.users.values()].find(x => x.email === email); return u ? structuredClone(u) : null; }
  async userById(userId: string) { const u = this.users.get(userId); return u ? structuredClone(u) : null; }
  /** 玩家对应账号的昵称；游客或没设昵称为 null（动态农场地块归属用，MemoryParcelStore）。 */
  async displayNameOf(playerId: string) {
    const userId = this.players.get(playerId)?.user_id;
    return (userId && this.users.get(userId)?.display_name) || null;
  }
  async setUserPassword(userId: string, passwordHash: string) { const u = this.users.get(userId); if (u) u.password_hash = passwordHash; }
  async markEmailVerified(userId: string) { const u = this.users.get(userId); if (u) u.email_verified = true; }
  async updateUserProfile(userId: string, profile: { display_name: string | null; gender: string | null; gender_custom: string | null; birth_date: string | null }) {
    const u = this.users.get(userId); if (u) Object.assign(u, profile);
  }
  async authUser(userId: string, now: number) {
    const user = this.users.get(userId);
    if (!user) throw new Error('NO_ACCOUNT');
    user.last_seen_at = now;
    let player = [...this.players.values()].find(p => p.user_id === userId);
    if (!player) {
      player = { id: randomUUID(), install_key_hmac: 'account:' + userId, user_id: userId };
      this.players.set(player.id, player);
    }
    this.seen.set(player.id, now);
    return { player: structuredClone(player), token: this.issue(player.id, true) };
  }
  async revokeUserTokens(userId: string) {
    const ids = new Set([...this.players.values()].filter(p => p.user_id === userId).map(p => p.id));
    this.dropTokens(t => ids.has(t.player_id));
  }
  async saveEmailCode(email: string, purpose: string, hash: string, now: number, ttlMs: number, resendMs: number) {
    const key = purpose + ':' + email, prior = this.emailCodes.get(key);
    if (prior && now - prior.sent_at < resendMs) return { kind: 'cooldown' as const, retry_after_ms: resendMs - (now - prior.sent_at) };
    this.emailCodes.set(key, { hash, expires_at: now + ttlMs, sent_at: now, attempts: 0 });
    return { kind: 'saved' as const };
  }
  async consumeEmailCode(email: string, purpose: string, hash: string, now: number, maxAttempts: number): Promise<ConsumeCodeOutcome> {
    const key = purpose + ':' + email, row = this.emailCodes.get(key);
    if (!row) return 'invalid';
    if (row.expires_at < now) { this.emailCodes.delete(key); return 'expired'; }
    if (row.attempts >= maxAttempts) { this.emailCodes.delete(key); return 'locked'; }
    if (row.hash !== hash) { row.attempts++; if (row.attempts >= maxAttempts) this.emailCodes.delete(key); return 'invalid'; }
    this.emailCodes.delete(key);
    return 'ok';
  }
  async claimIdTokenNonce(provider: string, nonceHash: string, expiresAt: number, now: number) {
    for (const [key, until] of this.idTokenNonces) if (until < now) this.idTokenNonces.delete(key);
    const key = provider + ':' + nonceHash;
    if (this.idTokenNonces.has(key)) return false;
    this.idTokenNonces.set(key, expiresAt);
    return true;
  }
  async trustLoginNetwork(userId: string, networkHash: string, now: number) {
    if (this.users.has(userId)) this.loginNetworks.set(userId + ':' + networkHash, now);
  }
  async loginNetworkTrusted(userId: string, networkHash: string, since: number) {
    return (this.loginNetworks.get(userId + ':' + networkHash) ?? -Infinity) >= since;
  }
  async deleteUser(userId: string, tombstone: DeletionRecord) {
    const user = this.users.get(userId);
    if (!user) return false;
    for (const player of [...this.players.values()].filter(p => p.user_id === userId)) {
      if (this.realtimePlayers.has(player.id)) await this.realtimeDirectory(player.id, 'leave').catch(() => undefined);
      this.realtimePlayers.delete(player.id);
      for (const farm of [...this.farms.values()].filter(f => f.owner_id === player.id)) {
        this.farms.delete(farm.id); this.commands.delete(farm.id); this.snapshots.delete(farm.id);
      }
      this.creations.delete(player.id);
      this.tokens = this.tokens.filter(t => t.player_id !== player.id);
      this.players.delete(player.id); this.seen.delete(player.id);
    }
    for (const key of [...this.emailCodes.keys()]) if (key.endsWith(':' + user.email)) this.emailCodes.delete(key);
    for (const [key, row] of [...this.identities]) if (row.user_id === userId) this.identities.delete(key);
    for (const key of [...this.loginNetworks.keys()]) if (key.startsWith(userId + ':')) this.loginNetworks.delete(key);
    this.avatars.delete(userId);
    this.users.delete(userId);
    this.deletions.set(userId, structuredClone(tombstone));
    return true;
  }
  async deletion(userId: string) { const d = this.deletions.get(userId); return d ? structuredClone(d) : null; }
  async putUserAvatar(userId: string, avatar: UserAvatar) {
    if (!this.users.has(userId)) throw new Error('NO_ACCOUNT');
    this.avatars.set(userId, { png: Buffer.from(avatar.png), sha256: avatar.sha256, updated_at: avatar.updated_at });
  }
  async userAvatar(userId: string) {
    const a = this.avatars.get(userId);
    return a ? { png: Buffer.from(a.png), sha256: a.sha256, updated_at: a.updated_at } : null;
  }
  async playerAvatarShas(playerIds: string[]) {
    const out = new Map<string, string>();
    for (const id of playerIds) {
      const user = this.players.get(id)?.user_id;
      const a = user ? this.avatars.get(user) : undefined;
      if (a) out.set(id, a.sha256);
    }
    return out;
  }
  async playerAvatar(playerId: string) {
    const user = this.players.get(playerId)?.user_id;
    return user ? this.userAvatar(user) : null;
  }

  async revokeToken(hash: string) { this.dropTokens(t => t.token_hash === hash); }
  async revokeAllTokens(playerId: string) { this.dropTokens(t => t.player_id === playerId); }
  async rotateInstallKey(playerId: string, newHmac: string) {
    const p = this.players.get(playerId);
    if (p) p.install_key_hmac = newHmac;
  }
  async playerHmac(playerId: string) { return this.players.get(playerId)?.install_key_hmac ?? null; }

  async playerByToken(hash: string, now: number) {
    const t = this.tokens.find(x => x.token_hash === hash);
    if (!t) return null;
    if (now - t.last_used_at > TOKEN_IDLE_MS) { // 90 天闲置过期
      this.dropTokens(x => x.id === t.id);
      return null;
    }
    t.last_used_at = now;
    return this.players.get(t.player_id) ?? null;
  }

  async farmByOwner(ownerId: string) {
    return [...this.farms.values()].find(f => f.owner_id === ownerId) ?? null;
  }

  async farmById(farmId: string) {
    return this.farms.get(farmId) ?? null;
  }

  async cityFarmCounts() {
    const counts = new Map<string, number>();
    for (const f of this.farms.values()) if (f.visit_access === 'anyone') counts.set(f.region_id, (counts.get(f.region_id) ?? 0) + 1);
    return counts;
  }

  async nearby(regionId: string, excludeOwnerId: string, limit: number) {
    // 与 PgStore 同一排序键 (created_at, id)：同毫秒建的农场靠 id 定序，两套实现才会给出
    // 同样的列表——一致性套件抓过这里只按插入序的漂移。
    const all = [...this.farms.values()]
      .filter(f => f.region_id === regionId && f.visit_access === 'anyone' && f.owner_id !== excludeOwnerId)
      .sort((a, b) => a.created_at - b.created_at || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
    return { count: all.length, farms: all.slice(0, limit).map(({ created_at: _c, ...f }) => f as FarmRow) };
  }

  async snapshotGetOrCreate(farmId: string, slot: number, build: (current: FarmRow) => object) {
    const farm = this.farms.get(farmId);
    if (!farm) throw new Error('NO_FARM');
    const prev = this.snapshots.get(farmId);
    if (prev && prev.taken_at === slot) return { ...prev, farm: structuredClone(farm) };
    const body = build(structuredClone(farm));
    const changed = !prev || canonicalJson(prev.body) !== canonicalJson(body);
    const next = { revision: prev ? (changed ? prev.revision + 1 : prev.revision) : 1, taken_at: slot, body };
    this.snapshots.set(farmId, next);
    return { ...next, farm: structuredClone(farm) };
  }

  async ensureSystemFarm(playerHmac: string, farm: FarmRow) {
    if (this.farms.has(farm.id)) return;
    if (!this.players.has(farm.owner_id))
      this.players.set(farm.owner_id, { id: farm.owner_id, install_key_hmac: playerHmac });
    this.farms.set(farm.id, {
      ...farm, content_version: this.deps.contentVersion,
      domain_version: DOMAIN_VERSION, state_schema_version: STATE_SCHEMA_VERSION,
      created_at: this.deps.now(),
    });
  }

  private creationLocks = new Map<string, Promise<unknown>>();
  async createFarm(args: Parameters<Store['createFarm']>[0]) {
    const prior = this.creationLocks.get(args.ownerId) ?? Promise.resolve();
    const pending = prior.catch(() => {}).then(() => this.createFarmLocked(args));
    this.creationLocks.set(args.ownerId, pending);
    try { return await pending; }
    finally { if (this.creationLocks.get(args.ownerId) === pending) this.creationLocks.delete(args.ownerId); }
  }

  private async createFarmLocked(args: Parameters<Store['createFarm']>[0]) {
    const prior = this.creations.get(args.ownerId);
    if (prior) {
      // 建农场也要比对 payload hash：同 key 换地区不能被当成重试（Codex 二审 Important 2）。
      if (prior.key !== args.idempotencyKey || prior.hash !== args.payloadHash)
        return { kind: 'idempotency_mismatch' as const };
      return { kind: 'replayed' as const, farm: this.farms.get(prior.farmId)! };
    }
    const farm = await args.build();
    this.farms.set(farm.id, {
      ...farm, content_version: this.deps.contentVersion,
      domain_version: DOMAIN_VERSION, state_schema_version: STATE_SCHEMA_VERSION,
      created_at: this.deps.now(),
    });
    this.creations.set(args.ownerId, { key: args.idempotencyKey, hash: args.payloadHash, farmId: farm.id });
    return { kind: 'created' as const, farm };
  }

  async applyCommand(ownerId: string, env: CommandEnvelope, cmd: Command, fishingPresence?: FishingPresenceReader): Promise<ApplyOutcome> {
    const farm = await this.farmByOwner(ownerId);
    if (!farm) return { kind: 'no_farm' };
    const stored = this.farms.get(farm.id)!;

    // 1. 幂等查表**先于**版本门控：部署新版本后，对旧命令的同 key 重试必须能拿回已提交
    //    的结果，而不是先撞 503（Codex 三审 O-I4）。
    const log = this.commands.get(farm.id) ?? new Map();
    const hash = payloadHash(env);
    const prior = log.get(env.idempotency_key);
    if (prior)
      return prior.payload_hash === hash
        ? { kind: 'replayed', record: prior, farm: stored }
        : { kind: 'idempotency_mismatch' };

    // 2. 新命令才做版本门控。
    if (stored.content_version !== this.deps.contentVersion
      || stored.domain_version !== DOMAIN_VERSION
      || stored.state_schema_version !== STATE_SCHEMA_VERSION
      || stored.farm_terrain)   // a map-generated farm's terrain is no longer read (SGODOT-304)
      return { kind: 'version_mismatch' };

    // 3. 锁后采样，单调 clamp。
    // QA 时间变换必须和 PgStore 走同一条路。只改一处的话，内存实现（测试与本地
    // 开发用）会和线上表现不一致，而线上正是没人天天盯着的那个。
    const realNow = this.deps.now();
    const effectiveNow = Math.max(qaNow(stored.state.qa, realNow), stored.state.clock.last_effective_now);

    if (env.base_version !== stored.version) return { kind: 'version_conflict', farm: stored };

    const ctx = makeCtx(stored.state, effectiveNow, this.deps.timezone, this.deps.content,
      this.deps.plot, realNow, farm.id);
    ctx.fishingPresence = fishingPresence?.();
    const r = apply(stored.state, cmd, ctx);
    const record: CommandRecord = {
      idempotency_key: env.idempotency_key, payload_hash: hash,
      outcome: r.ok ? 'applied' : 'rejected',
      result: r.ok ? null : commandRecordResult(env, { code: r.code, detail: r.detail }),
    };

    if (!r.ok) {
      // 失败也落日志并可重放（Codex 二审 Important 2：否则同 key 稍后可能从失败变成功）。
      log.set(env.idempotency_key, record);
      this.commands.set(farm.id, log);
      stored.state.clock.last_effective_now = effectiveNow;
      return { kind: 'rejected', code: r.code, detail: r.detail };
    }

    const nextState = { ...r.state, clock: { ...r.state.clock, last_effective_now: effectiveNow } };
    stored.state = nextState;
    stored.version += 1;
    applySettingsSideEffects(stored, cmd);
    const body = { ...currentOwnerFarmView(stored, effectiveNow, this.deps.timezone,
      this.deps.content, this.deps.plot), events: r.events };
    // 与 PgStore 一致：日志只记版本与事件，重放时由调用方用当前农场行重建视图。
    record.result = commandRecordResult(env, { version: stored.version, events: r.events });
    log.set(env.idempotency_key, record);
    this.commands.set(farm.id, log);
    return { kind: 'applied', body };
  }
}

/** 两个设置字段在列上而不是 state 里，由存储层写。 */
function applySettingsSideEffects(farm: FarmRow, cmd: Command): void {
  if (cmd.type === 'set_location_visible') farm.location_visible = cmd.visible;
  if (cmd.type === 'set_visit_access') farm.visit_access = cmd.access;
}
