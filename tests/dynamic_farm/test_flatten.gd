extends SceneTree
## C-292 (owner SEN-C-277#9): the hoe flattens tilled soil, sown or not, back into plain ground. The client copy of the
## rules against the server on the shared cases (fixtures/flatten_cases.json, also run by server/test/parcels/farm.test.ts),
## the second action's choice (Space.second_action), and the real scene on the local save. C-302 (SEN-C-294 R4, owner
## SEN-Q-462): Flatten is the second action's capsule left of the main key (the hoe and `Flatten`), shown on tilled soil
## while the bag holds the spade, the main key keeping Sow / Water / Harvest; picking the hoe in the bag changes nothing.
## The key's badge and the quick bar's gold frame name the same thing (the seed for Sow, the pail for Water, the hoe for
## Till, nothing for Harvest). An empty cell flattens on the capsule's press; a sown cell asks first (Cancel keeps it and
## sends nothing, Flatten takes the crop, no seed back); the ground can be tilled again; reopening keeps the flattened
## ground (the save holds it). C-683 (C-635's V-2309): from a cell diagonal to the dug one the player steps in first, so
## the spade's blade comes down inside that cell, not on its near corner; beside it nothing moves.
##   godot --headless --path . --script res://tests/dynamic_farm/test_flatten.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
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
## SEN-C-793: the yard obstacles' cells (the land holds some), which the cells to till keep off.
var yard := {}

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

## The second action on one cell: every tilled cell (empty, dry, ripe) offers Flatten, naming the crop, while the main
## key sows, waters or harvests as before; wild ground, an obstacle's cell and a bag without the hoe offer none.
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
	var act := func(at: Vector2i) -> Dictionary: return Space.action(rules, data, path, {}, state, at, now, "")
	var second := func(at: Vector2i, obstacles := {}) -> Dictionary: return Space.second_action(rules, data, obstacles, state, at)
	_check(act.call(free[0]).verb == "sow" and act.call(free[1]).verb == "water" and act.call(free[2]).verb == "harvest",
		"the main key: tilled soil sows, waters, harvests")
	var empty: Dictionary = second.call(free[0])
	_check(empty.verb == "flatten" and empty.refusal == "" and empty.crop == "" and empty.command == {"type": "flatten", "cell": keys[0]},
		"the second action: empty soil offers Flatten (%s)" % [empty])
	for i in [1, 2]:
		var sown: Dictionary = second.call(free[i])
		_check(sown.verb == "flatten" and sown.crop == "crop_carrot" and sown.command == {"type": "flatten", "cell": keys[i]},
			"the second action: a sown cell offers Flatten, naming its crop, the flag left to the confirmation (%s)" % [sown])
	_check(act.call(free[3]).verb == "till" and second.call(free[3]).is_empty(), "wild ground: Till, no second action")
	var anchor := free[3]
	_check(Space.action(rules, data, path, {free[0]: anchor}, state, free[0], now, "").verb == "clear" and second.call(free[0], {free[0]: anchor}).is_empty(),
		"an uncleared obstacle: Clear, no second action")
	state.bag.erase(HOE)
	_check(second.call(free[0]).is_empty(), "no hoe in the bag: no Flatten")
	_check(UiActionClay.group_of("Flatten") == UiActionClay.Group.EARTH and UiActionClay.icon_of("Flatten") == UiActionClay.icon_of("Till"),
		"the clay key keeps Flatten in Till's earth group with its shovel")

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

## The capsule's verb while it shows, else "".
func _second(farming: Node) -> String:
	return str(farming._second.verb) if farming._second.visible else ""

## Presses the second action's capsule on `cell` and waits as _press does.
func _press_second(farming: Node, cell: Vector2i) -> void:
	farming.pick(cell)
	await process_frame
	await process_frame
	farming._second.pressed.emit()
	await _settle(farming)

## C-608: the grip tools seen in the hand during the last _settle (a press's walk and labour clip).
var tools_seen := {}

