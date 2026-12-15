extends RefCounted
## Aquatic Park fishing on the parcel save (C-232, 0.4.7): the client copy of server/src/parcels/fishing.ts, the same
## arithmetic in the same order, for the local stand-in store, the scene's own reel and the shared cases
## (tests/dynamic_farm/fixtures/fishing_cases.json, also run by server/test/parcels/fishing.test.ts).
## Numbers are the rules' `fishing` (SEN-C-223 §6, owner SEN-Q-342): seven fish 60 : 30 : 10, a cast 5 Energy and 3 back
## when a fish gets away, the Starter Rod on the first pier visit, Reed / Carbon rods, Worm / Spinner baits.
## The reel is P0's (FishingModel.step, P0FishingPanel.reel_tier): the server picks the cast's tier, seed and bite time;
## the client plays the reel on that seed and sends only how long after the bite it hooked and one bit per `reel.step_ms`
## (1 held, 0 let go). The server replays the bits on the seed and decides; a cast settles once.
## C-252 (owner SEN-Q-375 newbie_two, as P0): an account's first `sure_bites` (2) bites land whatever trace comes back
## after the bite (P0 q(219); the reel here only keeps the window open and the progress off zero, FishingModel.SURE_FLOOR),
## and in the newbie period (ParcelFarm.blessed, 7 days from the first parcel visit) a fish that gets away gives the
## whole cast back. `fishing.bites` counts the bites settled (landed or got away; a line in before the bite is not one).
## C-241: a line in before the bite gives all its Energy back, so until the bite the save the server sends carries the
## cast without its tier and seed (server castView, here cast_view): the panel reads the save again at the bite to get
## them. The server's seed is its own random number; cast_seed stays for this local stand-in and the shared cases.
## C-260 (owner SEN-Q-395 cancel_zero_always): a line in after the bite (`cancel_line`), or one left past its deadline and
## brought in by the next cast, is the player giving up: it gets away with no Energy back, newbie period or not. Only a
## reel that fails (the replay lets it go, hooked after the window, sent past the deadline) gives 5 back in the newbie
## period and 3 after; a hook claimed after the window must also be after it on the clock (REEL_INPUT).
## C-310 (0.4.8, SEN-C-306 §5, owner SEN-Q-468 approve_with_grass_cap): P0 San Francisco's other seven fish and a Legendary
## tier (60 : 30 : 10 : 4). Some fish need a better rod or a bait (`fish_needs`), a tier picks by `fish_weights` (Sea Bass 2).
## A cast first leaves out the fish its rod (the best in the bag) and bait cannot catch; a tier with none left weighs 0;
## the fish that bites is picked among the same cast's catchable ones (server catchable / rollRarity / pickFish).
## C-297 (the owner on SEN-C-291, 3): any edge of the pier or the island fishes when it is near enough to the water, no
## fixed spot. The rules' `fishing.pier` holds the deck and the water (walk_polygon, water_polygon: the pier model's
## local x/z metres, as SEN-C-233's model has them) and how near is near enough (reach_m); `cast_line` names the spot it
## stands on ([x, z]) and is refused SPOT_FAR off it (fishable_spot), NO_SPOT without one when require_spot. Players may
## stand close together or on one spot (owner SEN-Q-465: no set gap); the spot changes no fish, Energy or result.
## SEN-C-775 (R40, C-748 final §12): a fish bites only at its Fishing level (`skills.fishing.fish`; fish_gate), as if its rod or
## bait were missing; the level-5-and-up fish need the Carbon Rod (fish_needs); tackle sells by Fishing level (`goods.<item>.fishing`,
## SKILL_LOW).
## SEN-C-796 (R40 / R50, C-748 final §12): ten fishing spots along the pier (`fishing.spots`), opening by Fishing level (1, 3 … 19),
## the Carbon Rod from Lv5 (`rod`, a better rod would do). Where the cast stands decides the spot (`zone`, the first holding it; the
## Dock outside them all); below its level or without its rod a cast is refused SPOT_LOCKED, no Energy taken. A spot bites its own fish
## and the lower spots' (the gate's top is the spot's level), gives its level's experience, and each catch pays the fish's price ×
## (coins − 1) on top, the fraction kept in `fishing.carry` (thousandths) until it makes a coin (`last.coins`). spot_at, spot_lack.
## SEN-C-846 (R20 the pearl rod's “每竿金币 +30%”, the owner chose A in SEN-Q-1401): with the `coin_bonus` item (rod_pearl) in the bag a catch's
## coins per cast are the spot's × (1 + percent %) (the Dock ×1.3, the night rail ×1.56, Salmon Point ×1.885; ×1 without spots), paid
## as above (cast_coins). It is not the rod cast with (not in `rods`); a fish that gets away, a line given up and the traps get nothing.
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Rare = preload("res://modules/dynamic_farm/parcel_rare.gd")
const COMMANDS := ["visit_pier", "cast_line", "reel_line", "cancel_line"]
## A trace may last this much longer than the server counts since the bite (server REPLAY_SLACK_MS).
const REPLAY_SLACK_MS := 250
const MAX_INPUTS := 10000
## A pier coordinate's bounds in metres (server MAX_PIER_M).
const MAX_PIER_M := 10000.0

