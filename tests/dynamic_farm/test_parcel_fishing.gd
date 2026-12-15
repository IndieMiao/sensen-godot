extends SceneTree
## Aquatic Park fishing (C-232, 0.4.7): the client copy of the rules against the server on the shared cases
## (fixtures/fishing_cases.json, also run by server/test/parcels/fishing.test.ts): the Starter Rod on the first pier
## visit, casting (5 Energy; the server's tier, seed and bite), the reel replayed step for step (the same bar, fish and
## progress after every 40th step), landed / got away / refused traces, the line in before the bite, the tackle limits
## at Jasmine's and fish sales; the shipped numbers (SEN-C-223 §6, SEN-Q-342); the save's `fishing` read back.
## C-252 (SEN-Q-375): the first two bites land whatever the trace and the newbie period gives a lost fish's 5 back (in the
## shared cases); here the count, a sure reel's floor and missing step limit, and `bites` read from an older save.
## C-310 (SEN-C-306 §5, SEN-Q-468): fourteen fish in four tiers, the fish that need a better rod or a bait, the tier rolls
## per rod and bait as the server's, and a cast never biting a fish it cannot catch.
## SEN-C-796 (R40 / R50, C-748 final §12): the ten spots' table, where one stands deciding the spot, what a locked spot lacks, and
## malformed spots refused as the server refuses them (the casts, catches and coins per cast are in the shared cases).
## SEN-C-846 (R20, SEN-Q-1401 A): the pearl rod's coin_bonus, each spot's coins per cast × 1.3 as the server's (the catches with it
## are in the shared cases), and a malformed coin_bonus refused as the server refuses it.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_fishing.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
## Loaded at run time: it uses autoloads (Localization, Avatar), which a preload here would compile before (as test_crops.gd).
var ParcelItems: GDScript
const CASES := "res://tests/dynamic_farm/fixtures/fishing_cases.json"
## C-297: a spot on the pier one fishes from (the shared cases stand here too); SEN-C-796: on the Dock (Fishing 1).
const SPOT := [2.21, 6.3]
const PIER_SCENE := "res://scenes/aquatic_park/aquatic_park_pier.tscn"
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	ParcelItems = load("res://modules/dynamic_farm/parcel_items.gd")
	_rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_check(shared is Dictionary and shared.cases.size() >= 40 and shared.reels.size() >= 150, "the shared fixture reads")
	if shared is Dictionary:
		_cases(shared)
		_reels(shared)
	_saves()
	_newbie()
	_hidden_line()
	_pier()
	_spots()
	_pearl_rod()
	print("PARCEL_FISHING checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _rules() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	_check(f.fish == {"fish_crucian": 1, "fish_carp": 1, "fish_mullet": 1, "fish_perch": 2, "fish_bass": 2, "fish_mackerel": 2,
		"fish_trout": 2, "fish_arctic_char": 2, "fish_seabass": 3, "fish_koi": 3, "fish_catfish": 3, "fish_sturgeon": 4, "fish_eel": 4,
		"fish_salmon": 4}, "fourteen fish in four tiers")
	# SEN-C-775 (R40): the level-5-and-up fish (mackerel, trout, Arctic char, sea bass) need the Carbon Rod too.
	_check(f.fish_weights == {"fish_seabass": 2} and f.fish_needs == {"fish_mackerel": {"rod": "rod_carbon"}, "fish_trout": {"rod": "rod_carbon"},
		"fish_arctic_char": {"rod": "rod_carbon"}, "fish_seabass": {"rod": "rod_carbon"}, "fish_koi": {"rod": "rod_reed"},
		"fish_catfish": {"bait": "bait_worm"}, "fish_sturgeon": {"rod": "rod_carbon"}, "fish_eel": {"rod": "rod_carbon", "bait": "bait_worm"},
		"fish_salmon": {"rod": "rod_carbon", "bait": "bait_lure"}}, "C-310: Sea Bass weighs 2 in its tier; nine fish need a rod or a bait (SEN-C-775)")
	_check(f.weights == [60, 30, 10, 4] and f.cast_energy == 5 and f.refund_fail == 3 and f.starter_rod == "rod_starter", "60/30/10, 5 Energy, 3 back")
	_check(f.rods.map(func(r): return r.id) == ["rod_starter", "rod_reed", "rod_carbon"] and is_equal_approx(float(f.rods[2].loss_mult), 0.9),
		"three rods, the Carbon Rod loses 10 % less")
	_check(f.goods.rod_carbon == {"max_owned": 1, "fishing": 5} and f.goods.rod_reed == {"max_owned": 1, "fishing": 11}
		and f.goods.bait_worm == {"daily": 30, "fishing": 13} and f.goods.bait_lure == {"daily": 10, "fishing": 3},
		"the tackle limits, by Fishing level (SEN-C-775)")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad: Dictionary = raw.duplicate(true)
	bad.fishing.fish["fish_unknown"] = 1
	_check(ParcelFarm.parse_rules(bad).is_empty(), "a fish without a price is refused, as the server refuses it")
	bad = raw.duplicate(true)
	bad.fishing.refund_fail = 6
	_check(ParcelFarm.parse_rules(bad).is_empty(), "more back than a cast costs is refused")
	bad = raw.duplicate(true)
	bad.fishing.fish_needs.fish_koi = {"rod": "rod_gold"}
	_check(ParcelFarm.parse_rules(bad).is_empty(), "a condition naming no rod is refused")
	bad = raw.duplicate(true)
	bad.fishing.fish_needs.fish_koi = {"rod": "rod_reed", "time": "night"}
	_check(ParcelFarm.parse_rules(bad).is_empty(), "a condition the rules do not know is refused")
	bad = raw.duplicate(true)
	for id in bad.fishing.fish: bad.fishing.fish_needs[id] = {"rod": "rod_reed"}
	_check(ParcelFarm.parse_rules(bad).is_empty(), "a Starter Rod with nothing to catch is refused")
	# C-310: the new fish keep P0's names and icons (assets/p0/icons/fish_*.svg), the player-visible words listed in the delivery.
	var names := {"fish_trout": "Rainbow Trout", "fish_arctic_char": "Arctic Char", "fish_koi": "Golden Koi", "fish_catfish": "Catfish",
		"fish_sturgeon": "Silver Sturgeon", "fish_eel": "River Eel", "fish_salmon": "Atlantic Salmon"}
	for id: String in names:
		_check(ParcelItems.name_of(id) == names[id] and ParcelItems.icon_of(id) != null, "%s: %s with P0's icon (%s)" % [id, names[id], ParcelItems.name_of(id)])
	for rod in ["rod_starter", "rod_reed", "rod_carbon"]:
		for bait in [null, "bait_worm", "bait_lure"]:
			var bites := {}
			for i in 600:
				var seed_value := Fishing.cast_seed("p-1", i, i)
				bites[Fishing.pick_fish(f, seed_value, Fishing.roll_rarity(f, seed_value, bait, rod), rod, bait)] = true
			_check(bites.keys().all(func(id): return Fishing.catchable(f, id, rod, bait)), "%s %s: only fish it can catch bite" % [rod, bait])
			_check(bites.has("fish_sturgeon") == (rod == "rod_carbon") and bites.has("fish_koi") == (rod != "rod_starter")
				and bites.has("fish_catfish") == (bait == "bait_worm") and bites.has("fish_eel") == (rod == "rod_carbon" and bait == "bait_worm")
				and bites.has("fish_salmon") == (rod == "rod_carbon" and bait == "bait_lure"), "%s %s: the gated fish as the table says" % [rod, bait])
	bad = raw.duplicate(true)
	bad.erase("fishing")
	# SEN-C-754: a farm level's "any fish" needs fishing rules; without fishing the levels name no fish.
	for l: Dictionary in bad.farm_levels: l.items.erase(ParcelFarm.FISH_ANY)
	var none := ParcelFarm.parse_rules(bad)
	_check(not none.is_empty() and none.fishing.is_empty(), "rules without fishing still read")
	var r := ParcelFarm.apply(none, ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": 0}),
		[{"type": "visit_pier"}], 1000)
	_check(not r.ok and r.code == "NO_FISHING", "… and cannot fish")

