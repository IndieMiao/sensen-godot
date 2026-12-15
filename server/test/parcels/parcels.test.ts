/**
 * 动态农场地块认领与地块内存档（C-31）。同一组 HTTP 场景跑内存与 PostgreSQL 两套存储；
 * 并发抢地、跨进程抢地、重启后读回只在真库上有意义，放在 PgStore 专属的 describe 里。
 */
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import pg from 'pg';
import { buildApp } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import type { Store } from '../../src/http/store.js';
import { newInstallKey } from '../../src/http/auth.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { plotFor } from '../../src/http/app.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelStore } from '../../src/parcels/store.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';
import { parcelReselectFromEnv } from '../../src/parcels/routes.js';
import { emptyFarm, NEVER, withEconomy, type ParcelFarmState } from '../../src/parcels/farm.js';
import { farmFor, saveFor, type FarmSave } from '../../src/parcels/plots.js';
import { emptyBoard, settleBoard } from '../../src/parcels/requests.js';
import { dayKey } from '../../src/parcels/energy.js';
import { periodOf, periodStart } from '../../src/parcels/regrow.js';
import { keyedRoll } from '../../src/parcels/rolls.js';
import { trapPool } from '../../src/parcels/processing.js';
import type { StarterZones } from '../../src/parcels/starter_zone.js';
import { castSeed, initialReel, pickFish, reelTier, stepReel } from '../../src/parcels/fishing.js';
import { emptyKitchen } from '../../src/parcels/kitchen.js';

const DSN = process.env.TEST_DATABASE_URL;
if (process.env.CI === '1' && !DSN) throw new Error('CI 下必须设置 TEST_DATABASE_URL');

const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const REGIONS = path.join(DEFAULT_CONTENT_DIR, 'regions.json');
/**
 * SEN-C-754（R6）：钓鱼、养殖要农场 2 级；SEN-C-776：牛棚蓝图 3 级。这里的用例走的是 1 级农场的老流程（到码头就钓、1 级盖的鸡舍
 * 能买鸡、领牛棚蓝图），规则里把这几处改回 1 级；开放等级和蓝图等级本身在 skills.test.ts、farm.test.ts、buildings_land.test.ts
 * 里测，农场升级见上面的 upgrade_farm 用例（用原样的规则）。
 */
const shipped = loadParcelRules(DEFAULT_CONTENT_DIR);
const rules = (() => {
  const r = structuredClone(shipped);
  r.skills!.list.fishing.open = 1;
  r.skills!.list.ranching.open = 1;
  r.economy.blueprints.barn = { min_level: 1 };
  // SEN-C-775: the animals open at farm Lv1 here, as a fresh farm reaches over HTTP; SEN-C-816: a house goes down empty, so the first
  // animal of each kind is free here, bought and placed (stock). The shipped opening levels, prices and farm Lv2's gift hen are
  // farm.test.ts's / livestock_buy.test.ts's / livestock_bag.test.ts's.
  for (const type of ['coop', 'barn', 'sheep_pen']) {
    delete r.buildings[type].livestock!.open;
    r.buildings[type].livestock!.buy!.first = { coins: 0, feed: 0 };
  }
  return r;
})();
/** SEN-C-816：给 building 号棚买 n 只（第一只这里免费）并放进去。 */
const stock = (building: number, n = 1) => Array.from({ length: n }, () => [{ type: 'buy_animal', building }, { type: 'place_animal', building }]).flat();
const DATASET = 'sf-dynamic-farm-20261118-r4';
const T0 = Date.UTC(2026, 10, 23, 4);
/** 旧金山一带的两块地，坐标是 GeoJSON 顺序 [lng, lat]。 */
const A = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
const B = { parcel_id: 'p-3512002', center: [-122.4180, 37.7752] };
const FAR = { parcel_id: 'p-0001001', center: [-122.5100, 37.7000] };
/** C-297：码头上一处能钓的位置（dynamic_farm.json fishing.pier）；SEN-C-796：在 1 级的码头钓点。 */
const SPOT: [number, number] = [2.21, 6.3];

let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 20 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

type Stores = { store: Store; parcels: ParcelStore };
const makers: [string, boolean, (now: () => number) => Stores][] = [
  ['MemoryStore', true, now => {
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now, contentVersion: CV });
    return { store, parcels: new MemoryParcelStore(id => store.displayNameOf(id)) };
  }],
  ['PgStore', Boolean(DSN), now => ({
    store: new PgStore({ pool: pool!, content, contentVersion: CV, timezone: () => 'America/Los_Angeles', plot: plotFor(content), now }),
    parcels: new PgParcelStore(pool!),
  })],
];

const bearer = (token: string) => ({ authorization: `Bearer ${token}` });
let clock = T0;
const appFor = (stores: Stores, opts: { reselect?: boolean; guestWrites?: boolean; starterZones?: StarterZones; rules?: typeof rules } = {}) => buildApp({
  store: stores.store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
  regionsFile: REGIONS, pepper: 'test-pepper', now: () => clock, realtimeEnabled: false, guestWrites: opts.guestWrites,
  parcels: { store: stores.parcels, rules: opts.rules ?? rules, reselect: opts.reselect ?? false, starterZones: opts.starterZones },
});
/** C-130 起步区：A、B 在区内（清单里的中心点与客户端报的不同，认领应存清单里的），FAR 在区外。
 * C-143：SMALL 在区内但太小（too_small），不能认领。 */
const SMALL = { parcel_id: 'p-3512003', center: [-122.4170, 37.7755] };
const ZONE_CENTER_A: [number, number] = [-122.41941, 37.77491];
const zones = (enabled = true): StarterZones => ({ enabled, zones: [{
  id: 'test-zone', community_id: 'sf', name: 'Test', dataset_version: DATASET,
  boundary: [[-122.43, 37.77], [-122.41, 37.77], [-122.41, 37.78], [-122.43, 37.78], [-122.43, 37.77]],
  center: [-122.42, 37.775], zoom: 17, min_core_cells: 400,
  parcels: new Map([[A.parcel_id, ZONE_CENTER_A], [B.parcel_id, [B.center[0], B.center[1]]], [SMALL.parcel_id, [SMALL.center[0], SMALL.center[1]]]]),
  too_small: new Set([SMALL.parcel_id]),
}] });

/** 带昵称的邮箱账号。 */
async function account(app: FastifyInstance, name: string): Promise<string> {
  const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
    payload: { email: `${name.toLowerCase()}@example.com`, password: 'correct horse', display_name: name } });
  expect(res.statusCode).toBe(201);
  return res.json().token;
}
/** 每个游客来自不同的网络：同一网络每小时只能新建 10 个匿名玩家（C-100），这里的并发场景要更多。 */
let guestNetwork = 0;
async function guest(app: FastifyInstance): Promise<string> {
  const res = await app.inject({ method: 'POST', url: '/v1/auth/anonymous', remoteAddress: `198.51.${(++guestNetwork >> 8) & 255}.${guestNetwork & 255}`,
    payload: { install_key: newInstallKey() } });
  return res.json().token;
}
const claim = (app: FastifyInstance, token: string, parcel: { parcel_id: string; center: number[] }, dataset = DATASET) =>
  app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: dataset, ...parcel } });
const mine = async (app: FastifyInstance, token: string) =>
  (await app.inject({ method: 'GET', url: '/v1/parcels/mine', headers: bearer(token) })).json().parcel;
const enter = (app: FastifyInstance, token: string) =>
  app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) });
const R6 = 'sf-dynamic-farm-20261124-r6';
/** C-136：带上这次打开农场用的数据集进入（新客户端）。 */
const enterAs = (app: FastifyInstance, token: string, dataset_version: unknown) =>
  app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token), payload: { dataset_version } });
/** C-151：井放在这里（建筑 2，小屋之后），打水并浇 cells。 */
const WELL = { type: 'place_building', building: 'well', x: 20, y: 20, rotation: 0 };
const wet = (well: number, ...cells: string[]) => [{ type: 'draw_water', building: well }, ...cells.map(cell => ({ type: 'water', cell }))];
/** r4 上认领、进入，盖房和井、清障碍、开垦三格、种两颗（一颗熟一颗没熟）、卖一次、采一棵树；返回此时的地块。 */
async function r4Farm(app: FastifyInstance, token: string, parcel = A) {
  await claim(app, token, parcel);
  await enter(app, token);
  await command(app, token, 1, [{ type: 'place_house', x: 9, y: 9 }, WELL, { type: 'clear_obstacle', cell: '3,3' }, { type: 'till', cell: '1,1' },
    { type: 'till', cell: '2,1' }, { type: 'till', cell: '3,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }, ...wet(2, '1,1')]);
  clock = T0 + 60_000;
  await command(app, token, 2, [{ type: 'harvest', cell: '1,1' }, { type: 'sell', item: 'crop_carrot', count: 1 },
    { type: 'sow', cell: '1,1', crop: 'crop_carrot' }, { type: 'gather', object: `${parcel.parcel_id}:outer-groves-v2:wild_pz_tree_20:41,7:0` }]);
  clock = T0 + 90_000;
  const res = await command(app, token, 3, [{ type: 'sow', cell: '2,1', crop: 'crop_carrot' }]);
  expect(res.statusCode).toBe(200);
  const farm = res.json().parcel;
  // SEN-C-776: the well took 2 of the gift's 10 Timber and 4 of its 8 Stone; the tree gave 2 Timber.
  expect(farm).toMatchObject({ dataset_version: DATASET, farm_version: 4, farm: { coins: 12, sales: 1, bag: { hoe_starter: 1, wood: 10, stone: 4, pail: 1 } } });
  expect(Object.keys(farm.farm.crops)).toEqual(['1,1', '2,1']);
  return farm;
}
/**
 * 换到 r6 之后应有的样子：格子上的清空，每棵作物退一颗种子、每栋建筑退它花的（SEN-C-776：井的 2 木 4 石，小屋不要钱），
 * 其余（水桶和桶里的水）不动。
 */
const rebased = (before: { farm: Record<string, unknown> }) => {
  // C-307: the empty-since times of tilled cells (idle) go with the cells.
  const { idle: _idle, ...farm } = before.farm;
  return { ...farm, buildings: [], house: null, cleared: [], tilled: [], crops: {}, gathered: {},
    bag: { hoe_starter: 1, wood: 12, stone: 8, pail: 1, seed_carrot: 2 } };
};
/** C-307：认领在 at 的新地的刷新进度：从现在的时段算起，认领 72 小时后开始的第一个时段起才冒新东西。 */
const freshRegrow = (at: number) => {
  const grace = at + rules.regrow!.claim_grace_hours * 3_600_000;
  const from = periodOf(rules, grace) + (periodStart(rules, periodOf(rules, grace)) < grace ? 1 : 0);
  return { at: periodOf(rules, at), from };
};
/** SEN-C-776（R25）：锄头、3 颗胡萝卜种子，加井和鸡舍各一座的木石（蓝图开局就有，不是物品）。 */
const GIFT = { hoe_starter: 1, seed_carrot: 3, wood: 10, stone: 8 };
/** C-151 的一次性补发：水桶（SEN-C-776 起井的蓝图不是物品）。 */
const WATERING = { pail: 1 };
/** 首次进入后的背包：赠品加补发。 */
const FIRST_BAG = { ...GIFT, ...WATERING };
const command = (app: FastifyInstance, token: string, base_version: number, commands: object[]) =>
  app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token), payload: { base_version, commands } });
/** 认领、进入、种两颗萝卜、盖井浇水并在 60 秒后收获；返回此时的 farm_version，时钟停在 T0 + 60 s。 */
async function withCarrots(app: FastifyInstance, token: string, parcel: { parcel_id: string; center: number[] }): Promise<number> {
  await claim(app, token, parcel);
  await enter(app, token);
  expect((await command(app, token, 1, [{ type: 'till', cell: '1,1' }, { type: 'till', cell: '2,1' },
    { type: 'sow', cell: '1,1', crop: 'crop_carrot' }, { type: 'sow', cell: '2,1', crop: 'crop_carrot' }, WELL, ...wet(1, '1,1', '2,1')])).statusCode).toBe(200);
  clock = T0 + 60_000;
  const res = await command(app, token, 2, [{ type: 'harvest', cell: '1,1' }, { type: 'harvest', cell: '2,1' }]);
  expect(res.json().parcel.farm.bag.crop_carrot).toBe(2);
  return 3;
}
const owners = (app: FastifyInstance, token: string, query: string) =>
  app.inject({ method: 'GET', url: `/v1/parcels?dataset_version=${DATASET}&${query}`, headers: bearer(token) });

