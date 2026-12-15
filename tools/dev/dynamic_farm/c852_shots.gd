extends SceneTree
## SEN-C-852 review captures, the same frames before and after the wiring (run it on the baseline and on this branch): drawn by
## the product code against a local stand-in of the server's save (a scratch store; nothing goes to a server) on the pinned big
## yard (tests/dynamic_farm/fixtures/yard/p-0178001.json, all its land bought):
##   farm_overview / farm_close_a / farm_close_b  the eight processing buildings (mill, workbench, oven, jam pot, dairy, loom,
##                                                tea stall, press) placed by the game's own placement rule, from one camera;
##   farm_preview_dairy                           the dairy's placement preview (the other seven placed);
##   bag_top / bag_mid / bag_bottom               the bag's Items · Goods page holding the 37 goods, the workbench's makes and the three
##                                                new dishes;
##   workshop_mill / workshop_workbench           the mill's and the workbench's panels;
##   cookbook_<recipe>                            the kitchen drawer's Cookbook on Lettuce Salad, Pea Soup and Beet Soup;
##   pier_traps / pier_traps_panel                the pier with a fish trap owned, the player at the traps; the traps' panel.
## Scripted state, desktop frames, not touch or device evidence.
##   xvfb-run -a -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2340 \
##     --script res://tools/dev/dynamic_farm/c852_shots.gd -- <out_dir>
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const FARM := "res://tests/dynamic_farm/fixtures/yard/p-0178001.json"
const TYPES := ["mill", "workbench", "oven", "jam_pot", "dairy", "loom", "tea_house", "press"]
const PIER_PARCEL := "p-3512001"

var out := ""
var dir := "user://c852_shots_%d" % OS.get_process_id()
var scene: Node
var now := 0

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func push_instance(_path: String, _args := {}) -> Node: return null
	func pop_instance() -> void: pass

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c852_shots"
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func _clear_dir() -> void:
	for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))

func _run() -> void:
	create_timer(600).timeout.connect(func():
		push_error("c852_shots timed out")
		quit(1))
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	RouterFixture.install(root, Router.new())
	now = int(Time.get_unix_time_from_system() * 1000.0)
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FARM))
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now, "barn_corn": now}
	seeded.level = 12
	seeded.coins = 20000
	seeded.land_steps = 7
	seeded.bag = {"hoe_starter": 1, "pail": 1, "wood": 200, "stone": 200}
	# 1. Where the eight go: the game's placement rule on the empty yard, near spawn, a cell apart.
	await _open(raw, seeded)
	var spots := _spots(TYPES)
	await _close()
	_clear_dir()
	# 2. All eight placed: the farm from one camera, then the bag and two panels.
	var placed := seeded.duplicate(true)
	placed.buildings = _buildings(spots, TYPES)
	placed.bag.merge(_goods(), true)
	await _open(raw, placed)
	var farming: Node = scene.get_node("ParcelFarming")
	print("PLACED %s" % [ParcelFarm.buildings_of(farming.farm).map(func(b): return "%s@%d,%d" % [b.type, b.x, b.y])])
	for b: Dictionary in ParcelFarm.buildings_of(farming.farm):
		var wired: bool = (load("res://modules/dynamic_farm/farm_building.gd") as Script).get_script_constant_map().has("PROCESSING_DIR")
		if TYPES.has(b.type): print("MODEL %s %s" % [b.type, "own scene" if wired else "stand-in (no wiring)"])
	_frame_on(spots, TYPES, 2.6)
	await _frames(30)
	await _shot("farm_overview")
	_frame_on(spots, TYPES.slice(0, 4), 1.4)
	await _frames(30)
	await _shot("farm_close_a")
	_frame_on(spots, TYPES.slice(4), 1.4)
	await _frames(30)
	await _shot("farm_close_b")
	farming.bag_seen_path = dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	farming.open_bag("", "items", "Goods")
	await _frames(40)
	await _shot("bag_top")
	var scroll: Node = farming._slots
	while scroll != null and not scroll is ScrollContainer: scroll = scroll.get_parent()
	for step in [0.5, 1.0]:
		if scroll == null: break
		(scroll as ScrollContainer).scroll_vertical = int((scroll as ScrollContainer).get_v_scroll_bar().max_value * step)
		await _frames(20)
		await _shot("bag_mid" if step < 1.0 else "bag_bottom")
	farming.close_bag()
	await _frames(20)
	for type in ["mill", "workbench"]:
		for b: Dictionary in ParcelFarm.buildings_of(farming.farm):
			if b.type == type: farming.open_workshop(int(b.id))
		await _frames(40)
		await _shot("workshop_" + type)
		farming.close_workshop()
		await _frames(20)
	await _close()
	_clear_dir()
	# 3. Seven placed, the dairy's blueprint in the bag: its placement preview.
	var seven := seeded.duplicate(true)
	var others: Array = TYPES.filter(func(t): return t != "dairy")
	var others_spots := {}
	for t in others: others_spots[t] = spots[t]
	seven.buildings = _buildings(others_spots, others)
	seven.bag["blueprint_dairy"] = 1
	await _open(raw, seven)
	_frame_on(spots, ["dairy"], 1.2)
	await _frames(20)
	var started: bool = scene.begin_placement("dairy")
	print("PREVIEW dairy started=%s" % started)
	if started:
		var p = scene._placement
		p.move_to(spots["dairy"])
		await _frames(30)
		await _shot("farm_preview_dairy")
		p._bar.cancelled.emit()
		await _frames(10)
	await _close()
	_clear_dir()
	# 4. The Cookbook on the three new dishes.
	await _cookbook()
	# 5. The pier with a trap owned.
	await _pier()
	_clear_dir()
	DirAccess.remove_absolute(dir)
	quit()

