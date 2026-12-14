/**
 * 动态农场联机房间（C-326）：码头、驿站复用 P0 的房间服务，身份是动态农场的登录 token，名牌是昵称。
 * 前半段用桩身份直接挂 registerParcelOnline（分层、复查、钓鱼广播、前向兼容）；后半段走 buildApp 的真实账号
 * （昵称、游客和失效 token 被拒、登出断开、房间不写存档）。
 */
import Fastify, { type FastifyInstance } from 'fastify';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { WebSocket } from 'ws';
import { buildApp } from '../../src/http/app.js';
import { parseNameBlocklist, type NameBlocklist } from '../../src/accounts/name_filter.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { newInstallKey } from '../../src/http/auth.js';
import type { PlayerRow } from '../../src/http/store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { plotFor } from '../../src/http/app.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelStore } from '../../src/parcels/store.js';
import { BASE_ACTIONS, DEFAULT_FARM_ROOM, loadParcelOnline, ONLINE_PATH, parcelOnlineFromEnv, parseParcelOnline, PRESENCE_PATH, registerParcelOnline, ROOM_KINDS, roomSpec,
  type ParcelOnlineConfig } from '../../src/parcels/online.js';
import { FRAME_HEADER, FRAME_MEMBER, P0_ACTIONS, snapshotFrame } from '../../src/p0/online/frame.js';
import { EMOTES, LIMITS, publicPlayer } from '../../src/p0/online/hub.js';
import type { ParcelSafety } from '../../src/parcels/safety.js';
import { OutpostRooms } from '../../src/p0/online/rooms.js';
import { AppearanceCatalog } from '../../src/p0/online/appearance.js';
import { WardrobeCatalog } from '../../src/parcels/wardrobe.js';
import { ChatFilter, defaultChatBlocklist } from '../../src/parcels/chat_filter.js';
import { ChatGuard, MemoryChatMuteStore } from '../../src/parcels/chat_safety.js';
import { MemorySafetyStore, SAFETY_PATHS } from '../../src/parcels/safety.js';
import { CHAT_TERMS_PATH, ChatTerms, MemoryChatTermsStore, TERMS_REQUIRED } from '../../src/parcels/chat_terms.js';
import { AGE_GATE, AGE_PATH, MemoryAgeStore, type AgeStore } from '../../src/parcels/age.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const PIER = 'df-pier:aquatic_park', POST = 'df-post:washington_square';
const config = loadParcelOnline(DEFAULT_CONTENT_DIR);

let app: FastifyInstance | undefined;
const sockets: WebSocket[] = [];
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
});

