/** Aquatic Park 码头钓鱼（C-232）：投竿扣体力、服务端按种子重放收线记录判定、同一竿只能领一次、渔具限量。 */
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { DEFAULT_CONTENT_DIR } from '../../src/domain/content.js';
import { applyFarmCommands, emptyFarm, parseFarmCommands, welcome, withEconomy, type FarmCommand, type ParcelFarmState } from '../../src/parcels/farm.js';
import { castCoins, castDeadline, castSeed, castView, catchable, edgeDistance, fishableSpot, initialReel, insidePolygon, pickFish, reelTier, replayReel,
  rollRarity, stepReel, REPLAY_SLACK_MS, type FishingRules, type ReelTier } from '../../src/parcels/fishing.js';
import { hash32 as hash } from '../../src/parcels/requests.js';
import { loadParcelRules, parseParcelRules } from '../../src/parcels/rules.js';

/** 规则表原样（SEN-C-754：钓鱼农场 2 级开）。 */
const shipped = loadParcelRules(DEFAULT_CONTENT_DIR);
/**
 * 下面的用例只看钓鱼本身，用的是 1 级农场：规则里把钓鱼改成农场 1 级就开（SEN-C-754 R6 的开放等级单独测，见“opens at farm Lv2”）。
 * SEN-C-775（R40）起规则表按钓鱼等级开鱼和竿饵、5 级起的鱼要碳素竿；这些 C-232 / C-310 的用例测的是投竿、抽档、收线本身，
 * 用 C-310 那张表（每条鱼 1 级就能钓、竿饵按农场等级卖、鱼的条件照 SEN-Q-468），按钓鱼等级的门槛在“R40”里用规则表原样测。
 * 共用用例（fishing_cases.json）按规则表原样跑。SEN-C-796 起这张表去掉 fishing.spots（独立钓点另测）。
 */
const rules = (() => {
  const r = structuredClone(shipped);
  r.skills!.list.fishing.open = 1;
  for (const id of Object.keys(r.skills!.fishing.fish)) r.skills!.fishing.fish[id] = 1;
  r.fishing!.fish_needs = { fish_koi: { rod: 'rod_reed' }, fish_catfish: { bait: 'bait_worm' }, fish_sturgeon: { rod: 'rod_carbon' },
    fish_eel: { rod: 'rod_carbon', bait: 'bait_worm' }, fish_salmon: { rod: 'rod_carbon', bait: 'bait_lure' } };
  r.fishing!.goods = { rod_reed: { max_owned: 1 }, rod_carbon: { max_owned: 1, min_level: 4 }, bait_worm: { daily: 30 }, bait_lure: { daily: 10, min_level: 4 } };
  // SEN-C-796 的独立钓点在它自己的 describe 里用规则表原样测；这里整个码头一个钓点（C-775 以前的样子）。
  delete r.fishing!.spots;
  return r;
})();
const f = rules.fishing as FishingRules;
const T0 = Date.UTC(2026, 10, 28, 4);
const PARCEL = 'p-3512001';
const welcomed = (): ParcelFarmState => welcome(rules, emptyFarm(), T0)!;
/** C-297：码头上一处能钓的位置（离水 0.86 m，见 dynamic_farm.json fishing.pier）。下面没写位置的投竿都站在这里。 */
const SPOT: [number, number] = [14.23, 2.75];
const atSpot = (commands: FarmCommand[]): FarmCommand[] =>
  commands.map(c => (c.type === 'cast_line' && c.spot === undefined ? { ...c, spot: SPOT } : c));

function apply(state: ParcelFarmState, commands: FarmCommand[], now = T0) {
  return applyFarmCommands(rules, state, atSpot(commands), now, { parcel_id: PARCEL });
}
function run(state: ParcelFarmState, commands: FarmCommand[], now = T0): ParcelFarmState {
  const out = apply(state, commands, now);
  if (!out.ok) throw new Error(`${out.code} @${out.index}`);
  return out.state;
}
/** 首次进入、到过码头（拿了新手竿）的新农场：还在新手期，前两口必上钩（C-252）。 */
const freshAtPier = (): ParcelFarmState => run(welcomed(), [{ type: 'visit_pier' }]);
const DAY = 86_400_000;
/** 到过码头、过了新手期（30 天前进的地块）、已经咬过两次钩的农场：C-232 的原规则。 */
const atPier = (): ParcelFarmState => {
  const s = freshAtPier();
  return { ...s, welcomed_at: T0 - 30 * DAY, fishing: { ...s.fishing!, bites: 2 } };
};

/** 玩家照 P0 自动收线（P0FishingPanel.auto_play）：鱼在条上面就按住。 */
function goodInputs(seed: number, tier: ReelTier): string {
  const s = initialReel(f, seed);
  let out = '';
  while (s.outcome === 'playing') {
    const held = s.fish > s.bar;
    out += held ? '1' : '0';
    stepReel(f, s, held, tier);
  }
  return out;
}
/** 一直不按：条沉到底，鱼游走，脱钩。 */
function idleInputs(seed: number, tier: ReelTier): string {
  const s = initialReel(f, seed);
  let out = '';
  while (s.outcome === 'playing') { out += '0'; stepReel(f, s, false, tier); }
  return out;
}
const rodOf = (id: string) => f.rods.find(r => r.id === id)!;
/** 投一竿，返回投完的农场和这一竿。 */
function cast(state: ParcelFarmState, now = T0, bait: string | null = null) {
  const s = run(state, [{ type: 'cast_line', bait }], now);
  return { s, c: s.fishing!.cast! };
}
/** 咬钩后 hook 毫秒提竿、记录交完时的服务端时间。 */
const doneAt = (c: { bite_at: number }, hook: number, inputs: string) => c.bite_at + hook + inputs.length * f.reel.step_ms;

describe('dynamic_farm.json fishing (SEN-C-223 §6, SEN-Q-342)', () => {
  it('ships seven fish at 60 : 30 : 10, cast 5 Energy and 3 back when a fish gets away', () => {
    // C-310 adds seven more and a Legendary tier (its own describe below); the 0.4.7 seven keep their tiers and prices.
    expect(f.fish).toMatchObject({ fish_crucian: 1, fish_carp: 1, fish_mullet: 1, fish_perch: 2, fish_bass: 2, fish_mackerel: 2, fish_seabass: 3 });
    expect(f.weights.slice(0, 3)).toEqual([60, 30, 10]);
    expect([f.cast_energy, f.refund_fail]).toEqual([5, 3]);
    for (const [id, price] of Object.entries({ fish_crucian: 3, fish_carp: 4, fish_mullet: 4, fish_perch: 7, fish_bass: 7, fish_mackerel: 8, fish_seabass: 14 }))
      expect(rules.economy.sell_prices[id]).toBe(price);
  });

  it('ships the three rods and two baits: Reed 80 (Fishing 11), Carbon 600 (Fishing 5); Worm 2 (30 a day, Fishing 13), Spinner 6 (10 a day, Fishing 3)', () => {
    expect(f.starter_rod).toBe('rod_starter');
    expect(f.rods.map(r => [r.id, r.hook_bonus_ms, r.band_bonus, r.loss_mult]))
      .toEqual([['rod_starter', 0, 0, 1], ['rod_reed', 400, 0.03, 1], ['rod_carbon', 800, 0.05, 0.9]]);
    expect(Object.fromEntries(['rod_reed', 'rod_carbon', 'bait_worm', 'bait_lure'].map(id => [id, rules.economy.buy_prices[id]])))
      .toEqual({ rod_reed: 80, rod_carbon: 600, bait_worm: 2, bait_lure: 6 });
    expect(rules.economy.buy_prices.rod_starter).toBeUndefined();
    // SEN-C-775 (R40, C-748 final §12): tackle by Fishing level instead of the farm level.
    expect(shipped.fishing!.goods).toEqual({ rod_reed: { max_owned: 1, fishing: 11 }, rod_carbon: { max_owned: 1, fishing: 5 },
      bait_worm: { daily: 30, fishing: 13 }, bait_lure: { daily: 10, fishing: 3 } });
    // Worm: bites twice as fast, Fine +10 (60/30/10 → 50/40/10); Spinner: Rare +20 (→ 45/25/30). C-310: Legendary +0 / +5.
    expect(f.baits).toEqual({ bait_worm: { shift: [-10, 10, 0, 0], wait: 0.5 }, bait_lure: { shift: [-15, -5, 20, 5], wait: 1 } });
  });

  it('keeps the P0 reel: 50 ms steps, 30 s at most, the Common / Fine / Rare tiers of fishing.json', () => {
    expect(f.reel).toMatchObject({ step_ms: 50, max_steps: 600, bar_acceleration: 2.8, bar_max_speed: 0.75, initial_progress: 0.3 });
    expect(f.reel.tiers['1']).toEqual({ bar_size: 0.34, fish_speed: 0.2, turn_steps: 40, gain: 0.16, loss: 0.08 });
    expect(f.reel.tiers['3']).toEqual({ bar_size: 0.24, fish_speed: 0.44, turn_steps: 22, gain: 0.13, loss: 0.12 });
  });

  it('refuses malformed fishing rules at load time; rules without fishing cannot fish', () => {
    const bad = (patch: Record<string, unknown>) => () => parseParcelRules(structuredClone({ ...rules, fishing: { ...f, ...patch } }));
    expect(bad({ weights: [60, 30] })).toThrow();   // the Sea Bass's tier 3 would have no weight
    expect(bad({ weights: [] })).toThrow();
    expect(bad({ fish: { fish_unknown: 1 } })).toThrow();   // no sell price
    expect(bad({ starter_rod: 'rod_gold' })).toThrow();
    expect(bad({ refund_fail: 6 })).toThrow();   // more back than the cast cost
    expect(bad({ baits: { bait_worm: { shift: [1, 2], wait: 0.5 } } })).toThrow();
    const { fishing: _, ...withFish } = rules;
    // SEN-C-754：升级要交的“任意一种鱼”要有钓鱼规则，没有钓鱼的规则也不能有它。
    const without = { ...withFish, farm_levels: withFish.farm_levels.map(l => ({ ...l, items: Object.fromEntries(Object.entries(l.items).filter(([id]) => id !== '@fish')) })) };
    const none = parseParcelRules(structuredClone(without));
    expect(applyFarmCommands(none, welcomed(), [{ type: 'visit_pier' }], T0)).toMatchObject({ ok: false, code: 'NO_FISHING' });
  });
});

