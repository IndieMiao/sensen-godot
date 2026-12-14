/**
 * SEN-C-805（所有者 SEN-Q-1233 第 ① 条选 A）：清档后老玩家一次免费重选起步地。只一次，用过、放弃或进了农场就没有；新玩家照常先到先得
 * 认领，没有这次机会；主农场照旧不能放弃（SEN-Q-1245）。HTTP 场景跑内存和 PostgreSQL 两套存储。
 */
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import pg from 'pg';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import type { Store } from '../../src/http/store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { emptyFarm, welcome, withEconomy, type ParcelFarmState } from '../../src/parcels/farm.js';
import { closeRepick, repickOpen } from '../../src/parcels/repick.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelStore } from '../../src/parcels/store.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';
import type { StarterZones } from '../../src/parcels/starter_zone.js';
import { wipeFarmState } from '../../src/ops/farm_wipe.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 11, 14, 4);
/** 清档换成的新档（换代号 1，衣柜带回）。 */
const wiped = (): ParcelFarmState => wipeFarmState({ parts_bought: { hat_01: T0 - 1000 } }, 1, 'keep', {}).state;

describe('who has the free re-pick (repickOpen)', () => {
  it('only a wiped save (generation ≥ 1) not yet entered, used or declined', () => {
    expect(repickOpen(wiped())).toBe(true);
    // A new player's save (claimed after the wipe): no generation.
    expect(repickOpen(emptyFarm())).toBe(false);
    // Entered since the wipe (the welcome gift is out).
    expect(repickOpen(welcome(rules, wiped(), T0)!)).toBe(false);
    expect(repickOpen(closeRepick(wiped(), 'moved', T0))).toBe(false);
    expect(repickOpen(closeRepick(wiped(), 'kept', T0))).toBe(false);
  });

  it('the record follows the save; a malformed one reads as never used', () => {
    expect(withEconomy(closeRepick(wiped(), 'kept', T0)).repick).toEqual({ kind: 'kept', at: T0 });
    for (const bad of [{ kind: 'gone', at: T0 }, { kind: 'moved' }, { kind: 'moved', at: -1 }, 'moved', []])
      expect(withEconomy({ ...wiped(), repick: bad } as unknown as ParcelFarmState).repick).toBeUndefined();
    expect(closeRepick(wiped(), 'moved', T0)).not.toBe(wiped());
  });
});

// HTTP: both stores.
const DSN = process.env.TEST_DATABASE_URL;
const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const DATASET = 'sf-dynamic-farm-20261118-r4';
/** Ann 清档前的小地块，和起步区里的另外几块。 */
const OLD = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
const BIG = { parcel_id: 'p-3512002', center: [-122.4180, 37.7752] };
const OTHER = { parcel_id: 'p-3512003', center: [-122.4170, 37.7755] };
const SMALL = { parcel_id: 'p-3512004', center: [-122.4160, 37.7756] };
const OUTSIDE = { parcel_id: 'p-0001001', center: [-122.5100, 37.7000] };
let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 20 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

type Stores = { store: Store; parcels: ParcelStore };
const makers: [string, boolean, (now: () => number) => Stores][] = [
  ['MemoryStore', true, now => {
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now, contentVersion: CV });
    return { store, parcels: new MemoryParcelStore(id => store.displayNameOf(id), id => store.playerActivity(id)) };
  }],
  ['PgStore', Boolean(DSN), now => ({
    store: new PgStore({ pool: pool!, content, contentVersion: CV, timezone: () => 'America/Los_Angeles', plot: plotFor(content), now }),
    parcels: new PgParcelStore(pool!),
  })],
];
const zones: StarterZones = { enabled: true, zones: [{
  id: 'test-zone', community_id: 'sf', name: 'Test', dataset_version: DATASET,
  boundary: [[-122.43, 37.77], [-122.41, 37.77], [-122.41, 37.78], [-122.43, 37.78], [-122.43, 37.77]],
  center: [-122.42, 37.775], zoom: 17, min_core_cells: 400,
  parcels: new Map([OLD, BIG, OTHER, SMALL].map(p => [p.parcel_id, [p.center[0], p.center[1]] as [number, number]])), too_small: new Set([SMALL.parcel_id]),
}] };

