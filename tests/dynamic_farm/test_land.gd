extends SceneTree
## SEN-C-776 (final plan SEN-C-748 §9–10, R28–R31): the client copy of the land and the building prices against the server's
## numbers (server/test/parcels/buildings_land.test.ts holds the same): the land's cap by core cells, the steps scaled to it,
## a parcel's land from its steps, NO_LAND past it on tilling and building, expand_land at Scott's in order and from its level,
## ×1.25 a building more on the parcel (.5 up) and a fifth of building it again back on demolishing.
## SEN-C-793 (R29, R31): the land's rectangles (ParcelLand.zone, the server's landZone: the same cases as
## buildings_land.test.ts), tilling and building refused outside them (ParcelSpace OUTSIDE_LAND, FarmBuilding), and the
## parcel card's "up to N tiles" (DynamicFarmMap.land_line) as the server's cap. test_server_geometry.gd holds zone_of to the
## server's rectangles on the real parcels. SEN-C-779: a bought parcel's land is one base of its cells.
##   godot --headless --path . --script res://tests/dynamic_farm/test_land.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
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
	_zone()
	_outside_land()
	_card_line()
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
	# SEN-C-800: demolished by the edit mode's Save. SEN-C-775: a barn comes empty; SEN-C-816: one with a cow is demolished
	# too, the cow into the bag.
	var emptied: Dictionary = two.state
	var cowed: Dictionary = two.state.duplicate(true)
	for b: Dictionary in cowed.buildings: b.animals = ["cow"]
	var with_cows := ParcelFarm.apply(rules, cowed, [{"type": "save_layout", "moves": [], "demolish": [1]}], T0)
	_check(with_cows.ok and with_cows.state.get("bag_animals", {}) == {"barn": ["cow"]}, "a barn with its cow is demolished, the cow into the bag: %s"
		% [with_cows.get("state", {}).get("bag_animals", with_cows.get("code"))])
	var gone := ParcelFarm.apply(rules, emptied, [{"type": "save_layout", "moves": [], "demolish": [1]}], T0)
	_check(gone.ok and gone.state.coins == two.state.coins + 150 and gone.state.bag.wood == two.state.bag.wood + 5,
		"demolishing one of two: a fifth of the 2nd's price back (150 coins, 5 Timber)")

## A grid of `size` every cell farmable but `holes`.
static func _open(size: Vector2i, holes := {}) -> Dictionary:
	var out := {}
	for y in size.y:
		for x in size.x:
			if not holes.has(Vector2i(x, y)): out[Vector2i(x, y)] = true
	return out

