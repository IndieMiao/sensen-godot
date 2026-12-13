/**
 * 动态农场最低版本门（SEN-C-749，src/parcels/version_gate.ts）：复用 P0 的 Update 门禁（gate.ts）。
 * - 默认（最低版本 0 或没有下载地址）什么都不拦，新旧客户端照旧。
 * - 开着时 /v1/parcels 下的接口和房间、社交两条 WebSocket 握手：x-df-version 低于最低版本、不带或读不出来回 426
 *   {ok:false, code:"update_required", url}；等于、高于最低版本照常。登录、删号、Journey 自己的接口不拦。
 * - 环境变量是下限，运行时文件（ops.sh gate 写）改了之后不重启就生效，改动记一行日志；文件坏了保持原样，删了回到环境变量。
 */
import type { FastifyInstance } from 'fastify';
import { mkdtempSync, rmSync, utimesSync, writeFileSync } from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import { WebSocket } from 'ws';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';
import { loadParcelOnline, ONLINE_PATH } from '../../src/parcels/online.js';
import { SOCIAL_PATH } from '../../src/parcels/social.js';
import { DF_VERSION_HEADER, ParcelVersionGate, RELOAD_MS } from '../../src/parcels/version_gate.js';

const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const content = loadContent(DEFAULT_CONTENT_DIR);
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const URL_A = 'https://example.test/dynamicfarm-0.5.0.apk';
const URL_B = 'https://example.test/dynamicfarm-0.5.1.apk';
const UPDATE = (url = URL_A) => ({ ok: false, code: 'update_required', url });

let tmp: string | undefined;
let app: FastifyInstance | undefined;
const sockets: WebSocket[] = [];
afterEach(async () => {
  for (const ws of sockets.splice(0)) ws.terminate();
  await app?.close();
  app = undefined;
  if (tmp) rmSync(tmp, { recursive: true, force: true });
  tmp = undefined;
});
function dir(): string { tmp = mkdtempSync(path.join(os.tmpdir(), 'df-gate-')); return tmp; }
/** The run-time file as ops.sh gate writes it, with its own modification time (seconds) so a change is always seen. */
function writeGate(file: string, body: object | string, mtime: number): void {
  writeFileSync(file, typeof body === 'string' ? body : JSON.stringify(body));
  utimesSync(file, mtime, mtime);
}
const v = (n: number | string) => ({ [DF_VERSION_HEADER]: String(n) });

