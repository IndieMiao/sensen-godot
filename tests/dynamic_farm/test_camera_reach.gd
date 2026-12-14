extends SceneTree
## C-288 (SEN-C-285 playtest G05, G06) on the real parcel scene with the local save:
## - G05 zoom: pinching out goes past the old 1.4 until the whole yard (every core cell) is on the screen, inside the
##   top bar and the bottom controls, and stops there; pinching in still stops at 0.8.
## - G05 placement: two fingers pan and zoom the camera in the blueprint preview; a second finger landing just after the
##   first takes back the first one's move, the finger left after a pinch moves nothing, Build is never sent; one finger
##   alone still moves the preview. In the arrange mode two fingers pinch without picking a building.
## - G06: the target cell's frame stands over the soil block on a tilled cell and just over bare ground elsewhere.
## Run in the private preview project (README), optionally with `-- <farm.json>`.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
# Loaded at run time: the scene scripts need the autoloads, which a preload here would come before.
var Scene: GDScript
var Placement: GDScript
var Farming: GDScript
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var scene

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	Scene = load("res://scenes/dynamic_farm/dynamic_farm.gd")
	Placement = load("res://scenes/dynamic_farm/building_placement.gd")
	Farming = load("res://scenes/dynamic_farm/parcel_farming.gd")
	var args := OS.get_cmdline_user_args()
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0])) if not args.is_empty() else Fixture.farm()
	dir = "user://test_camera_reach_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var store := LocalStore.new(raw.block_id, dir)
	# SEN-C-776 (R25): the coop's and well's blueprints come from the start; one coop's and one well's Timber and Stone.
	var tilled := await _seed(store, {"hoe_starter": 1, "pail": 1, "wood": 10, "stone": 8})
	var farming := await _open(store)
	await _zoom()
	await _marker(farming, tilled)
	await _placement()
	await _arrange()
	await _close()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("CAMERA_REACH_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _open(store: RefCounted) -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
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
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	return farming

func _close() -> void:
	scene.queue_free()
	await process_frame
	await process_frame

## A welcomed save with the given bag, every core obstacle cleared and one core cell off the path tilled (returned).
func _seed(store: RefCounted, bag: Dictionary) -> Vector2i:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = bag
	store._save(seeded, 2)
	var farming := await _open(store)
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	var cell := Vector2i(-1, -1)
	for c: Vector2i in farming._data.by_cell:
		if farming._data.by_cell[c].zone == "core" and not farming._path.has(c) and c != cell:
			cell = c
			break
	seeded.tilled = [ParcelFarm.key(cell)]
	store._save(seeded, 3)
	await _close()
	return cell

## Every core cell's corners on the screen at the current view.
func _yard_on_screen() -> Dictionary:
	var camera: Camera3D = scene._camera
	var view: Vector2 = scene.get_viewport().get_visible_rect().size
	var cell_m: float = scene._data.cell_m
	var out := 0
	var total := 0
	var worst := Vector2.ZERO
	for cell: Vector2i in scene._data.by_cell:
		if scene._data.by_cell[cell].zone != "core": continue
		var middle: Vector3 = scene._walk.point(cell)
		for corner in [Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, 0.5)]:
			var p := camera.unproject_position(middle + corner * cell_m)
			total += 1
			if not Rect2(Vector2.ZERO, view).grow(0.5).has_point(p):
				out += 1
				worst = p
	return {"out": out, "total": total, "worst": worst}

## The core cell nearest the middle of the core's cells, on the ground.
func _yard_middle() -> Vector3:
	var sum := Vector3.ZERO
	var cells: Array = []
	for cell: Vector2i in scene._data.by_cell:
		if scene._data.by_cell[cell].zone == "core": cells.append(cell)
	for cell: Vector2i in cells: sum += scene._walk.point(cell)
	var mean := sum / float(cells.size())
	var best: Vector3 = scene._walk.point(cells[0])
	for cell: Vector2i in cells:
		var p: Vector3 = scene._walk.point(cell)
		if p.distance_to(mean) < best.distance_to(mean): best = p
	return best

