/**
 * 农场拜访的服务端（C-390）。
 * - 只读视图：访客拿到建筑、田、作物、掉落物、外围采过没有、农场等级和农场主昵称，没有背包、金币、体力等；
 * - 访客的任何请求（写接口、视图、房间里的消息）都改不了别人的地；
 * - 每块地一个房间、只有一层，最多 8 个访客，农场主另算；被屏蔽（任一方向）、关了拜访对访客是同一个结果，
 *   都不是而只是人满时单独回满员（C-390#13 改后的 AC2）；
 * - “允许拜访”开关默认开，能读能改，关掉时正在拜访的人被送走；删号时一并删除；
 * - 屏蔽当下访客被送走；农场主放弃地块时访客被送走（C-397）；访客房间不进公开的在线人数。
 * 走 buildApp 的真实账号（内存存储）；最后一段在 PostgreSQL 上核对 PgVisitStore 和级联删除（没有 TEST_DATABASE_URL 时跳过）。
 */
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import pg from 'pg';
import { afterAll, afterEach, beforeAll, describe, expect, it } from 'vitest';
import { WebSocket } from 'ws';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { DEFAULT_FARM_ROOM, loadParcelOnline, ONLINE_PATH, parseParcelOnline, PRESENCE_PATH } from '../../src/parcels/online.js';
import { MemorySafetyStore, SAFETY_PATHS } from '../../src/parcels/safety.js';
import { farmRoomId, MemoryVisitStore, parseFarmRoom, PgVisitStore, VISIT_FARM_FIELDS, VISIT_PATHS } from '../../src/parcels/visits.js';
import { publicPlayer } from '../../src/p0/online/hub.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { newInstallKey } from '../../src/http/auth.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const PIER = 'df-pier:aquatic_park';
const DATASET = 'sf-dynamic-farm-20261118-r4';
const A = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
const B = { parcel_id: 'p-3512002', center: [-122.4180, 37.7752] };
const ROOM_A = farmRoomId('sf', A.parcel_id);
const config = loadParcelOnline(DEFAULT_CONTENT_DIR);
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 11, 3, 4);

let app: FastifyInstance | undefined;
let port = 0;
let visitStore: MemoryVisitStore;
let safetyStore: MemorySafetyStore;
const sockets: WebSocket[] = [];
let clock = T0;
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
});

