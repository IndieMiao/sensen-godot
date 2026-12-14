extends SceneTree
## C-229 (0.4.7; design SEN-C-227 D-555 README §5, figure 3; owner SEN-Q-344 D1–D3) moving built buildings, and SEN-C-800
## the edit mode (design SEN-C-783 v3, owner SEN-Q-1264 A, SEN-Q-1254 A): moving, turning and demolishing kept on the phone
## as a draft until one Save. First the client copy of the rules against the server on the shared cases
## (fixtures/arrange_cases.json, also run by server/test/parcels/farm.test.ts) and the draft's reads. Then the real scene
## on the local save: the book's Arrange key (only while a building stands) starts the mode — the farming UI away (key,
## quick bar, phone), one marker per building, one `Done`; one finger pans, two pinch. A coop with hens: `Coop · Lv 1`,
## `3 Hens`, Demolish asks with `3 Hens` coming into the bag (SEN-C-816); the cottage: Move only. The empty coop with an egg laid and
## one on its way: Demolish asks (`Demolish Coop?`, a fifth of building it again and the laid egg back, `1 Egg on its way
## will be lost`); demolished it shrinks away in the draft only, its place dashed with a restore marker that brings it back.
## The well moved (its own preview; a finger off it pans; Cancel leaves it) into the demolished coop's place: the amber dot,
## the restore marker grey (`Space taken`). Cancel and Back ask `Discard changes?`; Discard puts everything back. Save sends
## it all at once: the coop gone (2 Timber, 1 Stone and the laid egg in the bag, the egg on its way lost), the well where it
## was put; the cottage moved over the player leaves them where the camera sees them. A Save the server refuses (the
## farm changed) puts the save's buildings back with `Couldn't save · Your farm changed`; one that cannot reach it keeps
## the draft with `Couldn't save. Try again.`; one with no answer reads the parcel. The connection lost ends the mode
## (`Changes not saved` once back). C-247 (V-779): an egg laid with the card up shows on it at once; the Energy countdown
## goes on under the Move preview. C-254 (V-798): a building panned up to the top bar keeps its marker just under the bar
## (LOCK-06 as it was), still tappable, and loses it once up behind the bar.
## The farm is Lv2 (hens open: R25; a coop goes down empty, SEN-C-816, its hens set in the save) with Timber and Stone for two
## coops and the well.
## Run in the private preview project (README), optionally with `-- <farm.json>`.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Arrange = preload("res://scenes/dynamic_farm/building_arrange.gd")
const CASES := "res://tests/dynamic_farm/fixtures/arrange_cases.json"
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var scene

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_cases()
	var args := OS.get_cmdline_user_args()
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0])) if not args.is_empty() else Fixture.farm()
	dir = "user://test_building_arrange_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	await _arrange()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("ARRANGE_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shared cases: the client's rules give the server's result, and leave the input save as it was.