describe('fishing commands (C-232)', () => {
  it('parses the four commands; malformed reels are refused before they reach the farm', () => {
    expect(parseFarmCommands([{ type: 'visit_pier' }, { type: 'cast_line' }, { type: 'cast_line', bait: 'bait_worm' },
      { type: 'reel_line', hook_ms: 300, inputs: '0101' }, { type: 'cancel_line' }, { type: 'cast_line', spot: [14.23, 2.75] }]))
      .toEqual([{ type: 'visit_pier' }, { type: 'cast_line', bait: null, spot: null }, { type: 'cast_line', bait: 'bait_worm', spot: null },
        { type: 'reel_line', hook_ms: 300, inputs: '0101' }, { type: 'cancel_line' }, { type: 'cast_line', bait: null, spot: [14.23, 2.75] }]);
    for (const bad of [{ type: 'reel_line', hook_ms: 300, inputs: '' }, { type: 'reel_line', hook_ms: 300, inputs: '012' },
      { type: 'reel_line', hook_ms: -1, inputs: '1' }, { type: 'reel_line', hook_ms: 1.5, inputs: '1' }, { type: 'reel_line', inputs: '1' },
      { type: 'cast_line', bait: 3 }, { type: 'reel_line', hook_ms: 0, inputs: '1'.repeat(10_001) },
      // C-297: a spot is two numbers in metres.
      { type: 'cast_line', spot: [1] }, { type: 'cast_line', spot: [1, 2, 3] }, { type: 'cast_line', spot: ['1', 2] },
      { type: 'cast_line', spot: [1, 1e6] }, { type: 'cast_line', spot: { x: 1, z: 2 } }])
      expect(parseFarmCommands([bad])).toBeNull();
    // The outcome is never the client's: a `landed` field is simply not read.
    expect(parseFarmCommands([{ type: 'reel_line', hook_ms: 0, inputs: '1', outcome: 'landed', fish: 'fish_seabass' }]))
      .toEqual([{ type: 'reel_line', hook_ms: 0, inputs: '1' }]);
  });

  it('the first visit to the pier gives one Starter Rod, once', () => {
    const s = atPier();
    expect(s.bag.rod_starter).toBe(1);
    expect(freshAtPier().fishing).toMatchObject({ gifted_at: T0, cast: null, casts: 0, bites: 0 });
    expect(apply(s, [{ type: 'visit_pier' }], T0 + 1000)).toMatchObject({ ok: false, code: 'PIER_GIFTED' });
  });

  it('a cast needs a rod and 5 Energy: without enough it is refused and nothing changes', () => {
    expect(apply(welcomed(), [{ type: 'cast_line', bait: null }])).toMatchObject({ ok: false, code: 'NO_ROD', detail: { item: 'rod_starter' } });
    const low = atPier();
    low.energy = { value: 4, at: T0, rested_on: null };
    const out = apply(low, [{ type: 'cast_line', bait: null }]);
    expect(out).toMatchObject({ ok: false, code: 'NO_ENERGY', detail: { need: 5, have: 4 } });
    expect(low.fishing!.cast).toBeNull();
    // With 5 it casts: Energy −5, the server picks the tier, seed and bite time.
    low.energy = { value: 5, at: T0, rested_on: null };
    const { s, c } = cast(low);
    expect(s.energy!.value).toBe(0);
    expect(c).toMatchObject({ at: T0, rarity: rollRarity(f, castSeed(PARCEL, T0, 0), null, 'rod_starter'), seed: castSeed(PARCEL, T0, 0), bait: null,
      rod: 'rod_starter', hook_ms: 2200 });
    expect(c.bite_at - T0).toBeGreaterThanOrEqual(f.bite_min_ms);
    expect(c.bite_at - T0).toBeLessThan(f.bite_min_ms + f.bite_spread_ms);
    expect(s.fishing!.casts).toBe(1);
    // One line at a time.
    expect(apply(s, [{ type: 'cast_line', bait: null }], T0 + 1000)).toMatchObject({ ok: false, code: 'ALREADY_CASTING' });
  });

  it('the server replays the reel: a played-out trace lands the fish of the cast’s tier; the same cast cannot be claimed twice', () => {
    const { s, c } = cast(atPier());
    const tier = reelTier(f, c.rarity, rodOf('rod_starter'));
    const inputs = goodInputs(c.seed, tier);
    expect(replayReel(f, c.seed, tier, inputs)!.outcome).toBe('caught');
    const at = doneAt(c, 400, inputs);
    const out = run(s, [{ type: 'reel_line', hook_ms: 400, inputs }], at);
    const fish = pickFish(f, c.seed, c.rarity, c.rod, c.bait);
    expect(f.fish[fish]).toBe(c.rarity);
    expect(out.bag[fish]).toBe(1);
    expect(out.fishing).toMatchObject({ cast: null, caught: { [fish]: 1 }, last: { result: 'landed', fish, at, refund: 0 } });
    expect(out.energy!.value).toBe(195);
    // The same reel again: nothing in the water, nothing more in the bag.
    expect(apply(out, [{ type: 'reel_line', hook_ms: 400, inputs }], at + 10)).toMatchObject({ ok: false, code: 'NO_CAST' });
    // Twice in one batch: refused as a whole, so not even the first lands.
    expect(apply(s, [{ type: 'reel_line', hook_ms: 400, inputs }, { type: 'reel_line', hook_ms: 400, inputs }], at))
      .toMatchObject({ ok: false, index: 1, code: 'NO_CAST' });
  });

  it('a lost reel gets away: 3 Energy back, no fish', () => {
    const { s, c } = cast(atPier());
    const inputs = idleInputs(c.seed, reelTier(f, c.rarity, rodOf('rod_starter')));
    const out = run(s, [{ type: 'reel_line', hook_ms: 100, inputs }], doneAt(c, 100, inputs));
    expect(out.fishing).toMatchObject({ cast: null, caught: {}, last: { result: 'escaped', fish: null, refund: 3 } });
    expect(out.energy!.value).toBe(198);
    expect(Object.keys(out.bag).filter(k => k.startsWith('fish_'))).toEqual([]);
  });

  it('refuses a forged trace: cut short, padded past the end, or longer than the time since the bite', () => {
    const { s, c } = cast(atPier());
    const tier = reelTier(f, c.rarity, rodOf('rod_starter'));
    const inputs = goodInputs(c.seed, tier);
    const at = doneAt(c, 0, inputs);
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs: inputs.slice(0, -1) }], at))
      .toMatchObject({ ok: false, code: 'REEL_INPUT', detail: { reason: 'unfinished' } });
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs: inputs + '1' }], at + 50))
      .toMatchObject({ ok: false, code: 'REEL_INPUT', detail: { reason: 'unfinished' } });
    // Sent the moment the fish bit: a 10 s reel cannot be over yet.
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs }], c.bite_at)).toMatchObject({ ok: false, code: 'REEL_INPUT', detail: { reason: 'too_fast' } });
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs }], at - REPLAY_SLACK_MS - 1)).toMatchObject({ ok: false, code: 'REEL_INPUT' });
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs }], at - REPLAY_SLACK_MS)).toMatchObject({ ok: true });
    // Before the bite there is nothing to reel.
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs: '1' }], c.bite_at - 1)).toMatchObject({ ok: false, code: 'TOO_EARLY' });
  });

  it('a hook after the window, or a result past the deadline, gets away whatever the trace says', () => {
    const { s, c } = cast(atPier());
    const inputs = goodInputs(c.seed, reelTier(f, c.rarity, rodOf('rod_starter')));
    const late = run(s, [{ type: 'reel_line', hook_ms: c.hook_ms + 1, inputs }], doneAt(c, c.hook_ms + 1, inputs));
    expect(late.fishing!.last).toMatchObject({ result: 'escaped', refund: 3 });
    const stale = run(s, [{ type: 'reel_line', hook_ms: 0, inputs }], castDeadline(f, c) + 1);
    expect(stale.fishing!.last).toMatchObject({ result: 'escaped', refund: 3 });
  });

  it('C-260: a hook claimed after the window must be after it on the server clock too', () => {
    const { s, c } = cast(atPier());
    // A missed bite as the client sends it: hooked just after the window, one step.
    const missed = { type: 'reel_line', hook_ms: c.hook_ms + 1, inputs: '0' } as const;
    // The moment the fish bit the window cannot have passed: refused, the line stays in.
    expect(apply(s, [missed], c.bite_at)).toMatchObject({ ok: false, code: 'REEL_INPUT', detail: { reason: 'too_fast' } });
    expect(apply(s, [{ ...missed, hook_ms: 600_000 }], c.bite_at + c.hook_ms + 1))
      .toMatchObject({ ok: false, code: 'REEL_INPUT', detail: { reason: 'too_fast' } });
    expect(apply(s, [missed], c.bite_at + c.hook_ms + 1 - REPLAY_SLACK_MS - 1)).toMatchObject({ ok: false, code: 'REEL_INPUT' });
    const ok = run(s, [missed], c.bite_at + c.hook_ms + 1 - REPLAY_SLACK_MS);
    expect(ok.fishing).toMatchObject({ cast: null, bites: 3, last: { result: 'escaped', refund: 3 } });
  });

  it('line in before the bite gives all 5 back and keeps the bait; after the bite it is giving up: none back, the bait used (C-260)', () => {
    const baited = atPier();
    baited.bag.bait_worm = 2;
    const { s, c } = cast(baited, T0, 'bait_worm');
    const before = run(s, [{ type: 'cancel_line' }], c.bite_at - 1);
    expect(before.fishing!.last).toMatchObject({ result: 'cancelled', refund: 5 });
    expect(before.energy!.value).toBe(200);
    expect(before.bag.bait_worm).toBe(2);
    const after = run(s, [{ type: 'cancel_line' }], c.bite_at);
    expect(after.fishing!.last).toMatchObject({ result: 'escaped', refund: 0 });
    expect(after.energy!.value).toBe(195);
    expect(after.bag.bait_worm).toBe(1);
    // Halfway through the reel, past the window: still giving up.
    expect(run(s, [{ type: 'cancel_line' }], c.bite_at + c.hook_ms + 5000).fishing!.last).toMatchObject({ result: 'escaped', refund: 0 });
    expect(apply(after, [{ type: 'cancel_line' }], c.bite_at + 1)).toMatchObject({ ok: false, code: 'NO_CAST' });
  });

  it('a line left past its deadline is given up when the next cast goes in: none back (C-260)', () => {
    const { s, c } = cast(atPier());
    expect(apply(s, [{ type: 'cast_line', bait: null }], castDeadline(f, c))).toMatchObject({ ok: false, code: 'ALREADY_CASTING' });
    const next = run(s, [{ type: 'cast_line', bait: null }], castDeadline(f, c) + 1);
    expect(next.fishing!.last).toMatchObject({ result: 'escaped', refund: 0 });
    expect(next.energy!.value).toBe(190);
    expect(next.fishing!.casts).toBe(2);
    expect(next.fishing!.cast!.at).toBe(castDeadline(f, c) + 1);
  });

  it('baits: one is needed in the bag; a worm halves the wait and is used once the fish has bitten', () => {
    expect(apply(atPier(), [{ type: 'cast_line', bait: 'bait_worm' }])).toMatchObject({ ok: false, code: 'NO_BAIT', detail: { item: 'bait_worm' } });
    expect(apply(atPier(), [{ type: 'cast_line', bait: 'rod_reed' }])).toMatchObject({ ok: false, code: 'NO_BAIT' });
    const baited = atPier();
    baited.bag.bait_worm = 1;
    const { s, c } = cast(baited, T0, 'bait_worm');
    expect(c.bait).toBe('bait_worm');
    expect(c.bite_at - T0).toBe(Math.round((f.bite_min_ms + (castWait(c.seed))) * 0.5));
    const inputs = goodInputs(c.seed, reelTier(f, c.rarity, rodOf('rod_starter')));
    const out = run(s, [{ type: 'reel_line', hook_ms: 0, inputs }], doneAt(c, 0, inputs));
    expect(out.bag.bait_worm).toBeUndefined();
  });

  it('rolls 60 : 30 : 10 by seed; the Worm shifts it to 50 : 40 : 10 and the Spinner to 45 : 25 : 30', () => {
    const share = (bait: string | null) => {
      const n = [0, 0, 0];
      for (let i = 0; i < 20_000; i++) n[rollRarity(f, castSeed(PARCEL, T0 + i, i), bait, 'rod_starter') - 1]++;
      return n.map(x => Math.round(x / 200));
    };
    const near = (got: number[], want: number[]) => got.forEach((g, i) => expect(Math.abs(g - want[i])).toBeLessThanOrEqual(2));
    near(share(null), [60, 30, 10]);
    near(share('bait_worm'), [50, 40, 10]);
    near(share('bait_lure'), [45, 25, 30]);
    // Every fish of a tier can come up on a cast that can catch it (C-310: the Carbon Rod with each bait).
    const seen = new Set<string>();
    for (let i = 0; i < 300; i++) for (const t of [1, 2, 3, 4]) for (const bait of [null, 'bait_worm', 'bait_lure'])
      if (Object.keys(f.fish).some(id => f.fish[id] === t && catchable(f, id, 'rod_carbon', bait)))
        seen.add(pickFish(f, castSeed(PARCEL, T0, i), t, 'rod_carbon', bait));
    expect([...seen].sort()).toEqual(Object.keys(f.fish).sort());
  });

  it('casts with the best rod in the bag: the Carbon Rod widens the band 5 points, loses 10 % less and hooks 0.8 s longer', () => {
    const s = atPier();
    s.bag.rod_reed = 1;
    expect(cast(s).c).toMatchObject({ rod: 'rod_reed', hook_ms: 2600 });
    s.bag.rod_carbon = 1;
    const { c } = cast(s);
    expect(c).toMatchObject({ rod: 'rod_carbon', hook_ms: 3000 });
    const t = reelTier(f, 1, rodOf('rod_carbon'));
    expect(t.bar_size).toBeCloseTo(0.39, 10);
    expect(t.loss).toBeCloseTo(0.072, 10);
    expect(reelTier(f, 3, rodOf('rod_reed')).bar_size).toBeCloseTo(0.27, 10);
  });

  it('sells fish at Jasmine’s prices', () => {
    const s = atPier();
    s.bag.fish_seabass = 2;
    s.bag.fish_crucian = 1;
    const out = run(s, [{ type: 'sell', item: 'fish_seabass', count: 2 }, { type: 'sell', item: 'fish_crucian', count: 1 }]);
    expect(out.coins).toBe(31);
    expect(apply(out, [{ type: 'sell', item: 'rod_starter', count: 1 }])).toMatchObject({ ok: false, code: 'NOT_SELLABLE' });
  });

  it('a save from before C-232 reads and writes without a fishing field', () => {
    const old = welcomed();
    expect(withEconomy(old).fishing).toBeUndefined();
    expect(run(old, [{ type: 'till', cell: '1,1' }]).fishing).toBeUndefined();
  });
});

