extends SceneTree
## SEN-C-598 (owner SEN-C-591; design SEN-C-597 D-1630, owner SEN-Q-964): the farm's phone button away from the farm
## (phone_key.gd). Headless, on the local stand-in for the parcel save:
## 1. The key: hidden with no save; at the farm's place (8 in, 258 over the safe bottom); 8 over a higher control at the
##    right and back once it is gone; the same phone (ParcelPhone, three tabs, the save's rows), placed as the farm's;
##    the dot from the record the farm keeps, cleared by opening and shared with every other key; the current row closes
##    the phone and shows the step's tip under the top bar (nothing else), the map's line when the guide has none (Build
##    Cottage before the first visit, V-2206); hiding it or Back closes the phone; the map's save handed to a space
##    (save_arg / show_arg) keeps the server's clock.
## 2. Washington Square: the key at the farm's place on the save the map handed in, under a greeting, on the greeting's
##    save after it, Back closing the phone first; the phone open, D walks no one and Enter's chat stays shut, closed
##    the walk again (SEN-C-643). The pizzeria has none (SEN-C-591#4).
## 3. The pier: the key over the fishing panel's layer, right of and above the Hook key; with a line out the phone opens
##    and its scrim takes a tap on the Hook key (V-2141 ①); Back closes the phone, the line still out; the reel gauge's
##    right edge stays at most the screen's less 60 with the float by the right edge (V-2141 ②); the phone open, Space
##    and E press no Hook, Enter's chat stays shut and WASD walks no one, closed they reach the pier again (SEN-C-643);
##    the safety layer's drawers and a page over the pier take it away.
## 4. The cottage: the key at the farm's place over the Bag, 8 over the kitchen's drawer while it is up and back at the
##    farm's height once the kitchen closes (V-2141 ③); opened with the drawer up, the phone over the drawer and the dish
##    card, its tabs taking the taps (V-2206); the bag covers it.
## The map's side keys and handing the save on are in test_map_travel.gd, the visit in test_farm_visit.gd, the farm's own
## place and record in test_parcel_phone.gd.
##   godot --headless --path . --script res://tests/dynamic_farm/test_phone_key.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Tasks = preload("res://modules/dynamic_farm/parcel_tasks.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
const PhoneSeen = preload("res://modules/dynamic_farm/parcel_phone_seen.gd")
const PhoneKey = preload("res://scenes/dynamic_farm/phone_key.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const Keys = preload("res://tests/dynamic_farm/keys_fixture.gd")
const T0 := 1795392000000
var DIR := "user://test_phone_key_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
const TOUCH := UiTokens.SIZE_TOUCH_MIN
var checks := 0
var failures := 0

class Router extends Node:
	var stack: Array = []
	var pops := 0
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		pops += 1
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

func _until(done: Callable, seconds: float) -> bool:
	var played := 0.0
	while not done.call() and played < seconds:
		await process_frame
		played += root.get_process_delta_time()
	return done.call()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	PhoneKey.record_path = DIR.path_join("phone.json")
	await _key()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	await _square(router)
	await _pier(router)
	await _cottage(router)
	RouterFixture.restore(root, router, real_router)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)
	print("PHONE_KEY checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## A first visit's save: the cottage's blueprint in the bag (Build Cottage is the current task).
func _farm() -> Dictionary:
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = T0
	farm.bag = {"blueprint_cottage": 1}
	return ParcelFarm.normalize(farm)

## The farm's place on this screen: 8 in from the right, the hit area 258 over the bottom (no safe area on a desktop).
func _farm_rect(size: Vector2) -> Rect2:
	return Rect2(size.x - PhoneKey.COLUMN_W, size.y - PhoneKey.FARM_BOTTOM - TOUCH, TOUCH, TOUCH)

## A tap (press and release) at `at`, through the viewport as a finger's.
func _tap(at: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		root.push_input(e, true)
		await process_frame

# ---------------------------------------------------------------- 1. the key

func _key() -> void:
	var key: Control = PhoneKey.new()
	root.add_child(key)
	await process_frame
	var size: Vector2 = key.size
	_check(key.seen_path == DIR.path_join("phone.json"), "new keys keep the record where the test put it")
	_check(not key.button.visible, "no save: no button")
	key.open_phone()
	_check(not key.phone_open(), "no save: no phone")
	var farm := _farm()
	var now := T0 + 60000
	var current := Tasks.current(farm, now)
	_check(current == "build", "a first visit's current task is Build Cottage (%s)" % current)
	key.show_save(PARCEL, farm, now)
	await process_frame
	_check(key.button.visible and key.button.badge, "the save in hand: the button shows, its dot for the task not seen yet")
	_check(absf(key.server_now() - now) < 1000, "it keeps the server's clock")
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(size)), "at the farm's place: 8 in, 258 up (%s)" % [key.button.get_global_rect()])
	_check(key.button.name == "PhoneButton" and key.button is UiGlassButton, "the farm's own control (UiGlassButton PhoneButton)")
	# D-1630 §1.4: 8 over a higher control at the right, back once it goes.
	var top := [size.y - 400.0]
	key.yield_top = func() -> float: return top[0]
	await process_frame
	var glass: Rect2 = key.button.get_global_rect().grow(-PhoneKey.INSET)
	_check(absf(glass.end.y - (top[0] - 8.0)) < 0.5 and is_equal_approx(glass.end.x, size.x - UiTokens.SIZE_SCREEN_EDGE),
		"a control reaching higher: the glass 8 over it, 12 in from the right")
	top[0] = size.y - 100.0
	await process_frame
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(size)), "a control lower than the farm's height changes nothing")
	top[0] = INF
	await process_frame
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(size)), "gone: back at the farm's height")
	# The same phone, placed as the farm's.
	key.open_phone()
	await create_timer(0.4).timeout
	var phone: Control = key.phone
	_check(phone != null and phone.get_script().resource_path == "res://scenes/dynamic_farm/parcel_phone.gd" and phone.tab_count() == 3,
		"a tap opens the farm's phone (ParcelPhone, three tabs)")
	_check(phone.tasks == Tasks.rows(farm, key.server_now()) and phone.head_title() == "Tasks", "on Tasks, the save's rows")
	var frame: Rect2 = phone.frame.get_global_rect()
	glass = key.button.get_global_rect().grow(-PhoneKey.INSET)
	_check(absf(frame.end.x - (size.x - PhoneKey.PHONE_RIGHT)) < 1.0
		and absf(frame.position.y - maxf(glass.position.y - 8.0 - frame.size.y, UiTokens.SIZE_SCREEN_SAFE_INSET)) < 1.0,
		"the phone 14 in from the right, its bottom 8 over the glass, never past the safe top (C-L5)")
	_check(not key.button.badge and PhoneSeen.read(key.seen_path, PARCEL).seen == current, "opening it sees the task: the dot goes, the record keeps it")
	var other: Control = PhoneKey.new()
	root.add_child(other)
	other.show_save(PARCEL, farm, now)
	_check(other.button.visible and not other.button.badge, "every other key reads the same record: no dot there either")
	other.queue_free()
	# The current row: the phone closes, the step's tip again, nothing else.
	var row: UiTaskRow = phone.page.find_child("Task_" + current, true, false)
	_check(row != null and row.tappable, "the current row is tappable")
	row.pressed.emit()
	await process_frame
	_check(not key.phone_open(), "tapping it closes the phone")
	var tip: ToastLayer = key.tip_layer()
	_check(tip.current_text() == Guide.text_for(Guide.step(farm, key.server_now()), farm, key.server_now()) and tip.current_text() == Guide.text("build"),
		"… and shows the step's tip again: %s" % tip.current_text())
	key.map_tips = true
	var map_line := Guide.map_text(Guide.map_step(farm, key.server_now()))
	_check(key.tip_line() == (map_line if not map_line.is_empty() else Guide.text("build")), "on the map the map's line for the step when it has one")
	key.map_tips = false
	# V-2206: Build Cottage before the first visit to the farm (no blueprint yet): the guide has no line, the map's stands in.
	var unvisited := ParcelFarm.normalize(ParcelFarm.empty_state())
	var bare: Control = PhoneKey.new()
	root.add_child(bare)
	bare.show_save(PARCEL, unvisited, now)
	_check(Tasks.current(unvisited, now) == "build" and Guide.step(unvisited, now).is_empty(), "no blueprint yet: Build Cottage, no guide line")
	_check(PhoneKey.HOME_TIP == (load("res://scenes/dynamic_farm/dynamic_farm_map.gd") as GDScript).get_script_constant_map().PICK_HOME,
		"the stand-in is the map's own line")
	for on_map in [true, false]:
		bare.map_tips = on_map
		_check(bare.tip_line() == PhoneKey.HOME_TIP, "%s: the map's line stands in" % ("on the map" if on_map else "in a space"))
	bare.open_phone()
	bare.phone.task_pressed.emit("build")
	await process_frame
	_check(not bare.phone_open() and bare.tip_layer().current_text() == PhoneKey.HOME_TIP, "the current row: the phone closes, the map's line shows")
	bare.home_tip = ""
	_check(bare.tip_line().is_empty(), "with no stand-in (the cottage, on the farm's ground) no line")
	bare.queue_free()
	key.place_tip(120.0)
	key.show_tip()
	await create_timer(0.3).timeout
	_check(tip.label().is_visible_in_tree() and tip.label().get_global_rect().position.y >= 120.0, "the tip's pill under the top bar's edge")
	# Hidden, or Back: the phone closes.
	key.open_phone()
	_check(key.phone_open(), "opens again")
	key.visible = false
	_check(not key.phone_open(), "a hidden key closes its phone")
	key.visible = true
	key.open_phone()
	_check(key.close_phone() and not key.close_phone(), "Back: closes it once, then nothing to close")
	# The save the map hands a space keeps the server's clock (save_arg / show_arg), and none keeps none.
	var arg := PhoneKey.save_arg("p-home", farm, int(Time.get_unix_time_from_system() * 1000.0) + 90000)
	var away: Control = PhoneKey.new()
	root.add_child(away)
	away.show_arg({})
	_check(away.farm.is_empty() and not away.button.visible, "nothing handed in: no button")
	away.show_arg(arg)
	_check(away.block_id == "p-home" and away.farm == farm and absf(away.server_now() - (int(Time.get_unix_time_from_system() * 1000.0) + 90000)) < 1000,
		"handed in: the parcel, the save and the server's clock")
	away.queue_free()
	key.queue_free()
	await process_frame

