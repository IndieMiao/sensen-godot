/**
 * The dynamic farm's minimum client version (SEN-C-749, ahead of the rules rework in SEN-C-748): P0's Update gate (gate.ts) on
 * every /v1/parcels request and on the two dynamic farm WebSocket upgrades (the rooms and the social connection).
 *  - The client sends its versionCode as `x-df-version` (staged into the package at build time; the editor sends none).
 *  - A request below the minimum gets HTTP 426 {ok:false, code:"update_required", url}, the same body as P0's; the client
 *    puts up its whole-screen Update card and the button opens url. Everything else (sign-in, account deletion, Journey's
 *    own routes) is never gated.
 *  - Unlike P0, a request with no version (or an unreadable one) counts as version 0, so is refused while the gate is on:
 *    the packages players hold today send none, and they are exactly the ones the new rules must keep out.
 *  - The minimum is in force only with a download url (P0's rule: an Update card with nowhere to go would strand the
 *    player). Default minimum 0: off, nothing changes.
 *
 * Settings, P0's way: DF_MIN_VERSION / DF_UPDATE_URL in the environment are the floor (the minimum is the higher of the
 * environment's and the file's; the file's url wins when it has one), and a run-time file DF_GATE_FILE in P0's gate.json
 * shape ({min_version, update_url}) changes them without a restart: ops.sh gate writes it (and logs who changed what in
 * gate.log beside it), and the server reads it again when its modification time or size changes, looked at no more than
 * once every RELOAD_MS. Each change it takes is logged as one JSON line. A file that cannot be read keeps the settings
 * in force (at start: the environment's) and is logged; a file that is removed drops back to the environment. So does
 * one that is JSON but not an object — null, an array, a number (SEN-C-761): it used to reach every /v1/parcels request
 * and answer 500. A wrong-typed field on its own (min_version "7", update_url 7) is ignored by itself and logged, the
 * file's other fields taken (SEN-C-762, P0Gate's readGateFile): at start the environment's value stands in for it, on a
 * reload the value in force before it.
 * Maintenance and required features are P0-only and never apply here, whatever the file says.
 */
import { statSync } from 'node:fs';
import type { IncomingHttpHeaders } from 'node:http';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { P0Gate, type GateRefusal } from '../p0/gate.js';
import { routeMatches } from '../p0/guard.js';

export const DF_VERSION_HEADER = 'x-df-version';
/** How often the run-time file's modification time is looked at, at most (ms). */
export const RELOAD_MS = 2000;
const PREFIX = '/v1/parcels';

export interface ParcelGateState { min_version: number; update_url: string; update_on: boolean }

export class ParcelVersionGate {
  private gate: P0Gate;
  private readonly env: NodeJS.ProcessEnv;
  private stamp = '';
  private checkedAt = -Infinity;
  /** Why the file could not be read at start (it is then ignored); index.ts prints it. */
  readonly loadError?: string;
  /** The wrong-typed fields of the file at start, each ignored on its own (SEN-C-762); index.ts prints them. */
  readonly ignoredFields: string[];

  /** path: DF_GATE_FILE (undefined = the environment only: tests, local runs). */
  constructor(private readonly path?: string, env: NodeJS.ProcessEnv = process.env, private readonly now: () => number = Date.now,
    private readonly log: (line: string) => void = line => console.log(line)) {
    // Only the Update settings reach P0's gate: no maintenance, no required features.
    this.env = { P0_MIN_VERSION: env.DF_MIN_VERSION, P0_UPDATE_URL: env.DF_UPDATE_URL };
    this.stamp = this.fileStamp();
    this.gate = new P0Gate(path, this.env);
    this.checkedAt = now();
    if (this.gate.loadError) this.loadError = this.gate.loadError;
    this.ignoredFields = [...this.gate.ignoredFields];
  }

  state(): ParcelGateState {
    this.refresh();
    const s = this.gate.state();
    return { min_version: s.min_version, update_url: s.update_url, update_on: s.update_on };
  }

  /** What the environment holds the minimum to (the file can raise it, never lower it). */
  envFloor(): number { return this.gate.envFloor().min_version; }

  /** The 426 for a dynamic farm request or upgrade with these headers, or null to let it through. */
  check(headers: IncomingHttpHeaders): GateRefusal | null {
    if (!this.state().update_on) return null;
    const raw = headers[DF_VERSION_HEADER];
    const sent = (Array.isArray(raw) ? raw[0] : raw)?.trim() ?? '';
    // No version at all is as old as it gets (see above); P0's gate reads an unreadable one as 0 too.
    const refused = this.gate.check({ 'x-p0-version': sent === '' ? '0' : sent });
    return refused?.status === 426 ? refused : null;
  }

  /** The file's modification time and size, '' when there is none. */
  private fileStamp(): string {
    if (!this.path) return '';
    try { const s = statSync(this.path); return `${s.mtimeMs}:${s.size}`; } catch { return ''; }
  }

  private refresh(): void {
    if (!this.path) return;
    const now = this.now();
    if (now - this.checkedAt < RELOAD_MS) return;
    this.checkedAt = now;
    const stamp = this.fileStamp();
    if (stamp === this.stamp) return;
    // A wrong-typed field keeps the value in force before it (a hand-edit slip must not open the gate either).
    const next = new P0Gate(stamp === '' ? undefined : this.path, this.env, this.gate.fileSettings());
    if (next.loadError) {
      // A broken file must not open the gate: keep what is in force and say so once per change of the file.
      this.stamp = stamp;
      this.log(JSON.stringify({ df_gate: 'unreadable', error: next.loadError.slice(0, 200), kept: this.summary(this.gate), at: now }));
      return;
    }
    const before = this.summary(this.gate);
    this.stamp = stamp;
    this.gate = next;
    const ignored = next.ignoredFields.length > 0 ? { ignored: next.ignoredFields.map(f => f.slice(0, 200)) } : {};
    this.log(JSON.stringify({ df_gate: 'reloaded', from: before, to: this.summary(next), ...ignored, at: now }));
  }

  private summary(g: P0Gate): ParcelGateState {
    const s = g.state();
    return { min_version: s.min_version, update_url: s.update_url, update_on: s.update_on };
  }
}

/** What /v1/healthz says of the gate: the minimum in force (0 while off) and the download url (ops.sh gate waits for both). */
export function dfGateHealth(gate: ParcelVersionGate): { df_min_version: number; df_update_url: string } {
  const s = gate.state();
  return { df_min_version: s.update_on ? s.min_version : 0, df_update_url: s.update_url };
}

/** Whether a request is for the dynamic farm routes: /v1/parcels and everything under it (decoded as P0's guard does). */
export const isParcelRequest = (req: FastifyRequest): boolean => routeMatches(req, p => p === PREFIX || p.startsWith(PREFIX + '/'));

/** Register before the parcel routes: a refused request is answered before any of them (and before their sign-in check). */
export function registerParcelGate(app: FastifyInstance, gate: ParcelVersionGate): void {
  app.addHook('onRequest', async (req, reply) => {
    if (!isParcelRequest(req)) return;
    const refused = gate.check(req.headers);
    if (refused) return reply.code(refused.status).send(refused.body);
  });
}
