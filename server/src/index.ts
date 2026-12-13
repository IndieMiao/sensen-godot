/** 进程入口：读 env → 迁移 → 起 server。 */
import type { PlotLayout } from './domain/plot.js';
import path from 'node:path';
import pg from 'pg';
import { buildApp, loadBlueprint, plotFor } from './http/app.js';
import { PgStore } from './db/pg_store.js';
import { migrate } from './db/migrate.js';
import { trimLivestockOnce } from './parcels/livestock_trim.js';
import { contentVersion, loadContent } from './domain/content.js';
import type { Ctx } from './domain/reducer.js';
import { PRESET_SPECS, buildPresetFarm, presetHmac } from './domain/presets.js';
import { voiceConfig } from './realtime/voice.js';
import { CityCatalog } from './geography/cities.js';
import { createMmdbIpLocator, type IpLocator } from './geography/ip_locator.js';
import { mailerFromEnv } from './accounts/mailer.js';
import { appleJwksFetcher } from './accounts/apple_token.js';
import { appleRevokerFromEnv } from './accounts/apple_revoke.js';
import { googleClientIdsFromEnv, googleIdJwksFetcher } from './accounts/google_token.js';
import { CachedJwks } from './accounts/firebase_token.js';
import { PgParcelStore } from './parcels/pg_store.js';
import { loadPublishedRules } from './parcels/rules.js';
import { parcelDebugCoinsFromEnv, parcelGuestWritesFromEnv, parcelReselectFromEnv } from './parcels/routes.js';
import { parcelIdleDaysFromEnv, scheduleIdleReclaim } from './parcels/reclaim.js';
import { loadStarterZones, starterZoneSwitchFromEnv } from './parcels/starter_zone.js';
import { loadParcelDatasets, ParcelGeometrySource } from './parcels/geometry.js';
import { loadYardRecipe } from './parcels/yard.js';
import { WardrobeCatalog } from './parcels/wardrobe.js';
import { signupClosedFromEnv } from './accounts/routes.js';
import { anonymousSignupLimitsFromEnv, guestAccountsClosedFromEnv } from './http/signup_limits.js';
import { accountLimitsFromEnv } from './accounts/limits.js';
import { DEFAULT_NAME_BLOCKLIST, loadNameBlocklist } from './accounts/name_filter.js';
import { createAnalytics, mixpanelConfigFromEnv } from './analytics/mixpanel.js';
import { loadParcelOnline, parcelOnlineFromEnv, roomChatLog } from './parcels/online.js';
import { packPartsFromEnv } from './p0/online/appearance.js';
import { AppearanceCatalog } from './realtime/appearance.js';
import { PgSafetyStore, reportRetentionFromEnv, schedulePurge, scheduleReportPurge } from './parcels/safety.js';
import { DEFAULT_CHAT_BLOCKLIST, chatContactsFromEnv, loadChatBlocklist } from './parcels/chat_filter.js';
import { PgChatMuteStore, autoMuteReportersFromEnv } from './parcels/chat_safety.js';
import { PgFriendStore, friendLimitsFromEnv, parcelFriendsFromEnv, scheduleFriendPurge } from './parcels/friends.js';
import { PgSocialStore, scheduleDmPurge, socialFromEnv } from './parcels/social.js';
import { PgVisitStore } from './parcels/visits.js';
import { chatTermsFromEnv, PgChatTermsStore, VOICE_CHAT_TERMS_VERSION } from './parcels/chat_terms.js';
import { chatAgeGateFromEnv, PgAgeStore } from './parcels/age.js';
import { dfVoiceFromEnv } from './parcels/voice_team.js';
import { ParcelVersionGate } from './parcels/version_gate.js';

const need = (k: string): string => {
  const v = process.env[k];
  if (!v) { console.error(`缺少环境变量 ${k}`); process.exit(1); }
  return v;
};

