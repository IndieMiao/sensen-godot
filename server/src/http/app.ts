import { PondCatalog, POND_CELL_DEG } from '../ponds/catalog.js';
/**
 * Fastify 应用。测试用 `app.inject`，不起真实端口。
 *
 * 错误码映射见 spec §7.4；所有响应带 `server_time`，命令响应里的 `server_time` 就是这次
 * 事务采样的 `effectiveNow`（Codex 三审 O-M1）。
 */
import { loadPlot, type PlotLayout } from '../domain/plot.js';
import Fastify, { type FastifyInstance, type FastifyRequest } from 'fastify';
import rateLimit from '@fastify/rate-limit';
import { parseBlueprint, validate } from 'blueprint-core';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { Command, CommandEnvelope } from '../domain/commands.js';
import { isQaCommand } from '../domain/commands.js';
import { contentVersion, loadContent, type Content } from '../domain/content.js';
import { derive } from '../domain/derive.js';
import { effectiveNow as qaNow } from '../domain/qa.js';
import type { Ctx } from '../domain/reducer.js';
import { DOMAIN_VERSION } from '../domain/version.js';
import { installKeyHmac, isValidInstallKey, safeEqualHex, tokenHash } from './auth.js';
import { blockKey, networkKey } from './network.js';
import { DEFAULT_ANONYMOUS_SIGNUP_LIMITS, type AnonymousSignupLimits } from './signup_limits.js';
import { currentOwnerFarmView, nearbyEntry, snapshotSlot, visitorSnapshot, type FarmRow } from './dto.js';
import { avatarRef } from './avatar_ref.js';
import { initialFarmState } from '../domain/farm_factory.js';
import { ensureBag } from '../domain/bag.js';
import { startJourney } from '../domain/journey.js';
import { payloadHash } from './hash.js';
import type { Store } from './store.js';
import { isFarmLocation, withinPlacementBounds, type FarmLocation, type PlacementBounds } from './farm_location.js';
import { registerOnline, VOICE_REVOKE_WAIT_MS, waitForRevoke } from '../realtime/gateway.js';
import type { VoiceConfig, VoiceMedia } from '../realtime/voice.js';
import { CityCatalog, cityView } from '../geography/cities.js';
import type { IpLocator } from '../geography/ip_locator.js';
import { registerAccounts, type AccountRouteDeps } from '../accounts/routes.js';
import { createLogMailer, type Mailer } from '../accounts/mailer.js';
import type { PlayerRow } from './store.js';
import { registerParcelRoutes, type ParcelRouteDeps } from '../parcels/routes.js';
import { partsBoughtOf } from '../parcels/wardrobe.js';
import type { Analytics } from '../analytics/mixpanel.js';
import { DEFAULT_FARM_ROOM, ONLINE_PATH as PARCEL_ONLINE_PATH, registerParcelOnline, roomChannels, type ParcelOnline, type ParcelOnlineConfig } from '../parcels/online.js';
import { MemoryFriendStore, ParcelFriends, registerParcelFriends, type FriendLimits, type FriendStore } from '../parcels/friends.js';
import { MemorySafetyStore, ParcelSafety, REPORT_REASONS, registerParcelSafety, type SafetyStore } from '../parcels/safety.js';
import { ChatFilter, defaultChatBlocklist, type ChatFilterConfig } from '../parcels/chat_filter.js';
import { CHAT_DEFAULTS, ChatGuard, MemoryChatMuteStore, MuteWatch, type AutoMuteConfig, type ChatLimits, type ChatMuteStore } from '../parcels/chat_safety.js';
import type { NameBlocklist } from '../accounts/name_filter.js';
import { MemoryVisitStore, ParcelVisits, registerParcelVisits, type VisitStore } from '../parcels/visits.js';
import { MemorySocialStore, ParcelSocial, SOCIAL_PATH, registerParcelSocial, type SocialStore } from '../parcels/social.js';
import { dfGateHealth, registerParcelGate, type ParcelVersionGate } from '../parcels/version_gate.js';
import { registerVoiceTeams, VOICE_TEAM_DEFAULTS, VoiceTeams, type DfVoiceConfig, type VoiceTeamDeps } from '../parcels/voice_team.js';
import { MemoryAgeStore, ParcelAges, registerParcelAges, type AgeStore } from '../parcels/age.js';
import { ChatTerms, DEFAULT_CHAT_TERMS, MemoryChatTermsStore, registerChatTerms, type ChatTermsConfig, type ChatTermsStore } from '../parcels/chat_terms.js';
import { AppearanceCatalog } from '../realtime/appearance.js';

