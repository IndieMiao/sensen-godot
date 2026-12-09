/**
 * 禁语音（SEN-C-541）：禁语音、解除、列出。只连 DATABASE_URL，不跑迁移、不读 .env。
 * 用法见 src/ops/chat_mutes.ts 的 VOICE_BANS_USAGE 和 server/deploy/dynamicfarm/README.md。
 */
import pg from 'pg';
import { runChatMutesCli } from '../src/ops/chat_mutes.js';
import { PgChatMuteStore } from '../src/parcels/chat_safety.js';

const connectionString = process.env.DATABASE_URL;
if (!connectionString) {
  console.error('需要 DATABASE_URL');
  process.exit(2);
}
const pool = new pg.Pool({ connectionString, max: 1, connectionTimeoutMillis: 5000 });
try {
  process.exitCode = await runChatMutesCli(process.argv.slice(2), {
    store: new PgChatMuteStore(pool, 'parcel_voice_bans'), now: () => Date.now(),
    stdout: text => { process.stdout.write(text); }, stderr: text => { process.stderr.write(text); },
  }, 'voice');
} finally {
  await pool.end();
}
