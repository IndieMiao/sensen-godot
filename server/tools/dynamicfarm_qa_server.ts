/**
 * C-175 (0.4.5 run-through): this checkout's dynamic-farm server on memory stores, for an emulator walkthrough on one
 * machine. Nothing is written to disk or sent anywhere: email codes are printed (`QA_MAIL <purpose> <email> <code>`),
 * the stores vanish with the process. Guests are closed and email sign-up is open, as 0.4.5's client expects.
 *
 *   cd server && PORT=3975 GIT_SHA=$(git rev-parse HEAD) pnpm exec tsx tools/dynamicfarm_qa_server.ts
 *
 * Env: PORT (default 3975, on 127.0.0.1 only); GIT_SHA (shown by /v1/healthz); GOOGLE_CLIENT_IDS as in src/index.ts
 * (the OAuth Web client ids Android asks ID tokens for; unset: the same default as the real server, empty: Google
 * sign-in off). Google sign-in also needs this machine to reach Google's public keys. Prints QA_SERVER_READY once
 * listening; stop it with `kill <its PID>`.
 *
 * C-190 (0.4.6 run-through): a test save skips the waits for the requests count and the upgrades' coins. With
 * QA_CONTROL_PORT set, a second listener on 127.0.0.1 takes `POST /qa/test-save` with `{"set": {"<path>": value, …}}`
 * and writes those fields into the farm of the last parcel claimed (`coins`, `level`, `requests_done`, `bag.wood`,
 * `board.done_today`, `board.slots.0.req`, …; null deletes). It bumps the farm version like a command, so close the
 * app first and reopen it to read the new save. Each write prints `QA_TEST_SAVE <path>=<value>` for the record. A path
 * with `__proto__`, `constructor` or `prototype`, or whose parent is not in the farm, gets 400 and writes nothing.
 *
 * C-329 (pier co-presence): the rooms of C-326 are on as on the real server (WebSocket /v1/parcels/online, the room table
 * in dynamic_farm.json `online`); PARCEL_ONLINE=0 leaves them off. `GET /qa/farm?name=<nickname>` on the control port reads
 * the save of the claimant with that nickname (without it, the last claimant's), so two players' fish and Energy can be
 * read apart. A second player at the pier: tools/parcel_pier_peer.ts.
 */
import { createServer } from 'node:http';
import path from 'node:path';
import { buildApp, plotFor } from '../src/http/app.js';
import { MemoryStore } from '../src/http/memory_store.js';
import { MemoryParcelStore } from '../src/parcels/store.js';
import { contentVersion, DEFAULT_CONTENT_DIR, loadContent } from '../src/domain/content.js';
import { CityCatalog } from '../src/geography/cities.js';
import { loadParcelRules } from '../src/parcels/rules.js';
import { loadStarterZones } from '../src/parcels/starter_zone.js';
import { loadParcelOnline, parcelOnlineFromEnv } from '../src/parcels/online.js';
import { googleIdJwksFetcher } from '../src/accounts/google_token.js';
import { CachedJwks } from '../src/accounts/firebase_token.js';
import type { Mailer } from '../src/accounts/mailer.js';

const CONTENT_DIR = DEFAULT_CONTENT_DIR;
const content = loadContent(CONTENT_DIR);
const cv = contentVersion(CONTENT_DIR);
const plot = plotFor(content);
const now = () => Date.now();
const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot, now, contentVersion: cv });
/** Remembers who claimed last, for the test save, and every claimant (C-329: a save read by nickname). */
class QaParcelStore extends MemoryParcelStore {
  lastPlayer: string | null = null;
  claimants = new Set<string>();
  override async claim(...args: Parameters<MemoryParcelStore['claim']>) {
    const out = await super.claim(...args);
    if (out.kind === 'claimed') { this.lastPlayer = args[0]; this.claimants.add(args[0]); }
    return out;
  }
}
const parcels = new QaParcelStore(id => store.displayNameOf(id));
const regionsFile = path.join(CONTENT_DIR, 'regions.json');
const mailer: Mailer = { async sendCode(email, code, purpose) { console.log(`QA_MAIL ${purpose} ${email} ${code}`); } };

function googleConfig() {
  const audiences = (process.env.GOOGLE_CLIENT_IDS ?? '105022638066-s710gs2tsaikbkhbtvstdino7cq661go.apps.googleusercontent.com')
    .split(',').map(v => v.trim()).filter(Boolean);
  if (!audiences.length) return undefined;
  const jwks = new CachedJwks(googleIdJwksFetcher(), now);
  return { audiences, keys: jwks.keys, refreshKeys: jwks.refresh };
}

