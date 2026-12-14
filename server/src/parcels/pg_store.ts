/**
 * 地块认领的 PostgreSQL 实现（表结构见 db/schema.sql 的 parcel_claims）。
 * 抢同一块地：主键 (community_id, layer, parcel_id) 让并发 INSERT 只有一条成功；
 * 一人一块：player_id 上 kind='free' 的部分唯一索引。两者都用 ON CONFLICT DO NOTHING 接住，
 * 再读一次判断是哪条规则挡住的。
 * SEN-C-752：farm_state 按块存（plots.ts）：读出时按这一行的地块拼成扁平农场（farmFor），写回时拆回按块存（saveFor，
 * 用锁住那一行原来的 farm_state 保留别的地块）；没写过的旧格式读出来照旧。
 * SEN-C-779：买来的第二、三块地各有一行 kind = 'plot'，存档在第一块地那一行（store.ts 开头）。读买来的地时连上第一块地那一行
 * （HOME_JOIN），写哪块地都先 FOR UPDATE 锁第一块地那一行，买来的地那一行只在这把锁里插入、删除、改数据集。
 */
import type pg from 'pg';
import { emptyFarm, type FarmOutcome, type ParcelFarmState } from './farm.js';
import { addPlot, dropPlot, farmFor, isPlotSave, MAX_PLOTS, plotIds, PlotMissing, saveFor } from './plots.js';
import { plotStub, sameParcel, type AbandonPlotOutcome, type BuyPlotOutcome, type ClaimOutcome, type EnterChange, type EnterOutcome, type FarmUpdateOutcome,
  type OwnedParcel, type OwnerQuery, type ParcelClaim, type ParcelStore, type PlotBuy, type PlotSettle, type ReclaimedParcel, type RepickMove, type RepickOutcome } from './store.js';

/** 第一块地那一行的存档、版本和编号（读买来的地要它）。 */
interface HomeRow { farm_state: unknown; farm_version: number; parcel_id: string }

/**
 * 一行给调用方的样子。买来的地（kind = 'plot'）按 home（第一块地那一行）的存档拼、用它的版本号；没有 home 或存档里没有这块地时
 * 为 null（strict 为 false 时 farm 给空农场，收回的返回值用）。
 */
function rowToParcel(r: Record<string, unknown>, home?: HomeRow | null, strict = true): OwnedParcel | null {
  const base = {
    community_id: r.community_id as string,
    layer: r.layer as number,
    parcel_id: r.parcel_id as string,
    dataset_version: r.dataset_version as string,
    center: { lat: r.center_lat as number, lng: r.center_lng as number },
    player_id: r.player_id as string,
    claimed_at: Number(r.claimed_at),
    farm_version: r.farm_version as number,
    updated_at: Number(r.updated_at),
  };
  if (r.kind !== 'plot') return { ...base, farm: farmFor(r.farm_state, base.parcel_id) };
  try {
    // 第一块地的存档还是扁平的旧格式（没有 plots）时没有这块地。
    if (home && isPlotSave(home.farm_state))
      return { ...base, farm_version: home.farm_version, farm: farmFor(home.farm_state, base.parcel_id), home_parcel_id: home.parcel_id };
  } catch (e) {
    if (!(e instanceof PlotMissing)) throw e;
  }
  return strict ? null : { ...base, farm: emptyFarm() };
}

/** 第一块地那一行（它自己就是）。 */
const homeOf = (r: Record<string, unknown>): HomeRow => ({ farm_state: r.farm_state, farm_version: r.farm_version as number, parcel_id: r.parcel_id as string });
/** 查询里带上第一块地那一行（h_ 前缀）的列。 */
const HOME_COLUMNS = 'h.farm_state AS h_farm_state, h.farm_version AS h_farm_version, h.parcel_id AS h_parcel_id';
const HOME_JOIN = "LEFT JOIN parcel_claims h ON h.player_id = c.player_id AND h.kind = 'free'";
const joinedHome = (r: Record<string, unknown>): HomeRow | null =>
  r.h_parcel_id ? { farm_state: r.h_farm_state, farm_version: r.h_farm_version as number, parcel_id: r.h_parcel_id as string } : null;

