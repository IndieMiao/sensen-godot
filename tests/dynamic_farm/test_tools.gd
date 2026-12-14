extends SceneTree
## SEN-C-830 (R20, C-748 final §6 and §8; PM decision Q-1346): the workbench tools' effects on the client against the server on the
## shared cases (fixtures/tool_cases.json, also run by server/test/parcels/tools.test.ts): the sprinkler's pail of 12, the water pump's
## watering with no pail water and its refused Fill, the feed bucket's meals at a third of the Energy (the Feed key's price and how many
## one press fills), the gold bell collar's Milk price at Jasmine's, and a tool made once by the first-make record (the workbench's
## next craft and `Owned`). The sprinkler's 3×3 press is checked on the farm scene in test_workshop.gd.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_tools.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const CASES := "res://tests/dynamic_farm/fixtures/tool_cases.json"
const RULES := "res://assets/farm/data/dynamic_farm.json"
## 2026-11-23 04:00 UTC.
const T0 := 1795406400000
var checks := 0
var failures := 0
## Loaded at run time (they need the autoloads' classes).
var WorkshopPanel: GDScript

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	WorkshopPanel = load("res://scenes/dynamic_farm/workshop_panel.gd")
	_rules()
	_cases()
	_watering()
	_feeding()
	_selling()
	_made_once()
	print("TOOLS_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shipped numbers, parsed as the server's bounds; malformed ones refuse the whole rule set.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.watering.get("sprinkler") == {"item": "sprinkler", "uses": 12} and rules.watering.get("pump") == {"item": "water_pump"},
		"watering: the sprinkler's pail of 12, the pump")
	_check(rules.processing.tools.get("water") == [{"item": "sprinkler", "cells": 9}], "the sprinkler waters 9 cells a press")
	_check(rules.processing.get("feeding") == {"item": "feed_bucket", "portions": 3}, "the feed bucket: 3 meals an Energy")
	_check(rules.processing.get("sell_bonus") == [{"item": "gold_bell_collar", "goods": ["milk"], "percent": 15}], "the collar: Milk +15 %")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RULES))
	_check(not ParcelFarm.parse_rules(raw).is_empty(), "the shipped rules parse")
	var bad := func(edit: Callable) -> bool:
		var r: Dictionary = raw.duplicate(true)
		edit.call(r)
		return ParcelFarm.parse_rules(r).is_empty()
	_check(bad.call(func(r): r.watering.sprinkler = {"item": "sprinkler", "uses": 2}), "a sprinkler pail under the plain one is refused")
	_check(bad.call(func(r): r.watering.pump = {"item": 7}), "a pump without an item id is refused")
	_check(bad.call(func(r): r.processing.tools.water = [{"item": "sprinkler", "cells": 10}]), "a sprinkler over 9 cells is refused")
	_check(bad.call(func(r): r.processing.feeding = {"item": "feed_bucket", "portions": 1}), "a feed bucket of 1 is refused")
	_check(bad.call(func(r): r.processing.sell_bonus = [{"item": "gold_bell_collar", "goods": ["not_sold"], "percent": 15}]),
		"a price rise on something Jasmine does not buy is refused")
	_check(bad.call(func(r): r.processing.sell_bonus = [{"item": "gold_bell_collar", "goods": ["milk"], "percent": 0}]), "a 0 % rise is refused")

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_check(shared is Dictionary and shared.cases.size() >= 20, "tool cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "bag": r.state.bag, "coins": r.state.coins, "energy": r.state.energy.value, "pail_water": r.state.pail_water,
			"crops": r.state.crops, "drops": (r.state.drops as Array).size(), "skills": r.state.get("skills")} \
			if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "tool case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "tool case '%s': the input save is untouched" % c.name)

## The keys at a well and on a dry crop (ParcelSpace), the pail a fill holds.
func _watering() -> void:
	var rules := ParcelFarm.rules()
	var plain := {"bag": {"pail": 1}, "pail_water": 0}
	_check(ParcelFarm.pail_uses(rules, plain.bag) == 3 and ParcelFarm.pail_uses(rules, {"sprinkler": 1}) == 12
		and ParcelFarm.pail_uses(rules, {"sprinkler": 1, "big_can": 1}) == 12, "a pail: 3, the sprinkler's 12 (with the big can too)")
	_check(Space.water_action(rules, plain, "1,1").refusal == Space.PAIL_EMPTY, "no pump, an empty pail: Water waits for a Fill")
	_check(Space.fill_action(rules, plain, 2).refusal == "", "no pump: Fill at the well")
	var piped := {"bag": {"pail": 1, "water_pump": 1}, "pail_water": 0}
	var water := Space.water_action(rules, piped, "1,1")
	_check(water.refusal == "" and water.command == {"type": "water", "cell": "1,1"}, "the pump: Water with an empty pail")
	_check(Space.fill_action(rules, piped, 2).refusal == Space.PAIL_FULL, "the pump: no Fill needed (Pail full)")
	_check(ParcelFarm.energy_cost(rules, water.command, piped.bag) == 0, "watering costs no Energy")

