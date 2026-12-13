import { randomUUID } from 'node:crypto';
import { AccessToken, RoomServiceClient, TrackSource } from 'livekit-server-sdk';
import type { Store } from '../http/store.js';

export interface VoiceConfig {
  url: string; apiKey: string; apiSecret: string; namespace: string;
  mode: 'cloud' | 'self-hosted'; maxParticipants: number;
  maxTotalParticipants?: number;
  adminUrl?: string;
}
export interface VoiceMedia {
  listRooms(): Promise<{ name: string }[]>;
  createRoom(options: { name: string; maxParticipants: number; emptyTimeout: number; departureTimeout: number }): Promise<unknown>;
  deleteRoom(name: string): Promise<void>;
}
/**
 * Who may hold a voice grant, and how they appear in the media room. Journey's party voice reads its invite-code parties
 * (store.realtimeDirectory) and uses the player id; the dynamic farm (SEN-C-541) passes its friend teams and a one-way handle.
 */
export interface VoiceParties {
  /** The party this player is in now, with its members; null when none (or no longer allowed, e.g. a voice ban). */
  partyOf(player: string): Promise<{ id: string; members: string[] } | null>;
  /** The sign-in token (its hash) still authenticates this player. */
  authorized(player: string, hash: string): Promise<boolean>;
  /** LiveKit identity and display name, and the id listed in participants. Default: the player id. */
  identity?(player: string): Promise<{ identity: string; name: string }>;
  publicId?(player: string): string;
  /**
   * May this member publish the microphone now? Absent: always (Journey). False (the dynamic farm's voice ban, SEN-C-638):
   * a listen-only grant (canPublish false, no sources). A lease granted under the other answer is dropped at the next
   * reconcile (heartbeat / sweep / membership change) and the room rotates, so the member rejoins with the current one.
   */
  canSpeak?(player: string): Promise<boolean>;
}
/** Journey: invite-code parties from the realtime directory; any live token counts (unchanged since 0.11.0). */
export function journeyParties(store: Store, now: () => number): VoiceParties {
  return {
    async partyOf(player) {
      const party = (await store.realtimeDirectory(player)).party;
      return party ? { id: party.id, members: party.members } : null;
    },
    async authorized(_player, hash) { return !!await store.playerByToken(hash, now()); },
  };
}
interface Lease { id: string; request: string; player: string; tokenHash: string; expires: number; speak: boolean }
interface VoiceRoom { party: string; name: string; ready: boolean; leases: Map<string, Lease>; retiring: Set<string> }
export const VOICE_LEASE_MS = 20000;

export function voiceConfig(env: NodeJS.ProcessEnv): VoiceConfig | undefined {
  const values = [env.LIVEKIT_URL, env.LIVEKIT_API_KEY, env.LIVEKIT_API_SECRET];
  if (values.every(v => !v)) return undefined;
  if (values.some(v => !v)) throw new Error('Incomplete LiveKit configuration');
  const url = new URL(values[0]!);
  const mode = env.LIVEKIT_MODE ?? 'cloud';
  if (!['cloud', 'self-hosted'].includes(mode) || !['ws:', 'wss:'].includes(url.protocol) ||
      (mode === 'cloud' && url.protocol !== 'wss:') || url.username || url.password || url.search || url.hash)
    throw new Error('Invalid LiveKit URL or mode');
  const namespace = env.VOICE_NAMESPACE;
  let adminUrl: string | undefined;
  if (env.LIVEKIT_ADMIN_URL) {
    const admin = new URL(env.LIVEKIT_ADMIN_URL);
    if (!['http:', 'https:'].includes(admin.protocol) || admin.username || admin.password || admin.search || admin.hash ||
      (mode === 'cloud' && admin.protocol !== 'https:')) throw new Error('Invalid LiveKit admin URL');
    adminUrl = admin.toString().replace(/\/$/, '');
  }
  if (!namespace || !/^[a-z0-9-]{3,40}$/.test(namespace)) throw new Error('Set an isolated VOICE_NAMESPACE');
  const maxParticipants = Number(env.VOICE_MAX_PARTICIPANTS ?? 8);
  if (!Number.isInteger(maxParticipants) || maxParticipants < 2 || maxParticipants > 8) throw new Error('Voice capacity must be 2–8');
  const maxTotalParticipants = Number(env.VOICE_MAX_TOTAL_PARTICIPANTS ?? 32);
  if (!Number.isInteger(maxTotalParticipants) || maxTotalParticipants < maxParticipants || maxTotalParticipants > 300)
    throw new Error('Voice total capacity must be between room capacity and 300');
  return { url: url.toString().replace(/\/$/, ''), apiKey: values[1]!, apiSecret: values[2]!, namespace,
    mode: mode as VoiceConfig['mode'], maxParticipants, maxTotalParticipants, adminUrl };
}

