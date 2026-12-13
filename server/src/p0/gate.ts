/**
 * SYS-UPDATE / SYS-MAINT on the server (SGODOT-232; user decision via 奕星, contract with 刘邦 who draws the two
 * full-screen cards). After the demo key (401) and before any P0 route or rate limit, in §10.7.1's order — Update
 * wins over Maintenance, so an old client sees Update once instead of being stopped again when maintenance ends:
 *  - Update: a request carrying `x-p0-version: <versionCode>` below the minimum gets HTTP 426
 *    {ok:false, code:"update_required", url}. No header (desktop, editor, test builds) always passes. Without a
 *    download url there is no minimum (q(74), 李白 / 苏烈 on #85): an Update card with nowhere to go would strand the
 *    player, so the admin route refuses a minimum without one and a start-up minimum without one only warns.
 *  - Maintenance: while on, every /v1/p0/* request (state, commands, presence, telemetry, the outpost WebSocket
 *    upgrade) gets HTTP 503 {ok:false, code:"maintenance", back_at?} — back_at is UTC ISO, absent when unknown.
 *  - Features (SGODOT-396 ①, the wipe's second guard; 397 the client side): with P0_REQUIRE_FEATURES (comma-separated,
 *    e.g. `save_v7`), a request whose `x-p0-features` lacks one of them gets the same 426 {ok:false,
 *    code:"update_required", url} — a build from before the wipe asks to be updated instead of playing on the new saves,
 *    through the Update card it already has. Unlike the version, no header is no feature: refused. Off when unset (dev,
 *    tests, tools); like the minimum, not enforced without a download url, and the server says so at start.
 * /v1/healthz and the admin app (127.0.0.1 inside the container) are never gated.
 *
 * Settings: P0_MIN_VERSION / P0_UPDATE_URL and P0_MAINT=1 / P0_MAINT_UNTIL at start, changed at run time through the
 * admin routes (deploy-hk.sh maint-on / maint-off / min-version), which persist to <save dir>/gate.json so a restart
 * keeps them. The environment can only make things stricter: the minimum is the higher of the two, and P0_MAINT=1
 * keeps maintenance on whatever the file says. A hand-edited gate.json with a wrong-typed field has that field ignored on
 * its own and reported (SEN-C-762), the rest in force; one that is not a JSON object at all is ignored whole (SEN-C-761).
 */
import { existsSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import type { IncomingHttpHeaders } from 'node:http';

/** update_on: a minimum is in force (min_version > 0 and a download url). */
export interface GateState { maintenance: { on: boolean; back_at?: string }; min_version: number; update_url: string; update_on: boolean;
  /** P0_REQUIRE_FEATURES (396 ①); features_on: they are enforced (some, and a download url). */
  features: string[]; features_on: boolean }
export type GateRefusal = { status: 426 | 503; body: { ok: false; code: 'update_required' | 'maintenance'; url?: string; back_at?: string } };
export interface GateFile { maintenance?: { on?: boolean; back_at?: string | null }; min_version?: number; update_url?: string }

/** "2026-10-09T06:30:00Z" for any time Date can read; undefined when empty or unreadable. */
export function isoMinute(raw: unknown): string | undefined {
  if (typeof raw !== 'string' || raw.trim() === '') return undefined;
  const t = Date.parse(raw);
  return Number.isNaN(t) ? undefined : new Date(t).toISOString().replace(/\.\d{3}Z$/, 'Z');
}

export class P0Gate {
  private file: GateFile = {};
  private readonly env: { maint: boolean; until?: string; min: number; url: string; features: string[] };
  /** Why gate.json could not be read (it is then ignored); tools/p0_server.ts prints it. */
  readonly loadError?: string;
  /** SEN-C-762: the wrong-typed fields of a gate.json that is otherwise read (each ignored on its own, the rest in force);
   * tools/p0_server.ts prints them. Empty when there are none. */
  readonly ignoredFields: string[] = [];

  /** file: where run-time changes persist (undefined = memory only, for tests and local playtests). fallback: the settings a
   * wrong-typed field falls back to instead of being dropped (the dynamic farm's reload keeps the last good value). */
  constructor(private readonly path?: string, env: NodeJS.ProcessEnv = process.env, fallback: GateFile = {}) {
    const min = Number(env.P0_MIN_VERSION ?? 0);
    this.env = { maint: env.P0_MAINT === '1', until: isoMinute(env.P0_MAINT_UNTIL), min: Number.isInteger(min) && min > 0 ? min : 0,
      url: String(env.P0_UPDATE_URL ?? ''), features: featureList(env.P0_REQUIRE_FEATURES) };
    if (path && existsSync(path)) {
      try {
        const read = readGateFile(JSON.parse(readFileSync(path, 'utf8')), fallback);
        // SEN-C-761: a file that parses but is not an object (null, an array, a number) is as unreadable as broken JSON —
        // ignored and reported — instead of reaching state() and failing every request. SEN-C-762: a wrong-typed field
        // is ignored on its own, so one hand-edit mistake does not also switch off the maintenance the file holds.
        if ('problem' in read) { this.loadError = `gate file ${read.problem}`; } else { this.file = read.file; this.ignoredFields = read.ignored; }
      } catch (e) { this.file = {}; this.loadError = String(e); }
    }
  }

  state(): GateState {
    const fileMin = Number.isInteger(this.file.min_version) ? Number(this.file.min_version) : 0;
    const on = this.env.maint || this.file.maintenance?.on === true;
    const backAt = this.file.maintenance?.on === true ? isoMinute(this.file.maintenance.back_at) : this.env.until;
    const minVersion = Math.max(this.env.min, fileMin);
    const updateUrl = this.file.update_url ?? this.env.url;
    return {
      maintenance: on ? { on: true, ...(backAt ? { back_at: backAt } : {}) } : { on: false },
      min_version: minVersion,
      update_url: updateUrl,
      update_on: minVersion > 0 && updateUrl !== '',
      features: [...this.env.features],
      features_on: this.env.features.length > 0 && updateUrl !== '',
    };
  }

  /** What the environment holds the gate to (admin answers show it: a lower minimum or maintenance off can't go under it). */
  envFloor(): { min_version: number; maintenance: boolean } { return { min_version: this.env.min, maintenance: this.env.maint }; }

  setMaintenance(on: boolean, backAt?: string): GateState {
    this.file.maintenance = on ? { on: true, back_at: isoMinute(backAt) ?? null } : { on: false, back_at: null };
    this.save();
    return this.state();
  }

  setMinVersion(version: number, url?: string): GateState {
    this.file.min_version = version;
    // An empty url clears the run-time one, so the environment's (P0_UPDATE_URL) applies again instead of being
    // overwritten with "" (苏烈 on #85).
    if (url === '') delete this.file.update_url;
    else if (url !== undefined) this.file.update_url = url;
    this.save();
    return this.state();
  }

  /** The refusal for a request with these headers, or null to let it through. Update is checked first (§10.7.1). */
  check(headers: IncomingHttpHeaders): GateRefusal | null {
    const st = this.state();
    const raw = headers['x-p0-version'];
    const sent = Array.isArray(raw) ? raw[0] : raw;
    if (st.update_on && sent !== undefined && sent !== '') {
      const v = /^\d+$/.test(sent.trim()) ? Number(sent.trim()) : 0;   // unreadable = too old
      if (v < st.min_version) return { status: 426, body: { ok: false, code: 'update_required', url: st.update_url } };
    }
    if (st.features_on) {
      const has = new Set(featureList(headers['x-p0-features']));
      if (st.features.some(f => !has.has(f))) return { status: 426, body: { ok: false, code: 'update_required', url: st.update_url } };
    }
    if (st.maintenance.on) {
      return { status: 503, body: { ok: false, code: 'maintenance', ...(st.maintenance.back_at ? { back_at: st.maintenance.back_at } : {}) } };
    }
    return null;
  }

  /** A copy of the file settings in force (what save() would write): the fallback of the next reload. */
  fileSettings(): GateFile { return structuredClone(this.file); }

  private save(): void {
    if (!this.path) return;
    const tmp = this.path + '.tmp';
    writeFileSync(tmp, JSON.stringify(this.file, null, 2));
    renameSync(tmp, this.path);
  }
}

/**
 * A parsed gate.json as P0Gate uses it, field by field (SEN-C-762): fields of the right type are kept, as are fields it does
 * not know (save() writes them back); a wrong-typed one is dropped — or takes its value in `fallback` — and named in
 * `ignored`. Absent fields are fine, and so is the null back_at that save() writes. `problem` when it is not an object at
 * all (SEN-C-761): the whole file is then ignored.
 */
export function readGateFile(raw: unknown, fallback: GateFile = {}): { file: GateFile; ignored: string[] } | { problem: string } {
  if (!isObject(raw)) return { problem: `is not a JSON object (${raw === null ? 'null' : Array.isArray(raw) ? 'array' : typeof raw})` };
  const f: Record<string, unknown> = { ...raw };
  const ignored: string[] = [];
  /** Ignore obj[key] (named `name` in the log): take `keep` instead when there is one, or drop it. */
  const ignore = (obj: Record<string, unknown>, key: string, name: string, why: string, keep: unknown) => {
    ignored.push(`${name} ${why} (${String(JSON.stringify(obj[key])).slice(0, 60)})`);
    if (keep === undefined) delete obj[key]; else obj[key] = structuredClone(keep);
  };
  if (f.min_version !== undefined && !(Number.isInteger(f.min_version) && (f.min_version as number) >= 0)) {
    ignore(f, 'min_version', 'min_version', 'is not a whole number ≥ 0', fallback.min_version);
  }
  if (f.update_url !== undefined && typeof f.update_url !== 'string') ignore(f, 'update_url', 'update_url', 'is not a string', fallback.update_url);
  if (f.maintenance !== undefined) {
    if (!isObject(f.maintenance)) {
      ignore(f, 'maintenance', 'maintenance', 'is not an object', fallback.maintenance);
    } else {
      const m: Record<string, unknown> = { ...f.maintenance };
      if (m.on !== undefined && typeof m.on !== 'boolean') ignore(m, 'on', 'maintenance.on', 'is not true/false', fallback.maintenance?.on);
      if (m.back_at !== undefined && m.back_at !== null && typeof m.back_at !== 'string') {
        ignore(m, 'back_at', 'maintenance.back_at', 'is not a string', fallback.maintenance?.back_at);
      }
      f.maintenance = m;
    }
  }
  return { file: f as GateFile, ignored };
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

/** `a, b,c` (or a repeated header) as its names, trimmed, empties dropped. */
function featureList(raw: string | string[] | undefined): string[] {
  return (Array.isArray(raw) ? raw.join(',') : raw ?? '').split(',').map(f => f.trim()).filter(Boolean);
}

/** The raw HTTP answer for a refused WebSocket upgrade: same status and JSON body as the routes. */
export function upgradeRefusal(r: GateRefusal): string {
  const body = JSON.stringify(r.body);
  const reason = r.status === 426 ? 'Upgrade Required' : 'Service Unavailable';
  return `HTTP/1.1 ${r.status} ${reason}\r\nContent-Type: application/json\r\nContent-Length: ${Buffer.byteLength(body)}\r\nConnection: close\r\n\r\n${body}`;
}
