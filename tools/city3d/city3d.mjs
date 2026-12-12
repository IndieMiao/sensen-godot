#!/usr/bin/env node
// SEN-C-716: scheme B city buildings, one command each (README.md):
//
//   node tools/city3d/city3d.mjs all <work dir> [--claimed <ids.json>] [--bbox W,S,E,N] [--refresh]
//       fetch the inputs (kept in <work>/raw; only what is missing), prepare them (<work>/prep; again with --refresh),
//       build every chunk and the manifest into <work>/publish, remember the claims in <work>/state.json
//   node tools/city3d/city3d.mjs update <work dir> --claimed <ids.json>
//       rebuild only the chunks of parcels whose claim changed since the last run; prints the files to upload
//   node tools/city3d/city3d.mjs sync <work dir> --config <sync.json> [--dry-run] [--full] [--allow-unclaim]
//       SEN-C-725, run by a timer: take the claims from the game server, rebuild the chunks whose claims changed,
//       upload them, then the manifest (sync.mjs; docs/plans/C-725.md). Exit 1 when the run failed (alerted).
//   node tools/city3d/city3d.mjs shared [<dir>]
//       write the shared tree and lamp models the app packages (default tools/android/overlay/city_models)
//
// <ids.json> is a JSON array of the claimed parcels' block ids. The dataset (its buildings.geojson and name) is the
// one modules/dynamic_farm/map/config.json points at.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildAll, CITY_BBOX, readClaimed, update } from './city.mjs';
import { fetchInputs } from './fetch.mjs';
import { sharedModels } from './model.mjs';
import { prepare } from './prepare.mjs';
import { hostIo, readConfig, runSync } from './sync.mjs';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const [cmd, dir, ...rest] = process.argv.slice(2);
const opt = (name) => { const i = rest.indexOf(name); return i >= 0 ? rest[i + 1] : undefined; };
const usage = 'usage: city3d.mjs all|update <work dir> [--claimed ids.json] [--bbox W,S,E,N] [--refresh] | sync <work dir> --config <sync.json> [--dry-run] [--full] [--allow-unclaim] | shared [dir]';

if (cmd === 'shared') {
  const out = resolve(dir ?? join(ROOT, 'tools/android/overlay/city_models'));
  mkdirSync(out, { recursive: true });
  for (const [name, glb] of sharedModels()) writeFileSync(join(out, name), glb);
  console.log(`shared models written to ${out}`);
} else if (cmd === 'sync' && dir && opt('--config')) {
  const config = readConfig(resolve(opt('--config')));
  process.exitCode = await runSync(resolve(dir), config, hostIo(config),
    { dryRun: rest.includes('--dry-run'), full: rest.includes('--full'), allowUnclaim: rest.includes('--allow-unclaim') });
} else if ((cmd === 'all' || cmd === 'update') && dir) {
  const work = resolve(dir);
  const [raw, prep, publish, state] = ['raw', 'prep', 'publish', 'state.json'].map((p) => join(work, p));
  const claimed = readClaimed(opt('--claimed'));
  const t0 = performance.now();
  if (cmd === 'all') {
    const config = JSON.parse(readFileSync(join(ROOT, 'modules/dynamic_farm/map/config.json'), 'utf8'));
    await fetchInputs(raw, { bbox: CITY_BBOX, buildingsUrl: new URL('buildings.geojson', config.base_url).href });
    if (rest.includes('--refresh') || !existsSync(join(prep, 'block.json'))) console.log(JSON.stringify(prepare(raw, prep, CITY_BBOX)));
    const bbox = opt('--bbox')?.split(',').map(Number) ?? null;
    if (bbox && (bbox.length !== 4 || bbox.some((v) => !Number.isFinite(v)))) throw new Error('--bbox takes W,S,E,N');
    const res = buildAll(prep, publish, { claimed, bbox, dataset: config.dataset_version, state, log: console.log });
    writeFileSync(join(work, 'build-report.json'), JSON.stringify(res.report, null, 1));
    console.log(JSON.stringify({ ...res.report, seconds: +((performance.now() - t0) / 1000).toFixed(1) }, null, 1));
  } else {
    const res = update(prep, publish, { claimed, state, log: console.log });
    console.log(JSON.stringify({ changed_parcels: res.changed, chunks: res.chunks, upload: [...res.written, 'manifest.json'],
      seconds: +((performance.now() - t0) / 1000).toFixed(1) }, null, 1));
  }
} else {
  console.error(usage);
  process.exit(2);
}