## The rules' `fishing` with the server's bounds (fishing.ts parseFishingRules), integers made ints; null when out of them.
## `parsed` is the rest of the parsed rules (its economy for the fish's prices).
static func parse_rules(raw: Variant, parsed: Dictionary) -> Variant:
	if not raw is Dictionary: return null
	var w := ParcelFarm.whole_in
	for field in ["cast_energy", "bite_min_ms", "bite_spread_ms", "hook_window_ms", "settle_grace_ms"]:
		if not raw.has(field) or not ParcelFarm._number(raw[field]): return null
	if not w.call(raw.cast_energy, 0, 1000) or not w.call(raw.get("refund_fail"), 0, int(raw.cast_energy)) \
			or not w.call(raw.bite_min_ms, 0, 60000) or not w.call(raw.bite_spread_ms, 1, 60000) or not w.call(raw.hook_window_ms, 100, 60000) \
			or not w.call(raw.settle_grace_ms, 0, 600000) or not ParcelFarm._is_id(raw.get("starter_rod")) \
			or (raw.has("sure_bites") and not w.call(raw.sure_bites, 0, 100)):
		return null
	var weights = raw.get("weights")
	if not weights is Array or weights.is_empty() or weights.size() > 9: return null
	var any := false
	for x in weights:
		if not w.call(x, 0, 10000): return null
		any = any or int(x) > 0
	if not any: return null
	var fish = raw.get("fish")
	if not fish is Dictionary or fish.is_empty(): return null
	var out := {"cast_energy": int(raw.cast_energy), "refund_fail": int(raw.refund_fail), "bite_min_ms": int(raw.bite_min_ms),
		"bite_spread_ms": int(raw.bite_spread_ms), "hook_window_ms": int(raw.hook_window_ms), "settle_grace_ms": int(raw.settle_grace_ms),
		"starter_rod": raw.starter_rod, "sure_bites": int(raw.get("sure_bites", 0)), "weights": [], "fish": {}, "rods": [], "baits": {}, "goods": {}, "reel": {}}
	for x in weights: out.weights.append(int(x))
	for id in fish:
		if not ParcelFarm._is_id(id) or not w.call(fish[id], 1, weights.size()): return null
		if not parsed.get("economy", {}).get("sell_prices", {}).has(id): return null
		out.fish[id] = int(fish[id])
	for t in weights.size():
		if int(weights[t]) > 0 and not out.fish.values().has(t + 1): return null
	out.fish_weights = {}
	if raw.has("fish_weights"):
		if not raw.fish_weights is Dictionary: return null
		for id in raw.fish_weights:
			if not out.fish.has(id) or not w.call(raw.fish_weights[id], 1, 10000): return null
			out.fish_weights[id] = int(raw.fish_weights[id])
	var rods = raw.get("rods")
	if not rods is Array or rods.is_empty(): return null
	var ids := {}
	for rod in rods:
		if not rod is Dictionary or not ParcelFarm._is_id(rod.get("id")) or ids.has(rod.id) or not w.call(rod.get("hook_bonus_ms"), 0, 60000) \
				or not _real(rod.get("band_bonus"), 0.0, 1.0) or not _real(rod.get("loss_mult"), 0.0, 10.0):
			return null
		ids[rod.id] = true
		out.rods.append({"id": rod.id, "hook_bonus_ms": int(rod.hook_bonus_ms), "band_bonus": float(rod.band_bonus), "loss_mult": float(rod.loss_mult)})
	if not ids.has(out.starter_rod): return null
	if not raw.get("baits") is Dictionary: return null
	for id in raw.baits:
		var b = raw.baits[id]
		if not ParcelFarm._is_id(id) or ids.has(id) or not b is Dictionary or not b.get("shift") is Array or b.shift.size() != weights.size() \
				or not _real(b.get("wait"), 0.05, 10.0):
			return null
		var shift := []
		for n in b.shift:
			if not w.call(n, -10000, 10000): return null
			shift.append(int(n))
		out.baits[id] = {"shift": shift, "wait": float(b.wait)}
	out.fish_needs = {}
	if raw.has("fish_needs"):
		if not raw.fish_needs is Dictionary: return null
		for id in raw.fish_needs:
			var need = raw.fish_needs[id]
			if not out.fish.has(id) or not need is Dictionary: return null
			var rule := {}
			for key in need:
				if key == "rod" and ids.has(need.rod): rule.rod = need.rod
				elif key == "bait" and out.baits.has(need.bait): rule.bait = need.bait
				else: return null
			out.fish_needs[id] = rule
	# Every rod, with each bait or none, has a tier to roll (server parseFishingRules).
	for rod: Dictionary in out.rods:
		for bait in [null] + out.baits.keys():
			if not _tier_weights(out, bait, str(rod.id)).any(func(x): return int(x) > 0): return null
	if not raw.get("goods") is Dictionary: return null
	for id in raw.goods:
		var g = raw.goods[id]
		if not ParcelFarm._is_id(id) or not g is Dictionary: return null
		var rule := {}
		for field in ["max_owned", "daily"]:
			if g.has(field):
				if not w.call(g[field], 1, 999): return null
				rule[field] = int(g[field])
		for field in ["min_level", "fishing"]:
			if g.has(field):
				if not w.call(g[field], 1, 99): return null
				rule[field] = int(g[field])
		out.goods[id] = rule
	# SEN-C-846: what multiplies a catch's coins per cast while in the bag (the pearl rod; server parseFishingRules).
	if raw.has("coin_bonus"):
		if not raw.coin_bonus is Array: return null
		out.coin_bonus = []
		for b in raw.coin_bonus:
			if not b is Dictionary or not ParcelFarm._is_id(b.get("item")) or ids.has(b.item) or not w.call(b.get("percent"), 1, 1000): return null
			out.coin_bonus.append({"item": str(b.item), "percent": int(b.percent)})
	var q = raw.get("reel")
	if not q is Dictionary or not w.call(q.get("step_ms"), 10, 1000) or not w.call(q.get("max_steps"), 1, 10000) \
			or not _real(q.get("bar_acceleration"), 0.0, 100.0) or not _real(q.get("bar_max_speed"), 0.0, 100.0) \
			or not _real(q.get("initial_progress"), 0.01, 0.99) or not _real(q.get("max_band"), 0.01, 1.0) or not _real(q.get("min_loss"), 0.0, 100.0) \
			or not q.get("tiers") is Dictionary:
		return null
	out.reel = {"step_ms": int(q.step_ms), "max_steps": int(q.max_steps), "bar_acceleration": float(q.bar_acceleration),
		"bar_max_speed": float(q.bar_max_speed), "initial_progress": float(q.initial_progress), "max_band": float(q.max_band),
		"min_loss": float(q.min_loss), "tiers": {}}
	for t in range(1, weights.size() + 1):
		var tier = q.tiers.get(str(t))
		if not tier is Dictionary or not _real(tier.get("bar_size"), 0.01, 1.0) or not _real(tier.get("fish_speed"), 0.0, 100.0) \
				or not w.call(tier.get("turn_steps"), 1, 10000) or not _real(tier.get("gain"), 0.0, 100.0) or not _real(tier.get("loss"), 0.0, 100.0):
			return null
		out.reel.tiers[str(t)] = {"bar_size": float(tier.bar_size), "fish_speed": float(tier.fish_speed), "turn_steps": int(tier.turn_steps),
			"gain": float(tier.gain), "loss": float(tier.loss)}
	# C-297: the pier's fishing spots; without it a cast's spot is not looked at.
	if raw.has("pier"):
		var p = raw.pier
		if not p is Dictionary or not _real(p.get("reach_m"), 0.01, 100.0) or not _real(p.get("tap_weight"), 0.0, 100.0) or not p.get("require_spot") is bool \
				or not _polygon(p.get("walk_polygon")) or not _polygon(p.get("water_polygon")):
			return null
		out.pier = {"reach_m": float(p.reach_m), "tap_weight": float(p.tap_weight), "require_spot": p.require_spot, "walk_polygon": _points(p.walk_polygon), "water_polygon": _points(p.water_polygon)}
	# SEN-C-796: the fishing spots, by Fishing level from 1 (server parseFishingRules).
	if raw.has("spots"):
		var list = raw.spots
		if not list is Array or list.is_empty() or list.size() > 99: return null
		out.spots = []
		var spot_ids := {}
		var below := 0
		for sp in list:
			if not sp is Dictionary or not ParcelFarm._is_id(sp.get("id")) or spot_ids.has(sp.id) or not w.call(sp.get("fishing"), below + 1, 99) \
					or not _real(sp.get("coins"), 1.0, 10.0) or (sp.has("rod") and _rod_index(out, str(sp.rod)) < 0) or not _polygon(sp.get("zone")):
				return null
			for key in sp:
				if not key in ["id", "fishing", "coins", "rod", "zone"]: return null
			if spot_ids.is_empty() and int(sp.fishing) != 1: return null
			spot_ids[sp.id] = true
			below = int(sp.fishing)
			var spot := {"id": sp.id, "fishing": int(sp.fishing), "coins": float(sp.coins), "zone": _points(sp.zone)}
			if sp.has("rod"): spot.rod = str(sp.rod)
			out.spots.append(spot)
	return out

