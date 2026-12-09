/**
 * 动态农场房间里的屏蔽和举报（C-330）。
 * - 屏蔽：两人在任何房间都互相看不见（名单、快照帧、钓鱼广播），屏蔽当下同房的立刻消失；能从屏蔽名单解除，解除后又看得见。
 * - 举报：只能选固定理由，不收自由文字；同一人对同一对象 24 小时一次，每人 24 小时最多 20 次；能用运维命令导出；
 *   保留期到了自动删除。
 * - 删号：这个账号的屏蔽、它提交的和针对它的举报一并删除。
 * 前面走 buildApp 的真实账号（内存存储）；最后一段在 PostgreSQL 上核对 PgSafetyStore 和级联删除（没有 TEST_DATABASE_URL 时跳过）。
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
import { loadParcelOnline, ONLINE_PATH } from '../../src/parcels/online.js';
import { DAY_MS, MemorySafetyStore, PgSafetyStore, REPORT_REASONS, SAFETY_LIMITS, SAFETY_PATHS, reportRetentionFromEnv,
  scheduleReportPurge, type SafetyStore } from '../../src/parcels/safety.js';
import { runParcelReportsCli } from '../../src/ops/parcel_reports.js';
import { MemoryChatMuteStore } from '../../src/parcels/chat_safety.js';
import { FRAME_HEADER, FRAME_MEMBER } from '../../src/p0/online/frame.js';
import { publicPlayer } from '../../src/p0/online/hub.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { newInstallKey } from '../../src/http/auth.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const PIER = 'df-pier:aquatic_park', POST = 'df-post:washington_square';
const config = loadParcelOnline(DEFAULT_CONTENT_DIR);
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);

let app: FastifyInstance | undefined;
let safetyStore: MemorySafetyStore;
let chatMutes: MemoryChatMuteStore;
const sockets: WebSocket[] = [];
let clock = Date.now();
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
});

interface Client { ws: WebSocket; json: Record<string, any>[]; frames: Buffer[]; closed?: { code: number } }
function connect(port: number, token: string): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}${ONLINE_PATH}`, { headers: { authorization: `Bearer ${token}` } });
  sockets.push(ws);
  const client: Client = { ws, json: [], frames: [] };
  ws.on('message', (data, binary) => binary ? client.frames.push(data as Buffer) : client.json.push(JSON.parse(String(data))));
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
async function join(c: Client, outpost: string, at: [number, number] = [0, 0]) {
  const from = c.json.length;
  send(c, { t: 'join', outpost, at });
  const joined = await until(() => c.json.slice(from).find(m => m.t === 'joined'));
  const roster = await until(() => c.json.slice(from).find(m => m.t === 'roster'));
  return { joined, roster, from };
}
/** 某人最新一份名单（roster 之后按 peer / left 增删）里的名字。 */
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
const frameIds = (frame: Buffer) => Array.from({ length: frame.readUInt16LE(10) }, (_, i) => frame.readUInt16LE(FRAME_HEADER + i * FRAME_MEMBER));
const listen = async (a: FastifyInstance) => Number(new URL(await a.listen({ port: 0, host: '127.0.0.1' })).port);

async function real() {
  clock = Date.now();
  const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  safetyStore = new MemorySafetyStore(async id => store.displayNameOf(id));
  chatMutes = new MemoryChatMuteStore();
  app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false }, parcelOnline: config, parcelSafety: safetyStore,
    // offensive_message 跟好友开关走（SEN-C-551）；关着的情况见 friends.test.ts
    chat: { mutes: chatMutes }, parcelFriendsOn: true });
  return listen(app);
}
let network = 0;
async function account(name: string): Promise<{ token: string; player: string }> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.100.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  return { token: res.json().token, player: res.json().player_id };
}
const call = (token: string | undefined, method: 'GET' | 'POST', url: string, payload?: object) =>
  app!.inject({ method, url, ...(payload ? { payload } : {}), headers: token ? { authorization: `Bearer ${token}` } : {} });
const peerOf = (c: Client, name: string): number => {
  for (const m of [...c.json].reverse()) {
    if (m.t === 'peer' && m.member.name === name) return m.member.id;
    if (m.t === 'roster') { const x = m.members.find((y: { name: string }) => y.name === name); if (x) return x.id; }
  }
  throw new Error('no peer ' + name);
};