func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_check(shared is Dictionary and shared.cases.size() >= 12, "arrange cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "buildings": r.state.buildings, "house": r.state.house, "drops": r.state.drops, "drop_seq": r.state.drop_seq,
			"bag": r.state.bag, "energy": r.state.energy, "coins": r.state.coins} if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "arrange case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "arrange case '%s': the input save is untouched" % c.name)
	# The scene's reads: what Demolish gives back and loses, why it waits, the draft.
	var coop := {"id": 2, "type": "coop", "model": "chicken_yard", "x": 20, "y": 40, "width": 7, "depth": 5, "rotation": 0, "built_at": 0,
		"animals": ["hen_white", "hen_brown", "hen_white"]}
	var home := {"id": 1, "type": "cottage", "model": "cottage", "x": 40, "y": 40, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var state := {"buildings": [coop, home], "drops": [{"id": 1, "item": "egg", "amount": 1, "building": 2, "animal": 0, "spot": 1, "ready_at": 1000},
		{"id": 2, "item": "egg", "amount": 1, "building": 2, "animal": 1, "spot": 2, "ready_at": 5000}]}
	_check(ParcelFarm.demolish_refusal(rules, coop).code == "", "SEN-C-816: a coop with hens can be demolished (C-800's HAS_ANIMALS gone)")
	var standing := ParcelFarm.empty_state()
	standing.buildings = [coop.duplicate(true), home.duplicate(true)]
	standing.house = ParcelFarm.home_of(standing.buildings)
	var with_hens := ParcelFarm.apply(rules, standing, [{"type": "save_layout", "moves": [], "demolish": [2]}], 2000)
	_check(with_hens.ok and with_hens.state.get("bag_animals", {}) == {"coop": ["hen_white", "hen_brown", "hen_white"]},
		"demolished, its three hens go into the bag (%s)" % [with_hens.get("state", {}).get("bag_animals", with_hens.get("code"))])
	_check(ParcelFarm.demolish_refusal(rules, coop.merged({"animals": []}, true)).code == "", "an empty coop can be")
	_check(ParcelFarm.demolish_refusal(rules, home).code == "CANNOT_DEMOLISH", "the cottage never")
	_check(ParcelFarm.demolish_returns(rules, state, 2, 2000) == {"wood": 2, "stone": 1, "egg": 1},
		"the coop gives back a fifth of building it again (2 Timber, 1 Stone) and the egg laid")
	_check(ParcelFarm.demolish_lost(state, 2, 2000) == {"egg": 1} and ParcelFarm.demolish_lost(state, 2, 5000).is_empty(),
		"SEN-Q-1254 A: the egg on its way is lost, none once laid")
	var drafted := ParcelFarm.layout_draft(state, {1: {"x": 30, "y": 30, "rotation": 1}}, [2])
	_check(drafted.buildings.size() == 1 and int(drafted.buildings[0].x) == 30 and int(drafted.buildings[0].rotation) == 1
		and int(drafted.house.x) == 30 and drafted.drops.is_empty() and state.buildings.size() == 2 and int(home.x) == 40,
		"the draft: the cottage moved, the coop and its eggs gone; the save untouched")
	for bad in [{"moves": [], "demolish": []}, {"moves": [{"building": 2, "x": 1, "y": 1, "rotation": 0}], "demolish": [2]},
			{"moves": [{"building": 2, "x": 1, "y": 1}], "demolish": []}, {"moves": [], "demolish": [0]}, {"demolish": [2]}]:
		_check(not ParcelFarm.layout_shape(bad), "save_layout's shape refuses %s" % [bad])
	_check(ParcelFarm.layout_shape({"moves": [{"building": 1, "x": 1, "y": 1, "rotation": 3}], "demolish": [2]}), "save_layout's shape")
	_check(Arrange.card_title(coop) == "Coop · Lv 1" and Arrange.card_title(home) == "Cottage", "the card's name line: a shed's level")
	# Owner SEN-Q-1296 A: a fruit tree gives back a fifth of its sapling's price then (one lemon tree: 800 → 160 coins), and its
	# ripe fruit comes too (a lemon tree hung once: 3 lemons).
	var now := 1795435200000
	var lemon := {"id": 3, "type": "lemon_tree", "model": "lemon_tree", "x": 10, "y": 10, "width": 2, "depth": 2, "rotation": 0,
		"built_at": now - 86400000 * 2, "fruit_day": ParcelFarm.day_index(rules, now) - 1}
	var orchard := {"buildings": [lemon], "drops": [], "bag": {}}
	_check(ParcelFarm.demolish_refusal(rules, lemon).code == "" and ParcelFarm.demolish_returns(rules, orchard, 3, now) == {"coins": 160, "fruit_lemon": 3},
		"a lemon tree: 160 coins and 3 lemons back: %s" % [ParcelFarm.demolish_returns(rules, orchard, 3, now)])

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v) and absf(v) < 9.0e15: return int(v)
	if v is Array: return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out := {}
		var keys: Array = v.keys()
		keys.sort()
		for k in keys: out[k] = _ints(v[k])
		return out
	return v

func _open(store: RefCounted) -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	# SEN-C-793: these cases are about arranging, which the land does not change; with the land drawn (its own cases are
	# test_land's) the cottage's spot here would be another one. The farm holds no land on this open, as before it.
	scene._data.erase("land_zone")
	await process_frame
	return farming

func _close() -> void:
	scene.queue_free()
	await process_frame
	await process_frame

## A welcomed save with no building, the given bag and every core obstacle cleared.
func _seed(store: RefCounted, bag: Dictionary) -> Dictionary:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.level = 2   # SEN-C-776 (R25): hens open at Lv2
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = bag
	store._save(seeded, 2)
	var farming := await _open(store)
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	await _close()
	return seeded

## Places `type` from the book where its preview starts (turning it until it fits).
func _place(type: String) -> bool:
	if not scene.book_open(): scene.open_book()
	await process_frame
	if scene._book == null or not scene._book.keys.has(type): return false
	scene._book.keys[type].pressed.emit()
	await process_frame
	var p = scene._placement
	if p == null: return false
	for i in 4:
		if p.reason == "": break
		p.turn()
	if p.reason != "": return false
	p._bar.confirmed.emit()
	await _settled()
	return true

## Waits for the preview to end and the reply to land.
func _settled() -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while (scene._placement != null or scene._sending or (scene._arrange != null and scene._arrange.saving)) \
			and Time.get_ticks_msec() < deadline: await process_frame
	for _i in 3: await process_frame

func home_of() -> int: return _id_of("cottage")

func _id_of(type: String) -> int:
	for b: Dictionary in scene.buildings_state():
		if b.type == type: return int(b.id)
	return 0