export class PgParcelStore implements ParcelStore {
  constructor(private pool: pg.Pool) {}

  async mine(playerId: string, parcelId?: string) {
    if (parcelId === undefined) {
      const r = await this.pool.query("SELECT * FROM parcel_claims WHERE player_id = $1 AND kind = 'free'", [playerId]);
      return r.rows[0] ? rowToParcel(r.rows[0]) : null;
    }
    const r = await this.pool.query(`SELECT c.*, ${HOME_COLUMNS} FROM parcel_claims c ${HOME_JOIN} WHERE c.player_id = $1 AND c.parcel_id = $2`,
      [playerId, parcelId]);
    return r.rows[0] ? rowToParcel(r.rows[0], joinedHome(r.rows[0])) : null;
  }

  async plots(playerId: string) {
    const r = await this.pool.query('SELECT * FROM parcel_claims WHERE player_id = $1 ORDER BY claimed_at, parcel_id', [playerId]);
    const homeRow = r.rows.find(row => row.kind === 'free');
    if (!homeRow) return [];
    const home = homeOf(homeRow), order = plotIds(home.farm_state, home.parcel_id);
    const bought = r.rows.filter(row => row.kind === 'plot')
      .sort((a, b) => order.indexOf(a.parcel_id) - order.indexOf(b.parcel_id));
    return [homeRow, ...bought].map(row => rowToParcel(row, home)).filter((p): p is OwnedParcel => p !== null);
  }

  async claim(playerId: string, claim: ParcelClaim, farm: ParcelFarmState, now: number): Promise<ClaimOutcome> {
    // 两次读之间别人可能刚放弃（仅测试配置）；重试几次，仍判不出就按已被占处理。
    for (let attempt = 0; attempt < 3; attempt++) {
      const inserted = await this.pool.query(
        `INSERT INTO parcel_claims (community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng,
           claimed_at, farm_version, farm_state, updated_at)
         VALUES ($1, $2, $3, $4, 'free', $5, $6, $7, $8, 0, $9, $8)
         ON CONFLICT DO NOTHING RETURNING *`,
        [claim.community_id, claim.layer, claim.parcel_id, playerId, claim.dataset_version, claim.center.lat, claim.center.lng, now,
          JSON.stringify(saveFor(null, claim.parcel_id, farm))]);
      if (inserted.rows[0]) return { kind: 'claimed', parcel: rowToParcel(inserted.rows[0])! };
      const own = await this.mine(playerId);
      if (own) return { kind: sameParcel(own, claim) ? 'already_mine' : 'player_has_parcel', parcel: own };
      const taken = await this.pool.query('SELECT 1 FROM parcel_claims WHERE community_id = $1 AND layer = $2 AND parcel_id = $3',
        [claim.community_id, claim.layer, claim.parcel_id]);
      if (taken.rowCount) return { kind: 'parcel_taken' };
    }
    return { kind: 'parcel_taken' };
  }

  async byParcel(communityId: string, layer: number, parcelId: string) {
    const r = await this.pool.query(
      `SELECT c.*, ${HOME_COLUMNS} FROM parcel_claims c ${HOME_JOIN} WHERE c.community_id = $1 AND c.layer = $2 AND c.parcel_id = $3`,
      [communityId, layer, parcelId]);
    return r.rows[0] ? rowToParcel(r.rows[0], joinedHome(r.rows[0])) : null;
  }

