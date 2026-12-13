/**
 * 动态农场地块的存储（C-31）。认领的两条规则由存储保证，不靠先查后写：
 * 同一社区同一层的一块地只有一行（谁先插入谁得），每个玩家只有一条免费认领。
 * PostgreSQL 实现靠主键与部分唯一索引，内存实现在单线程里按同样顺序判断。
 */
import type { FarmOutcome, ParcelFarmState } from './farm.js';
import type { MiniSource } from './map_mini.js';
import { farmFor, saveFor } from './plots.js';

/** 本版不分层，所有认领都在第 0 层；列先留着，分层时不改存档结构。 */
export const DEFAULT_LAYER = 0;

export interface GeoPoint { lat: number; lng: number }
export interface ParcelClaim {
  community_id: string;
  layer: number;
  parcel_id: string;
  dataset_version: string;
  /** 地块中心点，只用于按区域查询归属；归属判定只看 parcel_id。 */
  center: GeoPoint;
}
export interface OwnedParcel extends ParcelClaim {
  player_id: string;
  claimed_at: number;
  farm_version: number;
  /**
   * 这块地的扁平农场：人身上的东西加这块地上的东西（SEN-C-752，plots.ts farmFor）。库里按块存（farm_state 的 plots），
   * 存储层读出时拼、写回时拆（saveFor），调用方拿到、交回的都是这个样子。
   */
  farm: ParcelFarmState;
  updated_at: number;
}
export interface ParcelOwner {
  parcel_id: string; player_id: string; nickname: string | null;
  /** 只有按区域查询（bbox）才带：算地图微缩模型精简字段要的原料（C-312，map_mini.ts）；按编号查询不带。 */
  mini?: MiniSource;
}

export type ClaimOutcome =
  /** already_mine：同一玩家重复认领同一块（如网络重试），原样返回。 */
  | { kind: 'claimed' | 'already_mine'; parcel: OwnedParcel }
  | { kind: 'player_has_parcel'; parcel: OwnedParcel }
  | { kind: 'parcel_taken' };

export type FarmUpdateOutcome =
  | { kind: 'applied'; parcel: OwnedParcel }
  | { kind: 'rejected'; index: number; code: string; detail?: Record<string, unknown>; parcel: OwnedParcel }
  | { kind: 'version_conflict'; parcel: OwnedParcel }
  | { kind: 'no_parcel' };

/** 收回的地块（C-100）：原行加上认领者最后一次活动的时间和收回时间，原样（按块存的存档）存进 parcel_reclaims；返回值的 farm 照样是扁平的。 */
export interface ReclaimedParcel extends OwnedParcel { last_active_at: number; reclaimed_at: number }

/** 认领者的活动情况：是否游客（没有账号），最后一次登录或用 token 的时间。 */
export interface PlayerActivity { guest: boolean; last_active_at: number }

export type EnterOutcome = { kind: 'entered'; granted: boolean; parcel: OwnedParcel } | { kind: 'no_parcel' };
/** 进入时要写回的内容：新的农场状态、数据集（C-136 换数据集时变，否则原样）和这次是否发了赠品。 */
export interface EnterChange { farm: ParcelFarmState; dataset_version: string; granted: boolean }

/** bbox 与客户端 GeoJSON 一致：[west, south, east, north]。 */
export type OwnerQuery = { ids: string[] } | { bbox: [number, number, number, number]; limit: number };

export interface ParcelStore {
  /** 玩家的免费地块；没有返回 null。 */
  mine(playerId: string): Promise<OwnedParcel | null>;
  claim(playerId: string, claim: ParcelClaim, farm: ParcelFarmState, now: number): Promise<ClaimOutcome>;
  /** 这块地的认领（农场拜访的只读视图用，C-390）；无人认领为 null。只读，不加锁。 */
  byParcel(communityId: string, layer: number, parcelId: string): Promise<OwnedParcel | null>;
  /** 已被认领的地块及认领者昵称；没出现在结果里的就是无人认领。 */
  owners(communityId: string, layer: number, query: OwnerQuery): Promise<ParcelOwner[]>;
  /** 这个社区这一层所有已认领地块的编号（升序），不带认领者。只读，全城 3D 楼剔除已认领地块用（SEN-C-725）。 */
  claimedIds(communityId: string, layer: number): Promise<string[]>;
  /** 行锁内：版本门控 → apply → 写回并加一。apply 失败整批不写。apply 拿到的 parcel 是锁住的那一行（本人地块编号由此而来）。 */
  updateFarm(playerId: string, baseVersion: number, apply: (farm: ParcelFarmState, parcel: OwnedParcel) => FarmOutcome, now: number): Promise<FarmUpdateOutcome>;
  /**
   * 进入自家地块：行锁内调用 change（拿到的是锁住的那一行），返回内容就把农场和数据集写回并加版本，
   * 返回 null（赠品已发过、也不换数据集）就不写。
   */
  enter(playerId: string, change: (parcel: OwnedParcel) => EnterChange | null, now: number): Promise<EnterOutcome>;
  /** 放弃免费地块（仅测试配置开放），地块内状态一并删除。 */
  abandon(playerId: string): Promise<OwnedParcel | null>;
  /**
   * 闲置回收（C-100）：认领者是游客，且最后一次活动（登录或用 token，取较晚的）早于 cutoff 的地块，
   * 最多 limit 块。地块从 parcel_claims 删掉、整行存进 parcel_reclaims，之后谁都可以重新认领。
   * 有账号的玩家的地块不收。正被写入（行锁被占）的地块这一轮跳过。
   */
  reclaimIdle(cutoff: number, now: number, limit: number): Promise<ReclaimedParcel[]>;
  /**
   * 删号（C-342）：丢掉这个玩家的认领（连同地块内农场）和收回存档，地块回到无人认领、谁都能再认领。
   * 只有没有外键的存储要实现：PostgreSQL 的 parcel_claims / parcel_reclaims 在删号事务里随 players 级联删除。
   */
  forgetPlayer?(playerId: string): Promise<void>;
}

