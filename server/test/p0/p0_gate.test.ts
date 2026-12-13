/** SYS-UPDATE / SYS-MAINT on the server (SGODOT-232; contract with 刘邦's two full-screen cards, §10.7.1). */
import Fastify from 'fastify';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { afterEach, describe, expect, it } from 'vitest';
import WebSocket from 'ws';
import { registerP0Admin } from '../../src/p0/admin.js';
import { loadP0Content } from '../../src/p0/content.js';
import { P0Gate, isoMinute } from '../../src/p0/gate.js';
import { guardOptionsFromEnv, registerP0Guard } from '../../src/p0/guard.js';
import { registerP0Online } from '../../src/p0/online/hub.js';
import { loadOutposts } from '../../src/p0/online/outposts.js';
import { OutpostRooms } from '../../src/p0/online/rooms.js';
import { registerP0Routes } from '../../src/p0/routes.js';
import { P0Store } from '../../src/p0/store.js';

const c = loadP0Content();
const T0 = Date.UTC(2026, 9, 9, 2);
const KEY = 'gate-demo-key';
const ADMIN = 'gate-admin-key';
const H = { 'x-p0-player': 'gate-player-01', 'x-p0-key': KEY };
const dirs: string[] = [];
const closers: (() => Promise<unknown>)[] = [];
afterEach(async () => {
  for (const close of closers.splice(0)) await close();
  for (const d of dirs.splice(0)) rmSync(d, { recursive: true, force: true });
});
const tmp = () => { const d = mkdtempSync(path.join(tmpdir(), 'p0-gate-')); dirs.push(d); return d; };

async function server(gate: P0Gate) {
  const app = Fastify({ bodyLimit: 32 * 1024 });
  await registerP0Guard(app, guardOptionsFromEnv({ P0_ACCESS_KEYS: KEY }), gate);
  registerP0Routes(app, { content: c, store: new P0Store(c), now: () => T0, dev: false });
  registerP0Online(app, { rooms: new OutpostRooms(loadOutposts()), keys: [KEY], gate });
  app.get('/v1/healthz', async () => ({ ok: true, ...gate.state() }));
  closers.push(() => app.close());
  return app;
}

