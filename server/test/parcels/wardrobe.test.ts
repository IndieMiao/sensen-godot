/**
 * SEN-C-507 装扮部件的拥有和金币购买（规则 SEN-C-497#4）：内置部件默认拥有、在售部件按配置单价买、拒绝时金币和拥有记录不变、
 * 保存穿搭要每件都已拥有、改配置就改价。HTTP 场景跑内存与 PostgreSQL（有 TEST_DATABASE_URL 时）两套存储。
 */
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import path from 'node:path';
import pg from 'pg';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { PgStore } from '../../src/db/pg_store.js';
import { migrate, truncateAll } from '../../src/db/migrate.js';
import type { Store } from '../../src/http/store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { loadParcelRules, parseParcelRules, type ParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore, type ParcelStore } from '../../src/parcels/store.js';
import { PgParcelStore } from '../../src/parcels/pg_store.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, withEconomy } from '../../src/parcels/farm.js';
import { parseOutfit, WardrobeCatalog } from '../../src/parcels/wardrobe.js';
import { DEFAULT_SLOTS, type Appearance } from '../../src/p0/online/appearance.js';

const DSN = process.env.TEST_DATABASE_URL;
if (process.env.CI === '1' && !DSN) throw new Error('CI 下必须设置 TEST_DATABASE_URL');

const content = loadContent(DEFAULT_CONTENT_DIR);
const CV = contentVersion(DEFAULT_CONTENT_DIR);
const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
const REGIONS = path.join(DEFAULT_CONTENT_DIR, 'regions.json');
const AVATAR = path.join(ROOT, 'assets', 'avatar');
const base = loadParcelRules(DEFAULT_CONTENT_DIR);
const catalog = WardrobeCatalog.load(AVATAR);
const DATASET = 'sf-dynamic-farm-20261118-r4';
const T0 = Date.UTC(2026, 11, 8, 4);
const A = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };

/** 按需包里的头一件某槽位部件（测试用的在售件）。 */
const packPart = (slot: string, skip = 0) => [...catalog.packs].filter(([, s]) => s === slot)[skip]![0];
const GLASS = packPart('glass');
const CLOTH = packPart('cloth');
const SHOES = packPart('shoes');
/** 在售：眼镜 120、衣服 300；SHOES 是包里的部件但没上架。 */
const withPrices = (prices: Record<string, number>): ParcelRules => parseParcelRules({ ...structuredClone(base), wardrobe: { prices } });
const rules = withPrices({ [GLASS]: 120, [CLOTH]: 300 });

const look = (slots: Partial<Record<keyof typeof DEFAULT_SLOTS, string>>): Appearance => ({ version: 1, slots: { ...DEFAULT_SLOTS, ...slots } });

describe('部件目录和在售配置', () => {
  it('内置 29 件（parts_manifest 去掉 denylist 和 npc_only）默认拥有，按需包里的部件要买', () => {
    expect(catalog.builtin.size).toBe(29);
    expect(catalog.builtin.get('body00')).toBe('body');
    expect(catalog.builtin.get('hairhat0')).toBe('hairHat');
    expect(catalog.packs.size).toBeGreaterThan(800);
    for (const id of catalog.builtin.keys()) expect(catalog.packs.has(id)).toBe(false);
  });

  it('在售清单只能是按需包里能穿的部件：内置的、不认得的都让服务不启动', () => {
    expect(() => catalog.check(rules.wardrobe)).not.toThrow();
    expect(() => catalog.check(undefined)).not.toThrow();
    expect(() => catalog.check({ prices: { cloth0: 100 } })).toThrow(/内置部件/);
    expect(() => catalog.check({ prices: { nosuchpart: 100 } })).toThrow(/不是能穿的按需包部件/);
  });

  it('单价 1–100000 的整数，不和 Jasmine 柜台的物品重名；没有 wardrobe 等于什么都不卖', () => {
    expect(() => withPrices({ [GLASS]: 0 })).toThrow(/wardrobe.prices/);
    expect(() => withPrices({ [GLASS]: 1.5 })).toThrow(/wardrobe.prices/);
    expect(() => withPrices({ [GLASS]: 100_001 })).toThrow(/wardrobe.prices/);
    expect(() => withPrices({ 'Bad Id': 10 })).toThrow(/wardrobe.prices/);
    expect(() => withPrices({ seed_carrot: 10 })).toThrow(/重名/);
    expect(() => parseParcelRules({ ...structuredClone(base), wardrobe: { prices: [] } })).toThrow(/wardrobe.prices/);
    expect(base.wardrobe).toEqual({ prices: {} });
  });

  it('注册路由时也按部件目录核对在售清单', async () => {
    await expect(appFor(stores(), withPrices({ cloth0: 100 }))).rejects.toThrow(/内置部件/);
  });
});