/**
 * C-252（所有者 SEN-Q-375 newbie_two，照 P0）：账号前两次咬钩必上钩（P0 q(219)），新手期（首次进地块后 7 天）里脱钩退这一竿的全部体力。
 * 都由服务端判定：客户端交什么记录、什么时候提竿，前两口都是服务端按种子挑的那条鱼；第三口起照 C-232 重放判定。
 */
describe('newbie fishing rules (C-252)', () => {
  const tierOf = (c: { rarity: number; rod: string }) => reelTier(f, c.rarity, rodOf(c.rod));
  /** 投一竿、咬钩后交一条一直不按的记录（原规则下必脱钩）。 */
  const idleReel = (state: ParcelFarmState, now = T0) => {
    const { s, c } = cast(state, now);
    const inputs = idleInputs(c.seed, tierOf(c));
    expect(replayReel(f, c.seed, tierOf(c), inputs)!.outcome).toBe('escaped');
    return { s, c, inputs, at: doneAt(c, 100, inputs) };
  };

  it('ships the P0 count: two sure bites; malformed counts are refused at load time', () => {
    expect(f.sure_bites).toBe(2);
    expect(rules.energy.blessing.days).toBe(7);
    const bad = (sure_bites: unknown) => () => parseParcelRules(structuredClone({ ...rules, fishing: { ...f, sure_bites } }));
    expect(bad(-1)).toThrow();
    expect(bad(1.5)).toThrow();
    expect(bad('2')).toThrow();
    const { sure_bites: _, ...without } = f;
    const none = parseParcelRules(structuredClone({ ...rules, fishing: without }));
    // Without the count there are no sure bites: a lost reel on a new account gets away.
    const { s, c, inputs, at } = idleReel(freshAtPier());
    const out = applyFarmCommands(none, s, [{ type: 'reel_line', hook_ms: 100, inputs }], at, { parcel_id: PARCEL });
    expect(out.ok && out.state.fishing!.last).toMatchObject({ result: 'escaped' });
    expect(out.ok && out.state.bag[pickFish(f, c.seed, c.rarity, c.rod, c.bait)]).toBeUndefined();
  });

  it('a new account’s first two bites land whatever the trace or the hook time; the third is judged by the replay', () => {
    // 1st: a trace that loses the fish still lands the cast's fish.
    const one = idleReel(freshAtPier());
    const first = run(one.s, [{ type: 'reel_line', hook_ms: 100, inputs: one.inputs }], one.at);
    const fish1 = pickFish(f, one.c.seed, one.c.rarity, one.c.rod, one.c.bait);
    expect(first.bag[fish1]).toBe(1);
    expect(first.fishing).toMatchObject({ cast: null, bites: 1, caught: { [fish1]: 1 }, last: { result: 'landed', fish: fish1, refund: 0 } });
    // 2nd: hooked long after the window and past the C-232 deadline: the float stays down until the player hooks.
    const t2 = one.at + 10_000;
    const { s: s2, c: c2 } = cast(first, t2);
    const late = c2.hook_ms + 60_000;
    expect(c2.bite_at + late).toBeGreaterThan(castDeadline(f, c2));
    const second = run(s2, [{ type: 'reel_line', hook_ms: late, inputs: '0' }], c2.bite_at + late + f.reel.step_ms);
    const fish2 = pickFish(f, c2.seed, c2.rarity, c2.rod, c2.bait);
    expect(second.fishing).toMatchObject({ cast: null, bites: 2, last: { result: 'landed', fish: fish2 } });
    expect(second.fishing!.caught[fish2]).toBeGreaterThanOrEqual(1);
    // 3rd: the C-232 rules again — a lost reel gets away, a hook after the window gets away, a played reel lands.
    const t3 = c2.bite_at + late + 10_000;
    const three = idleReel(second, t3);
    const third = run(three.s, [{ type: 'reel_line', hook_ms: 100, inputs: three.inputs }], three.at);
    expect(third.fishing).toMatchObject({ bites: 3, last: { result: 'escaped', fish: null } });
    expect(apply(three.s, [{ type: 'reel_line', hook_ms: 100, inputs: '0' }], three.at)).toMatchObject({ ok: false, code: 'REEL_INPUT' });
    const lateThird = run(three.s, [{ type: 'reel_line', hook_ms: three.c.hook_ms + 1, inputs: goodInputs(three.c.seed, tierOf(three.c)) }],
      doneAt(three.c, three.c.hook_ms + 1, goodInputs(three.c.seed, tierOf(three.c))));
    expect(lateThird.fishing!.last).toMatchObject({ result: 'escaped' });
    const good = goodInputs(three.c.seed, tierOf(three.c));
    expect(run(three.s, [{ type: 'reel_line', hook_ms: 0, inputs: good }], doneAt(three.c, 0, good)).fishing!.last).toMatchObject({ result: 'landed' });
  });

  it('a sure bite lands once: the same reel again, or twice in a batch, is refused; it still waits for the bite and the clock', () => {
    const { s, c, inputs, at } = idleReel(freshAtPier());
    const out = run(s, [{ type: 'reel_line', hook_ms: 100, inputs }], at);
    const fish = pickFish(f, c.seed, c.rarity, c.rod, c.bait);
    expect(apply(out, [{ type: 'reel_line', hook_ms: 100, inputs }], at + 10)).toMatchObject({ ok: false, code: 'NO_CAST' });
    expect(apply(s, [{ type: 'reel_line', hook_ms: 100, inputs }, { type: 'reel_line', hook_ms: 100, inputs }], at))
      .toMatchObject({ ok: false, index: 1, code: 'NO_CAST' });
    expect(Object.entries(out.bag).filter(([k]) => k.startsWith('fish_'))).toEqual([[fish, 1]]);
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs: '1' }], c.bite_at - 1)).toMatchObject({ ok: false, code: 'TOO_EARLY' });
    expect(apply(s, [{ type: 'reel_line', hook_ms: 0, inputs }], c.bite_at)).toMatchObject({ ok: false, code: 'REEL_INPUT', detail: { reason: 'too_fast' } });
    expect(apply(s, [{ type: 'reel_line', hook_ms: 100, inputs }], at - REPLAY_SLACK_MS)).toMatchObject({ ok: true });
    // The client cannot name the fish or the outcome: those fields are not read.
    expect(parseFarmCommands([{ type: 'reel_line', hook_ms: 100, inputs: '0', outcome: 'landed', fish: 'fish_seabass' }]))
      .toEqual([{ type: 'reel_line', hook_ms: 100, inputs: '0' }]);
  });

  it('as in P0, line in after a sure bite or a stale line still gets away and uses one of the two (none back, C-260); line in before the bite does not', () => {
    const { s, c } = cast(freshAtPier());
    const before = run(s, [{ type: 'cancel_line' }], c.bite_at - 1);
    expect(before.fishing).toMatchObject({ bites: 0, last: { result: 'cancelled', refund: 5 } });
    const after = run(s, [{ type: 'cancel_line' }], c.bite_at);
    expect(after.fishing).toMatchObject({ bites: 1, last: { result: 'escaped', refund: 0 } });
    expect(after.energy!.value).toBe(195);
    const stale = run(s, [{ type: 'cast_line', bait: null }], castDeadline(f, c) + 1);
    expect(stale.fishing).toMatchObject({ bites: 1, casts: 2, last: { result: 'escaped', refund: 0 } });
    expect(apply(s, [{ type: 'cast_line', bait: null }], castDeadline(f, c))).toMatchObject({ ok: false, code: 'ALREADY_CASTING' });
    // The second sure bite still lands after one got away.
    const { s: s2, c: c2 } = cast(after, c.bite_at + 1000);
    expect(run(s2, [{ type: 'reel_line', hook_ms: 0, inputs: '0' }], c2.bite_at + 50).fishing).toMatchObject({ bites: 2, last: { result: 'landed' } });
  });

  it('in the newbie period (7 days from the first visit) a fish that gets away gives all 5 back; from then on 3', () => {
    const past = (welcomedAgo: number): ParcelFarmState => {
      const s = atPier();
      return { ...s, welcomed_at: T0 - welcomedAgo };
    };
    const lost = (state: ParcelFarmState) => {
      const { s, inputs, at } = idleReel(state);
      return run(s, [{ type: 'reel_line', hook_ms: 100, inputs }], at);
    };
    const inside = lost(past(7 * DAY - 60_000));
    expect(inside.fishing!.last).toMatchObject({ result: 'escaped', refund: 5 });
    expect(inside.energy!.value).toBe(200);
    // The last millisecond of the period, settled at the reel's own time.
    const edge = idleReel(past(0));
    const lastMs = run({ ...edge.s, welcomed_at: edge.at - 7 * DAY + 1 }, [{ type: 'reel_line', hook_ms: 100, inputs: edge.inputs }], edge.at);
    expect(lastMs.fishing!.last).toMatchObject({ refund: 5 });
    const ended = run({ ...edge.s, welcomed_at: edge.at - 7 * DAY }, [{ type: 'reel_line', hook_ms: 100, inputs: edge.inputs }], edge.at);
    expect(ended.fishing!.last).toMatchObject({ result: 'escaped', refund: 3 });
    expect(lost(past(30 * DAY)).fishing!.last).toMatchObject({ refund: 3 });
    // Every kind of reel that fails: a late hook (the client's missed bite), a result past the deadline.
    const { s, c } = cast(past(DAY));
    const g = goodInputs(c.seed, tierOf(c));
    expect(run(s, [{ type: 'reel_line', hook_ms: c.hook_ms + 1, inputs: g }], doneAt(c, c.hook_ms + 1, g)).fishing!.last).toMatchObject({ refund: 5 });
    expect(run(s, [{ type: 'reel_line', hook_ms: c.hook_ms + 1, inputs: '0' }], c.bite_at + c.hook_ms + 1).fishing!.last)
      .toMatchObject({ result: 'escaped', refund: 5 });
    expect(run(s, [{ type: 'reel_line', hook_ms: 0, inputs: g }], castDeadline(f, c) + 1).fishing!.last).toMatchObject({ result: 'escaped', refund: 5 });
    // C-260 (SEN-Q-395): giving up after the bite is not a failed reel — line in, a stale line: none back in the period too.
    expect(run(s, [{ type: 'cancel_line' }], c.bite_at).fishing!.last).toMatchObject({ result: 'escaped', refund: 0 });
    expect(run(s, [{ type: 'cancel_line' }], c.bite_at).energy!.value).toBe(195);
    expect(run(s, [{ type: 'cast_line', bait: null }], castDeadline(f, c) + 1).fishing!.last).toMatchObject({ result: 'escaped', refund: 0 });
    // Line in before the bite still gives all 5 back.
    expect(run(s, [{ type: 'cancel_line' }], c.bite_at - 1).fishing!.last).toMatchObject({ result: 'cancelled', refund: 5 });
    // Still up to the Energy cap only.
    const full = { ...s, energy: { value: 198, at: c.bite_at, rested_on: null } };
    const capped = { type: 'reel_line', hook_ms: c.hook_ms + 1, inputs: '0' } as const;
    expect(run(full, [capped], c.bite_at + c.hook_ms + 1).fishing!.last).toMatchObject({ refund: 2 });
    // The bait is still used, given up or got away.
    const baited = past(DAY);
    baited.bag.bait_worm = 1;
    const w = cast(baited, T0, 'bait_worm');
    expect(run(w.s, [{ type: 'cancel_line' }], w.c.bite_at).bag.bait_worm).toBeUndefined();
    expect(run(w.s, [{ ...capped, hook_ms: w.c.hook_ms + 1 }], w.c.bite_at + w.c.hook_ms + 1).bag.bait_worm).toBeUndefined();
  });

  it('C-260: a client that sees the tier at the bite cannot line in a cast it does not like for free, newbie or not', () => {
    for (const ago of [DAY, 30 * DAY]) {
      const { s, c } = cast({ ...atPier(), welcomed_at: T0 - ago });
      expect(c.bite_at).toBeGreaterThan(T0);
      const given = run(s, [{ type: 'cancel_line' }], c.bite_at);
      expect(given.energy!.value).toBe(195);
      expect(given.fishing!.last).toMatchObject({ result: 'escaped', refund: 0 });
      // Nor by claiming a missed bite before the window is over.
      expect(apply(s, [{ type: 'reel_line', hook_ms: c.hook_ms + 1, inputs: '0' }], c.bite_at + 1)).toMatchObject({ ok: false, code: 'REEL_INPUT' });
    }
  });

  it('a save from before C-252 counts its casts as bites: never more sure bites than it should have', () => {
    const { bites: _, ...rest } = atPier().fishing!;
    const read = (fishing: Record<string, unknown>) => run({ ...atPier(), fishing: fishing as never }, [{ type: 'till', cell: '1,1' }]).fishing!.bites;
    expect(read({ ...rest, casts: 3 })).toBe(3);
    expect(read({ ...rest, casts: 0 })).toBe(0);
    // One cast so far, still in the water: that line is the first bite and lands.
    const fresh = freshAtPier();
    const { s, c } = cast({ ...fresh, welcomed_at: T0 - 30 * DAY });
    const { bites: __, ...noBites } = s.fishing!;
    expect(noBites.casts).toBe(1);
    const out = run({ ...s, fishing: noBites as never }, [{ type: 'reel_line', hook_ms: 0, inputs: '0' }], c.bite_at + 50);
    expect(out.fishing).toMatchObject({ bites: 1, last: { result: 'landed' } });
  });
});

