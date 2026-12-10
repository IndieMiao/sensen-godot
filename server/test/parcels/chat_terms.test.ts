/**
 * 第一次聊天前同意使用条款（C-526）。
 * - 没同意时 check 回 403 TERMS_REQUIRED（发消息的路径据此拒绝）；同意当前版本后放行。
 * - 同意记在服务端（时间和版本），同一账号在另一台设备上登录不用再同意。
 * - 条款版本升上去以后，同意过旧版本的人算没同意，要再同意一次；旧版本的记录留着；客户端拿旧版本来同意回 409。
 * - 只认正式账号；删号时同意记录一并删除。
 * 前面走 buildApp 的真实账号（内存存储）；最后一段在 PostgreSQL 上核对 PgChatTermsStore 和级联删除（没有 TEST_DATABASE_URL 时跳过）。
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
import { CHAT_TERMS_PATH, ChatTerms, chatTermsFromEnv, MemoryChatTermsStore, PgChatTermsStore, TERMS_OUTDATED, TERMS_REQUIRED, VOICE_CHAT_TERMS_VERSION,
  type ChatTermsConfig } from '../../src/parcels/chat_terms.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { newInstallKey } from '../../src/http/auth.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const URL_V1 = 'https://gensen.app/terms-test';

let app: FastifyInstance | undefined;
let termsStore: MemoryChatTermsStore;
let clock = Date.UTC(2026, 11, 8, 6);
afterEach(async () => { await app?.close(); app = undefined; });

/** 一个服务端（内存存储）。store / termsStore 可以接着用，模拟改了 CHAT_TERMS_VERSION 重启。 */
async function real(terms: ChatTermsConfig = { version: 1, url: URL_V1 }, store?: MemoryStore) {
  const s = store ?? new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock,
    contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
  if (!store) termsStore = new MemoryChatTermsStore();
  app = await buildApp({ store: s, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock,
    parcels: { store: new MemoryParcelStore(id => s.displayNameOf(id)), rules, reselect: false }, parcelChatTerms: termsStore, chatTerms: terms });
  return s;
}
let network = 0;
async function account(name: string): Promise<{ token: string; player: string }> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: `198.51.100.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  return { token: res.json().token, player: res.json().player_id };
}
/** 同一账号在另一台设备上登录：新的 token。 */
async function login(name: string): Promise<string> {
  const res = await app!.inject({ method: 'POST', url: '/v1/auth/email/login', remoteAddress: `203.0.113.${++network % 250}`,
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse' } });
  expect(res.statusCode).toBe(200);
  return res.json().token;
}
const call = (token: string | undefined, method: 'GET' | 'POST', payload?: unknown) =>
  app!.inject({ method, url: CHAT_TERMS_PATH, ...(payload !== undefined ? { payload: payload as object } : {}),
    headers: token ? { authorization: `Bearer ${token}` } : {} });

describe('没同意时发不出消息，服务端也会拒绝', () => {
  it('新账号：GET 回当前版本、地址、没同意；check 回 403 TERMS_REQUIRED；同意以后放行', async () => {
    await real();
    const ann = await account('Ann');
    const g = await call(ann.token, 'GET');
    expect(g.statusCode).toBe(200);
    expect(g.json()).toEqual({ ok: true, version: 1, url: URL_V1, agreed: false, agreed_version: null, agreed_at: null });

    const gate = new ChatTerms(termsStore, { version: 1, url: URL_V1 }, () => clock);
    expect(await gate.check(ann.player)).toEqual({ status: 403, code: TERMS_REQUIRED, version: 1 });

    clock += 1000;
    const p = await call(ann.token, 'POST', { version: 1 });
    expect(p.statusCode).toBe(200);
    expect(p.json()).toEqual({ ok: true, version: 1, agreed_at: clock });
    expect(await gate.check(ann.player)).toBeNull();
    expect((await call(ann.token, 'GET')).json()).toMatchObject({ agreed: true, agreed_version: 1, agreed_at: clock });
  });

  it('check 只缓存已同意的：别的进程记下的同意，下一次 check 就放行', async () => {
    const store = new MemoryChatTermsStore();
    const gate = new ChatTerms(store, { version: 1, url: '' }, () => clock);
    expect(await gate.check('p1')).toMatchObject({ code: TERMS_REQUIRED });
    await store.agree('p1', 1, clock);   // 只跑 HTTP 的副本记的
    expect(await gate.check('p1')).toBeNull();
    // 已放行的不再读库
    let reads = 0;
    const latest = store.latest.bind(store);
    store.latest = async p => { reads++; return latest(p); };
    expect(await gate.check('p1')).toBeNull();
    expect(reads).toBe(0);
  });

  it('游客和没登录回 401；版本不是正整数回 400；不记任何东西', async () => {
    await real();
    const ann = await account('Ann');
    expect((await call(undefined, 'GET')).statusCode).toBe(401);
    expect((await call(undefined, 'POST', { version: 1 })).statusCode).toBe(401);
    const guest = (await app!.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token as string | undefined;
    if (guest) {
      expect((await call(guest, 'GET')).statusCode).toBe(401);
      expect((await call(guest, 'POST', { version: 1 })).statusCode).toBe(401);
    }
    for (const bad of [{}, { version: 0 }, { version: -1 }, { version: 1.5 }, { version: '1' }, { version: 10000 }, [1], null])
      expect((await call(ann.token, 'POST', bad ?? undefined)).statusCode, JSON.stringify(bad)).toBe(400);
    expect(termsStore.rows.size).toBe(0);
  });
});

describe('同意后服务端有时间和条款版本记录，换设备不用再同意', () => {
  it('记下版本和第一次同意的时间；另一台设备登录后 GET 已同意；重复同意不改时间', async () => {
    await real();
    const ann = await account('Ann');
    const at = clock;
    expect((await call(ann.token, 'POST', { version: 1 })).json()).toEqual({ ok: true, version: 1, agreed_at: at });
    expect([...termsStore.rows.get(ann.player)!.entries()]).toEqual([[1, at]]);

    clock += 60_000;
    const phone2 = await login('Ann');
    expect(phone2).not.toBe(ann.token);
    expect((await call(phone2, 'GET')).json()).toEqual({ ok: true, version: 1, url: URL_V1, agreed: true, agreed_version: 1, agreed_at: at });
    expect((await call(phone2, 'POST', { version: 1 })).json()).toEqual({ ok: true, version: 1, agreed_at: at });
    // 别人没同意
    const ben = await account('Ben');
    expect((await call(ben.token, 'GET')).json()).toMatchObject({ agreed: false });
  });
});

describe('条款版本升级后会再问一次', () => {
  it('升到 2 以后：同意过 1 的人 GET 没同意（agreed_version 1）、check 拒绝；拿 1 来同意回 409 和当前版本；同意 2 后放行，两条记录都在', async () => {
    const store = await real({ version: 1, url: URL_V1 });
    const ann = await account('Ann');
    await call(ann.token, 'POST', { version: 1 });
    const at1 = clock;
    await app!.close();

    clock += 86_400_000;
    await real({ version: 2, url: 'https://gensen.app/terms-v2' }, store);   // 同一份数据，改了 CHAT_TERMS_VERSION 重启
    expect((await call(ann.token, 'GET')).json()).toEqual({ ok: true, version: 2, url: 'https://gensen.app/terms-v2', agreed: false,
      agreed_version: 1, agreed_at: at1 });
    const gate = new ChatTerms(termsStore, { version: 2, url: '' }, () => clock);
    expect(await gate.check(ann.player)).toEqual({ status: 403, code: TERMS_REQUIRED, version: 2 });

    const stale = await call(ann.token, 'POST', { version: 1 });
    expect(stale.statusCode).toBe(409);
    expect(stale.json()).toEqual({ ok: false, code: TERMS_OUTDATED, version: 2 });

    expect((await call(ann.token, 'POST', { version: 2 })).json()).toEqual({ ok: true, version: 2, agreed_at: clock });
    expect(await gate.check(ann.player)).toBeNull();
    expect([...termsStore.rows.get(ann.player)!.entries()]).toEqual([[1, at1], [2, clock]]);
  });

  it('进程里缓存过“已同意 1”的 check，换成版本 2 的配置后也拒绝', async () => {
    const store = new MemoryChatTermsStore();
    await store.agree('p1', 1, 0);
    const v1 = new ChatTerms(store, { version: 1, url: '' });
    expect(await v1.check('p1')).toBeNull();
    const v2 = new ChatTerms(store, { version: 2, url: '' });
    expect(await v2.check('p1')).toMatchObject({ code: TERMS_REQUIRED, version: 2 });
  });
});

describe('删号和配置', () => {
  it('删号后同意记录一并删除', async () => {
    await real();
    const ann = await account('Ann'), ben = await account('Ben');
    await call(ann.token, 'POST', { version: 1 }); await call(ben.token, 'POST', { version: 1 });
    const del = await app!.inject({ method: 'POST', url: '/v1/account/delete', payload: { email: 'ann@example.com', password: 'correct horse' } });
    expect(del.json()).toMatchObject({ ok: true, deleted: true });
    expect([...termsStore.rows.keys()]).toEqual([ben.player]);
  });

  it('CHAT_TERMS_VERSION / CHAT_TERMS_URL：不设为 1 和空；版本 1–9999 的整数，地址空或 https；别的不让启动', () => {
    expect(chatTermsFromEnv({})).toEqual({ version: 1, url: '' });
    expect(chatTermsFromEnv({ CHAT_TERMS_VERSION: '3', CHAT_TERMS_URL: ' https://gensen.app/terms ' })).toEqual({ version: 3, url: 'https://gensen.app/terms' });
    expect(chatTermsFromEnv({ CHAT_TERMS_VERSION: '9999' })).toEqual({ version: 9999, url: '' });
    for (const bad of [{ CHAT_TERMS_VERSION: '0' }, { CHAT_TERMS_VERSION: '10000' }, { CHAT_TERMS_VERSION: '1.5' }, { CHAT_TERMS_VERSION: 'v2' },
      { CHAT_TERMS_URL: 'http://gensen.app/terms' }, { CHAT_TERMS_URL: 'gensen.app/terms' }, { CHAT_TERMS_URL: 'javascript:alert(1)' }])
      expect(chatTermsFromEnv(bad), JSON.stringify(bad)).toBeNull();
  });

  it('开着语音：不设为第 2 版（写了语音的条款，SEN-C-559），设得比 2 低不让启动；关着语音仍是第 1 版', () => {
    expect(VOICE_CHAT_TERMS_VERSION).toBe(2);
    expect(chatTermsFromEnv({}, false)).toEqual({ version: 1, url: '' });
    expect(chatTermsFromEnv({}, true)).toEqual({ version: 2, url: '' });
    expect(chatTermsFromEnv({ CHAT_TERMS_VERSION: '2', CHAT_TERMS_URL: 'https://gensen.app/terms-dynamic-farm' }, true))
      .toEqual({ version: 2, url: 'https://gensen.app/terms-dynamic-farm' });
    expect(chatTermsFromEnv({ CHAT_TERMS_VERSION: '3' }, true)).toEqual({ version: 3, url: '' });
    expect(chatTermsFromEnv({ CHAT_TERMS_VERSION: '1' }, true)).toBeNull();
    expect(chatTermsFromEnv({ CHAT_TERMS_VERSION: '1' }, false)).toEqual({ version: 1, url: '' });
  });

  it('没有地块服务（不是动态农场的服务端）时不挂这两个接口', async () => {
    const s = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
    app = await buildApp({ store: s, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock });
    const ann = await account('Ann');
    expect((await call(ann.token, 'GET')).statusCode).toBe(404);
  });
});

const DSN = process.env.TEST_DATABASE_URL;
describe.skipIf(!DSN)('PostgreSQL：PgChatTermsStore 和级联删除', () => {
  let pool: pg.Pool;
  beforeAll(async () => { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); });
  afterAll(async () => { await pool?.end(); });

  it('每个版本一行，重复同意不改时间，最高版本为准；版本必须为正；删号随 players 级联删除', async () => {
    await truncateAll(pool);
    const ids: string[] = [];
    for (const name of ['Ann', 'Ben']) {
      const user = randomUUID(), player = randomUUID();
      await pool.query('INSERT INTO users (id, email, created_at, last_seen_at, display_name) VALUES ($1, $2, 0, 0, $3)', [user, `${player}@example.com`, name]);
      await pool.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at, user_id) VALUES ($1, $2, 0, 0, $3)', [player, 'acct:' + player, user]);
      ids.push(player);
    }
    const [ann, ben] = ids as [string, string];
    const store = new PgChatTermsStore(pool);
    expect(await store.latest(ann)).toBeNull();
    expect(await store.agree(ann, 1, 100)).toEqual({ version: 1, agreed_at: 100 });
    expect(await store.agree(ann, 1, 200)).toEqual({ version: 1, agreed_at: 100 });
    expect(await store.agree(ann, 2, 300)).toEqual({ version: 2, agreed_at: 300 });
    expect(await store.latest(ann)).toEqual({ version: 2, agreed_at: 300 });
    await store.agree(ben, 1, 400);
    await expect(pool.query('INSERT INTO parcel_chat_terms (player_id, version, agreed_at) VALUES ($1, 0, 0)', [ben])).rejects.toThrow();
    const gate = new ChatTerms(store, { version: 2, url: '' });
    expect(await gate.check(ann)).toBeNull();
    expect(await gate.check(ben)).toMatchObject({ code: TERMS_REQUIRED });

    await pool.query('DELETE FROM users WHERE id = (SELECT user_id FROM players WHERE id = $1)', [ann]);
    expect((await pool.query('SELECT player_id, version FROM parcel_chat_terms ORDER BY 1, 2')).rows).toEqual([{ player_id: ben, version: 1 }]);
  });
});
