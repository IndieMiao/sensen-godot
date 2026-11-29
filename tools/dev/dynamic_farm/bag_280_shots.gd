extends SceneTree
## C-280 review pictures (scripted on the local stand-in save; not touch, device or server evidence): the cottage's bag
## with V-963's fourteen items (five rows), before and after picking a dish (its line and Eat key), and after ✕, at the
## window's size (the project's 360-wide UI: 1600x2560 is 400x640, 1080x2400 is 360x800):
##   godot --path <project> --resolution 1600x2560 --script res://tools/dev/dynamic_farm/bag_280_shots.gd -- <empty out dir> <tag>
## Writes C-280_<tag>_{1_bag,2_dish_picked,3_closed}.png and C-280_<tag>_report.json (the measured rects: Bag's tag,
## ✕, the hero, the Eat key, the panel and the screen). Runs on any tree (finds BagSlots by name) for before/after pictures.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const PARCEL := "p-review"
const T0 := 1795392000000
const DISH := "dish_carrot_cake"
var out := ""
var tag := ""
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
	tag = args[1] if args.size() > 1 else "shot"
	var dir := out.path_join("save_" + tag)
	DirAccess.make_dir_recursive_absolute(dir)
	create_timer(180).timeout.connect(func():
		push_error("bag_280_shots timed out")
		quit(1))
	RouterFixture.install(root, Router.new())
	var store := LocalStore.new(PARCEL, dir)
	var started := Time.get_ticks_msec()
	store.now_ms = func() -> int: return clock[0] + Time.get_ticks_msec() - started
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = T0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	# Fourteen items, five rows, as V-963's tablet bag (attachment-2806), with two dishes.
	farm.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 1, "crop_carrot": 5, "crop_corn": 5, "wood": 45, "stone": 35,
		"egg": 2, "wild_herb": 6, "milk": 1, "wool": 1, "crop_wheat": 2, DISH: 1, "dish_herbal_tea": 1}
	farm.energy = {"value": 60, "at": T0, "rested_on": null}
	store._save(farm, 5)
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": farm, "farm_version": 5, "clock_offset": T0 - int(Time.get_unix_time_from_system() * 1000.0)})
	root.add_child(room)
	await _settle()
	report.window = DisplayServer.window_get_size()
	report.view = room.get_viewport().get_visible_rect().size
	room.open_bag()
	await _settle()
	var bag: Control = room._bag
	var grid: Node = bag.find_child("BagSlots", true, false)
	report.slots = grid.get_child_count()
	report["1_bag"] = _measure(room)
	await _shot("1_bag")
	room.pick_bag_item(DISH)
	await _settle()
	report["2_dish_picked"] = _measure(room)
	await _shot("2_dish_picked")
	var close: Button = bag.close_button()
	report.close_centre = close.get_global_rect().get_center()
	# ✕ as a tap: a press and release at its centre, through the viewport (what a finger's tap becomes on a desktop).
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = report.close_centre
		e.global_position = report.close_centre
		root.push_input(e)
		await process_frame
	await _settle()
	report.closed_by_tap = not room.bag_open()
	await _shot("3_closed")
	FileAccess.open(out.path_join("C-280_%s_report.json" % tag), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("BAG_280_SHOTS ", JSON.stringify(report))
	quit()

func _measure(room: Node) -> Dictionary:
	var bag: Control = room._bag
	var screen := Rect2(Vector2.ZERO, room.get_viewport().get_visible_rect().size)
	var r := func(c: Control) -> Array:
		var g := c.get_global_rect()
		return [g.position.x, g.position.y, g.size.x, g.size.y, c.is_visible_in_tree() and screen.grow(0.5).encloses(g)]
	return {"tag": r.call(bag.tag()), "close": r.call(bag.close_button()), "hero": r.call(bag.hero_rect()),
		"panel": r.call(bag.frame), "eat": r.call(room._eat), "line": str(room._bag_line.text), "scroll": _scroll(room)}

## The slots' scroll (C-280's trees): its rect, how far it is scrolled and whether the picked slot is whole in it.
func _scroll(room: Node) -> Dictionary:
	var grid: Control = room._bag.find_child("BagSlots", true, false)
	var scroll := grid.get_parent() as ScrollContainer
	if scroll == null: return {}
	var g := scroll.get_global_rect()
	var picked: Control = room._bag_slots.get(room._bag_picked)
	return {"rect": [g.position.x, g.position.y, g.size.x, g.size.y], "scrolled": scroll.scroll_vertical, "rows_h": grid.size.y,
		"picked_in_view": picked != null and g.grow(0.5).encloses(picked.get_global_rect())}

func _settle() -> void:
	for i in 40: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-280_%s_%s.png" % [tag, name]))
