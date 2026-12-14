/**
 * 老存档清档（C-751，动态农场方案最终版第 15 节 R49，所有者 SEN-Q-1164 第 1 点、SEN-Q-1201 选 A）：新规则上线的那一版一次清完，
 * 农场从头来，家（地块认领）和衣柜留着。本工具只做清档和恢复；正式服在哪一版、哪天执行由所有者另行确认。入口 tools/farm_wipe.ts。
 *
 * 清什么：parcel_claims（玩家正在用的地块）和 parcel_reclaims（闲置回收时归档的旧存档）的每一行，农场存档 farm_state 整份换成新档
 * （emptyFarm：1 级、0 金币、空背包，没有建筑、作物、动物、掉落、厨房和厨房升级、委托、钓鱼、披萨店进度和其它一切进度）。
 * 新档只从旧档逐项挑回衣柜：买过的装扮部件 parts_bought、保存的穿搭 outfit；另记换代号 generation（库里已有的最大换代号 + 1，
 * 从没清过为 0，所以第一次清是 1）。存档里以后加的字段（仓库、加工队列、技能经验等）不在保留清单里，同样清掉。
 * 留什么：认领行本身（社区、层、地块编号、玩家、数据集、中心点、认领时间），所以地块归属和城市 3D 楼的认领同步（SEN-C-725，
 * claimedIds）不变；别的表一张不碰：账号和登录、名字、好友、聊天、屏蔽、举报、禁言、语音封禁、年龄回答、串门设置。
 * 认领行的 farm_version 加一（拿着旧版本号的客户端命令一律版本冲突、重新读档），updated_at 记清档时间；收回存档只换 farm_state。
 * 下次进入自家地块时首次赠品和一次性补发照新玩家重新发（welcomed_at、grants 都清了）。
 * 清完的老玩家在进农场之前有一次免费重选起步地的机会（SEN-C-805，parcels/repick.ts：看新档的换代号和 welcomed_at，新档没有 repick 记录）。
 *
 * 运维开关（环境变量，命令行同名选项优先；默认值按卡片：所有者答复清档细节前先按“备份、留 30 天、衣柜留着”）：
 * - PARCEL_WIPE_BACKUP=1|0（--backup on|off）：清档前要不要备份。1 时 wipe 必须带 --backup（和库里逐字节相同才清）；0 时 wipe 要写 --no-backup。
 * - PARCEL_WIPE_BACKUP_DAYS=30（--backup-days）：备份留几天，1–3650。写进备份头（expires_at）；到期删除由 ops.sh farm-wipe prune 做。
 * - PARCEL_WIPE_WARDROBE=keep|coins（--wardrobe）：衣柜留着，或折成金币（买过的部件按 dynamic_farm.json wardrobe.prices 现价折算进新档金币，
 *   已下架的按 0；用到买来部件的穿搭一起去掉，只用内置部件的穿搭留着）。
 *
 * 演练（plan）只读：受影响的账号数（有账号的、游客）、各类数据的条数、衣柜件数和这次会用的换代号，什么都不写。
 * 备份文件（UTF-8 文本，0600，不进 Git 工作区）：第一行 JSON 头（格式、库名、建立时间、留几天、到期时间、换代号、各表条数、正文 SHA-256），
 * 之后 `parcel_claims<TAB>行的 JSON 数组`、`parcel_reclaims<TAB>…` 两行，数组是 PostgreSQL `jsonb_agg(to_jsonb(行))` 的原样输出。
 * 清档在锁住两张表（别人可读、不可写）的事务里重新取一遍，和备份正文逐字节相同才清；清完核对每行都是新档、认领一行没少，写运行记录
 * （parcel_farm_wipes：谁、何时、开关、各类条数、备份指纹），才提交。
 * 恢复把备份里每行的存档写回：认领还在、还是同一个玩家的，存档、数据集、中心点、更新时间恢复成清档前，farm_version 取较大者加一（只增不减）；
 * 认领已不在的（闲置收回、放弃），玩家还在、这块地没人占、他也没有别的地块时整行插回；账号已删的不插回（不复活删掉的号）；
 * 被别人占了或他已有别的地块的算冲突，默认整体不恢复，--skip-conflicts 时跳过它们。收回存档按编号写回，已不在的跳过。清档后才认领的地块不动。
 */
import { createHash } from 'node:crypto';
import { closeSync, openSync, readFileSync, unlinkSync, writeSync } from 'node:fs';
import path from 'node:path';
import { parseArgs } from 'node:util';
import type pg from 'pg';
import { emptyFarm, generationOf, MAX_COINS, MAX_ID, withEconomy, type ParcelFarmState } from '../parcels/farm.js';
import { farmFor, isPlotSave } from '../parcels/plots.js';
import { parseOutfit, partsBoughtOf, SLOTS } from '../parcels/wardrobe.js';
import { backupOutRefusal } from './guest_purge.js';

export const WIPE_BACKUP_FORMAT = 'sensen-farm-wipe-backup/1';
/** 清档要锁、要备份的两张表，按这个顺序写进备份。 */
export const WIPE_TABLES = ['parcel_claims', 'parcel_reclaims'] as const;
type WipeTable = typeof WIPE_TABLES[number];
const ORDER: Record<WipeTable, string> = { parcel_claims: 'community_id, layer, parcel_id', parcel_reclaims: 'id' };
/** 新档从旧档带回的字段（衣柜）。 */
export const KEPT_FIELDS = ['parts_bought', 'outfit'] as const;

export type WardrobeMode = 'keep' | 'coins';
export interface WipeOptions { backup: boolean; backup_days: number; wardrobe: WardrobeMode }
export const DEFAULT_WIPE_OPTIONS: WipeOptions = { backup: true, backup_days: 30, wardrobe: 'keep' };
export const MAX_BACKUP_DAYS = 3650;

