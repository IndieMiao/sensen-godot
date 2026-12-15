/**
 * C-232: writes tests/dynamic_farm/fixtures/fishing_cases.json, the fishing cases both sides run (server
 * test/parcels/fishing.test.ts, client tests/dynamic_farm/test_parcel_fishing.gd). Each `expect` is what the server
 * rules (assets/farm/data/dynamic_farm.json `fishing`) give; `reels` are reel replays step for step. Rerun after
 * changing the fishing numbers and review the diff.
 * SEN-C-775 (R40, C-748 final §12): tackle by Fishing level (Spinner 3, Carbon Rod 5, Reed Rod 11, Worm 13), fish by Fishing level
 * (skills.fishing.fish) and the Carbon Rod for the level-5-and-up fish; the old cases fish at Fishing 19 (everything open), the new
 * ones at their level; `gated_rolls` are the tier rolls at Fishing 1, 3, 5, 9 and 13.
 * SEN-C-796 (R40 / R50, C-748 final §12): ten fishing spots along the pier (fishing.spots). The old cases stand on the Dock (Fishing 1,
 * its three common fish); the Legendary, Fishing-level and edge cases stand on the spot they need; the new cases lock and open spots,
 * give the spot's experience and its coins per cast (the fraction carried).
 * SEN-C-846 (R20, the owner chose A in SEN-Q-1401): with the pearl rod in the bag a catch's coins per cast are the spot's × 1.3.
 *
 *   cd server && npx tsx ../tools/dev/dynamic_farm/fishing_cases.ts
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import { DEFAULT_CONTENT_DIR } from '../../../server/src/domain/content.js';
import { applyFarmCommands, type FarmCommand } from '../../../server/src/parcels/farm.js';
import { castDeadline, castSeed, initialReel, pickFish, reelTier, replayReel, rollRarity, stepReel, type FishingRules, type ReelTier }
  from '../../../server/src/parcels/fishing.js';
import { hash32 } from '../../../server/src/parcels/requests.js';
import { loadParcelRules } from '../../../server/src/parcels/rules.js';

const rules = loadParcelRules(DEFAULT_CONTENT_DIR);
const f = rules.fishing as FishingRules;
const OUT = path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'fishing_cases.json');
const T0 = 1795406400000;
const PARCEL = 'p-3512001';
type Farm = Record<string, unknown>;
/** C-297: a spot on the pier one can fish from (dynamic_farm.json fishing.pier); every cast below stands here unless it names another.
 * SEN-C-796: it is on the Dock (fishing.spots, Fishing 1). */
const SPOT: [number, number] = [2.21, 6.3];
/** SEN-C-796: a point on the fishing edge in each spot (the middle of its stretch). */
const AT: Record<string, [number, number]> = {
  spinner_point: [-1.52, 5.75], mackerel_run: [4.55, 2.74], deep_water: [1.0, 0.93], night_rail: [8.43, 0.98], reed_corner: [5.49, -2.14],
  worm_bank: [12.27, 2.12], deep_channel: [10.89, -2.77], eel_rocks: [16.22, 1.88], salmon_point: [16.06, -2.49],
};

