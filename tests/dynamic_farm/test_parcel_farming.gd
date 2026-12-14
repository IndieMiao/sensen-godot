extends SceneTree
## C-34 rules (Q-39) without a scene: the shared numbers, the command rules mirrored from the
## C-31 server, the client-only spatial rules and the local save standing in for the server.
## C-138: the carrot's seven stages and the dry / wet soil blocks (ParcelCropArt).
## C-141: crop sway on the stage layers: the sway material, ripe sway on the mature stage only, shakes kept across redraws.
## C-208: the soil and plant layers drawn in chunks the camera can cull, every instance where one batch drew it.
## C-265: a redraw rewrites only the chunks whose cells changed; when the next carrot changes stage.
## C-148: Energy, P0's numbers, the same cases as the server (fixtures/energy_cases.json), the key's price.
## SEN-C-628: Rest at the cottage's door is gone; Jasmine's Coffee (claim_coffee, drink_coffee), the same cases as the
## server (fixtures/coffee_cases.json).
## C-151: watering, the same cases as the server (fixtures/watering_cases.json), the keys at the well and on dry crops.
## C-152: farm levels, the same cases as the server (fixtures/level_cases.json), Scott's upgrade sheet and the Build key.
## C-290: clearing a yard obstacle gives its role's drop, the same cases as the server (fixtures/clear_drop_cases.json).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
const ParcelGather = preload("res://modules/dynamic_farm/parcel_gather.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const T0 := 1795392000000
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	_rules()
	_commands()
	_buildings()
	_space()
	_store()
	_guide()
	_crop_stages()
	_crop_art()
	_crop_sway()
	_crop_chunks()
	_crop_redraws()
	_energy()
	_energy_cases()
	_coffee()
	_coffee_cases()
	_clear_drops()
	_clear_drop_cases()
	_energy_space()
	_watering()
	_watering_cases()
	_watering_space()
	_levels()
	_level_cases()
	_upgrade_sheet()
	await _crop_art_motion()
	print("PARCEL_FARMING checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## C-151: water `cells` of `state` at `now`: without a well, the one-off grant first and a well at 30,30; a pail drawn
## for every three cells. Fails the run when the rules refuse (a test helper, as farm.test.ts `watered`).
func _wet(rules: Dictionary, state: Dictionary, cells: Array, now: int) -> Dictionary:
	var s := state
	if ParcelFarm.wells(rules, s).is_empty():
		var granted = ParcelFarm.grant(rules, s, now)
		if granted != null: s = granted.state
		s = ParcelFarm.apply(rules, s, [{"type": "place_building", "building": "well", "x": 30, "y": 30, "rotation": 0}], now).state
	var well := int(ParcelFarm.wells(rules, s)[0].id)
	for i in range(0, cells.size(), 3):
		var commands: Array = [{"type": "draw_water", "building": well}]
		for cell in cells.slice(i, i + 3): commands.append({"type": "water", "cell": cell})
		var out := ParcelFarm.apply(rules, s, commands, now)
		_check(out.ok, "watering helper: %s" % out.get("code", ""))
		if not out.ok: return s
		s = out.state
	return s

func _rules() -> void:
	var rules := ParcelFarm.rules()
	_check(not rules.is_empty(), "dynamic_farm.json parses")
	_check(rules.welcome_gift.get("hoe_starter") == 1 and rules.welcome_gift.get("seed_carrot") == 3, "Q-39 gift: 1 hoe, 3 carrot seeds")
	_check(rules.crops.crop_carrot.grow_seconds == 60 and rules.crops.crop_carrot.seed == "seed_carrot", "Q-39: carrots ripen 60 s after sowing")
	_check(rules.till_tool == "hoe_starter", "the hoe tills")
	_check(ParcelFarm.parse_rules({"version": 1}).is_empty(), "malformed rules are refused")
	var main_farm = JSON.parse_string(FileAccess.get_file_as_string("res://assets/p0/p0_content.json"))
	for crop: Dictionary in main_farm.crops:
		if crop.id == "crop_carrot": _check(crop.grow_h == 12, "main-farm carrot keeps its own 12 h")

func _commands() -> void:
	var rules := ParcelFarm.rules()
	var empty := ParcelFarm.empty_state()
	var welcomed = ParcelFarm.welcome(rules, empty, T0)
	# SEN-C-776 (R25): the gift brings one well's and one coop's Timber and Stone; the cottage's blueprint is kept from the start.
	_check(welcomed.bag == {"hoe_starter": 1, "seed_carrot": 3, "wood": 10, "stone": 8} and welcomed.welcomed_at == T0, "first entry grants the gift")
	_check(ParcelFarm.welcome(rules, welcomed, T0 + 5) == null, "second entry grants nothing")
	_check(empty.bag.is_empty(), "welcome does not touch its input")
	var no_tool := ParcelFarm.apply(rules, empty, [{"type": "till", "cell": "10,10"}], T0)
	_check(not no_tool.ok and no_tool.code == "NO_TOOL", "tilling needs the hoe")
	var state: Dictionary = welcomed
	for command in [{"type": "clear_obstacle", "cell": "9,10"}, {"type": "till", "cell": "10,10"}]:
		var step := ParcelFarm.apply(rules, state, [command], T0)
		_check(step.ok, "one press completes " + command.type)
		state = step.state
	_check(state.bag.hoe_starter == 1 and state.bag.seed_carrot == 3 and state.bag.wood == 10, "clearing and tilling consume nothing")
	_check(not ParcelFarm.apply(rules, state, [{"type": "clear_obstacle", "cell": "9,10"}], T0).ok, "an obstacle clears once")
	_check(ParcelFarm.apply(rules, state, [{"type": "till", "cell": "10,10"}], T0).code == "ALREADY_TILLED", "a tilled cell stays tilled")
	_check(ParcelFarm.apply(rules, state, [{"type": "sow", "cell": "11,10", "crop": "crop_carrot"}], T0).code == "NOT_TILLED", "sow only on tilled soil")
	var sown := ParcelFarm.apply(rules, state, [{"type": "sow", "cell": "10,10", "crop": "crop_carrot"}], T0)
	_check(sown.ok and sown.state.bag.seed_carrot == 2 and sown.state.crops["10,10"] == {"crop": "crop_carrot", "planted_at": T0,
		"ripe_at": ParcelFarm.NEVER, "watered_at": null}, "sowing takes one seed; dry, it does not count time (C-151)")
	state = sown.state
	_check(ParcelFarm.apply(rules, state, [{"type": "harvest", "cell": "10,10"}], T0 + 86400000).code == "NOT_WATERED", "not watered, never harvested")
	var wet := _wet(rules, state, ["10,10"], T0)
	var early := ParcelFarm.apply(rules, wet, [{"type": "harvest", "cell": "10,10"}], T0 + 59999)
	_check(not early.ok and early.code == "NOT_RIPE" and early.detail.ripe_at == T0 + 60000, "no harvest before 60 s after watering")
	var ripe := ParcelFarm.apply(rules, wet, [{"type": "harvest", "cell": "10,10"}], T0 + 60000)
	_check(ripe.ok and ripe.state.bag.crop_carrot == 1 and "10,10" in ripe.state.tilled and ripe.state.crops.is_empty(), "harvest puts the carrot in the bag, soil stays tilled")
	var batch := ParcelFarm.apply(rules, state, [{"type": "till", "cell": "12,10"}, {"type": "harvest", "cell": "10,10"}], T0)
	_check(not batch.ok and batch.index == 1 and "12,10" not in state.tilled, "a failed batch changes nothing")
	# A save from before C-150: only the one house, no `buildings`.
	var housed := state.duplicate(true)
	housed.erase("buildings")
	housed.house = {"model": "cottage", "x": 20, "y": 8, "width": 3, "depth": 3, "rotation": 0, "built_at": T0}
	_check(ParcelFarm.apply(rules, housed, [{"type": "till", "cell": "22,10"}], T0).code == "CELL_OCCUPIED", "no tilling under the house")
	_check(ParcelFarm.apply(rules, housed, [{"type": "till", "cell": "23,10"}], T0).ok, "next to the house is fine")
	var place := {"type": "place_house", "x": 30, "y": 8, "rotation": 1}
	_check(ParcelFarm.apply(rules, state, [place], T0).ok, "the cottage blueprint places a house")
	var placed: Dictionary = ParcelFarm.apply(rules, state, [place], T0).state
	_check(placed.house == {"model": "cottage", "x": 30, "y": 8, "width": 3, "depth": 3, "rotation": 1, "built_at": T0} and placed.bag == state.bag,
		"placed at once, nothing taken (SEN-C-776: the cottage's blueprint kept, no materials)")
	_check(ParcelFarm.apply(rules, placed, [place], T0).code == "HOUSE_PLACED", "one house only")
	var over := ParcelFarm.apply(rules, state, [{"type": "place_house", "x": 9, "y": 9}], T0)
	_check(over.code == "CELL_OCCUPIED" and over.detail.cells == ["10,10"], "no house over tilled soil or crops")
	var no_cottage := rules.duplicate(true)
	no_cottage.economy.blueprints.erase("cottage")
	_check(ParcelFarm.apply(rules, empty, [place], T0).ok and ParcelFarm.apply(no_cottage, empty, [place], T0).code == "NO_BLUEPRINT",
		"the cottage's blueprint is there from the start; rules without it refuse the house")
	_check(ParcelFarm.apply(rules, state, [{"type": "place_house", "x": 1022, "y": 0}], T0).code == "OUT_OF_BOUNDS", "the footprint stays on the grid")
	_check(ParcelFarm.apply(rules, state, [{"type": "place_house", "x": 1.5, "y": 0}], T0).code == "SCHEMA", "whole coordinates only")
	_check(ParcelFarm.parse_key("01,2") == null and ParcelFarm.parse_key("1, 2") == null and ParcelFarm.parse_key("3,4") == Vector2i(3, 4), "canonical cell keys only")
	var round_trip := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(housed)))
	var read := housed.duplicate(true)
	read.buildings = [{"model": "cottage", "x": 20, "y": 8, "width": 3, "depth": 3, "rotation": 0, "built_at": T0, "id": 1, "type": "cottage"}]
	_check(round_trip == read, "a JSON round trip keeps the farm, the old house read as cottage 1")
	_check(ParcelFarm.normalize(JSON.parse_string(JSON.stringify(placed))) == placed, "a JSON round trip keeps the buildings")
	_check(ParcelFarm.normalize({"v": 2}).is_empty(), "other versions are refused")

## The shipped rules have the cottage, (C-154) the 7×5 coop, (C-181) the barn, (C-182) the 6×6 sheep pen and (C-151) the 1×1 well; a copy
## lets the well be built 3 times and stands a plain 4×2 coop, at most 1, in for the shipped one.
func _buildings() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.buildings.cottage == {"model": "cottage", "blueprint": "blueprint_cottage", "width": 3, "depth": 3, "max": 1, "coins": 0, "materials": {}},
		"buildings: one 3×3 cottage per parcel")
	# C-192: the barn (C-181's rules) comes after the coop, C-182's sheep pen after it; their own checks are test_barn.gd's and
	# test_sheep_pen.gd's.
	# SEN-C-775: the three fruit trees after the well (test_orchard.gd).
	# SEN-C-777: the processing buildings and the workbench after them (test_processing.gd).
	_check(rules.buildings.keys() == ["cottage", "coop", "barn", "sheep_pen", "well", "lemon_tree", "apple_tree", "avocado_tree", "mill", "workbench", "oven",
			"jam_pot", "dairy", "loom", "tea_house", "press"] and rules.buildings.coop.width == 7 \
		and rules.buildings.coop.depth == 5 and rules.buildings.coop.max == ParcelFarm.MAX_BUILDINGS and rules.buildings.coop.blueprint == "blueprint_coop",
		"buildings: the 7×5 coop (C-154), as many as the land holds (SEN-C-776 R24)")
	_check(rules.buildings.well == {"model": "well", "blueprint": "blueprint_well", "width": 1, "depth": 1, "max": ParcelFarm.MAX_BUILDINGS, "coins": 0,
		"materials": {"wood": 2, "stone": 4}}, "buildings: (C-151) the 1×1 well, 2 Timber and 4 Stone each, no limit (SEN-C-776)")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	raw.buildings["well"] = {"model": "well", "blueprint": "blueprint_well", "width": 1, "depth": 1, "max": 3}
	raw.buildings["coop"] = {"model": "coop", "blueprint": "blueprint_coop", "width": 4, "depth": 2, "max": 1}
	raw.farm_levels = []   # C-152's well limits by level would sit below this copy's 3
	var multi := ParcelFarm.parse_rules(raw)
	_check(multi.buildings.coop.width == 4 and multi.buildings.well.max == 3, "buildings: per-type rules parse")
	var no_home: Dictionary = raw.duplicate(true)
	no_home.buildings.erase("cottage")
	var wide: Dictionary = raw.duplicate(true)
	wide.buildings.coop.width = 17
	_check(ParcelFarm.parse_rules(no_home).is_empty() and ParcelFarm.parse_rules(wide).is_empty(), "buildings: the cottage must stay; sides 1–16")
	var start := ParcelFarm.welcome(multi, ParcelFarm.empty_state(), T0) as Dictionary
	start.bag.blueprint_well = 5
	start.bag.blueprint_coop = 2
	var place := func(type: String, x: int, y: int, turns := 0) -> Dictionary:
		return {"type": "place_building", "building": type, "x": x, "y": y, "rotation": turns}
	var all := ParcelFarm.apply(multi, start, [place.call("well", 2, 2), place.call("cottage", 10, 10, 2), place.call("coop", 20, 5, 1),
		place.call("well", 4, 2, 3)], T0)
	_check(all.ok and all.state.buildings.map(func(b): return [b.id, b.type, b.x, b.y, b.rotation]) == \
		[[1, "well", 2, 2, 0], [2, "cottage", 10, 10, 2], [3, "coop", 20, 5, 1], [4, "well", 4, 2, 3]], "buildings: each with its type, spot and turn")
	_check(all.state.house == {"model": "cottage", "x": 10, "y": 10, "width": 3, "depth": 3, "rotation": 2, "built_at": T0},
		"buildings: house mirrors the cottage")
	_check(ParcelFarm.building_cells(all.state).has(Vector2i(21, 8)) and not ParcelFarm.building_cells(all.state).has(Vector2i(22, 5)),
		"buildings: the turned coop covers x 20–21, y 5–8")
	var cottage: Dictionary = ParcelFarm.apply(multi, start, [place.call("cottage", 10, 10)], T0).state
	var overlap := ParcelFarm.apply(multi, cottage, [place.call("well", 12, 12)], T0)
	_check(overlap.code == "BUILDING_OVERLAP" and overlap.detail.cells == ["12,12"], "buildings: not on another building")
	var turned := ParcelFarm.apply(multi, cottage, [place.call("coop", 9, 7, 1)], T0)
	_check(turned.code == "BUILDING_OVERLAP" and turned.detail.cells == ["10,10"], "buildings: the turned footprint counts")
	_check(ParcelFarm.apply(multi, cottage, [place.call("coop", 9, 7, 0)], T0).ok and ParcelFarm.apply(multi, cottage, [place.call("coop", 9, 7, 2)], T0).ok,
		"buildings: unturned the same spot is clear")
	var tilled: Dictionary = ParcelFarm.apply(multi, start, [{"type": "till", "cell": "5,8"}], T0).state
	var on_soil := ParcelFarm.apply(multi, tilled, [place.call("coop", 5, 5, 1)], T0)
	_check(on_soil.code == "CELL_OCCUPIED" and on_soil.detail.cells == ["5,8"] and ParcelFarm.apply(multi, tilled, [place.call("coop", 5, 5)], T0).ok,
		"buildings: not on tilled soil, turned or not")
	var coop: Dictionary = ParcelFarm.apply(multi, start, [place.call("coop", 5, 5)], T0).state
	_check(ParcelFarm.apply(multi, coop, [{"type": "till", "cell": "8,6"}], T0).code == "CELL_OCCUPIED", "buildings: no tilling under any building")
	var wells: Dictionary = ParcelFarm.apply(multi, start, [place.call("well", 1, 1), place.call("well", 3, 1), place.call("well", 5, 1)], T0).state
	var limit := ParcelFarm.apply(multi, wells, [place.call("well", 7, 1)], T0)
	_check(limit.code == "BUILDING_LIMIT" and limit.detail == {"building": "well", "max": 3}, "buildings: each type's limit")
	_check(ParcelFarm.apply(multi, start, [place.call("silo", 1, 1)], T0).code == "UNKNOWN_BUILDING", "buildings: unknown types refused")
	_check(ParcelFarm.apply(multi, start, [place.call("coop", 1021, 0)], T0).code == "OUT_OF_BOUNDS" and ParcelFarm.apply(multi, start, [place.call("coop", 1021, 0, 1)], T0).ok,
		"buildings: the turned footprint stays on the grid")
	_check(ParcelFarm.apply(multi, start, [place.call("well", 1, 1, 4)], T0).code == "SCHEMA" and ParcelFarm.apply(multi, start, [{"type": "place_building", "x": 1, "y": 1}], T0).code == "SCHEMA",
		"buildings: a turn of 0–3 and a type")
	var batch := ParcelFarm.apply(multi, start, [place.call("well", 1, 1), place.call("well", 1, 1)], T0)
	_check(batch.index == 1 and batch.code == "BUILDING_OVERLAP" and start.buildings.is_empty(), "buildings: a refused batch changes nothing")
	var old := ParcelFarm.apply(multi, start, [{"type": "place_house", "x": 9, "y": 9, "rotation": 1}], T0)
	_check(old.ok and old.state.buildings == [{"id": 1, "type": "cottage", "model": "cottage", "x": 9, "y": 9, "width": 3, "depth": 3, "rotation": 1, "built_at": T0}],
		"buildings: place_house is the cottage")
	var again: Dictionary = old.state.duplicate(true)
	again.bag.blueprint_cottage = 1
	_check(ParcelFarm.apply(multi, again, [place.call("cottage", 20, 20)], T0).code == "BUILDING_LIMIT"
		and ParcelFarm.apply(multi, again, [{"type": "place_house", "x": 20, "y": 20}], T0).code == "HOUSE_PLACED", "buildings: one cottage either way")
	# Saves from before C-150, the house turned any way: cottage 1 where it stood and facing as it did.
	for turns in 4:
		var house := {"model": "cottage", "x": 6, "y": 6, "width": 3, "depth": 3, "rotation": turns, "built_at": T0 - 5}
		var legacy := {"v": 1, "house": house, "cleared": [], "tilled": [], "crops": {}, "bag": {"blueprint_well": 1}, "welcomed_at": T0}
		var read := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(legacy)))
		var home := house.duplicate()
		home.id = 1
		home.type = "cottage"
		_check(read.buildings == [home] and read.house == house, "buildings: an old house (turn %d) reads unchanged" % turns)
		_check(ParcelFarm.apply(multi, legacy, [place.call("well", 7, 7)], T0).code == "BUILDING_OVERLAP"
			and ParcelFarm.apply(multi, legacy, [place.call("well", 9, 6)], T0).ok, "buildings: an old house still takes its cells (turn %d)" % turns)
	_check(ParcelFarm.normalize({"v": 1, "buildings": [{"x": 1, "y": 1, "width": 1, "depth": 1, "rotation": 0}], "cleared": [], "tilled": [], "crops": {}, "bag": {}}).is_empty(),
		"buildings: an entry without id and type is refused")

