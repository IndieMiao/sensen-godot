// SEN-C-725: the timer's run against a made-up block and a fake bucket / CDN / claims source (no network, no OSS):
// only changed chunks go up, the manifest last; failures leave the live manifest as it was and alert; the first run
// adopts the live manifest only when it is this work dir's.
import assert from 'node:assert/strict';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, test } from 'node:test';
import { buildAll, chunkPath, projector, readChunk } from '../city.mjs';
import { DEFAULTS, hostIo, parseClaims, readConfig, runCommand, runSync, syncOnce } from '../sync.mjs';

const root = mkdtempSync(join(tmpdir(), 'city3d-sync-test-'));
after(() => rmSync(root, { recursive: true, force: true }));
const proj = projector();
const square = (x, y, s = 10) => ({ type: 'Polygon', coordinates: [[[x, y], [x + s, y], [x + s, y + s], [x, y + s], [x, y]].map(proj.from)] });
const b = (id, parcel, x, y) => ({ id, block_id: parcel, height_m: 9, geometry: square(x, y) });
const URL0 = 'https://cdn.example.test/city3d/sf-r8/';
const CONFIG = { ...DEFAULTS, claims_command: ['x'], alert_command: ['x'], public_url: URL0, upload: { bucket: 'b', prefix: 'city3d/sf-r8/' } };
let n = 0;

/** A work dir after `city3d.mjs all` with nothing claimed: p-1 in chunk 0_0, p-2 in 1_0, p-3 in 2_0. */
function workDir() {
  const work = join(root, `w${++n}`), prep = join(work, 'prep');
  mkdirSync(prep, { recursive: true });
  writeFileSync(join(prep, 'block.json'), JSON.stringify({ bbox: [], buildings: [b('p-1#0', 'p-1', 10, 10), b('p-2#0', 'p-2', 160, 10), b('p-3#0', 'p-3', 310, 10)], trees: [], parks: [] }));
  for (const f of ['slots.geojson', 'lamps.geojson']) writeFileSync(join(prep, f), JSON.stringify({ type: 'FeatureCollection', features: [] }));
  buildAll(prep, join(work, 'publish'), { dataset: 'test-r1', state: join(work, 'state.json') });
  return work;
}

/** The bucket behind the CDN, the claims on the server and what was alerted. `upload(work)` puts the whole build up. */
function fakeHost() {
  const host = { bucket: new Map(), claims: [], alerts: [], puts: [], failPut: null, corrupt: null, claimsText: null };
  host.io = {
    async claims() { return host.claimsText ?? JSON.stringify(host.claims); },
    async put(file, key, meta) {
      if (host.failPut?.(key)) throw new Error(`aliyun exited 1: put ${key} refused`);
      host.puts.push({ key, ...meta });
      host.bucket.set(key, readFileSync(file));
    },
    async get(url) {
      assert.ok(url.startsWith(URL0));
      const key = url.slice(URL0.length);
      if (host.corrupt === key) return Buffer.from('x');
      return host.bucket.get(key) ?? null;
    },
    async alert(text) { host.alerts.push(text); },
  };
  host.upload = (work) => {
    const m = JSON.parse(readFileSync(join(work, 'publish/manifest.json'), 'utf8'));
    for (const [k, h] of Object.entries(m.chunks)) host.bucket.set(chunkPath(k, h), readFileSync(join(work, 'publish', chunkPath(k, h))));
    host.bucket.set('manifest.json', readFileSync(join(work, 'publish/manifest.json')));
  };
  host.live = () => JSON.parse(host.bucket.get('manifest.json').toString('utf8'));
  return host;
}
const quiet = { log: () => {} };

