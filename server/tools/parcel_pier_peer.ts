/**
 * C-329: a second player at the Aquatic Park pier for a run-through on this checkout's QA server (tools/dynamicfarm_qa_server.ts
 * with QA_PARCEL_ONLINE=1, its rooms on),
 * over the public API only: it signs up (or signs in) with an email and a nickname, claims a home in the starter zone and
 * enters it, as the app does, then joins the pier's room (WebSocket /v1/parcels/online, df-pier:aquatic_park), walks to a
 * spot that fishes and fishes on its own save for real (visit_pier, cast_line, reel_line through /v1/parcels/mine/commands,
 * reeling on the cast's own seed with the server's reel steps), telling the room what its line does as the app does (the
 * cast, the bite, the reel, the catch). It prints what it sees of the others in the room (names, where they stand, their
 * lines) and, at the end, its own save's Energy and fish.
 *
 *   cd server && pnpm exec tsx tools/parcel_pier_peer.ts --base http://127.0.0.1:3975/v1 --email peer@example.com \
 *     --name Peer --casts 3 [--near <x>,<z>] [--stay <seconds after the last cast>] [--password <8+ characters>]
 *   … --account-only    signs up, claims and enters, prints {"token", "parcel_id", "dataset_version"} and stops
 *   … --wear <slot>=<part>,…   joins wearing these parts (SEN-C-427: on-demand pack parts, on a QA server started with
 *     APPEARANCE_PACK_PARTS=1), the other slots their defaults; --rewear <slot>=<part>,… --rewear-after <seconds> changes
 *     into another look that long after it is ready (PEER_DRESSED ok|<code>)
 *
 * Output lines: PEER_READY, PEER_SEES <name> <x> <z> <action>, PEER_SEES_LINE <name> <phase>, PEER_CAST <n> …,
 * PEER_SAVE {…}. Never use it against the real server: it makes accounts and claims homes.
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { WebSocket } from 'ws';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { loadParcelRules } from '../src/parcels/rules.js';
import { fishableSpot, insidePolygon, initialReel, reelTier, stepReel, type PierRules } from '../src/parcels/fishing.js';
import { FRAME_HEADER, FRAME_MEMBER, P0_ACTIONS } from '../src/p0/online/frame.js';

const arg = (name: string, fallback?: string): string | undefined => {
  const at = process.argv.indexOf('--' + name);
  return at >= 0 ? process.argv[at + 1] : fallback;
};
const BASE = (arg('base', 'http://127.0.0.1:3975/v1') as string).replace(/\/$/, '');
const EMAIL = arg('email');
const NAME = arg('name', 'Peer') as string;
const PASSWORD = arg('password', 'pier-peer-password') as string;
const CASTS = Number(arg('casts', '3'));
const STAY_S = Number(arg('stay', '20'));
const NEAR = (arg('near') ?? '').split(',').map(Number);
const ACCOUNT_ONLY = process.argv.includes('--account-only');
/** `cloth=cloth1_2,hairHat=hairhat21` → {version: 1, slots}; the server fills in the slots left out. */
const look = (raw?: string) => raw ? { version: 1, slots: Object.fromEntries(raw.split(',').map(pair => pair.split('='))) } : undefined;
const WEAR = look(arg('wear'));
const REWEAR = look(arg('rewear'));
const REWEAR_AFTER_S = Number(arg('rewear-after', '20'));
const ROOM = 'df-pier:aquatic_park';
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const DATASET = (JSON.parse(readFileSync(path.join(ROOT, 'modules', 'dynamic_farm', 'map', 'config.json'), 'utf8')) as { dataset_version: string }).dataset_version;
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const fishing = rules.fishing!;
const pier = fishing.pier as PierRules;
const delay = (ms: number) => new Promise(resolve => setTimeout(resolve, ms));
if (!EMAIL) { console.error('--email is required'); process.exit(2); }