func _cases(shared: Dictionary) -> void:
	var rules := ParcelFarm.rules()
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), str(shared.parcel_id))
		var got := {"ok": true, "bag": r.state.bag, "energy": r.state.energy, "coins": r.state.coins, "fishing": r.state.get("fishing")} \
			if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "case '%s': the input save is untouched" % c.name)

## Every reel: the outcome and step count exactly, bar / fish / progress after every 40th step as the server computed them
## (to 1e-12: the fixture's decimals are read back by Godot's JSON).
func _reels(shared: Dictionary) -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	var same := 0
	for r: Dictionary in shared.reels:
		var tier := Fishing.reel_tier(f, int(r.rarity), Fishing.rod_of(f, str(r.rod)))
		var s := Fishing.initial(f, int(r.seed))
		var marks := []
		for bit in str(r.inputs):
			Fishing.step(f, s, bit == "1", tier)
			if int(s.step) % 40 == 0 or s.outcome != "playing": marks.append([int(s.step), float(s.bar), float(s.fish), float(s.progress)])
		var exact: bool = marks.size() == r.marks.size()
		for i in mini(marks.size(), r.marks.size()):
			var want: Array = r.marks[i]
			# Godot's JSON reads a decimal to within an ulp or so, not always the server's exact double: 1e-12 apart at most.
			exact = exact and marks[i][0] == int(want[0]) and absf(marks[i][1] - float(want[1])) < 1e-12 \
				and absf(marks[i][2] - float(want[2])) < 1e-12 and absf(marks[i][3] - float(want[3])) < 1e-12
		var replayed := Fishing.replay(f, int(r.seed), tier, str(r.inputs))
		if exact and not replayed.is_empty() and replayed.outcome == r.outcome: same += 1
		else: _check(false, "reel %d %s %s %s: %s, server %s" % [int(r.seed), r.rarity, r.rod, r.kind, JSON.stringify(marks.slice(-1)), JSON.stringify(r.marks.slice(-1))])
	_check(same == shared.reels.size(), "%d of %d reels replay step for step" % [same, shared.reels.size()])
	var rolled := 0
	for x: Dictionary in shared.rolls:
		for rod: Dictionary in f.rods:
			var want: Dictionary = x[rod.id]
			if Fishing.roll_rarity(f, int(x.seed), null, rod.id) == int(want.none) and Fishing.roll_rarity(f, int(x.seed), "bait_worm", rod.id) == int(want.bait_worm) \
					and Fishing.roll_rarity(f, int(x.seed), "bait_lure", rod.id) == int(want.bait_lure):
				rolled += 1
	_check(rolled == shared.rolls.size() * f.rods.size(), "%d of %d tier rolls as the server's" % [rolled, shared.rolls.size() * f.rods.size()])
	# SEN-C-775: the rolls and Fine picks with the Fishing-level gate.
	var levels: Dictionary = ParcelFarm.rules().skills.fishing.fish
	var gated := 0
	var picked := 0
	for x: Dictionary in shared.gated_rolls:
		for top in [1, 3, 5, 9, 13]:
			var gate := {"levels": levels, "top": top}
			for rod: Dictionary in f.rods:
				var want: Dictionary = x["fishing_%d" % top][rod.id]
				if Fishing.roll_rarity(f, int(x.seed), null, rod.id, gate) == int(want.none) \
						and Fishing.roll_rarity(f, int(x.seed), "bait_worm", rod.id, gate) == int(want.bait_worm) \
						and Fishing.roll_rarity(f, int(x.seed), "bait_lure", rod.id, gate) == int(want.bait_lure):
					gated += 1
		for top in [3, 5, 9]:
			if Fishing.pick_fish(f, int(x.seed), 2, "rod_carbon", null, {"levels": levels, "top": top}) == str(x.picks["fishing_%d" % top]): picked += 1
	_check(gated == shared.gated_rolls.size() * 5 * f.rods.size() and picked == shared.gated_rolls.size() * 3,
		"%d / %d gated rolls and %d / %d picks as the server's" % [gated, shared.gated_rolls.size() * 5 * f.rods.size(), picked, shared.gated_rolls.size() * 3])