const signupClosed = signupClosedFromEnv(process.env);
if (signupClosed === null) { console.error('ACCOUNT_SIGNUP 只能是 open 或 closed'); process.exit(1); }
const parcelGuestWrites = parcelGuestWritesFromEnv(process.env);
if (parcelGuestWrites === null) { console.error('PARCEL_GUEST_WRITES 只能是 0 或 1'); process.exit(1); }
const parcelIdleDays = parcelIdleDaysFromEnv(process.env);
if (parcelIdleDays === null) { console.error('PARCEL_IDLE_RECLAIM_DAYS 只能是 0–3650 的整数'); process.exit(1); }
const starterZoneSwitch = starterZoneSwitchFromEnv(process.env);
if (starterZoneSwitch === null) { console.error('PARCEL_STARTER_ZONE 只能是 0 或 1（不设则按配置文件）'); process.exit(1); }
const anonymousSignupLimits = anonymousSignupLimitsFromEnv(process.env);
if ('invalid' in anonymousSignupLimits) { console.error(`${anonymousSignupLimits.invalid} 只能是 1–1000000 的整数`); process.exit(1); }
const parcelOnlineOn = parcelOnlineFromEnv(process.env);
if (parcelOnlineOn === null) { console.error('PARCEL_ONLINE 只能是 0 或 1（不设为开）'); process.exit(1); }
if (packPartsFromEnv(process.env) === null) { console.error('APPEARANCE_PACK_PARTS 只能是 0 或 1（不设为关）'); process.exit(1); }
const reportRetentionDays = reportRetentionFromEnv(process.env);
if (reportRetentionDays === null) { console.error('PARCEL_REPORT_RETENTION_DAYS 只能是 0–3650 的整数（不设为 365，0 = 不删）'); process.exit(1); }
const friendLimits = friendLimitsFromEnv(process.env);
if (typeof friendLimits === 'string') { console.error(friendLimits); process.exit(1); }
const parcelFriendsOn = parcelFriendsFromEnv(process.env);
if (parcelFriendsOn === null) { console.error('PARCEL_FRIENDS 只能是 0 或 1（不设为关）'); process.exit(1); }
const social = socialFromEnv(process.env);
if (typeof social === 'string') { console.error(social); process.exit(1); }
// Friend-team voice (SEN-C-541): DF_VOICE and DF_LIVEKIT_* / DF_VOICE_*, separate from Journey's LIVEKIT_* (pinned empty in
// production). Off unless DF_VOICE=1; it needs friends and the social connection (PARCEL_FRIENDS=1) and the rooms.
const dfVoice = dfVoiceFromEnv(process.env);
if (typeof dfVoice === 'string') { console.error(dfVoice); process.exit(1); }
if (dfVoice && (!parcelFriendsOn || !parcelOnlineOn)) { console.error('DF_VOICE 要和 PARCEL_FRIENDS=1、PARCEL_ONLINE 一起开（组队只在好友之间，推送走社交连接）'); process.exit(1); }
// Chat terms (C-526): the terms that cover voice (version 2, SEN-C-559) go live with voice, so DF_VOICE=1 moves the default to 2.
// SEN-C-720: private messages and room chat ask the server's age answer too (PARCEL_CHAT_AGE_GATE, default on)
const chatAgeGate = chatAgeGateFromEnv(process.env);
if (chatAgeGate === null) { console.error('PARCEL_CHAT_AGE_GATE 只能是 0 或 1（不设为开）'); process.exit(1); }
const chatTerms = chatTermsFromEnv(process.env, Boolean(dfVoice));
if (chatTerms === null) { console.error(`CHAT_TERMS_VERSION 只能是 1–9999 的整数（不设为 1；开语音时不设为 ${VOICE_CHAT_TERMS_VERSION}，也不能比它低），CHAT_TERMS_URL 只能是空或 https 地址`); process.exit(1); }
const guestAccountsClosed = guestAccountsClosedFromEnv(process.env);
if (guestAccountsClosed === null) { console.error('GUEST_ACCOUNTS 只能是 open 或 closed'); process.exit(1); }
const accountLimits = accountLimitsFromEnv(process.env);
if ('invalid' in accountLimits) { console.error(`${accountLimits.invalid} 只能是 1–1000000 的整数`); process.exit(1); }
// The dynamic farm's minimum client version (SEN-C-749): DF_MIN_VERSION / DF_UPDATE_URL are the floor, DF_GATE_FILE (ops.sh gate)
// changes them at run time without a restart. A minimum without a download url is not enforced: said loudly at start.
if (process.env.DF_MIN_VERSION && !/^\d+$/.test(process.env.DF_MIN_VERSION)) { console.error('DF_MIN_VERSION 只能是不小于 0 的整数（不设为 0，关）'); process.exit(1); }
const parcelGate = new ParcelVersionGate(process.env.DF_GATE_FILE || undefined, process.env);
if (parcelGate.loadError) console.log(JSON.stringify({ warn: 'df_gate_file_unreadable', error: parcelGate.loadError.slice(0, 200) }));
if (parcelGate.ignoredFields.length > 0) console.log(JSON.stringify({ warn: 'df_gate_file_field_ignored', fields: parcelGate.ignoredFields }));
{
  const g = parcelGate.state();
  if (g.min_version > 0 && !g.update_on) console.log(JSON.stringify({ warn: 'df_min_version_without_update_url', min_version: g.min_version }));
}
// Product analytics (C-203): off unless MIXPANEL_PROJECT_TOKEN and MIXPANEL_API_HOST are both set; MIXPANEL_GDPR_TOKEN adds deletion (C-205).
const mixpanel = mixpanelConfigFromEnv(process.env);
if (mixpanel && 'invalid' in mixpanel) { console.error(mixpanel.invalid); process.exit(1); }