export class FarmWipeError extends Error {}

/** 开关：环境变量为底，命令行选项（同名）覆盖；不设为默认。不对返回说明哪一项不对的文字。 */
export function wipeOptionsFrom(env: Record<string, string | undefined>, flags: { backup?: string; 'backup-days'?: string; wardrobe?: string } = {}): WipeOptions | string {
  const pick = (flag: string | undefined, key: string) => flag ?? env[key] ?? '';
  const backup = pick(flags.backup, 'PARCEL_WIPE_BACKUP');
  const days = pick(flags['backup-days'], 'PARCEL_WIPE_BACKUP_DAYS');
  const wardrobe = pick(flags.wardrobe, 'PARCEL_WIPE_WARDROBE');
  const out = { ...DEFAULT_WIPE_OPTIONS };
  if (backup !== '') {
    if (['1', 'on'].includes(backup)) out.backup = true;
    else if (['0', 'off'].includes(backup)) out.backup = false;
    else return `PARCEL_WIPE_BACKUP / --backup 只能是 1（on）或 0（off），现在是 ${backup}`;
  }
  if (days !== '') {
    if (!/^\d{1,4}$/.test(days) || Number(days) < 1 || Number(days) > MAX_BACKUP_DAYS) return `PARCEL_WIPE_BACKUP_DAYS / --backup-days 是 1–${MAX_BACKUP_DAYS} 的整数天，现在是 ${days}`;
    out.backup_days = Number(days);
  }
  if (wardrobe !== '') {
    if (wardrobe !== 'keep' && wardrobe !== 'coins') return `PARCEL_WIPE_WARDROBE / --wardrobe 只能是 keep 或 coins，现在是 ${wardrobe}`;
    out.wardrobe = wardrobe;
  }
  return out;
}

/** 一份旧档折进新档的衣柜：带回几件买过的部件、穿搭留没留、折成多少金币、几件没有现价（按 0 折）。 */
export interface WardrobeCarry { parts: number; outfit: boolean; coins: number; unpriced: number }

/**
 * 旧档 raw 换成的新档：emptyFarm 加换代号，衣柜按 mode 带回或折成金币（prices 是 wardrobe.prices）。不改入参。
 * raw 不成形（不是对象）时按没有衣柜处理。
 */
export function wipeFarmState(raw: unknown, generation: number, mode: WardrobeMode, prices: Record<string, number>): { state: ParcelFarmState; carry: WardrobeCarry } {
  if (!Number.isInteger(generation) || generation < 1 || generation > MAX_ID) throw new FarmWipeError(`换代号不对：${generation}`);
  const old = raw && typeof raw === 'object' && !Array.isArray(raw) ? raw as Record<string, unknown> : {};
  const state: ParcelFarmState = { ...emptyFarm(), generation };
  const parts = partsBoughtOf(old.parts_bought);
  const outfit = old.outfit === undefined ? null : parseOutfit(old.outfit);
  const carry: WardrobeCarry = { parts: 0, outfit: false, coins: 0, unpriced: 0 };
  if (mode === 'keep') {
    if (Object.keys(parts).length) { state.parts_bought = parts; carry.parts = Object.keys(parts).length; }
    if (outfit) { state.outfit = outfit; carry.outfit = true; }
    return { state, carry };
  }
  for (const id of Object.keys(parts)) {
    const price = Object.hasOwn(prices, id) ? prices[id]! : undefined;
    if (price === undefined) carry.unpriced += 1;
    else carry.coins += price;
  }
  carry.coins = Math.min(carry.coins, MAX_COINS);
  state.coins = carry.coins;
  // 折成金币后买过的部件都不再拥有：用到它们的穿搭去掉（客户端穿回设备上自己的样子），只用内置部件的照旧留着。
  if (outfit && !SLOTS.some(slot => Object.hasOwn(parts, outfit.slots[slot]))) { state.outfit = outfit; carry.outfit = true; }
  return { state, carry };
}

/** 演练和运行记录里的各类条数（一份存档或合计）。 */
export const CENSUS_KEYS = ['farms', 'level_up', 'coins', 'bag_stacks', 'bag_items', 'buildings', 'animals', 'crops', 'tilled', 'cleared', 'drops',
  'blueprints', 'kitchen_upgrades', 'kitchen_pots', 'kitchen_dishes', 'board_requests', 'requests_done', 'fishing', 'pizza', 'pizza_served',
  'wardrobe_parts', 'outfits'] as const;
export type CensusKey = typeof CENSUS_KEYS[number];
export type Census = Record<CensusKey, number> & { fields: Record<string, number> };
export const CENSUS_LABELS: Record<CensusKey, string> = {
  farms: '农场存档', level_up: '升过级的农场', coins: '金币合计', bag_stacks: '背包物品种数', bag_items: '背包物品件数', buildings: '建筑',
  animals: '动物', crops: '作物', tilled: '开垦格', cleared: '清过的杂物格', drops: '地上的产物', blueprints: '领过的蓝图',
  kitchen_upgrades: '厨房升级', kitchen_pots: '灶上的锅', kitchen_dishes: '保温柜里的菜', board_requests: '委托板上的单子',
  requests_done: '交过的委托', fishing: '有钓鱼进度的农场', pizza: '有披萨店进度的农场', pizza_served: '披萨店交过的单',
  wardrobe_parts: '衣柜：买过的部件', outfits: '衣柜：保存的穿搭',
};

export const emptyCensus = (): Census => ({ ...Object.fromEntries(CENSUS_KEYS.map(k => [k, 0])) as Record<CensusKey, number>, fields: {} });

