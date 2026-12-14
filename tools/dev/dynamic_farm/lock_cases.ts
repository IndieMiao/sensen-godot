/**
 * SEN-C-818: writes tests/dynamic_farm/fixtures/lock_cases.json, the shared cases of a player-set lock on how many of an item
 * stay in the bag (design SEN-C-799 v4, owner SEN-Q-1290 A, SEN-Q-1284): set_lock on what Jasmine buys (economy.sell_prices),
 * 0 to economy.lock_max whatever the bag holds; sell takes only what is not locked (LOCKED); every other use ignores the lock
 * and leaves it as it was. Every `expect` is the server's (server/src/parcels/farm.ts on the shipped rules);
 * server/test/parcels/locks.test.ts and tests/dynamic_farm/test_locks.gd (the client's modules/dynamic_farm/parcel_farm.gd)
 * both check them. Rerun after the rules change and review the diff.
 *
 *   cd server && pnpm exec tsx ../tools/dev/dynamic_farm/lock_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand, type ParcelFarmState } from '../../../server/src/parcels/farm.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const FILE = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'lock_cases.json');
const T0 = 1795406400000;
const MIN = 60_000;

const coop = (id: number, animals: string[]) => ({ id, type: 'coop', model: 'chicken_yard', x: 20, y: 20 + id * 10, width: 7, depth: 5,
  rotation: 1, built_at: T0 - MIN, animals });

/** A Lv1 farm welcomed a week ago (no newbie meals), with `extra` on top. */
function farm(extra: Partial<ParcelFarmState> & Record<string, unknown> = {}): ParcelFarmState {
  return {
    v: 1, buildings: [], house: null, cleared: [], tilled: [], crops: {}, bag: {}, welcomed_at: T0 - 7 * 86_400_000, coins: 0, sales: 3,
    gathered: {}, blueprints_claimed: {}, energy: { value: 200, at: T0, rested_on: null },
    drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 1, requests_done: 0, ...extra,
  } as unknown as ParcelFarmState;
}
const lock = (item: string, count: number): FarmCommand => ({ type: 'set_lock', item, count });
const sell = (item: string, count: number): FarmCommand => ({ type: 'sell', item, count });

const cases: { name: string; farm: ParcelFarmState; commands: FarmCommand[] }[] = [
  { name: 'lock 5 of 12 eggs', farm: farm({ bag: { egg: 12 } }), commands: [lock('egg', 5)] },
  { name: 'a lock may be more than the bag holds (24 of 12, SEN-Q-1284)', farm: farm({ bag: { egg: 12 } }), commands: [lock('egg', 24)] },
  { name: 'an item not in the bag can be locked (kept for the next ones)', farm: farm({ bag: { milk: 1 } }), commands: [lock('egg', 3)] },
  { name: 'a lock changed keeps the other items\' locks', farm: farm({ bag: { egg: 12, wood: 15 }, locks: { egg: 5, wood: 10 } }),
    commands: [lock('egg', 3)] },
  { name: 'Unlock saves 0: the item leaves the locks', farm: farm({ bag: { egg: 12, wood: 15 }, locks: { egg: 5, wood: 10 } }),
    commands: [lock('egg', 0)] },
  { name: 'the last Unlock leaves no locks at all', farm: farm({ bag: { egg: 12 }, locks: { egg: 5 } }), commands: [lock('egg', 0)] },
  { name: '0 on an item never locked changes nothing', farm: farm({ bag: { egg: 12 } }), commands: [lock('egg', 0)] },
  { name: 'up to the rules\' lock_max', farm: farm({ bag: { egg: 1 } }), commands: [lock('egg', rules.economy.lock_max ?? 999)] },
  { name: 'past lock_max: LOCK_RANGE', farm: farm({ bag: { egg: 1 } }), commands: [lock('egg', (rules.economy.lock_max ?? 999) + 1)] },
  { name: 'a seed is not sold to Jasmine: NOT_LOCKABLE', farm: farm({ bag: { seed_carrot: 3 } }), commands: [lock('seed_carrot', 1)] },
  { name: 'a tool cannot be locked', farm: farm({ bag: { hoe_starter: 1 } }), commands: [lock('hoe_starter', 1)] },
  { name: 'a dish cannot be locked', farm: farm({ bag: { dish_carrot_cake: 1 } }), commands: [lock('dish_carrot_cake', 1)] },
  { name: 'Sell All sells only the unlocked 7 of 12; the lock stays', farm: farm({ bag: { egg: 12 }, locks: { egg: 5 } }),
    commands: [sell('egg', 7)] },
  { name: 'one more than the unlocked: LOCKED', farm: farm({ bag: { egg: 12 }, locks: { egg: 5 } }), commands: [sell('egg', 8)] },
  { name: 'all locked (24 locked, 12 held): even one is LOCKED', farm: farm({ bag: { egg: 12 }, locks: { egg: 24 } }),
    commands: [sell('egg', 1)] },
  { name: 'more than held is still NOT_ENOUGH first', farm: farm({ bag: { egg: 2 }, locks: { egg: 1 } }), commands: [sell('egg', 3)] },
  { name: 'locked in the same batch, then sold past it: LOCKED', farm: farm({ bag: { egg: 12 } }),
    commands: [lock('egg', 10), sell('egg', 3)] },
  { name: 'unlocked in the same batch, then all sold', farm: farm({ bag: { egg: 12 }, locks: { egg: 12 } }),
    commands: [lock('egg', 0), sell('egg', 12)] },
  { name: 'a lock on another item does not stop this sale', farm: farm({ bag: { egg: 12, milk: 2 }, locks: { milk: 2 } }),
    commands: [sell('egg', 12)] },
  { name: 'the farm upgrade takes locked crops; the locks stay as they were',
    farm: farm({ bag: { crop_carrot: 5, crop_wheat: 6 }, coins: 100, locks: { crop_carrot: 5, crop_wheat: 9 } }),
    commands: [{ type: 'upgrade_farm' }] },
  { name: 'feeding takes locked carrots; the lock stays after the carrots are gone',
    farm: farm({ buildings: [coop(1, ['hen_white'])], bag: { crop_carrot: 1 }, locks: { crop_carrot: 4 } }),
    commands: [{ type: 'feed', building: 1, count: 1 }] },
];

const out = cases.map(c => {
  const r = applyFarmCommands(rules, structuredClone(c.farm), c.commands, T0);
  const expect = r.ok
    ? { ok: true, bag: r.state.bag, coins: r.state.coins, locks: r.state.locks ?? {} }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  return { name: c.name, farm: c.farm, commands: c.commands, now: T0, expect };
});

const note = 'SEN-C-818 locks (design SEN-C-799 v4, owner SEN-Q-1290 A, SEN-Q-1284): set_lock {item, count} keeps how many of an item '
  + 'Jasmine buys (economy.sell_prices; else NOT_LOCKABLE) are not for sale, 0 to economy.lock_max (LOCK_RANGE) whatever the bag holds; '
  + '0 removes it. sell refuses more than held minus locked (LOCKED); other uses ignore locks and never change them. Each case runs '
  + 'through server/src/parcels/farm.ts (server/test/parcels/locks.test.ts) and modules/dynamic_farm/parcel_farm.gd '
  + '(tests/dynamic_farm/test_locks.gd); both must give `expect`. Generated by tools/dev/dynamic_farm/lock_cases.ts.';
writeFileSync(FILE, JSON.stringify({ _note: note, cases: out }, null, 1) + '\n');
console.log(`${out.length} cases -> ${FILE}`);
