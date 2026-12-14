extends SceneTree
## SEN-C-779 (final plan SEN-C-748 §10, R31–R35): the client copy of the second and third parcel against the server's
## numbers (server/test/parcels/new_plots.test.ts holds the same): the land and price by core cells, the line's goods a
## day, a bought parcel whole from the start (no expanding, no cottage, no weeds), collect_line, the request board looking
## at the other parcels, and the stores sending the parcel they are for.
##   godot --headless --path . --script res://tests/dynamic_farm/test_new_plots.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Plots = preload("res://modules/dynamic_farm/parcel_plots.gd")
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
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
	await _remote_store()
	print("NEW_PLOTS_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _numbers() -> void:
	var rules := ParcelFarm.rules()
	var plots: Dictionary = rules.new_plots
	_check(plots.levels == [6, 14] and plots.prices[0].coins == 5000 and plots.prices[1].coins == 30000 and plots.line_batches == 1,
		"the rules: Lv6 and Lv14, 5,000 and 30,000 at 200 cells, one batch kept")
	_check([455, 538, 717, 1141, 2137].map(func(c): return Plots.cells(plots, c)) == [160, 160, 200, 320, 400], "the land by core cells (R31)")
	_check(Plots.per_day(rules, 1, 200, "crab_pots") == 29 and Plots.per_day(rules, 1, 320, "crab_pots") == 46
		and Plots.per_day(rules, 2, 200, "crab_pots") == 36 and Plots.per_day(rules, 1, 200, "greenhouse") == 15,
		"the line's goods a day (the server's numbers)")
	_check(Plots.parse({"levels": [14, 6]}, {}) == null and Plots.parse(null, {}) == {}, "malformed new_plots are refused; none sells none")
	_check(Plots.bought_of({"nth": 1}) == {} and Plots.bought_of(_bought()).cells == 200, "the save's bought: whole or nothing")

func _bought(line_at := T0) -> Dictionary:
	return {"nth": 1, "at": T0, "cells": 200, "paid": {"coins": 5000, "items": {"wood": 40, "stone": 40}}, "line": "crab_pots", "line_at": line_at}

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
	_check(one.ok and one.state.bag.get("fish_seabass") == 29 and one.state.bought.line_at == T0 + DAY + 5, "a day on: 29 Sea Bass")
	var three := ParcelFarm.apply(rules, one.state, [{"type": "collect_line"}], T0 + 4 * DAY)
	_check(three.ok and three.state.bag.fish_seabass == 58, "three days away: still one batch")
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