/** Fishing experience that is exactly `level` (SEN-C-775). */
const fishingAt = (level: number): number => level <= 1 ? 0 : rules.skills!.list.fishing.xp[level - 2];
const at = (level: number) => ({ skills: { xp: { fishing: fishingAt(level) }, firsts: [] } });
/** A welcomed farm at full Energy (210 at Lv2) and Fishing 19 (SEN-C-775: every fish and all tackle open), a Starter Rod in the bag after its first pier visit. */
const base = (change: Farm = {}): Farm => ({
  v: 1, buildings: [], house: null, cleared: [], tilled: [], crops: {}, bag: { hoe_starter: 1, rod_starter: 1 },
  welcomed_at: T0 - 86_400_000 * 30, coins: 700, sales: 0, gathered: {}, blueprints_claimed: {},
  energy: { value: 210, at: T0, rested_on: null }, drops: [], drop_seq: 0, pail_water: 0, grants: {}, level: 2, requests_done: 0, ...at(19),
  fishing: { cast: null, casts: 3, caught: { fish_carp: 2 }, gifted_at: T0 - 86_400_000, bought: { day: null, counts: {} }, last: null },
  ...change,
});
/** The cast the server makes for `farm` at `now` (no bait, its best rod). */
function castOf(farm: Farm, now: number, bait: string | null = null, spot: [number, number] = SPOT) {
  const r = applyFarmCommands(rules, structuredClone(farm) as never, [{ type: 'cast_line', bait, spot }], now, { parcel_id: PARCEL });
  if (!r.ok) throw new Error(r.code);
  return r.state.fishing!.cast!;
}
const tierOf = (c: { rarity: number; rod: string }) => reelTier(f, c.rarity, f.rods.find(r => r.id === c.rod)!);
function played(seed: number, tier: ReelTier, hold: (s: ReturnType<typeof initialReel>, i: number) => boolean): string {
  const s = initialReel(f, seed);
  let out = '';
  for (let i = 0; s.outcome === 'playing'; i++) { const h = hold(s, i); out += h ? '1' : '0'; stepReel(f, s, h, tier); }
  return out;
}
const good = (seed: number, tier: ReelTier) => played(seed, tier, s => s.fish > s.bar);
const idle = (seed: number, tier: ReelTier) => played(seed, tier, () => false);
/** A line in the water: cast at T0, its seed for the 4th cast of this parcel. */
const inWater = (change: Farm = {}, bait: string | null = null, spot: [number, number] = SPOT) => {
  const before = base(change);
  const c = castOf(before, T0, bait, spot);
  return { farm: base({ ...change, energy: { value: 205, at: T0, rested_on: null },
    fishing: { ...(before.fishing as Farm), casts: 4, cast: c } }), c };
};

const cast = (bait: string | null = null, spot: [number, number] | null = SPOT): FarmCommand =>
  (spot ? { type: 'cast_line', bait, spot } : { type: 'cast_line', bait });
const reel = (hook_ms: number, inputs: string): FarmCommand => ({ type: 'reel_line', hook_ms, inputs });
const buy = (item: string, count = 1): FarmCommand => ({ type: 'buy', item, count });

const w = inWater();
const wGood = good(w.c.seed, tierOf(w.c));
const wIdle = idle(w.c.seed, tierOf(w.c));
const done = (hook: number, inputs: string) => w.c.bite_at + hook + inputs.length * f.reel.step_ms;
const carbon = inWater({ bag: { rod_starter: 1, rod_reed: 1, rod_carbon: 1 } });
const cGood = good(carbon.c.seed, tierOf(carbon.c));
const worm = inWater({ bag: { rod_starter: 1, bait_worm: 3 } }, 'bait_worm');
const wormGood = good(worm.c.seed, tierOf(worm.c));
// C-252: a new account (the first pier visit a day after its first visit to the parcel) — its first two bites land
// whatever comes back, and in the newbie period (7 days) a fish that gets away gives all 5 back.
const DAY = 86_400_000;
const newbie = (welcomed_at: number, bites: number, casts = bites) =>
  ({ welcomed_at, fishing: { cast: null, casts, caught: {}, gifted_at: T0 - DAY, bought: { day: null, counts: {} }, last: null, bites } });
