/**
 * 年龄页的答案存在服务端（SEN-C-720）：语音关着时也能存、能读回来；聊天查年龄的开关；删号时删掉。
 * 私聊和房间频道发言被拒的用例在 social.test.ts、online.test.ts（同一套真实账号和连接的写法）。
 * 前面走 buildApp 的真实账号（内存存储，不配语音）；最后一段在 PostgreSQL 上核对新接口写进 parcel_age_answers（没有 TEST_DATABASE_URL 时跳过）。
 */
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import pg from 'pg';
import { afterAll, afterEach, beforeAll, describe, expect, it } from 'vitest';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { AGE_GATE, AGE_PATH, chatAgeGateFromEnv, MemoryAgeStore, ParcelAges, PgAgeStore } from '../../src/parcels/age.js';
import { VOICE_PATHS } from '../../src/parcels/voice_team.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { newInstallKey } from '../../src/http/auth.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);

let app: FastifyInstance | undefined;
let ages: MemoryAgeStore;
let clock = Date.UTC(2026, 11, 13, 6);
afterEach(async () => { await app?.close(); app = undefined; });

/** 一个不开语音（不设 DF_VOICE）的服务端，内存存储。 */
async function real(over: { chatAgeGate?: boolean } = {}) {
  const s = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock,
    contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  ages = new MemoryAgeStore();
  app = await buildApp({ store: s, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => s.displayNameOf(id)), rules, reselect: false }, parcelAges: ages,
    ...(over.chatAgeGate !== undefined ? { parcelChatAgeGate: over.chatAgeGate } : {}) });
}
let network = 0;
async function account(name: string): Promise<{ token: string; player: string }> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.100.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  return { token: res.json().token, player: res.json().player_id };
}
const call = (token: string | undefined, method: 'GET' | 'POST', payload?: unknown) =>
  app!.inject({ method, url: AGE_PATH, ...(payload !== undefined ? { payload: payload as object } : {}),
    headers: token ? { authorization: `Bearer ${token}` } : {} });

describe('语音关着时也存年龄页的答案（SEN-C-720）', () => {
  it('新账号读回 null；答“过”存下、读回 true；语音的接口照旧 503', async () => {
    await real();
    const ann = await account('Ann');
    const g = await call(ann.token, 'GET');
    expect([g.statusCode, g.json(), g.headers['cache-control']]).toEqual([200, { ok: true, age_ok: null }, 'no-store']);
    clock += 1000;
    expect((await call(ann.token, 'POST', { ok: true })).json()).toEqual({ ok: true, age_ok: true });
    expect(ages.rows.get(ann.player)).toEqual({ age_ok: true, answered_at: clock });
    expect((await call(ann.token, 'GET')).json()).toEqual({ ok: true, age_ok: true });
    // 语音不开：/v1/parcels/voice/* 仍然一律 503，年龄答案不靠它
    const v = await app!.inject({ method: 'POST', url: VOICE_PATHS.age, payload: { ok: true }, headers: { authorization: `Bearer ${ann.token}` } });
    expect([v.statusCode, v.json()]).toEqual([503, { ok: false, code: 'VOICE_UNAVAILABLE' }]);
  });

  it('答过“没过”的改不成“过”；“过”可以改成“没过”', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    expect((await call(ann.token, 'POST', { ok: false })).json()).toEqual({ ok: true, age_ok: false });
    expect((await call(ann.token, 'POST', { ok: true })).json()).toEqual({ ok: true, age_ok: false });
    expect((await call(ann.token, 'GET')).json()).toEqual({ ok: true, age_ok: false });
    expect((await call(ben.token, 'POST', { ok: true })).json()).toEqual({ ok: true, age_ok: true });
    expect((await call(ben.token, 'POST', { ok: false })).json()).toEqual({ ok: true, age_ok: false });
    expect((await call(ben.token, 'GET')).json()).toEqual({ ok: true, age_ok: false });
  });

  it('游客和没登录回 401；答案不是 true / false 回 400；不记任何东西', async () => {
    await real();
    const ann = await account('Ann');
    expect((await call(undefined, 'GET')).statusCode).toBe(401);
    expect((await call(undefined, 'POST', { ok: true })).statusCode).toBe(401);
    const guest = (await app!.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token as string | undefined;
    if (guest) {
      expect((await call(guest, 'GET')).statusCode).toBe(401);
      expect((await call(guest, 'POST', { ok: true })).statusCode).toBe(401);
    }
    for (const bad of [{}, { ok: 'yes' }, { ok: 1 }, { ok: null }, [true], { age_ok: true }])
      expect((await call(ann.token, 'POST', bad)).json(), JSON.stringify(bad)).toEqual({ ok: false, code: 'SCHEMA' });
    expect(ages.rows.size).toBe(0);
  });

  it('删号时年龄答案一并删掉', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    for (const p of [ann, ben]) expect((await call(p.token, 'POST', { ok: true })).statusCode).toBe(200);
    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    expect(ages.rows.has(ann.player)).toBe(false);
    expect(ages.rows.has(ben.player)).toBe(true);
  });
});