for (const [name, enabled, makeStores] of makers) {
  describe.skipIf(!enabled)(`${name}: dynamic farm parcels`, () => {
    let stores: Stores;
    let app: FastifyInstance;
    beforeEach(async () => {
      if (pool) await truncateAll(pool);
      clock = T0;
      stores = makeStores(() => clock);
      app = await appFor(stores);
    });
    afterEach(async () => { await app.close(); });

    it('claims one free parcel with an empty farm; a retry of the same claim answers the same parcel', async () => {
      const ada = await account(app, 'Ada');
      expect(await mine(app, ada)).toBeNull();
      const res = await claim(app, ada, A);
      expect(res.statusCode).toBe(201);
      expect(res.json().parcel).toEqual({ community_id: 'sf', layer: 0, parcel_id: A.parcel_id, dataset_version: DATASET,
        center: A.center, claimed_at: T0, farm_version: 0, farm: { ...emptyFarm(), energy: { value: 200, at: T0, rested_on: null }, regrow: freshRegrow(T0) } });
      const again = await claim(app, ada, A);
      expect(again.statusCode).toBe(200);
      expect(again.json().parcel).toEqual(res.json().parcel);
      expect(await mine(app, ada)).toEqual(res.json().parcel);
    });

    it('one player can claim only one parcel', async () => {
      const ada = await account(app, 'Ada');
      expect((await claim(app, ada, A)).statusCode).toBe(201);
      const second = await claim(app, ada, B);
      expect(second.statusCode).toBe(409);
      expect(second.json()).toMatchObject({ code: 'ALREADY_CLAIMED', parcel: { parcel_id: A.parcel_id } });
      expect((await mine(app, ada)).parcel_id).toBe(A.parcel_id);
      const bob = await account(app, 'Bob');
      expect((await claim(app, bob, B)).statusCode).toBe(201);
    });

    it('a claimed parcel cannot be claimed by anyone else', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      expect((await claim(app, ada, A)).statusCode).toBe(201);
      const res = await claim(app, bob, A);
      expect(res.statusCode).toBe(409);
      expect(res.json().code).toBe('PARCEL_TAKEN');
      expect(await mine(app, bob)).toBeNull();
      expect((await mine(app, ada)).parcel_id).toBe(A.parcel_id);
    });

    it('two simultaneous claims of the same parcel: exactly one wins', async () => {
      const tokens = await Promise.all(['Ada', 'Bob', 'Cy', 'Dee', 'Eve', 'Fay'].map(n => account(app, n)));
      const results = await Promise.all(tokens.map(t => claim(app, t, A)));
      expect(results.filter(r => r.statusCode === 201)).toHaveLength(1);
      expect(results.filter(r => r.statusCode === 409).map(r => r.json().code)).toEqual(Array(5).fill('PARCEL_TAKEN'));
      const owned = await Promise.all(tokens.map(t => mine(app, t)));
      expect(owned.filter(Boolean)).toHaveLength(1);
    });

    it('guests read but cannot claim unless the server allows guest writes', async () => {
      const g = await guest(app);
      expect(await mine(app, g)).toBeNull();
      expect((await claim(app, g, A)).json().code).toBe('LOGIN_REQUIRED');
      const open = await appFor(stores, { guestWrites: true });
      try {
        expect((await claim(open, await guest(open), A)).statusCode).toBe(201);
      } finally { await open.close(); }
    });

    it('validates the claim body and the dataset', async () => {
      const ada = await account(app, 'Ada');
      expect((await claim(app, ada, { parcel_id: '3512001', center: A.center })).statusCode).toBe(400);
      expect((await claim(app, ada, { parcel_id: 'p-1;drop', center: A.center })).statusCode).toBe(400);
      expect((await claim(app, ada, { parcel_id: A.parcel_id, center: [37.7, -122.4, 1] })).statusCode).toBe(400);
      expect((await claim(app, ada, { parcel_id: A.parcel_id, center: [-122.4, 91] })).statusCode).toBe(400);
      const unknown = await claim(app, ada, A, 'other-dataset');
      expect(unknown.statusCode).toBe(422);
      expect(unknown.json().code).toBe('UNKNOWN_DATASET');
      expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', payload: { dataset_version: DATASET, ...A } })).statusCode).toBe(401);
      expect(await mine(app, ada)).toBeNull();
    });

    it('answers who owns parcels by id list and by map area, with the other owner’s nickname', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      await claim(app, ada, A);
      await claim(app, bob, FAR);
      const byIds = await owners(app, bob, `ids=${A.parcel_id},${B.parcel_id},${FAR.parcel_id}`);
      expect(byIds.statusCode).toBe(200);
      expect(byIds.json()).toMatchObject({ dataset_version: DATASET, community_id: 'sf', layer: 0, parcels: [
        { parcel_id: A.parcel_id, owner: 'other', nickname: 'Ada' },
        { parcel_id: B.parcel_id, owner: 'none', nickname: null },
        { parcel_id: FAR.parcel_id, owner: 'mine', nickname: 'Bob' },
      ] });
      // Around A and B only: FAR is outside the box.
      const area = await owners(app, bob, 'bbox=-122.43,37.77,-122.41,37.78');
      expect(area.json()).toMatchObject({ parcels: [{ parcel_id: A.parcel_id, owner: 'other', nickname: 'Ada' }], truncated: false });
      expect((await owners(app, ada, 'bbox=-122.6,37.6,-122.3,37.9')).statusCode).toBe(400);   // wider than the cap
      expect((await owners(app, ada, 'bbox=-122.41,37.77,-122.43,37.78')).statusCode).toBe(400);  // west > east
      expect((await owners(app, ada, `ids=${A.parcel_id}&bbox=-122.43,37.77,-122.41,37.78`)).statusCode).toBe(400);
      expect((await owners(app, ada, 'ids=bad')).statusCode).toBe(400);
      expect((await app.inject({ method: 'GET', url: `/v1/parcels?dataset_version=x&ids=${A.parcel_id}`, headers: bearer(ada) })).statusCode).toBe(422);
      expect((await app.inject({ method: 'GET', url: `/v1/parcels?dataset_version=${DATASET}&ids=${A.parcel_id}` })).statusCode).toBe(401);
      // SEN-C-725: the export for the city's 3D buildings lists the same claims, ids only, sorted.
      expect(await stores.parcels.claimedIds('sf', 0)).toEqual([FAR.parcel_id, A.parcel_id]);
      expect(await stores.parcels.claimedIds('sf', 1)).toEqual([]);
    });

    it('C-342: after the owner deletes the account, the parcel shows as unclaimed with no nickname and can be claimed again', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      expect((await claim(app, ada, A)).statusCode).toBe(201);
      expect((await enter(app, ada)).statusCode).toBe(200);
      const area = 'bbox=-122.43,37.77,-122.41,37.78';
      expect((await owners(app, bob, `ids=${A.parcel_id}`)).json().parcels).toEqual([{ parcel_id: A.parcel_id, owner: 'other', nickname: 'Ada' }]);
      expect((await owners(app, bob, area)).json().parcels).toMatchObject([{ parcel_id: A.parcel_id, owner: 'other', nickname: 'Ada' }]);
      const gone = await app.inject({ method: 'DELETE', url: '/v1/users/me', headers: bearer(ada), payload: { password: 'correct horse' } });
      expect(gone.statusCode).toBe(200);
      expect(gone.json()).toMatchObject({ ok: true, deleted: true });
      // Neither "claimed" nor the deleted owner's nickname or farm on anyone else's map.
      expect((await owners(app, bob, `ids=${A.parcel_id}`)).json().parcels).toEqual([{ parcel_id: A.parcel_id, owner: 'none', nickname: null }]);
      const after = (await owners(app, bob, area)).json();
      expect(after.parcels).toEqual([]);
      expect(JSON.stringify(after)).not.toContain('Ada');
      expect(await stores.parcels.claimedIds('sf', 0)).toEqual([]);
      // Free again: someone else can claim it, and the same email signs up to a fresh account without a parcel.
      expect((await claim(app, bob, A)).statusCode).toBe(201);
      const again = await account(app, 'Ada');
      expect(await mine(app, again)).toBeNull();
      expect((await owners(app, again, `ids=${A.parcel_id}`)).json().parcels).toEqual([{ parcel_id: A.parcel_id, owner: 'other', nickname: 'Bob' }]);
    });

    it('C-307: enter stores the yard map named with this dataset and settles; refreshes come in time and are cleared; bad maps 400', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      const yard = { v: 1, core: Array.from({ length: 20 }, (_, y) => [y, 0, 40]), keep: [[0, 19, 3], [1, 19, 3]], props: [[3, 3, 1, 0, 'weed']] };
      const enterWith = (payload: object) => app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(ada), payload });
      expect((await enterWith({ yard })).statusCode).toBe(400);   // a map without the dataset it is for
      expect((await enterWith({ dataset_version: DATASET, yard: { ...yard, v: 2 } })).statusCode).toBe(400);
      const first = await enterWith({ dataset_version: DATASET, yard });
      expect(first.statusCode).toBe(200);
      expect(first.json().parcel.farm).toMatchObject({ yard, regrow: freshRegrow(T0) });
      const version = first.json().parcel.farm_version;
      // The same map again writes nothing; a map for a dataset the claim is not on is not taken.
      expect((await enterWith({ dataset_version: DATASET, yard })).json().parcel.farm_version).toBe(version);
      const other = { ...yard, props: [] };
      expect((await enterWith({ dataset_version: 'sf-somewhere-else', yard: other })).json().parcel).toMatchObject({ farm_version: version, farm: { yard } });
      // New land: nothing in the first three days; then the read shows what has come up and the next entry writes it.
      clock = T0 + 3 * 86_400_000 - 60_000;
      expect((await mine(app, ada)).farm.wild).toBeUndefined();
      clock = T0 + 5 * 86_400_000;
      const read = await mine(app, ada);
      expect(read.farm_version).toBe(version);
      const wild = read.farm.wild as Record<string, { k: string; at: number }>;
      expect(Object.keys(wild).length).toBeGreaterThan(0);
      const entered = await enterWith({ dataset_version: DATASET, yard });
      expect(entered.json().parcel).toMatchObject({ farm_version: version + 1, farm: { wild } });
      const [cell, w] = Object.entries(wild)[0];
      const cleared = await command(app, ada, version + 1, [{ type: 'clear_wild', cell, kind: w.k }]);
      expect(cleared.statusCode).toBe(200);
      expect(cleared.json().parcel.farm.wild[cell]).toBeUndefined();
      expect((await command(app, ada, version + 2, [{ type: 'clear_wild', cell, kind: w.k }])).json()).toMatchObject({ code: 'NO_WILD' });
    });

    it('C-312: the map-area answer adds a slim mini per claimed parcel (tier, main buildings); old fields and the id answer are unchanged', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      await r4Farm(app, ada);   // cottage at 9,9, a well, 3 tilled cells, crops, a coop blueprint in the bag
      expect((await command(app, ada, 4, [{ type: 'place_building', building: 'coop', x: 30, y: 2, rotation: 1 }])).statusCode).toBe(200);
      await claim(app, bob, B);
      const area = (await owners(app, bob, 'bbox=-122.43,37.77,-122.41,37.78')).json();
      // Old clients read parcel_id / owner / nickname / truncated exactly as before; mini is the only new key.
      expect(area).toEqual({ dataset_version: DATASET, community_id: 'sf', layer: 0, truncated: false, server_time: clock, parcels: [
        { parcel_id: A.parcel_id, owner: 'other', nickname: 'Ada', mini: { tier: 1, buildings: [['cottage', 10.5, 10.5, 0], ['coop', 32.5, 5.5, 1]] } },
        { parcel_id: B.parcel_id, owner: 'mine', nickname: 'Bob', mini: { tier: 1, buildings: [] } },
      ] });
      // No well, crops, tilled cells, bag or coins of someone else's farm; the field stays small.
      expect(JSON.stringify(area.parcels[0])).not.toMatch(/well|crop|tilled|bag|coins|seed/);
      expect(Buffer.byteLength(JSON.stringify(area.parcels[0].mini))).toBeLessThanOrEqual(200);
      // Ada tills more: 9 cells is tier 2, 36 is tier 3 (map_mini.tier_min_tilled).
      const cells = (from: number, n: number) => Array.from({ length: n }, (_, i) => ({ type: 'till', cell: `${(from + i) % 20},${12 + Math.floor((from + i) / 20)}` }));
      expect((await command(app, ada, 5, cells(0, 6))).statusCode).toBe(200);
      expect((await owners(app, bob, 'bbox=-122.43,37.77,-122.41,37.78')).json().parcels[0].mini.tier).toBe(2);
      clock += 3_600_000 * 24;
      expect((await command(app, ada, 6, cells(6, 27))).statusCode).toBe(200);
      expect((await owners(app, bob, 'bbox=-122.43,37.77,-122.41,37.78')).json().parcels[0].mini.tier).toBe(3);
      // The id answer is as before.
      expect((await owners(app, bob, `ids=${A.parcel_id}`)).json().parcels).toEqual([{ parcel_id: A.parcel_id, owner: 'other', nickname: 'Ada' }]);
      // Asked about a newer dataset of the same community: the save is still on r4's grid, so the mini names r4.
      const r6 = (await app.inject({ method: 'GET', url: `/v1/parcels?dataset_version=${R6}&bbox=-122.43,37.77,-122.41,37.78`, headers: bearer(bob) })).json();
      expect(r6.parcels[1].mini).toEqual({ tier: 1, buildings: [], dataset_version: DATASET });
    });

    it('first entry gives 1 hoe, 3 carrot seeds and 1 house blueprint once; re-entry and retries give nothing', async () => {
      const ada = await account(app, 'Ada');
      expect((await enter(app, ada)).json().code).toBe('NO_PARCEL');
      await claim(app, ada, A);
      expect((await mine(app, ada)).farm.bag).toEqual({});
      const first = await enter(app, ada);
      expect(first.statusCode).toBe(200);
      // C-151: the well blueprint and the pail come with it, in the same write, and gift names all of it.
      expect(first.json()).toMatchObject({ granted: true, gift: FIRST_BAG, parcel: { farm_version: 1, farm: { bag: FIRST_BAG, welcomed_at: T0, grants: { watering: T0 } } } });
      clock = T0 + 1000;
      const again = await enter(app, ada);
      expect(again.json()).toMatchObject({ granted: false, gift: {}, parcel: { farm_version: 1, farm: { bag: FIRST_BAG, welcomed_at: T0 } } });
      // A lost response retried many times at once still grants nothing more.
      const retries = await Promise.all(Array.from({ length: 5 }, () => enter(app, ada)));
      expect(retries.map(r => r.json().granted)).toEqual(Array(5).fill(false));
      // Spending the gift and entering again does not refill it.
      await command(app, ada, 1, [{ type: 'place_house', x: 9, y: 9 }, WELL, { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }]);
      // SEN-C-776: the well took 2 Timber and 4 Stone of the gift's.
      expect((await enter(app, ada)).json()).toMatchObject({ granted: false, gift: {}, parcel: { farm_version: 2, farm: { bag: { hoe_starter: 1, seed_carrot: 2, pail: 1, wood: 8, stone: 4 } } } });
      // Re-claiming the same parcel (a retry) does not reset the farm either.
      expect((await claim(app, ada, A)).json().parcel.farm.bag).toEqual({ hoe_starter: 1, seed_carrot: 2, pail: 1, wood: 8, stone: 4 });
    });

    it('simultaneous first entries grant the gift exactly once', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      const results = await Promise.all(Array.from({ length: 6 }, () => enter(app, ada)));
      expect(results.filter(r => r.json().granted)).toHaveLength(1);
      expect(results.filter(r => Object.keys(r.json().gift).length)).toHaveLength(1);
      expect(await mine(app, ada)).toMatchObject({ farm_version: 1, farm: { bag: FIRST_BAG } });
    });

    it('C-151 a farm from before watering gets the well blueprint and the pail on its next entry, once, even entered many times at once', async () => {
      // The same stores served first by a server whose rules have no grants yet (0.4.4), then by the 0.4.5 one.
      const old = await appFor(stores, { rules: { ...rules, grants: {} } });
      const ada = await account(old, 'Ada');
      await claim(old, ada, A);
      expect((await enter(old, ada)).json()).toMatchObject({ granted: true, gift: GIFT, parcel: { farm_version: 1, farm: { bag: GIFT, grants: {} } } });
      await command(old, ada, 1, [{ type: 'place_house', x: 9, y: 9 }, { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }]);
      await old.close();
      clock = T0 + 86_400_000;
      const results = await Promise.all(Array.from({ length: 5 }, () => enter(app, ada)));
      expect(results.map(r => r.json().granted)).toEqual(Array(5).fill(false));
      expect(results.filter(r => Object.keys(r.json().gift).length).map(r => r.json().gift)).toEqual([WATERING]);
      expect(await mine(app, ada)).toMatchObject({ farm_version: 3, farm: { bag: { hoe_starter: 1, seed_carrot: 2, wood: 10, stone: 8, ...WATERING }, grants: { watering: clock } } });
      // The well built and entered again: nothing more.
      await command(app, ada, 3, [WELL]);
      expect((await enter(app, ada)).json()).toMatchObject({ gift: {}, parcel: { farm_version: 4, farm: { bag: { hoe_starter: 1, seed_carrot: 2, pail: 1, wood: 8, stone: 4 } } } });
    });

    it('C-209 an 8×6 barn built before its cutout reads as taken down and given back; the next entry writes that once; the 11×6 goes down where it stood', async () => {
      // Built and fed under C-192's rules (8×6, no cutout, 2 carrots a feeding before C-231, no coins for the building itself); the blueprint
      // (an item then: SEN-C-776 reads it as claimed), materials and carrots come as a one-off grant there.
      const { cutouts: _cutouts, coins: _coins, ...barn } = rules.buildings.barn;
      const old = await appFor(stores, { rules: { ...rules, buildings: { ...rules.buildings, barn: { ...barn, width: 8,
        livestock: { ...barn.livestock!, feed: 'crop_carrot', feed_amount: 2 } } },
        grants: { ...rules.grants, c192: { blueprint_barn: 1, wood: 20, stone: 10, crop_carrot: 2 } } } });
      const ada = await account(old, 'Ada');
      await claim(old, ada, A);
      await enter(old, ada);
      expect((await command(old, ada, 1, [{ type: 'place_building', building: 'barn', x: 20, y: 20, rotation: 0 }, ...stock(1),
        { type: 'feed', building: 1 }])).statusCode).toBe(200);
      expect((await mine(old, ada)).farm).toMatchObject({ buildings: [{ type: 'barn', width: 8 }], drops: [{ id: 1, item: 'milk' }] });
      await old.close();
      const read = await mine(app, ada);
      // SEN-C-776: taken down, the first barn's price comes back (600 coins, 20 Timber, 10 Stone); the blueprint stays claimed.
      expect(read).toMatchObject({ farm_version: 2, farm: { buildings: [], drops: [], drop_seq: 1, coins: 600, blueprints_claimed: { barn: 0 },
        bag: { ...FIRST_BAG, wood: 30, stone: 18, milk: 1 } } });
      const results = await Promise.all(Array.from({ length: 4 }, () => enter(app, ada)));
      expect(results.map(r => [r.json().gift, r.json().parcel.farm.bag])).toEqual(Array(4).fill([{}, read.farm.bag]));
      expect(await mine(app, ada)).toEqual({ ...read, farm_version: 3 });
      const placed = await command(app, ada, 3, [{ type: 'place_building', building: 'barn', x: 20, y: 20, rotation: 0 }]);
      expect(placed.json().parcel).toMatchObject({ farm_version: 4, farm: { buildings: [{ id: 1, type: 'barn', width: 11, cutouts: [[0, 0, 2, 2]] }],
        coins: 0, bag: { ...FIRST_BAG, milk: 1 } } });
      expect((await enter(app, ada)).json().parcel.farm_version).toBe(4);
    });

    it('C-231 a 0.4.6 save with a barn gets 10 corn on its first 0.4.7 entry, once even entered many times at once; its carrot-fed milk comes as due', async () => {
      // The same stores served first by 0.4.6 rules (carrot only, cows eat 2 carrots, no barn grant; the barn and its materials as a
      // one-off grant there), then by the shipped 0.4.7 ones.
      const { crop_carrot } = rules.crops;
      const c046 = { ...rules, crops: { crop_carrot }, building_grants: undefined,
        // 0.4.6 barns came with two cows (before SEN-C-600); the building took no coins (its blueprint was sold, SEN-C-776 folds that in).
        // SEN-C-816: a barn goes down empty here; its two cows are bought free and placed.
        buildings: { ...rules.buildings, barn: { ...rules.buildings.barn, coins: 0, livestock: { ...rules.buildings.barn.livestock!, feed: 'crop_carrot', feed_amount: 2,
          produce_seconds: 900, buy: { ...rules.buildings.barn.livestock!.buy!, batches: [{ to: 2, coins: 0, feed: 0 }, ...rules.buildings.barn.livestock!.buy!.batches] } } } },
        grants: { ...rules.grants, c046: { blueprint_barn: 1, wood: 20, stone: 10, crop_carrot: 3 } } };
      const old = await appFor(stores, { rules: c046 });
      const ada = await account(old, 'Ada');
      const bob = await account(old, 'Bob');
      await claim(old, ada, A);
      await claim(old, bob, B);
      await enter(old, ada);
      await enter(old, bob);
      const fed = await command(old, ada, 1, [{ type: 'place_building', building: 'barn', x: 20, y: 20, rotation: 0 }, ...stock(1, 2), { type: 'feed', building: 1 }]);
      expect(fed.statusCode).toBe(200);
      const milk = fed.json().parcel.farm.drops;
      expect(milk).toEqual([expect.objectContaining({ id: 1, item: 'milk', ready_at: T0 + 900_000 })]);
      await old.close();
      // 0.4.7: Ada (a barn) gets the corn once; Bob (no barn) gets nothing, noted so that a later barn brings none either.
      clock = T0 + 60_000;
      const results = await Promise.all(Array.from({ length: 5 }, () => enter(app, ada)));
      expect(results.filter(r => Object.keys(r.json().gift).length).map(r => r.json().gift)).toEqual([{ crop_corn: 10 }]);
      const read = await mine(app, ada);
      expect(read).toMatchObject({ farm_version: 3, farm: { drops: milk, grants: { barn_corn: T0 + 60_000 } } });
      expect(read.farm.bag).toMatchObject({ crop_carrot: 1, crop_corn: 10 });
      expect((await enter(app, bob)).json()).toMatchObject({ gift: {}, parcel: { farm_version: 2, farm: { grants: { barn_corn: T0 + 60_000 } } } });
      expect((await enter(app, bob)).json().parcel.farm_version).toBe(2);
      // The other cow eats 5 of the corn (the carrot stays); the milk fed with carrots under 0.4.6 is picked up as due, not before.
      const corn = await command(app, ada, 3, [{ type: 'feed', building: 1 }]);
      expect(corn.json().parcel.farm.bag).toMatchObject({ crop_carrot: 1, crop_corn: 5 });
      expect((await command(app, ada, 4, [{ type: 'pick_up', drop: 1 }])).json()).toMatchObject({ code: 'NOT_READY', detail: { ready_at: T0 + 900_000 } });
      clock = T0 + 900_000;
      const picked = await command(app, ada, 4, [{ type: 'pick_up', drop: 1 }]);
      expect(picked.statusCode).toBe(200);
      expect(picked.json().parcel.farm.bag).toMatchObject({ milk: 1, crop_carrot: 1, crop_corn: 5 });
    });

    it('C-136 an r4 claim entered by an r6 client moves to r6 once: cells cleared, crops back as seeds, house back as its blueprint', async () => {
      const ada = await account(app, 'Ada');
      const before = await r4Farm(app, ada);
      clock = T0 + 100_000;
      const res = await enterAs(app, ada, R6);
      expect(res.statusCode).toBe(200);
      expect(res.json()).toMatchObject({ granted: false, parcel: { parcel_id: A.parcel_id, community_id: 'sf', dataset_version: R6, farm_version: 5,
        center: A.center, claimed_at: T0 } });
      expect(res.json().parcel.farm).toEqual(rebased(before));
      expect(await mine(app, ada)).toEqual(res.json().parcel);
      // Retries, many at once, and the old client: nothing moves again and nothing more is given back.
      const again = await Promise.all([...Array.from({ length: 5 }, () => enterAs(app, ada, R6)), enter(app, ada)]);
      expect(again.map(r => [r.statusCode, r.json().parcel.farm_version, r.json().parcel.dataset_version])).toEqual(Array(6).fill([200, 5, R6]));
      expect((await mine(app, ada)).farm).toEqual(rebased(before));
      // Never back to r4: the claim stays on r6.
      expect((await enterAs(app, ada, DATASET)).json().parcel).toMatchObject({ dataset_version: R6, farm_version: 5 });
      // The owner and the map still see the same parcel; play goes on on the new cells.
      expect((await owners(app, ada, `ids=${A.parcel_id}`)).json().parcels[0].owner).toBe('mine');
      expect((await command(app, ada, 5, [{ type: 'place_house', x: 2, y: 2 }, { ...WELL, x: 6, y: 2 }, { type: 'till', cell: '9,9' }, { type: 'sow', cell: '9,9', crop: 'crop_carrot' }])).statusCode).toBe(200);
      // A command based on the version before the move is refused, not applied to the new cells.
      expect((await command(app, ada, 4, [{ type: 'till', cell: '4,4' }])).statusCode).toBe(409);
    });

    it('C-136 without the field, with an unknown, older or same dataset the claim and its farm stay as they are', async () => {
      const ada = await account(app, 'Ada');
      const before = await r4Farm(app, ada);
      for (const res of [await enter(app, ada), await enterAs(app, ada, undefined), await enterAs(app, ada, 'sf-dynamic-farm-20261124-r5'),
        await enterAs(app, ada, 'ny-dynamic-farm-1'), await enterAs(app, ada, DATASET)]) {
        expect(res.statusCode).toBe(200);
        expect(res.json()).toMatchObject({ granted: false, parcel: { dataset_version: DATASET, farm_version: 4 } });
      }
      expect(await mine(app, ada)).toEqual(before);
      for (const bad of [6, null, ['x'], 'x'.repeat(129)]) expect((await enterAs(app, ada, bad)).json().code).toBe('SCHEMA');
      expect(await mine(app, ada)).toEqual(before);
      // An r6 claim entered by the r6 client is an ordinary entry; an r6 claim is not moved back by an r4 client.
      const bob = await account(app, 'Bob');
      await claim(app, bob, B, R6);
      expect((await enterAs(app, bob, R6)).json()).toMatchObject({ granted: true, parcel: { dataset_version: R6, farm_version: 1, farm: { bag: FIRST_BAG } } });
      expect((await enterAs(app, bob, DATASET)).json()).toMatchObject({ granted: false, parcel: { dataset_version: R6, farm_version: 1 } });
    });

    it('C-136 a never-entered r4 claim moves to r6 and gets the first-entry gift in the same write', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      const results = await Promise.all(Array.from({ length: 4 }, () => enterAs(app, ada, R6)));
      expect(results.filter(r => r.json().granted)).toHaveLength(1);
      expect(await mine(app, ada)).toMatchObject({ dataset_version: R6, farm_version: 1, farm: { bag: FIRST_BAG, welcomed_at: T0, house: null, tilled: [] } });
    });

    it('C-136 only one\'s own claim moves; another player\'s parcel and farm are untouched', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      const bobs = await r4Farm(app, bob, B);
      await claim(app, ada, A);
      await enterAs(app, ada, R6);
      expect(await mine(app, bob)).toEqual(bobs);
      expect((await enterAs(app, await account(app, 'Cy'), R6)).json().code).toBe('NO_PARCEL');
    });

    it('C-113 with r8 registered: an r6 home entered naming r6 (its r6 farm, Q-172) keeps its cells; an r4 home entered naming r8 moves to r8', async () => {
      const R8 = 'sf-dynamic-farm-20261125-r8';
      const bob = await account(app, 'Bob');
      await claim(app, bob, B, R6);
      await enterAs(app, bob, R6);
      expect((await command(app, bob, 1, [{ type: 'place_house', x: 9, y: 9 }, { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }])).statusCode).toBe(200);
      const r6 = await mine(app, bob);
      expect(r6).toMatchObject({ dataset_version: R6, farm_version: 2 });
      const again = await enterAs(app, bob, R6);
      expect(again.json()).toMatchObject({ granted: false, parcel: { dataset_version: R6, farm_version: 2 } });
      expect(await mine(app, bob)).toEqual(r6);
      const ada = await account(app, 'Ada');
      const before = await r4Farm(app, ada);
      const moved = await enterAs(app, ada, R8);
      expect(moved.json()).toMatchObject({ granted: false, parcel: { dataset_version: R8, farm_version: 5 } });
      expect(moved.json().parcel.farm).toEqual(rebased(before));
      expect(await mine(app, bob)).toEqual(r6);
    });

    it('a player only reads and writes their own parcel farm', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      await claim(app, ada, A);
      await enter(app, ada);
      await command(app, ada, 1, [{ type: 'till', cell: '1,1' }]);
      const before = await mine(app, ada);
      // Bob has no parcel: his reads show nothing of Ada's farm, his writes reach nothing.
      expect(await mine(app, bob)).toBeNull();
      expect((await enter(app, bob)).json().code).toBe('NO_PARCEL');
      expect((await command(app, bob, before.farm_version, [{ type: 'till', cell: '2,2' }])).json().code).toBe('NO_PARCEL');
      const seen = (await owners(app, bob, `ids=${A.parcel_id}`)).json().parcels[0];
      expect(Object.keys(seen).sort()).toEqual(['nickname', 'owner', 'parcel_id']);
      // With his own parcel, Bob's commands change only his.
      await claim(app, bob, B);
      await enter(app, bob);
      expect((await command(app, bob, 1, [{ type: 'till', cell: '2,2' }])).statusCode).toBe(200);
      expect(await mine(app, ada)).toEqual(before);
      expect((await mine(app, bob)).farm.tilled).toEqual(['2,2']);
      expect((await command(app, 'not-a-token', 0, [{ type: 'till', cell: '3,3' }])).statusCode).toBe(401);
      expect((await app.inject({ method: 'GET', url: '/v1/parcels/mine' })).statusCode).toBe(401);
    });

    it('saves house, cleared obstacles, tilled cells, crops with server ripening and the bag', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      expect((await command(app, ada, 0, [{ type: 'till', cell: '1,1' }])).json()).toMatchObject({ code: 'NO_TOOL' });
      await enter(app, ada);
      expect((await command(app, ada, 1, [{ type: 'till', cell: '1,1' }])).statusCode).toBe(200);
      const stale = await command(app, ada, 1, [{ type: 'till', cell: '2,1' }]);
      expect(stale.statusCode).toBe(409);
      expect(stale.json()).toMatchObject({ code: 'VERSION_CONFLICT', parcel: { farm_version: 2, farm: { tilled: ['1,1'] } } });
      const res = await command(app, ada, 2, [{ type: 'place_house', x: 10, y: 4, rotation: 1 }, { type: 'clear_obstacle', cell: '2,2' },
        { type: 'till', cell: '2,2' }, { type: 'sow', cell: '2,2', crop: 'crop_carrot' }]);
      expect(res.statusCode).toBe(200);
      expect(res.json().parcel.farm_version).toBe(3);
      // C-151: sown dry, it does not grow until watered.
      expect(res.json().parcel.farm.crops['2,2']).toEqual({ crop: 'crop_carrot', planted_at: T0, ripe_at: NEVER, watered_at: null });
      clock = T0 + 3600_000;
      const dry = await command(app, ada, 3, [{ type: 'harvest', cell: '2,2' }]);
      expect(dry.statusCode).toBe(422);
      expect(dry.json()).toMatchObject({ code: 'NOT_WATERED', index: 0, parcel: { farm_version: 3 } });
      const W = clock;
      expect((await command(app, ada, 3, [WELL, ...wet(2, '2,2')])).statusCode).toBe(200);
      const refused = await command(app, ada, 4, [{ type: 'harvest', cell: '2,2' }]);
      expect(refused.statusCode).toBe(422);
      expect(refused.json()).toMatchObject({ code: 'NOT_RIPE', index: 0, detail: { ripe_at: W + 60_000 }, parcel: { farm_version: 4 } });
      clock = W + 59_999;
      expect((await command(app, ada, 4, [{ type: 'harvest', cell: '2,2' }])).json().code).toBe('NOT_RIPE');
      clock = W + 60_000;
      const harvested = await command(app, ada, 4, [{ type: 'harvest', cell: '2,2' }]);
      expect(harvested.statusCode).toBe(200);
      expect(await mine(app, ada)).toMatchObject({ farm_version: 5, farm: {
        buildings: [{ id: 1, type: 'cottage', model: 'cottage', x: 10, y: 4, width: 3, depth: 3, rotation: 1, built_at: T0 },
          { id: 2, type: 'well', model: 'well', x: 20, y: 20, width: 1, depth: 1, rotation: 0, built_at: W }],
        house: { model: 'cottage', x: 10, y: 4, width: 3, depth: 3, rotation: 1, built_at: T0 },
        cleared: ['2,2'], tilled: ['1,1', '2,2'], crops: {}, bag: { hoe_starter: 1, seed_carrot: 2, crop_carrot: 1, pail: 1 }, pail_water: 2,
      } });
      expect((await command(app, ada, 5, [{ type: 'teleport' }])).statusCode).toBe(400);
      // C-150 place_building: the shape is checked (400), an unknown type or a second cottage is refused (422) and changes nothing.
      expect((await command(app, ada, 5, [{ type: 'place_building', building: 'cottage', x: 1, y: 1, rotation: 4 }])).statusCode).toBe(400);
      expect((await command(app, ada, 5, [{ type: 'place_building', x: 1, y: 1 }])).statusCode).toBe(400);
      expect((await command(app, ada, 5, [{ type: 'place_building', building: 'silo', x: 30, y: 30 }])).json())
        .toMatchObject({ code: 'UNKNOWN_BUILDING', index: 0, detail: { building: 'silo' }, parcel: { farm_version: 5 } });
      expect((await command(app, ada, 5, [{ type: 'place_building', building: 'cottage', x: 30, y: 30 }])).json())
        .toMatchObject({ code: 'BUILDING_LIMIT', detail: { building: 'cottage', max: 1 }, parcel: { farm_version: 5 } });
      // C-151 draw_water and water: the shape is checked (400); the server's own refusals keep the save.
      expect((await command(app, ada, 5, [{ type: 'draw_water', building: 'well' }])).statusCode).toBe(400);
      expect((await command(app, ada, 5, [{ type: 'water', cell: 'x' }])).statusCode).toBe(400);
      expect((await command(app, ada, 5, [{ type: 'water', cell: '1,1' }])).json()).toMatchObject({ code: 'NO_CROP', parcel: { farm_version: 5 } });
      expect((await command(app, ada, 5, [{ type: 'draw_water', building: 1 }])).json()).toMatchObject({ code: 'NO_WELL', detail: { building: 1 }, parcel: { farm_version: 5 } });
      expect((await command(app, await account(app, 'Bob'), 0, [{ type: 'till', cell: '1,1' }])).json().code).toBe('NO_PARCEL');
    });

    it('C-228 blueprint book: the well goes up before the cottage; no blueprint, a taken spot or tilled soil refuses and keeps the save', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      await enter(app, ada);
      const first = await mine(app, ada);
      // SEN-C-776: the cottage's and well's blueprints come from the start, not as items; the gift has the well's Timber and Stone.
      expect(first.farm.bag).toMatchObject({ wood: 10, stone: 8 });
      const well = await command(app, ada, first.farm_version, [{ type: 'place_building', building: 'well', x: 20, y: 20, rotation: 2 }]);
      expect(well.statusCode).toBe(200);
      expect(well.json().parcel.farm).toMatchObject({ house: null, buildings: [{ id: 1, type: 'well', x: 20, y: 20, rotation: 2 }], bag: { wood: 8, stone: 4 } });
      const saved = await mine(app, ada);
      const refused = async (commands: object[], code: string) => {
        const res = await command(app, ada, saved.farm_version, commands);
        expect(res.statusCode).toBe(422);
        expect(res.json()).toMatchObject({ code, parcel: { farm_version: saved.farm_version } });
        expect(await mine(app, ada)).toEqual(saved);
      };
      await refused([{ type: 'place_building', building: 'cottage', x: 19, y: 19, rotation: 0 }], 'BUILDING_OVERLAP');
      await refused([{ type: 'place_building', building: 'barn', x: 30, y: 30, rotation: 1 }], 'NO_BLUEPRINT');
      await refused([{ type: 'till', cell: '31,31' }, { type: 'place_building', building: 'cottage', x: 30, y: 30, rotation: 3 }], 'CELL_OCCUPIED');
      const home = await command(app, ada, saved.farm_version, [{ type: 'place_building', building: 'cottage', x: 30, y: 30, rotation: 3 }]);
      expect(home.statusCode).toBe(200);
      expect(home.json().parcel.farm).toMatchObject({ house: { x: 30, y: 30, rotation: 3 }, buildings: [{ type: 'well' }, { type: 'cottage' }] });
    });

    it('C-229 move and demolish: the well moves and is demolished once for a fifth back (SEN-C-776, SEN-C-800 Save); a replay or the cottage is refused and keeps the save', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      await enter(app, ada);
      const first = await mine(app, ada);
      const built = await command(app, ada, first.farm_version, [{ type: 'place_building', building: 'well', x: 20, y: 20, rotation: 0 },
        { type: 'place_building', building: 'cottage', x: 30, y: 30, rotation: 0 }]);
      expect(built.statusCode).toBe(200);
      const v = built.json().parcel.farm_version;
      const moved = await command(app, ada, v, [{ type: 'move_building', building: 1, x: 24, y: 22, rotation: 3 },
        { type: 'move_building', building: 2, x: 31, y: 30, rotation: 1 }]);
      expect(moved.statusCode).toBe(200);
      expect(moved.json().parcel.farm).toMatchObject({ buildings: [{ id: 1, type: 'well', x: 24, y: 22, rotation: 3 }, { id: 2, type: 'cottage', x: 31, y: 30, rotation: 1 }],
        house: { x: 31, y: 30, rotation: 1 } });
      expect((await command(app, ada, v + 1, [{ type: 'move_building', building: 1, x: 24, y: 22, rotation: 5 }])).statusCode).toBe(400);
      const saved = await mine(app, ada);
      const cottage = await command(app, ada, v + 1, [{ type: 'save_layout', moves: [], demolish: [2] }]);
      expect(cottage.statusCode).toBe(422);
      expect(cottage.json()).toMatchObject({ code: 'CANNOT_DEMOLISH', parcel: { farm_version: v + 1 } });
      // The retired store_building is not a command any more (SEN-C-800).
      expect((await command(app, ada, v + 1, [{ type: 'store_building', building: 1 }])).statusCode).toBe(400);
      // SEN-C-800: one Save judged as the final layout: the well and the cottage swap is fine, the well onto the cottage is not.
      const onto = await command(app, ada, v + 1, [{ type: 'save_layout', moves: [{ building: 1, x: 31, y: 31, rotation: 0 }], demolish: [] }]);
      expect(onto.json()).toMatchObject({ code: 'BUILDING_OVERLAP', detail: { building: 1 } });
      expect((await command(app, ada, v + 1, [{ type: 'move_building', building: 1, x: 31, y: 31, rotation: 0 }])).json()).toMatchObject({ code: 'BUILDING_OVERLAP' });
      expect(await mine(app, ada)).toEqual(saved);
      const stored = await command(app, ada, v + 1, [{ type: 'save_layout', moves: [], demolish: [1] }]);
      expect(stored.statusCode).toBe(200);
      expect(stored.json().parcel.farm.buildings).toEqual([expect.objectContaining({ id: 2, type: 'cottage' })]);
      // A fifth of the well's 2 Timber and 4 Stone: 1 Stone back (8 + 4 Timber, 4 Stone left after the well).
      expect(stored.json().parcel.farm.bag).toMatchObject({ wood: 8, stone: 5 });
      // The same request again: its base_version no longer matches, so nothing is given twice.
      const replay = await command(app, ada, v + 1, [{ type: 'save_layout', moves: [], demolish: [1] }]);
      expect(replay.statusCode).toBe(409);
      expect((await mine(app, ada)).farm.bag).toMatchObject({ wood: 8, stone: 5 });
      const again = await command(app, ada, v + 2, [{ type: 'place_building', building: 'well', x: 10, y: 10, rotation: 2 }]);
      expect(again.statusCode).toBe(200);
      expect(again.json().parcel.farm.bag).toMatchObject({ wood: 6, stone: 1 });
      // Someone without a parcel cannot move or store anything.
      expect((await command(app, await account(app, 'Bob'), 0, [{ type: 'save_layout', moves: [], demolish: [1] }])).json().code).toBe('NO_PARCEL');
    });

    it('C-58 sell: too few is refused; a sale takes from the bag and pays the configured price, server-side only', async () => {
      const ada = await account(app, 'Ada');
      const v = await withCarrots(app, ada, A);
      const short = await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 3 }]);
      expect(short.statusCode).toBe(422);
      expect(short.json()).toMatchObject({ code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 2, need: 3 }, parcel: { farm_version: v, farm: { coins: 0 } } });
      // A price in the request is ignored; the configured 12 applies.
      const sold = await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 2, price: 5000 }]);
      expect(sold.statusCode).toBe(200);
      expect(sold.json().parcel).toMatchObject({ farm_version: v + 1, farm: { coins: 24, sales: 1 } });
      expect(sold.json().parcel.farm.bag.crop_carrot).toBeUndefined();
      expect((await mine(app, ada)).farm).toMatchObject({ coins: 24, sales: 1 });
      expect((await command(app, ada, v + 1, [{ type: 'sell', item: 'hoe_starter', count: 1 }])).json().code).toBe('NOT_SELLABLE');
    });

    it('C-149 buy: carrot seeds at the configured 9 coins whatever the request says; too few coins changes nothing', async () => {
      const ada = await account(app, 'Ada');
      const v = await withCarrots(app, ada, A);
      const broke = await command(app, ada, v, [{ type: 'buy', item: 'seed_carrot', count: 1 }]);
      expect(broke.statusCode).toBe(422);
      expect(broke.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', detail: { coins: 0, need: 9 }, parcel: { farm_version: v } });
      const before = await mine(app, ada);
      expect(before.farm_version).toBe(v);
      expect((await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 2 }])).statusCode).toBe(200);
      // A price in the request is ignored; the configured 9 applies.
      const bought = await command(app, ada, v + 1, [{ type: 'buy', item: 'seed_carrot', count: 2, price: 0 }]);
      expect(bought.statusCode).toBe(200);
      expect(bought.json().parcel).toMatchObject({ farm_version: v + 2, farm: { coins: 6, sales: 1 } });
      const seeds = before.farm.bag.seed_carrot ?? 0;
      expect((await mine(app, ada)).farm).toMatchObject({ coins: 6, bag: { seed_carrot: seeds + 2 } });
      // 6 coins cannot pay for a 9-coin seed: refused and the save is the same.
      const short = await command(app, ada, v + 2, [{ type: 'buy', item: 'seed_carrot', count: 1, price: 1 }]);
      expect(short.statusCode).toBe(422);
      expect(short.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', detail: { coins: 6, need: 9 } });
      expect(await mine(app, ada)).toMatchObject({ farm_version: v + 2, farm: { coins: 6, bag: { seed_carrot: seeds + 2 } } });
      expect((await command(app, ada, v + 2, [{ type: 'buy', item: 'crop_carrot', count: 1 }])).json().code).toBe('NOT_FOR_SALE');
    });

    it('SEN-C-778 stalls: a buy names its stall and must be sold there; the home stall\'s day count of Timber is saved with the farm', async () => {
      const ada = await account(app, 'Ada');
      const v = await withCarrots(app, ada, A);
      expect((await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 2 }])).statusCode).toBe(200);
      const elsewhere = await command(app, ada, v + 1, [{ type: 'buy', item: 'seed_carrot', count: 1, shop: 'market' }]);
      expect(elsewhere.statusCode).toBe(422);
      expect(elsewhere.json()).toMatchObject({ code: 'NOT_FOR_SALE', detail: { item: 'seed_carrot', shop: 'market' }, parcel: { farm_version: v + 1 } });
      expect((await command(app, ada, v + 1, [{ type: 'buy', item: 'wood', count: 1, shop: 'home_stall' }, { type: 'buy', item: 'seed_wheat', count: 3, shop: 'home_stall' }])).statusCode).toBe(200);
      const after = await mine(app, ada);
      expect(after).toMatchObject({ farm_version: v + 2, farm: { coins: 24 - 10 - 12, shop_bought: { day: dayKey(rules, clock), counts: { wood: 1 } } } });
      expect((await command(app, ada, v + 2, [{ type: 'buy', item: 'wood', count: 1, shop: 'tackle_stall' }])).json().code).toBe('NOT_FOR_SALE');
      expect((await command(app, ada, v + 2, [{ type: 'buy', item: 'wood', count: 1, shop: 'Home Stall' }])).json().code).toBe('SCHEMA');
    });

    it('SEN-C-848 over HTTP: claiming sets the save\'s 32-byte roll key once, it stays in the save and never reaches the client', async () => {
      const reg = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
      const { token: ada, player_id } = reg.json();
      const claimed = await claim(app, ada, A);
      expect(claimed.json().parcel.farm).not.toHaveProperty('roll_key');
      const key = (await stores.parcels.mine(player_id))!.farm.roll_key;
      expect(key).toMatch(/^[0-9a-f]{64}$/);
      const first = await enter(app, ada);
      expect(first.json().parcel.farm).not.toHaveProperty('roll_key');
      // Entering again writes nothing for it and keeps the same key.
      const version = (await mine(app, ada)).farm_version;
      expect((await enter(app, ada)).json().parcel.farm_version).toBe(version);
      expect((await stores.parcels.mine(player_id))!.farm.roll_key).toBe(key);
      // A command's answer hides it too.
      const res = await command(app, ada, version, [{ type: 'till', cell: '1,1' }]);
      expect(res.statusCode).toBe(200);
      expect(JSON.stringify(res.json())).not.toContain(key!);
      expect(JSON.stringify(res.json())).not.toContain('roll_key');
      expect((await stores.parcels.mine(player_id))!.farm.roll_key).toBe(key);
    });

    it('SEN-C-848 over HTTP: an old save without a key gets one on entering; C-780\'s 32-bit salt is dropped', async () => {
      const reg = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
      const { token: ada, player_id } = reg.json();
      await claim(app, ada, A);
      const v0 = (await mine(app, ada)).farm_version;
      const { roll_key: _k, ...old } = (await stores.parcels.mine(player_id))!.farm;
      expect((await stores.parcels.updateFarm(player_id, v0, () => ({ ok: true, state: { ...old, rare: { since: {}, rolls: 4, salt: 7 } as never } }), clock)).kind).toBe('applied');
      expect((await stores.parcels.mine(player_id))!.farm.roll_key).toBeUndefined();
      expect((await enter(app, ada)).json().parcel.farm.rare).toEqual({ since: {}, rolls: 4 });
      const saved = (await stores.parcels.mine(player_id))!.farm;
      expect(saved.roll_key).toMatch(/^[0-9a-f]{64}$/);
      expect(withEconomy(saved).rare).toEqual({ since: {}, rolls: 4 });
    });

    it('SEN-C-848 over HTTP: an old save sending a command before entering gets its key written first, then the batch, in one answer', async () => {
      const reg = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
      const { token: ada, player_id } = reg.json();
      await claim(app, ada, A);
      await enter(app, ada);
      const v = (await mine(app, ada)).farm_version;
      const { roll_key: _k, ...old } = (await stores.parcels.mine(player_id))!.farm;
      expect((await stores.parcels.updateFarm(player_id, v, () => ({ ok: true, state: old }), clock)).kind).toBe('applied');
      // The key is its own write (version + 1), then the batch on top (version + 2); the client sees one success.
      const res = await command(app, ada, v + 1, [{ type: 'till', cell: '1,1' }]);
      expect(res.statusCode).toBe(200);
      expect(res.json().parcel).toMatchObject({ farm_version: v + 3, farm: { tilled: ['1,1'] } });
      expect(res.json().parcel.farm).not.toHaveProperty('roll_key');
      const key = (await stores.parcels.mine(player_id))!.farm.roll_key;
      expect(key).toMatch(/^[0-9a-f]{64}$/);
      // A refused batch still leaves the key written (it is not part of the batch), so a resend is not a reroll.
      const { roll_key: _k2, ...again } = (await stores.parcels.mine(player_id))!.farm;
      expect((await stores.parcels.updateFarm(player_id, v + 3, () => ({ ok: true, state: again }), clock)).kind).toBe('applied');
      const refused = await command(app, ada, v + 4, [{ type: 'sell', item: 'crop_carrot', count: 99 }]);
      expect(refused.statusCode).toBe(422);
      expect(refused.json().parcel.farm_version).toBe(v + 5);
      const kept = (await stores.parcels.mine(player_id))!.farm.roll_key;
      expect(kept).toMatch(/^[0-9a-f]{64}$/);
      expect((await command(app, ada, v + 5, [{ type: 'sell', item: 'crop_carrot', count: 99 }])).json().parcel.farm_version).toBe(v + 5);
      expect((await stores.parcels.mine(player_id))!.farm.roll_key).toBe(kept);
      // A stale base version stays a version conflict; the key is not written for it.
      const { roll_key: _k3, ...stale } = (await stores.parcels.mine(player_id))!.farm;
      expect((await stores.parcels.updateFarm(player_id, v + 5, () => ({ ok: true, state: stale }), clock)).kind).toBe('applied');
      expect((await command(app, ada, v + 5, [{ type: 'till', cell: '2,1' }])).statusCode).toBe(409);
      expect((await stores.parcels.mine(player_id))!.farm.roll_key).toBeUndefined();
    });

    it('SEN-C-848 (V-2962 probe) over HTTP: [fertilize, harvest, sell one more than the yield] resent 40 times gets one answer', async () => {
      // Before this card each request threw the fertilizer's share anew (a crypto random number), so the batch, refused and unwritten,
      // could be resent until it landed. Now the throw is the save key's: every resend answers the same, and the save stays as it was.
      const reg = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
      const { token: ada, player_id } = reg.json();
      await claim(app, ada, A);
      await enter(app, ada);
      const v = (await mine(app, ada)).farm_version;
      // Farming Lv6 (the fertilizer's level), 20 coins and a ripe carrot in 1,1, set on the save directly, with a roll key whose throw for
      // this carrot misses a carrot's 25 % share (and then one whose throw lands).
      const planted = clock - 120_000;
      const throwOf = (key: string) => keyedRoll(key, `fertilizer:${A.parcel_id}:1,1:${planted}`) % 100;
      const keys = Array.from({ length: 100 }, (_, n) => createHash('sha256').update(`probe-${n}`).digest('hex'));
      const miss = keys.find(k => throwOf(k) >= 25)!, hit = keys.find(k => throwOf(k) < 25)!;
      const ready = (key: string, base: number) => stores.parcels.updateFarm(player_id, base, f => ({ ok: true, state: { ...f, coins: 20, tilled: ['1,1'],
        skills: { xp: { farming: rules.skills!.list.farming.xp[4] }, firsts: [] }, roll_key: key, bag: { ...f.bag, crop_carrot: 0 },
        crops: { '1,1': { crop: 'crop_carrot', planted_at: planted, ripe_at: clock - 60_000, watered_at: planted } } } }), clock);
      expect((await ready(miss, v)).kind).toBe('applied');
      const batch = [{ type: 'fertilize', cell: '1,1' }, { type: 'harvest', cell: '1,1' }, { type: 'sell', item: 'crop_carrot', count: 2 }];
      const answers = new Set<string>();
      for (let i = 0; i < 40; i++) {
        clock += 1000;
        const res = await command(app, ada, v + 1, batch);
        answers.add(res.statusCode === 200 ? 'landed' : `${res.statusCode} ${res.json().code}@${res.json().index}`);
      }
      expect([...answers]).toEqual(['422 NOT_ENOUGH@2']);
      expect((await mine(app, ada)).farm_version).toBe(v + 1);
      // The same crop on a save whose key lands it lands the first time.
      expect((await ready(hit, v + 1)).kind).toBe('applied');
      const landed = await command(app, ada, v + 2, batch);
      expect(landed.statusCode).toBe(200);
      expect(landed.json().parcel.farm.crops['1,1']).toBeUndefined();
    });

    it('SEN-C-857 (probe) over HTTP: a fish trap set on the same save, after a refused batch and resent 20 times, gets the same fish', async () => {
      // Before this card each request drew the trap's fish anew (a crypto random number): the same save, set again after a refused batch,
      // got other fish. Now they are the save key's throws for its n-th trap set (trap:<n>:<which>): the same save always gets the same.
      const reg = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
      const { token: ada, player_id } = reg.json();
      await claim(app, ada, A);
      await enter(app, ada);
      const saved = (await stores.parcels.mine(player_id))!.farm;
      const key = saved.roll_key!;
      const pool = trapPool(rules, withEconomy(saved));
      expect(pool.length).toBeGreaterThanOrEqual(3);
      const expected = [0, 1, 2].map(i => pool[keyedRoll(key, `trap:0:${i}`) % pool.length]);
      const answers = new Set<string>();
      let last: Record<string, unknown> = {};
      for (let i = 0; i < 20; i++) {
        clock += 1000;
        const v = (await mine(app, ada)).farm_version;
        // The same save every time: one trap, one pea bait, no trap set yet.
        expect((await stores.parcels.updateFarm(player_id, v, () => ({ ok: true, state: { ...saved, bag: { ...saved.bag, fish_trap: 1, bait_pea: 1 } } }),
          clock)).kind).toBe('applied');
        const refused = await command(app, ada, v + 1, [{ type: 'set_trap', trap: 0 }, { type: 'sell', item: 'crop_carrot', count: 99 }]);
        expect([refused.statusCode, refused.json().code, refused.json().index]).toEqual([422, 'NOT_ENOUGH', 1]);
        expect(refused.json().parcel.farm).not.toHaveProperty('traps');
        clock += 1000;
        const landed = await command(app, ada, v + 1, [{ type: 'set_trap', trap: 0 }]);
        expect(landed.statusCode).toBe(200);
        expect(landed.json().parcel.farm.bag).toMatchObject({ fish_trap: 1 });
        expect(landed.json().parcel.farm.bag).not.toHaveProperty('bait_pea');
        answers.add(JSON.stringify(landed.json().parcel.farm.traps[0].fish));
        last = landed.json().parcel.farm;
      }
      expect([...answers]).toEqual([JSON.stringify(expected)]);
      expect(last.trap_sets).toBe(1);
      expect(JSON.stringify((await mine(app, ada)).farm)).not.toContain(key);
    });

    it('C-152 / SEN-C-754 upgrade_farm: short of the goods or coins is refused and the save stays; paid, the farm is Lv2 with 15 more max Energy', async () => {
      const reg = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
      const { token: ada, player_id } = reg.json();
      await claim(app, ada, A);
      await enter(app, ada);
      const short = await command(app, ada, 1, [{ type: 'upgrade_farm' }]);
      expect(short.statusCode).toBe(422);
      expect(short.json()).toMatchObject({ code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: 5 }, parcel: { farm_version: 1, farm: { level: 1 } } });
      // 20 trees (3 Energy, 2 Timber each, C-236) and 20 rocks (2 Energy each) of one's own outer ring, sold for 100 coins: Lv2's 100
      // coins; the trees' Foraging and the rocks' Mining experience, 1 a point of Energy (SEN-C-754).
      const tree = (x: number) => ({ type: 'gather', object: `${A.parcel_id}:outer-groves-v2:wild_pz_tree_20:${x},7:0` });
      const rock = (x: number) => ({ type: 'gather', object: `${A.parcel_id}:outer-groves-v2:wild_pz_rock_08:${x},9:0` });
      expect((await command(app, ada, 1, Array.from({ length: 20 }, (_, i) => tree(40 + i)))).statusCode).toBe(200);
      const stocked = await command(app, ada, 2, [...Array.from({ length: 20 }, (_, i) => rock(40 + i)),
        { type: 'sell', item: 'wood', count: 40 }, { type: 'sell', item: 'stone', count: 20 }]);
      expect(stocked.json().parcel.farm).toMatchObject({ coins: 120, energy: { value: 100 } });
      // Trees and rocks are the newest Foraging and Mining there is (level-1 content), so nothing decays (R3).
      expect(stocked.json().parcel.farm.skills.xp).toEqual({ foraging: 60, mining: 40 });
      // Lv2's goods (5 carrots, 5 wheat; growing them is test_parcel_farming's), set on the save directly.
      const seeded = await stores.parcels.updateFarm(player_id, 3, f => ({ ok: true, state: { ...f, bag: { ...f.bag, crop_carrot: 5, crop_wheat: 5 } } }), clock);
      expect(seeded.kind).toBe('applied');
      // 29 coins short after three seeds: refused whole, nothing taken.
      expect((await command(app, ada, 4, [{ type: 'buy', item: 'seed_carrot', count: 3 }, { type: 'upgrade_farm' }])).json())
        .toMatchObject({ code: 'NOT_ENOUGH_COINS', index: 1, detail: { coins: 93, need: 100 }, parcel: { farm_version: 4, farm: { coins: 120, level: 1 } } });
      const up = await command(app, ada, 4, [{ type: 'upgrade_farm' }]);
      expect(up.statusCode).toBe(200);
      const farm = up.json().parcel.farm;
      expect(farm).toMatchObject({ level: 2, coins: 20, energy: { value: 100 } });
      expect(farm.bag.crop_carrot).toBeUndefined();
      expect(farm.bag.crop_wheat).toBeUndefined();
      expect((await mine(app, ada)).farm).toMatchObject({ level: 2, coins: 20 });
      // Lv3 asks for 6 eggs: refused, still Lv2.
      expect((await command(app, ada, 5, [{ type: 'upgrade_farm' }])).json()).toMatchObject({ code: 'NOT_ENOUGH', detail: { item: 'egg', have: 0, need: 6 } });
      expect(await mine(app, ada)).toMatchObject({ farm_version: 5, farm: { level: 2 } });
    });

    it('C-58 the same request resent or sent many times at once pays, gathers and grants only once', async () => {
      const ada = await account(app, 'Ada');
      const v = await withCarrots(app, ada, A);
      const sale = [{ type: 'sell', item: 'crop_carrot', count: 1 }];
      // A lost response retried: the second copy carries the old base version and is refused.
      expect((await command(app, ada, v, sale)).statusCode).toBe(200);
      const retry = await command(app, ada, v, sale);
      expect(retry.statusCode).toBe(409);
      expect(retry.json()).toMatchObject({ code: 'VERSION_CONFLICT', parcel: { farm_version: v + 1, farm: { coins: 12, sales: 1 } } });
      // Six identical copies at once: one lands.
      const sales = await Promise.all(Array.from({ length: 6 }, () => command(app, ada, v + 1, sale)));
      expect(sales.filter(r => r.statusCode === 200)).toHaveLength(1);
      expect(sales.filter(r => r.statusCode === 409)).toHaveLength(5);
      expect((await mine(app, ada)).farm).toMatchObject({ coins: 24, sales: 2 });
      const tree = `${A.parcel_id}:outer-groves-v2:wild_pz_tree_20:41,7:0`;
      const energyBefore = (await mine(app, ada)).farm.energy.value;
      const gathers = await Promise.all(Array.from({ length: 6 }, () => command(app, ada, v + 2, [{ type: 'gather', object: tree }])));
      expect(gathers.filter(r => r.statusCode === 200)).toHaveLength(1);
      // C-246 (V-770): the tree's whole price (3 Energy, C-236) is taken once, not once per copy.
      expect((await mine(app, ada)).farm.energy.value).toBe(energyBefore - 3);
      // SEN-C-776: Scott's free blueprint (the barn's; Lv1 in this file's rules) is claimed once.
      const blueprints = await Promise.all(Array.from({ length: 6 }, () => command(app, ada, v + 3, [{ type: 'claim_blueprint', blueprint: 'barn' }])));
      expect(blueprints.filter(r => r.statusCode === 200)).toHaveLength(1);
      const after = await mine(app, ada);
      expect(after).toMatchObject({ farm_version: v + 4, farm: { coins: 24, sales: 2, blueprints_claimed: { barn: T0 + 60_000 } } });
      // The gift's 10 Timber less the well's 2, plus the tree's 2.
      expect(after.farm.bag).toMatchObject({ wood: 10 });
      // Even with a fresh base version, a second gather or claim is refused.
      expect((await command(app, ada, v + 4, [{ type: 'gather', object: tree }])).json().code).toBe('NOT_RESPAWNED');
      expect((await command(app, ada, v + 4, [{ type: 'claim_blueprint', blueprint: 'barn' }])).json().code).toBe('BLUEPRINT_CLAIMED');
    });

    it('SEN-C-437 / SEN-C-478 the shop opens once over HTTP for 40 Energy and a pizza is settled once: a resent serve is 409, then ORDER_MISMATCH', async () => {
      // 1 级就开放、小费不出，只看开店扣体力和结算一次。
      const raw = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));
      const noTip = { ...raw.pizza.patience, tips: { happy: [0, 0, 0, 0], calm: [0, 0, 0, 0], impatient: [0, 0, 0, 0], angry: [0, 0, 0, 0] } };
      const shop = parseParcelRules({ ...raw, pizza: { ...raw.pizza, min_level: 1, patience: noTip } });
      await app.close();
      app = await appFor(stores, { rules: shop });
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      await enter(app, ada);
      const energy = (await mine(app, ada)).farm.energy.value;
      const opened = await command(app, ada, 1, [{ type: 'pizza_open' }]);
      expect(opened.statusCode).toBe(200);
      const farm = opened.json().parcel.farm;
      // 第一单是固定教学单：整张番茄酱加芝士、不加配料，这一组的 #1，不要求烤几次。
      expect(farm.pizza).toMatchObject({ shift: { id: 1, size: 5, results: [] }, order: { id: 1, no: 1, at: T0, split: false, name: 'Margherita', personality: 'easygoing' } });
      expect(farm.pizza.order.bake).toBeUndefined();
      // SEN-C-483：订单带本单炉况（新手段：偏向 0.4、没有窜火）和顾客耐心。
      expect(farm.pizza.order.oven).toMatchObject({ strength: 0.4, width: 0.15, ms: 10_000, flares: [] });
      expect(farm.pizza.order.patience_ms).toBe(105_000);
      expect(farm.energy.value).toBe(energy - 40);
      // 连点：同一版本号再发是 409，新版本号再开是 SHIFT_OPEN，体力只扣一次。
      expect((await command(app, ada, 1, [{ type: 'pizza_open' }])).statusCode).toBe(409);
      expect((await command(app, ada, 2, [{ type: 'pizza_open' }])).json()).toMatchObject({ code: 'SHIFT_OPEN', parcel: { farm: { energy: { value: energy - 40 } } } });
      clock = T0 + 30_000;
      // 进炉 10 秒不转（新手段火候 15～16 / 20，看火在哪一侧；95 分上下仍是完美）、切 6 块、装盒封好。
      const pizza = { sauce: Array(36).fill(1), cheese: Array(36).fill(1), toppings: [], bake: { in_ms: 1000, out_ms: 11_000, turns: [] },
        cuts: [90, 30, 150], box: { slices: 6, sealed: true }, t: { topped: 1000, sliced: 11_050, boxed: 11_080, served: 11_100 }, score: 100, coins: 999 };
      const served = [{ type: 'pizza_serve', order_id: 1, pizza }];
      const ok = await command(app, ada, 2, served);
      expect(ok.statusCode).toBe(200);
      const bakePart = ok.json().parcel.farm.pizza.last.parts.bake;
      expect(bakePart === 0.75 || bakePart === 0.8).toBe(true);
      expect(ok.json().parcel.farm).toMatchObject({ coins: 26, pizza: { served: 1, last: { order_id: 1, no: 1, tier: 'perfect', score: 100 - Math.round(20 * (1 - bakePart)),
        coins: 26, tip: 0, mood: 'happy', served_ms: 30_000 },
        order: { id: 2, no: 2, at: T0 + 30_000 + 1500 }, shift: { results: [{ no: 1, result: 'served', coins: 26 }] } } });
      const retry = await command(app, ada, 2, served);
      expect(retry.statusCode).toBe(409);
      expect(retry.json()).toMatchObject({ code: 'VERSION_CONFLICT', parcel: { farm_version: 3, farm: { coins: 26 } } });
      expect((await command(app, ada, 3, served)).json()).toMatchObject({ code: 'ORDER_MISMATCH', index: 0, parcel: { farm: { coins: 26 } } });
      // 形状不对（没有单号、没有组号）和改版前的 pizza_call 是 400。
      expect((await command(app, ada, 3, [{ type: 'pizza_drop' }])).statusCode).toBe(400);
      expect((await command(app, ada, 3, [{ type: 'pizza_close' }])).statusCode).toBe(400);
      expect((await command(app, ada, 3, [{ type: 'pizza_call' }])).statusCode).toBe(400);
    });

    it('C-58 gather: only one\'s own parcel; respawn follows server time; a blueprint waits for its farm level (SEN-C-776)', async () => {
      const ada = await account(app, 'Ada'), bob = await account(app, 'Bob');
      await claim(app, ada, A);
      await enter(app, ada);
      await claim(app, bob, B);
      await enter(app, bob);
      const adaTree = `${A.parcel_id}:outer-groves-v2:wild_pz_pine_01:30,2:0`;
      // Bob names Ada's tree: refused; Ada's farm is untouched.
      const before = await mine(app, ada);
      const theft = await command(app, bob, 1, [{ type: 'gather', object: adaTree }]);
      expect(theft.statusCode).toBe(422);
      expect(theft.json()).toMatchObject({ code: 'NOT_YOUR_PARCEL', parcel: { parcel_id: B.parcel_id } });
      expect(await mine(app, ada)).toEqual(before);
      expect((await command(app, ada, 1, [{ type: 'gather', object: 'p-3512001:outer-groves-v2:wild_pz_pine_01' }])).json().code).toBe('UNKNOWN_OBJECT');
      expect((await command(app, ada, 1, [{ type: 'gather', object: `${A.parcel_id}:outer-groves-v2:wild_pz_bush_05:30,2:0` }])).json().code).toBe('UNKNOWN_OBJECT');
      expect((await command(app, ada, 1, [{ type: 'claim_blueprint', blueprint: 'sheep_pen' }])).json())
        .toMatchObject({ code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 5 } });
      expect((await command(app, ada, 1, [{ type: 'gather', object: adaTree }])).statusCode).toBe(200);
      clock = T0 + 24 * 3600_000 - 1;
      expect((await command(app, ada, 2, [{ type: 'gather', object: adaTree }])).json()).toMatchObject({ code: 'NOT_RESPAWNED', detail: { ready_at: T0 + 24 * 3600_000 } });
      clock = T0 + 24 * 3600_000;
      const again = await command(app, ada, 2, [{ type: 'gather', object: adaTree }, { type: 'sell', item: 'wood', count: 4 }]);
      expect(again.statusCode).toBe(200);
      // The gift's 10 Timber and the two trees' 4, 4 sold.
      expect(again.json().parcel.farm).toMatchObject({ coins: 8, sales: 1, bag: { wood: 10 } });
    });

    it('C-148 Energy over HTTP: the price comes off, 422 NO_ENERGY keeps the save and its version, time brings it back', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      expect((await enter(app, ada)).json().parcel.farm.energy).toEqual({ value: 200, at: T0, rested_on: null });
      // 100 tills at 2 Energy spend the whole pool of 200.
      const row = (y: number) => Array.from({ length: 50 }, (_, x) => ({ type: 'till', cell: `${x},${y}` }));
      expect((await command(app, ada, 1, row(0))).json().parcel.farm.energy).toEqual({ value: 100, at: T0, rested_on: null });
      expect((await command(app, ada, 2, row(1))).json().parcel.farm.energy.value).toBe(0);
      const refused = await command(app, ada, 3, [{ type: 'till', cell: '0,2' }]);
      expect(refused.statusCode).toBe(422);
      // Newcomer (entered at T0): the next point in 2:40.
      expect(refused.json()).toMatchObject({ code: 'NO_ENERGY', index: 0, detail: { need: 2, have: 0, next_in: 160_000 },
        parcel: { farm_version: 3, farm: { energy: { value: 0, at: T0 } } } });
      expect((await mine(app, ada)).farm.tilled).toHaveLength(100);
      clock = T0 + 2 * 160_000;
      const later = await command(app, ada, 3, [{ type: 'till', cell: '0,2' }]);
      expect(later.statusCode).toBe(200);
      expect(later.json().parcel).toMatchObject({ farm_version: 4, farm: { energy: { value: 0, at: T0 + 2 * 160_000 } } });
    });

    it('C-154 coop over HTTP: an egg laid on the ground stays through re-reads and re-entry; picked once, even sent many times at once', async () => {
      const ada = await account(app, 'Ada');
      let v = await withCarrots(app, ada, A);
      // Sell one carrot, build the coop turned a quarter (building 2, after C-151's well; SEN-C-776: its blueprint from the start, the
      // gift's 8 Timber and 4 Stone left after the well), feed the other carrot.
      const built = await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 1 },
        { type: 'place_building', building: 'coop', x: 22, y: 22, rotation: 1 }, ...stock(2), { type: 'feed', building: 2 }]);
      expect(built.statusCode).toBe(200);
      const laidAt = T0 + 60_000 + 120_000;
      expect(built.json().parcel.farm).toMatchObject({ bag: { hoe_starter: 1, pail: 1 }, drop_seq: 1,
        buildings: [{ type: 'well' }, { id: 2, type: 'coop', width: 7, depth: 5, rotation: 1, animals: ['hen_brown'] }],
        drops: [{ id: 1, item: 'egg', amount: 1, building: 2, animal: 0, ready_at: laidAt }] });
      v += 1;
      // No carrot left: refused, save and version unchanged.
      const hungry = await command(app, ada, v, [{ type: 'feed', building: 2 }]);
      expect(hungry.json()).toMatchObject({ code: 'NO_FEED', parcel: { farm_version: v } });
      // Logged off and back later: the egg lies there.
      clock = laidAt + 3_600_000;
      expect((await mine(app, ada)).farm.drops).toEqual(built.json().parcel.farm.drops);
      expect((await enter(app, ada)).json().parcel.farm.drops).toHaveLength(1);
      // The same pickup sent eight times at once: one egg.
      const results = await Promise.all(Array.from({ length: 8 }, () => command(app, ada, v, [{ type: 'pick_up', drop: 1 }])));
      expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
      const after = await mine(app, ada);
      expect(after.farm).toMatchObject({ bag: { egg: 1 }, drops: [] });
      expect((await command(app, ada, after.farm_version, [{ type: 'pick_up', drop: 1 }])).json()).toMatchObject({ code: 'NO_DROP' });
      const sold = await command(app, ada, after.farm_version, [{ type: 'sell', item: 'egg', count: 1 }]);
      expect(sold.json().parcel.farm).toMatchObject({ coins: 32, sales: 2 });
    });

    it('SEN-C-600 buy_animal over HTTP: a hen for the config\'s price goes into the bag (SEN-C-816); refusals change nothing; one buy even sent many times at once', async () => {
      // The shipped prices are farm.test.ts's / livestock_buy.test.ts's; here the second hen, a batch of her own (SEN-C-825), costs what a
      // fresh farm has over HTTP (one carrot).
      const cheap = structuredClone(rules);
      cheap.buildings.coop.livestock!.buy!.batches.unshift({ to: 2, coins: 0, feed: 1 });
      const coopApp = await appFor(stores, { rules: cheap });
      try {
        const ada = await account(coopApp, 'Ada');
        let v = await withCarrots(coopApp, ada, A);
        // No coop yet: building 2 does not exist.
        expect((await command(coopApp, ada, v, [{ type: 'buy_animal', building: 2 }])).json()).toMatchObject({ code: 'NO_BUILDING', parcel: { farm_version: v } });
        // SEN-C-816: the coop goes down empty; its first hen (free here) bought and placed.
        const built = await command(coopApp, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 1 },
          { type: 'place_building', building: 'coop', x: 22, y: 22, rotation: 1 }, ...stock(2)]);
        expect(built.statusCode).toBe(200);
        v += 1;
        expect(built.json().parcel.farm.bag.crop_carrot).toBe(1);
        const results = await Promise.all(Array.from({ length: 5 }, () => command(coopApp, ada, v, [{ type: 'buy_animal', building: 2 }])));
        expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
        const after = await mine(coopApp, ada);
        expect(after.farm.buildings[1].animals).toEqual(['hen_brown']);
        expect(after.farm.bag_animals).toEqual({ coop: ['hen_brown'] });
        expect(after.farm.bag.crop_carrot).toBeUndefined();
        // The next batch ends at the shipped 3rd hen (one hen here, at that batch's price and feed): short of carrots, refused, nothing changes.
        const [second] = rules.buildings.coop.livestock!.buy!.batches;
        const short = await command(coopApp, ada, after.farm_version, [{ type: 'buy_animal', building: 2 }]);
        expect(short.statusCode).toBe(422);
        expect(short.json()).toMatchObject({ code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 0, need: second.feed }, parcel: { farm_version: after.farm_version } });
        expect(await mine(coopApp, ada)).toEqual(after);
      } finally { await coopApp.close(); }
    });

    it('C-181 barn over HTTP: the blueprint claimed free, built with coins and materials, two carrots give one milk that stays through re-entry and is picked once', async () => {
      // The shipped numbers (blueprint at farm Lv3, 600 coins + 20 Timber + 10 Stone; SEN-C-776) are farm.test.ts's; here only the price,
      // level and materials are scaled down to what a fresh farm reaches over HTTP: the blueprint at level 1, 2 coins (one Timber sold) and
      // 1 Timber to build. Timing is the shipped one; the feed stays 2 carrots (what a fresh farm grows here; the shipped 5 corn, C-231, is farm.test.ts's).
      const cheap = structuredClone(rules);
      cheap.buildings.barn.livestock = { ...cheap.buildings.barn.livestock!, feed: 'crop_carrot', feed_amount: 2 };
      cheap.buildings.barn.coins = 2;
      cheap.economy.blueprints.barn = { min_level: 1 };
      cheap.buildings.barn.materials = { wood: 1 };
      const barnApp = await appFor(stores, { rules: cheap });
      try {
        const ada = await account(barnApp, 'Ada');
        let v = await withCarrots(barnApp, ada, A);
        const tree = (y: number) => `${A.parcel_id}:outer-groves-v2:wild_pz_tree_20:41,${y}:0`;
        const poor = await command(barnApp, ada, v, [{ type: 'claim_blueprint', blueprint: 'barn' }, { type: 'place_building', building: 'barn', x: 22, y: 22, rotation: 1 }]);
        expect(poor.statusCode).toBe(422);
        expect(poor.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', index: 1, detail: { coins: 0, need: 2 }, parcel: { farm_version: v } });
        // C-236: one tree gives 2 Timber.
        const built = await command(barnApp, ada, v, [{ type: 'gather', object: tree(7) },
          { type: 'sell', item: 'wood', count: 1 }, { type: 'claim_blueprint', blueprint: 'barn' },
          { type: 'place_building', building: 'barn', x: 22, y: 22, rotation: 1 }, ...stock(2), { type: 'feed', building: 2 }]);
        expect(built.statusCode).toBe(200);
        const givenAt = T0 + 60_000 + 7_200_000;   // SEN-C-775: a milk every 2 hours
        expect(built.json().parcel.farm).toMatchObject({ coins: 0, blueprints_claimed: { barn: T0 + 60_000 }, drop_seq: 1,
          buildings: [{ type: 'well' }, { id: 2, type: 'barn', width: 11, depth: 6, rotation: 1, animals: ['cow'], cutouts: [[0, 0, 2, 2]] }],
          drops: [{ id: 1, item: 'milk', amount: 1, building: 2, animal: 0, ready_at: givenAt }] });
        // The gift's Timber and Stone less the well's, the tree's 2 Timber less one sold and one built with.
        expect(built.json().parcel.farm.bag).toEqual({ hoe_starter: 1, seed_carrot: 1, pail: 1, wood: 8, stone: 4 });
        v += 1;
        expect((await command(barnApp, ada, v, [{ type: 'feed', building: 2 }])).json()).toMatchObject({ code: 'NO_FEED', parcel: { farm_version: v } });
        expect((await command(barnApp, ada, v, [{ type: 'claim_blueprint', blueprint: 'barn' }])).json()).toMatchObject({ code: 'BLUEPRINT_CLAIMED' });
        clock = givenAt + 3_600_000;
        expect((await mine(barnApp, ada)).farm.drops).toEqual(built.json().parcel.farm.drops);
        expect((await enter(barnApp, ada)).json().parcel.farm.drops).toHaveLength(1);
        const results = await Promise.all(Array.from({ length: 8 }, () => command(barnApp, ada, v, [{ type: 'pick_up', drop: 1 }])));
        expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
        const after = await mine(barnApp, ada);
        expect(after.farm).toMatchObject({ bag: { milk: 1 }, drops: [] });
        expect((await command(barnApp, ada, after.farm_version, [{ type: 'pick_up', drop: 1 }])).json()).toMatchObject({ code: 'NO_DROP' });
        expect((await command(barnApp, ada, after.farm_version, [{ type: 'sell', item: 'milk', count: 1 }])).json().parcel.farm).toMatchObject({ coins: 45 });
      } finally { await barnApp.close(); }
    });

    it('C-182 sheep pen over HTTP: locked until farm level 5 (SEN-C-776); claimed, built, four Wild Herbs give one wool that stays through re-entry and is picked once', async () => {
      // The shipped rules: a fresh farm (level 1) cannot claim it; the save and its version stay.
      const bob = await account(app, 'Bob');
      await claim(app, bob, B);
      await enter(app, bob);
      const locked = await command(app, bob, 1, [{ type: 'claim_blueprint', blueprint: 'sheep_pen' }]);
      expect(locked.statusCode).toBe(422);
      expect(locked.json()).toMatchObject({ code: 'CONDITION_NOT_MET', detail: { level: 1, min_level: 5 }, parcel: { farm_version: 1 } });
      expect((await mine(app, bob)).farm.blueprints_claimed).toEqual({});
      // The shipped numbers (farm level 5, 1,200 coins + 15 Timber + 15 Stone; SEN-C-776) are farm.test.ts's; here the unlock, price and
      // materials are scaled down to what a fresh farm reaches over HTTP: level 1, 2 coins (one Timber sold) and 1 Timber to build.
      // Feed (4 Wild Herbs) and timing (4 hours, SEN-C-775) are the shipped ones.
      const cheap = structuredClone(rules);
      cheap.economy.blueprints.sheep_pen = { min_level: 1 };
      cheap.buildings.sheep_pen.coins = 2;
      cheap.buildings.sheep_pen.materials = { wood: 1 };
      delete cheap.skills!.level_gifts;   // SEN-C-797: Foraging 2's Wild Herbs would join the four counted into the trough
      const penApp = await appFor(stores, { rules: cheap });
      try {
        const ada = await account(penApp, 'Ada');
        let v = await withCarrots(penApp, ada, A);
        const outer = (model: string, y: number) => `${A.parcel_id}:outer-groves-v2:${model}:41,${y}:0`;
        const built = await command(penApp, ada, v, [{ type: 'gather', object: outer('wild_pz_tree_20', 7) }, { type: 'gather', object: outer('wild_pz_tree_20', 8) },
          ...[11, 12, 13, 14].map(y => ({ type: 'gather', object: outer('wild_pz_flower_20', y) })),
          { type: 'sell', item: 'wood', count: 1 }, { type: 'claim_blueprint', blueprint: 'sheep_pen' },
          { type: 'place_building', building: 'sheep_pen', x: 22, y: 22, rotation: 1 }, ...stock(2), { type: 'feed', building: 2 }]);
        expect(built.statusCode).toBe(200);
        const givenAt = T0 + 60_000 + 14_400_000;   // SEN-C-775: a wool every 4 hours
        expect(built.json().parcel.farm).toMatchObject({ coins: 0, blueprints_claimed: { sheep_pen: T0 + 60_000 }, drop_seq: 1,
          buildings: [{ type: 'well' }, { id: 2, type: 'sheep_pen', width: 6, depth: 6, rotation: 1, animals: ['sheep'] }],
          drops: [{ id: 1, item: 'wool', amount: 1, building: 2, animal: 0, ready_at: givenAt }] });
        expect(built.json().parcel.farm.bag.wild_herb).toBeUndefined();
        v += 1;
        expect((await command(penApp, ada, v, [{ type: 'feed', building: 2 }])).json()).toMatchObject({ code: 'NO_FEED', detail: { item: 'wild_herb' }, parcel: { farm_version: v } });
        expect((await command(penApp, ada, v, [{ type: 'claim_blueprint', blueprint: 'sheep_pen' }])).json()).toMatchObject({ code: 'BLUEPRINT_CLAIMED' });
        clock = givenAt + 3_600_000;
        expect((await mine(penApp, ada)).farm.drops).toEqual(built.json().parcel.farm.drops);
        expect((await enter(penApp, ada)).json().parcel.farm.drops).toHaveLength(1);
        const results = await Promise.all(Array.from({ length: 8 }, () => command(penApp, ada, v, [{ type: 'pick_up', drop: 1 }])));
        expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
        const after = await mine(penApp, ada);
        expect(after.farm).toMatchObject({ bag: { wool: 1 }, drops: [] });
        expect((await command(penApp, ada, after.farm_version, [{ type: 'pick_up', drop: 1 }])).json()).toMatchObject({ code: 'NO_DROP' });
        expect((await command(penApp, ada, after.farm_version, [{ type: 'sell', item: 'wool', count: 1 }])).json().parcel.farm).toMatchObject({ coins: 30 });
      } finally { await penApp.close(); }
    });

    it('C-232 fishing over HTTP: too little Energy cannot cast; the server replays the reel trace; one cast lands one fish however often it is sent', async () => {
      // The C-232 rules alone: no sure bites, no newbie period (C-252 has its own case below).
      const plain = structuredClone(rules);
      delete plain.fishing!.sure_bites;
      plain.energy.blessing.days = 0;
      const app = await appFor(stores, { rules: plain });
      try {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      await enter(app, ada);
      // First visit to the pier: one Starter Rod, once.
      const visit = await command(app, ada, 1, [{ type: 'visit_pier' }]);
      expect(visit.json().parcel.farm).toMatchObject({ bag: { rod_starter: 1 }, fishing: { gifted_at: T0, cast: null } });
      expect((await command(app, ada, 2, [{ type: 'visit_pier' }])).json()).toMatchObject({ code: 'PIER_GIFTED', parcel: { farm_version: 2 } });
      const f = rules.fishing!;
      // Cast: −5 Energy; the tier, seed and bite time are the server's.
      let res = await command(app, ada, 2, [{ type: 'cast_line', spot: SPOT }]);
      expect(res.statusCode).toBe(200);
      const hidden = res.json().parcel.farm.fishing.cast;
      expect(res.json().parcel.farm.energy.value).toBe(195);
      // C-241: until the bite the client gets no tier and no seed, neither in the answer nor on a read, nor on a refusal.
      expect(hidden).toEqual({ at: T0, bite_at: hidden.bite_at, hook_ms: 2200, rod: 'rod_starter', bait: null, spot: SPOT, site: 'dock' });
      clock = hidden.bite_at - 1;
      expect((await mine(app, ada)).farm.fishing.cast).toEqual(hidden);
      const early = await command(app, ada, 3, [{ type: 'reel_line', hook_ms: 0, inputs: '1' }]);
      expect(early.json()).toMatchObject({ code: 'TOO_EARLY', parcel: { farm_version: 3 } });
      expect(early.json().parcel.farm.fishing.cast).toEqual(hidden);
      // At the bite a read gives them; the seed is the server's random number, not one the parcel, time and count give.
      clock = hidden.bite_at;
      const c = (await mine(app, ada)).farm.fishing.cast;
      expect(c).toMatchObject({ ...hidden, rarity: expect.any(Number) });
      expect(Number.isInteger(c.seed) && c.seed >= 0 && c.seed < 2 ** 32).toBe(true);
      expect(c.seed).not.toBe(castSeed(A.parcel_id, T0, 0));
      // A trace played to a catch, sent once the bite and the reel have had their time.
      const tier = reelTier(f, c.rarity, f.rods[0]);
      const sim = initialReel(f, c.seed);
      let inputs = '';
      while (sim.outcome === 'playing') { const held = sim.fish > sim.bar; inputs += held ? '1' : '0'; stepReel(f, sim, held, tier); }
      expect(sim.outcome).toBe('caught');
      // Sent at once (a forged trace): refused, nothing changes.
      clock = c.bite_at + 300;
      res = await command(app, ada, 3, [{ type: 'reel_line', hook_ms: 300, inputs }]);
      expect(res.json()).toMatchObject({ code: 'REEL_INPUT', parcel: { farm_version: 3 } });
      // A trace the replay calls unfinished is refused too; the client never names the outcome or the fish.
      clock = c.bite_at + 300 + inputs.length * f.reel.step_ms;
      res = await command(app, ada, 3, [{ type: 'reel_line', hook_ms: 300, inputs: inputs.slice(0, -2), outcome: 'landed', fish: 'fish_seabass' }]);
      expect(res.json()).toMatchObject({ code: 'REEL_INPUT', detail: { reason: 'unfinished' } });
      // Eight copies of the real reel at once: one is applied, one fish in the bag.
      const results = await Promise.all(Array.from({ length: 8 }, () => command(app, ada, 3, [{ type: 'reel_line', hook_ms: 300, inputs }])));
      expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
      const fish = pickFish(f, c.seed, c.rarity, c.rod, c.bait);
      const after = await mine(app, ada);
      expect(after.farm.bag[fish]).toBe(1);
      expect(after.farm.fishing).toMatchObject({ cast: null, caught: { [fish]: 1 }, last: { result: 'landed', fish } });
      expect((await command(app, ada, after.farm_version, [{ type: 'reel_line', hook_ms: 300, inputs }])).json()).toMatchObject({ code: 'NO_CAST' });
      // It sells at Jasmine's price.
      const sold = await command(app, ada, after.farm_version, [{ type: 'sell', item: fish, count: 1 }]);
      expect(sold.json().parcel.farm.coins).toBe(rules.economy.sell_prices[fish]);
      // Energy: with 4 left a cast is refused and the save stays as it was.
      const tired = structuredClone(plain);
      tired.fishing!.cast_energy = 196;
      tired.fishing!.refund_fail = 0;
      const tiredApp = await appFor(stores, { rules: tired });
      try {
        const bob = await account(tiredApp, 'Bob');
        await claim(tiredApp, bob, B);
        await enter(tiredApp, bob);
        expect((await command(tiredApp, bob, 1, [{ type: 'visit_pier' }, { type: 'cast_line', spot: SPOT }, { type: 'cancel_line' }])).statusCode).toBe(200);
        const v = (await mine(tiredApp, bob)).farm_version;
        // Cancelled before the bite: all 196 back. Cast again and let it get away: 4 left.
        await command(tiredApp, bob, v, [{ type: 'cast_line', spot: SPOT }]);
        const line = (await mine(tiredApp, bob)).farm.fishing.cast;
        expect(line.rarity).toBeUndefined();
        clock = line.bite_at;
        await command(tiredApp, bob, v + 1, [{ type: 'cancel_line' }]);
        const low = await mine(tiredApp, bob);
        expect(low.farm.energy.value).toBe(4);
        const refused = await command(tiredApp, bob, low.farm_version, [{ type: 'cast_line', spot: SPOT }]);
        expect(refused.statusCode).toBe(422);
        expect(refused.json()).toMatchObject({ code: 'NO_ENERGY', detail: { need: 196, have: 4 }, parcel: { farm_version: low.farm_version } });
        expect((await mine(tiredApp, bob)).farm.fishing.cast).toBeNull();
      } finally { await tiredApp.close(); }
      } finally { await app.close(); }
    });

    it('C-297 over HTTP: a cast names a spot near the water; two players may cast from the same spot (SEN-Q-465)', async () => {
      const ada = await account(app, 'Ada');
      const bob = await account(app, 'Bob');
      await claim(app, ada, A);
      await claim(app, bob, B);
      await enter(app, ada);
      await enter(app, bob);
      expect((await command(app, ada, 1, [{ type: 'visit_pier' }])).statusCode).toBe(200);
      expect((await command(app, bob, 1, [{ type: 'visit_pier' }])).statusCode).toBe(200);
      // A spot too far from the water, or none, is refused and nothing changes.
      expect((await command(app, ada, 2, [{ type: 'cast_line', spot: [14, 0] }])).json()).toMatchObject({ code: 'SPOT_FAR', detail: { reach_m: 1 }, parcel: { farm_version: 2 } });
      expect((await command(app, ada, 2, [{ type: 'cast_line' }])).json()).toMatchObject({ code: 'NO_SPOT', parcel: { farm_version: 2 } });
      // Both on the same spot at once: both cast, each save keeps the spot.
      const both = await Promise.all([command(app, ada, 2, [{ type: 'cast_line', spot: SPOT }]), command(app, bob, 2, [{ type: 'cast_line', spot: SPOT }])]);
      for (const r of both) {
        expect(r.statusCode).toBe(200);
        expect(r.json().parcel.farm.fishing.cast.spot).toEqual(SPOT);
      }
    });

    it('C-252 over HTTP: a new account’s first two bites land whatever the trace, once; the third is replayed; a lost fish gives all 5 back in the newbie period', async () => {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      await enter(app, ada);
      const f = rules.fishing!;
      expect((await command(app, ada, 1, [{ type: 'visit_pier' }])).statusCode).toBe(200);
      let v = 2;
      const castAt = async () => {
        const res = await command(app, ada, v, [{ type: 'cast_line', spot: SPOT }]);
        expect(res.statusCode).toBe(200);
        v += 1;
        // C-241: the answer hides the tier and the seed; a read at the bite shows them.
        const hidden = res.json().parcel.farm.fishing.cast;
        expect(hidden).not.toHaveProperty('seed');
        expect(hidden).not.toHaveProperty('rarity');
        clock = hidden.bite_at;
        return (await mine(app, ada)).farm.fishing.cast;
      };
      /** A trace the replay loses: let go, hold on, or hold the bar away from the fish, whichever gets away. */
      const idle = (c: { seed: number; rarity: number }) => {
        const tier = reelTier(f, c.rarity, f.rods[0]);
        for (const hold of [() => false, () => true, (s: ReturnType<typeof initialReel>) => s.fish < s.bar]) {
          const sim = initialReel(f, c.seed);
          let inputs = '';
          while (sim.outcome === 'playing') { const held = hold(sim); inputs += held ? '1' : '0'; stepReel(f, sim, held, tier); }
          if (sim.outcome === 'escaped') return inputs;
        }
        throw new Error('no losing trace');
      };
      for (const n of [1, 2]) {
        const c = await castAt();
        const inputs = idle(c);
        // Too soon for the clock: still refused.
        clock = c.bite_at + 100;
        expect((await command(app, ada, v, [{ type: 'reel_line', hook_ms: 100, inputs }])).json()).toMatchObject({ code: 'REEL_INPUT', detail: { reason: 'too_fast' } });
        // A losing trace, the outcome named by the client, eight copies at once: one fish, the server's.
        clock = c.bite_at + 100 + inputs.length * f.reel.step_ms;
        const results = await Promise.all(Array.from({ length: 8 }, () =>
          command(app, ada, v, [{ type: 'reel_line', hook_ms: 100, inputs, outcome: 'escaped', fish: 'fish_seabass' }])));
        expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
        v += 1;
        const fish = pickFish(f, c.seed, c.rarity, c.rod, c.bait);
        const after = await mine(app, ada);
        expect(after.farm.fishing).toMatchObject({ cast: null, bites: n, last: { result: 'landed', fish } });
        expect((await command(app, ada, v, [{ type: 'reel_line', hook_ms: 100, inputs }])).json()).toMatchObject({ code: 'NO_CAST' });
        clock += 1000;
      }
      // The third: replayed as in C-232 — the losing trace gets away, and in the newbie period all 5 come back.
      const c = await castAt();
      const before = (await mine(app, ada)).farm.energy.value;
      const inputs = idle(c);
      clock = c.bite_at + 100 + inputs.length * f.reel.step_ms;
      const third = await command(app, ada, v, [{ type: 'reel_line', hook_ms: 100, inputs }]);
      expect(third.statusCode).toBe(200);
      expect(third.json().parcel.farm.fishing).toMatchObject({ bites: 3, last: { result: 'escaped', fish: null, refund: 5 } });
      expect(third.json().parcel.farm.energy.value).toBeGreaterThanOrEqual(before + 5);
    });

    it('“abandon and pick again” is refused under the production configuration and leaves the parcel', async () => {
      expect(parcelReselectFromEnv({})).toBe(false);
      expect(parcelReselectFromEnv({ DYNAMIC_FARM_RESELECT: '0' })).toBe(false);
      expect(parcelReselectFromEnv({ DYNAMIC_FARM_RESELECT: 'true' })).toBe(false);
      expect(parcelReselectFromEnv({ DYNAMIC_FARM_RESELECT: '1' })).toBe(true);
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      const res = await app.inject({ method: 'POST', url: '/v1/parcels/mine/abandon', headers: bearer(ada) });
      expect(res.statusCode).toBe(403);
      expect(res.json().code).toBe('RESELECT_DISABLED');
      expect((await mine(app, ada)).parcel_id).toBe(A.parcel_id);
      expect((await claim(app, await account(app, 'Bob'), A)).json().code).toBe('PARCEL_TAKEN');
    });

    it('“abandon and pick again” works under the test configuration: the parcel is free and a new claim starts fresh', async () => {
      const test = await appFor(stores, { reselect: true });
      try {
        const ada = await account(test, 'Ada');
        await claim(test, ada, A);
        await enter(test, ada);
        await command(test, ada, 1, [{ type: 'till', cell: '1,1' }]);
        const res = await test.inject({ method: 'POST', url: '/v1/parcels/mine/abandon', headers: bearer(ada) });
        expect(res.statusCode).toBe(200);
        expect(res.json().abandoned).toEqual({ community_id: 'sf', layer: 0, parcel_id: A.parcel_id });
        expect(await mine(test, ada)).toBeNull();
        expect((await test.inject({ method: 'POST', url: '/v1/parcels/mine/abandon', headers: bearer(ada) })).json().code).toBe('NO_PARCEL');
        expect((await claim(test, await account(test, 'Bob'), A)).statusCode).toBe(201);
        const again = await claim(test, ada, B);
        expect(again.statusCode).toBe(201);
        // A fresh farm reads at full Energy (C-148), the rest as empty.
        expect(again.json().parcel.farm).toEqual({ ...emptyFarm(), energy: { value: 200, at: clock, rested_on: null }, regrow: freshRegrow(clock) });
      } finally { await test.close(); }
    });

    it('C-130 starter zone: a player without a parcel may only claim inside it; outside is refused and nothing is stored', async () => {
      const zoned = await appFor(stores, { starterZones: zones() });
      try {
        const ada = await account(zoned, 'Ada');
        const outside = await claim(zoned, ada, FAR);
        expect(outside.statusCode).toBe(403);
        expect(outside.json()).toMatchObject({ code: 'OUTSIDE_STARTER_ZONE', starter_zone: 'test-zone' });
        expect(await mine(zoned, ada)).toBeNull();
        expect((await owners(zoned, ada, `ids=${FAR.parcel_id}`)).json().parcels[0].owner).toBe('none');
        // A fake centre inside the zone does not help an outside parcel: the zone is judged by parcel id only.
        expect((await claim(zoned, ada, { parcel_id: FAR.parcel_id, center: A.center })).json().code).toBe('OUTSIDE_STARTER_ZONE');
        // The older dataset of the same community is held to the same zone.
        expect((await claim(zoned, ada, FAR, 'sf-dynamic-farm-20261124-r6')).json().code).toBe('OUTSIDE_STARTER_ZONE');
        // Inside: claimed, with the zone's centre for the parcel rather than the one the client sent.
        const inside = await claim(zoned, ada, { parcel_id: A.parcel_id, center: [-122.5, 37.7] });
        expect(inside.statusCode).toBe(201);
        expect(inside.json().parcel).toMatchObject({ parcel_id: A.parcel_id, center: ZONE_CENTER_A });
        expect((await claim(zoned, ada, A)).statusCode).toBe(200);
        // The other rules are unchanged: one parcel per player, first come first served.
        expect((await claim(zoned, ada, B)).json().code).toBe('ALREADY_CLAIMED');
        expect((await claim(zoned, await account(zoned, 'Bob'), A)).json().code).toBe('PARCEL_TAKEN');
        // Guests are still refused before the zone when the server does not allow guest writes.
        expect((await claim(zoned, await guest(zoned), FAR)).json().code).toBe('LOGIN_REQUIRED');
      } finally { await zoned.close(); }
    });

    it('C-130 starter zone: a parcel claimed outside before the zone keeps working and is never taken back', async () => {
      const ada = await account(app, 'Ada');
      expect((await claim(app, ada, FAR)).statusCode).toBe(201);
      const before = await mine(app, ada);
      await enter(app, ada);
      const zoned = await appFor(stores, { starterZones: zones() });
      try {
        expect(await mine(zoned, ada)).toMatchObject({ parcel_id: FAR.parcel_id, center: before.center });
        // A retry of the old claim is not refused by the zone; another parcel answers the existing home as before.
        const retry = await claim(zoned, ada, FAR);
        expect(retry.statusCode).toBe(200);
        expect(retry.json().parcel.parcel_id).toBe(FAR.parcel_id);
        for (const other of [B, { parcel_id: 'p-0001002', center: FAR.center }]) {
          const res = await claim(zoned, ada, other);
          expect(res.statusCode).toBe(409);
          expect(res.json()).toMatchObject({ code: 'ALREADY_CLAIMED', parcel: { parcel_id: FAR.parcel_id } });
        }
        expect((await enter(zoned, ada)).json()).toMatchObject({ granted: false, parcel: { parcel_id: FAR.parcel_id } });
        expect((await command(zoned, ada, 1, [{ type: 'till', cell: '1,1' }])).statusCode).toBe(200);
        const bob = await account(zoned, 'Bob');
        expect((await owners(zoned, bob, `ids=${FAR.parcel_id}`)).json().parcels[0]).toMatchObject({ owner: 'other', nickname: 'Ada' });
        expect((await claim(zoned, bob, FAR)).json().code).toBe('OUTSIDE_STARTER_ZONE');
      } finally { await zoned.close(); }
    });

    it('C-143 starter zone: a parcel too small to claim is refused by the server too, and nothing is stored', async () => {
      const zoned = await appFor(stores, { starterZones: zones() });
      try {
        const ada = await account(zoned, 'Ada');
        const small = await claim(zoned, ada, SMALL);
        expect(small.statusCode).toBe(403);
        expect(small.json()).toMatchObject({ code: 'PARCEL_TOO_SMALL', starter_zone: 'test-zone' });
        expect(await mine(zoned, ada)).toBeNull();
        expect((await owners(zoned, ada, `ids=${SMALL.parcel_id}`)).json().parcels[0].owner).toBe('none');
        // The older dataset of the same community is held to the same list.
        expect((await claim(zoned, ada, SMALL, 'sf-dynamic-farm-20261124-r6')).json().code).toBe('PARCEL_TOO_SMALL');
        // Claimable parcels are claimed as before; afterwards a too-small one answers the home like any other parcel.
        expect((await claim(zoned, ada, A)).statusCode).toBe(201);
        expect((await claim(zoned, ada, SMALL)).json()).toMatchObject({ code: 'ALREADY_CLAIMED', parcel: { parcel_id: A.parcel_id } });
        // The map still sees it as a parcel inside the zone (the client judges the size itself).
        const view = await zoned.inject({ method: 'GET', url: `/v1/parcels/starter-zone?dataset_version=${DATASET}` });
        expect(view.json().zone.parcel_ids).toContain(SMALL.parcel_id);
      } finally { await zoned.close(); }
    });

    it('C-143 starter zone: a too-small parcel claimed before keeps working and is never taken back', async () => {
      const ada = await account(app, 'Ada');
      expect((await claim(app, ada, SMALL)).statusCode).toBe(201);
      await enter(app, ada);
      const zoned = await appFor(stores, { starterZones: zones() });
      try {
        expect(await mine(zoned, ada)).toMatchObject({ parcel_id: SMALL.parcel_id });
        const retry = await claim(zoned, ada, SMALL);
        expect(retry.statusCode).toBe(200);
        expect(retry.json().parcel.parcel_id).toBe(SMALL.parcel_id);
        expect((await claim(zoned, ada, A)).json()).toMatchObject({ code: 'ALREADY_CLAIMED', parcel: { parcel_id: SMALL.parcel_id } });
        expect((await enter(zoned, ada)).json()).toMatchObject({ granted: false, parcel: { parcel_id: SMALL.parcel_id } });
        expect((await command(zoned, ada, 1, [{ type: 'till', cell: '1,1' }])).statusCode).toBe(200);
        const bob = await account(zoned, 'Bob');
        expect((await owners(zoned, bob, `ids=${SMALL.parcel_id}`)).json().parcels[0]).toMatchObject({ owner: 'other', nickname: 'Ada' });
        expect((await claim(zoned, bob, SMALL)).json().code).toBe('PARCEL_TOO_SMALL');
      } finally { await zoned.close(); }
    });

    it('C-130 starter zone switched off: claims anywhere, as before', async () => {
      const off = await appFor(stores, { starterZones: zones(false) });
      try {
        expect((await claim(off, await account(off, 'Ada'), FAR)).statusCode).toBe(201);
        const zone = await off.inject({ method: 'GET', url: `/v1/parcels/starter-zone?dataset_version=${DATASET}` });
        expect(zone.json()).toMatchObject({ enabled: false, zone: null });
      } finally { await off.close(); }
    });

    it('C-130 one player racing an outside and an inside claim at once gets only the inside one', async () => {
      const zoned = await appFor(stores, { starterZones: zones() });
      try {
        const ada = await account(zoned, 'Ada');
        const results = await Promise.all([claim(zoned, ada, FAR), claim(zoned, ada, A), claim(zoned, ada, FAR)]);
        // The outside claims are refused, or answer the inside home if it landed first; none is stored.
        expect(results[1].statusCode).toBe(201);
        for (const r of [results[0], results[2]]) expect(['OUTSIDE_STARTER_ZONE', 'ALREADY_CLAIMED']).toContain(r.json().code);
        expect((await mine(zoned, ada)).parcel_id).toBe(A.parcel_id);
        expect((await owners(zoned, ada, `ids=${FAR.parcel_id}`)).json().parcels[0].owner).toBe('none');
      } finally { await zoned.close(); }
    });

    it('C-130 the starter zone is public: boundary, landing point and parcel ids; unknown datasets are refused', async () => {
      const zoned = await appFor(stores, { starterZones: zones() });
      try {
        const res = await zoned.inject({ method: 'GET', url: `/v1/parcels/starter-zone?dataset_version=${DATASET}` });
        expect(res.statusCode).toBe(200);
        expect(res.json()).toEqual({ enabled: true, server_time: T0, zone: { id: 'test-zone', community_id: 'sf', name: 'Test',
          dataset_version: DATASET, boundary: zones().zones[0].boundary, center: [-122.42, 37.775], zoom: 17,
          parcel_ids: [A.parcel_id, B.parcel_id, SMALL.parcel_id] } });
        expect((await zoned.inject({ method: 'GET', url: '/v1/parcels/starter-zone?dataset_version=other' })).statusCode).toBe(422);
        expect((await zoned.inject({ method: 'GET', url: '/v1/parcels/starter-zone' })).statusCode).toBe(400);
        const none = await app.inject({ method: 'GET', url: `/v1/parcels/starter-zone?dataset_version=${DATASET}` });
        expect(none.json()).toMatchObject({ enabled: false, zone: null });
      } finally { await zoned.close(); }
    });

    it('C-191 the board the read shows is the one the commands find; a delivery pays, refills the slot and is saved', async () => {
      const ada = await account(app, 'Ada');
      const version = await withCarrots(app, ada, A);
      // Read twice with no command between: the same two requests, drawn at the first entry (T0), not at the read.
      const first = (await mine(app, ada)).farm.board;
      clock = T0 + 3_600_000;
      const read = await mine(app, ada);
      expect(read.farm.board).toEqual(first);
      expect(first.slots.map((sl: { req: { id: number; drawn_at: number } }) => [sl.req.id, sl.req.drawn_at])).toEqual([[1, T0], [2, T0]]);
      // At T0 the first entry draws 5 carrots (slot 1) and 4 timber (slot 2), as request_cases.json's first case (C-197 counts).
      expect(first.slots.map((sl: { req: { item: string; qty: number } }) => [sl.req.item, sl.req.qty])).toEqual([['crop_carrot', 5], ['wood', 4]]);
      // Only 2 carrots: refused, the save and its version unchanged.
      const short = await command(app, ada, version, [{ type: 'deliver_request', request: 1 }]);
      expect(short.statusCode).toBe(422);
      expect(short.json()).toMatchObject({ code: 'NOT_ENOUGH', detail: { item: 'crop_carrot', have: 2, need: 5 }, parcel: { farm_version: version } });
      // Two trees for the four timber (C-236: 2 each), then deliver it: Jasmine's 2 × 4 + 10 (SEN-Q-281).
      const trees = [41, 42].map(x => ({ type: 'gather', object: `${A.parcel_id}:outer-groves-v2:wild_pz_tree_20:${x},7:0` }));
      const res = await command(app, ada, version, [...trees, { type: 'deliver_request', request: 2 }]);
      expect(res.statusCode).toBe(200);
      const farm = res.json().parcel.farm;
      expect(farm.coins).toBe(4 * 2 + 10);
      // SEN-C-776: the gift's Timber less the well's 2 stays.
      expect(farm.bag.wood).toBe(8);
      expect(farm.requests_done).toBe(1);
      expect(farm.board.slots[1].req).toMatchObject({ id: 3, drawn_at: T0 + 3_600_000, status: 'open' });
      expect(farm.board.slots[0].req).toEqual(first.slots[0].req);
      expect((await mine(app, ada)).farm).toEqual(farm);
    });
  });
}