export interface AppDeps {
  store: Store;
  content: Content;
  contentVersion: string;
  blueprintDir: string;
  regionsFile: string;
  pepper: string;
  now: () => number;
  gitSha?: string;
  /** Only these reverse proxies may supply the client IP used by login rate limits. */
  trustedProxies?: string[];
  /** 哪些 player 建出来的农场带 qa 标记；客户端不能自设。 */
  qaPlayerIds?: Set<string>;
  /** Compatibility switch for the archived G3 QA journey. */
  legacyGameplay?: boolean;
  /** HTTP replicas can disable room ownership and route WSS to a dedicated realtime process. */
  realtimeEnabled?: boolean;
  pondCatalog?: PondCatalog;
  voice?: VoiceConfig;
  voiceMedia?: VoiceMedia;
  /** Longest a sign-in (or other closeSessions) waits for the party voice revoke before replying; default VOICE_REVOKE_WAIT_MS (SEN-C-618). */
  voiceRevokeWaitMs?: number;
  /** 覆写农场地面布局；默认读 content.farm_plot 的 default_layout。 */
  plot?: PlotLayout;
  /** Global city directory; defaults to data/cities.tsv plus the curated regions file. */
  cities?: CityCatalog;
  /** Coarse IP geolocation for the city picker's default. Absent means no suggestion. */
  ipLocator?: IpLocator;
  /**
   * Development and legacy QA only: let guest (install_key) tokens create farms and play.
   * Production leaves it off — guests browse, accounts write (2026-09-28 decision 2).
   */
  guestWrites?: boolean;
  /** Verification and reset codes; defaults to logging them. */
  mailer?: Mailer;
  /** Addresses in this domain use qaEmailCode and receive no mail. */
  qaEmailDomain?: string;
  qaEmailCode?: string;
  /** Sign in with Apple verification; absent means the endpoint answers 503. */
  apple?: AccountRouteDeps['apple'];
  appleRevoker?: AccountRouteDeps['appleRevoker'];
  google?: AccountRouteDeps['google'];
  /** Invite-only accounts (C-96): no self sign-up by email, Apple or Google; existing accounts still sign in. */
  signupClosed?: boolean;
  /** New anonymous players per hour by network, address block and in total (C-100, C-120); see signup_limits.ts. */
  anonymousSignupLimits?: Partial<AnonymousSignupLimits>;
  /**
   * No guest entry (C-146, GUEST_ACCOUNTS=closed): /v1/auth/anonymous refuses every installation with 403 GUEST_CLOSED,
   * and a guest token issued earlier no longer authenticates anywhere. Off by default (Journey and development servers).
   */
  guestAccountsClosed?: boolean;
  /** Password attempts by email and network, and verification emails by recipient and in total (C-132); see accounts/limits.ts. */
  accountLimits?: AccountRouteDeps['limits'];
  /** 账号头像图上限（C-322）；不传用默认值。 */
  avatarLimits?: AccountRouteDeps['avatarLimits'];
  /** Nickname blocklist (C-332); absent uses server/data/name_blocklist.txt. */
  nameBlocklist?: AccountRouteDeps['nameBlocklist'];
  /** Dynamic farm parcel claims and parcel farms (C-31); absent leaves the /v1/parcels routes out. */
  parcels?: Omit<ParcelRouteDeps, 'now' | 'analytics'>;
  /** Product analytics (C-203): sign-ups, sign-ins and parcel actions; absent reports nothing. */
  analytics?: Analytics;
  /**
   * Dynamic farm rooms (C-326): the pier and the Travel Post on WebSocket /v1/parcels/online, P0's room service with the
   * sign-in token as identity. Absent, or with realtimeEnabled false (an HTTP-only replica: rooms live in one process),
   * leaves them out.
   */
  parcelOnline?: ParcelOnlineConfig;
  /**
   * Blocks and reports in the dynamic farm rooms (C-330): PgSafetyStore on the server. Absent with parcelOnline set, an
   * in-memory store (tests, local runs) keeps them for this process only.
   */
  parcelSafety?: SafetyStore;
  /**
   * Chat safety (C-521), for private messages and the room channel: the chat blocklist (absent uses server/data/chat_blocklist.txt),
   * mutes (PgChatMuteStore on the server; absent, an in-memory store), and overrides of CHAT_DEFAULTS. Set up with the rooms.
   * watchMs: how often the connected players' mutes are read again (SEN-C-581 MuteWatch; default MUTE_WATCH_MS).
   */
  chat?: { blocklist?: NameBlocklist; mutes?: ChatMuteStore; filter?: Partial<ChatFilterConfig>; limits?: Partial<ChatLimits>;
    autoMute?: Partial<AutoMuteConfig>; watchMs?: number };
  /**
   * Farm visits (C-390): each player's "allow visits" setting, PgVisitStore on the server. Visits need the parcels and the
   * rooms (parcelOnline); absent with both set, an in-memory store keeps the settings for this process only.
   */
  parcelVisits?: VisitStore;
  /**
   * Friends in the dynamic farm (SEN-C-522): requests from a room, accepted ones only; PgFriendStore on the server. Absent with
   * parcelOnline set, an in-memory store keeps them for this process only. Limits default to DEFAULT_FRIEND_LIMITS.
   */
  parcelFriends?: FriendStore;
  parcelFriendLimits?: Partial<FriendLimits>;
  /**
   * The friends switch (SEN-C-551, PARCEL_FRIENDS): off unless true. Off leaves the friend routes out, the rooms read no friends,
   * every room channel is closed whatever the room table says (SEN-C-654: joined without chat: true, say CHAT_CLOSED) and the
   * report reason offensive_message is refused (400 SCHEMA); the pier, the Travel Post, visits, emotes and the chat terms
   * routes are unchanged.
   * The social connection (SEN-C-523) carries messages between friends only, so it follows the same switch.
   */
  parcelFriendsOn?: boolean;
  /**
   * The social connection and private messages (SEN-C-523): WebSocket /v1/parcels/social beside the rooms, friends' presence,
   * messages between friends and their unread counts. Only with parcelFriendsOn. PgSocialStore on the server; absent with
   * parcelOnline set, an in-memory store keeps them for this process only. maxConnections defaults to
   * SOCIAL_DEFAULTS.max_connections; timing is for tests.
   */
  parcelSocial?: SocialStore;
  parcelSocialOptions?: { maxConnections?: number; timing?: ConstructorParameters<typeof ParcelSocial>[0]['timing'] };
  /**
   * Agreeing to the Terms of Service before the first chat (C-526): PgChatTermsStore on the server; absent with parcels set,
   * an in-memory store keeps the agreements for this process only. chatTerms: the current version and page (default 1, none).
   */
  parcelChatTerms?: ChatTermsStore;
  chatTerms?: ChatTermsConfig;
  /**
   * Friend-team voice in the dynamic farm (SEN-C-541): DF_VOICE and the DF_LIVEKIT_* settings (dfVoiceFromEnv), separate from
   * Journey's LIVEKIT_*. Needs the social connection (parcelFriendsOn). Absent, /v1/parcels/voice/* answer 503 VOICE_UNAVAILABLE
   * and the report reason offensive_voice is refused. Voice bans (PgChatMuteStore on parcel_voice_bans) and age answers
   * (PgAgeStore) on the server; absent, in-memory stores. dfVoiceMedia and dfVoiceLimits are for tests.
   */
  dfVoice?: DfVoiceConfig;
  dfVoiceMedia?: VoiceMedia;
  dfVoiceLimits?: VoiceTeamDeps['limits'];
  parcelVoiceBans?: ChatMuteStore;
  /**
   * Age answers (SEN-C-720): the age page's yes / no on GET / POST /v1/parcels/age whether voice is on or not (PgAgeStore on
   * parcel_age_answers; absent, an in-memory store), the same store voice reads. parcelChatAgeGate (PARCEL_CHAT_AGE_GATE,
   * default true): private messages and room channel lines from an account with no answer or a no are refused, 403 AGE_GATE.
   */
  parcelAges?: AgeStore;
  parcelChatAgeGate?: boolean;
  /**
   * The dynamic farm's minimum client version (SEN-C-749, parcels/version_gate.ts): a /v1/parcels request or a rooms / social
   * upgrade from a client below it gets 426 update_required. Absent (tests, local runs) or with minimum 0, nothing is refused.
   */
  parcelGate?: ParcelVersionGate;
}