test('first run adopts the live manifest, then uploads only the claimed parcels\' chunks, the manifest last', async () => {
  const work = workDir(), host = fakeHost();
  host.upload(work);
  const before = host.live();
  host.claims = ['p-1'];
  const res = await syncOnce(work, CONFIG, host.io, quiet);
  assert.deepEqual({ ...res, manifest_sha256: undefined }, { claimed: 1, changed: 1, rebuilt: 1, uploaded: 1, pending: 1, manifest_sha256: undefined });
  assert.deepEqual(host.puts.map((p) => p.key), [chunkPath('0_0', host.live().chunks['0_0']), 'manifest.json']);
  assert.deepEqual(host.puts.map((p) => [p.contentType, p.cacheControl]), [['application/octet-stream', 'public, max-age=31536000, immutable'], ['application/json', 'max-age=300']]);
  const live = host.live();
  assert.notEqual(live.chunks['0_0'], before.chunks['0_0']);
  assert.equal(live.chunks['1_0'], before.chunks['1_0']);
  assert.deepEqual(readChunk(join(work, 'publish', chunkPath('0_0', live.chunks['0_0']))).header.excluded, ['p-1']);
  assert.ok(host.bucket.has(chunkPath('0_0', before.chunks['0_0'])), 'the old chunk stays for clients on the old manifest');
  const published = JSON.parse(readFileSync(join(work, 'published.json'), 'utf8'));
  assert.deepEqual(published.chunks, live.chunks);

  // A tick with nothing new uploads nothing.
  host.puts.length = 0;
  assert.deepEqual(await syncOnce(work, CONFIG, host.io, quiet), { claimed: 1, changed: 0, rebuilt: 0, uploaded: 0, pending: 0, files: undefined });
  assert.equal(host.puts.length, 0);

  // Several claims between two ticks make one rebuild: p-2 and p-3 claimed, p-1 released.
  host.claims = ['p-2', 'p-3'];
  const next = await syncOnce(work, CONFIG, host.io, quiet);
  assert.equal(next.changed, 3);
  assert.equal(next.uploaded, 3);
  assert.equal(host.puts.at(-1).key, 'manifest.json');
  assert.equal(host.live().chunks['0_0'], before.chunks['0_0'], 'p-1 baked in again: the same content as the full build');
});

