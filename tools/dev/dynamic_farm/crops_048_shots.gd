extends SceneTree
## C-309 review pictures (scripted on the device stand-in save; not touch, device or server evidence):
##  1. Jasmine's shelf scrolled to the 0.4.8 seeds at farm level 4 (pineapple and sweet potato `Farm Lv5 needed`, strawberry
##     `Farm Lv6 needed`, melon `Farm Lv7 needed`), at level 5 (pineapple and sweet potato Buy) and at level 7 (all Buy).
##  2. Scott's upgrade sheet at Lv5 (`Farm Lv5 → Lv6`, 1,500 coins, 26 Timber, 20 Stone) and at Lv7 (the top).
##  3. A parcel field with the four 0.4.8 crops at their six stages (C-230's stages as stand-ins, tinted), each next to
##     the crop it borrows from, and a melon bought, sown, watered, ripened, harvested and sold through the same store.
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/crops_048_shots.gd -- <empty out dir> <farm.json>
## Run with a display (or a virtual one); SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const PARCEL := "p-review"
## Each 0.4.8 crop above the crop it borrows its stages from.
const ROWS := ["crop_pineapple", "crop_cabbage", "crop_sweet_potato", "crop_potato", "crop_strawberry", "crop_melon", "crop_pumpkin"]
const SEEDS_048 := ["seed_pineapple", "seed_sweet_potato", "seed_strawberry", "seed_melon"]
## Loaded at run time: these use autoloads (Localization, Avatar), which a preload here would compile before.
var Town: GDScript
var Upgrade: GDScript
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
		push_error("crops_048_shots timed out")
		quit(1))
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	Upgrade = load("res://scenes/dynamic_farm/parcel_upgrade.gd")
	root.size = Vector2i(360, 800)
	await _shelf()
	await _upgrade()
	await _board()
	if args.size() > 1: await _field(JSON.parse_string(FileAccess.get_file_as_string(args[1])))
	FileAccess.open(out.path_join("C-309_report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("CROPS_048_SHOTS ", JSON.stringify(report))
	quit()

func _shelf() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("E7F0DF")   # the map's occlusion colour, standing in for the map
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var store := LocalStore.new(PARCEL, dir)
	for level in [4, 5, 7]:
		store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": 0, "coins": 120,
			"level": level, "bag": {"crop_pineapple": 1, "crop_sweet_potato": 2, "crop_strawberry": 3, "crop_melon": 1, "hoe_starter": 1}}), level)
		var town: Control = Town.open(root, Town.MARKET, store, PARCEL, dir.path_join("met.json"))
		await _settle()
		town.keys.trade.activated.emit()
		await _settle()
		var box: ScrollContainer = town.counter.shelf_scroll
		box.scroll_vertical = int(box.get_v_scroll_bar().max_value)
		await _settle()
		await _shot("0%d_shelf_lv%d" % [[4, 5, 7].find(level) + 1, level])
		var keys := {}
		for id: String in SEEDS_048: keys[id] = str(town.counter.buy_spec(id).buttons[0].label)
		report["shelf_lv%d" % level] = keys
		town.close()
		await _settle()
	backdrop.queue_free()
	await _settle()

## Scott's sheet: Lv5 → Lv6 and the top at Lv7 (model only, read off the rules).
func _upgrade() -> void:
	var rules := ParcelFarm.rules()
	for level in [5, 6, 7]:
		var farm := ParcelFarm.empty_state()
		farm.level = level
		farm.coins = 1500
		farm.bag = {"wood": 26, "stone": 20}
		var m: Dictionary = Upgrade.model(rules, farm)
		report["upgrade_lv%d" % level] = {"title": m.title, "top": m.get("top", false), "reason": m.get("reason", ""),
			"tiles": m.get("tiles", []).map(func(t): return str(t)), "changes": m.get("changes", []).map(func(c): return "%s %s" % [c.text, c.note])}
		if level == 6: continue
		var backdrop := ColorRect.new()
		backdrop.color = Color("E7F0DF")
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.add_child(backdrop)
		var sheet = Upgrade.new(farm)
		root.add_child(sheet)
		await _settle()
		await _shot("0%d_upgrade_lv%d" % [4 if level == 5 else 5, level])
		sheet.queue_free()
		backdrop.queue_free()
		await _settle()