## The save's fishing reads back as written; an older save has none and gains none from reading.
func _saves() -> void:
	var rules := ParcelFarm.rules()
	# SEN-C-754 (R6): Fishing opens at farm Lv2.
	var old := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"rod_starter": 1}, "welcomed_at": 0, "level": 2})
	_check(not old.has("fishing"), "an older save has no fishing")
	var r := ParcelFarm.apply(rules, old, [{"type": "cast_line", "bait": null, "spot": SPOT}], 5000, "p-1")
	_check(r.ok and r.state.fishing.cast is Dictionary, "it casts")
	var reread := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(r.state)))
	_check(JSON.stringify(_ints(reread.fishing), "", true) == JSON.stringify(_ints(r.state.fishing), "", true), "the line in the water reads back")
	var junk := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": 0,
		"fishing": {"cast": {"at": "x"}, "casts": -1, "caught": {"fish_carp": 0}}})
	_check(junk.fishing.cast == null and junk.fishing.casts == 0 and junk.fishing.caught.is_empty(), "malformed parts are left out")
	var view := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"bait_worm": 3}, "welcomed_at": 0,
		"level": 4, "fishing": {"bought": {"day": ParcelFarm.day_key(rules, 5000), "counts": {"bait_worm": 28}}},
		"skills": {"xp": {"fishing": int(rules.skills.list.fishing.xp[11])}, "firsts": []}})
	_check(Fishing.can_buy(rules, view, "bait_worm", 5000) == 2 and Fishing.can_buy(rules, view, "bait_lure", 5000) == 10
		and Fishing.can_buy(rules, view, "rod_reed", 5000) == 1 and Fishing.can_buy(rules, view, "seed_carrot", 5000) == -1,
		"what is left to buy today")
	var low := view.duplicate(true)
	low.skills.xp.fishing = int(rules.skills.list.fishing.xp[2])
	_check(Fishing.can_buy(rules, low, "bait_worm", 5000) == 0 and Fishing.can_buy(rules, low, "rod_carbon", 5000) == 0
		and Fishing.can_buy(rules, low, "bait_lure", 5000) == 10, "SEN-C-775: at Fishing 4 no Worms or Carbon Rod, Spinners yes")

