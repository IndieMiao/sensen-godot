extends SceneTree
## SEN-C-775 pictures for the merge boundary check (C-775#27): the level-up toast, the XP tags, the grey level keys and the
## coop's trough. Desktop frames by script, not device evidence; the window is the phone (1080 wide is 360 × 3).
##   godot --path . --resolution 1080x2340 --script res://tools/dev/dynamic_farm/c775_shots.gd -- <empty dir> farm
##   godot --path . --resolution 1080x2400 --script res://tools/dev/dynamic_farm/c775_shots.gd -- <empty dir> town
## farm: the farm scene on the selection fixture parcel at Lv2, Farming a hair under 6: the bag with Carrot Seeds (Little
## XP) and Beet Seeds (High XP) picked; a ripe carrot harvested (Farming 6: the toast); by the coop's feeder before and
## after one Feed. town: Jasmine's counter (seed rows' XP tags, the grey `Farming Lv6 needed` / `Fishing Lv5 needed`
## rows) and Scott's Animals sheet (`Farm Lv4 needed`, `Farm Lv6 needed`) in a 360 × 800 view drawn × 3.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const PARCEL := "p-c775"
const T0 := 1795406400000
const SCALE := 3

var out := ""

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("give <empty dir> farm|town")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(300).timeout.connect(func():
		push_error("c775_shots timed out")
		quit(1))
	UiMotion.reduced = true
	if args[1] == "farm": await _farm_shots()
	else: await _town_shots()
	quit(0)

func _xp(skill: String, level: int) -> float:
	return 0.0 if level <= 1 else float(ParcelFarm.rules().skills.list[skill].xp[level - 2])

func _save(now: int) -> Dictionary:
	var s := ParcelFarm.empty_state()
	s.welcomed_at = now - 8 * 86400000
	s.bag = {"blueprint_cottage": 1}
	s = ParcelFarm.apply(ParcelFarm.rules(), s, [{"type": "place_house", "x": 9, "y": 9}], now).state
	s.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "seed_beet": 2, "seed_pea": 2, "crop_carrot": 30, "blueprint_coop": 1}
	s.level = 2
	s.coins = 300
	s.blueprints_claimed = {"coop": now}
	s.sales = 3
	s.energy = {"value": 215, "at": now, "rested_on": null}
	s.skills = {"xp": {"farming": _xp("farming", 6) - 0.01}, "firsts": ["crop_carrot"]}
	return s

func _open(raw: Dictionary, store: RefCounted) -> Array:
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	return [scene, farming]

func _farm_shots() -> void:
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var dir := out.path_join("save_farm")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var store := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := _save(now)
	store._save(seeded, 3)
	var opened := await _open(raw, store)
	var scene: Node = opened[0]
	var farming: Node = opened[1]
	# The yard's obstacles cleared (room for the coop), a ripe carrot on a free core cell.
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	var data: Dictionary = scene._data
	var taken := ParcelFarm.building_cells(seeded)
	var ripe := ""
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if ripe == "" and cell.zone == "core" and not farming._path.has(at) and not taken.has(at) and (at - data.spawn).length() > 2.5 \
				and (at - data.spawn).length() < 5.0:
			ripe = ParcelFarm.key(at)
	seeded.tilled = [ripe]
	seeded.crops = {ripe: {"crop": "crop_carrot", "planted_at": now - 120000, "ripe_at": now - 60000, "watered_at": now - 120000}}
	store._save(seeded, 4)
	scene.queue_free()
	await _frames(2)
	opened = await _open(raw, store)
	scene = opened[0]
	farming = opened[1]
	var obstacles: Dictionary = farming.obstacle_cells()
	for turns in 4:
		var at = Building.nearest(scene._data, data.spawn, Vector2i(7, 5), Building.blocked(obstacles, farming.farm), farming.protected_path(),
			scene._walk_blocked(obstacles), turns, "coop")
		if at == null: continue
		await farming.send({"type": "place_building", "building": "coop", "x": at.x, "y": at.y, "rotation": turns})
		break
	await _frames(10)
	farming.bag_seen_path = dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	# The bag: a seed's XP tag on the name line.
	farming.open_bag("", "items")
	await _frames(40)
	for id in ["seed_carrot", "seed_beet"]:
		farming.select_bag_item(id)
		await _frames(20)
		await _shot(root.get_texture(), "C-775-bag-xp-%s.png" % id)
	farming.close_bag()
	await _frames(30)
	# The ripe carrot harvested: Farming 6 opens Pineapple, Sweet Potato, the Lemon Sapling and the fertilizer.
	await farming.send({"type": "harvest", "cell": ripe})
	await _wait(0.4)
	await _shot(root.get_texture(), "C-775-level-up-toast.png")
	await _wait(3.5)
	# By the coop's feeder: Feed fills the trough in one press, then the hens are fed.
	var yards: Array = farming.livestock._yards.values()
	if yards.is_empty():
		push_error("no coop yard")
		return
	var stand = null
	for p: Vector3 in yards[0].feeder_points:
		for r in [0.5, 0.7, 0.9]:
			for k in 16:
				var q: Vector3 = p + Vector3(r, 0, 0).rotated(Vector3.UP, k * TAU / 16)
				if stand == null and scene._walk.clear_position(q): stand = q
	if stand == null:
		push_error("no spot by the feeder")
		return
	scene._walk.position = stand
	scene._actor.position = stand
	farming.picked = null
	await _wait(1.0)
	print("C775_SHOTS feed key: %s · %s" % [farming._key.verb, farming._key.cost])
	await _shot(root.get_texture(), "C-775-coop-feed.png")
	farming._key.pressed_down.emit()
	var deadline := Time.get_ticks_msec() + 30000
	while farming.busy and Time.get_ticks_msec() < deadline: await process_frame
	await _wait(3.5)
	print("C775_SHOTS fed key: %s · %s" % [farming._key.verb, farming._key.cost])
	await _shot(root.get_texture(), "C-775-coop-trough-full.png")
	scene.queue_free()
	await _frames(2)

