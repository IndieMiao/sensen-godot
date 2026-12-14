/**
 * SEN-C-752 多块地的存档结构（plots.ts）：人身上的东西在顶层，地上的东西按块存在 plots，每座建筑记所在地块；
 * 按块数建筑座数；每人最多 3 块地；旧格式读进来全部归第一块地，不丢数据。两种存储（内存、PostgreSQL）都按块存，
 * 调用方拿到的仍是一块地的扁平农场。HTTP 场景（进农场、种收、建造、离线收益照旧）见 parcels.test.ts 等，存储换了结构后照样通过。
 */
import { randomUUID } from 'node:crypto';
import pg from 'pg';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, welcome, withEconomy, type BuildingState, type ParcelFarmState } from '../../src/parcels/farm.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';
import { addPlot, farmFor, isPlotSave, MAX_PLOTS, PLOT_FIELDS, plotBuildingCount, plotIds, PlotMissing, saveFor, saveOf, type FarmSave } from '../../src/parcels/plots.js';
import { loadParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelClaim, type ParcelStore } from '../../src/parcels/store.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 11, 12, 8);
const HOME = 'p-3512001', SECOND = 'p-3512002', THIRD = 'p-3512003', FOURTH = 'p-3512004';
const DS = 'sf-dynamic-farm-20261118-r4';

const building = (id: number, type: string, x: number, y: number): BuildingState => {
  const r = rules.buildings[type];
  return { id, type, model: r.model, x, y, width: r.width, depth: r.depth, rotation: 0, built_at: T0,
    ...(r.livestock ? { animals: [...r.livestock.animals] } : {}), ...(r.cutouts ? { cutouts: structuredClone(r.cutouts) } : {}) };
};

/** 一块地上什么都有、人身上也什么都有的扁平农场（读出来的样子，house 是小屋的镜像）。 */
function richFarm(): ParcelFarmState {
  const f = withEconomy(emptyFarm());
  f.buildings = [building(1, 'cottage', 6, 6), building(2, 'coop', 20, 6), building(3, 'coop', 30, 6), building(4, 'well', 12, 20)];
  f.house = { model: f.buildings[0].model, x: 6, y: 6, width: f.buildings[0].width, depth: f.buildings[0].depth, rotation: 0, built_at: T0 };
  f.cleared = ['1,1', '2,2'];
  f.tilled = ['1,1', '2,2'];
  f.crops = { '1,1': { crop: 'crop_carrot', planted_at: T0, ripe_at: T0 + 60_000, watered_at: T0 } };
  f.gathered = [`${HOME}:outer-groves-v2:wild_pz_tree_20:41,7:0`].reduce((m, id) => ({ ...m, [id]: T0 }), {} as Record<string, number>);
  f.drops = [{ id: 3, item: 'egg', amount: 1, building: 2, animal: 0, spot: 0, ready_at: T0 + 1 }];
  f.drop_seq = 3;
  f.cleared_drops = { weed: 2 };
  f.wild = { '5,5': { kind: 'weed', since: 1 } } as unknown as ParcelFarmState['wild'];
  f.regrow = { at: 10, from: 12 };
  f.idle = { '2,2': T0 };
  f.bag = { seed_carrot: 3, egg: 2 };
  f.coins = 120;
  f.sales = 4;
  f.level = 3;
  f.pail_water = 2;
  f.energy = { value: 80, at: T0, rested_on: null };
  f.requests_done = 5;
  f.welcomed_at = T0;
  f.bag_animals = { barn: ['cow', 'cow'] };
  f.parts_bought = { hat_straw: T0 };
  return f;
}