func _space() -> void:
	var rules := ParcelFarm.rules()
	var data := Data.decode(Fixture.farm())
	var path := Space.protected_path(data)
	var core_only := true
	for cell: Vector2i in path: core_only = core_only and data.by_cell[cell].zone == "core"
	_check(core_only and path.has(data.spawn), "protected path: core cells, spawn included")
	# Fixture: entry (24,1) outside the core, spawn (24,14); the walk enters the core at row 4.
	var through := true
	for y in range(4, 15): through = through and (path.has(Vector2i(23, y)) or path.has(Vector2i(24, y)) or path.has(Vector2i(25, y)))
	_check(through and path.size() < 60, "a narrow path from the core edge to the spawn")
	var state := ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0) as Dictionary
	state.buildings = [{"id": 1, "type": "cottage", "model": "cottage", "x": 8, "y": 6, "width": 3, "depth": 3, "rotation": 0, "built_at": T0}]
	var free_cell := Vector2i(36, 18)
	_check(not path.has(free_cell) and Space.till_refusal(data, path, state, free_cell) == "", "a free core cell may be tilled")
	_check(Space.till_refusal(data, path, state, Vector2i(1, 10)) == Space.OUTSIDE, "the walk-only outer ring refuses")
	_check(Space.till_refusal(data, path, state, Vector2i(24, 9)) == Space.PATH, "the protected path refuses")
	_check(Space.till_refusal(data, path, state, Vector2i(9, 7)) == Space.HOUSE, "the house footprint refuses")
	var obstacles := {Vector2i(30, 18): Vector2i(30, 18)}
	for cell: Vector2i in [Vector2i(32, 18), Vector2i(33, 18), Vector2i(32, 19), Vector2i(33, 19)]:
		obstacles[cell] = Vector2i(32, 18)
	var clear := Space.action(rules, data, path, obstacles, state, Vector2i(30, 18), T0)
	_check(clear.verb == "clear" and clear.command == {"type": "clear_obstacle", "cell": "30,18"}, "an obstacle offers Clear first")
	var block_clear := true
	for cell: Vector2i in [Vector2i(32, 18), Vector2i(33, 18), Vector2i(32, 19), Vector2i(33, 19)]:
		block_clear = block_clear and Space.action(rules, data, path, obstacles, state, cell, T0).command == {"type": "clear_obstacle", "cell": "32,18"}
	_check(block_clear, "every cell of a tree offers Clear, named by its anchor")
	var cleared := state.duplicate(true)
	cleared.cleared.append("30,18")
	cleared.cleared.append("32,18")
	_check(Space.action(rules, data, path, obstacles, cleared, Vector2i(30, 18), T0).command.type == "till", "a cleared cell can be tilled")
	_check(Space.action(rules, data, path, obstacles, cleared, Vector2i(33, 19), T0).command.type == "till", "a cleared tree frees its whole block")
	var till := Space.action(rules, data, path, obstacles, state, free_cell, T0)
	_check(till.command == {"type": "till", "cell": "36,18"}, "a free cell offers Till")
	var no_hoe := state.duplicate(true)
	no_hoe.bag.erase("hoe_starter")
	_check(Space.action(rules, data, path, obstacles, no_hoe, free_cell, T0).refusal == Space.NO_TOOL, "without the hoe Till is refused")
	_check(Space.action(rules, data, path, obstacles, state, Vector2i(24, 9), T0).refusal == Space.PATH, "the key says why")
	var tilled := ParcelFarm.apply(rules, state, [{"type": "till", "cell": "36,18"}], T0).state as Dictionary
	_check(Space.action(rules, data, path, obstacles, tilled, free_cell, T0).command.get("crop") == "crop_carrot", "tilled soil offers Sow")
	var growing := _wet(rules, ParcelFarm.apply(rules, tilled, [{"type": "sow", "cell": "36,18", "crop": "crop_carrot"}], T0).state, ["36,18"], T0)
	var waiting := Space.action(rules, data, path, obstacles, growing, free_cell, T0 + 18000)
	_check(waiting.refusal == Space.NOT_RIPE and waiting.ripe_in_ms == 42000 and waiting.command.is_empty(), "a growing carrot counts down")
	_check(Space.action(rules, data, path, obstacles, growing, free_cell, T0 + 60000).command.type == "harvest", "a ripe carrot offers Harvest")
	_check(Space.action(rules, data, path, obstacles, growing, Vector2i(-3, 0), T0).is_empty(), "nothing off the parcel")

func _store() -> void:
	var dir := "user://test_parcel_farming_%d" % Time.get_ticks_usec()
	var clock := [T0]
	var store := LocalStore.new("p-A", dir)
	store.now_ms = func() -> int: return clock[0]
	var first := store.enter()
	_check(first.ok and first.granted and first.farm.bag.seed_carrot == 3 and first.farm_version == 1, "first entry grants and saves")
	_check(first.gift == {"hoe_starter": 1, "seed_carrot": 3, "wood": 10, "stone": 8, "pail": 1}
		and first.farm.grants == {"watering": T0, "barn_corn": T0}, "first entry: the gift and (C-151) the pail, in one save (C-231: the barn corn noted, none given)")
	var version: int = first.farm_version
	for command in [{"type": "till", "cell": "36,18"}, {"type": "sow", "cell": "36,18", "crop": "crop_carrot"},
			{"type": "place_building", "building": "well", "x": 30, "y": 30, "rotation": 0}, {"type": "draw_water", "building": 1},
			{"type": "water", "cell": "36,18"}]:
		var result := store.send(version, [command])
		_check(result.ok, "store applies " + command.type)
		version = result.farm_version
	_check(store.send(version - 1, [{"type": "till", "cell": "37,18"}]).code == "VERSION_CONFLICT", "stale versions are refused")
	clock[0] = T0 + 30000
	var reopened := LocalStore.new("p-A", dir)
	reopened.now_ms = func() -> int: return clock[0]
	var again := reopened.enter()
	_check(again.ok and not again.granted and again.gift.is_empty() and again.farm.bag.seed_carrot == 2 and again.farm.bag.pail == 1,
		"reopening does not grant again")
	_check(again.farm.crops["36,18"].ripe_at == T0 + 60000 and again.farm.crops["36,18"].watered_at == T0 and again.farm.pail_water == 2
		and "36,18" in again.farm.tilled, "reopening keeps the soil, the watering and the original ripening time")
	_check(reopened.send(again.farm_version, [{"type": "harvest", "cell": "36,18"}]).code == "NOT_RIPE", "still 30 s to go")
	clock[0] = T0 + 60000
	var harvested := reopened.send(again.farm_version, [{"type": "harvest", "cell": "36,18"}])
	_check(harvested.ok and harvested.farm.bag.crop_carrot == 1, "harvest after 60 s fills the bag")
	_check(LocalStore.new("p-B", dir).enter().granted, "another parcel has its own save")
	# C-151: a save from before watering (no grants) gets the pail on its next entry, once (SEN-C-776: the well's blueprint is
	# kept from the start, no longer an item).
	var old := LocalStore.new("p-C", dir)
	old.now_ms = func() -> int: return clock[0]
	var welcomed: Dictionary = ParcelFarm.welcome(ParcelFarm.rules(), ParcelFarm.empty_state(), T0)
	welcomed.erase("grants")
	welcomed.erase("pail_water")
	old._save(welcomed, 3)
	var topped := old.enter()
	_check(topped.ok and not topped.granted and topped.gift == {"pail": 1} and topped.farm_version == 4
		and not topped.farm.bag.has("blueprint_well") and topped.farm.bag.pail == 1, "an old save gets the watering grant on entry")
	var twice := old.enter()
	_check(twice.gift.is_empty() and twice.farm_version == 4, "the watering grant only once")
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)

