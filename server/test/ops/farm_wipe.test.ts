/**
 * C-751（R49）：老存档清档工具。
 * - 新档只带回衣柜（买过的部件、保存的穿搭）和换代号；农场等级、金币、背包、建筑、作物、动物、厨房和升级、委托、钓鱼、披萨店进度
 *   和存档里任何别的字段都清掉。衣柜也可以折成金币（开关）。
 * - 演练只统计、不写库；清档前备份，备份之后有变化、库名不对都不清；清完认领（哪块地归谁）、账号、登录和社交数据一行不变，
 *   闲置回收的存档一起换成新档；有运行记录。玩家重新登录读到新档，首次进入照新玩家发赠品。
 * - 能从备份恢复到清档前；清档后才认领的地块不动，删掉的号不复活，被别人占了的地块默认整体不恢复。
 * 数据库部分只在 PostgreSQL 上跑（没有 TEST_DATABASE_URL 时跳过；CI 必须有）。
 */
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { mkdtempSync, readFileSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import pg from 'pg';
import { buildApp, plotFor } from '../../src/http/app.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { communityOf, loadParcelRules } from '../../src/parcels/rules.js';
import { newInstallKey } from '../../src/http/auth.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';
import { addPlot, farmFor, saveFor } from '../../src/parcels/plots.js';
import { DAY_MS, reclaimIdleParcels } from '../../src/parcels/reclaim.js';
import { applyFarmCommands, emptyFarm, generationOf, welcome, withEconomy, type ParcelFarmState } from '../../src/parcels/farm.js';
import {
  addCensus, backupFarms, DEFAULT_WIPE_OPTIONS, emptyCensus, FarmWipeError, listWipeRuns, parseWipeBackup, planFarmWipe, restoreFarms,
  runFarmWipeCli, wipeFarms, wipeFarmState, wipeOptionsFrom, WIPE_BACKUP_FORMAT, type FarmWipeIo, type WipeOptions,
} from '../../src/ops/farm_wipe.js';

const DSN = process.env.TEST_DATABASE_URL;
if (process.env.CI === '1' && !DSN) throw new Error('CI 下必须设置 TEST_DATABASE_URL');

const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const PRICES = rules.wardrobe?.prices ?? {};
const DATASET = 'sf-dynamic-farm-20261118-r4';
const COMMUNITY = communityOf(rules, DATASET)!;
const T0 = Date.UTC(2026, 11, 13, 4);
const A = { parcel_id: 'p-7510001', center: [-122.4194, 37.7749] };
const B = { parcel_id: 'p-7510002', center: [-122.4180, 37.7752] };
const C = { parcel_id: 'p-7510003', center: [-122.4170, 37.7755] };
const D = { parcel_id: 'p-7510004', center: [-122.4160, 37.7758] };

/** 一件在售的按需包部件（买过的），和它的价钱。 */
const [PART, PRICE] = Object.entries(PRICES)[0]!;
const [PART2, PRICE2] = Object.entries(PRICES)[1]!;
const OUTFIT_BUILTIN = { version: 1, slots: { body: 'body00', eyes: 'eyes00', hairHat: 'hairhat0', cloth: 'cloth0', shoes: 'shoes0' } };
const OUTFIT_BOUGHT = { version: 1, slots: { hairHat: PART } };

/** 一份玩了很久的老档：升过级、有金币、背包、建筑和动物、作物、掉落、厨房升级和锅、委托、钓鱼、披萨店、衣柜，还有一个以后才加的字段。 */
const richFarm = (): Record<string, unknown> => ({
  ...emptyFarm(), level: 4, coins: 1234, sales: 9, bag: { seed_carrot: 5, crop_corn: 12, timber: 30 }, welcomed_at: T0 - 9 * DAY_MS,
  buildings: [
    { id: 1, type: 'cottage', model: 'cottage', x: 2, y: 2, width: 4, depth: 4, rotation: 0, built_at: T0 - 9 * DAY_MS },
    { id: 2, type: 'coop', model: 'coop', x: 8, y: 2, width: 4, depth: 4, rotation: 0, built_at: T0 - 8 * DAY_MS, animals: ['hen', 'hen'] },
  ],
  tilled: ['1,1', '1,2'], cleared: ['0,0'], crops: { '1,1': { crop: 'carrot', planted_at: T0 - DAY_MS, ripe_at: T0, watered_at: T0 - DAY_MS } },
  drops: [{ id: 3, item: 'egg', amount: 1, building: 2, animal: 0, spot: 0, ready_at: T0 }], drop_seq: 3,
  blueprints_claimed: { coop: T0 - 8 * DAY_MS }, grants: { well: T0 - 9 * DAY_MS }, requests_done: 17,
  kitchen: { pots: [], upgrades: { spice_rack: T0 - 2 * DAY_MS }, cook_seq: 4, meals: { day: null, eaten: 0 }, cabinet: { dish_soup: 2 }, cooked: 4, cooked_at: T0 },
  fishing: { rod: 'rod_starter' }, coffee_at: T0 - 3600_000,
  parts_bought: { [PART]: T0 - 5 * DAY_MS, [PART2]: T0 - 4 * DAY_MS }, outfit: OUTFIT_BOUGHT,
  skills: { farming: { xp: 900 } },
});

describe('switches (PARCEL_WIPE_*)', () => {
  it('default to backing up, keeping backups 30 days and keeping the wardrobe; flags beat the environment', () => {
    expect(wipeOptionsFrom({})).toEqual({ backup: true, backup_days: 30, wardrobe: 'keep' });
    expect(wipeOptionsFrom({ PARCEL_WIPE_BACKUP: '0', PARCEL_WIPE_BACKUP_DAYS: '7', PARCEL_WIPE_WARDROBE: 'coins' }))
      .toEqual({ backup: false, backup_days: 7, wardrobe: 'coins' });
    expect(wipeOptionsFrom({ PARCEL_WIPE_BACKUP: '0' }, { backup: 'on', 'backup-days': '90', wardrobe: 'keep' }))
      .toEqual({ backup: true, backup_days: 90, wardrobe: 'keep' });
  });
  it('refuse anything else, naming the switch', () => {
    for (const env of [{ PARCEL_WIPE_BACKUP: 'yes' }, { PARCEL_WIPE_BACKUP_DAYS: '0' }, { PARCEL_WIPE_BACKUP_DAYS: '3651' },
      { PARCEL_WIPE_BACKUP_DAYS: '1.5' }, { PARCEL_WIPE_WARDROBE: 'sell' }])
      expect(wipeOptionsFrom(env)).toMatch(/PARCEL_WIPE_/);
  });
});

describe('the new save', () => {
  it('keeps only the wardrobe and the generation; everything else (also fields added later) starts over', () => {
    const old = richFarm();
    const { state, carry } = wipeFarmState(old, 1, 'keep', PRICES);
    expect(state).toEqual({ ...emptyFarm(), generation: 1, parts_bought: old.parts_bought, outfit: withEconomy(old as never).outfit });
    expect(carry).toEqual({ parts: 2, outfit: true, coins: 0, unpriced: 0 });
    expect(old.level).toBe(4);   // the old save is not changed
    // Nothing in the wardrobe: just the empty farm and the generation.
    expect(wipeFarmState({ ...emptyFarm(), coins: 50 }, 3, 'keep', PRICES).state).toEqual({ ...emptyFarm(), generation: 3 });
    expect(wipeFarmState('not a save', 1, 'keep', PRICES).state).toEqual({ ...emptyFarm(), generation: 1 });
    expect(() => wipeFarmState(old, 0, 'keep', PRICES)).toThrow(FarmWipeError);
  });

  it('folds the wardrobe into coins at today\'s prices when switched; an outfit wearing bought parts goes, a built-in one stays', () => {
    const old = { ...richFarm(), parts_bought: { [PART]: 1, [PART2]: 2, retired_part: 3 } };
    const folded = wipeFarmState(old, 2, 'coins', PRICES);
    expect(folded.state).toEqual({ ...emptyFarm(), generation: 2, coins: PRICE + PRICE2 });
    expect(folded.carry).toEqual({ parts: 0, outfit: false, coins: PRICE + PRICE2, unpriced: 1 });
    const builtin = wipeFarmState({ ...old, outfit: OUTFIT_BUILTIN }, 2, 'coins', PRICES);
    expect(builtin.state.outfit).toEqual(withEconomy({ ...emptyFarm(), outfit: OUTFIT_BUILTIN } as never).outfit);
    expect(builtin.state.parts_bought).toBeUndefined();
  });

  it('carries its generation through reads, entering and commands; a malformed one reads as 0', () => {
    const fresh = wipeFarmState(richFarm(), 2, 'keep', PRICES).state;
    expect(withEconomy(fresh).generation).toBe(2);
    const entered = welcome(rules, fresh, T0)!;
    expect(entered.generation).toBe(2);
    const out = applyFarmCommands(rules, entered, [{ type: 'till', cell: '1,1' }], T0);
    expect(out.ok && out.state.generation).toBe(2);
    expect(generationOf(fresh)).toBe(2);
    expect(generationOf(emptyFarm())).toBe(0);
    for (const bad of [0, -1, 1.5, '2', null]) {
      expect(generationOf({ generation: bad })).toBe(0);
      expect(withEconomy({ ...emptyFarm(), generation: bad } as unknown as ParcelFarmState).generation).toBeUndefined();
    }
  });

  it('counts what a save holds for the dry run', () => {
    const census = addCensus(addCensus(emptyCensus(), richFarm()), emptyFarm());
    expect(census).toMatchObject({ farms: 2, level_up: 1, coins: 1234, bag_stacks: 3, bag_items: 47, buildings: 2, animals: 2, crops: 1, tilled: 2,
      cleared: 1, drops: 1, blueprints: 1, kitchen_upgrades: 1, kitchen_dishes: 2, requests_done: 17, fishing: 1, pizza: 0, wardrobe_parts: 2, outfits: 1 });
    expect(census.fields.skills).toBe(1);
    expect(census.fields.bag).toBe(2);
    // SEN-C-844：委托板上的单子连当天的每日订单一起数（两格日常单 + 每日订单 = 3；交掉了的不算）。
    const req = (id: number) => ({ id, template: 'fresh_greens', item: 'crop_carrot', qty: 3, bonus: 10, drawn_at: T0, status: 'open' });
    const board = { slots: [{ req: req(1), refill_at: T0 }, { req: req(2), refill_at: T0 }], seq: 2, day: null, done_today: 0, bonus_today: 0 };
    const order = { ...req(2_000_020_773), template: 'daily_order' };
    expect(addCensus(emptyCensus(), { ...richFarm(), board: { ...board, daily_order: { day: '2026-12-07', req: order } } }).board_requests).toBe(3);
    expect(addCensus(emptyCensus(), { ...richFarm(), board: { ...board, daily_order: { day: '2026-12-07', req: null } } }).board_requests).toBe(2);
  });

  it('reads a save stored by plot (SEN-C-752): land items of every plot counted, the person once; the wardrobe comes back', () => {
    // A save as the store now writes it: the person at the top, the land in plots; a second (empty) plot added after it.
    const one = saveFor(null, 'p-home', richFarm() as never);
    const two = addPlot(one, 'p-home', 'p-second');
    expect(two.ok).toBe(true);
    const save = two.ok ? two.save : one;
    const census = addCensus(emptyCensus(), save);
    expect(census).toMatchObject({ farms: 1, level_up: 1, coins: 1234, bag_stacks: 3, bag_items: 47, buildings: 2, animals: 2, crops: 1, tilled: 2,
      cleared: 1, drops: 1, blueprints: 1, kitchen_upgrades: 1, kitchen_dishes: 2, requests_done: 17, fishing: 1, wardrobe_parts: 2, outfits: 1 });
    expect(census.fields.plots).toBe(1);
    expect(census.fields['plots.tilled']).toBe(1);
    expect(census.fields.skills).toBe(1);
    // The same land counted on both formats.
    expect(addCensus(emptyCensus(), richFarm())).toMatchObject({ buildings: 2, animals: 2, crops: 1, tilled: 2, cleared: 1, drops: 1 });
    // Land on the second plot is counted too.
    const second = saveFor(save, 'p-second', { ...farmFor(save, 'p-second'), tilled: ['5,5', '5,6', '5,7'] });
    expect(addCensus(emptyCensus(), second).tilled).toBe(5);

    const { state, carry } = wipeFarmState(save, 4, 'keep', PRICES);
    expect(state).toEqual({ ...emptyFarm(), generation: 4, parts_bought: richFarm().parts_bought, outfit: withEconomy(richFarm() as never).outfit });
    expect(carry).toEqual({ parts: 2, outfit: true, coins: 0, unpriced: 0 });
    // The new save (flat, the format the store reads as the first plot) reads back as an empty farm with the generation on any plot.
    for (const id of ['p-home', 'p-second']) {
      const read = withEconomy(farmFor(state, id));
      expect(read.generation).toBe(4);
      expect(read.tilled).toEqual([]);
      expect(read.parts_bought).toEqual(richFarm().parts_bought);
    }
  });
});

let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 10 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

let clock = T0;
const now = () => clock;
const bearer = (token: string) => ({ authorization: `Bearer ${token}` });
const appFor = () => buildApp({
  store: new PgStore({ pool: pool!, content, contentVersion: CV, timezone: () => 'America/Los_Angeles', plot: plotFor(content), now }),
  content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'), regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'),
  pepper: 'test-pepper', now, realtimeEnabled: false, guestWrites: true,
  parcels: { store: new PgParcelStore(pool!), rules, reselect: false, guestWrites: true },
});
const register = async (app: FastifyInstance, name: string) => {
  const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  return { token: res.json().token as string, player: res.json().player_id as string };
};
const install = async (app: FastifyInstance) => {
  const res = await app.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } });
  expect(res.statusCode).toBe(200);
  return { token: res.json().token as string, player: res.json().player_id as string };
};
const claim = async (app: FastifyInstance, token: string, parcel: { parcel_id: string; center: number[] }) =>
  expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: DATASET, ...parcel } })).statusCode).toBe(201);
