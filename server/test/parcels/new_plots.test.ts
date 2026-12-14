/**
 * SEN-C-779（动态农场第 6 批，方案最终版 SEN-C-748 attachment-8902 第 10 节 R31–R35）：第二、三块地的买地门槛和价钱、三块上限、
 * 买下整块开好、特色产线、多块地读写、拜访和地图、放弃和闲置回收。HTTP 场景跑内存和 PostgreSQL 两套存储。
 */
import { afterAll, afterEach, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import pg from 'pg';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { newInstallKey } from '../../src/http/auth.js';
import type { Store } from '../../src/http/store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { abandonPlotFarm, applyFarmCommands, emptyFarm, grant, landAreaOf, settleFarm, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { collectLine, DAY_MS, lineCarryStart, linePerDay, lineValue, plotCells, plotOffer, plotRefund, resourcePointOf, type BoughtPlot } from '../../src/parcels/new_plots.js';
import { farmFor, type FarmSave } from '../../src/parcels/plots.js';
import { eligibleTemplates } from '../../src/parcels/requests.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelStore } from '../../src/parcels/store.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';
import { reclaimIdleParcels } from '../../src/parcels/reclaim.js';
import { visitorFarm } from '../../src/parcels/visits.js';
import type { StarterZones } from '../../src/parcels/starter_zone.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const plots = rules.new_plots!;
const T0 = Date.UTC(2026, 11, 14, 4);
const ME = { parcel_id: 'p-3512101' };
const bought = (over: Partial<BoughtPlot> = {}): BoughtPlot =>
  ({ nth: 1, at: T0, cells: 200, paid: { coins: 5000, items: { wood: 40, stone: 40 } }, line: 'crab_pots', line_at: T0, carry: 10, ...over });
const run = (s: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now, ME);
  if (!out.ok) throw new Error(`${out.code} @${out.index} ${JSON.stringify(out.detail ?? {})}`);
  return out.state;
};
/** 一块买来的地的扁平农场：进过农场、14 级、钱和木石给足。 */
const newPlot = (over: Partial<BoughtPlot> = {}): ParcelFarmState => {
  const s = welcome(rules, emptyFarm(), T0)!;
  s.level = 14; s.coins = 100_000; s.bag.wood = 900; s.bag.stone = 900;
  return { ...s, bought: bought(over) };
};