describe('plots.ts: the save by parcel (SEN-C-752)', () => {
  it('a farm written back is stored by parcel: what is on the ground in plots with each building marking its parcel, the rest at the top', () => {
    const flat = richFarm();
    const save = saveFor(null, HOME, flat);
    expect(isPlotSave(save)).toBe(true);
    expect(save.plots).toHaveLength(1);
    const [plot] = save.plots;
    expect(plot.parcel_id).toBe(HOME);
    expect(plot.buildings.map(b => [b.id, b.type, b.parcel])).toEqual([[1, 'cottage', HOME], [2, 'coop', HOME], [3, 'coop', HOME], [4, 'well', HOME]]);
    expect(plot).toMatchObject({ cleared: flat.cleared, tilled: flat.tilled, crops: flat.crops, gathered: flat.gathered, drops: flat.drops, drop_seq: 3,
      cleared_drops: { weed: 2 }, wild: flat.wild, regrow: flat.regrow, idle: flat.idle });
    // The player's things go with the player (C-748 final plan §10: coins, bag, Energy, level, board, kitchen…), not on a parcel.
    for (const key of PLOT_FIELDS) expect(save).not.toHaveProperty(key);
    expect(save).not.toHaveProperty('house');
    expect(save).toMatchObject({ v: 1, bag: flat.bag, coins: 120, sales: 4, level: 3, pail_water: 2, energy: flat.energy, board: flat.board,
      kitchen: flat.kitchen, requests_done: 5, welcomed_at: T0, bag_animals: flat.bag_animals, parts_bought: flat.parts_bought });
    for (const key of Object.keys(plot)) expect(['parcel_id', ...PLOT_FIELDS]).toContain(key);
  });

  it('reading the parcel back gives exactly the farm that was written, house mirror included; the input is not changed', () => {
    const flat = richFarm();
    const copy = structuredClone(flat);
    const save = saveFor(null, HOME, flat);
    const kept = structuredClone(save);
    expect(farmFor(save, HOME)).toEqual(flat);
    expect(flat).toEqual(copy);
    expect(save).toEqual(kept);
    // Through JSON (as PostgreSQL stores it) too.
    expect(farmFor(JSON.parse(JSON.stringify(save)), HOME)).toEqual(JSON.parse(JSON.stringify(flat)));
  });

  it('an old save (before SEN-C-752) reads exactly as before and is entirely the first parcel; written back nothing is lost', () => {
    const old = richFarm();
    expect(isPlotSave(old)).toBe(false);
    expect(farmFor(old, HOME)).toEqual(old);
    const save = saveOf(old, HOME)!;
    expect(save.plots.map(p => p.parcel_id)).toEqual([HOME]);
    expect(farmFor(save, HOME)).toEqual(old);
    expect(saveFor(old, HOME, old)).toEqual(save);
    expect(plotIds(old, HOME)).toEqual([HOME]);
  });

  it('a C-31 era save with only a house (no buildings) becomes cottage 1 on the first parcel, where it stood and facing as it did', () => {
    const house = { model: 'cottage', x: 6, y: 6, width: 3, depth: 3, rotation: 1, built_at: T0 };
    const legacy = { v: 1, house, cleared: ['1,2'], tilled: ['1,2'], crops: {}, bag: { hoe_starter: 1 }, welcomed_at: T0 };
    const save = saveOf(legacy, HOME)!;
    expect(save).toEqual({ v: 1, bag: { hoe_starter: 1 }, welcomed_at: T0,
      plots: [{ parcel_id: HOME, buildings: [{ id: 1, type: 'cottage', ...house, parcel: HOME }], cleared: ['1,2'], tilled: ['1,2'], crops: {} }] });
    const back = farmFor(save, HOME);
    expect(back.house).toEqual(house);
    expect(withEconomy(back)).toEqual(withEconomy(legacy as unknown as ParcelFarmState));
  });

  it('with several parcels, writing one changes only that parcel and the shared player things; each parcel reads its own ground', () => {
    const home = richFarm();
    let save = saveFor(null, HOME, home);
    const added = addPlot(save, HOME, SECOND);
    expect(added.ok).toBe(true);
    save = (added as { save: FarmSave }).save;
    // The new parcel has nothing on the ground; the player's things are shared.
    const second = farmFor(save, SECOND);
    expect(second).toMatchObject({ buildings: [], house: null, cleared: [], tilled: [], crops: {}, gathered: {}, drops: [], drop_seq: 0, coins: 120, bag: home.bag });
    // Build a coop on the second parcel and spend coins there.
    second.buildings = [building(1, 'coop', 4, 4)];
    second.coins = 20;
    const after = saveFor(save, SECOND, second);
    expect(after.plots.map(p => p.parcel_id)).toEqual([HOME, SECOND]);
    expect(after.plots[0]).toEqual(save.plots[0]);
    expect(after.plots[1].buildings.map(b => [b.type, b.parcel])).toEqual([['coop', SECOND]]);
    expect(after.coins).toBe(20);
    // Home: same ground as before, the coins spent on the other parcel; the coop over there is listed for the request board (SEN-C-779).
    // SEN-C-816: so are its animals, by kind, for the quota per player.
    expect(farmFor(after, HOME)).toEqual({ ...home, coins: 20, other_buildings: ['coop'], other_animals: { coop: 1 } });
    expect(farmFor(after, SECOND).other_buildings).toEqual(['coop', 'cottage', 'well']);
    expect(farmFor(after, SECOND).other_animals).toEqual({ coop: 2 });
    // SEN-C-779: a parcel the save does not have is an error, not the first parcel (C-752 V-2761); writing it is too.
    expect(() => farmFor(after, 'p-999')).toThrow(PlotMissing);
    expect(() => saveFor(after, 'p-999', second)).toThrow(PlotMissing);
    // other_buildings and other_animals are never saved.
    expect(JSON.stringify(saveFor(after, HOME, farmFor(after, HOME)))).not.toContain('other_buildings');
    expect(JSON.stringify(saveFor(after, SECOND, farmFor(after, SECOND)))).not.toContain('other_animals');
  });

  it('counts one type of building on one parcel only (R28): another parcel starts again from none', () => {
    let save = saveFor(null, HOME, richFarm());
    save = (addPlot(save, HOME, SECOND) as { save: FarmSave }).save;
    const second = farmFor(save, SECOND);
    second.buildings = [building(1, 'coop', 4, 4)];
    save = saveFor(save, SECOND, second);
    expect(plotBuildingCount(save, HOME, HOME, 'coop')).toBe(2);
    expect(plotBuildingCount(save, HOME, SECOND, 'coop')).toBe(1);
    expect(plotBuildingCount(save, HOME, HOME, 'well')).toBe(1);
    expect(plotBuildingCount(save, HOME, SECOND, 'well')).toBe(0);
    expect(plotBuildingCount(save, HOME, HOME, 'barn')).toBe(0);
    expect(plotBuildingCount(save, HOME, THIRD, 'coop')).toBe(0);
    // An old save: all its buildings are on the first parcel.
    expect(plotBuildingCount(richFarm(), HOME, HOME, 'coop')).toBe(2);
    expect(plotBuildingCount(richFarm(), HOME, SECOND, 'coop')).toBe(0);
  });

  it(`holds at most ${MAX_PLOTS} parcels at once: the 4th is refused, the same one twice too; the save is not changed`, () => {
    expect(MAX_PLOTS).toBe(3);
    const one = saveFor(null, HOME, richFarm());
    const kept = structuredClone(one);
    const two = addPlot(one, HOME, SECOND);
    expect(one).toEqual(kept);
    expect(two.ok && two.save.plots.map(p => p.parcel_id)).toEqual([HOME, SECOND]);
    const three = addPlot((two as { save: FarmSave }).save, HOME, THIRD);
    expect(three.ok && three.save.plots.map(p => p.parcel_id)).toEqual([HOME, SECOND, THIRD]);
    expect(addPlot((three as { save: FarmSave }).save, HOME, FOURTH)).toEqual({ ok: false, code: 'PLOT_LIMIT' });
    expect(addPlot((three as { save: FarmSave }).save, HOME, SECOND)).toEqual({ ok: false, code: 'PLOT_HELD' });
    expect(addPlot(one, HOME, HOME)).toEqual({ ok: false, code: 'PLOT_HELD' });
    // An old save is the first parcel: adding to it works the same.
    const fromOld = addPlot(richFarm(), HOME, SECOND);
    expect(fromOld.ok && fromOld.save.plots.map(p => p.parcel_id)).toEqual([HOME, SECOND]);
    expect(addPlot(null, HOME, SECOND)).toEqual({ ok: false, code: 'SCHEMA' });
  });

  it('a farm played through the real commands stores and reads back the same, the buildings it placed marked with the parcel', () => {
    const welcomed = welcome(rules, emptyFarm(), T0)!;
    const out = applyFarmCommands(rules, welcomed, [{ type: 'place_building', building: 'cottage', x: 6, y: 6, rotation: 0 },
      { type: 'till', cell: '1,1' }, { type: 'sow', cell: '1,1', crop: 'crop_carrot' }], T0 + 1000, { parcel_id: HOME });
    expect(out.ok).toBe(true);
    const state = (out as { state: ParcelFarmState }).state;
    const save = saveFor(saveFor(null, HOME, welcomed), HOME, state);
    expect(save.plots).toHaveLength(1);
    expect(save.plots[0].buildings.map(b => [b.type, b.parcel])).toEqual([['cottage', HOME]]);
    expect(save.plots[0].crops).toEqual(state.crops);
    expect(farmFor(save, HOME)).toEqual(state);
  });
});