interface Regions {
  regions: { id: string; timezone: string; placement_bounds?: PlacementBounds;
    candidates: { layout_patch_id: string; revision: number }[] }[];
}

/** Nearby 列表上限：横向列表放不下更多，且越长越像在暴露整个城市的用户名单。 */
export const NEARBY_LIMIT = 20;

export async function buildApp(deps: AppDeps): Promise<FastifyInstance> {
  const app = Fastify({ logger: process.env.HTTP_LOG === '1', trustProxy: deps.trustedProxies?.length ? deps.trustedProxies : false });
  await app.register(rateLimit, { global: false });
  // 已发出的客户端登出时给没有 body 的 DELETE 也带 content-type: application/json，默认解析器回 400、
  // 会话没被撤销（C-174）。DELETE 的空 body 按没有 body 处理；其它请求仍走默认解析（空 body 照旧 400）。
  const json = app.getDefaultJsonParser('error', 'error');
  app.addContentTypeParser('application/json', { parseAs: 'string' }, (req, body: string, done) => {
    if (req.method === 'DELETE' && body.length === 0) done(null, undefined);
    else json(req, body, done);
  });
  const regions = JSON.parse(readFileSync(deps.regionsFile, 'utf8')) as Regions;
  const cities = deps.cities ?? CityCatalog.fromRegionsFile(deps.regionsFile);
  const seenBlueprints = new Set<string>();
  const ownerView = (farm: FarmRow, now: number, timezone: string) => {
    // 地理蓝图仍须存在（它决定街道与地图叠加），但农场地面属性来自 farm_plot，与它无关。
    const key = `${farm.layout_patch_id}@${farm.blueprint_revision}`;
    if (!seenBlueprints.has(key)) {
      if (!loadBlueprint(deps.blueprintDir, farm.layout_patch_id, farm.blueprint_revision))
        throw Object.assign(new Error('Farm blueprint is unavailable'), {
          statusCode: 422, code: 'BLUEPRINT_MISMATCH',
        });
      seenBlueprints.add(key);
    }
    return currentOwnerFarmView(farm, now, timezone, deps.content, deps.plot ?? plotFor(deps.content));
  };

  const auth = async (req: FastifyRequest): Promise<PlayerRow | null> => authHeader(req.headers.authorization);
  const authHeader = async (raw: string | undefined): Promise<PlayerRow | null> => {
    if (!raw?.startsWith('Bearer ')) return null;
    const p = await deps.store.playerByToken(tokenHash(raw.slice(7)), deps.now());
    // Without a guest entry (C-146) a guest's earlier token is simply not a sign-in.
    return p && deps.guestAccountsClosed && !p.user_id ? null : p;
  };
  const isGuest = (p: PlayerRow) => !p.user_id && !deps.guestWrites;
  /** Writes need an account; a guest token is authenticated but read-only. */
  const writer = async (req: FastifyRequest, reply: { code: (n: number) => { send: (b: object) => unknown } }): Promise<PlayerRow | null> => {
    const p = await auth(req);
    if (!p) { reply.code(401).send({ code: 'UNAUTHENTICATED' }); return null; }
    if (isGuest(p)) { reply.code(401).send({ code: 'LOGIN_REQUIRED' }); return null; }
    return p;
  };
  /** Realtime (farm rooms, parties, travel, voice) is for accounts only; guests are simply not authenticated there. */
  const accountAuth = async (req: FastifyRequest): Promise<PlayerRow | null> => {
    const p = await auth(req);
    return p && !isGuest(p) ? p : null;
  };

  const ponds = deps.pondCatalog ?? new PondCatalog();
  const online = deps.realtimeEnabled !== false ? registerOnline(app, { ...deps, pondCatalog: ponds, cities }, accountAuth) : null;
  app.get('/v1/ponds', async (req, reply) => {
    const region = (req.query as { region_id?: unknown }).region_id;
    const city = typeof region === 'string' ? cities.get(region) : null;
    if (!city) return reply.code(400).send({ code: 'SCHEMA' });
    return { version: 1, catalog_revision: ponds.revision, available: Boolean(online), locations: ponds.list(city.id) };
  });
  // Map directory by fixed cells ("y:x" = floor(lat / 0.5), floor(lng / 0.5)); the client asks only for
  // cells it has not cached, so panning inside the same cells costs nothing.
  app.get('/v1/ponds/cells', { config: { rateLimit: { max: 240, timeWindow: '1 minute' } } }, async (req, reply) => {
    const raw = (req.query as { cells?: unknown }).cells;
    const keys = typeof raw === 'string' && raw.length <= 400 ? [...new Set(raw.split(','))] : [];
    const parsed = keys.map(k => /^(-?\d{1,3}):(-?\d{1,3})$/.exec(k)).filter(m => m !== null) as RegExpExecArray[];
    if (!keys.length || keys.length > 25 || parsed.length !== keys.length
      || parsed.some(m => Math.abs(Number(m[1])) > 180 || Math.abs(Number(m[2])) > 360)) return reply.code(400).send({ code: 'SCHEMA' });
    reply.header('cache-control', 'public, max-age=300');
    return { version: 2, catalog_revision: ponds.revision, available: Boolean(online), cell_deg: POND_CELL_DEG,
      cells: Object.fromEntries(parsed.map(m => [m[0], ponds.cell(Number(m[1]), Number(m[2]))])) };
  });

  const installationLoginLimit = app.createRateLimit({ max: 10, timeWindow: '1 hour', keyGenerator: req => {
    const key = (req.body as { install_key?: unknown })?.install_key;
    return isValidInstallKey(key) ? 'installation:' + installKeyHmac(key, deps.pepper) : 'invalid:' + req.ip;
  } });

  // Counted before the player exists, so concurrent first sign-ins each use a unit: at most the limit of new players
  // can be created per window, never more. Narrowest first: a network over its own quota uses none of the wider ones.
  const signupLimits = { ...DEFAULT_ANONYMOUS_SIGNUP_LIMITS, ...deps.anonymousSignupLimits };
  const anonymousSignupLimits = [
    app.createRateLimit({ max: signupLimits.perNetwork, timeWindow: '1 hour', keyGenerator: req => 'network:' + networkKey(req.ip) }),
    app.createRateLimit({ max: signupLimits.perBlock, timeWindow: '1 hour', keyGenerator: req => 'block:' + blockKey(req.ip) }),
    app.createRateLimit({ max: signupLimits.total, timeWindow: '1 hour', keyGenerator: () => 'all' }),
  ];

  app.post('/v1/auth/anonymous', {
    // A shared NAT must not prevent 300 returning players from signing in together; new players per network are
    // bounded separately below (C-100).
    config: { rateLimit: { max: 600, timeWindow: '1 hour' } },
  }, async (req, reply) => {
    // C-146: no guest entry. Checked first, so a refused call creates no player, issues no token and uses no quota.
    if (deps.guestAccountsClosed) return reply.code(403).send({ code: 'GUEST_CLOSED', server_time: deps.now() });
    const quota = await installationLoginLimit(req);
    if (!quota.isAllowed && quota.isExceeded) return reply.code(429).header('retry-after', quota.ttlInSeconds).send({ code: 'RATE_LIMITED' });
    const body = req.body as { install_key?: unknown };
    if (!isValidInstallKey(body?.install_key))
      return reply.code(400).send({ code: 'SCHEMA', message: 'install_key 需为 32 位十六进制' });
    const hmac = installKeyHmac(body.install_key, deps.pepper);
    if (!await deps.store.installationKnown(hmac)) {
      for (const limit of anonymousSignupLimits) {
        const signups = await limit(req);
        if (!signups.isAllowed && signups.isExceeded)
          return reply.code(429).header('retry-after', signups.ttlInSeconds).send({ code: 'RATE_LIMITED' });
      }
    }
    const { player, token } = await deps.store.authAnonymous(hmac);
    return reply.send({ player_id: player.id, token, server_time: deps.now() });
  });

  app.delete('/v1/auth/token', async (req, reply) => {
    const raw = req.headers.authorization;
    if (!raw?.startsWith('Bearer ')) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    await deps.store.revokeToken(tokenHash(raw.slice(7)));
    return reply.send({ ok: true, server_time: deps.now() });
  });

  app.delete('/v1/auth/tokens', async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    await deps.store.revokeAllTokens(p.id);
    return reply.send({ ok: true, server_time: deps.now() });
  });

  /**
   * 换绑安装密钥。**同时需要有效 token 与当前 install_key**：只要 token 的话，拿到
   * install_key 的人可以先登录再抢先换绑，把真正的用户锁在外面（Codex 三审 V3-C2）。
   * 成功后撤销包含调用者在内的全部会话。
   */
  app.post('/v1/auth/rotate-install-key', async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    const body = req.body as { current_install_key?: unknown; new_install_key?: unknown };
    if (!isValidInstallKey(body?.current_install_key) || !isValidInstallKey(body?.new_install_key))
      return reply.code(400).send({ code: 'SCHEMA' });
    const stored = await deps.store.playerHmac(p.id);
    if (!stored || !safeEqualHex(stored, installKeyHmac(body.current_install_key, deps.pepper)))
      return reply.code(401).send({ code: 'UNAUTHENTICATED', message: 'current_install_key 不匹配' });
    await deps.store.rotateInstallKey(p.id, installKeyHmac(body.new_install_key, deps.pepper));
    await deps.store.revokeAllTokens(p.id);
    return reply.send({ ok: true, server_time: deps.now() });
  });

  /** 只给 id / timezone / candidates——名字、中心点由客户端从本地 regions.json 取（决策②）。 */
  app.get('/v1/regions', async (_req, reply) => reply.send({
    farm_placement_version: 1,
    regions: regions.regions.map(r => ({
      id: r.id, timezone: r.timezone,
      placement_bounds: r.placement_bounds,
      candidates: r.candidates.map(c => ({ layout_patch_id: c.layout_patch_id, revision: c.revision })),
    })),
    server_time: deps.now(),
  }));

  app.post('/v1/farms', async (req, reply) => {
    const p = await writer(req, reply);
    if (!p) return;
    // Geographic farms (generated from map data at the picked point) are retired (SGODOT-304 / 342).
    if ((req.body as { generation_version?: unknown } | undefined)?.generation_version !== undefined)
      return reply.code(410).send({ code: 'FARM_GENERATION_RETIRED' });
    const b = req.body as { idempotency_key?: string; region_id?: string; layout_patch_id?: string;
      blueprint_revision?: number; location?: unknown };
    if (!b?.idempotency_key || !b.region_id || !b.layout_patch_id || !Number.isInteger(b.blueprint_revision))
      return reply.code(400).send({ code: 'SCHEMA' });
    const region = regions.regions.find(r => r.id === b.region_id);
    const cand = region?.candidates.find(c => c.layout_patch_id === b.layout_patch_id);
    if (!region || !cand) return reply.code(400).send({ code: 'SCHEMA', message: '未知候选' });
    if (b.location !== undefined && !isFarmLocation(b.location))
      return reply.code(400).send({ code: 'INVALID_LOCATION', message: '位置需为有效经纬度' });
    if (b.location !== undefined && !withinPlacementBounds(b.location as FarmLocation, region.placement_bounds))
      return reply.code(422).send({ code: 'LOCATION_OUTSIDE_REGION', message: '请选择当前城市范围内的位置' });
    const location = b.location as FarmLocation | undefined;
    // 只接受 regions.json 当前 revision：旧 revision 用的是当时的 canonical 文法（V3-I2）。
    if (cand.revision !== b.blueprint_revision)
      return reply.code(422).send({ code: 'STALE_REVISION', message: `当前 revision 为 ${cand.revision}` });

    const bp = loadBlueprint(deps.blueprintDir, b.layout_patch_id, b.blueprint_revision);
    if (!bp) return reply.code(422).send({ code: 'BLUEPRINT_MISMATCH' });

    const now = deps.now();
    const hash = payloadHash({
      idempotency_key: b.idempotency_key, base_version: 0, type: 'create_farm',
      payload: { region_id: b.region_id, layout_patch_id: b.layout_patch_id, blueprint_revision: b.blueprint_revision,
        ...(location ? { location } : {}) },
    });
    const res = await deps.store.createFarm({
      ownerId: p.id, idempotencyKey: b.idempotency_key, payloadHash: hash,
      regionId: b.region_id, layoutPatchId: b.layout_patch_id, blueprintRevision: b.blueprint_revision,
      build: () => buildFarmRow(p.id, region.id, region.timezone, bp, deps, now, location),
    });
    if (res.kind === 'idempotency_mismatch')
      return reply.code(409).send({ code: 'IDEMPOTENCY_MISMATCH' });
    const effectiveNow = Math.max(qaNow(res.farm.state.qa, now), res.farm.state.clock.last_effective_now);
    return reply.code(res.kind === 'created' ? 201 : 200).send(ownerView(res.farm, effectiveNow, region.timezone));
  });

  app.get('/v1/farms/me', async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    // Guests own nothing: pre-account anonymous farms are not carried over (decision 4).
    const farm = isGuest(p) ? null : await deps.store.farmByOwner(p.id);
    if (!farm) return reply.code(404).send({ code: 'NO_FARM' });
    const tz = cities.timezone(farm.region_id);
    // 读路径同样先 clamp 成 max(采样, last) 再 derive，但**不写回**：时钟回拨时读取结果
    // 不会倒退（Codex 三审 O-I3）。
    // 读路径也要过 QA 变换，否则加速后的农场在 GET 里看到的是没加速的时间。
    const now = Math.max(qaNow(farm.state.qa, deps.now()), farm.state.clock.last_effective_now);
    return reply.send(ownerView(farm, now, tz));
  });

  app.post('/v1/farms/me/commands', async (req, reply) => {
    const p = await writer(req, reply);
    if (!p) return;
    const env = req.body as CommandEnvelope;
    if (!env?.idempotency_key || typeof env.type !== 'string' || !Number.isInteger(env.base_version))
      return reply.code(400).send({ code: 'SCHEMA' });
    if (env.payload !== undefined && (!env.payload || typeof env.payload !== 'object'
      || Array.isArray(env.payload) || Object.hasOwn(env.payload, 'type')))
      return reply.code(400).send({ code: 'SCHEMA' });
    const farm = await deps.store.farmByOwner(p.id);
    if (!farm) return reply.code(404).send({ code: 'NO_FARM' });
    if (isQaCommand(env.type) && !deps.qaPlayerIds?.has(p.id))
      return reply.code(403).send({ code: 'QA_ONLY' });

    const cmd = { ...(env.payload ?? {}), type: env.type } as Command;
    const fishingCommand = ['cast_fishing', 'hook_fishing', 'finish_fishing', 'cancel_fishing'].includes(cmd.type);
    const applyCommand = async () => {
      const result = await deps.store.applyCommand(p.id, env, cmd, () => online?.fishingPresence(p.id) ?? null);
      if (fishingCommand && (result.kind === 'applied' || result.kind === 'replayed' && result.record.outcome === 'applied')) {
        const current = await deps.store.farmByOwner(p.id);
        if (current) online?.syncFishing(current);
      }
      return result;
    };
    const out = fishingCommand && online ? await online.withFishingCommand(applyCommand) : await applyCommand();
    switch (out.kind) {
      case 'applied':
        return reply.send({ outcome: 'applied', ...(out.body as object) });
      case 'replayed': {
        // 命令日志只存 {version, events}；applied 的重放在这里用**当前**农场行重建视图。
        // 回放一份写命令时的旧快照会让客户端的整体覆盖式预测层把状态往回倒。
        const stored = (out.record.result as { version?: number; events?: unknown[] } | null) ?? {};
        if (out.record.outcome !== 'applied')
          return reply.send({ outcome: 'replayed', replayed_outcome: out.record.outcome,
            ...stored, server_time: deps.now() });
        const tz = cities.timezone(out.farm.region_id);
        const now = Math.max(qaNow(out.farm.state.qa, deps.now()), out.farm.state.clock.last_effective_now);
        return reply.send({ outcome: 'replayed', replayed_outcome: 'applied',
          ...currentOwnerFarmView(out.farm, now, tz, deps.content, deps.plot ?? plotFor(deps.content)),
          events: stored.events ?? [], server_time: deps.now() });
      }
      case 'rejected':
        return reply.code(422).send({ outcome: 'rejected', code: out.code, detail: out.detail, server_time: deps.now() });
      case 'idempotency_mismatch':
        return reply.code(409).send({ code: 'IDEMPOTENCY_MISMATCH', server_time: deps.now() });
      case 'version_conflict': {
        const tz = cities.timezone(out.farm.region_id);
        const now = Math.max(qaNow(out.farm.state.qa, deps.now()),
          out.farm.state.clock.last_effective_now);
        return reply.code(409).send({ code: 'VERSION_CONFLICT',
          ...ownerView(out.farm, now, tz) });
      }
      case 'version_mismatch':
        return reply.code(503).send({ code: 'VERSION_MISMATCH', server_time: deps.now() });
      default:
        return reply.code(404).send({ code: 'NO_FARM' });
    }
  });

  // —— G2 访问骨架（spec §7.5 四种组合）——
  app.get('/v1/nearby', async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    const regionId = cities.get(String((req.query as Record<string, unknown>).region_id ?? ''))?.id ?? '';
    if (!regionId) return reply.code(400).send({ code: 'SCHEMA' });
    const { count, farms } = await deps.store.nearby(regionId, p.id, NEARBY_LIMIT);
    return reply.send({
      region_id: regionId, count,
      entries: farms.map(f => nearbyEntry(f, avatarRef(f))),
      server_time: deps.now(),
    });
  });

  app.get('/v1/farms/:farm_id/snapshot', async (req, reply) => {
    const p = await auth(req);
    if (!p) return reply.code(401).send({ code: 'UNAUTHENTICATED' });
    const farm = await deps.store.farmById(String((req.params as Record<string, string>).farm_id));
    // 不存在与不开放都是 404：区分它们就等于告诉访客「这座农场存在但拒绝你」。
    if (!farm || (farm.visit_access !== 'anyone' && !(online && farm.owner_id !== p.id && await online.travel.canVisitFarm(p.id, farm))))
      return reply.code(404).send({ code: 'NOT_FOUND' });
    const tz = cities.timezone(farm.region_id);
    const real = deps.now();
    // 槽按真实墙钟切：快照节流是给访客看的节奏，与主人的 QA 时钟无关。
    const slot = snapshotSlot(real);
    // body 里**不放** taken_at / revision（都传 0）：Store 用 body 判「内容有没有变」，
    // 时间戳进了 body 就每槽都"变了"，revision 会跟着槽号一路涨。
    const snap = await deps.store.snapshotGetOrCreate(farm.id, slot,
      current => visitorSnapshot(current, derive(current.state,
        Math.max(qaNow(current.state.qa, real), current.state.clock.last_effective_now), tz, deps.content), 0, 0, undefined, avatarRef(current)));
    const current = snap.farm;
    if (current.visit_access !== 'anyone' && !(online && current.owner_id !== p.id && await online.travel.canVisitFarm(p.id, current)))
      return reply.code(404).send({ code: 'NOT_FOUND' });
    // Location privacy takes effect immediately, including a cached snapshot from this time slot.
    const body = { ...snap.body } as Record<string, unknown>;
    delete body.region_id;
    delete body.location;
    return reply.send({
      ...body,
      ...(current.location_visible ? { region_id: current.region_id, ...(current.location ? { location: current.location } : {}) } : {}),
      snapshot_revision: snap.revision, snapshot_taken_at: snap.taken_at, server_time: real,
    });
  });

  // C-397: abandoning a parcel sends its visitors away at once (parcelVisits is set below, before any request arrives);
  // C-399: the former owner too, if it stands in that farm room.
  // SEN-C-749: the minimum version first, so a refused client reaches no parcel route, sign-in check or limit.
  if (deps.parcels && deps.parcelGate) registerParcelGate(app, deps.parcelGate);
  if (deps.parcels) registerParcelRoutes(app, { ...deps.parcels, now: deps.now, analytics: deps.analytics,
    abandoned: (playerId, parcel) => parcelVisits?.abandoned(playerId, parcel),
    plotAbandoned: (playerId, parcel) => parcelVisits?.plotGone(playerId, parcel),
    // SEN-C-509: parts bought while in a room may be worn there at once (parcelOnline is set below, before any request).
    partsBought: (playerId, parts) => parcelOnline?.bought(playerId, parts) }, { auth, writer });
  // C-526: the chat terms a player agreed to (time and version), kept per player so a new device does not ask again. Every
  // path that sends a chat message (C-523's direct messages, C-529's room channel) asks chatTerms.check first and refuses
  // with 403 TERMS_REQUIRED without the current version agreed. Accounts only, as chat itself.
  const chatTerms = deps.parcels ? new ChatTerms(deps.parcelChatTerms ?? new MemoryChatTermsStore(), deps.chatTerms ?? DEFAULT_CHAT_TERMS, deps.now) : null;
  if (chatTerms) registerChatTerms(app, chatTerms, accountAuth);
  // SEN-C-720: the age page's answer kept with the account, voice on or off; every path that sends a chat message asks
  // parcelAges.check before the terms and refuses with 403 AGE_GATE without a yes. Voice reads the same store.
  const parcelAges = deps.parcels ? new ParcelAges(deps.parcelAges ?? new MemoryAgeStore(), deps.parcelChatAgeGate ?? true, deps.now,
    line => app.log.warn(line)) : null;
  if (parcelAges) registerParcelAges(app, parcelAges, accountAuth);
  // C-326: accounts only, as the Journey rooms (a guest token is not signed in there); the name tag is the nickname.
  let parcelOnline: ParcelOnline | null = null;
  // C-330: a Block hides two players from each other in every room (the hub's hides); Report keeps a fixed reason.
  let parcelSafety: ParcelSafety | null = null;
  // C-390: farm visits, a room per parcel (df-farm:…) and a read-only view; the "allow visits" setting.
  let parcelVisits: ParcelVisits | null = null;
  // C-521: what every chat message passes first (mute, length, repeat, rate, filter); C-523 and C-529 send through it.
  let parcelChat: ChatGuard | null = null;
  // SEN-C-522: friends (a request from the room, the other accepts); a Block ends the friendship. Only with parcelFriendsOn (SEN-C-551).
  let parcelFriends: ParcelFriends | null = null;
  // SEN-C-523: the social connection (presence, private messages between friends, unread counts).
  let parcelSocial: ParcelSocial | null = null;
  // SEN-C-541: friend teams and their voice grants (only with DF_VOICE and the social connection).
  let voiceTeams: VoiceTeams | null = null;
  if (deps.parcelOnline && deps.realtimeEnabled !== false) {
    // SEN-C-654: the room channels follow the friends switch too. Off, every room (the pier, the Travel Post, farm visits) is
    // treated as having no channel, whatever the room table says: joined does not carry chat: true, say answers CHAT_CLOSED
    // and the report reason offensive_message is refused (below). The chat terms routes stay. On, the room table decides.
    const online = roomChannels(deps.parcelOnline, deps.parcelFriendsOn === true);
    // Without PostgreSQL the names come from the sign-ins this process saw (a Block needs the two in one room).
    const seen = new Map<string, string | null>();
    parcelSafety = new ParcelSafety(deps.parcelSafety ?? new MemorySafetyStore(async id => seen.get(id) ?? null), deps.now);
    parcelSafety.seen = (id, name) => seen.set(id, name);
    parcelChat = new ChatGuard({ filter: new ChatFilter(deps.chat?.blocklist ?? defaultChatBlocklist(), deps.chat?.filter),
      mutes: deps.chat?.mutes ?? new MemoryChatMuteStore(async id => seen.get(id) ?? null), limits: deps.chat?.limits, now: deps.now });
    parcelSafety.autoMute = { mutes: parcelChat.mutes, config: { ...CHAT_DEFAULTS.autoMute, ...deps.chat?.autoMute } };
    if (deps.parcels) parcelVisits = new ParcelVisits({ parcels: deps.parcels.store, store: deps.parcelVisits ?? new MemoryVisitStore(),
      rules: deps.parcels.rules, config: online.farm ?? DEFAULT_FARM_ROOM, safety: parcelSafety, now: deps.now });
    const safetyStore = parcelSafety.store;
    // offensive_message: only with friends on (private messages, the room channels); off, no chat at all, refused (SEN-C-551, SEN-C-654)
    if (!deps.parcelFriendsOn) parcelSafety.reasons = REPORT_REASONS.filter(r => r !== 'offensive_message');
    if (deps.parcelFriendsOn) parcelFriends = new ParcelFriends(deps.parcelFriends ?? new MemoryFriendStore(async (a, b) => (await safetyStore.hiddenWith(a)).includes(b)),
      { safety: parcelSafety, now: deps.now, ...(deps.parcelFriendLimits ? { limits: deps.parcelFriendLimits } : {}) });
    // SEN-C-523: messages are between friends only, so the social connection exists only with friends on (SEN-C-551).
    if (parcelFriends) {
      const friends = parcelFriends;
      const friendStore = friends.store;
      parcelSocial = new ParcelSocial({
        store: deps.parcelSocial ?? new MemorySocialStore(async (a, b) => (await friendStore.friendIds(a)).includes(b)),
        friends, safety: parcelSafety, chat: parcelChat, ...(chatTerms ? { terms: chatTerms } : {}), ...(parcelAges ? { age: parcelAges } : {}),
        now: deps.now,
        account: async raw => { const p = await authHeader(raw); return p && !isGuest(p) ? p : null; },
        ...deps.parcelSocialOptions, log: line => app.log.warn(line), ...(deps.parcelGate ? { gate: deps.parcelGate } : {}) });
      parcelSocial.watch(friends);
    }
    const social = parcelSocial;
    parcelOnline = registerParcelOnline(app, {
      // SEN-C-509: the pack parts a player bought (SEN-C-507's parts_bought) are taken from them in the rooms; others' are not.
      config: online, appearances: new AppearanceCatalog(deps.regionsFile, undefined, true),
      ...(deps.parcels ? { owned: async (p: PlayerRow) => Object.keys(partsBoughtOf((await deps.parcels!.store.mine(p.id))?.farm.parts_bought)) } : {}),
      account: async raw => { const p = await authHeader(raw); return p && !isGuest(p) ? p : null; },
      nameOf: async p => p.user_id ? (await deps.store.userById(p.user_id))?.display_name ?? null : null,
      safety: parcelSafety!,
      ...(parcelVisits ? { visits: parcelVisits } : {}),
      ...(parcelFriends ? { friends: parcelFriends } : {}),
      ...(social ? { moved: (player: string) => social.moved(player) } : {}),
      // SEN-C-529: the room channel, through the same checks as private messages (the room table opens it per room)
      chat: parcelChat,
      // SEN-C-557: and the chat terms first, as private messages (C-526)
      ...(chatTerms ? { terms: chatTerms } : {}),
      // SEN-C-720: and the age before them, as private messages
      ...(parcelAges ? { age: parcelAges } : {}),
      // SEN-C-749: the same minimum version as the parcel routes
      ...(deps.parcelGate ? { gate: deps.parcelGate } : {}),
    });
    social?.attach(parcelOnline.rooms, parcelVisits ?? undefined);
    // SEN-C-782: a no kept mid-session (either age route) takes the room channel from that player's connection at once
    if (parcelAges) {
      const online = parcelOnline;
      parcelAges.answered = (player, stored) => online.ageAnswered(player, stored);
    }
    if (social && parcelFriends && deps.dfVoice) {
      const bans = deps.parcelVoiceBans ?? new MemoryChatMuteStore(async id => seen.get(id) ?? null);
      const teams = new VoiceTeams({ friends: parcelFriends, safety: parcelSafety, social, bans, ages: parcelAges?.store ?? deps.parcelAges ?? new MemoryAgeStore(),
        ...(chatTerms ? { terms: chatTerms } : {}), store: deps.store, config: deps.dfVoice, now: deps.now,
        ...(deps.dfVoiceMedia ? { media: deps.dfVoiceMedia } : {}), ...(deps.dfVoiceLimits ? { limits: deps.dfVoiceLimits } : {}),
        log: line => app.log.warn(line) });
      social.onlineChanged = (player, on) => teams.onlineChanged(player, on);
      // SEN-C-720: a no kept through /v1/parcels/age takes the player out of the team, as one through /v1/parcels/voice/age
      if (parcelAges) {
        const rooms = parcelAges.answered;
        // SEN-C-785: each hook's failure is its own (logged): a room lookup that fails does not skip the voice leave and revoke
        const each = (what: string, run: () => Promise<void> | undefined) => Promise.resolve().then(run)
          .catch(e => app.log.warn(`age answer ${what} hook failed: ${(e as Error).message}`));
        parcelAges.answered = async (player, stored) => {
          await Promise.all([each('room', () => rooms?.(player, stored)), each('voice', () => teams.ageAnswered(player, stored))]);
        };
        teams.ageStored = (player, stored) => parcelOnline!.ageAnswered(player, stored);
      }
      // A Block between two teammates splits them (after the rooms' own hook: visits, friends).
      const roomBlocked = parcelSafety.blocked;
      parcelSafety.blocked = async (a, b) => { await roomBlocked?.(a, b); await teams.blocked(a, b); };
      if (deps.dfVoice.autoBanReporters > 0) parcelSafety.autoVoiceBan = { bans,
        config: { ...VOICE_TEAM_DEFAULTS.auto_ban, reporters: deps.dfVoice.autoBanReporters }, banned: player => teams.banned(player) };
      teams.start();
      voiceTeams = teams;
    }
    if (!voiceTeams) parcelSafety.reasons = parcelSafety.reasons.filter(r => r !== 'offensive_voice');
    // SEN-C-581: a mute placed or lifted mid-session reaches the connected clients (the room channel's pill, the chat's field)
    const hub = parcelOnline.hub;
    const muteWatch = new MuteWatch(parcelChat.mutes, deps.now, () => [...hub.chatPlayers(), ...(social?.players() ?? [])],
      (player, until) => { hub.chatMute(player, until); social?.tell(player, { t: 'chat_mute', until }); }, line => app.log.warn(line),
      deps.chat?.watchMs);
    parcelSafety.muted = (player, until) => muteWatch.muted(player, until);
    // SEN-C-590: and what the clients were told elsewhere (MUTED, joined, the social hello), so lifting it is told too
    parcelChat.onTold = (player, until) => muteWatch.noted(player, until);
    app.addHook('onClose', async () => muteWatch.close());
    registerParcelSafety(app, parcelSafety, accountAuth);
    if (parcelFriends) registerParcelFriends(app, parcelFriends, accountAuth);
    if (parcelVisits) registerParcelVisits(app, parcelVisits, { account: accountAuth, player: auth });
    if (social) registerParcelSocial(app, social, accountAuth);
  }
  // SEN-C-541: without DF_VOICE every /v1/parcels/voice/* answers 503 VOICE_UNAVAILABLE.
  if (deps.parcels) registerVoiceTeams(app, voiceTeams, accountAuth);

  registerAccounts(app, {
    store: deps.store, pepper: deps.pepper, now: deps.now, mailer: deps.mailer ?? createLogMailer(),
    qaEmailDomain: deps.qaEmailDomain, qaEmailCode: deps.qaEmailCode, apple: deps.apple, appleRevoker: deps.appleRevoker, google: deps.google,
    signupClosed: deps.signupClosed, limits: deps.accountLimits, avatarLimits: deps.avatarLimits, analytics: deps.analytics,
    nameBlocklist: deps.nameBlocklist, voiceChat: voiceTeams !== null,
    // The parcel rooms and chat close first; the party and team voice revokes then run side by side, each waited for at
    // most voiceRevokeWaitMs before the reply, the rest in the background (SEN-C-618).
    closeSessions: async playerId => {
      parcelOnline?.closePlayer(playerId); parcelSocial?.closePlayer(playerId);
      await Promise.all([online?.closePlayer(playerId), voiceTeams && waitForRevoke(voiceTeams.signedOut(playerId),
        deps.voiceRevokeWaitMs ?? VOICE_REVOKE_WAIT_MS, `voice team sign-out for ${playerId}`, line => app.log.warn(line))]);
    },
    beforeDelete: async playerId => { await online?.forgetPlayer(playerId); },
    // C-342: the memory parcel store has no foreign key to cascade from, so it forgets the claim here (PostgreSQL already did).
    afterDelete: async playerId => {
      await deps.parcels?.store.forgetPlayer?.(playerId); await parcelSafety?.forget(playerId); await parcelVisits?.forget(playerId);
      await parcelChat?.forget(playerId);
      await parcelFriends?.forget(playerId);
      await parcelSocial?.forget(playerId);
      await voiceTeams?.forget(playerId);
      await chatTerms?.forget(playerId);
      await parcelAges?.forget(playerId);
    },
    // C-396: a saved nickname reaches the others in the player's dynamic farm room at once (their tag), no reconnect.
    renamed: async (playerId, name) => { parcelOnline?.renamed(playerId, name); },
  }, auth);

  // —— 全球城市（SGODOT-136 B0）：公开目录数据，不要求登录。 ——
  app.get('/v1/cities', { config: { rateLimit: { max: 600, timeWindow: '1 minute' } } }, async (_req, reply) => {
    const counts = await deps.store.cityFarmCounts();
    const seen = new Set<string>();
    const list = [];
    for (const c of cities.curatedCities()) { seen.add(c.id); list.push(cityView(c, counts.get(c.id) ?? 0)); }
    const popular = [...counts.entries()].filter(([id, n]) => n > 0 && !seen.has(id)).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
    for (const [id, n] of popular.slice(0, 50)) { const c = cities.get(id); if (c) list.push(cityView(c, n)); }
    return reply.send({ cities: list, server_time: deps.now() });
  });
  app.get('/v1/cities/search', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, async (req, reply) => {
    const q = (req.query as { q?: unknown }).q;
    if (typeof q !== 'string' || q.length > 64) return reply.code(400).send({ code: 'SCHEMA' });
    return reply.send({ cities: cities.search(q).map(c => cityView(c)), server_time: deps.now() });
  });
  app.get('/v1/cities/suggest', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (req, reply) => {
    let city = null;
    try {
      const point = deps.ipLocator ? await deps.ipLocator(req.ip) : null;
      city = point ? cities.resolve(point) : null;
    } catch { city = null; }
    return reply.send({ city: city ? cityView(city) : null, source: city ? 'ip' : 'none', server_time: deps.now() });
  });
  app.post('/v1/cities/resolve', { config: { rateLimit: { max: 120, timeWindow: '1 minute' } } }, async (req, reply) => {
    const body = req.body as { location?: unknown } | undefined;
    if (!isFarmLocation(body?.location)) return reply.code(400).send({ code: 'INVALID_LOCATION' });
    const city = cities.resolve(body.location);
    if (!city) return reply.code(404).send({ code: 'NO_CITY', server_time: deps.now() });
    return reply.send({ city: cityView(city), server_time: deps.now() });
  });
  app.get('/v1/cities/:city_id', async (req, reply) => {
    const city = cities.get(String((req.params as Record<string, string>).city_id));
    if (!city) return reply.code(404).send({ code: 'NOT_FOUND', server_time: deps.now() });
    const count = (await deps.store.cityFarmCounts()).get(city.id) ?? 0;
    return reply.send({ city: cityView(city, count), server_time: deps.now() });
  });

  // Upgrades nobody serves (C-326: the Journey gateway answers its own path only, the dynamic farm rooms theirs).
  const upgradePaths = new Set([...(online ? ['/v1/online'] : []), ...(parcelOnline ? [PARCEL_ONLINE_PATH] : []), ...(parcelSocial ? [SOCIAL_PATH] : [])]);
  app.server.on('upgrade', (req, socket) => {
    if (!upgradePaths.has(req.url?.split('?')[0] ?? '')) socket.end('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
  });

  app.get('/v1/healthz', async (_req, reply) => reply.send({
    ok: true, db: true, git_sha: deps.gitSha ?? 'dev',
    content_version: deps.contentVersion, domain_version: DOMAIN_VERSION,
    // SEN-C-749: the dynamic farm's minimum client version in force (0: off) and its download url, for ops.sh gate to see the
    // server took a change
    ...(deps.parcelGate ? dfGateHealth(deps.parcelGate) : {}),
    server_time: deps.now(),
  }));

  return app;
}


