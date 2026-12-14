extends SceneTree
## SEN-C-779 pictures for the merge boundary check: the new parcels' line goods in the farm bag (Items, All): 167 Tomato
## (three-digit stack, SEN-C-815 §5), Crab and Raisins with their SEN-C-820 icons (design review V-2857: Raisins on the dark
## side, seen in the grid). Desktop frames by script, not device evidence; the window is the phone (1080 wide is 360 × 3).
##   godot --path . --resolution 1080x2340 --script res://tools/dev/dynamic_farm/c779_bag_shots.gd -- <empty dir>
## Writes C-779-bag-<name>.png: all (nothing picked), tomato, crab and raisins picked (the name line under the grid).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const BAG := {"hoe_starter": 1, "pail": 1, "rod_starter": 1, "seed_carrot": 3, "seed_tomato": 4, "crop_tomato": 167, "crab": 40,
	"raisins": 12, "crop_carrot": 5, "crop_melon": 3, "egg": 3, "wood": 15, "stone": 9}

var out := ""

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("give <empty dir>")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(300).timeout.connect(func():
		push_error("c779_bag_shots timed out")
		quit(1))
	UiMotion.reduced = true
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var store := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"blueprint_cottage": 1}
	seeded = ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9}], now).state
	seeded.bag = BAG.duplicate()
	seeded.level = 6
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	store._save(seeded, 3)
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
	farming.bag_seen_path = dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	farming.open_bag("", "items", "All")
	await _frames(40)
	await _shot("all")
	for id in ["crop_tomato", "crab", "raisins"]:
		var slot = (farming._slots.get_children() as Array).filter(func(s): return not s.item.is_empty() and s.item.id == id)
		if slot.is_empty():
			push_error("no %s slot" % id)
			continue
		slot[0].tapped.emit(id)
		await _frames(20)
		print("C779_BAG %s: %s" % [id, farming._picked_name.text])
		await _shot(id.trim_prefix("crop_"))
	scene.queue_free()
	await _frames(2)
	quit(0)

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null: image.save_png(out.path_join("C-779-bag-%s.png" % name))
