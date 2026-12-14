/**
 * 动态农场好友组队语音（SEN-C-541；方案 docs/plans/C-534.md 第二节）。
 * - 只能邀请符合规则的人进队（自己的好友、在线、过了年龄门、同意过条款、没被禁语音），队伍变化经社交连接推送。
 * - 只有队里的人能拿到语音证，全局席位满时拒发；LiveKit 身份是单向句柄。
 * - 屏蔽拆队；禁语音（运维和多人举报自动）收回语音证，之后只发收听的证（能听不能说，SEN-C-638），到期或解除后换回能说的证；
 *   举报理由 offensive_voice（Offensive chat 照收，不计入自动禁语音）；登出、删号离队，相关记录一并删除。
 * - 不设 DF_VOICE 时 /v1/parcels/voice/* 回 503；管理地址是 https://（测试服）和内网 http://（正式服）时都能发证。
 * 前面走 buildApp 的真实账号（内存存储）；存储的约定在 PostgreSQL 上另跑一遍（没有 TEST_DATABASE_URL 时跳过）。
 */
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import { createHash, randomUUID } from 'node:crypto';
import { crc32, deflateSync } from 'node:zlib';
import pg from 'pg';
import { afterAll, afterEach, beforeAll, describe, expect, it, vi } from 'vitest';
import { WebSocket } from 'ws';
import { TokenVerifier } from 'livekit-server-sdk';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { loadParcelOnline, ONLINE_PATH } from '../../src/parcels/online.js';
import { MemorySafetyStore, ParcelSafety, PgSafetyStore, type SafetyStore } from '../../src/parcels/safety.js';
import { DEFAULT_FRIEND_LIMITS, MemoryFriendStore } from '../../src/parcels/friends.js';
import { MemoryChatMuteStore, PgChatMuteStore } from '../../src/parcels/chat_safety.js';
import { DM_PATHS, SOCIAL_PATH } from '../../src/parcels/social.js';
import { CHAT_TERMS_PATH } from '../../src/parcels/chat_terms.js';
import { AGE_PATH } from '../../src/parcels/age.js';
import { dfVoiceFromEnv, MemoryAgeStore, PgAgeStore, VOICE_PATHS, VOICE_TEAM_DEFAULTS, type DfVoiceConfig } from '../../src/parcels/voice_team.js';
import { runChatMutesCli } from '../../src/ops/chat_mutes.js';
import type { VoiceMedia } from '../../src/realtime/voice.js';
import { publicPlayer } from '../../src/p0/online/hub.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const DAY = 24 * 60 * 60 * 1000;
const config = loadParcelOnline(DEFAULT_CONTENT_DIR);
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const SECRET = 'df-test-secret-at-least-32-characters';
/** 测试服的写法（SEN-C-558）：管理接口走 https。 */
const ENV = { DF_VOICE: '1', DF_LIVEKIT_URL: 'wss://df-voice-dev.prismoworks.com', DF_LIVEKIT_ADMIN_URL: 'https://df-voice-dev.prismoworks.com',
  DF_LIVEKIT_API_KEY: 'APIdfdev', DF_LIVEKIT_API_SECRET: SECRET, DF_VOICE_NAMESPACE: 'df-dev' };
const voiceConfig = (over: Record<string, string> = {}) => dfVoiceFromEnv({ ...ENV, ...over }) as DfVoiceConfig;

class Media implements VoiceMedia {
  rooms = new Map<string, number>(); deleted: string[] = [];
  async listRooms() { return [...this.rooms.keys()].map(name => ({ name })); }
  async createRoom(r: { name: string; maxParticipants: number }) { this.rooms.set(r.name, r.maxParticipants); }
  async deleteRoom(name: string) { this.deleted.push(name); this.rooms.delete(name); }
}

let app: FastifyInstance | undefined;
let safetyStore: MemorySafetyStore;
let friendStore: MemoryFriendStore;
let bans: MemoryChatMuteStore;
let chatMutes: MemoryChatMuteStore;
let ages: MemoryAgeStore;
let media: Media;
const sockets: WebSocket[] = [];
let clock = Date.now();
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
  vi.unstubAllGlobals();
});