## SEN-C-796: the spot one stands in at `at` ([x, z]; server spotAt): the first whose zone holds it, the first spot (the Dock)
## outside them all or without a position; {} without spots in the rules.
static func spot_at(f: Dictionary, at: Variant) -> Dictionary:
	if not f.has("spots"): return {}
	if is_spot(at):
		for sp: Dictionary in f.spots:
			if inside(float(at[0]), float(at[1]), sp.zone): return sp
	return f.spots[0]

## SEN-C-796: what a cast at `sp` lacks (server spotLack): {need: its Fishing level} below it, {rod} with a worse rod; {} when open.
static func spot_lack(f: Dictionary, sp: Dictionary, level: int, rod: String) -> Dictionary:
	if level < int(sp.fishing): return {"need": int(sp.fishing)}
	if sp.has("rod") and _rod_index(f, rod) < _rod_index(f, str(sp.rod)): return {"rod": str(sp.rod)}
	return {}

## SEN-C-796: the spot by id, {} for none.
static func spot_of(f: Dictionary, id: Variant) -> Dictionary:
	for sp: Dictionary in f.get("spots", []):
		if sp.id == id: return sp
	return {}

## [x, z] in metres (server isSpot).
static func is_spot(v: Variant) -> bool:
	return v is Array and v.size() == 2 and _real(v[0], -MAX_PIER_M, MAX_PIER_M) and _real(v[1], -MAX_PIER_M, MAX_PIER_M)

static func _polygon(v: Variant) -> bool:
	if not v is Array or v.size() < 3 or v.size() > 4096: return false
	for q in v:
		if not is_spot(q): return false
	return true

static func _points(v: Array) -> Array:
	var out := []
	for q in v: out.append([float(q[0]), float(q[1])])
	return out

## (x, z) inside the polygon (an array of [x, z]): the server's insidePolygon, the same crossing test in the same order.
static func inside(x: float, z: float, poly: Array) -> bool:
	var into := false
	var j := poly.size() - 1
	for i in poly.size():
		var xi := float(poly[i][0])
		var zi := float(poly[i][1])
		var xj := float(poly[j][0])
		var zj := float(poly[j][1])
		if (zi > z) != (zj > z) and x < (xj - xi) * (z - zi) / (zj - zi) + xi: into = not into
		j = i
	return into