/**
 * C-241 防刷：咬钩前收线全退体力、不扣鱼饵（C-223 的规则不变），所以咬钩前客户端拿到的东西里不能有能推出这一竿档次或鱼种的信息。
 * 正式服的种子是服务端随机数（FarmContext.cast_seed），回给客户端的存档到咬钩时刻之前去掉 rarity 和 seed（castView）。
 */
describe('C-241 nothing before the bite tells the client what the cast holds', () => {
  /** 按服务端随机来源投一竿（routes.ts 传的是 node:crypto randomInt，这里换成给定的种子）。 */
  function castWith(state: ParcelFarmState, seed: number, now = T0, bait: string | null = null) {
    const out = applyFarmCommands(rules, state, [{ type: 'cast_line', bait, spot: SPOT }], now, { parcel_id: PARCEL, cast_seed: () => seed });
    if (!out.ok) throw new Error(out.code);
    return { s: out.state, c: out.state.fishing!.cast! };
  }

  it('with a server random source the seed is that number, not one the parcel, the time and the cast count give', () => {
    const { c } = castWith(atPier(), 0xDEADBEEF);
    expect(c.seed).toBe(0xDEADBEEF);
    expect(c.seed).not.toBe(castSeed(PARCEL, T0, 0));
    expect(c.rarity).toBe(rollRarity(f, 0xDEADBEEF, null, c.rod));
    expect(c.bite_at - T0).toBe(f.bite_min_ms + castWait(0xDEADBEEF));
    // Out-of-range sources are folded into 0 … 2^32−1 like the client's own seed.
    expect(castWith(atPier(), 2 ** 32 + 5).c.seed).toBe(5);
  });

  it('the client view hides the tier and the seed until the server time reaches the bite, then shows the cast as saved', () => {
    const { s, c } = castWith(atPier(), 123_456_789);
    for (const at of [T0, c.bite_at - 1]) {
      const v = castView(s.fishing, at)!;
      expect(v.cast).toEqual({ at: T0, bite_at: c.bite_at, hook_ms: c.hook_ms, bait: null, rod: 'rod_starter', spot: SPOT });
      expect(JSON.stringify(v)).not.toMatch(/rarity|seed/);
      // Nothing else of the save changes, and the saved cast keeps both.
      expect({ ...v, cast: null }).toEqual({ ...s.fishing, cast: null });
      expect(s.fishing!.cast).toMatchObject({ rarity: c.rarity, seed: 123_456_789 });
    }
    expect(castView(s.fishing, c.bite_at)).toEqual(s.fishing);
    expect(castView(s.fishing, c.bite_at + 5000)).toEqual(s.fishing);
    expect(castView(undefined, T0)).toBeUndefined();
    const idle = atPier().fishing!;
    expect(castView(idle, T0)).toBe(idle);
  });

  it('seeds that share a bite time still roll 60 : 30 : 10: the bite time tells nothing of the tier', () => {
    // The bite time is all the client sees of a seed before the bite. Group many random seeds by their bite time: within a
    // group the tiers are still spread as the weights say.
    const byWait = new Map<number, number[]>();
    let x = 7;
    for (let i = 0; i < 60_000; i++) {
      x = (Math.imul(x, 1664525) + 1013904223) >>> 0;
      const w = castWait(x) % 10;   // ten bands of bite times
      const n = byWait.get(w) ?? [0, 0, 0];
      n[rollRarity(f, x, null, 'rod_starter') - 1]++;
      byWait.set(w, n);
    }
    for (const n of byWait.values()) {
      const total = n[0] + n[1] + n[2];
      expect(Math.abs(n[2] / total - 0.1)).toBeLessThan(0.02);
      expect(Math.abs(n[0] / total - 0.6)).toBeLessThan(0.03);
    }
  });

  it('line in before the bite still gives all 5 back and keeps the bait; the server still replays the reel on the saved seed', () => {
    const baited = atPier();
    baited.bag.bait_worm = 2;
    const { s, c } = castWith(baited, 987_654_321, T0, 'bait_worm');
    expect(s.energy!.value).toBe(195);
    const before = run(s, [{ type: 'cancel_line' }], c.bite_at - 1);
    expect(before.fishing!.last).toMatchObject({ result: 'cancelled', refund: 5 });
    expect(before).toMatchObject({ energy: { value: 200 }, bag: { bait_worm: 2 } });
    // After the bite the client reads the seed and the tier and reels on them; the server replays the same seed.
    const shown = castView(s.fishing, c.bite_at)!.cast!;
    const tier = reelTier(f, shown.rarity, rodOf('rod_starter'));
    const inputs = goodInputs(shown.seed, tier);
    const out = run(s, [{ type: 'reel_line', hook_ms: 200, inputs }], doneAt(c, 200, inputs));
    const fish = pickFish(f, 987_654_321, c.rarity, c.rod, c.bait);
    expect(out.fishing!.last).toMatchObject({ result: 'landed', fish });
    expect(out.bag).toMatchObject({ [fish]: 1 });
    expect(out.bag.bait_worm).toBe(1);
    expect(apply(out, [{ type: 'reel_line', hook_ms: 200, inputs }], doneAt(c, 200, inputs) + 1)).toMatchObject({ ok: false, code: 'NO_CAST' });
  });
});