# ---------------------------------------------------------------- 2. Washington Square, the pizzeria

func _store() -> RefCounted:
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0 + Time.get_ticks_msec()
	return store

func _square(router: Router) -> void:
	var store := _store()
	var farm := _farm()
	store._save(farm, 3)
	var room: Node3D = (load("res://scenes/dynamic_farm/parcel_outpost.tscn") as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json"),
		PhoneKey.ARG: PhoneKey.save_arg(PARCEL, farm, T0)})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	var key: Control = room.phone_key
	_check(key != null and key.get_parent() == room._hud_root and key.get_index() > room._top.get_index()
		and key.get_index() < room._town_root.get_index(), "Washington Square: the key in the room's HUD, over the top bar, under the greetings")
	_check(key.button.visible and key.farm == farm and key.block_id == PARCEL, "on the save the map handed in")
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(key.size)), "at the farm's place (D-1630 frame 5)")
	room.open_town("market")
	await process_frame
	await process_frame
	_check(is_instance_valid(room.town) and not key.is_visible_in_tree(), "a greeting takes it away")
	_check(await _until(func() -> bool: return not room.town.busy, 10.0), "the greeting read the save")
	var coins: int = int(room.town.farm.get("coins", 0))
	room.town.close()
	await process_frame
	await process_frame
	_check(key.is_visible_in_tree() and key.farm.get("coins") == coins and not key.farm.is_empty(), "closed: back, on the greeting's save")
	key.open_phone()
	# SEN-C-643: the phone open, the keyboard stops at it as a finger at its scrim: WASD walks no one, Enter opens no chat.
	var from: Vector3 = room.actor.position
	Keys.push(root, KEY_D, true)
	for i in 12: await process_frame
	var held_walking: bool = room.keys.walking()
	Keys.push(root, KEY_D, false)
	Keys.tap(root, KEY_ENTER)
	await process_frame
	_check(key.phone_open() and not room.keys_reach_room() and not held_walking and room.actor.position.distance_to(from) < 0.01,
		"the phone open: D walks no one (%.2f m), Enter's chat stays shut" % room.actor.position.distance_to(from))
	_check(room.is_back_navigation_locked() and not key.phone_open() and room.is_inside_tree() and router.pops == 0,
		"Back closes the phone first, the room stays")
	from = room.actor.position
	Keys.push(root, KEY_D, true)
	for i in 12: await process_frame
	Keys.push(root, KEY_D, false)
	await process_frame
	_check(room.keys_reach_room() and room.actor.position.distance_to(from) > 0.2,
		"closed: D walks the player again (%.2f m)" % room.actor.position.distance_to(from))
	room.leave()
	await _until(func() -> bool: return router.pops > 0, 20.0)
	# The pizzeria: no key (the owner's answer on SEN-C-591#4 left it out), whatever it is handed.
	var pizzeria: Node3D = (load("res://scenes/dynamic_farm/parcel_pizzeria.tscn") as PackedScene).instantiate()
	pizzeria.setup({"store": store, "parcel_id": PARCEL, PhoneKey.ARG: PhoneKey.save_arg(PARCEL, farm, T0)})
	router.stack.append(pizzeria)
	root.add_child(pizzeria)
	for i in 6: await process_frame
	_check(pizzeria.phone_key == null and pizzeria.find_children("PhoneKey", "", true, false).is_empty(), "the pizzeria: no phone button")
	router.stack.erase(pizzeria)
	pizzeria.queue_free()
	await process_frame

