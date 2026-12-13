/**
 * 动态农场的社交连接和私聊（SEN-C-523；方案 docs/plans/C-514.md 第 2.2 节）。
 * - 在线状态：好友上线、下线、换地点，连着的好友实时收到；陌生人收不到；好友面板带在线、地点、最后在线和未读数。
 * - 私聊：只在好友之间；对方连着时实时收到，不连着时上线拿到未读数；同一个 nonce 重发不重复写；读到哪一条按会话记。
 * - 过滤、限流、禁言对私聊生效；私聊里的举报附两个人的原文（服务端从库里取）。
 * - 删好友、屏蔽后会话对两人隐藏、不能再发；超过保留期的私聊自动清理；删号时消息一并删除。
 * 前面走 buildApp 的真实账号（内存存储）；存储的约定在内存和 PostgreSQL 上各跑一遍（没有 TEST_DATABASE_URL 时跳过 PostgreSQL）。
 */
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import pg from 'pg';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { WebSocket } from 'ws';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { loadParcelOnline, ONLINE_PATH } from '../../src/parcels/online.js';
import { MemorySafetyStore, SAFETY_PATHS } from '../../src/parcels/safety.js';
import { DEFAULT_FRIEND_LIMITS, FRIEND_PATHS, MemoryFriendStore, PgFriendStore, type FriendStore } from '../../src/parcels/friends.js';
import { MemoryChatMuteStore } from '../../src/parcels/chat_safety.js';
import { DM_PATHS, MemorySocialStore, ParcelSocial, PgSocialStore, SOCIAL_DEFAULTS, SOCIAL_PATH, scheduleDmPurge, socialFromEnv,
  type SocialStore } from '../../src/parcels/social.js';
import { CHAT_TERMS_PATH, TERMS_REQUIRED } from '../../src/parcels/chat_terms.js';
import { AGE_GATE, AGE_PATH, MemoryAgeStore, type AgeStore } from '../../src/parcels/age.js';
import { publicPlayer } from '../../src/p0/online/hub.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const PIER = 'df-pier:aquatic_park';
const DAY = 24 * 60 * 60 * 1000;
const config = loadParcelOnline(DEFAULT_CONTENT_DIR);
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);

let app: FastifyInstance | undefined;
let safetyStore: MemorySafetyStore;
let friendStore: MemoryFriendStore;
let socialStore: MemorySocialStore;
let mutes: MemoryChatMuteStore;
const sockets: WebSocket[] = [];
let clock = Date.now();
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
});