let token = '';
let offset = 0;   // server time minus ours
async function api(method: string, route: string, body?: unknown): Promise<{ status: number; json: Record<string, any> }> {
  const res = await fetch(BASE + route, { method, headers: { ...(body === undefined ? {} : { 'content-type': 'application/json' }),
    ...(token ? { authorization: `Bearer ${token}` } : {}) }, body: body === undefined ? undefined : JSON.stringify(body) });
  const json = await res.json().catch(() => ({})) as Record<string, any>;
  if (typeof json.server_time === 'number') offset = json.server_time - Date.now();
  return { status: res.status, json };
}
const serverNow = () => Date.now() + offset;

/** Signs up (or in), claims a free home in the starter zone and enters it: the parcel's id. */
async function account(): Promise<string> {
  let r = await api('POST', '/auth/email/register', { email: EMAIL, password: PASSWORD, display_name: NAME });
  if (r.status === 409) r = await api('POST', '/auth/email/login', { email: EMAIL, password: PASSWORD });
  if (!r.json.token) throw new Error(`sign-in failed: ${r.status} ${JSON.stringify(r.json)}`);
  token = r.json.token;
  let mine = (await api('GET', '/parcels/mine')).json.parcel;
  if (!mine) {
    const zone = (await api('GET', `/parcels/starter-zone?dataset_version=${encodeURIComponent(DATASET)}`)).json.zone;
    const ids: string[] = zone?.parcel_ids ?? [];
    for (const id of ids) {
      const c = await api('POST', '/parcels/claim', { dataset_version: DATASET, parcel_id: id, center: zone.center ?? [-122.42, 37.8] });
      if (c.status === 200 || c.status === 201) { mine = c.json.parcel; break; }
    }
    if (!mine) throw new Error('no free parcel in the starter zone');
  }
  const entered = await api('POST', '/parcels/mine/enter', { dataset_version: DATASET });
  if (entered.status !== 200) throw new Error(`enter failed: ${entered.status} ${JSON.stringify(entered.json)}`);
  return String(mine.parcel_id);
}

let version = -1;
async function farm(): Promise<Record<string, any>> {
  const r = await api('GET', '/parcels/mine');
  version = r.json.parcel.farm_version;
  return r.json.parcel.farm;
}
async function command(c: Record<string, unknown>): Promise<Record<string, any>> {
  let r = await api('POST', '/parcels/mine/commands', { base_version: version, commands: [c] });
  if (r.json.code === 'VERSION_CONFLICT') { await farm(); r = await api('POST', '/parcels/mine/commands', { base_version: version, commands: [c] }); }
  if (r.json.parcel) version = r.json.parcel.farm_version;
  return r.json;
}

/** The spots that fish (cell centres of the deck, 0.25 m, as the client's), nearest `near` first. */
function spots(near: [number, number]): [number, number][] {
  const xs = pier.walk_polygon.map(p => p[0]), zs = pier.walk_polygon.map(p => p[1]);
  const out: [number, number][] = [];
  for (let x = Math.min(...xs); x <= Math.max(...xs); x += 0.25) for (let z = Math.min(...zs); z <= Math.max(...zs); z += 0.25) {
    const p: [number, number] = [Math.round((x + 0.125) * 100) / 100, Math.round((z + 0.125) * 100) / 100];
    if (insidePolygon(p[0], p[1], pier.walk_polygon) && fishableSpot(pier, p[0], p[1])) out.push(p);
  }
  return out.sort((a, b) => Math.hypot(a[0] - near[0], a[1] - near[1]) - Math.hypot(b[0] - near[0], b[1] - near[1]));
}
/** Where a line from `at` lands: 2.5 m out over the water, off the deck. */
function landing(at: [number, number]): [number, number] {
  for (let r = 2.5; r >= 1; r -= 0.5) for (let k = 0; k < 16; k++) {
    const a = k / 16 * Math.PI * 2, p: [number, number] = [at[0] + Math.cos(a) * r, at[1] + Math.sin(a) * r];
    if (insidePolygon(p[0], p[1], pier.water_polygon) && !insidePolygon(p[0], p[1], pier.walk_polygon)) return [Math.round(p[0] * 100) / 100, Math.round(p[1] * 100) / 100];
  }
  throw new Error('no water by the spot');
}