func _state_of(id: int) -> Dictionary:
	for b: Dictionary in scene.buildings_state():
		if int(b.id) == id: return b
	return {}

## Where building `id`'s marker would be without the top bar (over its model's top, as marker_point).
func _marker_raw(id: int) -> Vector2:
	var lift: float = load("res://scenes/dynamic_farm/building_arrange.gd").MARKER_LIFT
	var built: Dictionary = scene._buildings[id]
	var b: Dictionary = built.state
	var middle: Vector3 = Building.center(scene._walk, Building.at_of(b), Building.base_of(b), int(b.rotation))
	var top := middle.y
	for mesh: VisualInstance3D in (built.node as Node3D).find_children("*", "VisualInstance3D", true, false):
		top = maxf(top, (mesh.global_transform * mesh.get_aabb()).end.y)
	return scene._camera.unproject_position(Vector3(middle.x, top + lift, middle.z))

## C-254 (C-247 V-798): the camera pans until building `id` goes up behind the top bar (LOCK-06). Its marker never
## goes over the bar: where it would (the V-798 frame) it stays just under it, the bar as it was, and a tap on it
## picks the building; once the building is up behind the bar the marker goes. Panned back, it is where it was.
func _marker_under_bar(arrange: Control, id: int) -> void:
	var focus_was: Vector3 = scene._focus
	var overview_was: bool = scene._overview
	var bar: float = scene.top_bar_bottom()
	var hit: float = load("res://scenes/dynamic_farm/building_arrange.gd").MARKER_HIT
	var header: Control = scene._header
	var header_was := header.get_global_rect()
	var marker: Control = arrange.markers[id]
	var start_pos: Vector2 = marker.position + marker.size * 0.5
	var middle: Vector2 = scene.get_viewport().get_visible_rect().size * 0.5
	# First well under the bar: the marker is over its building, as before.
	for _i in 200:
		if _marker_raw(id).y > bar + hit * 2.0: break
		scene.pan(middle, middle + Vector2(0, 4))
	arrange._place_markers()
	var low_raw := _marker_raw(id)
	_check(low_raw.y > bar + hit * 2.0 and marker.visible and (marker.position + marker.size * 0.5).distance_to(low_raw) < 0.5,
		"C-254: well under the bar, the marker is over its building: %s, unbarred %s" % [marker.position + marker.size * 0.5, low_raw])
	var over := 0
	var tucked := false
	var picked := false
	var hid_early := false
	var gone := false
	for _i in 600:
		scene.pan(middle, middle - Vector2(0, 4))
		arrange._place_markers()
		var raw := _marker_raw(id)
		if not marker.visible:
			gone = true
			hid_early = raw.y - hit * 0.5 > bar
			break
		if marker.position.y < bar - 0.01: over += 1
		if raw.y < bar and not tucked:
			# The V-798 frame: unbarred, the marker's middle would be on the bar.
			tucked = absf(marker.position.y - bar) < 0.01
			arrange.tap(marker.position + marker.size * 0.5)
			picked = arrange.selected == id
			arrange.close_card()
	_check(tucked, "C-254: pushed up, building %d's marker would be on the top bar; it stays just under it" % id)
	_check(over == 0, "C-254: the marker never goes over the top bar (%d frames did)" % over)
	_check(picked, "C-254: a tap on the marker under the bar picks building %d" % id)
	_check(gone and not hid_early, "C-254: up behind the bar the marker goes, not before")
	_check(header.get_global_rect() == header_was and header.visible, "C-254: the top bar stays as it was")
	scene._focus = focus_was
	scene._overview = overview_was
	scene._place_camera()
	arrange._place_markers()
	_check(marker.visible and (marker.position + marker.size * 0.5).distance_to(start_pos) < 0.5,
		"C-254: panned back, the marker is where it was: %s, was %s" % [marker.position + marker.size * 0.5, start_pos])
	await process_frame


## A store standing in for the server: `send` answers NETWORK, or with `lands` the real store's answer; with `late_s` it
## answers that much later (with `apply_late` the save is only made then). Reads are the real store's.
class _Flaky extends RefCounted:
	var real: RefCounted
	var late_s := 0.0
	var lands := false
	var apply_late := false
	func _init(real_: RefCounted) -> void: real = real_
	func read() -> Dictionary: return real.read()
	func send(base_version: int, commands: Array) -> Dictionary:
		var out: Dictionary = real.send(base_version, commands) if lands and not apply_late else {"ok": false, "code": "NETWORK", "index": 0}
		if late_s > 0.0: await (Engine.get_main_loop() as SceneTree).create_timer(late_s).timeout
		if apply_late: out = real.send(base_version, commands)
		return out