/** 不挂饵时的咬钩随机部分（cast_line 同一个算法）。 */
function castWait(seed: number): number {
  return hash(`${seed}:b`) % f.bite_spread_ms;
}
describe('tackle at Jasmine’s counter (C-232)', () => {
  const rich = (level = 1): ParcelFarmState => ({ ...atPier(), coins: 5000, level });

  it('one Reed Rod and one Carbon Rod at most; the Carbon Rod needs farm level 4', () => {
    const s = run(rich(), [{ type: 'buy', item: 'rod_reed', count: 1 }]);
    expect(s).toMatchObject({ coins: 4920, bag: { rod_reed: 1 } });
    expect(apply(s, [{ type: 'buy', item: 'rod_reed', count: 1 }])).toMatchObject({ ok: false, code: 'ALREADY_OWNED', detail: { item: 'rod_reed', max: 1 } });
    expect(apply(rich(3), [{ type: 'buy', item: 'rod_carbon', count: 1 }])).toMatchObject({ ok: false, code: 'CONDITION_NOT_MET', detail: { level: 3, min_level: 4 } });
    expect(run(rich(4), [{ type: 'buy', item: 'rod_carbon', count: 1 }])).toMatchObject({ coins: 4400, bag: { rod_carbon: 1 } });
    expect(apply(rich(4), [{ type: 'buy', item: 'rod_carbon', count: 2 }])).toMatchObject({ ok: false, code: 'ALREADY_OWNED' });
    // Conditions before coins: a poor Lv3 farm hears about the level.
    expect(apply({ ...atPier(), level: 3 }, [{ type: 'buy', item: 'rod_carbon', count: 1 }])).toMatchObject({ code: 'CONDITION_NOT_MET' });
    expect(apply(atPier(), [{ type: 'buy', item: 'rod_reed', count: 1 }])).toMatchObject({ code: 'NOT_ENOUGH_COINS', detail: { need: 80 } });
    expect(apply(rich(), [{ type: 'buy', item: 'rod_starter', count: 1 }])).toMatchObject({ code: 'NOT_FOR_SALE' });
  });

  it('30 Worms and 10 Spinners a player day; the count starts again after 04:00', () => {
    let s = run(rich(4), [{ type: 'buy', item: 'bait_worm', count: 25 }, { type: 'buy', item: 'bait_worm', count: 5 }, { type: 'buy', item: 'bait_lure', count: 10 }]);
    expect(s.bag).toMatchObject({ bait_worm: 30, bait_lure: 10 });
    expect(s.coins).toBe(5000 - 60 - 60);
    expect(apply(s, [{ type: 'buy', item: 'bait_worm', count: 1 }])).toMatchObject({ ok: false, code: 'DAILY_LIMIT', detail: { item: 'bait_worm', limit: 30, bought: 30 } });
    expect(apply(s, [{ type: 'buy', item: 'bait_lure', count: 1 }])).toMatchObject({ ok: false, code: 'DAILY_LIMIT' });
    // Using them does not give more today.
    s.bag.bait_worm = 0;
    expect(apply(s, [{ type: 'buy', item: 'bait_worm', count: 1 }])).toMatchObject({ ok: false, code: 'DAILY_LIMIT' });
    s = run(s, [{ type: 'buy', item: 'bait_worm', count: 30 }], T0 + 24 * 3_600_000);
    expect(s.fishing!.bought.counts).toEqual({ bait_worm: 30 });
    expect(apply(rich(3), [{ type: 'buy', item: 'bait_lure', count: 1 }])).toMatchObject({ code: 'CONDITION_NOT_MET', detail: { min_level: 4 } });
    // A refused batch keeps no count: 31 at once is refused and 30 still go through.
    expect(apply(rich(), [{ type: 'buy', item: 'bait_worm', count: 31 }])).toMatchObject({ ok: false, code: 'DAILY_LIMIT', detail: { bought: 0 } });
  });
});

/**
 * C-310 高级鱼（0.4.8）：数值表 docs/plans/C-306.md 第 5 节，所有者 SEN-Q-468 选 approve_with_grass_cap（鱼按默认值，不加回时段）。
 * 名单、档、售价、条件、档内权重照 5.1 表；档权重、鱼饵加减、传说档收线手感照 5.2 表；每竿钓到什么照 5.3 表。
 */