const n0 = inWater(newbie(T0 - DAY, 0));
const n0Idle = idle(n0.c.seed, tierOf(n0.c));
const n1 = inWater(newbie(T0 - DAY, 1));
const n2 = inWater(newbie(T0 - DAY, 2));
const n2Idle = idle(n2.c.seed, tierOf(n2.c));
const n2Done = n2.c.bite_at + 100 + n2Idle.length * f.reel.step_ms;
const edge = (ago: number) => inWater(newbie(n2Done - ago, 2));
const inEdge = edge(7 * DAY - 1), outEdge = edge(7 * DAY);
// C-310: the first Legendary sure bite of a new account with a Carbon Rod and a Spinner (the seed found by the cast count).
const carbonLure = (() => {
  for (let casts = 0; casts < 500; casts++) {
    const x = inWater({ ...newbie(T0 - DAY, 0, casts), bag: { rod_starter: 1, rod_reed: 1, rod_carbon: 1, bait_lure: 2 } }, 'bait_lure', AT.salmon_point);
    if (x.c.rarity === 4) return x;
  }
  throw new Error('no Legendary cast');
})();
// SEN-C-775: a new account at Fishing 1 (sure bites): whatever tier comes back, the pier's three common fish; at Fishing 3 the
// Fine tier's perch and bass join, and with a Carbon Rod at Fishing 5 the mackerel and trout.
const gate = (level: number, bag: Farm, want: string[], spot: [number, number] = SPOT) => {
  for (let casts = 0; casts < 500; casts++) {
    const x = inWater({ ...newbie(T0 - DAY, 0, casts), ...at(level), bag }, null, spot);
    if (want.includes(pickFish(f, x.c.seed, x.c.rarity, x.c.rod, x.c.bait, { levels: rules.skills!.fishing.fish, top: level }))) return x;
  }
  throw new Error(`no ${want} at Fishing ${level}`);
};
const g1 = gate(1, { rod_starter: 1 }, ['fish_crucian', 'fish_carp', 'fish_mullet']);
const g3 = gate(3, { rod_starter: 1 }, ['fish_perch', 'fish_bass'], AT.spinner_point);
const g5 = gate(5, { rod_starter: 1, rod_carbon: 1 }, ['fish_mackerel', 'fish_trout'], AT.mackerel_run);
// SEN-C-796: a sure bite at Salmon Point (Fishing 19, ×1.45) and at Deep Water (Fishing 7, ×1.15); the second with 0.9 coins carried.
const s19 = gate(19, { rod_starter: 1, rod_carbon: 1, bait_lure: 1 }, ['fish_salmon', 'fish_sturgeon', 'fish_eel', 'fish_koi'], AT.salmon_point);
const d7 = gate(7, { rod_starter: 1, rod_carbon: 1 }, ['fish_arctic_char'], AT.deep_water);
const d7carry = { ...d7.farm, fishing: { ...(d7.farm.fishing as Farm), carry: 0.9 } };
/** SEN-C-846: the same farm with the pearl rod in the bag. */
const pearl = (farm: Farm): Farm => ({ ...farm, bag: { ...(farm.bag as Farm), rod_pearl: 1 } });
const oldSave = (() => {   // a save from before C-252: no bites, its one cast still in the water
  const x = inWater(newbie(T0 - 30 * DAY, 0, 0));
  const { bites: _, ...fishing } = x.farm.fishing as Farm;
  return { farm: { ...x.farm, fishing: { ...fishing, casts: 1 } }, c: x.c };
})();