func _zone() -> void:
	var land: Dictionary = ParcelFarm.rules().land
	_check(land.depth == 6, "the rules' land: steps 6 deep")
	# The server's cases (buildings_land.test.ts): 11×11 round the spawn's cell, then a step against it, the box kept square.
	var zone := Land.zone(Vector2i(30, 30), _open(Vector2i(30, 30)), Vector2i(10, 10), [120, 30, 40], 6)
	_check(zone.size() == 3 and zone[0] == Rect2i(5, 5, 11, 11) and zone[1] == Rect2i(16, 8, 6, 5),
		"an open yard: 11×11 round the spawn, then 6 deep beside it (%s)" % [zone])
	_check(zone[2].size.x == 6 or zone[2].size.y == 6, "every step 6 deep (%s)" % zone[2])
	var strip := Land.zone(Vector2i(80, 3), _open(Vector2i(80, 3)), Vector2i(2, 1), [120, 15], 6)
	_check(strip == [Rect2i(0, 0, 40, 3), Rect2i(40, 0, 6, 3)], "a strip 3 tall: the land runs along it (%s)" % [strip])
	_check(Land.zone(Vector2i(10, 10), {}, Vector2i(5, 5), [120], 6).is_empty(), "nothing farmable: no land")
	# The spawn's own cell (on the path) is not farmable: the base starts beside it.
	var spawn_hole := Land.zone(Vector2i(30, 30), _open(Vector2i(30, 30), {Vector2i(10, 10): true}), Vector2i(10, 10), [120], 6)
	_check(spawn_hole[0].has_point(Vector2i(10, 10)), "the base still covers the spawn's cell, round it")
	var all := Land.zone(Vector2i(40, 40), _open(Vector2i(40, 40)), Vector2i(15, 15), Land.targets(land, 300, 7), 6)
	var cells := 0
	for r: Rect2i in all: cells += r.get_area()
	_check(all.size() == 8 and cells >= 300 and cells < 320, "every step bought on a median parcel: 300 and a few to spare (%d)" % cells)
	for i in range(1, all.size()):
		for j in i:
			_check(not (all[i] as Rect2i).intersects(all[j]), "step rectangles do not overlap (%d, %d)" % [i, j])
	# SEN-C-779: a bought second or third parcel is open whole: one base holding its cells (buildings_land.test.ts).
	var data := {"ok": true, "cells": [], "grid_size": Vector2i(40, 40), "spawn": Vector2i(15, 15), "counts": {"core": 1600}}
	for cell: Vector2i in _open(Vector2i(40, 40)): data.cells.append({"x": cell.x, "y": cell.y, "zone": "core"})
	var bought := Land.zone_of(land, data, {}, {"bought": {"nth": 1, "cells": 260}})
	var area := 0
	for r: Rect2i in bought: area += r.get_area()
	_check(bought.size() == 1 and area >= 260 and area < 280 and bought == Land.zone(Vector2i(40, 40), _open(Vector2i(40, 40)), Vector2i(15, 15), [260], 6),
		"a bought parcel: one base of its cells, no steps (%s)" % [bought])
	_check(Land.zone_of(land, data, {}, {}).size() == 1 and (Land.zone_of(land, data, {}, {})[0] as Rect2i).get_area() < 260,
		"the first parcel with no steps: the start only")

func _outside_land() -> void:
	var data := {"ok": true, "by_cell": {}, "spawn": Vector2i(9, 9), "capabilities": {"core": {"till": true}, "extension": {"till": false}}}
	for cell in _open(Vector2i(10, 10)): data.by_cell[cell] = {"zone": "core"}
	var state := {"buildings": []}
	_check(Space.till_refusal(data, {}, state, Vector2i(8, 8)) == "", "no land drawn (a preview, a visit): no more checks")
	data["land_zone"] = {Vector2i(1, 1): true, Vector2i(2, 1): true, Vector2i(1, 2): true, Vector2i(2, 2): true}
	_check(Space.till_refusal(data, {}, state, Vector2i(1, 1)) == "" and Space.till_refusal(data, {}, state, Vector2i(8, 8)) == Space.OUTSIDE_LAND,
		"tilling: inside the land, not outside it")
	_check(Building.reason(data, Vector2i(1, 1), Vector2i(2, 2), 0, {}, {}, {}) in ["", Building.PATH] \
		and Building.reason(data, Vector2i(2, 2), Vector2i(2, 2), 0, {}, {}, {}) == Building.OUTSIDE_LAND,
		"building: the footprint inside the land, not reaching out of it")
	# The server's refusals' toasts: the first parcel points to Scott's; a bought one never grows (SEN-C-779, PM C-779#162).
	var Farming: GDScript = load("res://scenes/dynamic_farm/parcel_farming.gd")
	var bought := {"bought": {"nth": 1, "cells": 200}}
	_check(Farming.land_toast("NO_LAND", {}) == "Land full · Expand at Scott's" and Farming.land_toast("OUTSIDE_LAND", {}) == "Outside land · Expand at Scott's"
		and Farming.land_toast("NO_LAND", bought) == "Land full" and Farming.land_toast("OUTSIDE_LAND", bought) == "Outside land",
		"land toasts: Scott's on the first parcel only")

func _card_line() -> void:
	var Map: GDScript = load("res://scenes/dynamic_farm/dynamic_farm_map.gd")
	_check(Map.land_line(717) == "Land up to 300 tiles" and Map.land_line(2137) == "Land up to 600 tiles"
		and Map.land_line(455) == "Land up to 240 tiles" and Map.land_line(0) == "",
		"the parcel card: the server's cap, no comparison (%s)" % Map.land_line(1141))