func _settle(farming: Node) -> void:
	tools_seen = {}
	await process_frame
	var deadline := Time.get_ticks_msec() + 30000
	while farming.busy and Time.get_ticks_msec() < deadline:
		for tool in _held_tools(): tools_seen[tool] = true
		await process_frame
	_check(not farming.busy, "a press finishes")
	for _i in 3: await process_frame

## C-608: the grip's tools in the right hand this frame (GatherGrip's Axe / Pickaxe / Spade shown), [] for none.
func _held_tools() -> Array:
	var grip: Node = scene._rig.get_node_or_null("GatherGrip")
	if grip == null: return []
	return ["Axe", "Pickaxe", "Spade"].filter(func(name): return (grip.get_node("Hand/Grip/" + name) as Node3D).visible)

## C-608: once the labour clip is over (the player free again), whether every grip tool is put away.
func _tools_away() -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while scene.labour_left() > 0.0 and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	return scene.labour_left() == 0.0 and _held_tools().is_empty()

func _card(farming: Node) -> Control:
	return farming._ui.find_child("FlattenCard", true, false) as Control

## Sample the actual handoff, including a cut during the shrink. Step its own tween so these
## checks cover the overlap even on a runner that draws less than once every 0.2 seconds.
func _spade_handoff(cell: Vector2i) -> void:
	for interrupted in [false, true]:
		_check(scene._take_pail(), "C-635: the filled pail can be carried")
		scene._show_pail(true, true)
		scene.labour("till", [cell], 1.2)
		var tween: Tween = scene._pail_tween
		tween.pause()
		tween.custom_step(scene.PAIL_SHOW_S * 0.5)
		_check(scene._pail.visible and _held_tools().is_empty(), "C-635: only the shrinking pail is in hand")
		if interrupted: scene.cut_labour()
		tween.custom_step(scene.PAIL_SHOW_S)
		_check(not scene._pail.visible and _held_tools() == ([] if interrupted else ["Spade"]),
			"C-635: pail hidden before spade appears; cutting the stroke cancels the handoff")
		if not interrupted:
			_spade_pose()
			scene.cut_labour()
		_check(not scene._grip.get_node("TurnedEarth").visible, "C-635: cutting a dig hides every soil fragment")

## C-683: where the spade's tip is in the world when it enters the soil (0.44 s, _spade_pose's sample).
func _tip_in_soil() -> Vector3:
	var player: AnimationPlayer = scene._rig.get_node("AnimationPlayer")
	var bones: Skeleton3D = scene._rig.skeleton
	var grip: Node3D = scene._grip.get_node("Hand/Grip")
	var was_active: bool = player.playback_active
	player.playback_active = true
	player.seek(0.44, true)
	var handle := bones.get_bone_global_pose(bones.find_bone("Wrist_R")) * grip.transform
	var tip := bones.global_transform * (handle * Vector3(0, 0.985, -0.034))
	player.playback_active = was_active
	return tip

## C-683: dig `cell` standing on `stand`'s centre; the step in played out (its frames stepped here), returns where the
## player ends up and where the tip enters the soil.
func _dig_from(cell: Vector2i, stand: Vector2i) -> Dictionary:
	var walk = scene._walk
	walk.position = walk.point(stand)
	scene._actor.position = walk.position
	scene.labour("till", [cell], 1.2)
	var step: Vector3 = scene._dig_step
	for _i in 60:
		if scene._dig_step_left <= 0.0: break
		scene._step_in(1.0 / 60.0)
	var out := {"step": step, "at": walk.position, "tip": _tip_in_soil()}
	scene.cut_labour()
	return out

