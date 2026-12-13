/**
 * P0 outpost realtime rooms (SGODOT-227): WebSocket /v1/p0/online and GET /v1/p0/presence on the P0
 * playtest server. Same message shapes as the realtime gateway (joined / roster / peer / left / result)
 * and the same snapshot frame v1, so the client reuses OnlineCrowd. Identity is the x-p0-player header
 * (no token, local and dev servers only); presence lives in memory only, never in the P0 save file.
 * Positions are the client's: the server only keeps them inside the room and within walking speed.
 */
import { createHash } from 'node:crypto';
import type { FastifyInstance } from 'fastify';
import type { IncomingMessage } from 'node:http';
import type { Duplex } from 'node:stream';
import { WebSocket, WebSocketServer } from 'ws';
import { defaultAppearance, type Appearance, type AppearanceCatalog } from './appearance.js';
import { upgradeRefusal, type P0Gate } from '../gate.js';
import { P0_ACTIONS, snapshotFrame } from './frame.js';
import { OutpostRooms, SPAWN_CANDIDATES_MAX, type Occupant } from './rooms.js';
import { landmarkOfRoom, pondOfRoom } from './outposts.js';

export const PATH = '/v1/p0/online';
export const PLAYER_RE = /^[A-Za-z0-9_-]{8,64}$/;
export const LIMITS = {
  connections: 512,
  /** An identified session's credential is checked again this often (C-326, as the Journey gateway's 60 s). */
  recheck_ms: 60_000,
  /** Largest client message (bytes); inputs are about 120. */
  payload: 1024,
  /** Token bucket: 40 messages burst, 20 per second refill (inputs are sent at 10 Hz). */
  burst: 40, refill_per_s: 20,
  snapshot_ms: 100,
  idle_ms: 30_000,
  appearance_ms: 500,
  /** Socket backpressure: skip frames above, close above. */
  skip_bytes: 64 * 1024, close_bytes: 256 * 1024,
  /** Pond rooms: the fishing states go out every this many snapshot ticks (OnlineCrowd drops one older than 1 s). */
  fishing_ticks: 5,
  /** A landed or lost fish stays shown this long, then the line is in. */
  result_ms: 3_000,
  /** C-394: one emote a player counts this often at most (the client's own cooldown is 3 s; the 250 ms under it take
   * the network's jitter, so two emotes a client sent 3 s apart are never dropped for arriving closer). */
  emote_ms: 2_750,
};

/** C-394 (C-305 §2.4, SEN-C-327 图 3): the fixed emotes, shown as a bubble over the head for 2 s (and Wave's clip, the
 * others a hop) by the clients that draw them. Only shown: never saved, no reward, no words. A client names the ones it
 * draws in its join (`emotes`); an emote goes only to the clients that named it, so an older build (0.4.8, which names
 * none) never gets one — not as a message, nor as an action in the frame (emotes are not actions). */
export const EMOTES = ['wave', 'thumbs_up', 'heart', 'laugh'] as const;
/** The most kinds a join may name (a newer build's longer list is read up to this). */
export const EMOTES_MAX = 16;

/** A pond room's fishing (11-02, pond multiplayer): what the others see of a line — its cast, bite, reel and the fish
 * landed, the shape OnlineCrowd.fishing_snapshot / FishingPresentation.configure_remote read (the realtime room's
 * fishingView). Shown only: the catch itself is each player's own command on their own save, never this. */
export const FISH_PHASES = ['casting', 'waiting', 'hook', 'playing', 'result'] as const;
interface Fishing { sequence: number; phase: typeof FISH_PHASES[number]; at: number; castAt: number; target: [number, number];
  held: boolean; fish: number; outcome?: 'caught' | 'escaped'; fishId?: string }

interface Conn { ws: WebSocket; player: string; epoch: number; appearance: Appearance; tokens: number; tokenAt: number; lastSeen: number; dressedAt: number;
  fishing?: Fishing; casts: number;
  /** SEN-C-509: the pack parts this player owns (Identity.owned, then `own`). */
  owned: Set<string>;
  /** The name the others' tags show (an identify hook's; none on P0, whose tags read the handle). */
  name?: string;
  /** The identify hook's credential and recheck (Identity); checkedAt: when it last passed. */
  credential?: string; still?: () => Promise<boolean>; checkedAt: number;
  /** How many of P0_ACTIONS this client draws (its join's `actions`, else deps.baseActions): later ones go out as idle. */
  known: number;
  /** C-394: the emotes this client draws (its join's `emotes`); none: it is sent none. */
  emotes: Set<string>;
  /** When this player's last emote counted (LIMITS.emote_ms). */
  emotedAt: number;
  /** SEN-C-529: the room channel version this client shows (its join's `chat`); 0: it is sent no channel lines. */
  chat: number;
  /** SEN-C-782: why the channel is withheld from this connection though its join named `chat` (RoomChat.barred's code, as
   * AGE_GATE), null when it is not: withheld, it is sent no lines, its `say` answers this code, its joined says `chat: false`. */
  barred: string | null;
  /** SEN-C-785: the turn in which chatBarred last withheld it: a join that waited on its lookup in that same turn keeps it. */
  barredTurn: number;
  /** Its `say`s, one after another (each waits on the chat check), so they go out in the order sent. */
  saying: Promise<void>;
  /** SEN-C-568: counts its joins and leaves; a join that waited on a lookup goes on only if nothing came after it. */
  turn: number }

