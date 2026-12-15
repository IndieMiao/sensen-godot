extends SceneTree
## SEN-C-818 review frames of the shipped locks (design SEN-C-799 v4, the frames L2–L9, N1–N2, S1–S5): the real farm bag
## (ParcelFarming), the real lock card (lock_card.gd), the real counter (ParcelTown.open_counter), on local saves. Every frame
## is the code's own: the slot held through its arbiter, the card's keys pressed, the save answered by the local store (a
## held answer for the three dots, a refused one for `Couldn't save`).
##   xvfb-run -a -s "-screen 0 1280x2400x24" godot --path . --rendering-driver opengl3 --resolution 540x1170 \
##     --script res://tools/dev/dynamic_farm/c818_lock_shots.gd -- <empty out dir> [narrow|town]
## 540x1170 is 360 × 780 in UI units; `narrow` with --resolution 720x1280 is 360 × 640; `town` draws the counter frames.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const BAG := {"hoe_starter": 1, "pail": 1, "rod_starter": 1, "bait_worm": 8, "seed_carrot": 3, "seed_potato": 4,
	"seed_corn": 6, "egg": 12, "crop_carrot": 9, "crop_corn": 7, "milk": 3, "wool": 4, "wood": 15, "stone": 9,
	"wild_herb": 6, "fish_crucian": 2, "fish_bass": 1, "dish_carrot_cake": 1}

var out := ""
var mode := ""
var report := {}
var farming: Node
var store: GateStore

## The local store, its answers held back while `gate` is up (the three dots) or refused while `refuse` is (a lost save).
class GateStore extends RefCounted:
	var store: RefCounted
	var gate := false
	var refuse := false
	func _init(s: RefCounted) -> void: store = s
	func enter() -> Dictionary: return store.enter()
	func read() -> Dictionary: return store.read()
	func send(version: int, commands: Array) -> Dictionary:
		while gate: await Engine.get_main_loop().process_frame
		if refuse: return {"ok": false, "code": "NETWORK"}
		return store.send(version, commands)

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
	mode = args[1] if args.size() > 1 else ""
	create_timer(400).timeout.connect(func():
		push_error("c818 shots timed out")
		quit(1))
	if mode == "town": await _town()
	else: await _farm()
	FileAccess.open(out.path_join("C-818-report-%s.json" % (mode if mode != "" else "wide")), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("C818_SHOTS ", JSON.stringify(report))
	quit(0)

# ---- the farm bag ----

func _farm() -> void:
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var dir := out.path_join("save_" + (mode if mode != "" else "wide"))
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var local := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"blueprint_cottage": 1}
	seeded = ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9}], now).state
	seeded.bag = BAG.duplicate()
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	if mode == "narrow": seeded.locks = {"egg": 5, "crop_carrot": 9, "wood": 10}
	local._save(seeded, 3)
	store = GateStore.new(local)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	farming = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	farming.bag_seen_path = dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	report.viewport = [root.get_visible_rect().size.x, root.get_visible_rect().size.y]
	await _open()
	if mode == "narrow":
		await _hold("egg")
		await _shot("N1_card_640")
		farming.close_lock()
		await _frames(30)
		await _shot("N2_bag_640")
		return
	# L2: held 450 ms on the Egg: the card, first time, from 12; stepped down to 5.
	await _hold("egg")
	var card: Control = farming.lock_card
	card.stepper.value = 5
	await _frames(4)
	report.card = _r(card.card.get_global_rect())
	await _shot("L2_card_new")
	# L3: Lock pressed, the answer held: three dots on it, Cancel and the stepper still.
	store.gate = true
	card.keys[1].activated.emit()
	await _frames(8)
	await _shot("L3_saving")
	store.gate = false
	await create_timer(0.6).timeout
	# L4: saved: the pill, the name line selected, the toast.
	farming.select_bag_item("egg")
	await _frames(6)
	report.pill_egg = _r(farming._bag_slots.egg.get_node("LockPill").get_global_rect())
	report.name_line = farming._picked_name.text
	await _shot("L4_locked")
	farming.select_bag_item("")
	await create_timer(3.5).timeout
	# L5: held again: Unlock · Save from 5, stepped to 3.
	await _hold("egg")
	card = farming.lock_card
	card.stepper.value = 3
	await _frames(4)
	await _shot("L5_card_edit")
	# L6: Save refused: back to 5, `Couldn't save`.
	store.refuse = true
	card.keys[1].activated.emit()
	await _frames(10)
	await _shot("L6_save_failed")
	store.refuse = false
	# L7: Unlock: the pill goes, `Egg unlocked`.
	card.keys[0].activated.emit()
	await create_timer(0.6).timeout
	await _shot("L7_unlocked")
	await create_timer(3.5).timeout
	# L8: several locks, one past what is held (Egg 24 of 12), saved through the card.
	for lock: Array in [["egg", 24], ["crop_carrot", 9], ["wood", 10]]:
		await _hold(lock[0])
		farming.lock_card.stepper.value = int(lock[1])
		farming.lock_card.keys[1].activated.emit()
		await create_timer(0.6).timeout
	await create_timer(3.5).timeout
	report.locks = farming.farm.get("locks", {})
	await _shot("L8_many_locks")
	farming.show_bag_page("Materials")
	await _frames(20)
	await _shot("L9_materials_page")

