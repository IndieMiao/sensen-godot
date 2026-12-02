extends SceneTree
## C-292 (owner SEN-C-277#9): the hoe flattens tilled soil, sown or not, back into plain ground. The client copy of the
## rules against the server on the shared cases (fixtures/flatten_cases.json, also run by server/test/parcels/farm.test.ts),
## the key's choice (Space.action with the hoe in hand), and the real scene on the local save: the hoe picked in the bag
## puts Flatten on tilled soil (free, no price); an empty cell flattens on the press; a sown cell asks first (Cancel keeps
## it and sends nothing, Flatten takes the crop, no seed back); the ground can be tilled again; the hoe put down (picked
## again, or a seed picked) gives Sow back; reopening keeps the flattened ground (the save holds it). C-340: the save is
## past the guide's first Harvest, which keeps Harvest on a ripe crop with the hoe in hand (test_parcel_farming_scene).
##   godot --headless --path . --script res://tests/dynamic_farm/test_flatten.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const HOE := "hoe_starter"
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var scene
## The three seeded cells: empty soil, a dry carrot, a ripe carrot.
var cells: Array[Vector2i] = []

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_cases()
	_key_choice()
	raw = Fixture.farm()
	dir = "user://test_flatten_%d" % Time.get_ticks_usec()
	await _scene()
	await _reopened()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("FLATTEN_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## Every shared case gives the server's result on the client, and leaves its input save as it was.
func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/flatten_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 8, "flatten cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "tilled": r.state.tilled, "crops": r.state.crops, "bag": r.state.bag, "energy": r.state.energy} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "flatten case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "flatten case '%s': the input save is untouched" % c.name)
	# A malformed crop flag is refused as the server's parse refuses it.
	var base := ParcelFarm.normalize(shared.cases[0].farm)
	for bad in ["yes", 1, null]:
		var r := ParcelFarm.apply(rules, base, [{"type": "flatten", "cell": "1,1", "crop": bad}], int(shared.cases[0].now))
		_check(not r.ok and r.code == "SCHEMA", "a crop flag of %s is refused" % [JSON.stringify(bad)])
	_check(ParcelFarm.energy_cost(rules, {"type": "flatten", "cell": "1,1"}) == 0, "Flatten costs no Energy")

## JSON numbers come back as floats: whole ones compared as ints.
func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v) and absf(v) < 9.0e15: return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v

## The key on one cell: without the hoe in hand tilled soil sows, waters or harvests as before; with it, every tilled
## cell (empty, dry, growing, ripe) offers Flatten, naming the crop; wild ground still offers Till, an obstacle Clear.
func _key_choice() -> void:
	var rules := ParcelFarm.rules()
	var data := Data.decode(Fixture.farm())
	var path := Space.protected_path(data)
	var free: Array[Vector2i] = []
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if Space.till_refusal(data, path, ParcelFarm.empty_state(), at).is_empty(): free.append(at)
		if free.size() == 4: break
	_check(free.size() == 4, "the fixture has four free core cells")
	var keys := free.map(func(at): return ParcelFarm.key(at))
	var now := 1795406400000
	var state := ParcelFarm.empty_state()
	state.bag = {HOE: 1, "seed_carrot": 2, "pail": 1}
	state.tilled = keys.slice(0, 3)
	state.crops = {keys[1]: {"crop": "crop_carrot", "planted_at": now, "ripe_at": ParcelFarm.NEVER, "watered_at": null},
		keys[2]: {"crop": "crop_carrot", "planted_at": now - 90000, "ripe_at": now - 1000, "watered_at": now - 80000}}
	var act := func(at: Vector2i, hoe: bool) -> Dictionary: return Space.action(rules, data, path, {}, state, at, now, "", hoe)
	_check(act.call(free[0], false).verb == "sow" and act.call(free[1], false).verb == "water" and act.call(free[2], false).verb == "harvest",
		"the hoe down: tilled soil sows, waters, harvests")
	var empty: Dictionary = act.call(free[0], true)
	_check(empty.verb == "flatten" and empty.refusal == "" and empty.crop == "" and empty.command == {"type": "flatten", "cell": keys[0]},
		"the hoe in hand: empty soil offers Flatten (%s)" % [empty])
	for i in [1, 2]:
		var sown: Dictionary = act.call(free[i], true)
		_check(sown.verb == "flatten" and sown.crop == "crop_carrot" and sown.command == {"type": "flatten", "cell": keys[i]},
			"the hoe in hand: a sown cell offers Flatten, naming its crop, the flag left to the confirmation (%s)" % [sown])
	_check(act.call(free[3], true).verb == "till", "the hoe in hand: wild ground still offers Till")
	var anchor := free[3]
	var blocked: Dictionary = Space.action(rules, data, path, {free[0]: anchor}, state, free[0], now, "", true)
	_check(blocked.verb == "clear", "an uncleared obstacle still offers Clear")
	state.bag.erase(HOE)
	var no_hoe: Dictionary = act.call(free[0], true)
	_check(no_hoe.verb == "flatten" and no_hoe.refusal == Space.NO_TOOL and no_hoe.command.is_empty(), "no hoe in the bag: refused")
	_check(UiActionClay.group_of("Flatten") == UiActionClay.Group.EARTH and UiActionClay.icon_of("Flatten") == UiActionClay.icon_of("Till"),
		"the clay key draws Flatten in Till's earth group with its shovel")