## C-252: two sure bites (P0 SURE_BITES); a sure reel (this device only) never drops below FishingModel.SURE_FLOOR and
## never runs out of steps; a save without `bites` counts its casts, less the line in the water.
func _newbie() -> void:
	var rules := ParcelFarm.rules()
	var f: Dictionary = rules.fishing
	_check(int(f.sure_bites) == 2, "two sure bites, as P0")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	for v in [-1, 1.5, "2"]:
		var bad: Dictionary = raw.duplicate(true)
		bad.fishing.sure_bites = v
		_check(ParcelFarm.parse_rules(bad).is_empty(), "sure_bites %s is refused, as the server refuses it" % JSON.stringify(v))
	var without: Dictionary = raw.duplicate(true)
	without.fishing.erase("sure_bites")
	_check(int(ParcelFarm.parse_rules(without).fishing.sure_bites) == 0, "without the count there are no sure bites")
	_check(Fishing.sure_bite(f, {"bites": 0}) and Fishing.sure_bite(f, {"bites": 1}) and not Fishing.sure_bite(f, {"bites": 2}),
		"bites 0 and 1 are sure, the third is not")
	var tier := Fishing.reel_tier(f, 3, Fishing.rod_of(f, "rod_starter"))
	var plain := Fishing.initial(f, 12345)
	while plain.outcome == "playing": Fishing.step(f, plain, false, tier)
	_check(plain.outcome == "escaped" and int(plain.step) < int(f.reel.max_steps), "an idle reel gets away")
	var sure_tier := tier.duplicate()
	sure_tier["sure"] = true
	var sure := Fishing.initial(f, 12345)
	var low := 1.0
	for i in int(f.reel.max_steps) + 200:
		Fishing.step(f, sure, false, sure_tier)
		low = minf(low, float(sure.progress))
	_check(sure.outcome == "playing" and is_equal_approx(low, FishingModel.SURE_FLOOR) and int(sure.step) == int(f.reel.max_steps) + 200,
		"a sure reel let go stays at %.2f and goes on past the step limit (%s, %.3f)" % [FishingModel.SURE_FLOOR, sure.outcome, low])
	while sure.outcome == "playing": Fishing.step(f, sure, float(sure.fish) > float(sure.bar), sure_tier)
	_check(sure.outcome == "caught", "… and is still caught by playing it")
	var old := {"cast": null, "casts": 3, "caught": {}, "gifted_at": 0, "bought": {"day": null, "counts": {}}, "last": null}
	_check(int(Fishing.fishing_of(old).bites) == 3, "a save without bites counts its casts")
	old.casts = 1
	old.cast = {"at": 0, "bite_at": 2000, "hook_ms": 2200, "rarity": 1, "seed": 7, "bait": null, "rod": "rod_starter"}
	_check(int(Fishing.fishing_of(old).bites) == 0, "… less the line still in the water")
	old["bites"] = 1
	_check(int(Fishing.fishing_of(old).bites) == 1, "a written count reads back")
	old["bites"] = -1
	_check(int(Fishing.fishing_of(old).bites) == 0, "a malformed count falls back to the casts")