/** Ephemeral voice authority. The existing realtime writer owns this service too.
 * Room generations make cached SFU tokens harmless after membership/lease removal,
 * including self-hosted LiveKit, where RemoveParticipant alone does not revoke JWTs.
 */
export class PartyVoice {
  private rooms = new Map<string, VoiceRoom>();
  private pending: Promise<unknown> = Promise.resolve();
  private closed = false;
  readonly media: VoiceMedia;
  private parties: VoiceParties;
  constructor(readonly config: VoiceConfig, store: Store, private now: () => number,
    private notify: (players: string[]) => void, media?: VoiceMedia, parties?: VoiceParties) {
    this.parties = parties ?? journeyParties(store, now);
    this.media = media ?? new RoomServiceClient(config.adminUrl ?? config.url.replace(/^ws/, 'http'), config.apiKey, config.apiSecret,
      { requestTimeout: 2, failover: false });
  }
  private serial<T>(fn: () => Promise<T>): Promise<T> {
    const result = this.pending.then(fn);
    this.pending = result.catch(() => {});
    return result;
  }
  private prefix(party: string) { return `${this.config.namespace}-${party}-`; }
  private name(party: string) { return this.prefix(party) + randomUUID(); }
  private async retire(room: VoiceRoom) {
    for (const name of room.retiring) {
      try { await this.media.deleteRoom(name); }
      catch (e) { if ((e as { code?: string }).code !== 'not_found') throw new Error('VOICE_UNAVAILABLE'); }
      room.retiring.delete(name);
    }
  }
  private async rotate(room: VoiceRoom, remove: string[]) {
    const affected = [...room.leases.keys()];
    for (const player of remove) room.leases.delete(player);
    room.retiring.add(room.name);
    room.name = this.name(room.party);
    room.ready = false;
    // Notify first: healthy clients stop using the old media room immediately,
    // even if the SFU admin API is temporarily unavailable. New grants fail closed.
    this.notify(affected);
    await this.retire(room);
  }
  private speaks(player: string): Promise<boolean> {
    return this.parties.canSpeak ? this.parties.canSpeak(player) : Promise.resolve(true);
  }
  private async reconcile(room: VoiceRoom) {
    const invalid: string[] = [];
    for (const lease of room.leases.values()) {
      const party = await this.parties.partyOf(lease.player);
      const auth = await this.parties.authorized(lease.player, lease.tokenHash);
      // A publish right that changed (voice ban started or ended): the old token must not stay usable, the member rejoins.
      if (lease.expires <= this.now() || !auth || party?.id !== room.party ||
        !party.members.includes(lease.player) || lease.speak !== await this.speaks(lease.player)) invalid.push(lease.player);
    }
    if (invalid.length) await this.rotate(room, invalid);
    await this.retire(room);
  }
  private async roomFor(party: string): Promise<VoiceRoom> {
    let room = this.rooms.get(party);
    if (!room) {
      room = { party, name: this.name(party), ready: false, leases: new Map(), retiring: new Set() };
      // Reclaim media sessions left by an earlier process before admitting anyone.
      // Only this environment's namespace and this party are eligible for deletion.
      const previous = await this.media.listRooms();
      for (const old of previous) if (old.name.startsWith(this.prefix(party))) room.retiring.add(old.name);
      this.rooms.set(party, room);
    }
    await this.reconcile(room);
    if (!room.ready) {
      await this.media.createRoom({ name: room.name, maxParticipants: this.config.maxParticipants, emptyTimeout: 30, departureTimeout: 10 });
      room.ready = true;
    }
    return room;
  }
  join(player: string, hash: string, request: string) {
    return this.serial(async () => {
      if (this.closed) throw new Error('VOICE_UNAVAILABLE');
      const party = await this.parties.partyOf(player);
      if (!party?.members.includes(player)) throw new Error('VOICE_NO_PARTY');
      const existing = this.rooms.get(party.id)?.leases.has(player);
      const total = [...this.rooms.values()].reduce((sum, r) => sum + r.leases.size, 0);
      if (!existing && total >= (this.config.maxTotalParticipants ?? 32)) throw new Error('VOICE_BUSY');
      const room = await this.roomFor(party.id);
      const before = room.leases.get(player);
      if (before && (before.request !== request || before.tokenHash !== hash)) await this.rotate(room, [player]);
      if (!room.leases.has(player) && room.leases.size >= this.config.maxParticipants) throw new Error('VOICE_FULL');
      // Membership/auth may change while an external create/delete request is in flight.
      const fresh = await this.parties.partyOf(player);
      const auth = await this.parties.authorized(player, hash);
      if (!auth || fresh?.id !== party.id || !fresh.members.includes(player)) throw new Error('VOICE_NO_PARTY');
      if (!room.ready) {
        await this.media.createRoom({ name: room.name, maxParticipants: this.config.maxParticipants, emptyTimeout: 30, departureTimeout: 10 });
        room.ready = true;
        const latest = await this.parties.partyOf(player);
        if (latest?.id !== room.party || !latest.members.includes(player) ||
          !await this.parties.authorized(player, hash)) throw new Error('VOICE_NO_PARTY');
      }
      const speak = await this.speaks(player);
      // Reconciled above, so a kept lease was granted under this same answer.
      const lease: Lease = room.leases.get(player) ?? { id: randomUUID(), request, player, tokenHash: hash, expires: 0, speak };
      lease.expires = this.now() + VOICE_LEASE_MS;
      room.leases.set(player, lease);
      const who = await this.parties.identity?.(player) ?? { identity: player, name: player.slice(0, 8) };
      const token = new AccessToken(this.config.apiKey, this.config.apiSecret, { identity: who.identity, ttl: 60, name: who.name });
      token.addGrant({ roomJoin: true, room: room.name, canPublish: lease.speak, canPublishSources: lease.speak ? [TrackSource.MICROPHONE] : [],
        canSubscribe: true, canPublishData: false, canUpdateOwnMetadata: false });
      return { ...this.view(room, player), url: this.config.url, token: await token.toJwt(), lease_id: lease.id,
        lease_ms: VOICE_LEASE_MS, heartbeat_ms: 5000, ...this.speech(lease) };
    });
  }
  heartbeat(player: string, hash: string, id: string) {
    return this.serial(async () => {
      const party = await this.parties.partyOf(player);
      const room = party && this.rooms.get(party.id);
      if (!room) throw new Error('VOICE_EXPIRED');
      await this.reconcile(room);
      const lease = room.leases.get(player);
      if (!lease || lease.id !== id || lease.tokenHash !== hash) throw new Error('VOICE_EXPIRED');
      lease.expires = this.now() + VOICE_LEASE_MS;
      return { ...this.view(room, player), lease_id: lease.id, lease_ms: VOICE_LEASE_MS, ...this.speech(lease) };
    });
  }
  leave(player: string, id: string) {
    return this.serial(async () => {
      for (const room of this.rooms.values()) if (room.leases.get(player)?.id === id) await this.rotate(room, [player]);
      return { ok: true };
    });
  }
  /** This player holds a lease in some room now (its heartbeat follows a changed right to talk, SEN-C-763). */
  holds(player: string): boolean {
    return [...this.rooms.values()].some(room => room.leases.has(player));
  }
  membershipChanged(players: string[]) {
    return this.serial(async () => {
      for (const room of this.rooms.values()) if (players.some(p => room.leases.has(p))) await this.reconcile(room);
    });
  }
  revoke(player: string, hash?: string) {
    return this.serial(async () => {
      for (const room of this.rooms.values()) {
        const lease = room.leases.get(player);
        if (lease && (!hash || hash === lease.tokenHash)) await this.rotate(room, [player]);
      }
    });
  }
  sweep() { return this.serial(async () => {
    for (const room of this.rooms.values()) {
      // A failed SFU operation in one room must not starve all other leases.
      try {
        await this.reconcile(room);
        if (!room.leases.size) {
          if (room.ready) { room.retiring.add(room.name); await this.retire(room); }
          this.rooms.delete(room.party);
        }
      } catch { /* New grants remain blocked until retirement succeeds. */ }
    }
  }); }
  /** `can_speak` only where the parties decide it (the dynamic farm); Journey's responses are unchanged. */
  private speech(lease: Lease): { can_speak?: boolean } {
    return this.parties.canSpeak ? { can_speak: lease.speak } : {};
  }
  private view(room: VoiceRoom, player: string) {
    return { available: true, party_id: room.party, room: room.name, capacity: this.config.maxParticipants,
      participants: [...room.leases.keys()].map(p => this.parties.publicId?.(p) ?? p), joined: room.leases.has(player) };
  }
  async close() {
    this.closed = true;
    await this.serial(async () => {
      for (const room of this.rooms.values()) {
        try { await this.rotate(room, [...room.leases.keys()]); } catch { /* next owner reclaims this namespace on join */ }
      }
      this.rooms.clear();
    });
  }
}