/** SEN-C-529 (C-514 §2.3): the room channel. A refusal's extra fields (MUTED's until, TOO_FAST's retry_after) go back as
 * they are. */
export type SayVerdict = { ok: true; text: string } | ({ ok: false; code: string } & Record<string, unknown>);
export interface RoomChat {
  /** Whether a room's channel is open (the room table's switch). */
  open(outpost: string): boolean;
  /** Everything a line passes before it is sent (mute, length, repeat, rate, filter): the text to send, or why not. */
  check(player: string, at: Occupant, raw: unknown): Promise<SayVerdict>;
  /** A line sent in `at`'s layer, kept for reports: its id goes out with it. */
  keep(at: Occupant, player: string, text: string): { id: number; at: number };
  /** SEN-C-568: when this player's mute ends (ms), null when not muted; joined tells it to a client in an open channel. */
  mutedUntil?(player: string): Promise<number | null>;
  /** SEN-C-590: what that joined told (`until` ms, 0: not muted; null: the lookup failed, nothing told). */
  told?(player: string, until: number | null): void;
  /** SEN-C-782: asked on each join to an open channel by a client that shows it: a code (AGE_GATE) withholds the channel
   * from this connection for that join (no lines, `say` answers the code, joined says `chat: false`), null lets it take
   * part. A lookup that fails withholds it too (ONLINE_UNAVAILABLE). Absent: never withheld. */
  barred?(player: string): Promise<string | null>;
}

/** Who an upgrade is (an identify hook's answer, the dynamic farm's sign-in token, C-326): the player key rooms use, the
 * name the others' tags show, an opaque credential (closePlayer) and a recheck — false ends the session. */
export interface Identity { player: string; name?: string | null; credential?: string; still?: () => Promise<boolean>;
  /** SEN-C-509: the on-demand pack parts this player owns (bought in the dynamic farm's wardrobe shop), which the catalog
   * takes from them alone (AppearanceCatalog.parse's `owns`); more come with `own` while connected. None on P0. */
  owned?: Iterable<string> }
/** keys: the demo access keys (P0_ACCESS_KEYS, SGODOT-232 D1). The upgrade is not a Fastify request, so the
 * guard's onRequest hook never sees it: the hub checks x-p0-key itself. Empty or absent = no key (local playtests). */
/** pass: v5 (SGODOT-278) — may this player join this outpost? An error code (PASS_REQUIRED / TRIP_EXPIRED) when not. */
/** joined / departed: someone came into a room or left one (P0Voice: the blocks to tell, the grant to end). */
export interface P0OnlineDeps { rooms: OutpostRooms; appearances?: AppearanceCatalog; now?: () => number; keys?: string[]; gate?: Pick<P0Gate, 'check'>;
  pass?: (player: string, outpost: string) => string | null;
  joined?: (o: Occupant) => void; departed?: (o: Occupant) => void;
  /** hides(a, b): a and b never see each other in a room — a Block either way (P0Voice; q(28), 383 V3, 奕星 11-02). */
  hides?: (a: string, b: string) => boolean;
  /** C-326 (the dynamic farm's rooms): who an upgrade is, in place of the x-p0-player header; null refuses it (401). */
  identify?: (req: IncomingMessage) => Promise<Identity | null>;
  /** How often an identified session's `still` is asked again (ms, default LIMITS.recheck_ms). */
  recheckMs?: number;
  /** The rooms whose lines are shown (default: the P0 ponds' `pond:<id>`). */
  fishingRoom?: (outpost: string) => boolean;
  /** Connections at once (default LIMITS.connections). */
  maxConnections?: number;
  /** C-305 §2.4: how many of P0_ACTIONS a client that names no `actions` in its join draws; a later action (one appended
   * after its build, an emote) goes to it as idle, never as another index clamped onto its last (fishing_reel). Absent:
   * every client gets every index, as P0 always has. */
  baseActions?: number;
  /** C-390 (farm visits): a join of a room that needs something looked up first (the parcel's owner, their visit setting)
   * gets a promise here — an error code refuses the join, null lets it go on to `pass` and the room as ever. undefined
   * (every other room): the join goes on at once, as before. */
  admit?: (player: string, outpost: string) => Promise<string | null> | undefined;
  /** SEN-C-529: the room channel (`say` / `said`). Absent (P0): a `say` is an unknown message, as before. */
  chat?: RoomChat }

export class P0OnlineHub {
  readonly conns = new Set<Conn>();
  private byPlayer = new Map<string, Conn>();
  private wss = new WebSocketServer({ noServer: true, maxPayload: LIMITS.payload, perMessageDeflate: false });
  private timer?: ReturnType<typeof setInterval>;
  private tick = 0;
  /** Upgrades still waiting on identify: counted against the connection limit. */
  private pending = 0;

  constructor(readonly deps: P0OnlineDeps) {
    this.timer = setInterval(() => this.step(), LIMITS.snapshot_ms);
    this.timer.unref();
  }