interface Client { ws: WebSocket; json: Record<string, any>[] }
async function social(port: number, token: string): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}${SOCIAL_PATH}`, { headers: { authorization: `Bearer ${token}` } });
  sockets.push(ws);
  const c: Client = { ws, json: [] };
  ws.on('message', (data, binary) => { if (!binary) c.json.push(JSON.parse(String(data))); });
  await new Promise((resolve, reject) => { ws.once('open', resolve); ws.once('error', reject); });
  await until(() => c.json.find(m => m.t === 'unread'));
  return c;
}
async function until<T>(fn: () => T | undefined, ms = 3000): Promise<T> {
  const end = Date.now() + ms;
  for (;;) {
    const v = fn();
    if (v) return v;
    if (Date.now() > end) throw new Error('timeout');
    await new Promise(r => setTimeout(r, 10));
  }
}
const last = (c: Client, t: string) => [...c.json].reverse().find(m => m.t === t);
const listen = async (a: FastifyInstance) => Number(new URL(await a.listen({ port: 0, host: '127.0.0.1' })).port);

async function real(opts: { voice?: DfVoiceConfig | null; media?: Media | null; sweepMs?: number; banWatchMs?: number; rooms?: string[];
  voiceRevokeWaitMs?: number } = {}) {
  clock = Date.now();
  const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  safetyStore = new MemorySafetyStore(async id => store.displayNameOf(id));
  friendStore = new MemoryFriendStore(async (a, b) => (await safetyStore.hiddenWith(a)).includes(b));
  bans = new MemoryChatMuteStore();
  chatMutes = new MemoryChatMuteStore();
  ages = new MemoryAgeStore();
  media = new Media();
  for (const r of opts.rooms ?? []) media.rooms.set(r, 8);
  const voice = opts.voice === undefined ? voiceConfig() : opts.voice;
  app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false }, parcelOnline: config,
    parcelSafety: safetyStore, parcelFriends: friendStore, parcelFriendsOn: true, chat: { mutes: chatMutes },
    ...(voice ? { dfVoice: voice } : {}), ...(opts.media === null ? {} : { dfVoiceMedia: media }),
    parcelVoiceBans: bans, parcelAges: ages, dfVoiceLimits: { sweep_ms: opts.sweepMs ?? 600_000, ban_watch_ms: opts.banWatchMs ?? 600_000 },
    ...(opts.voiceRevokeWaitMs === undefined ? {} : { voiceRevokeWaitMs: opts.voiceRevokeWaitMs }) });
  return listen(app);
}
/** 一张 w×h 的单色 RGBA PNG（账号头像图，SEN-C-824）。 */
function png(w: number, rgba: number[]): Buffer {
  const chunk = (type: string, data: Buffer) => {
    const head = Buffer.alloc(8); head.writeUInt32BE(data.length, 0); head.write(type, 4, 'latin1');
    const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(Buffer.concat([head.subarray(4), data])), 0);
    return Buffer.concat([head, data, crc]);
  };
  const ihdr = Buffer.alloc(13); ihdr.writeUInt32BE(w, 0); ihdr.writeUInt32BE(w, 4); ihdr[8] = 8; ihdr[9] = 6;
  const raw = Buffer.alloc(w * (1 + w * 4));
  for (let y = 0; y < w; y++) for (let x = 0; x < w; x++) for (let c = 0; c < 4; c++) raw[y * (1 + w * 4) + 1 + x * 4 + c] = rgba[c]!;
  return Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), chunk('IHDR', ihdr), chunk('IDAT', deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
}
const sha = (b: Buffer) => createHash('sha256').update(b).digest('hex');
let network = 0;
interface Who { token: string; player: string; handle: string }
/** 注册账号；默认同意聊天条款、年龄页答“过”。 */
async function account(name: string, opts: { agree?: boolean; age?: boolean | null } = {}): Promise<Who> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.100.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  const who = { token: res.json().token, player: res.json().player_id, handle: publicPlayer(res.json().player_id) };
  if (opts.agree !== false) expect((await call(who, 'POST', CHAT_TERMS_PATH, { version: 1 })).statusCode).toBe(200);
  const age = opts.age === undefined ? true : opts.age;
  if (age !== null) expect((await call(who, 'POST', VOICE_PATHS.age, { ok: age })).json()).toEqual({ ok: true, age_ok: age });
  return who;
}
async function befriend(a: Who, b: Who) {
  expect(await friendStore.request(a.player, b.player, clock, DEFAULT_FRIEND_LIMITS)).toBe('requested');
  expect(await friendStore.accept(b.player, a.player, clock, DEFAULT_FRIEND_LIMITS)).toBe('friends');
}
const call = (who: Who | undefined, method: 'GET' | 'POST' | 'PUT' | 'DELETE', url: string, payload?: object) =>
  app!.inject({ method, url, ...(payload ? { payload } : {}), headers: who ? { authorization: `Bearer ${who.token}` } : {} });
const post = async (who: Who, url: string, payload: object = {}) => { const r = await call(who, 'POST', url, payload); return { status: r.statusCode, ...r.json() }; };
let requests = 0;
const join = (who: Who) => post(who, VOICE_PATHS.join, { request_id: `request_${++requests}` });

/** leader 邀请 others（都要已是好友、连着社交连接），他们接受。 */
async function team(leader: Who, others: Who[]): Promise<string> {
  let id = '';
  for (const o of others) {
    const r = await post(leader, VOICE_PATHS.invite, { handle: o.handle });
    expect(r).toMatchObject({ ok: true });
    id = r.team.id;
    expect((await post(o, VOICE_PATHS.accept, { team: id })).ok).toBe(true);
  }
  return id;
}

describe('配置：DF_VOICE 和 DF_LIVEKIT_*，和 Journey 的 LIVEKIT_* 分开', () => {
  it('不设或关着为 null；开着要齐；测试服 https 和正式服内网 http 管理地址都收；数值可配、越界拒绝', () => {
    for (const v of [undefined, '', '0', 'off']) expect(dfVoiceFromEnv({ ...ENV, DF_VOICE: v })).toBeNull();
    // Journey 的 LIVEKIT_* 不算数
    expect(dfVoiceFromEnv({ LIVEKIT_URL: 'wss://voice.example.org', LIVEKIT_API_KEY: 'k', LIVEKIT_API_SECRET: SECRET, VOICE_NAMESPACE: 'voice-prod' })).toBeNull();
    expect(dfVoiceFromEnv({ ...ENV, DF_VOICE: 'yes' })).toContain('DF_VOICE 只能是');
    expect(dfVoiceFromEnv({ ...ENV, DF_LIVEKIT_API_SECRET: '' })).toContain('都要填');
    const dev = voiceConfig();
    expect(dev).toEqual({ voice: { url: 'wss://df-voice-dev.prismoworks.com', apiKey: 'APIdfdev', apiSecret: SECRET, namespace: 'df-dev',
      mode: 'self-hosted', maxParticipants: 8, maxTotalParticipants: 32, adminUrl: 'https://df-voice-dev.prismoworks.com' }, ageGate: true, autoBanReporters: 3 });
    const prod = voiceConfig({ DF_LIVEKIT_URL: 'wss://df-voice.prismoworks.com', DF_LIVEKIT_ADMIN_URL: 'http://10.94.1.6:7880', DF_VOICE_NAMESPACE: 'df-prod' });
    expect(prod.voice.adminUrl).toBe('http://10.94.1.6:7880');
    expect(dfVoiceFromEnv({ ...ENV, DF_LIVEKIT_ADMIN_URL: 'file:///etc/passwd' })).toContain('Invalid LiveKit admin URL');
    expect(voiceConfig({ DF_VOICE_TEAM_MAX: '4', DF_VOICE_MAX_TOTAL: '16', DF_VOICE_AGE_GATE: '0', DF_VOICE_AUTO_BAN_REPORTERS: '0' }))
      .toMatchObject({ voice: { maxParticipants: 4, maxTotalParticipants: 16 }, ageGate: false, autoBanReporters: 0 });
    expect(dfVoiceFromEnv({ ...ENV, DF_VOICE_TEAM_MAX: '9' })).toContain('2–8');
    expect(dfVoiceFromEnv({ ...ENV, DF_VOICE_AGE_GATE: 'maybe' })).toContain('DF_VOICE_AGE_GATE');
    expect(dfVoiceFromEnv({ ...ENV, DF_VOICE_AUTO_BAN_REPORTERS: '101' })).toContain('DF_VOICE_AUTO_BAN_REPORTERS');
  });

  it('不设 DF_VOICE：/v1/parcels/voice/* 一律 503，房间和私聊都不收 offensive_voice', async () => {
    await real({ voice: null });
    const ann = await account('Ann', { age: null }), ben = await account('Ben', { age: null });
    await befriend(ann, ben);
    for (const [method, url, body] of [['GET', VOICE_PATHS.team], ['POST', VOICE_PATHS.invite, { handle: ben.handle }],
      ['POST', VOICE_PATHS.join, { request_id: 'request_1' }], ['POST', VOICE_PATHS.age, { ok: true }]] as const) {
      const r = await call(ann, method, url, body);
      expect([r.statusCode, r.json()], url).toEqual([503, { ok: false, code: 'VOICE_UNAVAILABLE' }]);
    }
    expect((await call(ann, 'POST', DM_PATHS.report, { with: ben.handle, reason: 'offensive_voice' })).json()).toEqual({ ok: false, code: 'SCHEMA' });
    // 年龄记录语音关着时也存（SEN-C-720），删号页照列
    const page = (await call(undefined, 'GET', '/v1/account/delete')).body;
    expect(page).not.toMatch(/voice/i);
    expect(page).toContain("any mute and whether you're old enough to chat");
  });

  for (const [label, admin] of [['测试服 https', 'https://df-voice-dev.prismoworks.com'], ['正式服内网 http', 'http://10.94.1.6:7880']] as const) {
    it(`管理地址是${label}时发证：建房、删房都发到这个地址，证里是 wss 地址`, async () => {
      const calls: string[] = [];
      vi.stubGlobal('fetch', vi.fn(async (url: URL | string) => {
        const u = String(url);
        calls.push(u);
        const method = u.slice(u.lastIndexOf('/') + 1);
        return new Response(JSON.stringify(method === 'ListRooms' ? { rooms: [] } : method === 'CreateRoom' ? { name: 'x' } : {}),
          { status: 200, headers: { 'content-type': 'application/json' } });
      }));
      const port = await real({ voice: voiceConfig({ DF_LIVEKIT_ADMIN_URL: admin }), media: null });
      const ann = await account('Ann'), ben = await account('Ben');
      await befriend(ann, ben);
      await social(port, ben.token);
      await team(ann, [ben]);
      const grant = await join(ann);
      expect(grant).toMatchObject({ status: 200, available: true, url: 'wss://df-voice-dev.prismoworks.com', capacity: 8 });
      expect(calls.length).toBeGreaterThanOrEqual(2);
      for (const u of calls) expect(u.startsWith(`${admin}/twirp/livekit.RoomService/`), u).toBe(true);
      expect(calls.map(u => u.slice(u.lastIndexOf('/') + 1))).toEqual(expect.arrayContaining(['ListRooms', 'CreateRoom']));
    });
  }
});

describe('组队：只能邀请符合规则的人，队伍变化经社交连接推送', () => {
  it('队长邀请好友，对方收到邀请（带队里有谁），接受后全队收到队伍；队员之间不要求互为好友', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(ann, cat);
    const a = await social(port, ann.token), b = await social(port, ben.token), c = await social(port, cat.token);
    const invited = await post(ann, VOICE_PATHS.invite, { handle: ben.handle });
    expect(invited).toMatchObject({ status: 200, ok: true, team: { leader: ann.handle, members: [{ handle: ann.handle, name: 'Ann' }], max: 8 } });
    const id = invited.team.id;
    expect(await until(() => last(b, 'team_invite'))).toEqual({ t: 'team_invite', team: id, from: ann.handle, name: 'Ann',
      members: [{ handle: ann.handle, name: 'Ann', avatar: null }], expires: clock + 60_000 });
    expect(await until(() => last(a, 'team'))).toMatchObject({ id, leader: ann.handle });
    expect((await post(ben, VOICE_PATHS.accept, { team: id })).team.members.map((m: { name: string }) => m.name)).toEqual(['Ann', 'Ben']);
    for (const cl of [a, b]) expect(await until(() => last(cl, 'team')?.members.length === 2 ? last(cl, 'team') : undefined))
      .toEqual({ t: 'team', id, leader: ann.handle, members: [{ handle: ann.handle, name: 'Ann', avatar: null }, { handle: ben.handle, name: 'Ben', avatar: null }], max: 8 });
    // Cat 是队长的好友、和 Ben 不是好友，也能进
    await post(ann, VOICE_PATHS.invite, { handle: cat.handle });
    expect(await until(() => last(c, 'team_invite'))).toMatchObject({ members: [{ name: 'Ann' }, { name: 'Ben' }] });
    expect((await post(cat, VOICE_PATHS.accept, { team: id })).team.members).toHaveLength(3);
    expect((await call(ben, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ ok: true, available: true, max: 8, age_ok: true, age_gate: true,
      voice_banned_until: null, invites: [], team: { id, leader: ann.handle } });
  });

  it('SEN-C-824：队员带头像图的 sha256（没有为 null）；同队的人、收到这支队邀请的人能按句柄取图，别人取不到', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan');
    await befriend(ann, ben); await befriend(ann, cat); await befriend(dan, ben);
    const annPng = png(64, [220, 120, 80, 255]), benPng = png(64, [80, 140, 220, 255]);
    for (const [who, pic] of [[ann, annPng], [ben, benPng]] as const)
      expect((await call(who, 'PUT', '/v1/users/me/avatar', { png_base64: pic.toString('base64') })).statusCode).toBe(200);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    await social(port, cat.token); await social(port, dan.token);
    const id = (await post(ann, VOICE_PATHS.invite, { handle: ben.handle })).team.id;
    expect(await until(() => last(b, 'team_invite'))).toMatchObject({ members: [{ handle: ann.handle, avatar: sha(annPng) }] });
    const avatar = async (who: Who, handle: string) => {
      const r = await call(who, 'GET', VOICE_PATHS.avatar.replace(':handle', handle));
      return { status: r.statusCode, cache: r.headers['cache-control'], ...r.json() };
    };
    // 收到邀请、还没进队：能看邀请卡上的人
    const got = await avatar(ben, ann.handle);
    expect(got).toMatchObject({ status: 200, ok: true, handle: ann.handle, sha256: sha(annPng), cache: 'no-store' });
    expect(Buffer.from(got.png_base64, 'base64').equals(annPng)).toBe(true);
    await post(ben, VOICE_PATHS.accept, { team: id });
    await post(ann, VOICE_PATHS.invite, { handle: cat.handle });
    await post(cat, VOICE_PATHS.accept, { team: id });
    const view = (await call(cat, 'GET', VOICE_PATHS.team)).json().team;
    expect(view.members).toEqual([{ handle: ann.handle, name: 'Ann', avatar: sha(annPng) }, { handle: ben.handle, name: 'Ben', avatar: sha(benPng) },
      { handle: cat.handle, name: 'Cat', avatar: null }]);
    expect(await until(() => last(a, 'team')?.members.length === 3 ? last(a, 'team') : undefined))
      .toMatchObject({ members: [{ avatar: sha(annPng) }, { avatar: sha(benPng) }, { avatar: null }] });
    // 队友之间（Cat 和 Ben 不是好友）
    expect(Buffer.from((await avatar(cat, ben.handle)).png_base64, 'base64').equals(benPng)).toBe(true);
    expect(await avatar(ann, cat.handle)).toMatchObject({ status: 404, ok: false, code: 'NO_AVATAR' });
    expect((await avatar(ann, ann.handle)).sha256).toBe(sha(annPng));
    // 不在队里、也没收到邀请：Ben 的好友 Dan 也取不到；句柄不对、没登录
    expect(await avatar(dan, ben.handle)).toMatchObject({ status: 404, code: 'NOT_FOUND' });
    expect(await avatar(ann, dan.handle)).toMatchObject({ status: 404, code: 'NOT_FOUND' });
    expect(await avatar(ann, 'not-a-handle')).toMatchObject({ status: 400, code: 'SCHEMA' });
    expect((await call(undefined, 'GET', VOICE_PATHS.avatar.replace(':handle', ann.handle))).statusCode).toBe(401);
    // 换了头像：队伍里的 sha256 跟着变
    const newer = png(64, [10, 200, 90, 255]);
    await call(ben, 'PUT', '/v1/users/me/avatar', { png_base64: newer.toString('base64') });
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team.members[1].avatar).toBe(sha(newer));
    // 离队之后取不到
    await post(ben, VOICE_PATHS.leave);
    expect(await avatar(ann, ben.handle)).toMatchObject({ status: 404, code: 'NOT_FOUND' });
  });

  it('拒绝：不是好友、不是队长、对方不在线、没过年龄门、没同意条款、对方不能用语音、队满、同一人 60 秒内再邀', async () => {
    const port = await real({ voice: voiceConfig({ DF_VOICE_TEAM_MAX: '3' }) });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan'),
      eve = await account('Eve', { age: null }), fay = await account('Fay', { agree: false }), gus = await account('Gus', { age: false });
    for (const x of [ben, cat, dan, eve, fay, gus]) await befriend(ann, x);
    await befriend(ben, dan);
    for (const x of [ben, cat, dan, eve, fay, gus]) await social(port, x.token);
    const stranger = await account('Hal');
    expect(await post(ann, VOICE_PATHS.invite, { handle: stranger.handle })).toMatchObject({ status: 404, code: 'NOT_FOUND' });
    expect(await post(ann, VOICE_PATHS.invite, { handle: 'zz' })).toMatchObject({ status: 400, code: 'SCHEMA' });
    // 没答年龄页、答了没过、没同意条款：自己不能邀请
    expect(await post(eve, VOICE_PATHS.invite, { handle: ann.handle })).toMatchObject({ status: 403, code: 'AGE_GATE' });
    expect(await post(gus, VOICE_PATHS.invite, { handle: ann.handle })).toMatchObject({ status: 403, code: 'AGE_GATE' });
    expect(await post(fay, VOICE_PATHS.invite, { handle: ann.handle })).toMatchObject({ status: 403, code: 'TERMS_REQUIRED', version: 1 });
    // 对方不能用语音：不说是哪一种
    for (const x of [eve, fay, gus]) expect(await post(ann, VOICE_PATHS.invite, { handle: x.handle })).toMatchObject({ status: 409, code: 'NOT_AVAILABLE' });
    const id = await team(ann, [ben]);
    // 不是队长
    expect(await post(ben, VOICE_PATHS.invite, { handle: dan.handle })).toMatchObject({ status: 403, code: 'NOT_LEADER' });
    // 同一个人 60 秒内只邀一次；已在队里
    expect(await post(ann, VOICE_PATHS.invite, { handle: ben.handle })).toMatchObject({ status: 409, code: 'ALREADY_IN_TEAM' });
    expect((await post(ann, VOICE_PATHS.invite, { handle: cat.handle })).ok).toBe(true);
    expect(await post(ann, VOICE_PATHS.invite, { handle: cat.handle })).toMatchObject({ status: 429, code: 'TOO_FAST', retry_after: 60 });
    expect((await post(cat, VOICE_PATHS.accept, { team: id })).ok).toBe(true);
    // 3 人满了
    expect(await post(ann, VOICE_PATHS.invite, { handle: dan.handle })).toMatchObject({ status: 409, code: 'TEAM_FULL' });
    // 不在线
    expect((await post(cat, VOICE_PATHS.leave)).ok).toBe(true);
    const off = await account('Ivy'); await befriend(ann, off);
    expect(await post(ann, VOICE_PATHS.invite, { handle: off.handle })).toMatchObject({ status: 409, code: 'NOT_ONLINE' });
    // 邀请过期、拒绝：接受回 NOT_FOUND
    expect((await post(ann, VOICE_PATHS.invite, { handle: dan.handle })).ok).toBe(true);
    expect((await post(dan, VOICE_PATHS.decline, { team: id })).ok).toBe(true);
    expect(await post(dan, VOICE_PATHS.accept, { team: id })).toMatchObject({ status: 404, code: 'NOT_FOUND' });
  });

  it('已经在别的队里：不带 switch 回 IN_TEAM，带了先退出原来的队；只剩一个人的队解散', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(cat, ben);
    const b = await social(port, ben.token); const a = await social(port, ann.token);
    await team(ann, [ben]);
    const other = await post(cat, VOICE_PATHS.invite, { handle: ben.handle });
    expect(await post(ben, VOICE_PATHS.accept, { team: other.team.id })).toMatchObject({ status: 409, code: 'IN_TEAM' });
    expect(await post(ben, VOICE_PATHS.accept, { team: other.team.id, switch: true })).toMatchObject({ ok: true, team: { leader: cat.handle } });
    expect(await until(() => last(a, 'team')?.id === null ? last(a, 'team') : undefined)).toEqual({ t: 'team', id: null, reason: 'ended' });
    expect(b.json.some(m => m.t === 'team' && m.id === null && m.reason === 'left')).toBe(true);
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team).toBeNull();
  });

  it('队长走了由进队最早的人接任；队长能移出、转让；被移出的人收到 removed', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan');
    for (const x of [ben, cat, dan]) await befriend(ann, x);
    const c = await social(port, cat.token); await social(port, ben.token); const d = await social(port, dan.token);
    await team(ann, [ben, cat, dan]);
    expect(await post(ben, VOICE_PATHS.kick, { handle: cat.handle })).toMatchObject({ status: 403, code: 'NOT_LEADER' });
    expect((await post(ann, VOICE_PATHS.kick, { handle: cat.handle })).team.members).toHaveLength(3);
    expect(await until(() => last(c, 'team')?.id === null ? last(c, 'team') : undefined)).toEqual({ t: 'team', id: null, reason: 'removed' });
    expect((await post(ann, VOICE_PATHS.leave)).ok).toBe(true);
    expect(await until(() => last(d, 'team')?.leader === ben.handle ? last(d, 'team') : undefined)).toMatchObject({ members: [{ name: 'Ben' }, { name: 'Dan' }] });
    expect((await post(ben, VOICE_PATHS.leader, { handle: dan.handle })).team.leader).toBe(dan.handle);
    expect(await post(ben, VOICE_PATHS.leader, { handle: dan.handle })).toMatchObject({ status: 403, code: 'NOT_LEADER' });
  });
});

describe('语音证：只有队里的人拿得到，全局席位满时拒发', () => {
  it('证只给麦克风和订阅，身份是单向句柄、名字是昵称；不在队里的拿不到；同一请求重试不占第二个席位', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben);
    await social(port, ben.token);
    expect(await join(cat)).toMatchObject({ status: 409, code: 'VOICE_NO_PARTY' });
    const id = await team(ann, [ben]);
    const grant = await join(ann);
    expect(grant).toMatchObject({ status: 200, available: true, party_id: id, capacity: 8, participants: [ann.handle], joined: true,
      lease_ms: 20000, heartbeat_ms: 5000 });
    expect(JSON.stringify(grant)).not.toContain(ann.player);
    const claims = await new TokenVerifier('APIdfdev', SECRET).verify(grant.token);
    expect(claims.sub).toBe(ann.handle);
    expect(claims.name).toBe('Ann');
    expect(claims.video).toMatchObject({ room: grant.room, roomJoin: true, canPublish: true, canPublishData: false, canSubscribe: true });
    expect(claims.video?.canPublishSources).toEqual(['microphone']);
    expect(grant.room.startsWith(`df-dev-${id}-`)).toBe(true);
    expect((await post(ann, VOICE_PATHS.join, { request_id: 'bad', room: 'x' })).code).toBe('SCHEMA');
    expect((await post(ann, VOICE_PATHS.heartbeat, { lease_id: grant.lease_id })).participants).toEqual([ann.handle]);
  });

  it('启动时清掉上一个进程在本命名空间留下的房间，别的命名空间不碰', async () => {
    const port = await real({ rooms: ['df-dev-0123456789abcdef-old', 'df-prod-0123456789abcdef-x', 'voice-prod-p1-y'] });
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await social(port, ben.token);
    await team(ann, [ben]);
    expect((await join(ann)).status).toBe(200);
    expect(media.deleted).toEqual(['df-dev-0123456789abcdef-old']);
    expect(media.rooms.has('df-prod-0123456789abcdef-x') && media.rooms.has('voice-prod-p1-y')).toBe(true);
  });

  it('全局席位满了回 VOICE_BUSY；离开语音后能再发', async () => {
    const port = await real({ voice: voiceConfig({ DF_VOICE_TEAM_MAX: '2', DF_VOICE_MAX_TOTAL: '2' }) });
    const [ann, ben, cat, dan] = [await account('Ann'), await account('Ben'), await account('Cat'), await account('Dan')];
    await befriend(ann, ben); await befriend(cat, dan);
    await social(port, ben.token); await social(port, dan.token);
    await team(ann, [ben]); await team(cat, [dan]);
    const a = await join(ann);
    expect((await join(ben)).status).toBe(200);
    expect(await join(cat)).toMatchObject({ status: 409, code: 'VOICE_BUSY' });
    expect((await post(ann, VOICE_PATHS.voiceLeave, { lease_id: a.lease_id })).ok).toBe(true);
    expect((await join(cat)).status).toBe(200);
  });

  it('成员变了换房间代际：被移出的人旧租约心跳回 VOICE_EXPIRED，旧房间删掉，留下的人收到 voice_changed', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token); await social(port, ben.token);
    await team(ann, [ben]);
    const ga = await join(ann), gb = await join(ben);
    expect(ga.room).toBe(gb.room);
    expect((await post(ann, VOICE_PATHS.kick, { handle: ben.handle })).ok).toBe(true);
    expect(media.deleted).toContain(ga.room);
    expect(await post(ben, VOICE_PATHS.heartbeat, { lease_id: gb.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    expect(await join(ben)).toMatchObject({ status: 409, code: 'VOICE_NO_PARTY' });
    await until(() => last(a, 'voice_changed'));
  });
});

describe('屏蔽拆队，禁语音和举报生效', () => {
  it('队长在队里屏蔽队员：对方离队（看到 ended），两人不再是好友；队员屏蔽别人：自己退出', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan');
    for (const x of [ben, cat, dan]) await befriend(ann, x);
    const b = await social(port, ben.token); const c = await social(port, cat.token); await social(port, dan.token);
    await team(ann, [ben, cat, dan]);
    expect((await post(ann, VOICE_PATHS.block, { handle: ben.handle })).ok).toBe(true);
    expect(await until(() => last(b, 'team')?.id === null ? last(b, 'team') : undefined)).toEqual({ t: 'team', id: null, reason: 'ended' });
    expect(await friendStore.friendIds(ann.player)).not.toContain(ben.player);
    // Cat（队员）屏蔽 Dan：Cat 自己退出，Dan 留下
    expect((await post(cat, VOICE_PATHS.block, { handle: dan.handle })).ok).toBe(true);
    expect(await until(() => last(c, 'team')?.id === null ? last(c, 'team') : undefined)).toEqual({ t: 'team', id: null, reason: 'left' });
    expect((await call(dan, 'GET', VOICE_PATHS.team)).json().team.members.map((m: { name: string }) => m.name)).toEqual(['Ann', 'Dan']);
    // 不在同一个队的人按句柄屏蔽不了
    expect(await post(cat, VOICE_PATHS.block, { handle: ann.handle })).toMatchObject({ status: 404, code: 'NOT_FOUND' });
    // Cat 和队里的 Dan 之间有屏蔽：队长邀请 Cat 照样回成功（看不出谁屏蔽了谁），Cat 收不到，也进不来
    const before = c.json.length;
    clock += 61_000;   // 同一个人 60 秒内只邀请一次
    expect((await post(ann, VOICE_PATHS.invite, { handle: cat.handle })).ok).toBe(true);
    expect((await call(cat, 'GET', VOICE_PATHS.team)).json().invites).toEqual([]);
    expect(await post(cat, VOICE_PATHS.accept, { team: (await call(ann, 'GET', VOICE_PATHS.team)).json().team.id })).toMatchObject({ status: 404 });
    expect(c.json.slice(before).some(m => m.t === 'team_invite')).toBe(false);
  });

  it('运维禁语音：邀请、进队回 VOICE_BANNED 带解除时间；已发的证在下一次心跳收回，换成只收听的证（能听不能说）；解除后换回能说的证', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(ben, cat);
    const a = await social(port, ann.token); await social(port, ben.token); await social(port, cat.token);
    const id = await team(ann, [ben]);
    const ga = await join(ann), gb = await join(ben);
    expect(gb).toMatchObject({ status: 200, can_speak: true });
    const run = (argv: string[]) => { let out = '', err = ''; return runChatMutesCli(argv, { store: bans, now: () => clock,
      stdout: t => { out += t; }, stderr: t => { err += t; } }, 'voice').then(code => ({ code, out, err })); };
    expect((await run(['ban', ben.player, '2', 'shouting', '--by', 'sj'])).code).toBe(0);
    // 下一次心跳：Ben 手里能说的证作废，房间换代际（旧房间删掉），全队收到 voice_changed
    a.json.length = 0;
    expect(await post(ben, VOICE_PATHS.heartbeat, { lease_id: gb.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    expect(media.deleted).toContain(gb.room);
    await until(() => last(a, 'voice_changed'));
    // 重新拿证：只收听，能进同一队的新房间
    const listen = await join(ben);
    expect(listen).toMatchObject({ status: 200, party_id: id, joined: true, can_speak: false });
    expect(listen.room).not.toBe(gb.room);
    const claims = await new TokenVerifier('APIdfdev', SECRET).verify(listen.token);
    expect(claims.video).toMatchObject({ room: listen.room, roomJoin: true, canPublish: false, canSubscribe: true, canPublishData: false });
    expect(claims.video?.canPublishSources ?? []).toEqual([]);
    expect(await post(ben, VOICE_PATHS.heartbeat, { lease_id: listen.lease_id })).toMatchObject({ status: 200, can_speak: false });
    // 队长的证照样能说，和 Ben 在同一个房间
    expect(listen.participants).toEqual([ann.handle, ben.handle]);
    expect(await post(ann, VOICE_PATHS.heartbeat, { lease_id: ga.lease_id })).toMatchObject({ status: 200, room: listen.room, can_speak: true });
    // 邀请、进队仍回 VOICE_BANNED
    expect(await post(ben, VOICE_PATHS.invite, { handle: cat.handle })).toMatchObject({ status: 403, code: 'VOICE_BANNED', until: clock + 2 * 3_600_000 });
    expect((await call(ben, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ voice_banned_until: clock + 2 * 3_600_000, team: { members: [{}, {}] } });
    expect((await run(['mute', ben.player, '2', 'x', '--by', 'sj'])).code).toBe(2);
    expect(JSON.parse((await run(['list'])).out)).toMatchObject({ player: ben.player, active: true, reason: 'shouting', by: 'sj' });
    // 解除：下一次心跳收回只收听的证，重新拿到能说的证
    expect(JSON.parse((await run(['unban', ben.player])).out)).toEqual({ player: ben.player, unbanned: true });
    expect(await post(ben, VOICE_PATHS.heartbeat, { lease_id: listen.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    const speak = await join(ben);
    expect(speak).toMatchObject({ status: 200, can_speak: true });
    expect((await new TokenVerifier('APIdfdev', SECRET).verify(speak.token)).video).toMatchObject({ canPublish: true, canPublishSources: ['microphone'] });
  });

  it('禁语音到期：下一次心跳换回能说的证', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await social(port, ben.token);
    await team(ann, [ben]);
    await bans.mute({ player_id: ben.player, muted_until: clock + 3_600_000, reason: 'x', created_at: clock, created_by: 'sj' });
    const listen = await join(ben);
    expect(listen).toMatchObject({ status: 200, can_speak: false });
    clock += 3_600_000 + 1;
    expect(await post(ben, VOICE_PATHS.heartbeat, { lease_id: listen.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    expect(await join(ben)).toMatchObject({ status: 200, can_speak: true });
  });

  it('SEN-C-763：没拿着语音证的人（退了队）被解除禁语音，社交连接马上收到 voice_changed，status 里没有禁语音；拿着证的人照旧等心跳', async () => {
    const port = await real({ banWatchMs: 20 });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(ann, cat);
    await social(port, ann.token);
    const b = await social(port, ben.token), c = await social(port, cat.token);
    await team(ann, [ben, cat]);
    const gc = await join(cat);
    const run = (argv: string[]) => runChatMutesCli(argv, { store: bans, now: () => clock, stdout: () => {}, stderr: () => {} }, 'voice');
    expect(await run(['ban', ben.player, '2', 'shouting', '--by', 'sj'])).toBe(0);
    // 被禁的 Ben 退队（没有语音证、没有心跳），读一次 status 知道自己被禁
    expect((await post(ben, VOICE_PATHS.leave)).ok).toBe(true);
    expect((await call(ben, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ team: null, voice_banned_until: clock + 2 * 3_600_000 });
    await new Promise(r => setTimeout(r, 100));
    b.json.length = 0;
    // 已经告诉过的不再推
    await new Promise(r => setTimeout(r, 100));
    expect(last(b, 'voice_changed')).toBeUndefined();
    // 运维解除：不用重进，几次检查之内就收到 voice_changed，重读 status 已没有禁语音，能邀请
    expect(await run(['unban', ben.player])).toBe(0);
    await until(() => last(b, 'voice_changed'));
    expect((await call(ben, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ team: null, voice_banned_until: null });
    expect(await post(ben, VOICE_PATHS.invite, { handle: ann.handle })).toMatchObject({ status: 200, ok: true });
    // 拿着语音证的 Cat 被禁、解除：这里不推，照旧由下一次心跳换证、推 voice_changed
    c.json.length = 0;
    expect(await run(['ban', cat.player, '2', 'shouting', '--by', 'sj'])).toBe(0);
    await new Promise(r => setTimeout(r, 150));
    expect(last(c, 'voice_changed')).toBeUndefined();
    expect(await post(cat, VOICE_PATHS.heartbeat, { lease_id: gc.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    await until(() => last(c, 'voice_changed'));
  });

  it('举报队友：offensive_voice 记下队伍和在队时长，不带原文；Offensive chat 照收但不计数；第 2 个计数的人不禁、第 3 个禁语音 24 小时并换成只收听的证', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan'), eve = await account('Eve');
    const others = [ben, cat, dan, eve];
    for (const x of others) await befriend(ann, x);
    const a = await social(port, ann.token);
    for (const x of others) await social(port, x.token);
    const id = await team(ann, others);
    const ga = await join(ann);
    clock += 90_000;
    for (const bad of ['spam', 'offensive_messages', ''])
      expect(await post(ben, VOICE_PATHS.report, { handle: ann.handle, reason: bad })).toMatchObject({ status: 400, code: 'SCHEMA' });
    // 举报抽屉的 Offensive chat（offensive_message）：照原理由记下，不附原文，不计入自动禁语音（SEN-Q-871 只算不当语音和骚扰）
    expect(await post(ben, VOICE_PATHS.report, { handle: ann.handle, reason: 'offensive_message' })).toEqual({ status: 200, ok: true, already: false });
    expect(safetyStore.reports[0]).toMatchObject({ reporter_id: ben.player, target_id: ann.player, reason: 'offensive_message', place: `df-voice:${id}`,
      layer: 90, context: null });
    // 同一个人 24 小时内再报（换理由也一样）：回 already，不另记一行
    expect(await post(ben, VOICE_PATHS.report, { handle: ann.handle, reason: 'offensive_voice' })).toEqual({ status: 200, ok: true, already: true });
    expect(safetyStore.reports).toHaveLength(1);
    // 第 1 个计数的人（Offensive voice chat）
    expect(await post(cat, VOICE_PATHS.report, { handle: ann.handle, reason: 'offensive_voice' })).toMatchObject({ ok: true, already: false });
    // 第 2 个计数的人（骚扰）：已有 3 个不同的人举报，但 Ben 的 Offensive chat 不算，不禁
    expect(await post(dan, VOICE_PATHS.report, { handle: ann.handle, reason: 'harassment' })).toMatchObject({ ok: true, already: false });
    expect(await bans.active(ann.player, clock)).toBeNull();
    const speaking = await join(ann);
    expect(speaking).toMatchObject({ status: 200, can_speak: true });
    // 第 3 个计数的人：禁语音 24 小时，马上换证
    expect(await post(eve, VOICE_PATHS.report, { handle: ann.handle, reason: 'offensive_voice' })).toMatchObject({ ok: true, already: false });
    expect(await bans.active(ann.player, clock)).toMatchObject({ muted_until: clock + DAY, created_by: 'auto', reason: 'auto: reported by 3 players' });
    await until(() => last(a, 'voice_changed'));
    for (const g of [ga, speaking])
      expect(await post(ann, VOICE_PATHS.heartbeat, { lease_id: g.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    const listen = await join(ann);
    expect(listen).toMatchObject({ status: 200, party_id: id, can_speak: false });
    expect((await new TokenVerifier('APIdfdev', SECRET).verify(listen.token)).video).toMatchObject({ canPublish: false, canSubscribe: true });
    expect(await post(ann, VOICE_PATHS.invite, { handle: ben.handle })).toMatchObject({ status: 403, code: 'VOICE_BANNED', until: clock + DAY });
    expect(safetyStore.reports.map(r => r.reason)).toEqual(['offensive_message', 'offensive_voice', 'harassment', 'offensive_voice']);
    // 文字聊天的自动禁言（offensive_message、harassment）只有 2 个人，不触发
    expect(await chatMutes.active(ann.player, clock)).toBeNull();
    // 不在同一个队的人举报不了；队员不能举报自己
    const fay = await account('Fay');
    expect(await post(fay, VOICE_PATHS.report, { handle: ann.handle, reason: 'offensive_voice' })).toMatchObject({ status: 404 });
    expect(await post(ann, VOICE_PATHS.report, { handle: ann.handle, reason: 'other' })).toMatchObject({ status: 404 });
  });

  it('年龄页：答过“没过”改不成“过”；改成没过时离队', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await social(port, ben.token);
    await team(ann, [ben]);
    expect(await post(ben, VOICE_PATHS.age, { ok: 'yes' })).toMatchObject({ status: 400, code: 'SCHEMA' });
    expect(await post(ben, VOICE_PATHS.age, { ok: false })).toEqual({ status: 200, ok: true, age_ok: false });
    expect(await post(ben, VOICE_PATHS.age, { ok: true })).toEqual({ status: 200, ok: true, age_ok: false });
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team).toBeNull();
    expect(await join(ben)).toMatchObject({ status: 403, code: 'AGE_GATE' });
  });

  it('SEN-C-782：经语音的旧接口答成“没过”：开着频道的房间连接也马上收不到同层的发言，发言回 AGE_GATE', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const pier = config.rooms.find(r => r.chat)!.id;
    const room = async (who: Who) => {
      const ws = new WebSocket(`ws://127.0.0.1:${port}${ONLINE_PATH}`, { headers: { authorization: `Bearer ${who.token}` } });
      sockets.push(ws);
      const c: Client = { ws, json: [] };
      ws.on('message', (data, binary) => { if (!binary) c.json.push(JSON.parse(String(data))); });
      await new Promise((resolve, reject) => { ws.once('open', resolve); ws.once('error', reject); });
      ws.send(JSON.stringify({ t: 'join', outpost: pier, chat: 1 }));
      return { c, joined: await until(() => c.json.find(m => m.t === 'joined')) };
    };
    const a = await room(ann), b = await room(ben);
    expect([a.joined.chat, b.joined.chat]).toEqual([true, true]);
    const say = async (x: { c: Client; joined: Record<string, any> }, text: string) => {
      const from = x.c.json.filter(m => m.t === 'say_result').length;
      x.c.ws.send(JSON.stringify({ t: 'say', epoch: x.joined.epoch, text }));
      return until(() => x.c.json.filter(m => m.t === 'say_result')[from]);
    };
    const said = (x: { c: Client }) => x.c.json.filter(m => m.t === 'said').map(m => m.text);
    expect(await say(a, 'one')).toMatchObject({ ok: true });
    await until(() => said(b).includes('one') || undefined);
    expect(await post(ben, VOICE_PATHS.age, { ok: false })).toEqual({ status: 200, ok: true, age_ok: false });
    clock += 60_000;
    expect(await say(a, 'two')).toMatchObject({ ok: true });
    await until(() => said(a).includes('two') || undefined);
    await new Promise(r => setTimeout(r, 250));
    expect(said(b)).toEqual(['one']);
    expect(await say(b, 'me?')).toEqual({ t: 'say_result', ok: false, code: 'AGE_GATE' });
  });

  it('SEN-C-785、SEN-C-791：经 /v1/parcels/age 答成“没过”时读年龄的库出错：房间频道照样收回，语音照样离队、收回语音证', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben);
    await befriend(ann, cat);
    await social(port, ben.token);
    await social(port, cat.token);
    await team(ann, [ben, cat]);
    // Ben 连着开着频道的房间：房间的钩子要查他的年龄
    const pier = config.rooms.find(r => r.chat)!.id;
    const ws = new WebSocket(`ws://127.0.0.1:${port}${ONLINE_PATH}`, { headers: { authorization: `Bearer ${ben.token}` } });
    sockets.push(ws);
    const c: Client = { ws, json: [] };
    ws.on('message', (data, binary) => { if (!binary) c.json.push(JSON.parse(String(data))); });
    await new Promise((resolve, reject) => { ws.once('open', resolve); ws.once('error', reject); });
    ws.send(JSON.stringify({ t: 'join', outpost: pier, chat: 1 }));
    const joined = await until(() => c.json.find(m => m.t === 'joined'));
    expect(joined).toMatchObject({ chat: true });
    const get = ages.get.bind(ages);
    ages.get = async () => { throw new Error('db down'); };
    expect(await post(ben, AGE_PATH, { ok: false })).toEqual({ status: 200, ok: true, age_ok: false });
    // SEN-C-791：房间的钩子按存下的答案收回频道，不再读库：读库出错也照样收回，发言马上回 AGE_GATE
    ws.send(JSON.stringify({ t: 'say', epoch: joined.epoch, text: 'me?' }));
    expect(await until(() => c.json.find(m => m.t === 'say_result'))).toEqual({ t: 'say_result', ok: false, code: 'AGE_GATE' });
    ages.get = get;
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team.members.map((m: { handle: string }) => m.handle).sort())
      .toEqual([ann.handle, cat.handle].sort());
    expect((await call(ben, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ team: null, age_ok: false });
  });

  it('SEN-C-720：经 /v1/parcels/age 答的和语音读的是同一份；在那里改成没过也离队，语音的 status 跟着变', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat', { age: null });
    await befriend(ann, ben);
    await befriend(ann, cat);
    await social(port, ben.token);
    await social(port, cat.token);
    // cat 只经新接口答“过”：语音照样认
    expect((await call(cat, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ age_ok: null });
    expect(await post(cat, AGE_PATH, { ok: true })).toEqual({ status: 200, ok: true, age_ok: true });
    expect((await call(cat, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ age_ok: true });
    await team(ann, [ben, cat]);
    expect(await post(ben, AGE_PATH, { ok: false })).toEqual({ status: 200, ok: true, age_ok: false });
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team.members.map((m: { handle: string }) => m.handle).sort())
      .toEqual([ann.handle, cat.handle].sort());
    expect((await call(ben, 'GET', VOICE_PATHS.team)).json()).toMatchObject({ team: null, age_ok: false });
    expect(await join(ben)).toMatchObject({ status: 403, code: 'AGE_GATE' });
  });
});