// ---------------------------------------------------------------- the room
let ws: WebSocket | null = null;
let epoch = 0, self = 0, seq = 0;
let pos: [number, number] = [0, 0], yaw = 0, action = 'idle';
const names = new Map<number, string>();
const seen = new Map<number, string>();
const lines = new Map<number, string>();
const send = (m: Record<string, unknown>) => { if (ws?.readyState === WebSocket.OPEN) ws.send(JSON.stringify(m)); };
const tellLine = (m: Record<string, unknown>) => { if (epoch) send({ t: 'fish', epoch, ...m }); };

function openRoom(): Promise<void> {
  const sock = new WebSocket(BASE.replace(/^http/, 'ws') + '/parcels/online', { headers: { authorization: `Bearer ${token}` } });
  ws = sock;
  sock.on('message', (raw, binary) => {
    if (binary) {
      const b = raw as Buffer;
      if (b.readUInt32LE(6) !== epoch) return;
      for (let i = 0; i < b.readUInt16LE(10); i++) {
        const at = FRAME_HEADER + i * FRAME_MEMBER, id = b.readUInt16LE(at);
        if (id === self) continue;
        const said = `${names.get(id) ?? id} ${b.readFloatLE(at + 2).toFixed(1)} ${b.readFloatLE(at + 6).toFixed(1)} ${P0_ACTIONS[b.readUInt8(at + 18)] ?? '?'}`;
        if (seen.get(id) !== said) { seen.set(id, said); console.log(`PEER_SEES ${said}`); }
      }
      return;
    }
    const m = JSON.parse(String(raw)) as Record<string, any>;
    if (m.t === 'joined') { epoch = m.epoch; self = m.self; console.log(`PEER_JOINED room=${m.outpost} layer=${m.room} self=${m.self}`); }
    if (m.t === 'roster') for (const p of m.members) names.set(p.id, p.name ?? `Traveller ${String(p.player).slice(0, 4)}`);
    if (m.t === 'peer') { names.set(m.member.id, m.member.name ?? `Traveller ${String(m.member.player).slice(0, 4)}`); console.log(`PEER_ARRIVES ${names.get(m.member.id)}`); }
    if (m.t === 'left') { console.log(`PEER_LEAVES ${names.get(m.id) ?? m.id}`); seen.delete(m.id); }
    if (m.t === 'fishing') for (const l of m.members) {
      const said = `${l.phase}${l.outcome ? ' ' + l.outcome : ''}${l.fish_id ? ' ' + l.fish_id : ''}`;
      if (lines.get(l.id) !== said) { lines.set(l.id, said); console.log(`PEER_SEES_LINE ${names.get(l.id) ?? l.id} ${said}`); }
    }
    if (m.t === 'error') console.log(`PEER_ROOM_ERROR ${m.code}`);
    if (m.t === 'appearance_result') console.log(`PEER_DRESSED ${m.ok ? 'ok' : m.code}`);
  });
  sock.on('close', (code, reason) => console.log(`PEER_ROOM_CLOSED ${code} ${reason}`));
  return new Promise((resolve, reject) => {
    sock.once('open', () => { send({ t: 'join', outpost: ROOM, at: pos, ...(WEAR ? { appearance: WEAR } : {}) }); resolve(); });
    sock.once('error', reject);
  });
}
const inputs = setInterval(() => { if (epoch) send({ t: 'input', epoch, seq: ++seq, x: pos[0], z: pos[1], yaw, action }); }, 100);
const pings = setInterval(() => send({ t: 'ping', at: Date.now() }), 10_000);

async function walkTo(to: [number, number]): Promise<void> {
  action = 'run';
  for (;;) {
    const d = Math.hypot(to[0] - pos[0], to[1] - pos[1]);
    if (d < 0.05) break;
    const step = Math.min(d, 0.3);   // 3 m/s at 10 Hz
    yaw = Math.atan2(to[0] - pos[0], to[1] - pos[1]);
    pos = [pos[0] + (to[0] - pos[0]) / d * step, pos[1] + (to[1] - pos[1]) / d * step];
    await delay(100);
  }
  pos = to;
  action = 'idle';
}