## How far (x, z) is from the polygon's outline in metres (server edgeDistance).
static func edge_distance(x: float, z: float, poly: Array) -> float:
	var best := INF
	var j := poly.size() - 1
	for i in poly.size():
		var ax := float(poly[j][0])
		var az := float(poly[j][1])
		var dx := float(poly[i][0]) - ax
		var dz := float(poly[i][1]) - az
		var len := dx * dx + dz * dz
		var t := clampf(((x - ax) * dx + (z - az) * dz) / len, 0.0, 1.0) if len > 0.0 else 0.0
		var ex := ax + t * dx - x
		var ez := az + t * dz - z
		var d := sqrt(ex * ex + ez * ez)
		if d < best: best = d
		j = i
	return best

## C-297: whether one fishes standing at (x, z) (server fishableSpot): on the deck, not in the water, within reach_m of it.
## Any edge of the pier or the island counts alike.
static func fishable_spot(pier: Dictionary, x: float, z: float) -> bool:
	return inside(x, z, pier.walk_polygon) and not inside(x, z, pier.water_polygon) and edge_distance(x, z, pier.water_polygon) <= float(pier.reach_m)

static func _real(v: Variant, low: float, high: float) -> bool:
	return (v is float or v is int) and is_finite(float(v)) and float(v) >= low and float(v) <= high

static func empty() -> Dictionary:
	return {"cast": null, "casts": 0, "caught": {}, "landed_at": null, "gifted_at": null, "bought": {"day": null, "counts": {}}, "last": null, "bites": 0}

## The save's `fishing` as the server reads it (fishingOf): none (a save from before C-232) is never fished; malformed
## parts are left out. A copy. Without `bites` (a save from before C-252) its casts count, less a line still in the
## water: never more sure bites than it should have.
static func fishing_of(raw: Variant) -> Dictionary:
	var out := empty()
	if not raw is Dictionary: return out
	var w := ParcelFarm.whole_in
	var c = raw.get("cast")
	if c is Dictionary and ParcelFarm._number(c.get("at")) and ParcelFarm._number(c.get("bite_at")) and w.call(c.get("hook_ms"), 0, 600000) \
			and (c.get("bait") == null or ParcelFarm._is_id(c.get("bait"))) and ParcelFarm._is_id(c.get("rod")) \
			and (not c.has("spot") or is_spot(c.spot)) and (not c.has("site") or ParcelFarm._is_id(c.site)):
		var line := {"at": int(c.at), "bite_at": int(c.bite_at), "hook_ms": int(c.hook_ms), "bait": c.get("bait"), "rod": c.rod}
		if c.has("spot"): line.spot = [float(c.spot[0]), float(c.spot[1])]   # C-297: where the cast stood
		if c.has("site"): line.site = c.site   # SEN-C-796: the fishing spot it went in at
		# Before the bite the server leaves out the tier and the seed (C-241): a line all the same, not yet shown.
		if w.call(c.get("rarity"), 1, 9) and w.call(c.get("seed"), 0, 0xFFFFFFFF):
			line.rarity = int(c.rarity)
			line.seed = int(c.seed)
			out.cast = line
		elif c.get("rarity") == null and c.get("seed") == null:
			out.cast = line
	if w.call(raw.get("casts"), 0, ParcelFarm.MAX_ID): out.casts = int(raw.casts)
	if raw.get("caught") is Dictionary:
		for id in raw.caught:
			if ParcelFarm._is_id(id) and w.call(raw.caught[id], 1, ParcelFarm.MAX_ID): out.caught[id] = int(raw.caught[id])
	# C-237: when a fish was last landed (the board's fish requests want a farm that fishes); absent before it.
	if ParcelFarm._number(raw.get("landed_at")): out.landed_at = int(raw.landed_at)
	if ParcelFarm._number(raw.get("gifted_at")): out.gifted_at = int(raw.gifted_at)
	var b = raw.get("bought")
	if b is Dictionary and ParcelFarm._is_day(b.get("day")) and b.get("counts") is Dictionary:
		out.bought.day = b.day
		for id in b.counts:
			if ParcelFarm._is_id(id) and w.call(b.counts[id], 1, 100000): out.bought.counts[id] = int(b.counts[id])
	var l = raw.get("last")
	if l is Dictionary and str(l.get("result", "")) in ["landed", "escaped", "cancelled"] and ParcelFarm._number(l.get("at")) \
			and (l.get("fish") == null or ParcelFarm._is_id(l.get("fish"))) and w.call(l.get("refund"), 0, 10000):
		out.last = {"result": l.result, "at": int(l.at), "fish": l.get("fish"), "refund": int(l.refund)}
		if w.call(l.get("coins"), 1, 1000000): out.last.coins = int(l.coins)   # SEN-C-796: the spot's coins on top
	out.bites = int(raw.bites) if w.call(raw.get("bites"), 0, ParcelFarm.MAX_ID) else maxi(0, int(out.casts) - (1 if out.cast != null else 0))
	# SEN-C-796: the coins-per-cast fraction not paid yet (thousandths).
	if _real(raw.get("carry"), 0.001, 1.0) and float(raw.carry) < 1.0: out.carry = roundf(float(raw.carry) * 1000.0) / 1000.0
	return out

## The line in the water is one of the account's first `sure_bites` bites (server sureBite): it lands once it has bitten.
static func sure_bite(f: Dictionary, fs: Dictionary) -> bool:
	return int(fs.get("bites", 0)) < int(f.get("sure_bites", 0))

## Whether a cast from the save shows its tier and seed (from the bite on; the local stand-in's own saves always do).
static func shown(cast: Variant) -> bool:
	return cast is Dictionary and cast.has("seed") and cast.has("rarity")