describe('the gate rules', () => {
  it('lets everything through by default', () => {
    const g = new P0Gate(undefined, {});
    expect(g.state()).toEqual({ maintenance: { on: false }, min_version: 0, update_url: '', update_on: false, features: [], features_on: false });
    expect(g.check({})).toBeNull();   // no x-p0-features either: nothing is required unless P0_REQUIRE_FEATURES says so
    expect(g.check({ 'x-p0-version': '1' })).toBeNull();
  });

  it('426 below the minimum; no header always passes; an unreadable version counts as too old', () => {
    const g = new P0Gate(undefined, { P0_MIN_VERSION: '2026100901', P0_UPDATE_URL: 'https://example.test/p0.apk' });
    expect(g.check({ 'x-p0-version': '2026100900' })).toEqual({ status: 426, body: { ok: false, code: 'update_required', url: 'https://example.test/p0.apk' } });
    expect(g.check({ 'x-p0-version': '2026100901' })).toBeNull();
    expect(g.check({ 'x-p0-version': '2026100902' })).toBeNull();
    expect(g.check({})).toBeNull();
    expect(g.check({ 'x-p0-version': '' })).toBeNull();
    expect(g.check({ 'x-p0-version': 'p0-0.1.1' })?.status).toBe(426);
  });

  it('no download url, no minimum (李白 / 苏烈 on #85): an Update card with nowhere to go would strand the player', () => {
    const g = new P0Gate(undefined, { P0_MIN_VERSION: '9' });
    expect(g.state()).toMatchObject({ min_version: 9, update_url: '', update_on: false });
    expect(g.check({ 'x-p0-version': '1' })).toBeNull();
  });

  it("the wipe's second guard (396 ①): without every required feature, 426 like the minimum; no header is no feature", () => {
    const g = new P0Gate(undefined, { P0_REQUIRE_FEATURES: ' save_v7 ', P0_UPDATE_URL: 'https://example.test/p0.apk' });
    const refused = { status: 426, body: { ok: false, code: 'update_required', url: 'https://example.test/p0.apk' } };
    expect(g.state()).toMatchObject({ features: ['save_v7'], features_on: true, update_on: false });
    expect(g.check({})).toEqual(refused);                                                       // a build from before features
    expect(g.check({ 'x-p0-features': 'choose_home,guide_v3,locals' })).toEqual(refused);       // 0.2.x before the wipe
    expect(g.check({ 'x-p0-features': 'choose_home,guide_v3,locals,save_v7' })).toBeNull();     // 397's
    expect(g.check({ 'x-p0-features': 'choose_home, save_v7 ,locals' })).toBeNull();
    expect(g.check({ 'x-p0-features': ['choose_home', 'save_v7'] as unknown as string })).toBeNull();
    expect(g.check({ 'x-p0-features': 'save_v70' })).toEqual(refused);                         // a name, not a prefix
  });

  it('no download url, the features are not enforced either: the start-up warns instead (as the minimum)', () => {
    const g = new P0Gate(undefined, { P0_REQUIRE_FEATURES: 'save_v7' });
    expect(g.state()).toMatchObject({ features: ['save_v7'], features_on: false });
    expect(g.check({})).toBeNull();
  });

  it('503 while in maintenance, back_at in UTC ISO to the second, absent when unknown', () => {
    expect(new P0Gate(undefined, { P0_MAINT: '1' }).check({})).toEqual({ status: 503, body: { ok: false, code: 'maintenance' } });
    const g = new P0Gate(undefined, { P0_MAINT: '1', P0_MAINT_UNTIL: '2026-10-09T14:30:00+08:00' });
    expect(g.check({})).toEqual({ status: 503, body: { ok: false, code: 'maintenance', back_at: '2026-10-09T06:30:00Z' } });
    expect(isoMinute('not a time')).toBeUndefined();
  });

  it('Update wins over Maintenance (§10.7.1): an old client sees Update once', () => {
    const g = new P0Gate(undefined, { P0_MAINT: '1', P0_MIN_VERSION: '5', P0_UPDATE_URL: 'https://example.test/p0.apk' });
    expect(g.check({ 'x-p0-version': '4' })?.status).toBe(426);
    expect(g.check({ 'x-p0-version': '5' })?.status).toBe(503);
    expect(g.check({})?.status).toBe(503);
  });

  it('run-time changes persist and survive a restart; the environment can only make it stricter', () => {
    const file = path.join(tmp(), 'gate.json');
    const g = new P0Gate(file, { P0_MIN_VERSION: '3', P0_UPDATE_URL: 'https://example.test/p0.apk' });
    g.setMaintenance(true, '2026-10-09T06:30:00Z');
    g.setMinVersion(7, 'https://example.test/new.apk');
    expect(JSON.parse(readFileSync(file, 'utf8'))).toMatchObject({ maintenance: { on: true, back_at: '2026-10-09T06:30:00Z' }, min_version: 7 });
    const again = new P0Gate(file, { P0_MIN_VERSION: '3' });
    expect(again.state()).toEqual({ maintenance: { on: true, back_at: '2026-10-09T06:30:00Z' }, min_version: 7, update_url: 'https://example.test/new.apk', update_on: true,
      features: [], features_on: false });
    again.setMinVersion(1);
    expect(again.state().min_version).toBe(3);                                // the environment's floor stays
    again.setMaintenance(false);
    expect(new P0Gate(file, { P0_MAINT: '1' }).state().maintenance.on).toBe(true);   // P0_MAINT=1 keeps it on
    expect(new P0Gate(file, {}).state().maintenance).toEqual({ on: false });
  });

  it('a gate.json that is JSON but not an object is ignored and reported, never thrown at a request (SEN-C-761)', () => {
    const file = path.join(tmp(), 'gate.json');
    for (const body of ['null', '[]', '3', '"x"', 'false']) {
      writeFileSync(file, body);
      const g = new P0Gate(file, { P0_MIN_VERSION: '3', P0_UPDATE_URL: 'https://example.test/p0.apk' });
      expect(g.loadError, body).toMatch(/^gate file is not a JSON object/);
      expect(g.state(), body).toMatchObject({ maintenance: { on: false }, min_version: 3, update_url: 'https://example.test/p0.apk', update_on: true });
      expect(g.check({ 'x-p0-version': '3' }), body).toBeNull();
    }
    // what save() itself writes is fine
    writeFileSync(file, JSON.stringify({ maintenance: { on: false, back_at: null }, min_version: 0 }));
    const saved = new P0Gate(file, {});
    expect(saved.loadError).toBeUndefined();
    expect(saved.ignoredFields).toEqual([]);
  });

  // SEN-C-762: one wrong-typed field used to discard the whole file, maintenance.on:true with it
  it('a wrong-typed field is ignored on its own and named; the rest of the file, maintenance first, stays in force', () => {
    const file = path.join(tmp(), 'gate.json');
    const env = { P0_MIN_VERSION: '3', P0_UPDATE_URL: 'https://example.test/env.apk' };
    const cases: [object, string, object][] = [
      [{ maintenance: { on: true, back_at: '2026-10-09T06:30:00Z' }, min_version: '7' }, 'min_version',
        { maintenance: { on: true, back_at: '2026-10-09T06:30:00Z' }, min_version: 3, update_url: 'https://example.test/env.apk' }],
      [{ maintenance: { on: true }, min_version: 1.5 }, 'min_version', { maintenance: { on: true }, min_version: 3 }],
      [{ maintenance: { on: true }, min_version: -1 }, 'min_version', { maintenance: { on: true }, min_version: 3 }],
      [{ maintenance: { on: true }, min_version: 9, update_url: 7 }, 'update_url',
        { maintenance: { on: true }, min_version: 9, update_url: 'https://example.test/env.apk', update_on: true }],
      [{ maintenance: { on: true, back_at: 5 }, min_version: 9 }, 'maintenance.back_at', { maintenance: { on: true }, min_version: 9 }],
      [{ maintenance: { on: 'yes' }, min_version: 9, update_url: 'https://example.test/file.apk' }, 'maintenance.on',
        { maintenance: { on: false }, min_version: 9, update_url: 'https://example.test/file.apk' }],
      [{ maintenance: [], min_version: 9 }, 'maintenance', { maintenance: { on: false }, min_version: 9 }],
      [{ maintenance: 'on', min_version: 9 }, 'maintenance', { maintenance: { on: false }, min_version: 9 }],
    ];
    for (const [body, field, state] of cases) {
      writeFileSync(file, JSON.stringify(body));
      const g = new P0Gate(file, env);
      const what = JSON.stringify(body);
      expect(g.loadError, what).toBeUndefined();
      expect(g.ignoredFields, what).toHaveLength(1);
      expect(g.ignoredFields[0], what).toMatch(new RegExp(`^${field.replace('.', '\\.')} `));
      expect(g.state(), what).toMatchObject(state);
    }
    // the case of the card: maintenance on, a minimum written as a string — still 503 for every request, the minimum the environment's
    writeFileSync(file, JSON.stringify({ maintenance: { on: true }, min_version: '7', update_url: 'https://example.test/file.apk' }));
    const g = new P0Gate(file, env);
    expect(g.ignoredFields).toEqual(['min_version is not a whole number ≥ 0 ("7")']);
    expect(g.check({ 'x-p0-version': '9' })).toEqual({ status: 503, body: { ok: false, code: 'maintenance' } });
    expect(g.check({ 'x-p0-version': '2' })?.status).toBe(426);   // Update still wins, at the environment's minimum 3
    // the next admin write keeps the good fields and anything it does not know, and leaves the wrong one out
    writeFileSync(file, JSON.stringify({ maintenance: { on: true }, min_version: '7', note: 'hand edit' }));
    new P0Gate(file, {}).setMinVersion(5);
    expect(JSON.parse(readFileSync(file, 'utf8'))).toEqual({ maintenance: { on: true }, min_version: 5, note: 'hand edit' });
  });

  it("an empty url clears the run-time one: the environment's url and minimum apply again (苏烈 on #85)", () => {
    const g = new P0Gate(undefined, { P0_MIN_VERSION: '4', P0_UPDATE_URL: 'https://example.test/env.apk' });
    g.setMinVersion(6, 'https://example.test/run.apk');
    expect(g.state()).toMatchObject({ min_version: 6, update_url: 'https://example.test/run.apk', update_on: true });
    g.setMinVersion(0, '');
    expect(g.state()).toMatchObject({ min_version: 4, update_url: 'https://example.test/env.apk', update_on: true });
    expect(g.check({ 'x-p0-version': '3' })?.status).toBe(426);
  });
});