describe('C-310 the 0.4.8 fish: the owner-approved table (SEN-C-306 §5, SEN-Q-468)', () => {
  // 5.1：鱼 → [档, 售价, 鱼竿条件, 鱼饵条件, 档内权重]；前 7 种是 0.4.7 已上线的。
  const TABLE: Record<string, [number, number, string | null, string | null, number]> = {
    fish_crucian: [1, 3, null, null, 1], fish_carp: [1, 4, null, null, 1], fish_mullet: [1, 4, null, null, 1],
    fish_perch: [2, 7, null, null, 1], fish_bass: [2, 7, null, null, 1], fish_mackerel: [2, 8, null, null, 1],
    fish_trout: [2, 8, null, null, 1], fish_arctic_char: [2, 9, null, null, 1],
    fish_koi: [3, 13, 'rod_reed', null, 1], fish_catfish: [3, 14, null, 'bait_worm', 1], fish_seabass: [3, 14, null, null, 2],
    fish_sturgeon: [4, 28, 'rod_carbon', null, 1], fish_eel: [4, 30, 'rod_carbon', 'bait_worm', 1], fish_salmon: [4, 32, 'rod_carbon', 'bait_lure', 1],
  };
  // 5.3：鱼竿 · 鱼饵 → [普通, 优良, 稀有, 传说 %]、每竿期望售价。
  const ODDS: [string, string | null, number[], number][] = [
    ['rod_starter', null, [60, 30, 10, 0], 5.94], ['rod_starter', 'bait_worm', [50, 40, 10, 0], 6.35],
    ['rod_starter', 'bait_lure', [45, 25, 30, 0], 7.80], ['rod_reed', null, [60, 30, 10, 0], 5.91],
    ['rod_reed', 'bait_lure', [45, 25, 30, 0], 7.70], ['rod_reed', 'bait_worm', [50, 40, 10, 0], 6.33],
    ['rod_carbon', null, [57.7, 28.8, 9.6, 3.8], 6.76], ['rod_carbon', 'bait_worm', [48.1, 38.5, 9.6, 3.8], 7.20],
    ['rod_carbon', 'bait_lure', [41.3, 22.9, 27.5, 8.3], 9.54],
  ];
  /** 这一竿每条鱼的概率，按规则算准（不抽样）。 */
  const exact = (rod: string, bait: string | null) => {
    const shift = bait ? f.baits[bait].shift : f.weights.map(() => 0);
    const pools = f.weights.map((_, i) => Object.keys(f.fish).filter(id => f.fish[id] === i + 1 && catchable(f, id, rod, bait)));
    const tiers = f.weights.map((w, i) => (pools[i].length ? Math.max(0, w + shift[i]) : 0));
    const total = tiers.reduce((a, b) => a + b, 0);
    const p: Record<string, number> = {};
    pools.forEach((pool, i) => {
      const sum = pool.reduce((a, id) => a + (f.fish_weights?.[id] ?? 1), 0);
      for (const id of pool) p[id] = tiers[i] / total * (f.fish_weights?.[id] ?? 1) / sum;
    });
    return { tiers: tiers.map(t => t / total), p };
  };

  it('has the fourteen fish with the table’s tier, price, condition and weight', () => {
    expect(Object.keys(f.fish).sort()).toEqual(Object.keys(TABLE).sort());
    for (const [id, [tier, price, rod, bait, weight]] of Object.entries(TABLE)) {
      expect([id, f.fish[id], rules.economy.sell_prices[id], f.fish_needs?.[id]?.rod ?? null, f.fish_needs?.[id]?.bait ?? null,
        f.fish_weights?.[id] ?? 1]).toEqual([id, tier, price, rod, bait, weight]);
    }
    expect(f.weights).toEqual([60, 30, 10, 4]);
    expect(f.baits.bait_worm).toEqual({ shift: [-10, 10, 0, 0], wait: 0.5 });
    expect(f.baits.bait_lure).toEqual({ shift: [-15, -5, 20, 5], wait: 1 });
    expect(f.reel.tiers['4']).toEqual({ bar_size: 0.22, fish_speed: 0.47, turn_steps: 20, gain: 0.12, loss: 0.13 });
    // 鱼竿、鱼饵的价格和限量不改（5.2）；虹鳟、北极红点鲑进“任意优良鱼”（5.3）。
    expect(rules.economy.buy_prices).toMatchObject({ rod_reed: 80, rod_carbon: 600, bait_worm: 2, bait_lure: 6 });
    expect(f.goods).toEqual({ rod_reed: { max_owned: 1 }, rod_carbon: { max_owned: 1, min_level: 4 }, bait_worm: { daily: 30 },
      bait_lure: { daily: 10, min_level: 4 } });
    expect(rules.kitchen!.groups.fine_fish).toEqual(['fish_perch', 'fish_bass', 'fish_mackerel', 'fish_trout', 'fish_arctic_char']);
    expect(rules.kitchen!.groups.common_fish).toEqual(['fish_crucian', 'fish_carp', 'fish_mullet']);
  });

  it('gives each rod and bait the table’s tier shares and price per cast (§5.3)', () => {
    for (const [rod, bait, tiers, price] of ODDS) {
      const { tiers: got, p } = exact(rod, bait);
      got.forEach((x, i) => expect(Math.abs(x * 100 - tiers[i]), `${rod} ${bait} tier ${i + 1}`).toBeLessThan(0.05));
      const value = Object.entries(p).reduce((a, [id, x]) => a + x * rules.economy.sell_prices[id], 0);
      expect(Math.round(value * 100) / 100, `${rod} ${bait}`).toBe(price);
    }
    // 表里点名的鱼：海鲈在稀有档权重 2。
    expect(exact('rod_starter', 'bait_worm').p).toMatchObject({ fish_seabass: 1 / 15, fish_catfish: 1 / 30 });
    expect(exact('rod_reed', 'bait_worm').p).toMatchObject({ fish_seabass: 0.05, fish_koi: 0.025, fish_catfish: 0.025 });
    expect(exact('rod_carbon', 'bait_worm').p.fish_eel).toBeCloseTo(4 / 104 / 2, 10);
    expect(exact('rod_carbon', 'bait_lure').p.fish_salmon).toBeCloseTo(9 / 109 / 2, 10);
  });

  it('rolls and picks by seed as the table says, and never a fish the cast cannot catch', () => {
    for (const [rod, bait] of ODDS) {
      const { p } = exact(rod, bait);
      const n: Record<string, number> = {};
      const N = 40_000;
      let x = 11;
      for (let i = 0; i < N; i++) {
        x = (Math.imul(x, 1664525) + 1013904223) >>> 0;
        const fish = pickFish(f, x, rollRarity(f, x, bait, rod), rod, bait);
        n[fish] = (n[fish] ?? 0) + 1;
      }
      expect(Object.keys(n).sort(), `${rod} ${bait}`).toEqual(Object.keys(p).sort());
      for (const id of Object.keys(p)) expect(Math.abs(n[id] / N - p[id]), `${rod} ${bait} ${id}`).toBeLessThan(0.01);
    }
  });

  it('a fish whose rod or bait is missing never bites: the conditions one by one', () => {
    const can = (id: string) => [null, 'bait_worm', 'bait_lure'].flatMap(bait => ['rod_starter', 'rod_reed', 'rod_carbon']
      .filter(rod => catchable(f, id, rod, bait)).map(rod => `${rod}${bait ? `+${bait}` : ''}`)).sort();
    expect(can('fish_koi')).toEqual(['rod_carbon', 'rod_carbon+bait_lure', 'rod_carbon+bait_worm', 'rod_reed', 'rod_reed+bait_lure', 'rod_reed+bait_worm']);
    expect(can('fish_catfish')).toEqual(['rod_carbon+bait_worm', 'rod_reed+bait_worm', 'rod_starter+bait_worm']);
    expect(can('fish_sturgeon')).toEqual(['rod_carbon', 'rod_carbon+bait_lure', 'rod_carbon+bait_worm']);
    expect(can('fish_eel')).toEqual(['rod_carbon+bait_worm']);
    expect(can('fish_salmon')).toEqual(['rod_carbon+bait_lure']);
    for (const id of ['fish_trout', 'fish_arctic_char', 'fish_seabass']) expect(can(id)).toHaveLength(9);
    // 没有碳素竿就没有传说档：新手竿、芦苇竿挂什么饵都抽不到第 4 档。
    for (let i = 0; i < 5000; i++) for (const rod of ['rod_starter', 'rod_reed']) for (const bait of [null, 'bait_worm', 'bait_lure'])
      expect(rollRarity(f, castSeed(PARCEL, T0 + i, i), bait, rod)).toBeLessThan(4);
  });

  it('through the farm commands: the best rod in the bag and the bait on the hook decide, the reel lands only catchable fish', () => {
    const farm = (bag: Record<string, number>, level = 4): ParcelFarmState => ({ ...atPier(), level, bag: { ...atPier().bag, ...bag } });
    const landed: Record<string, Set<string>> = {};
    let seed = 99;
    for (const [label, bag, bait] of [
      ['starter', {}, null], ['starter+worm', { bait_worm: 1 }, 'bait_worm'], ['starter+lure', { bait_lure: 1 }, 'bait_lure'],
      ['reed+lure', { rod_reed: 1, bait_lure: 1 }, 'bait_lure'], ['carbon+worm', { rod_reed: 1, rod_carbon: 1, bait_worm: 1 }, 'bait_worm'],
      ['carbon+lure', { rod_carbon: 1, bait_lure: 1 }, 'bait_lure'],
    ] as [string, Record<string, number>, string | null][]) {
      landed[label] = new Set();
      for (let i = 0; i < 400; i++) {
        seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
        const out = applyFarmCommands(rules, farm(bag), [{ type: 'cast_line', bait, spot: SPOT }], T0, { parcel_id: PARCEL, cast_seed: () => seed });
        if (!out.ok) throw new Error(out.code);
        const c = out.state.fishing!.cast!;
        const inputs = goodInputs(c.seed, reelTier(f, c.rarity, rodOf(c.rod)));
        const done = run(out.state, [{ type: 'reel_line', hook_ms: 0, inputs }], doneAt(c, 0, inputs));
        const fish = done.fishing!.last!.fish;
        if (fish) {
          expect(catchable(f, fish, c.rod, bait), `${label} ${fish}`).toBe(true);
          expect(f.fish[fish]).toBe(c.rarity);
          landed[label].add(fish);
        }
      }
    }
    const gated = ['fish_koi', 'fish_catfish', 'fish_sturgeon', 'fish_eel', 'fish_salmon'];
    const got = (label: string) => gated.filter(id => landed[label].has(id));
    expect(got('starter')).toEqual([]);
    expect(got('starter+worm')).toEqual(['fish_catfish']);
    expect(got('starter+lure')).toEqual([]);
    expect(got('reed+lure')).toEqual(['fish_koi']);
    expect(got('carbon+worm')).toEqual(['fish_koi', 'fish_catfish', 'fish_sturgeon', 'fish_eel']);
    expect(got('carbon+lure')).toEqual(['fish_koi', 'fish_sturgeon', 'fish_salmon']);
  });

  it('refuses rules whose conditions name no rod or bait, or leave a cast nothing to catch', () => {
    const bad = (change: (x: { fishing: Record<string, any> }) => void) => {
      const r = structuredClone(rules) as unknown as { fishing: Record<string, any> };
      change(r);
      return () => parseParcelRules(r);
    };
    expect(bad(() => {})).not.toThrow();
    expect(bad(r => { r.fishing.fish_needs.fish_koi = { rod: 'rod_gold' }; })).toThrow(/fish_needs\.fish_koi/);
    expect(bad(r => { r.fishing.fish_needs.fish_koi = { bait: 'bait_cheese' }; })).toThrow(/fish_needs\.fish_koi/);
    expect(bad(r => { r.fishing.fish_needs.fish_koi = { rod: 'rod_reed', time: 'night' }; })).toThrow(/fish_needs\.fish_koi/);
    expect(bad(r => { r.fishing.fish_needs.fish_whale = { rod: 'rod_reed' }; })).toThrow(/fish_needs\.fish_whale/);
    expect(bad(r => { r.fishing.fish_weights.fish_seabass = 0; })).toThrow(/fish_weights\.fish_seabass/);
    // 每档都要条件、新手竿不挂饵什么都钓不到：拒。
    expect(bad(r => { for (const id of Object.keys(r.fishing.fish)) r.fishing.fish_needs[id] = { rod: 'rod_reed' }; })).toThrow(/rod_starter/);
  });
});

/**
 * 客户端和服务端同一套钓鱼规则：tests/dynamic_farm/fixtures/fishing_cases.json 的每个用例在这里按服务端跑，
 * 在 tests/dynamic_farm/test_parcel_fishing.gd 里按客户端 parcel_fishing.gd 跑，两边结果都要等于文件里记的结果。
 */
describe('C-232 the client runs the same fishing cases (shared fixture)', () => {
  const shared = JSON.parse(readFileSync(path.join(DEFAULT_CONTENT_DIR, '..', '..', '..', 'tests', 'dynamic_farm', 'fixtures', 'fishing_cases.json'), 'utf8'));
  it('has the cases', () => {
    expect(shared.cases.length).toBeGreaterThanOrEqual(40);
    expect(shared.reels.length).toBeGreaterThanOrEqual(150);
  });
  for (const c of shared.cases) {
    it(c.name, () => {
      const frozen = structuredClone(c.farm);
      const r = applyFarmCommands(shipped, c.farm, c.commands, c.now, { parcel_id: shared.parcel_id });
      expect(r.ok ? { ok: true, bag: r.state.bag, energy: r.state.energy, coins: r.state.coins, fishing: r.state.fishing ?? null }
        : { ok: false, index: r.index, code: r.code, detail: r.detail ?? {} }).toEqual(c.expect);
      expect(c.farm).toEqual(frozen);
    });
  }
  it('replays every reel to the recorded outcome, step for step', () => {
    for (const r of shared.reels) {
      const tier = reelTier(f, r.rarity, f.rods.find(x => x.id === r.rod)!);
      expect(replayReel(f, r.seed, tier, r.inputs)!.outcome).toBe(r.outcome);
      const s = initialReel(f, r.seed);
      const marks: number[][] = [];
      for (const bit of r.inputs) {
        stepReel(f, s, bit === '1', tier);
        if (s.step % 40 === 0 || s.outcome !== 'playing') marks.push([s.step, s.bar, s.fish, s.progress]);
      }
      expect(marks).toEqual(r.marks);
    }
    const g = shipped.fishing!;
    for (const x of shared.rolls) for (const rod of g.rods) for (const bait of [null, 'bait_worm', 'bait_lure'])
      expect(rollRarity(g, x.seed, bait, rod.id)).toBe(x[rod.id][bait ?? 'none']);
    // SEN-C-775: the rolls and Fine picks with the Fishing-level gate.
    for (const x of shared.gated_rolls) {
      for (const top of [1, 3, 5, 9, 13]) for (const rod of g.rods) for (const bait of [null, 'bait_worm', 'bait_lure'])
        expect(rollRarity(g, x.seed, bait, rod.id, { levels: shipped.skills!.fishing.fish, top })).toBe(x[`fishing_${top}`][rod.id][bait ?? 'none']);
      for (const top of [3, 5, 9]) expect(pickFish(g, x.seed, 2, 'rod_carbon', null, { levels: shipped.skills!.fishing.fish, top })).toBe(x.picks[`fishing_${top}`]);
    }
  });
});

/**
 * C-297 就近钓鱼（所有者 SEN-C-291 第 3 条）：码头和岛的任何边缘离水够近都能钓；投竿带站的位置，服务端按 fishing.pier 核实。
 * 两人不约定间隔（SEN-Q-465），服务端不管别人站哪。站哪里不改鱼和体力。
 */
