/**
 * Jasmine 的 Coffee（SEN-C-628，所有者需求 SEN-C-625）：离上次领取满 4 小时、背包里没有 Coffee 时免费领 1 杯，冷却中或已有一杯时拒绝并
 * 带还要多久；喝 1 杯回 60 体力不超过上限，满了拒绝不扣；农舍门口的 rest 去掉（旧客户端发来按认不出的命令拒绝）。
 * 4 小时、60、最多 1 杯都在 dynamic_farm.json 的 coffee。
 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import type { FastifyInstance } from 'fastify';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { buildApp, plotFor } from '../../src/http/app.js';
import { MemoryStore } from '../../src/http/memory_store.js';
import { DEFAULT_CONTENT_DIR, contentVersion, loadContent } from '../../src/domain/content.js';
import { coffeeRefusal } from '../../src/parcels/coffee.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, rebaseFarm, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';
import { MemoryParcelStore } from '../../src/parcels/store.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const T0 = Date.UTC(2026, 10, 23, 20);
const H = 3_600_000;
const CUP = 'drink_coffee';
const CLAIM: FarmCommand[] = [{ type: 'claim_coffee' }];
const DRINK: FarmCommand[] = [{ type: 'drink_coffee' }];
const raw = () => JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, 'dynamic_farm.json'), 'utf8'));

/** 过了新手期、体力在 value 的农场；cups 杯 Coffee，上次领取在 claimedAt（不给为没领过）。 */
const farm = (value = 50, cups = 0, claimedAt?: number): ParcelFarmState => {
  const s = welcome(rules, emptyFarm(), T0 - 8 * 24 * H)!;
  if (cups) s.bag[CUP] = cups;
  return { ...s, energy: { value, at: T0, rested_on: null }, ...(claimedAt === undefined ? {} : { coffee_at: claimedAt }) };
};
const run = (s: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState => {
  const out = applyFarmCommands(rules, s, commands, now);
  if (!out.ok) throw new Error(`${out.code} ${JSON.stringify(out.detail)}`);
  return out.state;
};

describe('dynamic_farm.json coffee (SEN-C-628)', () => {
  it('ships the plan’s numbers: 4 hours apart, at most 1 in the bag, +60 Energy (what P0’s Rest gave); the item is P0’s Coffee', () => {
    expect(rules.coffee).toEqual({ item: CUP, cooldown_seconds: 4 * 3600, max_held: 1, energy: 60 });
    expect(raw().energy.rest_amount).toBeUndefined();
  });

  it('refuses malformed rules at load time', () => {
    const bad = (coffee: unknown) => () => parseParcelRules({ ...structuredClone(rules), coffee });
    expect(bad({ ...rules.coffee, cooldown_seconds: 0 })).toThrow(/coffee/);
    expect(bad({ ...rules.coffee, cooldown_seconds: 8 * 86_400 })).toThrow(/coffee/);
    expect(bad({ ...rules.coffee, max_held: 0 })).toThrow(/coffee/);
    expect(bad({ ...rules.coffee, energy: 0 })).toThrow(/coffee/);
    expect(bad({ ...rules.coffee, energy: 1.5 })).toThrow(/coffee/);
    expect(bad({ ...rules.coffee, item: 'Coffee!' })).toThrow(/coffee/);
    expect(bad({ ...rules.coffee, item: 'seed_carrot' })).toThrow(/coffee/);   // 不能是作物的种子
    expect(bad({ ...rules.coffee, item: 'crop_carrot' })).toThrow(/coffee/);
    expect(bad([])).toThrow(/coffee/);
  });

  it('the numbers come from the rules: another cooldown, cap and amount change the outcome', () => {
    const tuned = parseParcelRules({ ...structuredClone(rules), coffee: { item: CUP, cooldown_seconds: 3600, max_held: 2, energy: 25 } });
    const s = farm(50, 1, T0 - H);
    const out = applyFarmCommands(tuned, s, [{ type: 'claim_coffee' }, { type: 'drink_coffee' }, { type: 'drink_coffee' }], T0);
    expect(out.ok && out.state.bag[CUP]).toBeFalsy();
    expect(out.ok && out.state.energy!.value).toBe(100);
    const none = parseParcelRules({ ...structuredClone(rules), coffee: undefined });
    expect(applyFarmCommands(none, farm(), CLAIM, T0)).toEqual({ ok: false, index: 0, code: 'NO_COFFEE_RULES' });
    expect(applyFarmCommands(none, farm(50, 1), DRINK, T0)).toEqual({ ok: false, index: 0, code: 'NO_COFFEE_RULES' });
  });

  it('both commands have no fields (anything else in them is dropped)', () => {
    expect(parseFarmCommands([{ type: 'claim_coffee', item: CUP, count: 9 }, { type: 'drink_coffee', energy: 999 }]))
      .toEqual([{ type: 'claim_coffee' }, { type: 'drink_coffee' }]);
  });
});

describe('claim_coffee at Jasmine’s (SEN-C-628)', () => {
  it('never claimed and none in the bag: one cup, the time noted; nothing else changes (no Energy, no coins)', () => {
    const s = farm();
    const out = run(s, CLAIM);
    expect(out.bag).toEqual({ ...s.bag, [CUP]: 1 });
    expect(out.coffee_at).toBe(T0);
    expect([out.coins, out.energy, out.level, out.buildings, out.crops]).toEqual([s.coins, s.energy, s.level, s.buildings, s.crops]);
  });

  it('cooling down: refused with when and how long, the save unchanged', () => {
    const s = farm(50, 0, T0 - 4 * H + 60_000);
    expect(applyFarmCommands(rules, s, CLAIM, T0)).toEqual({ ok: false, index: 0, code: 'COFFEE_COOLDOWN',
      detail: { ready_at: T0 + 60_000, ready_in: 60_000, have: 0, max: 1 } });
    // Exactly four hours after the last claim it gives again.
    expect(run(s, CLAIM, T0 + 60_000).bag[CUP]).toBe(1);
  });

  it('a cup already held: refused (COFFEE_HELD) even with the cooldown over; drinking it opens the next claim', () => {
    const s = farm(50, 1, T0 - 5 * H);
    expect(applyFarmCommands(rules, s, CLAIM, T0)).toEqual({ ok: false, index: 0, code: 'COFFEE_HELD',
      detail: { ready_at: T0 - H, ready_in: 0, have: 1, max: 1 } });
    const out = run(s, [...DRINK, ...CLAIM]);
    expect([out.bag[CUP], out.coffee_at, out.energy!.value]).toEqual([1, T0, 110]);
  });

  it('cooling down with a cup held: the cooldown is named first, and still says how long', () => {
    expect(coffeeRefusal(rules, farm(50, 1, T0 - H), T0)).toEqual({ code: 'COFFEE_COOLDOWN', detail: { ready_at: T0 + 3 * H, ready_in: 3 * H, have: 1, max: 1 } });
  });

  it('the cooldown counts from the claim, not the drink: drunk at once, the next cup is four hours after the claim', () => {
    const s = run(farm(), [...CLAIM, ...DRINK]);
    expect(applyFarmCommands(rules, s, CLAIM, T0 + 4 * H - 1)).toMatchObject({ ok: false, code: 'COFFEE_COOLDOWN', detail: { ready_in: 1 } });
    expect(run(s, CLAIM, T0 + 4 * H).coffee_at).toBe(T0 + 4 * H);
  });

  it('an old save (no coffee_at) or a malformed one reads as never claimed; withEconomy adds nothing', () => {
    const old = farm();
    expect(withEconomy(old)).not.toHaveProperty('coffee_at');
    expect(withEconomy({ ...old, coffee_at: 'x' } as unknown as ParcelFarmState)).not.toHaveProperty('coffee_at');
    expect(run({ ...old, coffee_at: Number.NaN }, CLAIM).coffee_at).toBe(T0);
  });

  it('moving to a newer dataset keeps the claim time', () => {
    expect(rebaseFarm(rules, farm(50, 1, T0 - H), T0).coffee_at).toBe(T0 - H);
  });
});

describe('drink_coffee from the bag (SEN-C-628)', () => {
  it('one cup taken, +60, and below the top the +1 timer keeps its place', () => {
    const s = { ...farm(100, 1), energy: { value: 100, at: T0 - 3 * 60_000, rested_on: null } };
    const out = run(s, DRINK);
    expect(out.bag).not.toHaveProperty(CUP);
    expect(out.energy).toEqual({ value: 160, at: T0 - 3 * 60_000, rested_on: null });
  });

  it('never past the top: what fits, the timer stops at the top', () => {
    expect(run(farm(180, 1), DRINK).energy).toEqual({ value: 200, at: T0, rested_on: null });
    // A higher farm level raises the top (C-152; SEN-C-754 R39: +15 a level): Lv5 is 260.
    expect(run({ ...farm(190, 1), level: 5 }, DRINK).energy!.value).toBe(250);
    expect(run({ ...farm(210, 1), level: 5 }, DRINK).energy!.value).toBe(260);
  });

  it('full: ENERGY_FULL, the cup kept and the save unchanged; none in the bag: NO_COFFEE', () => {
    expect(applyFarmCommands(rules, farm(200, 1), DRINK, T0)).toEqual({ ok: false, index: 0, code: 'ENERGY_FULL', detail: { value: 200, max: 200 } });
    expect(applyFarmCommands(rules, farm(100), DRINK, T0)).toEqual({ ok: false, index: 0, code: 'NO_COFFEE', detail: { item: CUP } });
  });

  it('needs no cottage (Rest needed one; Coffee is drunk anywhere)', () => {
    const s = farm(50, 1);
    expect(s.buildings).toEqual([]);
    expect(run(s, DRINK).energy!.value).toBe(110);
  });
});

describe('Rest is gone (SEN-C-628)', () => {
  it('rest is not a command any more: the batch does not parse (the route answers SCHEMA)', () => {
    expect(parseFarmCommands([{ type: 'rest' }])).toBeNull();
  });
});

/**
 * 客户端和服务端同一套 Coffee 规则：tests/dynamic_farm/fixtures/coffee_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_parcel_farming.gd 里按客户端 parcel_farm.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('SEN-C-628 the client runs the same Coffee cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'coffee_cases.json'), 'utf8'));
  it('has the cases', () => { expect(shared.cases.length).toBeGreaterThanOrEqual(12); });
  for (const c of shared.cases) {
    it(c.name, () => {
      const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, c.now, { parcel_id: shared.parcel_id });
      expect(r.ok ? { ok: true, bag: r.state.bag, energy: r.state.energy, coffee_at: r.state.coffee_at ?? null }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
    });
  }
});

/** 走 HTTP：领、读档、喝、旧客户端的 rest。 */
describe('Coffee over HTTP (SEN-C-628)', () => {
  const content = loadContent(DEFAULT_CONTENT_DIR);
  const CV = contentVersion(DEFAULT_CONTENT_DIR);
  const ROOT = path.resolve(DEFAULT_CONTENT_DIR, '..', '..', '..');
  const A = { parcel_id: 'p-3512001', center: [-122.4194, 37.7749] };
  let clock = T0;
  let app: FastifyInstance;
  beforeEach(async () => {
    clock = T0;
    const store = new MemoryStore({ content, timezone: 'America/Los_Angeles', plot: plotFor(content), now: () => clock, contentVersion: CV });
    const parcelStore = new MemoryParcelStore(id => store.displayNameOf(id));
    app = await buildApp({ store, content, contentVersion: CV, blueprintDir: path.join(ROOT, 'assets', 'blueprints'),
      regionsFile: path.join(DEFAULT_CONTENT_DIR, 'regions.json'), pepper: 'test-pepper', now: () => clock, realtimeEnabled: false,
      parcels: { store: parcelStore, rules, reselect: false } });
  });
  afterEach(async () => { await app.close(); });
  const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

  it('claim, re-read, wait out the cooldown, drink; an old client’s rest is refused and changes nothing', async () => {
    const res = await app.inject({ method: 'POST', url: '/v1/auth/email/register', payload: { email: 'ada@example.com', password: 'correct horse', display_name: 'Ada' } });
    const token = res.json().token;
    expect((await app.inject({ method: 'POST', url: '/v1/parcels/claim', headers: bearer(token), payload: { dataset_version: 'sf-dynamic-farm-20261118-r4', ...A } })).statusCode).toBe(201);
    await app.inject({ method: 'POST', url: '/v1/parcels/mine/enter', headers: bearer(token) });
    const send = (base_version: number, commands: object[]) =>
      app.inject({ method: 'POST', url: '/v1/parcels/mine/commands', headers: bearer(token), payload: { base_version, commands } });
    const read = async () => (await app.inject({ method: 'GET', url: '/v1/parcels/mine', headers: bearer(token) })).json().parcel;

    // An old client's Rest at the door: refused as a malformed batch; the farm stays as it was.
    const before = await read();
    const rest = await send(before.farm_version, [{ type: 'rest' }]);
    expect([rest.statusCode, rest.json().code]).toEqual([400, 'SCHEMA']);
    expect(await read()).toEqual(before);

    const got = await send(before.farm_version, [{ type: 'claim_coffee' }]);
    expect(got.statusCode).toBe(200);
    expect(got.json().parcel.farm.bag[CUP]).toBe(1);
    const saved = await read();
    expect([saved.farm.bag[CUP], saved.farm.coffee_at]).toEqual([1, T0]);

    clock = T0 + H;
    const again = await send(saved.farm_version, [{ type: 'claim_coffee' }]);
    expect([again.statusCode, again.json().code, again.json().detail]).toEqual([422, 'COFFEE_COOLDOWN', { ready_at: T0 + 4 * H, ready_in: 3 * H, have: 1, max: 1 }]);

    // Full Energy (a new farm): drinking is refused and the cup stays.
    const full = await send(saved.farm_version, [{ type: 'drink_coffee' }]);
    expect([full.statusCode, full.json().code]).toEqual([422, 'ENERGY_FULL']);
    expect((await read()).farm.bag[CUP]).toBe(1);
  });
});