## C-35 / C-61 / C-175: the guide's step follows the save alone. SEN-C-776 (final plan §9 R23–R26): cottage, the well (its
## blueprint and Timber and Stone from the start), till, sow, water, harvest, sell, the coop, the upgrade to Lv2 (the coop's
## hen moves in), a hen fed, the egg sold, then the request; no Scott's-blueprint step.
func _guide() -> void:
	var rules := ParcelFarm.rules()
	_check(Guide.step({}, T0) == "", "guide: nothing before the save is read")
	var state: Dictionary = ParcelFarm.grant(rules, ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0), T0).state
	_check(Guide.step(state, T0) == "build", "guide: the cottage's blueprint and no house -> Build Cottage")
	var bare: Dictionary = state.duplicate(true)
	bare.welcomed_at = null
	_check(Guide.step(bare, T0) == "", "guide: never entered (V-2206) -> nothing, the map's line stands in")
	var steps := [[{"type": "place_house", "x": 4, "y": 4, "rotation": 0}, "well"],
		[{"type": "place_building", "building": "well", "x": 30, "y": 30, "rotation": 0}, "till"],
		[{"type": "clear_obstacle", "cell": "9,10"}, "till"],
		[{"type": "till", "cell": "10,10"}, "sow"],
		[{"type": "sow", "cell": "10,10", "crop": "crop_carrot"}, "water"],
		[{"type": "draw_water", "building": 2}, "water_pail"],
		[{"type": "water", "cell": "10,10"}, "gather"]]
	for pair: Array in steps:
		var result := ParcelFarm.apply(rules, state, [pair[0]], T0)
		_check(result.ok, "guide: " + str(pair[0].type) + " applies")
		if not result.ok: return
		state = result.state
		_check(Guide.step(state, T0) == pair[1], "guide: after %s -> '%s' (got '%s')" % [pair[0].type, pair[1], Guide.step(state, T0)])
	var no_well: Dictionary = state.duplicate(true)
	no_well.buildings = no_well.buildings.filter(func(b): return b.type != "well")
	no_well.crops["10,10"].watered_at = null
	_check(Guide.step(no_well, T0) == "well", "guide: a dry carrot and no well -> Build Well (its blueprint kept, SEN-C-776)")
	# A farm past the first ten minutes (sold) still hears about a dry carrot.
	var veteran: Dictionary = no_well.duplicate(true)
	veteran.sales = 3
	_check(Guide.step(veteran, T0) == "well", "guide: a veteran farm with a dry carrot -> Build Well")
	veteran.buildings = state.buildings.duplicate(true)
	veteran.pail_water = 0
	_check(Guide.step(veteran, T0) == "water", "guide: a veteran farm with a well, an empty pail and a dry carrot -> water")
	veteran.pail_water = 1
	_check(Guide.step(veteran, T0) == "water_pail", "guide: the same with water in the pail -> just Water")
	veteran.crops["10,10"].watered_at = T0
	veteran.crops["10,10"].ripe_at = T0 + 60000
	_check(Guide.step(veteran, T0) == "coop", "guide: watered, the veteran farm is back on its coop")
	var mixed: Dictionary = state.duplicate(true)
	mixed.crops["11,10"] = {"crop": "crop_carrot", "planted_at": T0, "ripe_at": ParcelFarm.NEVER, "watered_at": null}
	_check(Guide.step(mixed, T0 + 60000) == "harvest", "guide: a ripe carrot beside a dry one -> Harvest first")
	# C-287 (G03): while the carrot grows a farm that never gathered is taught to; once it has, the guide is quiet.
	_check(Guide.step(state, T0 + 59999) == "gather", "guide: the carrot grows, nothing gathered yet -> gather")
	_check(Guide.text("gather") == "Chop a tree or break a rock by your yard for Timber or Stone.", "guide: the gather line without a marked object")
	_check(Guide.gather_text("tree", "Chop", "Timber", 2, 3, false) == "Walk to the marked tree by your yard and chop it for Timber (3 Energy)."
		and Guide.gather_text("rock", "Break", "Stone", 1, 2, true) == "Press Break for 1 Stone (2 Energy).", "guide: the gather lines name the object, its yield and Energy")
	var gathered: Dictionary = state.duplicate(true)
	gathered.gathered = {"p-1:outer-groves-v2:wild_pz_rock_08:3,4:0": T0}
	_check(Guide.step(gathered, T0 + 59999) == "", "guide: quiet while the carrot grows once something was gathered")
	gathered.gathered = {}
	gathered.bag.wood = 2
	_check(Guide.step(gathered, T0 + 59999) == "gather" and not Guide.gathered_once(gathered),
		"guide: Timber in the bag (C-290: from clearing the yard) does not count as gathering round it")
	gathered.bag.erase("wood")
	# C-287 (G09): the Harvest line until the key reads Harvest says to walk up to the ripe crop.
	_check(Guide.harvest_walk_text(state, T0 + 60000) == "Your carrot is ripe. Walk up to it to harvest.", "guide: walk up to the ripe carrot")
	_check(Guide.step(state, T0 + 60000) == "harvest", "guide: a ripe carrot -> Harvest")
	var harvested := ParcelFarm.apply(rules, state, [{"type": "harvest", "cell": "10,10"}], T0 + 60000)
	# C-287: a first carrot in the bag and nothing gathered yet: gather first on the parcel; the map names the sale.
	_check(harvested.ok and Guide.step(harvested.state, T0 + 60000) == "gather", "guide: a carrot in the bag, nothing gathered -> gather")
	if not harvested.ok: return
	var sold_none: Dictionary = harvested.state.duplicate(true)
	harvested.state.gathered = {"p-1:outer-groves-v2:wild_pz_rock_08:3,4:0": T0}
	_check(Guide.step(harvested.state, T0 + 60000) == "sell", "guide: a carrot in the bag -> sell it at the Market (C-61)")
	_check(Guide.map_step(sold_none, T0 + 60000) == "sell", "guide: while the parcel teaches gathering the map still names the sale (C-287)")
	var veteran_bare: Dictionary = sold_none.duplicate(true)
	veteran_bare.sales = 1
	_check(Guide.step(veteran_bare, T0 + 60000) != "gather", "guide: past the first sale gathering is not taught again (C-287)")
	# C-175: a ripe carrot comes before selling the one in the bag; a pail with water left asks only for Water.
	var ripe_too: Dictionary = harvested.state.duplicate(true)
	ripe_too.crops["11,10"] = {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0, "watered_at": T0 - 60000}
	_check(Guide.step(ripe_too, T0 + 60000) == "harvest", "guide: a ripe carrot and one in the bag -> Harvest first")
	# C-264 (V-861): the map cannot harvest or water; with a carrot in the bag it names the sale the parcel asks for next.
	_check(Guide.map_step(ripe_too, T0 + 60000) == "sell", "guide: the map's step for a ripe carrot and one in the bag -> sell")
	_check(Guide.map_step(harvested.state, T0 + 60000) == "sell", "guide: the map's step is the parcel's when the map has a line for it")
	_check(Guide.map_step(state, T0 + 60000) == "harvest", "guide: a ripe carrot and nothing to sell -> the map's step stays Harvest (no line)")
	var dry_and_sold: Dictionary = harvested.state.duplicate(true)
	dry_and_sold.crops["11,10"] = {"crop": "crop_carrot", "planted_at": T0, "ripe_at": ParcelFarm.NEVER, "watered_at": null}
	_check(Guide.step(dry_and_sold, T0 + 60000) in ["water", "water_pail"] and Guide.map_step(dry_and_sold, T0 + 60000) == "sell",
		"guide: a dry carrot and one in the bag -> the parcel asks for water, the map for the sale")
	var dry_full: Dictionary = mixed.duplicate(true)
	dry_full.crops.erase("10,10")
	_check(dry_full.pail_water == 2 and Guide.step(dry_full, T0) == "water_pail", "guide: water left in the pail -> just Water")
	dry_full.pail_water = 0
	_check(Guide.step(dry_full, T0) == "water", "guide: an empty pail -> Fill at the well, then Water")
	# SEN-C-776: past the first sale, the coop (its blueprint and Timber and Stone from the start), Lv2's crops and coins and the
	# upgrade (`upgrade_hens` while the coop stands empty), the hen fed (a carrot sown first when the bag has none), the egg
	# picked up and sold, then the first request.
	state = harvested.state
	var now := T0 + 60000
	var lay: int = rules.buildings.coop.livestock.produce_seconds * 1000
	var sold := ParcelFarm.apply(rules, state, [{"type": "sell", "item": "crop_carrot", "count": 1}], now, "p-3139010")
	_check(sold.ok and Guide.step(sold.state, now) == "coop" and Guide.stage(sold.state, now) == "coop",
		"guide: sold -> the coop (got '%s' / '%s')" % [Guide.step(sold.state, now), Guide.stage(sold.state, now)])
	if not sold.ok: return
	var cooped := ParcelFarm.apply(rules, sold.state, [{"type": "place_building", "building": "coop", "x": 40, "y": 40, "rotation": 0}], now, "p-3139010")
	_check(cooped.ok and cooped.state.buildings.back().animals == [] and Guide.step(cooped.state, now) == "grow_upgrade"
		and Guide.stage(cooped.state, now) == "upgrade", "guide: the coop at Lv1 (empty, R25) -> grow Lv2's crops (got '%s' / '%s')"
		% [Guide.step(cooped.state, now), Guide.stage(cooped.state, now)])
	if not cooped.ok: return
	state = cooped.state
	state.bag.merge({"crop_carrot": 5, "crop_wheat": 5}, true)
	_check(Guide.step(state, now) == "earn_coins", "guide: Lv2's crops in, coins short and nothing spare to sell -> grow carrots to sell")
	state.bag.crop_carrot = 6
	_check(Guide.step(state, now) == "sell_for_coins", "guide: a carrot more than the upgrade takes -> sell it")
	state.bag.crop_carrot = 5
	state.coins = 100
	_check(Guide.step(state, now) == "upgrade_hens" and Guide.map_step(state, now) == "upgrade_hens"
		and Guide.text("upgrade_hens") == "Upgrade your farm at Washington Square. Lv2 gives you a hen.",
		"guide: Lv2's crops and coins, the coop empty -> Scott's upgrade, Lv2 giving a hen")
	# SEN-C-816: Lv2's hen goes into the bag; the empty coop asks for her from the Bag (its arrow on the Bag end), then feeding.
	var chain := [[{"type": "upgrade_farm"}, "place_hen", "feed", now],
		[{"type": "place_animal", "building": 3}, "sow", "feed", now],
		[{"type": "sow", "cell": "10,10", "crop": "crop_carrot"}, "water_pail", "feed", now],
		[{"type": "water", "cell": "10,10"}, "", "feed", now],
		[{"type": "harvest", "cell": "10,10"}, "feed", "feed", now + 60000],
		[{"type": "feed", "building": 3}, "egg", "sell_egg", now + 60000],
		[{"type": "pick_up", "drop": 1}, "sell_egg", "sell_egg", now + 60000 + lay],
		[{"type": "sell", "item": "egg", "count": 1}, "request", "request", now + 60000 + lay]]
	for c: Array in chain:
		var result := ParcelFarm.apply(rules, state, [c[0]], c[3], "p-3139010")
		_check(result.ok, "guide: %s applies (%s)" % [c[0].type, result.get("code", "")])
		if not result.ok: return
		state = result.state
		_check(Guide.step(state, c[3]) == c[1] and Guide.stage(state, c[3]) == c[2], "guide: after %s -> '%s' / '%s' (got '%s' / '%s')"
			% [c[0].type, c[1], c[2], Guide.step(state, c[3]), Guide.stage(state, c[3])])
	now += 60000 + lay
	var before_coop: Dictionary = harvested.state.duplicate(true)
	before_coop.sales = 1
	before_coop.level = 2   # SEN-C-776 (R25): the coop gets its hen from Lv2
	var placed := ParcelFarm.apply(rules, before_coop, [{"type": "place_building", "building": "coop", "x": 40, "y": 40, "rotation": 0}], now)
	_check(placed.ok, "guide: the coop goes down beside a carrot in the bag")
	if not placed.ok: return
	var fed: Dictionary = placed.state
	# SEN-C-816: the coop goes down empty; no hen anywhere, nothing to feed; a hen in the bag, drag her in.
	_check(fed.buildings.back().animals == [] and Guide.step(fed, now) == "" and Guide.stage(fed, now) == "feed",
		"guide: an empty coop and no hen -> no Feed line (got '%s')" % Guide.step(fed, now))
	var hen_in_bag: Dictionary = fed.duplicate(true)
	hen_in_bag.bag_animals = {"coop": ["hen_white"]}
	_check(Guide.step(hen_in_bag, now) == "place_hen" and "place_hen" in Guide.PLACE_STEPS
		and Guide.text("place_hen") == "Open your Bag and drag your hen into your coop.",
		"guide: an empty coop and a hen in the bag -> drag her in from the Bag")
	# SEN-C-775 (R15): hens open at farm Lv2; a Lv1 save's coop has its hen from before that.
	fed.buildings.back().animals = ["hen_white"]
	_check(Guide.step(fed, now) == "feed" and Guide.stage(fed, now) == "feed", "guide: a coop and a carrot in the bag -> Feed")
	var waiting: Dictionary = ParcelFarm.apply(rules, fed, [{"type": "feed", "building": int(fed.buildings.back().id)}], now).state
	_check(Guide.step(waiting, now + lay - 1) == "egg" and Guide.step(waiting, now + lay) == "egg", "guide: a hen fed -> her egg, laid or not")
	var no_seeds: Dictionary = fed.duplicate(true)
	no_seeds.bag.erase("crop_carrot")
	no_seeds.bag.erase("seed_carrot")
	_check(Guide.step(no_seeds, now) == "buy_seeds", "guide: no carrot and no seeds for the hens -> buy seeds")
	no_seeds.tilled.append("12,12")
	no_seeds.bag.seed_carrot = 1
	_check(Guide.step(no_seeds, now) == "sow", "guide: seeds and free soil -> Sow")
	# A Lv1 farm with its coop and the egg sold (a save from before the coop waited for Lv2) is at the upgrade stage.
	var materials: Dictionary = state.duplicate(true)
	materials.level = 1
	var price: Dictionary = ParcelFarm.next_level(rules, 1)
	for item: String in price.items: materials.bag[item] = int(price.items[item])
	# C-175#51: the goods there but coins short -> sell the eggs (or spare carrots) in the bag, else grow carrots (C-175#79).
	materials.coins = int(price.coins) - 5
	materials.bag.crop_carrot = int(price.items.crop_carrot) + 1
	_check(Guide.step(materials, now) == "sell_for_coins" and Guide.stage(materials, now) == "upgrade",
		"guide: Lv2's crops but 5 coins short, a carrot more in the bag -> sell it at Washington Square (got '%s' / '%s')"
		% [Guide.step(materials, now), Guide.stage(materials, now)])
	materials.bag.crop_carrot = int(price.items.crop_carrot)
	_check(Guide.TIPS.sell_for_coins == "Need more coins to upgrade. Sell farm goods at Washington Square.", "guide: the card's sell-for-coins line (C-190#65): " + Guide.TIPS.sell_for_coins)
	_check(Guide.MAP_TIPS.sell_for_coins == "Tap Washington Square to sell farm goods.", "guide: the map's sell-for-coins line (C-190#65): " + Guide.MAP_TIPS.sell_for_coins)
	# C-190#65: milk or wool alone is something to sell too, not a reason to grow carrots.
	for product: String in ["milk", "wool"]:
		var goods: Dictionary = materials.duplicate(true)
		goods.bag[product] = 1
		_check(Guide.step(goods, now) == "sell_for_coins", "guide: coins short and only " + product + " in the bag -> sell it")
	_check(Guide.step(materials, now) == "earn_coins", "guide: coins short and nothing to sell -> grow carrots")
	_check(Guide.TIPS.earn_coins == "Need more coins to upgrade. Grow carrots to sell.", "guide: the card's earn-coins line (C-175#79): " + Guide.TIPS.earn_coins)
	materials.coins = int(price.coins)
	_check(Guide.step(materials, now) == "upgrade", "guide: Lv2's crops and coins, hens in the coop -> Scott's upgrade")
	var upgraded := ParcelFarm.apply(rules, materials, [{"type": "upgrade_farm"}], now)
	_check(upgraded.ok and Guide.step(upgraded.state, now) == "request" and Guide.stage(upgraded.state, now) == "request",
		"guide: upgraded -> on to 0.4.6's first request (C-190)")
	var again: Dictionary = upgraded.state.duplicate(true)
	again.drops = [{"id": 9, "item": "egg", "amount": 1, "building": 3, "animal": 0, "spot": 0, "ready_at": now}]
	again.drop_seq = 9
	again.requests_done = 1
	_check(Guide.stage(again, now) == "barn" or Guide.stage(again, now) == "request",
		"guide: eggs after the first request do not bring the egg step back (Lv3 asks for eggs): %s" % Guide.stage(again, now))
	_guide_046(upgraded.state, now)
	var early: Dictionary = materials.duplicate(true)
	early.buildings = early.buildings.filter(func(b): return b.type != "coop")
	_check(Guide.step(early, now) == "coop", "guide: materials for the upgrade but no coop yet -> the coop first (its blueprint kept)")
	for key: String in ["build", "till", "sow", "well", "water", "water_pail", "harvest", "sell", "coop", "feed", "place_hen",
			"buy_seeds", "egg", "sell_egg", "gather_upgrade", "upgrade", "upgrade_hens", "sell_for_coins", "earn_coins", "request", "barn_coins",
			"barn_blueprint", "gather_barn", "barn", "feed_cows", "pen_coins", "pen_blueprint", "gather_pen",
			"sheep_pen", "gather_herbs", "feed_sheep"]:
		_check(not Guide.text(key).is_empty(), "guide: copy for " + key)
	for key: String in ["sell", "buy_seeds", "sell_egg", "gather_upgrade", "upgrade", "upgrade_hens", "sell_for_coins", "earn_coins",
			"request", "barn_coins", "barn_blueprint", "gather_barn", "pen_coins", "pen_blueprint", "gather_pen"]:
		_check(not Guide.map_text(key).is_empty(), "guide: the map's line for " + key)
	for key: String in ["build", "till", "sow", "well", "water", "water_pail", "harvest", "coop", "feed", "place_hen", "egg", "barn", "feed_cows",
			"sheep_pen", "gather_herbs", "feed_sheep", "blueprint", "pen_requests", ""]:
		_check(Guide.map_text(key).is_empty(), "guide: no map line for '%s' (taught on the parcel, or gone)" % key)