## The `fishing` the client is given (server castView, C-241): before the server time reaches the bite, the cast without
## its tier and seed; from the bite on, as saved. A copy; anything not a save's fishing comes back as it is.
static func cast_view(raw: Variant, now: int) -> Variant:
	if not raw is Dictionary or not raw.get("cast") is Dictionary or not ParcelFarm._number(raw.cast.get("bite_at")) \
			or now >= int(raw.cast.bite_at):
		return raw
	var out: Dictionary = raw.duplicate(true)
	out.cast.erase("rarity")
	out.cast.erase("seed")
	return out

## A save as the client is given it: its `fishing` through cast_view (a shallow copy when that changes it).
static func client_state(state: Dictionary, now: int) -> Dictionary:
	if not state.has("fishing"): return state
	var seen = cast_view(state.fishing, now)
	if is_same(seen, state.fishing): return state
	var out := state.duplicate()
	out.fishing = seen
	return out

## The best rod in the bag (the rules' `rods` run worst to best), {} with none.
static func best_rod(f: Dictionary, bag: Dictionary) -> Dictionary:
	for i in range((f.rods as Array).size() - 1, -1, -1):
		if int(bag.get(f.rods[i].id, 0)) > 0: return f.rods[i]
	return {}

static func rod_of(f: Dictionary, id: String) -> Dictionary:
	for rod: Dictionary in f.rods:
		if rod.id == id: return rod
	return f.rods[0]

## A tier's reel on a rod (P0 reel_tier): the band widened up to `max_band`, the loss times the rod's, at least `min_loss`.
static func reel_tier(f: Dictionary, rarity: int, rod: Dictionary) -> Dictionary:
	var t: Dictionary = (f.reel.tiers[str(rarity)] as Dictionary).duplicate()
	t.bar_size = minf(float(f.reel.max_band), float(t.bar_size) + float(rod.band_bonus))
	t.loss = maxf(float(f.reel.min_loss), float(t.loss) * float(rod.loss_mult))
	return t

static func initial(f: Dictionary, seed_value: int) -> Dictionary:
	return {"step": 0, "bar": 0.5, "velocity": 0.0, "fish": 0.5, "target": 0.5, "rng": seed_value & 0xFFFFFFFF,
		"progress": float(f.reel.initial_progress), "outcome": "playing"}

## One reel step (server stepReel, the same operations in the same order). A sure bite's tier (`sure`, this device only:
## the server lands it without a replay) keeps the progress at FishingModel.SURE_FLOOR at least and has no step limit.
static func step(f: Dictionary, s: Dictionary, held: bool, tier: Dictionary) -> void:
	if s.outcome != "playing": return
	var q: Dictionary = f.reel
	var dt := float(q.step_ms) / 1000.0
	if int(s.step) % int(tier.turn_steps) == 0:
		s.rng = (int(s.rng) * 1664525 + 1013904223) & 0xFFFFFFFF
		s.target = 0.1 + float(s.rng) / 4294967296.0 * 0.8
	s.fish = move_toward(float(s.fish), float(s.target), float(tier.fish_speed) * dt)
	s.velocity = clampf(float(s.velocity) + (1.0 if held else -1.0) * float(q.bar_acceleration) * dt, -float(q.bar_max_speed), float(q.bar_max_speed))
	var half := float(tier.bar_size) * 0.5
	s.bar = clampf(float(s.bar) + float(s.velocity) * dt, half, 1.0 - half)
	if float(s.bar) == half or float(s.bar) == 1.0 - half: s.velocity = 0.0
	var inside := absf(float(s.fish) - float(s.bar)) <= half
	var sure := bool(tier.get("sure", false))
	s.progress = clampf(float(s.progress) + (float(tier.gain) if inside else -float(tier.loss)) * dt, FishingModel.SURE_FLOOR if sure else 0.0, 1.0)
	s.step = int(s.step) + 1
	if float(s.progress) >= 1.0: s.outcome = "caught"
	elif not sure and (float(s.progress) <= 0.0 or int(s.step) >= int(q.max_steps)): s.outcome = "escaped"

## The trace replayed from the start; {} when it ends still playing or goes on past the result (server replayReel null).
static func replay(f: Dictionary, seed_value: int, tier: Dictionary, inputs: String) -> Dictionary:
	var s := initial(f, seed_value)
	for bit in inputs:
		if s.outcome != "playing": return {}
		step(f, s, bit == "1", tier)
	return {} if s.outcome == "playing" else s

static func cast_seed(parcel: String, now: int, casts: int) -> int:
	return ParcelFarm.hash32("%s:%d:%d" % [parcel, now, casts])

## SEN-C-775: the save's Fishing gate {levels: fish → level, top: its Fishing level}; {} without skills in the rules (server fishGate).
## SEN-C-796: at the spot `site` (its id) the top is the spot's level.
static func fish_gate(rule_set: Dictionary, state: Dictionary, site: Variant = null) -> Dictionary:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return {}
	var sp := spot_of(rule_set.get("fishing", {}), site) if site is String else {}
	return {"levels": k.fishing.fish, "top": int(sp.fishing) if not sp.is_empty() else Skills.level(rule_set, state, "fishing")}

## Whether `fish` can bite on a cast with `rod` (the best in the bag) and `bait` (server catchable, C-310); SEN-C-775: with a
## `gate`, only at its Fishing level.
static func catchable(f: Dictionary, fish: String, rod: String, bait: Variant, gate := {}) -> bool:
	if not gate.is_empty() and int(gate.levels.get(fish, 1)) > int(gate.top): return false
	var need: Dictionary = f.get("fish_needs", {}).get(fish, {})
	if need.has("bait") and need.bait != bait: return false
	if need.has("rod"):
		var at := _rod_index(f, rod)
		if at < 0 or at < _rod_index(f, str(need.rod)): return false
	return true

