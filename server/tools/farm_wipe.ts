/**
 * 老存档清档（C-751，R49）：演练、备份、核对、清档、恢复、运行记录。只连 DATABASE_URL，不跑迁移、不读 .env。
 * 用法见 src/ops/farm_wipe.ts 的 FARM_WIPE_USAGE 和 server/deploy/dynamicfarm/README.md。
 */
import { readFileSync } from 'node:fs';
import pg from 'pg';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { runFarmWipeCli } from '../src/ops/farm_wipe.js';
import { loadParcelRules } from '../src/parcels/rules.js';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) {
  console.error('需要 DATABASE_URL');
  process.exit(2);
}
const pool = new pg.Pool({ connectionString, max: 1, connectionTimeoutMillis: 5000 });
try {
  process.exitCode = await runFarmWipeCli(process.argv.slice(2), {
    pool, cwd: process.cwd(), env: process.env, stdoutIsTTY: Boolean(process.stdout.isTTY),
    stdout: text => { process.stdout.write(text); }, stderr: text => { process.stderr.write(text); },
    readStdin: () => readFileSync(0, 'utf8'), now: () => Date.now(),
    prices: () => loadParcelRules(DEFAULT_CONTENT_DIR).wardrobe?.prices ?? {},
  });
} finally {
  await pool.end();
}