// Nickname blocklist (C-332): NAME_BLOCKLIST_FILE replaces server/data/name_blocklist.txt. An unreadable file stops the start.
const nameBlocklistFile = process.env.NAME_BLOCKLIST_FILE || DEFAULT_NAME_BLOCKLIST;
let nameBlocklist;
try { nameBlocklist = loadNameBlocklist(nameBlocklistFile); }
catch (error) { console.error(`昵称词表读取失败 ${nameBlocklistFile}：${(error as Error).message}`); process.exit(1); }
// Chat (C-521): CHAT_BLOCKLIST_FILE replaces server/data/chat_blocklist.txt, an unreadable file stops the start; CHAT_BLOCK_CONTACTS=0
// lets links, email addresses and long digit runs through; CHAT_AUTO_MUTE_REPORTERS (default 3, 0 = off) mutes after that many reporters.
const chatBlocklistFile = process.env.CHAT_BLOCKLIST_FILE || DEFAULT_CHAT_BLOCKLIST;
let chatBlocklist;
try { chatBlocklist = loadChatBlocklist(chatBlocklistFile); }
catch (error) { console.error(`聊天词表读取失败 ${chatBlocklistFile}：${(error as Error).message}`); process.exit(1); }
const chatContacts = chatContactsFromEnv(process.env);
if (chatContacts === null) { console.error('CHAT_BLOCK_CONTACTS 只能是 0 或 1（不设为 1）'); process.exit(1); }
const chatAutoMuteReporters = autoMuteReportersFromEnv(process.env);
if (chatAutoMuteReporters === null) { console.error('CHAT_AUTO_MUTE_REPORTERS 只能是 0–100 的整数（不设为 3，0 = 不自动禁言）'); process.exit(1); }

