// SEN-C-725: keeps the city's building chunks on the CDN in step with the claims, one run per timer tick
// (docs/plans/C-725.md). A run:
//
//   1. takes the claimed parcels from the game server (the config's claims_command, on production a host script that runs
//      a saved Cloud Assistant command: one JSON array of parcel ids on stdout);
//   2. if they differ from the last run's (<work>/state.json), rebuilds only the chunks of the parcels whose claim
//      changed (city.mjs `update`), so several claims between two ticks make one rebuild;
//   3. uploads every chunk the local manifest names that the live one does not (<work>/published.json, what the last
//      successful run put up), reads a sample of them back through the CDN, and only then uploads manifest.json.
//
// A failure anywhere before the manifest leaves the live manifest and every chunk it names untouched (chunk files
// are new addresses and are never deleted), and published.json unchanged, so the next tick uploads the same files
// again. Chunk uploads are idempotent (same name, same bytes).
//
// The first run in a work dir has no published.json: it reads the live manifest and adopts it only if it names
// exactly the chunks of the local one (the work dir is the one the live chunks came from). With no manifest online
// at all it refuses unless --full (a first upload of everything to an empty prefix, e.g. a test prefix).
//
// Credentials: none here. Uploads go through the aliyun CLI's ossutil with a named profile kept on the host
// (as tools/p0/publish_demo_apk.mjs); the config names the profile (and, with upload.config_path, the CLI config file
// holding it), never a key, and nothing logs the CLI's config.
//
// Files in <work> besides city3d.mjs's: published.json, sync-status.json (failures, for the alerts), sync.lock
// (one run at a time), logs/sync.log (one JSON line per run, rotated at 5 MB).
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { appendFileSync, existsSync, mkdirSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { gunzipSync } from 'node:zlib';
import { chunkPath, contentHash, update, writeAtomic } from './city.mjs';

export const PARCEL_ID = /^p-[A-Za-z0-9_*-]{1,98}$/;
const sha256 = (buf) => createHash('sha256').update(buf).digest('hex');
const readJson = (file) => (existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : null);

export const DEFAULTS = { max_unclaim: 100, verify_max: 20, realert_hours: 6, command_timeout_s: 120, upload_timeout_s: 300 };

/** The host's sync config (sync.example.json), checked; defaults filled in. Throws on anything missing or odd. */
export function readConfig(file) {
  const c = { ...DEFAULTS, ...JSON.parse(readFileSync(file, 'utf8')) };
  const strings = (v) => Array.isArray(v) && v.length > 0 && v.every((x) => typeof x === 'string' && x);
  if (!strings(c.claims_command)) throw new Error('config: claims_command must be a command and its arguments');
  if (!strings(c.alert_command)) throw new Error('config: alert_command must be a command and its arguments (it gets the message on stdin)');
  if (!/^https:\/\/.+\/$/.test(c.public_url ?? '')) throw new Error('config: public_url must be https and end in /');
  const u = c.upload ?? {};
  if (!u.bucket || !/^[^/].*\/$/.test(u.prefix ?? '')) throw new Error('config: upload needs bucket and a prefix ending in /');
  if (u.extra_args !== undefined && !(Array.isArray(u.extra_args) && u.extra_args.every((x) => typeof x === 'string'))) throw new Error('config: upload.extra_args must be strings');
  if (u.config_path !== undefined && !(typeof u.config_path === 'string' && u.config_path.startsWith('/'))) throw new Error('config: upload.config_path must be an absolute path');
  for (const k of Object.keys(DEFAULTS)) if (!(Number.isFinite(c[k]) && c[k] >= 0)) throw new Error(`config: ${k} must be a number`);
  return c;
}

/** Runs a command (no shell), stdin from `input`; resolves stdout, rejects with the exit code and the end of stderr. */
export function runCommand([cmd, ...args], { input = '', timeoutS = 120 } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(cmd, args, { stdio: ['pipe', 'pipe', 'pipe'], timeout: timeoutS * 1000 });
    const out = [], err = [];
    child.stdout.on('data', (d) => out.push(d));
    child.stderr.on('data', (d) => err.push(d));
    child.on('error', reject);
    // A command that exits without reading its input (or fails at once) closes the pipe: the write then gets EPIPE,
    // which must not become an uncaught exception that kills the run before it logs and alerts. The exit code decides.
    child.stdin.on('error', () => {});
    child.on('close', (code, signal) => {
      if (code === 0) return resolve(Buffer.concat(out).toString('utf8'));
      const tail = Buffer.concat(err).toString('utf8').trim().slice(-300);
      reject(new Error(`${cmd} ${signal ? `killed (${signal})` : `exited ${code}`}${tail ? `: ${tail}` : ''}`));
    });
    child.stdin.end(input);
  });
}