describe('聊天查年龄（ParcelAges.check）和开关 PARCEL_CHAT_AGE_GATE', () => {
  it('没有记录、答“没过”回 403 AGE_GATE；答“过”放行；开关关着一律放行', async () => {
    const store = new MemoryAgeStore();
    const on = new ParcelAges(store), off = new ParcelAges(store, false);
    expect(await on.check('p1')).toEqual({ status: 403, code: AGE_GATE });
    expect(await off.check('p1')).toBeNull();
    await on.answer('p1', true);
    expect(await on.check('p1')).toBeNull();
    // 不缓存：别的进程（只跑 HTTP 的副本）改成“没过”，下一条就拦
    await store.set('p1', false, 2);
    expect(await on.check('p1')).toEqual({ status: 403, code: AGE_GATE });
    await on.answer('p2', false);
    expect(await on.check('p2')).toEqual({ status: 403, code: AGE_GATE });
    expect(await off.check('p2')).toBeNull();
  });

  it('答案存下以后通知 answered（语音离队用），钩子出错不影响回包', async () => {
    const seen: [string, boolean][] = [], logs: string[] = [];
    const a = new ParcelAges(new MemoryAgeStore(), true, () => 1, line => logs.push(line));
    a.answered = async (p, stored) => { seen.push([p, stored]); if (p === 'boom') throw new Error('x'); };
    expect(await a.answer('p1', false)).toEqual({ ok: true, age_ok: false });
    expect(await a.answer('p1', true)).toEqual({ ok: true, age_ok: false });
    expect(await a.answer('boom', true)).toEqual({ ok: true, age_ok: true });
    expect(seen).toEqual([['p1', false], ['p1', false], ['boom', true]]);
    expect(logs).toEqual(['age answer hook failed: x']);
  });

  it('PARCEL_CHAT_AGE_GATE 不设、空或 1 为开，0 为关，别的值拒绝启动', () => {
    expect(chatAgeGateFromEnv({})).toBe(true);
    expect(chatAgeGateFromEnv({ PARCEL_CHAT_AGE_GATE: '' })).toBe(true);
    expect(chatAgeGateFromEnv({ PARCEL_CHAT_AGE_GATE: '1' })).toBe(true);
    expect(chatAgeGateFromEnv({ PARCEL_CHAT_AGE_GATE: '0' })).toBe(false);
    for (const bad of ['on', 'off', 'true', '2', 'yes']) expect(chatAgeGateFromEnv({ PARCEL_CHAT_AGE_GATE: bad }), bad).toBeNull();
  });
});

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('PostgreSQL', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  it('新接口写进 parcel_age_answers，和语音读的是同一张表；“没过”改不成“过”；删号级联', async () => {
    await truncateAll(pool);
    const id = randomUUID();
    await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at) VALUES ($1, $2, 0, 0)', [id, 'acct:' + id]);
    const a = new ParcelAges(new PgAgeStore(pool));
    expect(await a.status(id)).toEqual({ ok: true, age_ok: null });
    expect(await a.check(id)).toEqual({ status: 403, code: AGE_GATE });
    expect(await a.answer(id, true)).toEqual({ ok: true, age_ok: true });
    expect(await a.check(id)).toBeNull();
    expect(await a.answer(id, false)).toEqual({ ok: true, age_ok: false });
    expect(await a.answer(id, true)).toEqual({ ok: true, age_ok: false });
    expect((await pool.query('SELECT age_ok FROM parcel_age_answers WHERE player_id = $1', [id])).rows).toEqual([{ age_ok: false }]);
    await pool.query('DELETE FROM players WHERE id = $1', [id]);
    expect((await pool.query('SELECT 1 FROM parcel_age_answers WHERE player_id = $1', [id])).rowCount).toBe(0);
  });
});