interface Client { ws: WebSocket; json: Record<string, any>[]; frames: Buffer[]; closed?: { code: number; reason: string } }
function connect(port: number, token?: string): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}${ONLINE_PATH}`, { headers: token ? { authorization: `Bearer ${token}` } : {} });
  sockets.push(ws);
  const client: Client = { ws, json: [], frames: [] };
  ws.on('message', (data, binary) => binary ? client.frames.push(data as Buffer) : client.json.push(JSON.parse(String(data))));
  ws.on('close', (code, reason) => client.closed = { code, reason: String(reason) });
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
const msg = (c: Client, t: string, from = 0, ok: (m: Record<string, any>) => boolean = () => true) =>
  () => c.json.slice(from).find(m => m.t === t && ok(m));
const send = (c: Client, m: object) => c.ws.send(JSON.stringify(m));
async function join(c: Client, outpost: string, extra: object = {}) {
  const from = c.json.length;
  send(c, { t: 'join', outpost, ...extra });
  return until(() => c.json.slice(from).find(m => m.t === 'joined' || m.t === 'error'));
}
function decode(frame: Buffer) {
  const n = frame.readUInt16LE(10);
  return Array.from({ length: n }, (_, i) => {
    const at = FRAME_HEADER + i * FRAME_MEMBER;
    return { id: frame.readUInt16LE(at), action: frame.readUInt8(at + 18) };
  });
}
const listen = async (a: FastifyInstance) => {
  const address = await a.listen({ port: 0, host: '127.0.0.1' });
  return Number(new URL(address).port);
};

/** 桩身份：token 就是 "tok-<玩家>"，昵称 "Name <玩家>"；revoked 里的 token 失效。 */
async function stubServer(over: Partial<ParcelOnlineConfig> = {}, recheckMs?: number, safety?: ParcelSafety, chat?: ChatGuard, terms?: ChatTerms,
  age?: { check(player: string): Promise<{ code: string } | null> }) {
  const revoked = new Set<string>();
  app = Fastify({ logger: false });
  const account = async (raw: string | undefined): Promise<PlayerRow | null> => {
    const token = raw?.startsWith('Bearer ') ? raw.slice(7) : '';
    return token.startsWith('tok-') && !revoked.has(token) ? { id: 'player-' + token.slice(4), install_key_hmac: '', user_id: 'u' } : null;
  };
  const online = registerParcelOnline(app, { config: { ...config, ...over }, account, recheckMs, safety, chat, terms, ...(age ? { age } : {}),
    nameOf: async p => p.id === 'player-noname' ? null : 'Name ' + p.id.slice(7),
    appearances: new AppearanceCatalog(path.join(ROOT, 'assets', 'avatar')) });
  return { port: await listen(app), revoked, online };
}

describe('房间表（dynamic_farm.json online）', () => {
  it('码头、驿站每房默认 12 人，连接上限 512；码头有钓鱼广播，驿站没有', () => {
    expect(config.max_connections).toBe(512);
    expect(config.rooms.map(r => [r.id, r.kind, r.capacity, r.fishing])).toEqual([[PIER, 'pier', 12, true], [POST, 'post', 12, false]]);
  });

  it('码头的框装得下码头模型 walk_polygon 的每个点（模型改了要跟着改）', () => {
    const tscn = readFileSync(path.join(ROOT, 'scenes', 'aquatic_park', 'aquatic_park_pier.tscn'), 'utf8');
    const raw = /metadata\/walk_polygon = PackedVector2Array\(([^)]*)\)/.exec(tscn)![1].split(',').map(Number);
    const [x0, x1, z0, z1] = config.rooms.find(r => r.id === PIER)!.bounds;
    for (let i = 0; i < raw.length; i += 2) {
      expect(raw[i]).toBeGreaterThanOrEqual(x0); expect(raw[i]).toBeLessThanOrEqual(x1);
      expect(raw[i + 1]).toBeGreaterThanOrEqual(z0); expect(raw[i + 1]).toBeLessThanOrEqual(z1);
    }
  });

  it('驿站的范围照 P0 Travel Post（parcel_outpost.gd 用的 sh_post_1），座位是动态农场锚点文件里的打包小凳（C-328）', () => {
    const p0 = JSON.parse(readFileSync(path.join(ROOT, 'assets', 'p0', 'p0_outposts.json'), 'utf8')).outposts
      .find((o: { id: string; anchors: string }) => o.id === 'sh_post_1');
    const post = config.rooms.find(r => r.id === POST)!;
    expect(post.bounds).toEqual(p0.bounds);
    // P0 自己的 Travel Post 没有座位；动态农场的驿站多一张小凳，锚点在同一个套件锚点文件里，位置在可走范围内
    expect(p0.seats).toEqual([]);
    expect(post.seats).toEqual(['seat_stool_1']);
    // 小凳的锚点在动态农场自己的锚点文件里（parcel_outpost.gd SEAT_ANCHORS），P0 共用的 post.anchors.json 不动
    const anchors = JSON.parse(readFileSync(path.join(ROOT, 'assets', 'dynamic_farm', 'washington_square', 'seats.anchors.json'), 'utf8'))
      .anchors as { name: string; position: [number, number, number] }[];
    expect(anchors.map(a => a.name)).toEqual(post.seats);
    for (const seat of post.seats) {
      const a = anchors.find(x => x.name === seat)!;
      expect(a).toBeDefined();
      const [x0, x1, z0, z1] = post.bounds;
      expect(a.position[0]).toBeGreaterThanOrEqual(x0); expect(a.position[0]).toBeLessThanOrEqual(x1);
      expect(a.position[2]).toBeGreaterThanOrEqual(z0); expect(a.position[2]).toBeLessThanOrEqual(z1);
    }
  });

  it('格式不对就不启动：人数越界、编号和种类对不上、框反了、重复编号、连接上限越界', () => {
    const room = { id: PIER, kind: 'pier', capacity: 12, bounds: [0, 1, 0, 1], seats: [] };
    expect(() => parseParcelOnline(undefined)).toThrow(/online/);
    expect(() => parseParcelOnline({ max_connections: 512, rooms: [{ ...room, capacity: 0 }] })).toThrow(/capacity/);
    expect(() => parseParcelOnline({ max_connections: 512, rooms: [{ ...room, capacity: 65 }] })).toThrow(/capacity/);
    expect(() => parseParcelOnline({ max_connections: 512, rooms: [{ ...room, kind: 'post' }] })).toThrow(/kind/);
    expect(() => parseParcelOnline({ max_connections: 512, rooms: [{ ...room, bounds: [1, 0, 0, 1] }] })).toThrow(/bounds/);
    expect(() => parseParcelOnline({ max_connections: 512, rooms: [room, room] })).toThrow(/重复/);
    expect(() => parseParcelOnline({ max_connections: 0, rooms: [room] })).toThrow(/max_connections/);
    expect(() => parseParcelOnline({ max_connections: 512, rooms: [{ ...room, id: 'df-farm:p-1' }] })).toThrow(/id/);
    expect(parseParcelOnline({ max_connections: 8, rooms: [{ ...room, capacity: 3 }] }).rooms[0]).toMatchObject({ capacity: 3, fishing: false });
  });

  it('PARCEL_ONLINE：不设或 1 开，0 关，别的值拒绝启动', () => {
    expect(parcelOnlineFromEnv({})).toBe(true);
    expect(parcelOnlineFromEnv({ PARCEL_ONLINE: '1' })).toBe(true);
    expect(parcelOnlineFromEnv({ PARCEL_ONLINE: '0' })).toBe(false);
    expect(parcelOnlineFromEnv({ PARCEL_ONLINE: 'off' })).toBeNull();
  });

  it('每层满 12 人，第 13 人进第 2 层；人数改配置就生效', () => {
    const rooms = new OutpostRooms(config.rooms.map(roomSpec));
    for (let i = 1; i <= 12; i++) expect(rooms.join('p' + i, PIER).room).toBe(1);
    expect(rooms.join('p13', PIER)).toMatchObject({ room: 2, capacity: 12 });
    expect(rooms.presence()[PIER]).toEqual({ online: 13, rooms: 2 });
    const eight = new OutpostRooms(parseParcelOnline({ ...config, rooms: config.rooms.map(r => ({ ...r, capacity: 8 })) }).rooms.map(roomSpec));
    for (let i = 1; i <= 8; i++) eight.join('p' + i, POST);
    expect(eight.join('p9', POST).room).toBe(2);
  });

  it('前向兼容（C-305 §2.4）：表外的动作对只认得前 n 个的客户端发 idle，不截成最后一项', () => {
    expect(BASE_ACTIONS).toBe(16);
    expect(P0_ACTIONS[BASE_ACTIONS - 1]).toBe('sit');
    const m = { player: 'a', outpost: PIER, room: 1, layout: '', id: 1, x: 0, z: 0, yaw: 0, action: 'sit', seat: '', seq: 0, at: 0 };
    expect(decode(snapshotFrame(1, 1, [m]))[0].action).toBe(P0_ACTIONS.indexOf('sit'));
    expect(decode(snapshotFrame(1, 1, [m], P0_ACTIONS.length - 1))[0].action).toBe(0);
  });
});

describe('房间服务（桩身份）', () => {
  it('没有 token 或 token 无效：401，不升级', async () => {
    const { port } = await stubServer();
    await expect(connect(port)).rejects.toThrow('HTTP 401');
    await expect(connect(port, 'nope')).rejects.toThrow('HTTP 401');
  });

  it('名单带昵称和单向句柄，不带账号编号或 token；没设昵称就不带 name', async () => {
    const { port } = await stubServer();
    const a = await connect(port, 'tok-alice'), b = await connect(port, 'tok-noname');
    await join(a, PIER, { at: [5, 5] });
    await join(b, PIER, { at: [6, 5] });
    const roster = await until(msg(b, 'roster'));
    const alice = roster.members.find((m: { player: string }) => m.player === publicPlayer('player-alice'));
    expect(alice).toMatchObject({ name: 'Name alice' });
    const peer = await until(msg(a, 'peer'));
    expect(peer.member.player).toBe(publicPlayer('player-noname'));
    expect(peer.member).not.toHaveProperty('name');
    await new Promise(r => setTimeout(r, 150));
    for (const c of [a, b]) {
      const text = JSON.stringify(c.json);
      expect(text).not.toMatch(/player-(alice|noname)|tok-/);
      for (const f of c.frames) expect(f.includes(Buffer.from('player-'))).toBe(false);
    }
  });

  it('改昵称（C-396）：同房的人马上收到带新昵称的 peer，不用重连；别的房间、本人不收；昵称没变不发', async () => {
    const { port, online } = await stubServer();
    const a = await connect(port, 'tok-alice'), b = await connect(port, 'tok-bob'), c = await connect(port, 'tok-carol');
    await join(a, PIER, { at: [5, 5] });
    await join(b, PIER, { at: [6, 5] });
    await join(c, POST);
    await until(msg(a, 'peer'));
    const [fa, fb, fc] = [a.json.length, b.json.length, c.json.length];
    online.renamed('player-alice', 'Alicia');
    const peer = await until(msg(b, 'peer', fb));
    expect(peer.member).toMatchObject({ player: publicPlayer('player-alice'), name: 'Alicia' });
    expect(peer.count).toBe(2);
    online.renamed('player-alice', 'Alicia');
    online.renamed('player-nobody', 'Ghost');
    await new Promise(r => setTimeout(r, 150));
    expect(b.json.slice(fb).filter(m => m.t === 'peer')).toHaveLength(1);
    expect(a.json.slice(fa).some(m => m.t === 'peer')).toBe(false);
    expect(c.json.slice(fc).some(m => m.t === 'peer')).toBe(false);
    // 之后进来的人在名单里看到的也是新昵称
    const d = await connect(port, 'tok-dave');
    await join(d, PIER, { at: [7, 5] });
    const roster = await until(msg(d, 'roster'));
    expect(roster.members.find((m: { player: string }) => m.player === publicPlayer('player-alice'))).toMatchObject({ name: 'Alicia' });
  });

  it('每层满了开下一层（配置成 2 人）：第 3 人进第 2 层，和前两人互不可见；在线人数各层合计', async () => {
    const { port } = await stubServer({ rooms: config.rooms.map(r => ({ ...r, capacity: 2 })) });
    const [a, b, c] = await Promise.all(['a1', 'b1', 'c1'].map(n => connect(port, 'tok-' + n)));
    expect((await join(a, POST)).room).toBe(1);
    expect((await join(b, POST)).room).toBe(1);
    expect(await join(c, POST)).toMatchObject({ t: 'joined', room: 2, capacity: 2 });
    expect((await until(msg(c, 'roster'))).count).toBe(1);
    const res = await app!.inject({ method: 'GET', url: PRESENCE_PATH });
    expect(res.json().rooms[POST]).toEqual({ online: 3, rooms: 2 });
    expect(res.json().rooms[PIER]).toEqual({ online: 0, rooms: 0 });
  });

  it('驿站坐下（C-328）：小凳一人一座，同房的人看到他坐着；别人再坐回 SEAT_TAKEN；站起后能坐', async () => {
    const { port } = await stubServer();
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
    const ja = await join(a, POST, { at: [0.6, 2.4] });   // 走到小凳边上（SEAT_REACH_M 3 米内）
    const jb = await join(b, POST, { at: [0.2, 2.0] });
    send(a, { t: 'act', seq: 1, epoch: ja.epoch, action: 'sit', node: 'seat_stool_1', at: [1.05, 2.6] });
    expect(await until(msg(a, 'result', 0, m => m.seq === 1))).toMatchObject({ ok: true });
    expect(await until(msg(b, 'seat', 0, m => m.seat === 'seat_stool_1'))).toMatchObject({ id: ja.self });
    const sit = P0_ACTIONS.indexOf('sit');
    await until(() => b.frames.map(decode).flat().some(m => m.id === ja.self && m.action === sit));
    send(b, { t: 'act', seq: 1, epoch: jb.epoch, action: 'sit', node: 'seat_stool_1', at: [1.05, 2.6] });
    expect(await until(msg(b, 'result', 0, m => m.seq === 1))).toMatchObject({ ok: false, code: 'SEAT_TAKEN' });
    send(b, { t: 'act', seq: 2, epoch: jb.epoch, action: 'sit', node: 'seat_table1_1' });
    expect(await until(msg(b, 'result', 0, m => m.seq === 2))).toMatchObject({ ok: false, code: 'NO_SEAT' });
    send(a, { t: 'act', seq: 2, epoch: ja.epoch, action: 'stand' });
    await until(msg(b, 'seat', 0, m => m.id === ja.self && m.seat === ''));
    send(b, { t: 'act', seq: 3, epoch: jb.epoch, action: 'sit', node: 'seat_stool_1', at: [1.05, 2.6] });
    expect(await until(msg(b, 'result', 0, m => m.seq === 3))).toMatchObject({ ok: true });
  });

  it('断线重连（C-328）：断开后 60 秒内再连，回到原来那一层（rejoined），同层的人看到他回来', async () => {
    const { port } = await stubServer({ rooms: config.rooms.map(r => ({ ...r, capacity: 2 })) });
    const [a, b, c] = await Promise.all(['a1', 'b1', 'c1'].map(n => connect(port, 'tok-' + n)));
    await join(a, POST);
    await join(b, POST);
    expect((await join(c, POST)).room).toBe(2);
    const fromA = a.json.length;
    c.ws.terminate();
    for (let i = 0; i < 300 && (await app!.inject({ method: 'GET', url: PRESENCE_PATH })).json().rooms[POST].online !== 2; i++)
      await new Promise(r => setTimeout(r, 10));
    const again = await connect(port, 'tok-c1');
    expect(await join(again, POST)).toMatchObject({ t: 'joined', room: 2, rejoined: true });
    expect(a.json.slice(fromA).some(m => m.t === 'peer')).toBe(false);   // 第 1 层的人看不到第 2 层的他
  });

  it('不认识的房间编号（Journey 的、P0 的）：UNKNOWN_OUTPOST', async () => {
    const { port } = await stubServer();
    const a = await connect(port, 'tok-a');
    expect(await join(a, 'sh_post_1')).toMatchObject({ t: 'error', code: 'UNKNOWN_OUTPOST' });
    expect(await join(a, 'pond:sh_pond_1')).toMatchObject({ t: 'error', code: 'UNKNOWN_OUTPOST' });
  });

  it('码头的钓鱼动作广播给同房的人；驿站没有', async () => {
    const { port } = await stubServer();
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
    const ja = await join(a, PIER, { at: [5, 2] });
    await join(b, PIER, { at: [6, 2] });
    send(a, { t: 'fish', epoch: ja.epoch, phase: 'casting', target: [40, 40] });   // 落点收回框内
    const line = (await until(msg(b, 'fishing', 0, m => m.members.length === 1))).members[0];
    expect(line).toMatchObject({ phase: 'casting', target: [17.6, 10.5] });
    const c = await connect(port, 'tok-c'), d = await connect(port, 'tok-d');
    const jc = await join(c, POST);
    await join(d, POST);
    send(c, { t: 'fish', epoch: jc.epoch, phase: 'casting', target: [1, 1] });
    await new Promise(r => setTimeout(r, 700));
    expect(d.json.some(m => m.t === 'fishing')).toBe(false);
  });

  it('前向兼容：join 写了 actions: 3 的客户端，看别人表外的动作（labour_sow 是第 3 个）是 idle；没写的照常', async () => {
    const { port } = await stubServer();
    const a = await connect(port, 'tok-a'), old = await connect(port, 'tok-old'), now = await connect(port, 'tok-now');
    const ja = await join(a, PIER, { at: [5, 2] });
    await join(old, PIER, { at: [6, 2], actions: 3 });
    await join(now, PIER, { at: [7, 2] });
    send(a, { t: 'input', epoch: ja.epoch, seq: 1, x: 5, z: 2, yaw: 0, action: 'labour_sow' });
    const sow = P0_ACTIONS.indexOf('labour_sow');
    const actionsOf = (c: Client) => c.frames.map(decode).flat().filter(m => m.id === ja.self).map(m => m.action);
    await until(() => actionsOf(now).includes(sow));
    await new Promise(r => setTimeout(r, 250));
    expect(actionsOf(old).length).toBeGreaterThan(0);
    expect(actionsOf(old).every(action => action === 0)).toBe(true);
    send(old, { t: 'join', outpost: PIER, actions: 0 });
    await until(() => old.closed);
    expect(old.closed?.reason).toBe('SCHEMA');
  });

  describe('固定表情（C-394）', () => {
    const ALL = [...EMOTES];
    const emotes = (c: Client) => c.json.filter(m => m.t === 'emote');
    const quiet = () => new Promise(r => setTimeout(r, 250));

    it('发给同一层里写了 emotes 的人（带对方的 epoch 和发送者编号），不回给自己；0.4.8 那样没写的收不到消息，帧里动作仍是 idle', async () => {
      const { port } = await stubServer();
      const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), old = await connect(port, 'tok-old'), post = await connect(port, 'tok-p');
      const ja = await join(a, PIER, { at: [5, 2], emotes: ALL });
      const jb = await join(b, PIER, { at: [6, 2], emotes: ALL });
      await join(old, PIER, { at: [7, 2] });   // 0.4.8：join 里既没有 actions 也没有 emotes
      await join(post, POST, { emotes: ALL });
      send(a, { t: 'input', epoch: ja.epoch, seq: 1, x: 5, z: 2, yaw: 0, action: 'idle' });
      send(a, { t: 'emote', epoch: ja.epoch, emote: 'heart' });
      expect(await until(msg(b, 'emote'))).toEqual({ t: 'emote', epoch: jb.epoch, id: ja.self, emote: 'heart' });
      await quiet();
      expect(emotes(a)).toEqual([]);
      expect(emotes(old)).toEqual([]);
      expect(emotes(post)).toEqual([]);
      // 旧客户端看发送者的动作：一直是 idle（0），没有被截成最后一项 fishing_reel
      const actionsOf = (c: Client) => c.frames.map(decode).flat().filter(m => m.id === ja.self).map(m => m.action);
      expect(actionsOf(old).length).toBeGreaterThan(0);
      expect(actionsOf(old).every(action => action === 0)).toBe(true);
    });

    it('只发对方认得的表情：join 只写了 wave 的人收不到 heart；服务端不认得的种类不转发，连接留着', async () => {
      const { port } = await stubServer();
      const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), c = await connect(port, 'tok-c');
      const ja = await join(a, PIER, { emotes: ALL });
      await join(b, PIER, { emotes: ['wave', 'dance'] });
      await join(c, PIER, { emotes: ALL });
      send(a, { t: 'emote', epoch: ja.epoch, emote: 'dance' });
      await quiet();
      expect(emotes(c)).toEqual([]);
      send(a, { t: 'emote', epoch: ja.epoch, emote: 'heart' });
      await until(msg(c, 'emote'));
      await quiet();
      expect(emotes(b)).toEqual([]);
      expect(a.closed).toBeUndefined();
    });

    it(`同一个人 ${LIMITS.emote_ms} ms 内只算一次（客户端自己冷却 3 秒）；过了再发照常`, async () => {
      const { port } = await stubServer();
      const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
      const ja = await join(a, PIER, { emotes: ALL });
      await join(b, PIER, { emotes: ALL });
      const was = LIMITS.emote_ms;
      LIMITS.emote_ms = 400;
      try {
        send(a, { t: 'emote', epoch: ja.epoch, emote: 'wave' });
        send(a, { t: 'emote', epoch: ja.epoch, emote: 'laugh' });
        await until(msg(b, 'emote'));
        await quiet();
        expect(emotes(b).map(m => m.emote)).toEqual(['wave']);
        await new Promise(r => setTimeout(r, 250));
        send(a, { t: 'emote', epoch: ja.epoch, emote: 'laugh' });
        await until(() => emotes(b).length === 2 || undefined);
        expect(emotes(b).map(m => m.emote)).toEqual(['wave', 'laugh']);
      } finally { LIMITS.emote_ms = was; }
    });

    it('旧 epoch、没进房间的不发；emote 不是字符串、emotes 格式不对断开 SCHEMA', async () => {
      const { port } = await stubServer();
      const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
      const ja = await join(a, PIER, { emotes: ALL });
      await join(b, PIER, { emotes: ALL });
      send(a, { t: 'emote', epoch: ja.epoch + 1, emote: 'wave' });
      const lone = await connect(port, 'tok-lone');
      send(lone, { t: 'emote', epoch: 0, emote: 'wave' });
      await quiet();
      expect(emotes(b)).toEqual([]);
      send(a, { t: 'emote', epoch: ja.epoch, emote: 3 });
      await until(() => a.closed);
      expect(a.closed?.reason).toBe('SCHEMA');
      send(b, { t: 'join', outpost: PIER, emotes: 'wave' });
      await until(() => b.closed);
      expect(b.closed?.reason).toBe('SCHEMA');
      const c = await connect(port, 'tok-c');
      send(c, { t: 'join', outpost: PIER, emotes: Array(17).fill('wave') });
      await until(() => c.closed);
      expect(c.closed?.reason).toBe('SCHEMA');
    });

    it('屏蔽了的两个人互相收不到对方的表情（C-330）', async () => {
      const safety = { load: async () => {}, attach: () => {},
        hides: (x: string, y: string) => [x, y].sort().join() === 'player-a,player-b' } as unknown as ParcelSafety;
      const { port } = await stubServer({}, undefined, safety);
      const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), c = await connect(port, 'tok-c');
      const ja = await join(a, PIER, { emotes: ALL });
      await join(b, PIER, { emotes: ALL });
      await join(c, PIER, { emotes: ALL });
      send(a, { t: 'emote', epoch: ja.epoch, emote: 'heart' });
      await until(msg(c, 'emote'));
      await quiet();
      expect(emotes(b)).toEqual([]);
    });
  });

  it('每 60 秒复查 token（这里 50 ms）：失效就断开 4003，房间里的人看到他离开', async () => {
    const { port, revoked } = await stubServer({}, 50);
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
    await join(a, PIER);
    await join(b, PIER);
    await new Promise(r => setTimeout(r, 200));
    expect(a.closed).toBeUndefined();
    revoked.add('tok-a');
    await until(() => a.closed);
    expect(a.closed).toEqual({ code: 4003, reason: 'UNAUTHENTICATED' });
    expect((await until(msg(b, 'left'))).count).toBe(1);
  });

  it('同一个账号再连：旧连接 SESSION_REPLACED；closePlayer 断开这个人', async () => {
    const { port, online } = await stubServer();
    const a1 = await connect(port, 'tok-a');
    await join(a1, PIER);
    const a2 = await connect(port, 'tok-a');
    await until(() => a1.closed);
    expect(a1.closed?.code).toBe(4001);
    await join(a2, PIER);
    online.closePlayer('player-a');
    await until(() => a2.closed);
    expect(a2.closed?.code).toBe(4003);
    expect(online.rooms.presence()[PIER].online).toBe(0);
  });

  it('连接上限（配置成 1）：多出的回 503', async () => {
    const { port } = await stubServer({ max_connections: 1 });
    await connect(port, 'tok-a');
    await expect(connect(port, 'tok-b')).rejects.toThrow('HTTP 503');
  });
});

describe('房间公共频道（SEN-C-529，桩身份）', () => {
  /** C-521 的发言关口，词表和默认值照正式服。 */
  const guard = (mutes = new MemoryChatMuteStore()) => new ChatGuard({ filter: new ChatFilter(defaultChatBlocklist()), mutes, now: Date.now });
  const said = (c: Client) => c.json.filter(m => m.t === 'said');
  const results = (c: Client) => c.json.filter(m => m.t === 'say_result');
  const quiet = () => new Promise(r => setTimeout(r, 250));
  /** 发一句，等回来的 say_result。 */
  async function say(c: Client, epoch: number, text: unknown, nonce?: string | number) {
    const from = results(c).length;
    send(c, { t: 'say', epoch, text, ...(nonce !== undefined ? { nonce } : {}) });
    return until(() => results(c)[from]);
  }

  it('房间表：码头、驿站、农场都开频道（SEN-C-827：不写就开，写 false 才关）；开关不是 true / false 就不启动', () => {
    expect(config.rooms.map(r => [r.id, r.chat])).toEqual([[PIER, true], [POST, true]]);
    expect(config.farm?.chat).toBe(true);
    expect(DEFAULT_FARM_ROOM.chat).toBe(true);
    const room = { id: PIER, kind: 'pier', capacity: 12, bounds: [0, 1, 0, 1], seats: [] };
    const plain = parseParcelOnline({ max_connections: 8, rooms: [room], farm: { visitors: 8, bounds: [0, 1, 0, 1] } });
    expect([plain.rooms[0]!.chat, plain.farm?.chat]).toEqual([true, true]);
    expect(parseParcelOnline({ max_connections: 8, rooms: [room] }).farm?.chat).toBe(true);
    const off = parseParcelOnline({ max_connections: 8, rooms: [{ ...room, chat: false }], farm: { visitors: 8, bounds: [0, 1, 0, 1], chat: false } });
    expect([off.rooms[0]!.chat, off.farm?.chat]).toEqual([false, false]);
    expect(() => parseParcelOnline({ max_connections: 8, rooms: [{ ...room, chat: 1 }] })).toThrow(/chat/);
    expect(() => parseParcelOnline({ max_connections: 8, rooms: [room], farm: { visitors: 8, bounds: [0, 1, 0, 1], chat: 'yes' } })).toThrow(/farm\.chat/);
  });

  it('SEN-C-827：场景种类只在 ROOM_KINDS 登记一处：编号前缀、校验、P0 role 都从它来；没登记的种类不启动', () => {
    expect(ROOM_KINDS).toEqual({ pier: 'pier', post: 'post' });
    for (const [kind, role] of Object.entries(ROOM_KINDS)) {
      const parsed = parseParcelOnline({ max_connections: 8, rooms: [{ id: `df-${kind}:x`, kind, capacity: 4, bounds: [0, 1, 0, 1] }] }).rooms[0]!;
      expect([parsed.kind, parsed.chat, roomSpec(parsed).role]).toEqual([kind, true, role]);
    }
    expect(() => parseParcelOnline({ max_connections: 8, rooms: [{ id: 'df-mine:x', kind: 'mine', capacity: 4, bounds: [0, 1, 0, 1] }] })).toThrow(/rooms\[0\]\.id/);
  });

  it('同一层写了 chat 的人都收到（带各自的 epoch、说话人编号、消息编号），发的人也收到；没写 chat 的旧客户端、别的层、别的房间收不到', async () => {
    const { port } = await stubServer({ rooms: config.rooms.map(r => ({ ...r, capacity: 3 })) }, undefined, undefined, guard());
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), old = await connect(port, 'tok-old');
    const d = await connect(port, 'tok-d'), post = await connect(port, 'tok-p');
    const ja = await join(a, PIER, { chat: 1 }), jb = await join(b, PIER, { chat: 1 });
    const jo = await join(old, PIER, { emotes: [...EMOTES] });   // 0.4.8 和频道之前的版本：join 里没有 chat
    const jd = await join(d, PIER, { chat: 1 });
    await join(post, POST, { chat: 1 });
    expect([ja.room, jb.room, jo.room, jd.room]).toEqual([1, 1, 1, 2]);
    expect(ja.chat).toBe(true);
    expect(jo).not.toHaveProperty('chat');
    expect(await say(a, ja.epoch, '  hi\n  there ', 'n1')).toEqual({ t: 'say_result', nonce: 'n1', ok: true, msg: expect.any(Number) });
    const line = await until(() => said(b)[0]);
    expect(line).toEqual({ t: 'said', epoch: jb.epoch, id: ja.self, msg: results(a)[0]!.msg, text: 'hi there', at: expect.any(Number) });
    expect(await until(() => said(a)[0])).toEqual({ ...line, epoch: ja.epoch });
    await quiet();
    expect(said(old)).toEqual([]);
    expect(said(d)).toEqual([]);
    expect(said(post)).toEqual([]);
    expect(old.closed).toBeUndefined();
    // 换层或换房间后再说：收的是新的那一层
    const jd2 = await join(d, PIER, { chat: 1 });
    expect(jd2.room).toBe(2);
    expect((await say(d, jd2.epoch, 'layer two', 7)).ok).toBe(true);
    await until(() => said(d)[0]);
    await quiet();
    expect(said(b)).toHaveLength(1);
    expect(results(d)[0]).toMatchObject({ nonce: 7, ok: true });
    // SEN-C-732：全角标点和全角字符原样发出去，收的人和发的人自己收到的都一样
    expect((await say(a, ja.epoch, '你好，测试！中文：OK？ＯＫ', 'n2')).ok).toBe(true);
    expect((await until(() => said(b)[1])).text).toBe('你好，测试！中文：OK？ＯＫ');
    expect((await until(() => said(a)[1])).text).toBe('你好，测试！中文：OK？ＯＫ');
  });

  it('屏蔽了的两个人互相收不到对方的发言（C-330），同层别人照常收到', async () => {
    const safety = { load: async () => {}, attach: () => {},
      hides: (x: string, y: string) => [x, y].sort().join() === 'player-a,player-b' } as unknown as ParcelSafety;
    const { port } = await stubServer({}, undefined, safety, guard());
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), c = await connect(port, 'tok-c');
    const ja = await join(a, PIER, { chat: 1 }), jb = await join(b, PIER, { chat: 1 });
    await join(c, PIER, { chat: 1 });
    expect((await say(a, ja.epoch, 'from a')).ok).toBe(true);
    expect((await say(b, jb.epoch, 'from b')).ok).toBe(true);
    await until(() => said(c).length === 2 || undefined);
    await quiet();
    expect(said(a).map(m => m.text)).toEqual(['from a']);
    expect(said(b).map(m => m.text)).toEqual(['from b']);
  });

  it('过滤、长短、限流、禁言都在发之前拦下，回原因；别人一条也收不到被拦的', async () => {
    const mutes = new MemoryChatMuteStore();
    const { port } = await stubServer({}, undefined, undefined, guard(mutes));
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), m = await connect(port, 'tok-m');
    const ja = await join(a, PIER, { chat: 1 }), jm = await join(m, PIER, { chat: 1 });
    await join(b, PIER, { chat: 1 });
    // 词表、链接：整句不发，不说原因
    expect(await say(a, ja.epoch, 'f u c k you')).toEqual({ t: 'say_result', ok: false, code: 'FILTERED' });
    expect(await say(a, ja.epoch, 'see www.example.com')).toEqual({ t: 'say_result', ok: false, code: 'FILTERED' });
    // 空的、太长的不占额度
    expect(await say(a, ja.epoch, '   ')).toMatchObject({ ok: false, code: 'EMPTY' });
    expect(await say(a, ja.epoch, 3)).toMatchObject({ ok: false, code: 'EMPTY' });
    expect(await say(a, ja.epoch, 'x'.repeat(201))).toMatchObject({ ok: false, code: 'TOO_LONG' });
    // 频道每 2 秒 1 条、最多攒 3 条：拦下的两条也算，第 3 条发出，第 4 条太快
    expect(await say(a, ja.epoch, 'hello')).toMatchObject({ ok: true });
    expect(await say(a, ja.epoch, 'hello again')).toEqual({ t: 'say_result', ok: false, code: 'TOO_FAST', retry_after: expect.any(Number) });
    // 禁言：马上生效，回解除时间
    const mutedUntil = Date.now() + 3_600_000;
    await mutes.mute({ player_id: 'player-m', muted_until: mutedUntil, reason: 'test', created_at: Date.now(), created_by: 'qa' });
    expect(await say(m, jm.epoch, 'can I talk')).toEqual({ t: 'say_result', ok: false, code: 'MUTED', until: mutedUntil });
    await mutes.unmute('player-m', Date.now());
    expect(await say(m, jm.epoch, 'can I talk')).toMatchObject({ ok: true });
    await until(() => said(b).length === 2 || undefined);
    await quiet();
    expect(said(b).map(x => x.text)).toEqual(['hello', 'can I talk']);
    expect(a.closed).toBeUndefined();
  });

  it('没进房间、旧 epoch：NOT_IN_ROOM；房间没开频道、join 没写 chat：CHAT_CLOSED；格式不对断开 SCHEMA', async () => {
    const { port } = await stubServer({ rooms: config.rooms.map(r => r.id === POST ? { ...r, chat: false } : r) }, undefined, undefined, guard());
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b'), old = await connect(port, 'tok-old');
    expect(await say(a, 0, 'hi')).toMatchObject({ ok: false, code: 'NOT_IN_ROOM' });
    const ja = await join(a, PIER, { chat: 1 });
    await join(b, PIER, { chat: 1 });
    expect(await say(a, ja.epoch + 1, 'hi')).toMatchObject({ ok: false, code: 'NOT_IN_ROOM' });
    const jo = await join(old, PIER);
    expect(await say(old, jo.epoch, 'hi')).toMatchObject({ ok: false, code: 'CHAT_CLOSED' });
    // chat: 0 关掉；不写 chat 的 join 沿用上一次
    const jp = await join(a, POST, { chat: 1 });
    expect(jp.chat).toBe(false);
    expect(await say(a, jp.epoch, 'hi')).toMatchObject({ ok: false, code: 'CHAT_CLOSED' });
    expect((await join(a, PIER)).chat).toBe(true);
    const off = await join(a, PIER, { chat: 0 });
    expect(off).not.toHaveProperty('chat');
    expect(await say(a, off.epoch, 'hi')).toMatchObject({ ok: false, code: 'CHAT_CLOSED' });
    await quiet();
    expect(said(b)).toEqual([]);
    send(b, { t: 'say', epoch: 1, text: 'hi', nonce: { x: 1 } });
    await until(() => b.closed);
    expect(b.closed?.reason).toBe('SCHEMA');
    send(old, { t: 'join', outpost: PIER, chat: 'yes' });
    await until(() => old.closed);
    expect(old.closed?.reason).toBe('SCHEMA');
  });

  it('SEN-C-568：被禁言的人进开着频道的房间，joined 带禁言到期时间；没写 chat、房间没开频道都不带；没禁言、解除后再进带 0（SEN-C-590）', async () => {
    const mutes = new MemoryChatMuteStore();
    const { port } = await stubServer({ rooms: config.rooms.map(r => r.id === POST ? { ...r, chat: false } : r) }, undefined, undefined, guard(mutes));
    const m = await connect(port, 'tok-m'), b = await connect(port, 'tok-b');
    const mutedUntil = Date.now() + 26 * 3_600_000;
    await mutes.mute({ player_id: 'player-m', muted_until: mutedUntil, reason: 'test', created_at: Date.now(), created_by: 'qa' });
    const jm = await join(m, PIER, { chat: 1 });
    expect(jm).toMatchObject({ t: 'joined', chat: true, muted_until: mutedUntil });
    const jb = await join(b, PIER, { chat: 1 });
    expect(jb.chat).toBe(true);
    expect(jb.muted_until).toBe(0);   // SEN-C-590：查过、没禁言，说 0（断线期间解除的客户端也清掉）
    // 服务端照样拒绝发言
    send(m, { t: 'say', epoch: jm.epoch, text: 'hi' });
    expect(await until(() => m.json.find(x => x.t === 'say_result'))).toEqual({ t: 'say_result', ok: false, code: 'MUTED', until: mutedUntil });
    // 房间没开频道、join 关掉频道：不带
    const jp = await join(m, POST, { chat: 1 });
    expect(jp.chat).toBe(false);
    expect(jp).not.toHaveProperty('muted_until');
    const off = await join(m, PIER, { chat: 0 });
    expect(off).not.toHaveProperty('chat');
    expect(off).not.toHaveProperty('muted_until');
    // 不写 chat 的 join 沿用上一次（这里是 0）；再写 1 又带上
    expect(await join(m, PIER, { chat: 1 })).toMatchObject({ muted_until: mutedUntil });
    await mutes.unmute('player-m', Date.now());
    const again = await join(m, PIER);
    expect(again.chat).toBe(true);
    expect(again.muted_until).toBe(0);
  });

  it('SEN-C-568：查禁言出错时照常进房（不带到期时间）；查的时候又发了 leave 或 join，以后发的为准', async () => {
    const mutes = new MemoryChatMuteStore();
    let fail = false, hold: Promise<void> | undefined;
    const active = mutes.active.bind(mutes);
    mutes.active = async (player, now) => {
      if (hold) await hold;
      if (fail) throw new Error('db down');
      return active(player, now);
    };
    const { port, online } = await stubServer({}, undefined, undefined, guard(mutes));
    const a = await connect(port, 'tok-a');
    await mutes.mute({ player_id: 'player-a', muted_until: Date.now() + 3_600_000, reason: 'test', created_at: Date.now(), created_by: 'qa' });
    fail = true;
    const ja = await join(a, PIER, { chat: 1 });
    expect(ja).toMatchObject({ t: 'joined', chat: true });
    expect(ja).not.toHaveProperty('muted_until');
    fail = false;
    // 查禁言的时候发了 leave：不再进房
    let release!: () => void;
    hold = new Promise(r => { release = r; });
    const from = a.json.length;
    send(a, { t: 'join', outpost: POST, chat: 1 });
    send(a, { t: 'leave' });
    await until(() => a.json.slice(from).find(x => x.t === 'departed'));
    release();
    hold = undefined;
    await quiet();
    expect(a.json.slice(from).filter(x => x.t === 'joined')).toEqual([]);
    expect(online.rooms.occupant('player-a')).toBeUndefined();
    // 先后两次 join 都在等：只进后一个
    hold = new Promise(r => { release = r; });
    const from2 = a.json.length;
    send(a, { t: 'join', outpost: PIER, chat: 1 });
    send(a, { t: 'join', outpost: POST, chat: 1 });
    await quiet();
    release();
    hold = undefined;
    await until(() => a.json.slice(from2).find(x => x.t === 'joined'));
    await quiet();
    expect(a.json.slice(from2).filter(x => x.t === 'joined').map(x => x.outpost)).toEqual([POST]);
    expect(online.rooms.occupant('player-a')?.outpost).toBe(POST);
  });

  it('SEN-C-782：进房时查年龄出错也不给频道（joined 回 chat: false，收不到同层的发言，发言回 ONLINE_UNAVAILABLE）；不声明 chat、房间没开频道时不查', async () => {
    const asked: string[] = [];
    let fail = true;
    const age = { check: async (player: string) => { asked.push(player); if (fail) throw new Error('db down'); return null; } };
    const { port } = await stubServer({ rooms: config.rooms.map(r => r.id === POST ? { ...r, chat: false } : r) }, undefined, undefined, guard(), undefined, age);
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
    const ja = await join(a, PIER, { chat: 1 });
    expect(ja).toMatchObject({ t: 'joined', chat: false });
    fail = false;
    const jb = await join(b, PIER, { chat: 1 });
    expect(jb).toMatchObject({ chat: true });
    expect(await say(a, ja.epoch, 'hi', 1)).toEqual({ t: 'say_result', nonce: 1, ok: false, code: 'ONLINE_UNAVAILABLE' });
    expect(await say(b, jb.epoch, 'hello', 2)).toMatchObject({ ok: true });
    await until(() => said(b).length === 1 || undefined);
    await quiet();
    expect(said(a)).toEqual([]);
    expect(asked).toEqual(['player-a', 'player-b', 'player-b']);   // b 的发言照 C-720 再查一次
    asked.length = 0;
    expect(await join(a, POST, { chat: 1 })).toMatchObject({ chat: false });
    expect(await join(a, PIER, { chat: 0 })).not.toHaveProperty('chat');
    expect(asked).toEqual([]);
    expect(await join(a, PIER, { chat: 1 })).toMatchObject({ chat: true });
    expect(asked).toEqual(['player-a']);
  });

  it('SEN-C-785：进房等年龄查询时正好被收回频道：查询回来（读的是收回之前的答案）也不覆盖收回，joined 回 chat: false、发言 AGE_GATE；下一次进房照新查的答案', async () => {
    let hold: Promise<void> | undefined, waiting = false;
    const no = new Set<string>();
    const age = { check: async (player: string) => {
      if (hold) { const h = hold; hold = undefined; waiting = true; await h; return null; }   // 读到的是收回之前的“过”
      return no.has(player) ? { code: 'AGE_GATE' } : null;
    } };
    const { port, online } = await stubServer({}, undefined, undefined, guard(), undefined, age);
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
    const jb = await join(b, PIER, { chat: 1 });
    expect(jb).toMatchObject({ chat: true });
    let release!: () => void;
    hold = new Promise(r => { release = r; });
    const from = a.json.length;
    send(a, { t: 'join', outpost: PIER, chat: 1 });
    await until(() => waiting || undefined);
    no.add('player-a');
    await online.ageAnswered('player-a', false);   // 查询还没回来时答成“没过”，收回频道
    release();
    const ja = await until(() => a.json.slice(from).find(x => x.t === 'joined'));
    expect(ja).toMatchObject({ chat: false });
    expect(await say(a, ja.epoch, 'hi', 1)).toEqual({ t: 'say_result', nonce: 1, ok: false, code: 'AGE_GATE' });
    expect(await say(b, jb.epoch, 'hello', 2)).toMatchObject({ ok: true });
    await until(() => said(b).length === 1 || undefined);
    await quiet();
    expect(said(a)).toEqual([]);
    // 下一次进房重新查（桩里改回“过”，看标记不会一直留着）
    no.delete('player-a');
    const again = await join(a, PIER, { chat: 1 });
    expect(again).toMatchObject({ chat: true });
    expect(await say(b, jb.epoch, 'again', 3)).toMatchObject({ ok: true });
    expect((await until(() => said(a)[0])).text).toBe('again');
  });

  it('没同意聊天条款（C-526，SEN-C-557）：回 TERMS_REQUIRED 和当前版本，别人收不到，也不占限流；同意以后照常发', async () => {
    const terms = new ChatTerms(new MemoryChatTermsStore(), { version: 2, url: '' });
    const { port } = await stubServer({}, undefined, undefined, guard(), terms);
    const a = await connect(port, 'tok-a'), b = await connect(port, 'tok-b');
    const ja = await join(a, PIER, { chat: 1 });
    await join(b, PIER, { chat: 1 });
    await terms.store.agree('player-b', 1, Date.now());   // 同意过旧版本也算没同意
    // 频道每 2 秒 1 条、最多攒 3 条：被条款拦下的 5 条不算
    for (let i = 0; i < 5; i++) expect(await say(a, ja.epoch, `hi ${i}`, i)).toEqual({ t: 'say_result', nonce: i, ok: false, code: TERMS_REQUIRED, version: 2 });
    expect(await say(b, 1, 'me too')).toMatchObject({ ok: false, code: TERMS_REQUIRED, version: 2 });
    await quiet();
    expect([...said(a), ...said(b)]).toEqual([]);
    expect(a.closed).toBeUndefined();
    await terms.agree('player-a', 2);
    expect(await say(a, ja.epoch, 'agreed now')).toMatchObject({ ok: true });
    expect((await until(() => said(b)[0])).text).toBe('agreed now');
  });

  it('没接发言关口（如 P0 的房间服务）：join 写了 chat 也不回频道开关，say 按不认识的消息断开', async () => {
    const { port } = await stubServer();
    const a = await connect(port, 'tok-a');
    const ja = await join(a, PIER, { chat: 1 });
    expect(ja).not.toHaveProperty('chat');
    send(a, { t: 'say', epoch: ja.epoch, text: 'hi' });
    await until(() => a.closed);
    expect(a.closed?.reason).toBe('SCHEMA');
  });
});

describe('动态农场服务里的房间（buildApp，真实账号）', () => {
  const content = loadContent(DEFAULT_CONTENT_DIR);
  const rules = loadParcelRules(DEFAULT_CONTENT_DIR);

  /** 记下地块存档的每一次写：房间服务一次都不该调用。 */
  function watched(inner: ParcelStore) {
    const writes: string[] = [];
    const proxy = new Proxy(inner, { get(target, key, recv) {
      const v = Reflect.get(target, key, recv);
      if (typeof v !== 'function') return v;
      return (...args: unknown[]) => { if (['claim', 'updateFarm', 'enter', 'abandon', 'reclaimIdle'].includes(String(key))) writes.push(String(key)); return v.apply(target, args); };
    } });
    return { proxy, writes };
  }

  async function real(over: { guestWrites?: boolean; parcelOnline?: ParcelOnlineConfig | undefined; nameBlocklist?: NameBlocklist;
    wardrobe?: WardrobeCatalog; debugCoins?: boolean; parcelSafety?: MemorySafetyStore; mutes?: MemoryChatMuteStore; friendsOn?: boolean;
    chatAgeGate?: boolean; ages?: AgeStore } = {}) {
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: Date.now, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
    const parcels = watched(new MemoryParcelStore(id => store.displayNameOf(id)));
    app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: Date.now, guestWrites: over.guestWrites,
      parcels: { store: parcels.proxy, rules, reselect: false, ...(over.wardrobe ? { wardrobe: over.wardrobe } : {}), debugCoins: over.debugCoins },
      parcelOnline: 'parcelOnline' in over ? over.parcelOnline : config, nameBlocklist: over.nameBlocklist,
      parcelSafety: over.parcelSafety, ...(over.mutes ? { chat: { mutes: over.mutes } } : {}), parcelFriendsOn: over.friendsOn,
      ...(over.chatAgeGate !== undefined ? { parcelChatAgeGate: over.chatAgeGate } : {}), ...(over.ages ? { parcelAges: over.ages } : {}) });
    const port = await listen(app);
    return { port, writes: parcels.writes };
  }
  let network = 0;
  /** age：报给服务端的年龄页答案（SEN-C-720，频道发言要“过”）；null 为不报。 */
  async function account(name: string, age: boolean | null = true): Promise<string> {
    const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `203.0.113.${++network}`,
      payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
    expect(res.statusCode).toBe(201);
    if (age !== null) await answerAge(res.json().token, age);
    return res.json().token;
  }
  const answerAge = async (token: string, ok: boolean) => (await app!.inject({ method: 'POST', url: AGE_PATH,
    headers: { authorization: `Bearer ${token}` }, payload: { ok } })).json();

  it('登录 token 进码头、驿站；别人名牌上是昵称；房间里走动、钓鱼都不写地块存档', async () => {
    const { port, writes } = await real();
    const ta = await account('Mallory'), tb = await account('Bob');
    const a = await connect(port, ta), b = await connect(port, tb);
    const ja = await join(a, PIER, { at: [5, 2] });
    await join(b, PIER, { at: [6, 2] });
    expect((await until(msg(a, 'peer'))).member).toMatchObject({ name: 'Bob' });
    const roster = await until(msg(b, 'roster'));
    expect(roster.members.map((m: { name?: string }) => m.name).sort()).toEqual(['Bob', 'Mallory']);
    expect(JSON.stringify([...a.json, ...b.json])).not.toContain(ta);
    send(a, { t: 'input', epoch: ja.epoch, seq: 1, x: 5.5, z: 2, yaw: 0, action: 'fishing_wait' });
    send(a, { t: 'fish', epoch: ja.epoch, phase: 'casting', target: [3, 9] });
    send(a, { t: 'fish', epoch: ja.epoch, phase: 'result', outcome: 'caught', fish_id: 'fish_bass' });
    await until(msg(b, 'fishing', 0, m => m.members[0]?.outcome === 'caught'));
    const post = await join(b, POST);
    expect(post).toMatchObject({ t: 'joined', outpost: POST, room: 1, capacity: 12 });
    expect(writes).toEqual([]);
  });

  it('改昵称（C-396）：保存成功后同房的人几秒内看到新昵称，不用重连；改名被拒（空、词表）时不发', async () => {
    const { port } = await real({ nameBlocklist: parseNameBlocklist('turnip\n') });
    const ta = await account('Mallory'), tb = await account('Bob');
    const a = await connect(port, ta), b = await connect(port, tb);
    await join(a, PIER, { at: [5, 2] });
    await join(b, PIER, { at: [6, 2] });
    await until(msg(a, 'peer', 0, m => m.member.name === 'Bob'));
    const from = a.json.length;
    const save = (name: string) => app!.inject({ method: 'PUT', url: '/v1/users/me/profile', headers: { authorization: `Bearer ${tb}` },
      payload: { display_name: name } });
    expect((await save('')).statusCode).toBe(400);
    expect((await save('Turnip')).json().code).toBe('NAME_NOT_ALLOWED');
    const ok = await save('Robert');
    expect(ok.statusCode).toBe(200);
    expect(ok.json().display_name).toBe('Robert');
    const peer = await until(msg(a, 'peer', from), 2000);
    expect(peer.member).toMatchObject({ name: 'Robert' });
    expect(a.json.slice(from).filter(m => m.t === 'peer').map(m => m.member.name)).toEqual(['Robert']);
    expect(b.closed).toBeUndefined();
    expect(JSON.stringify(a.json)).not.toContain(tb);
  });

  it('买过的装扮部件（SEN-C-509）：本人在房间里穿得上，同房的人看到；没买的人穿同一件被拒；连着房间时刚买的不用重连', async () => {
    const { port } = await real({ wardrobe: WardrobeCatalog.load(path.join(ROOT, 'assets', 'avatar')), debugCoins: true });
    const ta = await account('Mallory'), tb = await account('Bob');
    const auth = { authorization: `Bearer ${ta}` };
    // 测试批里的两件（dynamic_farm.json wardrobe.prices，SEN-C-503 定稿）：眼镜 glass18（60）、衣服 cloth2（150）
    expect(rules.wardrobe?.prices).toMatchObject({ glass18: 60, cloth2: 150 });
    expect((await app!.inject({ method: 'POST', url: '/v1/parcels/claim', headers: auth,
      payload: { dataset_version: 'sf-dynamic-farm-20261118-r4', parcel_id: 'p-3512001', center: [-122.4194, 37.7749] } })).statusCode).toBe(201);
    let version = (await app!.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: auth })).json().parcel.farm_version;
    const commands = async (list: object[]) => {
      const res = await app!.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: auth, payload: { base_version: version, commands: list } });
      expect(res.statusCode).toBe(200);
      version = res.json().parcel.farm_version;
    };
    await commands([{ type: 'debug_coins', amount: 1000 }, { type: 'buy', item: 'glass18', count: 1 }]);
    const look = (slots: Record<string, string>) => ({ version: 1, slots: { body: 'body00', eyes: 'eyes00', hairHat: 'hairhat0', cloth: 'cloth0', shoes: 'shoes0', ...slots } });
    // 握手时读到的已拥有：带着买过的眼镜进房
    const a = await connect(port, ta), b = await connect(port, tb);
    expect(await join(a, PIER, { at: [5, 2], appearance: look({ glass: 'glass18' }) })).toMatchObject({ t: 'joined' });
    await join(b, PIER, { at: [6, 2] });
    expect((await until(msg(b, 'roster'))).members.find((m: { name?: string }) => m.name === 'Mallory').appearance.slots.glass).toBe('glass18');
    // 没买的人：同一件进房、换装都被拒
    const c = await connect(port, await account('Carol'));
    expect(await join(c, POST, { appearance: look({ glass: 'glass18' }) })).toMatchObject({ t: 'error', code: 'APPEARANCE_INVALID' });
    expect(await join(c, POST)).toMatchObject({ t: 'joined' });
    let from = c.json.length;
    send(c, { t: 'appearance', appearance: look({ glass: 'glass18' }) });
    expect(await until(msg(c, 'error', from))).toMatchObject({ code: 'APPEARANCE_INVALID' });
    // 还没买的衣服：本人也穿不上；连着房间买下后马上能穿，同房的 Bob 收到新外观
    from = a.json.length;
    send(a, { t: 'appearance', appearance: look({ glass: 'glass18', cloth: 'cloth2' }) });
    expect(await until(msg(a, 'error', from))).toMatchObject({ code: 'APPEARANCE_INVALID' });
    await commands([{ type: 'buy', item: 'cloth2', count: 1 }]);
    await new Promise(r => setTimeout(r, LIMITS.appearance_ms));
    const seen = b.json.length;
    from = a.json.length;
    send(a, { t: 'appearance', appearance: look({ glass: 'glass18', cloth: 'cloth2' }) });
    expect(await until(msg(a, 'appearance_result', from))).toMatchObject({ ok: true });
    expect((await until(msg(b, 'peer', seen, m => m.member.name === 'Mallory'))).member.appearance.slots).toMatchObject({ glass: 'glass18', cloth: 'cloth2' });
  });

  /** 同意聊天条款（C-526）：没同意的发不了言。 */
  const agree = async (token: string) => expect((await app!.inject({ method: 'POST', url: CHAT_TERMS_PATH,
    headers: { authorization: `Bearer ${token}` }, payload: { version: 1 } })).statusCode).toBe(200);

  it('房间公共频道（SEN-C-529）：同层收到；举报从服务端记下的频道原文里取（只附两人的话，不收客户端的文字）；禁言马上生效', async () => {
    const safety = new MemorySafetyStore(), mutes = new MemoryChatMuteStore();
    // 房间频道跟好友开关走（SEN-C-654），开关关着的情况见 friends.test.ts
    const { port } = await real({ parcelSafety: safety, mutes, friendsOn: true });
    const tm = await account('Mallory'), tb = await account('Bob'), tc = await account('Carol');
    for (const t of [tm, tb, tc]) await agree(t);
    const m = await connect(port, tm), b = await connect(port, tb), c = await connect(port, tc);
    const jm = await join(m, PIER, { chat: 1 }), jb = await join(b, PIER, { chat: 1 }), jc = await join(c, PIER, { chat: 1 });
    expect([jm.chat, jb.chat, jc.chat]).toEqual([true, true, true]);
    const said = (x: Client) => x.json.filter(e => e.t === 'said');
    const say = async (x: Client, epoch: number, text: string) => {
      const from = x.json.filter(e => e.t === 'say_result').length;
      send(x, { t: 'say', epoch, text });
      return until(() => x.json.filter(e => e.t === 'say_result')[from]);
    };
    const one = await say(m, jm.epoch, 'first line'), carol = await say(c, jc.epoch, 'carol here'), two = await say(m, jm.epoch, 'second line');
    expect([one.ok, carol.ok, two.ok]).toEqual([true, true, true]);
    await until(() => said(b).length === 3 || undefined);
    expect(said(b).map(e => [e.id, e.msg, e.text])).toEqual([[jm.self, one.msg, 'first line'], [jc.self, carol.msg, 'carol here'], [jm.self, two.msg, 'second line']]);
    const report = (token: string, payload: object) =>
      app!.inject({ method: 'POST', url: SAFETY_PATHS.report, headers: { authorization: `Bearer ${token}` }, payload });
    // Bob 勾了第一句，还塞了 Carol 的一句和一段自己写的文字：只认被举报人和举报人的
    expect((await report(tb, { peer: jm.self, reason: 'offensive_message', messages: [one.msg, carol.msg], text: 'made up' })).json()).toEqual({ ok: true, already: false });
    // Carol 没勾：附 Mallory 最近说的几句，不带第三个人（Bob）的
    expect((await report(tc, { peer: jm.self, reason: 'harassment' })).statusCode).toBe(200);
    expect(safety.reports.map(r => [r.reason, r.context?.map(l => [l.from, l.text])])).toEqual([
      ['offensive_message', [['target', 'first line']]],
      ['harassment', [['target', 'first line'], ['target', 'second line']]],
    ]);
    // 第 3 个人以骚扰举报：自动禁言（C-521，SEN-Q-835 D3），Mallory 下一句就发不出去，同层收不到
    const td = await account('Dave');
    const d = await connect(port, td);
    await join(d, PIER, { chat: 1 });
    expect((await report(td, { peer: jm.self, reason: 'harassment' })).statusCode).toBe(200);
    // SEN-C-581：自动禁言写进去马上告诉她开着频道的房间连接（聊天条不等下一句被拒就锁上），别人收不到
    const pushed = await until(() => m.json.find(x => x.t === 'chat_mute'));
    expect(pushed).toEqual({ t: 'chat_mute', until: expect.any(Number) });
    const muted = await say(m, jm.epoch, 'third line');
    expect(muted).toMatchObject({ ok: false, code: 'MUTED', until: pushed.until });
    expect([b, c, d].flatMap(x => x.json.filter(e => e.t === 'chat_mute'))).toEqual([]);
    await new Promise(r => setTimeout(r, 250));
    expect(said(b)).toHaveLength(3);
    // SEN-C-568：再进房，joined 就带着这次禁言的到期时间；别人的带 0（SEN-C-590）
    expect(await join(m, PIER, { chat: 1 })).toMatchObject({ chat: true, muted_until: muted.until });
    expect(await join(b, PIER, { chat: 1 })).toMatchObject({ chat: true, muted_until: 0 });
  });

  it('房间公共频道没同意聊天条款（SEN-C-557）：回 TERMS_REQUIRED，同层收不到，举报也取不到这句；同意以后照常发', async () => {
    const safety = new MemorySafetyStore();
    const { port } = await real({ parcelSafety: safety, friendsOn: true });
    const tm = await account('Mallory'), tb = await account('Bob');
    await agree(tb);
    const m = await connect(port, tm), b = await connect(port, tb);
    const jm = await join(m, PIER, { chat: 1 });
    await join(b, PIER, { chat: 1 });
    const say = async (x: Client, epoch: number, text: string) => {
      const from = x.json.filter(e => e.t === 'say_result').length;
      send(x, { t: 'say', epoch, text });
      return until(() => x.json.filter(e => e.t === 'say_result')[from]);
    };
    expect(await say(m, jm.epoch, 'not yet')).toEqual({ t: 'say_result', ok: false, code: TERMS_REQUIRED, version: 1 });
    await new Promise(r => setTimeout(r, 250));
    expect(b.json.filter(e => e.t === 'said')).toEqual([]);
    await agree(tm);
    expect(await say(m, jm.epoch, 'now I can')).toMatchObject({ ok: true });
    expect((await until(() => b.json.find(e => e.t === 'said'))).text).toBe('now I can');
    expect((await app!.inject({ method: 'POST', url: SAFETY_PATHS.report, headers: { authorization: `Bearer ${tb}` },
      payload: { peer: jm.self, reason: 'offensive_message' } })).json()).toEqual({ ok: true, already: false });
    expect(safety.reports[0]!.context!.map(l => l.text)).toEqual(['now I can']);
  });

  it('SEN-C-720、SEN-C-782：服务端没有年龄记录、或答的是“没过”：直接连房间、声明 chat 也不给频道（joined 回 chat: false），同层的发言收不到，发言回 AGE_GATE，举报也取不到；答“过”以后从下一次进房起照常收发', async () => {
    const safety = new MemorySafetyStore();
    const { port } = await real({ parcelSafety: safety, friendsOn: true });
    const tm = await account('Mallory', null), tb = await account('Bob'), tc = await account('Carol', false);
    for (const t of [tm, tb, tc]) await agree(t);
    const m = await connect(port, tm), b = await connect(port, tb), c = await connect(port, tc);
    // 改过的客户端照样声明 chat：服务端照常让他进房，但不给频道
    const jm = await join(m, PIER, { chat: 1 });
    expect(jm).toMatchObject({ t: 'joined', chat: false });
    expect(jm).not.toHaveProperty('muted_until');
    const jb = await join(b, PIER, { chat: 1 });
    expect(jb).toMatchObject({ chat: true });
    const jc = await join(c, PIER, { chat: 1 });
    expect(jc).toMatchObject({ t: 'joined', chat: false });
    const said = (x: Client) => x.json.filter(e => e.t === 'said');
    const say = async (x: Client, epoch: number, text: string) => {
      const from = x.json.filter(e => e.t === 'say_result').length;
      send(x, { t: 'say', epoch, text });
      return until(() => x.json.filter(e => e.t === 'say_result')[from]);
    };
    // 频道最多攒 3 条：被年龄拦下的 5 条不算
    for (let i = 0; i < 5; i++) expect(await say(m, jm.epoch, `not yet ${i}`)).toEqual({ t: 'say_result', ok: false, code: AGE_GATE });
    expect(await say(c, jc.epoch, 'me neither')).toEqual({ t: 'say_result', ok: false, code: AGE_GATE });
    // 同层过龄的人说的话：他自己收得到，没记录、没过的两个人收不到
    expect(await say(b, jb.epoch, 'hello pier')).toMatchObject({ ok: true });
    await until(() => said(b).length === 1 || undefined);
    await new Promise(r => setTimeout(r, 250));
    expect([said(m), said(c)]).toEqual([[], []]);
    expect(m.closed).toBeUndefined();
    // 连着时答“过”：这次进房仍不给，下一次进房起给
    expect(await answerAge(tm, true)).toEqual({ ok: true, age_ok: true });
    expect(await say(m, jm.epoch, 'too soon')).toMatchObject({ ok: false, code: AGE_GATE });
    const again = await join(m, PIER, { chat: 1 });
    expect(again).toMatchObject({ t: 'joined', chat: true, muted_until: 0 });
    expect(await say(m, again.epoch, 'now I can')).toMatchObject({ ok: true });
    expect((await until(() => said(b).find(e => e.text === 'now I can'))).text).toBe('now I can');
    expect(said(m).map(e => e.text)).toEqual(['now I can']);
    expect(await say(b, jb.epoch, 'welcome')).toMatchObject({ ok: true });
    await until(() => said(m).find(e => e.text === 'welcome'));
    // “没过”改不成“过”：再进房也不给
    expect(await answerAge(tc, true)).toEqual({ ok: true, age_ok: false });
    const jc2 = await join(c, PIER, { chat: 1 });
    expect(jc2).toMatchObject({ chat: false });
    expect(await say(c, jc2.epoch, 'still no')).toMatchObject({ ok: false, code: AGE_GATE });
    // 不再写 chat 的进房沿用上一次的声明，照样查
    expect(await join(c, PIER)).toMatchObject({ chat: false });
    await new Promise(r => setTimeout(r, 250));
    expect(said(c)).toEqual([]);
    expect((await app!.inject({ method: 'POST', url: SAFETY_PATHS.report, headers: { authorization: `Bearer ${tb}` },
      payload: { peer: jm.self, reason: 'offensive_message' } })).json()).toEqual({ ok: true, already: false });
    expect(safety.reports[0]!.context!.map(l => l.text)).toEqual(['now I can']);
  });

  it('SEN-C-782：连着频道时答成“没过”：马上收不到同层的发言，发言回 AGE_GATE；再进房 joined 回 chat: false', async () => {
    const { port } = await real({ friendsOn: true });
    const tm = await account('Mallory'), tb = await account('Bob');
    for (const t of [tm, tb]) await agree(t);
    const m = await connect(port, tm), b = await connect(port, tb);
    const jm = await join(m, PIER, { chat: 1 }), jb = await join(b, PIER, { chat: 1 });
    expect([jm.chat, jb.chat]).toEqual([true, true]);
    const said = (x: Client) => x.json.filter(e => e.t === 'said');
    const say = async (x: Client, epoch: number, text: string) => {
      const from = x.json.filter(e => e.t === 'say_result').length;
      send(x, { t: 'say', epoch, text });
      return until(() => x.json.filter(e => e.t === 'say_result')[from]);
    };
    expect(await say(b, jb.epoch, 'one')).toMatchObject({ ok: true });
    await until(() => said(m).find(e => e.text === 'one'));
    expect(await answerAge(tm, false)).toEqual({ ok: true, age_ok: false });
    expect(await say(b, jb.epoch, 'two')).toMatchObject({ ok: true });
    await until(() => said(b).find(e => e.text === 'two'));
    await new Promise(r => setTimeout(r, 250));
    expect(said(m).map(e => e.text)).toEqual(['one']);
    expect(await say(m, jm.epoch, 'me?')).toEqual({ t: 'say_result', ok: false, code: AGE_GATE });
    expect(await join(m, PIER, { chat: 1 })).toMatchObject({ t: 'joined', chat: false });
    expect(m.closed).toBeUndefined();
  });

  it('SEN-C-791：连着频道时答成“没过”、之后读年龄的库出错：频道照样马上收回，收不到同层的发言，发言回 AGE_GATE', async () => {
    // 存下“没过”以后，这个人的年龄就读不出来了（库出错）：收回不能靠再读一次
    const ages = new class extends MemoryAgeStore {
      readonly broken = new Set<string>();
      override async get(player: string) { if (this.broken.has(player)) throw new Error('age read failed'); return super.get(player); }
      override async set(player: string, ok: boolean, now: number) {
        const stored = await super.set(player, ok, now);
        if (!stored) this.broken.add(player);
        return stored;
      }
    }();
    const { port } = await real({ friendsOn: true, ages });
    const tm = await account('Mallory'), tb = await account('Bob');
    for (const t of [tm, tb]) await agree(t);
    const m = await connect(port, tm), b = await connect(port, tb);
    const jm = await join(m, PIER, { chat: 1 }), jb = await join(b, PIER, { chat: 1 });
    expect([jm.chat, jb.chat]).toEqual([true, true]);
    const said = (x: Client) => x.json.filter(e => e.t === 'said');
    const say = async (x: Client, epoch: number, text: string) => {
      const from = x.json.filter(e => e.t === 'say_result').length;
      send(x, { t: 'say', epoch, text });
      return until(() => x.json.filter(e => e.t === 'say_result')[from]);
    };
    expect(await say(b, jb.epoch, 'one')).toMatchObject({ ok: true });
    await until(() => said(m).find(e => e.text === 'one'));
    expect(await answerAge(tm, false)).toEqual({ ok: true, age_ok: false });
    expect(ages.broken.size).toBe(1);
    expect(await say(b, jb.epoch, 'two')).toMatchObject({ ok: true });
    await until(() => said(b).find(e => e.text === 'two'));
    await new Promise(r => setTimeout(r, 250));
    expect(said(m).map(e => e.text)).toEqual(['one']);
    expect(await say(m, jm.epoch, 'me?')).toEqual({ t: 'say_result', ok: false, code: AGE_GATE });
    expect(m.closed).toBeUndefined();
  });

  it('SEN-C-782：PARCEL_CHAT_AGE_GATE=0 时不查年龄：没有记录、答“没过”的都给频道，收发照常', async () => {
    const { port } = await real({ friendsOn: true, chatAgeGate: false });
    const tm = await account('Mallory', null), tb = await account('Bob'), tc = await account('Carol', false);
    for (const t of [tm, tb, tc]) await agree(t);
    const m = await connect(port, tm), b = await connect(port, tb), c = await connect(port, tc);
    const jm = await join(m, PIER, { chat: 1 }), jb = await join(b, PIER, { chat: 1 }), jc = await join(c, PIER, { chat: 1 });
    expect([jm.chat, jb.chat, jc.chat]).toEqual([true, true, true]);
    const said = (x: Client) => x.json.filter(e => e.t === 'said');
    const say = async (x: Client, epoch: number, text: string) => {
      const from = x.json.filter(e => e.t === 'say_result').length;
      send(x, { t: 'say', epoch, text });
      return until(() => x.json.filter(e => e.t === 'say_result')[from]);
    };
    expect(await say(b, jb.epoch, 'hi all')).toMatchObject({ ok: true });
    expect(await say(m, jm.epoch, 'hi bob')).toMatchObject({ ok: true });
    expect(await say(c, jc.epoch, 'hi too')).toMatchObject({ ok: true });
    for (const x of [m, b, c]) await until(() => said(x).length === 3 || undefined);
    // 开关关着时答成“没过”也不收回
    expect(await answerAge(tm, false)).toEqual({ ok: true, age_ok: false });
    expect(await say(b, jb.epoch, 'still here')).toMatchObject({ ok: true });
    await until(() => said(m).find(e => e.text === 'still here'));
  });

  it('游客 token、没有 token：401（只认正式账号）', async () => {
    const { port } = await real();
    const guest = (await app!.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token;
    expect(typeof guest).toBe('string');
    await expect(connect(port, guest)).rejects.toThrow('HTTP 401');
    await expect(connect(port)).rejects.toThrow('HTTP 401');
  });

  it('登出这个 token：房间连接立刻断开 4003；再登录才能进', async () => {
    const { port } = await real();
    const t1 = await account('Carol');
    const other = await connect(port, await account('Dave'));
    await join(other, POST);
    const c1 = await connect(port, t1);
    await join(c1, POST);
    const out = await app!.inject({ method: 'DELETE', url: '/v1/auth/token', headers: { authorization: `Bearer ${t1}` } });
    expect(out.statusCode).toBeLessThan(300);
    await until(() => c1.closed);
    expect(c1.closed?.code).toBe(4003);
    expect((await until(msg(other, 'left'))).count).toBe(1);
    await expect(connect(port, t1)).rejects.toThrow('HTTP 401');
    const t2 = (await app!.inject({ method: 'POST', url: '/v1/auth/email/login', remoteAddress: '203.0.113.200',
      payload: { email: 'carol@example.com', password: 'correct horse' } })).json().token;
    const c2 = await connect(port, t2);
    expect((await join(c2, POST)).t).toBe('joined');
  });

  // SEN-C-613: one device per account — the later sign-in wins, the earlier device's room connection ends at once.
  it('同账号在另一台设备登录：旧设备的房间连接立刻断开 4003，旧 token 再握手回 401；新设备进得去', async () => {
    const { port } = await real();
    const tA = await account('Erin');
    const other = await connect(port, await account('Frank'));
    await join(other, POST);
    const a = await connect(port, tA);
    await join(a, POST);
    const tB = (await app!.inject({ method: 'POST', url: '/v1/auth/email/login', remoteAddress: '203.0.113.201',
      payload: { email: 'erin@example.com', password: 'correct horse' } })).json().token;
    expect(typeof tB).toBe('string');
    await until(() => a.closed);
    expect(a.closed?.code).toBe(4003);
    expect((await until(msg(other, 'left'))).count).toBe(1);
    await expect(connect(port, tA)).rejects.toThrow('HTTP 401');
    expect((await app!.inject({ method: 'GET', url: '/v1/users/me', headers: { authorization: `Bearer ${tA}` } })).statusCode).toBe(401);
    const b = await connect(port, tB);
    expect((await join(b, POST)).t).toBe('joined');
  });

  it('同一个服务上 Journey 的 /v1/online 照常升级；没人管的地址回 404', async () => {
    const { port } = await real();
    const journey = new WebSocket(`ws://127.0.0.1:${port}/v1/online`);
    sockets.push(journey);
    await new Promise((resolve, reject) => { journey.once('open', resolve); journey.once('error', reject); });
    const stray = new WebSocket(`ws://127.0.0.1:${port}/v1/nothing`);
    sockets.push(stray);
    const status = await new Promise(resolve => { stray.once('unexpected-response', (_req, res) => resolve(res.statusCode)); stray.once('error', () => resolve('error')); });
    expect(status).toBe(404);
  });

  it('不配房间表（PARCEL_ONLINE=0）：不挂这条地址', async () => {
    await real({ parcelOnline: undefined });
    expect((await app!.inject({ method: 'GET', url: PRESENCE_PATH })).statusCode).toBe(404);
  });
});