describe('后台、登出、删号', () => {
  it('社交连接断开后位置保留 3 分钟：回来还在、收到队伍；超时自动离队', async () => {
    // 定时清理每 30 毫秒跑一次，时间按 clock 算
    const port = await real({ sweepMs: 30 });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(ann, cat);
    // Ann 也连着社交连接：只走 HTTP 进队、从没连上的人同样按后台算宽限
    await social(port, ann.token);
    const b = await social(port, ben.token); await social(port, cat.token);
    const id = await team(ann, [ben, cat]);
    b.ws.close();
    await until(() => b.ws.readyState === WebSocket.CLOSED || undefined);
    await new Promise(r => setTimeout(r, 50));
    clock += 2 * 60_000;
    await sweep();
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team.members).toHaveLength(3);
    const back = await social(port, ben.token);
    expect(await until(() => last(back, 'team'))).toMatchObject({ id });
    back.ws.close();
    await new Promise(r => setTimeout(r, 50));
    clock += 3 * 60_000 + 1;
    await sweep();
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team.members.map((m: { name: string }) => m.name)).toEqual(['Ann', 'Cat']);
  });

  it('登出离队；删号离队，禁语音和年龄答案一并删除', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(ann, cat);
    await social(port, ben.token); await social(port, cat.token);
    await team(ann, [ben, cat]);
    expect((await call(ben, 'DELETE', '/v1/auth/token')).statusCode).toBe(200);
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team.members).toHaveLength(2);
    await bans.mute({ player_id: cat.player, muted_until: clock + DAY, reason: 'x', created_at: clock, created_by: 'sj' });
    expect((await call(cat, 'DELETE', '/v1/users/me', { password: 'correct horse' })).json()).toMatchObject({ ok: true, deleted: true });
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team).toBeNull();
    expect(bans.rows.has(cat.player)).toBe(false);
    expect(ages.rows.has(cat.player)).toBe(false);
    expect(ages.rows.has(ann.player)).toBe(true);
    // The web deletion page says so too, in the privacy policy's "Delete your account" words (SEN-C-719).
    const page = (await call(undefined, 'GET', '/v1/account/delete')).body;
    expect(page).toContain("<li>Your friends and friend requests, all private messages between you and other players, any mute, any voice chat ban and whether you're old enough to chat, and your agreement to our Terms of Service.</li>");
    expect(page).toContain("<li>If you're in a voice team, you leave it and voice chat disconnects right away.</li>");
  });

  it('在另一台设备登录（SEN-C-613 一个账号只留一台设备）：旧设备的会话结束，和登出一样离队、收回语音证', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await social(port, ben.token);
    await team(ann, [ben]);
    const ga = await join(ann), gb = await join(ben);
    expect(gb.status).toBe(200);
    const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/login', remoteAddress: `198.51.100.${++network % 250}`,
      payload: { email: 'ben@example.com', password: 'correct horse' } });
    expect(res.statusCode).toBe(200);
    const now = { ...ben, token: res.json().token as string };
    expect((await call(ben, 'GET', VOICE_PATHS.team)).statusCode).toBe(401);
    expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team).toBeNull();
    expect(media.deleted).toContain(ga.room);
    expect(await post(now, VOICE_PATHS.heartbeat, { lease_id: gb.lease_id })).toMatchObject({ status: 409, code: 'VOICE_EXPIRED' });
    expect((await call(now, 'GET', VOICE_PATHS.team)).json().team).toBeNull();
  });

  // SEN-C-618: a stuck SFU no longer holds the sign-in's reply; the team and the grant end in the background.
  it('在另一台设备登录时语音服务卡住：登录照常回复、旧 token 401，语音服务恢复后离队、收回语音证', async () => {
    const port = await real({ voiceRevokeWaitMs: 50 });
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await social(port, ben.token);
    await team(ann, [ben]);
    const ga = await join(ann);
    expect((await join(ben)).status).toBe(200);
    let release!: () => void;
    const stuck = new Promise<void>(resolve => release = resolve);
    const deleteRoom = media.deleteRoom.bind(media);
    media.deleteRoom = async name => { await stuck; return deleteRoom(name); };
    const warn = vi.spyOn(app!.log, 'warn');
    try {
      const started = Date.now();
      const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/login', remoteAddress: `198.51.100.${++network % 250}`,
        payload: { email: 'ben@example.com', password: 'correct horse' } });
      expect(res.statusCode).toBe(200);
      expect(Date.now() - started).toBeLessThan(1000);
      expect((await call(ben, 'GET', VOICE_PATHS.team)).statusCode).toBe(401);
      expect(media.deleted).not.toContain(ga.room);
      expect(warn).toHaveBeenCalledWith(expect.stringContaining(`voice team sign-out for ${ben.player} still running after 50 ms`));
      release();
      await vi.waitFor(() => expect(media.deleted).toContain(ga.room));
      await vi.waitFor(() => expect(warn).toHaveBeenCalledWith(expect.stringContaining('finished in the background')));
      expect((await call(ann, 'GET', VOICE_PATHS.team)).json().team).toBeNull();
    } finally { release(); warn.mockRestore(); }
  });
});

