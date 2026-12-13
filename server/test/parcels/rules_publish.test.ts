/**
 * C-750 规则下发：GET /v1/parcels/rules 发服务端判定用的规则文件原文和版本号（原文的 SHA-256）；客户端带上手上的版本，
 * 没变只回版本。服务端改了规则文件里的一个数，客户端下载到的是新数，服务端判定也按新数。
 */
import { afterEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules, loadPublishedRules, publishRules, RULES_FILE, type PublishedRules, type ParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';

const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const FILE = path.join(DEFAULT_CONTENT_DIR, RULES_FILE);
const DATASET = 'sf-dynamic-farm-20261118-r4';
const T0 = Date.UTC(2026, 11, 12, 4);

let app: FastifyInstance | undefined;
let dir: string | undefined;
afterEach(async () => {
  await app?.close(); app = undefined;
  if (dir) rmSync(dir, { recursive: true, force: true });
  dir = undefined;
});

async function appWith(rules: ParcelRules, published?: PublishedRules): Promise<FastifyInstance> {
  const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => T0, contentVersion: CV });
  app = await buildApp({
    store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
    regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => T0, realtimeEnabled: false,
    parcels: { store: new MemoryParcelStore(id => store.displayNameOf(id)), rules, published, reselect: false },
  });
  return app;
}

const getRules = (a: FastifyInstance, have?: string) =>
  a.inject({ method: 'GET', url: have === undefined ? '/v1/parcels/rules' : `/v1/parcels/rules?have=${encodeURIComponent(have)}` });

describe('C-750 GET /v1/parcels/rules', () => {
  it('sends the rules file as read, versioned by the SHA-256 of its bytes (what the client computes of its bundled copy)', async () => {
    const text = readFileSync(FILE, 'utf8');
    const { rules, published } = loadPublishedRules(DEFAULT_CONTENT_DIR);
    expect(published.version).toBe(createHash('sha256').update(readFileSync(FILE)).digest('hex'));
    expect(published.text).toBe(text);
    expect(rules).toEqual(loadParcelRules(DEFAULT_CONTENT_DIR));
    const a = await appWith(rules, published);
    const res = await getRules(a);
    expect(res.statusCode).toBe(200);
    expect(res.headers['content-type']).toMatch(/^application\/json/);
    expect(res.json()).toEqual({ version: published.version, rules: JSON.parse(text) });
  });

  it('answers only the version when the client already has it; any other version gets the rules', async () => {
    const { rules, published } = loadPublishedRules(DEFAULT_CONTENT_DIR);
    const a = await appWith(rules, published);
    const same = await getRules(a, published.version);
    expect(same.statusCode).toBe(200);
    expect(same.json()).toEqual({ version: published.version });
    for (const have of ['', 'x', '0'.repeat(64), published.version.toUpperCase()]) {
      const res = await getRules(a, have);
      expect(res.statusCode).toBe(200);
      expect(res.json().version).toBe(published.version);
      expect(res.json().rules).toEqual(JSON.parse(published.text));
    }
  });

  it('needs no account', async () => {
    const { rules, published } = loadPublishedRules(DEFAULT_CONTENT_DIR);
    const a = await appWith(rules, published);
    const res = await a.inject({ method: 'GET', url: '/v1/parcels/rules', headers: { authorization: 'Bearer nope' } });
    expect(res.statusCode).toBe(200);
    expect(res.json().version).toBe(published.version);
  });

  it('a number changed in the server file: a new version, the client downloads the new number and the server judges by it', async () => {
    dir = mkdtempSync(path.join(tmpdir(), 'c750-rules-'));
    const raw = JSON.parse(readFileSync(FILE, 'utf8'));
    expect(raw.economy.buy_prices.seed_carrot).toBe(9);
    raw.economy.buy_prices.seed_carrot = 13;
    writeFileSync(path.join(dir, RULES_FILE), JSON.stringify(raw, null, 2));
    const before = loadPublishedRules(DEFAULT_CONTENT_DIR).published;
    const { rules, published } = loadPublishedRules(dir);
    expect(published.version).not.toBe(before.version);
    const a = await appWith(rules, published);
    // The client still holds the bundled version: it gets the new rules.
    const res = await getRules(a, before.version);
    expect(res.json().version).toBe(published.version);
    expect(res.json().rules.economy.buy_prices.seed_carrot).toBe(13);
    // The server's judgement is its own file's: a new farm (0 coins) is told a carrot seed costs 13.
    const reg = await a.inject({ method: 'POST', url: '/v1/auth/email/register',
      payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
    const token = reg.json().token as string;
    const headers = { authorization: `Bearer ${token}` };
    expect((await a.inject({ method: 'POST', url: '/v1/parcels/claim', headers,
      payload: { dataset_version: DATASET, parcel_id: 'p-3512001', center: [-122.4194, 37.7749] } })).statusCode).toBe(201);
    const entered = await a.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers });
    expect(entered.statusCode).toBe(200);
    const v = entered.json().parcel.farm_version;
    const buy = await a.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers,
      payload: { base_version: v, commands: [{ type: 'buy', item: 'seed_carrot', count: 1, price: 9 }] } });
    expect(buy.statusCode).toBe(422);
    expect(buy.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', detail: { coins: 0, need: 13 } });
  });

  it('without the file text (tests, QA services) the rules object is published with its own version', async () => {
    const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
    const fallback = publishRules(rules);
    expect(fallback.version).toMatch(/^[0-9a-f]{64}$/);
    const a = await appWith(rules);
    const res = await getRules(a);
    expect(res.json().version).toBe(fallback.version);
    expect(res.json().rules.economy.buy_prices).toEqual(rules.economy.buy_prices);
    expect((await getRules(a, fallback.version)).json()).toEqual({ version: fallback.version });
  });

  it('a malformed rules file still stops the start', () => {
    dir = mkdtempSync(path.join(tmpdir(), 'c750-rules-'));
    const raw = JSON.parse(readFileSync(FILE, 'utf8'));
    raw.version = 2;
    writeFileSync(path.join(dir, RULES_FILE), JSON.stringify(raw));
    expect(() => loadPublishedRules(dir!)).toThrow(/version/);
  });
});