interface Client { ws: WebSocket; json: Record<string, any>[]; closed?: { code: number; reason: string } }
function open(port: number, pathname: string, token: string): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}${pathname}`, { headers: { authorization: `Bearer ${token}` } });
  sockets.push(ws);
  const client: Client = { ws, json: [] };
  ws.on('message', (data, binary) => { if (!binary) client.json.push(JSON.parse(String(data))); });
  ws.on('close', (code, reason) => { client.closed = { code, reason: String(reason) }; });
  return new Promise((resolve, reject) => {
    ws.once('open', () => resolve(client)); ws.once('error', reject);
    ws.once('unexpected-response', (_req, res) => reject(new Error('HTTP ' + res.statusCode)));
  });
}
/** 连上社交连接，等到连上时的未读数（最后一条见面消息）。 */
async function social(port: number, token: string): Promise<Client> {
  const c = await open(port, SOCIAL_PATH, token);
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
const sleep = (ms: number) => new Promise(r => setTimeout(r, ms));
const after = (c: Client, from: number, t: string) => c.json.slice(from).filter(m => m.t === t);
const listen = async (a: FastifyInstance) => Number(new URL(await a.listen({ port: 0, host: '127.0.0.1' })).port);

async function real(opts: { presence_ms?: number; watchMs?: number; chatAgeGate?: boolean; ages?: AgeStore } = {}) {
  clock = Date.now();
  const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  safetyStore = new MemorySafetyStore(async id => store.displayNameOf(id));
  friendStore = new MemoryFriendStore(async (a, b) => (await safetyStore.hiddenWith(a)).includes(b));
  socialStore = new MemorySocialStore(async (a, b) => (await friendStore.friendIds(a)).includes(b));
  mutes = new MemoryChatMuteStore();
  app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false }, parcelOnline: config,
    parcelSafety: safetyStore, parcelFriends: friendStore, parcelSocial: socialStore, chat: { mutes, ...(opts.watchMs ? { watchMs: opts.watchMs } : {}) },
    parcelFriendsOn: true, ...(opts.chatAgeGate !== undefined ? { parcelChatAgeGate: opts.chatAgeGate } : {}),
    ...(opts.ages ? { parcelAges: opts.ages } : {}),
    parcelSocialOptions: { timing: { presence_ms: opts.presence_ms ?? 200 } } });
  return listen(app);
}
let network = 0;
interface Who { token: string; player: string; handle: string }
/**
 * 注册一个邮箱账号；agree 为 true 时顺带同意当前版本的聊天条款（C-526，发私聊要先同意）；age 不为 null 时把年龄页的答案
 * 报给服务端（SEN-C-720，发私聊要答过“过”）。
 */
async function account(name: string, agree = true, age: boolean | null = true): Promise<Who> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.100.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  if (agree) expect((await app!.inject({ method: 'POST', url: CHAT_TERMS_PATH, payload: { version: 1 },
    headers: { authorization: `Bearer ${res.json().token}` } })).statusCode).toBe(200);
  if (age !== null) expect((await app!.inject({ method: 'POST', url: AGE_PATH, payload: { ok: age },
    headers: { authorization: `Bearer ${res.json().token}` } })).json()).toEqual({ ok: true, age_ok: age });
  return { token: res.json().token, player: res.json().player_id, handle: publicPlayer(res.json().player_id) };
}
/** 直接在存储里加好友（不经过房间，连社交连接之前用）。 */
async function befriend(a: Who, b: Who) {
  expect(await friendStore.request(a.player, b.player, clock, DEFAULT_FRIEND_LIMITS)).toBe('requested');
  expect(await friendStore.accept(b.player, a.player, clock, DEFAULT_FRIEND_LIMITS)).toBe('friends');
}
/** SEN-C-785：直接写进存储的一条私聊（C-782 之前存下、那时不查收件人的旧消息）。 */
async function stored(from: Who, to: Who, text: string) {
  const out = await socialStore.send(from.player, to.player, text, clock, null);
  if (out.kind !== 'sent') throw new Error(out.kind);
  return out.row;
}
const call = (token: string | undefined, method: 'GET' | 'POST' | 'DELETE', url: string, payload?: object) =>
  app!.inject({ method, url, ...(payload ? { payload } : {}), headers: token ? { authorization: `Bearer ${token}` } : {} });
let nonces = 0;
/** 发一条私聊，等结果。 */
async function dm(c: Client, to: Who, text: string, nonce = `n${++nonces}`): Promise<Record<string, any>> {
  const from = c.json.length;
  c.ws.send(JSON.stringify({ t: 'dm', to: to.handle, text, nonce }));
  return until(() => c.json.slice(from).find(m => m.t === 'dm_result' && m.nonce === nonce));
}
async function joinRoom(port: number, who: Who, outpost = PIER, extra: object = {}): Promise<Client> {
  const c = await open(port, ONLINE_PATH, who.token);
  const from = c.json.length;
  c.ws.send(JSON.stringify({ t: 'join', outpost, at: [0, 0], ...extra }));
  await until(() => c.json.slice(from).find(m => m.t === 'roster'));
  return c;
}

describe('在线状态：只有好友看得到，上线、下线、换地点实时推', () => {
  it('好友上线、进码头、下线，连着的好友依次收到；陌生人什么都收不到；好友面板带在线、地点、最后在线', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben);
    const b = await social(port, ben.token), c = await social(port, cat.token);
    // 连上时：好友的在线状态（Ann 还没连过：不在线，没有最后在线时间）
    expect(b.json.find(m => m.t === 'friends')).toEqual({ t: 'friends', friends: [{ handle: ann.handle, online: false }] });
    expect(c.json.find(m => m.t === 'friends')).toEqual({ t: 'friends', friends: [] });

    const a = await social(port, ann.token);
    expect(a.json.find(m => m.t === 'friends')).toEqual({ t: 'friends', friends: [{ handle: ben.handle, online: true }] });
    expect(await until(() => after(b, 0, 'presence')[0])).toEqual({ t: 'presence', handle: ann.handle, online: true });

    // 进码头：地点是码头的房间编号（客户端显示地名）；只换地点，5 秒（测试 200 毫秒）内最多推一次，最后的状态总会推到
    const from = b.json.length;
    const room = await joinRoom(port, ann);
    expect(await until(() => after(b, from, 'presence').find(m => m.place === PIER)))
      .toEqual({ t: 'presence', handle: ann.handle, online: true, place: PIER });
    const list = (await call(ben.token, 'GET', FRIEND_PATHS.list)).json();
    expect(list.friends).toEqual([expect.objectContaining({ handle: ann.handle, name: 'Ann', online: true, place: PIER, unread: 0 })]);
    // 离开码头：不再带地点
    const left = b.json.length;
    room.ws.close();
    expect(await until(() => after(b, left, 'presence').find(m => m.online && !m.place))).toEqual({ t: 'presence', handle: ann.handle, online: true });

    // 下线：马上推，带最后在线时间；好友面板显示最后在线
    clock += 1000;
    const off = b.json.length;
    a.ws.close();
    expect(await until(() => after(b, off, 'presence')[0])).toEqual({ t: 'presence', handle: ann.handle, online: false, last_seen: clock });
    expect((await call(ben.token, 'GET', FRIEND_PATHS.list)).json().friends)
      .toEqual([expect.objectContaining({ handle: ann.handle, online: false, last_seen: clock, unread: 0 })]);
    // 陌生人：一条在线状态都没收到；也看不到 Ann 的最后在线（好友面板里没有她）
    await sleep(300);
    expect(after(c, 0, 'presence')).toEqual([]);
    expect((await call(cat.token, 'GET', FRIEND_PATHS.list)).json().friends).toEqual([]);
  });

  it('所在地点：码头、驿站给房间编号，自家农场 home，别人农场 visiting（不说是谁家），其余不带', () => {
    const owner = new Map([['df-farm:x:1', 'ann']]);
    const occupant = new Map<string, string>([['ann', 'df-farm:x:1'], ['ben', 'df-farm:x:1'], ['cat', 'df-post:washington_square'], ['dan', PIER]]);
    const s = new ParcelSocial({ store: new MemorySocialStore(async () => true), friends: {} as never, safety: {} as never, chat: {} as never,
      now: () => 0, account: async () => null });
    try {
      s.attach({ occupant: (p: string) => occupant.has(p) ? { outpost: occupant.get(p) } : undefined } as never,
        { isFarmRoom: (id: string) => id.startsWith('df-farm:'), ownerOf: (id: string) => owner.get(id) } as never);
      const placeOf = (p: string) => (s as unknown as { placeOf(p: string): string | null }).placeOf(p);
      expect(['ann', 'ben', 'cat', 'dan', 'eve'].map(placeOf)).toEqual(['home', 'visiting', 'df-post:washington_square', PIER, null]);
      expect(s.presenceOf('ann')).toEqual({ online: false });   // 没连社交连接：不在线，也不给地点
    } finally { s.close(); }
  });

  it('在房间里加成好友：两边连着的都收到 friend added（带对方的在线状态）；收到的申请数实时推；删好友收到 removed', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const a = await social(port, ann.token), b = await social(port, ben.token);
    expect(a.json.find(m => m.t === 'unread')).toEqual({ t: 'unread', dms: {}, requests: 0 });
    const ra = await joinRoom(port, ann);
    await joinRoom(port, ben);
    const benPeer = await until(() => {
      for (const m of ra.json) if (m.t === 'peer' && m.member.name === 'Ben') return m.member.id as number;
      return undefined;
    });
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: benPeer })).json()).toEqual({ ok: true, state: 'requested' });
    expect(await until(() => after(b, 0, 'requests')[0])).toEqual({ t: 'requests', count: 1 });
    const fromA = a.json.length, fromB = b.json.length;
    expect((await call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).statusCode).toBe(200);
    expect(await until(() => after(a, fromA, 'friend')[0])).toEqual({ t: 'friend', handle: ben.handle, state: 'added', online: true, place: PIER });
    expect(await until(() => after(b, fromB, 'friend')[0])).toEqual({ t: 'friend', handle: ann.handle, state: 'added', online: true, place: PIER });
    expect(await until(() => after(b, fromB, 'requests')[0])).toEqual({ t: 'requests', count: 0 });
    // 成了好友之后马上能私聊
    expect(await dm(a, ben, 'hi Ben')).toMatchObject({ ok: true });

    const rmA = a.json.length;
    expect((await call(ben.token, 'POST', FRIEND_PATHS.remove, { handle: ann.handle })).statusCode).toBe(200);
    expect(await until(() => after(a, rmA, 'friend')[0])).toEqual({ t: 'friend', handle: ben.handle, state: 'removed' });
    // 不再是好友：之后换地点、下线都不再推给对方
    const quiet = b.json.length;
    a.ws.close();
    await sleep(300);
    expect(after(b, quiet, 'presence')).toEqual([]);
  });
});

describe('私聊：只在好友之间，在线实时收到，离线上线后拿到未读数', () => {
  it('对方在线时实时收到；不是好友的发不了；同一个 nonce 重发不重复写', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    const sent = await dm(a, ben, '  hello   Ben ', 'k1');
    expect(sent).toEqual({ t: 'dm_result', nonce: 'k1', ok: true, id: expect.any(Number), at: clock, text: 'hello Ben' });
    expect(await until(() => after(b, 0, 'dm')[0])).toEqual({ t: 'dm', from: ann.handle, id: sent.id, text: 'hello Ben', at: clock });
    // 断线重发：同一个 nonce 回第一次的结果，不再写、不再推
    expect(await dm(a, ben, 'hello Ben', 'k1')).toEqual(sent);
    await sleep(100);
    expect(after(b, 0, 'dm')).toHaveLength(1);
    expect(socialStore.dms).toHaveLength(1);
    // 不是好友：NOT_FRIEND，不写
    expect(await dm(a, cat, 'hi Cat')).toMatchObject({ ok: false, code: 'NOT_FRIEND' });
    // 格式不对
    a.ws.send(JSON.stringify({ t: 'dm', to: 'nope', text: 'x', nonce: 'bad1' }));
    expect(await until(() => a.json.find(m => m.nonce === 'bad1'))).toEqual({ t: 'dm_result', nonce: 'bad1', ok: false, code: 'SCHEMA' });
    expect(socialStore.dms).toHaveLength(1);
    // SEN-C-732：全角标点和全角字符原样存、原样回给发的人、原样推给对方
    const zh = await dm(a, ben, '你好，测试！中文：OK？ＯＫ', 'k2');
    expect(zh).toMatchObject({ ok: true, text: '你好，测试！中文：OK？ＯＫ' });
    expect(await until(() => after(b, 0, 'dm')[1])).toMatchObject({ id: zh.id, text: '你好，测试！中文：OK？ＯＫ' });
    expect(socialStore.dms.at(-1)?.body).toBe('你好，测试！中文：OK？ＯＫ');
    // 心跳
    a.ws.send(JSON.stringify({ t: 'ping', at: 7 }));
    expect(await until(() => a.json.find(m => m.t === 'pong'))).toEqual({ t: 'pong', at: 7, time: clock });
  });

  it('SEN-C-581：首发卡住时到的重发（同一个 nonce）等首发答完，两次都回同一条，只写一条、只推一次（取证 V-2035 第 2 条）', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    // 写库卡住（取证里是 kill -STOP 服务端）：首发已过 ChatGuard，重发以前会撞上它的重复规则回 TOO_FAST
    let release!: () => void;
    const gate = new Promise<void>(r => { release = r; });
    const send = socialStore.send.bind(socialStore);
    socialStore.send = async (...args) => { await gate; return send(...args); };
    const from = a.json.length;
    const frame = JSON.stringify({ t: 'dm', to: ben.handle, text: 'this one will stall', nonce: 'r1' });
    a.ws.send(frame);
    await sleep(100);
    a.ws.send(frame);
    await sleep(100);
    expect(after(a, from, 'dm_result')).toEqual([]);
    release();
    const results = await until(() => { const r = after(a, from, 'dm_result'); return r.length === 2 ? r : undefined; });
    expect(results[0]).toEqual({ t: 'dm_result', nonce: 'r1', ok: true, id: expect.any(Number), at: clock, text: 'this one will stall' });
    expect(results[1]).toEqual(results[0]);
    await sleep(100);
    expect(after(b, 0, 'dm')).toHaveLength(1);
    expect(socialStore.dms).toHaveLength(1);
    // 历史里自己发的带 nonce（客户端据此认出重连前没收到回执的那条已经发出），对方看到的不带
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).json().messages)
      .toEqual([{ id: results[0].id, mine: true, text: 'this one will stall', at: clock, nonce: 'r1' }]);
    expect((await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}`)).json().messages)
      .toEqual([{ id: results[0].id, mine: false, text: 'this one will stall', at: clock }]);
  });

  it('对方离线时只记未读；上线时拿到未读数；历史一页一页往前翻；标已读后未读清零', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token);
    const ids: number[] = [];
    for (let i = 0; i < 3; i++) { clock += 1000; ids.push((await dm(a, ben, `message ${i}`)).id); }
    const b = await social(port, ben.token);
    expect(b.json.find(m => m.t === 'unread')).toEqual({ t: 'unread', dms: { [ann.handle]: 3 }, requests: 0 });
    expect((await call(ben.token, 'GET', DM_PATHS.unread)).json()).toEqual({ ok: true, dms: { [ann.handle]: 3 }, requests: 0 });
    expect((await call(ben.token, 'GET', FRIEND_PATHS.list)).json().friends).toEqual([expect.objectContaining({ handle: ann.handle, unread: 3,
      last: { id: ids[2], mine: false, text: 'message 2', at: clock } })]);
    expect((await call(ann.token, 'GET', FRIEND_PATHS.list)).json().friends).toEqual([expect.objectContaining({ handle: ben.handle, unread: 0,
      last: { id: ids[2], mine: true, text: 'message 2', at: clock } })]);

    const page = (await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}`)).json();
    expect(page).toEqual({ ok: true, more: false, last_read: 0,
      messages: ids.map((id, i) => ({ id, mine: false, text: `message ${i}`, at: clock - 2000 + i * 1000 })) });
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}&before=${ids[2]}`)).json().messages.map((m: { id: number; mine: boolean }) => [m.id, m.mine]))
      .toEqual([[ids[0], true], [ids[1], true]]);
    expect((await call(ben.token, 'POST', DM_PATHS.read, { with: ann.handle, id: ids[1] })).json()).toEqual({ ok: true, last_read: ids[1] });
    expect((await call(ben.token, 'GET', DM_PATHS.unread)).json().dms).toEqual({ [ann.handle]: 1 });
    // 只往后挪；超过最后一条按最后一条记
    expect((await call(ben.token, 'POST', DM_PATHS.read, { with: ann.handle, id: ids[0] })).json()).toEqual({ ok: true, last_read: ids[1] });
    expect((await call(ben.token, 'POST', DM_PATHS.read, { with: ann.handle, id: 999_999 })).json()).toEqual({ ok: true, last_read: ids[2] });
    expect((await call(ben.token, 'GET', DM_PATHS.unread)).json().dms).toEqual({});
    // 不是好友的会话、格式不对、没登录
    const cat = await account('Cat');
    expect((await call(cat.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}`)).statusCode).toBe(404);
    expect((await call(ben.token, 'GET', `${DM_PATHS.list}?with=xyz`)).statusCode).toBe(400);
    expect((await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}&before=-1`)).statusCode).toBe(400);
    expect((await call(undefined, 'GET', DM_PATHS.unread)).statusCode).toBe(401);
  });

  it('一页 50 条，more 表示更早的还有', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    for (let i = 0; i < SOCIAL_DEFAULTS.page + 2; i++) await socialStore.send(ann.player, ben.player, `m${i}`, clock + i, null);
    const first = (await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}`)).json();
    expect(first.messages).toHaveLength(SOCIAL_DEFAULTS.page);
    expect(first.more).toBe(true);
    expect(first.messages.at(-1).text).toBe(`m${SOCIAL_DEFAULTS.page + 1}`);
    const second = (await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}&before=${first.messages[0].id}`)).json();
    expect(second).toMatchObject({ more: false, messages: [{ text: 'm0' }, { text: 'm1' }] });
    expect(port).toBeGreaterThan(0);
  });
});