## C-683 (C-635's V-2309: from a diagonal stand the blade only reached the cell's near corner): beside the cell nothing
## moves and the tip is in it; from a diagonal cell the player steps toward it, stays on their own cell, ends a cell away
## from its centre as beside it, and the tip enters the soil inside the cell, past its near corner.
func _diagonal_dig(cell: Vector2i) -> void:
	var walk = scene._walk
	var start: Vector3 = walk.position
	var centre: Vector3 = walk.point(cell)
	var side := Vector2i.ZERO
	for d: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		if walk.clear_position(walk.point(cell + d)):
			side = d
			break
	_check(side != Vector2i.ZERO, "C-683: a free cell beside %s" % [cell])
	if side != Vector2i.ZERO:
		var beside := _dig_from(cell, cell + side)
		_check(beside.step == Vector3.ZERO and beside.at.is_equal_approx(walk.point(cell + side)), "C-683: beside the cell the dig takes no step")
		_check(walk.cell_at(beside.tip) == cell, "C-683: beside it the tip enters the cell (%s)" % [beside.tip])
	var corner := Vector2i.ZERO
	for d: Vector2i in [Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		if walk.clear_position(walk.point(cell + d)):
			corner = d
			break
	_check(corner != Vector2i.ZERO, "C-683: a free cell diagonal to %s" % [cell])
	if corner != Vector2i.ZERO:
		var stand: Vector3 = walk.point(cell + corner)
		var flat := func(v: Vector3) -> Vector2: return Vector2(v.x, v.z)
		var before: float = flat.call(centre).distance_to(flat.call(stand))
		var dug := _dig_from(cell, cell + corner)
		var to_centre: float = flat.call(centre).distance_to(flat.call(dug.at))
		_check(dug.step.length() > 0.2 and before > walk.cell_m * 1.3, "C-683: from the diagonal the player steps in (%.3f m)" % dug.step.length())
		_check(absf(to_centre - walk.cell_m) < 0.02 and walk.cell_at(dug.at) == cell + corner,
			"C-683: … to a cell away from its centre, on their own cell (%.3f m)" % to_centre)
		var into: float = flat.call(centre).distance_to(flat.call(dug.tip))
		_check(walk.cell_at(dug.tip) == cell and into < walk.cell_m * 0.5,
			"C-683: the tip enters the cell past its near corner (%.3f m from its centre, the corner %.3f)" % [into, walk.cell_m * 0.5 * sqrt(2.0)])
	walk.position = start
	scene._actor.position = start

## Rig space (+Z is forward): sample the spade tip, shoulder, both palms and tossed clod.
## A held tool alone used to pass even with the old bare-handed scrape beside the ankle.
func _spade_pose() -> void:
	var player: AnimationPlayer = scene._rig.get_node("AnimationPlayer")
	var bones: Skeleton3D = scene._rig.skeleton
	var grip: Node3D = scene._grip.get_node("Hand/Grip")
	var was_active: bool = player.playback_active
	player.playback_active = true   # RigActivity puts the off-screen (headless) rig to sleep.
	var clod: Node3D = scene._grip.get_node("TurnedEarth/Clod")
	var lifted := Vector3.ZERO
	for t in [0.20, 0.44, 0.66, 0.86, 1.02, 1.16]:
		player.seek(t, true)
		var handle := bones.get_bone_global_pose(bones.find_bone("Wrist_R")) * grip.transform
		var lead := handle.affine_inverse() * (bones.get_bone_global_pose(bones.find_bone("Wrist_L")) * Vector3(-0.09, 0.006, 0.014))
		_check(Vector2(lead.x, lead.z).length() < 0.025 and lead.y > 0.17 and lead.y < 0.24,
			"C-635: separated palms on the spade shaft at %.2fs (%s)" % [t, lead])
		var tip := handle * Vector3(0, 0.985, -0.034)
		var tread := handle * Vector3(0, 0.724, 0.031)
		if t == 0.44:
			_check(absf(tip.x) < 0.18 and tip.z > 0.56 and tip.y < 0.01 and tread.y > 0.12,
				"C-635: tip in front soil, steel shoulder still above it (%s, %s)" % [tip, tread])
		if t == 0.86:
			lifted = clod.position
			_check(clod.scale.x > 0.20 and lifted.distance_to(handle * Vector3(0, 0.856, -0.052)) < 0.025 and lifted.y > 0.38,
				"C-635: the raised blade carries a slice of soil")
		if t == 1.16:
			_check(clod.position.x > lifted.x + 0.28 and clod.position.y < 0.06,
				"C-635: earth leaves the spade and falls to one side")
	player.playback_active = was_active

## A seeded save: a cottage, three free cells tilled, a dry carrot on the second and a ripe one on the third.
func _seed_save() -> void:
	var data := Data.decode(raw)
	var path := Space.protected_path(data)
	# SEN-C-793: the cells are picked inside the land, as the farm draws it for this save (no steps bought).
	data["land_zone"] = Land.zone_cells_of(ParcelFarm.rules().land, data, path, {})
	# and off the yard's obstacles (the land holds some; the scene lays them out the same way).
	var plan := preload("res://modules/dynamic_farm/farm_scenery.gd").plan(data, preload("res://modules/dynamic_farm/farm_walk.gd").new(data))
	for item: Dictionary in plan.core_obstacles.layout:
		for at: Vector2i in item.get("cells", [item.cell]): yard[at] = true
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
	_pick_cells(data, path, house, seeded)
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 0, "farm": seeded}))
	file.close()