const parcelOnlineOn = parcelOnlineFromEnv(process.env);
if (parcelOnlineOn === null) { console.error('PARCEL_ONLINE must be 0 or 1 (unset: on)'); process.exit(1); }
const app = await buildApp({
  store, content, contentVersion: cv, blueprintDir: path.resolve(CONTENT_DIR, '../../blueprints'), regionsFile,
  pepper: 'dynamicfarm-qa-local', now, plot, gitSha: process.env.GIT_SHA, realtimeEnabled: parcelOnlineOn,
  parcelOnline: parcelOnlineOn ? loadParcelOnline(CONTENT_DIR) : undefined,
  cities: CityCatalog.fromRegionsFile(regionsFile), mailer, guestAccountsClosed: true, google: googleConfig(),
  parcels: { store: parcels, rules: loadParcelRules(CONTENT_DIR), reselect: false, starterZones: loadStarterZones(CONTENT_DIR, 'file') },
});
app.addHook('onResponse', async (req, reply) => { console.log(`QA_REQ ${req.method} ${req.url.split('?')[0]} ${reply.statusCode}`); });
await app.listen({ port: Number(process.env.PORT ?? 3975), host: '127.0.0.1' });

/** Path segments a test save refuses (C-190#65), so a path cannot reach the prototypes. */
const FORBIDDEN_KEYS = new Set(['__proto__', 'constructor', 'prototype']);
const isRecord = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null;

/** status: 400 for a bad path (a refused segment, or a parent that is not in the farm), 409 when nothing is claimed. */
async function testSave(set: Record<string, unknown>): Promise<{ status: number; body: Record<string, unknown> }> {
  for (const key of Object.keys(set)) {
    if (key.split('.').some(k => !k || FORBIDDEN_KEYS.has(k))) return { status: 400, body: { error: 'bad path', path: key } };
  }
  const player = parcels.lastPlayer;
  const row = player ? await parcels.mine(player) : null;
  if (!player || !row) return { status: 409, body: { error: 'no parcel claimed yet' } };
  const entries = Object.entries(set);
  const out = await parcels.updateFarm(player, row.farm_version, farm => {
    for (const [index, [key, value]] of entries.entries()) {
      const keys = key.split('.');
      let at: unknown = farm;
      for (const k of keys.slice(0, -1)) at = isRecord(at) && Object.hasOwn(at, k) ? at[k] : undefined;
      if (!isRecord(at)) return { ok: false, index, code: 'bad_path', detail: { path: key } };
      if (value === null) delete at[keys[keys.length - 1]]; else at[keys[keys.length - 1]] = value;
    }
    return { ok: true, state: farm };
  }, now());
  if (out.kind === 'rejected') return { status: 400, body: { error: 'bad path', ...out.detail } };
  if (out.kind !== 'applied') return { status: 409, body: { error: out.kind } };
  for (const [key, value] of entries) console.log(`QA_TEST_SAVE ${key}=${JSON.stringify(value)}`);
  return { status: 200, body: { farm_version: out.parcel.farm_version, farm: out.parcel.farm } };
}
/** The claimant whose nickname is `name`, for the control port's reads (C-329). */
async function claimantNamed(name: string): Promise<string | null> {
  for (const player of parcels.claimants) if (await store.displayNameOf(player) === name) return player;
  return null;
}
if (process.env.QA_CONTROL_PORT) {
  createServer((req, res) => {
    let body = '';
    req.on('data', chunk => { body += chunk; });
    req.on('end', () => {
      const reply = (status: number, value: unknown) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(JSON.stringify(value)); };
      const url = new URL(req.url ?? '/', 'http://qa.invalid');
      if (req.method === 'GET' && url.pathname === '/qa/farm') {
        const name = url.searchParams.get('name');
        const player = name === null ? Promise.resolve(parcels.lastPlayer) : claimantNamed(name);
        void player.then(p => p ? parcels.mine(p) : null).then(row => reply(row ? 200 : 404, row ?? { error: 'no parcel claimed yet' }));
        return;
      }
      if (req.method !== 'POST' || req.url !== '/qa/test-save') { reply(404, { error: 'not found' }); return; }
      let set: unknown;
      try { set = (JSON.parse(body) as { set?: unknown }).set; } catch { reply(400, { error: 'bad json' }); return; }
      if (!set || typeof set !== 'object') { reply(400, { error: 'set required' }); return; }
      testSave(set as Record<string, unknown>).then(v => reply(v.status, v.body), (e: unknown) => reply(500, { error: String(e) }));
    });
  }).listen(Number(process.env.QA_CONTROL_PORT), '127.0.0.1');
}
console.log('QA_SERVER_READY');
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => { void app.close().then(() => process.exit(0)); });