describe('存档字段和命令', () => {
  const ctx = { parcel_id: A.parcel_id, wardrobe: catalog };
  const rich = () => ({ ...emptyFarm(), coins: 1000 });

  it('旧存档没有 parts_bought、outfit，读写都不补；不成形的条目和穿搭丢掉', () => {
    const old = withEconomy(emptyFarm());
    expect(old).not.toHaveProperty('parts_bought');
    expect(old).not.toHaveProperty('outfit');
    const messy = withEconomy({ ...emptyFarm(), parts_bought: { [GLASS]: T0, 'Bad Id': T0, [CLOTH]: -1 } as Record<string, number>,
      outfit: { version: 2 } as never });
    expect(messy.parts_bought).toEqual({ [GLASS]: T0 });
    expect(messy).not.toHaveProperty('outfit');
  });

  it('命令形状：save_outfit 只收联机同一种格式，必穿槽位不能空，没给的槽位按默认补', () => {
    expect(parseFarmCommands([{ type: 'save_outfit', appearance: { version: 1, slots: { glass: GLASS } } }]))
      .toEqual([{ type: 'save_outfit', appearance: look({ glass: GLASS }) }]);
    for (const bad of [undefined, null, [], { version: 2, slots: {} }, { version: 1 }, { version: 1, slots: { wings: 'x' } },
      { version: 1, slots: { body: '' } }, { version: 1, slots: { glass: 7 } }, { version: 1, slots: {}, extra: 1 },
      { version: 1, slots: { glass: 'x'.repeat(65) } }])
      expect(parseFarmCommands([{ type: 'save_outfit', appearance: bad }])).toBeNull();
    expect(parseOutfit(look({ glass: '' }))).toEqual(look({}));
  });

  it('买部件一次一件，不进背包、不花体力；同一批先买再存穿搭整批成功', () => {
    const out = applyFarmCommands(rules, rich(), [{ type: 'buy', item: GLASS, count: 1 },
      { type: 'save_outfit', appearance: look({ glass: GLASS }) }], T0, ctx);
    expect(out).toMatchObject({ ok: true, state: { coins: 880, parts_bought: { [GLASS]: T0 }, outfit: look({ glass: GLASS }), bag: {} } });
    expect(applyFarmCommands(rules, rich(), [{ type: 'buy', item: GLASS, count: 2 }], T0, ctx))
      .toEqual({ ok: false, index: 0, code: 'BAD_COUNT', detail: { item: GLASS, max: 1 } });
  });

  it('没接部件目录时 save_outfit 被拒，买部件只看规则照常', () => {
    expect(applyFarmCommands(rules, rich(), [{ type: 'save_outfit', appearance: look({}) }], T0, { parcel_id: A.parcel_id }))
      .toEqual({ ok: false, index: 0, code: 'WARDROBE_UNAVAILABLE' });
    expect(applyFarmCommands(rules, rich(), [{ type: 'buy', item: CLOTH, count: 1 }], T0, { parcel_id: A.parcel_id }))
      .toMatchObject({ ok: true, state: { coins: 700, parts_bought: { [CLOTH]: T0 } } });
  });

  it('换数据集不动买过的部件和穿搭（rebase 只清格子上的东西）', async () => {
    const { rebaseFarm } = await import('../../src/parcels/farm.js');
    const s = { ...emptyFarm(), parts_bought: { [GLASS]: T0 }, outfit: look({ glass: GLASS }) };
    expect(rebaseFarm(rules, s, T0)).toMatchObject({ parts_bought: { [GLASS]: T0 }, outfit: look({ glass: GLASS }) });
  });
});

