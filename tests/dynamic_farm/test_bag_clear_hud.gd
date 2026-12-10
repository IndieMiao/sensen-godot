extends SceneTree
## SEN-C-665 (C-629#127, V-2391): on a 640 high screen (a 1600×2560 tablet: 400×640; a 1080×1920 phone: 360×640) the
## bag's panel grew 56 when a dish's Eat key showed and, centred 4 % above the middle, rose over the top bar's first row
## (back, avatar, Energy): its top at 41, the row ending at 60. Now the panel stays CLEAR_GAP under that row (C-280's
## keep-on-screen bound, UiModalPanel.clear_top), its Energy whole; on a 1080×2400 phone (360×800) it stays at C-L4's
## centre with or without the key, as before. The cottage's bag does the same under its top bar.
##   godot --headless --path . --script res://tests/dynamic_farm/test_bag_clear_hud.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const COTTAGE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_bag_clear_hud_%d" % OS.get_process_id()
const DISH := "dish_carrot_cake@good"
const BAG := {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "crop_carrot": 5, "wood": 4, DISH: 1}
const SCREENS := [Vector2i(1600, 2560), Vector2i(1080, 1920), Vector2i(1080, 2400)]

var checks := 0
var failures := 0

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _run() -> void:
	create_timer(150).timeout.connect(func():
		push_error("test_bag_clear_hud timed out")
		quit(1))
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	load("res://modules/dynamic_farm/parcel_items.gd").forget_bag_order()
	_panel_bound()
	var was := root.size
	var router := Router.new()
	RouterFixture.install(root, router)
	await _farm()
	await _cottage(router)
	root.size = was
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)
	print("BAG_CLEAR_HUD checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The panel alone: clear_top 0 keeps C-280's bound (safe top + 8 + the hero's 32); a row's bottom raises it to 12 under it.
func _panel_bound() -> void:
	var panel := UiModalPanel.new("Bag", null)
	_check(is_equal_approx(panel.over_top(), UiModalPanel.SCREEN_GAP), "no row: the bound is C-280's (%.0f)" % panel.over_top())
	panel.clear_top = 60.0
	_check(is_equal_approx(panel.over_top(), 60.0 + UiModalPanel.CLEAR_GAP), "a row ending at 60: the panel's top 12 under it (%.0f)" % panel.over_top())
	panel.clear_top = 0.0
	_check(is_equal_approx(panel.over_top(), UiModalPanel.SCREEN_GAP), "no row again: C-280's bound (%.0f)" % panel.over_top())
	panel.free()

## The bag's panel and the parts of the Energy that must stay whole on `screen`, nothing picked and the dish picked.
func _measure(view: Vector2, bag: UiModalPanel, energy: Control, row_bottom: float, pick: Callable, eat: Callable, where: String) -> void:
	var tall := view.y < 700.0
	for picked in [false, true]:
		pick.call(DISH if picked else "")
		await _frames(4)
		var key: Control = eat.call()
		_check(key.visible == picked, "%s %s: the Eat key %s" % [where, view, "shows" if picked else "hidden"])
		var frame := bag.frame.get_global_rect()
		var chip := energy.get_global_rect()
		var label := (energy as UiEnergyChip).value_label.get_global_rect() if energy is UiEnergyChip else chip
		var hero := bag.hero_rect().get_global_rect()
		print("%s %s picked=%s frame=%s hero=%s energy=%s value=%s row_bottom=%.0f" % [where, view, picked, frame, hero, chip, label, row_bottom])
		_check(frame.position.y >= row_bottom + UiModalPanel.CLEAR_GAP - 0.5,
			"%s %s%s: the panel's top %.0f under the top row (%.0f)" % [where, view, " with the Eat key" if picked else "", frame.position.y, row_bottom])
		_check(not frame.intersects(chip) and not hero.intersects(label),
			"%s %s%s: the Energy whole (chip %s, value %s; panel %s, hero %s)" % [where, view, " with the Eat key" if picked else "", chip, label, frame, hero])
		_check(Rect2(Vector2.ZERO, view).grow(0.5).encloses(frame) and Rect2(Vector2.ZERO, view).grow(0.5).encloses(key.get_global_rect()) if picked else true,
			"%s %s: the panel and its Eat key on the screen" % [where, view])
		if not tall:
			var centre := frame.get_center().y
			_check(absf(centre - view.y * 0.46) < 1.0, "%s %s%s: C-L4's centre as before (%.0f)" % [where, view, " with the Eat key" if picked else "", centre])
	pick.call("")
	await _frames(2)

func _farm() -> void:
	var raw := Fixture.farm()
	var store := LocalStore.new(raw.block_id, DIR)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = BAG.duplicate()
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
	_check(farming.loaded(), "the farm loads")
	farming.bag_seen_path = DIR.path_join("bag_seen.json")
	farming.blueprints_seen_path = DIR.path_join("blueprints_seen.json")
	_check(farming.hud_bottom > 0.0 and is_equal_approx(farming.hud_bottom, scene._header.offset_bottom),
		"the scene gives the bag its first top row's bottom (%.0f)" % farming.hud_bottom)
	for screen: Vector2i in SCREENS:
		root.size = screen
		await _frames(4)
		var view: Vector2 = farming._ui.size
		farming.open_bag("", farming.TAB_ITEMS)
		var bag: UiModalPanel = farming._bag
		await _still(bag)
		_check(is_equal_approx(bag.clear_top, farming.hud_bottom), "farm %s: the bag keeps the top row clear" % view)
		await _measure(view, bag, farming.energy_chip, scene._header.get_global_rect().end.y,
			func(id: String): farming.select_bag_item(id), func() -> Control: return farming._eat, "farm")
		farming.close_bag()
		await _frames(6)
	scene.queue_free()
	await _frames(4)

func _cottage(router: Router) -> void:
	var store := LocalStore.new("p-bag-clear-hud", DIR)
	var t0 := int(Time.get_unix_time_from_system() * 1000.0)
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = t0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], t0).state
	farm.bag = BAG.duplicate()
	farm.energy = {"value": 60, "at": t0, "rested_on": null}
	store._save(farm, 5)
	var room: Node3D = (load(COTTAGE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": "p-bag-clear-hud", "farm": farm, "farm_version": 5, "clock_offset": 0})
	room.bag_seen_path = DIR.path_join("cottage_seen.json")
	router.stack.append(room)
	root.add_child(room)
	await _frames(6)
	for screen: Vector2i in SCREENS:
		root.size = screen
		await _frames(4)
		var view: Vector2 = room._view()
		room.open_bag()
		var bag: UiModalPanel = room._bag
		await _still(bag)
		await _measure(view, bag, room._energy, room._top.get_global_rect().end.y,
			func(id: String): room.pick_bag_item(id), func() -> Control: return room._eat, "cottage")
		room.close_bag()
		await _frames(6)
	router.pop_instance()
	await _frames(4)

## Until the panel's opening motion (M-04) is over.
func _still(bag: UiModalPanel) -> void:
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline and not (bag.frame.scale.is_equal_approx(Vector2.ONE) and bag.frame.modulate.a >= 1.0):
		await process_frame
	await _frames(2)