describe('rules: the second and third parcel (R31, R32)', () => {
  it('the land is the core × 0.28 to 10 cells, 160–400; the price goes with the cells (median 200 cells: 5,000 / 30,000)', () => {
    expect(plots.levels).toEqual([6, 14]);
    expect([455, 538, 717, 1141, 2137].map(core => plotCells(plots, core))).toEqual([160, 160, 200, 320, 400]);
    expect(plotOffer(rules, 1, 717)).toMatchObject({ nth: 1, min_level: 6, cells: 200, price: { coins: 5000, items: { wood: 40, stone: 40 } } });
    expect(plotOffer(rules, 1, 455)!.price).toEqual({ coins: 4000, items: { wood: 32, stone: 32 } });
    expect(plotOffer(rules, 1, 1141)!.price.coins).toBe(8000);
    expect(plotOffer(rules, 1, 2137)!.price.coins).toBe(10000);
    expect(plotOffer(rules, 2, 717)).toMatchObject({ nth: 2, min_level: 14, cells: 200, price: { coins: 30000, items: { wood: 80, stone: 80 } } });
    // Three held: no fourth.
    expect(plotOffer(rules, 3, 717)).toBeNull();
  });

  it('a line makes 400 / 500 coins of goods a day at 200 cells, with the cells (R31, R33); the player picks one of three (SEN-C-815)', () => {
    expect(Object.keys(plots.lines)).toEqual(['crab_pots', 'grape_trellis', 'greenhouse']);
    expect([plots.lines.crab_pots.item, plots.lines.grape_trellis.item, plots.lines.greenhouse.item]).toEqual(['crab', 'raisins', 'crop_tomato']);
    expect([rules.economy.sell_prices.crab, rules.economy.sell_prices.raisins, rules.economy.sell_prices.crop_tomato]).toEqual([20, 146, 6]);
    expect(plots.line_batches).toBe(2);
    expect([lineValue(rules, 1, 200, 'crab_pots'), lineValue(rules, 2, 200, 'crab_pots'), lineValue(rules, 2, 390, 'grape_trellis'), lineValue(rules, 2, 210, 'crab_pots')])
      .toEqual([400, 500, 975, 525]);
    // The "about N a day" (C-815 §3: (2 × value + price) ÷ (2 × price)): Crab 20, Raisins 3 (2.74), on a second 200-cell parcel; 25 / 3 on a third.
    expect([linePerDay(rules, 1, 200, 'crab_pots'), linePerDay(rules, 1, 200, 'grape_trellis'), linePerDay(rules, 2, 200, 'crab_pots'),
      linePerDay(rules, 2, 200, 'grape_trellis'), linePerDay(rules, 1, 160, 'crab_pots'), linePerDay(rules, 2, 400, 'grape_trellis')]).toEqual([20, 3, 25, 3, 16, 7]);
    expect(lineCarryStart(rules, 'crab_pots')).toBe(10);
    expect(lineCarryStart(rules, 'grape_trellis')).toBe(73);
  });

  it('a batch is the value plus the carry over the price, the rest carried to the next (SEN-C-815 §3 cases)', () => {
    const days = (line: string, nth: number, cells: number, n: number) => {
      const b = bought({ line, nth, cells, carry: lineCarryStart(rules, line) });
      const out: number[] = [];
      for (let day = 1; day <= n; day++) {
        const bag: Record<string, number> = {};
        collectLine(rules, b, bag, b.line_at + DAY_MS);
        out.push(Object.values(bag)[0]);
      }
      return out;
    };
    expect(days('crab_pots', 1, 200, 3)).toEqual([20, 20, 20]);
    expect(days('crab_pots', 2, 180, 4)).toEqual([23, 22, 23, 22]);
    expect(days('grape_trellis', 1, 200, 6)).toEqual([3, 2, 3, 3, 3, 2]);
    expect(days('grape_trellis', 1, 160, 5)).toEqual([2, 2, 3, 2, 2]);
    expect(days('grape_trellis', 2, 390, 4)).toEqual([7, 6, 7, 7]);
    expect(days('greenhouse', 1, 200, 3)).toEqual([67, 66, 67]);
    expect(days('greenhouse', 2, 210, 4)).toEqual([88, 87, 88, 87]);
  });

  it('resource points are only an interface for now: no terrain data, so nobody has one (R35)', () => {
    expect(plots.resource_points).toEqual({});
    expect(resourcePointOf(rules, undefined)).toBeNull();
    expect(resourcePointOf(rules, 'shore')).toBeNull();
  });

  it('a malformed new_plots stops the server at start', () => {
    const bad = (edit: (p: Record<string, unknown>) => void) => {
      const raw = structuredClone(rules) as unknown as { new_plots: Record<string, unknown> };
      edit(raw.new_plots);
      return () => parseParcelRules(raw);
    };
    expect(bad(p => { p.levels = [14, 6]; })).toThrow(/new_plots/);
    expect(bad(p => { p.prices = [{ coins: 1, items: {} }]; })).toThrow(/new_plots/);
    expect(bad(p => { p.lines = { crab_pots: { item: 'nothing_sold' } }; })).toThrow(/new_plots.lines.crab_pots/);
    expect(bad(p => { p.refund = 2; })).toThrow(/new_plots/);
  });
});