func _store() -> RefCounted:
	return LocalStore.new(raw.block_id, dir)

func _open() -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": _store()}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	await process_frame
	return scene.get_node("ParcelFarming")

func _close() -> void:
	scene.queue_free()
	await process_frame
	await process_frame

func _key(farming: Node, cell: Vector2i) -> Array:
	farming.pick(cell)
	await process_frame
	await process_frame
	return [farming._key.verb, farming._key.cost, farming._key.state]

## Presses the key on `cell` and waits for the press (walk, labour clip, result) or for the question it opens.
func _press(farming: Node, cell: Vector2i) -> void:
	farming.pick(cell)
	await process_frame
	await process_frame
	farming._key.pressed_down.emit()
	await _settle(farming)
	farming._key.released.emit()
	await process_frame

func _settle(farming: Node) -> void:
	await process_frame
	var deadline := Time.get_ticks_msec() + 30000
	while farming.busy and Time.get_ticks_msec() < deadline: await process_frame
	_check(not farming.busy, "a press finishes")
	for _i in 3: await process_frame

func _card(farming: Node) -> Control:
	return farming._ui.find_child("FlattenCard", true, false) as Control

## A seeded save: a cottage, three free cells tilled, a dry carrot on the second and a ripe one on the third.
func _seed_save() -> void:
	var data := Data.decode(raw)
	var path := Space.protected_path(data)
	var house := Vector2i(-1, -1)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 3:
			for dx in 3:
				var c := at + Vector2i(dx, dy)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6:
			house = at
			break
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [{"id": 1, "type": "cottage", "model": "cottage", "x": house.x, "y": house.y, "width": 3, "depth": 3,
		"rotation": 0, "built_at": 0}]
	seeded.welcomed_at = 1
	seeded.grants = {"watering": 1}
	seeded.bag = {HOE: 1, "seed_carrot": 2, "pail": 1}
	# C-340: past the guide's first Harvest (a carrot sold), where the hoe flattens a ripe carrot too.
	seeded.sales = 1
	_pick_cells(data, path, house, seeded)
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 0, "farm": seeded}))
	file.close()

## Three core cells off the path, the house and each other (two apart), tilled in `seeded` with its crops.
func _pick_cells(data: Dictionary, path: Dictionary, house: Vector2i, seeded: Dictionary) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var under := {}
	for dy in range(-1, 4):
		for dx in range(-1, 4): under[house + Vector2i(dx, dy)] = true
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone != "core" or path.has(at) or under.has(at) or (at - data.spawn).length() < 3: continue
		if not Space.till_refusal(data, path, seeded, at).is_empty(): continue
		var apart := true
		for other: Vector2i in cells: apart = apart and (absi(other.x - at.x) > 2 or absi(other.y - at.y) > 2)
		if apart: cells.append(at)
		if cells.size() == 3: break
	seeded.tilled = cells.map(func(at): return ParcelFarm.key(at))
	seeded.crops = {ParcelFarm.key(cells[1]): {"crop": "crop_carrot", "planted_at": now, "ripe_at": ParcelFarm.NEVER, "watered_at": null},
		ParcelFarm.key(cells[2]): {"crop": "crop_carrot", "planted_at": now - 90000, "ripe_at": now - 1000, "watered_at": now - 80000}}

