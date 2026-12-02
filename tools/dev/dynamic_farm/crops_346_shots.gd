extends SceneTree
## C-346 review pictures (scripted on the device stand-in save; desktop render, not touch, device or server evidence):
##  1. A close board of the four 0.4.8 crops at their six stages (sowing .. maturity), now on C-333's own models.
##  2. Jasmine's shelf at farm level 7 scrolled to the 0.4.8 seeds (C-333's seed icons).
##  3. A parcel field with the four crops at their six stages, the quick bar holding the four seeds.
##  4. The farm's bag with the four seeds and the four crops (C-333's item icons).
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/crops_346_shots.gd -- <empty out dir> <farm.json>
## Run with a display (or a virtual one); SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const PARCEL := "p-review"
const ROWS := ["crop_pineapple", "crop_sweet_potato", "crop_strawberry", "crop_melon"]
const SEEDS := ["seed_pineapple", "seed_sweet_potato", "seed_strawberry", "seed_melon"]
## Loaded at run time: these use autoloads (Localization, Avatar), which a preload here would compile before.
var Town: GDScript
var out := ""
var dir := ""
var report := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	dir = out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	create_timer(300).timeout.connect(func():
		push_error("crops_346_shots timed out")
		quit(1))
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	report.renderer = RenderingServer.get_current_rendering_method()
	report.adapter = RenderingServer.get_video_adapter_name()
	report.icons = {}
	var items := ParcelItems()
	for id: String in SEEDS + ROWS: report.icons[id] = items.icon_of(id).resource_path
	report.libraries = {}
	for crop: String in ROWS: report.libraries[crop] = (CropArt.CROPS[crop][0] as PackedScene).resource_path
	root.size = Vector2i(360, 800)
	await _board()
	await _shelf()
	if args.size() > 1: await _field(JSON.parse_string(FileAccess.get_file_as_string(args[1])))
	FileAccess.open(out.path_join("C-346_report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("CROPS_346_SHOTS ", JSON.stringify(report))
	quit()

## Row = crop, column = stage (sowing .. maturity), on plain ground (no parcel, no avatar), each row named on the left.
func _board() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("E7F0DF")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.85, 0.85, 0.8)
	env.environment.ambient_light_energy = 0.6
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 1.1
	world.add_child(sun)
	var cell_m := 0.8
	var art := CropArt.new(func(cell: Vector2i) -> Vector3: return Vector3(cell.x * cell_m, 0, cell.y * cell_m), cell_m)
	world.add_child(art)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var soil := {}
	var crops := {}
	for r in ROWS.size():
		var grow := int(ParcelFarm.rules().crops[ROWS[r]].grow_seconds) * 1000
		for stage in range(1, 7):
			var at := now - grow - 1000 if stage == CropArt.MATURE else now - ((stage - 1) * 2 + 1) * grow / 10
			var key := "%d,%d" % [stage - 1, r]
			soil[key] = CropArt.WET
			crops[key] = {"crop": ROWS[r], "planted_at": at, "watered_at": at, "ripe_at": at + grow}
		var label := Label3D.new()
		label.text = ParcelItems().name_of(ROWS[r])
		label.font_size = 64
		label.pixel_size = 0.004
		label.modulate = Color(0.2, 0.2, 0.2)
		label.outline_size = 0
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.no_depth_test = true
		label.position = Vector3(-0.5, 0.1, r * cell_m)
		world.add_child(label)
	art.sync(soil, crops, now)
	report.board = art.crop_counts()
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 5.4
	var centre := Vector3(1.3, 0, 1.3)
	cam.position = centre + Vector3(0, 7, 6)
	world.add_child(cam)
	cam.look_at(centre)
	cam.current = true
	root.size = Vector2i(720, 560)
	await _settle()
	await _shot("01_board_stages")
	root.size = Vector2i(360, 800)
	world.queue_free()
	await _settle()

## Jasmine's shelf at level 7 (all four Buy), scrolled to the 0.4.8 seeds.
func _shelf() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("E7F0DF")   # the map's occlusion colour, standing in for the map
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var store := LocalStore.new(PARCEL, dir)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": 0, "coins": 500,
		"level": 7, "bag": {"crop_pineapple": 1, "crop_sweet_potato": 2, "crop_strawberry": 3, "crop_melon": 1, "hoe_starter": 1}}), 7)
	var town: Control = Town.open(root, Town.MARKET, store, PARCEL, dir.path_join("met.json"))
	await _settle()
	town.keys.trade.activated.emit()
	await _settle()
	var box: ScrollContainer = town.counter.shelf_scroll
	box.scroll_vertical = int(box.get_v_scroll_bar().max_value)
	await _settle()
	await _shot("02_shelf_lv7")
	town.close()
	await _settle()
	backdrop.queue_free()
	await _settle()