const ROOT = process.env.ASSET_ROOT ?? path.resolve(process.cwd(), '..');
const CONTENT_DIR = path.join(ROOT, 'assets', 'farm', 'data');
const BLUEPRINT_DIR = path.join(ROOT, 'assets', 'blueprints');
// C-130: the starter zone file must parse, or the server does not start (a broken file must not silently open the
// whole city or refuse every claim).
const starterZones = loadStarterZones(CONTENT_DIR, starterZoneSwitch);
// C-37: the server checks claims, buildings, tilling and outer gathering against the parcel geometry of the hosted
// datasets (dynamic_farm_datasets.json pins each dataset's address and client-manifest SHA-256). The file must parse and
// cover every dataset of dynamic_farm.json, or the server does not start.
// C-750: the same file, as read, is what clients download (GET /v1/parcels/rules) with its SHA-256 as the version; the
// server judges by these rules whatever a client has.
const { rules: parcelRules, published: parcelRulesPublished } = loadPublishedRules(CONTENT_DIR);
console.log(`parcel rules version=${parcelRulesPublished.version.slice(0, 12)}`);
const parcelGeometry = new ParcelGeometrySource(loadParcelDatasets(CONTENT_DIR, parcelRules), { log: line => console.log(line) });
parcelGeometry.warm();
// C-354: the server lays out each yard's own props from that geometry (dynamic_farm_yard.json: the client's recipe and
// model sizes); the file must parse, or the server does not start.
const parcelYardRecipe = loadYardRecipe(CONTENT_DIR);
// SEN-C-507: the parts a player may wear (assets/avatar) and the parts on sale (dynamic_farm.json wardrobe.prices): each part
// on sale must be a wearable pack part (the builtin ones are free), or the server does not start.
const parcelWardrobe = WardrobeCatalog.load(path.join(ROOT, 'assets', 'avatar'));
parcelWardrobe.check(parcelRules.wardrobe);
console.log(`wardrobe builtin=${parcelWardrobe.builtin.size} on_sale=${Object.keys(parcelRules.wardrobe?.prices ?? {}).length}`);

// C-326: the dynamic farm rooms' table (dynamic_farm.json `online`) must parse, or the server does not start.
const parcelOnline = parcelOnlineOn ? loadParcelOnline(CONTENT_DIR) : undefined;
// SEN-C-469: the NPC-only parts the rooms refuse a player; 0 means the image left assets/avatar/npc_only.json out.
console.log(`appearance npc_only=${new AppearanceCatalog(path.join(CONTENT_DIR, 'regions.json')).npcOnly}`);

const content = loadContent(CONTENT_DIR);
const cv = contentVersion(CONTENT_DIR);

const regions = JSON.parse(
  await import('node:fs').then(fs => fs.readFileSync(path.join(CONTENT_DIR, 'regions.json'), 'utf8')),
) as { regions: { id: string; timezone: string; candidates: { layout_patch_id: string; revision: number }[] }[] };

// 启动时校验全部在架蓝图；任一不过直接退出（spec §5.2），不带病上线。
// 蓝图只负责街道与地图叠加；农场地面属性来自 content.farm_plot。
const shippedBlueprints = new Set<string>();
for (const r of regions.regions)
  for (const c of r.candidates) {
    if (!loadBlueprint(BLUEPRINT_DIR, c.layout_patch_id, c.revision)) {
      console.error(`蓝图校验失败 ${c.layout_patch_id} r${c.revision}`); process.exit(1);
    }
    shippedBlueprints.add(`${c.layout_patch_id}@${c.revision}`);
  }
const plot = plotFor(content);
const cities = CityCatalog.fromRegionsFile(path.join(CONTENT_DIR, 'regions.json'));
let ipLocator: IpLocator | undefined;
if (process.env.IP_CITY_DB) {
  try { ipLocator = await createMmdbIpLocator(process.env.IP_CITY_DB); }
  catch (error) { console.warn(`IP 城市库不可用，选城页不给默认城市：${(error as Error).message}`); }
}

const pool = new pg.Pool({ connectionString: need('DATABASE_URL'), max: 10 });
await migrate(pool);
// SEN-C-600：老存档每栋养殖建筑只留一只动物；只跑一次（data_migrations），listen 之前做完。
{
  const trimmed = await trimLivestockOnce(pool, Date.now());
  if (trimmed.applied) console.log(`livestock trim (SEN-C-600): ${trimmed.parcels} parcel(s), ${trimmed.buildings} building(s), `
    + `${trimmed.animals} animal(s) and ${trimmed.drops} pending product(s) removed`);
}

const store = new PgStore({
  pool, content, contentVersion: cv,
  timezone: id => cities.timezone(id),
  plot,
  now: () => Date.now(),
});

// 预置访客农场：幂等播种（PRD §8.4）。缺蓝图就跳过那一座并告警，不阻塞启动。
for (const spec of PRESET_SPECS) {
  const tz = regions.regions.find(r => r.id === spec.region)?.timezone;
  if (!shippedBlueprints.has(`${spec.layout}@${spec.revision}`) || !tz) {
    console.warn(`预置农场 ${spec.layout} 缺蓝图或地区，跳过`); continue;
  }
  await store.ensureSystemFarm(presetHmac(spec.id ?? spec.layout), buildPresetFarm(spec, plot, content, tz, Date.now()));
}

