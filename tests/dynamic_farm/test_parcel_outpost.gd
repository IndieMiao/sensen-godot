extends SceneTree
## C-115: the dynamic farm's 3D space (parcel_outpost.tscn), farm-dev's Travel Post room run without the
## P0 runtime, with Jasmine (Market) and Scott (Carpenter). Headless, on the local stand-in for the parcel save: the
## cast and prompts, a tap walks to the keeper and opens her greeting, a sale and the coop blueprint go through the
## save, the Request Board opens its drawer (C-191), the door returns to the map (AppRouter pops the room), and no P0
## runtime, session or online room starts. C-604: D walks the player and its release stops them; Enter with no room
## joined opens nothing; with a greeting open W walks no one; Esc closes the board as Android Back.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const PhoneKey = preload("res://scenes/dynamic_farm/phone_key.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const Keys = preload("res://tests/dynamic_farm/keys_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const T0 := 1795392000000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_outpost_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
var checks := 0
var failures := 0

## The router as the map uses it: the room is its top instance and pops itself.
class Router extends Node:
	var stack: Array = []
	var pops := 0
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		pops += 1
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()
	## C-604: Esc is Android Back: the top room closes a layer first (AppRouter.handle_back).
	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_GO_BACK_REQUEST and top_instance() != null: top_instance().is_back_navigation_locked()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_clean()
	ParcelCoins.forget()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 2}, "welcomed_at": T0, "level": 3}), 3)   # SEN-C-776: Scott gives the barn's blueprint from Lv3
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	# The save the map hands in for the phone button (SEN-C-598), as on the way in from the map.
	room.setup({"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json"),
		PhoneKey.ARG: PhoneKey.save_arg(PARCEL, store.read().farm, T0)})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	_check(not room.use_runtime and room.rt == null, "the room runs without the P0 runtime")
	_check(room.place_name == "Washington Square Travel Post" and room.layout_path.ends_with("post_office/layout.json"),
		"farm-dev's Travel Post kit, named after the map's Washington Square pin (C-115#30)")
	_check(room.npcs.has("npc_keeper") and room.npcs.npc_keeper.name == "Jasmine" and room.npcs.has("npc_sam")
		and room.npcs.npc_sam.name == "Scott" and room.npcs.size() == 2, "Jasmine at the counter, Scott where Sam stands, nobody else")
	var taps := Array(room._tappable())
	taps.sort()
	_check(taps == ["exit", "npc_keeper", "npc_sam", "seat_stool_1", "use_counter", "use_fee_board"],
		"only the keeper, her counter, Scott, the Request Board (C-191), the stool (C-328) and the door take taps (%s)" % [taps])
	var board_mark: Dictionary = room._marker("use_fee_board", {})
	_check(board_mark.kind == "facility" and board_mark.name == "Request Board", "the board is a facility named Request Board (LOCK-07 v2)")
	var hud: Node = room.get_node_or_null("RoomHud")
	_check(hud != null and hud.find_child("TopBar", true, false) != null, "the room has its own top bar")
	# SEN-C-623 (design SEN-C-622 图 3, owner SEN-Q-971): the farm's coins capsule hangs under the top bar at the right, its
	# right edge 8 from the screen's, its top 4 under the bar's lowest key; the bar's keys and their order are as they were.
	var top: Control = hud.find_child("TopBar", true, false)
	_check(await _wait_for(func(): return room.coins != null and room.coins.visible), "the coins capsule shows on the way in")
	if room.coins != null:
		var coin_rect: Rect2 = room.coins.get_global_rect()
		var bar_rect: Rect2 = top.get_global_rect()
		var screen_w: float = room.get_viewport().get_visible_rect().size.x
		_check(room.coins.label.text == "0" and room.coins.get_parent() != top, "it reads the save's coins (0), off the bar's row (%s)" % room.coins.label.text)
		_check(is_equal_approx(coin_rect.end.x, screen_w - 8.0) and is_equal_approx(coin_rect.position.y, bar_rect.end.y + 4.0)
			and is_equal_approx(coin_rect.size.y, 32.0), "under the bar at the right: %s (bar %s)" % [coin_rect, bar_rect])
		_check(is_equal_approx(coin_rect.size.x, room.coins.get_combined_minimum_size().x) and coin_rect.position.x > screen_w * 0.5,
			"… as small as its contents, not stretched across the row: %s (screen %s)" % [coin_rect, screen_w])
		# SEN-C-623 × SEN-C-598: the coins capsule (under the bar at the right) and the phone button (bottom right) both show, apart.
		_check(room.phone_key != null and room.phone_key.button.is_visible_in_tree() and room.coins.is_visible_in_tree()
			and not room.phone_key.button.get_global_rect().intersects(coin_rect), "the coins and the phone button both show, apart (coins %s, phone %s)"
			% [coin_rect, room.phone_key.button.get_global_rect() if room.phone_key != null else Rect2()])
		# SEN-C-661: the phone key's tip (a task row's line) is a pill under the coins capsule, not over it on the second row.
		if room.phone_key != null:
			var tip: ToastLayer = room.phone_key.tip_layer()
			tip.show_toast("Head back to the map and tap Washington Square for a coop blueprint.", ToastLayer.Severity.INFO)
			var tip_pill: Control = tip._panel
			var under := func() -> bool: return tip_pill.is_visible_in_tree() and is_equal_approx(tip_pill.get_global_rect().position.y, coin_rect.end.y + ToastLayer.PILL_GAP)
			_check(await _wait_for(under) and not tip_pill.get_global_rect().intersects(coin_rect) and not tip_pill.get_global_rect().intersects(bar_rect),
				"SEN-C-661: the phone tip's pill %s under the coins capsule %s and the bar" % [tip_pill.get_global_rect(), coin_rect])
			tip.dismiss()
		_check(top.get_children().map(func(c): return str(c.name)) == ["Back", "PlaceRow"], "the bar keeps its keys and order (%s)"
			% [top.get_children().map(func(c): return str(c.name))])
	var tags: Array = hud.find_children("Tag_*", "", true, false)
	var names := tags.map(func(t): return t.text)
	names.sort()
	_check(names == ["Jasmine", "Scott"], "the two names ride over their heads (%s)" % [names])
	_check(hud.find_child("Icon_exit", true, false) != null or hud.find_child("Strip_exit", true, false) != null, "the door has its Map prompt")
	_check(room._marker("exit", {}).name == "Map", "the door leads to the Map")
	# C-604: the keyboard.
	var from: Vector3 = room.actor.position
	Keys.push(root, KEY_D, true)
	for i in 12: await process_frame
	Keys.push(root, KEY_D, false)
	var walked: float = room.actor.position.distance_to(from)
	await process_frame
	from = room.actor.position
	for i in 3: await process_frame
	_check(walked > 0.2 and room.actor.position.distance_to(from) < 0.01, "D walks the player (%.2f m) and its release stops them" % walked)
	Keys.tap(root, KEY_ENTER)
	await process_frame
	_check(room.safety == null and not is_instance_valid(room.town), "Enter with no room joined opens nothing")
	# A tap on Jasmine: the player walks to the counter and her greeting opens.
	var at: Vector2 = room.cam.unproject_position(room.anchor("npc_keeper").global_position + Vector3(0, 1.0, 0))
	_check(room.tap_scene(at), "a tap on Jasmine is taken")
	var deadline := Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	_check(is_instance_valid(room.town) and room.town.who == "market", "walking up to Jasmine opens her greeting")
	if is_instance_valid(room.town):
		deadline = Time.get_ticks_msec() + 10000
		while room.town.busy and Time.get_ticks_msec() < deadline: await process_frame
		_check(room.town.card.title == "Market · Jasmine" and room.town.keys.has("trade"), "her greeting has Trade")
		_check(not room.tap_scene(room.cam.unproject_position(room.anchor("npc_sam").global_position)), "taps wait while she talks")
		_check(tags.all(func(t): return not t.visible), "the prompts step aside under the greeting")
		from = room.actor.position
		Keys.push(root, KEY_W, true)
		for i in 6: await process_frame
		Keys.push(root, KEY_W, false)
		_check(room.actor.position.distance_to(from) < 0.01, "with her greeting open W walks no one")
		var sold: Dictionary = await room.town.sell("crop_carrot", 1)
		_check(sold.get("ok", false) and store.read().farm.coins == 12 and store.read().farm.sales == 1, "a sale goes through the parcel save")
		room.is_back_navigation_locked()   # Back closes the greeting, not the room
		await process_frame
		_check(not is_instance_valid(room.town) and room.is_inside_tree() and room.farm.get("coins") == 12,
			"Back closes the greeting; the room keeps the save it saw")
		_check(room.coins != null and await _wait_for(func(): return room.coins.label.text == "12"),
			"the sale's coins show in the capsule at once (SEN-C-623)")
	# Scott: the barn's blueprint, free at Lv3 and kept for good (SEN-C-776; no first-sale coop blueprint any more).
	room.walk_to("npc_sam")
	deadline = Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	_check(is_instance_valid(room.town) and room.town.who == "carpenter", "walking up to Scott opens his greeting")
	if is_instance_valid(room.town):
		deadline = Time.get_ticks_msec() + 10000
		while room.town.busy and Time.get_ticks_msec() < deadline: await process_frame
		_check(room.town.keys.has("take_barn") and room.town.keys.take_barn.reason == "", "at Lv3 Scott offers the barn's blueprint")
		await room.town.claim_blueprint("barn")
		_check(store.read().farm.blueprints_claimed.has("barn") and not store.read().farm.bag.has("blueprint_barn"),
			"the barn's blueprint is kept in the parcel's save, not as a bag item")
		room.town.close()
		await process_frame
	# C-191: the Request Board on the left wall: walking up to it opens the board drawer, no greeting; Back closes it.
	room.walk_to("use_fee_board")
	deadline = Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	_check(is_instance_valid(room.town) and room.town.who == "board", "walking up to the board opens it")
	if is_instance_valid(room.town):
		deadline = Time.get_ticks_msec() + 10000
		while room.town.busy and Time.get_ticks_msec() < deadline: await process_frame
		_check(room.town.card == null and room.town.board != null and room.town.board.cards.size() == 2,
			"the board drawer lists its two requests, no greeting")
		Keys.tap(root, KEY_ESCAPE)
		await process_frame
		_check(not is_instance_valid(room.town) and room.is_inside_tree() and router.pops == 0, "Back (Esc) closes the board; the room stays")
	_check(_no_p0_runtime(), "no P0 runtime, session or online room was started")
	# The door: walking out pops the room.
	var left := [false]
	room.left.connect(func(): left[0] = true)
	room.walk_to("exit")
	deadline = Time.get_ticks_msec() + 20000
	while router.pops == 0 and Time.get_ticks_msec() < deadline: await process_frame
	_check(left[0] and router.pops == 1, "walking out through the door returns to the map")
	await process_frame
	RouterFixture.restore(root, router, real_router)
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_OUTPOST checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _wait_for(cond: Callable, secs := 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() > deadline: return false
		await process_frame
	return true

func _no_p0_runtime() -> bool:
	for n in root.find_children("*", "", true, false):
		var script: Script = n.get_script()
		if script != null and script.resource_path in ["res://modules/p0/p0_runtime.gd", "res://modules/p0/p0_online.gd"]: return false
	return true

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