const enterAndTill = async (app: FastifyInstance, token: string) => {
  expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) })).statusCode).toBe(200);
  expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token),
    payload: { base_version: 1, commands: [{ type: 'till', cell: '1,1' }] } })).statusCode).toBe(200);
};
const setFarm = (parcel: string, farm: unknown) => pool!.query('UPDATE parcel_claims SET farm_state = $2 WHERE parcel_id = $1', [parcel, JSON.stringify(farm)]);

/** 清档不碰的表：每一行原样（parcel_claims 只看认领那几列，存档、版本号和更新时间另核）。 */
const KEPT_TABLES = ['players', 'tokens', 'users', 'user_identities', 'farms', 'commands', 'parcel_blocks', 'parcel_reports', 'parcel_visit_settings',
  'parcel_friend_requests', 'parcel_friends', 'parcel_chat_mutes', 'parcel_chat_terms', 'parcel_dms', 'parcel_social_seen', 'parcel_voice_bans', 'parcel_age_answers'];
async function untouched(): Promise<Record<string, string[]>> {
  const out: Record<string, string[]> = {};
  for (const table of KEPT_TABLES) out[table] = (await pool!.query(`SELECT to_jsonb(t)::text AS row FROM ${table} t ORDER BY 1`)).rows.map(r => r.row as string);
  out.claims = (await pool!.query(`SELECT jsonb_build_array(community_id, layer, parcel_id, player_id, kind, dataset_version, center_lat, center_lng, claimed_at)::text AS row
    FROM parcel_claims ORDER BY parcel_id`)).rows.map(r => r.row as string);
  out.reclaims = (await pool!.query(`SELECT (to_jsonb(r) - 'farm_state')::text AS row FROM parcel_reclaims r ORDER BY id`)).rows.map(r => r.row as string);
  return out;
}
/** Each claim's farm as the server reads it (SEN-C-752: plots.ts farmFor joins a save stored by plot; a flat one reads as it is). */
const farms = async () => Object.fromEntries((await pool!.query('SELECT parcel_id, farm_state, farm_version FROM parcel_claims ORDER BY parcel_id')).rows
  .map(r => [r.parcel_id as string, { farm: farmFor(r.farm_state, r.parcel_id as string), version: r.farm_version as number }]));