describe('屏蔽：两人在任何房间都互相看不见，能解除', () => {
  it('屏蔽当下同房的两人立刻从对方名单和画面里消失；换房间、重连后仍看不见；第三个人照常看得见两人', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    const a = await connect(port, ann.token), b = await connect(port, ben.token), c = await connect(port, cat.token);
    await join(a, PIER, [1, 1]); await join(b, PIER, [2, 1]); await join(c, PIER, [3, 1]);
    await until(() => names(a).length === 3 && names(b).length === 3 || undefined);
    const benPeer = peerOf(a, 'Ben'), annPeer = peerOf(b, 'Ann');

    const res = await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: benPeer });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toEqual({ ok: true });
    await until(() => !names(a).includes('Ben') || undefined);
    await until(() => !names(b).includes('Ann') || undefined);   // 被屏蔽的一方也看不见屏蔽人
    expect(names(c)).toEqual(['Ann', 'Ben', 'Cat']);
    // 快照帧里也没有对方
    const fa = a.frames.length, fb = b.frames.length;
    await until(() => a.frames.length > fa + 1 && b.frames.length > fb + 1 || undefined);
    expect(frameIds(a.frames.at(-1)!)).not.toContain(benPeer);
    expect(frameIds(b.frames.at(-1)!)).not.toContain(annPeer);

    // 换到驿站：仍互相看不见
    await join(a, POST); const jb = await join(b, POST);
    expect(jb.roster.members.map((m: { name: string }) => m.name)).toEqual(['Ben']);
    expect(names(a)).toEqual(['Ann']);
    // Ben 断开重连（新连接重新读屏蔽）：仍看不见
    b.ws.close();
    const b2 = await connect(port, ben.token);
    const again = await join(b2, POST);
    expect(again.roster.members.map((m: { name: string }) => m.name)).toEqual(['Ben']);

    // 已经看不见的人不能再屏蔽、举报（编号不算数）
    expect((await call(ben.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(b, 'Ann') })).statusCode).toBe(404);
  });

  it('屏蔽名单写句柄和对方昵称；按句柄解除后同房的两人又出现；对方也屏蔽了自己时解除一方仍看不见', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    await join(a, POST); await join(b, POST);
    await until(() => names(a).length === 2 || undefined);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: peerOf(a, 'Ben') })).statusCode).toBe(200);
    // 重复屏蔽同一个人：服务端照样只有一条
    const list = await call(ann.token, 'GET', SAFETY_PATHS.blocks);
    expect(list.json()).toEqual({ ok: true, blocked: [{ handle: publicPlayer(ben.player), name: 'Ben' }] });
    expect(JSON.stringify(list.json())).not.toContain(ben.player);
    expect((await call(ben.token, 'GET', SAFETY_PATHS.blocks)).json().blocked).toEqual([]);   // 被屏蔽的一方的名单里没有
    await until(() => !names(b).includes('Ann') || undefined);

    // Ben 也屏蔽了 Ann（库里直接加一条，房间里他已经点不到 Ann 了）
    await safetyStore.block(ben.player, ann.player, clock);
    const un = await call(ann.token, 'POST', SAFETY_PATHS.unblock, { handle: publicPlayer(ben.player) });
    expect(un.json()).toEqual({ ok: true, blocked: [] });
    await new Promise(r => setTimeout(r, 150));
    expect(names(a)).toEqual(['Ann']);
    expect(names(b)).toEqual(['Ben']);
    // Ben 也解除：两人都出现
    expect((await call(ben.token, 'POST', SAFETY_PATHS.unblock, { handle: publicPlayer(ann.player) })).statusCode).toBe(200);
    await until(() => names(a).includes('Ben') || undefined);
    await until(() => names(b).includes('Ann') || undefined);

    expect((await call(ann.token, 'POST', SAFETY_PATHS.unblock, { handle: publicPlayer(ben.player) })).json()).toEqual({ ok: false, code: 'NOT_BLOCKED' });
    expect((await call(ann.token, 'POST', SAFETY_PATHS.unblock, { handle: 'not-a-handle' })).statusCode).toBe(400);
  });

  it('不在同一房间、没登录、游客：屏蔽和举报都被拒', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    await join(a, PIER); await join(b, POST);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: 1 })).json()).toEqual({ ok: false, code: 'NOT_IN_ROOM' });
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: 1, reason: 'harassment' })).statusCode).toBe(404);
    expect((await call(undefined, 'POST', SAFETY_PATHS.block, { peer: 1 })).statusCode).toBe(401);
    const guest = (await app!.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token as string | undefined;
    if (guest) expect((await call(guest, 'GET', SAFETY_PATHS.blocks)).statusCode).toBe(401);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: 'x' })).statusCode).toBe(400);
  });
});