/**
 * 自动禁语音按不同的举报人计：同一个人多次举报（同一理由或换理由，记成了多行）只算一个人。
 * 同一对象的 24 小时去重放宽到 1 秒，好让同一个人真的记下多行。
 */
async function autoBanCountsDistinctReporters(store: SafetyStore, [ann, ben, cat, dan]: string[]) {
  let now = 10 * DAY;
  const safety = new ParcelSafety(store, () => now, { sameTargetMs: 1000, perReporter: 20, windowMs: DAY });
  const bansNow = new MemoryChatMuteStore(), banned: string[] = [];
  safety.autoVoiceBan = { bans: bansNow, config: VOICE_TEAM_DEFAULTS.auto_ban, banned: p => { banned.push(p); } };
  const report = async (from: string, reason: 'offensive_voice' | 'harassment' | 'other') => {
    now += 2000;
    expect(await safety.record(from, ann!, reason, { place: 'df-voice:0123456789abcdef', layer: 1 })).toEqual({ ok: true, already: false });
  };
  for (const reason of ['offensive_voice', 'harassment', 'offensive_voice', 'harassment'] as const) await report(ben!, reason);
  await report(cat!, 'other');   // 不算的理由
  expect(await bansNow.active(ann!, now)).toBeNull();
  await report(cat!, 'offensive_voice');
  expect(await bansNow.active(ann!, now)).toBeNull();
  expect(banned).toEqual([]);
  await report(dan!, 'harassment');
  expect(await bansNow.active(ann!, now)).toMatchObject({ created_by: 'auto', reason: 'auto: reported by 3 players' });
  expect(banned).toEqual([ann]);
}

