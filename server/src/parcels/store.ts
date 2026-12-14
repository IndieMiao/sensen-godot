/**
 * 动态农场地块的存储（C-31）。认领的两条规则由存储保证，不靠先查后写：
 * 同一社区同一层的一块地只有一行（谁先插入谁得），每个玩家只有一条免费认领。
 * PostgreSQL 实现靠主键与部分唯一索引，内存实现在单线程里按同样顺序判断。
 *
 * 第二、三块地（SEN-C-779）：买来的地在 parcel_claims 里各有一行 kind = 'plot'（占住这块地、地图和拜访按它找到主人），
 * 存档只在第一块地那一行（farm_state 的 plots，plots.ts），买来的那一行的 farm_state 只记一个 home（第一块地的编号）。
 * 所有地块共用第一块地那一行的 farm_version；读写哪块地都先锁第一块地那一行，买地、放弃都在这把锁里做，所以并发买地数得清
 * 已经有几块（不会出现第 4 块），也不会和命令互相覆盖。
 */
import { emptyFarm, type FarmOutcome, type ParcelFarmState } from './farm.js';
import type { MiniSource } from './map_mini.js';
import { addPlot, dropPlot, farmFor, isPlotSave, MAX_PLOTS, plotIds, PlotMissing, saveFor } from './plots.js';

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
  /** SEN-C-779：所有地块共用第一块地那一行的版本号。 */
  farm_version: number;
  /**
   * 这块地的扁平农场：人身上的东西加这块地上的东西（SEN-C-752，plots.ts farmFor）。库里按块存（farm_state 的 plots），
   * 存储层读出时拼、写回时拆（saveFor），调用方拿到、交回的都是这个样子。
   */
  farm: ParcelFarmState;
  updated_at: number;
  /** SEN-C-779：买来的第二、三块地才有：第一块地的编号（存档在那一行）。第一块地没有这一项。 */
  home_parcel_id?: string;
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

/** SEN-C-779 买地：buy 在锁住第一块地那一行之后调用，返回付完钱的第一块地的扁平农场和新地上一开始就有的东西，或拒绝。 */
export interface PlotPurchase { farm: ParcelFarmState; land: Partial<ParcelFarmState> }
export type PlotBuy = (home: OwnedParcel, held: number) => PlotPurchase | { code: string; detail?: Record<string, unknown> };
export type BuyPlotOutcome =
  | { kind: 'bought'; parcel: OwnedParcel }
  /** 这块地已经是这个玩家的（重试），原样返回，不再扣钱。 */
  | { kind: 'already_mine'; parcel: OwnedParcel }
  | { kind: 'rejected'; code: string; detail?: Record<string, unknown>; parcel: OwnedParcel }
  | { kind: 'parcel_taken' }
  | { kind: 'no_parcel' };
/** SEN-C-779 放弃新地：settle 拿到这块地的扁平农场，返回退完钱、东西进了背包的扁平农场（只用其中人身上的东西）。 */
export type PlotSettle = (plot: OwnedParcel) => ParcelFarmState;
export type AbandonPlotOutcome =
  | { kind: 'abandoned'; parcel: OwnedParcel; gone: OwnedParcel }
  | { kind: 'home_plot' }
  | { kind: 'no_parcel' };

/**
 * SEN-C-805 重选起步地：move 在锁住第一块地那一行之后调用，拿到它（扁平农场），返回要搬到新地块的扁平农场；没有机会时返回 null
 * （存储层只管搬，机会由调用方按 repick.ts 判定）。
 */
export type RepickMove = (home: OwnedParcel) => ParcelFarmState | null;
export type RepickOutcome =
  /** 搬好了：parcel 是新的第一块地，gone 是原来那块（已回到没人占）。 */
  | { kind: 'moved'; parcel: OwnedParcel; gone: OwnedParcel }
  /** 要换的就是现在的第一块地（如搬完后网络重试），原样返回，不动。 */
  | { kind: 'already_mine'; parcel: OwnedParcel }
  /** 没有重选机会（move 返回 null），或者有买来的地。 */
  | { kind: 'unavailable'; parcel: OwnedParcel }
  | { kind: 'parcel_taken' }
  | { kind: 'no_parcel' };

/** bbox 与客户端 GeoJSON 一致：[west, south, east, north]。 */
export type OwnerQuery = { ids: string[] } | { bbox: [number, number, number, number]; limit: number };