/** One cast on the save, the room told as the app tells it; the save's last result. */
async function cast(n: number, spot: [number, number]): Promise<Record<string, any>> {
  const target = landing(spot);
  yaw = Math.atan2(target[0] - spot[0], target[1] - spot[1]);
  action = 'fishing_wait';
  tellLine({ phase: 'casting', target });
  const r = await command({ type: 'cast_line', bait: null, spot });
  if (!r.parcel) { console.log(`PEER_CAST ${n} refused ${r.code}`); tellLine({ phase: 'none' }); action = 'idle'; return {}; }
  const c = r.parcel.farm.fishing.cast;
  tellLine({ phase: 'waiting', target });
  await delay(Math.max(0, c.bite_at - serverNow()) + 50);
  tellLine({ phase: 'hook', target });
  const f = await farm();
  const line = f.fishing.cast;
  const hookMs = 400;
  const rod = fishing.rods.find(x => x.id === line.rod) ?? fishing.rods[0];
  const tier = reelTier(fishing, line.rarity, rod);
  const sim = initialReel(fishing, line.seed);
  let bits = '';
  const states: { held: boolean; fish: number }[] = [];
  while (sim.outcome === 'playing') {
    const held = sim.fish > sim.bar;
    stepReel(fishing, sim, held, tier);
    bits += held ? '1' : '0';
    states.push({ held, fish: sim.fish });
  }
  await delay(Math.max(0, c.bite_at + hookMs - serverNow()));
  action = 'fishing_reel';
  const stepMs = fishing.reel.step_ms;
  for (let i = 0; i < states.length; i += Math.max(1, Math.round(250 / stepMs))) {
    tellLine({ phase: 'playing', target, held: states[i].held, fish: Math.round(states[i].fish * 20) / 20 });
    await delay(Math.min(250, (states.length - i) * stepMs));
  }
  await delay(Math.max(0, c.bite_at + hookMs + bits.length * stepMs - serverNow()) + 100);
  const reel = await command({ type: 'reel_line', hook_ms: hookMs, inputs: bits });
  const last = reel.parcel?.farm?.fishing?.last ?? {};
  tellLine({ phase: 'result', target, outcome: last.result === 'landed' ? 'caught' : 'escaped', ...(last.fish ? { fish_id: last.fish } : {}) });
  console.log(`PEER_CAST ${n} ${last.result ?? reel.code} ${last.fish ?? ''} energy=${reel.parcel?.farm?.energy?.value}`);
  action = 'idle';
  await delay(3000);
  return last;
}

const parcel = await account();
if (ACCOUNT_ONLY) {
  console.log(JSON.stringify({ token, parcel_id: parcel, dataset_version: DATASET }));
  process.exit(0);
}
await farm();
const gift = await command({ type: 'visit_pier' });
if (gift.code && gift.code !== 'PIER_GIFTED') console.log(`PEER_GIFT ${gift.code}`);
const near: [number, number] = NEAR.length === 2 && NEAR.every(Number.isFinite) ? [NEAR[0], NEAR[1]] : [pier.walk_polygon[0][0], pier.walk_polygon[0][1]];
const at = spots(near);
if (!at.length) throw new Error('no spot fishes');
pos = at[Math.min(at.length - 1, 8)];
await openRoom();
console.log(`PEER_READY ${NAME} parcel=${parcel}`);
if (REWEAR) setTimeout(() => send({ t: 'appearance', appearance: REWEAR }), REWEAR_AFTER_S * 1000);
await delay(2000);
for (let n = 1; n <= CASTS; n++) {
  const spot = at[(n * 3) % Math.min(at.length, 12)];
  await walkTo(spot);
  await cast(n, spot);
}
await walkTo(at[0]);
await delay(STAY_S * 1000);
const end = await farm();
console.log(`PEER_SAVE ${JSON.stringify({ energy: end.energy, casts: end.fishing.casts, bites: end.fishing.bites, caught: end.fishing.caught, last: end.fishing.last })}`);
clearInterval(inputs);
clearInterval(pings);
send({ t: 'leave' });
(ws as WebSocket | null)?.close(1000, 'LEAVING');
await delay(200);
process.exit(0);