  /**
   * 按区域查询时另取算地图微缩模型要的几项（C-312）：数据集、已开垦格数、buildings 和旧存档的 house，
   * 不把整份存档（背包、委托板、厨房……）读出来。按编号查询不取。
   * SEN-C-752：开垦格数和 buildings 取这一行地块的那一项（plots 里编号对上的；第一块地对不上按第一项）；
   * 旧格式（没有 plots）照旧从顶层取。建筑多带的 parcel 不影响微缩模型。
   * SEN-C-779：买来的地从它的第一块地那一行的存档里取它那一项。
   */
  async owners(communityId: string, layer: number, query: OwnerQuery) {
    const from = `FROM parcel_claims c
      JOIN players p ON p.id = c.player_id LEFT JOIN users u ON u.id = p.user_id
      WHERE c.community_id = $1 AND c.layer = $2`;
    const r = 'ids' in query
      ? await this.pool.query(`SELECT c.parcel_id, c.player_id, u.display_name ${from} AND c.parcel_id = ANY($3::text[]) ORDER BY c.parcel_id`,
        [communityId, layer, query.ids])
      : await this.pool.query(
        `SELECT parcel_id, player_id, display_name, dataset_version,
           CASE WHEN jsonb_typeof(land->'tilled') = 'array' THEN jsonb_array_length(land->'tilled') ELSE 0 END AS tilled,
           land->'buildings' AS buildings, house
         FROM (SELECT parcel_id, player_id, display_name, dataset_version, CASE WHEN kind = 'free' THEN state->'house' END AS house,
             CASE WHEN jsonb_typeof(state->'plots') = 'array'
               THEN COALESCE((SELECT x FROM jsonb_array_elements(state->'plots') x WHERE x->>'parcel_id' = parcel_id LIMIT 1),
                 CASE WHEN kind = 'free' THEN state->'plots'->0 END)
               WHEN kind = 'free' THEN state END AS land
           FROM (SELECT c.parcel_id, c.player_id, c.kind, u.display_name, c.dataset_version,
               CASE WHEN c.kind = 'free' THEN c.farm_state
                 ELSE (SELECT h.farm_state FROM parcel_claims h WHERE h.player_id = c.player_id AND h.kind = 'free') END AS state
             ${from} AND c.center_lng BETWEEN $3 AND $5 AND c.center_lat BETWEEN $4 AND $6 ORDER BY c.parcel_id LIMIT $7) picked) owned
         ORDER BY parcel_id`,
        [communityId, layer, ...query.bbox, query.limit]);
    return r.rows.map(row => ({
      parcel_id: row.parcel_id as string, player_id: row.player_id as string, nickname: (row.display_name ?? null) as string | null,
      ...('bbox' in query ? { mini: { dataset_version: row.dataset_version as string, tilled: Number(row.tilled), buildings: row.buildings ?? undefined,
        house: row.house ?? null } } : {}),
    }));
  }

  async claimedIds(communityId: string, layer: number) {
    const r = await this.pool.query('SELECT parcel_id FROM parcel_claims WHERE community_id = $1 AND layer = $2 ORDER BY parcel_id COLLATE "C"',
      [communityId, layer]);
    return r.rows.map(row => row.parcel_id as string);
  }

  /**
   * 在一个事务里锁住玩家第一块地那一行，再找到要读写的那块地（不带 parcelId 或就是第一块为它自己）：run 返回结果前可以写库；
   * 抛错或 run 返回 rollback 时回滚。没有第一块地、这块地不是玩家的，run 拿到 target 为 null。
   */
  private async locked<T>(playerId: string, parcelId: string | undefined,
    run: (c: pg.PoolClient, home: Record<string, unknown> | null, target: Record<string, unknown> | null) => Promise<{ commit: boolean; value: T }>): Promise<T> {
    const client = await this.pool.connect();
    try {
      await client.query('BEGIN');
      const h = await client.query("SELECT * FROM parcel_claims WHERE player_id = $1 AND kind = 'free' FOR UPDATE", [playerId]);
      const home = h.rows[0] ?? null;
      let target = home;
      if (home && parcelId !== undefined && parcelId !== home.parcel_id) {
        const t = await client.query("SELECT * FROM parcel_claims WHERE player_id = $1 AND kind = 'plot' AND parcel_id = $2", [playerId, parcelId]);
        target = t.rows[0] ?? null;
      }
      const out = await run(client, home, target);
      await client.query(out.commit ? 'COMMIT' : 'ROLLBACK');
      return out.value;
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      throw error;
    } finally {
      client.release();
    }
  }