describe.skipIf(!DSN)('PgStore: dynamic farm parcels across processes and restarts', () => {
  beforeEach(async () => { await truncateAll(pool!); clock = T0; });

  const pgStores = (p: pg.Pool): Stores => ({
    store: new PgStore({ pool: p, content, contentVersion: CV, timezone: () => 'America/Los_Angeles', plot: plotFor(content), now: () => clock }),
    parcels: new PgParcelStore(p),
  });

  it('two server processes racing for one parcel: exactly one claim lands', async () => {
    const other = new pg.Pool({ connectionString: DSN, max: 20 });
    const one = await appFor(pgStores(pool!), { guestWrites: true }), two = await appFor(pgStores(other), { guestWrites: true });
    try {
      for (let round = 0; round < 5; round++) {
        const parcel = { parcel_id: `p-race${round}`, center: A.center };
        const tokens = await Promise.all(Array.from({ length: 10 }, (_, i) => guest(i % 2 ? two : one)));
        const results = await Promise.all(tokens.map((t, i) => claim(i % 2 ? two : one, t, parcel)));
        expect(results.filter(r => r.statusCode === 201)).toHaveLength(1);
        expect(results.filter(r => r.statusCode === 409 && r.json().code === 'PARCEL_TAKEN')).toHaveLength(9);
        const rows = await pool!.query('SELECT count(*)::int AS n FROM parcel_claims WHERE parcel_id = $1', [parcel.parcel_id]);
        expect(rows.rows[0].n).toBe(1);
      }
    } finally { await one.close(); await two.close(); await other.end(); }
  });

  it('one player racing for several parcels at once still gets only one', async () => {
    const app = await appFor(pgStores(pool!), { guestWrites: true });
    try {
      const token = await guest(app);
      const results = await Promise.all(Array.from({ length: 8 }, (_, i) => claim(app, token, { parcel_id: `p-many${i}`, center: A.center })));
      expect(results.filter(r => r.statusCode === 201)).toHaveLength(1);
      expect(results.filter(r => r.statusCode === 409).map(r => r.json().code)).toEqual(Array(7).fill('ALREADY_CLAIMED'));
      expect((await pool!.query('SELECT count(*)::int AS n FROM parcel_claims')).rows[0].n).toBe(1);
    } finally { await app.close(); }
  });

  it('the parcel farm written before a restart reads back after it', async () => {
    const before = new pg.Pool({ connectionString: DSN, max: 5 });
    const app = await appFor(pgStores(before));
    const ada = await account(app, 'Ada');
    await claim(app, ada, A);
    await enter(app, ada);
    await command(app, ada, 1, [{ type: 'place_house', x: 6, y: 6 }, { type: 'clear_obstacle', cell: '1,2' }, { type: 'till', cell: '1,2' },
      { type: 'sow', cell: '1,2', crop: 'crop_carrot' }, WELL, ...wet(2, '1,2')]);
    const saved = await mine(app, ada);
    await app.close();
    await before.end();

    // A new process: new pool, new stores, migrations run again on start.
    clock = T0 + 5 * 60_000;
    const after = new pg.Pool({ connectionString: DSN, max: 5 });
    await migrate(after);
    const restarted = await appFor(pgStores(after));
    try {
      const read = await mine(restarted, ada);
      expect(read).toEqual(saved);
      expect(read.farm).toMatchObject({ house: { x: 6, y: 6 }, cleared: ['1,2'], tilled: ['1,2'], pail_water: 2, grants: { watering: T0 },
        crops: { '1,2': { crop: 'crop_carrot', planted_at: T0, ripe_at: T0 + 60_000, watered_at: T0 } }, bag: { hoe_starter: 1, seed_carrot: 2, pail: 1 }, welcomed_at: T0 });
      // Reopening after the restart does not give the first-entry gift or the watering grant again.
      expect((await enter(restarted, ada)).json()).toMatchObject({ granted: false, gift: {}, parcel: { farm_version: read.farm_version, farm: { bag: { hoe_starter: 1, seed_carrot: 2, pail: 1 } } } });
      const harvested = await command(restarted, ada, read.farm_version, [{ type: 'harvest', cell: '1,2' }]);
      expect(harvested.json().parcel.farm.bag.crop_carrot).toBe(1);
    } finally { await restarted.close(); await after.end(); }
  });

  it('C-58 coins and gather records written before a restart read back after it', async () => {
    const before = new pg.Pool({ connectionString: DSN, max: 5 });
    const app = await appFor(pgStores(before));
    const ada = await account(app, 'Ada');
    const v = await withCarrots(app, ada, A);
    const tree = `${A.parcel_id}:outer-groves-v2:wild_pz_tree_20:41,7:0`;
    expect((await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 2 }, { type: 'gather', object: tree }])).statusCode).toBe(200);
    const saved = await mine(app, ada);
    await app.close();
    await before.end();

    const after = new pg.Pool({ connectionString: DSN, max: 5 });
    await migrate(after);
    const restarted = await appFor(pgStores(after));
    try {
      const read = await mine(restarted, ada);
      expect(read).toEqual(saved);
      // SEN-C-776: the gift's 10 Timber less the well's 2, plus the tree's 2; the coop's blueprint is there from the start.
      expect(read.farm).toMatchObject({ coins: 24, sales: 1, gathered: { [tree]: T0 + 60_000 }, blueprints_claimed: {}, bag: { wood: 10 } });
      expect((await command(restarted, ada, read.farm_version, [{ type: 'gather', object: tree }])).json().code).toBe('NOT_RESPAWNED');
      expect((await command(restarted, ada, read.farm_version, [{ type: 'claim_blueprint', blueprint: 'coop' }])).json().code).toBe('BLUEPRINT_CLAIMED');
    } finally { await restarted.close(); await after.end(); }
  });

  it('C-154 an egg on the ground written before a restart reads back after it and is picked once across two processes', async () => {
    const before = new pg.Pool({ connectionString: DSN, max: 5 });
    const app = await appFor(pgStores(before));
    const ada = await account(app, 'Ada');
    const v = await withCarrots(app, ada, A);
    // SEN-C-776: the coop's blueprint is there from the start (nothing to claim); the gift's Timber and Stone build it.
    expect((await command(app, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 1 },
      { type: 'place_building', building: 'coop', x: 22, y: 22, rotation: 1 }, ...stock(2), { type: 'feed', building: 2 }])).statusCode).toBe(200);
    const saved = await mine(app, ada);
    await app.close();
    await before.end();

    clock = T0 + 60_000 + 120_000;
    const after = new pg.Pool({ connectionString: DSN, max: 5 });
    const other = new pg.Pool({ connectionString: DSN, max: 5 });
    await migrate(after);
    const one = await appFor(pgStores(after)), two = await appFor(pgStores(other));
    try {
      const read = await mine(one, ada);
      expect(read.farm.drops).toEqual(saved.farm.drops);
      expect(read.farm.drops).toHaveLength(1);
      const results = await Promise.all(Array.from({ length: 6 }, (_, i) => command(i % 2 ? two : one, ada, read.farm_version, [{ type: 'pick_up', drop: 1 }])));
      expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
      const row = await pool!.query('SELECT farm_state FROM parcel_claims WHERE parcel_id = $1', [A.parcel_id]);
      // SEN-C-752: the egg went into the bag (with the player), the ground's drops and their numbering stay on the parcel.
      expect(row.rows[0].farm_state).toMatchObject({ bag: { egg: 1 }, plots: [{ parcel_id: A.parcel_id, drops: [], drop_seq: 1 }] });
      expect(farmFor(row.rows[0].farm_state, A.parcel_id)).toMatchObject({ bag: { egg: 1 }, drops: [], drop_seq: 1 });
    } finally { await one.close(); await two.close(); await after.end(); await other.end(); }
  });

  it('C-58 two server processes selling the same request at once: coins are paid once', async () => {
    const other = new pg.Pool({ connectionString: DSN, max: 20 });
    const one = await appFor(pgStores(pool!)), two = await appFor(pgStores(other));
    try {
      const ada = await account(one, 'Ada');
      const v = await withCarrots(one, ada, A);
      const results = await Promise.all(Array.from({ length: 10 }, (_, i) => command(i % 2 ? two : one, ada, v, [{ type: 'sell', item: 'crop_carrot', count: 1 }])));
      expect(results.filter(r => r.statusCode === 200)).toHaveLength(1);
      expect(results.filter(r => r.statusCode === 409)).toHaveLength(9);
      const row = await pool!.query('SELECT farm_state, farm_version FROM parcel_claims WHERE parcel_id = $1', [A.parcel_id]);
      expect(row.rows[0]).toMatchObject({ farm_version: v + 1, farm_state: { coins: 12, sales: 1, bag: { crop_carrot: 1 } } });
    } finally { await one.close(); await two.close(); await other.end(); }
  });

  it('C-58 a C-31 era save without coins reads as 0 coins and keeps everything else; the first sale writes the new fields', async () => {
    const app = await appFor(pgStores(pool!));
    try {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      const legacy = { v: 1, house: { model: 'cottage', x: 6, y: 6, width: 3, depth: 3, rotation: 0, built_at: T0 }, cleared: ['1,2'], tilled: ['1,2'],
        crops: {}, bag: { hoe_starter: 1, seed_carrot: 2, crop_carrot: 1 }, welcomed_at: T0 };
      await pool!.query('UPDATE parcel_claims SET farm_state = $1, farm_version = 4 WHERE parcel_id = $2', [JSON.stringify(legacy), A.parcel_id]);
      // C-150: the old house reads as building 1, a cottage, where it stood and facing as it did; house stays for old clients.
      const buildings = [{ id: 1, type: 'cottage', ...legacy.house }];
      // C-148: a save from before Energy also reads at full Energy, nothing else changes.
      const full = { value: 200, at: clock, rested_on: null };
      // C-151: and as an empty pail, no one-off grant given yet. C-152: and at farm level 1.
      // C-154: and with nothing on the ground yet. C-191: and with no requests done; the read shows the board drawn now, not saved.
      // C-224: and with an empty kitchen.
      const drawn = withEconomy(legacy as unknown as ParcelFarmState);
      settleBoard(rules, drawn, clock);
      // C-307: the refresh's progress noted from now, and the empty tilled cell counting as empty from now.
      const regrow = { regrow: freshRegrow(clock), idle: { '1,2': clock } };
      expect((await mine(app, ada)).farm).toEqual({ ...legacy, buildings, coins: 0, sales: 0, gathered: {}, blueprints_claimed: {}, drops: [], drop_seq: 0,
        pail_water: 0, grants: {}, level: 1, energy: full, board: drawn.board, requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen(), ...regrow });
      // Re-entering an old save gives no first-entry gift; it gets the watering grant (C-151) once, which writes the new fields.
      // C-231: the barn owners' corn is noted on the same entry, none given (no barn).
      expect((await enter(app, ada)).json()).toMatchObject({ granted: false, gift: WATERING, parcel: { farm_version: 5 } });
      const bag = { hoe_starter: 1, seed_carrot: 2, crop_carrot: 1, ...WATERING };
      const entered = { ...legacy, buildings, bag, coins: 0, sales: 0, gathered: {}, blueprints_claimed: {}, drops: [], drop_seq: 0, pail_water: 0,
        grants: { watering: clock, barn_corn: clock }, level: 1, board: emptyBoard(), requests_done: 0, seed_aid_day: null, kitchen: emptyKitchen(), ...regrow,
        // SEN-C-848: the entry also sets the save's roll key (kept in the save, never shown).
        roll_key: expect.stringMatching(/^[0-9a-f]{64}$/) };
      // SEN-C-752: the first write stores the old save by parcel: everything on the ground goes to the first parcel, nothing is lost.
      const first = (await pool!.query('SELECT farm_state FROM parcel_claims WHERE parcel_id = $1', [A.parcel_id])).rows[0].farm_state as FarmSave;
      expect(farmFor(first, A.parcel_id)).toEqual(entered);
      expect(first.plots).toEqual([{ parcel_id: A.parcel_id, buildings: [{ ...buildings[0], parcel: A.parcel_id }], cleared: ['1,2'], tilled: ['1,2'],
        crops: {}, gathered: {}, drops: [], drop_seq: 0, ...regrow }]);
      for (const key of ['buildings', 'house', 'cleared', 'tilled', 'crops', 'gathered', 'drops', 'drop_seq', 'regrow', 'idle', 'land_steps', 'land_cap']) expect(first).not.toHaveProperty(key);
      expect((await enter(app, ada)).json()).toMatchObject({ granted: false, gift: {}, parcel: { farm_version: 5 } });
      const sold = await command(app, ada, 5, [{ type: 'sell', item: 'crop_carrot', count: 1 }]);
      expect(sold.statusCode).toBe(200);
      const stored = (await pool!.query('SELECT farm_state FROM parcel_claims WHERE parcel_id = $1', [A.parcel_id])).rows[0].farm_state;
      // The sale settles the board first, so the save now holds the board the read showed.
      expect(farmFor(stored, A.parcel_id)).toEqual({ ...entered, bag: { hoe_starter: 1, seed_carrot: 2, ...WATERING }, coins: 12, sales: 1, energy: full, board: drawn.board });
      expect(stored.plots).toEqual(first.plots);
    } finally { await app.close(); }
  });

  it('C-136 two server processes entering one r4 claim with r6 at once: it moves once and gives back once', async () => {
    const other = new pg.Pool({ connectionString: DSN, max: 20 });
    const one = await appFor(pgStores(pool!)), two = await appFor(pgStores(other));
    try {
      const ada = await account(one, 'Ada');
      const before = await r4Farm(one, ada);
      const results = await Promise.all(Array.from({ length: 10 }, (_, i) => enterAs(i % 2 ? two : one, ada, R6)));
      expect(results.map(r => r.statusCode)).toEqual(Array(10).fill(200));
      const row = await pool!.query('SELECT dataset_version, farm_version, farm_state FROM parcel_claims WHERE parcel_id = $1', [A.parcel_id]);
      // SEN-C-848: the save keeps the roll key set when it was claimed (the client's view never shows it).
      const want = { ...saveFor(null, A.parcel_id, rebased(before) as unknown as ParcelFarmState), roll_key: expect.stringMatching(/^[0-9a-f]{64}$/) };
      expect(row.rows[0]).toEqual({ dataset_version: R6, farm_version: 5, farm_state: want });
    } finally { await one.close(); await two.close(); await other.end(); }
  });

  it('deleting the account frees the parcel', async () => {
    const stores = pgStores(pool!);
    const app = await appFor(stores);
    try {
      const ada = await account(app, 'Ada');
      await claim(app, ada, A);
      const res = await app.inject({ method: 'DELETE', url: '/v1/users/me', headers: bearer(ada), payload: { password: 'correct horse' } });
      expect(res.statusCode).toBe(200);
      expect((await pool!.query('SELECT count(*)::int AS n FROM parcel_claims')).rows[0].n).toBe(0);
      expect((await claim(app, await account(app, 'Bob'), A)).statusCode).toBe(201);
    } finally { await app.close(); }
  });
});
