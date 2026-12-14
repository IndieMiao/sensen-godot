extends SceneTree
## SEN-C-776 (final plan SEN-C-748 §9–10, R28–R31): the client copy of the land and the building prices against the server's
## numbers (server/test/parcels/buildings_land.test.ts holds the same): the land's cap by core cells, the steps scaled to it,
## a parcel's land from its steps, NO_LAND past it on tilling and building, expand_land at Scott's in order and from its level,
## ×1.25 a building more on the parcel (.5 up) and a fifth of building it again back on demolishing.
##   godot --headless --path . --script res://tests/dynamic_farm/test_land.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
const T0 := 1795406400000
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
	_land_numbers()
	_land_commands()
	_prices()
	print("LAND_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _land_numbers() -> void:
	var land: Dictionary = ParcelFarm.rules().land
	_check(land.start == 120 and land.min == 240 and land.max == 600 and land.round_to == 10 and is_equal_approx(land.core_ratio, 0.42)
		and land.default_core == 717 and land.steps.size() == 7, "the rules' land: 120 to start, 42% of the core in 240–600, 7 steps")
	_check([455, 538, 717, 1141, 2137, 100, 9000].map(func(c): return Land.cap(land, c)) == [240, 240, 300, 480, 600, 240, 600],
		"the cap by core cells (final plan §10)")
	var cells := func(cap: int) -> Array: return Land.offers(land, cap).map(func(o): return o.cells)
	var coins := func(cap: int) -> int:
		var n := 0
		for o: Dictionary in Land.offers(land, cap): n += int(o.coins)
		return n
	_check(cells.call(240) == [20, 27, 10, 27, 10, 13, 13] and cells.call(300) == [30, 40, 15, 40, 15, 20, 20]
		and cells.call(480) == [60, 80, 30, 80, 30, 40, 40] and cells.call(600) == [80, 107, 40, 107, 40, 53, 53], "the steps scale with the cap")
	_check([240, 300, 480, 600].map(coins) == [4248, 6450, 12900, 17148], "each step's price per cell fixed (the server's numbers)")
	_check([240, 300, 370, 600].all(func(cap): return Land.area(land, cap, 7) == cap), "every step bought: the land is the cap")
	_check(Land.steps_of({"land_steps": 3}) == 3 and Land.steps_of({"land_steps": 0}) == 0 and Land.steps_of({"land_steps": 1.5}) == 0
		and Land.steps_of({}) == 0, "the save's steps: whole 1–32, else none")
	_check(Land.parse({"start": 120}) == null and Land.parse(null) == {}, "malformed land rules are refused; none are no limit")

func _land_commands() -> void:
	var rules := ParcelFarm.rules()
	var s: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	s = ParcelFarm.apply(rules, s, [{"type": "place_house", "x": 40, "y": 40}, {"type": "place_building", "building": "coop", "x": 50, "y": 40, "rotation": 0}], T0).state
	_check(ParcelFarm.land_used(s) == 44 and ParcelFarm.land_area(rules, s) == 120, "the cottage and the coop use 44 of 120")
	var tills := []
	for i in 76: tills.append({"type": "till", "cell": "%d,%d" % [i % 20, i / 20]})
	for part in [tills.slice(0, 40), tills.slice(40)]:
		s.energy = {"value": 200, "at": T0, "rested_on": null}
		var out := ParcelFarm.apply(rules, s, part, T0)
		_check(out.ok, "tilling within the land (%s)" % out.get("code", ""))
		if out.ok: s = out.state
	var full := ParcelFarm.apply(rules, s, [{"type": "till", "cell": "0,10"}], T0)
	_check(not full.ok and full.code == "NO_LAND" and full.detail == {"need": 1, "free": 0, "area": 120}, "the 121st cell: NO_LAND")
	var well := ParcelFarm.apply(rules, s.merged({"bag": {"wood": 2, "stone": 4, "hoe_starter": 1}}, true),
		[{"type": "place_building", "building": "well", "x": 0, "y": 12, "rotation": 0}], T0)
	_check(not well.ok and well.code == "NO_LAND", "a building past the land: NO_LAND")
	var lv1 := s.merged({"coins": 10000, "bag": {"wood": 500, "stone": 500, "hoe_starter": 1}}, true)
	_check(ParcelFarm.expand_refusal(rules, lv1).code == "CONDITION_NOT_MET", "expand_land waits for Lv2")
	var lv2 := lv1.merged({"level": 2}, true)
	var expanded := ParcelFarm.apply(rules, lv2, [{"type": "expand_land"}], T0)
	_check(expanded.ok and expanded.state.land_steps == 1 and expanded.state.coins == 9900 and expanded.state.bag.wood == 494
		and expanded.state.bag.stone == 496 and ParcelFarm.land_area(rules, expanded.state) == 150, "Lv2's step: +30 for 100 coins, 6 Timber, 4 Stone")
	_check(ParcelFarm.apply(rules, expanded.state, [{"type": "till", "cell": "0,10"}], T0).ok, "then the 121st cell tills")
	var top := lv2.merged({"level": 8, "land_steps": 7}, true)
	_check(ParcelFarm.expand_refusal(rules, top) == {"code": "LAND_MAX", "detail": {"area": 300}}, "every step bought: LAND_MAX")
	# The cap the server noted on entering (a small parcel: 240) sizes the steps when the scene gives no core.
	var small := lv2.merged({"land_cap": 240}, true)
	_check(ParcelFarm.next_land(rules, small).cells == 20 and ParcelFarm.land_area(rules, small, 2137) == 120
		and ParcelFarm.next_land(rules, small, 2137).cells == 80, "the noted cap sizes the steps; the scene's core cells first")

func _prices() -> void:
	var rules := ParcelFarm.rules()
	_check([0, 1, 2, 3].map(func(n): return ParcelFarm.building_price(rules, "barn", n)) == [
		{"coins": 600, "materials": {"wood": 20, "stone": 10}}, {"coins": 750, "materials": {"wood": 25, "stone": 13}},
		{"coins": 938, "materials": {"wood": 31, "stone": 16}}, {"coins": 1172, "materials": {"wood": 39, "stone": 20}}],
		"the barn's first four on one parcel (SEN-C-771 table)")
	_check(ParcelFarm.building_price(rules, "coop", 2).materials == {"wood": 13, "stone": 6}, "the 3rd coop: 13 Timber, 6 Stone (.5 up)")
	_check(ParcelFarm.building_price(rules, "well", 5).materials == {"wood": 2, "stone": 4}, "wells never rise")
	_check(ParcelFarm.demolish_refund(rules, "barn", 3) == {"coins": 188, "materials": {"wood": 6, "stone": 3}}
		and ParcelFarm.demolish_refund(rules, "well", 1) == {"coins": 0, "materials": {"stone": 1}}
		and ParcelFarm.demolish_refund(rules, "sheep_pen", 1) == {"coins": 240, "materials": {"wood": 3, "stone": 3}},
		"demolishing: a fifth of building it again, .5 up")
	var lv3: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0).merged({"level": 3, "coins": 5000,
		"bag": {"wood": 300, "stone": 300}, "land_steps": 7, "blueprints_claimed": {"barn": T0}}, true)
	var two := ParcelFarm.apply(rules, lv3, [{"type": "place_building", "building": "barn", "x": 1, "y": 20, "rotation": 0},
		{"type": "place_building", "building": "barn", "x": 15, "y": 20, "rotation": 0}], T0)
	_check(two.ok and two.state.coins == 5000 - 600 - 750 and two.state.bag.wood == 300 - 45 and two.state.bag.stone == 300 - 23,
		"two barns on one parcel: 600 + 750 coins, 20 + 25 Timber, 10 + 13 Stone")
	# SEN-C-800: demolished by the edit mode's Save; a shed with animals is not demolished yet (SEN-C-784). SEN-C-775: a barn
	# comes empty; one with a cow bought is refused.
	var emptied: Dictionary = two.state
	var cowed: Dictionary = two.state.duplicate(true)
	for b: Dictionary in cowed.buildings: b.animals = ["cow"]
	var with_cows := ParcelFarm.apply(rules, cowed, [{"type": "save_layout", "moves": [], "demolish": [1]}], T0)
	_check(not with_cows.ok and with_cows.code == "HAS_ANIMALS", "a barn with its cow is not demolished yet: %s" % [with_cows])
	var gone := ParcelFarm.apply(rules, emptied, [{"type": "save_layout", "moves": [], "demolish": [1]}], T0)
	_check(gone.ok and gone.state.coins == two.state.coins + 150 and gone.state.bag.wood == two.state.bag.wood + 5,
		"demolishing one of two: a fifth of the 2nd's price back (150 coins, 5 Timber)")