static func _rod_index(f: Dictionary, id: String) -> int:
	for i in (f.rods as Array).size():
		if f.rods[i].id == id: return i
	return -1

## The cast's catchable fish of a tier in the rules' order, each with its weight within the tier ([id, weight]).
static func _tier_pool(f: Dictionary, rarity: int, rod: String, bait: Variant, gate := {}) -> Array:
	var pool := []
	for id in f.fish:
		if int(f.fish[id]) == rarity and catchable(f, id, rod, bait, gate): pool.append([id, int(f.get("fish_weights", {}).get(id, 1))])
	return pool

## The tiers' weights for a cast: plus the bait's shift (not below 0), 0 for a tier with no fish the cast can catch.
static func _tier_weights(f: Dictionary, bait: Variant, rod: String, gate := {}) -> Array:
	var shift: Array = f.baits.get(bait, {}).get("shift", []) if bait is String else []
	var weights := []
	for i in (f.weights as Array).size():
		weights.append(maxi(0, int(f.weights[i]) + (int(shift[i]) if i < shift.size() else 0)) if not _tier_pool(f, i + 1, rod, bait, gate).is_empty() else 0)
	return weights

static func roll_rarity(f: Dictionary, seed_value: int, bait: Variant, rod: String, gate := {}) -> int:
	var weights := _tier_weights(f, bait, rod, gate)
	var total := 0
	for x in weights: total += int(x)
	var roll := ParcelFarm.hash32("%d:r" % seed_value) % total
	for i in weights.size():
		if roll < int(weights[i]): return i + 1
		roll -= int(weights[i])
	for i in weights.size():
		if int(weights[i]) > 0: return i + 1
	return 1

## The fish that bites (server pickFish): by the seed among the tier's fish the cast can catch, by their weights; all the
## tier's fish when none (only when the rules changed while the line was in the water).
static func pick_fish(f: Dictionary, seed_value: int, rarity: int, rod: String, bait: Variant, gate := {}) -> String:
	var pool := _tier_pool(f, rarity, rod, bait, gate)
	if pool.is_empty():
		for id in f.fish:
			if int(f.fish[id]) == rarity: pool.append([id, int(f.get("fish_weights", {}).get(id, 1))])
	var total := 0
	for x in pool: total += int(x[1])
	var roll := ParcelFarm.hash32("%d:f" % seed_value) % total
	for x in pool:
		if roll < int(x[1]): return x[0]
		roll -= int(x[1])
	return pool[0][0]

static func deadline(f: Dictionary, c: Dictionary) -> int:
	return int(c.bite_at) + int(c.hook_ms) + int(f.reel.max_steps) * int(f.reel.step_ms) + int(f.settle_grace_ms)

## A command's shape (server parseFishingCommand): "" when well formed.
static func schema(command: Dictionary) -> bool:
	match str(command.get("type", "")):
		"visit_pier", "cancel_line": return true
		"cast_line":
			var bait = command.get("bait")
			var spot = command.get("spot")
			return (bait == null or (bait is String and bait.length() <= 64)) and (spot == null or is_spot(spot))
		"reel_line":
			var inputs = command.get("inputs")
			return ParcelFarm.whole_in(command.get("hook_ms"), 0, 600000) and inputs is String and inputs.length() >= 1 \
				and inputs.length() <= MAX_INPUTS and RegEx.create_from_string("^[01]+$").search(inputs) != null
	return false

## Refunds Energy (3 when a fish gets away — 5 in the newbie period — 5 before the bite, none for giving up after it) up to the pool; a full pool
## holds its timer at now.
static func _refund(rule_set: Dictionary, next: Dictionary, now: int, n: int) -> int:
	var e := ParcelFarm.settle_energy(rule_set, next, now)
	var top := ParcelFarm.max_energy(rule_set, next)
	var back := maxi(0, mini(n, top - int(e.value)))
	e.value = int(e.value) + back
	if int(e.value) >= top: e.at = now
	return back

## `gave_up`: the line came in after the bite or was left past its deadline (C-260) — it got away, nothing back.
## SEN-C-780 (R41): a cast settled after the bite (landed, got away, given up) at a spot is a try for a pearl at the spot's level
## (ParcelRare; from the night rail, Lv9); one reeled in before the bite is not. `parcel`: the roll's hash.
static func _settle(rule_set: Dictionary, next: Dictionary, fs: Dictionary, now: int, result: String, fish: Variant, gave_up := false,
		parcel := "") -> void:
	var f: Dictionary = rule_set.fishing
	var c: Dictionary = fs.cast
	fs.cast = null
	var back := 0
	var coins := 0
	if result == "landed" and fish is String:
		next.bag[fish] = int(next.bag.get(fish, 0)) + 1
		fs.caught[fish] = int(fs.caught.get(fish, 0)) + 1
		fs.landed_at = now
		# SEN-C-754: a landed fish is Fishing experience; SEN-C-796: at a spot, its level's, and its coins per cast on top;
		# SEN-C-846: times the pearl rod's.
		var sp := spot_of(f, c.get("site")) if c.get("site") is String else {}
		Skills.on_landed(rule_set, next, fish, int(sp.get("fishing", 0)))
		var mult := cast_coins(f, next.bag, float(sp.coins) if not sp.is_empty() else 1.0)
		if mult > 1.0: coins = _spot_coins(rule_set, next, fs, fish, mult)
	else:
		var n := int(f.refund_fail)
		if result == "cancelled": n = int(f.cast_energy)
		elif gave_up: n = 0
		elif ParcelFarm.blessed(rule_set, next, now): n = int(f.cast_energy)
		back = _refund(rule_set, next, now, n)
	if result != "cancelled": fs.bites = int(fs.bites) + 1
	var site := spot_of(f, c.get("site")) if c.get("site") is String else {}
	if result != "cancelled" and not site.is_empty(): Rare.roll(rule_set, next, "fishing", int(site.fishing), 1, parcel)
	if result != "cancelled" and c.bait is String and int(next.bag.get(c.bait, 0)) > 0: ParcelFarm._take(next.bag, c.bait)
	fs.last = {"result": result, "at": now, "fish": fish if result == "landed" else null, "refund": back}
	if coins > 0: fs.last.coins = coins