const cases: [string, Farm, FarmCommand[], number][] = [
  ['the first pier visit gives a Starter Rod', base({ bag: { hoe_starter: 1 }, fishing: undefined }), [{ type: 'visit_pier' }], T0],
  ['the second visit gives nothing', base(), [{ type: 'visit_pier' }], T0],
  ['no rod: no cast', base({ bag: { hoe_starter: 1 } }), [cast()], T0],
  ['4 Energy: no cast, nothing changes', base({ energy: { value: 4, at: T0, rested_on: null } }), [cast()], T0],
  ['a cast takes 5 Energy; the server picks the tier, seed and bite', base(), [cast()], T0],
  ['an older save casts its first line', base({ fishing: undefined }), [cast()], T0 + 7],
  ['the best rod in the bag goes in', base({ bag: { rod_starter: 1, rod_reed: 1 } }), [cast()], T0 + 11],
  ['a Worm needs one in the bag', base(), [cast('bait_worm')], T0],
  ['a Worm halves the wait', base({ bag: { rod_starter: 1, bait_worm: 1 } }), [cast('bait_worm')], T0 + 13],
  ['a Spinner shifts the tiers', base({ bag: { rod_starter: 1, bait_lure: 2 } }), [cast('bait_lure')], T0 + 17],
  ['not a bait', base(), [cast('rod_starter')], T0],
  ['one line at a time', w.farm, [cast()], w.c.bite_at],
  ['C-260: a line left past its deadline is given up as the next goes in: none back', w.farm, [cast()], castDeadline(f, w.c) + 1],
  ['before the bite there is nothing to reel', w.farm, [reel(0, '1')], w.c.bite_at - 1],
  ['line in before the bite: all 5 back', w.farm, [{ type: 'cancel_line' }], w.c.bite_at - 1],
  ['C-260: line in after the bite is giving up: none back', w.farm, [{ type: 'cancel_line' }], w.c.bite_at],
  ['C-260: line in halfway through the reel: none back', w.farm, [{ type: 'cancel_line' }], w.c.bite_at + w.c.hook_ms + 4000],
  ['a played reel lands the fish', w.farm, [reel(400, wGood)], done(400, wGood)],
  ['the same reel twice in a batch: refused whole', w.farm, [reel(400, wGood), reel(400, wGood)], done(400, wGood)],
  ['a lost reel gets away: 3 back', w.farm, [reel(250, wIdle)], done(250, wIdle)],
  ['sent too soon after the bite: refused', w.farm, [reel(0, wGood)], w.c.bite_at + 1000],
  ['just inside the slack it counts', w.farm, [reel(0, wGood)], done(0, wGood) - 250],
  ['cut short: refused', w.farm, [reel(0, wGood.slice(0, -1))], done(0, wGood)],
  ['padded past the result: refused', w.farm, [reel(0, wGood + '0')], done(0, wGood) + 50],
  ['hooked after the window: got away', w.farm, [reel(w.c.hook_ms + 1, wGood)], done(w.c.hook_ms + 1, wGood)],
  ['C-260: a missed bite as the panel sends it: got away, 3 back', w.farm, [reel(w.c.hook_ms + 1, '0')], w.c.bite_at + w.c.hook_ms + 1],
  ['C-260: a missed bite claimed at the bite: refused', w.farm, [reel(w.c.hook_ms + 1, '0')], w.c.bite_at],
  ['C-260: a missed bite just inside the slack counts', w.farm, [reel(w.c.hook_ms + 1, '0')], w.c.bite_at + w.c.hook_ms + 1 - 250],
  ['C-260: a missed bite just outside the slack: refused', w.farm, [reel(w.c.hook_ms + 1, '0')], w.c.bite_at + w.c.hook_ms + 1 - 251],
  ['past the deadline: got away', w.farm, [reel(0, wGood)], castDeadline(f, w.c) + 1],
  ['nothing in the water', base(), [reel(0, wGood)], done(0, wGood)],
  ['the Carbon Rod reel lands', carbon.farm, [reel(2900, cGood)], carbon.c.bite_at + 2900 + cGood.length * f.reel.step_ms],
  ['a Worm is used once the fish has bitten', worm.farm, [reel(0, wormGood)], worm.c.bite_at + wormGood.length * f.reel.step_ms],
  ['a Worm stays on the hook when the line comes in before the bite', worm.farm, [{ type: 'cancel_line' }], worm.c.bite_at - 1],
  ['a Reed Rod for 80', base(), [buy('rod_reed')], T0],
  ['one Reed Rod is enough', base({ bag: { rod_starter: 1, rod_reed: 1 } }), [buy('rod_reed')], T0],
  ['SEN-C-775: the Reed Rod needs Fishing 11', base(at(10)), [buy('rod_reed')], T0],
  ['the Carbon Rod needs Fishing 5 (SEN-C-775)', base({ coins: 900, ...at(4) }), [buy('rod_carbon')], T0],
  ['the Carbon Rod at Fishing 5 for 600', base(at(5)), [buy('rod_carbon')], T0],
  ['599 coins: no Carbon Rod', base({ coins: 599, ...at(5) }), [buy('rod_carbon')], T0],
  ['SEN-C-775: Worms need Fishing 13', base(at(12)), [buy('bait_worm')], T0],
  ['30 Worms a day', base(), [buy('bait_worm', 20), buy('bait_worm', 10)], T0],
  ['the 31st Worm waits for tomorrow', base(), [buy('bait_worm', 30), buy('bait_worm', 1)], T0],
  ['yesterday’s Worms do not count', base({ fishing: { cast: null, casts: 0, caught: {}, gifted_at: T0, bought: { day: '2026-11-26', counts: { bait_worm: 30 } }, last: null } }),
    [buy('bait_worm', 30)], T0],
  ['the Spinner needs Fishing 3 (SEN-C-775)', base(at(2)), [buy('bait_lure')], T0],
  ['10 Spinners a day at Fishing 3', base(at(3)), [buy('bait_lure', 10), buy('bait_lure', 1)], T0],
  ['the Starter Rod is not sold', base(), [buy('rod_starter')], T0],
  ['C-252: a new account’s first bite lands whatever the trace', n0.farm, [reel(100, n0Idle)], n0.c.bite_at + 100 + n0Idle.length * f.reel.step_ms],
  ['C-252: the second bite lands though hooked after the window', n1.farm, [reel(n1.c.hook_ms + 5000, '0')], n1.c.bite_at + n1.c.hook_ms + 5050],
  ['C-252: the second bite lands past the C-232 deadline', n1.farm, [reel(60_000, '0')], castDeadline(f, n1.c) + 30_000],
  ['C-252: a sure bite lands once', n0.farm, [reel(100, n0Idle), reel(100, n0Idle)], n0.c.bite_at + 100 + n0Idle.length * f.reel.step_ms],
  ['C-252: a sure bite still waits for the bite', n0.farm, [reel(0, '0')], n0.c.bite_at - 1],
  ['C-252: a sure bite cannot be faster than the clock', n0.farm, [reel(0, n0Idle)], n0.c.bite_at + 1000],
  ['C-260: line in after a sure bite is giving up, none back in the newbie period', n0.farm, [{ type: 'cancel_line' }], n0.c.bite_at],
  ['C-252: line in before a sure bite does not use it', n0.farm, [{ type: 'cancel_line' }], n0.c.bite_at - 1],
  ['C-260: a stale sure line is given up as the next goes in, none back', n0.farm, [cast()], castDeadline(f, n0.c) + 1],
  ['C-252: the third bite is judged by the replay, all 5 back in the newbie period', n2.farm, [reel(100, n2Idle)], n2Done],
  ['C-252: the last millisecond of the newbie period gives all 5 back', inEdge.farm, [reel(100, n2Idle)], n2Done],
  ['C-252: after the newbie period 3 back', outEdge.farm, [reel(100, n2Idle)], n2Done],
  ['C-260: a missed bite in the newbie period: all 5 back', n2.farm, [reel(n2.c.hook_ms + 1, '0')], n2.c.bite_at + n2.c.hook_ms + 1],
  ['C-260: a reel sent past the deadline in the newbie period: all 5 back', n2.farm, [reel(0, n2Idle)], castDeadline(f, n2.c) + 1],
  ['C-260: line in after the bite in the newbie period: none back', n2.farm, [{ type: 'cancel_line' }], n2.c.bite_at],
  ['C-260: a line left past its deadline in the newbie period: none back', n2.farm, [cast()], castDeadline(f, n2.c) + 1],
  ['C-260: line in before the bite in the newbie period: all 5 back', n2.farm, [{ type: 'cancel_line' }], n2.c.bite_at - 1],
  ['C-252: a save from before C-252 counts its casts as bites', oldSave.farm, [reel(0, '0')], oldSave.c.bite_at + 50],
  ['C-310: a Carbon Rod with a Spinner can roll the Legendary tier', carbonLure.farm, [reel(0, '0')], carbonLure.c.bite_at + 50],
  ['C-310: the seven new fish sell at Jasmine’s', base({ bag: { rod_starter: 1, fish_trout: 1, fish_arctic_char: 1, fish_koi: 1, fish_catfish: 1,
    fish_sturgeon: 1, fish_eel: 1, fish_salmon: 1 } }), ['fish_trout', 'fish_arctic_char', 'fish_koi', 'fish_catfish', 'fish_sturgeon', 'fish_eel',
    'fish_salmon'].map(item => ({ type: 'sell', item, count: 1 }) as FarmCommand), T0],
  ['C-297: any edge within reach of the water fishes: the belvedere’s', base({ bag: { rod_starter: 1, rod_carbon: 1 } }), [cast(null, [13.4, 2.6])], T0],
  ['C-297: … the inner arm’s', base({ bag: { rod_starter: 1, rod_carbon: 1 } }), [cast(null, [5, 2.4])], T0],
  ['C-297: … by the steps at its foot', base(), [cast(null, [1.9, 8])], T0],
  ['C-297: the middle of the belvedere is too far from the water', base(), [cast(null, [14, 0])], T0],
  ['C-297: the land at the entrance is too far from the water', base(), [cast(null, [0, 10])], T0],
  ['C-297: off the deck (over the rail) is no spot', base(), [cast(null, [14, 3.5])], T0],
  ['C-297: a cast without a spot is refused', base(), [cast(null, null)], T0],
  ['C-297: a spot too far is refused before the Energy is looked at', base({ energy: { value: 0, at: T0, rested_on: null } }), [cast(null, [14, 0])], T0],
  ['SEN-C-775: at Fishing 1 a cast only rolls the pier\'s common tier', base(at(1)), [cast()], T0],
  ['SEN-C-775: at Fishing 1 the sure bite lands one of the three common fish, 8 experience', g1.farm, [reel(0, '0')], g1.c.bite_at + 50],
  ['SEN-C-775: at Fishing 3 a Fine bite lands a perch or a bass, 9 experience', g3.farm, [reel(0, '0')], g3.c.bite_at + 50],
  ['SEN-C-775: at Fishing 5 with a Carbon Rod a Fine bite can be a mackerel or a trout, 10 experience', g5.farm, [reel(0, '0')], g5.c.bite_at + 50],
  ['SEN-C-796: the Dock opens at Fishing 1: a cast there notes the spot', base(at(1)), [cast()], T0],
  ['SEN-C-796: Spinner Point needs Fishing 3: at 2 it is locked, no Energy taken', base(at(2)), [cast(null, AT.spinner_point)], T0],
  ['SEN-C-796: Spinner Point at Fishing 3 with the Starter Rod', base(at(3)), [cast(null, AT.spinner_point)], T0],
  ['SEN-C-796: Deep Water at Fishing 7 without a Carbon Rod is locked', base(at(7)), [cast(null, AT.deep_water)], T0],
  ['SEN-C-796: Deep Water at Fishing 6 with a Carbon Rod is locked', base({ ...at(6), bag: { rod_starter: 1, rod_carbon: 1 } }), [cast(null, AT.deep_water)], T0],
  ['SEN-C-796: Deep Water at Fishing 7 with a Carbon Rod', base({ ...at(7), bag: { rod_starter: 1, rod_carbon: 1 } }), [cast(null, AT.deep_water)], T0],
  ['SEN-C-796: Salmon Point needs Fishing 19', base({ ...at(18), bag: { rod_starter: 1, rod_carbon: 1 } }), [cast(null, AT.salmon_point)], T0],
  ...(['mackerel_run', 'night_rail', 'reed_corner', 'worm_bank', 'deep_channel', 'eel_rocks'] as const).map(id => [
    `SEN-C-796: ${id} opens at its Fishing level with a Carbon Rod`,
    base({ ...at(rules.fishing!.spots!.find(x => x.id === id)!.fishing), bag: { rod_starter: 1, rod_carbon: 1 } }), [cast(null, AT[id])], T0] as [string, Farm, FarmCommand[], number]),
  ['SEN-C-796: a catch at Salmon Point gives 17 experience and its price × 0.45 in coins, the fraction carried', s19.farm, [reel(0, '0')], s19.c.bite_at + 50],
  ['SEN-C-796: a catch at Deep Water gives 11 experience and 9 × 0.15 coins', d7.farm, [reel(0, '0')], d7.c.bite_at + 50],
  ['SEN-C-796: the carried fraction pays out once it reaches a coin', d7carry, [reel(0, '0')], d7.c.bite_at + 50],
  ['SEN-C-846: the pearl rod is not cast with: the Starter Rod goes in', base({ bag: { hoe_starter: 1, rod_starter: 1, rod_pearl: 1 } }), [cast()], T0],
  ['SEN-C-846: with the pearl rod a played catch at the Dock (×1.3) pays price × 0.3, the fraction carried', pearl(w.farm), [reel(0, wGood)],
    done(0, wGood)],
  ['SEN-C-846: the pearl rod at Salmon Point (×1.45 × 1.3 = ×1.885): price × 0.885 on top', pearl(s19.farm), [reel(0, '0')], s19.c.bite_at + 50],
  ['SEN-C-846: the pearl rod at Deep Water (×1.15 × 1.3) with 0.9 carried', pearl(d7carry), [reel(0, '0')], d7.c.bite_at + 50],
  ['SEN-C-846: with the pearl rod a fish that gets away pays nothing', pearl(w.farm), [reel(0, wIdle)], done(0, wIdle)],
  ['SEN-C-846: with the pearl rod a line given up after the bite pays nothing', pearl(s19.farm), [{ type: 'cancel_line' }], s19.c.bite_at + 50],
  ['fish sell at Jasmine’s', base({ bag: { rod_starter: 1, fish_seabass: 1, fish_mackerel: 2, fish_crucian: 3 } }),
    [{ type: 'sell', item: 'fish_seabass', count: 1 }, { type: 'sell', item: 'fish_mackerel', count: 2 }, { type: 'sell', item: 'fish_crucian', count: 3 }], T0],
];