func _open() -> void:
	farming._bar.bag_requested.emit()
	await _frames(10)
	farming.show_bag_tab(farming.TAB_ITEMS)
	await _frames(30)
	if farming._tabs != null: (farming._tabs as UiPanelTabs).set_dot(1, false)
	await _frames(6)
	report["panel"] = _r(farming._bag.frame.get_global_rect())

## Holds the slot of `id` down for its long press (its arbiter on a fake clock), then lets go: the lock card opens.
func _hold(id: String) -> void:
	var slot: UiBagSlot = farming._bag_slots[id]
	var t := {"now": 100000}
	slot.clock = func() -> int: return int(t.now)
	var mid := slot.size * 0.5
	slot._gui_input(_mouse(true, mid))
	t.now += 450
	slot._process(0.0)
	slot._gui_input(_mouse(false, mid))
	await _frames(24)

func _mouse(pressed: bool, at: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	return e

# ---- Jasmine's counter ----

func _town() -> void:
	const PARCEL := "p-review"
	var dir := out.path_join("save_town")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var Town: GDScript = load("res://scenes/dynamic_farm/parcel_town.gd")
	var backdrop := ColorRect.new()
	backdrop.color = Color("C6CDC7")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var local := LocalStore.new(PARCEL, dir)
	var t0 := int(Time.get_unix_time_from_system() * 1000.0)
	local._save(ParcelFarm.normalize({"v": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"egg": 12, "crop_carrot": 9, "crop_corn": 7, "milk": 3, "wool": 4, "wood": 15, "stone": 9, "wild_herb": 6,
		"fish_crucian": 2, "fish_bass": 1}, "welcomed_at": t0 - 86400000, "coins": 640, "sales": 3,
		"gathered": {}, "blueprints_claimed": {}, "energy": {"value": 200, "at": t0, "rested_on": null},
		"drops": [], "drop_seq": 0, "level": 3, "requests_done": 0, "locks": {"egg": 5, "crop_carrot": 9}}), 1)
	store = GateStore.new(local)
	var town: Control = Town.open(root, Town.MARKET, store, PARCEL, dir.path_join("met.json"))
	town.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	await _frames(40)
	town.open_counter()
	await _frames(40)
	var counter: Control = town.counter
	# Under --script the NPC table's portrait lookup does not run (no autoloads): the name tag and keeper line as the game sets them.
	counter.title = "Jasmine's Market"
	counter.keeper_bar.title = "Jasmine's Market"
	counter.keeper_bar.keeper = "Market · Jasmine"
	await _frames(10)
	report.viewport = [root.get_visible_rect().size.x, root.get_visible_rect().size.y]
	# S1: 12 eggs, 5 locked: the pill, `5 locked`, Sell All the 7.
	counter.grid.select("egg")
	await create_timer(1.5).timeout   # the panel's M-06 stagger done
	report.s1_keys = counter.spec("egg").buttons.map(func(b): return b.label)
	await _shot("S1_counter_partly_locked")
	# S2: Sell All pressed: 7 sold, 5 left, all locked: Unlock · the grey `All locked`.
	await town.sell("egg", int(counter.spec("egg").buttons[1].payload.count))
	await create_timer(1.5).timeout
	report.s2_keys = counter.spec("egg").buttons.map(func(b): return b.label)
	await _shot("S2_counter_all_locked")
	# S3: the carrot, every one locked.
	counter.grid.select("crop_carrot")
	await _frames(20)
	await _shot("S3_counter_carrot_locked")
	# S4: the Egg's cell held: the lock card over the counter.
	counter.grid.select("egg")
	await _frames(6)
	counter.grid.cell_gesture.emit({"id": "egg"}, {"kind": &"lift", "pos": Vector2.ZERO})
	await _frames(24)
	await _shot("S4_counter_long_press")
	town.step_back()
	await _frames(24)
	# S5: the card's Unlock: at once, Sell · Sell All again, `Egg unlocked`.
	await town.unlock("egg")
	await _frames(20)
	report.s5_keys = counter.spec("egg").buttons.map(func(b): return b.label)
	await _shot("S5_counter_unlocked")

# ---- helpers ----

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _r(r: Rect2) -> Array: return [r.position.x, r.position.y, r.size.x, r.size.y]

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null: image.save_png(out.path_join("C-818-%s.png" % name))
	print("SHOT ", name)