## C-241: before the bite the save the client is given holds the cast without its tier and seed (server castView); the
## client reads such a cast as a line in the water, not yet shown; from the bite on it is the cast as saved. The local
## stand-in answers the same way, and its line in before the bite still gives all 5 back.
func _hidden_line() -> void:
	var rules := ParcelFarm.rules()
	var farm := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"rod_starter": 1, "bait_worm": 1},
		"welcomed_at": 0, "level": 2})   # SEN-C-754 (R6): Fishing opens at farm Lv2
	var r := ParcelFarm.apply(rules, farm, [{"type": "cast_line", "bait": "bait_worm", "spot": SPOT}], 5000, "p-1")
	var saved: Dictionary = r.state.fishing
	var bite := int(saved.cast.bite_at)
	_check(Fishing.shown(saved.cast), "the saved cast has its tier and seed")
	for at in [5000, bite - 1]:
		var seen: Dictionary = Fishing.cast_view(saved, at)
		_check(not seen.cast.has("rarity") and not seen.cast.has("seed") and seen.cast.size() == 7 and seen.cast.site == "dock" and int(seen.cast.bite_at) == bite,
			"at %d (bite %d) the client's cast has no tier and no seed (%s)" % [at, bite, JSON.stringify(seen.cast)])
		_check(Fishing.shown(saved.cast) and int(saved.casts) == int(seen.casts), "… the save itself keeps them")
		var read := Fishing.fishing_of(seen)
		_check(read.cast is Dictionary and not Fishing.shown(read.cast) and int(read.cast.bite_at) == bite and read.cast.bait == "bait_worm",
			"… and it reads as a line in the water, not yet shown")
		_check(not Fishing.shown(ParcelFarm.view(rules, r.state, at).fishing.cast), "… the client view hides it too (farmView)")
	_check(Fishing.cast_view(saved, bite) == saved and Fishing.shown(ParcelFarm.view(rules, r.state, bite).fishing.cast), "from the bite on it shows")
	var half: Dictionary = saved.duplicate(true)
	half.cast.erase("seed")
	_check(Fishing.fishing_of(half).cast == null, "a cast with a tier but no seed is malformed")
	# The stand-in answers a cast with the line hidden; a read at the bite shows it; a line in before the bite: all 5 back.
	# C-672: a folder per process (the project's checkouts on a machine share user://), removed at the end.
	var dir := "user://test_parcel_fishing_hidden_%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	var store := LocalStore.new("p-1", dir)
	var clock := [5000]
	store.now_ms = func() -> int: return clock[0]
	store._save(farm, 1)
	var cast: Dictionary = store.send(1, [{"type": "cast_line", "bait": "bait_worm", "spot": SPOT}])
	var line = Fishing.fishing_of(cast.get("farm", {}).get("fishing")).cast
	_check(cast.ok and line is Dictionary and not Fishing.shown(line), "the stand-in's cast answer hides the tier and the seed")
	clock[0] = int(line.bite_at) - 1
	_check(not Fishing.shown(Fishing.fishing_of(store.read().farm.fishing).cast), "a read before the bite still hides them")
	var energy := int(cast.farm.energy.value)
	var back: Dictionary = store.send(2, [{"type": "cancel_line"}])
	_check(back.ok and back.farm.fishing.last.result == "cancelled" and int(back.farm.fishing.last.refund) == 5
		and int(back.farm.energy.value) == energy + 5 and int(back.farm.bag.get("bait_worm", 0)) == 1, "a line in before the bite: 5 back, bait kept")
	var cast_at: int = clock[0]
	store.send(3, [{"type": "cast_line", "bait": null, "spot": SPOT}])
	clock[0] = int(store.read().farm.fishing.cast.bite_at)
	var shown = Fishing.fishing_of(store.read().farm.fishing).cast
	_check(Fishing.shown(shown) and int(shown.seed) == Fishing.cast_seed("p-1", cast_at, 1), "a read at the bite shows the tier and the seed")
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)