describe('C-297 fishing from the nearest edge', () => {
  const pier = f.pier!;
  it('ships the pier: within 1 m of the water fishes, a spot required (no gap between players, SEN-Q-465)', () => {
    expect(pier).toMatchObject({ reach_m: 1, tap_weight: 0.5, require_spot: true });
    expect(pier).not.toHaveProperty('spacing_m');
    expect(pier.walk_polygon.length).toBeGreaterThanOrEqual(3);
    expect(pier.water_polygon.length).toBeGreaterThanOrEqual(3);
  });

  it('every point of the deck along the whole edge fishes; the deck’s middle, the land and the rail do not', () => {
    // Sample the deck every 0.25 m: the spots that fish lie all round its edge (both arms, the belvedere, the foot).
    let fishes = 0, deck = 0;
    const xs = pier.walk_polygon.map(p => p[0]), zs = pier.walk_polygon.map(p => p[1]);
    const fishing: [number, number][] = [];
    for (let x = Math.min(...xs); x <= Math.max(...xs); x += 0.25) for (let z = Math.min(...zs); z <= Math.max(...zs); z += 0.25) {
      if (!insidePolygon(x, z, pier.walk_polygon)) continue;
      deck += 1;
      if (!fishableSpot(pier, x, z)) continue;
      fishes += 1;
      fishing.push([x, z]);
      expect(edgeDistance(x, z, pier.water_polygon)).toBeLessThanOrEqual(1);
    }
    expect(fishes).toBeGreaterThan(300);
    expect(fishes).toBeLessThan(deck);
    // Every corner of the deck's outline that lies by the water (both arms, the belvedere, the foot) has a spot within 0.5 m.
    const shore = pier.walk_polygon.filter(p => edgeDistance(p[0], p[1], pier.water_polygon) <= 0.5);
    expect(shore.length).toBeGreaterThan(50);
    for (const p of shore) expect(fishing.some(q => Math.hypot(q[0] - p[0], q[1] - p[1]) <= 0.5)).toBe(true);
    for (const far of [[14, 0], [0, 10], [9, 3.5]] as [number, number][]) expect(fishableSpot(pier, ...far)).toBe(false);
    expect(fishableSpot(pier, 14, 3.5)).toBe(false);   // over the rail, between the deck and the water
  });

  it('a cast stands where it says; too far, or no spot, is refused and nothing changes', () => {
    const s = atPier();
    const at = (spot: [number, number] | null) => applyFarmCommands(rules, structuredClone(s), [spot ? { type: 'cast_line', bait: null, spot }
      : { type: 'cast_line', bait: null }], T0, { parcel_id: PARCEL });
    const ok = at([5, 2.4]);
    expect(ok.ok && ok.state.fishing!.cast!.spot).toEqual([5, 2.4]);
    expect(at([14, 0])).toMatchObject({ ok: false, code: 'SPOT_FAR', detail: { reach_m: 1 } });
    expect(at(null)).toMatchObject({ ok: false, code: 'NO_SPOT' });
    // Without require_spot an older client still casts, where it stands unknown (no spot in the save).
    const lax = structuredClone(rules);
    lax.fishing!.pier!.require_spot = false;
    const old = applyFarmCommands(lax, structuredClone(s), [{ type: 'cast_line', bait: null }], T0, { parcel_id: PARCEL });
    expect(old.ok && old.state.fishing!.cast).not.toHaveProperty('spot');
    // Rules without a pier do not look at the spot at all.
    const none = structuredClone(rules);
    delete none.fishing!.pier;
    const free = applyFarmCommands(none, structuredClone(s), [{ type: 'cast_line', bait: null, spot: [14, 0] }], T0, { parcel_id: PARCEL });
    expect(free.ok && free.state.fishing!.cast).not.toHaveProperty('spot');
  });

  it('the spot changes neither the fish nor the Energy', () => {
    const one = applyFarmCommands(rules, atPier(), [{ type: 'cast_line', bait: null, spot: [5, 2.4] }], T0, { parcel_id: PARCEL, cast_seed: () => 77 });
    const two = applyFarmCommands(rules, atPier(), [{ type: 'cast_line', bait: null, spot: [13.4, 2.6] }], T0, { parcel_id: PARCEL, cast_seed: () => 77 });
    if (!one.ok || !two.ok) throw new Error('cast');
    const { spot: _a, ...c1 } = one.state.fishing!.cast!;
    const { spot: _b, ...c2 } = two.state.fishing!.cast!;
    expect(c1).toEqual(c2);
    expect(one.state.energy).toEqual(two.state.energy);
  });

  it('refuses malformed pier rules at load time', () => {
    const bad = (patch: Record<string, unknown>) => () => parseParcelRules(structuredClone({ ...rules, fishing: { ...f, pier: { ...pier, ...patch } } }));
    expect(bad({ reach_m: 0 })).toThrow();
    expect(bad({ tap_weight: -1 })).toThrow();
    expect(bad({ require_spot: 1 })).toThrow();
    expect(bad({ walk_polygon: [[0, 0], [1, 1]] })).toThrow();
    expect(bad({ water_polygon: [[0, 0], [1, 1], [2, 'x']] })).toThrow();
    expect(bad({})).not.toThrow();
  });

});

/**
 * SEN-C-796（R40 / R50，C-748 最终版第 12 节的表）：码头沿边 10 个独立钓点，按钓鱼等级开（1、3……19），5 级起要碳素竿；
 * 在钓点钓到的是它和比它低的钓点的鱼，经验按钓点（8～17），每竿另给 售价 × (倍率 − 1) 金币，零头攒着。用规则表原样。
 */
