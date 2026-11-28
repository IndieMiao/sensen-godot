extends SceneTree
## C-231 review pictures (scripted on the device stand-in save; not touch, device or server evidence):
##  1. Jasmine's shelf at farm level 1 (carrot and wheat rows shown, the shelf scrolls), scrolled down (cabbage and corn
##     `Farm Lv2 needed`, pumpkin `Farm Lv4 needed`), and at level 4 (all Buy); the bag half sells the new crops.
##  2. A parcel field with the six crops, each at its six stages (sowing .. maturity), C-230's models.
##  3. The bag with Corn Seeds picked, then the quick bar's Seeds end showing them (the seed the key sows).
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/crops_047_shots.gd -- <empty out dir> <farm.json>
## Run with a display (or a virtual one); SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const PARCEL := "p-review"
const CROPS := ["crop_carrot", "crop_wheat", "crop_potato", "crop_cabbage", "crop_corn", "crop_pumpkin"]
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
	create_timer(240).timeout.connect(func():
		push_error("crops_047_shots timed out")
		quit(1))
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	root.size = Vector2i(360, 800)
	await _shelf()
	if args.size() > 1: await _field(JSON.parse_string(FileAccess.get_file_as_string(args[1])))
	FileAccess.open(out.path_join("C-231_report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("CROPS_047_SHOTS ", JSON.stringify(report))
	quit()

func _shelf() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("E7F0DF")   # the map's occlusion colour, standing in for the map
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var store := LocalStore.new(PARCEL, dir)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": 0, "coins": 60, "level": 1,
		"bag": {"crop_wheat": 4, "crop_potato": 2, "crop_cabbage": 1, "crop_corn": 6, "crop_pumpkin": 1, "seed_carrot": 1, "hoe_starter": 1}}), 1)
	var town: Control = Town.open(root, Town.MARKET, store, PARCEL, dir.path_join("met.json"))
	await _settle()
	town.keys.trade.activated.emit()
	await _settle()
	await _shot("01_shelf_lv1")
	var box: ScrollContainer = town.counter.shelf_box
	box.scroll_vertical = int(box.get_v_scroll_bar().max_value)
	await _settle()
	await _shot("02_shelf_lv1_scrolled")
	report.shelf_lv1 = {}
	for id: String in town.counter.buy_prices: report.shelf_lv1[id] = str(town.counter.buy_spec(id).buttons[0].label)
	town.counter.grid.select("crop_pumpkin")
	town.counter.select("crop_pumpkin")
	await _settle()
	await _shot("03_sell_pumpkin")
	town.close()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join(PARCEL + ".json")))
	saved.farm.level = 4
	saved.farm.coins = 120
	store._save(ParcelFarm.normalize(saved.farm), int(saved.farm_version) + 1)
	town = Town.open(root, Town.MARKET, store, PARCEL, dir.path_join("met.json"))
	await _settle()
	town.keys.trade.activated.emit()
	await _settle()
	box = town.counter.shelf_box
	box.scroll_vertical = int(box.get_v_scroll_bar().max_value)
	await _settle()
	await _shot("04_shelf_lv4_scrolled")
	report.shelf_lv4 = {}
	for id: String in town.counter.buy_prices: report.shelf_lv4[id] = str(town.counter.buy_spec(id).buttons[0].label)
	var bought: Dictionary = await town.buy("seed_pumpkin", 1)
	report.bought_pumpkin = bool(bought.get("ok", false))
	await _settle()
	await _shot("05_bought_pumpkin_seeds")
	town.close()
	backdrop.queue_free()
	await _settle()

## Six crops × six stages on one block of free core cells near the arrival: row = crop, column = stage.
func _field(raw: Dictionary) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var clock := [now - 3600000]
	var store := LocalStore.new(raw.block_id, dir)
	store.now_ms = func() -> int: return clock[0]
	var scene = await _open(raw, store)
	var farming = scene._farming
	var cells := _block(scene, farming, 6, 6)
	if cells.is_empty(): cells = _nearest(scene, farming, 36)
	if cells.size() < 36:
		push_error("Not 36 free core cells")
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
	# The review save: farm level 4, six seeds of each crop and a full Energy bar (a fixture, not play).
	var path := dir.path_join(str(raw.block_id).validate_filename() + ".json")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	saved.farm.level = 4
	saved.farm.energy = {"value": 230, "at": clock[0], "rested_on": null}
	# One of each seed is left after planting, so the bag offers all six and the Seeds end starts on the carrot.
	for crop: String in CROPS: saved.farm.bag[ParcelFarm.rules().crops[crop].seed] = 7
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(saved))
	# Planted so that `now` is in the middle of each stage (maturity: just ripe); earliest first so the clock only goes on.
	var plan: Array = []
	for r in CROPS.size():
		var grow := int(ParcelFarm.rules().crops[CROPS[r]].grow_seconds) * 1000
		for stage in range(1, 7):
			var at := now - grow - 1000 if stage == CropArt.MATURE else now - ((stage - 1) * 2 + 1) * grow / 10
			plan.append({"cell": cells[r * 6 + stage - 1], "crop": CROPS[r], "at": at})
	plan.sort_custom(func(a, b): return int(a.at) < int(b.at))
	for p: Dictionary in plan:
		clock[0] = int(p.at)
		var sown := store.send(version, [{"type": "sow", "cell": ParcelFarm.key(p.cell), "crop": p.crop}])
		if not sown.ok:
			push_error("sow %s: %s" % [p.crop, sown.get("code")])
			quit(1)
			return
		var water: Array = [] if int(sown.farm.pail_water) > 0 else [{"type": "draw_water", "building": well}]
		water.append({"type": "water", "cell": ParcelFarm.key(p.cell)})
		var w := store.send(sown.farm_version, water)
		if not w.ok:
			push_error("water: %s" % w.get("code"))
			quit(1)
			return
		version = w.farm_version
	clock[0] = now
	scene.queue_free()
	await process_frame
	scene = await _open(raw, store)
	farming = scene._farming
	scene._focus = scene._walk.point(cells[14])
	scene._place_camera()
	farming._draw_crops()
	report.field = farming._crop_art.crop_counts()
	await _shot("06_field_six_crops")
	# The bag with Corn Seeds picked: the Seeds end and the key's seed follow it.
	report.seeds_end_before = str(farming._bar.seeds_item.get("id", ""))
	farming.open_bag("seed_corn")
	for i in 30: await process_frame
	farming.select_bag_item("seed_corn")
	for i in 30: await process_frame
	await _shot("07_bag_corn_seeds_picked")
	farming.close_bag()
	for i in 40: await process_frame
	report.seeds_end_after = str(farming._bar.seeds_item.get("id", ""))
	report.sow_seed = farming.sow_seed
	report.bar_slots = farming._bar.slots.map(func(it): return str(it.id))
	await _shot("08_seeds_end_corn")
	scene.queue_free()
	await process_frame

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
	root.get_texture().get_image().save_png(out.path_join("C-231_%s.png" % name))
