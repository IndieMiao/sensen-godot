/** 迁移入口：容器启动时先跑它再 listen。schema.sql 全部是 IF NOT EXISTS，可重复执行。 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import pg from 'pg';

export const SCHEMA_FILE = path.join(path.dirname(new URL(import.meta.url).pathname), 'schema.sql');

export async function migrate(pool: pg.Pool): Promise<void> {
  await pool.query(readFileSync(SCHEMA_FILE, 'utf8'));
}

/** 测试用：清空所有表但保留结构。只允许在非生产 DSN 上调用。 */
export async function truncateAll(pool: pg.Pool): Promise<void> {
  // Fastify's post-response token lookup can still be completing during test
  // teardown. A deadlocked TRUNCATE rolls back completely and is safe to retry.
  for (let attempt = 0; ; attempt++) {
    try {
      await pool.query('TRUNCATE tokens, players, farms, farm_creations, commands, farm_snapshots, users, user_identities, email_codes, id_token_nonces, login_networks, account_deletions, user_avatars, parcel_claims, parcel_reclaims, parcel_farm_wipes, parcel_blocks, parcel_reports, parcel_visit_settings, parcel_friend_requests, parcel_friends, parcel_friend_declines, parcel_friend_quota, parcel_chat_mutes, parcel_chat_terms, parcel_dms, parcel_dm_reads, parcel_social_seen, parcel_voice_bans, parcel_age_answers, data_migrations CASCADE');
      return;
    } catch (error) {
      if ((error as { code?: string }).code !== '40P01' || attempt >= 2) throw error;
    }
  }
}