/** 存档里算微缩模型要的几项（C-312）：已开垦格数、buildings、旧存档的 house。与 PgParcelStore 的 SQL 取同样几项。 */
export const miniSourceOf = (dataset_version: string, farm: ParcelFarmState): MiniSource => ({
  dataset_version, tilled: Array.isArray(farm.tilled) ? farm.tilled.length : 0, buildings: farm.buildings, house: farm.house,
});

const keyOf = (c: Pick<ParcelClaim, 'community_id' | 'layer' | 'parcel_id'>) => `${c.community_id}\n${c.layer}\n${c.parcel_id}`;

export const sameParcel = (a: Pick<ParcelClaim, 'community_id' | 'layer' | 'parcel_id'>, b: Pick<ParcelClaim, 'community_id' | 'layer' | 'parcel_id'>) =>
  keyOf(a) === keyOf(b);

/** 库里的一行：farm 是原样存的存档（新的按块存，没写过的旧档仍是扁平的），和 PostgreSQL 的 farm_state 一样。 */
type StoredRow = Omit<OwnedParcel, 'farm'> & { farm: unknown };
/** 一行给调用方的样子：farm 拼成这块地的扁平农场（plots.ts farmFor）。 */
const ownedOf = (row: StoredRow): OwnedParcel => ({ ...structuredClone(row), farm: farmFor(row.farm, row.parcel_id) });

/** 内存实现：HTTP 测试与本地开发用。nickname 由外部提供（账号表在 MemoryStore 里）。存档和 PostgreSQL 一样按块存（SEN-C-752）。 */
export class MemoryParcelStore implements ParcelStore {
  private rows = new Map<string, StoredRow>();
  /** 测试读回用：收回存档（farm 是原样存的存档，和 parcel_reclaims 的 farm_state 一样）。 */
  readonly reclaimed: (Omit<ReclaimedParcel, 'farm'> & { farm: unknown })[] = [];
  constructor(private nickname: (playerId: string) => Promise<string | null> = async () => null,
    private activity: (playerId: string) => Promise<PlayerActivity | null> = async () => null) {}

  private byPlayer(playerId: string): StoredRow | undefined {
    return [...this.rows.values()].find(r => r.player_id === playerId);
  }

  /** 测试读回用：这块地在库里原样存的存档（PostgreSQL 的 farm_state）；没人认领为 undefined。 */
  saved(communityId: string, layer: number, parcelId: string): unknown {
    return structuredClone(this.rows.get(keyOf({ community_id: communityId, layer, parcel_id: parcelId }))?.farm);
  }

  /** 测试用：把这块地在库里的存档原样换成 farm（模拟旧格式的老存档，和直接改 PostgreSQL 的 farm_state 一样）。 */
  overwrite(communityId: string, layer: number, parcelId: string, farm: unknown, farmVersion?: number): void {
    const row = this.rows.get(keyOf({ community_id: communityId, layer, parcel_id: parcelId }));
    if (!row) throw new Error(`no claim for ${parcelId}`);
    row.farm = structuredClone(farm);
    if (farmVersion !== undefined) row.farm_version = farmVersion;
  }

  async mine(playerId: string) {
    const row = this.byPlayer(playerId);
    return row ? ownedOf(row) : null;
  }

