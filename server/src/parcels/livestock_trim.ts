/**
 * 老存档的动物只留一只（SEN-C-600，所有者 SEN-C-592#3 原话：“老玩家的动物移除进保留一只(当前是内部测试可以修改玩家存档)”）。
 *
 * 新建的鸡棚、牛棚、羊圈从 SEN-C-600 起只带 1 只，多的要在 Scott 处买（farm.ts buy_animal）。之前盖的棚子里还是 3 只鸡、
 * 2 头牛、4 只羊：部署新版时 app 启动、listen 之前跑一次 trimLivestockOnce，把每块地每栋养殖建筑（存档 buildings 里带
 * animals 的）删到只剩第一只：
 * - 删掉的那几只喂过、还没下的产物（drops 里这栋、这只、ready_at 晚于迁移时刻的）一起删，不退饲料；
 * - 地上已经下了的（ready_at 不晚于迁移时刻）不论是哪只下的都留着，照样能捡；第一只正在产的照常产；
 * - 喂养、产出、掉落规则不变，掉落物编号不回退。
 *
 * 只跑一次：执行记录写在 data_migrations（编号 LIVESTOCK_TRIM_ID），和改存档在同一个事务里提交；表里已有这一条就什么都不做，
 * 所以重启、回滚后再部署都不会再删玩家之后买的动物。改过的地块 farm_version + 1，客户端拿旧版本号发命令会被拒、重新读档。
 * 只改 parcel_claims（玩家正在用的地块）；parcel_reclaims 是收回地块的存档，服务端不读，不改。
 * 执行前的备份和回滚见 server/deploy/dynamicfarm/README.md“老存档动物只留一只”。
 * SEN-C-752 起存档按块存（plots.ts），建筑在 plots 里、顶层没有 buildings，下面的查询不会选中；迁移在启动、写入任何存档之前跑，
 * 还没跑过的库里只有旧格式（顶层 buildings）的存档，按原样处理。
 */
import type pg from 'pg';
import type { DropState, ParcelFarmState } from './farm.js';

export const LIVESTOCK_TRIM_ID = 'sen-c-600-livestock-one';

export interface TrimCount { buildings: number; animals: number; drops: number }

/**
 * 一份存档里每栋养殖建筑只留第一只（见文件头）。就地修改 farm；什么都没删返回 null。
 * 只看存档本身（带 animals 的建筑），不看规则：规则里已经没有的建筑类型也照样删到一只。
 */
export function trimLivestock(farm: ParcelFarmState, now: number): TrimCount | null {
  if (!Array.isArray(farm.buildings)) return null;
  const count: TrimCount = { buildings: 0, animals: 0, drops: 0 };
  const gone = new Set<string>();
  for (const b of farm.buildings) {
    if (!b || !Array.isArray(b.animals) || b.animals.length <= 1) continue;
    count.buildings += 1;
    count.animals += b.animals.length - 1;
    b.animals = b.animals.slice(0, 1);
    gone.add(String(b.id));
  }
  if (!count.buildings) return null;
  if (Array.isArray(farm.drops)) {
    const kept = farm.drops.filter((d: DropState) => !(d && gone.has(String(d.building)) && Number(d.animal) >= 1 && Number(d.ready_at) > now));
    count.drops = farm.drops.length - kept.length;
    farm.drops = kept;
  }
  return count;
}

export interface TrimReport { applied: boolean; parcels: number; buildings: number; animals: number; drops: number }

/**
 * 部署时跑一次（index.ts 在 migrate 之后、listen 之前）：data_migrations 里没有 LIVESTOCK_TRIM_ID 才执行，
 * 锁住所有地块行，逐块删到一只，写回并记下执行记录，同一个事务里提交；中途出错整体回滚，下次启动再跑。
 * 已经执行过返回 applied: false。
 */
export async function trimLivestockOnce(pool: pg.Pool, now: number): Promise<TrimReport> {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    // 先占执行记录：两个进程同时启动时，后到的等前一个提交后看到已有这一条，什么都不做。
    const mark = await client.query(
      `INSERT INTO data_migrations (id, applied_at, detail) VALUES ($1, $2, '{}'::jsonb) ON CONFLICT (id) DO NOTHING RETURNING id`,
      [LIVESTOCK_TRIM_ID, now]);
    if (!mark.rowCount) {
      await client.query('ROLLBACK');
      return { applied: false, parcels: 0, buildings: 0, animals: 0, drops: 0 };
    }
    const report: TrimReport = { applied: true, parcels: 0, buildings: 0, animals: 0, drops: 0 };
    const rows = await client.query(
      `SELECT community_id, layer, parcel_id, farm_state FROM parcel_claims
        WHERE jsonb_typeof(farm_state->'buildings') = 'array' ORDER BY community_id, layer, parcel_id FOR UPDATE`);
    for (const row of rows.rows) {
      const farm = row.farm_state as ParcelFarmState;
      const trimmed = trimLivestock(farm, now);
      if (!trimmed) continue;
      await client.query(
        `UPDATE parcel_claims SET farm_state = $4, farm_version = farm_version + 1, updated_at = $5
          WHERE community_id = $1 AND layer = $2 AND parcel_id = $3`,
        [row.community_id, row.layer, row.parcel_id, JSON.stringify(farm), now]);
      report.parcels += 1;
      report.buildings += trimmed.buildings;
      report.animals += trimmed.animals;
      report.drops += trimmed.drops;
    }
    const { applied: _applied, ...detail } = report;
    await client.query('UPDATE data_migrations SET detail = $2 WHERE id = $1', [LIVESTOCK_TRIM_ID, JSON.stringify(detail)]);
    await client.query('COMMIT');
    return report;
  } catch (error) {
    await client.query('ROLLBACK').catch(() => undefined);
    throw error;
  } finally {
    client.release();
  }
}