func _view() -> Array:
	var view := SubViewport.new()
	view.transparent_bg = false
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.size = Vector2i(360 * SCALE, 800 * SCALE)
	view.size_2d_override = Vector2i(360, 800)
	view.size_2d_override_stretch = true
	root.add_child(view)
	var back := TextureRect.new()
	back.texture = load("res://assets/ui/backgrounds/city-garden.png")
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stage := Control.new()
	stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(back)
	view.add_child(stage)
	return [view, stage]

func _town_save() -> Dictionary:
	var coop := {"id": 1, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1,
		"built_at": T0 - 60000, "animals": ["hen_white"]}
	var barn := {"id": 2, "type": "barn", "model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0,
		"built_at": T0 - 60000, "animals": [], "cutouts": [[0, 0, 2, 2]]}
	var pen := {"id": 3, "type": "sheep_pen", "model": "sheep_pen", "x": 20, "y": 30, "width": 6, "depth": 6, "rotation": 0,
		"built_at": T0 - 60000, "animals": []}
	return ParcelFarm.normalize({"v": 1, "buildings": [coop, barn, pen], "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 10, "rod_starter": 1}, "fishing": {"gifted_at": T0 - 86400000}, "welcomed_at": T0 - 8 * 86400000, "coins": 900, "sales": 3, "gathered": {},
		"blueprints_claimed": {"coop": T0 - 3600000}, "energy": {"value": 200, "at": T0, "rested_on": null}, "drops": [],
		"drop_seq": 0, "level": 3, "requests_done": 15,
		"skills": {"xp": {"farming": _xp("farming", 5), "ranching": _xp("ranching", 2)}, "firsts": []}})

func _town_shots() -> void:
	var Town: GDScript = load("res://scenes/dynamic_farm/parcel_town.gd")
	# Jasmine's counter: the shelf's top (seed rows with their XP tags) and its end (the grey level keys).
	var made := _view()
	var view: SubViewport = made[0]
	var dir := out.path_join("save_town")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0
	store._save(_town_save(), 1)
	var town: Control = Town.open(made[1], Town.MARKET, store, PARCEL, dir.path_join("met.json"))
	await _wait(0.5)
	town.keys.trade.activated.emit()
	await _wait(0.8)
	var counter = town.counter
	await _shot(view.get_texture(), "C-775-counter-seeds-xp.png")
	var ids: Array = counter.shelf_ids()
	print("C775_SHOTS shelf: %s" % [ids])
	for id in ["seed_pineapple", "rod_carbon"]:
		var row: Control = counter.row_of(id)
		if row == null or not is_instance_valid(row) or row.buy == null: continue
		counter.shelf_scroll.ensure_control_visible(row)
		await _wait(0.4)
		print("C775_SHOTS %s: %s" % [id, row.buy.reason])
		await _shot(view.get_texture(), "C-775-counter-grey-%s.png" % id)
	town.close()
	await _wait(0.3)
	view.queue_free()
	# Scott's Animals sheet at farm Lv3, Ranching 2.
	made = _view()
	view = made[0]
	town = Town.open(made[1], Town.CARPENTER, store, PARCEL, dir.path_join("met2.json"))
	await _wait(0.5)
	town.keys.animals.activated.emit()
	await _wait(0.8)
	await _shot(view.get_texture(), "C-775-animals-sheet.png")
	town.close()
	await _wait(0.2)

func _shot(texture: Texture2D, name: String) -> void:
	await RenderingServer.frame_post_draw
	texture.get_image().save_png(out.path_join(name))

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _wait(secs: float) -> void:
	await create_timer(secs).timeout
	await process_frame