const claimOf = (parcel_id: string): ParcelClaim => ({ community_id: 'sf', layer: 0, parcel_id, dataset_version: DS, center: { lat: 37.7749, lng: -122.4194 } });
const DSN = process.env.TEST_DATABASE_URL;
let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 5 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

type Maker = { store: ParcelStore; player: () => Promise<string>; raw: (parcel: string) => Promise<unknown>; put: (parcel: string, farm: unknown) => Promise<void> };
const makers: [string, boolean, () => Maker][] = [
  ['MemoryParcelStore', true, () => {
    const store = new MemoryParcelStore();
    return { store, player: async () => randomUUID(), raw: async parcel => store.saved('sf', 0, parcel),
      put: async (parcel, farm) => store.overwrite('sf', 0, parcel, farm) };
  }],
  ['PgParcelStore', Boolean(DSN), () => ({
    store: new PgParcelStore(pool!),
    player: async () => {
      const id = randomUUID();
      await pool!.query('INSERT INTO players (id, install_key_hmac, created_at, last_seen_at) VALUES ($1, $2, 0, 0)', [id, 'test:' + id]);
      return id;
    },
    raw: async parcel => (await pool!.query('SELECT farm_state FROM parcel_claims WHERE parcel_id = $1', [parcel])).rows[0]?.farm_state,
    put: async (parcel, farm) => { await pool!.query('UPDATE parcel_claims SET farm_state = $2 WHERE parcel_id = $1', [parcel, JSON.stringify(farm)]); },
  })],
];

