extends SceneTree
## C-224 on the farm (dynamic_farm.tscn, the local save): the cottage's door (SEN-C-220 ③, LOCK-07 v2) shows its button
## near the cottage and opens into `Cottage` in reach; a tap on it walks the player to the door and pushes the interior
## (parcel_cottage.tscn) with the parcel's save; what is cooked and eaten inside is in the farm's save when the farm
## comes back (the farm reads it again). The bag's dishes name their quality and eat from the bag; the Energy panel shows
## the day's meals against their cap.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_cottage_door.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
var checks := 0
var failures := 0
var raw: Dictionary

## The router as the host uses it: pushed rooms go on top of the farm, which is suspended under them.
class Router extends Node:
	var stack: Array = []
	var pushed: Array = []
	var farm: Node
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else farm
	func push_instance(path: String, args := {}) -> Node:
		var inst: Node = (load(path) as PackedScene).instantiate()
		inst.call("setup", args)
		pushed.append({"path": path, "args": args})
		farm.suspend()
		stack.append(inst)
		get_tree().root.add_child(inst)
		return inst
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()
		farm.resume()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _wait_for(cond: Callable, secs := 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

func _run() -> void:
	raw = Fixture.farm()
	var data := preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)
	var dir := "user://test_cottage_door_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var at := _free_block(data)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	var cottage := {"model": "cottage", "x": at.x, "y": at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.bag = {"hoe_starter": 1, "crop_carrot": 2, "dish_herbal_tea@good": 1}
	seeded.energy = {"value": 100, "at": now, "rested_on": null}
	seeded.grants = {"watering": now}
	seeded.level = 3   # SEN-C-754 (R6): Cooking opens at farm Lv3
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 3, "farm": seeded}))
	file.close()
	var store := LocalStore.new(raw.block_id, dir)
	var router := Router.new()
	RouterFixture.install(root, router)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	router.farm = scene
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 30.0), "own parcel opens")
	var farming: Node = scene.get_node("ParcelFarming")
	_check(await _wait_for(func(): return farming.loaded()), "the save is applied")
	var door: Control = scene._door
	_check(door != null and door.get_parent() == scene._canvas, "the cottage's door has its prompt on the farm")
	# The bag: a dish names its quality and eats from the bag (Eat · +N Energy).
	farming.open_bag("dish_herbal_tea@good")
	await process_frame
	_check(farming._picked_name.text == "Herbal Tea · Good ×1", "the bag names the dish and its quality (%s)" % farming._picked_name.text)
	_check(farming._eat.visible and farming._eat.label == "Eat · +25 Energy" and farming._eat.reason == "", "its Eat key: Eat · +25 Energy (%s)" % farming._eat.label)
	farming.eat_selected()
	_check(await _wait_for(func(): return farming.energy_value() == 125), "eating gives 25 Energy (%d)" % farming.energy_value())
	farming.close_bag()
	var view: Dictionary = farming.energy_view()
	_check(view.get("meals", {}) == {"used": 25, "cap": 100}, "the Energy panel's meals: 25 of 100 today (%s)" % [view.get("meals")])
	# Walk up to the cottage: its button, then its strip in reach; a tap goes in.
	var home_node: Node3D = scene.building_node(1)
	_check(home_node != null, "the cottage's node")
	var front: Vector3 = home_node.global_transform * Vector3(-0.35, 0.0, 2.0)
	scene._walk.position = front
	scene._actor.position = front
	for i in 4: await process_frame
	_check(door.bar.visible and door.bar.text == "Cottage", "in reach of the door its strip reads Cottage (SEN-C-220 ③)")
	_check(door.tap(door.bar.hit_rect().get_center()), "a tap on the strip is taken")
	_check(await _wait_for(func(): return router.stack.size() == 1), "the player walks to the door and goes in")
	var room: Node = router.stack.back() if not router.stack.is_empty() else null
	_check(room != null and router.pushed[0].path.ends_with("parcel_cottage.tscn") and int(router.pushed[0].args.farm_version) == farming.farm_version,
		"the interior opens on the parcel's save")
	_check(scene._suspended, "the farm waits under it")
	# Cook in the cottage through the save, then come out.
	await _wait_for(func(): return room.is_inside_tree() and room.kitchen != null, 10.0)
	var sent: Dictionary = await room.send({"type": "cook", "stove": 1, "recipe": "carrot_cake"})
	_check(sent.get("ok", false), "a cake goes on the stove inside")
	room.leave()
	_check(await _wait_for(func(): return router.stack.is_empty() and not scene._suspended), "the door brings the farm back")
	_check(await _wait_for(func(): return farming.farm.get("kitchen", {}).get("pots", []).size() == 1 and not farming.farm.bag.has("crop_carrot")),
		"the farm reads the save again: the cake on the stove, the carrots gone")
	var version: int = farming.farm_version
	var till: Dictionary = await farming.send({"type": "clear_obstacle", "cell": "0,0"})
	_check(str(till.get("code", "")) != "VERSION_CONFLICT" and farming.farm_version >= version, "the farm's next command is not refused as stale")
	print("COTTAGE_DOOR_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## A 3×3 core block away from the path and the arrival, for the cottage.
func _free_block(data: Dictionary) -> Vector2i:
	var path := Space.protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 5:
			for dx in 3:
				var c := at + Vector2i(dx, dy - 2)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)