test('a failed upload leaves the live manifest; the next tick uploads the same files; alerts on failure and recovery', async () => {
  const work = workDir(), host = fakeHost();
  host.upload(work);
  const before = host.bucket.get('manifest.json');
  host.claims = ['p-2'];
  host.failPut = (key) => key.startsWith('c/1_0.');
  let clock = Date.UTC(2026, 11, 11, 2);
  const opts = { log: () => {}, now: () => clock };
  assert.equal(await runSync(work, CONFIG, host.io, opts), 1);
  assert.ok(host.bucket.get('manifest.json').equals(before), 'the live manifest is untouched');
  assert.equal(host.alerts.length, 1);
  assert.match(host.alerts[0], /city3d sync failed \(1 run\(s\).*live manifest is unchanged.*put c\/1_0\..*refused/);
  // Still failing ten minutes later: no new alert; six hours later: one more.
  clock += 10 * 60000;
  assert.equal(await runSync(work, CONFIG, host.io, opts), 1);
  assert.equal(host.alerts.length, 1);
  clock += 6 * 3600000;
  assert.equal(await runSync(work, CONFIG, host.io, opts), 1);
  assert.equal(host.alerts.length, 2);
  assert.match(host.alerts[1], /\(3 run\(s\) since 2026-12-11T02:00:00.000Z\)/);
  // Fixed: the claims did not change since the rebuild, but the chunk is still not live, so it goes up now.
  host.failPut = null;
  assert.equal(await runSync(work, CONFIG, host.io, opts), 0);
  assert.equal(host.puts.filter((p) => p.key.startsWith('c/')).length, 1);
  assert.deepEqual(readChunk(join(work, 'publish', chunkPath('1_0', host.live().chunks['1_0']))).header.excluded, ['p-2']);
  assert.match(host.alerts[2], /works again after 3 failed run\(s\)/);
  const status = JSON.parse(readFileSync(join(work, 'sync-status.json'), 'utf8'));
  assert.equal(status.failures, 0);
  assert.equal(status.last_upload.chunks, 1);
});

test('the manifest waits until the CDN serves the new chunks as uploaded', async () => {
  const work = workDir(), host = fakeHost();
  host.upload(work);
  const before = host.bucket.get('manifest.json');
  host.claims = ['p-3'];
  await syncOnce(work, CONFIG, host.io, { ...quiet, dryRun: true });
  const key = chunkPath('2_0', JSON.parse(readFileSync(join(work, 'publish/manifest.json'), 'utf8')).chunks['2_0']);
  host.corrupt = key;
  await assert.rejects(syncOnce(work, CONFIG, host.io, quiet), /the CDN does not serve what was uploaded/);
  assert.ok(host.bucket.get('manifest.json').equals(before));
  // A damaged local file never goes up.
  host.corrupt = null;
  writeFileSync(join(work, 'publish', key), Buffer.from([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0]));
  host.puts.length = 0;
  await assert.rejects(syncOnce(work, CONFIG, host.io, quiet), /content does not match its name/);
  assert.equal(host.puts.length, 0);
});

test('refuses a live manifest from another build, an empty prefix without --full, odd claims and mass releases', async () => {
  const work = workDir(), host = fakeHost();
  await assert.rejects(syncOnce(work, CONFIG, host.io, quiet), /no manifest at .*--full/);
  host.bucket.set('manifest.json', Buffer.from(JSON.stringify({ chunks: { '0_0': 'ffffffffffffffff' } })));
  await assert.rejects(syncOnce(work, CONFIG, host.io, quiet), /not this work dir's/);
  assert.ok(!existsSync(join(work, 'published.json')));

  // --full: everything goes up to the empty prefix, the manifest last.
  const fresh = fakeHost();
  const res = await syncOnce(work, CONFIG, fresh.io, { ...quiet, full: true });
  assert.equal(res.uploaded, 3);
  assert.deepEqual(fresh.puts.map((p) => p.key.slice(0, 4)), ['c/0_', 'c/1_', 'c/2_', 'mani']);

  for (const [text, msg] of [['nope', /not JSON/], ['{"a":1}', /not an array/], ['["p-1","p-1"]', /duplicate/], ['["../x"]', /not a parcel id/]]) {
    fresh.claimsText = text;
    await assert.rejects(syncOnce(work, CONFIG, fresh.io, quiet), msg);
  }
  fresh.claimsText = null;
  fresh.claims = ['p-1', 'p-2', 'p-3'];
  await syncOnce(work, CONFIG, fresh.io, quiet);
  fresh.claims = [];
  await assert.rejects(syncOnce(work, { ...CONFIG, max_unclaim: 2 }, fresh.io, quiet), /3 parcels would be unclaimed at once/);
  assert.equal((await syncOnce(work, { ...CONFIG, max_unclaim: 2 }, fresh.io, { ...quiet, allowUnclaim: true })).changed, 3);
  assert.deepEqual(parseClaims('["p-0132028"]'), new Set(['p-0132028']));
});

test('an unusable work dir fails the run with an alert instead of a crash', async () => {
  const host = fakeHost(), lines = [];
  assert.equal(await runSync(join(root, 'missing', 'work'), CONFIG, host.io, { log: (l) => lines.push(l) }), 1);
  assert.match(lines[0].error, /^sync\.lock: ENOENT/);
  assert.match(host.alerts[0], /city3d sync cannot lock/);
});

test('one run at a time: a live holder\'s lock skips the tick, a dead one\'s is taken over', async () => {
  const work = workDir(), host = fakeHost();
  host.upload(work);
  const lines = [];
  mkdirSync(join(work, 'sync.lock'));
  writeFileSync(join(work, 'sync.lock/pid'), String(process.pid));
  assert.equal(await runSync(work, CONFIG, host.io, { log: (l) => lines.push(l) }), 0);
  assert.deepEqual(lines, [{ skipped: 'another run holds sync.lock' }]);
  writeFileSync(join(work, 'sync.lock/pid'), '2147483646');
  assert.equal(await runSync(work, CONFIG, host.io, { log: (l) => lines.push(l) }), 0);
  assert.equal(lines.at(-1).ok, true);
  assert.ok(!existsSync(join(work, 'sync.lock')));
});

test('the host side: ossutil with the profile before it and no content encoding, the claims and alert commands', async () => {
  const bin = join(root, 'bin'), calls = join(root, 'calls.txt');
  mkdirSync(bin, { recursive: true });
  writeFileSync(join(bin, 'aliyun'), `#!/bin/sh\nprintf '%s\\n' "$*" >> '${calls}'\n`);
  chmodSync(join(bin, 'aliyun'), 0o755);
  const path0 = process.env.PATH;
  process.env.PATH = `${bin}:${path0}`;
  try {
    const config = { ...CONFIG, upload: { bucket: 'liusen-gensen-cdn-us-775292', prefix: 'sensen/dynamicfarm/city3d/sf-r8/', profile: 'farm-oss2', region: 'us-west-1' } };
    await hostIo(config).put('/w/publish/c/0_0.abc.bin', 'c/0_0.abc.bin', { contentType: 'application/octet-stream', cacheControl: 'public, max-age=31536000, immutable' });
    assert.equal(readFileSync(calls, 'utf8'), '--profile farm-oss2 ossutil cp /w/publish/c/0_0.abc.bin oss://liusen-gensen-cdn-us-775292/sensen/dynamicfarm/city3d/sf-r8/c/0_0.abc.bin -f '
      + '--content-type application/octet-stream --cache-control public, max-age=31536000, immutable --region us-west-1\n');
    // SEN-C-727: the CLI config file holding the profile goes between ossutil and the verb, the rest is unchanged.
    rmSync(calls);
    await hostIo({ ...config, upload: { ...config.upload, config_path: '/srv/publish/aliyun-config.json' } })
      .put('/w/publish/c/0_0.abc.bin', 'c/0_0.abc.bin', { contentType: 'application/octet-stream', cacheControl: 'public, max-age=31536000, immutable' });
    assert.equal(readFileSync(calls, 'utf8'), '--profile farm-oss2 ossutil --config-path /srv/publish/aliyun-config.json cp /w/publish/c/0_0.abc.bin '
      + 'oss://liusen-gensen-cdn-us-775292/sensen/dynamicfarm/city3d/sf-r8/c/0_0.abc.bin -f '
      + '--content-type application/octet-stream --cache-control public, max-age=31536000, immutable --region us-west-1\n');
  } finally { process.env.PATH = path0; }
  const io = hostIo({ ...CONFIG, claims_command: ['sh', '-c', 'echo \'["p-1"]\'; echo 1 block >&2'], alert_command: ['sh', '-c', `cat > '${join(root, 'alert.txt')}'`] });
  assert.equal(await io.claims(), '["p-1"]\n');
  await io.alert('city3d sync failed');
  assert.equal(readFileSync(join(root, 'alert.txt'), 'utf8'), 'city3d sync failed');
  await assert.rejects(runCommand(['sh', '-c', 'echo denied >&2; exit 3']), /sh exited 3: denied/);
  // V-2635: commands that exit without reading their input. A megabyte overflows the pipe on every platform, so the
  // write fails with EPIPE; it must not escape as an uncaught exception, the exit code decides.
  const big = 'x'.repeat(1 << 20);
  assert.equal(await runCommand(['true'], { input: big }), '');
  await assert.rejects(runCommand(['sh', '-c', 'exit 3'], { input: big }), /sh exited 3/);
  assert.equal(await runCommand(['sh', '-c', 'echo hi']), 'hi\n');
});

test('the config names a profile, never a key, and is checked', () => {
  const file = join(root, 'sync.json');
  const example = JSON.parse(readFileSync(new URL('../sync.example.json', import.meta.url), 'utf8'));
  writeFileSync(file, JSON.stringify(example));
  assert.equal(readConfig(file).max_unclaim, DEFAULTS.max_unclaim);
  writeFileSync(file, JSON.stringify({ ...example, upload: { ...example.upload, config_path: '/srv/publish/aliyun-config.json' } }));
  assert.equal(readConfig(file).upload.config_path, '/srv/publish/aliyun-config.json');
  assert.ok(!/key|secret|token|password/i.test(JSON.stringify(Object.keys(example.upload))), 'no credentials in the config');
  for (const bad of [{ public_url: 'http://x/' }, { claims_command: [] }, { alert_command: 'x' }, { upload: { bucket: 'b', prefix: 'no-slash' } }, { verify_max: -1 },
    { upload: { ...example.upload, config_path: '~/aliyun.json' } }, { upload: { ...example.upload, config_path: ['/x'] } }]) {
    writeFileSync(file, JSON.stringify({ ...example, ...bad }));
    assert.throws(() => readConfig(file), /config:/);
  }
});