func _zoom() -> void:
	var controls = scene._controls
	_check(is_equal_approx(scene.zoom(), 1.0), "opens at zoom 1")
	_check(_yard_on_screen().out > 0, "at zoom 1 the yard runs off the screen (the fixture is bigger than one view)")
	for i in 40: controls.zoom_changed.emit(0.9)
	_check(is_equal_approx(scene.zoom(), Scene.ZOOM_IN_MIN), "pinching in stops at %.1f: %.3f" % [Scene.ZOOM_IN_MIN, scene.zoom()])
	# From where the player arrives the limit is at least the old one and never past the cap.
	scene._focus = scene._actor.position
	var from_entry: float = scene.zoom_out_limit()
	_check(from_entry >= Scene.ZOOM_OUT_NEAR and from_entry <= Scene.ZOOM_OUT_CAP, "from the arrival point: %.2f" % from_entry)
	# The player standing in the middle of the yard (the camera follows the player, LOCK-01).
	var middle := _yard_middle()
	scene._walk.position = middle
	scene._actor.position = middle
	scene._focus = middle
	var limit: float = scene.zoom_out_limit()
	print("camera_reach: yard limit %.2f, from the arrival point %.2f" % [limit, from_entry])
	_check(limit > Scene.ZOOM_OUT_NEAR and limit <= Scene.ZOOM_OUT_CAP,
		"the yard needs more than the old 1.4 and stays under the cap: %.2f" % limit)
	for i in 60: controls.zoom_changed.emit(1.15)
	_check(is_equal_approx(scene.zoom(), limit), "pinching out stops at the limit: %.3f, limit %.3f" % [scene.zoom(), limit])
	if limit < Scene.ZOOM_OUT_CAP:
		var seen := _yard_on_screen()
		_check(seen.out == 0, "fully out, every core corner is on the screen: %d of %d off (%s)" % [seen.out, seen.total, seen.worst])
		# Inside the top bar and the bottom controls too.
		var camera: Camera3D = scene._camera
		var view: Vector2 = scene.get_viewport().get_visible_rect().size
		var pad: float = maxf(scene.top_bar_bottom(), Scene.YARD_FIT_BOTTOM_PX)
		var inside := 0
		var all := 0
		for cell: Vector2i in scene._data.by_cell:
			if scene._data.by_cell[cell].zone != "core": continue
			var p := camera.unproject_position(scene._walk.point(cell))
			all += 1
			if p.y >= pad - 2.0 and p.y <= view.y - pad + 2.0 and p.x >= 0.0 and p.x <= view.x: inside += 1
		_check(inside == all, "every core cell's middle is between the top bar and the bottom controls: %d of %d" % [inside, all])
	else:
		# A yard longer than the cap shows (known gap, docs/plans/C-288.md): the cap holds.
		print("camera_reach: this yard is longer than the cap shows; the far ends stay off the screen")
	for i in 10: controls.zoom_changed.emit(1.15)
	_check(is_equal_approx(scene.zoom(), limit), "no further out than the yard: %.3f" % scene.zoom())
	# A few frames of following leave it as it is.
	for i in 5: await process_frame
	_check(is_equal_approx(scene.zoom(), limit), "following the player keeps the zoom")
	for i in 60: controls.zoom_changed.emit(0.9)
	_check(is_equal_approx(scene.zoom(), Scene.ZOOM_IN_MIN), "and back in to %.1f" % Scene.ZOOM_IN_MIN)
	for i in 20: controls.zoom_changed.emit(1.1)
	await process_frame

func _marker(farming: Node, tilled: Vector2i) -> void:
	var top: float = farming._crop_art.soil_top()
	_check(top > 0.1, "a soil block stands %.3f m over the ground" % top)
	_check(farming._crop_art.has_soil(tilled), "the seeded cell is tilled")
	farming.pick(tilled)
	for i in 3: await process_frame
	_check(farming._marker.visible, "the tilled cell is targeted: %s" % [farming.current])
	_check(farming._walk.cell_at(farming._marker.position) == tilled, "the frame is on the tilled cell")
	_check(farming._marker.position.y >= top + Farming.MARKER_CLEARANCE - 0.0001,
		"G06: the frame stands over the soil (%.3f m, soil %.3f m)" % [farming._marker.position.y, top])
	var bare := Vector2i(-1, -1)
	for c: Vector2i in farming._data.by_cell:
		if farming._data.by_cell[c].zone == "core" and not farming._path.has(c) and not farming._crop_art.has_soil(c) \
				and not farming.obstacle_cells().has(c) and c.distance_to(tilled) > 3:
			bare = c
			break
	farming.pick(bare)
	for i in 3: await process_frame
	_check(farming._marker.visible and farming._walk.cell_at(farming._marker.position) == bare, "a bare core cell is targeted")
	_check(is_equal_approx(farming._marker.position.y, Farming.MARKER_LIFT), "on bare ground the frame stays %.3f m up: %.3f"
		% [Farming.MARKER_LIFT, farming._marker.position.y])
	var material := farming._marker.material_override as ShaderMaterial
	_check(material != null and material.get_shader_parameter("min_line_px") == Farming.MARKER_MIN_LINE_PX
		and material.get_shader_parameter("rim_px") == Farming.MARKER_RIM_PX, "the frame keeps a minimum width and a dark rim")
	# Refused (on the path) it turns the danger colour, as before.
	for c: Vector2i in farming._path:
		farming.pick(c)
		break
	for i in 3: await process_frame
	if farming._marker.visible and str(farming.current.get("refusal", "")) != "":
		_check(material.get_shader_parameter("tint") == UiTokens.COLOR_ACTION_DANGER, "a refused cell's frame is red")

func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = pressed
	root.push_input(e, true)

