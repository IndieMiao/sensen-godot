extends SceneTree
## SEN-C-641 review frames: the farm bag's Items page with its second row `All · Seeds · Materials · Fish` as built
## (ParcelFarming.open_bag / show_bag_page, UiSubTabs), on a local save (the tests' r4 fixture parcel) with C-640's
## mid-game bag. Desktop frames by script (no touch, device or server evidence); the Android frames are the tester's.
##   xvfb-run -a -s "-screen 0 1280x2400x24" godot --path . --rendering-driver opengl3 --resolution 540x1170 \
##     --script res://tools/dev/dynamic_farm/bag_641_shots.gd -- <empty out dir> [narrow]
## 540x1170 is 360 × 780 in UI units; `narrow` with --resolution 720x1280 is 360 × 640 (the slots scroll, the rows stay).
## Writes C-641-*.png and C-641-report[-narrow].json (each frame's page, slot ids, pick, name line and rects).
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const BAG := {"hoe_starter": 1, "pail": 1, "rod_starter": 1, "bait_worm": 8, "seed_carrot": 3, "seed_potato": 4,
	"seed_corn": 6, "crop_carrot": 5, "crop_corn": 7, "egg": 3, "milk": 1, "wool": 2, "wood": 15, "stone": 9,
	"wild_herb": 6, "fish_crucian": 2, "fish_bass": 1, "fish_trout": 1, "dish_carrot_cake": 1, "drink_coffee": 1,
	"blueprint_barn": 1}
const NO_FISH := ["fish_crucian", "fish_bass", "fish_trout"]
const PAGES := ["All", "Seeds", "Materials", "Fish"]

var scene
var out := ""
var narrow := false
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
	narrow = args.size() > 1 and args[1] == "narrow"
	create_timer(300).timeout.connect(func():
		push_error("bag_641_shots timed out")
		quit(1))
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var save_dir := out.path_join("save" + ("_narrow" if narrow else ""))
	DirAccess.make_dir_recursive_absolute(save_dir)
	for f in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(f))
	var store := LocalStore.new(raw.block_id, save_dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"blueprint_cottage": 1}
	seeded = ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9}], now).state
	seeded.bag = BAG.duplicate()
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	store._save(seeded, 3)
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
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
	farming.bag_seen_path = save_dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = save_dir.path_join("blueprints_seen.json")
	# Seen as the save holds it now (the first visit's grants included): no new dots, the Bag end opens Items.
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	report.viewport = [root.get_visible_rect().size.x, root.get_visible_rect().size.y]
	if narrow:
		farming._bar.bag_requested.emit()
		await _frames(40)
		await _record(farming, "7_narrow_all")
		await _page(farming, "Fish")
		await _record(farming, "7b_narrow_fish_same_open")
		await _close(farming)
	else:
		# From the bag key: All, then Seeds, Materials and Fish in the same opening.
		farming._bar.bag_requested.emit()
		await _frames(40)
		await _record(farming, "1_all_from_bag_key")
		for i in [1, 2, 3]:
			await _page(farming, PAGES[i])
			await _record(farming, "%d_%s_same_open" % [i + 1, PAGES[i].to_lower()])
		await _close(farming)
		# From the quick bar's seed slot: Seeds with its seed picked; then All.
		farming._bar.seeds_pressed.emit()
		await _frames(40)
		await _record(farming, "6_seeds_from_seed_slot")
		await _page(farming, "All")
		await _record(farming, "6b_all_after_seed_entry")
		await _close(farming)
		# Before the first catch: Fish is empty.
		var bag := (farming.farm.bag as Dictionary).duplicate()
		for id in NO_FISH: bag.erase(id)
		farming.farm.bag = bag
		farming._bar.bag_requested.emit()
		await _frames(40)
		await _page(farming, "Fish")
		await _record(farming, "5_fish_empty")
		await _close(farming)
		# Blueprints, unchanged.
		farming.open_bag("", "blueprints")
		await _frames(40)
		await _shot("8_blueprints")
		await _close(farming)
	FileAccess.open(out.path_join("C-641-report%s.json" % ("-narrow" if narrow else "")), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("BAG_641_SHOTS ", JSON.stringify(report))
	scene.queue_free()
	await _frames(2)
	quit(0)

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

## A tap on the second row's `page`.
func _page(farming: Node, page: String) -> void:
	(farming._sub_tabs as UiSubTabs).tab(PAGES.find(page)).pressed.emit()
	await _frames(30)

func _record(farming: Node, name: String) -> void:
	var bag: UiModalPanel = farming._bag
	var row: UiSubTabs = farming._sub_tabs
	var slots: Array = farming._slots.get_children()
	report[name] = {"page": farming.bag_page, "ids": slots.filter(func(s): return not s.item.is_empty()).map(func(s): return s.item.id),
		"slot_count": slots.size(), "selected": farming.bag_selected, "name_line": farming._picked_name.text,
		"ringed": slots.filter(func(s): return s.state == UiBagSlot.State.SELECTED).map(func(s): return [slots.find(s), s.item.get("id", "")]),
		"panel": _r(bag.frame.get_global_rect()), "band_tabs": _r(bag.tabs().get_global_rect()), "sub_tabs": _r(row.get_global_rect()),
		"sub_tab_parts": range(row.count()).map(func(i): return _r(row.tab(i).get_global_rect())),
		"slot_size": _r(slots[0].get_global_rect()).slice(2), "scroll_box": _r(bag.scroll_box().get_global_rect())}
	await _shot(name)

func _close(farming: Node) -> void:
	farming.close_bag()
	await _frames(20)

func _r(r: Rect2) -> Array: return [r.position.x, r.position.y, r.size.x, r.size.y]

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null: image.save_png(out.path_join("C-641-%s.png" % name))