// ---------------------------------------------------------------- HTTP

let pool: pg.Pool | undefined;
beforeAll(async () => { if (DSN) { pool = new pg.Pool({ connectionString: DSN, max: 10 }); await migrate(pool); } });
afterAll(async () => { await pool?.end(); });

type Stores = { store: Store; parcels: ParcelStore };
let clock = T0;
let useDb = false;
const stores = (): Stores => useDb
  ? { store: new PgStore({ pool: pool!, content, contentVersion: CV, timezone: () => 'America/Los_Angeles', plot: plotFor(content), now: () => clock }),
    parcels: new PgParcelStore(pool!) }
  : (() => {
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: CV });
    return { store, parcels: new MemoryParcelStore(id => store.displayNameOf(id)) };
  })();
const appFor = (s: Stores, r: ParcelRules = rules, wardrobe: WardrobeCatalog | null = catalog) => buildApp({
  store: s.store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
  regionsFile: REGIONS, pepper: 'test-pepper', now: () => clock, realtimeEnabled: false,
  parcels: { store: s.parcels, rules: r, reselect: false, ...(wardrobe ? { wardrobe } : {}) },
});
const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

async function signIn(app: FastifyInstance, name: string, password = 'correct horse') {
  const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register',
    payload: { email: `${name.toLowerCase()}@example.com`, password, display_name: name } });
  if (res.statusCode === 201) return res.json().token as string;
  const again = await app.inject({ method: 'POST', url: '/v1/auth/email/login', payload: { email: `${name.toLowerCase()}@example.com`, password } });
  expect(again.statusCode).toBe(200);
  return again.json().token as string;
}
const wardrobe = (app: FastifyInstance, token: string) => app.inject({ method: 'GET', url: '/v1/parcels/mine/wardrobe', headers: bearer(token) });
const command = (app: FastifyInstance, token: string, base_version: number, commands: unknown[]) =>
  app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token), payload: { base_version, commands } });

/** 认领、进入，再直接在存档里放 coins 个金币；返回此时的 farm_version。 */
async function farmWith(app: FastifyInstance, s: Stores, token: string, coins: number): Promise<number> {
  expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: DATASET, ...A } })).statusCode).toBe(201);
  expect((await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) })).statusCode).toBe(200);
  const [owner] = await s.parcels.owners('sf', 0, { ids: [A.parcel_id] });
  const row = (await s.parcels.mine(owner!.player_id))!;
  const out = await s.parcels.updateFarm(owner!.player_id, row.farm_version, farm => ({ ok: true, state: { ...farm, coins } }), clock);
  expect(out.kind).toBe('applied');
  return row.farm_version + 1;
}