describe('过滤、限流、禁言对私聊生效；举报附私聊原文', () => {
  it('没同意聊天条款（C-526）：回 TERMS_REQUIRED 和当前版本，消息不存不发，也不占限流；同意以后照常发', async () => {
    const port = await real();
    const ann = await account('Ann', false), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    for (let i = 0; i < 8; i++) expect(await dm(a, ben, `hello ${i}`)).toEqual({ t: 'dm_result', nonce: expect.any(String), ok: false, code: TERMS_REQUIRED, version: 1 });
    expect(socialStore.dms).toHaveLength(0);
    expect(after(b, 0, 'dm')).toEqual([]);
    expect((await call(ann.token, 'POST', CHAT_TERMS_PATH, { version: 1 })).statusCode).toBe(200);
    expect(await dm(a, ben, 'hello')).toMatchObject({ ok: true, text: 'hello' });
    expect(await until(() => after(b, 0, 'dm')[0])).toMatchObject({ from: ann.handle, text: 'hello' });
  });

  it('SEN-C-720：服务端没有年龄记录、或答的是“没过”：直接连社交连接发私聊回 AGE_GATE，消息不存不发，也不占限流；答“过”以后照常发', async () => {
    const port = await real();
    const ann = await account('Ann', true, null), ben = await account('Ben'), cat = await account('Cat', true, false);
    await befriend(ann, ben);
    await befriend(cat, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token), c = await social(port, cat.token);
    // 私聊最多攒 5 条（CHAT_DEFAULTS.direct）：被年龄拦下的 8 条不算，答“过”以后马上能连发 5 条
    for (let i = 0; i < 8; i++) expect(await dm(a, ben, `hello ${i}`)).toEqual({ t: 'dm_result', nonce: expect.any(String), ok: false, code: AGE_GATE });
    expect(await dm(c, ben, 'hi')).toEqual({ t: 'dm_result', nonce: expect.any(String), ok: false, code: AGE_GATE });
    expect(socialStore.dms).toHaveLength(0);
    await sleep(100);
    expect(after(b, 0, 'dm')).toEqual([]);
    // SEN-C-782：收件人也查（这里另有专门一条），发给没有记录的 Ann 不存不推
    expect(await dm(b, ann, 'to ann')).toEqual({ t: 'dm_result', nonce: expect.any(String), ok: false, code: AGE_GATE, recipient: true });
    expect(await call(ann.token, 'POST', AGE_PATH, { ok: true }).then(r => r.json())).toEqual({ ok: true, age_ok: true });
    expect(await dm(a, ben, 'hello')).toMatchObject({ ok: true, text: 'hello' });
    expect(await until(() => after(b, 0, 'dm')[0])).toMatchObject({ from: ann.handle, text: 'hello' });
    for (const w of ['two', 'three', 'four', 'five']) expect(await dm(a, ben, w)).toMatchObject({ ok: true, text: w });
    // 答过“没过”的改不成“过”：仍然发不了
    expect(await call(cat.token, 'POST', AGE_PATH, { ok: true }).then(r => r.json())).toEqual({ ok: true, age_ok: false });
    expect(await dm(c, ben, 'hi again')).toMatchObject({ ok: false, code: AGE_GATE });
    // 答“过”以后又改成“没过”：下一条就拦
    expect(await call(ann.token, 'POST', AGE_PATH, { ok: false }).then(r => r.json())).toEqual({ ok: true, age_ok: false });
    expect(await dm(a, ben, 'once more')).toMatchObject({ ok: false, code: AGE_GATE });
    expect(socialStore.dms.map(m => m.body)).toEqual(['hello', 'two', 'three', 'four', 'five']);
  });

  it('SEN-C-782：收件人没有年龄记录、或答的是“没过”：发给他回 AGE_GATE 和 recipient: true，不存不推，不占发件人的限流；他答“过”以后照常收，答成“没过”下一条就拦', async () => {
    const port = await real();
    const ann = await account('Ann', true, null), ben = await account('Ben'), cat = await account('Cat', true, false);
    await befriend(ann, ben);
    await befriend(cat, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token), c = await social(port, cat.token);
    const refused = { t: 'dm_result', nonce: expect.any(String), ok: false, code: AGE_GATE, recipient: true };
    // 私聊最多攒 5 条：发给没记录、没过的 8 条不算进 Ben 的限流
    for (let i = 0; i < 4; i++) expect(await dm(b, ann, `hi ann ${i}`)).toEqual(refused);
    for (let i = 0; i < 4; i++) expect(await dm(b, cat, `hi cat ${i}`)).toEqual(refused);
    expect(socialStore.dms).toHaveLength(0);
    await sleep(100);
    expect([after(a, 0, 'dm'), after(c, 0, 'dm')]).toEqual([[], []]);
    // 未读数也没有
    expect((await call(ann.token, 'GET', DM_PATHS.unread)).json()).toEqual({ ok: true, dms: {}, requests: 0 });
    // 同一个 nonce 重发：照样拦，不存
    expect(await dm(b, ann, 'retry', 'same-nonce')).toEqual(refused);
    expect(await dm(b, ann, 'retry', 'same-nonce')).toEqual(refused);
    // Ann 答“过”：照常收
    expect(await call(ann.token, 'POST', AGE_PATH, { ok: true }).then(r => r.json())).toEqual({ ok: true, age_ok: true });
    for (const w of ['one', 'two', 'three', 'four', 'five']) expect(await dm(b, ann, w)).toMatchObject({ ok: true, text: w });
    expect(await until(() => after(a, 0, 'dm')[4])).toMatchObject({ from: ben.handle, text: 'five' });
    clock += 60_000;
    // Ann 又答成“没过”：下一条就拦，前面收下的不动
    expect(await call(ann.token, 'POST', AGE_PATH, { ok: false }).then(r => r.json())).toEqual({ ok: true, age_ok: false });
    expect(await dm(b, ann, 'six')).toEqual(refused);
    // “没过”改不成“过”：Cat 仍收不到
    expect(await call(cat.token, 'POST', AGE_PATH, { ok: true }).then(r => r.json())).toEqual({ ok: true, age_ok: false });
    expect(await dm(b, cat, 'still')).toEqual(refused);
    await sleep(100);
    expect(after(a, 0, 'dm').map(m => m.text)).toEqual(['one', 'two', 'three', 'four', 'five']);
    expect(after(c, 0, 'dm')).toEqual([]);
    expect(socialStore.dms.map(m => m.body)).toEqual(['one', 'two', 'three', 'four', 'five']);
  });

  it('SEN-C-785：没有年龄记录或没过的账号读不到存着的旧私聊：历史回 403 AGE_GATE，好友面板不带最近一条；过龄的照常；答“过”以后能读，答成“没过”马上读不到', async () => {
    const port = await real();
    const ann = await account('Ann', true, null), ben = await account('Ben'), cat = await account('Cat', true, false);
    await befriend(ann, ben);
    await befriend(cat, ben);
    // C-782 之前存进库的旧私聊（那时不查收件人）：直接写进存储
    clock += 1000;
    const toAnn = { row: await stored(ben, ann, 'old to ann') }, toCat = { row: await stored(ben, cat, 'old to cat') };
    const a = await social(port, ann.token), b = await social(port, ben.token), c = await social(port, cat.token);
    const history = (who: Who, peer: Who, q = '') => call(who.token, 'GET', `${DM_PATHS.list}?with=${peer.handle}${q}`);
    const friends = async (who: Who) => (await call(who.token, 'GET', FRIEND_PATHS.list)).json().friends as Record<string, unknown>[];
    for (const [who, peer] of [[ann, ben], [cat, ben]] as const) {
      for (const q of ['', '&before=999999']) {
        const r = await history(who, peer, q);
        expect([r.statusCode, r.json()]).toEqual([403, { ok: false, code: AGE_GATE }]);
      }
      // 好友面板照常（在线、未读数），只是不带原文
      const row = (await friends(who))[0];
      expect(row).toMatchObject({ handle: peer.handle, online: true, unread: 1 });
      expect(row).not.toHaveProperty('last');
    }
    // 看的不是好友也一样（在找好友之前查，不说有没有这个人）
    const r = await history(ann, cat);
    expect([r.statusCode, r.json()]).toEqual([403, { ok: false, code: AGE_GATE }]);
    // 过龄的 Ben 照常读两个会话，面板带最近一条
    expect((await history(ben, ann)).json().messages).toEqual([{ id: toAnn.row.id, mine: true, text: 'old to ann', at: clock }]);
    expect((await history(ben, cat)).json().messages).toEqual([{ id: toCat.row.id, mine: true, text: 'old to cat', at: clock }]);
    expect(await friends(ben)).toEqual(expect.arrayContaining([
      expect.objectContaining({ handle: ann.handle, last: { id: toAnn.row.id, mine: true, text: 'old to ann', at: clock } }),
      expect.objectContaining({ handle: cat.handle, last: { id: toCat.row.id, mine: true, text: 'old to cat', at: clock } })]));
    // 社交连接上也没推过旧消息
    await sleep(100);
    expect([after(a, 0, 'dm'), after(c, 0, 'dm')]).toEqual([[], []]);
    // Ann 答“过”：能读，面板带最近一条
    expect(await call(ann.token, 'POST', AGE_PATH, { ok: true }).then(r => r.json())).toEqual({ ok: true, age_ok: true });
    expect((await history(ann, ben)).json()).toEqual({ ok: true, more: false, last_read: 0,
      messages: [{ id: toAnn.row.id, mine: false, text: 'old to ann', at: clock }] });
    expect((await friends(ann))[0]).toMatchObject({ last: { id: toAnn.row.id, mine: false, text: 'old to ann', at: clock } });
    // 又答成“没过”：下一次读就拦
    expect(await call(ann.token, 'POST', AGE_PATH, { ok: false }).then(r => r.json())).toEqual({ ok: true, age_ok: false });
    expect((await history(ann, ben)).statusCode).toBe(403);
    expect((await friends(ann))[0]).not.toHaveProperty('last');
    // “没过”改不成“过”：Cat 仍读不到
    expect(await call(cat.token, 'POST', AGE_PATH, { ok: true }).then(r => r.json())).toEqual({ ok: true, age_ok: false });
    expect((await history(cat, ben)).json()).toEqual({ ok: false, code: AGE_GATE });
    expect(b.closed).toBeUndefined();
  });

  it('SEN-C-785：PARCEL_CHAT_AGE_GATE=0 时读历史不查年龄：没有记录、没过的照常读，面板带最近一条', async () => {
    await real({ chatAgeGate: false });
    const ann = await account('Ann', true, null), ben = await account('Ben'), cat = await account('Cat', true, false);
    await befriend(ann, ben);
    await befriend(cat, ben);
    const toAnn = { row: await stored(ben, ann, 'to ann') }, toCat = { row: await stored(cat, ben, 'from cat') };
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).json().messages)
      .toEqual([{ id: toAnn.row.id, mine: false, text: 'to ann', at: clock }]);
    expect((await call(cat.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).json().messages)
      .toEqual([{ id: toCat.row.id, mine: true, text: 'from cat', at: clock }]);
    expect((await call(ann.token, 'GET', FRIEND_PATHS.list)).json().friends[0])
      .toMatchObject({ handle: ben.handle, last: { id: toAnn.row.id, mine: false, text: 'to ann', at: clock } });
  });

  it('SEN-C-785：读历史时查年龄出错：不给原文（历史回 500，好友面板不带最近一条，在线和未读数照常）', async () => {
    const ages = new MemoryAgeStore(), get = ages.get.bind(ages);
    let failing = false;
    ages.get = async player => { if (failing) throw new Error('db down'); return get(player); };
    await real({ ages });
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await stored(ben, ann, 'hello');
    failing = true;
    const r = await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`);
    expect(r.statusCode).toBe(500);
    expect(r.body).not.toContain('hello');
    const row = (await call(ann.token, 'GET', FRIEND_PATHS.list)).json().friends[0];
    expect(row).toMatchObject({ handle: ben.handle, online: false, unread: 1 });
    expect(row).not.toHaveProperty('last');
    failing = false;
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).json().messages).toEqual([expect.objectContaining({ text: 'hello' })]);
  });

  it('SEN-C-720：年龄比条款先查；PARCEL_CHAT_AGE_GATE=0 时不查年龄，条款照查', async () => {
    let port = await real();
    let ann = await account('Ann', false, null), ben = await account('Ben');
    await befriend(ann, ben);
    let a = await social(port, ann.token);
    expect(await dm(a, ben, 'hi')).toMatchObject({ ok: false, code: AGE_GATE });
    for (const ws of sockets.splice(0)) ws.terminate();
    await app?.close();
    port = await real({ chatAgeGate: false });
    ann = await account('Ann', false, null); ben = await account('Ben', true, null);
    await befriend(ann, ben);
    a = await social(port, ann.token);
    const b = await social(port, ben.token);
    expect(await dm(a, ben, 'hi')).toMatchObject({ ok: false, code: TERMS_REQUIRED, version: 1 });
    // SEN-C-782：开关关着时收件人也不查：没有记录的 Ann 照常收
    expect(await dm(b, ann, 'hi')).toMatchObject({ ok: true });
    expect(await until(() => after(a, 0, 'dm')[0])).toMatchObject({ from: ben.handle, text: 'hi' });
  });

  it('词表和联系方式整句不发；超过限流回 TOO_FAST；30 秒内重复不发；被禁言回 MUTED 和解除时间', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    expect(await dm(a, ben, 'you piece of shit')).toMatchObject({ ok: false, code: 'FILTERED' });
    expect(await dm(a, ben, 'add me on discord')).toMatchObject({ ok: false, code: 'FILTERED' });
    expect(await dm(a, ben, 'visit example.com')).toMatchObject({ ok: false, code: 'FILTERED' });
    expect(await dm(a, ben, '')).toMatchObject({ ok: false, code: 'EMPTY' });
    expect(await dm(a, ben, 'x'.repeat(201))).toMatchObject({ ok: false, code: 'TOO_LONG' });
    expect(socialStore.dms).toHaveLength(0);

    clock += 60_000;   // 拦下的过滤也占了限流额度：先攒满
    expect(await dm(a, ben, 'same thing')).toMatchObject({ ok: true });
    expect(await dm(a, ben, 'same thing')).toMatchObject({ ok: false, code: 'TOO_FAST', retry_after: 30 });
    for (let i = 0; i < 4; i++) expect(await dm(a, ben, `quick ${i}`)).toMatchObject({ ok: true });
    expect(await dm(a, ben, 'one too many')).toMatchObject({ ok: false, code: 'TOO_FAST', retry_after: 1 });
    expect(socialStore.dms).toHaveLength(5);
    expect(after(b, 0, 'dm')).toHaveLength(5);

    clock += 60_000;
    await mutes.mute({ player_id: ann.player, muted_until: clock + DAY, reason: 'test', created_at: clock, created_by: 'ops' });
    expect(await dm(a, ben, 'still here')).toEqual({ t: 'dm_result', nonce: expect.any(String), ok: false, code: 'MUTED', until: clock + DAY });
    // 禁言不影响对方给她发
    expect(await dm(b, ann, 'are you ok?')).toMatchObject({ ok: true });
    await mutes.unmute(ann.player, clock);
    expect(await dm(a, ben, 'back again')).toMatchObject({ ok: true });
  });

  it('SEN-C-581：中途被禁言、提前解除（运维命令直接写库），社交连接和开着频道的房间连接都收到 chat_mute；没变不再推，别人收不到', async () => {
    const port = await real({ watchMs: 50 });
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    // SEN-C-590：见面消息带自己的禁言（没禁言为 0）
    expect(after(a, 0, 'chat_mute')).toEqual([{ t: 'chat_mute', until: 0 }]);
    const room = await joinRoom(port, ann, PIER, { chat: 1 });
    const plain = await joinRoom(port, ben);   // 没写 chat 的房间连接：不推
    const [fa, fb, fr] = [a.json.length, b.json.length, room.json.length];
    const end = clock + DAY;
    await mutes.mute({ player_id: ann.player, muted_until: end, reason: 'ops', created_at: clock, created_by: 'sj' });
    expect(await until(() => after(a, fa, 'chat_mute')[0])).toEqual({ t: 'chat_mute', until: end });
    expect(await until(() => after(room, fr, 'chat_mute')[0])).toEqual({ t: 'chat_mute', until: end });
    await mutes.unmute(ann.player, clock);
    expect(await until(() => after(a, fa, 'chat_mute')[1])).toEqual({ t: 'chat_mute', until: 0 });
    expect(await until(() => after(room, fr, 'chat_mute')[1])).toEqual({ t: 'chat_mute', until: 0 });
    await sleep(250);
    expect(after(a, fa, 'chat_mute')).toHaveLength(2);
    expect(after(room, fr, 'chat_mute')).toHaveLength(2);
    expect(after(b, fb, 'chat_mute')).toEqual([]);
    expect(after(plain, 0, 'chat_mute')).toEqual([]);
  });

  it('SEN-C-590（V-2126）：禁言后同一个查询周期里又解除，玩家只从私聊的 MUTED 得知，解除也推到社交连接和房间连接', async () => {
    const port = await real({ watchMs: 50 });
    // 禁言到解除之间定时查不跑（同一个查询周期里禁言又解除）
    const read = mutes.activeFor.bind(mutes);
    let paused = false;
    mutes.activeFor = async (players, now) => { if (paused) throw new Error('paused'); return read(players, now); };
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token);
    const room = await joinRoom(port, ann, PIER, { chat: 1 });
    const [fa, fr] = [a.json.length, room.json.length];
    const end = clock + DAY;
    paused = true;
    await mutes.mute({ player_id: ann.player, muted_until: end, reason: 'ops', created_at: clock, created_by: 'sj' });
    expect(await dm(a, ben, 'hi')).toMatchObject({ ok: false, code: 'MUTED', until: end });
    await mutes.unmute(ann.player, clock);
    paused = false;
    expect(await until(() => after(a, fa, 'chat_mute')[0])).toEqual({ t: 'chat_mute', until: 0 });
    expect(await until(() => after(room, fr, 'chat_mute')[0])).toEqual({ t: 'chat_mute', until: 0 });
    await sleep(250);
    expect(after(a, fa, 'chat_mute')).toHaveLength(1);
    expect(after(room, fr, 'chat_mute')).toHaveLength(1);
  });

  it('SEN-C-590（V-2087）：被禁言着断开，断开期间提前解除，重连后社交连接的见面消息和房间的 joined 都说没禁言', async () => {
    const port = await real({ watchMs: 50 });
    const ann = await account('Ann');
    const end = clock + DAY;
    await mutes.mute({ player_id: ann.player, muted_until: end, reason: 'ops', created_at: clock, created_by: 'sj' });
    const a = await social(port, ann.token);
    expect(after(a, 0, 'chat_mute')).toEqual([{ t: 'chat_mute', until: end }]);
    const room = await joinRoom(port, ann, PIER, { chat: 1 });
    expect(after(room, 0, 'joined')[0]).toMatchObject({ chat: true, muted_until: end });
    a.ws.close(); room.ws.close();
    await until(() => (a.closed && room.closed) || undefined);
    await mutes.unmute(ann.player, clock);
    const a2 = await social(port, ann.token);
    expect(after(a2, 0, 'chat_mute')).toEqual([{ t: 'chat_mute', until: 0 }]);
    const room2 = await joinRoom(port, ann, PIER, { chat: 1 });
    expect(after(room2, 0, 'joined')[0]).toMatchObject({ chat: true, muted_until: 0 });
    // 两处都告诉过了：定时查不重复推
    await sleep(250);
    expect(after(a2, 0, 'chat_mute')).toHaveLength(1);
    expect(after(room2, 0, 'chat_mute')).toEqual([]);
  });

  it('私聊举报：原文从服务端存的会话里取，两个人的话、最多 5 条；能指定消息编号，别的会话的编号不认；只能举报好友', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben); await befriend(ann, cat);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    const ids: number[] = [];
    for (let i = 0; i < 4; i++) {
      clock += 2000; ids.push((await dm(a, ben, `ann says ${i}`)).id);
      clock += 2000; ids.push((await dm(b, ann, `ben says ${i}`)).id);
    }
    const other = (await socialStore.send(ann.player, cat.player, 'to cat', clock, null)) as { row: { id: number } };

    const r = await call(ben.token, 'POST', DM_PATHS.report, { with: ann.handle, reason: 'offensive_message', text: 'forged words' });
    expect(r.json()).toEqual({ ok: true, already: false });
    const row = safetyStore.reports.at(-1)!;
    expect(row).toMatchObject({ reporter_id: ben.player, target_id: ann.player, reason: 'offensive_message', place: 'dm', layer: 0 });
    expect(row.context).toEqual([
      { from: 'reporter', text: 'ben says 1', at: expect.any(Number) }, { from: 'target', text: 'ann says 2', at: expect.any(Number) },
      { from: 'reporter', text: 'ben says 2', at: expect.any(Number) }, { from: 'target', text: 'ann says 3', at: expect.any(Number) },
      { from: 'reporter', text: 'ben says 3', at: expect.any(Number) }]);

    // 指定编号：只认这个会话里的；别的会话（Ann 和 Cat）的编号不认
    clock += DAY;
    expect((await call(ben.token, 'POST', DM_PATHS.report, { with: ann.handle, reason: 'harassment', messages: [ids[0], other.row.id] })).json())
      .toEqual({ ok: true, already: false });
    expect(safetyStore.reports.at(-1)!.context).toEqual([{ from: 'target', text: 'ann says 0', at: expect.any(Number) }]);
    // 只有别的会话的编号：当没传，取最新的
    clock += DAY;
    await call(ben.token, 'POST', DM_PATHS.report, { with: ann.handle, reason: 'harassment', messages: [other.row.id] });
    expect(safetyStore.reports.at(-1)!.context).toHaveLength(5);
    // 不附原文的理由；不是好友；格式不对
    clock += DAY;
    await call(ben.token, 'POST', DM_PATHS.report, { with: ann.handle, reason: 'cheating' });
    expect(safetyStore.reports.at(-1)!).toMatchObject({ reason: 'cheating', context: null });
    expect((await call(ben.token, 'POST', DM_PATHS.report, { with: cat.handle, reason: 'other' })).statusCode).toBe(404);
    expect((await call(ben.token, 'POST', DM_PATHS.report, { with: ann.handle, reason: 'rude' })).statusCode).toBe(400);
  });

  it('多人在私聊里举报同一个人，照旧自动禁言（C-521）', async () => {
    const port = await real();
    const ann = await account('Ann');
    const others = [await account('Ben'), await account('Cat'), await account('Dan')];
    const a = await social(port, ann.token);
    for (const o of others) { await befriend(ann, o); }
    a.ws.close();
    const a2 = await social(port, ann.token);
    for (const o of others) {
      expect(await dm(a2, o, `hey ${o.handle.slice(0, 4)}`)).toMatchObject({ ok: true });
      expect((await call(o.token, 'POST', DM_PATHS.report, { with: ann.handle, reason: 'harassment' })).json()).toMatchObject({ ok: true });
    }
    expect(await dm(a2, others[0]!, 'one more')).toMatchObject({ ok: false, code: 'MUTED' });
  });
});

describe('删好友、屏蔽：会话对两人隐藏，不能再发', () => {
  it('删好友后历史和未读都没了、发不了；再加回来也看不到以前的', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token);
    expect(await dm(a, ben, 'before')).toMatchObject({ ok: true });
    expect((await call(ben.token, 'POST', FRIEND_PATHS.remove, { handle: ann.handle })).statusCode).toBe(200);
    expect(await dm(a, ben, 'after')).toMatchObject({ ok: false, code: 'NOT_FRIEND' });
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).statusCode).toBe(404);
    await befriend(ann, ben);
    a.ws.close();
    const a2 = await social(port, ann.token);
    expect(a2.json.find(m => m.t === 'unread')).toEqual({ t: 'unread', dms: {}, requests: 0 });
    expect((await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}`)).json().messages).toEqual([]);
    expect((await call(ben.token, 'GET', DM_PATHS.unread)).json().dms).toEqual({});
    expect((await call(ben.token, 'GET', FRIEND_PATHS.list)).json().friends[0]).not.toHaveProperty('last');   // 以前的不再是最近一条
    expect(await dm(a2, ben, 'again')).toMatchObject({ ok: true });
    expect((await call(ben.token, 'GET', FRIEND_PATHS.list)).json().friends[0].last).toMatchObject({ mine: false, text: 'again' });
    expect((await call(ben.token, 'GET', `${DM_PATHS.list}?with=${ann.handle}`)).json().messages.map((m: { text: string }) => m.text)).toEqual(['again']);
    // 行留到保留期到了再删（供运维查后来的举报）
    expect(socialStore.dms.map(d => d.body)).toEqual(['before', 'again']);
  });

  it('在房间里屏蔽：不再是好友，连着的收到 removed，会话隐藏，发不了', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    expect(await dm(a, ben, 'hi')).toMatchObject({ ok: true });
    const ra = await joinRoom(port, ann);
    await joinRoom(port, ben);
    const benPeer = await until(() => {
      for (const m of ra.json) if (m.t === 'peer' && m.member.name === 'Ben') return m.member.id as number;
      return undefined;
    });
    const fromB = b.json.length;
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: benPeer })).statusCode).toBe(200);
    expect(await until(() => after(b, fromB, 'friend')[0])).toEqual({ t: 'friend', handle: ann.handle, state: 'removed' });
    expect(await dm(b, ann, 'why?')).toMatchObject({ ok: false, code: 'NOT_FRIEND' });
    expect((await call(ben.token, 'GET', DM_PATHS.unread)).json()).toEqual({ ok: true, dms: {}, requests: 0 });
  });

  it('私聊里按句柄屏蔽好友（SEN-C-525）：不要求同房；不再是好友，会话隐藏，发不了；进屏蔽名单，房间里互相看不见；只认好友', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await befriend(ann, ben);
    const a = await social(port, ann.token), b = await social(port, ben.token);
    expect(await dm(b, ann, 'hi')).toMatchObject({ ok: true });
    expect((await call(undefined, 'POST', DM_PATHS.block, { with: ben.handle })).statusCode).toBe(401);
    expect((await call(ann.token, 'POST', DM_PATHS.block, { with: 'nope' })).statusCode).toBe(400);
    const notFriend = await call(ann.token, 'POST', DM_PATHS.block, { with: cat.handle });
    expect([notFriend.statusCode, notFriend.json()]).toEqual([404, { ok: false, code: 'NOT_FOUND' }]);
    const fromB = b.json.length;
    const res = await call(ann.token, 'POST', DM_PATHS.block, { with: ben.handle });
    expect([res.statusCode, res.json()]).toEqual([200, { ok: true }]);
    expect(await until(() => after(b, fromB, 'friend')[0])).toEqual({ t: 'friend', handle: ann.handle, state: 'removed' });
    expect(await dm(b, ann, 'why?')).toMatchObject({ ok: false, code: 'NOT_FRIEND' });
    expect(await dm(a, ben, 'bye')).toMatchObject({ ok: false, code: 'NOT_FRIEND' });
    expect((await call(ann.token, 'GET', DM_PATHS.unread)).json()).toEqual({ ok: true, dms: {}, requests: 0 });
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).statusCode).toBe(404);
    expect((await call(ann.token, 'GET', SAFETY_PATHS.blocks)).json().blocked).toEqual([{ handle: ben.handle, name: 'Ben' }]);
    // 不再是好友：再按句柄屏蔽回 NOT_FOUND；房间里互相看不见
    expect((await call(ann.token, 'POST', DM_PATHS.block, { with: ben.handle })).statusCode).toBe(404);
    const ra = await joinRoom(port, ann);
    const rb = await joinRoom(port, ben);
    await sleep(100);
    const names = (c: Client) => c.json.flatMap(m => m.t === 'roster' ? m.members.map((x: { name?: string }) => x.name) : m.t === 'peer' ? [m.member.name] : []);
    expect(names(ra)).not.toContain('Ben');
    expect(names(rb)).not.toContain('Ann');
  });
});