  /** 写回第一块地那一行的存档、版本加一；返回写后的那一行。 */
  private async writeHome(c: pg.PoolClient, home: Record<string, unknown>, save: unknown, now: number): Promise<Record<string, unknown>> {
    const u = await c.query(
      `UPDATE parcel_claims SET farm_state = $4, farm_version = farm_version + 1, updated_at = $5
       WHERE community_id = $1 AND layer = $2 AND parcel_id = $3 RETURNING *`,
      [home.community_id, home.layer, home.parcel_id, JSON.stringify(save), now]);
    return u.rows[0];
  }

  async updateFarm(playerId: string, baseVersion: number, apply: (farm: ParcelFarmState, parcel: OwnedParcel) => FarmOutcome, now: number,
    parcelId?: string): Promise<FarmUpdateOutcome> {
    return this.locked<FarmUpdateOutcome>(playerId, parcelId, async (c, home, target) => {
      const row = home && target ? rowToParcel(target, homeOf(home)) : null;
      if (!home || !target || !row) return { commit: false, value: { kind: 'no_parcel' } };
      if (row.farm_version !== baseVersion) return { commit: false, value: { kind: 'version_conflict', parcel: row } };
      const out = apply(structuredClone(row.farm), structuredClone(row));
      if (!out.ok) return { commit: false, value: { kind: 'rejected', index: out.index, code: out.code, detail: out.detail, parcel: row } };
      const written = await this.writeHome(c, home, saveFor(home.farm_state, row.parcel_id, out.state), now);
      if (target !== home) await c.query("UPDATE parcel_claims SET updated_at = $3 WHERE player_id = $1 AND parcel_id = $2 AND kind = 'plot'",
        [playerId, row.parcel_id, now]);
      return { commit: true, value: { kind: 'applied', parcel: rowToParcel(target === home ? written : { ...target, updated_at: now }, homeOf(written))! } };
    });
  }

  async enter(playerId: string, change: (parcel: OwnedParcel) => EnterChange | null, now: number, parcelId?: string): Promise<EnterOutcome> {
    return this.locked<EnterOutcome>(playerId, parcelId, async (c, home, target) => {
      const row = home && target ? rowToParcel(target, homeOf(home)) : null;
      if (!home || !target || !row) return { commit: false, value: { kind: 'no_parcel' } };
      const next = change(structuredClone(row));
      if (!next) return { commit: false, value: { kind: 'entered', granted: false, parcel: row } };
      const save = JSON.stringify(saveFor(home.farm_state, row.parcel_id, next.farm));
      // 数据集写在这块地自己的那一行；存档和版本在第一块地那一行。
      const t = await c.query(
        `UPDATE parcel_claims SET dataset_version = $4, updated_at = $5 ${target === home ? ', farm_state = $6, farm_version = farm_version + 1' : ''}
         WHERE community_id = $1 AND layer = $2 AND parcel_id = $3 RETURNING *`,
        [target.community_id, target.layer, target.parcel_id, next.dataset_version, now, ...(target === home ? [save] : [])]);
      const written = target === home ? t.rows[0] : await this.writeHome(c, home, JSON.parse(save), now);
      return { commit: true, value: { kind: 'entered', granted: next.granted, parcel: rowToParcel(t.rows[0], homeOf(written))! } };
    });
  }

  async abandon(playerId: string) {
    const r = await this.pool.query('DELETE FROM parcel_claims WHERE player_id = $1 RETURNING *', [playerId]);
    const home = r.rows.find(row => row.kind === 'free');
    return home ? rowToParcel(home) : null;
  }

