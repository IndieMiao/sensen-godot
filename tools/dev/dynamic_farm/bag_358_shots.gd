extends SceneTree
## C-358 review pictures on a local save (the tests' r4 fixture parcel; scripted, not touch, device or server evidence).
## One bag with two-digit counts (Timber 15, Stone 12, Egg 12 in the last column) and a seen record where Stone grew
## and the egg and the dish are new: the farm's Items page (1), the cottage's Items page on the same save and record
## (2, the same dots), the cottage's Blueprints page (3, the barn's materials named by the farm's table), the farm's
## Items page again after the cottage's bag was opened (4, no dots: one record). The report has each filled slot's
## count rect against its slot and the panel, the dots, and each blueprint material's name on the farm, in the cottage
## and from KitchenCopy.
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/bag_358_shots.gd -- <empty out dir>
## Writes C-358-{1_farm_items,2_cottage_items,3_cottage_blueprints,4_farm_items_again}.png and C-358-report.json.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const COTTAGE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const BAG := {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "crop_carrot": 5, "wood": 15, "stone": 12, "egg": 12,
	"dish_carrot_cake": 1, "blueprint_cottage": 1, "blueprint_barn": 1}
## What the bag held when last opened here: Stone grew (10 → 12), the egg and the dish came since.
const SEEN := {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "crop_carrot": 5, "wood": 15, "stone": 10, "blueprint_cottage": 1,
	"blueprint_barn": 1}
var scene
var store
var raw: Dictionary
var out := ""
var seen_path := ""
var report := {}

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	out = args[0]
	create_timer(240).timeout.connect(func():
		push_error("bag_358_shots timed out")
		quit(1))
	RouterFixture.install(root, Router.new())
	raw = Fixture.farm()
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	seen_path = save_dir.path_join("bag_seen.json")
	store = LocalStore.new(raw.block_id, save_dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"blueprint_cottage": 1}
	seeded = ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9}], now).state
	seeded.bag = BAG.duplicate()
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	store._save(seeded, 3)
	report.bag = BAG
	report.seen_before = SEEN
	var farming := await _open()
	farming.bag_seen_path = seen_path
	farming.blueprints_seen_path = save_dir.path_join("blueprints_seen.json")
	# The farm's Items page.
	_write_seen()
	farming.open_bag("", "items")
	await _frames(40)
	report.farm_items = _slots(farming._bag, farming._slots.get_children())
	await _shot("1_farm_items")
	farming.close_bag()
	await _frames(20)
	# The cottage on the same save, the same seen record (as the farm's door pushes it, with the farm's names).
	_write_seen()
	var read: Dictionary = store.read()
	var room: Node3D = (load(COTTAGE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": raw.block_id, "farm": read.farm, "farm_version": int(read.farm_version),
		"clock_offset": 0, "cell_m": 0.8, "item_names": farming.item_names()})
	room.bag_seen_path = seen_path
	scene.suspend()   # as the router pushes the cottage over the farm
	root.add_child(room)
	await _frames(40)
	room.open_bag()
	await _frames(40)
	report.cottage_items = _slots(room._bag, room._bag.scroll_part().get_node("BagSlots").get_children())
	await _shot("2_cottage_items")
	room.show_bag_tab(room.TAB_BLUEPRINTS)
	await _frames(30)
	var names := {}
	for type: String in ParcelFarm.rules().buildings:
		for item: String in ParcelFarm.rules().buildings[type].get("materials", {}):
			names[item] = {"farm": farming.item_name(item), "cottage": room.item_name(item), "kitchen_copy": KitchenCopy.item_name(item)}
	report.material_names = names
	var keys := {}
	for type: String in room.blueprint_page.keys: keys[type] = room.blueprint_page.keys[type].reason
	var farm_keys := {}
	for e: Dictionary in scene.book_entries(): farm_keys[e.type] = {"reason": e.reason, "materials": e.materials.map(func(m): return m.name)}
	report.blueprints = {"cottage_keys": keys, "cottage_materials": room.blueprint_page.entries.map(func(e): return {e.type: e.materials.map(func(m): return m.name)}),
		"farm": farm_keys}
	await _shot("3_cottage_blueprints")
	room.close_bag()
	await _frames(10)
	root.remove_child(room)
	room.queue_free()
	scene.resume()
	await _frames(40)
	# Back on the farm: the cottage's opening recorded the bag, so no dots now.
	farming.open_bag("", "items")
	await _frames(40)
	report.farm_items_again = _slots(farming._bag, farming._slots.get_children())
	await _shot("4_farm_items_again")
	farming.close_bag()
	FileAccess.open(out.path_join("C-358-report.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("BAG_358_SHOTS ", JSON.stringify(report))
	scene.queue_free()
	await _frames(2)
	quit(0)

func _write_seen() -> void:
	var f := FileAccess.open(seen_path, FileAccess.WRITE)
	f.store_string(JSON.stringify({str(raw.block_id): SEEN}))
	f.close()

## Each filled slot: its count's text and rect, whether that rect lies inside the slot's and how far its right edge is
## from the panel's, and its dot.
func _slots(panel: UiModalPanel, slots: Array) -> Array:
	var frame := panel.frame.get_global_rect()
	var rows := []
	for slot in slots:
		if slot.item.is_empty(): continue
		var qty: Label = null
		for c in slot.get_children(): if c is Label: qty = c
		var r := qty.get_global_rect()
		var s: Rect2 = slot.get_global_rect()
		var text_w := qty.get_theme_font(&"font").get_string_size(qty.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			qty.get_theme_font_size(&"font_size")).x
		rows.append({"id": slot.item.id, "qty": qty.text, "count_rect": [r.position.x, r.position.y, r.size.x, r.size.y],
			"text_w": text_w, "slot_rect": [s.position.x, s.position.y, s.size.x, s.size.y],
			"inside_slot": s.grow(0.01).encloses(r), "past_slot_right": r.end.x - s.end.x,
			"to_panel_right": frame.end.x - r.end.x, "dot": slot.is_new})
	return rows

func _open() -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	return farming

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null: image.save_png(out.path_join("C-358-%s.png" % name))