describe('the gated server', () => {
  it('answers every /v1/p0 route with 503 in maintenance; the health check stays open; the key is checked first', async () => {
    const gate = new P0Gate(undefined, {});
    const app = await server(gate);
    expect((await app.inject({ method: 'GET', url: '/v1/p0/state', headers: H })).statusCode).toBe(200);
    gate.setMaintenance(true, '2026-10-09T06:30:00Z');
    for (const [method, url] of [['GET', '/v1/p0/state'], ['GET', '/v1/p0/presence'], ['POST', '/v1/p0/commands'], ['POST', '/v1/p0/telemetry']] as const) {
      const r = await app.inject({ method, url, headers: H, ...(method === 'POST' ? { payload: { type: 'rest' } } : {}) });
      expect(r.statusCode).toBe(503);
      expect(r.json()).toEqual({ ok: false, code: 'maintenance', back_at: '2026-10-09T06:30:00Z' });
    }
    expect((await app.inject({ method: 'GET', url: '/v1/p0/state', headers: { 'x-p0-player': 'gate-player-01' } })).statusCode).toBe(401);
    const health = await app.inject({ method: 'GET', url: '/v1/healthz' });
    expect(health.statusCode).toBe(200);
    expect(health.json().maintenance).toEqual({ on: true, back_at: '2026-10-09T06:30:00Z' });
    gate.setMaintenance(false);
    expect((await app.inject({ method: 'GET', url: '/v1/p0/state', headers: H })).statusCode).toBe(200);
  });

  it('stays in maintenance on every /v1/p0 route when gate.json has one wrong-typed field besides maintenance.on (SEN-C-762)', async () => {
    const file = path.join(tmp(), 'gate.json');
    writeFileSync(file, JSON.stringify({ maintenance: { on: true, back_at: '2026-10-09T06:30:00Z' }, min_version: '7' }));
    const app = await server(new P0Gate(file, {}));
    for (const [method, url] of [['GET', '/v1/p0/state'], ['GET', '/v1/p0/presence'], ['POST', '/v1/p0/commands']] as const) {
      const r = await app.inject({ method, url, headers: H, ...(method === 'POST' ? { payload: { type: 'rest' } } : {}) });
      expect(r.statusCode, url).toBe(503);
      expect(r.json(), url).toEqual({ ok: false, code: 'maintenance', back_at: '2026-10-09T06:30:00Z' });
    }
    expect((await app.inject({ method: 'GET', url: '/v1/healthz' })).statusCode).toBe(200);
  });

  it('answers an old client with 426 and its download url; a current one or one without the header plays', async () => {
    const app = await server(new P0Gate(undefined, { P0_MIN_VERSION: '2026100901', P0_UPDATE_URL: 'https://example.test/p0.apk' }));
    const old = await app.inject({ method: 'GET', url: '/v1/p0/state', headers: { ...H, 'x-p0-version': '2' } });
    expect(old.statusCode).toBe(426);
    expect(old.json()).toEqual({ ok: false, code: 'update_required', url: 'https://example.test/p0.apk' });
    expect((await app.inject({ method: 'GET', url: '/v1/p0/state', headers: { ...H, 'x-p0-version': '2026100901' } })).statusCode).toBe(200);
    expect((await app.inject({ method: 'GET', url: '/v1/p0/state', headers: H })).statusCode).toBe(200);
  });

  it("refuses a request without save_v7 with 426 on every /v1/p0 route, presence too; the health check stays open (396 ①)", async () => {
    const app = await server(new P0Gate(undefined, { P0_REQUIRE_FEATURES: 'save_v7', P0_UPDATE_URL: 'https://example.test/p0.apk' }));
    const old = await app.inject({ method: 'GET', url: '/v1/p0/state', headers: { ...H, 'x-p0-features': 'choose_home,guide_v3,locals' } });
    expect(old.statusCode).toBe(426);
    expect(old.json()).toEqual({ ok: false, code: 'update_required', url: 'https://example.test/p0.apk' });
    expect((await app.inject({ method: 'GET', url: '/v1/p0/presence', headers: H })).statusCode).toBe(426);
    expect((await app.inject({ method: 'POST', url: '/v1/p0/commands', headers: H, payload: { type: 'noop' } })).statusCode).toBe(426);
    const now = { ...H, 'x-p0-features': 'choose_home,guide_v3,locals,save_v7' };
    expect((await app.inject({ method: 'GET', url: '/v1/p0/state', headers: now })).statusCode).toBe(200);
    expect((await app.inject({ method: 'GET', url: '/v1/p0/presence', headers: now })).statusCode).toBe(200);
    expect((await app.inject({ method: 'GET', url: '/v1/healthz' })).statusCode).toBe(200);
  });

  it('refuses the outpost WebSocket upgrade with the same 503 / 426 and JSON body', async () => {
    const gate = new P0Gate(undefined, {});
    const app = await server(gate);
    await app.listen({ port: 0, host: '127.0.0.1' });
    const port = (app.server.address() as { port: number }).port;
    const attempt = (headers: Record<string, string>) => new Promise<{ status: number; body: string } | 'open'>(resolve => {
      const ws = new WebSocket(`ws://127.0.0.1:${port}/v1/p0/online`, { headers });
      ws.once('open', () => { ws.close(); resolve('open'); });
      ws.once('unexpected-response', (_req, res) => {
        let body = '';
        res.on('data', d => body += d);
        res.on('end', () => resolve({ status: res.statusCode ?? 0, body }));
      });
      ws.once('error', () => undefined);
    });
    gate.setMaintenance(true);
    expect(await attempt({ 'x-p0-player': 'gate-ws-player', 'x-p0-key': KEY })).toEqual({ status: 503, body: JSON.stringify({ ok: false, code: 'maintenance' }) });
    gate.setMaintenance(false);
    gate.setMinVersion(9, 'https://example.test/p0.apk');
    expect(await attempt({ 'x-p0-player': 'gate-ws-player', 'x-p0-key': KEY, 'x-p0-version': '8' }))
      .toEqual({ status: 426, body: JSON.stringify({ ok: false, code: 'update_required', url: 'https://example.test/p0.apk' }) });
    expect(await attempt({ 'x-p0-player': 'gate-ws-player', 'x-p0-key': KEY, 'x-p0-version': '9' })).toBe('open');
  });

  it('refuses the outpost WebSocket upgrade without save_v7 with the same 426 (396 ①: P0Online sends the features, 397)', async () => {
    const app = await server(new P0Gate(undefined, { P0_REQUIRE_FEATURES: 'save_v7', P0_UPDATE_URL: 'https://example.test/p0.apk' }));
    await app.listen({ port: 0, host: '127.0.0.1' });
    const port = (app.server.address() as { port: number }).port;
    const attempt = (headers: Record<string, string>) => new Promise<number | 'open'>(resolve => {
      const ws = new WebSocket(`ws://127.0.0.1:${port}/v1/p0/online`, { headers });
      ws.once('open', () => { ws.close(); resolve('open'); });
      ws.once('unexpected-response', (_req, res) => { res.resume(); resolve(res.statusCode ?? 0); });
      ws.once('error', () => undefined);
    });
    const base = { 'x-p0-player': 'gate-ws-player', 'x-p0-key': KEY };
    expect(await attempt(base)).toBe(426);
    expect(await attempt({ ...base, 'x-p0-features': 'choose_home,locals' })).toBe(426);
    expect(await attempt({ ...base, 'x-p0-features': 'choose_home,locals,save_v7' })).toBe('open');
  });
});