## Three core cells off the path, the house, the yard's obstacles (`yard`) and each other (two apart), tilled in `seeded`
## with its crops.
func _pick_cells(data: Dictionary, path: Dictionary, house: Vector2i, seeded: Dictionary) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var under := {}
	for dy in range(-1, 4):
		for dx in range(-1, 4): under[house + Vector2i(dx, dy)] = true
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone != "core" or path.has(at) or under.has(at) or yard.has(at) or (at - data.spawn).length() < 3: continue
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
	_spade_handoff(cells[0])
	_diagonal_dig(cells[0])
	# Obstacles over a chosen cell would hide the soil's own key: those cells are left out of the checks.
	for at: Vector2i in cells: _check(not farming.obstacle_cells().has(at), "cell %s is clear of the yard's obstacles" % [at])
	var empty := cells[0]
	var dry := cells[1]
	var ripe := cells[2]
	var bar: UiQuickBar = farming._bar
	_check(await _key(farming, empty) == ["Sow", "3 Energy", UiSceneAction.State.DEFAULT] and _second(farming) == "Flatten",
		"empty soil: the key sows, the capsule beside it offers Flatten")
	_check(farming._second.glyph == farming.item_icon(HOE) and farming._keys.tool_icon == farming.item_icon("seed_carrot")
		and bar.in_use_target() == bar.seeds_end(), "the capsule shows the hoe; Sow's badge is the seed and the Seeds end is framed in gold")
	_check(farming._second.glyph == UiArt.item("spade") and farming._second.glyph != null,
		"C-649: Flatten's capsule shows the spade, the till tool's icon")
	_check(await _key(farming, dry) == ["Water", "Pail empty", UiSceneAction.State.UNAVAILABLE] and _second(farming) == "Flatten"
		and farming._keys.tool_icon == null and bar.in_use_target() == null, "a dry carrot: Water (the pail empty: no badge, no frame), Flatten beside")
	_check((await _key(farming, ripe))[0] == "Harvest" and _second(farming) == "Flatten" and farming._keys.tool_icon == null and bar.in_use_target() == null,
		"a ripe carrot: Harvest (nothing on the badge or framed), Flatten beside")
	# Picking the hoe in the bag no longer changes the key (C-292's hoe in hand is gone).
	farming.open_bag(HOE)
	await process_frame
	_check(farming.bag_selected == HOE and farming.bag_tab == "items", "the quick bar's hoe opens the bag on it")
	farming.close_bag()
	for _i in 10: await process_frame
	_check(await _key(farming, empty) == ["Sow", "3 Energy", UiSceneAction.State.DEFAULT] and _second(farming) == "Flatten",
		"the hoe picked in the bag: the key still sows")
	var energy: int = farming.energy_value()
	# An empty cell flattens on the capsule's press: walk up, the hoe's clip, the soil gone, nothing spent.
	await _press_second(farming, empty)
	_check(_card(farming) == null, "empty soil asks nothing")
	_check(tools_seen.keys() == ["Spade"], "C-608: flattening holds the spade (%s)" % [tools_seen])
	_check(await _tools_away(), "C-608: the flatten clip done, the spade is put away (%s)" % [_held_tools()])
	_check(not ParcelFarm.key(empty) in farming.farm.tilled and farming.energy_value() == energy, "flattened, no Energy spent or given back")
	_check(farming._crop_art.counts().soil.dry + farming._crop_art.counts().soil.wet == 2, "its soil block is gone (2 left)")
	_check(await _key(farming, empty) == ["Till", "2 Energy", UiSceneAction.State.DEFAULT] and _second(farming) == "",
		"plain ground again: Till for 2 Energy, no capsule")
	_check(farming._keys.tool_icon == farming.item_icon(HOE) and bar.in_use_target() == bar.cell_for(HOE),
		"Till: the hoe on the badge and framed in gold on the quick bar")
	# A sown cell asks first; Cancel keeps it and sends nothing.
	var version: int = farming.farm_version
	await _press_second(farming, dry)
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
	await _press_second(farming, dry)
	_check(_card(farming) != null, "asked again")
	_check(scene.close_modal() if scene.has_method("close_modal") else farming.close_energy(), "Back closes the question")
	for _i in 3: await process_frame
	_check(farming.farm.crops.has(ParcelFarm.key(dry)) and farming.farm_version == version, "and keeps the carrot")
	# Flatten: the carrot goes, no seed back.
	var seeds := int(farming.farm.bag.get("seed_carrot", 0))
	await _press_second(farming, dry)
	card = _card(farming)
	if card != null: (card.find_child("FlattenConfirm", true, false) as UiCommandButton).activated.emit()
	await _settle(farming)
	_check(not farming.farm.crops.has(ParcelFarm.key(dry)) and not ParcelFarm.key(dry) in farming.farm.tilled,
		"Flatten: the dry carrot and its soil are gone")
	_check(tools_seen.keys() == ["Spade"], "C-608: flattening a sown cell holds the spade too (%s)" % [tools_seen])
	_check(int(farming.farm.bag.get("seed_carrot", 0)) == seeds and not farming.farm.bag.has("crop_carrot") and farming.energy_value() == energy,
		"no seed back, nothing harvested, no Energy")
	_check(farming._crop_art.counts().stages[1] == 0, "the seedling is no longer drawn")
	# The ripe one too: nothing harvested.
	await _press_second(farming, ripe)
	card = _card(farming)
	_check(card != null, "a ripe carrot asks too")
	if card != null: (card.find_child("FlattenConfirm", true, false) as UiCommandButton).activated.emit()
	await _settle(farming)
	_check(farming.farm.tilled.is_empty() and farming.farm.crops.is_empty() and not farming.farm.bag.has("crop_carrot"),
		"the ripe carrot flattened, nothing harvested")
	# Tilled again (2 Energy): the main key sows there, the capsule offers Flatten again.
	await _press(farming, empty)
	_check(ParcelFarm.key(empty) in farming.farm.tilled and farming.energy_value() == energy - 2, "the flattened ground tills again for 2 Energy")
	_check(tools_seen.keys() == ["Spade"] and await _tools_away(), "C-608: tilling holds the spade, put away after (%s)" % [tools_seen])
	_check(await _key(farming, empty) == ["Sow", "3 Energy", UiSceneAction.State.DEFAULT] and _second(farming) == "Flatten",
		"tilled again: Sow, Flatten beside it")
	# Held (a placement): no capsule.
	farming.held = true
	await process_frame
	_check(not farming._second.visible, "held: the capsule goes with the key")
	farming.held = false
	await process_frame
	await _close()

## Reopening reads the save: the flattened cells stay plain ground, the tilled one tilled.
func _reopened() -> void:
	if cells.size() < 3: return
	var farming := await _open()
	_check(farming.farm.tilled == [ParcelFarm.key(cells[0])] and farming.farm.crops.is_empty(), "reopened: the save keeps the flattened ground (%s)" % [farming.farm.tilled])
	await _close()