describe('连接：身份、换连接、登出、删号', () => {
  it('游客和没登录回 401；新连接顶掉旧的（4001）；登出立刻断开（4003）；删号断开并删掉两人之间的消息', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    await expect(open(port, SOCIAL_PATH, 'nope')).rejects.toThrow('HTTP 401');
    const first = await social(port, ann.token);
    const second = await social(port, ann.token);
    await until(() => first.closed);
    expect(first.closed).toEqual({ code: 4001, reason: 'SESSION_REPLACED' });
    // 换连接不算下线：好友没收到下线
    const b = await social(port, ben.token);
    expect(b.json.find(m => m.t === 'friends')?.friends).toEqual([{ handle: ann.handle, online: true }]);

    expect(await dm(second, ben, 'bye')).toMatchObject({ ok: true });
    const off = b.json.length;
    expect((await call(ann.token, 'DELETE', '/v1/auth/token')).statusCode).toBeLessThan(300);
    await until(() => second.closed);
    expect(second.closed).toEqual({ code: 4003, reason: 'UNAUTHENTICATED' });
    expect(await until(() => after(b, off, 'presence')[0])).toMatchObject({ handle: ann.handle, online: false });

    const login = await app!.inject({ method: 'POST', url: '/v1/auth/email/login', payload: { email: 'ann@example.com', password: 'correct horse' } });
    const third = await social(port, login.json().token);
    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    await until(() => third.closed);
    expect(third.closed?.code).toBe(4003);
    expect(socialStore.dms).toEqual([]);
    expect(socialStore.seenAt.has(ann.player)).toBe(false);
    expect((await call(ben.token, 'GET', DM_PATHS.unread)).json()).toEqual({ ok: true, dms: {}, requests: 0 });
  });

  // SEN-C-613: one device per account — a sign-in elsewhere ends this device's chat connection and its token.
  it('同账号在另一台设备登录：旧设备的社交连接立刻断开（4003），旧 token 再连回 401；新设备照常连', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await befriend(ann, ben);
    const a = await social(port, ann.token);
    const login = await app!.inject({ method: 'POST', url: '/v1/auth/email/login', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(login.statusCode).toBe(200);
    await until(() => a.closed);
    expect(a.closed).toEqual({ code: 4003, reason: 'UNAUTHENTICATED' });
    await expect(open(port, SOCIAL_PATH, ann.token)).rejects.toThrow('HTTP 401');
    expect((await call(ann.token, 'GET', DM_PATHS.unread)).statusCode).toBe(401);
    const b = await social(port, login.json().token);
    expect(await dm(b, ben, 'hi from the new phone')).toMatchObject({ ok: true });
  });

  it('连接数到上限回 503', async () => {
    clock = Date.now();
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
    app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
      parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false }, parcelOnline: config,
      parcelFriendsOn: true, parcelSocialOptions: { maxConnections: 1 } });
    const port = await listen(app);
    const ann = await account('Ann'), ben = await account('Ben');
    await social(port, ann.token);
    await expect(open(port, SOCIAL_PATH, ben.token)).rejects.toThrow('HTTP 503');
  });

  it('好友开关（SEN-C-551）关着：社交连接和私聊接口都是 404，不碰私聊存储；码头照常进', async () => {
    clock = Date.now();
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
    const calls: string[] = [];
    const inner = new MemorySocialStore(async () => true);
    const watched = new Proxy(inner, { get: (t, k, r) => {
      const v = Reflect.get(t, k, r);
      return typeof v === 'function' ? (...args: unknown[]) => { calls.push(String(k)); return v.apply(t, args); } : v;
    } });
    app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
      parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false }, parcelOnline: config,
      parcelSocial: watched });
    const port = await listen(app);
    const ann = await account('Ann'), ben = await account('Ben');
    await expect(open(port, SOCIAL_PATH, ann.token)).rejects.toThrow('HTTP 404');
    expect((await call(ann.token, 'GET', `${DM_PATHS.list}?with=${ben.handle}`)).statusCode).toBe(404);
    expect((await call(ann.token, 'POST', DM_PATHS.read, { with: ben.handle, id: 1 })).statusCode).toBe(404);
    expect((await call(ann.token, 'GET', DM_PATHS.unread)).statusCode).toBe(404);
    expect((await call(ann.token, 'POST', DM_PATHS.report, { with: ben.handle, reason: 'harassment' })).statusCode).toBe(404);
    expect((await call(ann.token, 'POST', DM_PATHS.block, { with: ben.handle })).statusCode).toBe(404);
    const room = await joinRoom(port, ann);
    expect(room.json.some(m => m.t === 'roster')).toBe(true);
    room.ws.close();
    await until(() => room.closed);
    expect(calls).toEqual([]);
  });
});