## The Feed key's price and one press's meals (SEN-C-775's fill), with and without the bucket.
func _feeding() -> void:
	var rules := ParcelFarm.rules()
	var cmd := {"type": "feed", "building": 8, "count": 20}
	_check(ParcelFarm.energy_cost(rules, cmd, {}) == 20 and ParcelFarm.energy_cost(rules, cmd, {"feed_bucket": 1}) == 7,
		"Feed · 20 Energy without the bucket, 7 with")
	_check([1, 2, 3, 4].map(func(n): return Processing.feed_energy(rules, n, {"feed_bucket": 1})) == [1, 1, 1, 2], "every 3 meals one Energy, rounded up")
	var coop := {"id": 8, "type": "coop", "animals": ["hen_white"]}
	var farm := {"level": 4, "buildings": [coop], "drops": [], "bag": {"crop_carrot": 20}}
	_check(ParcelFarm.feed_room(rules, farm, coop, 7) == 7, "7 Energy without the bucket: 7 meals")
	farm.bag.feed_bucket = 1
	_check(ParcelFarm.feed_room(rules, farm, coop, 7) == 20, "7 Energy with the bucket: the whole trough (20)")
	_check(ParcelFarm.feed_room(rules, farm, coop, 2) == 6, "2 Energy with the bucket: 6 meals")

## Jasmine's price of Milk with the collar (the counter's card and the save's sell).
func _selling() -> void:
	var rules := ParcelFarm.rules()
	_check(Kitchen.sell_price(rules, "milk") == 45 and Kitchen.sell_price(rules, "milk", {}) == 45
		and Kitchen.sell_price(rules, "milk", {"gold_bell_collar": 1}) == 52 and Kitchen.sell_price(rules, "egg", {"gold_bell_collar": 1}) == 20,
		"Milk 45, with the collar 52; eggs unchanged")
	var Counter: GDScript = load("res://scenes/dynamic_farm/parcel_counter.gd")
	var counter = Counter.new({"bag": {"milk": 10, "gold_bell_collar": 1}, "coins": 0}, rules.economy.sell_prices, {}, null)
	var card: Dictionary = counter.spec("milk")
	_check(card.facts == ["52 each"] and card.buttons[1].label == "Sell All · 520 coins", "the counter's Milk card: 52 each, Sell All · 520 coins (%s)" % [card])
	counter.free()

## A tool made once by the first-make record: the workbench's next craft and `Owned` after the item left the bag.
func _made_once() -> void:
	var rules := ParcelFarm.rules()
	var bench := {"id": 4, "type": "workbench", "x": 8, "y": 0, "width": 2, "depth": 2, "rotation": 0, "built_at": 0}
	var farm := {"level": 7, "buildings": [bench], "bag": {"stone": 99, "wood": 99},
		"skills": {"xp": {"crafting": float(rules.skills.list.crafting.xp[4])}, "firsts": ["craft:sickle", "craft:fish_trap"]}}
	_check(Processing.crafted(rules, farm, "sickle") and not Processing.crafted(rules, farm, "seed_bag"), "the record: the scythe made, not the seed bag")
	_check(Processing.next_craft(rules, farm, "sickle") == "" and Processing.next_craft(rules, farm, "fish_trap") == "fish_trap_2",
		"next craft: none for the scythe, the second fish trap (the first made, none in the bag)")
	var tools := {}
	for t: Dictionary in WorkshopPanel.model(rules, farm, 4, T0).tools: tools[t.id] = t
	_check(tools.sickle.owned and tools.sickle.reason == "Owned" and tools.sickle.command == null, "the scythe made and gone from the bag: Owned")
	_check(tools.fish_trap.craft == "fish_trap_2" and tools.fish_trap.command == {"type": "craft", "building": 4, "craft": "fish_trap_2", "count": 1},
		"the fish trap's row offers the second")
	_check(Processing.craft_refusal(rules, farm, bench, "fish_trap_3", 1) == {"code": "NEED_PREVIOUS", "detail": {"item": "fish_trap", "have": 1, "need": 2}},
		"the third waits for the second")
	var old := {"level": 7, "buildings": [bench], "bag": {"sickle": 1}, "skills": {"xp": {}, "firsts": []}}
	_check(Processing.crafted(rules, old, "sickle"), "a save from before: the scythe in the bag counts as made")

## JSON numbers come back as floats: whole ones as ints, so the shared expectations compare as text.
func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