## C-190 (0.4.6 run-through): past the Lv2 upgrade the guide asks for a first request at the Request Board, the barn, its
## cows fed while the sheep pen waits, the pen built and its sheep fed with Wild Herb; then nothing, and once this device saw
## that, selling the wool does not bring feeding back. The cows' feed and amount come from the rules (C-231: 5 corn).
## SEN-C-776: the barn's blueprint free at Scott's from Lv3, then its Timber and Stone, then its 600 coins; the pen's from
## Lv5, then 15 Timber, 15 Stone and 1,200 coins; the levels between are the upgrade's steps. SEN-C-775 (R15): a barn or pen
## without animals asks for no feeding.
func _guide_046(lv2: Dictionary, now: int) -> void:
	var rules := ParcelFarm.rules()
	var cow_feed := str(rules.buildings.barn.livestock.feed)
	var cow_amount := int(rules.buildings.barn.livestock.feed_amount)
	var state: Dictionary = lv2.duplicate(true)
	state.requests_done = 1
	state.coins = 599
	state.land_steps = 7   # the barn and the pen beside the coop: the whole median parcel's land
	_check(Guide.stage(state, now) == "barn" and Guide.step(state, now) == "", "guide 0.4.6: a request delivered at Lv2 -> Lv3's goods (eggs, fish), nothing said")
	state.level = 3
	_check(Guide.step(state, now) == "barn_blueprint", "guide 0.4.6: Lv3 -> Scott's Barn Blueprint")
	var lv1: Dictionary = state.duplicate(true)
	lv1.level = 1
	lv1.requests_done = 0
	_check(Guide.stage(lv1, now) == "upgrade", "guide 0.4.6: Lv1 still upgrades first")
	var bought := ParcelFarm.apply(rules, state, [{"type": "claim_blueprint", "blueprint": "barn"}], now)
	_check(bought.ok and bought.state.coins == 599, "guide 0.4.6: Scott gives the barn's blueprint, free (%s)" % bought.get("code", ""))
	if not bought.ok: return
	state = bought.state
	_check(Guide.stage(state, now) == "barn" and Guide.step(state, now) == "gather_barn", "guide 0.4.6: blueprint, no Timber and Stone -> gather them")
	state.bag.wood = 20
	state.bag.stone = 10
	_check(Guide.step(state, now) == "barn_coins", "guide 0.4.6: blueprint and materials, 599 coins -> save up for the barn")
	state.coins = 600
	_check(Guide.step(state, now) == "barn", "guide 0.4.6: blueprint, materials and 600 coins -> Build Barn")
	state.bag[cow_feed] = cow_amount
	var built := ParcelFarm.apply(rules, state, [{"type": "place_building", "building": "barn", "x": 20, "y": 20, "rotation": 0}], now)
	_check(built.ok, "guide 0.4.6: the barn goes down (%s)" % built.get("code", ""))
	if not built.ok: return
	state = built.state
	var barn_id := int(state.buildings.back().id)
	_check(Guide.stage(state, now) == "sheep_pen" and Guide.step(state, now) == "grow_upgrade", "guide 0.4.6: an empty barn -> Lv4's corn, not Feed")
	state.buildings.back().animals = ["cow"]
	_check(Guide.stage(state, now) == "sheep_pen" and Guide.step(state, now) == "feed_cows", "guide 0.4.6: a cow and a feed -> feed the cows")
	var fed := ParcelFarm.apply(rules, state, [{"type": "feed", "building": barn_id}], now)
	_check(fed.ok, "guide 0.4.6: the cows eat (%s)" % fed.get("code", ""))
	if not fed.ok: return
	state = fed.state
	state.bag[cow_feed] = cow_amount
	# SEN-C-776: the pen's blueprint waits for Lv5; Lv4 asks for 6 corn first (a cow's 5 are not enough).
	_check(Guide.step(state, now) == "grow_upgrade", "guide 0.4.6: a cow giving milk at Lv3 -> Lv4's crops")
	_check(Guide.TIPS.feed_cows.contains("Feed"), "guide 0.4.6: the line names the key")
	state.drops = []
	state.bag[cow_feed] = cow_amount - 1
	_check(Guide.step(state, now) == "grow_upgrade", "guide 0.4.6: short of a feed -> the pen's next need (the upgrade)")
	state.level = 5
	_check(Guide.step(state, now) == "pen_blueprint", "guide 0.4.6: Lv5 -> Scott's Sheep Pen Blueprint")
	var pen_bought := ParcelFarm.apply(rules, state, [{"type": "claim_blueprint", "blueprint": "sheep_pen"}], now)
	_check(pen_bought.ok, "guide 0.4.6: Scott gives the pen's blueprint (%s)" % pen_bought.get("code", ""))
	if not pen_bought.ok: return
	state = pen_bought.state
	_check(Guide.step(state, now) == "gather_pen", "guide 0.4.6: the pen's blueprint, short of materials -> gather them")
	state.bag.wood = 15
	state.bag.stone = 15
	state.coins = 1199
	_check(Guide.step(state, now) == "pen_coins", "guide 0.4.6: materials, 1,199 coins -> save up for the pen")
	state.coins = 1200
	_check(Guide.stage(state, now) == "sheep_pen" and Guide.step(state, now) == "sheep_pen", "guide 0.4.6: blueprint, materials and coins -> Build Sheep Pen")
	state.drops = []
	state.bag[cow_feed] = cow_amount * 2
	_check(Guide.step(state, now) == "sheep_pen", "guide 0.4.6: the pen ready to build comes before idle cows (C-190 run-through)")
	state.bag.wood = 0
	_check(Guide.step(state, now) == "gather_pen", "guide 0.4.6: ... and so do its Timber and Stone")
	state.bag.wood = 15
	var penned := ParcelFarm.apply(rules, state, [{"type": "place_building", "building": "sheep_pen", "x": 20, "y": 30, "rotation": 0}], now)
	_check(penned.ok, "guide 0.4.6: the pen goes down (%s)" % penned.get("code", ""))
	if not penned.ok: return
	state = penned.state
	var pen_id := int(state.buildings.back().id)
	_check(Guide.stage(state, now) == "feed_sheep" and Guide.step(state, now) == "", "guide 0.4.6: an empty pen -> its row open, nothing to feed yet")
	state.buildings.back().animals = ["sheep"]
	_check(Guide.stage(state, now) == "feed_sheep" and Guide.step(state, now) == "gather_herbs", "guide 0.4.6: a pen, no herbs -> gather Wild Herb")
	state.bag.wild_herb = int(rules.buildings.sheep_pen.livestock.feed_amount)   # SEN-C-775: 4 a meal
	_check(Guide.step(state, now) == "feed_sheep", "guide 0.4.6: a meal of Wild Herb -> feed the sheep")
	var sheep_fed := ParcelFarm.apply(rules, state, [{"type": "feed", "building": pen_id}], now)
	_check(sheep_fed.ok, "guide 0.4.6: the sheep eat (%s)" % sheep_fed.get("code", ""))
	if not sheep_fed.ok: return
	state = sheep_fed.state
	_check(Guide.stage(state, now) == "" and Guide.step(state, now) == "", "guide 0.4.6: the sheep fed -> nothing left")
	state.drops = []
	state.bag.wool = 1
	_check(Guide.stage(state, now) == "", "guide 0.4.6: wool in the bag -> nothing left")
	state.bag.erase("wool")
	state.bag.wild_herb = int(rules.buildings.sheep_pen.livestock.feed_amount)
	_check(Guide.stage(state, now) == "feed_sheep" and Guide.step(state, now) == "feed_sheep", "guide 0.4.6: the wool sold -> the save asks for feeding again")
	_check(Guide.step(state, now, true) == "", "guide 0.4.6: ... which a device that saw every row done does not show")
	state.crops = {"10,10": {"crop": "crop_carrot", "planted_at": now - 120000, "ripe_at": now - 60000}}
	_check(Guide.step(state, now, true) == "harvest", "guide 0.4.6: a ripe carrot still asks for Harvest past the rows")
	# The three lines PM changed from the draft on C-190#29 (C-45).
	_check(Guide.TIPS.request == "Tap Washington Square on the map and deliver a request at the Request Board."
		and Guide.TIPS.barn_coins == "Save up coins for the Barn. Deliver requests and sell at Washington Square."
		and Guide.TIPS.pen_coins == "Save up coins for the Sheep Pen. Deliver requests and sell at Washington Square.",
		"guide 0.4.6: the card's lines (C-190#29; SEN-C-776: the coins go into the building now, drafts for PM)")
	# Rules without the 0.4.6 content skip it.
	var bare := rules.duplicate(true)
	bare.requests = {}
	bare.economy.blueprints.erase("barn")
	bare.economy.blueprints.erase("sheep_pen")
	_check(Guide._stage_past_upgrade(lv2, bare) == "", "guide 0.4.6: no board, barn or pen in the rules -> nothing past the upgrade")

## C-138: a sown carrot goes through stages 1..6 (stage 0 is tilled soil with nothing sown). Sowing to root thickening
## take a fifth of the growing time each; maturity starts exactly when the carrot ripens (Harvest opens).
## C-151: the time counts from watering; a carrot not watered stays at sowing.
func _crop_stages() -> void:
	var rules := ParcelFarm.rules()
	var state: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	for command in [{"type": "till", "cell": "10,10"}, {"type": "sow", "cell": "10,10", "crop": "crop_carrot"}]:
		state = ParcelFarm.apply(rules, state, [command], T0 - 90000).state
	_check(CropArt.stage_of(state.crops["10,10"], T0 + 86400000) == 1, "stages: not watered, it stays at sowing")
	state = _wet(rules, state, ["10,10"], T0)
	var crop: Dictionary = state.crops["10,10"]
	_check(crop.ripe_at - crop.watered_at == 60000 and crop.watered_at == T0, "stages: the carrot ripens 60 s after watering")
	_check(CropArt.STAGES.size() == 7 and CropArt.MATURE == 6, "stages: seven, the last one mature")
	var seen: Array = []
	for second in range(0, 61):
		var stage := CropArt.stage_of(crop, T0 + second * 1000)
		if seen.is_empty() or seen.back() != stage: seen.append(stage)
	_check(seen == [1, 2, 3, 4, 5, 6], "stages: sowing to maturity in order: %s" % [seen])
	var starts := [0, 12000, 24000, 36000, 48000, 60000]
	for i in starts.size():
		_check(CropArt.stage_of(crop, T0 + starts[i]) == i + 1 and (i == 0 or CropArt.stage_of(crop, T0 + starts[i] - 1) == i),
			"stages: stage %d starts %d s after sowing" % [i + 1, starts[i] / 1000])
	_check(CropArt.stage_of(crop, T0 + 59999) == 5 and ParcelFarm.apply(rules, state, [{"type": "harvest", "cell": "10,10"}], T0 + 59999).code == "NOT_RIPE",
		"stages: not mature and not harvestable a moment before ripe")
	_check(CropArt.stage_of(crop, T0 + 60000) == CropArt.MATURE and ParcelFarm.apply(rules, state, [{"type": "harvest", "cell": "10,10"}], T0 + 60000).ok,
		"stages: mature exactly when harvestable")
	_check(CropArt.stage_of(crop, T0 + 86400000) == CropArt.MATURE, "stages: stays mature")
	_check(CropArt.stage_of(crop, T0 - 5000) == 1, "stages: a clock behind the sowing shows sowing")
	_check(ParcelFarm.normalize(JSON.parse_string(JSON.stringify(state))).crops["10,10"] == crop, "stages: a JSON round trip keeps the watering")
	# A carrot sown before C-138 and C-151: the save has only planted_at / ripe_at, so it lands by how long it has grown.
	var legacy := {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 60000}
	var old := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(state.merged({"crops": {"10,10": legacy}}, true))))
	_check(old.crops["10,10"] == legacy and CropArt.stage_of(old.crops["10,10"], T0 + 40000) == 4, "stages: an existing save reads unchanged, 40 s in -> root shoulders")
	_check(rules.crops.crop_carrot == {"seed": "seed_carrot", "grow_seconds": 60, "yield": 1, "energy": 3} and rules.economy.sell_prices.crop_carrot == 12,
		"stages: seed, growing time, yield and price unchanged (C-148 adds the carrot's 3 Energy)")

## C-138: every tilled cell is one 1×1 soil block, dry or wet, with its carrot stage on it.
func _crop_art() -> void:
	var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x, 0, -cell.y), 0.8)
	var crops := {"2,1": {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 60000},
		"3,1": {"crop": "crop_carrot", "planted_at": T0 - 60000, "ripe_at": T0},
		"4,1": {"crop": "crop_carrot", "planted_at": T0 - 60000, "ripe_at": ParcelFarm.NEVER, "watered_at": null}}
	art.sync({"1,1": CropArt.DRY, "2,1": CropArt.DRY, "3,1": CropArt.DRY, "4,1": CropArt.DRY}, crops, T0 + 13000)
	_check(art.counts() == {"soil": {"dry": 4, "wet": 0}, "stages": [1, 1, 1, 0, 0, 0, 1]}, "art: four dry blocks, tilled / sowing (not watered) / emergence / mature: %s" % [art.counts()])
	art.sync({"1,1": CropArt.WET, "2,1": CropArt.WET, "3,1": CropArt.DRY}, crops, T0 + 13000)
	_check(art.counts().soil == {"dry": 1, "wet": 2}, "art: wet blocks are drawn as wet")
	var dry: CropArt.Layer = art._soil[CropArt.DRY]
	var wet: CropArt.Layer = art._soil[CropArt.WET]
	_check(dry.count() == 1 and wet.count() == 2, "art: one block per tilled cell")
	var block := dry.mesh.get_aabb()
	_check(block.size.x <= 1.0 and block.size.z <= 1.0 and block.size.x >= 0.9, "art: a block covers one cell and no more: %s" % [block.size])
	_check(CropArt.SOIL_COLORS.wet.get_luminance() < CropArt.SOIL_COLORS.dry.get_luminance(), "art: wet soil is darker")
	art.sync({}, {}, T0)
	_check(art.counts() == {"soil": {"dry": 0, "wet": 0}, "stages": [0, 0, 0, 0, 0, 0, 0]}, "art: nothing tilled, nothing drawn")
	art.free()

