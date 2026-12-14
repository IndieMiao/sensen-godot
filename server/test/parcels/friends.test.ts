/**
 * 动态农场的好友（SEN-C-522；方案 docs/plans/C-514.md 第 2.1 节）。
 * - 在房间里发申请，对方同意才算好友；能拒绝、撤回、删好友；互相申请直接成好友；列表只给句柄和昵称。
 * - 屏蔽：解除好友、清掉两个方向的申请；屏蔽着发的申请看起来发出去了，对方永远收不到。
 * - 拒绝（SEN-C-564）：对拒绝的人立即消失，对发的人 7 天（可配）内仍是“已申请”、不能重发、计入待处理上限，到期后清掉能重发。
 * - 上限（可配）：好友数、发出的待处理申请、每天发出的申请，超过回明确的错误码。
 * - 删号：好友、申请、拒绝记录一并删除。
 * - 进房选层：先放进有好友、又没满的层。
 * 前面走 buildApp 的真实账号（内存存储）；存储的约定在内存和 PostgreSQL 上各跑一遍（没有 TEST_DATABASE_URL 时跳过 PostgreSQL），
 * 最后一段在 PostgreSQL 上核对并发、屏蔽的事务和级联删除。
 */
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import { readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import pg from 'pg';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { WebSocket } from 'ws';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { DEFAULT_FARM_ROOM, loadParcelOnline, ONLINE_PATH, roomChannels, roomChatLog, type ParcelOnlineConfig } from '../../src/parcels/online.js';
import { MemorySafetyStore, PgSafetyStore, SAFETY_PATHS, type SafetyStore } from '../../src/parcels/safety.js';
import { DEFAULT_FRIEND_LIMITS, FRIEND_LIMITS, FRIEND_PATHS, MemoryFriendStore, PgFriendStore, friendLimitsFromEnv, parcelFriendsFromEnv,
  scheduleFriendPurge, type FriendLimits, type FriendStore } from '../../src/parcels/friends.js';
import { VISIT_PATHS } from '../../src/parcels/visits.js';
import { CHAT_TERMS_PATH } from '../../src/parcels/chat_terms.js';
import { AGE_PATH } from '../../src/parcels/age.js';
import { OutpostRooms } from '../../src/p0/online/rooms.js';
import { EMOTES, publicPlayer } from '../../src/p0/online/hub.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { newInstallKey } from '../../src/http/auth.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const PIER = 'df-pier:aquatic_park', POST = 'df-post:washington_square';
const DAY = 24 * 60 * 60 * 1000;
const config = loadParcelOnline(DEFAULT_CONTENT_DIR);
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);

let app: FastifyInstance | undefined;
let safetyStore: MemorySafetyStore;
let friendStore: MemoryFriendStore;
/** 房间和接口对好友存储的每一次调用（SEN-C-551：开关关着时一次都不该有）。 */
let friendCalls: string[] = [];
const sockets: WebSocket[] = [];
let clock = Date.now();
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
});