## The processed goods, the workbench's makes and the three new dishes, a few of each.
func _goods() -> Dictionary:
	var rules := ParcelFarm.rules()
	var bag := {}
	for id: String in rules.processing.recipes: bag[id] = 3
	for key: String in rules.processing.crafts: bag[ParcelFarm.Processing.craft_item(key, rules.processing.crafts[key])] = 1
	for recipe in ["lettuce_salad", "pea_soup", "beet_soup"]: bag["dish_%s@good" % recipe] = 2
	return bag

## type → {at, rotation 0}: each the valid spot nearest spawn with the ones before it (and a ring of cells round them) taken.
func _spots(types: Array) -> Dictionary:
	var farming: Node = scene.get_node("ParcelFarming")
	var obstacles: Dictionary = farming.obstacle_cells()
	var taken := Building.blocked(obstacles, farming.farm)
	var walk_blocked: Dictionary = scene._walk_blocked(obstacles)
	var path: Dictionary = farming.protected_path()
	var near: Vector2i = scene._data.spawn
	var spots := {}
	for type: String in types:
		var base := Building.base_of(ParcelFarm.rules().buildings[type])
		var at = Building.nearest(scene._data, near, base, taken, path, walk_blocked, 0, type)
		if at == null:
			push_error("no spot for %s" % type)
			continue
		spots[type] = at
		for x in range(at.x - 1, at.x + base.x + 1):
			for y in range(at.y - 1, at.y + base.y + 1):
				taken[Vector2i(x, y)] = true
				if x >= at.x and x < at.x + base.x and y >= at.y and y < at.y + base.y: walk_blocked[Vector2i(x, y)] = true
	print("SPOTS %s" % [spots])
	return spots

func _buildings(spots: Dictionary, types: Array) -> Array:
	var rules := ParcelFarm.rules()
	var list := []
	var id := 10
	for type: String in types:
		if not spots.has(type): continue
		var r: Dictionary = rules.buildings[type]
		list.append({"id": id, "type": type, "model": str(r.get("model", type)), "x": spots[type].x, "y": spots[type].y,
			"width": int(r.width), "depth": int(r.depth), "rotation": 0, "built_at": now - 86400000})
		id += 1
	return list

## The camera on the middle of `types`' footprints, the player standing there (the camera eases onto the player while idle).
func _frame_on(spots: Dictionary, types: Array, zoom: float) -> void:
	var sum := Vector2.ZERO
	var n := 0
	for type: String in types:
		if not spots.has(type): continue
		var base := Building.base_of(ParcelFarm.rules().buildings[type])
		sum += Vector2(spots[type]) + Vector2(base) * 0.5
		n += 1
	if n == 0: return
	var mid := sum / n
	var at: Vector3 = scene._walk.point(Vector2i(int(mid.x), int(mid.y) + 3))
	scene._actor.position = at
	scene._walk.position = at
	scene._focus = at
	scene.zoom_by(zoom / scene.zoom())

func _open(raw: Dictionary, state: Dictionary) -> void:
	var store := LocalStore.new(raw.block_id, dir)
	store._save(state, 2)
	scene = (load("res://scenes/dynamic_farm/dynamic_farm.tscn") as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var flag := {"ready": false}
	scene.preview_ready.connect(func(_s): flag.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not flag.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)

func _close() -> void:
	scene.queue_free()
	await _frames(4)

func _cookbook() -> void:
	var rules := ParcelFarm.rules()
	var bag := {}
	for rec: Dictionary in rules.kitchen.recipes.values():
		for key: String in rec.items:
			for id in rules.kitchen.groups.get(key.substr(1), []) if key.begins_with("@") else [key]: bag[id] = 3
	var size := root.get_visible_rect().size
	for recipe in ["lettuce_salad", "pea_soup", "beet_soup"]:
		var bg := ColorRect.new()
		bg.color = Color("#86a07a")
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		root.add_child(bg)
		var screen := Control.new()
		screen.size = size
		root.add_child(screen)
		var drawer: Control = (load("res://scenes/dynamic_farm/cook_drawer.gd") as GDScript).new(size.y * 0.55, rules, {"bag": bag})
		drawer.animate = false
		drawer.show_recipe(recipe)
		screen.add_child(drawer)
		await _frames(10)
		print("COOKBOOK %s picked=%s" % [recipe, drawer.recipe])
		await _shot("cookbook_" + recipe)
		screen.queue_free()
		bg.queue_free()
		await _frames(4)

func _pier() -> void:
	var router: Node = root.get_node("AppRouter")
	var store := LocalStore.new(PIER_PARCEL, dir)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"fish_trap": 1, "bait_pea": 2},
		"welcomed_at": now - 86400000, "coins": 40, "level": 2}), 3)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PIER_PARCEL})
	if "stack" in router: router.stack.append(pier)
	root.add_child(pier)
	var deadline := Time.get_ticks_msec() + 60000
	while (pier.farm.is_empty() or pier.busy) and Time.get_ticks_msec() < deadline: await process_frame
	var traps = pier.traps_facility
	deadline = Time.get_ticks_msec() + 10000
	while traps.spot == Vector3.ZERO and Time.get_ticks_msec() < deadline: await process_frame
	# The player a step short of the traps, toward the entrance, so the model is not under them.
	var toward: Vector3 = (pier.walkable_point(pier.entrance) - traps.spot)
	toward.y = 0.0
	pier.walk_to(traps.spot + toward.normalized() * 2.4)
	await _frames(240)
	print("PIER spot=%s mount=%s" % [traps.spot, pier.pier.get_node_or_null("FishTrapMount")])
	await _shot("pier_traps")
	pier.open_traps()
	await _frames(40)
	await _shot("pier_traps_panel")
	pier.queue_free()
	await _frames(4)

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