## C-141 (the C-140 design, SEN-Q-321): every plant stage draws with the sway shader on the stage's painted atlas,
## the bend spans the stage mesh's own height, only the mature stage sways; soil keeps its imported look. A shake
## sticks to its plant through redraws (also into its next stage) for 1.2 s; off clears it.
func _crop_sway() -> void:
	var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x, 0, -cell.y), 0.8)
	var layers: Array = art._stages
	var shaded := true
	for stage in range(1, layers.size()):
		var layer: CropArt.Layer = layers[stage]
		var mat := layer.material_override as ShaderMaterial
		var painted := layer.mesh.surface_get_material(0) as StandardMaterial3D
		var box := layer.mesh.get_aabb()
		shaded = shaded and mat != null and mat.shader == CropArt.SWAY_SHADER and layer.custom \
			and mat.get_shader_parameter(&"albedo_tex") == painted.albedo_texture and painted.albedo_texture != null \
			and is_equal_approx(mat.get_shader_parameter(&"roughness"), painted.roughness) \
			and is_equal_approx(mat.get_shader_parameter(&"plant_base"), box.position.y) and is_equal_approx(mat.get_shader_parameter(&"plant_top"), box.end.y) \
			and art.ripe_layer(stage) == (stage == CropArt.MATURE) and bool(mat.get_shader_parameter(&"sway_enabled"))
	_check(shaded, "sway: six plant layers on the sway shader with their atlas, mesh height and ripe flag (mature only)")
	var soil_plain := true
	for layer: CropArt.Layer in [art._soil[CropArt.DRY], art._soil[CropArt.WET], art._contact]:
		soil_plain = soil_plain and not layer.material_override is ShaderMaterial and not layer.custom
	_check(soil_plain, "sway: soil blocks and collars keep their materials")
	var ripe := {"crop": "crop_carrot", "planted_at": T0 - 60000, "ripe_at": T0}
	var young := {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 60000}
	var soil := {"1,1": CropArt.WET, "2,1": CropArt.WET, "3,1": CropArt.DRY}
	art.sync(soil, {"1,1": ripe, "2,1": young}, T0 + 13000)
	art.set_clock(5.0)
	_check(is_equal_approx(layers[1].material_override.get_shader_parameter(&"crop_clock"), 5.0)
		and is_equal_approx(layers[CropArt.MATURE].material_override.get_shader_parameter(&"crop_clock"), 5.0), "sway: the clock reaches every stage's material")
	art.shake(Vector2i(1, 1), Vector2(0.6, 0.8))
	art.shake(Vector2i(3, 1), Vector2(1, 0))
	art.shake(Vector2i(9, 9), Vector2(1, 0))
	_check(art.shake_of(Vector2i(1, 1)) == {"push": Vector2(0.6, 0.8), "at": 5.0}, "sway: a drawn plant takes the shake at the current clock")
	_check(art.shake_of(Vector2i(3, 1)).is_empty() and art.shake_of(Vector2i(9, 9)).is_empty(), "sway: bare soil and empty ground take none")
	art.set_clock(6.1)
	art.sync(soil, {"1,1": ripe, "2,1": young}, T0 + 25000)
	_check(not art.shake_of(Vector2i(1, 1)).is_empty() and art.counts().stages == [1, 0, 0, 1, 0, 0, 1], "sway: a redraw keeps a live shake, the young carrot one stage on")
	art.shake(Vector2i(2, 1), Vector2(0, 0.67))
	art.set_clock(7.2)
	art.sync(soil, {"1,1": ripe, "2,1": young}, T0 + 37000)
	_check(art.shake_of(Vector2i(1, 1)).is_empty() and art.shake_of(Vector2i(2, 1)).at == 6.1, "sway: 1.2 s after its trigger a shake is dropped, a later one stays into the next stage")
	art.set_sway(false)
	_check(art.shake_of(Vector2i(2, 1)).is_empty() and not bool(layers[CropArt.MATURE].material_override.get_shader_parameter(&"sway_enabled")),
		"sway: off stops every plant and clears the shakes")
	art.set_sway(true)
	_check(bool(layers[1].material_override.get_shader_parameter(&"sway_enabled")), "sway: on again")
	_crop_sway_late(art, soil, {"1,1": ripe, "2,1": young})
	art.free()

## C-208: a field of 10 × 9 cells (chunks of 4 × 4, those on its edges partly filled) draws every soil block, collar
## and plant once, in the batch of its own chunk; every batch keeps the layer's material and mesh, casts no shadow and
## grows its box by the margin. A shake reaches the plant's own batch; a smaller field empties the chunks it left and
## hides them.
func _crop_chunks() -> void:
	var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x * 0.8, 0, -cell.y * 0.8), 0.8)
	var soil := {}
	var crops := {}
	for y in range(2, 11):
		for x in range(3, 13):
			var key := ParcelFarm.key(Vector2i(x, y))
			soil[key] = CropArt.WET if (x + y) % 3 == 0 else CropArt.DRY
			# Bare, sowing, emergence (13 s of 60 in) and mature cells side by side.
			match posmod(x, 4):
				1: crops[key] = {"crop": "crop_carrot", "planted_at": T0, "ripe_at": ParcelFarm.NEVER, "watered_at": null}
				2: crops[key] = {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 60000}
				3: crops[key] = {"crop": "crop_carrot", "planted_at": T0 - 60000, "ripe_at": T0}
	art.sync(soil, crops, T0 + 13000)
	_check(art.counts() == {"soil": {"dry": 60, "wet": 30}, "stages": [27, 18, 18, 0, 0, 0, 27]}, "chunks: 90 cells drawn: %s" % [art.counts()])
	var layers: Array = [art._contact, art._soil[CropArt.DRY], art._soil[CropArt.WET]] + art._stages.slice(1)
	var kept := true
	for layer: CropArt.Layer in layers:
		for chunk: Vector2i in layer.chunks:
			var batch: MultiMeshInstance3D = layer.chunks[chunk]
			kept = kept and batch.get_parent() == layer and batch.multimesh.mesh == layer.mesh and batch.material_override == layer.material_override \
				and batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and is_equal_approx(batch.extra_cull_margin, 0.2) \
				and batch.multimesh.use_custom_data == layer.custom and batch.multimesh.use_colors == (layer == art._contact) and batch.transform == Transform3D.IDENTITY
	# Where each cell went (the headless renderer keeps no instance transforms to read back; _fill writes each one
	# with _transform(cell), as before C-208).
	var placed := true
	var slots := {}
	for where: Dictionary in [art._collar_at, art._soil_at, art._plant_at]:
		for cell: Vector2i in where:
			var at: Array = where[cell]
			var layer: CropArt.Layer = at[3]
			placed = placed and at[0] == layer.chunks.get(CropArt.chunk_of(cell)) and int(at[1]) < (at[0] as MultiMeshInstance3D).multimesh.instance_count \
				and bool(at[2]) == (layer in art._stages) and not slots.has([at[0], at[1]])
			slots[[at[0], at[1]]] = true
	var drawn := {}
	for layer: CropArt.Layer in layers: drawn[layer] = layer.count()
	_check(kept, "chunks: every batch keeps its layer's mesh, material, data and origin, casts no shadow, grows its box 0.2 m")
	_check(placed and slots.size() == 90 + 90 + 63, "chunks: every collar, soil block and plant has its own instance in its own chunk")
	_check(drawn.get(art._contact) == 90 and drawn.get(art._soil[CropArt.DRY]) == 60 and drawn.get(art._soil[CropArt.WET]) == 30
		and drawn.get(art._stages[1]) == 18 and drawn.get(art._stages[2]) == 18 and drawn.get(art._stages[CropArt.MATURE]) == 27,
		"chunks: each collar, soil block and plant drawn once")
	_check(art._contact.chunks.size() == 12 and CropArt.chunk_of(Vector2i(-1, -2)) == Vector2i(-1, -1) and CropArt.chunk_of(Vector2i(4, 3)) == Vector2i(1, 0),
		"chunks: 10 × 9 cells from (3, 2) fall in 4 × 3 chunks of 4, negative cells round down")
	var cell := Vector2i(7, 5)
	var at: Array = art._plant_at[cell]
	_check(at[3] == art._stages[CropArt.MATURE] and at[0] == art._stages[CropArt.MATURE].chunks[CropArt.chunk_of(cell)],
		"chunks: a ripe plant is found in its own chunk's batch")
	var wet_collar: Array = art._collar_at[Vector2i(3, 3)]
	var dry_collar: Array = art._collar_at[Vector2i(4, 3)]
	_check(art._soil_at[Vector2i(3, 3)][3] == art._soil[CropArt.WET] and art._soil_at[Vector2i(4, 3)][3] == art._soil[CropArt.DRY]
		and wet_collar[3] == art._contact and dry_collar[0] == art._contact.chunks[Vector2i(1, 0)], "chunks: soil and collars are found in their chunks")
	art.shake(cell, Vector2(1, 0))
	_check(not art.shake_of(cell).is_empty() and art.shake_data(cell).r == 1.0, "chunks: a plant in any chunk takes a shake")
	art.sync({"4,4": CropArt.DRY}, {}, T0)
	var emptied := true
	for layer: CropArt.Layer in layers:
		for chunk: Vector2i in layer.chunks:
			var batch: MultiMeshInstance3D = layer.chunks[chunk]
			var used: bool = layer == art._contact or layer == art._soil[CropArt.DRY]
			emptied = emptied and (batch.multimesh.instance_count == 1 and batch.visible if used and chunk == Vector2i(1, 1)
				else batch.multimesh.instance_count == 0 and not batch.visible)
	_check(emptied, "chunks: a smaller field leaves the other chunks empty and hidden")
	_check(not art._plant_at.has(cell), "chunks: a plant no longer drawn is not tracked")
	art.free()

## C-265: the scene redraws every 0.25 s; a field drawn as before rewrites no chunk, a carrot reaching its next stage
## rewrites the two chunks it leaves and joins, watering one cell its dry, wet and collar chunks; every cell stays where
## a full redraw would put it, a shake stays on its plant, and pops and wet fades go on over the redraw.
## next_stage_at is the first moment stage_of changes, NEVER for a ripe or unwatered carrot.
func _crop_redraws() -> void:
	var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x * 0.8, 0, -cell.y * 0.8), 0.8)
	root.add_child(art)
	var soil := {}
	var crops := {}
	for y in range(0, 8):
		for x in range(0, 8):
			var key := ParcelFarm.key(Vector2i(x, y))
			soil[key] = CropArt.WET
			crops[key] = {"crop": "crop_carrot", "planted_at": T0 - 60000, "watered_at": T0 - 60000, "ripe_at": T0}
	# One young carrot at (1, 1), 11 s after watering: emergence starts at 12 s.
	var young := {"crop": "crop_carrot", "planted_at": T0, "watered_at": T0, "ripe_at": T0 + 60000}
	crops["1,1"] = young
	art.sync(soil, crops, T0 + 11000)
	_check(art.rewritten == 4 * 3 + 1 and art.counts().stages == [0, 1, 0, 0, 0, 0, 63],
		"redraws: the first draw writes every chunk (4 wet, 4 collar, 4 + 1 plant): %d" % art.rewritten)
	_check(art.next_change_ms == T0 + 12000, "redraws: the next change is the young carrot's emergence at 12 s")
	# C-267: carrot_stages.glb carries Godot's LODs, but every chunk keeps the full meshes (the LODs saved no GPU, C-267#40).
	var chunks: Array = []
	for layer in [art._contact, art._soil[CropArt.WET], art._stages[1], art._stages[CropArt.MATURE]]: chunks.append_array(layer.chunks.values())
	var maturity := art._stages[CropArt.MATURE].mesh as ArrayMesh
	_check(not chunks.is_empty() and chunks.all(func(batch: MultiMeshInstance3D): return batch.lod_bias == CropArt.LOD_BIAS)
		and not (RenderingServer.mesh_get_surface(maturity.get_rid(), 0).get("lods", []) as Array).is_empty(),
		"C-267: the carrot meshes have LODs and every chunk draws them at full detail (lod_bias %s)" % CropArt.LOD_BIAS)
	var before := [art._soil_at.duplicate(), art._collar_at.duplicate(), art._plant_at.duplicate()]
	art.sync(soil, crops, T0 + 11500)
	_check(art.rewritten == 0 and [art._soil_at, art._collar_at, art._plant_at] == before, "redraws: the same field rewrites nothing")
	art.set_clock(3.0)
	art.shake(Vector2i(6, 6), Vector2(1, 0))
	art.shake(Vector2i(1, 1), Vector2(0, 1))
	art.sync(soil, crops, T0 + 12000)
	_check(art.rewritten == 2 and art._plant_at[Vector2i(1, 1)][3] == art._stages[2] and art._plant_at[Vector2i(6, 6)] == before[2][Vector2i(6, 6)],
		"redraws: emergence rewrites the sowing and emergence chunks only, the others keep their slots")
	_check(art.shake_of(Vector2i(6, 6)).at == 3.0 and art.shake_of(Vector2i(1, 1)).push == Vector2(0, 1), "redraws: shakes stay on their plants")
	var dry := soil.duplicate()
	dry["5,6"] = CropArt.DRY
	crops["5,6"] = {"crop": "crop_carrot", "planted_at": T0, "ripe_at": ParcelFarm.NEVER, "watered_at": null}
	art.sync(dry, crops, T0 + 12000)
	_check(art.rewritten == 5 and art._soil_at[Vector2i(5, 6)][3] == art._soil[CropArt.DRY] and art._collar_at.has(Vector2i(5, 6)),
		"redraws: a dry carrot rewrites its wet, dry, collar and both plant chunks: %d" % art.rewritten)
	var full := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x * 0.8, 0, -cell.y * 0.8), 0.8)
	full.sync(dry, crops, T0 + 12000)
	var same := true
	var mine: Array = [art._contact, art._soil[CropArt.DRY], art._soil[CropArt.WET]] + art._stages.slice(1)
	var theirs: Array = [full._contact, full._soil[CropArt.DRY], full._soil[CropArt.WET]] + full._stages.slice(1)
	for pair: Array in [[art._soil_at, full._soil_at], [art._collar_at, full._collar_at], [art._plant_at, full._plant_at]]:
		same = same and pair[0].size() == pair[1].size()
		for cell: Vector2i in pair[1]:
			var a: Array = pair[0].get(cell, [])
			var b: Array = pair[1][cell]
			same = same and a.size() == 4 and a[0].name == b[0].name and a[1] == b[1] and a[2] == b[2] and mine.find(a[3]) == theirs.find(b[3]) \
				and (a[0] as MultiMeshInstance3D).multimesh.instance_count == (b[0] as MultiMeshInstance3D).multimesh.instance_count
	_check(same, "redraws: after them every cell sits where one full draw puts it")
	full.free()
	art.pop(Vector2i(2, 2), &"soil")
	art.sync(dry, crops, T0 + 12000)
	_check(art.rewritten == 0 and art._pops.has(Vector2i(2, 2)), "redraws: a pop goes on through a redraw that changes nothing")
	soil.erase("7,7")
	crops.erase("7,7")
	dry.erase("7,7")
	art.sync(dry, crops, T0 + 12000)
	_check(art.rewritten == 3 and not art._soil_at.has(Vector2i(7, 7)) and not art._plant_at.has(Vector2i(7, 7)) and not art._collar_at.has(Vector2i(7, 7)),
		"redraws: a cell no longer tilled leaves its three chunks and is not tracked")
	# C-231's crops go through the same chunk diff: a ripe carrot becomes a ripe wheat and another a young pumpkin, then
	# the wheat a carrot again (the carrot's layers draw first, so the wheat chunk emptied after must not drop the cell).
	crops["3,3"] = {"crop": "crop_wheat", "planted_at": T0 - 60000, "watered_at": T0 - 60000, "ripe_at": T0}
	crops["4,4"] = {"crop": "crop_pumpkin", "planted_at": T0, "watered_at": T0, "ripe_at": T0 + 60000}
	art.sync(dry, crops, T0 + 12000)
	_check(art.rewritten == 4 and art._plant_at[Vector2i(3, 3)][3] == art.stage_layer("crop_wheat", 6)
		and art._plant_at[Vector2i(4, 4)][3] == art.stage_layer("crop_pumpkin", 2) and art.next_change_ms == T0 + 24000,
		"redraws: two crops replaced rewrite only the two carrot chunks and their new crops' chunks: %d" % art.rewritten)
	crops["3,3"] = crops["2,3"]
	art.sync(dry, crops, T0 + 12000)
	_check(art.rewritten == 2 and art._plant_at[Vector2i(3, 3)][3] == art._stages[CropArt.MATURE],
		"redraws: the wheat back to a carrot keeps the carrot's slot: %d" % art.rewritten)
	_check(_drawn_as_full(art, dry, crops, T0 + 12000), "redraws: with several crops every cell sits where one full draw puts it")
	art.free()
	# next_stage_at against stage_of, every 250 ms from before watering to after ripe, for a 60 s and an odd 7 s growth.
	var exact := true
	for crop: Dictionary in [young, {"crop": "crop_carrot", "planted_at": T0, "watered_at": T0 + 3, "ripe_at": T0 + 7003}]:
		for now in range(T0 - 2000, T0 + 64000, 250):
			var next := CropArt.next_stage_at(crop, now)
			var stage := CropArt.stage_of(crop, now)
			if stage == CropArt.MATURE:
				exact = exact and next == ParcelFarm.NEVER
				continue
			exact = exact and next > now and CropArt.stage_of(crop, next) != stage and CropArt.stage_of(crop, next - 1) == stage
	_check(exact, "redraws: next_stage_at is the first moment the stage changes")
	_check(CropArt.next_stage_at({"crop": "crop_carrot", "planted_at": T0, "ripe_at": ParcelFarm.NEVER, "watered_at": null}, T0) == ParcelFarm.NEVER,
		"redraws: an unwatered carrot changes only when watered")