  async buyPlot(playerId: string, claim: ParcelClaim, buy: PlotBuy, now: number): Promise<BuyPlotOutcome> {
    return this.locked<BuyPlotOutcome>(playerId, undefined, async (c, home) => {
      if (!home) return { commit: false, value: { kind: 'no_parcel' } };
      const homeRow = homeOf(home), homeView = rowToParcel(home)!;
      const mine = await c.query(
        'SELECT * FROM parcel_claims WHERE community_id = $1 AND layer = $2 AND parcel_id = $3 AND player_id = $4',
        [claim.community_id, claim.layer, claim.parcel_id, playerId]);
      if (mine.rows[0]) return { commit: false, value: { kind: 'already_mine', parcel: rowToParcel(mine.rows[0], homeRow) ?? homeView } };
      // 归属行和存档 plots 都数，取大的（任一边多出来都不让超过 MAX_PLOTS）。
      const rows = await c.query('SELECT count(*)::int AS n FROM parcel_claims WHERE player_id = $1', [playerId]);
      const held = Math.max(rows.rows[0].n as number, plotIds(home.farm_state, homeRow.parcel_id).length);
      if (held >= MAX_PLOTS) return { commit: false, value: { kind: 'rejected', code: 'PLOT_LIMIT', detail: { max: MAX_PLOTS }, parcel: homeView } };
      const out = buy(structuredClone(homeView), held);
      if ('code' in out) return { commit: false, value: { kind: 'rejected', code: out.code, detail: out.detail, parcel: homeView } };
      const added = addPlot(saveFor(home.farm_state, homeRow.parcel_id, out.farm), homeRow.parcel_id, claim.parcel_id, out.land);
      if (!added.ok) return { commit: false, value: { kind: 'rejected', code: added.code, parcel: homeView } };
      const inserted = await c.query(
        `INSERT INTO parcel_claims (community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng,
           claimed_at, farm_version, farm_state, updated_at)
         VALUES ($1, $2, $3, $4, 'plot', $5, $6, $7, $8, 0, $9, $8)
         ON CONFLICT DO NOTHING RETURNING *`,
        [claim.community_id, claim.layer, claim.parcel_id, playerId, claim.dataset_version, claim.center.lat, claim.center.lng, now,
          JSON.stringify(plotStub(homeRow.parcel_id))]);
      if (!inserted.rows[0]) return { commit: false, value: { kind: 'parcel_taken' } };
      const written = await this.writeHome(c, home, added.save, now);
      return { commit: true, value: { kind: 'bought', parcel: rowToParcel(inserted.rows[0], homeOf(written))! } };
    });
  }

  async repick(playerId: string, claim: ParcelClaim, move: RepickMove, now: number): Promise<RepickOutcome> {
    return this.locked<RepickOutcome>(playerId, undefined, async (c, home) => {
      if (!home) return { commit: false, value: { kind: 'no_parcel' } };
      const homeView = rowToParcel(home)!;
      if (sameParcel(homeView, claim)) return { commit: false, value: { kind: 'already_mine', parcel: homeView } };
      // 买来的地那几行只在第一块地那一行的锁里插入，锁住了就数得准。
      const bought = await c.query("SELECT 1 FROM parcel_claims WHERE player_id = $1 AND kind = 'plot' LIMIT 1", [playerId]);
      if (bought.rowCount) return { commit: false, value: { kind: 'unavailable', parcel: homeView } };
      const farm = move(structuredClone(homeView));
      if (!farm) return { commit: false, value: { kind: 'unavailable', parcel: homeView } };
      await c.query('DELETE FROM parcel_claims WHERE community_id = $1 AND layer = $2 AND parcel_id = $3',
        [home.community_id, home.layer, home.parcel_id]);
      // 新地块已有人（含别人同时认领）：插不进去，整笔回滚，原来那一行还在。
      const inserted = await c.query(
        `INSERT INTO parcel_claims (community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng,
           claimed_at, farm_version, farm_state, updated_at)
         VALUES ($1, $2, $3, $4, 'free', $5, $6, $7, $8, $9, $10, $8)
         ON CONFLICT DO NOTHING RETURNING *`,
        [claim.community_id, claim.layer, claim.parcel_id, playerId, claim.dataset_version, claim.center.lat, claim.center.lng, now,
          (home.farm_version as number) + 1, JSON.stringify(saveFor(null, claim.parcel_id, farm))]);
      if (!inserted.rows[0]) return { commit: false, value: { kind: 'parcel_taken' } };
      return { commit: true, value: { kind: 'moved', parcel: rowToParcel(inserted.rows[0])!, gone: homeView } };
    });
  }