describe('举报：固定理由、频率限制、导出、保留期', () => {
  it('只收固定理由（C-521 起 5 个，SEN-C-541 的语音理由房间里不收），自由文字不存；同一对象 24 小时内第二次回 already；过了 24 小时可以再报', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    await join(a, PIER, [1, 2]); await join(b, PIER, [2, 2]);
    await until(() => names(a).length === 2 || undefined);
    const ben1 = peerOf(a, 'Ben');
    // SEN-C-541 加了 offensive_voice：只在组队语音里按队员举报，房间里不收
    expect(REPORT_REASONS).toEqual(['offensive_name', 'harassment', 'cheating', 'other', 'offensive_message', 'offensive_voice']);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: ben1, reason: 'he is rude' })).json()).toEqual({ ok: false, code: 'SCHEMA' });
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: ben1, reason: 'offensive_voice' })).json()).toEqual({ ok: false, code: 'SCHEMA' });
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: ben1 })).statusCode).toBe(400);
    const first = await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: ben1, reason: 'offensive_name', text: 'free text is ignored' });
    expect(first.json()).toEqual({ ok: true, already: false });
    expect(safetyStore.reports).toHaveLength(1);
    expect(safetyStore.reports[0]).toMatchObject({ reporter_id: ann.player, target_id: ben.player, reason: 'offensive_name', place: PIER, layer: 1,
      target_name: 'Ben' });
    expect(JSON.stringify(safetyStore.reports)).not.toContain('free text');
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: ben1, reason: 'harassment' })).json()).toEqual({ ok: true, already: true });
    expect(safetyStore.reports).toHaveLength(1);
    // 被举报的人不知道：Ben 没收到任何消息，房间照旧
    expect(b.json.some(m => /report/i.test(JSON.stringify(m)))).toBe(false);
    expect(names(a)).toEqual(['Ann', 'Ben']);
    clock += DAY_MS + 1;
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: ben1, reason: 'harassment' })).json()).toEqual({ ok: true, already: false });
    expect(safetyStore.reports).toHaveLength(2);
  });

  it('每人 24 小时最多 20 次，第 21 次回 429 REPORT_LIMIT；窗口过了又能报', async () => {
    const store = new MemorySafetyStore();
    const limits = { sameTargetMs: SAFETY_LIMITS.same_target_ms, perReporter: SAFETY_LIMITS.per_reporter, windowMs: SAFETY_LIMITS.per_reporter_ms };
    expect(limits.perReporter).toBe(20);
    const t0 = 1_000_000_000_000;
    for (let i = 0; i < 20; i++)
      expect(await store.report({ reporter_id: 'r', target_id: 't' + i, reason: 'other', place: PIER, layer: 1, created_at: t0 + i }, limits)).toEqual({ kind: 'recorded' });
    expect(await store.report({ reporter_id: 'r', target_id: 't20', reason: 'other', place: PIER, layer: 1, created_at: t0 + 20 }, limits)).toEqual({ kind: 'limit' });
    expect(await store.report({ reporter_id: 'other', target_id: 't20', reason: 'other', place: PIER, layer: 1, created_at: t0 + 20 }, limits)).toEqual({ kind: 'recorded' });
    expect(await store.report({ reporter_id: 'r', target_id: 't20', reason: 'other', place: PIER, layer: 1, created_at: t0 + DAY_MS + 1 }, limits)).toEqual({ kind: 'recorded' });

    // 经接口：第 21 次回 429
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben');
    const a = await connect(port, ann.token), b = await connect(port, ben.token);
    await join(a, PIER); await join(b, PIER);
    await until(() => names(a).length === 2 || undefined);
    for (let i = 0; i < 20; i++) await safetyStore.report({ reporter_id: ann.player, target_id: 'someone-' + i, reason: 'other', place: PIER, layer: 1, created_at: clock }, limits);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(a, 'Ben'), reason: 'cheating' })).json()).toEqual({ ok: false, code: 'REPORT_LIMIT' });
  });

  it('运维命令导出（每行一条 JSON，含双方编号和昵称）、按理由计数；参数不对回 2', async () => {
    const store = new MemorySafetyStore(async id => ({ p1: 'Ann', p2: 'Ben' } as Record<string, string>)[id] ?? null,
      async id => 'user-' + id);
    const now = Date.UTC(2026, 11, 2);
    const limits = { sameTargetMs: DAY_MS, perReporter: 20, windowMs: DAY_MS };
    await store.report({ reporter_id: 'p1', target_id: 'p2', reason: 'offensive_name', place: PIER, layer: 2, created_at: now - 400 * DAY_MS }, limits);
    await store.report({ reporter_id: 'p1', target_id: 'p2', reason: 'harassment', place: POST, layer: 1, created_at: now - 2 * DAY_MS }, limits);
    await store.report({ reporter_id: 'p2', target_id: 'p1', reason: 'harassment', place: PIER, layer: 1, created_at: now - DAY_MS }, limits);
    const run = async (argv: string[]) => {
      let out = '', err = '';
      const code = await runParcelReportsCli(argv, { store, now: () => now, stdout: t => { out += t; }, stderr: t => { err += t; } });
      return { code, out, err };
    };
    const all = await run(['export']);
    expect(all.code).toBe(0);
    const lines = all.out.trim().split('\n').map(l => JSON.parse(l));
    expect(lines).toHaveLength(2);   // 默认最近 365 天
    expect(lines[0]).toEqual({ id: '2', at: new Date(now - 2 * DAY_MS).toISOString(), reason: 'harassment', place: POST, layer: 1,
      reporter_player: 'p1', reporter_user: 'user-p1', target_player: 'p2', target_user: 'user-p2', target_name_then: 'Ben', target_name_now: 'Ben',
      context: null });
    expect((await run(['export', '--days', '500'])).out.trim().split('\n')).toHaveLength(3);
    expect((await run(['export', '--since', '2026-12-01'])).out.trim().split('\n')).toHaveLength(1);
    expect(JSON.parse((await run(['count'])).out)).toEqual({ since: new Date(now - 365 * DAY_MS).toISOString(), total: 2, by_reason: { harassment: 2 } });
    for (const bad of [['delete'], ['export', '--days', 'x'], ['export', '--since', '12/01/2026'], ['export', '--days', '1', '--since', '2026-12-01'], ['export', '--what']])
      expect((await run(bad)).code, bad.join(' ')).toBe(2);
  });

  it('保留期：PARCEL_REPORT_RETENTION_DAYS 默认 365；定时删掉更早的举报', async () => {
    expect(reportRetentionFromEnv({})).toBe(365);
    expect(reportRetentionFromEnv({ PARCEL_REPORT_RETENTION_DAYS: '30' })).toBe(30);
    expect(reportRetentionFromEnv({ PARCEL_REPORT_RETENTION_DAYS: '0' })).toBe(0);
    for (const bad of ['-1', 'abc', '3651', '1.5']) expect(reportRetentionFromEnv({ PARCEL_REPORT_RETENTION_DAYS: bad })).toBeNull();
    const store = new MemorySafetyStore();
    const now = Date.UTC(2026, 11, 2);
    const limits = { sameTargetMs: DAY_MS, perReporter: 20, windowMs: DAY_MS };
    await store.report({ reporter_id: 'a', target_id: 'b', reason: 'other', place: PIER, layer: 1, created_at: now - 366 * DAY_MS }, limits);
    await store.report({ reporter_id: 'a', target_id: 'c', reason: 'other', place: PIER, layer: 1, created_at: now - 364 * DAY_MS }, limits);
    const lines: string[] = [];
    const stop = scheduleReportPurge(store, 365, () => now, l => lines.push(l));
    await until(() => store.reports.length === 1 || undefined);
    stop();
    expect(store.reports.map(r => r.target_id)).toEqual(['c']);
    expect(lines[0]).toMatch(/1 report/);
    expect(scheduleReportPurge(store, 0, () => now + 1000 * DAY_MS, () => undefined)).toBeTypeOf('function');
    expect(store.reports).toHaveLength(1);
  });
});