/** APPLE_BUNDLE_IDS lists the iOS bundle ids allowed as token audience; empty turns Apple sign-in off. */
function appleConfig() {
  const audiences = (process.env.APPLE_BUNDLE_IDS ?? 'app.gensen.maps').split(',').map(v => v.trim()).filter(Boolean);
  if (!audiences.length) return undefined;
  const jwks = new CachedJwks(appleJwksFetcher(), () => Date.now());
  return { audiences, keys: jwks.keys, refreshKeys: jwks.refresh };
}

/** GOOGLE_CLIENT_IDS lists the OAuth Web client ids Android asks tokens for; empty turns Google sign-in off. */
function googleConfig() {
  const audiences = googleClientIdsFromEnv();
  if (!audiences.length) return undefined;
  const jwks = new CachedJwks(googleIdJwksFetcher(), () => Date.now());
  return { audiences, keys: jwks.keys, refreshKeys: jwks.refresh };
}

const parcelStore = new PgParcelStore(pool);
const safetyStore = new PgSafetyStore(pool);
const chatMutes = new PgChatMuteStore(pool);
const friendStore = new PgFriendStore(pool);
const socialStore = new PgSocialStore(pool);
const voiceBans = new PgChatMuteStore(pool, 'parcel_voice_bans');
const analytics = createAnalytics(mixpanel);
const app = await buildApp({
  store, content, contentVersion: cv,
  blueprintDir: BLUEPRINT_DIR, regionsFile: path.join(CONTENT_DIR, 'regions.json'),
  pepper: need('TOKEN_PEPPER'), now: () => Date.now(),
  plot,
  gitSha: process.env.GIT_SHA,
  trustedProxies: (process.env.TRUSTED_PROXIES ?? '').split(',').map(value => value.trim()).filter(Boolean),
  qaPlayerIds: new Set((process.env.QA_PLAYER_IDS ?? '').split(',').filter(Boolean)),
  realtimeEnabled: process.env.REALTIME_ENABLED !== '0',
  voice: voiceConfig(process.env),
  cities, ipLocator,
  mailer: mailerFromEnv(process.env),
  qaEmailDomain: process.env.QA_EMAIL_DOMAIN, qaEmailCode: process.env.QA_EMAIL_CODE,
  apple: appleConfig(),
  appleRevoker: appleRevokerFromEnv(process.env, () => Date.now()),
  google: googleConfig(),
  // Dynamic farm production (C-96) sets ACCOUNT_SIGNUP=closed: invite accounts only, no self sign-up.
  signupClosed,
  // Only a development server may let guests write; production keeps guests read-only.
  guestWrites: process.env.GUEST_WRITES === '1',
  // New anonymous players per hour by network, IPv6 /48 and in total (C-100, C-120); defaults 10 / 50 / 1000.
  anonymousSignupLimits,
  // No guest entry (C-146): the dynamic farm production server sets GUEST_ACCOUNTS=closed; Journey and development keep it open.
  guestAccountsClosed,
  // Login attempts per email+network and per email from unknown networks; verification mail per recipient and in total (C-132).
  accountLimits,
  nameBlocklist,
  // Dynamic farm parcels (C-31). "Abandon and pick again" is for the internal test server only: it stays off unless
  // DYNAMIC_FARM_RESELECT=1 is set there; production never sets it.
  // Install-and-play (C-100): PARCEL_GUEST_WRITES=1 lets guests claim, enter and save their own parcel only. Off unless set.
  // Starter zone (C-130): while on, players without a parcel may only claim inside it; PARCEL_STARTER_ZONE=0/1 overrides the file.
  // Debug coins (SEN-C-509, the internal test package's button): off unless DYNAMIC_FARM_DEBUG_COINS=1 on the internal test
  // server; production pins it to 0 (deploy/dynamicfarm/compose.yml), so the command is refused there with 403.
  parcels: { store: parcelStore, rules: parcelRules, published: parcelRulesPublished, reselect: parcelReselectFromEnv(process.env), debugCoins: parcelDebugCoinsFromEnv(process.env),
    guestWrites: parcelGuestWrites,
    starterZones, geometry: parcelGeometry, yardRecipe: parcelYardRecipe, wardrobe: parcelWardrobe },
  analytics,
  // Dynamic farm rooms (C-326): the pier and the Travel Post on /v1/parcels/online; PARCEL_ONLINE=0 leaves them out.
  parcelOnline,
  // Blocks and reports in those rooms (C-330): kept in parcel_blocks / parcel_reports.
  parcelSafety: safetyStore,
  // Chat safety (C-521): mutes in parcel_chat_mutes; defaults in CHAT_DEFAULTS (parcels/chat_safety.ts).
  chat: { blocklist: chatBlocklist, mutes: chatMutes, filter: { contacts: chatContacts }, autoMute: { reporters: chatAutoMuteReporters } },
  // Farm visits (C-390): each player's "allow visits" setting in parcel_visit_settings (default on).
  parcelVisits: new PgVisitStore(pool),
  // Friends (SEN-C-522): parcel_friends and the requests; limits from PARCEL_FRIENDS_MAX / _PENDING_MAX / _REQUESTS_PER_DAY / PARCEL_FRIEND_DECLINED_DAYS.
  // Off unless PARCEL_FRIENDS=1 (SEN-C-551): production leaves it unset until the client and the privacy policy have friends.
  parcelFriends: friendStore,
  parcelFriendLimits: friendLimits,
  parcelFriendsOn,
  // Private messages and presence (SEN-C-523): parcel_dms, parcel_dm_reads, parcel_social_seen; PARCEL_SOCIAL_MAX_CONNECTIONS (default 2000).
  // The social connection follows PARCEL_FRIENDS: off leaves /v1/parcels/social out (messages are between friends only).
  parcelSocial: socialStore,
  parcelSocialOptions: { maxConnections: social.maxConnections },
  // Chat terms (C-526): who agreed to which version and when, in parcel_chat_terms; CHAT_TERMS_VERSION / CHAT_TERMS_URL.
  parcelChatTerms: new PgChatTermsStore(pool),
  chatTerms,
  // Friend-team voice (SEN-C-541): teams in memory; voice bans in parcel_voice_bans (ops.sh voice).
  // Age answers in parcel_age_answers (SEN-C-541), kept on /v1/parcels/age with voice off too and asked by chat (SEN-C-720).
  ...(dfVoice ? { dfVoice } : {}),
  parcelVoiceBans: voiceBans,
  parcelAges: new PgAgeStore(pool),
  parcelChatAgeGate: chatAgeGate,
  // Minimum client version on /v1/parcels and the two dynamic farm connections (SEN-C-749); minimum 0 refuses nothing.
  parcelGate,
});
// Guests' parcels idle over PARCEL_IDLE_RECLAIM_DAYS (default 30, 0 = never) return to the map (C-100).
const stopReclaim = scheduleIdleReclaim(parcelStore, parcelIdleDays, () => Date.now(), line => console.log(line));
app.addHook('onClose', async () => { stopReclaim(); });
// Room reports older than PARCEL_REPORT_RETENTION_DAYS (default 365, 0 = never) are deleted (C-330).
const stopReportPurge = scheduleReportPurge(safetyStore, reportRetentionDays, () => Date.now(), line => console.log(line));
app.addHook('onClose', async () => { stopReportPurge(); });
// Chat mutes that ended over the same retention ago are deleted with them (C-521).
const stopMutePurge = schedulePurge('chat mute purge', 'ended mute(s)', before => chatMutes.purge(before), reportRetentionDays, () => Date.now(),
  line => console.log(line));