/** The real side effects, from the config: the claims command, ossutil uploads, HTTPS reads and the alert command. */
export function hostIo(config) {
  const u = config.upload;
  return {
    async claims() { return runCommand(config.claims_command, { timeoutS: config.command_timeout_s }); },
    async put(file, key, { contentType, cacheControl }) {
      const cli = u.profile ? ['--profile', u.profile] : [];
      // SEN-C-727: the CLI takes --config-path (the file holding the profile) only between ossutil and the verb.
      const configPath = u.config_path ? ['--config-path', u.config_path] : [];
      await runCommand(['aliyun', ...cli, 'ossutil', ...configPath, 'cp', file, `oss://${u.bucket}/${u.prefix}${key}`, '-f',
        '--content-type', contentType, '--cache-control', cacheControl, ...(u.region ? ['--region', u.region] : []), ...(u.extra_args ?? [])],
      { timeoutS: config.upload_timeout_s });
    },
    async get(url) {
      const res = await fetch(url, { signal: AbortSignal.timeout(30000) });
      if (res.status === 404) return null;
      if (!res.ok) throw new Error(`GET ${url}: ${res.status}`);
      return Buffer.from(await res.arrayBuffer());
    },
    async alert(text) { await runCommand(config.alert_command, { input: text, timeoutS: config.command_timeout_s }); },
  };
}

/** The claims command's output: one JSON array of distinct parcel ids. */
export function parseClaims(text) {
  let ids;
  try { ids = JSON.parse(text); } catch { throw new Error('claims: not JSON'); }
  if (!Array.isArray(ids)) throw new Error('claims: not an array');
  const bad = ids.find((id) => typeof id !== 'string' || !PARCEL_ID.test(id));
  if (bad !== undefined) throw new Error(`claims: not a parcel id: ${JSON.stringify(bad).slice(0, 60)}`);
  if (new Set(ids).size !== ids.length) throw new Error('claims: duplicate ids');
  return new Set(ids);
}

const sameChunks = (a, b) => {
  const ka = Object.keys(a), kb = Object.keys(b);
  return ka.length === kb.length && ka.every((k) => a[k] === b[k]);
};

/**
 * One run (no lock, no alerts: runSync does those). Returns what it did: { claimed, changed, rebuilt, uploaded, manifest_sha256? }.
 * opts: dryRun (rebuild locally, upload nothing), full (first upload to an empty prefix), allowUnclaim (skip max_unclaim once).
 */
export async function syncOnce(work, config, io, { dryRun = false, full = false, allowUnclaim = false, log = () => {} } = {}) {
  const prep = join(work, 'prep'), publish = join(work, 'publish'), state = join(work, 'state.json'), pubFile = join(work, 'published.json');
  const prev = readJson(state);
  if (!prev || !existsSync(join(publish, 'manifest.json'))) throw new Error(`no full build in ${work}: run city3d.mjs all first`);
  let published = readJson(pubFile);
  if (!published) {
    const liveBytes = await io.get(`${config.public_url}manifest.json`);
    const local = readJson(join(publish, 'manifest.json'));
    if (liveBytes) {
      const live = JSON.parse(liveBytes.toString('utf8'));
      if (!sameChunks(live.chunks ?? {}, local.chunks)) throw new Error('the live manifest is not this work dir\'s: refusing to adopt it (docs/plans/C-725.md section 4)');
      published = { chunks: live.chunks, manifest_sha256: sha256(liveBytes), adopted_at: new Date().toISOString() };
      writeAtomic(pubFile, JSON.stringify(published));   // a fact about what is live: kept on --dry-run too
      log({ adopted: published.manifest_sha256, chunks: Object.keys(live.chunks).length });
    } else if (full) {
      published = { chunks: {} };
    } else throw new Error(`no manifest at ${config.public_url}: pass --full for a first upload of everything`);
  }

  const claimed = parseClaims(await io.claims());
  const before = new Set(prev.claimed);
  const unclaimed = [...before].filter((p) => !claimed.has(p)), added = [...claimed].filter((p) => !before.has(p));
  if (unclaimed.length > config.max_unclaim && !allowUnclaim) {
    throw new Error(`${unclaimed.length} parcels would be unclaimed at once (max_unclaim ${config.max_unclaim}): check the claims source, or run once with --allow-unclaim`);
  }
  let rebuilt = [];
  if (unclaimed.length || added.length) rebuilt = update(prep, publish, { claimed, state }).chunks;

  const manifestFile = join(publish, 'manifest.json');
  const manifestBytes = readFileSync(manifestFile), manifest = JSON.parse(manifestBytes.toString('utf8'));
  const pending = Object.keys(manifest.chunks).filter((k) => manifest.chunks[k] !== published.chunks[k]).sort();
  const result = { claimed: claimed.size, changed: unclaimed.length + added.length, rebuilt: rebuilt.length, uploaded: 0, pending: pending.length };
  if (!pending.length || dryRun) return { ...result, files: dryRun ? pending.map((k) => chunkPath(k, manifest.chunks[k])) : undefined };

  // Every file must be whole and named by its content before it goes up.
  const files = pending.map((k) => {
    const rel = chunkPath(k, manifest.chunks[k]), bytes = readFileSync(join(publish, rel));
    if (contentHash(gunzipSync(bytes)) !== manifest.chunks[k]) throw new Error(`${rel}: content does not match its name`);
    return { rel, bytes };
  });
  for (const { rel } of files) await io.put(join(publish, rel), rel, { contentType: 'application/octet-stream', cacheControl: 'public, max-age=31536000, immutable' });
  // Read a sample back through the CDN before any client is pointed at them (new addresses: nothing cached yet).
  const step = Math.max(1, Math.ceil(files.length / Math.max(1, config.verify_max)));
  for (let i = 0; i < files.length; i += step) {
    const got = await io.get(`${config.public_url}${files[i].rel}`);
    if (!got || !got.equals(files[i].bytes)) throw new Error(`${files[i].rel}: the CDN does not serve what was uploaded`);
  }
  await io.put(manifestFile, 'manifest.json', { contentType: 'application/json', cacheControl: 'max-age=300' });
  const manifest_sha256 = sha256(manifestBytes);
  writeAtomic(pubFile, JSON.stringify({ chunks: manifest.chunks, manifest_sha256, generated_at: manifest.generated_at, published_at: new Date().toISOString() }));
  return { ...result, uploaded: files.length, manifest_sha256 };
}