export interface ParcelStore {
  /** 玩家的免费地块（第一块地）；带 parcelId 时是玩家的这块地（第一块或买来的，SEN-C-779）。没有返回 null。 */
  mine(playerId: string, parcelId?: string): Promise<OwnedParcel | null>;
  /** SEN-C-779：玩家的全部地块，第一块地在前，买来的按买的先后；没有地块为空。 */
  plots(playerId: string): Promise<OwnedParcel[]>;
  claim(playerId: string, claim: ParcelClaim, farm: ParcelFarmState, now: number): Promise<ClaimOutcome>;
  /** 这块地的认领（农场拜访的只读视图用，C-390）；无人认领为 null。只读，不加锁。 */
  byParcel(communityId: string, layer: number, parcelId: string): Promise<OwnedParcel | null>;
  /** 已被认领的地块及认领者昵称；没出现在结果里的就是无人认领。 */
  owners(communityId: string, layer: number, query: OwnerQuery): Promise<ParcelOwner[]>;
  /** 这个社区这一层所有已认领地块的编号（升序），不带认领者。只读，全城 3D 楼剔除已认领地块用（SEN-C-725）。 */
  claimedIds(communityId: string, layer: number): Promise<string[]>;
  /**
   * 行锁内：版本门控 → apply → 写回并加一。apply 失败整批不写。apply 拿到的 parcel 是锁住的那一行（本人地块编号由此而来）。
   * SEN-C-779：parcelId 是玩家的哪块地（不带为第一块地）；不是这个玩家的地 no_parcel。
   */
  updateFarm(playerId: string, baseVersion: number, apply: (farm: ParcelFarmState, parcel: OwnedParcel) => FarmOutcome, now: number,
    parcelId?: string): Promise<FarmUpdateOutcome>;
  /**
   * 进入自家地块：行锁内调用 change（拿到的是锁住的那一行），返回内容就把农场和数据集写回并加版本，
   * 返回 null（赠品已发过、也不换数据集）就不写。SEN-C-779：parcelId 同 updateFarm，数据集写在那块地自己的那一行。
   */
  enter(playerId: string, change: (parcel: OwnedParcel) => EnterChange | null, now: number, parcelId?: string): Promise<EnterOutcome>;
  /** 放弃免费地块（仅测试配置开放），地块内状态一并删除；买来的地一起删。 */
  abandon(playerId: string): Promise<OwnedParcel | null>;
  /**
   * SEN-C-779 买一块新地：锁住第一块地那一行，数一下已经有几块（归属行和存档 plots 取大的），调用 buy；buy 同意就把新地接在存档后面、
   * 插入这块地的归属行（kind = 'plot'）、写回第一块地那一行并加版本。这块地已有人（含别人刚买下）parcel_taken，整笔不扣钱；
   * 已经是自己的 already_mine；已经 MAX_PLOTS 块 rejected PLOT_LIMIT（不调用 buy）。
   */
  buyPlot(playerId: string, claim: ParcelClaim, buy: PlotBuy, now: number): Promise<BuyPlotOutcome>;
  /**
   * SEN-C-805 清档后的一次免费重选起步地：锁住第一块地那一行；claim 就是它时 already_mine；玩家有买来的地（归属行 kind = 'plot'）或 move
   * 返回 null 时 unavailable；新地块已有人 parcel_taken。否则在同一个事务里删掉原来那一行、插入新地块的第一块地那一行（存档是 move 返回的，
   * 认领和更新时间是 now，版本号是原来的加一），整笔要么都成，要么都不成。
   */
  repick(playerId: string, claim: ParcelClaim, move: RepickMove, now: number): Promise<RepickOutcome>;
  /** SEN-C-779 放弃一块买来的地：锁住第一块地那一行，按 settle 退钱，去掉存档里这块地、删掉它的归属行。第一块地 home_plot。 */
  abandonPlot(playerId: string, parcelId: string, settle: PlotSettle, now: number): Promise<AbandonPlotOutcome>;
  /**
   * 闲置回收（C-100）：认领者是游客，且最后一次活动（登录或用 token，取较晚的）早于 cutoff 的地块，
   * 最多 limit 块。地块从 parcel_claims 删掉、整行存进 parcel_reclaims，之后谁都可以重新认领。
   * 有账号的玩家的地块不收。正被写入（行锁被占）的地块这一轮跳过。
   * SEN-C-779：按人收，limit 数的是第一块地；买来的地和它的第一块地同一次收走、各自一行存进 parcel_reclaims（存档在第一块地那一行，
   * 原样），返回里也各占一项（买来的那几项 farm 是空的）。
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

/** SEN-C-779：归属行的种类：free 是第一块地（认领的家，存档在这一行），plot 是买来的第二、三块地。 */
export type ClaimKind = 'free' | 'plot';
/** SEN-C-779：买来的地那一行的 farm_state（存档在第一块地那一行，这里只记第一块地的编号）。 */
export const plotStub = (homeParcelId: string) => ({ v: 1, home: homeParcelId });

/** 库里的一行：farm 是原样存的存档（新的按块存，没写过的旧档仍是扁平的），和 PostgreSQL 的 farm_state 一样。 */
type StoredRow = Omit<OwnedParcel, 'farm' | 'home_parcel_id'> & { farm: unknown; kind: ClaimKind };
/**
 * 一行给调用方的样子：farm 拼成这块地的扁平农场（plots.ts farmFor）。买来的地按第一块地那一行的存档拼、用它的版本号；
 * 第一块地不在了（不该有）或存档里没有这块地时为 null。
 */
function ownedOf(row: StoredRow, home: StoredRow | undefined): OwnedParcel | null {
  const { kind, farm, ...rest } = structuredClone(row);
  if (kind === 'free') return { ...rest, farm: farmFor(farm, row.parcel_id) };
  // 第一块地的存档还是扁平的旧格式（没有 plots）时没有这块地。
  if (!home || !isPlotSave(home.farm)) return null;
  try {
    return { ...rest, farm_version: home.farm_version, farm: farmFor(home.farm, row.parcel_id), home_parcel_id: home.parcel_id };
  } catch (e) {
    if (e instanceof PlotMissing) return null;
    throw e;
  }
}

/** 内存实现：HTTP 测试与本地开发用。nickname 由外部提供（账号表在 MemoryStore 里）。存档和 PostgreSQL 一样按块存（SEN-C-752）。 */
export class MemoryParcelStore implements ParcelStore {
  private rows = new Map<string, StoredRow>();
  /** 测试读回用：收回存档（farm 是原样存的存档，和 parcel_reclaims 的 farm_state 一样）。 */
  readonly reclaimed: (Omit<ReclaimedParcel, 'farm' | 'home_parcel_id'> & { farm: unknown; kind: ClaimKind })[] = [];
  constructor(private nickname: (playerId: string) => Promise<string | null> = async () => null,
    private activity: (playerId: string) => Promise<PlayerActivity | null> = async () => null) {}