const sum = (v: Record<string, unknown> | undefined) => Object.values(v ?? {}).reduce<number>((n, x) => n + (Number.isInteger(x) && (x as number) > 0 ? x as number : 0), 0);

/**
 * 把一份存档 raw 的条数加进 into。fields 是存档里出现的每个顶层字段 → 有它的存档份数（以后加的字段也看得到）；
 * 按块存的存档（SEN-C-752，plots.ts）另记地块上出现的字段（plots.<字段>，一份存档记一次）。
 * 人身上的东西（等级、金币、背包、厨房、委托、钓鱼、披萨、衣柜、收回的动物……）每份存档算一次；地上的东西（建筑和里面的动物、
 * 作物、开垦格、清过的格子、掉落）按块存时每块地各算一次再加起来，旧格式（没有 plots）就是第一块地。
 */
export function addCensus(into: Census, raw: unknown): Census {
  const obj = raw && typeof raw === 'object' && !Array.isArray(raw) ? raw as Record<string, unknown> : null;
  into.farms += 1;
  if (!obj) return into;
  for (const key of Object.keys(obj)) if (key !== 'v') into.fields[key] = (into.fields[key] ?? 0) + 1;
  const list = (v: unknown) => Array.isArray(v) ? v : [];
  const plots = isPlotSave(obj) ? list(obj.plots).filter((p): p is Record<string, unknown> => Boolean(p) && typeof p === 'object' && !Array.isArray(p)) : [];
  if (isPlotSave(obj)) {
    const seen = new Set<string>();
    for (const plot of plots) for (const key of Object.keys(plot)) if (key !== 'parcel_id') seen.add(`plots.${key}`);
    for (const key of seen) into.fields[key] = (into.fields[key] ?? 0) + 1;
  }
  // 每块地的扁平农场：按块存的按 plots 逐块拼（plots.ts farmFor），旧格式就是它自己；人身上的东西取第一块（每块都一样）。
  const ids = plots.map(p => typeof p.parcel_id === 'string' ? p.parcel_id : '');
  let lands: ParcelFarmState[];
  try {
    lands = isPlotSave(obj)
      ? (ids.length ? ids : ['']).map(id => withEconomy(farmFor(obj, id)))
      : [withEconomy(obj as unknown as ParcelFarmState)];
  } catch { return into; }
  const s = lands[0];
  for (const land of lands) {
    into.buildings += list(land.buildings).length;
    into.animals += list(land.buildings).reduce((n, b) => n + list((b as { animals?: unknown }).animals).length, 0);
    into.crops += land.crops && typeof land.crops === 'object' ? Object.keys(land.crops).length : 0;
    into.tilled += list(land.tilled).length;
    into.cleared += list(land.cleared).length;
    into.drops += list(land.drops).length;
  }
  if (s.level > 1) into.level_up += 1;
  into.coins += s.coins;
  const bag = s.bag && typeof s.bag === 'object' ? s.bag : {};
  into.bag_stacks += Object.values(bag).filter(n => Number.isInteger(n) && n > 0).length;
  into.bag_items += sum(bag);
  // SEN-C-816：拆掉的棚里记下的动物（stored_animals）读档时并进背包里的动物（bag_animals）。
  into.animals += Object.values(s.bag_animals ?? {}).reduce((n, looks) => n + list(looks).length, 0);
  into.blueprints += Object.keys(s.blueprints_claimed).length;
  into.kitchen_upgrades += Object.keys(s.kitchen.upgrades ?? {}).length;
  into.kitchen_pots += list(s.kitchen.pots).length;
  into.kitchen_dishes += sum(s.kitchen.cabinet);
  into.board_requests += list(s.board.slots).filter(slot => (slot as { req?: unknown })?.req).length + (s.board.daily_order?.req ? 1 : 0);   // SEN-C-844 每日订单
  into.requests_done += s.requests_done;
  if (s.fishing !== undefined) into.fishing += 1;
  if (s.pizza !== undefined) { into.pizza += 1; into.pizza_served += Number.isInteger(s.pizza.served) ? s.pizza.served : 0; }
  into.wardrobe_parts += Object.keys(s.parts_bought ?? {}).length;
  if (s.outfit) into.outfits += 1;
  return into;
}

const sha256 = (text: string) => createHash('sha256').update(text, 'utf8').digest('hex');

