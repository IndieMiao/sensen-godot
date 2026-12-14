/**
 * SEN-C-818（设计 SEN-C-799 v4，所有者 SEN-Q-1290 选 A、SEN-Q-1284）：背包物品锁定数量。set_lock 只收 economy.sell_prices 里的东西，
 * 0 到 economy.lock_max，不看拥有数；锁住的部分只挡卖出（LOCKED），别的消耗不看锁定、不改锁定数；locks 跟人走。
 * tests/dynamic_farm/fixtures/lock_cases.json 的每个用例在这里按服务端跑，在 tests/dynamic_farm/test_locks.gd 里按客户端跑。
 * HTTP 一段跑内存与 PostgreSQL（有 TEST_DATABASE_URL 时）两套存储：锁定数随命令存下、读回，柜台卖出按它兜底。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import pg from 'pg';
import type { FastifyInstance } from 'fastify';
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import type { Store } from '../../src/http/store.js';
import { newInstallKey } from '../../src/http/auth.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, lockedOf, locksOf, MAX_LOCK_COUNT, parseFarmCommands, withEconomy, type ParcelFarmState } from '../../src/parcels/farm.js';
import { PLOT_FIELDS, addPlot, farmFor, saveFor, type FarmSave } from '../../src/parcels/plots.js';
import { LOCK_MAX_DEFAULT, loadParcelRules, lockMax, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelStore } from '../../src/parcels/store.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = 1795406400000;
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');

describe('SEN-C-818 the client runs the same lock cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(ROOT, 'tests', 'dynamic_farm', 'fixtures', 'lock_cases.json'), 'utf8'));
  it('has the cases', () => expect(shared.cases.length).toBeGreaterThanOrEqual(20));
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now);
      expect(r.ok ? { ok: true, bag: r.state.bag, coins: r.state.coins, locks: r.state.locks ?? {} }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
});

describe('SEN-C-818 set_lock and locks in the save', () => {
  it('parses an item and a whole count 0..MAX_LOCK_COUNT, nothing else', () => {
    expect(parseFarmCommands([{ type: 'set_lock', item: 'egg', count: 0 }, { type: 'set_lock', item: 'egg', count: 5, price: 1 }]))
      .toEqual([{ type: 'set_lock', item: 'egg', count: 0 }, { type: 'set_lock', item: 'egg', count: 5 }]);
    for (const bad of [{ item: 'egg' }, { item: 'egg', count: -1 }, { item: 'egg', count: 1.5 }, { item: 'egg', count: MAX_LOCK_COUNT + 1 },
      { item: '', count: 1 }, { item: 'x'.repeat(65), count: 1 }, { item: 3, count: 1 }])
      expect(parseFarmCommands([{ type: 'set_lock', ...bad }])).toBeNull();
  });

  it('reads well-formed locks only; an empty one leaves the field out; a new farm has none', () => {
    expect(locksOf({ egg: 5, milk: 0, wood: 1.5, stone: -2, wool: MAX_LOCK_COUNT + 1, crop_carrot: 999 })).toEqual({ egg: 5, crop_carrot: 999 });
    expect(locksOf([1, 2])).toEqual({});
    expect(withEconomy({ ...emptyFarm(), locks: { egg: 0 } } as unknown as ParcelFarmState)).not.toHaveProperty('locks');
    expect(withEconomy({ ...emptyFarm(), locks: 'egg' } as unknown as ParcelFarmState)).not.toHaveProperty('locks');
    expect(withEconomy(emptyFarm())).not.toHaveProperty('locks');
    expect(withEconomy({ ...emptyFarm(), locks: { egg: 24 } } as unknown as ParcelFarmState).locks).toEqual({ egg: 24 });
    expect(lockedOf(withEconomy(emptyFarm()), 'egg')).toBe(0);
  });

  it('follows the player, not the plot (plots.ts keeps it at the top of the save)', () => {
    expect(PLOT_FIELDS as readonly string[]).not.toContain('locks');
    const flat = { ...withEconomy(emptyFarm()), locks: { egg: 5 } };
    const save = saveFor(null, 'p-1', flat);
    expect((save as unknown as Record<string, unknown>).locks).toEqual({ egg: 5 });
    const two = (addPlot(save, 'p-1', 'p-2') as { save: FarmSave }).save;
    expect(farmFor(two, 'p-2').locks).toEqual({ egg: 5 });
  });

  it('the rules\' lock_max: 999 shipped, 1–99999 accepted, default when not written', () => {
    expect(lockMax(rules)).toBe(999);
    const raw = JSON.parse(readFileSync(path.join(ROOT, 'assets', 'farm', 'data', 'dynamic_farm.json'), 'utf8'));
    delete raw.economy.lock_max;
    expect(lockMax(parseParcelRules(structuredClone(raw)))).toBe(LOCK_MAX_DEFAULT);
    raw.economy.lock_max = 50;
    const tight = parseParcelRules(structuredClone(raw));
    const r = applyFarmCommands(tight, { ...emptyFarm(), bag: { egg: 1 } }, [{ type: 'set_lock', item: 'egg', count: 51 }], T0);
    expect(r).toMatchObject({ ok: false, code: 'LOCK_RANGE', detail: { count: 51, max: 50 } });
    for (const bad of [0, 100_000, 2.5, '9']) {
      raw.economy.lock_max = bad;
      expect(() => parseParcelRules(structuredClone(raw))).toThrow(/lock_max/);
    }
  });

  it('a refused batch leaves the locks as they were (all or nothing)', () => {
    const s = { ...withEconomy(emptyFarm()), bag: { egg: 3 }, locks: { egg: 1 } };
    const r = applyFarmCommands(rules, s, [{ type: 'set_lock', item: 'egg', count: 0 }, { type: 'sell', item: 'egg', count: 4 }], T0);
    expect(r).toMatchObject({ ok: false, index: 1, code: 'NOT_ENOUGH' });
    expect(s.locks).toEqual({ egg: 1 });
  });

  it('every item Jasmine buys can be locked, nothing else (the client long-presses the same list)', () => {
    for (const id of Object.keys(rules.economy.sell_prices))
      expect(applyFarmCommands(rules, emptyFarm(), [{ type: 'set_lock', item: id, count: 1 }], T0).ok).toBe(true);
    for (const id of [...Object.keys(rules.economy.buy_prices).filter(id => !Object.hasOwn(rules.economy.sell_prices, id)), 'pail', 'nothing'])
      expect(applyFarmCommands(rules, emptyFarm(), [{ type: 'set_lock', item: id, count: 1 }], T0)).toMatchObject({ code: 'NOT_LOCKABLE' });
  });
});

// ---- HTTP: the lock saved with the farm and read back; the counter's sale checked against it ----

const DSN = process.env.TEST_DATABASE_URL;
const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const DATASET = 'sf-dynamic-farm-20261118-r4';
const A = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
let clock = Date.UTC(2026, 10, 25, 4);
let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

type Stores = { store: Store; parcels: ParcelStore };
const makers: [string, boolean, () => Stores][] = [
  ['MemoryStore', true, () => {
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: CV });
    return { store, parcels: new MemoryParcelStore(id => store.displayNameOf(id), id => store.playerActivity(id)) };
  }],
  ['PgStore', Boolean(DSN), () => ({
    store: new PgStore({ pool: pool!, content, contentVersion: CV, timezone: () => 'America/Los_Angeles', plot: plotFor(content), now: () => clock }),
    parcels: new PgParcelStore(pool!),
  })],
];
const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

for (const [name, enabled, makeStores] of makers) {
  describe.skipIf(!enabled)(`${name}: locks over HTTP`, () => {
    let app: FastifyInstance;
    beforeEach(async () => {
      if (pool) await truncateAll(pool);
      const stores = makeStores();
      app = await buildApp({
        store: stores.store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
        regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock, realtimeEnabled: false,
        parcels: { store: stores.parcels, rules, reselect: false, guestWrites: true },
      });
    });
    afterEach(async () => { await app.close(); });

    it('set_lock is saved and read back; Sell past the unlocked part is refused, the unlocked part sells', async () => {
      const token = (await app.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } })).json().token;
      expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: DATASET, ...A } })).statusCode).toBe(201);
      expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) })).statusCode).toBe(200);
      const command = (base_version: number, commands: object[]) =>
        app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token), payload: { base_version, commands } });
      const mine = async () => (await app.inject({ method: 'GET', url: '/v1/parcels/mine', headers: bearer(token) })).json().parcel;
      const wood = (await mine()).farm.bag.wood as number;
      expect(wood).toBeGreaterThan(4);
      const locked = await command(1, [{ type: 'set_lock', item: 'wood', count: wood - 2 }]);
      expect(locked.statusCode).toBe(200);
      expect(await mine()).toMatchObject({ farm_version: 2, farm: { locks: { wood: wood - 2 }, bag: { wood } } });
      const refused = await command(2, [{ type: 'sell', item: 'wood', count: 3 }]);
      expect(refused.statusCode).toBe(422);
      expect(refused.json()).toMatchObject({ code: 'LOCKED', detail: { item: 'wood', have: wood, locked: wood - 2, need: 3 }, parcel: { farm_version: 2 } });
      expect((await command(2, [{ type: 'sell', item: 'wood', count: 2 }])).statusCode).toBe(200);
      expect(await mine()).toMatchObject({ farm_version: 3, farm: { locks: { wood: wood - 2 }, bag: { wood: wood - 2 } } });
      expect((await command(3, [{ type: 'set_lock', item: 'seed_carrot', count: 1 }])).json()).toMatchObject({ code: 'NOT_LOCKABLE' });
      expect((await command(3, [{ type: 'set_lock', item: 'wood', count: 0 }])).statusCode).toBe(200);
      expect((await mine()).farm).not.toHaveProperty('locks');
    });
  });
}