for (const [name, enabled, make] of makers) {
  describe.skipIf(!enabled)(`${name}: the one free re-pick of the starting parcel after the wipe (SEN-C-805)`, () => {
    let clock = T0;
    let stores: Stores;
    let app: FastifyInstance;
    beforeEach(async () => {
      if (pool && name === 'PgStore') await truncateAll(pool);
      clock = T0;
      stores = make(() => clock);
      app = await buildApp({ store: stores.store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
        regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock, realtimeEnabled: false,
        parcels: { store: stores.parcels, rules, reselect: false, starterZones: zones } });
    });
    afterEach(async () => { await app.close(); });
    const bearer = (token: string) => ({ authorization: `Bearer ${token}` });
    const account = async (n: string): Promise<string> => {
      const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
        payload: { email: `${n.toLowerCase()}@example.com`, password: 'correct horse', display_name: n } });
      expect(res.statusCode).toBe(201);
      return res.json().token;
    };
    const call = (token: string, method: 'GET' | 'POST', url: string, payload?: unknown) => app.inject({ method, url, headers: bearer(token), payload: payload as object });
    const claim = (token: string, parcel: { parcel_id: string; center: number[] }) =>
      call(token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...parcel });
    const repick = (token: string, parcel: { parcel_id: string; center: number[] }) =>
      call(token, 'POST', '/v1/parcels/mine/repick', { dataset_version: DATASET, ...parcel });
    const mine = async (token: string) => (await call(token, 'GET', '/v1/parcels/mine')).json();
    const owner = async (token: string, id: string) =>
      (await call(token, 'GET', `/v1/parcels?dataset_version=${DATASET}&ids=${id}`)).json().parcels[0].owner as string;
    /** 一个清档前就有地的老玩家：认领、进过、玩过，然后清档（存档换成新档，认领行留着）。 */
    const oldPlayer = async (n: string, parcel = OLD) => {
      const token = await account(n);
      expect((await claim(token, parcel)).statusCode).toBe(201);
      await call(token, 'POST', '/v1/parcels/mine/enter');
      const p = (await stores.parcels.byParcel('sf', 0, parcel.parcel_id))!;
      expect((await stores.parcels.updateFarm(p.player_id, p.farm_version, () => ({ ok: true, state: wiped() }), clock)).kind).toBe('applied');
      return token;
    };

    it('an old player moves once to a free starter-zone parcel; the old one is free again; never a second time', async () => {
      const ann = await oldPlayer('Ann');
      const before = await mine(ann);
      expect(before).toMatchObject({ repick: true, parcel: { parcel_id: OLD.parcel_id, farm: { generation: 1, welcomed_at: null } } });
      clock += 60_000;
      const moved = await repick(ann, BIG);
      expect(moved.statusCode).toBe(201);
      expect(moved.json().parcel).toMatchObject({ parcel_id: BIG.parcel_id, center: BIG.center, claimed_at: clock,
        farm: { generation: 1, welcomed_at: null, coins: 0, level: 1, parts_bought: { hat_01: T0 - 1000 }, repick: { kind: 'moved', at: clock } } });
      expect(moved.json().parcel.farm_version).toBeGreaterThan(before.parcel.farm_version);
      expect(moved.json().plots.map((p: { parcel_id: string }) => p.parcel_id)).toEqual([BIG.parcel_id]);
      expect(await mine(ann)).toMatchObject({ repick: false, parcel: { parcel_id: BIG.parcel_id } });
      expect(await owner(ann, OLD.parcel_id)).toBe('none');
      expect(await owner(ann, BIG.parcel_id)).toBe('mine');
      // A lost answer retried: the same parcel, 200, nothing changes.
      const retry = await repick(ann, BIG);
      expect(retry.statusCode).toBe(200);
      expect(retry.json().parcel.farm_version).toBe(moved.json().parcel.farm_version);
      // Only once.
      const again = await repick(ann, OTHER);
      expect(again.statusCode).toBe(409);
      expect(again.json()).toMatchObject({ code: 'REPICK_UNAVAILABLE', parcel: { parcel_id: BIG.parcel_id } });
      expect(await owner(ann, OTHER.parcel_id)).toBe('none');
      // A command from the old version is a version conflict (the phone reads the farm again).
      const stale = await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: before.parcel.farm_version, commands: [{ type: 'till', cell: '1,1' }] });
      expect(stale.statusCode).toBe(409);
      // The new home is entered as a new farm: the welcome gift.
      expect((await call(ann, 'POST', '/v1/parcels/mine/enter')).json()).toMatchObject({ granted: true, parcel: { parcel_id: BIG.parcel_id } });
      // First come, first served: the parcel Ann left is anyone's.
      const ben = await account('Ben');
      expect((await claim(ben, OLD)).statusCode).toBe(201);
    });

    it('a new player has no re-pick and claims as before (first come, first served, no draw)', async () => {
      const ann = await oldPlayer('Ann');
      const cid = await account('Cid');
      expect(await mine(cid)).toMatchObject({ repick: false, parcel: null });
      expect((await repick(cid, OTHER)).json().code).toBe('NO_PARCEL');
      // Cid takes the big parcel first: Ann can no longer move there, and keeps her chance.
      expect((await claim(cid, BIG)).statusCode).toBe(201);
      expect(await mine(cid)).toMatchObject({ repick: false, parcel: { parcel_id: BIG.parcel_id, farm: { welcomed_at: null } } });
      expect((await repick(cid, OTHER)).json()).toMatchObject({ code: 'REPICK_UNAVAILABLE', parcel: { parcel_id: BIG.parcel_id } });
      expect((await claim(cid, OTHER)).json().code).toBe('ALREADY_CLAIMED');
      const taken = await repick(ann, BIG);
      expect(taken.statusCode).toBe(409);
      expect(taken.json().code).toBe('PARCEL_TAKEN');
      expect(await mine(ann)).toMatchObject({ repick: true, parcel: { parcel_id: OLD.parcel_id } });
      // Someone else's old parcel is taken too.
      const dee = await oldPlayer('Dee', OTHER);
      expect((await repick(ann, OTHER)).json().code).toBe('PARCEL_TAKEN');
      expect((await repick(dee, OLD)).json().code).toBe('PARCEL_TAKEN');
    });

    it('the starter zone rules of a new claim apply: outside it or too small is refused and the chance kept', async () => {
      const ann = await oldPlayer('Ann');
      expect((await repick(ann, OUTSIDE)).json()).toMatchObject({ code: 'OUTSIDE_STARTER_ZONE', starter_zone: 'test-zone' });
      expect((await repick(ann, SMALL)).json()).toMatchObject({ code: 'PARCEL_TOO_SMALL' });
      expect((await call(ann, 'POST', '/v1/parcels/mine/repick', { dataset_version: 'nope', ...BIG })).json().code).toBe('UNKNOWN_DATASET');
      expect((await call(ann, 'POST', '/v1/parcels/mine/repick', { dataset_version: DATASET, parcel_id: 'x' })).statusCode).toBe(400);
      expect(await mine(ann)).toMatchObject({ repick: true, parcel: { parcel_id: OLD.parcel_id } });
    });

    it('declined, or the farm entered first, it is gone; the old parcel stays home', async () => {
      const ann = await oldPlayer('Ann');
      const kept = await call(ann, 'POST', '/v1/parcels/mine/repick/decline');
      expect(kept.statusCode).toBe(200);
      expect(kept.json()).toMatchObject({ repick: false, parcel: { parcel_id: OLD.parcel_id, farm: { repick: { kind: 'kept', at: clock }, welcomed_at: null } } });
      expect(await mine(ann)).toMatchObject({ repick: false });
      expect((await repick(ann, BIG)).json().code).toBe('REPICK_UNAVAILABLE');
      // Declining again is not an error.
      expect((await call(ann, 'POST', '/v1/parcels/mine/repick/decline')).statusCode).toBe(200);
      const ben = await oldPlayer('Ben', BIG);
      expect(await mine(ben)).toMatchObject({ repick: true });
      await call(ben, 'POST', '/v1/parcels/mine/enter');
      expect(await mine(ben)).toMatchObject({ repick: false });
      expect((await repick(ben, OTHER)).json().code).toBe('REPICK_UNAVAILABLE');
      const cid = await account('Cid');
      expect((await call(cid, 'POST', '/v1/parcels/mine/repick/decline')).statusCode).toBe(404);
    });

    it('the main farm still cannot be given up (SEN-Q-1245), before or after the move', async () => {
      const ann = await oldPlayer('Ann');
      expect((await call(ann, 'POST', '/v1/parcels/mine/plots/abandon', { parcel_id: OLD.parcel_id })).json().code).toBe('HOME_PLOT');
      expect((await call(ann, 'POST', '/v1/parcels/mine/abandon')).json().code).toBe('RESELECT_DISABLED');
      expect((await repick(ann, BIG)).statusCode).toBe(201);
      expect((await call(ann, 'POST', '/v1/parcels/mine/plots/abandon', { parcel_id: BIG.parcel_id })).json().code).toBe('HOME_PLOT');
      expect((await call(ann, 'POST', '/v1/parcels/mine/abandon')).json().code).toBe('RESELECT_DISABLED');
    });

    it('two moves at once: one goes through, the chance is used once', async () => {
      const ann = await oldPlayer('Ann');
      const [a, b] = await Promise.all([repick(ann, BIG), repick(ann, OTHER)]);
      const codes = [a, b].map(r => r.statusCode).sort();
      expect(codes[0]).toBe(201);
      expect(codes[1]).toBeGreaterThanOrEqual(404);
      const home = (await mine(ann)).parcel.parcel_id;
      expect([BIG.parcel_id, OTHER.parcel_id]).toContain(home);
      expect(await owner(ann, home === BIG.parcel_id ? OTHER.parcel_id : BIG.parcel_id)).toBe('none');
      expect(await owner(ann, OLD.parcel_id)).toBe('none');
    });
  });
}