app.addHook('onClose', async () => { stopMutePurge(); });
// Voice bans that ended over the same retention ago, likewise (SEN-C-541).
const stopVoiceBanPurge = schedulePurge('voice ban purge', 'ended voice ban(s)', before => voiceBans.purge(before), reportRetentionDays,
  () => Date.now(), line => console.log(line));
app.addHook('onClose', async () => { stopVoiceBanPurge(); });
// Friend requests left 30 days and expired decline cool-downs are deleted (SEN-C-522).
const stopFriendPurge = scheduleFriendPurge(friendStore, friendLimits, () => Date.now(), line => console.log(line));
app.addHook('onClose', async () => { stopFriendPurge(); });
// Private messages older than PARCEL_DM_RETENTION_DAYS (default 30, SEN-Q-835 D2) are deleted (SEN-C-523).
const stopDmPurge = scheduleDmPurge(socialStore, social.retentionDays, () => Date.now(), line => console.log(line));
app.addHook('onClose', async () => { stopDmPurge(); });
// Events still queued are sent on shutdown within SHUTDOWN_MS (5 s, C-205); what is left after that is dropped and logged.
app.addHook('onClose', async () => { await analytics.close(); });

// Only one room writer may serve this database. HTTP-only replicas set REALTIME_ENABLED=0.
// A lost lock connection closes the gateway instead of allowing two authorities to diverge.
if (process.env.REALTIME_ENABLED !== '0') {
  const lease = await pool.connect();
  const locked = await lease.query('SELECT pg_try_advisory_lock(735920160) AS locked');
  if (!locked.rows[0].locked) {
    lease.release();
    await app.close();
    throw new Error('A realtime owner is already running for this database');
  }
  lease.on('error', () => { void app.close(); });
  app.addHook('onClose', async () => {
    try { await lease.query('SELECT pg_advisory_unlock(735920160)'); } finally { lease.release(); }
  });
}