## Four rows × six stages on free core cells near the arrival, the bag holding only the four seeds and crops; then the bag.
func _field(raw: Dictionary) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var clock := [now - 3600000]
	var store := LocalStore.new(raw.block_id, dir)
	store.now_ms = func() -> int: return clock[0]
	var scene = await _open(raw, store)
	var farming = scene._farming
	var need := ROWS.size() * 6
	var cells := _block(scene, farming, 6, ROWS.size())
	if cells.size() < need:
		push_error("Not %d free core cells" % need)
		quit(1)
		return
	var version: int = farming.farm_version
	var till: Array = []
	for cell: Vector2i in cells: till.append({"type": "till", "cell": ParcelFarm.key(cell)})
	for i in range(0, till.size(), 12): version = store.send(version, till.slice(i, i + 12)).farm_version
	var well_at = _well_spot(scene, farming, cells)
	var placed := store.send(version, [{"type": "place_building", "building": "well", "x": well_at.x, "y": well_at.y, "rotation": 0}])
	version = placed.farm_version
	var well := int(ParcelFarm.wells(ParcelFarm.rules(), placed.farm)[0].id)
	# The review save: farm level 7, seven seeds of each crop (six to sow), 100 coins and a full Energy bar (a fixture, not play).
	var path := dir.path_join(str(raw.block_id).validate_filename() + ".json")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	saved.farm.level = 7
	saved.farm.coins = 100
	saved.farm.energy = {"value": 260, "at": clock[0], "rested_on": null}
	for crop: String in ROWS: saved.farm.bag[ParcelFarm.rules().crops[crop].seed] = 7
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(saved))
	var plan: Array = []
	for r in ROWS.size():
		var grow := int(ParcelFarm.rules().crops[ROWS[r]].grow_seconds) * 1000
		for stage in range(1, 7):
			var at := now - grow - 1000 if stage == CropArt.MATURE else now - ((stage - 1) * 2 + 1) * grow / 10
			plan.append({"cell": cells[r * 6 + stage - 1], "crop": ROWS[r], "at": at})
	plan.sort_custom(func(a, b): return int(a.at) < int(b.at))
	for p: Dictionary in plan:
		clock[0] = int(p.at)
		version = _sow_water(store, version, well, p.cell, p.crop)
		if version < 0: return
	# Then the bag holds only the four seeds (one sown each stage: one left) and one of each crop (a fixture), so the
	# quick bar's four slots are the four seeds and the bag shows all eight items.
	saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	saved.farm.bag = {}
	for crop: String in ROWS:
		saved.farm.bag[ParcelFarm.rules().crops[crop].seed] = 1
		saved.farm.bag[crop] = 1
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(saved))
	clock[0] = now
	scene.queue_free()
	await process_frame
	scene = await _open(raw, store)
	farming = scene._farming
	# The avatar just above the block and the camera on the block's middle (an idle camera drifts back to the avatar).
	var top: Vector2i = cells[0]
	scene._actor.position = scene._walk.point(top + Vector2i(3, -2))
	farming._draw_crops()
	report.field = farming._crop_art.crop_counts()
	report.bag = farming.farm.bag
	await _settle()
	scene._focus = scene._walk.point(top + Vector2i(3, 1))
	scene._zoom = 0.8
	scene._place_camera()
	await process_frame
	await _shot("03_field_quickbar")
	farming.open_bag()
	await _settle()
	await _settle()
	await _shot("04_bag")
	scene.queue_free()
	await process_frame

func ParcelItems() -> GDScript:
	return load("res://modules/dynamic_farm/parcel_items.gd")

func _sow_water(store: RefCounted, version: int, well: int, cell: Vector2i, crop: String) -> int:
	var sown: Dictionary = store.send(version, [{"type": "sow", "cell": ParcelFarm.key(cell), "crop": crop}])
	if not sown.ok:
		push_error("sow %s: %s" % [crop, sown.get("code")])
		quit(1)
		return -1
	var water: Array = [] if int(sown.farm.pail_water) > 0 else [{"type": "draw_water", "building": well}]
	water.append({"type": "water", "cell": ParcelFarm.key(cell)})
	var w: Dictionary = store.send(sown.farm_version, water)
	if not w.ok:
		push_error("water: %s" % w.get("code"))
		quit(1)
		return -1
	return int(w.farm_version)

func _open(raw: Dictionary, store: RefCounted) -> Node:
	var scene: Node3D = (load("res://scenes/dynamic_farm/dynamic_farm.tscn") as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message):
		push_error(message)
		quit(1))
	root.add_child(scene)
	while not state.ready or scene._farming.farm.is_empty(): await process_frame
	for i in 60: await process_frame
	return scene

## A w × h block of free core cells (off the path, obstacles, buildings and the arrival) nearest a point beyond the
## arrival; [] when none.
func _block(scene, farming, w: int, h: int) -> Array:
	var data: Dictionary = scene._data
	var taken := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	var spawn: Vector2i = data.spawn
	var free := {}
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone == "core" and not farming._path.has(at) and not obstacles.has(at) and not taken.has(at) and (at - spawn).length() > 2:
			free[at] = true
	var best: Array = []
	var best_d := INF
	for at: Vector2i in free:
		var ok := true
		for dy in h:
			for dx in w:
				if not free.has(at + Vector2i(dx, dy)): ok = false
		if not ok: continue
		var d := Vector2(at + Vector2i(w / 2, h / 2)).distance_to(Vector2(spawn + Vector2i(0, 6)))
		if d < best_d:
			best_d = d
			best = []
			for dy in h:
				for dx in w: best.append(at + Vector2i(dx, dy))
	return best

func _well_spot(scene, farming, block: Array) -> Variant:
	var data: Dictionary = scene._data
	var taken := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone == "core" and not farming._path.has(at) and not obstacles.has(at) and not taken.has(at) and not block.has(at) \
				and (at - data.spawn).length() > 3:
			return at
	return null

func _settle() -> void:
	for i in 40: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-346_%s.png" % name))
