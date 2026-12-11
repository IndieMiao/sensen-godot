/**
 * 已认领地块的编号，给全城 3D 楼的定时重生成用（SEN-C-725）。只连 DATABASE_URL，只读，不跑迁移、不读 .env。
 * 用法见 src/ops/city3d_claims.ts 的 CITY3D_CLAIMS_USAGE 和 docs/plans/C-725.md。
 */
import pg from 'pg';
import { DEFAULT_CONTENT_DIR } from '../src/domain/content.js';
import { runCity3dClaimsCli } from '../src/ops/city3d_claims.js';
import { PgParcelStore } from '../src/parcels/pg_store.js';
import { loadParcelRules } from '../src/parcels/rules.js';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) {
  console.error('需要 DATABASE_URL');
  process.exit(2);
}
const pool = new pg.Pool({ connectionString, max: 1, connectionTimeoutMillis: 5000 });
try {
  process.exitCode = await runCity3dClaimsCli(process.argv.slice(2), {
    store: new PgParcelStore(pool), communities: loadParcelRules(DEFAULT_CONTENT_DIR).communities.map(c => c.id),
    stdout: text => { process.stdout.write(text); }, stderr: text => { process.stderr.write(text); },
  });
} finally {
  await pool.end();
}