const out = cases.map(([name, farm, commands, now]) => {
  const clean = JSON.parse(JSON.stringify(farm));
  const r = applyFarmCommands(rules, structuredClone(clean), commands, now, { parcel_id: PARCEL });
  const expect = r.ok ? { ok: true, bag: r.state.bag, energy: r.state.energy, coins: r.state.coins, fishing: r.state.fishing ?? null }
    : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} };
  return { name, farm: clean, commands, now, expect };
});

/** Reel replays: each tier on each rod, a played, an idle and a jittery trace, the outcome after every 40th step. */
const reels = [];
for (let i = 0; i < 6; i++) {
  const seed = castSeed(PARCEL, T0 + i * 997, i);
  for (const rarity of [1, 2, 3, 4]) for (const rod of f.rods) {
    const tier = reelTier(f, rarity, rod);
    for (const [kind, inputs] of [['played', good(seed, tier)], ['idle', idle(seed, tier)],
      ['jitter', played(seed, tier, (s, n) => (hash32(`${seed}:${n}`) % 100) < (s.fish > s.bar ? 80 : 30))]] as const) {
      const marks: [number, number, number, number][] = [];
      const s = initialReel(f, seed);
      for (let n = 0; n < inputs.length; n++) {
        stepReel(f, s, inputs[n] === '1', tier);
        if (s.step % 40 === 0 || s.outcome !== 'playing') marks.push([s.step, s.bar, s.fish, s.progress]);
      }
      reels.push({ seed, rarity, rod: rod.id, kind, inputs, outcome: replayReel(f, seed, tier, inputs)!.outcome, marks });
    }
  }
}
const rolls = Array.from({ length: 64 }, (_, i) => {
  const seed = castSeed(PARCEL, T0 + i, i);
  return { seed, ...Object.fromEntries(f.rods.map(rod => [rod.id, { none: rollRarity(f, seed, null, rod.id),
    bait_worm: rollRarity(f, seed, 'bait_worm', rod.id), bait_lure: rollRarity(f, seed, 'bait_lure', rod.id) }])) };
});

