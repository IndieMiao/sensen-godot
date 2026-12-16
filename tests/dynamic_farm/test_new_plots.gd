extends SceneTree
## SEN-C-779 (final plan SEN-C-748 §10, R31–R35): the client copy of the second and third parcel against the server's
## numbers (server/test/parcels/new_plots.test.ts holds the same): the land and price by core cells, the line's goods a
## day, a bought parcel whole from the start (no expanding, no cottage nor its Blueprints card (SEN-C-872), no weeds),
## collect_line, the request board looking at the other parcels, and the stores sending the parcel they are for.
##   godot --headless --path . --script res://tests/dynamic_farm/test_new_plots.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Plots = preload("res://modules/dynamic_farm/parcel_plots.gd")
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
const Tasks = preload("res://modules/dynamic_farm/parcel_tasks.gd")
const T0 := 1797307200000
const DAY := 86400000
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
	_numbers()
	_bought_parcel()
	_line()
	_board()
	_guide()
	await _remote_store()
	print("NEW_PLOTS_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _numbers() -> void:
	var rules := ParcelFarm.rules()
	var plots: Dictionary = rules.new_plots
	_check(plots.levels == [6, 14] and plots.prices[0].coins == 5000 and plots.prices[1].coins == 30000 and plots.line_batches == 2,
		"the rules: Lv6 and Lv14, 5,000 and 30,000 at 200 cells, two batches kept")
	_check([455, 538, 717, 1141, 2137].map(func(c): return Plots.cells(plots, c)) == [160, 160, 200, 320, 400], "the land by core cells (R31)")
	_check(Plots.per_day(rules, 1, 200, "crab_pots") == 20 and Plots.per_day(rules, 1, 200, "grape_trellis") == 3
		and Plots.per_day(rules, 2, 200, "crab_pots") == 25 and Plots.per_day(rules, 1, 160, "crab_pots") == 16
		and Plots.per_day(rules, 2, 400, "grape_trellis") == 7, "about N a day (SEN-C-815 §3, the server's numbers)")
	var days := func(line: String, nth: int, cells: int, n: int) -> Array:
		var b := {"nth": nth, "at": T0, "cells": cells, "paid": {"coins": 0, "items": {}}, "line": line, "line_at": T0,
			"carry": Plots.price(rules, line) / 2}
		var out := []
		for day in n:
			var bag := {}
			Plots.collect(rules, b, bag, int(b.line_at) + DAY)
			out.append(bag.values()[0])
		return out
	_check(days.call("crab_pots", 2, 180, 4) == [23, 22, 23, 22] and days.call("grape_trellis", 1, 200, 6) == [3, 2, 3, 3, 3, 2]
		and days.call("grape_trellis", 2, 390, 4) == [7, 6, 7, 7] and days.call("greenhouse", 1, 200, 3) == [67, 66, 67]
		and days.call("greenhouse", 2, 210, 4) == [88, 87, 88, 87], "each batch: value plus carry over the price (SEN-C-815 §3 cases)")
	_check(Plots.parse({"levels": [14, 6]}, {}) == null and Plots.parse(null, {}) == {}, "malformed new_plots are refused; none sells none")
	_check(Plots.bought_of({"nth": 1}) == {} and Plots.bought_of(_bought()).cells == 200, "the save's bought: whole or nothing")

func _bought(line_at := T0) -> Dictionary:
	return {"nth": 1, "at": T0, "cells": 200, "paid": {"coins": 5000, "items": {"wood": 40, "stone": 40}}, "line": "crab_pots", "line_at": line_at,
		"carry": 10}

func _plot() -> Dictionary:
	var rules := ParcelFarm.rules()
	var s: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	s.merge({"level": 14, "coins": 100000, "bought": _bought()}, true)
	s.bag.merge({"wood": 900, "stone": 900}, true)
	return ParcelFarm.normalize(JSON.parse_string(JSON.stringify(s)))

func _bought_parcel() -> void:
	var rules := ParcelFarm.rules()
	var s := _plot()
	_check(ParcelFarm.bought(s) and ParcelFarm.land_area(rules, s) == 200, "a bought parcel's land is whole from the start")
	_check(ParcelFarm.expand_refusal(rules, s) == {"code": "LAND_MAX", "detail": {"area": 200}}, "no expanding a bought parcel")
	var cottage := ParcelFarm.apply(rules, s, [{"type": "place_building", "building": "cottage", "x": 4, "y": 4, "rotation": 0}], T0)
	_check(not cottage.ok and cottage.code == "BUILDING_LIMIT" and cottage.detail == {"building": "cottage", "max": 0}, "no cottage on it")
	# SEN-C-872: the bag's Blueprints page leaves the cottage out there (no Place, not counted placeable); the first parcel's
	# same save without `bought` keeps its placeable cottage card.
	var Book: GDScript = load("res://scenes/dynamic_farm/blueprint_book.gd")
	var name_of := func(id: String) -> String: return id
	var icon_of := func(_id: String) -> Texture2D: return null
	var types := func(f: Dictionary) -> Array: return Book.entries_for(rules, f, name_of, icon_of).map(func(e): return e.type)
	_check(ParcelFarm.blueprint_owned(rules, s, "cottage") and not "cottage" in types.call(s) and "well" in types.call(s),
		"a bought parcel's Blueprints page has no cottage card, the well's stays: %s" % [types.call(s)])
	_check(ParcelFarm.building_cap(rules, s, "cottage", 14) == 0 and Book.level_allowing(rules, s, "cottage", 1) == 0,
		"no farm level allows a cottage on a bought parcel")
	var home := s.duplicate(true)
	home.erase("bought")
	var home_cottage: Array = Book.entries_for(rules, home, name_of, icon_of).filter(func(e): return e.type == "cottage")
	_check(home_cottage.size() == 1 and home_cottage[0].reason == "", "the first parcel still places its cottage: %s" % [home_cottage])
	_check(ParcelFarm.apply(rules, home, [{"type": "place_building", "building": "cottage", "x": 4, "y": 4, "rotation": 0}], T0).ok,
		"and builds it")
	var built := ParcelFarm.apply(rules, s, [{"type": "place_building", "building": "well", "x": 4, "y": 4, "rotation": 0}], T0)
	_check(built.ok, "a well goes up there")
	var later := s.duplicate(true)
	later.yard = {"v": 1, "core": [[0, 0, 10]], "path": [], "props": []}
	_check(not ParcelFarm.settle_regrow(rules, later, T0 + 30 * DAY, "p-1", T0), "no weeds and no tilled ground taken back (R34)")

func _line() -> void:
	var rules := ParcelFarm.rules()
	var s := _plot()
	var early := ParcelFarm.apply(rules, s, [{"type": "collect_line"}], T0 + DAY - 1)
	_check(not early.ok and early.code == "LINE_NOT_READY" and early.detail == {"ready_at": T0 + DAY}, "not before a day")
	var one := ParcelFarm.apply(rules, s, [{"type": "collect_line"}], T0 + DAY + 5)
	_check(one.ok and one.state.bag.get("crab") == 20 and one.state.bought.line_at == T0 + DAY, "a day on: 20 Crab")
	var three := ParcelFarm.apply(rules, one.state, [{"type": "collect_line"}], T0 + 4 * DAY)
	_check(three.ok and three.state.bag.crab == 60, "days away: two batches at most")
	var home: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	var none := ParcelFarm.apply(rules, home, [{"type": "collect_line"}], T0)
	_check(not none.ok and none.code == "NO_LINE", "the first parcel has no line")

func _board() -> void:
	var rules := ParcelFarm.rules()
	var s: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	s.level = 14
	_check(not ParcelFarm.eligible_templates(rules, s, T0).has("egg_basket"), "no coop anywhere: no egg requests")
	s.other_buildings = ["coop"]
	_check(ParcelFarm.eligible_templates(rules, ParcelFarm.normalize(JSON.parse_string(JSON.stringify(s))), T0).has("egg_basket"),
		"a coop on another parcel: egg requests come")

## SEN-C-874: the home is the first parcel's, so the guide on a bought parcel (no cottage there, none can go up) does not
## ask for the cottage before the first sale: it goes on to the well, and the Build Cottage row counts done. The first
## parcel without a cottage still asks for it.
func _guide() -> void:
	var rules := ParcelFarm.rules()
	var s := _plot()
	s.level = 6
	_check(int(s.sales) == 0 and not s.get("house") is Dictionary and s.welcomed_at != null, "the bought parcel: no sale yet, no cottage")
	_check(Guide.stage(s, T0) == "well" and Guide.step(s, T0) == "well" and Tasks.current(s, T0) == "well",
		"no cottage step on a bought parcel: the well (%s, %s)" % [Guide.stage(s, T0), Guide.step(s, T0)])
	var well := ParcelFarm.apply(rules, s, [{"type": "place_building", "building": "well", "x": 4, "y": 4, "rotation": 0}], T0)
	_check(well.ok and Guide.step(well.state, T0) not in ["build", "well"], "then on past the well (%s)" % Guide.step(well.state, T0))
	var first := s.duplicate(true)
	first.erase("bought")
	_check(Guide.stage(first, T0) == "build" and Guide.step(first, T0) == "build" and Tasks.current(first, T0) == "build",
		"the first parcel without a cottage still asks for it")

## The remote store names its parcel in every call, so the server reads and writes that one of the player's parcels.
func _remote_store() -> void:
	var client := FakeClient.new()
	var store := RemoteStore.new(client, "p-0001001", "sf-dynamic-farm-20261118-r4")
	await store.enter()
	await store.send(3, [{"type": "collect_line"}])
	await store.read()
	_check(client.calls.size() == 3 and client.calls[0].body.get("parcel_id") == "p-0001001" and client.calls[1].body.get("parcel_id") == "p-0001001"
		and str(client.calls[2].path).ends_with("?parcel_id=p-0001001"), "enter, commands and the read name the parcel (%s)" % [client.calls])

class FakeClient extends ApiClient:
	var calls := []
	func request(method: String, path: String, body: Variant = null) -> ApiClient.Response:
		calls.append({"method": method, "path": path, "body": body if body is Dictionary else {}})
		return ApiClient.Response.new(true, 404, {"code": "NO_PARCEL"}, "")