describe('保留期和配置', () => {
  it('超过保留期的私聊由定时清理删掉，没到期的留着', async () => {
    const store = new MemorySocialStore(async () => true);
    await store.send('a', 'b', 'old', 0, null);
    await store.send('a', 'b', 'edge', 30 * DAY, null);
    await store.send('b', 'a', 'new', 40 * DAY, null);
    const lines: string[] = [];
    const stop = scheduleDmPurge(store, 30, () => 60 * DAY, line => lines.push(line), 60_000);
    await until(() => lines.length > 0 || undefined);
    stop();
    expect(store.dms.map(d => d.body)).toEqual(['edge', 'new']);
    expect(lines).toEqual(['parcel dm purge: 1 message(s) older than 30 days deleted']);
  });

  it('PARCEL_DM_RETENTION_DAYS 默认 30（SEN-Q-835 D2），PARCEL_SOCIAL_MAX_CONNECTIONS 默认 2000；不对的值拒绝启动', () => {
    expect(socialFromEnv({})).toEqual({ retentionDays: 30, maxConnections: 2000 });
    expect(socialFromEnv({ PARCEL_DM_RETENTION_DAYS: '90', PARCEL_SOCIAL_MAX_CONNECTIONS: '500' })).toEqual({ retentionDays: 90, maxConnections: 500 });
    for (const bad of [{ PARCEL_DM_RETENTION_DAYS: '0' }, { PARCEL_DM_RETENTION_DAYS: 'x' }, { PARCEL_DM_RETENTION_DAYS: '3651' },
      { PARCEL_SOCIAL_MAX_CONNECTIONS: '0' }, { PARCEL_SOCIAL_MAX_CONNECTIONS: '-1' }])
      expect(typeof socialFromEnv(bad)).toBe('string');
  });
});

