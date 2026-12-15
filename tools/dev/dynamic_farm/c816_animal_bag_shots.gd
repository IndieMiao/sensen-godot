extends SceneTree
## SEN-C-816 review frames: the bag's Items · Animals page as built (bag_animals_page.gd in ParcelFarming's bag), on a
## local save (the tests' r4 fixture parcel), framed as SEN-C-784 v5's (D-2207) so the design director can lay them side
## by side. Desktop frames by script (no touch, device or server evidence).
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/c816_animal_bag_shots.gd -- <empty dir>
##   godot --path . --resolution 720x1280 --script res://tools/dev/dynamic_farm/c816_animal_bag_shots.gd -- <empty dir> narrow
##   godot --path . --resolution 360x800 --script res://tools/dev/dynamic_farm/c816_animal_bag_shots.gd -- <empty dir> town
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/c816_animal_bag_shots.gd -- <empty dir> gift
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/c816_animal_bag_shots.gd -- <empty dir> row
## 540x1170 is 360 × 780 in UI units, 720x1280 with `narrow` 360 × 640; `town` is Scott's Animals sheet at 360 × 800 (T1, T2);
## `gift` is farm Lv2's hen (G1): Scott's level-up card, then `Gift: Chicken added to Bag` once it has gone, then the farm
## with the hen new in the bag (the Bag end's disc). `row` is the second row's six parts scrolling (SEN-Q-1350, R1–R4).
## Writes C-816-*.png and C-816-report.json. The commands go to a local store (the rules in parcel_farm.gd) that can hold
## an answer (the waiting frames B4, E3) or fail it (B6).
## The drags are driven through the page's own down / move / up (the finger's path), the finger itself not drawn.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
## Seconds a frame waits before it is taken (the page's tweens done).
const SETTLE := 0.8
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const BAG := {"hoe_starter": 1, "pail": 1, "rod_starter": 1, "bait_worm": 8, "seed_carrot": 3, "seed_potato": 4,
	"seed_corn": 6, "crop_carrot": 25, "crop_corn": 27, "egg": 3, "milk": 1, "wool": 2, "wood": 95, "stone": 89,
	"wild_herb": 26, "fish_crucian": 2, "fish_bass": 1, "fish_trout": 1, "dish_carrot_cake": 1, "drink_coffee": 1}

var scene
var farming: Node
var store
var out := ""
var narrow := false
var row_only := false
var report := {}

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