const runs: [string, boolean][] = [['MemoryStore', true], ['PgStore', Boolean(DSN)]];
for (const [name, enabled] of runs) {
  describe.skipIf(!enabled)(`装扮部件接口（${name}）`, () => {
    beforeEach(async () => {
      clock = T0;
      useDb = name === 'PgStore';
      if (useDb) await truncateAll(pool!);
    });

    it('新玩家（还没地块）查询：内置 29 件都已拥有，在售件带单价、未拥有，金币和穿搭为空', async () => {
      const app = await appFor(stores());
      const ada = await signIn(app, 'Ada');
      const res = await wardrobe(app, ada);
      expect(res.statusCode).toBe(200);
      const body = res.json();
      expect(body.builtin).toHaveLength(29);
      expect(body.owned).toEqual(body.builtin);
      expect(body.owned).toEqual(expect.arrayContaining(['body00', 'eyes00', 'hairhat0', 'cloth0', 'shoes0', 'glass8']));
      expect(body).toMatchObject({ bought: {}, coins: null, outfit: null, farm_version: null, server_time: T0,
        shop: [{ part: GLASS, slot: 'glass', price: 120, owned: false }, { part: CLOTH, slot: 'cloth', price: 300, owned: false }] });
      expect((await app.inject({ method: 'GET', url: '/v1/parcels/mine/wardrobe' })).statusCode).toBe(401);
      await app.close();
    });

    it('没接部件目录时查询 404 WARDROBE_UNAVAILABLE', async () => {
      const app = await appFor(stores(), rules, null);
      const ada = await signIn(app, 'Ada');
      expect((await wardrobe(app, ada)).json()).toMatchObject({ code: 'WARDROBE_UNAVAILABLE' });
      await app.close();
    });

    it('金币够时买一件：按配置单价扣金币、记为已拥有，换个进程重新登录后还在', async () => {
      const s = stores();
      const app = await appFor(s);
      const ada = await signIn(app, 'Ada');
      const v = await farmWith(app, s, ada, 500);
      clock = T0 + 1000;
      const res = await command(app, ada, v, [{ type: 'buy', item: GLASS, count: 1 }]);
      expect(res.statusCode).toBe(200);
      expect(res.json().parcel).toMatchObject({ farm_version: v + 1, farm: { coins: 380, parts_bought: { [GLASS]: T0 + 1000 } } });
      expect(res.json().parcel.farm.bag).not.toHaveProperty(GLASS);
      await app.close();

      const later = await appFor(s);
      const again = await signIn(later, 'Ada');
      const body = (await wardrobe(later, again)).json();
      expect(body).toMatchObject({ coins: 380, bought: { [GLASS]: T0 + 1000 }, farm_version: v + 1,
        shop: [{ part: GLASS, owned: true }, { part: CLOTH, owned: false }] });
      expect(body.owned).toHaveLength(30);
      expect(body.owned).toContain(GLASS);
      await later.close();
    });

    it('金币不够、不在售（包里没上架的、内置的、不认得的）、已经拥有：都拒绝，金币和拥有记录不变', async () => {
      const s = stores();
      const app = await appFor(s);
      const ada = await signIn(app, 'Ada');
      let v = await farmWith(app, s, ada, 200);
      const broke = await command(app, ada, v, [{ type: 'buy', item: CLOTH, count: 1 }]);
      expect(broke.statusCode).toBe(422);
      expect(broke.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', index: 0, detail: { coins: 200, need: 300 },
        parcel: { farm_version: v, farm: { coins: 200 } } });
      expect(broke.json().parcel.farm).not.toHaveProperty('parts_bought');
      for (const item of [SHOES, 'cloth0', 'nosuchpart']) {
        const no = await command(app, ada, v, [{ type: 'buy', item, count: 1 }]);
        expect(no.json()).toMatchObject({ code: 'NOT_FOR_SALE', detail: { item }, parcel: { farm_version: v, farm: { coins: 200 } } });
      }
      expect((await command(app, ada, v, [{ type: 'buy', item: GLASS, count: 1 }])).statusCode).toBe(200);
      v += 1;
      const twice = await command(app, ada, v, [{ type: 'buy', item: GLASS, count: 1 }]);
      expect(twice.json()).toMatchObject({ code: 'PART_OWNED', detail: { item: GLASS },
        parcel: { farm_version: v, farm: { coins: 80, parts_bought: { [GLASS]: T0 } } } });
      // 同一批里前面成功的也不算：整批不变。
      const batch = await command(app, ada, v, [{ type: 'buy', item: 'seed_carrot', count: 1 }, { type: 'buy', item: CLOTH, count: 1 }]);
      expect(batch.json()).toMatchObject({ code: 'NOT_ENOUGH_COINS', index: 1, detail: { coins: 71, need: 300 } });
      expect((await wardrobe(app, ada)).json()).toMatchObject({ coins: 80, bought: { [GLASS]: T0 }, farm_version: v });
      await app.close();
    });

    it('保存穿搭：有没买的件拒绝（不存），全是已拥有的件正常保存并能读回', async () => {
      const s = stores();
      const app = await appFor(s);
      const ada = await signIn(app, 'Ada');
      let v = await farmWith(app, s, ada, 1000);
      const builtinOnly = look({ hairHat: 'hairhat20', cloth: 'cloth11', glass: 'glass8', messengerBag: 'messengerbag1' });
      const ok = await command(app, ada, v, [{ type: 'save_outfit', appearance: builtinOnly }]);
      expect(ok.statusCode).toBe(200);
      expect(ok.json().parcel.farm.outfit).toEqual(builtinOnly);
      v += 1;

      const unowned = await command(app, ada, v, [{ type: 'save_outfit', appearance: look({ glass: GLASS, cloth: CLOTH }) }]);
      expect(unowned.statusCode).toBe(422);
      expect(unowned.json()).toMatchObject({ code: 'PART_NOT_OWNED', detail: { parts: [CLOTH, GLASS] }, parcel: { farm_version: v, farm: { outfit: builtinOnly } } });
      const unknown = await command(app, ada, v, [{ type: 'save_outfit', appearance: look({ glass: CLOTH }) }]);
      expect(unknown.json()).toMatchObject({ code: 'UNKNOWN_PART', detail: { parts: [CLOTH] } });
      const schema = await command(app, ada, v, [{ type: 'save_outfit', appearance: { version: 1, slots: { body: '' } } }]);
      expect(schema.json()).toMatchObject({ code: 'SCHEMA' });
      expect(schema.statusCode).toBe(400);

      // “买下并保存”：先买再存，同一批。
      const bought = await command(app, ada, v, [{ type: 'buy', item: GLASS, count: 1 }, { type: 'save_outfit', appearance: look({ glass: GLASS }) }]);
      expect(bought.statusCode).toBe(200);
      expect(bought.json().parcel.farm).toMatchObject({ coins: 880, outfit: look({ glass: GLASS }) });
      expect((await wardrobe(app, ada)).json()).toMatchObject({ outfit: look({ glass: GLASS }), farm_version: v + 1 });
      await app.close();
    });

    it('价格和在售清单只改配置就生效：同一存档换一份配置，单价和能买的件跟着变', async () => {
      const s = stores();
      const app = await appFor(s);
      const ada = await signIn(app, 'Ada');
      const v = await farmWith(app, s, ada, 1000);
      await app.close();

      const repriced = await appFor(s, withPrices({ [GLASS]: 90, [SHOES]: 150 }));
      const again = await signIn(repriced, 'Ada');
      expect((await wardrobe(repriced, again)).json().shop).toEqual([
        { part: GLASS, slot: 'glass', price: 90, owned: false }, { part: SHOES, slot: 'shoes', price: 150, owned: false }]);
      expect((await command(repriced, again, v, [{ type: 'buy', item: CLOTH, count: 1 }])).json()).toMatchObject({ code: 'NOT_FOR_SALE' });
      const res = await command(repriced, again, v, [{ type: 'buy', item: GLASS, count: 1 }, { type: 'buy', item: SHOES, count: 1 }]);
      expect(res.json().parcel.farm).toMatchObject({ coins: 760, parts_bought: { [GLASS]: T0, [SHOES]: T0 } });
      await repriced.close();

      // 下架以后买过的照样拥有，照样能穿。
      const offSale = await appFor(s, withPrices({}));
      const third = await signIn(offSale, 'Ada');
      const body = (await wardrobe(offSale, third)).json();
      expect(body).toMatchObject({ shop: [], bought: { [GLASS]: T0, [SHOES]: T0 } });
      expect(body.owned).toEqual(expect.arrayContaining([GLASS, SHOES]));
      expect((await command(offSale, third, v + 1, [{ type: 'save_outfit', appearance: look({ glass: GLASS, shoes: SHOES }) }])).statusCode).toBe(200);
      await offSale.close();
    });
  });
}