/** 存储的约定：内存实现和 PostgreSQL 实现一样。befriend / unfriend 改好友关系。 */
function storeContract(name: string, setup: () => Promise<{ store: SocialStore; people: (n: number) => Promise<string[]>;
  befriend: (a: string, b: string) => Promise<void>; unfriend: (a: string, b: string) => Promise<void>;
  forget: (p: string) => Promise<void> }>) {
  describe(name, () => {
    let s: SocialStore; let people: (n: number) => Promise<string[]>;
    let befriend: (a: string, b: string) => Promise<void>; let unfriend: (a: string, b: string) => Promise<void>; let forget: (p: string) => Promise<void>;
    beforeEach(async () => { ({ store: s, people, befriend, unfriend, forget } = await setup()); });

    it('只在好友之间写；nonce 去重；分页；读到哪一条；未读；隐藏；举报原文', async () => {
      const [a, b, c] = await people(3);
      expect(await s.send(a!, b!, 'no', 1, null)).toEqual({ kind: 'not_friends' });
      await befriend(a!, b!);
      const m1 = await s.send(a!, b!, 'one', 10, 'x');
      expect(m1).toEqual({ kind: 'sent', row: { id: expect.any(Number), from_id: a, to_id: b, body: 'one', created_at: 10, nonce: 'x' } });
      if (m1.kind === 'not_friends') throw new Error();
      expect(await s.send(a!, b!, 'one again', 11, 'x')).toEqual({ kind: 'dup', row: m1.row });
      expect(await s.byNonce(a!, 'x')).toEqual(m1.row);
      expect(await s.byNonce(b!, 'x')).toBeNull();
      const m2 = await s.send(b!, a!, 'two', 12, 'x');   // 别人的同名 nonce 不算重复
      const m3 = await s.send(a!, b!, 'three', 13, null);
      if (m2.kind === 'not_friends' || m3.kind === 'not_friends') throw new Error();
      expect((await s.page(b!, a!, null, 10)).map(r => r.body)).toEqual(['three', 'two', 'one']);
      expect((await s.page(b!, a!, m3.row.id, 1)).map(r => r.body)).toEqual(['two']);
      expect(await s.unread(b!, [a!, c!])).toEqual(new Map([[a, 2]]));
      expect(await s.unread(a!, [b!])).toEqual(new Map([[b, 1]]));
      // 最近一条：任一方向，没聊过的不在结果里（SEN-C-582）
      expect(await s.latest(b!, [a!, c!])).toEqual(new Map([[a, m3.row]]));
      expect(await s.latest(a!, [b!])).toEqual(new Map([[b, m3.row]]));
      expect(await s.latest(a!, [])).toEqual(new Map());
      expect(await s.read(b!, a!, m1.row.id)).toBe(m1.row.id);
      expect(await s.read(b!, a!, 1)).toBe(m1.row.id);
      expect(await s.lastRead(b!, a!)).toBe(m1.row.id);
      expect(await s.unread(b!, [a!])).toEqual(new Map([[a, 1]]));
      expect(await s.read(b!, a!, m3.row.id + 1000)).toBe(m3.row.id);   // 不超过对方发来的最后一条
      expect(await s.unread(b!, [a!])).toEqual(new Map());
      expect(await s.lastRead(c!, a!)).toBe(0);

      expect((await s.context(b!, a!, [], 2)).map(r => r.body)).toEqual(['two', 'three']);
      expect((await s.context(b!, a!, [m1.row.id, 999_999], 5)).map(r => r.body)).toEqual(['one']);

      await unfriend(a!, b!);
      await s.hide(a!, b!);
      expect(await s.send(a!, b!, 'blocked', 20, null)).toEqual({ kind: 'not_friends' });
      expect(await s.page(a!, b!, null, 10)).toEqual([]);
      expect(await s.page(b!, a!, null, 10)).toEqual([]);
      expect(await s.unread(a!, [b!])).toEqual(new Map());
      expect(await s.context(b!, a!, [], 5)).toEqual([]);
      expect(await s.latest(a!, [b!])).toEqual(new Map());
      expect(await s.latest(b!, [a!])).toEqual(new Map());
      await befriend(a!, b!);
      const m4 = await s.send(b!, a!, 'later', 21, null);
      if (m4.kind === 'not_friends') throw new Error();
      expect((await s.page(a!, b!, null, 10)).map(r => r.body)).toEqual(['later']);
      expect(await s.latest(a!, [b!])).toEqual(new Map([[b, m4.row]]));
      expect(await s.unread(a!, [b!])).toEqual(new Map([[b, 1]]));
      await s.hide(a!, c!);   // 没有消息：什么都不变
      expect(await s.lastRead(a!, c!)).toBe(0);
    });

    it('到期清理、最后在线、删号', async () => {
      const [a, b, c] = await people(3);
      await befriend(a!, b!); await befriend(b!, c!);
      await s.send(a!, b!, 'old', 5, null);
      await s.send(b!, c!, 'kept', 50, null);
      expect(await s.purge(10)).toBe(1);
      expect((await s.page(b!, a!, null, 10))).toEqual([]);
      await s.seen(a!, 100); await s.seen(a!, 90); await s.seen(b!, 70);
      expect(await s.lastSeen([a!, b!, c!])).toEqual(new Map([[a, 100], [b, 70]]));
      await s.send(b!, c!, 'more', 60, null);
      await forget(c!);
      expect(await s.page(b!, c!, null, 10)).toEqual([]);
      expect(await s.lastSeen([c!])).toEqual(new Map());
    });
  });
}