  async abandonPlot(playerId: string, parcelId: string, settle: PlotSettle, now: number): Promise<AbandonPlotOutcome> {
    return this.locked<AbandonPlotOutcome>(playerId, parcelId, async (c, home, target) => {
      if (!home) return { commit: false, value: { kind: 'no_parcel' } };
      if (parcelId === home.parcel_id) return { commit: false, value: { kind: 'home_plot' } };
      if (!target) return { commit: false, value: { kind: 'no_parcel' } };
      const homeRow = homeOf(home);
      const gone = rowToParcel(target, homeRow, false)!;
      // 存档里没有这块地（不该有）时只删归属行，存档不动。
      const dropped = gone.home_parcel_id ? dropPlot(home.farm_state, homeRow.parcel_id, parcelId, settle(structuredClone(gone))) : null;
      await c.query("DELETE FROM parcel_claims WHERE player_id = $1 AND kind = 'plot' AND parcel_id = $2", [playerId, parcelId]);
      const written = await this.writeHome(c, home, dropped?.ok ? dropped.save : home.farm_state, now);
      return { commit: true, value: { kind: 'abandoned', parcel: rowToParcel(written)!, gone } };
    });
  }

  /**
   * 一条语句完成挑选、删除和存档：挑选时锁住第一块地那一行（SKIP LOCKED，正在写的跳过），删除和写入 parcel_reclaims 同在这一条语句里，
   * 要么都成，要么都不成。最后活动时间 = GREATEST(players.last_seen_at, 该玩家 token 的最大 last_used_at)；
   * 两者都早于 cutoff 才算闲置，tokens 有 (player_id, last_used_at) 索引。删掉的 token 的使用时间已记在 last_seen_at 上（deleteTokensSql）。
   * SEN-C-779：按人挑（第一块地那一行），这个人买来的地一起删、一起存档；买来的地那几行只在第一块地那一行的锁里改，锁住第一块地就够了。
   */
  async reclaimIdle(cutoff: number, now: number, limit: number): Promise<ReclaimedParcel[]> {
    const r = await this.pool.query(
      `WITH idle AS (
         SELECT c.player_id,
                GREATEST(p.last_seen_at, COALESCE((SELECT max(t.last_used_at) FROM tokens t WHERE t.player_id = p.id), 0)) AS last_active_at
           FROM parcel_claims c JOIN players p ON p.id = c.player_id
          WHERE c.kind = 'free' AND p.user_id IS NULL AND p.last_seen_at < $1
            AND NOT EXISTS (SELECT 1 FROM tokens t WHERE t.player_id = p.id AND t.last_used_at >= $1)
          ORDER BY c.updated_at, c.parcel_id
          LIMIT $3
          FOR UPDATE OF c SKIP LOCKED
       ), gone AS (
         DELETE FROM parcel_claims c USING idle i
          WHERE c.player_id = i.player_id
         RETURNING c.*, i.last_active_at
       )
       INSERT INTO parcel_reclaims (community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng,
         claimed_at, farm_version, farm_state, updated_at, last_active_at, reclaimed_at)
       SELECT community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng,
         claimed_at, farm_version, farm_state, updated_at, last_active_at, $2 FROM gone
       RETURNING *`,
      [cutoff, now, limit]);
    const homes = new Map(r.rows.filter(row => row.kind === 'free').map(row => [row.player_id as string, homeOf(row)]));
    return r.rows.map(row => ({ ...rowToParcel(row, homes.get(row.player_id), false)!, last_active_at: Number(row.last_active_at),
      reclaimed_at: Number(row.reclaimed_at) }));
  }
}