## C-297: the rules' pier is the model's (SEN-C-233's walk_polygon and water_polygon, read by parcel_pier.gd), so the
## server checks a spot on the deck the player walks; within reach_m of the water fishes, any edge alike; a malformed pier is
## refused as the server refuses it; a cast names a well-formed spot or none.
func _pier() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	var pier: Dictionary = f.get("pier", {})
	_check(not pier.is_empty() and is_equal_approx(float(pier.reach_m), 1.0) and is_equal_approx(float(pier.tap_weight), 0.5)
		and pier.require_spot == true and not pier.has("spacing_m"),
		"the pier: 1 m from the water fishes, tap weight 0.5, a spot required, no gap between players (SEN-Q-465)")
	if ResourceLoader.exists(PIER_SCENE):
		var model: Node3D = (load(PIER_SCENE) as PackedScene).instantiate()
		for key in ["walk_polygon", "water_polygon"]:
			var meta: PackedVector2Array = model.get_meta(key)
			var rule: Array = pier[key]
			var same := meta.size() == rule.size()
			for i in mini(meta.size(), rule.size()):
				same = same and absf(meta[i].x - float(rule[i][0])) < 1e-4 and absf(meta[i].y - float(rule[i][1])) < 1e-4
			_check(same, "the rules' %s is the pier model's (%d points)" % [key, rule.size()])
		model.free()
	_check(Fishing.fishable_spot(pier, 14.23, 2.75) and Fishing.fishable_spot(pier, 5.0, 2.4) and Fishing.fishable_spot(pier, 1.9, 8.0),
		"the belvedere's edge, the arm's and the steps' fish")
	_check(not Fishing.fishable_spot(pier, 14.0, 0.0) and not Fishing.fishable_spot(pier, 0.0, 10.0) and not Fishing.fishable_spot(pier, 14.0, 3.5),
		"the belvedere's middle, the land and over the rail do not")
	_check(is_equal_approx(Fishing.edge_distance(14.0, 0.0, pier.water_polygon), 3.5824705442783413), "the distance to the water is the server's")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	for patch in [{"reach_m": 0}, {"require_spot": 1}, {"walk_polygon": [[0, 0], [1, 1]]}, {"water_polygon": [[0, 0], [1, 1], [2, "x"]]}]:
		var bad: Dictionary = raw.duplicate(true)
		bad.fishing.pier.merge(patch, true)
		_check(ParcelFarm.parse_rules(bad).is_empty(), "pier %s is refused, as the server refuses it" % JSON.stringify(patch))
	for spot in [[1], [1, 2, 3], ["1", 2], [1, 1e6]]:
		_check(not Fishing.schema({"type": "cast_line", "bait": null, "spot": spot}), "spot %s is not well formed" % JSON.stringify(spot))
	_check(Fishing.schema({"type": "cast_line", "bait": null, "spot": SPOT}) and Fishing.schema({"type": "cast_line", "bait": null}), "a spot, or none, is")