storeContract('存储约定：MemorySocialStore', async () => {
  const friends = new MemoryFriendStore();
  const store = new MemorySocialStore(async (a, b) => (await friends.friendIds(a)).includes(b));
  let n = 0;
  return { store, people: async k => Array.from({ length: k }, () => `p${++n}`),
    befriend: async (a, b) => { await friends.request(a, b, 0, DEFAULT_FRIEND_LIMITS); await friends.accept(b, a, 0, DEFAULT_FRIEND_LIMITS); },
    unfriend: async (a, b) => { await friends.remove(a, b); }, forget: p => store.forgetPlayer(p) };
});

const DSN = process.env.TEST_DATABASE_URL;
let pool: pg.Pool;
async function pgPeople(k: number) {
  const ids: string[] = [];
  for (let i = 0; i < k; i++) {
    const user = randomUUID(), player = randomUUID();
    await pool.query('INSERT INTO users (id, email, created_at, last_seen_at, display_name) VALUES ($1, $2, 0, 0, $3)', [user, `${player}@example.com`, 'P' + i]);
    await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at, user_id) VALUES ($1, $2, 0, 0, $3)', [player, 'acct:' + player, user]);
    ids.push(player);
  }
  return ids;
}
const deleteAccount = (player: string) => pool.query('DELETE FROM users WHERE id = (SELECT user_id FROM players WHERE id = $1)', [player]);

