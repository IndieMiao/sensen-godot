extends SceneTree
## C-619 (LOCK-02 复议: owner SEN-C-610, C-610#4; the confirmed plan C-610#5) in the real scene, on the local save. A tap
## only selects: nothing is walked to or sent. A second tap on the selected thing walks up to it and does it whole, then
## stops: a free cell tilled (then sown by the next second tap), an outer tree chopped down (its three hits, one `gather`,
## its 3 Energy once), a yard tree cleared from either cell of its block, a coop's trough filled (SEN-C-775).
## While a second tap's walk is under way a tap elsewhere only moves the target frame there; a second tap there stops the
## walk and does that one instead, also with a finger's two quick taps on the screen while the camera moves (V-2196).
## Stopped between two hits, the tree sends nothing and spends nothing; stopped while a
## till is out, that till lands once and the new one after it: Energy goes for each command once. What cannot be done is not
## walked to (a regrowing tree: `Regrowing · …`; a dry carrot with the pail empty: `Pail empty`). Short of Energy the player
## walks up and does nothing, the key reading `Need 2 Energy`, no Energy card. The stick stops a walk, nothing sent.
## `-- <farm.json> ...` (CI passes the r4 fixtures): the first file is used; default p-3139010.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const DEFAULT_FARM := "res://tests/dynamic_farm/fixtures/r4/p-3139010.json"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const GatherFx = preload("res://modules/dynamic_farm/gather_fx.gd")
var checks := 0
var failures := 0
var raw: Dictionary
var data: Dictionary
var dir := ""
var scene

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)
		print("double_tap_scene failed check %d: %s" % [checks, label.replace("=", "≡")])

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0] if not args.is_empty() else DEFAULT_FARM))
	data = preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)
	dir = "user://test_double_tap_scene_%d" % Time.get_ticks_usec()
	await _cells()
	await _gathering()
	await _feeding()
	print("DOUBLE_TAP_SCENE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## A save with a cottage, past the newcomer days, with `bag` and the yard obstacles at `cleared` (anchor keys) gone.
func _save(own: String, bag: Dictionary, cleared: Array = [], version := 3, level := 1, animals := {}) -> RefCounted:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var house_at := _free_block()
	var cottage := {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.grants = {"watering": now}
	seeded.bag = bag
	seeded.cleared = cleared
	seeded.level = level
	if not animals.is_empty(): seeded.bag_animals = animals
	var store := LocalStore.new(raw.block_id, own)
	DirAccess.make_dir_recursive_absolute(own)
	store._save(seeded, version)
	return store

func _open(store: RefCounted) -> Node:
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while farming.farm.is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	return farming

func _close(own: String) -> void:
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(own): DirAccess.remove_absolute(own.path_join(name))
	DirAccess.remove_absolute(own)

## A tap on `cell` as the scene's tap would make it (no object under it), two frames on.
func _tap(farming: Node, cell: Vector2i) -> void:
	farming.tap(cell)
	await process_frame
	await process_frame

## A tap straight down onto outer object `index`.
func _tap_object(farming: Node, index: int) -> void:
	var object: Dictionary = farming.gatherables[index]
	farming.tap(Vector2i(-1, -1), (object.box as AABB).get_center() + Vector3(0, 30, 0), Vector3.DOWN)
	await process_frame
	await process_frame

## Waits until what a second tap does is over (walk, hits, reply, the object played out). Returns {moved, frames}.
func _done(farming: Node, limit_ms := 30000) -> Dictionary:
	var start: Vector3 = scene._walk.position
	var deadline := Time.get_ticks_msec() + limit_ms
	var frames := 0
	await process_frame
	while (farming._running or farming.busy or farming.swinging) and Time.get_ticks_msec() < deadline:
		frames += 1
		await process_frame
	_check(not farming._running and not farming.busy and not farming.swinging, "what the second tap does finishes")
	var idle := Time.get_ticks_msec() + 6000
	while farming.gather_stage != null and farming.gather_stage.active() and Time.get_ticks_msec() < idle: await process_frame
	for _i in 3: await process_frame
	return {"moved": start.distance_to(scene._walk.position), "frames": frames}

## Waits until `cond` holds (at most `limit_ms`); whether it did.
func _until(cond: Callable, limit_ms := 15000) -> bool:
	var deadline := Time.get_ticks_msec() + limit_ms
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

## A free core cell `lo`..`hi` m from the player, more than two cells from each of `except`, with a way to stand beside it;
## SEN-C-793: inside the land the farm drew.
func _far_cell(farming: Node, lo: float, hi: float, except: Array = []) -> Vector2i:
	var house := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	var here: Vector3 = scene._walk.position
	scene._paths.forget()
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone != "core" or farming._path.has(at) or obstacles.has(at) or house.has(at) or Space.door_row(farming.farm).has(at) \
				or ParcelFarm.key(at) in farming.farm.tilled or farming.livestock.covers(at) or not Space.in_land(farming._data, at):
			continue
		var d: float = scene._walk.point(at).distance_to(here)
		if d < lo or d > hi: continue
		var apart := true
		for other: Vector2i in except: apart = apart and (absi(other.x - at.x) > 2 or absi(other.y - at.y) > 2)
		if not apart: continue
		if scene._paths.route(here, scene._paths.stand_cells([at])).is_empty(): continue
		return at
	return Vector2i(-1, -1)

func _free_block() -> Vector2i:
	var path := Space.protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 3:
			for dx in 3:
				var c := at + Vector2i(dx, dy)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)

func _flat(v: Vector3) -> Vector2: return Vector2(v.x, v.z)

## A clear spot 4–8 m from `at` with a way to one of `goals`, or null.
func _spot_near(at: Vector3, goals: Dictionary) -> Variant:
	scene._paths.forget()
	for cell: Dictionary in data.cells:
		var q: Vector3 = scene._walk.point(Vector2i(cell.x, cell.y))
		var d := _flat(q).distance_to(_flat(at))
		if d < 4.0 or d > 8.0 or not scene._walk.clear_position(q): continue
		if not scene._paths.route(q, goals).is_empty(): return q
	return null

func _cells() -> void:
	var own := dir + "_cells"
	var farming := await _open(_save(own, {"hoe_starter": 1, "pail": 1, "seed_carrot": 5}))
	var rules: Dictionary = farming.rules
	var till := ParcelFarm.energy_cost(rules, {"type": "till"})
	var a := _far_cell(farming, 4.0, 10.0)
	_check(a.x >= 0, "a free cell a walk away")
	if a.x < 0: return
	# One tap only selects.
	var version: int = farming.farm_version
	var energy: int = farming.energy_value()
	var start: Vector3 = scene._walk.position
	await _tap(farming, a)
	for _i in 20: await process_frame
	_check(farming.picked == a and not farming._running and farming.doing.is_empty(), "one tap selects the cell")
	_check(farming.farm_version == version and start.distance_to(scene._walk.position) < 0.01 and scene._route.is_empty(),
		"one tap walks nowhere and sends nothing")
	_check([farming._key.verb, farming._key.cost] == ["Till", "%d Energy" % till], "the key shows the selected cell: %s" % [farming._key.verb])
	# A second tap on it, any time later: walk up, till it, stop.
	await _tap(farming, a)
	var seen := await _done(farming)
	_check(seen.moved > 1.5 and ParcelFarm.key(a) in farming.farm.tilled, "a second tap walks up (%.1f m) and tills it" % seen.moved)
	_check(farming.farm_version == version + 1 and farming.energy_value() == energy - till, "one till, its %d Energy once" % till)
	_check(farming.picked == a and farming.doing.is_empty() and scene._route.is_empty() and scene._labour_left <= 0.0,
		"then the player stops, the cell still selected")
	_check(farming._key.verb == "Sow", "the key shows the cell's next step (%s)" % farming._key.verb)
	# 种田: the next second tap sows it where the player stands.
	version = farming.farm_version
	var seeds := int(farming.farm.bag.get("seed_carrot", 0))
	await _tap(farming, a)
	seen = await _done(farming)
	_check(farming.farm.crops.has(ParcelFarm.key(a)) and int(farming.farm.bag.get("seed_carrot", 0)) == seeds - 1
		and farming.farm_version == version + 1 and seen.moved < 0.5, "a second tap again sows it, no walk (%.1f m)" % seen.moved)
	# A dry carrot with the pail empty cannot be watered: no walk, the key's sentence as a toast.
	var b := _far_cell(farming, 4.0, 10.0, [a])
	await _tap(farming, b)
	await _tap(farming, b)
	await _done(farming)
	_check(ParcelFarm.key(b) in farming.farm.tilled, "another cell tilled")
	_check(farming.livestock != null, "the farm has its livestock layer")
	var carrot := a
	await _tap(farming, carrot)
	version = farming.farm_version
	start = scene._walk.position
	await _tap(farming, carrot)
	for _i in 20: await process_frame
	_check(farming._toast.current_text() == "Pail empty" and start.distance_to(scene._walk.position) < 0.01
		and farming.farm_version == version and not farming._running, "a dry carrot, the pail empty: `Pail empty`, no walk (%s)"
		% farming._toast.current_text())
	# Nothing to do on the path: a second tap there does nothing.
	var path_cell := Vector2i(-1, -1)
	for at: Vector2i in farming._path:
		# A yard weed may stand on the path (its cell offers Clear): only a bare path cell.
		if data.by_cell.has(at) and not farming.obstacle_cells().has(at) and scene._walk.point(at).distance_to(scene._walk.position) > 3.0:
			path_cell = at
	_check(path_cell.x >= 0, "a path cell a walk away")
	if path_cell.x >= 0:
		await _tap(farming, path_cell)
		version = farming.farm_version
		start = scene._walk.position
		var said: String = farming._toast.current_text()
		await _tap(farming, path_cell)
		for _i in 10: await process_frame
		_check(not farming._running and scene._route.is_empty() and start.distance_to(scene._walk.position) < 0.01
			and farming.farm_version == version and farming._toast.current_text() == said, "a second tap on the path does nothing")
	await _move_selection(farming, till)
	await _stop_the_walk(farming, till)
	await _stop_the_walk_by_finger(farming, till)
	await _stop_while_out(farming, till)
	await _stick(farming)
	await _short(farming, till)
	await _close(own)

## While the second tap's walk is under way, one tap elsewhere only moves the frame; the walk goes on and tills its cell.
func _move_selection(farming: Node, till: int) -> void:
	var b := _far_cell(farming, 5.0, 12.0)
	var c := _far_cell(farming, 3.0, 12.0, [b])
	_check(b.x >= 0 and c.x >= 0, "two free cells a walk away")
	if b.x < 0 or c.x < 0: return
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	await _tap(farming, b)
	await _tap(farming, b)
	_check(await _until(func(): return not scene._route.is_empty()), "the second tap walks")
	await _tap(farming, c)
	_check(farming.picked == c and farming.doing.get("cell") == b and not scene._route.is_empty(),
		"a tap elsewhere while walking: selected, the walk goes on")
	_check(_flat(farming._marker.position).distance_to(_flat(scene._walk.point(c))) < 0.05 and farming._marker.visible,
		"the frame moves to the newly selected cell")
	await _done(farming)
	_check(ParcelFarm.key(b) in farming.farm.tilled and not ParcelFarm.key(c) in farming.farm.tilled,
		"the walked-to cell is tilled, the selected one not")
	_check(farming.farm_version == version + 1 and farming.energy_value() == energy - till, "one till, its Energy once")
	_check(farming.picked == c and _flat(farming._marker.position).distance_to(_flat(scene._walk.point(c))) < 0.05,
		"afterwards the frame stays on the selected cell")

## A second tap elsewhere while walking stops the walk and does that one instead.
func _stop_the_walk(farming: Node, till: int) -> void:
	var d := _far_cell(farming, 5.0, 12.0)
	var e := _far_cell(farming, 3.0, 12.0, [d])
	_check(d.x >= 0 and e.x >= 0, "two more free cells")
	if d.x < 0 or e.x < 0: return
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	await _tap(farming, d)
	await _tap(farming, d)
	_check(await _until(func(): return not scene._route.is_empty()), "walking to the first")
	await _tap(farming, e)
	await _tap(farming, e)
	await _done(farming)
	_check(not ParcelFarm.key(d) in farming.farm.tilled and ParcelFarm.key(e) in farming.farm.tilled,
		"a second tap elsewhere stops the walk and tills that cell instead")
	_check(farming.farm_version == version + 1 and farming.energy_value() == energy - till, "Energy once, for the cell tilled")

## The same with a finger on the screen (V-2196): two quick taps at a cell's screen point while the player walks. The
## camera follows the walk and the second press recentres it, so the ground under the finger moves between the two; the
## second is still on the cell the first selected and does it. A tap there later picks what is under the finger then.
func _stop_the_walk_by_finger(farming: Node, till: int) -> void:
	var d := _far_cell(farming, 7.0, 14.0)
	_check(d.x >= 0, "a free cell well away")
	if d.x < 0: return
	var start: Vector3 = scene._walk.position
	await _tap(farming, d)
	await _tap(farming, d)
	_check(await _until(func(): return not scene._route.is_empty() and start.distance_to(scene._walk.position) > 2.5),
		"walking to it, well under way")
	var e := Vector2i(-1, -1)
	var p := Vector2.ZERO
	var except := [d]
	for _i in 12:
		e = _far_cell(farming, 2.0, 7.0, except)
		if e.x < 0: break
		p = (scene._camera as Camera3D).unproject_position(_flat3(scene._walk.point(e)))
		if scene.get_viewport().get_visible_rect().grow(-40.0).has_point(p) and _under(p) == e: break
		except.append(e)
		e = Vector2i(-1, -1)
	_check(e.x >= 0, "a free cell on the screen")
	if e.x < 0:
		await _done(farming)
		return
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	await _finger(p)
	_check(farming.picked == e and farming.doing.get("cell") == d and not scene._route.is_empty(),
		"a finger's tap on it selects it, the walk goes on")
	await _finger(p)
	_check(_under(p) != e, "the ground under the finger moved between the two taps (%s → %s)" % [e, _under(p)])
	await _done(farming)
	_check(not ParcelFarm.key(d) in farming.farm.tilled and ParcelFarm.key(e) in farming.farm.tilled,
		"the quick second tap in the same place stops the walk and tills the cell the first selected")
	_check(farming.farm_version == version + 1 and farming.energy_value() == energy - till, "Energy once, for the cell tilled")
	# Past RETAP_MS the tap is on what is under the finger now.
	await create_timer(scene.RETAP_MS / 1000.0 + 0.2).timeout
	var now := _under(p)
	if now != e and data.by_cell.has(now) and data.by_cell[now].zone == "core":
		version = farming.farm_version
		await _finger(p)
		_check(farming.picked == now and farming.farm_version == version and farming.doing.is_empty(),
			"a tap later in the same place selects what is under it now (%s, %s)" % [now, farming.picked])

## A tap on the screen at `p` through the joystick layer (press, a frame, lift), as a finger makes it, two frames on.
func _finger(p: Vector2) -> void:
	scene._controls._press(0, p)
	await process_frame
	scene._controls._lift()
	await process_frame
	await process_frame

## The ground cell under screen point `p` now.
func _under(p: Vector2) -> Vector2i:
	var camera: Camera3D = scene._camera
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(camera.project_ray_origin(p), camera.project_ray_normal(p))
	return scene._walk.cell_at(hit) if hit is Vector3 else Vector2i(-1, -1)

func _flat3(v: Vector3) -> Vector3: return Vector3(v.x, 0.0, v.z)

## Stopped while a till is out (its labour clip playing): that till lands once, then the new one; each priced once.
func _stop_while_out(farming: Node, till: int) -> void:
	var f := _far_cell(farming, 3.0, 9.0)
	var g := _far_cell(farming, 3.0, 12.0, [f])
	_check(f.x >= 0 and g.x >= 0, "two more free cells")
	if f.x < 0 or g.x < 0: return
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	await _tap(farming, f)
	await _tap(farming, f)
	_check(await _until(func(): return scene._route.is_empty() and scene._labour_left > 0.0 and farming.busy), "tilling the first")
	await _tap(farming, g)
	await _tap(farming, g)
	await _done(farming)
	_check(ParcelFarm.key(f) in farming.farm.tilled and ParcelFarm.key(g) in farming.farm.tilled, "the till out lands, then the new one")
	_check(farming.farm_version == version + 2 and farming.energy_value() == energy - 2 * till,
		"two tills, each priced once (%d → %d)" % [energy, farming.energy_value()])

## The stick during the walk stops it: nothing sent.
func _stick(farming: Node) -> void:
	var h := _far_cell(farming, 5.0, 12.0)
	_check(h.x >= 0, "one more free cell")
	if h.x < 0: return
	var version: int = farming.farm_version
	await _tap(farming, h)
	await _tap(farming, h)
	_check(await _until(func(): return not scene._route.is_empty()), "walking to it")
	scene._movement = Vector2(1, 0)
	for _i in 4: await process_frame
	scene._movement = Vector2.ZERO
	await _done(farming)
	_check(farming.farm_version == version and not ParcelFarm.key(h) in farming.farm.tilled and farming.doing.is_empty(),
		"the stick stops the walk, nothing sent")

## Short of Energy: walks up, does nothing; the key says why; no Energy card.
func _short(farming: Node, till: int) -> void:
	var k := _far_cell(farming, 4.0, 12.0)
	_check(k.x >= 0, "a last free cell")
	if k.x < 0: return
	farming.farm.energy = {"value": till - 1, "at": farming.server_now(), "rested_on": null}
	var version: int = farming.farm_version
	await _tap(farming, k)
	await _tap(farming, k)
	var seen := await _done(farming)
	_check(seen.moved > 1.5 and farming.farm_version == version and not ParcelFarm.key(k) in farming.farm.tilled,
		"short of Energy: walks up (%.1f m), tills nothing" % seen.moved)
	_check([farming._key.cost, farming._key.state] == ["Need %d Energy" % till, UiSceneAction.State.INSUFFICIENT] and farming.energy_modal == "",
		"the key says why, no Energy card (%s)" % [[farming._key.cost, farming._key.state, farming.energy_modal]])

## An outer tree chopped down whole, then regrowing; a stop between two hits spends nothing; a yard tree cleared.
func _gathering() -> void:
	var own := dir + "_gather"
	var farming := await _open(_save(own, {"hoe_starter": 1}))
	var rules: Dictionary = farming.rules
	# Two trees, the player put a walk away from the first (the yard's trees stand well beyond the arrival).
	var trees := []
	var spot = null
	for i in farming.gatherables.size():
		if farming.gatherables[i].kind != "tree": continue
		# One a tap from straight above picks (in a grove a neighbour's crown may stand over it).
		if farming._object_on_ray((farming.gatherables[i].box as AABB).get_center() + Vector3(0, 30, 0), Vector3.DOWN) != i: continue
		if trees.is_empty():
			spot = _spot_near(farming.gatherables[i].origin, farming.gather_stands(i))
			if spot == null: continue
		trees.append(i)
		if trees.size() == 2: break
	_check(trees.size() == 2 and spot != null, "two trees, a spot a walk away from one")
	if trees.size() < 2 or spot == null:
		await _close(own)
		return
	scene._walk.position = spot
	scene._actor.position = spot
	await process_frame
	var tree: int = trees[0]
	var id: String = farming.gatherables[tree].id
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	var wood := int(farming.farm.bag.get("wood", 0))
	var hits: int = farming.contacts.size()
	var start: Vector3 = scene._walk.position
	await _tap_object(farming, tree)
	for _i in 20: await process_frame
	_check(farming.picked_object == tree and farming.farm_version == version and start.distance_to(scene._walk.position) < 0.01,
		"one tap selects the tree, nothing more (%s)" % [[farming.picked_object, tree, farming.farm_version, version, start.distance_to(scene._walk.position), farming.contacts.size() - hits]])
	await _tap_object(farming, tree)
	var seen := await _done(farming)
	_check(seen.moved > 1.0 and farming.contacts.size() - hits == 3 and farming.farm.gathered.has(id),
		"a second tap walks up (%.1f m) and chops the tree down: %d hits" % [seen.moved, farming.contacts.size() - hits])
	_check(farming.farm_version == version + 1 and farming.energy_value() == energy - 3 and int(farming.farm.bag.get("wood", 0)) == wood + 2,
		"one gather, 3 Energy once, 2 Timber")
	_check(farming.gap(tree) <= farming.GATHER_REACH_M and farming.doing.is_empty(), "chopped from within reach, then stopped")
	# Growing back: a second tap is not walked; the key's words as a toast.
	scene._walk.position = start
	scene._actor.position = start
	version = farming.farm_version
	await _tap_object(farming, tree)
	for _i in 20: await process_frame
	_check(farming._toast.current_text().begins_with("Regrowing · ") and farming.farm_version == version
		and start.distance_to(scene._walk.position) < 0.01, "a regrowing tree: no walk, `%s`" % farming._toast.current_text())
	# Stopped between two hits: the tree sends nothing, spends nothing; the cell tapped twice is tilled for its price.
	var other: int = trees[1]
	var other_id: String = farming.gatherables[other].id
	energy = farming.energy_value()
	version = farming.farm_version
	hits = farming.contacts.size()
	await _tap_object(farming, other)
	await _tap_object(farming, other)
	_check(await _until(func(): return farming.contacts.size() == hits + 1, 20000), "the first chop lands")
	var cell := _far_cell(farming, 2.0, 40.0)
	_check(cell.x >= 0, "a free cell to turn to")
	if cell.x >= 0:
		await _tap(farming, cell)
		await _tap(farming, cell)
		await _done(farming)
		var till := ParcelFarm.energy_cost(rules, {"type": "till"})
		_check(not farming.farm.gathered.has(other_id) and farming.contacts.size() - hits < 3, "stopped between hits: the tree stands")
		_check(ParcelFarm.key(cell) in farming.farm.tilled and farming.farm_version == version + 1 and farming.energy_value() == energy - till,
			"only the till is sent and priced (%d → %d)" % [energy, farming.energy_value()])
	await _yard_tree(farming)
	await _close(own)

## A yard tree (a core obstacle covering a block): tapped on one of its cells, then on another: cleared whole.
func _yard_tree(farming: Node) -> void:
	var block := []
	for anchor: Vector2i in farming._anchors:
		if farming.core_role(anchor) != "tree" or ParcelFarm.key(anchor) in farming.farm.cleared: continue
		var cells := []
		for at: Vector2i in farming._obstacles:
			if farming._obstacles[at] == anchor: cells.append(at)
		scene._paths.forget()
		if cells.size() > 1 and not scene._paths.route(scene._walk.position, scene._paths.stand_cells(cells)).is_empty():
			block = cells
			break
	_check(block.size() > 1, "a yard tree with a way to it")
	if block.is_empty(): return
	var anchor: Vector2i = farming._obstacles[block[0]]
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	var hits: int = farming.contacts.size()
	var price := ParcelFarm.energy_cost(farming.rules, {"type": "clear_obstacle", "role": "tree"})
	await _tap(farming, block[0])
	await _tap(farming, block.back())
	await _done(farming)
	_check(ParcelFarm.key(anchor) in farming.farm.cleared and farming.contacts.size() - hits == int(GatherFx.core("tree").get("hits", 1)),
		"another cell of the same tree is the same thing: cleared whole (%d hits)" % (farming.contacts.size() - hits))
	_check(farming.farm_version == version + 1 and farming.energy_value() == energy - price, "one clear, its %d Energy once" % price)

## A coop's hens fed from afar until their trough is full (SEN-C-775, R16: one Feed puts in every meal there is room, carrots
## and Energy for), then the player stops.
func _feeding() -> void:
	var own := dir + "_feed"
	# SEN-C-776: the coop's blueprint is there from the start; it takes 8 Timber and 4 Stone. SEN-C-816: it goes down empty; farm
	# Lv2's hen is in the bag and is placed in it.
	var bag := {"hoe_starter": 1, "wood": 8, "stone": 4, "crop_carrot": 25}
	var farming := await _open(_save(own, bag, [], 3, 2))
	# The yard's obstacles cleared, so the coop finds room.
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	scene.queue_free()
	await process_frame
	farming = await _open(_save(own, bag, cleared.keys(), 4, 2, {"coop": ["hen_white"]}))
	var obstacles: Dictionary = farming.obstacle_cells()
	for turns in 4:
		var at = Building.nearest(scene._data, data.spawn, Vector2i(7, 5), Building.blocked(obstacles, farming.farm), farming.protected_path(),
			scene._walk_blocked(obstacles), turns, "coop")
		if at == null: continue
		await farming.send({"type": "place_building", "building": "coop", "x": at.x, "y": at.y, "rotation": turns})
		await farming.send({"type": "place_animal", "building": int(farming.farm.buildings[-1].id)})
		break
	for _i in 3: await process_frame
	var coops: Array = scene.buildings_state().filter(func(b): return b.type == "coop")
	_check(coops.size() == 1, "the coop stands")
	if coops.is_empty():
		await _close(own)
		return
	var hens: int = (coops[0].get("animals", []) as Array).size()
	var feeder: Vector3 = farming.livestock._yards.values()[0].feeder_points[0]
	var floor_cell := Vector2i(-1, -1)
	for r in [0.5, 0.7, 0.9]:
		for k in 16:
			var q: Vector3 = feeder + Vector3(r, 0, 0).rotated(Vector3.UP, k * TAU / 16)
			if floor_cell.x < 0 and scene._walk.clear_position(q) and farming.livestock.covers(scene._walk.cell_at(q)): floor_cell = scene._walk.cell_at(q)
	var away = null
	scene._paths.forget()
	for cell: Dictionary in data.cells:
		var q: Vector3 = scene._walk.point(Vector2i(cell.x, cell.y))
		if away == null and q.distance_to(feeder) > 4.0 and q.distance_to(feeder) < 10.0 and not farming.livestock.covers(Vector2i(cell.x, cell.y)) \
				and scene._walk.clear_position(q) and not scene._paths.route(q, scene._paths.stand_cells([scene._walk.cell_at(feeder)])).is_empty():
			away = q
	_check(hens >= 1 and floor_cell.x >= 0 and away != null, "hens, the coop's floor and a spot away from it (%d hens)" % hens)
	if floor_cell.x < 0 or away == null:
		await _close(own)
		return
	scene._walk.position = away
	scene._actor.position = away
	farming.picked = null
	await process_frame
	await process_frame
	var energy: int = farming.energy_value()
	var version: int = farming.farm_version
	var carrots := int(farming.farm.bag.get("crop_carrot", 0))
	await _tap(farming, floor_cell)
	for _i in 10: await process_frame
	_check(farming.farm_version == version and (away as Vector3).distance_to(scene._walk.position) < 0.01, "one tap on the coop selects it")
	await _tap(farming, floor_cell)
	var seen := await _done(farming, 60000)
	var fed: int = farming.farm_version - version
	var coop: Dictionary = scene.buildings_state().filter(func(b): return b.type == "coop")[0]
	var cap := ParcelFarm.trough_cap(farming.rules.buildings.coop.livestock, hens)
	_check(seen.moved > 2.0 and fed == 1 and int(farming.farm.bag.get("crop_carrot", 0)) == carrots - cap
		and ParcelFarm.drops_in(farming.farm, int(coop.id)).size() == cap,
		"a second tap walks up (%.1f m) and fills the trough in one Feed: %d sent, %d eggs on their way" % [seen.moved, fed, cap])
	_check(farming.energy_value() == energy - cap, "1 Energy a meal, once each")
	_check(ParcelFarm.feed_refusal(farming.rules, farming.farm, coop, farming.server_now()) == "TROUGH_FULL" and farming.doing.is_empty(),
		"then the player stops: the trough is full")
	await _close(own)
