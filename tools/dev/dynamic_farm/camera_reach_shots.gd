extends SceneTree
## C-288 review captures (G05, G06) on C-34's local save, rendered by desktop Godot: scripted state, not touch or device
## evidence (the Android touch check is its own work item).
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/camera_reach_shots.gd -- <farm.json> <out>
## Writes into <out>: 01-zoom-old-max.png (the old 1.4 limit), 02-zoom-yard.png (pinched fully out: the whole yard),
## 03-place-start.png / 04-place-panned.png (the coop's preview, then two fingers panned and zoomed: the preview stays),
## 05-marker-tilled-before.png / 06-marker-tilled-after.png (the target frame on a tilled cell at the old 0.045 m without
## the rim, then as now), 07-marker-bare.png (on untilled ground), 08-marker-far.png (the tilled cell's frame zoomed out),
## and shots.json (zoom values, frame heights). The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
var scene
var store
var raw: Dictionary
var out := ""
var notes := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		quit(1)
		return
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	out = args[1]
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	store = LocalStore.new(raw.block_id, save_dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "blueprint_coop": 1}
	store._save(seeded, 2)
	var farming = await _open()
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	# The player's middle-of-yard cell and a row of tilled cells beside it.
	var middle := _yard_middle_cell(farming)
	var tilled: Array = []
	for dx in range(-2, 3):
		var c: Vector2i = middle + Vector2i(dx, 2)
		if farming._data.by_cell.has(c) and farming._data.by_cell[c].zone == "core" and not farming._path.has(c): tilled.append(ParcelFarm.key(c))
	seeded.tilled = tilled
	store._save(seeded, 3)
	scene.queue_free()
	for i in 3: await process_frame
	farming = await _open()
	var spot: Vector3 = scene._walk.point(middle)
	scene._walk.position = spot
	scene._actor.position = spot
	scene._focus = spot
	scene._place_camera()
	await _settle()
	# G05 zoom.
	scene._zoom = 1.4
	scene._place_camera()
	await _shot("01-zoom-old-max")
	var limit: float = scene.zoom_out_limit()
	for i in 60: scene._controls.zoom_changed.emit(1.15)
	notes.zoom = {"old_max": 1.4, "yard_limit": limit, "now": scene.zoom()}
	await _shot("02-zoom-yard")
	# G06 marker, close up.
	for i in 60: scene._controls.zoom_changed.emit(0.9)
	await _settle()
	var cell: Vector2i = ParcelFarm.parse_key(tilled[-1]) if tilled.size() > 0 else middle
	farming.pick(cell)
	await _settle()
	var material: ShaderMaterial = farming._marker.material_override
	var after_y: float = farming._marker.position.y
	# Before: the former height and no rim, minimum width off (the shader otherwise matches the former texture).
	farming.set_process(false)
	scene.set_process(false)
	farming._marker.position.y = 0.045
	material.set_shader_parameter("rim", Color(0, 0, 0, 0))
	material.set_shader_parameter("min_line_px", 0.0)
	await _shot("05-marker-tilled-before")
	farming._marker.position.y = after_y
	material.set_shader_parameter("rim", Color(0.18, 0.12, 0.06, 0.55))
	material.set_shader_parameter("min_line_px", 2.0)
	scene.set_process(true)
	farming.set_process(true)
	await _shot("06-marker-tilled-after")
	notes.marker = {"tilled_y": after_y, "soil_top": farming._crop_art.soil_top(), "before_y": 0.045}
	# Untilled ground next to the row.
	farming.pick(middle + Vector2i(0, -2))
	await _settle()
	notes.marker.bare_y = farming._marker.position.y
	await _shot("07-marker-bare")
	farming.pick(cell)
	await _settle()
	for i in 8: scene._controls.zoom_changed.emit(1.15)
	await _settle()
	notes.marker.far_zoom = scene.zoom()
	await _shot("08-marker-far")
	# G05 placement: the coop's preview, then a two-finger pan and pinch.
	for i in 60: scene._controls.zoom_changed.emit(0.9)
	scene._controls.zoom_changed.emit(1.25)
	scene.begin_placement("coop")
	await _settle()
	var p = scene._placement
	var start: Vector2i = p.at
	await _shot("03-place-start")
	var view: Vector2 = scene.get_viewport().get_visible_rect().size
	var a := view * Vector2(0.35, 0.45)
	var b := view * Vector2(0.65, 0.55)
	_touch(0, a, true)
	_touch(1, b, true)
	await process_frame
	for i in 16:
		_drag(0, a + Vector2(-9 * i, 0) + Vector2(i, i))
		_drag(1, b + Vector2(-9 * i, 0) - Vector2(i, i))
		await process_frame
	_touch(0, a, false)
	_touch(1, b, false)
	await _settle()
	notes.placement = {"start": [start.x, start.y], "after": [p.at.x, p.at.y], "gesture_updates": p.gesture_updates,
		"zoom": scene.zoom()}
	await _shot("04-place-panned")
	var f := FileAccess.open(out.path_join("shots.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(notes, "  "))
	f.close()
	print("C288 SHOTS ", JSON.stringify(notes))
	quit(0)

func _open() -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _settle()
	return farming

func _yard_middle_cell(farming: Node) -> Vector2i:
	var cells: Array = []
	for cell: Vector2i in farming._data.by_cell:
		if farming._data.by_cell[cell].zone == "core" and not farming._path.has(cell): cells.append(cell)
	var sum := Vector2.ZERO
	for c: Vector2i in cells: sum += Vector2(c)
	var mean := sum / float(cells.size())
	var best: Vector2i = cells[0]
	for c: Vector2i in cells:
		if Vector2(c).distance_to(mean) < Vector2(best).distance_to(mean): best = c
	return best

func _settle() -> void:
	for i in 20: await process_frame

func _shot(name: String) -> void:
	print("C288 shot %s at %d ms" % [name, Time.get_ticks_msec()])
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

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