for (const [name, enabled, make] of makers) {
  describe.skipIf(!enabled)(`${name}: stores the farm by parcel (SEN-C-752)`, () => {
    let m: Maker;
    beforeEach(async () => { if (pool) await truncateAll(pool); m = make(); });

    it('a claim stores the new format; commands and entering keep it; callers get the flat farm of the parcel', async () => {
      const ada = await m.player();
      const claimed = await m.store.claim(ada, claimOf(HOME), emptyFarm(), T0);
      expect(claimed.kind).toBe('claimed');
      expect(claimed.kind === 'claimed' && claimed.parcel.farm).toEqual(farmFor(saveFor(null, HOME, emptyFarm()), HOME));
      expect(await m.raw(HOME)).toEqual(JSON.parse(JSON.stringify(saveFor(null, HOME, emptyFarm()))));
      const entered = await m.store.enter(ada, p => ({ farm: welcome(rules, p.farm, T0)!, dataset_version: p.dataset_version, granted: true }), T0);
      expect(entered.kind).toBe('entered');
      const placed = await m.store.updateFarm(ada, 1, farm => applyFarmCommands(rules, farm, [{ type: 'place_building', building: 'cottage', x: 6, y: 6, rotation: 0 },
        { type: 'till', cell: '1,1' }], T0 + 1000, { parcel_id: HOME }), T0 + 1000);
      expect(placed.kind).toBe('applied');
      const raw = await m.raw(HOME) as FarmSave;
      expect(raw.plots.map(p => p.parcel_id)).toEqual([HOME]);
      expect(raw.plots[0].buildings.map(b => [b.type, b.parcel])).toEqual([['cottage', HOME]]);
      expect(raw.plots[0].tilled).toEqual(['1,1']);
      expect(raw).not.toHaveProperty('buildings');
      expect(raw).toMatchObject({ bag: { hoe_starter: 1, seed_carrot: 3 } });
      const mine = (await m.store.mine(ada))!;
      expect(mine.farm.house).toMatchObject({ x: 6, y: 6 });
      expect(mine.farm.tilled).toEqual(['1,1']);
      expect(mine.farm.buildings.map(b => b.type)).toEqual(['cottage']);
      expect(mine.farm.buildings[0]).not.toHaveProperty('parcel');
      expect((await m.store.byParcel('sf', 0, HOME))!.farm).toEqual(mine.farm);
      // The map's miniature reads the parcel's ground.
      const [owner] = await m.store.owners('sf', 0, { bbox: [-122.5, 37.7, -122.3, 37.8], limit: 10 });
      expect(owner.mini).toMatchObject({ dataset_version: DS, tilled: 1 });
      expect((owner.mini!.buildings as BuildingState[]).map(b => b.type)).toEqual(['cottage']);
    });

    it('an old-format save in the store reads as before; the next write stores it by parcel, all on the first parcel, nothing lost', async () => {
      const ada = await m.player();
      await m.store.claim(ada, claimOf(HOME), emptyFarm(), T0);
      const old = JSON.parse(JSON.stringify(richFarm()));
      await m.put(HOME, old);
      const read = (await m.store.mine(ada))!;
      expect(read.farm).toEqual(old);
      const [owner] = await m.store.owners('sf', 0, { bbox: [-122.5, 37.7, -122.3, 37.8], limit: 10 });
      expect(owner.mini).toMatchObject({ tilled: 2 });
      expect((owner.mini!.buildings as BuildingState[]).map(b => b.id)).toEqual([1, 2, 3, 4]);
      const sold = await m.store.updateFarm(ada, read.farm_version, farm => applyFarmCommands(rules, farm, [{ type: 'sell', item: 'egg', count: 1 }], T0 + 1000,
        { parcel_id: HOME }), T0 + 1000);
      expect(sold.kind).toBe('applied');
      const raw = await m.raw(HOME) as FarmSave;
      expect(isPlotSave(raw)).toBe(true);
      expect(raw.plots.map(p => p.parcel_id)).toEqual([HOME]);
      expect(raw.plots[0].buildings.map(b => [b.id, b.parcel])).toEqual([[1, HOME], [2, HOME], [3, HOME], [4, HOME]]);
      const after = (await m.store.mine(ada))!.farm;
      expect({ ...after, bag: old.bag, coins: old.coins, sales: old.sales, energy: old.energy, board: old.board, regrow: old.regrow, idle: old.idle, wild: old.wild })
        .toEqual(old);
      expect(after.bag.egg).toBe(1);
      expect(after.coins).toBeGreaterThan(old.coins);
    });

    it('a second parcel in the save is kept untouched by home commands, and its count of buildings stays its own', async () => {
      const ada = await m.player();
      await m.store.claim(ada, claimOf(HOME), emptyFarm(), T0);
      let save = saveFor(null, HOME, richFarm());
      save = (addPlot(save, HOME, SECOND) as { save: FarmSave }).save;
      const second = farmFor(save, SECOND);
      second.buildings = [building(1, 'coop', 4, 4)];
      second.tilled = ['3,3'];
      save = saveFor(save, SECOND, second);
      await m.put(HOME, save);
      const v = (await m.store.mine(ada))!.farm_version;
      const out = await m.store.updateFarm(ada, v, farm => applyFarmCommands(rules, farm, [{ type: 'sell', item: 'egg', count: 1 }], T0 + 1000, { parcel_id: HOME }), T0 + 1000);
      expect(out.kind).toBe('applied');
      const raw = await m.raw(HOME) as FarmSave;
      expect(raw.plots.map(p => p.parcel_id)).toEqual([HOME, SECOND]);
      expect(raw.plots[1]).toEqual(JSON.parse(JSON.stringify(save.plots[1])));
      expect(plotBuildingCount(raw, HOME, HOME, 'coop')).toBe(2);
      expect(plotBuildingCount(raw, HOME, SECOND, 'coop')).toBe(1);
      // Home still reads the home ground; the map's miniature is the home parcel's.
      expect((await m.store.mine(ada))!.farm.tilled).toEqual(['1,1', '2,2']);
      const [owner] = await m.store.owners('sf', 0, { bbox: [-122.5, 37.7, -122.3, 37.8], limit: 10 });
      expect(owner.mini).toMatchObject({ tilled: 2 });
      expect((owner.mini!.buildings as BuildingState[]).map(b => b.id)).toEqual([1, 2, 3, 4]);
    });
  });
}
