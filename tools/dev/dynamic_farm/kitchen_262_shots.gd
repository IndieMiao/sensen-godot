extends SceneTree
## C-262 review pictures (scripted on the local stand-in save; not touch, device or server evidence), at a 1080x2400
## window (the project's 360-wide UI at 3x):
##  1. the cottage kitchen's Experiment tab with six ingredients: the 3 columns centred in the drawer;
##  2. Cookbook after a Herbal Tea was cooked and collected: still on Herbal Tea;
##  3. the cottage bag before and after eating the first dish: the others stay in their slots.
##   xvfb-run -s "-screen 0 1080x2400x24" godot --path <project> --resolution 1080x2400 \
##     --script res://tools/dev/dynamic_farm/kitchen_262_shots.gd -- <empty out dir>
## SENSEN_OFFLINE=1 keeps Net from signing in. Writes C-262_*.png and C-262_report.json (the measured margins and orders).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const PARCEL := "p-review"
const T0 := 1795392000000
var out := ""
var report := {}
var clock := [T0]

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	create_timer(180).timeout.connect(func():
		push_error("kitchen_262_shots timed out")
		quit(1))
	RouterFixture.install(root, Router.new())
	var store := LocalStore.new(PARCEL, dir)
	var started := Time.get_ticks_msec()
	store.now_ms = func() -> int: return clock[0] + Time.get_ticks_msec() - started
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = T0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	farm.bag = {"hoe_starter": 1, "pail": 1, "crop_carrot": 6, "wild_herb": 6, "crop_cabbage": 2, "crop_potato": 2}
	farm.energy = {"value": 120, "at": T0, "rested_on": null}
	store._save(farm, 5)
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": farm, "farm_version": 5, "clock_offset": T0 - int(Time.get_unix_time_from_system() * 1000.0)})
	root.add_child(room)
	await _settle()
	report.view = room.get_viewport().get_visible_rect().size
	var k: Node = room.kitchen
	k.open()
	await _until(func(): return k.phase == k.Phase.COMPOSE and is_instance_valid(k.drawer))
	await _settle()
	k.drawer.set_tab(1)
	await _settle()
	var grid: Control = k.drawer.find_child("Ingredients", true, false)
	var g := grid.get_global_rect()
	var d: Rect2 = k.drawer.get_global_rect()
	report.experiment = {"columns": grid.columns, "slots": grid.get_child_count(), "drawer": [d.position.x, d.end.x],
		"grid": [g.position.x, g.end.x], "left": g.position.x - d.position.x, "right": d.end.x - g.end.x,
		"slot": (grid.get_child(0) as Control).size}
	await _shot("experiment_1080")
	# Herbal Tea cooked, its round played by the QA autoplay, collected: Cookbook comes back on it.
	k.drawer.set_tab(0)
	k.drawer.select("herbal_tea")
	k.autoplay = 0.0
	k.drawer.cook_button.activated.emit()
	await _until(func(): return k.phase == k.Phase.WAIT, 40.0)
	await _until(func(): return not room.busy)
	var pot: Dictionary = Kitchen.pot_on(room.farm, 1)
	clock[0] += int(pot.ready_at) + 10 - int(store.now_ms.call())
	room.clock_offset = int(store.now_ms.call()) - int(Time.get_unix_time_from_system() * 1000.0)
	k.collect()
	await _until(func(): return k.phase == k.Phase.REVEAL)
	k.reveal.dismiss()
	await _until(func(): return k.phase == k.Phase.COMPOSE and is_instance_valid(k.drawer))
	await _settle()
	report.cookbook_after_collect = k.drawer.recipe
	await _shot("cookbook_after_collect_1080")
	# A second dish as a collect's reply has it (after the save's sorted keys; written to the stand-in save too, the second
	# round is not played here: software rendering makes it slow), then the bag: eat the first dish.
	var more: Dictionary = room.farm.duplicate(true)
	more.bag["dish_carrot_cake"] = 1
	store._save(more, room.farm_version)
	room.adopt({"farm": more, "farm_version": room.farm_version})
	k.close()
	await _settle()
	room.open_bag()
	await _settle()
	var before := _slot_ids(room._bag.scroll_part().get_node("BagSlots"))
	var dishes := before.filter(func(id: String) -> bool: return id.begins_with("dish_"))
	report.bag_before = before
	await _shot("bag_before_eat_1080")
	room.pick_bag_item(dishes[0])
	room._on_eat()
	await _until(func(): return not room.busy)
	room.pick_bag_item("")
	await _settle()
	report.bag_after = _slot_ids(room._bag.scroll_part().get_node("BagSlots"))
	report.reply_bag_keys = room.farm.bag.keys()
	await _shot("bag_after_eat_1080")
	FileAccess.open(out.path_join("C-262_report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("KITCHEN_262_SHOTS ", JSON.stringify(report))
	quit()

func _slot_ids(grid: Node) -> Array:
	var ids: Array = []
	for slot in grid.get_children():
		if not slot.is_queued_for_deletion() and not slot.item.is_empty(): ids.append(str(slot.item.id))
	return ids

func _until(cond: Callable, secs := 20.0) -> void:
	var end := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < end: await process_frame

func _settle() -> void:
	for i in 40: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-262_%s.png" % name))