/** One JSON line to <work>/logs/sync.log (and stdout); the log moves to sync.log.1 past 5 MB. */
export function logger(work, print = console.log) {
  const dir = join(work, 'logs'), file = join(dir, 'sync.log');
  return (entry) => {
    const line = JSON.stringify({ at: new Date().toISOString(), ...entry });
    print(line);
    mkdirSync(dir, { recursive: true });
    if (existsSync(file) && statSync(file).size > 5 * 1024 * 1024) renameSync(file, `${file}.1`);
    appendFileSync(file, `${line}\n`);
  };
}

/** One run at a time per work dir: a lock directory holding the pid; a dead holder's lock is taken over. */
function lock(work) {
  const dir = join(work, 'sync.lock');
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      mkdirSync(dir);
      writeFileSync(join(dir, 'pid'), String(process.pid));
      return () => rmSync(dir, { recursive: true, force: true });
    } catch (e) {
      if (e.code !== 'EEXIST') throw e;
      const pid = Number(existsSync(join(dir, 'pid')) ? readFileSync(join(dir, 'pid'), 'utf8') : NaN);
      let alive = false;
      try { if (pid > 0) { process.kill(pid, 0); alive = true; } } catch (k) { alive = k.code === 'EPERM'; }
      if (alive || (!pid && Date.now() - statSync(dir).mtimeMs < 60000)) return null;
      rmSync(dir, { recursive: true, force: true });
    }
  }
  return null;
}

/**
 * A timer tick: lock, syncOnce, log, and alert on the first failure, again every realert_hours while it keeps failing,
 * and once when it works again. Returns the process exit code (0 also when another run holds the lock).
 */
export async function runSync(work, config, io, opts = {}) {
  const log = opts.log ?? logger(work);
  const now = opts.now ?? (() => Date.now());
  let release;
  try { release = lock(work); } catch (e) {
    // The work dir itself is unusable (permissions, disk): nothing else can be written, but it can still be told.
    log({ ok: false, error: `sync.lock: ${e.message}` });
    try { await io.alert(`city3d sync cannot lock ${work}: ${e.message}`); } catch (a) { log({ alert_failed: a.message }); }
    return 1;
  }
  if (!release) { log({ skipped: 'another run holds sync.lock' }); return 0; }
  const statusFile = join(work, 'sync-status.json');
  const status = readJson(statusFile) ?? { failures: 0 };
  const t0 = now();
  const notify = async (text) => {
    try { await io.alert(text); status.last_alert_at = now(); } catch (e) { log({ alert_failed: e.message }); }
  };
  try {
    const res = await syncOnce(work, config, io, { ...opts, log });
    log({ ok: true, ...res, ms: now() - t0 });
    if (status.failures > 0) await notify(`city3d sync works again after ${status.failures} failed run(s) since ${new Date(status.failing_since).toISOString()} (${work})`);
    Object.assign(status, { failures: 0, failing_since: null, last_error: null, last_ok_at: now() });
    if (res.uploaded) status.last_upload = { at: now(), chunks: res.uploaded, manifest_sha256: res.manifest_sha256 };
    return 0;
  } catch (e) {
    log({ ok: false, error: e.message, ms: now() - t0 });
    status.failures = (status.failures ?? 0) + 1;
    status.failing_since ??= now();
    status.last_error = e.message;
    if (status.failures === 1 || now() - (status.last_alert_at ?? 0) >= config.realert_hours * 3600000) {
      await notify(`city3d sync failed (${status.failures} run(s) since ${new Date(status.failing_since).toISOString()}); the live manifest is unchanged. ${e.message} (${work}, log: logs/sync.log)`);
    }
    return 1;
  } finally {
    status.last_run_at = now();
    writeAtomic(statusFile, JSON.stringify(status, null, 1));
    release();
  }
}