describe('多人举报自动禁言（C-521）', () => {
  it('同房 3 个人以骚扰或不当消息举报同一人：自动禁言 24 小时；被举报的人看不出来', async () => {
    const port = await real();
    const people = await Promise.all(['Ann', 'Ben', 'Cat', 'Dan'].map(account));
    const [ann, ben, cat, dan] = people as [typeof people[0], typeof people[0], typeof people[0], typeof people[0]];
    const clients = await Promise.all(people.map(p => connect(port, p.token)));
    for (const [i, c] of clients.entries()) await join(c, PIER, [i, 3]);
    await until(() => clients.every(c => names(c).length === 4) || undefined);
    const report = (who: number, reason: string) =>
      call(people[who]!.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(clients[who]!, 'Ben'), reason });
    expect((await report(0, 'offensive_message')).json()).toEqual({ ok: true, already: false });
    expect((await report(2, 'cheating')).json()).toEqual({ ok: true, already: false });
    expect(await chatMutes.active(ben.player, clock)).toBeNull();
    expect((await call(dan.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(clients[3]!, 'Ben'), reason: 'harassment' })).json())
      .toEqual({ ok: true, already: false });
    expect(await chatMutes.active(ben.player, clock)).toBeNull();   // Cat 报的是作弊，不算
    clock += 1000;
    const eve = await account('Eve');
    const e = await connect(port, eve.token);
    await join(e, PIER, [5, 3]);
    await until(() => names(e).length === 5 || undefined);
    expect((await call(eve.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(e, 'Ben'), reason: 'harassment' })).json()).toEqual({ ok: true, already: false });
    expect(await chatMutes.active(ben.player, clock)).toMatchObject({ muted_until: clock + DAY_MS, created_by: 'auto' });
    expect(await chatMutes.active(ann.player, clock)).toBeNull();
    expect(await chatMutes.active(cat.player, clock)).toBeNull();
    expect(clients[1]!.json.some(m => /report|mute/i.test(JSON.stringify(m)))).toBe(false);
  });
});