## Saves the edit mode's draft and waits for the answer.
func _save(arrange: Control) -> void:
	arrange.tray.confirmed.emit()
	await process_frame
	await _settled()

## A free spot for the preview `p` near where it starts, other than there.
func _spot_for(p) -> Variant:
	var start: Vector2i = p.at
	for r in range(2, 30):
		for dy in range(-r, r + 1):
			for dx in [-r, r]:
				for cell in [start + Vector2i(dx, dy), start + Vector2i(dy, dx)]:
					p.move_to(cell)
					if p.reason == "": return cell
	return null

## Opens the edit mode from the book's Arrange key.
func _edit() -> Control:
	scene.open_book()
	await process_frame
	_check(scene._book.arrange_key != null and scene._book.arrange_key.label == "Arrange", "a building stands: the book has Arrange")
	scene._book.arrange_key.pressed.emit()
	await process_frame
	await process_frame
	return scene._arrange

func _arrange() -> void:
	var store := LocalStore.new(raw.block_id, dir)
	await _seed(store, {"hoe_starter": 1, "pail": 1, "wood": 20, "stone": 13, "crop_carrot": 2})
	var farming := await _open(store)
	# No building yet: the book has no Arrange key.
	scene.open_book()
	await process_frame
	_check(scene.book_open() and scene._book.arrange_key == null, "no building stands: the book has no Arrange key")
	scene.close_book()
	for type in ["coop", "well", "cottage", "coop"]: _check(await _place(type), "the %s is placed" % type)
	_check(scene.buildings_state().size() == 4, "four buildings stand: %s" % [scene.buildings_state()])
	# The first coop empty with an egg laid and one on its way; the second with three hens (as if bought, SEN-C-600).
	await _close()
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var saved: Dictionary = store._load()
	var empty_coop := 0
	var hens_coop := 0
	for b: Dictionary in saved.farm.buildings:
		if b.type != "coop": continue
		if empty_coop == 0:
			empty_coop = int(b.id)
			b.animals = []
		else:
			hens_coop = int(b.id)
			b.animals = ["hen_white", "hen_brown", "hen_white"]
	saved.farm.drops = [{"id": 1, "item": "egg", "amount": 1, "building": empty_coop, "animal": 0, "spot": 1, "ready_at": now - 60000},
		{"id": 2, "item": "egg", "amount": 1, "building": empty_coop, "animal": 1, "spot": 4, "ready_at": now + 600000},
		{"id": 3, "item": "egg", "amount": 1, "building": hens_coop, "animal": 0, "spot": 2, "ready_at": now + 600000}]
	saved.farm.drop_seq = 3
	store._save(saved.farm, int(saved.version) + 1)
	farming = await _open(store)
	_check(farming.farm.drops.size() == 3, "the coops' three eggs are in the save")
	var bag_before: Dictionary = farming.farm.bag.duplicate()
	var arrange: Control = await _edit()
	_check(arrange != null and not scene.book_open() and not farming.bag_open(),
		"Arrange: the bag goes, the edit mode is on")
	_check(not farming._keys.visible and not farming._bar.visible and not farming.phone_button.visible,
		"the action key, quick bar and phone are away (M-16)")
	_check(arrange.tray.visible and arrange.tray.confirm == "Done" and arrange.tray.cancel == "", "nothing changed: the bottom has one Done")
	_check(arrange.markers.size() == 4, "one marker per building: %d" % arrange.markers.size())
	var shown := []
	for id: int in arrange.markers:
		var m: Control = arrange.markers[id]
		# Approximate: a marker sits at its building's projected point, a fractional position, and a Control's size is
		# kept as offset_bottom - offset_top in float32, so it can read 44.00001 at some points (C-249).
		_check(m.size.is_equal_approx(Vector2(44, 44)), "building %d's marker's hit area is 44: %s" % [id, m.size])
		if m.visible: shown.append(id)
	# C-254: a marker whose building is up behind the top bar hides; those in view show.
	_check(shown.size() >= 3 and shown.has(home_of()) and shown.has(empty_coop), "the buildings in view show their markers: %s" % [shown])
	await _marker_under_bar(arrange, empty_coop)
	# The owner on SEN-Q-1264: one finger on open ground pans the camera, two pinch.
	var mid: Vector2 = scene.get_viewport().get_visible_rect().size * 0.5
	var focus_was: Vector3 = scene._focus
	var zoom_was: float = scene.zoom()
	arrange._begin(mid)
	arrange._drag(mid + Vector2(0, 60))
	arrange._end(mid + Vector2(0, 60))
	_check(scene._focus.distance_to(focus_was) > 0.1 and arrange.card == null, "one finger dragged on the scene pans, picks nothing")
	scene.camera_gesture(mid, mid, 1.3)
	_check(not is_equal_approx(scene.zoom(), zoom_was), "two fingers pinch: the zoom changes (%.2f -> %.2f)" % [zoom_was, scene.zoom()])
	scene._focus = focus_was
	scene._zoom = zoom_was
	scene._place_camera()
	await process_frame
	# The coop with hens: its level, facts and Demolish, whose question lists the hens coming into the bag (SEN-C-816).
	arrange.select(hens_coop)
	await process_frame
	var title: Label = arrange.card.find_child("Name", true, false)
	_check(title != null and title.text == "Coop · Lv 1" and arrange.facts == ["3 Hens"],
		"the hens' coop: %s, %s" % [title.text if title != null else "?", arrange.facts])
	_check(arrange.card.find_child("Store", true, false) == null and arrange.demolish_key != null and arrange.demolish_key.label == "Demolish"
		and arrange.demolish_key.reason == "" and arrange.move_key != null, "no Store; Demolish (no `Has animals` any more); Move")
	arrange.demolish_key.pressed.emit()
	await process_frame
	var hens_row: Node = arrange.card.find_child("Animals", true, false) if arrange.card != null else null
	_check(arrange.asking == "demolish" and arrange.returns.has("3 Hens") and hens_row != null,
		"its question lists `3 Hens` coming into the bag (%s)" % [arrange.returns])
	_check(arrange.back() and arrange.asking == "" and not arrange.has_changes(), "Back from the question: nothing demolished")
	# The cottage: Move only.
	var home := _id_of("cottage")
	arrange.tap(arrange.markers[home].position + Vector2(22, 22))
	await process_frame
	_check(arrange.selected == home and arrange.demolish_key == null and arrange.move_key != null, "a tap on the cottage's marker: its card, Move only")
	# The empty coop: its egg laid; C-247: the one on its way laid with the card up shows within the second.
	arrange.select(empty_coop)
	await process_frame
	_check(arrange.facts == ["1 Egg on the ground"] and arrange.demolish_key.reason == "", "the empty coop: %s, Demolish open" % [arrange.facts])
	for d: Dictionary in farming.farm.drops:
		if int(d.id) == 2: d.ready_at = farming.server_now() - 1
	arrange._process(1.0)
	var lines: Array = arrange.card.find_children("Fact*", "Label", true, false).map(func(l: Label): return l.text)
	_check(arrange.facts == ["2 Egg on the ground"] and lines == arrange.facts, "C-247: laid with the card up, the facts update at once: %s" % [lines])
	for d: Dictionary in farming.farm.drops:
		if int(d.id) == 2: d.ready_at = now + 600000
	arrange._process(1.0)
	# Demolish asks first (README §5 ②).
	arrange.demolish_key.pressed.emit()
	await process_frame
	var timber: String = farming.item_name("wood")
	var stone: String = farming.item_name("stone")
	var egg: String = farming.item_name("egg")
	_check(arrange.asking == "demolish" and arrange.card.name == "DemolishCard" and arrange.returns == ["2 %s" % timber, "1 %s" % stone, "1 %s" % egg],
		"Demolish asks, listing what comes back (a fifth of the second coop's price, the egg laid): %s" % [arrange.returns])
	_check(arrange.lost == ["1 %s on its way will be lost" % egg], "and what is on its way and will be lost: %s" % [arrange.lost])
	var question: Label = arrange.card.find_child("Question", true, false)
	_check(question != null and question.text == "Demolish Coop?", "the question reads Demolish Coop?")
	_check(scene.close_modal() and arrange.asking == "" and arrange.selected == empty_coop, "Back goes from the question to the coop's card")
	arrange.demolish_key.pressed.emit()
	await process_frame
	(arrange.card.find_child("DemolishConfirm", true, false) as UiCommandButton).pressed.emit()
	await process_frame
	_check(arrange.demolished == [empty_coop] and store._load().farm.buildings.size() == 4, "demolished in the draft only: the save still has all four")
	_check(not ParcelFarm.buildings_of(scene.layout_farm()).any(func(b): return int(b.id) == empty_coop) and not scene._buildings.has(empty_coop)
		and scene.find_child("Building%dLeaving" % empty_coop, false, false) != null, "the coop shrinks away from the scene")
	_check(scene._demolished_marks.has(empty_coop) and (scene._demolished_marks[empty_coop] as Array).size() > 0, "its place keeps a dashed outline")
	_check(arrange.markers.has(empty_coop) and arrange.markers[empty_coop].restore and arrange.markers[empty_coop].visible, "and a restore marker")
	_check(arrange.tray.cancel == "Cancel" and arrange.tray.confirm == "Save", "changed: the bottom is Cancel · Save")
	# The restore marker brings it back; demolished again.
	arrange.tap(arrange.markers[empty_coop].position + Vector2(22, 22))
	await process_frame
	_check(arrange.demolished.is_empty() and scene._buildings.has(empty_coop) and not scene._demolished_marks.has(empty_coop)
		and arrange.tray.confirm == "Done", "the restore marker brings the coop back; nothing changed again")
	arrange.select(empty_coop)
	await process_frame
	arrange.demolish_key.pressed.emit()
	await process_frame
	(arrange.card.find_child("DemolishConfirm", true, false) as UiCommandButton).pressed.emit()
	await process_frame
	# The well: Move, a finger off the preview pans, Cancel leaves it.
	var well := _id_of("well")
	var well_was := _state_of(well)
	arrange.select(well)
	await process_frame
	arrange.move_key.pressed.emit()
	await process_frame
	var p = scene._placement
	_check(p != null and scene._moving == well and not arrange.visible and p.pan_off_preview, "Move: the well's own preview, the edit UI away")
	_check(p != null and p._bar.confirm == "Move" and p.at == Building.at_of(well_was) and p.reason == "" and p.origin_dashes().size() > 0,
		"it starts where the well stands, its key Move, its old place dashed")
	var off: Vector2 = scene.screen_point(Building.center(scene._walk, p.at + Vector2i(8, 8), Vector2i.ONE), 0.0)
	var at_was: Vector2i = p.at
	focus_was = scene._focus
	_check(not p.on_preview(off), "a point well away is off the preview")
	p._press(off)
	p._drag(off + Vector2(30, 40))
	_check(p.at == at_was and scene._focus.distance_to(focus_was) > 0.05, "a finger off the preview pans; the well stays (%s)" % [p.at])
	p._finger = -1
	p._panning = false
	scene._focus = focus_was
	scene._place_camera()
	var on: Vector2 = scene.screen_point(Building.center(scene._walk, p.at, Vector2i.ONE), 0.0)
	_check(p.on_preview(on), "the well's own cell is on the preview")
	# C-247: the Energy chip's `+1 in m:ss` counts on under the preview (the clock moved 5 s on).
	farming.farm.energy = {"value": 10, "at": farming.server_now(), "rested_on": null}
	for _i in 2: await process_frame
	var regen_before: String = farming.energy_chip.regen
	farming._clock_offset_ms += 5000
	for _i in 2: await process_frame
	var regen_after: String = farming.energy_chip.regen
	var want := "+1 in " + str(load("res://modules/p0/p0_logic.gd").duration(float(farming.energy_now().next_in)))
	_check(scene._placement == p and regen_before.begins_with("+1 in ") and regen_after != regen_before and regen_after == want,
		"C-247: under the Move preview the Energy countdown goes on: %s -> %s (want %s)" % [regen_before, regen_after, want])
	farming._clock_offset_ms -= 5000
	farming.farm.erase("energy")
	p._bar.cancelled.emit()
	await process_frame
	_check(scene._placement == null and arrange.visible and _state_of(well) == well_was and not arrange.moves.has(well),
		"Cancel: back in the edit mode, the well where it was")
	# Moved into the demolished coop's place (README §5 ③: its cells are free in the draft).
	arrange.select(well)
	await process_frame
	arrange.move_key.pressed.emit()
	await process_frame
	p = scene._placement
	var coop_cells: Array = ParcelFarm.building_footprint(_state_of(empty_coop))
	var into: Vector2i = coop_cells[coop_cells.size() / 2]
	p.move_to(into)
	_check(p.reason == "", "the well fits where the coop stood (demolished in the draft): %s" % p.reason)
	p._bar.confirmed.emit()
	await process_frame
	_check(scene._placement == null and arrange.moves.get(well, {}) == {"x": into.x, "y": into.y, "rotation": 0}
		and Building.at_of(_state_of(well)) == Building.at_of(well_was), "put down in the draft only; the save keeps the well where it was")
	_check(scene._buildings.has(well) and Building.at_of(scene._buildings[well].state) == into, "the scene shows the well at its new place")
	_check(arrange.markers[well].changed and not arrange.markers[hens_coop].changed, "its marker has the amber dot")
	_check(arrange.markers[empty_coop].grey, "the coop's restore marker greys: the well stands there")
	_check(not arrange.restore(empty_coop) and arrange.demolished == [empty_coop] and arrange.tray.caption == "Space taken",
		"the restore marker brings nothing back: `Space taken`")
	# The cottage moved over the player (the draft lets it, README §5); the player steps out after Save.
	arrange.select(home)
	await process_frame
	arrange.move_key.pressed.emit()
	await process_frame
	p = scene._placement
	var spot = _spot_for(p)
	_check(spot != null, "C-247: the cottage fits elsewhere (%s)" % [spot])
	var back: Vector3 = scene._camera.global_basis.z
	var far := Vector3(-back.x, 0.0, -back.z).normalized()
	var middle: Vector3 = Building.center(scene._walk, p.at, p.base, p.rotation_steps)
	var stand: Vector3 = Vector3(middle.x, scene._walk.position.y, middle.z) + far * (float(mini(p.base.x, p.base.y)) * scene._walk.cell_m * 0.5 - 0.3)
	_check(scene._walk.clear_position(stand), "C-247: the player can stand there before the cottage comes")
	scene._walk.position = stand
	scene._actor.position = stand
	var turn: int = p.rotation_steps
	p._bar.confirmed.emit()
	await process_frame
	_check(scene._walk.position.distance_to(stand) < 0.01, "in the draft the cottage stands over the player, who stays (README §5)")
	# Cancel and Back ask first; Keep editing keeps it all.
	arrange.tray.cancelled.emit()
	await process_frame
	_check(arrange.asking == "discard" and arrange.card.name == "DiscardCard"
		and (arrange.card.find_child("Question", true, false) as Label).text == "Discard changes?", "Cancel asks Discard changes?")
	(arrange.card.find_child("KeepEditing", true, false) as UiCommandButton).pressed.emit()
	await process_frame
	_check(arrange.card == null and arrange.has_changes() and scene._arrange == arrange, "Keep editing: the draft stays")
	_check(scene.close_modal() and arrange.asking == "discard", "Back with changes asks too")
	_check(scene.close_modal() and arrange.card == null and scene._arrange == arrange, "Back again keeps editing")
	# Save: all at once.
	var version: int = int(store._load().version)
	await _save(arrange)
	var after: Dictionary = store._load()
	_check(int(after.version) == version + 1 and scene._arrange == null and farming._keys.visible, "Save: one save, the mode ends, the farming UI is back")
	var standing := {}
	for b: Dictionary in after.farm.buildings: standing[int(b.id)] = b
	_check(not standing.has(empty_coop) and standing.has(hens_coop) and Building.at_of(standing[well]) == into
		and Building.at_of(standing[home]) == spot and int(standing[home].rotation) == turn, "saved: the coop gone, the well in its place, the cottage moved")
	_check(int(after.farm.bag.get("wood", 0)) - int(bag_before.get("wood", 0)) == 2 and int(after.farm.bag.get("stone", 0)) - int(bag_before.get("stone", 0)) == 1
		and int(after.farm.bag.get("egg", 0)) - int(bag_before.get("egg", 0)) == 1, "a fifth back (2 Timber, 1 Stone) and the laid egg in the bag")
	_check(after.farm.drops.size() == 1 and int(after.farm.drops[0].building) == hens_coop, "the egg on its way is lost; the hens' egg stays")
	_check(scene._demolished_marks.is_empty() and not scene._buildings.has(empty_coop), "the outline goes with the mode")
	var pop_end := Time.get_ticks_msec() + int(float(load("res://scenes/p0/p0_fence.gd").POP_S) * 1000.0) + 300
	while Time.get_ticks_msec() < pop_end: await process_frame
	var now_at: Vector3 = scene._actor.position
	_check(now_at.distance_to(stand) > 0.01 and scene._walk.clear_position(now_at) and now_at.distance_to(stand) < 6.0,
		"C-247: saved, the player stepped out to a clear point %.2f m away" % now_at.distance_to(stand))
	_check(scene.seen(now_at), "C-247: the camera sees the player there (not behind the roof): %s" % [now_at])
	# Discard: everything back as saved.
	arrange = await _edit()
	var hens_was := _state_of(hens_coop)
	arrange.select(hens_coop)
	await process_frame
	arrange.move_key.pressed.emit()
	await process_frame
	p = scene._placement
	var hens_to = _spot_for(p)
	var hens_turn: int = p.rotation_steps
	p._bar.confirmed.emit()
	await process_frame
	_check(hens_to != null and arrange.moves.has(hens_coop) and Building.at_of(scene._buildings[hens_coop].state) == hens_to,
		"the hens' coop moved in the draft")
	_check(scene.close_modal() and arrange.asking == "discard", "Back asks Discard changes?")
	(arrange.card.find_child("Discard", true, false) as UiCommandButton).pressed.emit()
	await process_frame
	_check(scene._arrange == null and Building.at_of(scene._buildings[hens_coop].state) == Building.at_of(hens_was)
		and _state_of(hens_coop) == hens_was and int(store._load().version) == version + 1, "Discard: the mode ends, the coop where it was, nothing sent")
	# A Save refused (the farm changed meanwhile): the save's buildings back, the line above the bar, the mode stays.
	arrange = await _edit()
	arrange.put(hens_coop, hens_to, hens_turn)
	await process_frame
	var other: Dictionary = store._load()
	store._save(other.farm, int(other.version) + 1)
	await _save(arrange)
	_check(scene._arrange == arrange and not arrange.has_changes() and arrange.tray.caption == "Couldn't save · Your farm changed"
		and arrange.tray.confirm == "Done", "refused: the draft goes, `Couldn't save · Your farm changed`, Done: %s" % arrange.tray.caption)
	_check(Building.at_of(scene._buildings[hens_coop].state) == Building.at_of(hens_was), "the coop stands where the server has it")
	arrange.select(hens_coop)
	await process_frame
	_check(arrange.tray.caption == "", "the line goes with the next thing done")
	arrange.close_card()
	# A Save that cannot reach the server: the draft and Cancel · Save stay, the line says try again.
	var flaky := _Flaky.new(store)
	farming.store = flaky
	arrange.put(hens_coop, hens_to, hens_turn)
	await _save(arrange)
	_check(scene._arrange == arrange and arrange.moves.has(hens_coop) and arrange.tray.caption == "Couldn't save. Try again."
		and arrange.tray.confirm == "Save", "not reached: the draft stays, `Couldn't save. Try again.`")
	# No answer in time: the parcel is read; not saved there, the same line; saved there, the mode ends.
	scene.save_wait_ms = 100
	flaky.late_s = 0.6
	await _save(arrange)
	_check(scene._arrange == arrange and arrange.moves.has(hens_coop) and arrange.tray.caption == "Couldn't save. Try again.",
		"no answer and not in the parcel read: not saved")
	# V-2849: that Save is still out: the draft holds still until it answers (no picking; Save only says it could not).
	var version_out: int = int(store._load().version)
	arrange.tray.caption = ""
	arrange.select(hens_coop)
	arrange.tray.confirmed.emit()
	await process_frame
	_check(arrange.waiting and arrange.card == null and not arrange.saving and arrange.tray.caption == "Couldn't save. Try again."
		and int(store._load().version) == version_out, "still out: nothing picked, nothing sent, the line again")
	var settle_end := Time.get_ticks_msec() + 900
	while Time.get_ticks_msec() < settle_end: await process_frame
	_check(not arrange.waiting and arrange.moves.has(hens_coop) and scene._arrange == arrange, "it answered (not reached): editing again, the draft kept")
	flaky.lands = true
	await _save(arrange)
	_check(scene._arrange == null and Building.at_of(_state_of(hens_coop)) == hens_to, "no answer but in the parcel read: saved, the mode ends")
	settle_end = Time.get_ticks_msec() + 900
	while Time.get_ticks_msec() < settle_end: await process_frame
	# Saved only after the parcel was read: the late success is shown then, with nothing edited meanwhile to lose.
	arrange = await _edit()
	arrange.put(hens_coop, Building.at_of(hens_was), int(hens_was.rotation))
	flaky.apply_late = true
	await _save(arrange)
	_check(scene._arrange == arrange and arrange.waiting and arrange.tray.caption == "Couldn't save. Try again.", "applied late: first not found")
	settle_end = Time.get_ticks_msec() + 900
	while Time.get_ticks_msec() < settle_end: await process_frame
	_check(scene._arrange == null and Building.at_of(_state_of(hens_coop)) == Building.at_of(hens_was),
		"the late success ends the mode, the coop where it was put")
	flaky.apply_late = false
	farming.store = store
	scene.save_wait_ms = scene.SAVE_WAIT_MS
	# Back where the later checks expect it.
	arrange = await _edit()
	arrange.put(hens_coop, hens_to, hens_turn)
	await _save(arrange)
	# The connection lost in the mode with changes: it ends, nothing saved; `Changes not saved` once it is back.
	arrange = await _edit()
	var hens_now := _state_of(hens_coop)
	arrange.put(hens_coop, Building.at_of(hens_was), int(hens_was.rotation))
	scene._on_room_connection(false)
	await process_frame
	_check(scene._arrange == null and _state_of(hens_coop) == hens_now and Building.at_of(scene._buildings[hens_coop].state) == Building.at_of(hens_now),
		"connection lost: the mode ends, the draft gone")
	scene._on_room_connection(true)
	_check(farming._toast.current_text() == "Changes not saved", "back: `Changes not saved` (%s)" % farming._toast.current_text())
	# Done with nothing changed ends it.
	arrange = await _edit()
	arrange.tray.confirmed.emit()
	await process_frame
	_check(scene._arrange == null and farming._keys.visible, "Done ends the edit mode")
	await _close()
	# Reopened: as saved.
	farming = await _open(store)
	_check(_id_of("well") == well and Building.at_of(_state_of(well)) == into and Building.at_of(_state_of(home)) == spot
		and Building.at_of(_state_of(hens_coop)) == hens_to and not scene._buildings.has(empty_coop), "reopened: as saved")
	_check(scene._buildings.size() == 3, "reopened: three buildings drawn")
	await _close()