# ---------------------------------------------------------------- 3. the pier

func _pier(router: Router) -> void:
	var store := _store()
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"bait_worm": 2},
		"welcomed_at": T0 - 86400000, "coins": 40, "level": 2}), 3)   # SEN-C-754 (R6): Fishing opens at farm Lv2
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	pier.kit_mark_path = DIR.path_join("kit.json")
	router.stack.append(pier)
	root.add_child(pier)
	pier.panel.auto_play = false
	_check(await _until(func() -> bool: return not (pier.farm.is_empty() or pier.busy or pier._reading), 60.0), "the pier read the save")
	await process_frame
	var key: Control = pier.phone_key
	var layer: CanvasLayer = pier.phone_layer
	_check(key != null and key.get_parent() == layer and layer.layer > pier.panel.layer and layer.layer < 120,
		"the pier: the key on its own layer (%d) over the fishing panel's (%d), under the loading layer" % [layer.layer, pier.panel.layer])
	_check(key.button.visible and key.farm == pier.farm, "on the pier's own read of the save")
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(key.size)), "at the farm's place (D-1630 frame 3)")
	_check(pier.panel.gauge_right == PhoneKey.COLUMN_W, "the reel gauge keeps clear of the key's column")
	# A line out: the Hook key at the foot's centre, the key right of and above it.
	var water := _water(pier)
	_check(water.is_finite() and pier.tap_scene(pier.cam.unproject_position(water)), "a tap on the water is taken")
	_check(await _until(func() -> bool: return pier.panel.visible and pier.panel.phase in ["waiting", "hook"], 45.0),
		"walked to the edge, the line is out (%s)" % pier.panel.phase)
	await process_frame
	var hook: Button = pier.panel._primary
	var hook_rect: Rect2 = hook.get_global_rect()
	var key_rect: Rect2 = key.button.get_global_rect()
	_check(hook.is_visible_in_tree() and key.button.is_visible_in_tree() and key_rect.end.y < hook_rect.position.y
		and key_rect.position.x > hook_rect.end.x, "the Hook key in its place, the phone key right of and above it (D-1630 frame 4)")
	var presses := [0]
	hook.pressed.connect(func(): presses[0] += 1)
	await _tap(key_rect.get_center())
	_check(key.phone_open(), "a tap on the key over the panel's input shield opens the phone with the line out")
	key.close_phone()
	# The bite (the account's first: a sure one, its hook window open until the Hook, C-252): the Hook key takes taps.
	_check(await _until(func() -> bool: return pier.panel.phase == "hook" and not hook.disabled, 60.0),
		"a fish bites: Hook (%s)" % pier.panel.phase)
	await create_timer(0.3).timeout
	key.open_phone()
	await process_frame
	await _tap(hook.get_global_rect().get_center())
	_check(presses[0] == 0 and pier.panel.phase == "hook", "a tap on the Hook key under the open phone does not reach it (V-2141 ①)")
	_check(not key.phone_open(), "the phone's scrim took it: the phone closes")
	key.open_phone()
	await process_frame
	# SEN-C-643: the phone open, Space and E press nothing (no hook), Enter opens no chat.
	for code in [KEY_SPACE, KEY_E]:
		Keys.push(root, code, true)
		var held: bool = pier.panel._key_down
		Keys.push(root, code, false)
		await process_frame
		_check(not held and presses[0] == 0 and pier.panel.phase == "hook" and key.phone_open(),
			"the phone open: %s does not press the Hook key" % OS.get_keycode_string(code))
	Keys.tap(root, KEY_ENTER)
	_check(not pier.keys_reach_pier() and key.phone_open(), "the phone open: Enter's chat stays shut")
	_check(pier.is_back_navigation_locked() and not key.phone_open() and pier.panel.visible and pier.panel.phase == "hook" and presses[0] == 0,
		"Back closes the phone first; the line stays out, the fish on")
	_check(pier.keys_reach_pier(), "closed: Space, E and Enter reach the pier again")
	await process_frame
	await _tap(hook.get_global_rect().get_center())
	_check(presses[0] == 1, "with the phone closed the same tap hooks")
	# V-2141 ②: the float by the right edge, the gauge's right edge at most the screen's less 60.
	var width: float = pier.get_viewport().get_visible_rect().size.x
	var gauge: Control = pier.panel._gauge
	for player in [Rect2(), Rect2(40, 300, 60, 120)]:
		pier.panel.player_rect = player
		pier.panel.anchor_gauge(Vector2(width - 6.0, 260.0))
		_check(gauge.get_global_rect().end.x <= width - 60.0 + 0.5,
			"the float at the right edge (%s): the gauge ends at %.0f, at most %.0f" % ["no player box" if not player.has_area() else "a player box", gauge.get_global_rect().end.x, width - 60.0])
	pier.panel.anchor_gauge(Vector2(width * 0.5, 260.0))
	_check(gauge.get_global_rect().end.x <= width - 60.0 + 0.5, "the float mid-screen: the gauge by it as before")
	pier.panel.close()
	await _until(func() -> bool: return not pier.panel.visible, 10.0)
	# SEN-C-643: the line in, the phone open: the walk keys walk no one; closed, they walk again.
	for open in [true, false]:
		if open: key.open_phone()
		await process_frame
		var walking := false
		var moved := 0.0
		for code in [KEY_W, KEY_A, KEY_S, KEY_D]:
			var from: Vector3 = pier.actor.position
			Keys.push(root, code, true)
			for i in 8: await process_frame
			walking = walking or pier.keys.walking()
			Keys.push(root, code, false)
			await process_frame
			moved += pier.actor.position.distance_to(from)
		if open:
			_check(key.phone_open() and not pier.keys_reach_world() and not walking and moved < 0.01,
				"the phone open: WASD walks no one (%.2f m)" % moved)
			var pops := router.pops
			_check(pier.is_back_navigation_locked() and not key.phone_open() and router.pops == pops and pier.is_inside_tree(),
				"Back closes the phone, the pier stays")
		else:
			_check(pier.keys_reach_world() and walking and moved > 0.05, "closed: WASD walks the player again (%.2f m)" % moved)
	# The safety layer's drawers and cards, and a page over the pier, take it away.
	pier.safety = OpenSafety.new()
	pier._refresh_phone()
	_check(not key.visible, "a drawer or card of the safety layer open: no key (as the bait chip)")
	pier.safety = null
	pier._refresh_phone()
	_check(key.visible, "closed: the key again")
	pier.suspend()
	_check(not layer.visible, "a page over the pier: no key")
	pier.resume()
	_check(layer.visible and key.button.is_visible_in_tree(), "back: the key again")
	router.stack.erase(pier)
	await _until(func() -> bool: return not pier.busy, 10.0)
	pier.queue_free()
	await process_frame