describe('the admin routes', () => {
  async function adminApp(gate: P0Gate, lines: string[]) {
    const admin = Fastify({ bodyLimit: 4 * 1024 });
    registerP0Admin(admin, { content: c, store: new P0Store(c), now: () => T0, key: ADMIN, gate, log: l => lines.push(l) });
    closers.push(() => admin.close());
    return admin;
  }
  const A = { 'x-p0-admin': ADMIN };

  it('turn maintenance on and off, set the minimum, and log each change; the admin key is required', async () => {
    const lines: string[] = [];
    const gate = new P0Gate(undefined, {});
    const admin = await adminApp(gate, lines);
    expect((await admin.inject({ method: 'POST', url: '/admin/maintenance', payload: { on: true } })).statusCode).toBe(401);
    const on = await admin.inject({ method: 'POST', url: '/admin/maintenance', headers: A, payload: { on: true, back_at: '2026-10-09T14:30:00+08:00' } });
    expect(on.json()).toMatchObject({ ok: true, maintenance: { on: true, back_at: '2026-10-09T06:30:00Z' } });
    expect(gate.check({})?.status).toBe(503);
    expect((await admin.inject({ method: 'POST', url: '/admin/maintenance', headers: A, payload: { on: false } })).json().maintenance).toEqual({ on: false });
    expect((await admin.inject({ method: 'POST', url: '/admin/min-version', headers: A, payload: { version: 2026100901, url: 'https://example.test/p0.apk' } })).json())
      .toMatchObject({ ok: true, min_version: 2026100901, update_url: 'https://example.test/p0.apk' });
    expect((await admin.inject({ method: 'GET', url: '/admin/gate', headers: A })).json()).toEqual({ ok: true, maintenance: { on: false }, min_version: 2026100901,
      update_url: 'https://example.test/p0.apk', update_on: true, features: [], features_on: false, env: { min_version: 0, maintenance: false } });
    expect(lines.map(l => JSON.parse(l).admin)).toEqual(['maintenance', 'maintenance', 'min_version']);
  });

  it('refuses unreadable values', async () => {
    const admin = await adminApp(new P0Gate(undefined, {}), []);
    expect((await admin.inject({ method: 'POST', url: '/admin/maintenance', headers: A, payload: { on: 'yes' } })).statusCode).toBe(400);
    expect((await admin.inject({ method: 'POST', url: '/admin/maintenance', headers: A, payload: { on: true, back_at: 'soon' } })).json().code).toBe('bad_back_at');
    expect((await admin.inject({ method: 'POST', url: '/admin/min-version', headers: A, payload: { version: -1 } })).statusCode).toBe(400);
    expect((await admin.inject({ method: 'POST', url: '/admin/min-version', headers: A, payload: { version: 3, url: 7 } })).json().code).toBe('bad_url');
    // A minimum needs somewhere to update from: refused, nothing saved (李白 / 苏烈 on #85).
    expect((await admin.inject({ method: 'POST', url: '/admin/min-version', headers: A, payload: { version: 3 } })).json().code).toBe('need_url');
    expect((await admin.inject({ method: 'POST', url: '/admin/min-version', headers: A, payload: { version: 3, url: '' } })).json().code).toBe('need_url');
    expect((await admin.inject({ method: 'GET', url: '/admin/gate', headers: A })).json()).toMatchObject({ min_version: 0, update_on: false });
    expect((await admin.inject({ method: 'POST', url: '/admin/min-version', headers: A, payload: { version: 0 } })).statusCode).toBe(200);   // turning it off needs none
  });
});