interface Client { ws: WebSocket; json: Record<string, any>[] }
function connect(port: number, token: string): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}${ONLINE_PATH}`, { headers: { authorization: `Bearer ${token}` } });
  sockets.push(ws);
  const client: Client = { ws, json: [] };
  ws.on('message', (data, binary) => { if (!binary) client.json.push(JSON.parse(String(data))); });
  return new Promise((resolve, reject) => {
    ws.once('open', () => resolve(client)); ws.once('error', reject);
    ws.once('unexpected-response', (_req, res) => reject(new Error('HTTP ' + res.statusCode)));
  });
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
async function join(c: Client, outpost: string) {
  const from = c.json.length;
  c.ws.send(JSON.stringify({ t: 'join', outpost, at: [0, 0] }));
  const joined = await until(() => c.json.slice(from).find(m => m.t === 'joined'));
  await until(() => c.json.slice(from).find(m => m.t === 'roster'));
  return joined;
}
/** 某人最新一份名单里的名字。 */
function names(c: Client): string[] {
  let at = -1;
  c.json.forEach((m, i) => { if (m.t === 'roster') at = i; });
  const members = new Map<number, string>();
  for (const m of c.json.slice(at)) {
    if (m.t === 'roster') for (const x of m.members) members.set(x.id, x.name);
    if (m.t === 'peer') members.set(m.member.id, m.member.name);
    if (m.t === 'left') members.delete(m.id);
  }
  return [...members.values()].sort();
}
const peerOf = (c: Client, name: string): number => {
  for (const m of [...c.json].reverse()) {
    if (m.t === 'peer' && m.member.name === name) return m.member.id;
    if (m.t === 'roster') { const x = m.members.find((y: { name: string }) => y.name === name); if (x) return x.id; }
  }
  throw new Error('no peer ' + name);
};
const listen = async (a: FastifyInstance) => Number(new URL(await a.listen({ port: 0, host: '127.0.0.1' })).port);

async function real(opts: { limits?: Partial<FriendLimits>; online?: ParcelOnlineConfig; friendsOn?: boolean } = {}) {
  clock = Date.now();
  const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  safetyStore = new MemorySafetyStore(async id => store.displayNameOf(id));
  friendStore = new MemoryFriendStore(async (a, b) => (await safetyStore.hiddenWith(a)).includes(b));
  friendCalls = [];
  const watched = new Proxy(friendStore, { get(target, key, recv) {
    const v = Reflect.get(target, key, recv);
    return typeof v === 'function' ? (...args: unknown[]) => { friendCalls.push(String(key)); return v.apply(target, args); } : v;
  } });
  app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false }, parcelOnline: opts.online ?? config,
    parcelSafety: safetyStore, parcelFriends: watched, parcelFriendsOn: opts.friendsOn ?? true, ...(opts.limits ? { parcelFriendLimits: opts.limits } : {}) });
  return listen(app);
}
let network = 0;
async function account(name: string): Promise<{ token: string; player: string; handle: string }> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.100.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  // SEN-C-720：频道发言要服务端有年龄页的答案“过”
  expect((await app!.inject({ method: 'POST', url: AGE_PATH, headers: { authorization: `Bearer ${res.json().token}` },
    payload: { ok: true } })).statusCode).toBe(200);
  return { token: res.json().token, player: res.json().player_id, handle: publicPlayer(res.json().player_id) };
}
const call = (token: string | undefined, method: 'GET' | 'POST', url: string, payload?: object) =>
  app!.inject({ method, url, ...(payload ? { payload } : {}), headers: token ? { authorization: `Bearer ${token}` } : {} });
const list = async (token: string) => (await call(token, 'GET', FRIEND_PATHS.list)).json();
const handles = (rows: { handle: string }[]) => rows.map(r => r.handle);

/** 一群人进同一个码头，互相看得见。 */
async function inPier(port: number, ...people: { token: string }[]): Promise<Client[]> {
  const clients: Client[] = [];
  for (const p of people) { const c = await connect(port, p.token); await join(c, PIER); clients.push(c); }
  await until(() => clients.every(c => names(c).length === people.length) || undefined);
  return clients;
}

/** 写了 chat 进房（客户端有聊天条，SEN-C-529）。 */
async function joinChat(c: Client, outpost: string) {
  const from = c.json.length;
  c.ws.send(JSON.stringify({ t: 'join', outpost, at: [0, 0], chat: 1 }));
  const joined = await until(() => c.json.slice(from).find(m => m.t === 'joined'));
  await until(() => c.json.slice(from).find(m => m.t === 'roster'));
  return joined;
}
/** 在房间公共频道说一句，等 say_result。 */
async function say(c: Client, epoch: number, text: string) {
  const from = c.json.filter(m => m.t === 'say_result').length;
  c.ws.send(JSON.stringify({ t: 'say', epoch, text }));
  return until(() => c.json.filter(m => m.t === 'say_result')[from]);
}

describe('申请、同意、拒绝、撤回、删好友', () => {
  it('在房间里发申请，对方在列表里看到并同意，两边都是好友；列表只给句柄和昵称', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const [a] = await inPier(port, ann, ben);

    const sent = await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') });
    expect(sent.statusCode).toBe(200);
    expect(sent.json()).toEqual({ ok: true, state: 'requested' });
    // 重复点：还是一条
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') })).json()).toEqual({ ok: true, state: 'requested' });
    const annList = await list(ann.token);
    expect(annList).toEqual({ ok: true, friends: [], incoming: [], outgoing: [{ handle: ben.handle, name: 'Ben', at: clock }],
      max_friends: FRIEND_LIMITS.max_friends });
    expect((await list(ben.token)).incoming).toEqual([{ handle: ann.handle, name: 'Ann', at: clock }]);
    expect(JSON.stringify(annList)).not.toContain(ben.player);

    clock += 1000;
    const accepted = await call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle });
    // SEN-C-523：好友行还带在线状态和未读数（Ann 没连社交连接，不在线；从没连过，没有最后在线时间）
    expect(accepted.json()).toEqual({ ok: true, friends: [{ handle: ann.handle, name: 'Ann', since: clock, online: false, unread: 0 }], incoming: [], outgoing: [],
      max_friends: FRIEND_LIMITS.max_friends });
    expect(await list(ann.token)).toMatchObject({ friends: [{ handle: ben.handle, name: 'Ben', since: clock }], incoming: [], outgoing: [] });
    // 已经是好友：再申请回 friends，不新建申请
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') })).json()).toEqual({ ok: true, state: 'friends' });
    expect((await list(ben.token)).incoming).toEqual([]);
    // 同一个申请不能再同意
    expect((await call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
  });

  it('拒绝后申请对拒绝的人立即消失，发的人仍看到已申请、没有任何被拒提示；到期前重发不新建，7 天后清掉、能重发', async () => {
    const port = await real();
    const ann = await account('Ann'), cat = await account('Cat');
    const [a] = await inPier(port, ann, cat);
    const catPeer = peerOf(a!, 'Cat');
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: catPeer })).statusCode).toBe(200);
    const sent = clock;
    const before = await list(ann.token);
    expect(before.outgoing).toEqual([{ handle: cat.handle, name: 'Cat', at: sent }]);
    const annMessages = a!.json.length;

    clock += 1000;
    const declined = await call(cat.token, 'POST', FRIEND_PATHS.decline, { handle: ann.handle });
    expect(declined.json()).toMatchObject({ ok: true, incoming: [], outgoing: [] });
    expect((await list(cat.token)).incoming).toEqual([]);
    // 发的人：列表和拒绝前一模一样（仍是“已申请”），房间里也没收到任何消息
    expect(await list(ann.token)).toEqual(before);
    await new Promise(r => setTimeout(r, 50));
    expect(JSON.stringify(a!.json.slice(annMessages))).not.toMatch(/friend|declin/i);
    expect((await call(cat.token, 'POST', FRIEND_PATHS.decline, { handle: ann.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
    expect((await call(cat.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });

    // 到期前重发：照样回“已发出”，不新建（时间不变），对方仍看不到
    clock = sent + 1000 + 7 * DAY - 1;
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: catPeer })).json()).toEqual({ ok: true, state: 'requested' });
    expect((await list(ann.token)).outgoing).toEqual([{ handle: cat.handle, name: 'Cat', at: sent }]);
    expect((await list(cat.token)).incoming).toEqual([]);
    expect(friendStore.requests.size).toBe(1);

    // 到期（拒绝后 7 天）：定时清理还没跑，发的人的列表里也没了；再发对方看得到，能同意
    clock = sent + 1000 + 7 * DAY;
    expect((await list(ann.token)).outgoing).toEqual([]);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: catPeer })).json()).toEqual({ ok: true, state: 'requested' });
    expect((await list(ann.token)).outgoing).toEqual([{ handle: cat.handle, name: 'Cat', at: clock }]);
    expect((await list(cat.token)).incoming).toEqual([{ handle: ann.handle, name: 'Ann', at: clock }]);
    expect((await call(cat.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).json()).toMatchObject({ ok: true, friends: [{ handle: ann.handle }] });
  });

  it('拒绝期内撤回再发：对方看不到也同意不了，和被拒绝的申请同一时刻到期', async () => {
    const port = await real();
    const ann = await account('Ann'), cat = await account('Cat');
    const [a] = await inPier(port, ann, cat);
    const catPeer = peerOf(a!, 'Cat');
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: catPeer })).statusCode).toBe(200);
    const declinedAt = clock;
    expect((await call(cat.token, 'POST', FRIEND_PATHS.decline, { handle: ann.handle })).statusCode).toBe(200);
    clock += DAY;
    const cancelled = await call(ann.token, 'POST', FRIEND_PATHS.cancel, { handle: cat.handle });
    expect(cancelled.json()).toMatchObject({ ok: true, outgoing: [] });
    expect((await call(ann.token, 'POST', FRIEND_PATHS.cancel, { handle: cat.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: catPeer })).json()).toEqual({ ok: true, state: 'requested' });
    expect(handles((await list(ann.token)).outgoing)).toEqual([cat.handle]);
    expect((await list(cat.token)).incoming).toEqual([]);
    expect((await call(cat.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
    clock = declinedAt + 7 * DAY;
    expect((await list(ann.token)).outgoing).toEqual([]);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: catPeer })).json()).toEqual({ ok: true, state: 'requested' });
    expect(handles((await list(cat.token)).incoming)).toEqual([ann.handle]);
  });

  it('被拒绝、还没到期的申请计入发出的待处理上限，到期后不再计入', async () => {
    const port = await real({ limits: { maxPending: 1 } });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    const [a] = await inPier(port, ann, ben, cat);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Cat') })).statusCode).toBe(200);
    const declinedAt = clock;
    expect((await call(cat.token, 'POST', FRIEND_PATHS.decline, { handle: ann.handle })).statusCode).toBe(200);
    const full = await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') });
    expect(full.statusCode).toBe(409);
    expect(full.json()).toEqual({ ok: false, code: 'PENDING_LIMIT' });
    clock = declinedAt + 7 * DAY;
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') })).json()).toEqual({ ok: true, state: 'requested' });
    expect(handles((await list(ben.token)).incoming)).toEqual([ann.handle]);
  });

  it('互相申请直接成好友；删好友两边都没了，删第二次回 NOT_FOUND', async () => {
    const port = await real();
    const ben = await account('Ben'), cat = await account('Cat');
    const [b, c] = await inPier(port, ben, cat);
    expect((await call(ben.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(b!, 'Cat') })).json()).toEqual({ ok: true, state: 'requested' });
    expect((await call(cat.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(c!, 'Ben') })).json()).toEqual({ ok: true, state: 'friends' });
    expect(await list(ben.token)).toMatchObject({ friends: [{ handle: cat.handle, name: 'Cat' }], incoming: [], outgoing: [] });
    expect(await list(cat.token)).toMatchObject({ friends: [{ handle: ben.handle, name: 'Ben' }], incoming: [], outgoing: [] });

    expect((await call(ben.token, 'POST', FRIEND_PATHS.remove, { handle: cat.handle })).json()).toMatchObject({ ok: true, friends: [] });
    expect((await list(cat.token)).friends).toEqual([]);
    expect((await call(cat.token, 'POST', FRIEND_PATHS.remove, { handle: ben.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
  });

  it('不在同一房间、没登录、游客、参数不对：都被拒', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    await join(a, PIER); await join(b, POST);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: 2 })).json()).toEqual({ ok: false, code: 'NOT_IN_ROOM' });
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: 1 })).statusCode).toBe(404);   // 自己
    expect((await call(undefined, 'GET', FRIEND_PATHS.list)).statusCode).toBe(401);
    expect((await call(undefined, 'POST', FRIEND_PATHS.accept, { handle: ben.handle })).statusCode).toBe(401);
    const guest = (await app!.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token as string | undefined;
    if (guest) expect((await call(guest, 'GET', FRIEND_PATHS.list)).statusCode).toBe(401);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: 'x' })).json()).toEqual({ ok: false, code: 'SCHEMA' });
    for (const action of ['accept', 'decline', 'cancel', 'remove'] as const) {
      expect((await call(ann.token, 'POST', FRIEND_PATHS[action], { handle: 'nope' })).statusCode).toBe(400);
      expect((await call(ann.token, 'POST', FRIEND_PATHS[action], { handle: ben.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
    }
  });
});

describe('和屏蔽联动', () => {
  it('屏蔽后好友和两个方向的申请都清掉；被屏蔽方再申请看起来发出去了，屏蔽人永远收不到；解除屏蔽不恢复好友', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    const [a, b, c] = await inPier(port, ann, ben, cat);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') })).statusCode).toBe(200);
    expect((await call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).statusCode).toBe(200);
    // Cat 申请 Ben（和 Ann 无关，屏蔽后留着）；Ben 再申请 Ann（已是好友）
    expect((await call(cat.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(c!, 'Ben') })).statusCode).toBe(200);
    expect((await call(ben.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(b!, 'Ann') })).json()).toEqual({ ok: true, state: 'friends' });

    // Ben 屏蔽 Ann：两人不再是好友；Ben 和 Cat 之间的申请不受影响
    expect((await call(ben.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(b!, 'Ann') })).statusCode).toBe(200);
    expect((await list(ann.token)).friends).toEqual([]);
    expect(await list(ben.token)).toMatchObject({ friends: [], incoming: [{ handle: cat.handle }], outgoing: [] });

    // 被屏蔽的 Ann 在房间里已经点不到 Ben；直接对存储发申请（以后别的入口）：回“已发出”，Ann 的发出列表里有，Ben 永远看不到
    expect(await friendStore.request(ann.player, ben.player, clock, DEFAULT_FRIEND_LIMITS)).toBe('requested');
    expect(handles((await list(ann.token)).outgoing)).toEqual([ben.handle]);
    expect((await list(ben.token)).incoming.map((r: { handle: string }) => r.handle)).toEqual([cat.handle]);
    expect((await call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).json()).toEqual({ ok: false, code: 'NOT_FOUND' });
    // Ben 申请 Ann（屏蔽着）：也不会因为 Ann 的申请直接成好友
    expect(await friendStore.request(ben.player, ann.player, clock, DEFAULT_FRIEND_LIMITS)).toBe('requested');
    expect((await list(ben.token)).friends).toEqual([]);
    expect((await list(ann.token)).incoming).toEqual([]);

    // 解除屏蔽：不恢复好友，屏蔽期间的申请仍然收不到
    expect((await call(ben.token, 'POST', SAFETY_PATHS.unblock, { handle: ann.handle })).statusCode).toBe(200);
    expect((await list(ben.token)).friends).toEqual([]);
    expect(handles((await list(ben.token)).incoming)).toEqual([cat.handle]);
  });
});

describe('上限', () => {
  it('好友满了、对方好友满了、发出的待处理申请满了、今天发满了：各回明确的错误码；过了 24 小时又能发', async () => {
    const port = await real({ limits: { maxFriends: 2, maxPending: 2, perDay: 3 } });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan'), eve = await account('Eve');
    const [a, b, , d] = await inPier(port, ann, ben, cat, dan, eve);
    const ask = (from: { token: string }, c: Client, name: string) => call(from.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(c, name) });
    expect((await list(ann.token)).max_friends).toBe(2);

    // 待处理 2 个满了
    expect((await ask(ann, a!, 'Ben')).json()).toEqual({ ok: true, state: 'requested' });
    expect((await ask(ann, a!, 'Cat')).json()).toEqual({ ok: true, state: 'requested' });
    const pending = await ask(ann, a!, 'Dan');
    expect(pending.statusCode).toBe(409);
    expect(pending.json()).toEqual({ ok: false, code: 'PENDING_LIMIT' });
    // 撤回一个后能再发，今天第 3 个；撤回再发第 4 个：今天发满了
    expect((await call(ann.token, 'POST', FRIEND_PATHS.cancel, { handle: cat.handle })).statusCode).toBe(200);
    expect((await ask(ann, a!, 'Dan')).json()).toEqual({ ok: true, state: 'requested' });
    expect((await call(ann.token, 'POST', FRIEND_PATHS.cancel, { handle: dan.handle })).statusCode).toBe(200);
    const daily = await ask(ann, a!, 'Eve');
    expect(daily.statusCode).toBe(429);
    expect(daily.json()).toEqual({ ok: false, code: 'REQUEST_LIMIT' });
    // 撤回不退次数；过了 24 小时重新计
    clock += DAY;
    expect((await ask(ann, a!, 'Eve')).json()).toEqual({ ok: true, state: 'requested' });

    // Ann 的好友满 2 个：Ben、Eve 同意
    expect((await call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).statusCode).toBe(200);
    expect((await call(eve.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle })).statusCode).toBe(200);
    const full = await ask(ann, a!, 'Cat');
    expect(full.statusCode).toBe(409);
    expect(full.json()).toEqual({ ok: false, code: 'FRIEND_LIMIT' });
    // Dan 申请 Ann：发得出去（不透露 Ann 满了），Ann 同意时回 FRIEND_LIMIT；Ben 再满了以后，Ben 同意 Cat 回 FRIEND_LIMIT，
    // Cat 同意 Ben 的申请时回 PEER_FRIEND_LIMIT
    expect((await ask(dan, d!, 'Ann')).json()).toEqual({ ok: true, state: 'requested' });
    expect((await call(ann.token, 'POST', FRIEND_PATHS.accept, { handle: dan.handle })).json()).toEqual({ ok: false, code: 'FRIEND_LIMIT' });
    expect((await ask(ben, b!, 'Cat')).json()).toEqual({ ok: true, state: 'requested' });
    expect((await ask(ben, b!, 'Dan')).json()).toEqual({ ok: true, state: 'requested' });
    expect((await call(dan.token, 'POST', FRIEND_PATHS.accept, { handle: ben.handle })).statusCode).toBe(200);   // Ben：Ann、Dan
    const peerFull = await call(cat.token, 'POST', FRIEND_PATHS.accept, { handle: ben.handle });
    expect(peerFull.statusCode).toBe(409);
    expect(peerFull.json()).toEqual({ ok: false, code: 'PEER_FRIEND_LIMIT' });
    expect(handles((await list(cat.token)).incoming)).toEqual([ben.handle]);   // 申请还在
  });

  it('环境变量改上限：不设为 200 / 50 / 20、被拒绝的申请保留 7 天；不是范围内的整数时进程拒绝启动', () => {
    expect(friendLimitsFromEnv({})).toEqual(DEFAULT_FRIEND_LIMITS);
    expect(DEFAULT_FRIEND_LIMITS).toMatchObject({ maxFriends: 200, maxPending: 50, perDay: 20, declineMs: 7 * DAY, requestTtlMs: 30 * DAY });
    expect(friendLimitsFromEnv({ PARCEL_FRIENDS_MAX: '500', PARCEL_FRIEND_PENDING_MAX: '10', PARCEL_FRIEND_REQUESTS_PER_DAY: '5',
      PARCEL_FRIEND_DECLINED_DAYS: '3' })).toEqual({ ...DEFAULT_FRIEND_LIMITS, maxFriends: 500, maxPending: 10, perDay: 5, declineMs: 3 * DAY });
    expect(friendLimitsFromEnv({ PARCEL_FRIEND_DECLINED_DAYS: '365' })).toMatchObject({ declineMs: 365 * DAY });
    for (const [name, bad] of [['PARCEL_FRIENDS_MAX', '0'], ['PARCEL_FRIENDS_MAX', '10001'], ['PARCEL_FRIEND_PENDING_MAX', 'x'],
      ['PARCEL_FRIEND_REQUESTS_PER_DAY', '1.5'], ['PARCEL_FRIEND_REQUESTS_PER_DAY', '-1'], ['PARCEL_FRIEND_DECLINED_DAYS', '0'],
      ['PARCEL_FRIEND_DECLINED_DAYS', '366'], ['PARCEL_FRIEND_DECLINED_DAYS', '7d']])
      expect(friendLimitsFromEnv({ [name!]: bad })).toMatch(new RegExp(name!));
  });
});

describe('好友开关 PARCEL_FRIENDS（SEN-C-551）', () => {
  it('不设、空或 0 为关，1 为开；其它值进程拒绝启动', () => {
    expect(parcelFriendsFromEnv({})).toBe(false);
    expect(parcelFriendsFromEnv({ PARCEL_FRIENDS: '' })).toBe(false);
    expect(parcelFriendsFromEnv({ PARCEL_FRIENDS: '0' })).toBe(false);
    expect(parcelFriendsFromEnv({ PARCEL_FRIENDS: '1' })).toBe(true);
    for (const bad of ['on', 'true', 'yes', '2', ' 1', '1 ', '01']) expect(parcelFriendsFromEnv({ PARCEL_FRIENDS: bad })).toBeNull();
  });

  it('启动日志的 room_chat（SEN-C-654）：好友开关关着为 off；开着且房间表有频道为 on；房间不开或不是房间写入方为 off', () => {
    // SEN-C-827：正式房间表里码头、驿站、农场都开着频道；全写 false 才算没有
    const noChat: ParcelOnlineConfig = { ...config, rooms: config.rooms.map(r => ({ ...r, chat: false })), farm: { ...DEFAULT_FARM_ROOM, chat: false } };
    expect(config.farm?.chat).toBe(true);
    expect(roomChatLog({ ...config, rooms: config.rooms.map(r => ({ ...r, chat: false })) }, true, true)).toBe('on');
    expect(roomChatLog(config, false, true)).toBe('off');
    expect(roomChatLog(config, true, true)).toBe('on');
    expect(roomChatLog(noChat, true, true)).toBe('off');
    expect(roomChatLog({ ...noChat, farm: { ...DEFAULT_FARM_ROOM, chat: true } }, true, true)).toBe('on');
    expect(roomChatLog({ ...noChat, farm: { ...DEFAULT_FARM_ROOM, chat: true } }, false, true)).toBe('off');
    expect(roomChatLog(undefined, true, true)).toBe('off');
    expect(roomChatLog(config, true, false)).toBe('off');
    // 关着时房间表副本的频道全关，原房间表不动；开着时原样返回
    const off = roomChannels({ ...config, farm: { ...DEFAULT_FARM_ROOM, chat: true } }, false);
    expect(off.rooms.map(r => r.chat)).toEqual(config.rooms.map(() => false));
    expect(off.farm?.chat).toBe(false);
    expect(config.rooms.filter(r => r.chat).map(r => r.id).sort()).toEqual([PIER, POST].sort());
    expect(roomChannels(config, true)).toBe(config);
    // 手拼的配置没写 farm（农场按 DEFAULT_FARM_ROOM，默认带频道）：关着时也要关上，日志 off（V-2909）
    const { farm: _farm, ...noFarm } = config;
    expect(roomChannels(noFarm, false).farm).toEqual({ ...DEFAULT_FARM_ROOM, chat: false });
    expect(roomChatLog(noFarm, false, true)).toBe('off');
    expect(roomChatLog(noFarm, true, true)).toBe('on');
    // 正式服务端的启动日志那一行带着这一项（server/src/index.ts）
    const listening = readFileSync(path.join(ROOT, 'server', 'src', 'index.ts'), 'utf8').split('\n').find(l => l.includes('farm-server listening'));
    expect(listening).toContain("room_chat=${roomChatLog(parcelOnline, parcelFriendsOn, process.env.REALTIME_ENABLED !== '0')}");
  });

  it('关着、房间都没开频道：6 个好友接口都是 404，进房不读好友表，不收 offensive_message；码头、驿站、拜访、表情、屏蔽和其它举报照常', async () => {
    const port = await real({ friendsOn: false, online: { ...config, rooms: config.rooms.map(r => ({ ...r, chat: false })) } });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    expect((await call(ann.token, 'GET', FRIEND_PATHS.list)).statusCode).toBe(404);
    for (const action of ['request', 'accept', 'decline', 'cancel', 'remove'] as const)
      expect((await call(ann.token, 'POST', FRIEND_PATHS[action], action === 'request' ? { peer: 1 } : { handle: ben.handle })).statusCode).toBe(404);

    const [a, b] = await inPier(port, ann, ben);
    const p = await connect(port, cat.token);
    expect((await join(p, POST)).room).toBe(1);
    // 表情（C-394）：Ben 收到 Ann 的 heart
    const send = (c: Client, msg: object) => c.ws.send(JSON.stringify(msg));
    const joinWithEmotes = async (c: Client) => {
      const from = c.json.length;
      send(c, { t: 'join', outpost: PIER, at: [0, 0], emotes: [...EMOTES] });
      return until(() => c.json.slice(from).find(m => m.t === 'joined'));
    };
    const ja = await joinWithEmotes(a!);
    await joinWithEmotes(b!);
    await until(() => names(a!).length === 2 || undefined);
    send(a!, { t: 'emote', epoch: ja.epoch, emote: 'heart' });
    expect(await until(() => b!.json.find(m => m.t === 'emote'))).toMatchObject({ emote: 'heart' });
    // 拜访开关接口还在
    expect((await call(ann.token, 'GET', VISIT_PATHS.settings)).statusCode).toBe(200);

    const benPeer = peerOf(a!, 'Ben');
    const offensive = await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: benPeer, reason: 'offensive_message' });
    expect(offensive.statusCode).toBe(400);
    expect(offensive.json()).toEqual({ ok: false, code: 'SCHEMA' });
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: benPeer, reason: 'harassment' })).json()).toEqual({ ok: true, already: false });
    expect(safetyStore.reports.map(r => r.reason)).toEqual(['harassment']);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: benPeer })).json()).toEqual({ ok: true });
    // 删号也不碰好友存储
    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'cat@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    expect(friendCalls).toEqual([]);
  });

  it('关着、正式房间表的码头和驿站写了频道（SEN-C-654）：频道当作全关——joined 不带 chat: true，发言 CHAT_CLOSED，不收 offensive_message；条款接口照旧', async () => {
    const port = await real({ friendsOn: false });
    expect(config.rooms.filter(r => r.chat).map(r => r.id).sort()).toEqual([PIER, POST].sort());
    const ann = await account('Ann'), ben = await account('Ben');
    expect((await call(ann.token, 'GET', FRIEND_PATHS.list)).statusCode).toBe(404);
    // 条款同意接口照旧可用，同意了也开不了频道
    for (const p of [ann, ben]) expect((await call(p.token, 'POST', CHAT_TERMS_PATH, { version: 1 })).statusCode).toBe(200);
    expect((await call(ann.token, 'GET', CHAT_TERMS_PATH)).json()).toMatchObject({ ok: true, agreed: true });
    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    for (const room of [PIER, POST]) {
      const ja = await joinChat(a, room), jb = await joinChat(b, room);
      expect(ja.chat).not.toBe(true);
      expect(jb.chat).not.toBe(true);
      expect(ja).not.toHaveProperty('muted_until');
      expect(await say(a, ja.epoch, 'hello')).toMatchObject({ ok: false, code: 'CHAT_CLOSED' });
    }
    await new Promise(r => setTimeout(r, 100));
    expect(b.json.filter(m => m.t === 'said')).toEqual([]);
    const offensive = await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(a, 'Ben'), reason: 'offensive_message' });
    expect(offensive.statusCode).toBe(400);
    expect(offensive.json()).toEqual({ ok: false, code: 'SCHEMA' });
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(a, 'Ben'), reason: 'harassment' })).json()).toEqual({ ok: true, already: false });
    expect(safetyStore.reports.map(r => r.reason)).toEqual(['harassment']);
    expect(friendCalls).toEqual([]);
  });

  it('关着、只有农场拜访开了频道（online.farm.chat）：同样不收 offensive_message（SEN-C-654）', async () => {
    const port = await real({ friendsOn: false, online: { ...config, rooms: config.rooms.map(r => ({ ...r, chat: false })), farm: { ...DEFAULT_FARM_ROOM, chat: true } } });
    const ann = await account('Ann'), ben = await account('Ben');
    const [a] = await inPier(port, ann, ben);
    const offensive = await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(a!, 'Ben'), reason: 'offensive_message' });
    expect(offensive.statusCode).toBe(400);
    expect(offensive.json()).toEqual({ ok: false, code: 'SCHEMA' });
  });

  it('开着：好友接口、进房读好友表、码头和驿站的频道（joined 带 chat: true、同层收到）和 offensive_message 与原来一样', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const [a] = await inPier(port, ann, ben);
    expect(friendCalls).toContain('friendIds');
    expect((await call(ann.token, 'GET', FRIEND_PATHS.list)).statusCode).toBe(200);
    expect((await call(ann.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(a!, 'Ben') })).json()).toEqual({ ok: true, state: 'requested' });
    for (const p of [ann, ben]) expect((await call(p.token, 'POST', CHAT_TERMS_PATH, { version: 1 })).statusCode).toBe(200);
    const ca = await connect(port, ann.token), cb = await connect(port, ben.token);
    for (const room of [PIER, POST]) {
      const ja = await joinChat(ca, room), jb = await joinChat(cb, room);
      expect(ja).toMatchObject({ chat: true, muted_until: 0 });
      expect(jb).toMatchObject({ chat: true, muted_until: 0 });
      expect(await say(ca, ja.epoch, `hi ${room}`)).toMatchObject({ ok: true });
      expect((await until(() => cb.json.find(m => m.t === 'said' && m.text === `hi ${room}`)))).toMatchObject({ id: ja.self });
    }
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(ca, 'Ben'), reason: 'offensive_message' })).json())
      .toEqual({ ok: true, already: false });
  });
});

describe('删号', () => {
  it('删掉的账号的好友、它发的和收到的申请、拒绝记录都没了；别人之间的留着', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    const [a, b] = await inPier(port, ann, ben, cat);
    const ask = (from: { token: string }, cl: Client, name: string) => call(from.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(cl, name) });
    const ok = async (r: Promise<{ statusCode: number }>) => expect((await r).statusCode).toBe(200);
    await ok(ask(ann, a!, 'Ben')); await ok(call(ben.token, 'POST', FRIEND_PATHS.accept, { handle: ann.handle }));
    await ok(ask(ann, a!, 'Cat')); await ok(call(cat.token, 'POST', FRIEND_PATHS.decline, { handle: ann.handle }));
    await ok(ask(ben, b!, 'Cat')); await ok(call(cat.token, 'POST', FRIEND_PATHS.decline, { handle: ben.handle }));
    expect(JSON.stringify([...friendStore.declines.keys(), ...friendStore.requests.keys()])).toContain(ann.player);

    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    expect(await list(ben.token)).toMatchObject({ friends: [], incoming: [], outgoing: [{ handle: cat.handle }] });   // 被拒绝的仍显示已申请
    expect(await list(cat.token)).toMatchObject({ friends: [], incoming: [], outgoing: [] });
    const left = JSON.stringify([[...friendStore.friends], [...friendStore.requests], [...friendStore.declines], [...friendStore.quota]]);
    expect(left).not.toContain(ann.player);
    expect([...friendStore.declines.keys()]).toEqual([`${ben.player}>${cat.player}`]);
  });
});

describe('进房选层：先放进有好友、又没满的层', () => {
  const spec = { id: PIER, role: 'pier' as const, capacity: 2, bounds: [-5, 5, -5, 5] as [number, number, number, number], seats: [] };
  it('最低的空层没有好友、上面一层有好友时放进有好友的；没有好友照旧放最低的空层；60 秒内重连回原层', () => {
    const friends = new Set(['p3>p4', 'p4>p3']);
    const rooms = new OutpostRooms([spec], () => 0, undefined, (a, b) => friends.has(`${a}>${b}`));
    rooms.join('p1', PIER); rooms.join('p2', PIER);
    expect(rooms.join('p3', PIER).room).toBe(2);
    rooms.leave('p1', false);   // 第 1 层空出一个位置
    expect(rooms.join('p4', PIER).room).toBe(2);   // 和好友 p3 一层
    expect(rooms.join('p5', PIER).room).toBe(1);
    // 第 2 层满了：有好友也放进别的空层
    rooms.leave('p5', false);
    friends.add('p6>p3');
    expect(rooms.join('p6', PIER).room).toBe(1);
    // 重连回原层优先于好友
    rooms.leave('p4');
    friends.add('p4>p2');
    expect(rooms.join('p4', PIER)).toMatchObject({ room: 2, rejoined: true });
    // 不传 together（P0 自己的服务）：照旧第一个没满的层
    const plain = new OutpostRooms([spec], () => 0);
    plain.join('p1', PIER); plain.join('p2', PIER); plain.join('p3', PIER); plain.leave('p1', false);
    expect(plain.join('p4', PIER).room).toBe(1);
  });

  it('联机房间里：刚加的好友进码头时进好友那一层；删好友后照旧最低的空层', async () => {
    const online = { ...config, rooms: config.rooms.map(r => r.id === PIER ? { ...r, capacity: 2 } : r) };
    const port = await real({ online });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan');
    // Cat 和 Dan 在驿站加好友（两人都已连着：好友表在握手后更新）
    const c = await connect(port, cat.token), d = await connect(port, dan.token);
    await join(c, POST); await join(d, POST);
    await until(() => names(c).length === 2 || undefined);
    expect((await call(cat.token, 'POST', FRIEND_PATHS.request, { peer: peerOf(c, 'Dan') })).statusCode).toBe(200);
    expect((await call(dan.token, 'POST', FRIEND_PATHS.accept, { handle: cat.handle })).statusCode).toBe(200);

    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    expect((await join(a, PIER)).room).toBe(1);
    expect((await join(b, PIER)).room).toBe(1);
    expect((await join(c, PIER)).room).toBe(2);
    await join(a, POST);   // 第 1 层空出一个位置
    expect((await join(d, PIER)).room).toBe(2);

    // 删好友后：Dan 回驿站再进码头，进最低的空层
    expect((await call(dan.token, 'POST', FRIEND_PATHS.remove, { handle: cat.handle })).statusCode).toBe(200);
    await join(d, POST);
    expect((await join(d, PIER)).room).toBe(1);
  });
});

describe('到期清理', () => {
  it('30 天没处理的申请、拒绝后 7 天的申请、到期的拒绝记录和每天的计数定时删除', async () => {
    const store = new MemoryFriendStore();
    const t0 = 1_000_000_000_000;
    expect(await store.request('a', 'b', t0, DEFAULT_FRIEND_LIMITS)).toBe('requested');
    expect(await store.request('c', 'b', t0 + DAY, DEFAULT_FRIEND_LIMITS)).toBe('requested');
    expect(await store.decline('b', 'c', t0 + DAY, DEFAULT_FRIEND_LIMITS)).toBe(true);
    expect([...store.declines.keys()]).toEqual(['c>b']);
    const lines: string[] = [];
    const stop = scheduleFriendPurge(store, DEFAULT_FRIEND_LIMITS, () => t0 + 30 * DAY, l => lines.push(l));
    await until(() => lines.length > 0 || undefined);
    stop();
    expect(lines[0]).toBe('parcel friend purge: 2 expired request(s) deleted (unanswered 30 days, declined 7 days)');
    expect(store.requests.size).toBe(0);
    // 拒绝在第 1 天、7 天后（第 8 天）到期，第 30 天清理时被拒绝的申请和拒绝记录都已删；每天的计数早过了 24 小时，也删了
    expect(store.declines.size).toBe(0);
    expect(store.quota.size).toBe(0);
  });
});

/** 存储的约定：内存实现和 PostgreSQL 实现一样。block(a, b) 加屏蔽（内存实现另外调 unlinkPair，和 ParcelSafety 一样）。 */
function storeContract(name: string, setup: () => Promise<{ store: FriendStore; people: (n: number) => Promise<string[]>;
  block: (a: string, b: string) => Promise<void> }>) {
  describe(name, () => {
    const L: FriendLimits = { ...DEFAULT_FRIEND_LIMITS, maxFriends: 2, maxPending: 2, perDay: 3 };
    let s: FriendStore; let people: (n: number) => Promise<string[]>; let block: (a: string, b: string) => Promise<void>;
    beforeEach(async () => { ({ store: s, people, block } = await setup()); });

    it('申请、同意、拒绝、撤回、删好友、互相申请', async () => {
      const [a, b, c, d] = await people(4);
      expect(await s.request(a!, b!, 10, L)).toBe('requested');
      expect(await s.request(a!, b!, 11, L)).toBe('requested');
      expect(await s.view(b!, 0)).toEqual({ friends: [], incoming: [{ id: a, at: 10 }], outgoing: [] });
      expect(await s.view(a!, 0)).toEqual({ friends: [], incoming: [], outgoing: [{ id: b, at: 10 }] });
      expect(await s.accept(a!, b!, 12, L)).toBe('none');   // 反了方向
      expect(await s.accept(b!, a!, 12, L)).toBe('friends');
      expect(await s.view(a!, 0)).toEqual({ friends: [{ id: b, since: 12 }], incoming: [], outgoing: [] });
      expect(await s.friendIds(b!)).toEqual([a]);
      expect(await s.request(b!, a!, 13, L)).toBe('friends');

      expect(await s.request(c!, a!, 14, L)).toBe('requested');
      expect(await s.decline(a!, c!, 15, L)).toBe(true);
      expect(await s.decline(a!, c!, 15, L)).toBe(false);
      expect((await s.view(a!, 15)).incoming).toEqual([]);   // 对拒绝的人立即消失
      expect((await s.view(c!, 15)).outgoing).toEqual([{ id: a, at: 14 }]);   // 发的人仍是已申请
      expect(await s.request(c!, a!, 16, L)).toBe('requested');   // 到期前重发：不新建
      expect((await s.view(c!, 16)).outgoing).toEqual([{ id: a, at: 14 }]);
      expect(await s.accept(a!, c!, 17, L)).toBe('none');
      expect(await s.decline(a!, c!, 17, L)).toBe(false);
      // a 自己申请 c：c 被拒绝的申请还在（hidden），两人都愿意，直接成好友；拒绝记录一并删掉
      expect(await s.request(a!, c!, 18, L)).toBe('friends');
      expect((await s.view(a!, 0)).friends.map(f => f.id).sort()).toEqual([b, c].sort());
      expect(await s.remove(c!, a!)).toBe(true);
      expect(await s.remove(c!, a!)).toBe(false);
      expect(await s.request(c!, a!, 19, L)).toBe('requested');
      expect((await s.view(a!, 0)).incoming).toEqual([{ id: c, at: 19 }]);   // 拒绝记录已随好友删掉：不再 hidden
      expect(await s.cancel(c!, a!)).toBe(true);
      expect(await s.cancel(c!, a!)).toBe(false);
      expect(await s.request(d!, c!, 20, L)).toBe('requested');
      expect(await s.request(c!, d!, 21, L)).toBe('friends');
    });

    it('上限：待处理、每天（撤回不退次数，24 小时后重新计）、自己的好友满了', async () => {
      const [a, b, c, d, e, f] = await people(6);
      expect(await s.request(a!, b!, 1, L)).toBe('requested');
      expect(await s.request(a!, c!, 2, L)).toBe('requested');
      expect(await s.request(a!, d!, 3, L)).toBe('pending_limit');
      expect(await s.cancel(a!, c!)).toBe(true);
      expect(await s.request(a!, d!, 4, L)).toBe('requested');
      expect(await s.cancel(a!, d!)).toBe(true);
      expect(await s.request(a!, e!, 5, L)).toBe('daily_limit');
      expect(await s.request(a!, e!, 1 + DAY - 1, L)).toBe('daily_limit');
      expect(await s.request(a!, e!, 1 + DAY, L)).toBe('requested');   // 窗口从这一窗口的第一个申请（1）算起
      expect(await s.accept(b!, a!, DAY + 2, L)).toBe('friends');
      expect(await s.accept(e!, a!, DAY + 2, L)).toBe('friends');   // a 满了 2 个
      expect(await s.request(a!, c!, DAY + 3, L)).toBe('limit');
      expect(await s.request(f!, a!, DAY + 3, L)).toBe('requested');   // 别人照样能申请 a，不透露 a 满了
      expect(await s.accept(a!, f!, DAY + 4, L)).toBe('limit');
      expect(await s.request(a!, f!, DAY + 4, L)).toBe('limit');   // 互相申请也先看自己的好友数
      expect((await s.view(a!, 0)).incoming).toEqual([{ id: f, at: DAY + 3 }]);
    });

    it('同意时申请人的好友满了：回 peer_limit，申请留着', async () => {
      const [a, b, c, d] = await people(4);
      expect(await s.request(a!, d!, 1, L)).toBe('requested');
      expect(await s.request(b!, a!, 1, L)).toBe('requested');
      expect(await s.accept(a!, b!, 1, L)).toBe('friends');
      expect(await s.request(c!, a!, 1, L)).toBe('requested');
      expect(await s.accept(a!, c!, 1, L)).toBe('friends');   // a 满了
      expect(await s.accept(d!, a!, 2, L)).toBe('peer_limit');
      expect((await s.view(d!, 0)).incoming).toEqual([{ id: a, at: 1 }]);
      expect(await s.request(d!, a!, 3, L)).toBe('peer_limit');   // 互相申请：对方满了
    });

    it('屏蔽：好友、两个方向的申请和拒绝记录都删掉；屏蔽着的申请对方看不到、不会因互相申请成好友', async () => {
      const [a, b, c] = await people(3);
      expect(await s.request(a!, b!, 1, L)).toBe('requested');
      expect(await s.accept(b!, a!, 2, L)).toBe('friends');
      expect(await s.request(c!, a!, 3, L)).toBe('requested');
      expect(await s.decline(a!, c!, 3, L)).toBe(true);
      expect((await s.view(c!, 3)).outgoing).toEqual([{ id: a, at: 3 }]);   // 被拒绝的申请对 c 仍在
      await block(b!, a!);
      await block(c!, a!);
      expect(await s.view(a!, 0)).toEqual({ friends: [], incoming: [], outgoing: [] });
      expect(await s.view(b!, 0)).toEqual({ friends: [], incoming: [], outgoing: [] });
      expect(await s.view(c!, 0)).toEqual({ friends: [], incoming: [], outgoing: [] });
      expect(await s.request(a!, b!, 5, L)).toBe('requested');
      expect(await s.view(a!, 0)).toMatchObject({ outgoing: [{ id: b, at: 5 }] });
      expect((await s.view(b!, 0)).incoming).toEqual([]);
      expect(await s.accept(b!, a!, 6, L)).toBe('none');
      expect(await s.request(b!, a!, 6, L)).toBe('requested');
      expect(await s.friendIds(a!)).toEqual([]);
      // c 屏蔽着 a：c 发的申请 a 也看不到（屏蔽人自己发的同样不送达）
      expect(await s.request(c!, a!, 7, L)).toBe('requested');
      expect((await s.view(a!, 0)).incoming).toEqual([]);
    });

    it('被拒绝的申请：发的人到期前仍看到、不能重发、计入待处理上限；到期后看不到、不计入、能重发（没清也一样），定时清理删掉', async () => {
      const [a, b, c, d] = await people(4);
      const D: FriendLimits = { ...L, declineMs: 100, requestTtlMs: 1000 };
      expect(await s.request(a!, b!, 10, D)).toBe('requested');
      expect(await s.request(a!, c!, 11, D)).toBe('requested');
      expect(await s.decline(b!, a!, 20, D)).toBe(true);
      expect(await s.view(b!, 20)).toEqual({ friends: [], incoming: [], outgoing: [] });
      expect((await s.view(a!, 119)).outgoing).toEqual([{ id: b, at: 10 }, { id: c, at: 11 }]);
      expect(await s.request(a!, b!, 119, D)).toBe('requested');
      expect(await s.request(a!, d!, 119, D)).toBe('pending_limit');   // 被拒绝的仍算一条
      expect(await s.purge(119, D)).toBe(0);
      expect((await s.view(a!, 119)).outgoing).toEqual([{ id: b, at: 10 }, { id: c, at: 11 }]);
      // 到期：没清也不算了
      expect((await s.view(a!, 120)).outgoing).toEqual([{ id: c, at: 11 }]);
      expect(await s.request(a!, d!, 120, D)).toBe('requested');
      expect(await s.cancel(a!, d!)).toBe(true);
      expect(await s.request(b!, a!, 120, D)).toBe('requested');   // 到期后拒绝的人反过来申请：不会因旧申请直接成好友
      expect((await s.view(a!, 120)).incoming).toEqual([{ id: b, at: 120 }]);
      expect(await s.cancel(b!, a!)).toBe(true);
      expect(await s.purge(120, D)).toBe(1);
      expect((await s.view(a!, 120)).outgoing).toEqual([{ id: c, at: 11 }]);
      expect(await s.request(a!, b!, 121, D)).toBe('daily_limit');   // L.perDay = 3：今天已经发了 3 个
      expect(await s.request(a!, b!, 10 + DAY, D)).toBe('requested');
      expect((await s.view(b!, 10 + DAY)).incoming).toEqual([{ id: a, at: 10 + DAY }]);
      expect(await s.accept(b!, a!, 10 + DAY, D)).toBe('friends');
    });

    it('拒绝后、到期前，拒绝的人反过来申请：两人直接成好友', async () => {
      const [a, b] = await people(2);
      expect(await s.request(a!, b!, 1, L)).toBe('requested');
      expect(await s.decline(b!, a!, 2, L)).toBe(true);
      expect(await s.request(b!, a!, 3, L)).toBe('friends');
      expect(await s.view(a!, 3)).toEqual({ friends: [{ id: b, since: 3 }], incoming: [], outgoing: [] });
    });

    it('删号时一并删除（forgetPlayer 或级联）', async () => {
      const [a, b, c] = await people(3);
      expect(await s.request(a!, b!, 1, L)).toBe('requested');
      expect(await s.accept(b!, a!, 1, L)).toBe('friends');
      expect(await s.request(c!, a!, 1, L)).toBe('requested');
      expect(await s.request(b!, c!, 1, L)).toBe('requested');
      expect(await s.decline(c!, b!, 1, L)).toBe(true);
      await forget(s, a!);
      // b 和 c 之间被拒绝的申请和拒绝记录留着：b 仍看到已申请，c 看不到
      expect(await s.view(b!, 0)).toEqual({ friends: [], incoming: [], outgoing: [{ id: c, at: 1 }] });
      expect(await s.view(c!, 0)).toEqual({ friends: [], incoming: [], outgoing: [] });
      expect(await s.cancel(b!, c!)).toBe(true);
      expect(await s.request(b!, c!, 2, L)).toBe('requested');
      expect((await s.view(c!, 0)).incoming).toEqual([]);
    });

    it('到期清理：申请满 30 天删掉；拒绝记录到期前再申请对方看不到、到期后看得到', async () => {
      const [a, b, c] = await people(3);
      expect(await s.request(a!, b!, 1, L)).toBe('requested');
      expect(await s.request(c!, b!, 2, L)).toBe('requested');
      expect(await s.decline(b!, c!, 2, L)).toBe(true);
      expect(await s.cancel(c!, b!)).toBe(true);
      expect(await s.request(c!, b!, 2 + L.declineMs - 1, L)).toBe('requested');   // 拒绝期内撤回再发：hidden
      expect((await s.view(b!, 0)).incoming).toEqual([{ id: a, at: 1 }]);
      expect(await s.cancel(c!, b!)).toBe(true);
      expect(await s.request(c!, b!, 2 + L.declineMs, L)).toBe('requested');   // 到期了，还没清也按 until 判
      expect((await s.view(b!, 0)).incoming).toEqual([{ id: a, at: 1 }, { id: c, at: 2 + L.declineMs }]);
      expect(await s.purge(1 + L.requestTtlMs - 1, L)).toBe(0);
      expect(await s.purge(1 + L.requestTtlMs, L)).toBe(1);
      expect((await s.view(a!, 0)).outgoing).toEqual([]);
      expect((await s.view(b!, 0)).incoming).toEqual([{ id: c, at: 2 + L.declineMs }]);
    });
  });
}

/** 删号：内存实现调 forgetPlayer；PostgreSQL 删 users，随 players 级联。 */
let forget: (s: FriendStore, player: string) => Promise<void> = async (s, p) => { await s.forgetPlayer?.(p); };

storeContract('存储约定：内存实现', async () => {
  const safety = new MemorySafetyStore();
  const store = new MemoryFriendStore(async (a, b) => (await safety.hiddenWith(a)).includes(b));
  let n = 0;
  forget = async (s, p) => { await s.forgetPlayer?.(p); };
  return { store, people: async k => Array.from({ length: k }, () => `p${++n}`),
    block: async (a, b) => { await safety.block(a, b, 0); await store.unlinkPair(a, b); } };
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

  storeContract('存储约定：PgFriendStore', async () => {
    await truncateAll(pool);
    const safety = new PgSafetyStore(pool);
    forget = async (_s, p) => { await deleteAccount(p); };
    return { store: new PgFriendStore(pool), people: pgPeople, block: (a, b) => safety.block(a, b, 0) };
  });

  it('并发：同一人同时发两个申请不会超过待处理上限；同意和屏蔽同时发生时屏蔽后一定不是好友；表约束', async () => {
    await truncateAll(pool);
    const store = new PgFriendStore(pool), safety: SafetyStore = new PgSafetyStore(pool);
    const L: FriendLimits = { ...DEFAULT_FRIEND_LIMITS, maxPending: 1 };
    const [a, b, c] = await pgPeople(3);
    const both = await Promise.all([store.request(a!, b!, 1, L), store.request(a!, c!, 1, L)]);
    expect(both.sort()).toEqual(['pending_limit', 'requested']);

    for (let round = 0; round < 5; round++) {
      const [x, y] = await pgPeople(2);
      expect(await store.request(x!, y!, 1, DEFAULT_FRIEND_LIMITS)).toBe('requested');
      await Promise.all([store.accept(y!, x!, 2, DEFAULT_FRIEND_LIMITS), safety.block(x!, y!, 2)]);
      expect(await store.friendIds(x!)).toEqual([]);
      expect(await store.friendIds(y!)).toEqual([]);
      expect((await pool.query('SELECT count(*)::int AS n FROM parcel_friend_requests WHERE from_id = $1', [x])).rows[0].n).toBe(0);
    }
    await expect(pool.query('INSERT INTO parcel_friends (player_id, friend_id, created_at) VALUES ($1, $1, 0)', [a])).rejects.toThrow();
    await expect(pool.query('INSERT INTO parcel_friend_requests (from_id, to_id, created_at) VALUES ($1, $1, 0)', [a])).rejects.toThrow();
  });

  it('删号随 players 级联：好友两行、申请、拒绝记录、每天的计数', async () => {
    await truncateAll(pool);
    const store = new PgFriendStore(pool);
    const [a, b, c, d] = await pgPeople(4);
    await store.request(a!, b!, 1, DEFAULT_FRIEND_LIMITS); await store.accept(b!, a!, 1, DEFAULT_FRIEND_LIMITS);
    await store.request(a!, c!, 1, DEFAULT_FRIEND_LIMITS); await store.decline(c!, a!, 1, DEFAULT_FRIEND_LIMITS);   // 被拒绝的申请留着
    expect(await store.request(d!, a!, 1, DEFAULT_FRIEND_LIMITS)).toBe('requested');
    await deleteAccount(a!);
    for (const table of ['parcel_friends', 'parcel_friend_requests', 'parcel_friend_declines'])
      expect((await pool.query(`SELECT count(*)::int AS n FROM ${table}`)).rows[0].n, table).toBe(0);
    expect((await pool.query('SELECT player_id FROM parcel_friend_quota')).rows.map(r => r.player_id)).toEqual([d]);
  });
});