func _spots() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	var table := []
	for sp: Dictionary in f.get("spots", []): table.append([sp.id, sp.fishing, sp.coins, sp.get("rod")])
	_check(table == [["dock", 1, 1.0, null], ["spinner_point", 3, 1.05, null], ["mackerel_run", 5, 1.1, "rod_carbon"],
		["deep_water", 7, 1.15, "rod_carbon"], ["night_rail", 9, 1.2, "rod_carbon"], ["reed_corner", 11, 1.25, "rod_carbon"],
		["worm_bank", 13, 1.3, "rod_carbon"], ["deep_channel", 15, 1.35, "rod_carbon"], ["eel_rocks", 17, 1.4, "rod_carbon"],
		["salmon_point", 19, 1.45, "rod_carbon"]], "SEN-C-796: ten spots at Fishing 1 … 19, ×1 … ×1.45, the Carbon Rod from Lv5")
	# A point on the fishing edge in each spot (the shared cases' AT), the Dock's the shared SPOT.
	var at := {"dock": [2.21, 6.3], "spinner_point": [-1.52, 5.75], "mackerel_run": [4.55, 2.74], "deep_water": [1.0, 0.93],
		"night_rail": [8.43, 0.98], "reed_corner": [5.49, -2.14], "worm_bank": [12.27, 2.12], "deep_channel": [10.89, -2.77],
		"eel_rocks": [16.22, 1.88], "salmon_point": [16.06, -2.49]}
	for id in at:
		_check(Fishing.spot_at(f, at[id]).id == id and Fishing.fishable_spot(f.pier, at[id][0], at[id][1]), "standing at %s is %s" % [JSON.stringify(at[id]), id])
	_check(Fishing.spot_at(f, null).id == "dock" and Fishing.spot_at(f, [40.0, 40.0]).id == "dock", "no position, or outside every spot, is the Dock")
	var deep := Fishing.spot_of(f, "deep_water")
	_check(Fishing.spot_lack(f, deep, 6, "rod_carbon") == {"need": 7} and Fishing.spot_lack(f, deep, 7, "rod_reed") == {"rod": "rod_carbon"}
		and Fishing.spot_lack(f, deep, 7, "rod_carbon").is_empty() and Fishing.spot_lack(f, Fishing.spot_of(f, "spinner_point"), 3, "rod_starter").is_empty(),
		"Deep Water needs Fishing 7 and the Carbon Rod; Spinner Point any rod at 3")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var patches := [func(sp: Array): sp[0].fishing = 2, func(sp: Array): sp[3].fishing = 5, func(sp: Array): sp[1].id = "dock",
		func(sp: Array): sp[2].coins = 0.9, func(sp: Array): sp[2].rod = "rod_gold", func(sp: Array): sp[2].zone = [[0, 0], [1, 1]],
		func(sp: Array): sp[2].extra = 1]
	for i in patches.size():
		var bad: Dictionary = raw.duplicate(true)
		patches[i].call(bad.fishing.spots)
		_check(ParcelFarm.parse_rules(bad).is_empty(), "malformed spots (%d) are refused, as the server refuses them" % i)

## SEN-C-846: the pearl rod multiplies each spot's coins per cast by 1.3 while in the bag; it is not a rod one casts with.
func _pearl_rod() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	_check(f.get("coin_bonus") == [{"item": "rod_pearl", "percent": 30}] and Fishing._rod_index(f, "rod_pearl") < 0,
		"the pearl rod: coins per cast +30 %, not in the rods")
	var same := true
	for sp: Dictionary in f.spots:
		same = same and Fishing.cast_coins(f, {"rod_pearl": 1}, float(sp.coins)) == float(sp.coins) * 130.0 / 100.0 \
			and Fishing.cast_coins(f, {"rod_carbon": 1}, float(sp.coins)) == float(sp.coins)
	_check(same, "each spot's coins per cast × 1.3 with it, the spot's own without (the server's castCoins, to the bit)")
	_check([1.0, 1.2, 1.45].map(func(x): return roundi(Fishing.cast_coins(f, {"rod_pearl": 1}, x) * 1000.0)) == [1300, 1560, 1885],
		"the Dock ×1.3, the night rail ×1.56, Salmon Point ×1.885")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	for bonus in [{"item": "rod_pearl", "percent": 30}, [{"item": "rod_pearl", "percent": 0}], [{"item": "rod_pearl", "percent": 1.5}],
			[{"item": "BAD ID", "percent": 30}], [{"item": "rod_carbon", "percent": 30}]]:
		var bad: Dictionary = raw.duplicate(true)
		bad.fishing.coin_bonus = bonus
		_check(ParcelFarm.parse_rules(bad).is_empty(), "a malformed coin_bonus %s is refused, as the server refuses it" % JSON.stringify(bonus))

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v) and absf(v) < 9.0e15: return int(v)
	if v is Array: return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out := {}
		var keys: Array = v.keys()
		keys.sort()
		for k in keys: out[k] = _ints(v[k])
		return out
	return v