## The local store's answers, held while `hold` is up, failed while `refuse` is.
class HoldStore extends RefCounted:
	var store: RefCounted
	var hold := false
	var refuse := false
	func _init(s: RefCounted) -> void: store = s
	func enter() -> Dictionary: return store.enter()
	func read() -> Dictionary: return store.read()
	func send(version: int, commands: Array) -> Dictionary:
		while hold: await Engine.get_main_loop().process_frame
		if refuse: return {"ok": false, "code": "NETWORK"}
		return store.send(version, commands)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	out = args[0]
	narrow = args.size() > 1 and args[1] == "narrow"
	if args.size() > 1 and args[1] == "town":
		await _town()
		quit(0)
		return
	var gift := args.size() > 1 and args[1] == "gift"
	if gift: await _gift_town()
	row_only = args.size() > 1 and args[1] == "row"
	create_timer(300).timeout.connect(func():
		push_error("c816 shots timed out")
		quit(1))
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var save_dir := out.path_join("save" + ("_narrow" if narrow else ""))
	DirAccess.make_dir_recursive_absolute(save_dir)
	for f in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(f))
	var local := LocalStore.new(raw.block_id, save_dir)
	local._save(_gift_save() if gift else _save(), 3)
	store = HoldStore.new(local)
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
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
	farming.bag_seen_path = save_dir.path_join("bag_seen.json")
	farming.blueprints_seen_path = save_dir.path_join("blueprints_seen.json")
	# The items seen, the animals not (they came in): the Bag end's disc, the slots' dots, the bag opens on Animals.
	_write(farming.bag_seen_path, {str(raw.block_id): farming.farm.get("bag", {})})
	_write(farming.blueprints_seen_path, {str(raw.block_id): farming.kept_blueprints()})
	farming._refresh_bag_disc()
	for look in ["hen_white", "hen_brown", "cow", "sheep"]: farming.animal_picture(look)
	for type in ["coop", "barn", "sheep_pen"]: farming.house_picture(type)
	await _frames(20)
	report.viewport = [root.get_visible_rect().size.x, root.get_visible_rect().size.y]
	if narrow:
		await _open()
		await _shot("N1_animals_640")
	elif row_only:
		await _row_frames()
	elif gift:
		await _shot("G1c_farm_bag_end")
		await _open()
		await _shot("G1d_bag_animals")
	else:
		await _frames_v5()
	FileAccess.open(out.path_join("C-816-report%s.json" % ("-narrow" if narrow else "-row" if row_only else "-gift" if gift else "")), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("C816_SHOTS ", JSON.stringify(report))
	scene.queue_free()
	await _frames(2)
	quit(0)

## G1's farm: just past Lv2, a cottage and the coop built empty before it; Lv2's hen in the bag.
func _gift_save() -> Dictionary:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var s := ParcelFarm.empty_state()
	s.welcomed_at = now - 86400000
	s.level = 1
	s.bag = {"wood": 8, "stone": 4}
	var placed: Dictionary = ParcelFarm.apply(ParcelFarm.rules(), s, [{"type": "place_house", "x": 9, "y": 9},
		{"type": "place_building", "building": "coop", "x": 20, "y": 9, "rotation": 0}], now)
	if not placed.get("ok", false): push_error("c816 gift save: %s" % placed)
	s = placed.state
	s.level = 2
	s.sales = 1   # past the first sale: the guide's line is the hen's (`place_hen`)
	s.bag_animals = {"coop": ["hen_white"]}
	s.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "crop_carrot": 5, "crop_corn": 7}
	s.energy = {"value": 60, "at": now, "rested_on": null}
	return s

## G1 at Scott's: Lv1 → Lv2 (5 carrots, 5 wheat, 100 coins); the level-up card (G1a), then OK and the gift's toast (G1b).
func _gift_town() -> void:
	const PARCEL := "p-c816g"
	const T0 := 1795406400000
	var dir := out.path_join("save_gift")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var Town: GDScript = load("res://scenes/dynamic_farm/parcel_town.gd")
	var backdrop := ColorRect.new()
	backdrop.color = Color("C6CDC7")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var local := LocalStore.new(PARCEL, dir)
	local.now_ms = func() -> int: return T0
	var coop := {"id": 1, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1, "built_at": T0,
		"animals": []}
	local._save(ParcelFarm.normalize({"v": 1, "buildings": [coop], "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 5, "crop_wheat": 5}, "welcomed_at": T0 - 86400000, "coins": 100, "sales": 3, "gathered": {},
		"blueprints_claimed": {}, "energy": {"value": 200, "at": T0, "rested_on": null}, "drops": [], "drop_seq": 0, "level": 1,
		"requests_done": 0}), 1)
	var town: Control = Town.open(root, Town.CARPENTER, local, PARCEL, dir.path_join("met.json"))
	town.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	await _frames(40)
	town.upgrade()
	await create_timer(2.0).timeout
	await _shot("G1a_level_card")
	if town.level_card != null: town.level_card.primary_pressed.emit()
	await create_timer(0.6).timeout
	await _shot("G1b_gift_toast")
	report.gift = {"bag_animals": local.read().farm.get("bag_animals", {}), "coop": local.read().farm.buildings[0].animals,
		"toast": town.toast.current_text()}
	town.close()
	backdrop.queue_free()
	await _frames(4)

