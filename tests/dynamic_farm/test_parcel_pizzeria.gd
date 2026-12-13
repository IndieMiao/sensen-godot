extends SceneTree
## C-438: the North Beach Pizzeria (parcel_pizzeria.tscn), SEN-C-436's room run as the Washington Square room is, without
## the P0 runtime. Headless, on the local stand-in for the parcel save: SEN-C-436's art and the pizzaiolo, the walk grid
## from its colliders, the prompts, a tap walks to the order point and opens his greeting (LOCK-16 增补 Q-698: the same
## NPC card, one primary key `Work`, no counter), Work closes it and asks for the shift, Back closes the greeting first,
## the door returns to the map (AppRouter pops the room), and no P0 runtime, session or online room starts; the
## Washington Square room keeps its stool.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_pizzeria.tscn"
const OUTPOST := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const T0 := 1795392000000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_pizzeria_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
## Loaded once the autoloads are up (its portraits need Avatar).
var Greeting: GDScript
var checks := 0
var failures := 0

## The router as the map uses it: the room is its top instance and pops itself.
class Router extends Node:
	var stack: Array = []
	var pops := 0
	var opened: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		pops += 1
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()
	var args: Array = []
	func open_instance(path: String, a := {}) -> void:
		opened.append(path)
		args.append(a)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	Greeting = load("res://scenes/dynamic_farm/pizzeria_greeting.gd")
	_clean()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": T0, "level": 2}), 3)
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	_check(not room.use_runtime and room.rt == null, "the room runs without the P0 runtime")
	_check(room.place_name == "North Beach Pizzeria" and room.art != null and room.art.name == "NorthBeachPizzeria",
		"SEN-C-436's pizzeria, named after the map's pin")
	_check(room.art.get_node_or_null("BrickOven") != null and room.art.get_node_or_null("OrderCounter") != null,
		"the merged art: the brick oven and the order counter")
	_check(room.environment.tonemap_mode == Environment.TONE_MAPPER_LINEAR
		and room.environment.background_color.is_equal_approx(Color("C4D0BF")), "the art's signed view: linear, its background")
	_check(room.npcs.size() == 1 and room.npcs.has("npc_keeper") and room.npcs.npc_keeper.root == room.art.get_node("Shopkeeper")
		and room.npcs.npc_keeper.name == Greeting.NAME, "the art's pizzaiolo is the keeper, nobody else")
	var taps := Array(room._tappable())
	taps.sort()
	_check(taps == ["exit", "npc_keeper", "use_counter"], "only the pizzaiolo, his counter and the door take taps (%s)" % [taps])
	var spawn: Vector3 = room.actor.position
	_check(absf(spawn.x - room.anchor("spawn").global_position.x) < 0.3 and absf(spawn.z - room.anchor("spawn").global_position.z) < 0.3,
		"the player comes in at the art's spawn (%s)" % [spawn])
	var order: Vector3 = room.anchor("stand_keeper").global_position
	_check(room.reachable(order).distance_to(Vector3(order.x, room.floor_y, order.z)) < 0.3, "the order point is on the walk grid")
	var hud: Node = room.get_node_or_null("RoomHud")
	_check(hud != null and hud.find_child("TopBar", true, false) != null, "the room has its own top bar")
	_check(room.coins == null and hud.find_child("Coins", true, false) == null,
		"no coins capsule in the pizzeria (SEN-C-623: SEN-Q-971 names six spaces, not this one)")
	var chip: Node = hud.find_child("Place", true, false) if hud != null else null
	_check(chip != null and chip.text == "North Beach Pizzeria" and chip.detail == "San Francisco", "the place over the city")
	var tags: Array = hud.find_children("Tag_*", "", true, false)
	_check(tags.size() == 1 and tags[0].text == Greeting.NAME, "his name rides over his head")
	_check(room._marker("exit", {}).name == "Map", "the door leads to the Map")
	_check(hud.find_child("People", true, false) == null or not hud.find_child("People", true, false).visible,
		"no people pill: the pizzeria has no shared room yet")
	# A tap on the pizzaiolo: the player walks to the order point and his greeting opens.
	var at: Vector2 = room.cam.unproject_position(room.anchor("npc_keeper").global_position + Vector3(0, 1.0, 0))
	_check(room.tap_scene(at), "a tap on the pizzaiolo is taken")
	var deadline := Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	_check(is_instance_valid(room.town) and room.town.who == Greeting.WHO, "walking up to him opens his greeting")
	_check(room.actor.position.distance_to(Vector3(order.x, room.actor.position.y, order.z)) < 0.5, "the player stands at the order point")
	if is_instance_valid(room.town):
		var card: UiNpcCard = room.town.card
		_check(card != null and card.title == Greeting.header() and card.line == Greeting.LINES.hello, "the greeting card, his line")
		_check(room.town.keys.size() == 2 and room.town.keys.work.text == "Work"
			and room.town.keys.work.kind == UiCommandButton.Kind.PRIMARY, "one primary key, Work (LOCK-16, Q-698)")
		var buttons: Array = card.content.find_children("*", "UiCommandButton", true, false)
		_check(buttons.size() == 2 and buttons[0] == room.town.keys.work and buttons[1] == room.town.keys.short
			and room.town.keys.short.text == Greeting.LINES.short and room.town.keys.short.kind == UiCommandButton.Kind.SECONDARY,
			"SEN-C-774 (LOCK-16 复议 SEN-Q-1231): under Work one secondary key, Short shift; no Trade, no other key")
		_check(not room.tap_scene(room.cam.unproject_position(room.anchor("exit").global_position)), "taps wait while he talks")
		await process_frame
		_check(tags.all(func(t): return not t.visible) and room._marker("npc_keeper", {}).get("talking", false),
			"the prompts step aside under the greeting; he is the one talking")
		room.is_back_navigation_locked()   # Back closes the greeting, not the room
		for i in 3: await process_frame
		_check(not is_instance_valid(room.town) and room.is_inside_tree() and router.pops == 0, "Back closes the greeting; the room stays")
	# The counter opens the same greeting; Work closes it and asks for the shift.
	var asked := [0]
	room.work_requested.connect(func(): asked[0] += 1)
	room.walk_to("use_counter")
	deadline = Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	_check(is_instance_valid(room.town) and room.town.who == Greeting.WHO, "a tap on the counter opens his greeting too")
	if is_instance_valid(room.town):
		room.town.keys.work.activated.emit()
		for i in 3: await process_frame
		_check(asked[0] == 1 and not is_instance_valid(room.town) and room.is_inside_tree(), "Work closes the card and asks for the shift")
		_check(router.opened == ([room.WORK_SCENE] if ResourceLoader.exists(room.WORK_SCENE) else []),
			"the shift page opens over the room once SEN-C-439 has made it (%s)" % [router.opened])
		_check(router.args.size() == 1 and not router.args[0].has("short"), "SEN-C-774: Work opens the page for a full shift")
	# SEN-C-774: Short shift closes the card too and opens the same page, short.
	room.walk_to("use_counter")
	deadline = Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	if is_instance_valid(room.town):
		room.town.keys.short.activated.emit()
		for i in 3: await process_frame
		_check(asked[0] == 2 and not is_instance_valid(room.town) and router.args.size() == 2 and router.args[1].get("short", false) == true
			and router.opened.size() == 2 and router.opened[1] == room.WORK_SCENE,
			"SEN-C-774: Short shift closes the card and opens the shift page with short (%s)" % [router.args])
	else:
		_check(false, "SEN-C-774: the counter opens his greeting again")
	_check(_no_p0_runtime(), "no P0 runtime, session or online room was started")
	# SEN-C-781: no shop look on a save with only the two recipes known from the start; earned ones stand in the room as
	# placeholders, taken away when no longer earned.
	var looks: Node = room.art.get_node_or_null("Looks")
	_check(looks == null or looks.get_child_count() == 0, "a new save: no shop looks in the room")
	room.place_looks(["neon_sign", "patio"])
	looks = room.art.get_node_or_null("Looks")
	_check(looks != null and looks.has_node("neon_sign") and looks.has_node("patio") and looks.get_node("patio").get_child_count() == 2,
		"the neon sign and the patio's two seats stand in the room")
	room.place_looks(["neon_sign"])
	await process_frame
	_check(looks.get_child_count() == 1 and looks.has_node("neon_sign"), "a look no longer earned is taken away")
	# The door: walking out pops the room.
	var left := [false]
	room.left.connect(func(): left[0] = true)
	room.walk_to("exit")
	deadline = Time.get_ticks_msec() + 20000
	while router.pops == 0 and Time.get_ticks_msec() < deadline: await process_frame
	_check(left[0] and router.pops == 1, "walking out through the door returns to the map")
	await process_frame
	# The Washington Square room is unchanged by the pizzeria's: its stool is still a seat.
	var post: Node3D = (load(OUTPOST) as PackedScene).instantiate()
	post.setup({"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json")})
	router.stack.append(post)
	root.add_child(post)
	for i in 3: await process_frame
	_check(post.anchor("seat_stool_1") != null and Array(post._tappable()).has("seat_stool_1"), "the post's stool is still a seat")
	post.queue_free()
	await process_frame
	RouterFixture.restore(root, router, real_router)
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_PIZZERIA checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _no_p0_runtime() -> bool:
	for n in root.find_children("*", "", true, false):
		var script: Script = n.get_script()
		if script != null and script.resource_path in ["res://modules/p0/p0_runtime.gd", "res://modules/p0/p0_online.gd"]: return false
	return true

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