class OpenSafety extends RefCounted:
	func is_open() -> bool: return true
	func back() -> bool: return false
	func close() -> void: pass
	func pick(_at: Vector2) -> bool: return false

## A water point by the middle of the fishing edge (as test_parcel_pier's _two_spots).
func _water(pier: Node3D) -> Vector3:
	var edge: PackedVector2Array = pier.fish_edge
	for i in range(edge.size() / 2, edge.size() - 1):
		var along: Vector2 = (edge[i + 1] - edge[i]).normalized()
		var at: Vector2 = (edge[i] + edge[i + 1]) * 0.5
		for side in [1.0, -1.0]:
			var w: Vector2 = at + Vector2(-along.y, along.x) * float(side) * 3.0
			if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon):
				return Vector3(w.x, pier.water_y, w.y)
	return Vector3.INF

# ---------------------------------------------------------------- 4. the cottage

func _cottage(router: Router) -> void:
	var store := _store()
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = T0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	farm.bag = {"crop_carrot": 4, "wild_herb": 3}
	farm.energy = {"value": 120, "at": T0, "rested_on": null}
	farm.level = 3   # SEN-C-754 (R6): Cooking opens at farm Lv3
	store._save(farm, 5)
	var room: Node3D = (load("res://scenes/dynamic_farm/parcel_cottage.tscn") as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": farm, "farm_version": 5, "clock_offset": T0 - int(Time.get_unix_time_from_system() * 1000.0)})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	var key: Control = room.phone_key
	var size: Vector2 = key.size
	_check(key != null and key.get_parent() == room._ui and key.button.visible and key.farm == room.farm,
		"the cottage: the key in the room's HUD on the save the farm handed in")
	var bag_rect: Rect2 = room._bar.get_global_rect()
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(size)) and key.button.get_global_rect().end.y < bag_rect.position.y,
		"at the farm's place, over the Bag (D-1630 frame 7)")
	room.kitchen.open()
	for i in 3: await process_frame
	var drawer: Control = room.kitchen.drawer
	var drawer_top: float = size.y - float(drawer.height) - float(drawer.safe_bottom)
	var glass: Rect2 = key.button.get_global_rect().grow(-PhoneKey.INSET)
	_check(is_instance_valid(drawer) and key.button.is_visible_in_tree() and absf(glass.end.y - (drawer_top - 8.0)) < 0.5,
		"the kitchen's drawer up: the glass 8 over its top (D-1630 frame 8; %.0f over %.0f)" % [glass.end.y, drawer_top])
	_check(not glass.intersects(room.kitchen.card.get_global_rect()), "clear of the pot card")
	# V-2206: the phone opened over the drawer and the dish card, its tabs taking the taps; closed, the key under them again.
	var picks := [0]
	drawer.selection_changed.connect(func(): picks[0] += 1)
	var kitchen_layer: Control = drawer.get_parent()
	var home_index := key.get_index()
	_check(home_index < kitchen_layer.get_index(), "the kitchen's layer over the key")
	await _tap(key.button.get_global_rect().get_center())
	await create_timer(0.5).timeout
	var phone: Control = key.phone
	_check(phone != null and key.get_index() > kitchen_layer.get_index() and key.get_index() < room._toast.get_index(),
		"the drawer up, a tap on the key: the phone over the drawer and the dish card, under the toast")
	for tab in [2, 1, 0]:
		var tab_rect: Rect2 = phone.tab(tab).get_global_rect()
		await _tap(tab_rect.get_center())
		await create_timer(0.2).timeout
		_check(key.phone_open() and phone.selected == tab and picks[0] == 0,
			"tab %d tapped over the drawer: the phone on it, still open, nothing picked in the drawer" % tab)
	await _tap(Vector2(size.x * 0.25, size.y - 60.0))
	await create_timer(0.5).timeout
	_check(not key.phone_open() and picks[0] == 0, "a tap on the drawer under the scrim closes the phone, nothing picked")
	_check(key.get_index() == home_index and key.get_index() < kitchen_layer.get_index(), "closed: the key back under the kitchen's layer")
	room.kitchen.close()
	for i in 2: await process_frame
	_check(key.button.get_global_rect().is_equal_approx(_farm_rect(size)), "the drawer folded away: back at the farm's height (V-2141 ③)")
	key.open_phone()
	var pops := router.pops
	_check(key.phone_open() and room.is_back_navigation_locked() and not key.phone_open() and router.pops == pops and room.is_inside_tree(),
		"Back closes the phone first, the room stays")
	room.open_bag()
	await process_frame
	_check(room._bag != null and room._bag.get_parent() == key.get_parent() and room._bag.get_index() > key.get_index(),
		"the bag opens over the key, as over the room's controls")
	room.close_bag()
	router.stack.erase(room)
	room.queue_free()
	await process_frame
