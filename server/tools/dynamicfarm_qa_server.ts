/**
 * C-175 (0.4.5 run-through): this checkout's dynamic-farm server on memory stores, for an emulator walkthrough on one
 * machine. Nothing is written to disk or sent anywhere: email codes are printed (`QA_MAIL <purpose> <email> <code>`),
 * the stores vanish with the process. Guests are closed and email sign-up is open, as 0.4.5's client expects.
 *
 *   cd server && PORT=3975 GIT_SHA=$(git rev-parse HEAD) pnpm exec tsx tools/dynamicfarm_qa_server.ts
 *
 * Env: PARCEL_GEOMETRY=0 skips the C-37 parcel geometry checks and the C-354 yard props (default on: needs the dataset host); PORT (default 3975, on 127.0.0.1 only); GIT_SHA (shown by /v1/healthz); GOOGLE_CLIENT_IDS as in src/index.ts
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
 * C-328: QA_PARCEL_ONLINE=1 also opens the shared rooms (C-326, WebSocket `/v1/parcels/online`, the room table of
 * assets/farm/data/dynamic_farm.json `online`): two accounts in Washington Square or on the pier see each other. Rooms
 * live in this process's memory; the line `QA_PARCEL_ONLINE <room ids>` says they are on.
 * C-329: `GET /qa/farm?name=<nickname>` on the control port reads the save of the claimant with that nickname (without
 * it, the last claimant's), so two players' fish and Energy can be read apart. A second player at the pier that fishes on
 * its own save: tools/parcel_pier_peer.ts.
 * SEN-C-509: the debug coins command (the internal test package's button) is on here, as on the internal test server.
 * SEN-C-551: friends (SEN-C-522, /v1/parcels/friends, the room channels (SEN-C-654) and the report reason offensive_message) are off unless QA_PARCEL_FRIENDS=1,
 * as the real server's PARCEL_FRIENDS; they need QA_PARCEL_ONLINE=1 too. The line `QA_PARCEL_FRIENDS on` says they are on.
 * SEN-C-653: `POST /qa/livestock-trim` on the control port applies the SEN-C-600 old-save trim (trimLivestock, the function
 * the real server runs once at start-up on every claimed parcel) to the farm of the last parcel claimed: each coop, barn and
 * sheep pen keeps its first animal, the others' pending products go, products already on the ground stay. Memory stores
 * never run the real once-only start-up migration, so a test builds an old-style save (several animals, products pending
 * and on the ground) and then calls this. It bumps the farm version like a test save (close the app first) and prints
 * `QA_LIVESTOCK_TRIM {"buildings":…,"animals":…,"drops":…}`; nothing to trim answers 200 with `"trimmed": null` and writes nothing.
 */
import { createServer } from 'node:http';
import path from 'node:path';
import { buildApp, plotFor } from '../src/http/app.js';
import { MemoryStore } from '../src/http/memory_store.js';
import { MemoryParcelStore } from '../src/parcels/store.js';
import { contentVersion, DEFAULT_CONTENT_DIR, loadContent } from '../src/domain/content.js';
import { CityCatalog } from '../src/geography/cities.js';
import { loadPublishedRules } from '../src/parcels/rules.js';
import { loadStarterZones } from '../src/parcels/starter_zone.js';
import { loadParcelOnline } from '../src/parcels/online.js';
import { loadParcelDatasets, ParcelGeometrySource } from '../src/parcels/geometry.js';
import { loadYardRecipe } from '../src/parcels/yard.js';
import { WardrobeCatalog } from '../src/parcels/wardrobe.js';
import { trimLivestock } from '../src/parcels/livestock_trim.js';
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

const parcelOnline = process.env.QA_PARCEL_ONLINE === '1' ? loadParcelOnline(CONTENT_DIR) : undefined;
const parcelFriendsOn = process.env.QA_PARCEL_FRIENDS === '1';
// C-37: like the real server, claims, buildings, tilling and outer gathering are checked against the hosted datasets'
// parcel geometry (fetched from the pinned addresses, so this machine must reach them). PARCEL_GEOMETRY=0 turns it off.
// C-750: the rules file as read and its version, as the production server publishes them (GET /v1/parcels/rules).
const { rules: parcelRules, published: parcelRulesPublished } = loadPublishedRules(CONTENT_DIR);
const geometry = process.env.PARCEL_GEOMETRY === '0' ? undefined
  : new ParcelGeometrySource(loadParcelDatasets(CONTENT_DIR, parcelRules), { log: line => console.log(`QA_GEOMETRY ${line}`) });
geometry?.warm();
// C-374: with geometry on, the parcel routes also lay out each yard's props (C-354) and need the same recipe as the real
// server (dynamic_farm_yard.json); without it they refuse to start.
const yardRecipe = geometry ? loadYardRecipe(CONTENT_DIR) : undefined;

const app = await buildApp({
  store, content, contentVersion: cv, blueprintDir: path.resolve(CONTENT_DIR, '../../blueprints'), regionsFile,
  pepper: 'dynamicfarm-qa-local', now, plot, gitSha: process.env.GIT_SHA, realtimeEnabled: parcelOnline !== undefined, parcelOnline, parcelFriendsOn,
  cities: CityCatalog.fromRegionsFile(regionsFile), mailer, guestAccountsClosed: true, google: googleConfig(),
  parcels: { store: parcels, rules: parcelRules, published: parcelRulesPublished, reselect: false, starterZones: loadStarterZones(CONTENT_DIR, 'file'), geometry, yardRecipe,
    // SEN-C-507: owned parts and outfit saving, as on the real server.
    wardrobe: WardrobeCatalog.load(path.resolve(CONTENT_DIR, '../../avatar')),
    // SEN-C-509: the internal test package's debug coins button works here (a local QA server, never production).
    debugCoins: true },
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
/** SEN-C-653: the SEN-C-600 trim on the last claimant's farm (see the header); 409 when nothing is claimed. */
async function livestockTrim(): Promise<{ status: number; body: Record<string, unknown> }> {
  const player = parcels.lastPlayer;
  const row = player ? await parcels.mine(player) : null;
  if (!player || !row) return { status: 409, body: { error: 'no parcel claimed yet' } };
  const at = now();
  let trimmed: ReturnType<typeof trimLivestock> = null;
  const out = await parcels.updateFarm(player, row.farm_version, farm => {
    trimmed = trimLivestock(farm, at);
    return trimmed ? { ok: true, state: farm } : { ok: false, index: 0, code: 'nothing_to_trim', detail: {} };
  }, at);
  if (out.kind === 'rejected') return { status: 200, body: { trimmed: null, farm_version: row.farm_version } };
  if (out.kind !== 'applied') return { status: 409, body: { error: out.kind } };
  console.log(`QA_LIVESTOCK_TRIM ${JSON.stringify(trimmed)}`);
  return { status: 200, body: { trimmed, farm_version: out.parcel.farm_version, farm: out.parcel.farm } };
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
      if (req.method === 'POST' && url.pathname === '/qa/livestock-trim') {
        livestockTrim().then(v => reply(v.status, v.body), (e: unknown) => reply(500, { error: String(e) }));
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
if (parcelOnline) console.log(`QA_PARCEL_ONLINE ${parcelOnline.rooms.map(r => r.id).join(',')}`);
if (parcelOnline && parcelFriendsOn) console.log('QA_PARCEL_FRIENDS on');
console.log('QA_SERVER_READY');
for (const signal of ['SIGINT', 'SIGTERM'] as const) process.on(signal, () => { void app.close().then(() => process.exit(0)); });