## The save: Lv3, a cottage, a coop with 4 hens, a barn with 2 cows and a full coop; two hens and a cow in the bag.
func _save() -> Dictionary:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var s := ParcelFarm.empty_state()
	s.welcomed_at = now - 86400000
	s.level = 3
	s.coins = 5000
	s.blueprints_claimed = {"barn": now - 3600000}
	s.bag = BAG.duplicate()
	var placed: Dictionary = ParcelFarm.apply(ParcelFarm.rules(), s, [{"type": "place_house", "x": 9, "y": 9},
		{"type": "place_building", "building": "coop", "x": 20, "y": 9, "rotation": 0},
		{"type": "place_building", "building": "barn", "x": 9, "y": 20, "rotation": 0}], now)
	if not placed.get("ok", false): push_error("c816 save: %s" % placed)
	s = placed.state
	# the full coop past the land's 120 cells (only the Animals page reads it)
	var full: Dictionary = s.buildings[1].duplicate(true)
	full.id = 4
	full.x = 22
	full.y = 20
	s.buildings.append(full)
	var herds := [["hen_white", "hen_brown", "hen_white", "hen_brown"], ["cow", "cow"], ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"]]
	for i in 3: s.buildings[i + 1].animals = herds[i]
	s.bag_animals = {"coop": ["hen_white", "hen_white"], "barn": ["cow"]}
	# an egg laid by the first coop's fifth hen (the one B5 places there): taken back in E3, it comes with it (E4,
	# `Chicken moved to Bag · +1 Egg`)
	s.drops = [{"id": 1, "item": "egg", "amount": 1, "building": int(s.buildings[1].id), "animal": 4, "spot": 0, "ready_at": now - 60000}]
	s.drop_seq = 1
	s.bag = BAG.duplicate()
	s.energy = {"value": 60, "at": now, "rested_on": null}
	return s

func _frames_v5() -> void:
	await _shot("A0_bag_end_disc")
	await _open()
	report.landed = farming.bag_page
	await _shot("B1_animals")
	var page = farming.animals_page
	# B2: a chicken lifted and dragged down: the coop with room rings, the barn fades, the full coop says Full.
	var from: Vector2 = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(4)
	page.move(page.lower.get_global_rect().position + Vector2(130, 60))
	await _frames(6)
	await _shot("B2_drag")
	# B3: over the coop: it grows.
	page.move(_at(page.house_slots[2]))
	await _frames(6)
	await _shot("B3_over_coop")
	# B4: let go on it: three dots on the coop, x1 in the bag, the answer held.
	store.hold = true
	page.up(_at(page.house_slots[2]))
	await create_timer(0.4).timeout
	await _shot("B4_placing")
	# B5: the answer: x1, 5/6, `Chicken placed in Coop`.
	store.hold = false
	await _frames(12)
	await _shot("B5_placed")
	report.after_place = farming.animals_model()
	await create_timer(3.0).timeout
	# B6: a failed send: back in the bag, `Couldn't place. Try again.`.
	store.refuse = true
	from = _at(page.bag_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(4)
	page.move(_at(page.house_slots[2]))
	page.up(_at(page.house_slots[2]))
	await _frames(12)
	await _shot("B6_place_failed")
	store.refuse = false
	await create_timer(3.0).timeout
	# B7: a tap picks it; the houses ring and fade as for a drag.
	page.down(_at(page.bag_slots.coop))
	page.up(_at(page.bag_slots.coop))
	await _frames(10)
	await _shot("B7_tap_pick")
	page.down(Vector2(4, 4))
	page.up(Vector2(4, 4))
	await _frames(10)
	# D2: a cow over a parcel with a barn — then, in a save without one, `Barn needed` at the foot.
	page.refresh(_without_barn(page.model))
	await _frames(6)
	from = _at(page.bag_slots.barn)
	page.down(from)
	page.move(from + Vector2(0, 30))
	await _frames(4)
	page.move(page.lower.get_global_rect().position + Vector2(160, 40))
	await _frames(6)
	await _shot("D2_no_barn_here")
	report.chip = _r(page.foot_chip.get_global_rect()) if page.foot_chip != null else []
	report.grid = _r(page.lower.find_child("Grid", true, false).get_global_rect())
	page.up(Vector2(4, 4))
	await _frames(20)
	page.refresh(farming.animals_model())
	await _frames(6)
	# E1: a tap on the first coop opens it; E2: a hen dragged up into In Bag.
	page.down(_at(page.house_slots[2]))
	page.up(_at(page.house_slots[2]))
	await _frames(10)
	await _shot("E1_coop_open")
	from = _at(page.resident_slots.coop)
	page.down(from)
	page.move(from + Vector2(0, -30))
	await _frames(4)
	page.move(page.upper.get_global_rect().get_center() + Vector2(10, 20))
	await _frames(6)
	await _shot("E2_drag_up")
	# E3: let go in In Bag, the answer held: three dots on the hens; E4: the answer, `Chicken moved to Bag · +1 Egg`.
	store.hold = true
	page.up(page.upper.get_global_rect().get_center() + Vector2(10, 20))
	await _shot("E3_to_bag_pending")
	store.hold = false
	await _frames(12)
	await _shot("E4_to_bag_done")
	report.after_stow = farming.animals_model()
	report.stow_toast = farming._toast.current_text()
	await create_timer(3.0).timeout
	page.down(_at(page._back))
	page.up(_at(page._back))
	await _frames(10)
	# P3: nine houses, the second page.
	page.refresh(_many(page.model))
	await _frames(6)
	page.turn_house_page(1)
	await _frames(30)
	await _shot("P3_houses_page2")
	page.turn_house_page(0)
	await _frames(30)
	# L1 / L2 (SEN-C-795 levels, V-2925): the full coop at Lv2 with 9 hens goes first (`Lv 2 · 9/10`), the Lv1 coop and the
	# barn after it; opened: `‹  Coop · Lv 2`, `9/10`.
	page.refresh(_levels())
	await _frames(6)
	await _shot("L1_levels")
	report.levels = page.model.houses.map(func(h): return [int(h.id), int(h.level), int(h.have), int(h.cap)])
	page.down(_at(page.house_slots[4]))
	page.up(_at(page.house_slots[4]))
	await _frames(10)
	await _shot("L2_lv2_open")
	report.lv2_caption = [page.lower.find_child("Caption", true, false).text, page.lower.find_child("Count", true, false).text]
	page.down(_at(page._back))
	page.up(_at(page._back))
	await _frames(10)
	page.refresh(farming.animals_model())
	await _frames(6)
	# D3 / D4: off the own farm; nothing at all (the page's own models).
	var away: Dictionary = page.model.duplicate(true)
	away.away = true
	away.houses = []
	page.refresh(away)
	await _frames(6)
	await _shot("D3_away")
	page.refresh({"away": false, "bag": [], "houses": []})
	await _frames(6)
	await _shot("D4_empty")
	farming.close_bag()
	await _frames(30)

## The page's model for the farm with its full coop (id 4) at Lv2 holding 9 hens (only the page reads it).
func _levels() -> Dictionary:
	var buildings: Array = ParcelFarm.buildings_of(farming.farm).duplicate(true)
	for b: Dictionary in buildings:
		if int(b.id) == 4:
			b.level = 2
			b.animals = ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white"]
	return farming.animals_page.get_script().model_of(farming.rules, farming.farm.get("bag_animals", {}), buildings, true)

func _without_barn(m: Dictionary) -> Dictionary:
	var n := m.duplicate(true)
	n.houses = (n.houses as Array).filter(func(h): return h.type != "barn")
	return n

func _many(m: Dictionary) -> Dictionary:
	var n := m.duplicate(true)
	for i in 6: n.houses.append({"id": 40 + i, "type": ["coop", "barn", "coop"][i % 3], "name": ["Coop", "Barn", "Coop"][i % 3],
		"level": 1, "have": 1 + i % 3, "cap": [6, 4, 6][i % 3], "rows": []})
	return n

## SEN-Q-1350 A, the second row's six parts scrolling: opened on Animals (R1, at the end, the left edge fading); All (R2, at
## the start, the right edge fading, Animals past it); a drag of 40 to the left from Seeds, through the viewport (R3,
## both edges fading, still All); Goods tapped (R4, in sight).
func _row_frames() -> void:
	await _open()
	var row: UiSubTabs = farming._sub_tabs   # built with the bag
	var note := func(name: String): report[name] = {"page": farming.bag_page, "scroll_x": row.scroll_x, "max": row.max_scroll(),
		"fades": [row.get_node("Strip/FadeLeft").visible, row.get_node("Strip/FadeRight").visible],
		"parts": range(row.count()).map(func(i): return _r(row.tab(i).get_global_rect()))}
	await _shot("R1_row_animals")
	note.call("R1")
	row.tab(0).pressed.emit()
	await _frames(6)
	await _shot("R2_row_all")
	note.call("R2")
	var at := row.get_global_transform_with_canvas() * row.tab(1).get_rect().get_center()
	_mouse(at, true)
	await _frames(1)
	for k in 5:
		var move := InputEventMouseMotion.new()
		move.position = at + Vector2(-8.0 * (k + 1), 0.0)
		move.global_position = move.position
		move.relative = Vector2(-8.0, 0.0)
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(move, true)
		await _frames(1)
	_mouse(at + Vector2(-40.0, 0.0), false)
	await _frames(4)
	await _shot("R3_row_dragged")
	note.call("R3")
	row.tab(4).pressed.emit()
	await _frames(6)
	await _shot("R4_row_goods")
	note.call("R4")

func _mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(e, true)

func _open() -> void:
	farming._bar.bag_requested.emit()
	await _frames(40)
	report["panel"] = _r(farming._bag.frame.get_global_rect())
	report["sub_parts"] = range(farming._sub_tabs.count()).map(func(i): return _r(farming._sub_tabs.tab(i).get_global_rect()))
	if farming.animals_page != null:
		report["upper"] = _r(farming.animals_page.upper.get_global_rect()) if farming.animals_page.upper != null else []
		report["lower"] = _r(farming.animals_page.lower.get_global_rect()) if farming.animals_page.lower != null else []

func _at(c: Control) -> Vector2: return c.get_global_rect().get_center()

func _write(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _r(r: Rect2) -> Array: return [r.position.x, r.position.y, r.size.x, r.size.y]

func _frames(n: int) -> void:
	for _i in n: await process_frame

## Taken once the page's tweens (a page turn, the drop's ring and dots, a toast coming in) have settled (W-2790, C-816#65).
func _shot(name: String) -> void:
	await create_timer(SETTLE).timeout
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image != null: image.save_png(out.path_join("C-816-%s.png" % name))
	print("SHOT ", name)


## Scott's Animals sheet (T1) and a purchase into the bag (T2), a coop with a hen and one in the bag: 2/6 → 3/6.
func _town() -> void:
	const PARCEL := "p-c816"
	const T0 := 1795406400000
	var dir := out.path_join("save_town")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var Town: GDScript = load("res://scenes/dynamic_farm/parcel_town.gd")
	root.size = Vector2i(360, 800)
	var backdrop := ColorRect.new()
	backdrop.color = Color("C6CDC7")
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var local := LocalStore.new(PARCEL, dir)
	local.now_ms = func() -> int: return T0
	var coop := {"id": 1, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1, "built_at": T0,
		"animals": ["hen_white"]}
	local._save(ParcelFarm.normalize({"v": 1, "buildings": [coop], "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 12}, "welcomed_at": T0 - 86400000, "coins": 640, "sales": 3, "gathered": {}, "blueprints_claimed": {},
		"energy": {"value": 200, "at": T0, "rested_on": null}, "drops": [], "drop_seq": 0, "level": 2, "requests_done": 0}), 1)
	# SEN-C-825: one hen (farm Lv2's), so Buy gets the 2nd–3rd as one batch (R15: 140 coins, 10 carrots) — T2's `2 Chickens added to Bag`.
	var town: Control = Town.open(root, Town.CARPENTER, local, PARCEL, dir.path_join("met.json"))
	town.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # English, as the dynamic farm's root has it
	await _frames(40)
	town.open_animals()
	await create_timer(1.5).timeout
	await _shot("T1_scott_animals")
	town.animals_sheet.keys.coop.activated.emit()
	await create_timer(0.6).timeout
	await _shot("T2_bought_to_bag")
	report.town = local.read().farm.get("bag_animals", {})
	FileAccess.open(out.path_join("C-816-report-town.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
