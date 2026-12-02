/**
 * 导出动态农场房间里的举报（C-330）。只连 DATABASE_URL，只读，不跑迁移、不读 .env。
 * 用法见 src/ops/parcel_reports.ts 的 PARCEL_REPORTS_USAGE 和 server/deploy/dynamicfarm/README.md。
 */
import pg from 'pg';
import { runParcelReportsCli } from '../src/ops/parcel_reports.js';
import { PgSafetyStore } from '../src/parcels/safety.js';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) {
  console.error('需要 DATABASE_URL');
  process.exit(2);
}
const pool = new pg.Pool({ connectionString, max: 1, connectionTimeoutMillis: 5000 });
try {
  process.exitCode = await runParcelReportsCli(process.argv.slice(2), {
    store: new PgSafetyStore(pool), now: () => Date.now(),
    stdout: text => { process.stdout.write(text); }, stderr: text => { process.stderr.write(text); },
  });
} finally {
  await pool.end();
}