describe('on a bought parcel', () => {
  it('the whole land is open from the start; it cannot be expanded at Scott\'s (Q-1249 C)', () => {
    const s = newPlot();
    expect(landAreaOf(rules, s)).toBe(200);
    const out = applyFarmCommands(rules, s, [{ type: 'expand_land' }], T0, ME);
    expect(out).toMatchObject({ ok: false, code: 'LAND_MAX', detail: { area: 200 } });
    // 200 cells to till at once (no expanding first).
    const cells = Array.from({ length: 200 }, (_, i) => `${i % 20},${Math.floor(i / 20)}`);
    let tilled = s;
    for (let i = 0; i < 200; i += 50) tilled = run({ ...tilled, energy: undefined }, cells.slice(i, i + 50).map(cell => ({ type: 'till', cell })));
    expect(tilled.tilled).toHaveLength(200);
    expect(applyFarmCommands(rules, { ...tilled, energy: undefined }, [{ type: 'till', cell: '30,30' }], T0, ME))
      .toMatchObject({ ok: false, code: 'NO_LAND', detail: { need: 1, free: 0, area: 200 } });
  });

  it('no cottage there (home is the first parcel); wells, coops and the rest go up as on any parcel', () => {
    const s = newPlot();
    expect(applyFarmCommands(rules, s, [{ type: 'place_building', building: 'cottage', x: 4, y: 4, rotation: 0 }], T0, ME))
      .toMatchObject({ ok: false, code: 'BUILDING_LIMIT', detail: { building: 'cottage', max: 0 } });
    expect(applyFarmCommands(rules, s, [{ type: 'place_house', x: 4, y: 4 }], T0, ME)).toMatchObject({ ok: false, code: 'HOUSE_PLACED' });
    const built = run(s, [{ type: 'place_building', building: 'well', x: 4, y: 4, rotation: 0 }, { type: 'place_building', building: 'coop', x: 8, y: 4, rotation: 0 }]);
    expect(built.buildings.map(b => b.type)).toEqual(['well', 'coop']);
  });

  it('no weeds come up and tilled ground is never taken back (R34)', () => {
    const s = run({ ...newPlot(), yard: { v: 1, core: [[0, 0, 10]], path: [], props: [] } as unknown as ParcelFarmState['yard'] }, [{ type: 'till', cell: '1,0' }]);
    const later = withEconomy(s);
    expect(settleFarm(rules, later, T0 + 30 * DAY_MS, ME.parcel_id, T0)).toBe(false);
    expect(later.tilled).toEqual(['1,0']);
    expect(later.wild).toBeUndefined();
  });

  it('the line: one batch a day, offline too; kept up to two batches; collecting takes no Energy and gives no experience', () => {
    const s = newPlot();
    expect(applyFarmCommands(rules, s, [{ type: 'collect_line' }], T0 + DAY_MS - 1, ME))
      .toMatchObject({ ok: false, code: 'LINE_NOT_READY', detail: { ready_at: T0 + DAY_MS } });
    const one = run(s, [{ type: 'collect_line' }], T0 + DAY_MS + 5);
    expect(one.bag.crab).toBe(20);
    // One of two batches: the next counts on from the day, not from the collection.
    expect(one.bought!.line_at).toBe(T0 + DAY_MS);
    expect(one.energy!.value).toBe(withEconomy(s).energy?.value ?? one.energy!.value);
    expect(one.skills).toEqual(withEconomy(s).skills);
    // Four days away: two batches (line_batches 2), counted again from the collection.
    const four = run(one, [{ type: 'collect_line' }], T0 + 5 * DAY_MS);
    expect(four.bag.crab).toBe(60);
    expect(four.bought!.line_at).toBe(T0 + 5 * DAY_MS);
    // The first parcel has no line.
    expect(applyFarmCommands(rules, welcome(rules, emptyFarm(), T0)!, [{ type: 'collect_line' }], T0, ME)).toMatchObject({ ok: false, code: 'NO_LINE' });
    // collectLine by itself: nothing before the day is out.
    expect(collectLine(rules, bought(), {}, T0 + 1000)).toBeNull();
  });

  it('giving it up: each building as demolished (1/5 of building it again), what is laid goes to the bag, crops are lost, 1/5 of the land back (Q-1254 A)', () => {
    let s = run(newPlot(), [{ type: 'place_building', building: 'coop', x: 4, y: 4, rotation: 0 }, { type: 'place_building', building: 'coop', x: 14, y: 4, rotation: 0 },
      { type: 'place_building', building: 'well', x: 24, y: 4, rotation: 0 }, { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }]);
    s = { ...s, drops: [{ id: 1, item: 'egg', amount: 1, building: 1, animal: 0, spot: 0, ready_at: T0 }, { id: 2, item: 'egg', amount: 1, building: 2, animal: 0, spot: 0, ready_at: T0 + DAY_MS }] };
    const before = withEconomy(s);
    const { state, refund } = abandonPlotFarm(rules, s, T0 + 1000);
    // Coop: first 8 Timber 4 Stone, second ×1.25 = 10 / 5 → back 1/5 each: (2 + 2) Timber, (1 + 1) Stone; well 2 / 4 → 0 / 1.
    // Land: 5,000 coins, 40 / 40 → 1,000, 8 / 8.
    expect(refund).toEqual({ coins: 1000, materials: { wood: 12, stone: 11 } });
    expect(state.coins - before.coins).toBe(1000);
    expect(state.bag.wood - before.bag.wood).toBe(12);
    expect(state.bag.egg).toBe(1);
    expect(state.bag.crop_carrot).toBeUndefined();
    expect(plotRefund(rules, bought())).toEqual({ coins: 1000, items: { wood: 8, stone: 8 } });
  });

  it('giving it up with a mill at work: its queue as demolished, the flour done in the bag, the one in hand lost, the rest\'s wheat back (SEN-C-777, V-2919)', () => {
    const s0 = newPlot();
    s0.blueprints_claimed = { ...s0.blueprints_claimed, mill: 0 };
    s0.bag.crop_wheat = 30;
    let s = run(s0, [{ type: 'place_building', building: 'mill', x: 4, y: 4, rotation: 0 }]);
    s = run(s, [{ type: 'process', building: s.buildings.at(-1)!.id, recipe: 'wheat_flour', count: 5 }], T0 + 1000);
    expect(s.bag.crop_wheat).toBe(15);
    // 3 minutes an item: at 7 minutes 2 done, the 3rd in hand, the last 2 not begun.
    const { state } = abandonPlotFarm(rules, s, T0 + 1000 + 7 * 60_000);
    expect(state.bag.wheat_flour).toBe(2);
    expect(state.bag.crop_wheat).toBe(15 + 6);
    expect(state.skills!.xp.cooking).toBeGreaterThan(withEconomy(s).skills?.xp.cooking ?? 0);
    expect(state.buildings).toEqual([]);
  });

  it('a building grant on entering looks at every parcel: entering the second parcel first, a barn only on the first still counts (V-2853)', () => {
    const rule = Object.entries(rules.building_grants ?? {}).find(([, r]) => r.building === 'barn');
    expect(rule).toBeDefined();
    const [id, { items }] = rule!;
    const fresh = (other?: string[]) => {
      const s = welcome(rules, emptyFarm(), T0)!;
      s.grants = { ...s.grants, watering: T0 };
      delete s.grants[id];
      return other ? { ...s, other_buildings: other } : s;
    };
    const got = grant(rules, fresh(['barn']), T0)!;
    expect(got.gift).toEqual(items);
    expect(got.state.grants[id]).toBe(T0);
    const none = grant(rules, fresh(), T0)!;
    expect(none.gift).toEqual({});
    expect(none.state.grants[id]).toBe(T0);
  });

  it('the request board looks at every parcel: a coop on another parcel lets egg requests come', () => {
    const s = withEconomy({ ...welcome(rules, emptyFarm(), T0)!, level: 14, other_buildings: ['coop'] });
    const t = withEconomy({ ...welcome(rules, emptyFarm(), T0)!, level: 14 });
    expect(eligibleTemplates(rules, t, T0)).not.toContain('egg_basket');
    expect(eligibleTemplates(rules, s, T0)).toContain('egg_basket');
    expect(eligibleTemplates(rules, s, T0)).not.toContain('fresh_milk');
  });
});