## Whether every cell `art` drew sits where one full draw of the same save puts it (same chunk, slot, turn and layer).
func _drawn_as_full(art: CropArt, soil: Dictionary, crops: Dictionary, now_ms: int) -> bool:
	var full := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x * 0.8, 0, -cell.y * 0.8), 0.8)
	full.sync(soil, crops, now_ms)
	var mine: Array = [art._contact, art._soil[CropArt.DRY], art._soil[CropArt.WET]]
	var theirs: Array = [full._contact, full._soil[CropArt.DRY], full._soil[CropArt.WET]]
	for crop: String in CropArt.CROPS:
		mine.append_array(art._crop_stages[crop].slice(1))
		theirs.append_array(full._crop_stages[crop].slice(1))
	var same := true
	for pair: Array in [[art._soil_at, full._soil_at], [art._collar_at, full._collar_at], [art._plant_at, full._plant_at]]:
		same = same and pair[0].size() == pair[1].size()
		for cell: Vector2i in pair[1]:
			var a: Array = pair[0].get(cell, [])
			var b: Array = pair[1][cell]
			same = same and a.size() == 4 and a[0].name == b[0].name and a[1] == b[1] and a[2] == b[2] and mine.find(a[3]) == theirs.find(b[3]) \
				and (a[0] as MultiMeshInstance3D).multimesh.instance_count == (b[0] as MultiMeshInstance3D).multimesh.instance_count
	full.free()
	return same

## V-652: Compatibility (GLES3) keeps MultiMesh custom data as truncated half floats (PackedByteArray.encode_half
## truncates the same way). However long the scene has run, the stored trigger time survives that and the shader's
## wrapped shake clock puts the first peak where it belongs; a shake over is written still without waiting for a redraw.
func _crop_sway_late(art: CropArt, soil: Dictionary, crops: Dictionary) -> void:
	var half := PackedByteArray()
	half.resize(2)
	var mat := art._stages[CropArt.MATURE].material_override as ShaderMaterial
	_check(is_equal_approx(mat.get_shader_parameter(&"shake_wrap"), CropArt.SHAKE_WRAP_S) and is_equal_approx(mat.get_shader_parameter(&"shake_len"), CropArt.SHAKE_S),
		"sway late: the shader wraps and ends shakes on the art's numbers")
	var exact := true
	var peaks := true
	var worst := 0.0
	# 9 s, 10 min, 25 min, 50 min, 20 h in, and just either side of a wrap.
	for start: float in [9.0, 600.37, 1500.0, 3000.37, 72000.9, 3 * CropArt.SHAKE_WRAP_S - 0.01, 3 * CropArt.SHAKE_WRAP_S + 0.004]:
		art.sync(soil, crops, T0 + 61000)
		art.set_clock(start)
		art.shake(Vector2i(1, 1), Vector2(1, 0))
		# What _write_shake hands the MultiMesh (the headless dummy renderer keeps no custom data to read back).
		var stored := art.shake_data(Vector2i(1, 1)).b
		half.encode_half(0, stored)
		exact = exact and art.shake_data(Vector2i(1, 1)).r == 1.0 and half.decode_half(0) == stored and stored >= 0.0 \
			and stored < CropArt.SHAKE_WRAP_S
		for elapsed: float in [0.0, 0.11, 0.5, 1.1]:
			art.set_clock(start + elapsed)
			var t := fposmod(float(mat.get_shader_parameter(&"shake_clock")) - half.decode_half(0), CropArt.SHAKE_WRAP_S)
			worst = maxf(worst, absf(t - elapsed))
			peaks = peaks and t >= elapsed - 0.001 and t <= elapsed + CropArt.SHAKE_STEP_S + 0.001
	_check(exact, "sway late: every stored trigger time is exact in a half float and inside the wrap")
	_check(peaks, "sway late: the shake runs on time however long the scene has run (worst %.4f s)" % worst)
	art.set_clock(art.clock + CropArt.SHAKE_S)
	_check(art.shake_of(Vector2i(1, 1)).is_empty() and art.shake_data(Vector2i(1, 1)) == Color(0, 0, 0, 0),
		"sway late: a shake over is written still by the clock alone, so it cannot come round on the next wrap")

## C-211 MS-07: a watered cell's soil turns from dry to wet (300) on its own block while the wet batch leaves it out,
## three drops splash off it; tilled soil puffs four grains of dust. Reduced: the soil is simply wet, nothing flies.
## C-632: `a` and `b` draw with the same pipelines: the same kind of node, mesh format, shadow, and materials alike in
## everything a StandardMaterial3D's shader is made from (its values aside).
func _drawn_alike(a: GeometryInstance3D, b: GeometryInstance3D) -> bool:
	if a.get_class() != b.get_class() or a.cast_shadow != b.cast_shadow: return false
	var mesh_a: Mesh = a.get("mesh")
	var mesh_b: Mesh = b.get("mesh")
	if mesh_a.get_class() != mesh_b.get_class() or mesh_a.get_surface_count() != mesh_b.get_surface_count(): return false
	for s in mesh_a.get_surface_count():
		if RenderingServer.mesh_get_surface(mesh_a.get_rid(), s).get("format") \
				!= RenderingServer.mesh_get_surface(mesh_b.get_rid(), s).get("format"): return false
		var m_a: Material = a.material_override if a.material_override != null else mesh_a.surface_get_material(s)
		var m_b: Material = b.material_override if b.material_override != null else mesh_b.surface_get_material(s)
		if m_a.get_class() != m_b.get_class(): return false
		for property in ["shading_mode", "transparency", "cull_mode", "albedo_texture", "normal_enabled", "vertex_color_use_as_albedo"]:
			if m_a.get(property) != m_b.get(property): return false
	return true

func _crop_art_motion() -> void:
	for reduced in [false, true]:
		UiMotion.reduced = reduced
		var tag := "reduced" if reduced else "full"
		var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x, 0, -cell.y), 0.8)
		root.add_child(art)
		var cell := Vector2i(2, 1)
		art.sync({"2,1": CropArt.DRY}, {}, T0)
		art.dust(cell)
		var dust := art.get_node_or_null(^"TillDust") as CPUParticles3D
		_check((dust != null and dust.amount == UiTokens.MOTION_LIMIT_TILL_DUST) != reduced, "%s: tilled soil puffs 4 grains (none reduced)" % tag)
		art.sync({"2,1": CropArt.WET}, {}, T0)
		art.wet_in(cell)
		var block := art.get_node_or_null(^"WetFade") as MeshInstance3D
		var drops := art.get_node_or_null(^"WaterDrops") as CPUParticles3D
		var wet: CropArt.Layer = art._soil[CropArt.WET]
		if reduced:
			# C-678 (C-84 §5): the fade to wet in 120, no drops.
			_check(block != null and drops == null and art.wetting() == [cell], "reduced: the watered soil fades to wet, no drops")
			await create_timer(0.06).timeout
			var mid := block.material_override as StandardMaterial3D if is_instance_valid(block) else null
			_check(mid != null and mid.albedo_color.get_luminance() < art._dry_material.albedo_color.get_luminance()
				and not mid.albedo_color.is_equal_approx(art._wet_material.albedo_color), "reduced: …darkening")
			await create_timer(0.12).timeout
			_check(art.wetting().is_empty() and not is_instance_valid(block) and wet.count() == 1, "reduced: wet within 120 ms")
		else:
			_check(block != null and drops != null and drops.amount == UiTokens.MOTION_LIMIT_WATER_DROPS and art.wetting() == [cell],
				"full: the watered cell fades on its own block, three drops splash")
			_check(block != null and block.lod_bias == CropArt.LOD_BIAS, "full: C-267: the fade's block draws the full soil mesh like the chunks")
			# C-632: what the parcel's loading drew ahead (PailWarm) is what the first watering draws.
			var looks := CropArt.water_looks()
			_check(block != null and drops != null and _drawn_alike(block, looks[0]) and _drawn_alike(drops, looks[1]),
				"full: C-632: the fade and the drops are drawn as water_looks")
			# C-644: every splash (and the warm-up's) draws the one drop ball; none is built in the frame a reply lands.
			_check(drops != null and is_same(drops.mesh, (looks[1] as CPUParticles3D).mesh) and is_same(drops.mesh, CropArt._ball(CropArt.DROP_COLOR))
				and is_same(dust.mesh, CropArt._ball(CropArt.DUST_COLOR)) and not is_same(dust.mesh, drops.mesh),
				"full: C-644: the drops and the dust each share one ball mesh")
			for look in looks: look.free()
			var m := block.material_override as StandardMaterial3D
			_check(m.albedo_color.is_equal_approx(art._dry_material.albedo_color), "full: it starts dry")
			await create_timer(0.15).timeout
			_check(is_instance_valid(block) and m.albedo_color.get_luminance() < art._dry_material.albedo_color.get_luminance(), "full: …darkening")
			art.sync({"2,1": CropArt.WET}, {"2,1": {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 60000, "watered_at": T0}}, T0)
			_check(art.wetting() == [cell] and is_instance_valid(block), "full: a redraw keeps the fade going")
			await create_timer(0.3).timeout
			_check(art.wetting().is_empty() and not is_instance_valid(block) and art.get_node_or_null(^"WetFade") == null,
				"full: then the wet batch draws it again")
			art.sync({}, {}, T0)
			art.sync({"2,1": CropArt.WET}, {}, T0)
			art.wet_in(cell)
			art.sync({"2,1": CropArt.DRY}, {}, T0)
			_check(art.wetting().is_empty(), "full: a cell dry again (another reply) ends its fade")
		art.free()
	UiMotion.reduced = false

## C-148: P0's numbers (assets/p0/p0_content.json) and the client's settlement.
func _energy() -> void:
	var rules := ParcelFarm.rules()
	var p0 = JSON.parse_string(FileAccess.get_file_as_string("res://assets/p0/p0_content.json"))
	var e: Dictionary = rules.energy
	_check(e.max_base == int(p0.energy.max_base) and e.max_base == 200 and e.per_level == 15, "energy: pool 200 (P0), +15 a farm level (SEN-C-754 R39)")
	_check(e.regen_ms == int(p0.energy.regen_ms) and not e.has("rest_amount") and rules.coffee.energy == int(p0.energy.rest_amount),
		"energy: +1 per 4 min (P0); SEN-C-628: P0 Rest's +60 is a Coffee's, Rest is gone")
	_check(e.blessing.days == int(p0.blessing.days) and is_equal_approx(e.blessing.regen_mult, float(p0.blessing.regen_mult)), "energy: Newcomer 7 days ×1.5 (P0)")
	_check(e.costs == {"clear_obstacle": 2, "till": 2, "gather": 2, "feed": 1, "draw_water": 2, "pick_fruit": 1},
		"energy: clear 2, till 2, gather 2, feed an animal 1 (P0), draw water 2 (C-151), pick a fruit tree 1 (SEN-C-775)")
	for crop: Dictionary in p0.crops:
		if crop.id == "crop_carrot": _check(rules.crops.crop_carrot.energy == int(crop.energy), "energy: a carrot sows for P0's 3")
	var bad := JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH)) as Dictionary
	bad.energy.regen_ms = 0
	_check(ParcelFarm.parse_rules(bad).is_empty(), "energy: malformed rules are refused")
	var fresh := ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0) as Dictionary
	_check(not fresh.has("energy") and ParcelFarm.energy_of(rules, fresh, T0) == {"value": 200, "at": T0, "rested_on": null}, "energy: none in the save reads full")
	_check(ParcelFarm.regen_ms(rules, fresh, T0) == 160000 and ParcelFarm.regen_ms(rules, fresh, T0 + 7 * 86400000) == 240000, "energy: Newcomer 2:40, then 4:00")
	_check(ParcelFarm.day_key(rules, T0) == "2026-11-22" and ParcelFarm.next_rollover(rules, T0) == T0 + 12 * 3600000, "energy: the day turns at 04:00 San Francisco time")
	var low := fresh.duplicate(true)
	low.energy = {"value": 0, "at": T0, "rested_on": null}
	_check(ParcelFarm.next_tick_in(rules, low, T0 + 1000) == 159000, "energy: the next point's countdown")
	var trip := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(low)))
	_check(trip.energy == low.energy, "energy: a JSON round trip keeps it")
	var odd := low.duplicate(true)
	odd.energy = {"value": -1, "at": "x"}
	_check(not ParcelFarm.normalize(odd).has("energy"), "energy: a malformed field reads as full, as the server")

## The shared cases: the client's apply gives the server's outcome for every one of them.
func _energy_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/energy_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 20, "energy cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), shared.parcel_id)
		var got := {"ok": true, "energy": r.state.energy} if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		# JSON numbers read as floats: compare through JSON text.
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "energy case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])