describe.skipIf(!DSN)('PostgreSQL', () => {
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 8 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  storeContract('存储约定：PgSocialStore', async () => {
    await truncateAll(pool);
    const friends: FriendStore = new PgFriendStore(pool);
    return { store: new PgSocialStore(pool), people: pgPeople,
      befriend: async (a, b) => { await friends.request(a, b, 0, DEFAULT_FRIEND_LIMITS); await friends.accept(b, a, 0, DEFAULT_FRIEND_LIMITS); },
      unfriend: async (a, b) => { await friends.remove(a, b); }, forget: async p => { await deleteAccount(p); } };
  });

  it('写消息和删好友同时发生时：删好友之后隐藏得到每一条（同一把好友锁）；表约束；删号级联', async () => {
    await truncateAll(pool);
    const friends = new PgFriendStore(pool), store = new PgSocialStore(pool);
    for (let round = 0; round < 5; round++) {
      const [x, y] = await pgPeople(2);
      await friends.request(x!, y!, 0, DEFAULT_FRIEND_LIMITS); await friends.accept(y!, x!, 0, DEFAULT_FRIEND_LIMITS);
      await Promise.all([store.send(x!, y!, 'race', 1, null), friends.remove(y!, x!).then(() => store.hide(x!, y!))]);
      expect(await store.page(y!, x!, null, 10)).toEqual([]);
      expect(await store.unread(y!, [x!])).toEqual(new Map());
    }
    const [a, b] = await pgPeople(2);
    await expect(pool.query("INSERT INTO parcel_dms (from_id, to_id, body, created_at) VALUES ($1, $1, 'x', 0)", [a])).rejects.toThrow();
    await expect(pool.query("INSERT INTO parcel_dms (from_id, to_id, body, created_at) VALUES ($1, $2, '', 0)", [a, b])).rejects.toThrow();
    await expect(pool.query('INSERT INTO parcel_dms (from_id, to_id, body, created_at) VALUES ($1, $2, $3, 0)', [a, b, 'x'.repeat(201)])).rejects.toThrow();
    await friends.request(a!, b!, 0, DEFAULT_FRIEND_LIMITS); await friends.accept(b!, a!, 0, DEFAULT_FRIEND_LIMITS);
    await store.send(a!, b!, 'hi', 1, 'n'); await store.read(b!, a!, 1_000_000); await store.seen(a!, 5);
    // 前面几轮里先写进去的 'race' 消息属于别的玩家，按设计只隐藏、留到保留期，所以只数和 a 有关的行（V-1889）。
    const others = (await pool.query("SELECT count(*)::int AS n FROM parcel_dms WHERE body = 'race'")).rows[0].n;
    const aRows = async () => ({
      parcel_dms: (await pool.query('SELECT count(*)::int AS n FROM parcel_dms WHERE from_id = $1 OR to_id = $1', [a])).rows[0].n,
      parcel_dm_reads: (await pool.query('SELECT count(*)::int AS n FROM parcel_dm_reads WHERE player_id = $1 OR peer_id = $1', [a])).rows[0].n,
      parcel_social_seen: (await pool.query('SELECT count(*)::int AS n FROM parcel_social_seen WHERE player_id = $1', [a])).rows[0].n });
    expect(await aRows()).toEqual({ parcel_dms: 1, parcel_dm_reads: 1, parcel_social_seen: 1 });
    await deleteAccount(a!);
    expect(await aRows()).toEqual({ parcel_dms: 0, parcel_dm_reads: 0, parcel_social_seen: 0 });
    expect((await pool.query("SELECT count(*)::int AS n FROM parcel_dms WHERE body = 'race'")).rows[0].n).toBe(others);
    await store.seen(a!, 6);   // 删号之后断开连接时再记：没有这个玩家就不写，不报错
    expect((await aRows()).parcel_social_seen).toBe(0);
  });
});