describe('自动禁语音只按不同的举报人计', () => {
  it('同一个人重复举报、换理由再报都只算一个人；第三个不同的人才触发（内存）', async () => {
    await autoBanCountsDistinctReporters(new MemorySafetyStore(), ['ann', 'ben', 'cat', 'dan']);
  });
});

/** 等定时清理跑过几轮（sweepMs 很短时）。 */
const sweep = () => new Promise(r => setTimeout(r, 150));

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('PostgreSQL：禁语音表、年龄答案、举报理由、级联删除', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  async function person(name: string) {
    const user = randomUUID(), player = randomUUID();
    await pool.query('INSERT INTO users (id, email, created_at, last_seen_at, display_name) VALUES ($1, $2, 0, 0, $3)', [user, `${player}@example.com`, name]);
    await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at, user_id) VALUES ($1, $2, 0, 0, $3)', [player, 'acct:' + player, user]);
    return { player, user };
  }

  it('迁移可重复执行；举报理由约束收 offensive_voice；禁语音和年龄答案随账号删除', async () => {
    await migrate(pool); await migrate(pool);
    await truncateAll(pool);
    const ann = await person('Ann'), ben = await person('Ben');
    await pool.query(`INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, created_at) VALUES ($1, $2, 'offensive_voice', 'df-voice:0123456789abcdef', 90, 1)`,
      [ann.player, ben.player]);
    await expect(pool.query(`INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, created_at) VALUES ($1, $2, 'voice', 'x', 0, 1)`,
      [ann.player, ben.player])).rejects.toThrow();
    const bansPg = new PgChatMuteStore(pool, 'parcel_voice_bans'), agesPg = new PgAgeStore(pool);
    await bansPg.mute({ player_id: ben.player, muted_until: 10 ** 13, reason: 'x', created_at: 0, created_by: 'sj' });
    expect(await bansPg.active(ben.player, 0)).toMatchObject({ muted_until: 10 ** 13 });
    expect(await bansPg.list(0)).toMatchObject([{ player_id: ben.player, user_id: ben.user, name: 'Ben' }]);
    // 文字禁言表不受影响
    expect(await new PgChatMuteStore(pool).active(ben.player, 0)).toBeNull();
    expect(await agesPg.get(ben.player)).toBeNull();
    expect(await agesPg.set(ben.player, true, 1)).toBe(true);
    expect(await agesPg.set(ben.player, false, 2)).toBe(false);
    expect(await agesPg.set(ben.player, true, 3)).toBe(false);
    expect(await agesPg.get(ben.player)).toBe(false);
    await pool.query('DELETE FROM users WHERE id = $1', [ben.user]);
    for (const t of ['parcel_voice_bans', 'parcel_age_answers', 'parcel_reports'])
      expect((await pool.query(`SELECT count(*)::int AS n FROM ${t}`)).rows[0].n, t).toBe(0);
  });

  it('回滚到旧版本（它的 schema 加回 v2 约束）再升级回来：v2 被去掉，offensive_voice 照常写入', async () => {
    await truncateAll(pool);
    await pool.query(`ALTER TABLE parcel_reports ADD CONSTRAINT parcel_reports_reason_v2
      CHECK (reason IN ('offensive_name', 'harassment', 'cheating', 'other', 'offensive_message'))`);
    await migrate(pool);
    const checks = await pool.query(
      "SELECT conname FROM pg_constraint WHERE conrelid = 'parcel_reports'::regclass AND contype = 'c' AND pg_get_constraintdef(oid) LIKE '%reason%' ORDER BY conname");
    expect(checks.rows.map(r => r.conname)).toEqual(['parcel_reports_reason_v3']);
    const ann = await person('Ann'), ben = await person('Ben');
    await pool.query(`INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, created_at) VALUES ($1, $2, 'offensive_voice', 'df-voice:x', 0, 1)`,
      [ann.player, ben.player]);
  });

  it('自动禁语音按不同的举报人计（PostgreSQL 的 reportersOf）', async () => {
    await truncateAll(pool);
    const ids = [await person('Ann'), await person('Ben'), await person('Cat'), await person('Dan')].map(p => p.player);
    await autoBanCountsDistinctReporters(new PgSafetyStore(pool), ids);
  });
});