interface Client { ws: WebSocket; json: Record<string, any>[]; closed?: { code: number } }
function connect(token: string): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}${ONLINE_PATH}`, { headers: { authorization: `Bearer ${token}` } });
  sockets.push(ws);
  const client: Client = { ws, json: [] };
  ws.on('message', (data, binary) => { if (!binary) client.json.push(JSON.parse(String(data))); });
  ws.on('close', code => client.closed = { code });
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
const send = (c: Client, m: object) => c.ws.send(JSON.stringify(m));
/** join 一个房间，回 joined 或 error。 */
async function join(c: Client, outpost: string, at: [number, number] = [5, -5]) {
  const from = c.json.length;
  send(c, { t: 'join', outpost, at });
  return until(() => c.json.slice(from).find(m => m.t === 'joined' || m.t === 'error'));
}
/** 某人最新一份名单（roster 之后按 peer / left 增删）里的名字。 */
function names(c: Client): string[] {
  let at = -1;
  c.json.forEach((m, i) => { if (m.t === 'roster') at = i; });
  if (at < 0) return [];
  const members = new Map<number, string>();
  for (const m of c.json.slice(at)) {
    if (m.t === 'roster') for (const x of m.members) members.set(x.id, x.name);
    if (m.t === 'peer') members.set(m.member.id, m.member.name);
    if (m.t === 'left') members.delete(m.id);
    if (m.t === 'departed') members.clear();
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

async function real(over: { online?: typeof config; reselect?: boolean } = {}) {
  clock = T0;
  const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  safetyStore = new MemorySafetyStore(async id => store.displayNameOf(id));
  visitStore = new MemoryVisitStore();
  app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: over.reselect ?? false },
    parcelOnline: over.online ?? config, parcelSafety: safetyStore, parcelVisits: visitStore });
  port = Number(new URL(await app.listen({ port: 0, host: '127.0.0.1' })).port);
}
let network = 0;
async function account(name: string): Promise<{ token: string; player: string; name: string }> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.${(++network >> 8) & 255}.${network & 255}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  return { token: res.json().token, player: res.json().player_id, name };
}
const call = (token: string | undefined, method: 'GET' | 'POST' | 'PUT', url: string, payload?: object) =>
  app!.inject({ method, url, ...(payload ? { payload } : {}), headers: token ? { authorization: `Bearer ${token}` } : {} });
const view = (token: string, parcel = A.parcel_id, dataset = DATASET) =>
  call(token, 'GET', `${VISIT_PATHS.view}?dataset_version=${dataset}&parcel_id=${parcel}`);
const mine = async (token: string) => (await call(token, 'GET', '/v1/parcels/mine')).json().parcel;
const command = (token: string, base_version: number, commands: object[]) =>
  call(token, 'POST', '/v1/parcels/mine/commands', { base_version, commands });

/** 农场主在 A 上认领、进入，盖小屋和井、开垦两格、种一颗并浇水，卖一次（有了金币）。 */
async function ownerFarm(token: string) {
  expect((await call(token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...A })).statusCode).toBe(201);
  expect((await call(token, 'POST', '/v1/parcels/mine/enter')).statusCode).toBe(200);
  const res = await command(token, 1, [{ type: 'place_house', x: 9, y: 9 }, { type: 'place_building', building: 'well', x: 20, y: 20, rotation: 0 },
    { type: 'till', cell: '1,1' }, { type: 'till', cell: '2,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' },
    { type: 'draw_water', building: 2 }, { type: 'water', cell: '1,1' }]);
  expect(res.statusCode).toBe(200);
  clock = T0 + 60_000;
  const sold = await command(token, 2, [{ type: 'harvest', cell: '1,1' }, { type: 'sell', item: 'crop_carrot', count: 1 }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }]);
  expect(sold.statusCode).toBe(200);
  return sold.json().parcel;
}

describe('只读视图：看得到建筑、田和作物，看不到背包、金币和体力', () => {
  it('访客拿到画面要的字段和房间编号；农场主的昵称和句柄；没有任何私人字段', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const owned = await ownerFarm(ann.token);
    expect(owned.farm.coins).toBeGreaterThan(0);
    const res = await view(ben.token);
    expect(res.statusCode).toBe(200);
    const body = res.json();
    expect(body).toMatchObject({ ok: true, room: ROOM_A, visitors: 8, owner: { handle: publicPlayer(ann.player), name: 'Ann' },
      parcel: { community_id: 'sf', layer: 0, parcel_id: A.parcel_id, dataset_version: DATASET, center: A.center } });
    const farm = body.parcel.farm;
    expect(Object.keys(farm).every(k => (VISIT_FARM_FIELDS as readonly string[]).includes(k))).toBe(true);
    for (const hidden of ['bag', 'coins', 'sales', 'energy', 'board', 'kitchen', 'fishing', 'grants', 'blueprints_claimed', 'pail_water', 'seed_aid_day',
      'welcomed_at', 'requests_done', 'cleared_drops', 'drop_seq']) expect(farm).not.toHaveProperty(hidden);
    expect(JSON.stringify(body)).not.toMatch(/"(bag|coins|energy)"/);
    expect(farm.buildings.map((b: { type: string }) => b.type)).toEqual(owned.farm.buildings.map((b: { type: string }) => b.type));
    expect(farm.tilled).toEqual(owned.farm.tilled);
    expect(farm.crops).toEqual(owned.farm.crops);
    expect(farm.level).toBe(owned.farm.level);
    // 没登录、游客 401；参数不对 400；不认识的数据集 422
    expect((await call(undefined, 'GET', `${VISIT_PATHS.view}?dataset_version=${DATASET}&parcel_id=${A.parcel_id}`)).statusCode).toBe(401);
    const guest = await app!.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } });
    expect(guest.statusCode).toBe(200);
    expect((await view(guest.json().token)).statusCode).toBe(401);
    expect((await call(ben.token, 'GET', `${VISIT_PATHS.view}?dataset_version=${DATASET}&parcel_id=nope`)).statusCode).toBe(400);
    expect((await view(ben.token, A.parcel_id, 'somewhere-else')).statusCode).toBe(422);
  });

  it('访客的任何请求都改不了别人的地：写接口只认自己的地，视图和房间消息不写存档', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await ownerFarm(ann.token);
    const before = await mine(ann.token);
    // 视图、进房、在房里走动和发钓鱼消息
    expect((await view(ben.token)).statusCode).toBe(200);
    const b = await connect(ben.token);
    expect(await join(b, ROOM_A)).toMatchObject({ t: 'joined', outpost: ROOM_A, room: 1 });
    send(b, { t: 'input', epoch: 1, seq: 1, x: 6, z: -6, yaw: 0, action: 'run' });
    send(b, { t: 'fish', epoch: 1, phase: 'casting', target: [6, -7] });
    // 访客还没有自己的地：地块内命令、进入都是 404，请求体里写别人的地块也不认
    for (const body of [{ base_version: before.farm_version, commands: [{ type: 'harvest', cell: '1,1' }] },
      { base_version: before.farm_version, parcel_id: A.parcel_id, community_id: 'sf', commands: [{ type: 'till', cell: '5,5' }] }])
      expect((await call(ben.token, 'POST', '/v1/parcels/mine/commands', body)).statusCode).toBe(404);
    expect((await call(ben.token, 'POST', '/v1/parcels/mine/enter', { dataset_version: DATASET })).statusCode).toBe(404);
    // 认领别人的地：409 PARCEL_TAKEN；放弃（正式配置）：403
    expect((await call(ben.token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...A })).json().code).toBe('PARCEL_TAKEN');
    expect((await call(ben.token, 'POST', '/v1/parcels/mine/abandon')).statusCode).toBe(403);
    // 访客有了自己的地以后：命令只改自己的地，即使请求体里写的是别人的
    expect((await call(ben.token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...B })).statusCode).toBe(201);
    await call(ben.token, 'POST', '/v1/parcels/mine/enter');
    const own = await mine(ben.token);
    const res = await call(ben.token, 'POST', '/v1/parcels/mine/commands',
      { base_version: own.farm_version, parcel_id: A.parcel_id, commands: [{ type: 'till', cell: '5,5' }] });
    expect(res.statusCode).toBe(200);
    expect(res.json().parcel.parcel_id).toBe(B.parcel_id);
    expect(await mine(ann.token)).toEqual(before);
    expect((await view(ben.token)).json().parcel.farm.tilled).toEqual(before.farm.tilled);
  });
});

describe('房间：每块地一个，只有一层，最多 8 个访客，农场主另算', () => {
  it('农场主进自家房间；8 个访客进满后第 9 个被拒（视图和 join 都是），不开第 2 层；农场主满员时照样进；走了一个又能进', async () => {
    await real();
    const ann = await account('Ann');
    await ownerFarm(ann.token);
    const visitors = [];
    for (let i = 0; i < 9; i++) visitors.push(await account(`Visitor${i}`));
    const clients: Client[] = [];
    for (const v of visitors.slice(0, 8)) {
      expect((await view(v.token)).statusCode).toBe(200);
      const c = await connect(v.token);
      expect(await join(c, ROOM_A)).toMatchObject({ t: 'joined', room: 1, capacity: 9 });
      clients.push(c);
    }
    const ninth = visitors[8]!;
    expect((await view(ninth.token)).json()).toEqual({ ok: false, code: 'VISIT_FULL' });
    const late = await connect(ninth.token);
    expect(await join(late, ROOM_A)).toEqual({ t: 'error', code: 'VISIT_FULL' });
    // 农场主不占访客的位置
    const owner = await connect(ann.token);
    expect(await join(owner, ROOM_A)).toMatchObject({ t: 'joined', room: 1 });
    await until(() => names(owner).length === 9 || undefined);
    expect(names(owner)).toContain('Ann');
    // 同一个人再 join 自己在的房间不算新进
    expect(await join(clients[0]!, ROOM_A)).toMatchObject({ t: 'joined', room: 1 });
    // 走了一个，第 9 个能进了
    send(clients[7]!, { t: 'leave' });
    await until(() => names(owner).length === 8 || undefined);
    expect((await view(ninth.token)).statusCode).toBe(200);
    expect(await join(late, ROOM_A)).toMatchObject({ t: 'joined', room: 1 });
    // 公开的在线人数里没有访客房间
    const presence = (await call(undefined, 'GET', PRESENCE_PATH)).json();
    expect(Object.keys(presence.rooms).some(id => id.startsWith('df-farm:'))).toBe(false);
    expect(presence.rooms[PIER]).toBeDefined();
  });

  it('访客人数可配（online.farm.visitors）；没写用默认 8；写错进程不启动', async () => {
    const raw = JSON.parse(JSON.stringify({ max_connections: 10, rooms: config.rooms }));
    expect(parseParcelOnline(raw).farm).toEqual(DEFAULT_FARM_ROOM);
    expect(config.farm).toEqual({ visitors: 8, bounds: [-40, 480, -480, 40] });
    for (const farm of [{ visitors: 0, bounds: [0, 1, 0, 1] }, { visitors: 64, bounds: [0, 1, 0, 1] }, { visitors: 2, bounds: [1, 0, 0, 1] }, { visitors: 2 }, 'x'])
      expect(() => parseParcelOnline({ ...raw, farm })).toThrow(/online farm/);
    await real({ online: parseParcelOnline({ ...raw, farm: { visitors: 1, bounds: [0, 10, -10, 0] } }) });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await ownerFarm(ann.token);
    const b = await connect(ben.token), c = await connect(cat.token);
    expect((await view(ben.token)).json().visitors).toBe(1);
    expect(await join(b, ROOM_A, [50, 50])).toMatchObject({ t: 'joined', capacity: 2, spawn: [10, 0] });
    expect((await view(cat.token)).json()).toEqual({ ok: false, code: 'VISIT_FULL' });
    expect(await join(c, ROOM_A)).toEqual({ t: 'error', code: 'VISIT_FULL' });
  });

  it('房间编号：只认规则里的社区和成形的地块编号；没人认领的地对访客也是同一个结果', async () => {
    expect(parseFarmRoom(rules, ROOM_A)).toEqual({ community: 'sf', parcel_id: A.parcel_id });
    for (const id of ['df-farm:la:p-1', 'df-farm:sf:x', 'df-farm:sf', 'df-farm::p-1', PIER]) expect(parseFarmRoom(rules, id)).toBeNull();
    await real();
    const ben = await account('Ben');
    const b = await connect(ben.token);
    expect((await view(ben.token, B.parcel_id)).json()).toEqual({ ok: false, code: 'VISIT_UNAVAILABLE' });
    expect(await join(b, farmRoomId('sf', B.parcel_id))).toEqual({ t: 'error', code: 'VISIT_UNAVAILABLE' });
    expect(await join(b, 'df-farm:sf:x')).toEqual({ t: 'error', code: 'VISIT_UNAVAILABLE' });
    // 被拒的 join 不影响原来的房间
    expect(await join(b, PIER)).toMatchObject({ t: 'joined', outpost: PIER });
    expect(await join(b, farmRoomId('sf', B.parcel_id))).toEqual({ t: 'error', code: 'VISIT_UNAVAILABLE' });
    send(b, { t: 'input', epoch: 1, seq: 5, x: 3, z: 3, yaw: 0, action: 'idle' });
    expect(await join(b, PIER)).toMatchObject({ t: 'joined', outpost: PIER });
  });
});

describe('被屏蔽、关了拜访：对访客是同一个结果；只是人满时单独回满员', () => {
  it('屏蔽两个方向、关了拜访都回 403 VISIT_UNAVAILABLE、join 同一个 error（人满与否都一样）；能拜访只是人满才回 VISIT_FULL', async () => {
    await real({ online: parseParcelOnline({ max_connections: 50, rooms: config.rooms, farm: { visitors: 1, bounds: [-40, 480, -480, 40] } }) });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan'), eve = await account('Eve');
    await ownerFarm(ann.token);
    type Answer = { status: number; body: string; join: unknown };
    const ask = async (who: { token: string }): Promise<Answer> => {
      const res = await view(who.token);
      const c = await connect(who.token);
      const answer = { status: res.statusCode, body: res.body, join: await join(c, ROOM_A) };
      c.ws.close();
      return answer;
    };
    const unavailable: Answer = { status: 403, body: JSON.stringify({ ok: false, code: 'VISIT_UNAVAILABLE' }), join: { t: 'error', code: 'VISIT_UNAVAILABLE' } };
    const full: Answer = { status: 403, body: JSON.stringify({ ok: false, code: 'VISIT_FULL' }), join: { t: 'error', code: 'VISIT_FULL' } };
    // 屏蔽：Ann 屏蔽 Ben，Dan 屏蔽 Ann（在码头）
    const a = await connect(ann.token), b = await connect(ben.token), d = await connect(dan.token);
    await join(a, PIER); await join(b, PIER); await join(d, PIER);
    await until(() => names(a).length === 3 || undefined);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(a, 'Ben') })).statusCode).toBe(200);
    expect((await call(dan.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(d, 'Ann') })).statusCode).toBe(200);
    b.ws.close(); d.ws.close();
    // 人满（Cat 占了唯一的位置）：只是人满的 Eve 看到满员；被屏蔽的两个仍是“不能拜访”，看不出满员，也就看不出被屏蔽
    const catClient = await connect(cat.token);
    expect(await join(catClient, ROOM_A)).toMatchObject({ t: 'joined' });
    expect(await ask(eve)).toEqual(full);
    expect(await ask(ben)).toEqual(unavailable);
    expect(await ask(dan)).toEqual(unavailable);
    // 没满：被屏蔽的仍是同一个结果
    send(catClient, { t: 'leave' });
    await until(() => catClient.json.some(m => m.t === 'departed') || undefined);
    expect(await ask(ben)).toEqual(unavailable);
    expect(await ask(dan)).toEqual(unavailable);
    // 关了拜访：Eve 看到的和被屏蔽的一样
    expect((await call(ann.token, 'PUT', VISIT_PATHS.settings, { allow_visits: false })).statusCode).toBe(200);
    expect(await ask(eve)).toEqual(unavailable);
    expect(await ask(cat)).toEqual(unavailable);
    // 农场主自己总能进自家的
    expect(await join(a, ROOM_A)).toMatchObject({ t: 'joined', outpost: ROOM_A });
    expect((await view(ann.token)).statusCode).toBe(200);
  });
});

describe('“允许拜访”开关', () => {
  it('默认开；能读能改；关掉时正在拜访的人收到 VISIT_ENDED 被送出、连接还在；再打开又能来', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await ownerFarm(ann.token);
    expect((await call(ann.token, 'GET', VISIT_PATHS.settings)).json()).toEqual({ ok: true, allow_visits: true });
    expect((await call(undefined, 'GET', VISIT_PATHS.settings)).statusCode).toBe(401);
    expect((await call(undefined, 'PUT', VISIT_PATHS.settings, { allow_visits: false })).statusCode).toBe(401);
    for (const bad of [{}, { allow_visits: 'no' }, { allow_visits: 0 }])
      expect((await call(ann.token, 'PUT', VISIT_PATHS.settings, bad)).statusCode).toBe(400);

    const a = await connect(ann.token), b = await connect(ben.token);
    await join(a, ROOM_A); await join(b, ROOM_A);
    await until(() => names(a).length === 2 || undefined);
    expect((await call(ann.token, 'PUT', VISIT_PATHS.settings, { allow_visits: false })).json()).toEqual({ ok: true, allow_visits: false });
    expect(visitStore.settings.get(ann.player)?.allow_visits).toBe(false);
    expect((await call(ann.token, 'GET', VISIT_PATHS.settings)).json()).toEqual({ ok: true, allow_visits: false });
    expect(await until(() => b.json.find(m => m.t === 'departed'))).toEqual({ t: 'departed', code: 'VISIT_ENDED' });
    await until(() => names(a).length === 1 || undefined);
    expect(b.closed).toBeUndefined();
    expect(await join(b, ROOM_A)).toEqual({ t: 'error', code: 'VISIT_UNAVAILABLE' });
    expect(await join(b, PIER)).toMatchObject({ t: 'joined', outpost: PIER });
    // 农场主还在自家房间里
    expect(names(a)).toEqual(['Ann']);

    expect((await call(ann.token, 'PUT', VISIT_PATHS.settings, { allow_visits: true })).json()).toEqual({ ok: true, allow_visits: true });
    expect((await view(ben.token)).statusCode).toBe(200);
    expect(await join(b, ROOM_A)).toMatchObject({ t: 'joined', outpost: ROOM_A });
  });

  it('房间里屏蔽：农场主屏蔽访客、访客屏蔽农场主，访客都被送走；别的访客照旧', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    await ownerFarm(ann.token);
    const a = await connect(ann.token), b = await connect(ben.token), c = await connect(cat.token);
    await join(a, ROOM_A); await join(b, ROOM_A); await join(c, ROOM_A);
    await until(() => names(a).length === 3 || undefined);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(a, 'Ben') })).statusCode).toBe(200);
    expect(await until(() => b.json.find(m => m.t === 'departed'))).toEqual({ t: 'departed', code: 'VISIT_ENDED' });
    expect(c.json.some(m => m.t === 'departed')).toBe(false);
    expect((await call(cat.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(c, 'Ann') })).statusCode).toBe(200);
    expect(await until(() => c.json.find(m => m.t === 'departed'))).toEqual({ t: 'departed', code: 'VISIT_ENDED' });
    await until(() => names(a).length === 1 || undefined);
  });

  it('删号：开关一并删除；删掉的农场主农场里的访客被送走；删掉的访客的开关也删', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await ownerFarm(ann.token);
    await call(ann.token, 'PUT', VISIT_PATHS.settings, { allow_visits: true });
    await call(ben.token, 'PUT', VISIT_PATHS.settings, { allow_visits: false });
    expect([...visitStore.settings.keys()].sort()).toEqual([ann.player, ben.player].sort());
    const b = await connect(ben.token);
    expect(await join(b, ROOM_A)).toMatchObject({ t: 'joined' });
    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    expect(await until(() => b.json.find(m => m.t === 'departed'))).toEqual({ t: 'departed', code: 'VISIT_ENDED' });
    expect([...visitStore.settings.keys()]).toEqual([ben.player]);
    expect((await view(ben.token)).json()).toEqual({ ok: false, code: 'VISIT_UNAVAILABLE' });
    const gone = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ben@example.com', password: 'correct horse' } });
    expect(gone.json()).toMatchObject({ ok: true, deleted: true });
    expect(visitStore.settings.size).toBe(0);
  });
});

describe('放弃地块（C-397）：送走这块地上的访客', () => {
  it('农场主放弃后访客马上收到 VISIT_ENDED、连接还在；之后进房、拿视图都是 VISIT_UNAVAILABLE；别的地上的访客和开关照旧', async () => {
    await real({ reselect: true });
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat'), dan = await account('Dan');
    await ownerFarm(ann.token);
    expect((await call(dan.token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...B })).statusCode).toBe(201);
    const a = await connect(ann.token), b = await connect(ben.token), c = await connect(cat.token);
    expect(await join(a, ROOM_A)).toMatchObject({ t: 'joined', outpost: ROOM_A });
    expect(await join(b, ROOM_A)).toMatchObject({ t: 'joined', outpost: ROOM_A });
    const roomB = farmRoomId('sf', B.parcel_id);
    expect((await view(cat.token, B.parcel_id)).statusCode).toBe(200);
    expect(await join(c, roomB)).toMatchObject({ t: 'joined', outpost: roomB });
    await until(() => names(a).length === 2 || undefined);

    const gone = await call(ann.token, 'POST', '/v1/parcels/mine/abandon', {});
    expect(gone.statusCode).toBe(200);
    expect(gone.json().abandoned).toEqual({ community_id: 'sf', layer: 0, parcel_id: A.parcel_id });
    expect(await until(() => b.json.find(m => m.t === 'departed'))).toEqual({ t: 'departed', code: 'VISIT_ENDED' });
    expect(b.closed).toBeUndefined();
    // 之后再进房、再拿视图：这块地没人认领了，回同一个“不能拜访”
    expect(await join(b, ROOM_A)).toEqual({ t: 'error', code: 'VISIT_UNAVAILABLE' });
    expect((await view(ben.token)).json()).toEqual({ ok: false, code: 'VISIT_UNAVAILABLE' });
    expect(await join(b, PIER)).toMatchObject({ t: 'joined', outpost: PIER });
    // 别的地上的访客没被送走；放弃的人的拜访开关是人的设置，留着
    expect(c.json.some(m => m.t === 'departed')).toBe(false);
    expect((await view(cat.token, B.parcel_id)).statusCode).toBe(200);
    expect((await call(ann.token, 'GET', VISIT_PATHS.settings)).json()).toEqual({ ok: true, allow_visits: true });

    // 别人重新认领这块地：按新的农场主进房，没有旧农场主的残留
    expect((await call(ben.token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...A })).statusCode).toBe(201);
    expect((await view(cat.token)).json()).toMatchObject({ ok: true, room: ROOM_A, owner: { handle: publicPlayer(ben.player) } });
  });

  it('放弃并重选关着（正式配置）：403 RESELECT_DISABLED，访客留在房里', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await ownerFarm(ann.token);
    const b = await connect(ben.token);
    expect(await join(b, ROOM_A)).toMatchObject({ t: 'joined', outpost: ROOM_A });
    expect((await call(ann.token, 'POST', '/v1/parcels/mine/abandon', {})).json()).toMatchObject({ code: 'RESELECT_DISABLED' });
    expect((await view(ben.token)).statusCode).toBe(200);
    expect(b.json.some(m => m.t === 'departed')).toBe(false);
  });
});

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('PostgreSQL：PgVisitStore 和级联删除', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  it('没存过为开；关、再开都存一行；删号随 players 级联删除；别人的留着', async () => {
    await truncateAll(pool);
    const store = new PgVisitStore(pool);
    const ids: string[] = [];
    for (const name of ['Ann', 'Ben']) {
      const user = randomUUID(), player = randomUUID();
      await pool.query('INSERT INTO users (id, email, created_at, last_seen_at, display_name) VALUES ($1, $2, 0, 0, $3)', [user, `${player}@example.com`, name]);
      await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at, user_id) VALUES ($1, $2, 0, 0, $3)', [player, 'acct:' + player, user]);
      ids.push(player);
    }
    const [ann, ben] = ids as [string, string];
    expect(await store.allows(ann)).toBe(true);
    await store.setAllows(ann, false, 1);
    expect(await store.allows(ann)).toBe(false);
    await store.setAllows(ann, true, 2);
    expect(await store.allows(ann)).toBe(true);
    await store.setAllows(ann, false, 3);
    await store.setAllows(ben, false, 4);
    expect((await pool.query('SELECT player_id, allow_visits, updated_at FROM parcel_visit_settings ORDER BY updated_at')).rows
      .map(r => [r.player_id, r.allow_visits, Number(r.updated_at)])).toEqual([[ann, false, 3], [ben, false, 4]]);
    await pool.query('DELETE FROM users WHERE id = (SELECT user_id FROM players WHERE id = $1)', [ann]);
    expect((await pool.query('SELECT player_id FROM parcel_visit_settings')).rows.map(r => r.player_id)).toEqual([ben]);
    expect(await store.allows(ann)).toBe(true);
  });
});