// HTTP: both stores.
const DSN = process.env.TEST_DATABASE_URL;
const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const DATASET = 'sf-dynamic-farm-20261118-r4';
const HOME = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
const SECOND = { parcel_id: 'p-0001001', center: [-122.5100, 37.7000] };
const THIRD = { parcel_id: 'p-0001002', center: [-122.5101, 37.7001] };
const FOURTH = { parcel_id: 'p-0001003', center: [-122.5102, 37.7002] };
const BBOX = '-122.52,37.69,-122.50,37.71';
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
  parcels: new Map([[HOME.parcel_id, [HOME.center[0], HOME.center[1]]], ['p-3512002', [-122.418, 37.7752]]]), too_small: new Set(),
}] };

for (const [name, enabled, make] of makers) {
  describe.skipIf(!enabled)(`${name}: buying, playing on and giving up the second and third parcel (SEN-C-779)`, () => {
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
    const buy = (token: string, parcel: { parcel_id: string; center: number[] }, line = 'crab_pots') =>
      call(token, 'POST', '/v1/parcels/mine/plots', { dataset_version: DATASET, line, ...parcel });
    /** 认领第一块地、进入，再把它改成 level 级、钱和木石给足（直接写存储）。 */
    const home = async (token: string, level: number, coins = 100_000) => {
      expect((await call(token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...HOME })).statusCode).toBe(201);
      await call(token, 'POST', '/v1/parcels/mine/enter');
      await setFarm(HOME.parcel_id, f => ({ ...f, level, coins, bag: { ...f.bag, wood: 500, stone: 500 } }));
    };
    const setFarm = async (parcelId: string, edit: (f: ParcelFarmState) => ParcelFarmState) => {
      const p = (await stores.parcels.byParcel('sf', 0, parcelId))!;
      const out = await stores.parcels.updateFarm(p.player_id, p.farm_version, f => ({ ok: true, state: edit(withEconomy(f)) }), clock, parcelId);
      expect(out.kind).toBe('applied');
    };

    it('the second parcel at farm Lv6, the third at Lv14 (R32); never more than three; bought whole, paid for with coins, Timber and Stone', async () => {
      const ann = await account('Ann');
      await home(ann, 5);
      // The offer says what it costs and what Ann needs, before the gate.
      const offer = await call(ann, 'GET', `/v1/parcels/mine/plots/offer?dataset_version=${DATASET}&parcel_id=${SECOND.parcel_id}`);
      expect(offer.statusCode).toBe(200);
      expect(offer.json()).toMatchObject({ level: 5, offer: { nth: 1, min_level: 6, cells: 200, coins: 5000, items: { wood: 40, stone: 40 } } });
      const early = await buy(ann, SECOND);
      expect(early.statusCode).toBe(422);
      expect(early.json()).toMatchObject({ code: 'CONDITION_NOT_MET', detail: { level: 5, min_level: 6 } });
      await setFarm(HOME.parcel_id, f => ({ ...f, level: 6 }));
      const second = await buy(ann, SECOND);
      expect(second.statusCode).toBe(201);
      expect(second.json().parcel).toMatchObject({ parcel_id: SECOND.parcel_id, farm: { coins: 95_000, level: 6,
        bought: { nth: 1, cells: 200, line: 'crab_pots', paid: { coins: 5000, items: { wood: 40, stone: 40 } } }, buildings: [], tilled: [] } });
      expect(second.json().plots.map((p: { parcel_id: string; nth: number }) => [p.parcel_id, p.nth])).toEqual([[HOME.parcel_id, 0], [SECOND.parcel_id, 1]]);
      expect(second.json().plots[1].line).toEqual({ id: 'crab_pots', item: 'crab', per_day: 20, ready_at: T0 + DAY_MS, batches: 0 });
      expect(second.json().parcel.farm.bought.carry).toBe(10);
      // Buying the same one again (a retry) is not paid twice.
      const again = await buy(ann, SECOND);
      expect(again.statusCode).toBe(200);
      expect((await call(ann, 'GET', '/v1/parcels/mine')).json()).toMatchObject({ parcel: { parcel_id: HOME.parcel_id, farm: { coins: 95_000, bag: { wood: 460 } } } });
      // The third: Lv14.
      expect((await buy(ann, THIRD, 'greenhouse')).json()).toMatchObject({ code: 'CONDITION_NOT_MET', detail: { level: 6, min_level: 14 } });
      await setFarm(HOME.parcel_id, f => ({ ...f, level: 14 }));
      const third = await buy(ann, THIRD, 'greenhouse');
      expect(third.statusCode).toBe(201);
      expect(third.json().parcel.farm).toMatchObject({ coins: 65_000, bought: { nth: 2, line: 'greenhouse' } });
      // A fourth: no.
      expect((await call(ann, 'GET', `/v1/parcels/mine/plots/offer?dataset_version=${DATASET}&parcel_id=${FOURTH.parcel_id}`)).json().code).toBe('PLOT_LIMIT');
      const fourth = await buy(ann, FOURTH);
      expect(fourth.statusCode).toBe(422);
      expect(fourth.json()).toMatchObject({ code: 'PLOT_LIMIT', parcel: { farm: { coins: 65_000 } } });
      // Not enough coins: nothing paid.
      const ben = await account('Ben');
      await home2(ben);
      await setFarm(BEN_HOME.parcel_id, f => ({ ...f, level: 6, coins: 4999 }));
      expect((await buy(ben, FOURTH)).json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', detail: { coins: 4999, need: 5000 } });
      expect((await call(ben, 'GET', '/v1/parcels/mine')).json().plots).toHaveLength(1);
    });

    const BEN_HOME = { parcel_id: 'p-3512002', center: [-122.4180, 37.7752] };
    const home2 = async (token: string) => {
      expect((await call(token, 'POST', '/v1/parcels/claim', { dataset_version: DATASET, ...BEN_HOME })).statusCode).toBe(201);
      await call(token, 'POST', '/v1/parcels/mine/enter');
      await setFarm(BEN_HOME.parcel_id, f => ({ ...f, level: 14, coins: 100_000, bag: { ...f.bag, wood: 500, stone: 500 } }));
    };

    it('only outside the starter zone (R34), not someone else\'s, not another city; taken by someone, nothing is paid', async () => {
      const ann = await account('Ann'), ben = await account('Ben');
      await home(ann, 14); await home2(ben);
      expect((await buy(ann, BEN_HOME)).json().code).toBe('IN_STARTER_ZONE');
      expect((await buy(ben, SECOND)).statusCode).toBe(201);
      const taken = await buy(ann, SECOND);
      expect(taken.statusCode).toBe(409);
      expect(taken.json().code).toBe('PARCEL_TAKEN');
      expect((await call(ann, 'GET', `/v1/parcels/mine/plots/offer?dataset_version=${DATASET}&parcel_id=${SECOND.parcel_id}`)).json().code).toBe('PARCEL_TAKEN');
      expect((await call(ann, 'GET', '/v1/parcels/mine')).json().parcel.farm.coins).toBe(100_000);
      expect((await call(ann, 'POST', '/v1/parcels/mine/plots', { dataset_version: DATASET, line: 'nope', ...THIRD })).json().code).toBe('UNKNOWN_LINE');
      // No home yet: nothing to buy with.
      const cy = await account('Cy');
      expect((await buy(cy, THIRD)).statusCode).toBe(404);
    });

    it('two buys at once with two parcels held: only one third parcel (the first parcel\'s row is locked, C-752 V-2761)', async () => {
      const ann = await account('Ann');
      await home(ann, 14);
      expect((await buy(ann, SECOND)).statusCode).toBe(201);
      const both = await Promise.all([buy(ann, THIRD), buy(ann, FOURTH)]);
      expect(both.map(r => r.statusCode).sort()).toEqual([201, 422]);
      const after = (await call(ann, 'GET', '/v1/parcels/mine')).json();
      expect(after.plots).toHaveLength(3);
      expect(after.parcel.farm.coins).toBe(100_000 - 5000 - 30_000);
    });

    it('entering, farming and building on the second parcel; coins and bag are shared; the first parcel is untouched; home is the first', async () => {
      const ann = await account('Ann');
      await home(ann, 6);
      await buy(ann, SECOND);
      const entered = await call(ann, 'POST', '/v1/parcels/mine/enter', { parcel_id: SECOND.parcel_id });
      expect(entered.statusCode).toBe(200);
      const p = entered.json().parcel;
      expect(p).toMatchObject({ parcel_id: SECOND.parcel_id, farm: { bought: { nth: 1 }, coins: 95_000 } });
      const res = await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: p.farm_version, parcel_id: SECOND.parcel_id, commands: [
        { type: 'place_building', building: 'well', x: 4, y: 4, rotation: 0 }, { type: 'place_building', building: 'coop', x: 8, y: 4, rotation: 0 },
        { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }] });
      expect(res.statusCode).toBe(200);
      expect(res.json().parcel).toMatchObject({ parcel_id: SECOND.parcel_id, farm: { tilled: ['1,1'], coins: 95_000 } });
      expect(res.json().parcel.farm.buildings.map((b: { type: string }) => b.type)).toEqual(['well', 'coop']);
      const v = res.json().parcel.farm_version;
      // Refused on the second parcel: a cottage, expanding.
      for (const c of [{ type: 'place_building', building: 'cottage', x: 20, y: 20, rotation: 0 }, { type: 'expand_land' }])
        expect((await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: v, parcel_id: SECOND.parcel_id, commands: [c] })).statusCode).toBe(422);
      // Home: the first parcel, its ground as it was; the versions are shared.
      const back = (await call(ann, 'GET', '/v1/parcels/mine')).json();
      expect(back.parcel).toMatchObject({ parcel_id: HOME.parcel_id, farm_version: v, farm: { tilled: [], other_buildings: ['coop', 'well'] } });
      expect(back.parcel.farm.bought).toBeUndefined();
      const read = (await call(ann, 'GET', `/v1/parcels/mine?parcel_id=${SECOND.parcel_id}`)).json();
      expect(read.parcel).toMatchObject({ parcel_id: SECOND.parcel_id, farm: { tilled: ['1,1'] } });
      expect((await call(ann, 'GET', '/v1/parcels/mine?parcel_id=p-999')).json().parcel).toBeNull();
      // An old version on the other parcel: 409 with the current state of that parcel.
      const stale = await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: v - 1, commands: [{ type: 'till', cell: '2,2' }] });
      expect(stale.statusCode).toBe(409);
      expect(stale.json().parcel.parcel_id).toBe(HOME.parcel_id);
      // The line, a day on.
      clock = T0 + DAY_MS;
      const collected = await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: v, parcel_id: SECOND.parcel_id, commands: [{ type: 'collect_line' }] });
      expect(collected.statusCode).toBe(200);
      expect(collected.json().parcel.farm.bag.crab).toBe(20);
      expect((await call(ann, 'GET', '/v1/parcels/mine')).json().plots[1]).toMatchObject({ parcel_id: SECOND.parcel_id, nth: 1, cells: 200,
        line: { id: 'crab_pots', item: 'crab', per_day: 20, ready_at: T0 + 2 * DAY_MS } });
      // No weeds and the tilled ground stays, three days on.
      clock = T0 + 4 * DAY_MS;
      const later = (await call(ann, 'POST', '/v1/parcels/mine/enter', { parcel_id: SECOND.parcel_id })).json().parcel.farm;
      expect(later.tilled).toEqual(['1,1']);
      expect(Object.keys(later.wild ?? {})).toEqual([]);
    });

    it('visitors see the second parcel; the map lists it as the owner\'s with its own ground', async () => {
      const ann = await account('Ann'), ben = await account('Ben');
      await home(ann, 6);
      await buy(ann, SECOND);
      const p = (await call(ann, 'POST', '/v1/parcels/mine/enter', { parcel_id: SECOND.parcel_id })).json().parcel;
      await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: p.farm_version, parcel_id: SECOND.parcel_id,
        commands: [{ type: 'till', cell: '1,1' }, { type: 'till', cell: '2,1' }] });
      // The visit's read (visits.ts lookup → byParcel; its HTTP and room are in visits.test.ts): this parcel, its owner, its ground only.
      const seen = (await stores.parcels.byParcel('sf', 0, SECOND.parcel_id))!;
      expect(seen).toMatchObject({ parcel_id: SECOND.parcel_id, home_parcel_id: HOME.parcel_id, farm: { tilled: ['1,1', '2,1'] } });
      const view = visitorFarm(rules, seen, clock);
      expect(view.tilled).toEqual(['1,1', '2,1']);
      expect(view).not.toHaveProperty('bag');
      const ids = (await call(ann, 'GET', `/v1/parcels?dataset_version=${DATASET}&ids=${SECOND.parcel_id},${HOME.parcel_id},${THIRD.parcel_id}`)).json().parcels;
      expect(ids.map((r: { owner: string }) => r.owner)).toEqual(['mine', 'mine', 'none']);
      expect((await call(ben, 'GET', `/v1/parcels?dataset_version=${DATASET}&ids=${SECOND.parcel_id}`)).json().parcels[0]).toMatchObject({ owner: 'other', nickname: 'Ann' });
      const area = (await call(ben, 'GET', `/v1/parcels?dataset_version=${DATASET}&bbox=${BBOX}`)).json().parcels;
      expect(area).toHaveLength(1);
      expect(area[0]).toMatchObject({ parcel_id: SECOND.parcel_id, owner: 'other' });
      expect(area[0].mini).toBeDefined();
    });

    it('giving up the second parcel: refunds per Q-1254 A, the parcel is free again; the first parcel cannot be given up', async () => {
      const ann = await account('Ann'), ben = await account('Ben');
      await home(ann, 6);
      await buy(ann, SECOND);
      const p = (await call(ann, 'POST', '/v1/parcels/mine/enter', { parcel_id: SECOND.parcel_id })).json().parcel;
      await call(ann, 'POST', '/v1/parcels/mine/commands', { base_version: p.farm_version, parcel_id: SECOND.parcel_id,
        commands: [{ type: 'place_building', building: 'coop', x: 8, y: 4, rotation: 0 }, { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }] });
      expect((await call(ann, 'POST', '/v1/parcels/mine/plots/abandon', { parcel_id: HOME.parcel_id })).json().code).toBe('HOME_PLOT');
      expect((await call(ben, 'POST', '/v1/parcels/mine/plots/abandon', { parcel_id: SECOND.parcel_id })).statusCode).toBe(404);
      const gone = await call(ann, 'POST', '/v1/parcels/mine/plots/abandon', { parcel_id: SECOND.parcel_id });
      expect(gone.statusCode).toBe(200);
      // Coop: 8 Timber 4 Stone → 2 / 1; land: 5,000, 40 / 40 → 1,000, 8 / 8.
      expect(gone.json()).toMatchObject({ abandoned: { parcel_id: SECOND.parcel_id }, refund: { coins: 1000, items: { wood: 10, stone: 9 } },
        parcel: { parcel_id: HOME.parcel_id, farm: { coins: 96_000 } } });
      expect(gone.json().plots).toHaveLength(1);
      expect(gone.json().parcel.farm.other_buildings).toBeUndefined();
      expect((await call(ann, 'POST', '/v1/parcels/mine/enter', { parcel_id: SECOND.parcel_id })).statusCode).toBe(404);
      // Someone else can have it now; buying it back is the full price again.
      await home2(ben);
      expect((await buy(ben, SECOND)).statusCode).toBe(201);
    });

    it('idle reclaim (C-100, 30 days, unchanged): a guest\'s first parcel and bought parcels go together, archived as they were', async () => {
      const guestRes = await app.inject({ method: 'POST', url: '/v1/auth/anonymous', payload: { install_key: newInstallKey() } });
      // A guest cannot write without PARCEL_GUEST_WRITES; the store is used directly.
      const playerId = guestRes.json().player_id as string;
      const claim = (parcel: { parcel_id: string; center: number[] }) => ({ community_id: 'sf', layer: 0, parcel_id: parcel.parcel_id, dataset_version: DATASET,
        center: { lng: parcel.center[0], lat: parcel.center[1] } });
      expect((await stores.parcels.claim(playerId, claim(HOME), emptyFarm(), clock)).kind).toBe('claimed');
      const bought = await stores.parcels.buyPlot(playerId, claim(SECOND), owner => ({ farm: owner.farm, land: { bought: { nth: 1, at: clock, cells: 200,
        paid: { coins: 0, items: {} }, line: 'crab_pots', line_at: clock, carry: 10 } } }), clock);
      expect(bought.kind).toBe('bought');
      expect((await stores.parcels.plots(playerId)).map(p => p.parcel_id)).toEqual([HOME.parcel_id, SECOND.parcel_id]);
      clock = T0 + 31 * DAY_MS;
      expect(await reclaimIdleParcels(stores.parcels, 30, clock)).toBe(2);
      expect(await stores.parcels.plots(playerId)).toEqual([]);
      expect(await stores.parcels.byParcel('sf', 0, SECOND.parcel_id)).toBeNull();
      if (pool && name === 'PgStore') {
        const rows = (await pool.query('SELECT parcel_id, kind, farm_state FROM parcel_reclaims ORDER BY parcel_id')).rows;
        expect(rows.map(r => [r.parcel_id, r.kind])).toEqual([[SECOND.parcel_id, 'plot'], [HOME.parcel_id, 'free']]);
        expect((rows[1].farm_state as FarmSave).plots.map(p => p.parcel_id)).toEqual([HOME.parcel_id, SECOND.parcel_id]);
      } else {
        const archived = (stores.parcels as MemoryParcelStore).reclaimed;
        expect(archived.map(r => [r.parcel_id, r.kind])).toEqual([[HOME.parcel_id, 'free'], [SECOND.parcel_id, 'plot']]);
        expect(farmFor(archived[0].farm, SECOND.parcel_id).bought).toMatchObject({ nth: 1 });
      }
    });
  });
}