func _scene() -> void:
	_seed_save()
	_check(cells.size() == 3, "three free cells to till")
	if cells.size() < 3: return
	var farming := await _open()
	# Obstacles over a chosen cell would hide the soil's own key: those cells are left out of the checks.
	for at: Vector2i in cells: _check(not farming.obstacle_cells().has(at), "cell %s is clear of the yard's obstacles" % [at])
	var empty := cells[0]
	var dry := cells[1]
	var ripe := cells[2]
	_check(await _key(farming, empty) == ["Sow", "3 Energy", UiSceneAction.State.DEFAULT], "the hoe down: tilled soil offers Sow")
	_check((await _key(farming, ripe))[0] == "Harvest", "the hoe down: a ripe carrot offers Harvest")
	# The hoe picked in the bag (the quick bar's hoe opens the bag on it) goes into the hand.
	farming.open_bag(HOE)
	await process_frame
	_check(farming.hoe_in_hand and farming.bag_selected == HOE, "the hoe picked in the bag is in hand")
	farming.close_bag()
	for _i in 10: await process_frame
	_check(farming.hoe_in_hand, "the hoe stays in hand with the bag closed")
	_check(await _key(farming, empty) == ["Flatten", "", UiSceneAction.State.DEFAULT], "empty soil: Flatten, free, no price on the key")
	_check(farming._keys.tool_icon == farming._tool_badge() and farming._keys.tool_icon != null, "the hoe on the key's badge")
	_check(await _key(farming, dry) == ["Flatten", "", UiSceneAction.State.DEFAULT], "a dry carrot: Flatten")
	_check(await _key(farming, ripe) == ["Flatten", "", UiSceneAction.State.DEFAULT], "a ripe carrot: Flatten")
	# C-340 (SEN-C-287#96): only on the guide's first Harvest (nothing sold or harvested yet) a ripe carrot keeps Harvest.
	var past: Dictionary = farming.farm
	_check(not farming.guide_harvest_at(ripe), "C-340: past the guide's Harvest the hoe is not overridden")
	var first := past.duplicate(true)
	first.sales = 0
	farming.farm = first
	var on_guide: bool = farming.guide_harvest_at(ripe)
	var not_dry: bool = farming.guide_harvest_at(dry)
	var not_empty: bool = farming.guide_harvest_at(empty)
	farming.farm = past
	_check(on_guide and not not_dry and not not_empty, "C-340: on the guide's first Harvest only the ripe carrot keeps Harvest (%s %s %s)"
		% [on_guide, not_dry, not_empty])
	var energy: int = farming.energy_value()
	# An empty cell flattens on the press: walk up, the hoe's clip, the soil gone, nothing spent.
	await _press(farming, empty)
	_check(_card(farming) == null, "empty soil asks nothing")
	_check(not ParcelFarm.key(empty) in farming.farm.tilled and farming.energy_value() == energy, "flattened, no Energy spent or given back")
	_check(farming._crop_art.counts().soil.dry + farming._crop_art.counts().soil.wet == 2, "its soil block is gone (2 left)")
	_check(await _key(farming, empty) == ["Till", "2 Energy", UiSceneAction.State.DEFAULT], "plain ground again: Till for 2 Energy")
	# A sown cell asks first; Cancel keeps it and sends nothing.
	var version: int = farming.farm_version
	await _press(farming, dry)
	var card := _card(farming)
	_check(card != null and farming.energy_modal == "flatten", "a sown cell asks first")
	if card != null:
		_check((card.find_child("Question", true, false) as Label).text == "Flatten this plot?", "the question")
		_check((card.find_child("Loss", true, false) as Label).text == "The Carrot here will be lost.",
			"what is lost: %s" % (card.find_child("Loss", true, false) as Label).text)
		_check((card.find_child("Cancel", true, false) as UiCommandButton).text == "Cancel"
			and (card.find_child("FlattenConfirm", true, false) as UiCommandButton).text == "Flatten", "Cancel / Flatten")
		(card.find_child("Cancel", true, false) as UiCommandButton).activated.emit()
		for _i in 3: await process_frame
	_check(farming.energy_modal == "" and farming.farm_version == version and farming.farm.crops.has(ParcelFarm.key(dry)),
		"Cancel: the card closes, the carrot stays, nothing sent")
	# Back closes it too (the host asks close_energy first).
	await _press(farming, dry)
	_check(_card(farming) != null, "asked again")
	_check(scene.close_modal() if scene.has_method("close_modal") else farming.close_energy(), "Back closes the question")
	for _i in 3: await process_frame
	_check(farming.farm.crops.has(ParcelFarm.key(dry)) and farming.farm_version == version, "and keeps the carrot")
	# Flatten: the carrot goes, no seed back.
	var seeds := int(farming.farm.bag.get("seed_carrot", 0))
	await _press(farming, dry)
	card = _card(farming)
	if card != null: (card.find_child("FlattenConfirm", true, false) as UiCommandButton).activated.emit()
	await _settle(farming)
	_check(not farming.farm.crops.has(ParcelFarm.key(dry)) and not ParcelFarm.key(dry) in farming.farm.tilled,
		"Flatten: the dry carrot and its soil are gone")
	_check(int(farming.farm.bag.get("seed_carrot", 0)) == seeds and not farming.farm.bag.has("crop_carrot") and farming.energy_value() == energy,
		"no seed back, nothing harvested, no Energy")
	_check(farming._crop_art.counts().stages[1] == 0, "the seedling is no longer drawn")
	# The ripe one too: nothing harvested.
	await _press(farming, ripe)
	card = _card(farming)
	_check(card != null, "a ripe carrot asks too")
	if card != null: (card.find_child("FlattenConfirm", true, false) as UiCommandButton).activated.emit()
	await _settle(farming)
	_check(farming.farm.tilled.is_empty() and farming.farm.crops.is_empty() and not farming.farm.bag.has("crop_carrot"),
		"the ripe carrot flattened, nothing harvested")
	# Tilled again (2 Energy), then the hoe put down: tilled soil sows again.
	await _press(farming, empty)
	_check(ParcelFarm.key(empty) in farming.farm.tilled and farming.energy_value() == energy - 2, "the flattened ground tills again for 2 Energy")
	_check(await _key(farming, empty) == ["Flatten", "", UiSceneAction.State.DEFAULT], "the hoe still in hand: Flatten")
	farming.open_bag(HOE)
	await process_frame
	farming._on_bag_slot(HOE)
	_check(not farming.hoe_in_hand and farming.bag_selected == "", "the hoe picked again is put down")
	farming.close_bag()
	for _i in 10: await process_frame
	_check(await _key(farming, empty) == ["Sow", "3 Energy", UiSceneAction.State.DEFAULT], "the hoe down: Sow again")
	farming.open_bag(HOE)
	await process_frame
	farming._on_bag_slot("seed_carrot")
	_check(not farming.hoe_in_hand and farming.sow_seed == "seed_carrot", "a seed picked puts the hoe down")
	farming.close_bag()
	for _i in 10: await process_frame
	await _close()

## Reopening reads the save: the flattened cells stay plain ground, the tilled one tilled.
func _reopened() -> void:
	if cells.size() < 3: return
	var farming := await _open()
	_check(farming.farm.tilled == [ParcelFarm.key(cells[0])] and farming.farm.crops.is_empty(), "reopened: the save keeps the flattened ground (%s)" % [farming.farm.tilled])
	_check(not farming.hoe_in_hand, "reopened: the hoe starts down")
	await _close()
