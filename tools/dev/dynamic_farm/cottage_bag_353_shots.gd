extends SceneTree
## C-353 review pictures (scripted on the local stand-in save; not touch, device or server evidence): the cottage's room
## with its quick bar (the Bag end alone, LOCK-07) (1), the Bag end opening the bag on Items with the `Items · Blueprints`
## tabs, no blueprints among the slots (2), the Blueprints page: the well that could be placed on the farm greyed
## `Place outdoors`, the barn short of Timber (3), a tap on the well's grey key: nothing placed, the bag stays (4):
##   godot --path <project> --resolution 540x1170 --script res://tools/dev/dynamic_farm/cottage_bag_353_shots.gd -- <empty out dir>
## Writes C-353_cottage_{1_room,2_items,3_blueprints,4_grey_key}.png and C-353_cottage_report.json.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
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
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	create_timer(180).timeout.connect(func():
		push_error("cottage_bag_353_shots timed out")
		quit(1))
	RouterFixture.install(root, Router.new())
	var store := LocalStore.new(PARCEL, dir)
	var started := Time.get_ticks_msec()
	store.now_ms = func() -> int: return clock[0] + Time.get_ticks_msec() - started
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = T0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	farm.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "crop_carrot": 5, "wood": 5, "stone": 12, "egg": 2,
		"dish_carrot_cake": 1, "blueprint_well": 1, "blueprint_barn": 1}
	farm.energy = {"value": 60, "at": T0, "rested_on": null}
	store._save(farm, 5)
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": farm, "farm_version": 5,
		"clock_offset": T0 - int(Time.get_unix_time_from_system() * 1000.0), "cell_m": 0.8})
	root.add_child(room)
	await _settle()
	report.window = DisplayServer.window_get_size()
	report.view = room.get_viewport().get_visible_rect().size
	report.bar = {"bag_only": room._bar.bag_only, "blueprint_disc": room._bar.blueprints}
	await _shot("1_room")
	room._bar.bag_requested.emit()
	await _settle()
	var bag: UiModalPanel = room._bag
	var grid: Node = bag.find_child("BagSlots", true, false)
	var ids := []
	for slot in grid.get_children(): if not slot.item.is_empty(): ids.append(str(slot.item.id))
	report.items = {"tab": room.bag_tab, "slots": ids, "tabs": [bag.tabs().tab(0).text, bag.tabs().tab(1).text],
		"blueprints_dot": bag.tabs().has_dot(1)}
	await _shot("2_items")
	bag.tabs().tab(1).pressed.emit()
	await _settle()
	var page: Control = room.blueprint_page
	var keys := {}
	for type: String in page.keys: keys[type] = page.keys[type].reason
	report.blueprints = {"tab": room.bag_tab, "cards": page.entries.map(func(e): return e.type), "keys": keys,
		"arrange": page.arrange_key != null}
	await _shot("3_blueprints")
	var asked := []
	page.place_requested.connect(func(t: String): asked.append(t))
	var well: Control = page.keys.get("well")
	var at := well.get_global_rect().get_center()
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		root.push_input(e)
		await process_frame
	await create_timer(0.12).timeout   # mid-shake
	await _shot("4_grey_key")
	await _settle()
	report.grey_key = {"placed": asked, "bag_open": room.bag_open(), "tab": room.bag_tab}
	FileAccess.open(out.path_join("C-353_cottage_report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("COTTAGE_353_SHOTS ", JSON.stringify(report))
	quit()

func _settle() -> void:
	for i in 40: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-353_cottage_%s.png" % name))