## A close board of the same rows on plain ground (no parcel, no avatar): row = crop, column = stage (sowing .. maturity),
## each 0.4.8 crop above the crop whose stages it borrows, with its name on the left.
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
	cam.size = 6.2
	var centre := Vector3(1.4, 0, 2.5)
	cam.position = centre + Vector3(0, 7, 6)
	world.add_child(cam)
	cam.look_at(centre)
	cam.current = true
	root.size = Vector2i(720, 640)
	await _settle()
	await _shot("06_board_048_stages")
	root.size = Vector2i(360, 800)
	world.queue_free()
	await _settle()

## Seven rows × six stages on free core cells near the arrival (each 0.4.8 crop above the crop it borrows), then a melon
## through the whole loop at level 7.
func _field(raw: Dictionary) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var clock := [now - 3600000]
	var store := LocalStore.new(raw.block_id, dir)
	store.now_ms = func() -> int: return clock[0]
	var scene = await _open(raw, store)
	var farming = scene._farming
	var need := ROWS.size() * 6 + 1
	# A 6 × 7 block (a row per crop) and one more cell for the melon's loop.
	var cells := _block(scene, farming, 6, ROWS.size())
	if not cells.is_empty():
		var rest := _nearest(scene, farming, need + 42).filter(func(c): return not cells.has(c))
		if not rest.is_empty(): cells.append(rest[0])
	if cells.size() < need: cells = _nearest(scene, farming, need)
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
	# The review save: farm level 7, six seeds of each row's crop, 100 coins and a full Energy bar (a fixture, not play).
	var path := dir.path_join(str(raw.block_id).validate_filename() + ".json")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	saved.farm.level = 7
	saved.farm.coins = 100
	saved.farm.energy = {"value": 260, "at": clock[0], "rested_on": null}
	for crop: String in ROWS: saved.farm.bag[ParcelFarm.rules().crops[crop].seed] = 6
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(saved))
	# Planted so that `now` is in the middle of each stage (maturity: just ripe); earliest first so the clock only goes on.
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
	clock[0] = now
	scene.queue_free()
	await process_frame
	scene = await _open(raw, store)
	farming = scene._farming
	scene._focus = scene._walk.point(cells[21])
	scene._zoom = 0.8
	scene._place_camera()
	farming._draw_crops()
	report.field = farming._crop_art.crop_counts()
	await _shot("07_field_048_crops")
	# A melon through the whole loop on the last free cell: buy at Lv7, sow, water, ripe after 120 s, harvest, sell.
	var loop := {}
	var cell: Vector2i = cells[need - 1]
	var key := ParcelFarm.key(cell)
	var r: Dictionary = store.send(farming.farm_version, [{"type": "buy", "item": "seed_melon", "count": 1}])
	loop.buy = [r.ok, int(r.farm.coins), int(r.farm.bag.get("seed_melon", 0))]
	version = _sow_water(store, r.farm_version, well, cell, "crop_melon")
	r = store.send(version, [{"type": "harvest", "cell": key}])
	loop.harvest_early = r.get("code", "ok")
	clock[0] = now + 120000
	r = store.send(version, [{"type": "harvest", "cell": key}])
	loop.harvest = [r.ok, int(r.farm.bag.get("crop_melon", 0))]
	var coins := int(r.farm.coins)
	r = store.send(r.farm_version, [{"type": "sell", "item": "crop_melon", "count": 1}])
	loop.sell = [r.ok, int(r.farm.coins) - coins]
	report.melon_loop = loop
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
## arrival, rows nearest the camera first; [] when none.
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

## The `count` free core cells nearest a point beyond the arrival, by rows (y, then x): six in a row per crop.
func _nearest(scene, farming, count: int) -> Array:
	var data: Dictionary = scene._data
	var taken := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	var spawn: Vector2i = data.spawn
	var aim := Vector2(spawn + Vector2i(0, 5))
	var cells: Array = []
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var hidden := absi(at.x - spawn.x) <= 1 and at.y >= spawn.y and at.y <= spawn.y + 3
		if cell.zone == "core" and not hidden and not farming._path.has(at) and not obstacles.has(at) and not taken.has(at):
			cells.append(at)
	cells.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return aim.distance_squared_to(Vector2(p)) < aim.distance_squared_to(Vector2(q)))
	var picked := cells.slice(0, count)
	picked.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return p.y < q.y or (p.y == q.y and p.x < q.x))
	return picked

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
	root.get_texture().get_image().save_png(out.path_join("C-309_%s.png" % name))