## SEN-C-846: a catch's coins per cast (server castCoins): the spot's `spot` times (1 + percent %) of each `coin_bonus` item in the bag
## (their percents added), `spot` with none; multiplied before divided as the server does, so the float is the same to the bit.
static func cast_coins(f: Dictionary, bag: Dictionary, spot: float) -> float:
	var percent := 0
	for b: Dictionary in f.get("coin_bonus", []):
		if int(bag.get(b.item, 0)) > 0: percent += int(b.percent)
	return spot * float(100 + percent) / 100.0 if percent > 0 else spot

## SEN-C-796 coins per cast (server spotCoins): the price × (coins − 1) plus the fraction carried, in thousandths; the whole coins
## paid (up to the coin cap), the rest carried. Returns what was paid.
static func _spot_coins(rule_set: Dictionary, next: Dictionary, fs: Dictionary, fish: String, mult: float) -> int:
	var price := float(rule_set.economy.sell_prices.get(fish, 0))
	var milli := roundi(price * (mult - 1.0) * 1000.0) + roundi(float(fs.get("carry", 0.0)) * 1000.0)
	var whole := floori(milli / 1000.0)
	if milli > whole * 1000: fs.carry = float(milli - whole * 1000) / 1000.0
	else: fs.erase("carry")
	var paid := maxi(0, mini(whole, ParcelFarm.MAX_COINS - int(next.coins)))
	next.coins = int(next.coins) + paid
	return paid

## One fishing command on `next` (ParcelFarm.apply, Energy settled to now): {code, detail}, code "" when done.
static func command(rule_set: Dictionary, next: Dictionary, cmd: Dictionary, now: int, parcel_id: String) -> Dictionary:
	var f: Dictionary = rule_set.get("fishing", {})
	if f.is_empty(): return {"code": "NO_FISHING", "detail": {}}
	var fs := fishing_of(next.get("fishing"))
	var active = fs.cast
	match str(cmd.type):
		"visit_pier":
			if fs.gifted_at != null: return {"code": "PIER_GIFTED", "detail": {}}
			fs.gifted_at = now
			next.bag[f.starter_rod] = int(next.bag.get(f.starter_rod, 0)) + 1
		"cast_line":
			var bait = cmd.get("bait")
			if active != null and now <= deadline(f, active): return {"code": "ALREADY_CASTING", "detail": {"bite_at": int(active.bite_at)}}
			# C-297: the spot must fish (within reach_m of the water).
			var spot = cmd.get("spot")
			if f.has("pier"):
				if spot == null:
					if f.pier.require_spot: return {"code": "NO_SPOT", "detail": {}}
				elif not fishable_spot(f.pier, float(spot[0]), float(spot[1])):
					return {"code": "SPOT_FAR", "detail": {"reach_m": f.pier.reach_m}}
			var rod := best_rod(f, next.bag)
			if rod.is_empty(): return {"code": "NO_ROD", "detail": {"item": f.starter_rod}}
			# SEN-C-796: the spot it stands in must be open (its Fishing level, its rod).
			var site := spot_at(f, spot)
			if not site.is_empty():
				var level := Skills.level(rule_set, next, "fishing")
				var lack := spot_lack(f, site, level, str(rod.id))
				if not lack.is_empty():
					var detail := {"spot": site.id, "fishing": int(site.fishing), "level": level}
					if site.has("rod"): detail.rod = site.rod
					detail.merge(lack, true)
					return {"code": "SPOT_LOCKED", "detail": detail}
			if bait != null and (not f.baits.has(bait) or int(next.bag.get(bait, 0)) <= 0): return {"code": "NO_BAIT", "detail": {"item": bait}}
			if active != null: _settle(rule_set, next, fs, now, "escaped", null, true, parcel_id)
			if bait != null and int(next.bag.get(bait, 0)) <= 0: return {"code": "NO_BAIT", "detail": {"item": bait}}
			var e: Dictionary = next.energy
			if int(e.value) < int(f.cast_energy):
				return {"code": "NO_ENERGY", "detail": {"need": int(f.cast_energy), "have": int(e.value),
					"next_in": ParcelFarm.next_tick_in(rule_set, next, now)}}
			if int(e.value) >= ParcelFarm.max_energy(rule_set, next): e.at = now
			e.value = int(e.value) - int(f.cast_energy)
			var seed_value := cast_seed(parcel_id, now, int(fs.casts))
			fs.casts = int(fs.casts) + 1
			var wait := float(f.baits[bait].wait) if bait != null else 1.0
			var bite := roundi(float(int(f.bite_min_ms) + ParcelFarm.hash32("%d:b" % seed_value) % int(f.bite_spread_ms)) * wait)
			fs.cast = {"at": now, "bite_at": now + bite, "hook_ms": int(f.hook_window_ms) + int(rod.hook_bonus_ms),
				"rarity": roll_rarity(f, seed_value, bait, str(rod.id), fish_gate(rule_set, next, site.get("id"))), "seed": seed_value, "bait": bait, "rod": rod.id}
			if f.has("pier") and spot != null: fs.cast.spot = [float(spot[0]), float(spot[1])]
			if not site.is_empty(): fs.cast.site = site.id
		"reel_line":
			if active == null: return {"code": "NO_CAST", "detail": {}}
			if now < int(active.bite_at): return {"code": "TOO_EARLY", "detail": {"bite_at": int(active.bite_at)}}
			var inputs: String = cmd.inputs
			if sure_bite(f, fs):
				# P0 q(219): the window stays open and the trace is not replayed; only a trace faster than the clock is refused.
				if int(active.bite_at) + int(cmd.hook_ms) + inputs.length() * int(f.reel.step_ms) > now + REPLAY_SLACK_MS:
					return {"code": "REEL_INPUT", "detail": {"reason": "too_fast"}}
				_settle(rule_set, next, fs, now, "landed", pick_fish(f, int(active.seed), int(active.rarity), str(active.rod), active.bait, fish_gate(rule_set, next, active.get("site"))), false, parcel_id)
			elif now > deadline(f, active):
				_settle(rule_set, next, fs, now, "escaped", null, false, parcel_id)
			elif int(cmd.hook_ms) > int(active.hook_ms):
				if int(active.bite_at) + int(cmd.hook_ms) > now + REPLAY_SLACK_MS:
					return {"code": "REEL_INPUT", "detail": {"reason": "too_fast"}}
				_settle(rule_set, next, fs, now, "escaped", null, false, parcel_id)
			elif int(active.bite_at) + int(cmd.hook_ms) + inputs.length() * int(f.reel.step_ms) > now + REPLAY_SLACK_MS:
				return {"code": "REEL_INPUT", "detail": {"reason": "too_fast"}}
			else:
				var sim := replay(f, int(active.seed), reel_tier(f, int(active.rarity), rod_of(f, str(active.rod))), inputs)
				if sim.is_empty(): return {"code": "REEL_INPUT", "detail": {"reason": "unfinished"}}
				var caught: bool = sim.outcome == "caught"
				_settle(rule_set, next, fs, now, "landed" if caught else "escaped",
					pick_fish(f, int(active.seed), int(active.rarity), str(active.rod), active.bait, fish_gate(rule_set, next, active.get("site"))) if caught else null,
					false, parcel_id)
		"cancel_line":
			if active == null: return {"code": "NO_CAST", "detail": {}}
			_settle(rule_set, next, fs, now, "cancelled" if now < int(active.bite_at) else "escaped", null, now >= int(active.bite_at), parcel_id)
	next.fishing = fs
	return {"code": "", "detail": {}}