export function loadBlueprint(dir: string, id: string, rev: number) {
  try {
    const file = path.join(dir, id, `r${rev}`, 'farm_blueprint.json');
    const bp = parseBlueprint(JSON.parse(readFileSync(file, 'utf8')));
    // 校验先于 checksum：checksum 只证明没被改过，不证明合法。
    if (validate(bp).length > 0) return null;
    return bp;
  } catch {
    return null;
  }
}

function buildFarmRow(
  ownerId: string, regionId: string, timezone: string,
  bp: ReturnType<typeof parseBlueprint>, deps: AppDeps, now: number,
  location?: FarmLocation,
): FarmRow {
  let state = initialFarmState(deps.content, deps.plot ?? plotFor(deps.content), timezone, now);
  if (!deps.legacyGameplay && !deps.qaPlayerIds?.has(ownerId)) {
    state = startJourney(state, deps.content);
    ensureBag(state, deps.content);
  }
  return {
    id: cryptoRandomId(), owner_id: ownerId, region_id: regionId,
    layout_patch_id: bp.layout_patch_id, blueprint_revision: bp.revision,
    ...(location ? { location } : {}),
    version: 0, location_visible: true, visit_access: 'only_me', state,
  };
}

/** 农场地面来自 farm_plot.json，与地理蓝图无关；后者仍负责街道、地图叠加与选城。 */
export function plotFor(content: Content, layoutId?: string): PlotLayout {
  return loadPlot(content.farm_plot, layoutId);
}

const cryptoRandomId = (): string => randomUUID();

export { contentVersion, loadContent };