const port = Number(process.env.PORT ?? 3000);
await app.listen({ port, host: '0.0.0.0' });
console.log(`farm-server listening on ${port} content=${cv} cities=${cities.size} ip_city=${ipLocator ? 'on' : 'off'} guest_writes=${process.env.GUEST_WRITES === '1'} parcel_reselect=${parcelReselectFromEnv(process.env)} parcel_debug_coins=${parcelDebugCoinsFromEnv(process.env)} parcel_guest_writes=${parcelGuestWrites} parcel_idle_days=${parcelIdleDays} anonymous_signups=${anonymousSignupLimits.perNetwork}/${anonymousSignupLimits.perBlock}/${anonymousSignupLimits.total} starter_zone=${starterZones.enabled ? starterZones.zones.map(z => z.id).join(',') || 'none' : 'off'} signup=${signupClosed ? 'closed' : 'open'} guest_accounts=${guestAccountsClosed ? 'closed' : 'open'} analytics=${mixpanel ? new URL(mixpanel.host).host : 'off'} analytics_delete=${mixpanel?.gdprToken ? 'on' : 'off'} name_blocklist=${nameBlocklist.size} parcel_online=${parcelOnline && process.env.REALTIME_ENABLED !== '0' ? parcelOnline.rooms.map(r => `${r.id}/${r.capacity}`).join(',') : 'off'} room_chat=${roomChatLog(parcelOnline, parcelFriendsOn, process.env.REALTIME_ENABLED !== '0')} report_retention_days=${reportRetentionDays} friends=${parcelFriendsOn ? `${friendLimits.maxFriends}/${friendLimits.maxPending}/${friendLimits.perDay}/${friendLimits.declineMs / 86_400_000}d` : 'off'} dm_retention_days=${social.retentionDays} social_max=${parcelFriendsOn ? social.maxConnections : 'off'} chat_blocklist=${chatBlocklist.size} chat_contacts=${chatContacts ? 'on' : 'off'} chat_auto_mute=${chatAutoMuteReporters || 'off'} chat_terms=v${chatTerms.version}${chatTerms.url ? '' : '/no-url'} chat_age_gate=${chatAgeGate ? 'on' : 'off'} df_min_version=${parcelGate.state().update_on ? parcelGate.state().min_version : 'off'} df_voice=${dfVoice ? `${dfVoice.voice.namespace}/${dfVoice.voice.maxParticipants}/${dfVoice.voice.maxTotalParticipants}/age_gate=${dfVoice.ageGate ? 'on' : 'off'}/auto_ban=${dfVoice.autoBanReporters || 'off'}` : 'off'}`);