describe('SEN-C-796 fishing spots by Fishing level and their coins per cast', () => {
  const g = shipped.fishing as FishingRules;
  const spots = g.spots!;
  const xpAt = (level: number): number => level <= 1 ? 0 : shipped.skills!.list.fishing.xp[level - 2];
  /** 30 天前进的地块、过了新手必上钩、钓鱼 level 级、背包 bag 的 2 级农场（钓鱼开了）。 */
  const angler = (level: number, bag: Record<string, number>, sure = false): ParcelFarmState => {
    const s = welcome(shipped, emptyFarm(), T0 - 30 * DAY)!;
    return { ...s, level: 2, bag: { ...bag }, energy: { value: 200, at: T0, rested_on: null }, skills: { xp: { fishing: xpAt(level) }, firsts: [] },
      fishing: { cast: null, casts: 0, caught: {}, landed_at: null, gifted_at: T0 - DAY, bought: { day: null, counts: {} }, last: null, bites: sure ? 0 : 2 } };
  };
  const mid = (id: string): [number, number] => {
    // 钓点里离它多边形中心最近的、能钓的那一点（0.1 m 一格找）。
    const z = spots.find(sp => sp.id === id)!.zone;
    const cx = z.reduce((a, p) => a + p[0], 0) / z.length, cz = z.reduce((a, p) => a + p[1], 0) / z.length;
    let best: [number, number] | null = null, d = Infinity;
    for (let x = cx - 4; x <= cx + 4; x += 0.1) for (let y = cz - 4; y <= cz + 4; y += 0.1)
      if (insidePolygon(x, y, z) && fishableSpot(g.pier!, x, y) && Math.hypot(x - cx, y - cz) < d) { best = [x, y]; d = Math.hypot(x - cx, y - cz); }
    return best!;
  };
  const castAt = (s: ParcelFarmState, id: string, bait: string | null = null, seed = 77) =>
    applyFarmCommands(shipped, structuredClone(s), [{ type: 'cast_line', bait, spot: mid(id) }], T0, { parcel_id: PARCEL, cast_seed: () => seed });

  it('ships the final table: ten spots at Fishing 1, 3 … 19, 8 … 17 experience, ×1 … ×1.45 coins, the Carbon Rod from Lv5', () => {
    expect(spots.map(sp => [sp.id, sp.fishing, sp.coins, sp.rod ?? null])).toEqual([
      ['dock', 1, 1, null], ['spinner_point', 3, 1.05, null], ['mackerel_run', 5, 1.1, 'rod_carbon'], ['deep_water', 7, 1.15, 'rod_carbon'],
      ['night_rail', 9, 1.2, 'rod_carbon'], ['reed_corner', 11, 1.25, 'rod_carbon'], ['worm_bank', 13, 1.3, 'rod_carbon'],
      ['deep_channel', 15, 1.35, 'rod_carbon'], ['eel_rocks', 17, 1.4, 'rod_carbon'], ['salmon_point', 19, 1.45, 'rod_carbon']]);
    expect(spots.map(sp => shipped.skills!.fishing.xp_by_level![String(sp.fishing)])).toEqual([8, 9, 10, 11, 12, 13, 14, 15, 16, 17]);
    // 各钓点的新鱼照最终版的表（码头：鲫鱼、鲤鱼、鲻鱼；亮片：鲈鱼、黑鲈……三文鱼 19 级）。
    const newFish = (lv: number) => Object.entries(shipped.skills!.fishing.fish).filter(([, n]) => n === lv).map(([id]) => id);
    expect(spots.map(sp => newFish(sp.fishing))).toEqual([['fish_crucian', 'fish_carp', 'fish_mullet'], ['fish_perch', 'fish_bass'],
      ['fish_mackerel', 'fish_trout'], ['fish_arctic_char'], ['fish_seabass'], ['fish_koi'], ['fish_catfish'], ['fish_sturgeon'], ['fish_eel'], ['fish_salmon']]);
  });

  it('every point of the deck that fishes lies in one of the spots, and every spot has room along the edge', () => {
    const tally: Record<string, number> = {};
    let outside = 0;
    for (let x = -3; x <= 18; x += 0.25) for (let z = -4; z <= 11; z += 0.25) {
      if (!fishableSpot(g.pier!, x, z)) continue;
      const hit = spots.find(sp => insidePolygon(x, z, sp.zone));
      if (hit) tally[hit.id] = (tally[hit.id] ?? 0) + 1;
      else outside += 1;
    }
    expect(outside).toBe(0);
    for (const sp of spots) expect(tally[sp.id] ?? 0).toBeGreaterThan(20);
  });

  it('a spot opens at its Fishing level, from Lv5 with the Carbon Rod (a better rod would do); locked takes no Energy', () => {
    for (const sp of spots) {
      const bag: Record<string, number> = sp.rod ? { rod_starter: 1, rod_carbon: 1 } : { rod_starter: 1 };
      if (sp.fishing > 1) expect(castAt(angler(sp.fishing - 1, bag), sp.id)).toMatchObject({ ok: false, code: 'SPOT_LOCKED', detail: { spot: sp.id, fishing: sp.fishing, need: sp.fishing } });
      const open = castAt(angler(sp.fishing, bag), sp.id);
      expect(open.ok && open.state.fishing!.cast!.site).toBe(sp.id);
      if (sp.rod) expect(castAt(angler(sp.fishing, { rod_starter: 1, rod_reed: 1 }), sp.id))
        .toMatchObject({ ok: false, code: 'SPOT_LOCKED', detail: { spot: sp.id, rod: 'rod_carbon' } });
    }
    const s = angler(6, { rod_starter: 1, rod_carbon: 1 });
    const refused = castAt(s, 'deep_water');
    expect(refused.ok).toBe(false);
    expect(s.energy!.value).toBe(200);
  });

  it('a spot bites its own fish and the lower spots’ ones, never a higher spot’s; the four tiers still roll', () => {
    const levels = shipped.skills!.fishing.fish;
    for (const sp of spots) {
      const seen = new Set<string>();
      for (let seed = 0; seed < 400; seed++) {
        for (const bait of [null, 'bait_worm', 'bait_lure']) {
          const gate = { levels, top: sp.fishing };
          const rarity = rollRarity(g, seed, bait, 'rod_carbon', gate);
          const fish = pickFish(g, seed, rarity, 'rod_carbon', bait, gate);
          expect(levels[fish]).toBeLessThanOrEqual(sp.fishing);
          seen.add(fish);
        }
      }
      for (const [fish, lv] of Object.entries(levels)) if (lv === sp.fishing) expect(seen.has(fish)).toBe(true);
    }
    // 码头只有 1 档鱼；三文鱼钓点挂亮片四档都有。
    const tiers = (top: number, bait: string | null) => new Set(Array.from({ length: 400 }, (_, seed) => rollRarity(g, seed, bait, 'rod_carbon', { levels, top })));
    expect([...tiers(1, null)]).toEqual([1]);
    expect([...tiers(19, 'bait_lure')].sort()).toEqual([1, 2, 3, 4]);
  });

  it('a catch gives the spot’s experience and its coins per cast; the fraction is carried to the next catch', () => {
    // 钓鱼 19 级在三文鱼钓点（新手必上钩那口）：差 0，经验 17；碳素竿、亮片。
    const s = angler(19, { rod_starter: 1, rod_carbon: 1, bait_lure: 3 }, true);
    let state = s, coins = 0, carry = 0;
    for (let i = 0; i < 2; i++) {
      const cast = castAt(state, 'salmon_point', 'bait_lure', 1000 + i);
      if (!cast.ok) throw new Error(cast.code);
      const c = cast.state.fishing!.cast!;
      const landed = applyFarmCommands(shipped, cast.state, [{ type: 'reel_line', hook_ms: 0, inputs: '0' }], c.bite_at + 50, { parcel_id: PARCEL });
      if (!landed.ok) throw new Error(landed.code);
      const fish = landed.state.fishing!.last!.fish!;
      const owed = shipped.economy.sell_prices[fish] * 0.45 + carry;
      expect(landed.state.coins - state.coins).toBe(Math.floor(owed + 1e-9));
      expect(landed.state.fishing!.last!.coins ?? 0).toBe(Math.floor(owed + 1e-9));
      carry = Math.round((owed - Math.floor(owed + 1e-9)) * 1000) / 1000;
      expect(landed.state.fishing!.carry ?? 0).toBeCloseTo(carry, 9);
      expect((landed.state.skills!.xp.fishing ?? 0) - (state.skills!.xp.fishing ?? 0)).toBeCloseTo(17, 6);
      coins += landed.state.coins - state.coins;
      state = landed.state;
    }
    expect(coins).toBeGreaterThan(0);
    // 码头 ×1：不另给金币、不留零头；钓鱼 1 级经验 8。
    const d = angler(1, { rod_starter: 1 }, true);
    const dc = castAt(d, 'dock');
    if (!dc.ok) throw new Error(dc.code);
    const dl = applyFarmCommands(shipped, dc.state, [{ type: 'reel_line', hook_ms: 0, inputs: '0' }], dc.state.fishing!.cast!.bite_at + 50, { parcel_id: PARCEL });
    expect(dl.ok && dl.state.coins).toBe(d.coins);
    expect(dl.ok && dl.state.fishing!.last).not.toHaveProperty('coins');
    expect(dl.ok && dl.state.fishing).not.toHaveProperty('carry');
    expect(dl.ok && dl.state.skills!.xp.fishing).toBe(8);
  });

  it('SEN-C-846 the pearl rod (R20 “每竿金币 +30%”, SEN-Q-1401 A): in the bag, each spot’s coins per cast × 1.3; not a rod to cast with', () => {
    expect(g.coin_bonus).toEqual([{ item: 'rod_pearl', percent: 30 }]);
    expect(g.rods.map(r => r.id)).not.toContain('rod_pearl');
    expect(spots.map(sp => castCoins(g, { rod_pearl: 1 }, sp.coins))).toEqual(spots.map(sp => sp.coins * 130 / 100));
    expect([castCoins(g, { rod_pearl: 1 }, 1), castCoins(g, { rod_pearl: 1 }, 1.2), castCoins(g, { rod_pearl: 1 }, 1.45)].map(x => Math.round(x * 1000)))
      .toEqual([1300, 1560, 1885]);
    // Without it the spot's own multiplier, to the bit; two such items would add their percents.
    for (const sp of spots) expect(castCoins(g, { rod_carbon: 1 }, sp.coins)).toBe(sp.coins);
    expect(castCoins({ ...g, coin_bonus: [{ item: 'rod_pearl', percent: 30 }, { item: 'x', percent: 20 }] }, { rod_pearl: 1, x: 1 }, 1)).toBe(1.5);
    // A catch at each spot (a sure bite, no fraction carried): the price × (coins × 1.3 − 1) whole, the rest carried.
    for (const sp of spots) {
      const bag: Record<string, number> = { rod_starter: 1, rod_carbon: 1, rod_pearl: 1 };
      const cast = castAt(angler(sp.fishing, bag, true), sp.id);
      if (!cast.ok) throw new Error(cast.code);
      expect(cast.state.fishing!.cast!.rod).toBe('rod_carbon');
      const landed = applyFarmCommands(shipped, cast.state, [{ type: 'reel_line', hook_ms: 0, inputs: '0' }], cast.state.fishing!.cast!.bite_at + 50,
        { parcel_id: PARCEL });
      if (!landed.ok) throw new Error(landed.code);
      const fish = landed.state.fishing!.last!.fish!;
      const milli = Math.round(shipped.economy.sell_prices[fish] * (sp.coins * 1.3 - 1) * 1000);
      expect(landed.state.coins - cast.state.coins).toBe(Math.floor(milli / 1000));
      expect(landed.state.fishing!.carry ?? 0).toBe((milli % 1000) / 1000);
    }
    // A fish that gets away or a line given up pays nothing, pearl rod or not.
    const c = castAt(angler(19, { rod_starter: 1, rod_carbon: 1, rod_pearl: 1 }), 'salmon_point');
    if (!c.ok) throw new Error(c.code);
    const given = applyFarmCommands(shipped, c.state, [{ type: 'cancel_line' }], c.state.fishing!.cast!.bite_at + 50, { parcel_id: PARCEL });
    expect(given.ok && [given.state.coins, given.state.fishing!.last, given.state.fishing!.carry]).toEqual([c.state.coins,
      { result: 'escaped', at: c.state.fishing!.cast!.bite_at + 50, fish: null, refund: 0 }, undefined]);
  });

  it('SEN-C-846 refuses a malformed coin_bonus at load time', () => {
    const bad = (coin_bonus: unknown) => () => {
      const r = structuredClone(shipped) as unknown as { fishing: { coin_bonus: unknown } };
      r.fishing.coin_bonus = coin_bonus;
      return parseParcelRules(r);
    };
    expect(bad([{ item: 'rod_pearl', percent: 30 }])).not.toThrow();
    expect(bad({ item: 'rod_pearl', percent: 30 })).toThrow(/coin_bonus/);
    expect(bad([{ item: 'rod_pearl', percent: 0 }])).toThrow(/coin_bonus/);
    expect(bad([{ item: 'rod_pearl', percent: 1.5 }])).toThrow(/coin_bonus/);
    expect(bad([{ item: 'BAD ID', percent: 30 }])).toThrow(/coin_bonus/);
    expect(bad([{ item: 'rod_carbon', percent: 30 }])).toThrow(/coin_bonus/);   // a rod cast with is not a bonus item
  });

  it('the decay counts from the highest spot one can go to now: without a Carbon Rod in reach that is Spinner Point', async () => {
    const { decayGap } = await import('../../src/parcels/skills.js');
    // 钓鱼 4 级：碳素竿还买不了，能去的最高是亮片钓点（3 级），在那里钓不打折；在码头差 2。
    expect(decayGap(shipped, angler(4, { rod_starter: 1 }), 'fishing', 4, 3)).toBe(0);
    expect(decayGap(shipped, angler(4, { rod_starter: 1 }), 'fishing', 4, 1)).toBe(2);
    // 钓鱼 8 级（碳素竿能买）：最高是深水（7 级）；在深水差 0、在码头差 6。
    expect(decayGap(shipped, angler(8, { rod_starter: 1 }), 'fishing', 8, 7)).toBe(0);
    expect(decayGap(shipped, angler(8, { rod_starter: 1 }), 'fishing', 8, 1)).toBe(6);
  });

  it('refuses malformed spots at load time', () => {
    const bad = (patch: (sp: Record<string, unknown>[]) => void) => () => {
      const r = structuredClone(shipped) as unknown as { fishing: { spots: Record<string, unknown>[] } };
      patch(r.fishing.spots);
      return parseParcelRules(r);
    };
    expect(bad(() => {})).not.toThrow();
    expect(bad(sp => { sp[0].fishing = 2; })).toThrow(/spots/);
    expect(bad(sp => { sp[3].fishing = 5; })).toThrow(/spots/);   // not rising
    expect(bad(sp => { sp[1].id = 'dock'; })).toThrow(/spots/);
    expect(bad(sp => { sp[2].coins = 0.9; })).toThrow(/spots/);
    expect(bad(sp => { sp[2].rod = 'rod_gold'; })).toThrow(/spots/);
    expect(bad(sp => { sp[2].zone = [[0, 0], [1, 1]]; })).toThrow(/spots/);
    expect(bad(sp => { sp[2].extra = 1; })).toThrow(/spots/);
    expect(bad(sp => { sp.splice(4, 1); })).toThrow(/没有钓点/);   // the sea bass's Lv9 left without a spot
    expect(bad(sp => { sp.push({ id: 'far', fishing: 20, coins: 1.5, zone: [[0, 0], [1, 0], [1, 1]] }); })).toThrow(/没有 20 级的鱼/);
  });

  it('a save from before SEN-C-796 reads: a cast without a site settles as the pier did (the fish’s level, no coins)', () => {
    const s = angler(19, { rod_starter: 1, rod_carbon: 1 }, true);
    const c = castAt(s, 'deep_water');
    if (!c.ok) throw new Error(c.code);
    const { site: _, ...old } = c.state.fishing!.cast!;
    const before = { ...c.state, fishing: { ...c.state.fishing!, cast: old } };
    const r = applyFarmCommands(shipped, before, [{ type: 'reel_line', hook_ms: 0, inputs: '0' }], old.bite_at + 50, { parcel_id: PARCEL });
    if (!r.ok) throw new Error(r.code);
    expect(r.state.coins).toBe(before.coins);
    expect(r.state.fishing!.last).not.toHaveProperty('coins');
  });
});