describe('ParcelVersionGate', () => {
  it('refuses nothing by default, and nothing without a download url', () => {
    for (const env of [{}, { DF_MIN_VERSION: '0', DF_UPDATE_URL: URL_A }, { DF_MIN_VERSION: '9' }]) {
      const gate = new ParcelVersionGate(undefined, env);
      for (const headers of [{}, v(0), v(1), v('junk')]) expect(gate.check(headers)).toBeNull();
    }
    expect(new ParcelVersionGate(undefined, { DF_MIN_VERSION: '9' }).state()).toEqual({ min_version: 9, update_url: '', update_on: false });
  });

  it('refuses a version below the minimum, a missing one and an unreadable one; lets the minimum and above through', () => {
    const gate = new ParcelVersionGate(undefined, { DF_MIN_VERSION: '2026121201', DF_UPDATE_URL: URL_A });
    expect(gate.state()).toEqual({ min_version: 2026121201, update_url: URL_A, update_on: true });
    for (const headers of [v(2026121200), v(1), {}, v(''), v('2026121201a'), v('-1'), { [DF_VERSION_HEADER]: ['7', '2026121201'] }])
      expect(gate.check(headers)).toEqual({ status: 426, body: UPDATE() });
    for (const headers of [v(2026121201), v(' 2026121201 '), v(2026121202), { [DF_VERSION_HEADER]: ['2026121299'] }])
      expect(gate.check(headers)).toBeNull();
    // P0's header is not the dynamic farm's
    expect(gate.check({ 'x-p0-version': '2026121299' })).toEqual({ status: 426, body: UPDATE() });
  });

  it('takes a changed run-time file without a restart, logs it, and keeps the environment as the floor', () => {
    const file = path.join(dir(), 'gate.json');
    let now = 1_000_000;
    const lines: string[] = [];
    const gate = new ParcelVersionGate(file, { DF_MIN_VERSION: '5', DF_UPDATE_URL: URL_A }, () => now, l => lines.push(l));
    expect(gate.state()).toEqual({ min_version: 5, update_url: URL_A, update_on: true });
    writeGate(file, { min_version: 7, update_url: URL_B }, 1000);
    // looked at no more than once every RELOAD_MS
    expect(gate.state().min_version).toBe(5);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 7, update_url: URL_B, update_on: true });
    expect(gate.check(v(6))).toEqual({ status: 426, body: UPDATE(URL_B) });
    expect(gate.check(v(7))).toBeNull();
    expect(lines.map(l => JSON.parse(l))).toEqual([{ df_gate: 'reloaded', from: { min_version: 5, update_url: URL_A, update_on: true },
      to: { min_version: 7, update_url: URL_B, update_on: true }, at: now }]);
    // the file cannot go under the environment's minimum
    writeGate(file, { min_version: 3 }, 2000);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 5, update_url: URL_A, update_on: true });
    expect(gate.envFloor()).toBe(5);
    // a broken file keeps what is in force, and says so once
    writeGate(file, '{"min_version": 9', 3000);
    now += RELOAD_MS;
    expect(gate.state().min_version).toBe(5);
    now += RELOAD_MS;
    gate.state();
    expect(lines.filter(l => l.includes('"unreadable"'))).toHaveLength(1);
    // maintenance and features in the file are P0's only
    writeGate(file, { min_version: 0, maintenance: { on: true } }, 4000);
    now += RELOAD_MS;
    expect(gate.check(v(5))).toBeNull();
    // removed: back to the environment
    rmSync(file);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 5, update_url: URL_A, update_on: true });
  });

  it('turns on from a file written after the start and off again at minimum 0', () => {
    const file = path.join(dir(), 'gate.json');
    let now = 0;
    const gate = new ParcelVersionGate(file, {}, () => now, () => {});
    expect(gate.check({})).toBeNull();
    writeGate(file, { min_version: 10, update_url: URL_A }, 1000);
    now += RELOAD_MS;
    expect(gate.check(v(9))).toEqual({ status: 426, body: UPDATE() });
    writeGate(file, { min_version: 0, update_url: URL_A }, 2000);
    now += RELOAD_MS;
    expect(gate.check({})).toBeNull();
  });

  it('reads the file the server starts with, and ignores an unreadable one at start', () => {
    const file = path.join(dir(), 'gate.json');
    writeGate(file, { min_version: 4, update_url: URL_A }, 1000);
    expect(new ParcelVersionGate(file, {}).state()).toEqual({ min_version: 4, update_url: URL_A, update_on: true });
    writeGate(file, 'not json', 2000);
    const broken = new ParcelVersionGate(file, { DF_MIN_VERSION: '2', DF_UPDATE_URL: URL_A });
    expect(broken.loadError).toBeTruthy();
    expect(broken.state()).toEqual({ min_version: 2, update_url: URL_A, update_on: true });
  });

  // SEN-C-761: a file that is JSON but not an object used to reach state() and fail every parcel request with 500
  const NOT_A_GATE = ['null', '[]', '[1,2]', '5', '"on"', 'true'];

  it('ignores a file that is JSON but not an object at start: the environment holds, and it is reported', () => {
    const file = path.join(dir(), 'gate.json');
    for (const [i, body] of NOT_A_GATE.entries()) {
      writeGate(file, body, 1000 + i);
      const gate = new ParcelVersionGate(file, { DF_MIN_VERSION: '2', DF_UPDATE_URL: URL_A });
      expect(gate.loadError, body).toMatch(/^gate file is not a JSON object/);
      expect(gate.state(), body).toEqual({ min_version: 2, update_url: URL_A, update_on: true });
      expect(gate.check(v(2)), body).toBeNull();
      const off = new ParcelVersionGate(file, {});
      expect(off.state(), body).toEqual({ min_version: 0, update_url: '', update_on: false });
      expect(off.check({}), body).toBeNull();
    }
  });

  it('keeps the last good settings when the file turns into JSON that is not an object, and logs it', () => {
    const file = path.join(dir(), 'gate.json');
    let now = 0;
    const lines: string[] = [];
    const gate = new ParcelVersionGate(file, {}, () => now, l => lines.push(l));
    writeGate(file, { min_version: 10, update_url: URL_A }, 1000);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 10, update_url: URL_A, update_on: true });
    for (const [i, body] of NOT_A_GATE.entries()) {
      writeGate(file, body, 2000 + i);
      now += RELOAD_MS;
      expect(gate.state(), body).toEqual({ min_version: 10, update_url: URL_A, update_on: true });
      expect(gate.check(v(9)), body).toEqual({ status: 426, body: UPDATE() });
      expect(gate.check(v(10)), body).toBeNull();
    }
    const unreadable = lines.map(l => JSON.parse(l)).filter(l => l.df_gate === 'unreadable');
    expect(unreadable).toHaveLength(NOT_A_GATE.length);
    for (const l of unreadable) expect(l.kept).toEqual({ min_version: 10, update_url: URL_A, update_on: true });
    // fixed again: taken as usual
    writeGate(file, { min_version: 0 }, 3000);
    now += RELOAD_MS;
    expect(gate.check({})).toBeNull();
  });

  // SEN-C-762: one wrong-typed field used to discard the whole file
  it('ignores a wrong-typed field on its own at start: the environment stands in for it, the other fields are taken, it is reported', () => {
    const file = path.join(dir(), 'gate.json');
    const env = { DF_MIN_VERSION: '2', DF_UPDATE_URL: URL_A };
    const cases: [object, string, object][] = [
      [{ min_version: '9', update_url: URL_B }, 'min_version', { min_version: 2, update_url: URL_B, update_on: true }],
      [{ min_version: -1, update_url: URL_B }, 'min_version', { min_version: 2, update_url: URL_B, update_on: true }],
      [{ min_version: 1.5 }, 'min_version', { min_version: 2, update_url: URL_A, update_on: true }],
      [{ min_version: 9, update_url: 7 }, 'update_url', { min_version: 9, update_url: URL_A, update_on: true }],
      [{ min_version: 9, maintenance: 'on' }, 'maintenance', { min_version: 9, update_url: URL_A, update_on: true }],
      [{ min_version: 9, maintenance: null }, 'maintenance', { min_version: 9, update_url: URL_A, update_on: true }],
    ];
    for (const [i, [body, field, state]] of cases.entries()) {
      writeGate(file, body, 1000 + i);
      const gate = new ParcelVersionGate(file, env);
      const what = JSON.stringify(body);
      expect(gate.loadError, what).toBeUndefined();
      expect(gate.ignoredFields, what).toHaveLength(1);
      expect(gate.ignoredFields[0].startsWith(`${field} `), what).toBe(true);
      expect(gate.state(), what).toEqual(state);
    }
  });

  it('keeps the value in force for a wrong-typed field on a reload, takes the file\'s other fields, and logs the field', () => {
    const file = path.join(dir(), 'gate.json');
    let now = 0;
    const lines: string[] = [];
    const gate = new ParcelVersionGate(file, {}, () => now, l => lines.push(l));
    writeGate(file, { min_version: 10, update_url: URL_A }, 1000);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 10, update_url: URL_A, update_on: true });
    // a minimum written as a string: the gate stays shut at 10 (not opened by dropping to the environment's 0); the url changes
    writeGate(file, { min_version: '12', update_url: URL_B }, 2000);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 10, update_url: URL_B, update_on: true });
    expect(gate.check(v(9))).toEqual({ status: 426, body: UPDATE(URL_B) });
    // still wrong on the next change: still the 10 kept; a wrong url keeps URL_B while the minimum is taken
    writeGate(file, { min_version: 'twelve', update_url: URL_A }, 3000);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 10, update_url: URL_A, update_on: true });
    writeGate(file, { min_version: 12, update_url: 7 }, 4000);
    now += RELOAD_MS;
    expect(gate.state()).toEqual({ min_version: 12, update_url: URL_A, update_on: true });
    const reloads = lines.map(l => JSON.parse(l)).filter(l => l.df_gate === 'reloaded');
    expect(reloads.map(l => l.ignored)).toEqual([undefined, ['min_version is not a whole number ≥ 0 ("12")'],
      ['min_version is not a whole number ≥ 0 ("twelve")'], ['update_url is not a string (7)']]);
    expect(lines.filter(l => l.includes('"unreadable"'))).toHaveLength(0);
    // fixed: taken as usual, nothing ignored
    writeGate(file, { min_version: 0 }, 5000);
    now += RELOAD_MS;
    expect(gate.check({})).toBeNull();
    expect(JSON.parse(lines.at(-1)!).ignored).toBeUndefined();
  });
});