const archives = async () => (await pool!.query('SELECT id, farm_state FROM parcel_reclaims ORDER BY id')).rows.map(r => r.farm_state);
const allRows = async () => (await pool!.query(`SELECT (SELECT coalesce(jsonb_agg(to_jsonb(c) ORDER BY parcel_id), '[]') FROM parcel_claims c)::text
  || (SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY id), '[]') FROM parcel_reclaims r)::text
  || (SELECT count(*) FROM parcel_farm_wipes)::text AS all`)).rows[0].all as string;
const actor = { operator: 'liu-bang', os_user: 'ops' };
const OPTS: WipeOptions = DEFAULT_WIPE_OPTIONS;

describe.skipIf(!DSN)('farm wipe (PostgreSQL)', () => {
  let app: FastifyInstance;
  let ada: { token: string; player: string };
  let bob: { token: string; player: string };
  let guest: { token: string; player: string };
  let database: string;

  /** Ada（邮箱账号）一份玩了很久、带衣柜的老档；Bob（邮箱账号）一份刚开垦的；一个游客的地块闲置收回了（存档在 parcel_reclaims）。
   * Ada 和 Bob 是好友，Ada 屏蔽、举报了游客，关了串门，有禁言、语音封禁、年龄回答、聊天条款。 */
  beforeEach(async () => {
    await truncateAll(pool!);
    clock = T0;
    app = await appFor();
    database = (await pool!.query('SELECT current_database() AS db')).rows[0].db as string;
    guest = await install(app); await claim(app, guest.token, C); await enterAndTill(app, guest.token);
    expect(await reclaimIdleParcels(new PgParcelStore(pool!), 30, T0 + 31 * DAY_MS)).toBe(1);
    clock = T0 + 31 * DAY_MS + 1000;
    ada = await register(app, 'Ada'); await claim(app, ada.token, A); await enterAndTill(app, ada.token);
    await setFarm(A.parcel_id, richFarm());
    bob = await register(app, 'Bob'); await claim(app, bob.token, B); await enterAndTill(app, bob.token);
    const q = (sql: string, params: unknown[]) => pool!.query(sql, params);
    await q('INSERT INTO parcel_friends (player_id, friend_id, created_at) VALUES ($1, $2, $3), ($2, $1, $3)', [ada.player, bob.player, clock]);
    await q('INSERT INTO parcel_blocks (blocker_id, blocked_id, created_at) VALUES ($1, $2, $3)', [ada.player, guest.player, clock]);
    await q(`INSERT INTO parcel_reports (reporter_id, target_id, reason, place, layer, created_at) VALUES ($1, $2, 'harassment', 'parcel', 0, $3)`, [ada.player, guest.player, clock]);
    await q('INSERT INTO parcel_visit_settings (player_id, allow_visits, updated_at) VALUES ($1, false, $2)', [ada.player, clock]);
    await q(`INSERT INTO parcel_chat_mutes (player_id, muted_until, reason, created_at, created_by) VALUES ($1, $2, 'test', $2, 'ops')`, [bob.player, clock]);
    await q(`INSERT INTO parcel_voice_bans (player_id, muted_until, reason, created_at, created_by) VALUES ($1, $2, 'test', $2, 'ops')`, [bob.player, clock]);
    await q('INSERT INTO parcel_age_answers (player_id, age_ok, answered_at) VALUES ($1, true, $2)', [ada.player, clock]);
    clock += 1000;
  });
  afterEach(async () => { await app.close(); });

  it('the dry run counts accounts, data and wardrobe pieces and writes nothing', async () => {
    const before = await allRows();
    const kept = await untouched();
    const plan = await planFarmWipe(pool!, OPTS, PRICES);
    expect(plan).toMatchObject({ database, generation: 1, counts: { parcel_claims: 2, parcel_reclaims: 1 },
      players: { players: 3, accounts: 2, guests: 1 }, wardrobe: { farms_with_parts: 1, parts: 2, outfits: 1, coins: 0 } });
    expect(plan.census.parcel_claims).toMatchObject({ farms: 2, level_up: 1, coins: 1234, buildings: 2, animals: 2, tilled: 3, kitchen_upgrades: 1,
      requests_done: 17, wardrobe_parts: 2, outfits: 1 });
    expect(plan.census.parcel_claims.fields.skills).toBe(1);
    expect(plan.census.parcel_reclaims).toMatchObject({ farms: 1, tilled: 1 });
    expect(await allRows()).toBe(before);
    expect(await untouched()).toEqual(kept);
    expect(await listWipeRuns(pool!)).toEqual([]);
  });

  it('backs up, then clears every farm to a new save, keeping claims, wardrobe, accounts and social data; players sign in to the new save', async () => {
    const kept = await untouched();
    const old = await farms();
    const claimedIds = await new PgParcelStore(pool!).claimedIds(COMMUNITY, 0);
    const text = await backupFarms(pool!, clock, OPTS);
    const backup = parseWipeBackup(text);
    expect(backup.header).toMatchObject({ format: WIPE_BACKUP_FORMAT, database, created_at: clock, keep_days: 30, expires_at: clock + 30 * DAY_MS,
      generation: 1, counts: { parcel_claims: 2, parcel_reclaims: 1 } });
    const done = await wipeFarms(pool!, { backupText: text, confirmDatabase: database, actor, options: OPTS, prices: PRICES, now });
    expect(done).toMatchObject({ generation: 1, counts: { parcel_claims: 2, parcel_reclaims: 1 }, backup_sha256: backup.header.sha256 });
    // R49's list is gone; the claim row, the wardrobe and a new generation stay.
    const after = await farms();
    const ada0 = old[A.parcel_id]!.farm as unknown as Record<string, unknown>;
    expect(after[A.parcel_id]).toEqual({ farm: { ...emptyFarm(), generation: 1, parts_bought: ada0.parts_bought, outfit: withEconomy(ada0 as never).outfit },
      version: old[A.parcel_id]!.version + 1 });
    expect(after[B.parcel_id]).toEqual({ farm: { ...emptyFarm(), generation: 1 }, version: old[B.parcel_id]!.version + 1 });
    expect(await archives()).toEqual([{ ...emptyFarm(), generation: 1 }]);
    expect(await untouched()).toEqual(kept);
    expect(await new PgParcelStore(pool!).claimedIds(COMMUNITY, 0)).toEqual(claimedIds);   // SEN-C-725's city sync reads the same claims
    const [run] = await listWipeRuns(pool!);
    expect(run).toMatchObject({ action: 'wipe', operator: 'liu-bang', os_user: 'ops', generation: 1, backup_sha256: backup.header.sha256,
      options: { backup: true, backup_days: 30, wardrobe: 'keep' }, counts: { tables: { parcel_claims: 2, parcel_reclaims: 1 }, players: { players: 3 } } });
    // Ada signs in again: the new save, her wardrobe, and the first entry's gift once more.
    const login = await app.inject({ method: 'POST', url: '/v1/auth/email/login', payload: { email: 'ada@example.com', password: 'correct horse' } });
    expect(login.statusCode).toBe(200);
    const mine = (await app.inject({ method: 'GET', url: '/v1/parcels/mine', headers: bearer(login.json().token) })).json().parcel;
    expect(mine.parcel_id).toBe(A.parcel_id);
    expect(mine.farm).toMatchObject({ generation: 1, level: 1, coins: 0, bag: {}, buildings: [], tilled: [], parts_bought: ada0.parts_bought });
    const entered = await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(login.json().token) });
    expect(entered.json()).toMatchObject({ granted: true, parcel: { farm: { generation: 1, bag: rules.welcome_gift } } });
    // A second wipe is the next generation.
    expect((await planFarmWipe(pool!, OPTS, PRICES)).generation).toBe(2);
  });

  it('refuses when the farms changed after the backup, the database is another or the backup was altered: nothing changes', async () => {
    const text = await backupFarms(pool!, clock, OPTS);
    const before = await allRows();
    const wipe = (backupText: string | null, confirmDatabase = database, options = OPTS) =>
      wipeFarms(pool!, { backupText, confirmDatabase, actor, options, prices: PRICES, now });
    await expect(wipe(text, 'another_db')).rejects.toThrow(/--confirm-database/);
    await expect(wipe(text.replace('"parcel_claims":2', '"parcel_claims":3'))).rejects.toThrow(FarmWipeError);
    await expect(wipe(null)).rejects.toThrow(/PARCEL_WIPE_BACKUP=1/);
    await expect(wipeFarms(pool!, { backupText: text, confirmDatabase: database, actor: { operator: '', os_user: null }, options: OPTS, prices: PRICES, now }))
      .rejects.toThrow(/--operator/);
    expect(await allRows()).toBe(before);
    expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(bob.token),
      payload: { base_version: 2, commands: [{ type: 'till', cell: '2,2' }] } })).statusCode).toBe(200);
    const changed = await allRows();
    expect(changed).not.toBe(before);
    await expect(wipe(text)).rejects.toThrow(/备份之后地块存档有变化/);
    expect(await allRows()).toBe(changed);
    // With the switch off the wipe runs without a backup, and the record says so.
    const off = { ...OPTS, backup: false };
    const done = await wipe(null, database, off);
    expect(done.backup_sha256).toBeNull();
    expect((await listWipeRuns(pool!))[0]).toMatchObject({ options: { backup: false }, backup_sha256: null });
  });

  it('refuses while bought second or third parcels exist (SEN-C-779): nothing changes', async () => {
    await new PgParcelStore(pool!).buyPlot(ada.player, { community_id: COMMUNITY, layer: 0, parcel_id: 'p-0009001', dataset_version: DATASET,
      center: { lat: 37.7, lng: -122.5 } }, home => ({ farm: home.farm, land: {} }), clock);
    const before = await allRows();
    await expect(wipeFarms(pool!, { backupText: null, confirmDatabase: database, actor, options: { ...OPTS, backup: false }, prices: PRICES, now }))
      .rejects.toThrow(/第二、三块地/);
    expect(await allRows()).toBe(before);
  });

  it('folds the wardrobe into coins when switched', async () => {
    const coins: WipeOptions = { ...OPTS, wardrobe: 'coins' };
    const plan = await planFarmWipe(pool!, coins, PRICES);
    expect(plan.wardrobe).toMatchObject({ farms_with_parts: 1, parts: 0, coins: PRICE + PRICE2, outfits: 0 });
    await wipeFarms(pool!, { backupText: await backupFarms(pool!, clock, coins), confirmDatabase: database, actor, options: coins, prices: PRICES, now });
    expect((await farms())[A.parcel_id]!.farm).toEqual({ ...emptyFarm(), generation: 1, coins: PRICE + PRICE2 });
  });

  it('restores every farm to before the wipe from the backup', async () => {
    const old = await farms();
    const oldArchives = await archives();
    const kept = await untouched();
    const text = await backupFarms(pool!, clock, OPTS);
    await wipeFarms(pool!, { backupText: text, confirmDatabase: database, actor, options: OPTS, prices: PRICES, now });
    const wiped = await farms();
    await expect(restoreFarms(pool!, { backupText: text, confirmDatabase: 'another_db', actor, now })).rejects.toThrow(/--confirm-database/);
    const r = await restoreFarms(pool!, { backupText: text, confirmDatabase: database, actor, now });
    expect(r).toMatchObject({ restored: 2, reinserted: 0, deleted_players: 0, conflicts: [], archives_restored: 1, archives_missing: 0, generation: 1 });
    const back = await farms();
    for (const id of Object.keys(old)) {
      expect(back[id]!.farm).toEqual(old[id]!.farm);
      expect(back[id]!.version).toBe(wiped[id]!.version + 1);   // versions only grow: a client holding the wiped version reloads
    }
    expect(await archives()).toEqual(oldArchives);
    expect(await untouched()).toEqual(kept);
    expect((await listWipeRuns(pool!)).map(run => run.action)).toEqual(['wipe', 'restore']);
  });

  it('restore leaves parcels claimed after the wipe alone, does not bring back deleted accounts, and refuses parcels now someone else\'s', async () => {
    const text = await backupFarms(pool!, clock, OPTS);
    await wipeFarms(pool!, { backupText: text, confirmDatabase: database, actor, options: OPTS, prices: PRICES, now });
    // After the wipe: a new player claims D; Bob gives up B (test servers) and Cy claims it; the guest's account is deleted.
    const dee = await register(app, 'Dee'); await claim(app, dee.token, D);
    await pool!.query('DELETE FROM parcel_claims WHERE parcel_id = $1', [B.parcel_id]);
    const cy = await register(app, 'Cy'); await claim(app, cy.token, B);
    await pool!.query('DELETE FROM players WHERE id = $1', [guest.player]);
    const before = await allRows();
    await expect(restoreFarms(pool!, { backupText: text, confirmDatabase: database, actor, now })).rejects.toThrow(/恢复不了/);
    expect(await allRows()).toBe(before);
    const r = await restoreFarms(pool!, { backupText: text, confirmDatabase: database, actor, skipConflicts: true, now });
    expect(r).toMatchObject({ restored: 1, reinserted: 0, archives_restored: 0, archives_missing: 1 });
    expect(r.conflicts).toEqual([`${COMMUNITY}/0/${B.parcel_id}（现在归另一个玩家）`]);
    const back = await farms();
    expect(back[A.parcel_id]!.farm).toMatchObject({ level: 4, coins: 1234 });
    expect(back[B.parcel_id]!.farm).not.toHaveProperty('generation');   // Cy's own new farm, untouched
    expect(back[D.parcel_id]!.farm).not.toHaveProperty('generation');
    // Bob lost B and has no parcel now: B is Cy's, so it stays a conflict; a parcel freed again would be put back for him.
    await pool!.query('DELETE FROM parcel_claims WHERE parcel_id = $1', [B.parcel_id]);
    const again = await restoreFarms(pool!, { backupText: text, confirmDatabase: database, actor, now });
    expect(again).toMatchObject({ restored: 1, reinserted: 1, conflicts: [] });
    expect((await farms())[B.parcel_id]!.farm).toMatchObject({ tilled: ['1,1'] });
  });

  it('runs from the command line: plan, backup to a new private file, verify, wipe, restore, runs', async () => {
    const out: string[] = [], err: string[] = [];
    let stdin = '';
    const io: FarmWipeIo = { pool: pool!, cwd: mkdtempSync(path.join(tmpdir(), 'farm-wipe-')), env: {}, stdoutIsTTY: true,
      stdout: t => { out.push(t); }, stderr: t => { err.push(t); }, readStdin: () => stdin, now, prices: () => PRICES };
    const run = async (...argv: string[]) => { out.length = 0; err.length = 0; return runFarmWipeCli(argv, io); };
    const before = await allRows();
    expect(await run('plan')).toBe(0);
    expect(out.join('')).toMatch(/演练，未写库.*换代号 1.*备份 开，留 30 天；衣柜 留着/);
    expect(out.join('')).toMatch(/受影响账号 3 个（有账号的 2、游客 1）/);
    expect(out.join('')).toMatch(/衣柜留着：1 份存档带回 2 件买过的部件，1 套穿搭/);
    expect(await allRows()).toBe(before);
    expect(await run('backup', '--out', '-')).toBe(2);   // never onto a terminal
    expect(await run('backup', '--out', 'b.txt')).toBe(0);
    const file = path.join(io.cwd, 'b.txt');
    expect(statSync(file).mode & 0o777).toBe(0o600);
    expect(await run('backup', '--out', 'b.txt')).toBe(2);   // no overwriting
    expect(await run('verify', '--backup', 'b.txt')).toBe(0);
    expect(out.join('')).toMatch(/备份核对通过.*换代号 1.*parcel_claims=2 parcel_reclaims=1/);
    expect(await run('wipe', '--backup', 'b.txt', '--confirm-database', database)).toBe(2);   // who runs it
    expect(await run('wipe', '--no-backup', '--confirm-database', database, '--operator', 'liu-bang')).toBe(2);   // the switch wants a backup
    expect(await run('wipe', '--backup', 'b.txt', '--confirm-database', 'nope', '--operator', 'liu-bang')).toBe(1);
    expect(await allRows()).toBe(before);
    expect(await run('wipe', '--backup', 'b.txt', '--confirm-database', database, '--operator', 'liu-bang')).toBe(0);
    expect(out.join('')).toMatch(/已清档并核对（运行记录 #\d+/);
    stdin = readFileSync(file, 'utf8');
    expect(await run('restore', '--backup', '-', '--confirm-database', database, '--operator', 'liu-bang')).toBe(0);
    expect(out.join('')).toMatch(/写回 2 块/);
    expect(await run('runs')).toBe(0);
    expect(out.map(l => JSON.parse(l).action)).toEqual(['wipe', 'restore']);
    io.env = { PARCEL_WIPE_WARDROBE: 'gift' };
    expect(await run('plan')).toBe(2);
  });
});