func _drag(index: int, at: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = at
	root.push_input(e, true)

func _placement() -> void:
	_check(scene.begin_placement("coop"), "the coop's preview starts")
	await process_frame
	var p = scene._placement
	var sent := {"confirmed": 0}
	p.confirmed.connect(func(_a, _r): sent.confirmed += 1)
	var view: Vector2 = scene.get_viewport().get_visible_rect().size
	var start: Vector2i = p.at
	var focus: Vector3 = scene._focus
	var zoom: float = scene.zoom()
	# Fingers of a pinch: one lands, the other a moment later; the first one's move is taken back.
	var a := view * Vector2(0.3, 0.35)
	var b := view * Vector2(0.7, 0.55)
	_touch(0, a, true)
	await process_frame
	var moved_to: Vector2i = p.at
	_touch(1, b, true)
	await process_frame
	_check(moved_to != start, "the first finger alone moved the preview (%s → %s)" % [start, moved_to])
	_check(p.at == start, "the second finger took that move back: %s" % [p.at])
	# Both fingers slide right and spread apart: the camera pans and zooms out, the preview stays.
	for i in 8:
		_drag(0, a + Vector2(6 * i, 0) - Vector2(4 * i, 4 * i))
		_drag(1, b + Vector2(6 * i, 0) + Vector2(4 * i, 4 * i))
		await process_frame
	_check(p.gesture_updates > 0, "the two-finger moves reached the camera: %d" % p.gesture_updates)
	_check(scene._focus.distance_to(focus) > 0.05, "the camera panned: %s → %s" % [focus, scene._focus])
	_check(scene.zoom() < zoom, "fingers spreading zoom in: %.3f → %.3f" % [zoom, scene.zoom()])
	_check(p.at == start, "the preview stayed where it was")
	# Pinching together zooms out past the old limit when the yard needs it.
	for i in 30:
		_drag(0, a + Vector2(48, 0) + Vector2(i, i))
		_drag(1, b + Vector2(48, 0) - Vector2(i, i))
		await process_frame
	_check(scene.zoom() > zoom, "fingers closing zoom out: %.3f" % scene.zoom())
	# One finger up; the other one moving moves nothing.
	_touch(1, b, false)
	await process_frame
	_drag(0, view * Vector2(0.5, 0.2))
	await process_frame
	_drag(0, view * Vector2(0.2, 0.6))
	await process_frame
	_check(p.at == start, "the finger left after a pinch moves nothing")
	_touch(0, view * Vector2(0.2, 0.6), false)
	await process_frame
	# A deliberate one-finger move is kept when a second finger joins later.
	var c := view * Vector2(0.5, 0.45)
	_touch(0, c, true)
	await process_frame
	_drag(0, c + Vector2(0, 40))
	await process_frame
	var placed: Vector2i = p.at
	await create_timer(Placement.TWO_FINGER_GRACE_MS / 1000.0 + 0.1).timeout
	_touch(1, c + Vector2(80, 0), true)
	await process_frame
	_check(p.at == placed, "a second finger joining a slow drag keeps where the preview was put")
	_touch(1, c + Vector2(80, 0), false)
	_touch(0, c + Vector2(0, 40), false)
	await process_frame
	# One finger alone still moves it.
	_touch(0, view * Vector2(0.5, 0.3), true)
	await process_frame
	_touch(0, view * Vector2(0.5, 0.3), false)
	await process_frame
	_check(p.at != placed, "one finger alone still moves the preview")
	_check(sent.confirmed == 0 and scene._placement == p, "no gesture built anything; the preview is still up")
	# A well (1×1, it fits anywhere in a yard) for the arrange check.
	scene.cancel_placement()
	await process_frame
	if scene.book_open(): scene.close_book(true)
	await process_frame
	_check(scene.begin_placement("well"), "the well's preview starts")
	p = scene._placement
	if p != null and p.reason != "":
		var spot: Vector2i = p.at
		for r in range(1, 20):
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if p.reason == "": break
					p.move_to(spot + Vector2i(dx, dy))
				if p.reason == "": break
			if p.reason == "": break
	if p != null: p._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while (scene._placement != null or scene._sending) and Time.get_ticks_msec() < deadline: await process_frame
	for i in 3: await process_frame
	_check(scene.buildings_state().size() == 1, "the well stands: %s" % [scene.buildings_state()])

func _arrange() -> void:
	var arrange = scene.begin_arrange()
	_check(arrange != null, "the arrange mode starts")
	if arrange == null: return
	await process_frame
	var id := int(scene.buildings_state()[0].id)
	var marker = scene.marker_point(id)
	_check(marker is Vector2, "the well has its marker")
	if not marker is Vector2: return
	var zoom: float = scene.zoom()
	# Two fingers land on the marker and the open ground, pinch, lift: no card.
	_touch(0, marker, true)
	_touch(1, marker + Vector2(90, 120), true)
	await process_frame
	for i in 6:
		_drag(1, marker + Vector2(90 + 6 * i, 120 + 8 * i))
		await process_frame
	_touch(0, marker, false)
	_touch(1, marker + Vector2(120, 160), false)
	await process_frame
	_check(arrange.card == null, "a pinch on the arrange mode picks no building")
	_check(not is_equal_approx(scene.zoom(), zoom), "and it zoomed: %.3f → %.3f" % [zoom, scene.zoom()])
	# A tap still picks it.
	marker = scene.marker_point(id)
	_touch(0, marker, true)
	await process_frame
	_touch(0, marker, false)
	await process_frame
	_check(arrange.card != null, "a tap on the marker still opens its card")
	scene.end_arrange()
	await process_frame