describe('the gate on the dynamic farm server', () => {
  const listen = async (a: FastifyInstance) => Number(new URL(await a.listen({ port: 0, host: '127.0.0.1' })).port);
  async function serve(gate?: ParcelVersionGate) {
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: Date.now,
      contentVersion: contentVersion(DEFAULT_CONTENT_DIR) });
    app = await buildApp({ store, content, contentVersion: contentVersion(DEFAULT_CONTENT_DIR), blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: Date.now,
      parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, reselect: false },
      parcelOnline: loadParcelOnline(DEFAULT_CONTENT_DIR), parcelFriendsOn: true, ...(gate ? { parcelGate: gate } : {}) });
    const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register', remoteAddress: '198.51.100.7',
      payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
    expect(res.statusCode).toBe(201);
    return { token: res.json().token as string };
  }
  const get = (url: string, token: string, headers: Record<string, string> = {}) =>
    app!.inject({ method: 'GET', url, headers: { authorization: `Bearer ${token}`, ...headers } });
  /** A WebSocket upgrade's outcome: 'open', or the refusal's status and JSON body. */
  function upgrade(port: number, pathname: string, headers: Record<string, string>): Promise<{ status: number; body?: unknown } | 'open'> {
    const ws = new WebSocket(`ws://127.0.0.1:${port}${pathname}`, { headers });
    sockets.push(ws);
    return new Promise((resolve, reject) => {
      ws.once('open', () => resolve('open'));
      ws.once('unexpected-response', (_req, res) => {
        let text = '';
        res.on('data', (d: Buffer) => { text += d; });
        res.on('end', () => resolve({ status: res.statusCode ?? 0, ...(text ? { body: JSON.parse(text) } : {}) }));
      });
      ws.once('error', reject);
    });
  }

  it('changes nothing at minimum 0 or without a gate: every request as before', async () => {
    for (const gate of [undefined, new ParcelVersionGate(undefined, { DF_MIN_VERSION: '0', DF_UPDATE_URL: URL_A })]) {
      const { token } = await serve(gate);
      for (const headers of [{}, v(1)]) {
        expect((await get('/v1/parcels/mine', token, headers)).statusCode).toBe(200);
        expect((await get('/v1/parcels/chat/terms', token, headers)).statusCode).toBe(200);
      }
      const port = await listen(app!);
      expect(await upgrade(port, ONLINE_PATH, { authorization: `Bearer ${token}` })).toBe('open');
      expect(await upgrade(port, SOCIAL_PATH, { authorization: `Bearer ${token}` })).toBe('open');
      for (const ws of sockets.splice(0)) ws.terminate();
      await app!.close();
      app = undefined;
    }
  });

  it('refuses an old client on the parcel routes and both connections, and lets a current one play', async () => {
    const { token } = await serve(new ParcelVersionGate(undefined, { DF_MIN_VERSION: '2026121201', DF_UPDATE_URL: URL_A }));
    for (const headers of [{}, v(2026121200)]) {
      for (const url of ['/v1/parcels/mine', '/v1/parcels?bbox=1,2,3,4', '/v1/parcels/starter-zone', '/v1/parcels/chat/terms',
        '/v1/%70arcels/mine', '/v1/parcels/no-such-route']) {
        const res = await get(url, token, headers);
        expect(res.statusCode, url).toBe(426);
        expect(res.json(), url).toEqual(UPDATE());
      }
      const post = await app!.inject({ method: 'POST', url: '/v1/parcels/mine/commands', payload: {},
        headers: { authorization: `Bearer ${token}`, ...headers } });
      expect(post.statusCode).toBe(426);
      // not the dynamic farm's own routes: sign-in, the account (and its deletion), Journey's
      expect((await get('/v1/users/me', token, headers)).statusCode).toBe(200);
      expect((await get('/v1/healthz', token, headers)).statusCode).toBe(200);
    }
    for (const headers of [v(2026121201), v(2026121300)]) {
      expect((await get('/v1/parcels/mine', token, headers)).statusCode).toBe(200);
      expect((await get('/v1/parcels/chat/terms', token, headers)).statusCode).toBe(200);
    }
    const port = await listen(app!);
    const auth = { authorization: `Bearer ${token}` };
    for (const pathname of [ONLINE_PATH, SOCIAL_PATH]) {
      expect(await upgrade(port, pathname, auth)).toEqual({ status: 426, body: UPDATE() });
      expect(await upgrade(port, pathname, { ...auth, ...v(2026121200) })).toEqual({ status: 426, body: UPDATE() });
      expect(await upgrade(port, pathname, { ...auth, ...v(2026121201) })).toBe('open');
    }
  });

  it('answers a parcel request, not 500, while the run-time file is JSON but not a gate object (SEN-C-761)', async () => {
    const file = path.join(dir(), 'gate.json');
    writeGate(file, 'null', 1000);
    let now = Date.now();
    const gate = new ParcelVersionGate(file, {}, () => now, () => {});
    const { token } = await serve(gate);
    expect((await get('/v1/parcels/mine', token)).statusCode).toBe(200);
    writeGate(file, { min_version: 30, update_url: URL_A }, 2000);
    now += RELOAD_MS;
    expect((await get('/v1/parcels/mine', token, v(29))).statusCode).toBe(426);
    for (const [i, body] of ['null', '[]', '7'].entries()) {
      writeGate(file, body, 3000 + i);
      now += RELOAD_MS;
      expect((await get('/v1/parcels/mine', token, v(29))).statusCode, body).toBe(426);
      expect((await get('/v1/parcels/mine', token, v(30))).statusCode, body).toBe(200);
      expect((await get('/v1/healthz', token)).json(), body).toMatchObject({ df_min_version: 30, df_update_url: URL_A });
    }
  });

  it('follows the run-time file while running: on, changed, off', async () => {
    const file = path.join(dir(), 'gate.json');
    let now = Date.now();
    const gate = new ParcelVersionGate(file, {}, () => now, () => {});
    const { token } = await serve(gate);
    expect((await get('/v1/parcels/mine', token)).statusCode).toBe(200);
    writeGate(file, { min_version: 30, update_url: URL_A }, 1000);
    now += RELOAD_MS;
    expect((await get('/v1/parcels/mine', token, v(29))).json()).toEqual(UPDATE());
    writeGate(file, { min_version: 30, update_url: URL_B }, 2000);
    now += RELOAD_MS;
    expect((await get('/v1/parcels/mine', token, v(29))).json()).toEqual(UPDATE(URL_B));
    expect((await get('/v1/parcels/mine', token, v(30))).statusCode).toBe(200);
    writeGate(file, { min_version: 0 }, 3000);
    now += RELOAD_MS;
    expect((await get('/v1/parcels/mine', token)).statusCode).toBe(200);
  });
});