  async claim(playerId: string, claim: ParcelClaim, farm: ParcelFarmState, now: number): Promise<ClaimOutcome> {
    const own = this.byPlayer(playerId);
    if (own) return { kind: sameParcel(own, claim) ? 'already_mine' : 'player_has_parcel', parcel: ownedOf(own) };
    if (this.rows.has(keyOf(claim))) return { kind: 'parcel_taken' };
    const row: StoredRow = { ...structuredClone(claim), player_id: playerId, claimed_at: now, farm_version: 0, farm: saveFor(null, claim.parcel_id, farm), updated_at: now };
    this.rows.set(keyOf(claim), row);
    return { kind: 'claimed', parcel: ownedOf(row) };
  }

  async byParcel(communityId: string, layer: number, parcelId: string) {
    const row = this.rows.get(keyOf({ community_id: communityId, layer, parcel_id: parcelId }));
    return row ? ownedOf(row) : null;
  }

  async owners(communityId: string, layer: number, query: OwnerQuery) {
    let rows = [...this.rows.values()].filter(r => r.community_id === communityId && r.layer === layer);
    if ('ids' in query) rows = rows.filter(r => query.ids.includes(r.parcel_id));
    else {
      const [w, s, e, n] = query.bbox;
      rows = rows.filter(r => r.center.lat >= s && r.center.lat <= n && r.center.lng >= w && r.center.lng <= e);
    }
    rows.sort((a, b) => a.parcel_id < b.parcel_id ? -1 : a.parcel_id > b.parcel_id ? 1 : 0);
    if ('limit' in query) rows = rows.slice(0, query.limit);
    const area = 'bbox' in query;
    return Promise.all(rows.map(async r => ({ parcel_id: r.parcel_id, player_id: r.player_id, nickname: await this.nickname(r.player_id),
      ...(area ? { mini: miniSourceOf(r.dataset_version, farmFor(r.farm, r.parcel_id)) } : {}) })));
  }

  async claimedIds(communityId: string, layer: number) {
    return [...this.rows.values()].filter(r => r.community_id === communityId && r.layer === layer).map(r => r.parcel_id)
      .sort((a, b) => a < b ? -1 : a > b ? 1 : 0);
  }

  async updateFarm(playerId: string, baseVersion: number, apply: (farm: ParcelFarmState, parcel: OwnedParcel) => FarmOutcome, now: number): Promise<FarmUpdateOutcome> {
    const row = this.byPlayer(playerId);
    if (!row) return { kind: 'no_parcel' };
    if (row.farm_version !== baseVersion) return { kind: 'version_conflict', parcel: ownedOf(row) };
    const locked = ownedOf(row);
    const out = apply(structuredClone(locked.farm), locked);
    if (!out.ok) return { kind: 'rejected', index: out.index, code: out.code, detail: out.detail, parcel: ownedOf(row) };
    row.farm = saveFor(row.farm, row.parcel_id, out.state); row.farm_version += 1; row.updated_at = now;
    return { kind: 'applied', parcel: ownedOf(row) };
  }

  async enter(playerId: string, change: (parcel: OwnedParcel) => EnterChange | null, now: number): Promise<EnterOutcome> {
    const row = this.byPlayer(playerId);
    if (!row) return { kind: 'no_parcel' };
    const next = change(ownedOf(row));
    if (next) { row.farm = saveFor(row.farm, row.parcel_id, next.farm); row.dataset_version = next.dataset_version; row.farm_version += 1; row.updated_at = now; }
    return { kind: 'entered', granted: Boolean(next?.granted), parcel: ownedOf(row) };
  }

  async abandon(playerId: string) {
    const row = this.byPlayer(playerId);
    if (!row) return null;
    this.rows.delete(keyOf(row));
    return ownedOf(row);
  }

  /** 与 PostgreSQL 的级联一致：认领行和 parcel_reclaims 里这个玩家的行都删掉。 */
  async forgetPlayer(playerId: string) {
    for (const [key, row] of [...this.rows]) if (row.player_id === playerId) this.rows.delete(key);
    for (let i = this.reclaimed.length - 1; i >= 0; i--) if (this.reclaimed[i]!.player_id === playerId) this.reclaimed.splice(i, 1);
  }

  async reclaimIdle(cutoff: number, now: number, limit: number) {
    const out: ReclaimedParcel[] = [];
    const rows = [...this.rows.values()].sort((a, b) => a.updated_at - b.updated_at || (a.parcel_id < b.parcel_id ? -1 : 1));
    for (const row of rows) {
      if (out.length >= limit) break;
      const seen = await this.activity(row.player_id);
      if (!seen?.guest || seen.last_active_at >= cutoff) continue;
      this.rows.delete(keyOf(row));
      const gone = { ...structuredClone(row), last_active_at: seen.last_active_at, reclaimed_at: now };
      this.reclaimed.push(gone);
      out.push({ ...ownedOf(row), last_active_at: seen.last_active_at, reclaimed_at: now });
    }
    return out;
  }
}