describe('删号：屏蔽和举报记录一并删除', () => {
  it('删掉的账号屏蔽的、屏蔽它的、它提交的和针对它的举报都没了；别人之间的记录留着', async () => {
    const port = await real();
    const ann = await account('Ann'), ben = await account('Ben'), cat = await account('Cat');
    const a = await connect(port, ann.token), b = await connect(port, ben.token), c = await connect(port, cat.token);
    await join(a, PIER); await join(b, PIER); await join(c, PIER);
    await until(() => names(a).length === 3 && names(b).length === 3 && names(c).length === 3 || undefined);
    const cPeerForAnn = peerOf(a, 'Cat'), bPeerForCat = peerOf(c, 'Ben');
    expect((await call(ann.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(a, 'Ben'), reason: 'harassment' })).statusCode).toBe(200);
    expect((await call(ben.token, 'POST', SAFETY_PATHS.report, { peer: peerOf(b, 'Ann'), reason: 'cheating' })).statusCode).toBe(200);
    expect((await call(cat.token, 'POST', SAFETY_PATHS.report, { peer: bPeerForCat, reason: 'other' })).statusCode).toBe(200);
    expect((await call(ann.token, 'POST', SAFETY_PATHS.block, { peer: cPeerForAnn })).statusCode).toBe(200);
    expect((await call(cat.token, 'POST', SAFETY_PATHS.block, { peer: bPeerForCat })).statusCode).toBe(200);
    expect(safetyStore.reports).toHaveLength(3);
    // C-521：禁言也一并删除
    await chatMutes.mute({ player_id: ann.player, muted_until: clock + DAY_MS, reason: 'spam', created_at: clock, created_by: 'sj' });
    await chatMutes.mute({ player_id: cat.player, muted_until: clock + DAY_MS, reason: 'spam', created_at: clock, created_by: 'sj' });

    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    expect(safetyStore.reports.map(r => [r.reporter_id, r.target_id])).toEqual([[cat.player, ben.player]]);
    expect([...chatMutes.rows.keys()]).toEqual([cat.player]);
    expect(await safetyStore.hiddenWith(ann.player)).toEqual([]);
    expect(await safetyStore.hiddenWith(cat.player)).toEqual([ben.player]);
    expect((await call(cat.token, 'GET', SAFETY_PATHS.blocks)).json().blocked).toEqual([{ handle: publicPlayer(ben.player), name: 'Ben' }]);
  });
});

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('PostgreSQL：PgSafetyStore 和级联删除', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  async function people(...names: (string | null)[]) {
    const ids: string[] = [];
    for (const name of names) {
      const user = randomUUID(), player = randomUUID();
      await pool.query('INSERT INTO users (id, email, created_at, last_seen_at, display_name) VALUES ($1, $2, 0, 0, $3)', [user, `${player}@example.com`, name]);
      await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at, user_id) VALUES ($1, $2, 0, 0, $3)', [player, 'acct:' + player, user]);
      ids.push(player);
    }
    return ids;
  }

  it('屏蔽双向读取、重复屏蔽只一条、解除；举报的频率限制和导出；删号随 players 级联删除', async () => {
    await truncateAll(pool);
    const store: SafetyStore = new PgSafetyStore(pool);
    const [ann, ben, cat] = await people('Ann', 'Ben', null);
    await store.block(ann!, ben!, 1); await store.block(ann!, ben!, 2); await store.block(cat!, ann!, 3);
    expect(await store.blockedBy(ann!)).toEqual([ben]);
    expect((await store.hiddenWith(ann!)).sort()).toEqual([ben, cat].sort());
    expect(await store.hiddenWith(ben!)).toEqual([ann]);
    expect([...(await store.names([ann!, ben!, cat!])).entries()].sort()).toEqual([[ann, 'Ann'], [ben, 'Ben']].sort());
    expect(await store.unblock(cat!, ann!)).toBe(true);
    expect(await store.unblock(cat!, ann!)).toBe(false);
    await expect(pool.query('INSERT INTO parcel_blocks (blocker_id, blocked_id, created_at) VALUES ($1, $1, 0)', [ann])).rejects.toThrow();

    const limits = { sameTargetMs: DAY_MS, perReporter: 3, windowMs: DAY_MS };
    const t0 = 5 * DAY_MS;
    const r = (reporter: string, target: string, at: number, reason: 'harassment' | 'other' = 'harassment') =>
      store.report({ reporter_id: reporter, target_id: target, reason, place: PIER, layer: 1, created_at: at }, limits);
    expect(await r(ann!, ben!, t0)).toEqual({ kind: 'recorded' });
    expect(await r(ann!, ben!, t0 + 10)).toEqual({ kind: 'already' });
    // 同一人并发点两次：只记一条
    const twice = await Promise.all([r(ben!, cat!, t0), r(ben!, cat!, t0)]);
    expect(twice.map(o => o.kind).sort()).toEqual(['already', 'recorded']);
    expect(await r(ann!, cat!, t0 + 1)).toEqual({ kind: 'recorded' });
    const [dan] = await people('Dan');
    expect(await r(ann!, dan!, t0 + 2)).toEqual({ kind: 'recorded' });
    const [eve] = await people('Eve');
    expect(await r(ann!, eve!, t0 + 3)).toEqual({ kind: 'limit' });
    await expect(pool.query("INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, created_at) VALUES ($1, $2, 'rude', 'x', 1, 0)", [ann, ben]))
      .rejects.toThrow();
    const exported = await store.exportReports(0);
    expect(exported.map(e => [e.reporter_id, e.target_id, e.target_name])).toEqual([[ann, ben, 'Ben'], [ben, cat, null], [ann, cat, null], [ann, dan, 'Dan']]);
    expect(exported[0]!.target_user_id).toMatch(/^[0-9a-f-]{36}$/);
    expect(exported[0]!.target_name_now).toBe('Ben');

    // 删 Ann 的账号（users → players 级联）：她的屏蔽、她提交的和针对她的举报都没了
    await store.block(ben!, ann!, 9);
    await pool.query('DELETE FROM users WHERE id = (SELECT user_id FROM players WHERE id = $1)', [ann]);
    expect((await pool.query('SELECT count(*)::int AS n FROM parcel_blocks')).rows[0].n).toBe(0);
    expect((await store.exportReports(0)).map(e => [e.reporter_id, e.target_id])).toEqual([[ben, cat]]);
    expect(await store.purgeReports(t0 + 1)).toBe(1);
    expect(await store.exportReports(0)).toEqual([]);
  });
});