## SEN-C-628: Jasmine's Coffee rules as the server's (4 hours, 1 held, +60, P0's Coffee item), malformed rules refused,
## the save's claim time read as the server reads it, the refusals' order and details, and the local stand-in's save.
func _coffee() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.coffee == {"item": "drink_coffee", "cooldown_seconds": 14400, "max_held": 1, "energy": 60},
		"coffee: 4 hours apart, 1 held, +60 Energy, P0's Coffee")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	for broken: Dictionary in [{"cooldown_seconds": 0}, {"cooldown_seconds": 8 * 86400}, {"max_held": 0}, {"energy": 0},
			{"energy": 1.5}, {"item": "Coffee!"}, {"item": "seed_carrot"}, {"item": "crop_carrot"}]:
		var bad := raw.duplicate(true)
		bad.coffee.merge(broken, true)
		_check(ParcelFarm.parse_rules(bad).is_empty(), "coffee: %s is refused as the server" % JSON.stringify(broken))
	var none := raw.duplicate(true)
	none.erase("coffee")
	var without := ParcelFarm.parse_rules(none)
	_check(not without.is_empty() and without.coffee.is_empty(), "coffee: rules without it still read (no Coffee)")
	var bare := ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0 - 8 * 86400000) as Dictionary
	bare.energy = {"value": 50, "at": T0, "rested_on": null}
	_check(ParcelFarm.apply(without, bare, [{"type": "claim_coffee"}], T0).code == "NO_COFFEE_RULES"
		and ParcelFarm.apply(without, bare, [{"type": "drink_coffee"}], T0).code == "NO_COFFEE_RULES", "coffee: none in the rules, none given or drunk")
	# The save's claim time: kept when whole, dropped (never claimed) when not, as the server's withEconomy.
	_check(not ParcelFarm.normalize(bare).has("coffee_at"), "coffee: an old save has no claim time")
	_check(ParcelFarm.normalize(bare.merged({"coffee_at": T0})).coffee_at == T0, "coffee: a claim time is kept")
	_check(not ParcelFarm.normalize(bare.merged({"coffee_at": "x"})).has("coffee_at")
		and not ParcelFarm.normalize(bare.merged({"coffee_at": 1.5})).has("coffee_at"), "coffee: a malformed claim time reads as never")
	var trip := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(bare.merged({"coffee_at": T0}))))
	_check(trip.coffee_at == T0 and trip.coffee_at is int, "coffee: a JSON round trip keeps the claim time whole")
	# The refusals the greeting and the bag will show (C-629): when the next cup is ready, and how long.
	var held := bare.merged({"coffee_at": T0 - 3600000}, true)
	held.bag = held.bag.merged({"drink_coffee": 1})
	_check(ParcelFarm.coffee_refusal(rules, held, T0) == {"code": "COFFEE_COOLDOWN",
		"detail": {"ready_at": T0 + 3 * 3600000, "ready_in": 3 * 3600000, "have": 1, "max": 1}}, "coffee: cooling down, how long")
	_check(ParcelFarm.coffee_refusal(rules, held, T0 + 3 * 3600000).code == "COFFEE_HELD", "coffee: the cooldown over, a cup held")
	_check(ParcelFarm.coffee_refusal(rules, bare, T0).code == "", "coffee: never claimed, none held: Jasmine gives")
	_check(ParcelFarm.drink_refusal(rules, held, T0).code == "", "coffee: a cup and room: it can be drunk")
	_check(ParcelFarm.drink_refusal(rules, bare, T0) == {"code": "NO_COFFEE", "detail": {"item": "drink_coffee"}}, "coffee: none to drink")
	# Full by regen at `now`, though the save says 50 at an old time: drink_refusal settles a copy, the save is unchanged.
	var regen := held.duplicate(true)
	regen.energy = {"value": 50, "at": T0 - 86400000, "rested_on": null}
	_check(ParcelFarm.drink_refusal(rules, regen, T0) == {"code": "ENERGY_FULL", "detail": {"value": 200, "max": 200}}
		and regen.energy.value == 50, "coffee: full once settled to now; the save itself untouched")
	# The local stand-in (the scene's offline store) applies both and keeps the save.
	var dir := "user://test_parcel_coffee_%d" % Time.get_ticks_usec()
	var store := LocalStore.new("p-C", dir)
	store.now_ms = func() -> int: return T0
	var first := store.enter()
	var low: Dictionary = first.farm.duplicate(true)
	low.energy = {"value": 20, "at": T0, "rested_on": null}
	store._save(low, first.farm_version)
	var got := store.send(first.farm_version, [{"type": "claim_coffee"}])
	_check(got.ok and int(got.farm.bag.get("drink_coffee", 0)) == 1 and got.farm.coffee_at == T0, "store: Jasmine's cup is in the bag")
	var again := store.send(got.farm_version, [{"type": "claim_coffee"}])
	_check(not again.ok and again.code == "COFFEE_COOLDOWN" and again.farm_version == got.farm_version, "store: a second cup waits")
	var drunk := store.send(got.farm_version, [{"type": "drink_coffee"}])
	_check(drunk.ok and not drunk.farm.bag.has("drink_coffee") and drunk.farm.energy.value == 80, "store: drunk, 20 -> 80")
	var reread: Dictionary = store.read()
	_check(reread.farm.energy.value == 80 and reread.farm.coffee_at == T0, "store: the save keeps it")
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)

## SEN-C-628: the shared Coffee cases: the client's apply gives the server's bag, Energy and claim time for every one.
func _coffee_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/coffee_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 12, "coffee cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), shared.parcel_id)
		var got := {"ok": true, "bag": r.state.bag, "energy": r.state.energy, "coffee_at": r.state.get("coffee_at")} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "coffee case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])

## C-290: the rules' drops for each yard obstacle role, the key's price per role, and a save that keeps the counts.
func _clear_drops() -> void:
	var rules := ParcelFarm.rules()
	var drops: Dictionary = rules.economy.clear_drops
	_check(drops == {"weed": {"item": "wild_herb", "amount": 1, "energy": 2, "max_objects": 512},
		"bush": {"item": "wood", "amount": 1, "energy": 2, "max_objects": 174},
		"tree": {"item": "wood", "amount": 2, "energy": 3, "max_objects": 72},
		"stone": {"item": "stone", "amount": 1, "energy": 2, "max_objects": 266}}, "clear drops: weed herb, bush and tree Timber, stone Stone")
	for role: String in ["weed", "stone", "bush", "tree"]:
		_check(not ParcelFarm.clear_drop(rules, role).is_empty(), "clear drops: the core layout's role '%s' has one" % role)
	_check(ParcelFarm.energy_cost(rules, {"type": "clear_obstacle", "cell": "1,1", "role": "tree"}) == 3
		and ParcelFarm.energy_cost(rules, {"type": "clear_obstacle", "cell": "1,1", "role": "weed"}) == 2
		and ParcelFarm.energy_cost(rules, {"type": "clear_obstacle", "cell": "1,1"}) == 2, "clear drops: the key's price is the role's")
	_check(ParcelFarm.clear_drop(rules, null).is_empty() and ParcelFarm.clear_drop(rules, "boulder").is_empty(), "clear drops: none without a role")
	var state := ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0) as Dictionary
	_check(ParcelFarm.apply(rules, state, [{"type": "clear_obstacle", "cell": "1,1", "role": 3}], T0).code == "SCHEMA",
		"clear drops: a role that is no id is malformed")
	var out := ParcelFarm.apply(rules, state, [{"type": "clear_obstacle", "cell": "1,1", "role": "tree"}], T0)
	var trip := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(out.state)))
	_check(out.ok and trip.cleared_drops == {"tree": 1} and trip.bag.wood == 12, "clear drops: a JSON round trip keeps the count (2 Timber on the gift's 10)")
	_check(not ParcelFarm.normalize(JSON.parse_string(JSON.stringify(state))).has("cleared_drops"), "clear drops: an old save has none")
	var bad := JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH)) as Dictionary
	bad.economy.clear_drops.tree.amount = 0
	_check(not ParcelFarm.parse_rules(bad).economy.clear_drops.has("tree"), "clear drops: an entry out of bounds is left out")

## The shared cases: the client's apply gives the server's outcome (Energy, bag, drop counts) for every one of them.
func _clear_drop_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/clear_drop_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 10, "clear drop cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), shared.parcel_id)
		var got := {"ok": true, "energy": r.state.energy, "bag": r.state.bag, "cleared_drops": r.state.get("cleared_drops")} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "clear drop case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])

## Whole floats to ints, all the way down (JSON reads numbers as floats).
func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v

## The cottage's door row turns with the cottage (the way in). SEN-C-628: the door offers no Rest any more, and the
## client refuses `rest` as the server does (an unknown command).
func _energy_space() -> void:
	var rules := ParcelFarm.rules()
	var data := Data.decode(Fixture.farm())
	var path := Space.protected_path(data)
	var state := ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0) as Dictionary
	_check(Space.door_row(state).is_empty() and Space.door_cell(state) == null, "door: no cottage, no door")
	# C-150: the cottage is found in the building list, whatever else stands there and whatever `house` says.
	var cottage := {"model": "cottage", "x": 8, "y": 6, "width": 3, "depth": 3, "rotation": 0, "built_at": T0}
	var other := {"id": 1, "type": "shed", "model": "shed", "x": 2, "y": 2, "width": 2, "depth": 2, "rotation": 0, "built_at": T0}
	state.buildings = [other, cottage.merged({"id": 2, "type": "cottage"})]
	state.house = null
	_check(ParcelFarm.has_home(state) and ParcelFarm.home_building(state).id == 2, "door: the cottage is building 2 of the list")
	_check(Space.door_row(state).keys().size() == 3 and Space.door_row(state).has(Vector2i(9, 6)) and Space.door_cell(state) == Vector2i(9, 6),
		"door: rotation 0 opens to −y, the door in the middle")
	var turned := state.duplicate(true)
	for turn in [[1, Vector2i(10, 7)], [2, Vector2i(9, 8)], [3, Vector2i(8, 7)]]:
		turned.buildings[1].rotation = turn[0]
		_check(Space.door_cell(turned) == turn[1], "door: rotation %d's door at %s" % [turn[0], turn[1]])
	var no_cottage := state.duplicate(true)
	no_cottage.buildings = [other]
	no_cottage.house = cottage
	_check(not ParcelFarm.has_home(no_cottage) and Space.door_cell(no_cottage) == null, "door: buildings without a cottage, no door")
	var old_save := state.duplicate(true)
	old_save.erase("buildings")
	old_save.house = cottage
	_check(ParcelFarm.has_home(old_save) and Space.door_cell(old_save) == Vector2i(9, 6), "door: an old house-only save reads its cottage")
	state.energy = {"value": 50, "at": T0, "rested_on": null}
	for at: Vector2i in [Vector2i(8, 6), Vector2i(9, 6), Vector2i(9, 7)]:
		var key := Space.action(rules, data, path, {}, state, at, T0)
		_check(key.verb != "rest" and key.refusal == Space.HOUSE and key.command.is_empty(),
			"SEN-C-628: %s of the cottage (door row or not) says House here, no Rest" % at)
	var no_rest := ParcelFarm.apply(rules, state, [{"type": "rest"}], T0)
	_check(not no_rest.ok and no_rest.code == "SCHEMA" and no_rest.index == 0, "SEN-C-628: the client refuses rest as the server (SCHEMA)")
	# The local stand-in refuses a short command and keeps its save.
	var dir := "user://test_parcel_energy_%d" % Time.get_ticks_usec()
	var store := LocalStore.new("p-E", dir)
	store.now_ms = func() -> int: return T0
	var first := store.enter()
	var low: Dictionary = first.farm.duplicate(true)
	low.energy = {"value": 1, "at": T0, "rested_on": null}
	store._save(low, first.farm_version)
	var refused := store.send(first.farm_version, [{"type": "till", "cell": "36,18"}])
	_check(not refused.ok and refused.code == "NO_ENERGY" and refused.detail.need == 2 and refused.detail.have == 1 and refused.farm_version == first.farm_version
		and refused.farm.tilled.is_empty(), "store: short of Energy refuses and keeps the save")
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)

## C-151: the watering rules (owner SEN-C-137#6, #15), the one-off grant and old saves.
func _watering() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.watering == {"well": "well", "pail": "pail", "pail_uses": 3, "big": {"item": "big_can", "uses": 6},
		"sprinkler": {"item": "sprinkler", "uses": 12}, "pump": {"item": "water_pump"}},
		"watering: the well fills a pail of 3 (SEN-C-777: 6 with the big watering can; SEN-C-830: 12 with the sprinkler, the pump)")
	_check(rules.grants == {"watering": {"pail": 1}}, "watering: every farm gets a pail (SEN-C-776: the well's blueprint is kept from the start)")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	for broken: Array in [["watering", null], ["watering", {"well": "castle", "pail": "pail", "pail_uses": 3}],
			["watering", {"well": "well", "pail": "pail", "pail_uses": 0}], ["grants", null], ["grants", {"watering": {}}],
			["grants", {"watering": {"pail": 0}}]]:
		var bad: Dictionary = raw.duplicate(true)
		bad[broken[0]] = broken[1]
		_check(ParcelFarm.parse_rules(bad).is_empty(), "watering: malformed %s refused: %s" % broken)
	var water_priced: Dictionary = raw.duplicate(true)
	water_priced.energy.costs.water = 1
	_check(ParcelFarm.parse_rules(water_priced).is_empty(), "watering: watering itself is never priced")
	# The grant: once, on a new farm with the first-entry gift, or on an old farm's next entry.
	var welcomed: Dictionary = ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0)
	var first = ParcelFarm.grant(rules, welcomed, T0)
	_check(first != null and first.gift == {"pail": 1} and first.state.grants == {"watering": T0, "barn_corn": T0}
		and welcomed.bag == {"hoe_starter": 1, "seed_carrot": 3, "wood": 10, "stone": 8}, "grant: given once, the input untouched")
	_check(ParcelFarm.grant(rules, first.state, T0 + 5) == null, "grant: never twice")
	var old := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"hoe_starter": 1}, "welcomed_at": T0})
	_check(old.grants == {} and old.pail_water == 0, "an old save reads with no grant and an empty pail")
	_check(ParcelFarm.grant(rules, old, T0).state.bag == {"hoe_starter": 1, "pail": 1}, "grant: an old save gets it")
	# Commands' shapes, as the server's parse.
	var s: Dictionary = first.state
	for bad_building in [0, -1, 1.5, "1", null]:
		_check(ParcelFarm.apply(rules, s, [{"type": "draw_water", "building": bad_building}], T0).code == "SCHEMA", "draw_water: a whole building id (%s)" % [bad_building])
	_check(ParcelFarm.apply(rules, s, [{"type": "water", "cell": "01,2"}], T0).code == "SCHEMA", "water: a canonical cell")
	var trip := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(_wet(rules, ParcelFarm.apply(rules, s,
		[{"type": "till", "cell": "1,1"}, {"type": "sow", "cell": "1,1", "crop": "crop_carrot"}], T0).state, ["1,1"], T0))))
	_check(trip.pail_water == 2 and trip.crops["1,1"].watered_at == T0 and trip.grants == {"watering": T0, "barn_corn": T0}, "watering: a JSON round trip keeps the pail and the watering")
	_check(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": ["1,1"], "bag": {},
		"crops": {"1,1": {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 1, "watered_at": "x"}}}).is_empty(), "watering: a malformed watered_at is refused")

## The shared cases: the client's apply gives the server's outcome for every one of them.
func _watering_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/watering_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 20, "watering cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), shared.parcel_id)
		var got := {"ok": true, "crops": r.state.crops, "pail_water": r.state.pail_water, "bag": r.state.bag, "energy": r.state.energy} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "watering case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])