## The tackle limits at Jasmine's (server goodsRefusal), checked before the coins: {code, detail}, code "" when the item
## has none or keeps to them; today's count is written when it does.
static func goods_refusal(rule_set: Dictionary, next: Dictionary, item: String, n: int, now: int) -> Dictionary:
	var g: Dictionary = rule_set.get("fishing", {}).get("goods", {}).get(item, {})
	if g.is_empty(): return {"code": "", "detail": {}}
	var level := ParcelFarm.farm_level(next)
	if g.has("min_level") and level < int(g.min_level): return {"code": "CONDITION_NOT_MET", "detail": {"level": level, "min_level": int(g.min_level)}}
	# SEN-C-775 (R40): tackle by Fishing level.
	if g.has("fishing"):
		var have := Skills.level(rule_set, next, "fishing")
		if have < int(g.fishing): return {"code": "SKILL_LOW", "detail": {"skill": "fishing", "level": have, "need": int(g.fishing)}}
	if g.has("max_owned") and int(next.bag.get(item, 0)) + n > int(g.max_owned):
		return {"code": "ALREADY_OWNED", "detail": {"item": item, "max": int(g.max_owned)}}
	if g.has("daily"):
		var fs := fishing_of(next.get("fishing"))
		var day := ParcelFarm.day_key(rule_set, now)
		if fs.bought.day != day: fs.bought = {"day": day, "counts": {}}
		var had := int(fs.bought.counts.get(item, 0))
		if had + n > int(g.daily): return {"code": "DAILY_LIMIT", "detail": {"item": item, "limit": int(g.daily), "bought": had}}
		fs.bought.counts[item] = had + n
		next.fishing = fs
	return {"code": "", "detail": {}}

## How many of `item` can be bought now: the daily cap left, the one rod; -1 without a limit. Jasmine's keys read it.
static func can_buy(rule_set: Dictionary, state: Dictionary, item: String, now: int) -> int:
	var g: Dictionary = rule_set.get("fishing", {}).get("goods", {}).get(item, {})
	if g.is_empty(): return -1
	if g.has("min_level") and ParcelFarm.farm_level(state) < int(g.min_level): return 0
	if g.has("fishing") and Skills.level(rule_set, state, "fishing") < int(g.fishing): return 0
	var left := -1
	if g.has("max_owned"): left = maxi(0, int(g.max_owned) - int(state.get("bag", {}).get(item, 0)))
	if g.has("daily"):
		var fs := fishing_of(state.get("fishing"))
		var had := int(fs.bought.counts.get(item, 0)) if fs.bought.day == ParcelFarm.day_key(rule_set, now) else 0
		var day_left := maxi(0, int(g.daily) - had)
		left = day_left if left < 0 else mini(left, day_left)
	return left