async function inTransaction<T>(pool: pg.Pool, begin: string, run: (c: pg.PoolClient) => Promise<T>): Promise<T> {
  const client = await pool.connect();
  try {
    await client.query(begin);
    const out = await run(client);
    await client.query('COMMIT');
    return out;
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
}

const currentDatabase = async (c: pg.PoolClient) => (await c.query('SELECT current_database() AS db')).rows[0].db as string;

/** 写的时候锁住两张表：别人可以读，不能写（存档、认领、闲置回收都等这个事务结束）。最多等 15 秒拿锁。 */
async function lockTables(c: pg.PoolClient) {
  await c.query("SET LOCAL lock_timeout = '15s'");
  await c.query(`LOCK TABLE ${WIPE_TABLES.join(', ')} IN SHARE ROW EXCLUSIVE MODE`);
}

type Row = Record<string, unknown> & { player_id: string; farm_state: unknown };
interface Snapshot { body: string; counts: Record<WipeTable, number>; rows: Record<WipeTable, Row[]> }

async function snapshot(c: pg.PoolClient): Promise<Snapshot> {
  let body = '';
  const counts = {} as Record<WipeTable, number>;
  const rows = {} as Record<WipeTable, Row[]>;
  for (const t of WIPE_TABLES) {
    const r = await c.query(`SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY ${ORDER[t]}), '[]'::jsonb)::text AS rows FROM ${t} t`);
    const text = r.rows[0].rows as string;
    body += `${t}\t${text}\n`;
    rows[t] = JSON.parse(text) as Row[];
    counts[t] = rows[t].length;
  }
  return { body, counts, rows };
}

/** 这次清档用的换代号：两张表里已有的最大换代号 + 1。 */
const nextGeneration = (snap: Pick<Snapshot, 'rows'>) =>
  1 + Math.max(0, ...WIPE_TABLES.flatMap(t => snap.rows[t].map(r => generationOf((r.farm_state ?? {}) as { generation?: unknown }))));

/** 受影响的账号：两张表里出现的玩家，分有账号的和游客。 */
async function affectedPlayers(c: pg.PoolClient): Promise<{ players: number; accounts: number; guests: number }> {
  const r = await c.query(`SELECT count(*)::int AS players, count(*) FILTER (WHERE p.user_id IS NOT NULL)::int AS accounts
      FROM players p WHERE p.id IN (SELECT player_id FROM parcel_claims UNION SELECT player_id FROM parcel_reclaims)`);
  const players = r.rows[0].players as number, accounts = r.rows[0].accounts as number;
  return { players, accounts, guests: players - accounts };
}

export interface WipePlan {
  database: string;
  generation: number;
  options: WipeOptions;
  /** 两张表各有几行（都会换成新档）。 */
  counts: Record<WipeTable, number>;
  players: { players: number; accounts: number; guests: number };
  /** 正在用的地块（parcel_claims）和收回存档（parcel_reclaims）里会清掉的各类条数。 */
  census: Record<WipeTable, Census>;
  /** 新档带回的衣柜（或折成的金币），两张表合计。 */
  wardrobe: { farms_with_parts: number; parts: number; outfits: number; coins: number; unpriced: number };
}

function planFrom(snap: Snapshot, database: string, players: WipePlan['players'], options: WipeOptions, prices: Record<string, number>): WipePlan {
  const generation = nextGeneration(snap);
  const census = {} as Record<WipeTable, Census>;
  const wardrobe = { farms_with_parts: 0, parts: 0, outfits: 0, coins: 0, unpriced: 0 };
  for (const t of WIPE_TABLES) {
    census[t] = emptyCensus();
    for (const row of snap.rows[t]) {
      addCensus(census[t], row.farm_state);
      const { carry } = wipeFarmState(row.farm_state, generation, options.wardrobe, prices);
      if (carry.parts || (options.wardrobe === 'coins' && (carry.coins || carry.unpriced))) wardrobe.farms_with_parts += 1;
      wardrobe.parts += carry.parts;
      wardrobe.outfits += carry.outfit ? 1 : 0;
      wardrobe.coins += carry.coins;
      wardrobe.unpriced += carry.unpriced;
    }
  }
  return { database, generation, options, counts: { ...snap.counts }, players, census, wardrobe };
}

/** 演练：只读，统计会清掉和会留下的，什么都不写。 */
export async function planFarmWipe(pool: pg.Pool, options: WipeOptions, prices: Record<string, number>): Promise<WipePlan> {
  return inTransaction(pool, 'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY', async c => {
    const snap = await snapshot(c);
    return planFrom(snap, await currentDatabase(c), await affectedPlayers(c), options, prices);
  });
}

export interface WipeBackupHeader {
  format: string; database: string; created_at: number; keep_days: number; expires_at: number; generation: number;
  counts: Record<WipeTable, number>; sha256: string;
}
export interface ParsedWipeBackup { header: WipeBackupHeader; body: string; rows: Record<WipeTable, Row[]> }

const DAY_MS = 86_400_000;

/** 备份两张表的全部行（只读快照），返回备份文件全文。 */
export async function backupFarms(pool: pg.Pool, now: number, options: WipeOptions): Promise<string> {
  return inTransaction(pool, 'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY', async c => {
    const snap = await snapshot(c);
    const header: WipeBackupHeader = { format: WIPE_BACKUP_FORMAT, database: await currentDatabase(c), created_at: now, keep_days: options.backup_days,
      expires_at: now + options.backup_days * DAY_MS, generation: nextGeneration(snap), counts: snap.counts, sha256: sha256(snap.body) };
    return JSON.stringify(header) + '\n' + snap.body;
  });
}

/** 读回并核对备份：格式、库名、正文哈希、表的顺序、每张表的条数。任何一处不对就抛错。 */
export function parseWipeBackup(text: string): ParsedWipeBackup {
  const cut = text.indexOf('\n');
  if (cut < 0) throw new FarmWipeError('备份文件不完整：没有头');
  let header: WipeBackupHeader;
  try { header = JSON.parse(text.slice(0, cut)) as WipeBackupHeader; } catch { throw new FarmWipeError('备份头不是 JSON'); }
  if (header?.format !== WIPE_BACKUP_FORMAT) throw new FarmWipeError(`不是 ${WIPE_BACKUP_FORMAT} 格式的备份`);
  if (typeof header.database !== 'string' || !header.database) throw new FarmWipeError('备份头缺库名');
  if (!Number.isInteger(header.generation) || header.generation < 1) throw new FarmWipeError('备份头的换代号不对');
  const body = text.slice(cut + 1);
  if (sha256(body) !== header.sha256) throw new FarmWipeError('备份正文的 SHA-256 和头里记的不一致（文件被截断或改过）');
  const lines = body.split('\n');
  if (lines.pop() !== '' || lines.length !== WIPE_TABLES.length) throw new FarmWipeError('备份正文的表数不对');
  const rows = {} as Record<WipeTable, Row[]>;
  lines.forEach((line, i) => {
    const t = WIPE_TABLES[i]!;
    const tab = line.indexOf('\t');
    if (tab < 0 || line.slice(0, tab) !== t) throw new FarmWipeError(`备份第 ${i + 2} 行应是 ${t}`);
    let parsed: unknown;
    try { parsed = JSON.parse(line.slice(tab + 1)); } catch { throw new FarmWipeError(`备份里 ${t} 的行不是 JSON`); }
    if (!Array.isArray(parsed) || parsed.length !== header.counts?.[t])
      throw new FarmWipeError(`备份里 ${t} 有 ${Array.isArray(parsed) ? parsed.length : '?'} 行，头里记的是 ${header.counts?.[t]}`);
    rows[t] = parsed as Row[];
  });
  return { header, body, rows };
}

function sameDatabase(actual: string, confirm: string, backup?: ParsedWipeBackup) {
  if (confirm !== actual) throw new FarmWipeError(`--confirm-database 写的是 ${confirm || '（空）'}，连接的库是 ${actual}`);
  if (backup && backup.header.database !== actual) throw new FarmWipeError(`备份来自库 ${backup.header.database}，连接的库是 ${actual}`);
}

const claimKeys = async (c: pg.PoolClient) =>
  (await c.query(`SELECT coalesce(jsonb_agg(jsonb_build_array(community_id, layer, parcel_id, player_id) ORDER BY community_id, layer, parcel_id), '[]'::jsonb)::text AS k
     FROM parcel_claims`)).rows[0].k as string;

export interface Actor { operator: string; os_user: string | null }

export interface WipeResult {
  database: string; generation: number; options: WipeOptions; counts: Record<WipeTable, number>;
  players: WipePlan['players']; census: Record<WipeTable, Census>; wardrobe: WipePlan['wardrobe']; backup_sha256: string | null; run_id: number;
}

function checkActor(actor: Actor) {
  if (!/^\S.{0,99}$/.test(actor.operator ?? '') || /[\r\n]/.test(actor.operator)) throw new FarmWipeError('--operator 要写执行人（1–100 字，不换行）');
}

/**
 * 清档。backupText 为 null 时不备份，只在开关 backup=false 时允许。有备份时：锁表后重新取一遍，和备份正文逐字节相同、库名相同才清。
 * 清完核对：每行都是这次的换代号、认领一行没少没换主人；写运行记录。任何一步不对整体回滚。
 */
export async function wipeFarms(pool: pg.Pool, args: { backupText: string | null; confirmDatabase: string; actor: Actor; options: WipeOptions;
  prices: Record<string, number>; now: () => number }): Promise<WipeResult> {
  const { options, prices, actor } = args;
  checkActor(actor);
  const backup = args.backupText === null ? null : parseWipeBackup(args.backupText);
  if (!backup && options.backup) throw new FarmWipeError('开关要求清档前备份（PARCEL_WIPE_BACKUP=1）：先 backup，再用 --backup 交给 wipe；不备份要把开关设成 0 并写 --no-backup');
  const started = args.now();
  return inTransaction(pool, 'BEGIN ISOLATION LEVEL READ COMMITTED', async c => {
    const database = await currentDatabase(c);
    sameDatabase(database, args.confirmDatabase, backup ?? undefined);
    await lockTables(c);
    const snap = await snapshot(c);
    // SEN-C-779：清档按行换成扁平的新档，不认买来的第二、三块地（kind = 'plot'，存档在第一块地那一行）。有这样的行时不清，免得留下读不到的地。
    if (snap.rows.parcel_claims.some(r => r.kind === 'plot'))
      throw new FarmWipeError('有买来的第二、三块地（parcel_claims.kind = plot），清档还不支持它们，什么都没清');
    if (backup && snap.body !== backup.body)
      throw new FarmWipeError('备份之后地块存档有变化（或备份不是这个库现在的），什么都没清；请重新备份再清');
    const plan = planFrom(snap, database, await affectedPlayers(c), options, prices);
    if (backup && backup.header.generation !== plan.generation) throw new FarmWipeError('备份头的换代号和这次算出的不同；已回滚');
    const keysBefore = await claimKeys(c);
    const at = args.now();
    const claims = snap.rows.parcel_claims.map(r => ({ community_id: r.community_id, layer: r.layer, parcel_id: r.parcel_id,
      state: wipeFarmState(r.farm_state, plan.generation, options.wardrobe, prices).state }));
    const updated = await c.query(
      `UPDATE parcel_claims c SET farm_state = v.state, farm_version = c.farm_version + 1, updated_at = $2
         FROM jsonb_to_recordset($1::jsonb) AS v(community_id text, layer int, parcel_id text, state jsonb)
        WHERE c.community_id = v.community_id AND c.layer = v.layer AND c.parcel_id = v.parcel_id`, [JSON.stringify(claims), at]);
    if (updated.rowCount !== claims.length) throw new FarmWipeError(`parcel_claims 换了 ${updated.rowCount} 行，应是 ${claims.length} 行；已回滚`);
    const archived = snap.rows.parcel_reclaims.map(r => ({ id: r.id, state: wipeFarmState(r.farm_state, plan.generation, options.wardrobe, prices).state }));
    const replaced = await c.query(
      `UPDATE parcel_reclaims r SET farm_state = v.state FROM jsonb_to_recordset($1::jsonb) AS v(id bigint, state jsonb) WHERE r.id = v.id`,
      [JSON.stringify(archived)]);
    if (replaced.rowCount !== archived.length) throw new FarmWipeError(`parcel_reclaims 换了 ${replaced.rowCount} 行，应是 ${archived.length} 行；已回滚`);
    for (const t of WIPE_TABLES) {
      const r = await c.query(`SELECT count(*)::int AS n, count(*) FILTER (WHERE farm_state->'generation' = to_jsonb($1::int))::int AS fresh FROM ${t}`, [plan.generation]);
      if (r.rows[0].n !== snap.counts[t] || r.rows[0].fresh !== snap.counts[t])
        throw new FarmWipeError(`${t} 清档后有 ${r.rows[0].n} 行、${r.rows[0].fresh} 行是新档，清档前 ${snap.counts[t]} 行；已回滚`);
    }
    if (await claimKeys(c) !== keysBefore) throw new FarmWipeError('清档后地块认领（哪块地归谁）变了；已回滚');
    const backupSha = backup?.header.sha256 ?? null;
    const counts = { tables: plan.counts, players: plan.players, census: plan.census, wardrobe: plan.wardrobe };
    const run = await c.query(
      `INSERT INTO parcel_farm_wipes (action, operator, os_user, started_at, finished_at, generation, options, counts, backup_sha256)
       VALUES ('wipe', $1, $2, $3, $4, $5, $6, $7, $8) RETURNING id`,
      [actor.operator, actor.os_user, started, args.now(), plan.generation, JSON.stringify(options), JSON.stringify(counts), backupSha]);
    return { ...plan, backup_sha256: backupSha, run_id: Number(run.rows[0].id) };
  });
}

export interface RestoreResult {
  database: string; generation: number; run_id: number;
  /** 认领还在、写回清档前存档的；整行插回的；账号已删、没插回的；冲突跳过的（只在 skipConflicts 时）。 */
  restored: number; reinserted: number; deleted_players: number; conflicts: string[];
  /** 收回存档写回的、已不在跳过的。 */
  archives_restored: number; archives_missing: number;
}

const CLAIM_COLUMNS = 'community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng, claimed_at, farm_version, farm_state, updated_at';

/** 恢复到清档前（规则见文件头）。冲突默认整体回滚；skipConflicts 时跳过它们并列出。写运行记录。 */
export async function restoreFarms(pool: pg.Pool, args: { backupText: string; confirmDatabase: string; actor: Actor; skipConflicts?: boolean;
  now: () => number }): Promise<RestoreResult> {
  checkActor(args.actor);
  const backup = parseWipeBackup(args.backupText);
  const started = args.now();
  return inTransaction(pool, 'BEGIN ISOLATION LEVEL READ COMMITTED', async c => {
    const database = await currentDatabase(c);
    sameDatabase(database, args.confirmDatabase, backup);
    await lockTables(c);
    let restored = 0, reinserted = 0, deleted = 0;
    const conflicts: string[] = [];
    const back: Row[] = [];
    for (const row of backup.rows.parcel_claims) {
      const key = [row.community_id, row.layer, row.parcel_id];
      const label = `${row.community_id}/${row.layer}/${row.parcel_id}`;
      const cur = await c.query('SELECT player_id::text FROM parcel_claims WHERE community_id = $1 AND layer = $2 AND parcel_id = $3', key);
      if (cur.rows[0]) {
        if (cur.rows[0].player_id !== row.player_id) { conflicts.push(`${label}（现在归另一个玩家）`); continue; }
        await c.query(
          `UPDATE parcel_claims c SET kind = v.kind, dataset_version = v.dataset_version, center_lat = v.center_lat, center_lng = v.center_lng,
             claimed_at = v.claimed_at, farm_state = v.farm_state, updated_at = v.updated_at, farm_version = GREATEST(c.farm_version, v.farm_version) + 1
             FROM jsonb_populate_record(NULL::parcel_claims, $4::jsonb) v
            WHERE c.community_id = $1 AND c.layer = $2 AND c.parcel_id = $3`, [...key, JSON.stringify(row)]);
        restored += 1; back.push(row);
        continue;
      }
      if (!(await c.query('SELECT 1 FROM players WHERE id = $1', [row.player_id])).rowCount) { deleted += 1; continue; }
      if ((await c.query("SELECT 1 FROM parcel_claims WHERE player_id = $1 AND kind = 'free'", [row.player_id])).rowCount && row.kind === 'free') {
        conflicts.push(`${label}（这个玩家已有别的地块）`); continue;
      }
      await c.query(`INSERT INTO parcel_claims (${CLAIM_COLUMNS}) SELECT ${CLAIM_COLUMNS} FROM jsonb_populate_record(NULL::parcel_claims, $1::jsonb)`,
        [JSON.stringify(row)]);
      reinserted += 1; back.push(row);
    }
    if (conflicts.length && !args.skipConflicts)
      throw new FarmWipeError(`${conflicts.length} 块地恢复不了，什么都没恢复：${conflicts.slice(0, 20).join('、')}${conflicts.length > 20 ? ' 等' : ''}；确认跳过它们可加 --skip-conflicts`);
    // 核对：恢复了的认领，存档和备份里的逐项相同（jsonb 相等）。
    const same = await c.query(
      `SELECT count(*)::int AS n FROM parcel_claims c JOIN jsonb_to_recordset($1::jsonb) AS v(community_id text, layer int, parcel_id text, farm_state jsonb)
          ON c.community_id = v.community_id AND c.layer = v.layer AND c.parcel_id = v.parcel_id WHERE c.farm_state = v.farm_state`,
      [JSON.stringify(back.map(r => ({ community_id: r.community_id, layer: r.layer, parcel_id: r.parcel_id, farm_state: r.farm_state })))]);
    if (same.rows[0].n !== back.length) throw new FarmWipeError('恢复后的存档和备份不一致；已回滚');
    const archives = backup.rows.parcel_reclaims.map(r => ({ id: r.id, player_id: r.player_id, state: r.farm_state }));
    const archived = await c.query(
      `UPDATE parcel_reclaims r SET farm_state = v.state FROM jsonb_to_recordset($1::jsonb) AS v(id bigint, player_id uuid, state jsonb)
        WHERE r.id = v.id AND r.player_id = v.player_id`, [JSON.stringify(archives)]);
    const result = { database, generation: backup.header.generation, restored, reinserted, deleted_players: deleted, conflicts,
      archives_restored: archived.rowCount ?? 0, archives_missing: archives.length - (archived.rowCount ?? 0) };
    const run = await c.query(
      `INSERT INTO parcel_farm_wipes (action, operator, os_user, started_at, finished_at, generation, options, counts, backup_sha256)
       VALUES ('restore', $1, $2, $3, $4, $5, $6, $7, $8) RETURNING id`,
      [args.actor.operator, args.actor.os_user, started, args.now(), backup.header.generation, JSON.stringify({ skip_conflicts: Boolean(args.skipConflicts) }),
        JSON.stringify({ ...result, conflicts: conflicts.length }), backup.header.sha256]);
    return { ...result, run_id: Number(run.rows[0].id) };
  });
}

export interface WipeRun { id: number; action: string; operator: string; os_user: string | null; started_at: number; finished_at: number;
  generation: number; options: unknown; counts: unknown; backup_sha256: string | null }

/** 运行记录，先后顺序。只读。 */
export async function listWipeRuns(pool: pg.Pool): Promise<WipeRun[]> {
  const r = await pool.query('SELECT * FROM parcel_farm_wipes ORDER BY id');
  return r.rows.map(row => ({ ...row, id: Number(row.id), started_at: Number(row.started_at), finished_at: Number(row.finished_at) }) as WipeRun);
}

export const FARM_WIPE_USAGE = `用法（只连 DATABASE_URL）：
  farm_wipe.ts plan                                                       演练：统计受影响的账号、各类数据条数和衣柜件数，不写库
  farm_wipe.ts backup --out <新文件|->                                     备份全部地块存档（含闲置回收的存档）
  farm_wipe.ts verify --backup <文件|->                                    核对备份文件并列出条数
  farm_wipe.ts wipe --backup <文件|-> --confirm-database <库名> --operator <执行人>
                                                                          按备份清档（库里和备份逐字节相同才清）
  farm_wipe.ts wipe --no-backup --confirm-database <库名> --operator <执行人>   不备份直接清（只在 PARCEL_WIPE_BACKUP=0 时）
  farm_wipe.ts restore --backup <文件|-> --confirm-database <库名> --operator <执行人> [--skip-conflicts]
                                                                          从备份恢复到清档前
  farm_wipe.ts runs                                                       列出清档、恢复的运行记录
开关（环境变量，同名选项优先）：PARCEL_WIPE_BACKUP=1|0（--backup on|off，默认 1）、
  PARCEL_WIPE_BACKUP_DAYS=<天>（--backup-days，默认 30）、PARCEL_WIPE_WARDROBE=keep|coins（--wardrobe，默认 keep）。
--out - 只在标准输出被重定向时可用；--backup - 从标准输入读。`;

export interface FarmWipeIo {
  pool: pg.Pool;
  cwd: string;
  env: Record<string, string | undefined>;
  stdoutIsTTY: boolean;
  stdout: (text: string) => void;
  stderr: (text: string) => void;
  readStdin: () => string;
  now: () => number;
  /** wardrobe.prices（衣柜折成金币时用）；只在要用时读规则文件。 */
  prices: () => Record<string, number>;
}

const tables = (counts: Record<WipeTable, number>) => WIPE_TABLES.map(t => `${t}=${counts[t]}`).join(' ');
const censusLine = (c: Census) => CENSUS_KEYS.map(k => `${CENSUS_LABELS[k]} ${c[k]}`).join('，');
const fieldsLine = (c: Census) => Object.entries(c.fields).sort(([a], [b]) => a < b ? -1 : 1).map(([k, n]) => `${k}=${n}`).join(' ') || '（无）';
const optionsLine = (o: WipeOptions) => `备份 ${o.backup ? `开，留 ${o.backup_days} 天` : '关'}；衣柜 ${o.wardrobe === 'keep' ? '留着' : '折成金币'}`;

function planText(p: WipePlan, head: string): string {
  const w = p.wardrobe;
  return `${head}（库 ${p.database}，换代号 ${p.generation}；${optionsLine(p.options)}）\n`
    + `受影响账号 ${p.players.players} 个（有账号的 ${p.players.accounts}、游客 ${p.players.guests}）；换成新档 ${tables(p.counts)}\n`
    + `正在用的地块会清掉：${censusLine(p.census.parcel_claims)}\n`
    + `闲置回收的存档会清掉：${censusLine(p.census.parcel_reclaims)}\n`
    + `存档里的字段（有它的份数，衣柜 ${KEPT_FIELDS.join('、')} 之外都清）：${fieldsLine(p.census.parcel_claims)}；收回存档 ${fieldsLine(p.census.parcel_reclaims)}\n`
    + (p.options.wardrobe === 'keep'
      ? `衣柜留着：${w.farms_with_parts} 份存档带回 ${w.parts} 件买过的部件，${w.outfits} 套穿搭\n`
      : `衣柜折成金币：${w.farms_with_parts} 份存档共折 ${w.coins} 金币（${w.unpriced} 件已下架按 0），留下只用内置部件的穿搭 ${w.outfits} 套\n`);
}

/** 命令行。返回退出码：0 成功，1 核对失败（什么都没改），2 用法错误。 */
export async function runFarmWipeCli(argv: string[], io: FarmWipeIo): Promise<number> {
  let values: { out?: string; backup?: string; 'no-backup'?: boolean; 'confirm-database'?: string; operator?: string; 'skip-conflicts'?: boolean;
    'backup-days'?: string; wardrobe?: string };
  let positionals: string[];
  try {
    ({ values, positionals } = parseArgs({ args: argv, allowPositionals: true, strict: true, options: {
      out: { type: 'string' }, backup: { type: 'string' }, 'no-backup': { type: 'boolean' }, 'confirm-database': { type: 'string' },
      operator: { type: 'string' }, 'skip-conflicts': { type: 'boolean' }, 'backup-days': { type: 'string' }, wardrobe: { type: 'string' } } }));
  } catch (error) { io.stderr(`${(error as Error).message}\n${FARM_WIPE_USAGE}\n`); return 2; }
  const [cmd, ...rest] = positionals;
  if (!cmd || rest.length) { io.stderr(FARM_WIPE_USAGE + '\n'); return 2; }
  // --backup 既是开关（on/off）又是备份文件：wipe、verify、restore 里是文件，plan、backup 里是开关。
  const fileCmd = ['wipe', 'verify', 'restore'].includes(cmd);
  const options = wipeOptionsFrom(io.env, { backup: fileCmd ? undefined : values.backup, 'backup-days': values['backup-days'], wardrobe: values.wardrobe });
  if (typeof options === 'string') { io.stderr(options + '\n'); return 2; }
  const readBackup = () => values.backup === '-' ? io.readStdin() : readFileSync(path.resolve(io.cwd, values.backup!), 'utf8');
  const needs = (...keys: (keyof typeof values)[]) => {
    const missing = keys.filter(k => !values[k]);
    if (missing.length) { io.stderr(`${cmd} 需要 ${missing.map(k => '--' + k).join('、')}\n${FARM_WIPE_USAGE}\n`); return false; }
    return true;
  };
  const prices = () => options.wardrobe === 'coins' ? io.prices() : {};
  const actor = (): Actor => ({ operator: values.operator!, os_user: io.env.USER ?? io.env.LOGNAME ?? null });
  try {
    switch (cmd) {
      case 'plan': {
        io.stdout(planText(await planFarmWipe(io.pool, options, prices()), '演练，未写库'));
        return 0;
      }
      case 'backup': {
        const refusal = backupOutRefusal(values.out, io.cwd, io.stdoutIsTTY);
        if (refusal) { io.stderr(refusal + '\n'); return 2; }
        const text = await backupFarms(io.pool, io.now(), options);
        const { header } = parseWipeBackup(text);
        if (values.out === '-') io.stdout(text);
        else {
          const file = path.resolve(io.cwd, values.out!);
          const fd = openSync(file, 'wx', 0o600);
          try { writeSync(fd, text); } catch (error) { closeSync(fd); unlinkSync(file); throw error; }
          closeSync(fd);
          if (readFileSync(file, 'utf8') !== text) { unlinkSync(file); throw new FarmWipeError('备份写入后读回不一致'); }
        }
        io.stderr(`备份完成（库 ${header.database}，换代号 ${header.generation}，留 ${header.keep_days} 天，sha256 ${header.sha256}）：${tables(header.counts)}\n`);
        return 0;
      }
      case 'verify': {
        if (!needs('backup')) return 2;
        const { header } = parseWipeBackup(readBackup());
        io.stdout(`备份核对通过（库 ${header.database}，${new Date(header.created_at).toISOString()}，留到 ${new Date(header.expires_at).toISOString()}，`
          + `换代号 ${header.generation}，sha256 ${header.sha256}）：${tables(header.counts)}\n`);
        return 0;
      }
      case 'wipe': {
        if (!needs('confirm-database', 'operator')) return 2;
        if (Boolean(values.backup) === Boolean(values['no-backup'])) { io.stderr(`wipe 要写 --backup <文件|-> 或 --no-backup 之一\n${FARM_WIPE_USAGE}\n`); return 2; }
        if (values['no-backup'] && options.backup) { io.stderr('开关要求清档前备份（PARCEL_WIPE_BACKUP=1），不能 --no-backup\n'); return 2; }
        const done = await wipeFarms(io.pool, { backupText: values['no-backup'] ? null : readBackup(), confirmDatabase: values['confirm-database']!,
          actor: actor(), options, prices: prices(), now: io.now });
        io.stdout(planText(done, `已清档并核对（运行记录 #${done.run_id}，备份 ${done.backup_sha256 ?? '无'}）`));
        return 0;
      }
      case 'restore': {
        if (!needs('backup', 'confirm-database', 'operator')) return 2;
        const r = await restoreFarms(io.pool, { backupText: readBackup(), confirmDatabase: values['confirm-database']!, actor: actor(),
          skipConflicts: values['skip-conflicts'], now: io.now });
        io.stdout(`已恢复到清档前并核对（库 ${r.database}，换代号 ${r.generation}，运行记录 #${r.run_id}）：写回 ${r.restored} 块、插回 ${r.reinserted} 块、`
          + `账号已删没插回 ${r.deleted_players} 块、冲突跳过 ${r.conflicts.length} 块；收回存档写回 ${r.archives_restored} 份、已不在 ${r.archives_missing} 份\n`
          + (r.conflicts.length ? `跳过的：${r.conflicts.join('、')}\n` : ''));
        return 0;
      }
      case 'runs': {
        for (const run of await listWipeRuns(io.pool)) io.stdout(JSON.stringify(run) + '\n');
        return 0;
      }
      default:
        io.stderr(FARM_WIPE_USAGE + '\n'); return 2;
    }
  } catch (error) {
    io.stderr(`✗ ${(error as Error).message}\n`);
    return 1;
  }
}