  upgrade(req: IncomingMessage, socket: Duplex, head: Buffer): void {
    const keys = this.deps.keys ?? [];
    if (keys.length > 0 && !keys.includes(String(req.headers['x-p0-key'] ?? ''))) {
      socket.end('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n');
      return;
    }
    // SYS-UPDATE / SYS-MAINT (gate.ts): the same 426 / 503 and JSON body as the routes, and no upgrade.
    const refused = this.deps.gate?.check(req.headers);
    if (refused) { socket.end(upgradeRefusal(refused)); return; }
    const full = () => this.conns.size + this.pending >= (this.deps.maxConnections ?? LIMITS.connections);
    if (this.deps.identify) {
      if (full()) { socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n'); return; }
      void this.identified(req, socket, head, this.deps.identify);
      return;
    }
    const player = String(req.headers['x-p0-player'] ?? '');
    if (!PLAYER_RE.test(player)) { socket.end('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n'); return; }
    if (full()) { socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n'); return; }
    this.wss.handleUpgrade(req, socket, head, ws => this.accept(ws, { player }));
  }

  /** C-326: the upgrade once identify answers — 401 without an identity, 503 when it fails, nothing when the socket went. */
  private async identified(req: IncomingMessage, socket: Duplex, head: Buffer, identify: NonNullable<P0OnlineDeps['identify']>): Promise<void> {
    this.pending++;
    let who: Identity | null;
    try { who = await identify(req); }
    catch { if (socket.writable) socket.end('HTTP/1.1 503 Service Unavailable\r\nConnection: close\r\n\r\n'); return; }
    finally { this.pending--; }
    if (!socket.writable || !this.timer) { socket.destroy(); return; }
    if (!who || !who.player) { socket.end('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n'); return; }
    const identity = who;
    this.wss.handleUpgrade(req, socket, head, ws => this.accept(ws, identity));
  }

  close(): void {
    if (this.timer) clearInterval(this.timer);
    this.timer = undefined;
    for (const c of this.conns) c.ws.terminate();
    this.conns.clear();
    this.byPlayer.clear();
    this.wss.close();
  }

  private accept(ws: WebSocket, who: Identity): void {
    const now = Date.now(), player = who.player;
    const old = this.byPlayer.get(player);
    if (old) { this.depart(old, true); old.ws.close(4001, 'SESSION_REPLACED'); }
    const c: Conn = { ws, player, epoch: 0, appearance: defaultAppearance(), tokens: LIMITS.burst, tokenAt: now, lastSeen: now, dressedAt: 0, casts: 0,
      ...(who.name ? { name: who.name } : {}), credential: who.credential, still: who.still, checkedAt: now, owned: new Set(who.owned ?? []),
      known: this.deps.baseActions ?? P0_ACTIONS.length, emotes: new Set(), emotedAt: Number.NEGATIVE_INFINITY, chat: 0, barred: null, barredTurn: -1, saying: Promise.resolve(), turn: 0 };
    this.conns.add(c);
    this.byPlayer.set(player, c);
    ws.on('error', () => {});
    ws.on('close', () => {
      this.conns.delete(c);
      if (this.byPlayer.get(player) === c) { this.byPlayer.delete(player); this.depart(c, true); }
    });
    ws.on('message', (raw, binary) => this.message(c, raw as Buffer, binary));
    this.send(c, { t: 'hello', protocol: 1, actions: P0_ACTIONS });
  }

  private message(c: Conn, raw: Buffer, binary: boolean): void {
    const now = Date.now();
    c.tokens = Math.min(LIMITS.burst, c.tokens + (now - c.tokenAt) / 1000 * LIMITS.refill_per_s);
    c.tokenAt = now;
    if (--c.tokens < 0 || binary) { c.ws.close(4002, 'RATE_OR_SCHEMA'); return; }
    c.lastSeen = now;
    let b: Record<string, unknown>;
    try {
      const parsed: unknown = JSON.parse(raw.toString());
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error();
      b = parsed as Record<string, unknown>;
    } catch { c.ws.close(4002, 'SCHEMA'); return; }
    try {
      switch (b.t) {
        case 'ping': this.send(c, { t: 'pong', at: b.at, time: (this.deps.now ?? Date.now)() }); break;
        case 'join': this.joinFirst(c, b); break;
        case 'leave': c.turn++; this.depart(c, false); this.send(c, { t: 'departed' }); break;
        case 'input': this.input(c, b); break;
        case 'act': this.act(c, b); break;
        case 'appearance': this.dress(c, b); break;
        case 'fish': this.fish(c, b); break;
        case 'emote': this.emote(c, b); break;
        case 'say': if (!this.deps.chat) throw new Error('SCHEMA'); this.say(c, b, this.deps.chat); break;
        default: throw new Error('SCHEMA');
      }
    } catch (error) { this.failed(c, error); }
  }

  /** A message that could not be done: SCHEMA closes the socket, any other code goes back as `{t:'error', code}`. */
  private failed(c: Conn, error: unknown): void {
    const code = error instanceof Error ? error.message : '';
    if (code === 'SCHEMA') c.ws.close(4002, 'SCHEMA');
    else this.send(c, { t: 'error', code: /^[A-Z_]{3,40}$/.test(code) ? code : 'ONLINE_UNAVAILABLE' });
  }

  /** C-390: a join whose room `admit` looks something up first; once it answers, the join as ever (its `pass`, its room),
   * unless the session has gone or been replaced meanwhile. A lookup that fails answers ONLINE_UNAVAILABLE.
   * SEN-C-568: a join to an open channel by a client that shows it looks up the player's mute first (joined's
   * `muted_until`; a lookup that fails joins without it). A join or leave sent while one waits goes in its place.
   * SEN-C-590: a lookup that finds no mute says `muted_until: 0`, so a mute lifted while the client was away is let off. */
  private joinFirst(c: Conn, b: Record<string, unknown>): void {
    if (typeof b.outpost !== 'string') throw new Error('SCHEMA');
    const turn = ++c.turn;
    const admitting = this.deps.admit?.(c.player, b.outpost);
    const chat = this.deps.chat;
    const shows = (b.chat ?? c.chat) && chat?.open(b.outpost);
    const muting = shows && chat?.mutedUntil ? chat.mutedUntil(c.player) : undefined;
    // SEN-C-782: whether the channel is withheld from this player (the dynamic farm's age), asked as the mute is
    const barring = shows && chat?.barred ? chat.barred(c.player) : undefined;
    if (!admitting && !muting && !barring) { this.join(c, b); return; }
    const live = () => this.byPlayer.get(c.player) === c && c.ws.readyState === WebSocket.OPEN && c.turn === turn;
    Promise.all([admitting, muting?.then(until => until ?? 0, () => null), barring?.catch(() => 'ONLINE_UNAVAILABLE')]).then(([code, until, barred]) => {
      if (!live()) return;
      if (code) { this.send(c, { t: 'error', code }); return; }
      try { this.join(c, b, until, barred ?? null); } catch (error) { this.failed(c, error); }
    }, () => { if (live()) this.send(c, { t: 'error', code: 'ONLINE_UNAVAILABLE' }); });
  }

  /** `mutedUntil`: the player's mute as looked up (0: none; null: the lookup failed; undefined: not looked up).
   * `barred`: why the channel is withheld from this join (RoomChat.barred; null: it is not, or it was not asked). */
  private join(c: Conn, b: Record<string, unknown>, mutedUntil?: number | null, barred: string | null = null): void {
    if (typeof b.outpost !== 'string') throw new Error('SCHEMA');
    const at = Array.isArray(b.at) && b.at.length === 2 && b.at.every(v => typeof v === 'number' && Number.isFinite(v))
      ? b.at as [number, number] : undefined;
    if (b.appearance !== undefined) c.appearance = this.parseAppearance(c, b.appearance);
    // C-305 §2.4: a client names how many actions it draws (the table its build has); one that names none keeps the base.
    if (b.actions !== undefined) {
      if (!Number.isSafeInteger(b.actions) || Number(b.actions) < 1) throw new Error('SCHEMA');
      c.known = Math.min(Number(b.actions), P0_ACTIONS.length);
    }
    // C-394: the emotes it draws (names this server does not know are dropped; a join without the field keeps the last)
    if (b.emotes !== undefined) {
      if (!Array.isArray(b.emotes) || b.emotes.length > EMOTES_MAX || !b.emotes.every(e => typeof e === 'string' && e.length <= 40))
        throw new Error('SCHEMA');
      c.emotes = new Set((b.emotes as string[]).filter(e => (EMOTES as readonly string[]).includes(e)));
    }
    // SEN-C-529: the channel version it shows (0: none; a join without the field keeps the last)
    if (b.chat !== undefined) {
      if (!Number.isSafeInteger(b.chat) || Number(b.chat) < 0 || Number(b.chat) > 0xffff) throw new Error('SCHEMA');
      c.chat = Number(b.chat);
    }
    // A rejoin of the room the player is already in is never refused (a pass running out does not kick, §11.5.1).
    const refused = this.deps.rooms.occupant(c.player)?.outpost === b.outpost ? null : this.deps.pass?.(c.player, b.outpost);
    if (refused) throw new Error(refused);
    this.depart(c, false);
    // SGODOT-218: the room kit this client draws; a newer kit of the outpost's puts it in that layout's instances.
    const layout = typeof b.layout === 'string' && /^[a-z0-9_]{1,40}$/.test(b.layout) ? b.layout : '';
    // q(311): the newcomer's places in order (a newer client's first join of a visit); the pairs that are not two
    // finite numbers are dropped, at most SPAWN_CANDIDATES_MAX read (OutpostRooms.join clamps each to the room).
    const spawns = Array.isArray(b.spawns) ? (b.spawns as unknown[]).slice(0, SPAWN_CANDIDATES_MAX).filter((p): p is [number, number] =>
      Array.isArray(p) && p.length === 2 && p.every(v => typeof v === 'number' && Number.isFinite(v))) : undefined;
    const placed = this.deps.rooms.join(c.player, b.outpost, at, layout, spawns);
    const me = this.deps.rooms.occupant(c.player)!;
    c.epoch++;
    // SEN-C-785: withheld (chatBarred) while this join waited on its lookup: kept, whatever the lookup, read before, answered
    c.barred = c.barred && c.barredTurn === c.turn ? c.barred : barred;
    // SEN-C-529: a client that shows the channel is told whether this room has one open; the others' joined is as before.
    // SEN-C-568: in an open one, a muted player's joined says till when (ms), so the pill is locked from the start;
    // SEN-C-590: one not muted says 0 (a failed lookup says nothing), and the mute watch is told what was said.
    // SEN-C-782: one the channel is withheld from (barred) is told it is not open, as a room without one.
    const open = this.shows(c) && !!this.deps.chat?.open(placed.outpost);
    const told = open && mutedUntil !== undefined;
    this.send(c, { t: 'joined', protocol: 1, outpost: placed.outpost, room: placed.room, capacity: placed.capacity,
      rejoined: placed.rejoined, self: me.id, epoch: c.epoch, spawn: [me.x, me.z], snapshot_hz: 1000 / LIMITS.snapshot_ms,
      ...(c.chat && this.deps.chat ? { chat: open } : {}), ...(told && mutedUntil !== null ? { muted_until: mutedUntil } : {}) });
    if (told) this.deps.chat?.told?.(c.player, mutedUntil);
    const members = this.deps.rooms.members(me.outpost, me.room, me.layout), mine = this.seenBy(c.player, members);
    this.send(c, { t: 'roster', count: mine.length, members: mine.map(m => this.view(m)) });
    for (const m of members) if (m.player !== c.player && this.sees(m.player, c.player))
      this.toPlayer(m.player, { t: 'peer', count: this.seenBy(m.player, members).length, member: this.view(me) });
    this.deps.joined?.(me);
  }

  /** Leaves the current instance and tells the others. `remember` keeps the place for a quick reconnect. */
  private depart(c: Conn, remember: boolean): void {
    c.fishing = undefined;
    const left = this.deps.rooms.leave(c.player, remember);
    if (!left) return;
    this.deps.departed?.(left);
    const members = this.deps.rooms.members(left.outpost, left.room, left.layout);
    for (const m of members) if (this.sees(m.player, left.player))
      this.toPlayer(m.player, { t: 'left', id: left.id, count: this.seenBy(m.player, members).length });
  }

  private input(c: Conn, b: Record<string, unknown>): void {
    const me = this.deps.rooms.occupant(c.player);
    if (!me || b.epoch !== c.epoch) return;
    if (!Number.isSafeInteger(b.seq) || Number(b.seq) < 0 || Number(b.seq) > 0xffffffff) throw new Error('SCHEMA');
    if (![b.x, b.z, b.yaw].every(v => typeof v === 'number' && Number.isFinite(v) && Math.abs(v) < 10000)) throw new Error('SCHEMA');
    if (Number(b.seq) <= me.seq) return;
    const seated = me.seat;
    const action = typeof b.action === 'string' && P0_ACTIONS.includes(b.action as typeof P0_ACTIONS[number]) && b.action !== 'sit' ? b.action : 'idle';
    this.deps.rooms.move(c.player, Number(b.x), Number(b.z), Number(b.yaw), action);
    me.seq = Number(b.seq);
    if (seated && !me.seat) this.seat(me);
  }

  private act(c: Conn, b: Record<string, unknown>): void {
    const me = this.deps.rooms.occupant(c.player);
    if (!Number.isSafeInteger(b.seq) || !['sit', 'stand'].includes(String(b.action))) throw new Error('SCHEMA');
    if (!me || b.epoch !== c.epoch) { this.send(c, { t: 'result', seq: b.seq, ok: false, code: 'NOT_IN_ROOM' }); return; }
    const before = me.seat;
    const node = String(b.node ?? '').slice(0, 40);
    let code: string = 'ok';
    if (b.action === 'stand') this.deps.rooms.stand(c.player);
    else {
      // The seat checked first, then the player put on its spot at once (SGODOT-478: not at walking speed, so the
      // glide onto it that follows is not "walking away"); a refused sit never moves the player.
      const at = Array.isArray(b.at) && b.at.length === 2 && b.at.every(v => typeof v === 'number' && Number.isFinite(v))
        ? [Number(b.at[0]), Number(b.at[1])] as [number, number] : undefined;
      code = this.deps.rooms.sitAt(c.player, node, at);
    }
    this.send(c, { t: 'result', seq: b.seq, ok: code === 'ok', code: code === 'ok' ? '' : code });
    if (me.seat !== before) this.seat(me);
  }

  private dress(c: Conn, b: Record<string, unknown>): void {
    const now = Date.now();
    if (now - c.dressedAt < LIMITS.appearance_ms) { this.send(c, { t: 'appearance_result', ok: false, code: 'APPEARANCE_RATE_LIMIT' }); return; }
    c.dressedAt = now;
    c.appearance = this.parseAppearance(c, b.appearance);
    this.send(c, { t: 'appearance_result', ok: true });
    this.reannounce(c.player);
  }

  /** The others in a player's room get them again as a `peer` (their outfit or name changed); nothing outside a room. */
  private reannounce(player: string): void {
    const me = this.deps.rooms.occupant(player);
    if (!me) return;
    const members = this.deps.rooms.members(me.outpost, me.room, me.layout);
    for (const m of members) if (m.player !== player && this.sees(m.player, player))
      this.toPlayer(m.player, { t: 'peer', count: this.seenBy(m.player, members).length, member: this.view(me) });
  }

  /** C-396: a player's nickname changed (their profile saved). Every session of theirs carries the new name, and the others
   * in their room get them again as a `peer` at once, so their tag reads it without a reconnect. Same name: nothing sent. */
  rename(player: string, name: string | null): void {
    let changed = false;
    for (const c of this.conns) if (c.player === player && (c.name ?? null) !== (name || null)) {
      changed = true;
      if (name) c.name = name; else delete c.name;
    }
    if (changed && this.byPlayer.has(player)) this.reannounce(player);
  }

  /** SEN-C-509: a player bought pack parts (the dynamic farm's wardrobe shop): every session of theirs takes them from now on,
   * so the look they put on next reaches the others in the room. Nothing is sent; a player not connected reads them at the next
   * handshake (Identity.owned). */
  own(player: string, parts: Iterable<string>): void {
    const list = [...parts];
    for (const c of this.conns) if (c.player === player) for (const id of list) c.owned.add(id);
  }

  /** A pond room's line (`{t:'fish', epoch, phase, target?, held?, fish?, outcome?, fish_id?}`), sent by the client as its
   * fishing panel changes phase (and as the reel's hold and the fish move); `phase: 'none'` takes the line in. Ignored
   * outside a pond room or for a stale epoch; a cast starts a new sequence, so the others draw a new line. */
  private fish(c: Conn, b: Record<string, unknown>): void {
    const me = this.deps.rooms.occupant(c.player);
    if (!me || b.epoch !== c.epoch || !this.fishingRoom(me.outpost)) return;
    if (b.phase === 'none') { c.fishing = undefined; return; }
    const phase = FISH_PHASES.find(p => p === b.phase);
    if (!phase) throw new Error('SCHEMA');
    const now = Date.now();
    const [x0, x1, z0, z1] = this.deps.rooms.spec(me.outpost, me.layout)!.bounds;
    const target = Array.isArray(b.target) && b.target.length === 2 && b.target.every(v => typeof v === 'number' && Number.isFinite(v))
      ? [Math.min(x1, Math.max(x0, Number(b.target[0]))), Math.min(z1, Math.max(z0, Number(b.target[1])))] as [number, number] : undefined;
    const was = c.fishing;
    if (phase === 'casting' || !was) {
      if (!target) { if (phase === 'casting') throw new Error('SCHEMA'); return; }   // a line starts where it lands
      c.fishing = { sequence: ++c.casts, phase, at: now, castAt: now, target, held: false, fish: 0.5 };
    } else if (was.phase !== phase) { was.phase = phase; was.at = now; }
    const f = c.fishing!;
    if (typeof b.held === 'boolean') f.held = b.held;
    if (typeof b.fish === 'number' && Number.isFinite(b.fish)) f.fish = Math.min(1, Math.max(0, b.fish));
    if (phase === 'result') {
      f.outcome = b.outcome === 'caught' ? 'caught' : 'escaped';
      f.fishId = f.outcome === 'caught' && typeof b.fish_id === 'string' && /^[a-z0-9_]{1,40}$/.test(b.fish_id) ? b.fish_id : undefined;
      f.held = false;
    }
  }

  /** C-394: an emote (`{t:'emote', epoch, emote}`) to the others in the room who see this player and draw that emote, as
   * `{t:'emote', epoch, id, emote}`; never back to the sender (its own bubble is shown at once, connected or not). Ignored
   * outside a room, for a stale epoch, for a kind this server does not know (a newer build's), and within LIMITS.emote_ms
   * of the player's last one. */
  private emote(c: Conn, b: Record<string, unknown>): void {
    if (typeof b.emote !== 'string') throw new Error('SCHEMA');
    const me = this.deps.rooms.occupant(c.player);
    if (!me || b.epoch !== c.epoch || !(EMOTES as readonly string[]).includes(b.emote)) return;
    const now = Date.now();
    if (now - c.emotedAt < LIMITS.emote_ms) return;
    c.emotedAt = now;
    for (const m of this.deps.rooms.members(me.outpost, me.room, me.layout)) {
      if (m.player === c.player || !this.sees(m.player, c.player)) continue;
      const to = this.byPlayer.get(m.player);
      if (to?.emotes.has(b.emote)) this.send(to, { t: 'emote', epoch: to.epoch, id: me.id, emote: b.emote });
    }
  }

  /**
   * SEN-C-529 (C-514 §2.3): a channel line (`{t:'say', epoch, text, nonce?}`). The sender always gets
   * `{t:'say_result', nonce?, ok, msg?}` — a refusal's `code` NOT_IN_ROOM (not in a room, a stale epoch, gone from it while
   * checked), CHAT_CLOSED (this room has no channel, or this client named no `chat`), or the chat check's (MUTED with
   * until, TOO_FAST with retry_after, EMPTY, TOO_LONG, FILTERED). A line that passes is kept for reports (`msg` is its id)
   * and goes as `{t:'said', epoch, id, msg, text, at}` to everyone in the layer who sees the sender and named `chat`, the
   * sender too (its client shows the line as sent once this comes back); a Block either way, or a client without
   * `chat` (0.4.8 and every build before the channel), gets nothing.
   */
  private say(c: Conn, b: Record<string, unknown>, chat: RoomChat): void {
    const nonce = b.nonce;
    if (nonce !== undefined && !(typeof nonce === 'string' && nonce.length <= 40) && !(Number.isSafeInteger(nonce) && Number(nonce) >= 0))
      throw new Error('SCHEMA');
    const reply = (r: object) => this.send(c, { t: 'say_result', ...(nonce !== undefined ? { nonce } : {}), ...r });
    const me = this.deps.rooms.occupant(c.player);
    if (!me || b.epoch !== c.epoch) { reply({ ok: false, code: 'NOT_IN_ROOM' }); return; }
    if (!c.chat || !chat.open(me.outpost)) { reply({ ok: false, code: 'CHAT_CLOSED' }); return; }
    if (c.barred) { reply({ ok: false, code: c.barred }); return; }
    const epoch = c.epoch;
    c.saying = c.saying.then(() => chat.check(c.player, me, b.text)).then(verdict => {
      if (this.byPlayer.get(c.player) !== c) return;
      if (c.epoch !== epoch || this.deps.rooms.occupant(c.player) !== me) { reply({ ok: false, code: 'NOT_IN_ROOM' }); return; }
      if (!verdict.ok) { reply(verdict); return; }
      const line = chat.keep(me, c.player, verdict.text);
      reply({ ok: true, msg: line.id });
      for (const m of this.deps.rooms.members(me.outpost, me.room, me.layout)) {
        if (!this.sees(m.player, c.player)) continue;
        const to = this.byPlayer.get(m.player);
        if (to && this.shows(to)) this.send(to, { t: 'said', epoch: to.epoch, id: me.id, msg: line.id, text: verdict.text, at: line.at });
      }
    }, () => { if (this.byPlayer.get(c.player) === c) reply({ ok: false, code: 'ONLINE_UNAVAILABLE' }); }).catch(() => undefined);
  }

  /** One line as the others draw it: ages in seconds from its phase's and its cast's start. */
  private fishingView(id: number, f: Fishing, now: number) {
    return { id, sequence: f.sequence, target: f.target, phase: f.phase, age: Math.max(0, now - f.at) / 1000,
      cast_age: Math.max(0, now - f.castAt) / 1000, held: f.held, fish: f.fish,
      ...(f.outcome ? { outcome: f.outcome } : {}), ...(f.fishId ? { fish_id: f.fishId } : {}) };
  }

  /** Whether a room's lines are shown: the P0 ponds', or the hook's (the dynamic farm's pier, C-326). */
  private fishingRoom(outpost: string): boolean { return this.deps.fishingRoom ? this.deps.fishingRoom(outpost) : !!pondOfRoom(outpost); }

  private parseAppearance(c: Conn, raw: unknown): Appearance {
    if (this.deps.appearances) return this.deps.appearances.parse(raw, id => c.owned.has(id));
    if (!raw || typeof raw !== 'object' || JSON.stringify(raw).length > 900) throw new Error('APPEARANCE_INVALID');
    return raw as Appearance;
  }

  /** Seat changes go to everyone in the instance (the frame's action says sit; this says which seat). */
  private seat(me: Occupant): void {
    for (const m of this.deps.rooms.members(me.outpost, me.room, me.layout))
      if (this.sees(m.player, me.player)) this.toPlayer(m.player, { t: 'seat', id: me.id, seat: me.seat });
  }

  /** Whether `viewer` sees `other` in their room: themselves always, anyone but a Block either way (hides). */
  private sees(viewer: string, other: string): boolean { return viewer === other || !this.deps.hides?.(viewer, other); }
  private seenBy(viewer: string, members: Occupant[]): Occupant[] {
    return this.deps.hides ? members.filter(m => this.sees(viewer, m.player)) : members;
  }

  /** A Block or Unblock between two players (P0Voice): sharing a room, each goes out of the other's view at once (left),
   * or comes back into it (peer). */
  seenChanged(a: string, b: string): void {
    const oa = this.deps.rooms.occupant(a), ob = this.deps.rooms.occupant(b);
    if (!oa || !ob || oa.outpost !== ob.outpost || oa.layout !== ob.layout || oa.room !== ob.room) return;
    const members = this.deps.rooms.members(oa.outpost, oa.room, oa.layout);
    for (const [to, other] of [[oa, ob], [ob, oa]] as const) {
      const count = this.seenBy(to.player, members).length;
      this.toPlayer(to.player, this.sees(to.player, other.player) ? { t: 'peer', count, member: this.view(other) } : { t: 'left', id: other.id, count });
    }
  }

  /** SEN-C-581: the players in an open channel with a client that shows it (whose mutes the dynamic farm's MuteWatch reads). */
  chatPlayers(): string[] {
    return [...this.byPlayer.values()].filter(c => this.inChat(c)).map(c => c.player);
  }

  /** SEN-C-581: a player's mute changed mid-session (`until` ms, 0: lifted or over): told to their client in an open channel
   * (`{t:'chat_mute', until}`), so its pill locks or unlocks without a refused line or another join. */
  chatMute(player: string, until: number): void {
    const c = this.byPlayer.get(player);
    if (c && this.inChat(c)) this.send(c, { t: 'chat_mute', until });
  }

  /** SEN-C-782: a player's channel is withheld mid-session (`code`: as RoomChat.barred's, AGE_GATE): no more lines reach
   * their connection and its `say` answers the code at once. Only their next join asks RoomChat.barred again. */
  chatBarred(player: string, code: string): void {
    const c = this.byPlayer.get(player);
    if (c) { c.barred = code; c.barredTurn = c.turn; }
  }

  /** The channel's lines go to this connection: its join named `chat` and the channel is not withheld (SEN-C-782). */
  private shows(c: Conn): boolean { return !!c.chat && !c.barred; }

  private inChat(c: Conn): boolean {
    const at = this.shows(c) && this.deps.chat ? this.deps.rooms.occupant(c.player) : null;
    return !!at && !!this.deps.chat?.open(at.outpost);
  }

  private view(m: Occupant) {
    const c = this.byPlayer.get(m.player);
    return { id: m.id, player: publicPlayer(m.player), ...(c?.name ? { name: c.name } : {}), seat: m.seat, appearance: c?.appearance ?? defaultAppearance() };
  }

  private step(): void {
    this.tick++;
    const now = Date.now();
    for (const c of this.conns) if (now - c.lastSeen > LIMITS.idle_ms) c.ws.terminate();
    this.recheck(now);
    this.deps.rooms.sweep();
    const groups = new Map<string, Occupant[]>();
    for (const c of this.conns) {
      const me = this.deps.rooms.occupant(c.player);
      if (!me || this.byPlayer.get(c.player) !== c) continue;
      const key = me.outpost + '@' + me.layout + ':' + me.room;
      if (!groups.has(key)) groups.set(key, this.deps.rooms.members(me.outpost, me.room, me.layout));
      if (c.ws.bufferedAmount > LIMITS.close_bytes) { c.ws.close(1013, 'SLOW_CLIENT'); continue; }
      if (c.ws.bufferedAmount > LIMITS.skip_bytes || c.ws.readyState !== WebSocket.OPEN) continue;
      c.ws.send(snapshotFrame(this.tick, c.epoch, this.seenBy(c.player, groups.get(key)!), c.known));
    }
    if (this.tick % LIMITS.fishing_ticks === 0) this.fishingStep(now, groups);
  }

  /** The pond rooms' lines to everyone in them, while anyone there has one out (a result goes after LIMITS.result_ms). */
  private fishingStep(now: number, groups: Map<string, Occupant[]>): void {
    for (const members of groups.values()) {
      if (!members.length || !this.fishingRoom(members[0].outpost)) continue;
      const lines: { player: string; line: ReturnType<P0OnlineHub['fishingView']> }[] = [];
      for (const m of members) {
        const c = this.byPlayer.get(m.player);
        if (c?.fishing?.phase === 'result' && now - c.fishing.at > LIMITS.result_ms) c.fishing = undefined;
        if (c?.fishing) lines.push({ player: m.player, line: this.fishingView(m.id, c.fishing, now) });
      }
      if (!lines.length) continue;
      for (const m of members) {
        const c = this.byPlayer.get(m.player);
        if (c) this.send(c, { t: 'fishing', epoch: c.epoch,
          members: lines.filter(l => l.player !== m.player && this.sees(m.player, l.player)).map(l => l.line) });
      }
    }
  }

  /** C-326: each identified session's credential asked again every recheckMs (one question at a time); one no longer valid
   * is closed 4003 UNAUTHENTICATED, one that cannot be asked 1013 AUTH_UNAVAILABLE (the client reconnects), as the Journey
   * gateway does. */
  private recheck(now: number): void {
    const every = this.deps.recheckMs ?? LIMITS.recheck_ms;
    for (const c of this.conns) {
      if (!c.still || now - c.checkedAt < every) continue;
      c.checkedAt = Number.POSITIVE_INFINITY;   // asked: not again until it answers
      c.still().then(ok => {
        if (ok) c.checkedAt = Date.now();
        else this.end(c, 4003, 'UNAUTHENTICATED');
      }, () => this.end(c, 1013, 'AUTH_UNAVAILABLE'));
    }
  }

  /** C-326: ends a player's sessions from outside the hub (sign-out, password change, account deletion): every one, or
   * only the one on `credential` (a single token signed out). The room is left at once, no reconnect place kept. */
  closePlayer(player: string, credential?: string): void {
    for (const c of this.conns) if (c.player === player && (credential === undefined || c.credential === credential)) this.end(c, 4003, 'UNAUTHENTICATED');
  }

  private end(c: Conn, code: number, reason: string): void {
    if (this.byPlayer.get(c.player) === c) { this.byPlayer.delete(c.player); this.depart(c, false); }
    c.ws.close(code, reason);
  }

  /** C-390: sends a player out of the room it is in, from outside the hub (a farm visit ended: the owner turned visits
   * off, a Block, the owner's account deleted). The others see it leave; no reconnect place is kept; the player gets
   * `{t:'departed', code}` and stays connected. Nothing when it is in no room. */
  evict(player: string, code: string): void {
    const c = this.byPlayer.get(player);
    if (!c || !this.deps.rooms.occupant(player)) return;
    this.depart(c, false);
    this.send(c, { t: 'departed', code });
  }

  /** A message to one player's socket, from outside the hub (P0Voice's voice_blocks). */
  tell(player: string, payload: object): void { this.toPlayer(player, payload); }

  private toPlayer(player: string, payload: object): void {
    const c = this.byPlayer.get(player);
    if (c) this.send(c, payload);
  }

  private send(c: Conn, payload: object): void {
    if (c.ws.readyState === WebSocket.OPEN) c.ws.send(JSON.stringify(payload));
  }
}

/** What the room sees of a player (11-02): x-p0-player is the P0 server's only credential (with the shared demo key), so a
 * roster never carries it — a stable, one-way handle instead (16 hex of its SHA-256). The clients use the field for the
 * name tag (its first 4: `Traveller 8c3f`, no prefix to show — 奕星 on #646) and the outfit cache only, so an older
 * client reads it as before. */
export const publicPlayer = (player: string): string => createHash('sha256').update('p0-online/' + player).digest('hex').slice(0, 16);

/** Registers the WebSocket upgrade and the presence route; tools/p0_server.ts only calls this. */
export function registerP0Online(app: FastifyInstance, deps: P0OnlineDeps): P0OnlineHub {
  const hub = new P0OnlineHub(deps);
  app.server.on('upgrade', (req, socket, head) => {
    if (req.url?.split('?')[0] === PATH) hub.upgrade(req, socket, head);
  });
  // Ponds' rooms count apart (`ponds`, by pond id): an older client reads `outposts` only (亚瑟 on the 11-02 plan);
  // landmarks' too (`landmarks`, by landmark id, SGODOT-462), never among the outposts an older client looks up
  app.get('/v1/p0/presence', async () => {
    const outposts: Record<string, { online: number; rooms: number }> = {}, ponds: typeof outposts = {}, landmarks: typeof outposts = {};
    for (const [id, p] of Object.entries(deps.rooms.presence())) {
      const pond = pondOfRoom(id), landmark = landmarkOfRoom(id);
      if (pond) ponds[pond] = p;
      else if (landmark) landmarks[landmark] = p;
      else outposts[id] = p;
    }
    return { ok: true, outposts, ponds, landmarks };
  });
  app.addHook('preClose', async () => hub.close());
  return hub;
}