## The key at the well and on a dry crop (C-151): Fill / Water, and why not.
func _watering_space() -> void:
	var rules := ParcelFarm.rules()
	var data := Data.decode(Fixture.farm())
	var path := Space.protected_path(data)
	var state: Dictionary = ParcelFarm.grant(rules, ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0), T0).state
	state = ParcelFarm.apply(rules, state, [{"type": "place_building", "building": "well", "x": 36, "y": 16, "rotation": 0},
		{"type": "till", "cell": "36,18"}, {"type": "sow", "cell": "36,18", "crop": "crop_carrot"}], T0).state
	_check(Space.well_cells(rules, state) == {Vector2i(36, 16): 1}, "the well's cell names the well")
	var fill := Space.action(rules, data, path, {}, state, Vector2i(36, 16), T0)
	_check(fill.verb == "fill" and fill.refusal == "" and fill.command == {"type": "draw_water", "building": 1}, "at the well the key fills the pail")
	var water := Space.action(rules, data, path, {}, state, Vector2i(36, 18), T0)
	_check(water.verb == "water" and water.refusal == Space.PAIL_EMPTY and water.command.is_empty(), "a dry carrot with an empty pail: Pail empty")
	var full: Dictionary = ParcelFarm.apply(rules, state, [fill.command], T0).state
	_check(Space.action(rules, data, path, {}, full, Vector2i(36, 16), T0).refusal == Space.PAIL_FULL, "a full pail: Pail full at the well")
	water = Space.action(rules, data, path, {}, full, Vector2i(36, 18), T0)
	_check(water.verb == "water" and water.refusal == "" and water.command == {"type": "water", "cell": "36,18"}, "a dry carrot and water in the pail: Water")
	_check(ParcelFarm.energy_cost(rules, fill.command) == 2 and ParcelFarm.energy_cost(rules, water.command) == 0, "Fill costs 2 Energy, Water nothing")
	var watered: Dictionary = ParcelFarm.apply(rules, full, [water.command], T0).state
	var growing := Space.action(rules, data, path, {}, watered, Vector2i(36, 18), T0 + 18000)
	_check(growing.refusal == Space.NOT_RIPE and growing.ripe_in_ms == 42000, "watered, it counts down from the watering")
	var no_pail: Dictionary = full.duplicate(true)
	no_pail.bag.erase("pail")
	_check(Space.action(rules, data, path, {}, no_pail, Vector2i(36, 16), T0).refusal == Space.NO_PAIL
		and Space.action(rules, data, path, {}, no_pail, Vector2i(36, 18), T0).refusal == Space.NO_PAIL, "no pail: Need a pail")
	_check(Space.till_refusal(data, path, state, Vector2i(36, 16)) == Space.HOUSE, "no tilling under the well")

## C-152: the shipped levels (coins 100 / 300 / 600 / 1,000 since Q-282), Max Energy and wells by level, the save's level,
## the rules' bounds (server rules.ts parseFarmLevels) and upgrade_farm as the server (farm.test.ts 'farm levels (C-152)').
func _levels() -> void:
	var rules := ParcelFarm.rules()
	# SEN-C-754 (C-748 §4, farm-levels-v9): Lv2–15, goods of other skills (any fish `@fish`), Timber and Stone from Lv4, skills.
	var levels: Array = _ints(rules.farm_levels)
	_check(levels.size() == 14 and levels[0] == {"level": 2, "coins": 100, "items": {"crop_carrot": 5, "crop_wheat": 5}}
		and levels[1] == {"level": 3, "coins": 310, "items": {"egg": 6, "@fish": 3}, "skills": {"farming": 2, "ranching": 2}}
		and levels[2] == {"level": 4, "coins": 350, "items": {"crop_corn": 6, "egg": 10, "wood": 15, "stone": 11}, "skills": {"ranching": 3}}
		and levels[13] == {"level": 15, "coins": 27000, "items": {"alpaca_wool": 6, "@fish": 15, "juice": 6, "wood": 92, "stone": 77}, "skills": {"fishing": 10}},
		"levels: Lv2–15 as shipped")
	var at := func(level: int) -> Dictionary:
		var s := ParcelFarm.empty_state()
		s.level = level
		return s
	_check([1, 2, 3, 4, 5, 15].map(func(l): return ParcelFarm.max_energy(rules, at.call(l))) == [200, 215, 230, 245, 260, 410], "levels: Max Energy +15 a level")
	# SEN-C-776 (R23, R24): wells are no level reward; as many as the land holds at every level.
	_check([1, 3, 5, 15].all(func(l): return ParcelFarm.building_max(rules, "well", l) == ParcelFarm.MAX_BUILDINGS), "levels: wells unlimited at every level")
	_check(ParcelFarm.next_level(rules, 15).is_empty() and int(ParcelFarm.next_level(rules, 5).coins) == 1100
		and int(ParcelFarm.next_level(rules, 1).coins) == 100, "levels: Lv15 is the top")
	_check(ParcelFarm.empty_state().level == 1, "levels: a new farm is Lv1")
	var old := {"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0}
	_check(ParcelFarm.normalize(old).level == 1 and ParcelFarm.normalize(old.merged({"level": 0})).level == 1, "levels: no level (or a bad one) reads as Lv1")
	var three := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(old.merged({"level": 3}))))
	_check(three.level == 3 and ParcelFarm.normalize(JSON.parse_string(JSON.stringify(three))) == three, "levels: a JSON round trip keeps the level")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(levels_: Variant) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		copy.farm_levels = levels_
		return ParcelFarm.parse_rules(copy).is_empty()
	var lv2: Dictionary = raw.farm_levels[0]
	var none: Dictionary = raw.duplicate(true)
	none.erase("farm_levels")
	_check(ParcelFarm.parse_rules(none).farm_levels == [], "levels: none in the rules is Lv1 only")
	_check(bad.call({}) and bad.call([lv2.merged({"level": 3}, true)]) and bad.call([lv2, lv2]) and bad.call([lv2.merged({"coins": -1}, true)])
		and bad.call([lv2.merged({"items": {"wood": 0}}, true)]) and bad.call([{"level": 2, "coins": 40}])
		and bad.call([lv2.merged({"gift": {"x": 1000}}, true)]) and bad.call([lv2.merged({"buildings": {"castle": 2}}, true)])
		and bad.call([lv2.merged({"buildings": {"well": 0}}, true)])
		and bad.call([lv2.merged({"skills": {"baking": 1}}, true)]) and bad.call([lv2.merged({"skills": {"farming": 0}}, true)])
		and bad.call([lv2.merged({"items": {"@fishes": 1}}, true)])
		and bad.call([lv2.merged({"buildings": {"well": 3}}, true), (raw.farm_levels[1] as Dictionary).merged({"buildings": {"well": 2}}, true)]),
		"levels: malformed levels are refused as the server does")
	# upgrade_farm: the price taken, no Energy, a gift on Lv3; short is refused whole, goods, then skills, then coins.
	var start := ParcelFarm.welcome(rules, ParcelFarm.empty_state(), T0) as Dictionary
	var paid: Dictionary = start.duplicate(true)
	paid.bag.merge({"crop_carrot": 5, "crop_wheat": 5})
	paid.coins = 100
	var up := ParcelFarm.apply(rules, paid, [{"type": "upgrade_farm"}], T0)
	_check(up.ok and up.state.level == 2 and up.state.coins == 0 and up.state.bag == start.bag and up.state.energy.value == 200,
		"levels: Lv2 takes 100 coins, 5 carrots and 5 wheat, no Energy")
	_check(ParcelFarm.max_energy(rules, up.state) == 215 and ParcelFarm.next_tick_in(rules, up.state, T0) != null, "levels: Lv2 tops at 215, filling from now")
	var short := ParcelFarm.apply(rules, start.merged({"coins": 100}, true), [{"type": "upgrade_farm"}], T0)
	_check(short.code == "NOT_ENOUGH" and short.detail == {"item": "crop_carrot", "have": 0, "need": 5}, "levels: no carrots, refused naming them")
	var poor: Dictionary = paid.duplicate(true)
	poor.coins = 99
	_check(ParcelFarm.apply(rules, poor, [{"type": "upgrade_farm"}], T0).code == "NOT_ENOUGH_COINS", "levels: a coin short")
	_check(ParcelFarm.apply(rules, paid, [{"type": "upgrade_farm"}, {"type": "upgrade_farm"}], T0).index == 1 and paid.get("level", 1) == 1,
		"levels: a refused batch changes nothing")
	var lv3: Dictionary = up.state.duplicate(true)
	lv3.bag.merge({"egg": 6, "fish_perch": 2, "fish_carp": 2})
	lv3.coins = 310
	var low := ParcelFarm.apply(rules, lv3, [{"type": "upgrade_farm"}], T0)
	_check(low.code == "SKILL_LOW" and _ints(low.detail) == {"skill": "farming", "level": 1, "need": 2}, "levels: goods there, Farming short: SKILL_LOW " + str(low.get("detail")))
	lv3.skills = {"xp": {"farming": 72, "ranching": 40}, "firsts": []}
	var to3 := ParcelFarm.apply(rules, lv3, [{"type": "upgrade_farm"}], T0)
	_check(to3.ok and to3.state.level == 3 and int(to3.state.bag.get("fish_perch", 0)) == 1 and not to3.state.bag.has("fish_carp"),
		"levels: any fish, the cheapest first (the carp before the perch)")
	var top: Dictionary = paid.duplicate(true)
	top.level = 15
	_check(ParcelFarm.apply(rules, top, [{"type": "upgrade_farm"}], T0).detail == {"level": 15}, "levels: none past Lv15")
	# The local stand-in saves the level and reads it back.
	# C-672: a folder per process (the project's checkouts on a machine share user://), removed at the end.
	var dir := "user://parcel_levels_test_%d" % OS.get_process_id()
	var store := LocalStore.new("block-levels", dir)
	store.now_ms = func() -> int: return T0
	store.enter()
	var saved: Dictionary = store.read()
	_check(store.send(int(saved.farm_version), [{"type": "upgrade_farm"}]).code == "NOT_ENOUGH", "levels: the local store refuses a short upgrade")
	_check(store.read().farm.level == 1, "levels: the local store keeps Lv1 after it")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join("block-levels.json")))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))

## The same level cases as the server (fixtures/level_cases.json): both sides must give the file's results.
func _level_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/level_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 20, "level cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), shared.parcel_id)
		var got := {"ok": true, "level": r.state.level, "coins": r.state.coins, "bag": r.state.bag,
			"buildings": r.state.buildings.map(func(b): return b.type), "energy": r.state.energy} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "level case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])

## Scott's upgrade sheet (parcel_upgrade.gd): the next level's needs and what changes, the first gap on the key; the top.
## SEN-C-754: the needs are the level's goods (any fish one `Fish` tile), Timber and Stone, the skill levels, then Coins;
## What changes adds the skills the level opens; Max Energy +15 a level; Lv15 the top.
func _upgrade_sheet() -> void:
	var Upgrade = load("res://scenes/dynamic_farm/parcel_upgrade.gd")
	var rules := ParcelFarm.rules()
	var farm := ParcelFarm.empty_state()
	farm.bag = {"crop_carrot": 2, "crop_wheat": 9}
	farm.coins = 12
	var m: Dictionary = Upgrade.model(rules, farm)
	_check(m.title == "Farm Lv1 → Lv2" and not m.top, "sheet: Farm Lv1 → Lv2")
	_check(m.tiles == [{"id": "crop_carrot", "name": "Carrot", "have": 2, "need": 5}, {"id": "crop_wheat", "name": "Wheat", "have": 9, "need": 5},
		{"id": "coins", "name": "Coins", "have": 12, "need": 100}], "sheet: carrots, wheat, then Coins, have / need: " + str(m.tiles))
	# C-704 (SEN-Q-1125): short of anything the key is a grey `Upgrade`, the gap is not written (the amber tile shows it).
	_check(m.reason == "Upgrade", "sheet: short of carrots, a grey Upgrade, no gap on the key: " + str(m.reason))
	var rows := func(changes: Array) -> Array: return changes.map(func(c): return {"icon": c.icon, "text": c.text, "note": c.note})
	_check(rows.call(m.changes) == [{"icon": "energy", "text": "Max Energy 215", "note": "now 200"},
		{"icon": "field", "text": "Land +30", "note": "at Scott's"},
		{"icon": "skill:ranching", "text": "Ranching", "note": "Opens"}, {"icon": "skill:fishing", "text": "Fishing", "note": "Opens"}],
		"sheet: Lv2 adds 15 Max Energy, opens a land step (SEN-C-776), Ranching and Fishing: " + str(rows.call(m.changes)))
	_check(m.changes[0].get("from") == 200 and m.changes[0].get("to") == 215, "sheet: the level card's `200 → 215` numbers (C-186)")
	farm.bag.crop_carrot = 5
	_check(Upgrade.model(rules, farm).reason == "Upgrade", "sheet: short of coins, still a grey Upgrade")
	farm.coins = 100
	_check(Upgrade.model(rules, farm).reason == "", "sheet: enough, the key can go")
	# Lv2 → Lv3: eggs, any fish (all fish counted on one tile), Farming 2 and Ranching 2 tiles, a well.
	farm.level = 2
	farm.bag = {"egg": 6, "fish_carp": 1, "fish_perch": 1}
	farm.coins = 310
	farm.skills = {"xp": {"farming": 72.0, "ranching": 10.0}, "firsts": []}
	var three: Dictionary = Upgrade.model(rules, farm)
	_check(three.tiles == [{"id": "egg", "name": "Egg", "have": 6, "need": 6}, {"id": "@fish", "name": "Fish", "have": 2, "need": 3},
		{"id": "skill:farming", "name": "Farming", "have": 2, "need": 2}, {"id": "skill:ranching", "name": "Ranching", "have": 1, "need": 2},
		{"id": "coins", "name": "Coins", "have": 310, "need": 310}], "sheet: Lv3's goods, skills and coins: " + str(three.tiles))
	_check(three.reason == "Upgrade", "sheet: a fish and a Ranching level short, a grey Upgrade")
	_check(rows.call(three.changes) == [{"icon": "energy", "text": "Max Energy 230", "note": "now 215"},
		{"icon": "field", "text": "Land +40", "note": "at Scott's"}, {"icon": "skill:cooking", "text": "Cooking", "note": "Opens"}],
		"sheet: Lv3 opens a land step and Cooking, no Wells row (SEN-C-776): " + str(rows.call(three.changes)))
	farm.bag.fish_mullet = 1
	farm.skills.xp.ranching = 40.0
	_check(Upgrade.model(rules, farm).reason == "", "sheet: three fish and Ranching 2, the key can go")
	var card: Array = Upgrade.level_rows(rules, farm)
	_check(card.size() == 3 and card[2].label == "Cooking" and card[2].value == "Opens" and card[2].icon is Texture2D,
		"sheet: the level card says Cooking opens: " + str(card))
	farm.level = 15
	var top: Dictionary = Upgrade.model(rules, farm)
	_check(top.title == "Farm Lv15" and top.top and top.tiles.is_empty(), "sheet: Lv15 is the top")
	var sheet = Upgrade.new(farm)
	root.add_child(sheet)
	_check(not sheet.button.visible and sheet.subtitle.visible and sheet.subtitle.text == "Highest level for now", "sheet: no key at the top")
	farm.level = 1
	farm.coins = 0
	farm.bag = {}
	sheet.refresh(farm)
	_check(sheet.button.visible and sheet.button.reason == "Upgrade" and sheet.button.text == "Upgrade" and sheet._tiles.get_child_count() == 3,
		"sheet: refreshed to Lv1, three tiles and a grey Upgrade")
	farm.level = 2
	sheet.refresh(farm)
	_check(sheet._tiles.get_child_count() == 5 and sheet.find_child("Need_skill_farming", true, false) != null,
		"sheet: Lv2's five tiles, one a skill's")
	sheet.free()