/** SEN-C-775: the tier rolls with the Fishing-level gate. */
const gated_rolls = Array.from({ length: 64 }, (_, i) => {
  const seed = castSeed(PARCEL, T0 + i, i);
  return { seed, ...Object.fromEntries([1, 3, 5, 9, 13].map(top => [`fishing_${top}`, Object.fromEntries(f.rods.map(rod => [rod.id, {
    none: rollRarity(f, seed, null, rod.id, { levels: rules.skills!.fishing.fish, top }),
    bait_worm: rollRarity(f, seed, 'bait_worm', rod.id, { levels: rules.skills!.fishing.fish, top }),
    bait_lure: rollRarity(f, seed, 'bait_lure', rod.id, { levels: rules.skills!.fishing.fish, top }) }]))])),
    picks: Object.fromEntries([3, 5, 9].map(top => [`fishing_${top}`, pickFish(f, seed, 2, 'rod_carbon', null, { levels: rules.skills!.fishing.fish, top })])) };
});

const note = 'C-232 fishing at the Aquatic Park pier (SEN-C-223 §6, SEN-Q-342): the Starter Rod on the first visit, casting (5 Energy, the server '
  + 'picks the tier, seed and bite), the reel replayed by the server (landed, got away 3 back, refused traces), the line in before the bite (5 back), '
  + 'the tackle limits at Jasmine\'s and fish sales; C-252 (SEN-Q-375): a new account\'s first two bites land whatever the trace, '
  + 'and in the newbie period a fish that gets away gives all 5 back; C-260 (SEN-Q-395): a line in after the bite, or one left past its deadline, '
  + 'is giving up — none back, newbie period or not — while a missed bite is a late hook (got away); C-297: a cast names the spot it stands on, '
  + 'any spot on the deck within fishing.pier.reach_m of the water (SPOT_FAR otherwise, NO_SPOT without one); C-310 (SEN-C-306 §5, SEN-Q-468): seven more fish, a Legendary tier, fish that need a better rod or a bait, `rolls` per rod and bait. Each case runs through server/src/parcels/farm.ts (server/test/parcels/fishing.test.ts) and '
  + 'modules/dynamic_farm/parcel_farm.gd (tests/dynamic_farm/test_parcel_fishing.gd); both must give `expect`. `reels` are reel replays with the '
  + 'state every 40th step, `rolls` the tier rolls. SEN-C-775 (R40): tackle and fish by Fishing level, the Carbon Rod for the level-5-and-up fish, '
  + 'experience by the fish\'s level; `gated_rolls` are tier rolls and Fine picks at those Fishing levels. SEN-C-796: ten fishing spots along the '
  + 'pier by Fishing level (fishing.spots; SPOT_LOCKED below its level or without its rod), the spot\'s fish and lower ones, the spot\'s experience and '
  + 'its coins per cast (price × (coins − 1), the fraction carried). SEN-C-846 (R20, SEN-Q-1401 A): with the pearl rod in the bag (fishing.coin_bonus) '
  + 'a catch\'s coins per cast are the spot\'s × 1.3; a fish that gets away or a line given up gets none. Generated by the server rules: tools/dev/dynamic_farm/fishing_cases.ts.';
writeFileSync(OUT, JSON.stringify({ _note: note, parcel_id: PARCEL, cases: out, reels, rolls, gated_rolls }, null, 1) + '\n');
console.log(`${out.length} cases, ${reels.length} reels → ${OUT}`);
for (const c of out) console.log(c.expect.ok ? 'ok  ' : `${String(c.expect.code).padEnd(18)}`, c.name);
const tally: Record<string, number> = {};
for (const r of reels) tally[`${r.kind}:${r.outcome}`] = (tally[`${r.kind}:${r.outcome}`] ?? 0) + 1;
console.log(tally);