  /** 玩家的第一块地那一行。 */
  private byPlayer(playerId: string): StoredRow | undefined {
    return [...this.rows.values()].find(r => r.player_id === playerId && r.kind === 'free');
  }

  /** 这一行给调用方的样子（买来的地按它的第一块地拼）。 */
  private view(row: StoredRow): OwnedParcel | null {
    return ownedOf(row, row.kind === 'free' ? row : this.byPlayer(row.player_id));
  }

  /** 玩家的这块地那一行（第一块或买来的）；不带 parcelId 为第一块地。 */
  private target(playerId: string, parcelId?: string): StoredRow | undefined {
    const home = this.byPlayer(playerId);
    if (!home || parcelId === undefined || parcelId === home.parcel_id) return home;
    return [...this.rows.values()].find(r => r.player_id === playerId && r.kind === 'plot' && r.parcel_id === parcelId);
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

  async mine(playerId: string, parcelId?: string) {
    const row = this.target(playerId, parcelId);
    return row ? this.view(row) : null;
  }

  async plots(playerId: string) {
    const home = this.byPlayer(playerId);
    if (!home) return [];
    const order = plotIds(home.farm, home.parcel_id);
    const rows = [...this.rows.values()].filter(r => r.player_id === playerId && r.kind === 'plot')
      .sort((a, b) => order.indexOf(a.parcel_id) - order.indexOf(b.parcel_id) || a.claimed_at - b.claimed_at);
    return [home, ...rows].map(r => this.view(r)).filter((p): p is OwnedParcel => p !== null);
  }

  async claim(playerId: string, claim: ParcelClaim, farm: ParcelFarmState, now: number): Promise<ClaimOutcome> {
    const own = this.byPlayer(playerId);
    if (own) return { kind: sameParcel(own, claim) ? 'already_mine' : 'player_has_parcel', parcel: this.view(own)! };
    if (this.rows.has(keyOf(claim))) return { kind: 'parcel_taken' };
    const row: StoredRow = { ...structuredClone(claim), player_id: playerId, kind: 'free', claimed_at: now, farm_version: 0,
      farm: saveFor(null, claim.parcel_id, farm), updated_at: now };
    this.rows.set(keyOf(claim), row);
    return { kind: 'claimed', parcel: this.view(row)! };
  }

  async byParcel(communityId: string, layer: number, parcelId: string) {
    const row = this.rows.get(keyOf({ community_id: communityId, layer, parcel_id: parcelId }));
    return row ? this.view(row) : null;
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
    return Promise.all(rows.map(async r => {
      const farm = area ? this.view(r)?.farm ?? emptyFarm() : null;
      return { parcel_id: r.parcel_id, player_id: r.player_id, nickname: await this.nickname(r.player_id),
        ...(farm ? { mini: miniSourceOf(r.dataset_version, farm) } : {}) };
    }));
  }

  async claimedIds(communityId: string, layer: number) {
    return [...this.rows.values()].filter(r => r.community_id === communityId && r.layer === layer).map(r => r.parcel_id)
      .sort((a, b) => a < b ? -1 : a > b ? 1 : 0);
  }

  async updateFarm(playerId: string, baseVersion: number, apply: (farm: ParcelFarmState, parcel: OwnedParcel) => FarmOutcome, now: number,
    parcelId?: string): Promise<FarmUpdateOutcome> {
    const home = this.byPlayer(playerId), row = this.target(playerId, parcelId);
    const locked = row ? this.view(row) : null;
    if (!home || !row || !locked) return { kind: 'no_parcel' };
    if (home.farm_version !== baseVersion) return { kind: 'version_conflict', parcel: locked };
    const out = apply(structuredClone(locked.farm), structuredClone(locked));
    if (!out.ok) return { kind: 'rejected', index: out.index, code: out.code, detail: out.detail, parcel: locked };
    home.farm = saveFor(home.farm, row.parcel_id, out.state); home.farm_version += 1; home.updated_at = now; row.updated_at = now;
    return { kind: 'applied', parcel: this.view(row)! };
  }

  async enter(playerId: string, change: (parcel: OwnedParcel) => EnterChange | null, now: number, parcelId?: string): Promise<EnterOutcome> {
    const home = this.byPlayer(playerId), row = this.target(playerId, parcelId);
    const locked = row ? this.view(row) : null;
    if (!home || !row || !locked) return { kind: 'no_parcel' };
    const next = change(structuredClone(locked));
    if (next) {
      home.farm = saveFor(home.farm, row.parcel_id, next.farm); home.farm_version += 1; home.updated_at = now;
      row.dataset_version = next.dataset_version; row.updated_at = now;
    }
    return { kind: 'entered', granted: Boolean(next?.granted), parcel: this.view(row)! };
  }

  async abandon(playerId: string) {
    const row = this.byPlayer(playerId);
    if (!row) return null;
    const gone = this.view(row);
    for (const [key, r] of [...this.rows]) if (r.player_id === playerId) this.rows.delete(key);
    return gone;
  }

  async buyPlot(playerId: string, claim: ParcelClaim, buy: PlotBuy, now: number): Promise<BuyPlotOutcome> {
    const home = this.byPlayer(playerId);
    if (!home) return { kind: 'no_parcel' };
    const taken = this.rows.get(keyOf(claim));
    if (taken?.player_id === playerId) return { kind: 'already_mine', parcel: this.view(taken)! };
    const homeView = this.view(home)!;
    const held = Math.max(1 + [...this.rows.values()].filter(r => r.player_id === playerId && r.kind === 'plot').length,
      plotIds(home.farm, home.parcel_id).length);
    if (held >= MAX_PLOTS) return { kind: 'rejected', code: 'PLOT_LIMIT', detail: { max: MAX_PLOTS }, parcel: homeView };
    const out = buy(structuredClone(homeView), held);
    if ('code' in out) return { kind: 'rejected', code: out.code, detail: out.detail, parcel: homeView };
    if (taken) return { kind: 'parcel_taken' };
    const added = addPlot(saveFor(home.farm, home.parcel_id, out.farm), home.parcel_id, claim.parcel_id, out.land);
    if (!added.ok) return { kind: 'rejected', code: added.code, parcel: homeView };
    const row: StoredRow = { ...structuredClone(claim), player_id: playerId, kind: 'plot', claimed_at: now, farm_version: 0,
      farm: plotStub(home.parcel_id), updated_at: now };
    this.rows.set(keyOf(claim), row);
    home.farm = added.save; home.farm_version += 1; home.updated_at = now;
    return { kind: 'bought', parcel: this.view(row)! };
  }

  async abandonPlot(playerId: string, parcelId: string, settle: PlotSettle, now: number): Promise<AbandonPlotOutcome> {
    const home = this.byPlayer(playerId);
    if (!home) return { kind: 'no_parcel' };
    if (parcelId === home.parcel_id) return { kind: 'home_plot' };
    const row = this.target(playerId, parcelId);
    if (!row) return { kind: 'no_parcel' };
    const gone = this.view(row);
    if (gone) {
      const dropped = dropPlot(home.farm, home.parcel_id, parcelId, settle(structuredClone(gone)));
      if (dropped.ok) home.farm = dropped.save;
    }
    this.rows.delete(keyOf(row));
    home.farm_version += 1; home.updated_at = now;
    return { kind: 'abandoned', parcel: this.view(home)!, gone: gone ?? { ...structuredClone(row), farm: emptyFarm() } as unknown as OwnedParcel };
  }

  async repick(playerId: string, claim: ParcelClaim, move: RepickMove, now: number): Promise<RepickOutcome> {
    const home = this.byPlayer(playerId);
    if (!home) return { kind: 'no_parcel' };
    const homeView = this.view(home)!;
    if (sameParcel(home, claim)) return { kind: 'already_mine', parcel: homeView };
    if ([...this.rows.values()].some(r => r.player_id === playerId && r.kind === 'plot')) return { kind: 'unavailable', parcel: homeView };
    const farm = move(structuredClone(homeView));
    if (!farm) return { kind: 'unavailable', parcel: homeView };
    if (this.rows.has(keyOf(claim))) return { kind: 'parcel_taken' };
    this.rows.delete(keyOf(home));
    const row: StoredRow = { ...structuredClone(claim), player_id: playerId, kind: 'free', claimed_at: now, farm_version: home.farm_version + 1,
      farm: saveFor(null, claim.parcel_id, farm), updated_at: now };
    this.rows.set(keyOf(claim), row);
    return { kind: 'moved', parcel: this.view(row)!, gone: homeView };
  }

  /** 与 PostgreSQL 的级联一致：认领行和 parcel_reclaims 里这个玩家的行都删掉。 */
  async forgetPlayer(playerId: string) {
    for (const [key, row] of [...this.rows]) if (row.player_id === playerId) this.rows.delete(key);
    for (let i = this.reclaimed.length - 1; i >= 0; i--) if (this.reclaimed[i]!.player_id === playerId) this.reclaimed.splice(i, 1);
  }

  async reclaimIdle(cutoff: number, now: number, limit: number) {
    const out: ReclaimedParcel[] = [];
    const homes = [...this.rows.values()].filter(r => r.kind === 'free')
      .sort((a, b) => a.updated_at - b.updated_at || (a.parcel_id < b.parcel_id ? -1 : 1));
    let taken = 0;
    for (const home of homes) {
      if (taken >= limit) break;
      const seen = await this.activity(home.player_id);
      if (!seen?.guest || seen.last_active_at >= cutoff) continue;
      taken += 1;
      const rows = [home, ...[...this.rows.values()].filter(r => r.player_id === home.player_id && r.kind === 'plot')];
      const views = rows.map(r => this.view(r));
      for (const [i, row] of rows.entries()) {
        this.rows.delete(keyOf(row));
        this.reclaimed.push({ ...structuredClone(row), last_active_at: seen.last_active_at, reclaimed_at: now });
        const { kind: _kind, farm: _farm, ...rest } = structuredClone(row);
        out.push({ ...(views[i] ?? { ...rest, farm: emptyFarm() }), last_active_at: seen.last_active_at, reclaimed_at: now });
      }
    }
    return out;
  }
}
