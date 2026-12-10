extends SceneTree
## SEN-C-687 review pictures on a desktop (not device evidence): the screens whose green keys change with the dynamic
## farm's scheme C primary (owner SEN-Q-1076 "改为方案C"), each as it stands and with its green key held down — the NPC
## greeting card's action bar (Jasmine, Washington Square room), Build (a cottage's placement on the local stand-in save),
## the Requests page's Accept, the private chat's send key (a message typed) and the report drawer (a reason chosen,
## its check boxes and Submit report). `df` turns the dynamic farm's palette on as the map does; `p0` keeps P0's (the
## same screens before the change, for comparison). Scripted state on stand-ins (no server, no keyboard on a desktop).
##   xvfb-run -a godot --path <project> --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/dynamic_farm/primary_c687_shots.gd -- <new empty dir> <df|p0> <farm.json>
## <farm.json>: a parcel fixture, e.g. tests/dynamic_farm/fixtures/r4/p-3139010.json. Writes <dir>/<mode>_<n>_<name>.png
## and prints C687_SHOT lines; a held key that does not draw pressed is said in the line.
# Loaded once the autoloads are up (_run): a preload here compiles them before Localization / Avatar exist.
var Friends: GDScript
var FriendsApi: GDScript
var DmsApi: GDScript
var Link: GDScript
var ChatPage: GDScript
var FriendsPage: GDScript
var ParcelFarm: GDScript
var LocalStore: GDScript
const FARM_SCENE := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const DIR := "user://c687_primary_shots"
const MIA := "aaaa1111aaaa1111"

class FakeAccount extends RefCounted:
	func signed_in() -> bool: return true
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	var account := FakeAccount.new()
	var client = null
class Terms extends RefCounted:
	func ensure(_layer: Control) -> bool: return true
	func refused() -> void: pass

var out := ""
var mode := "df"
var farm_json := ""
var n := 0
var history: Array = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 3 or not args[1] in ["df", "p0"]:
		push_error("usage: -- <new empty dir> <df|p0> <farm.json>")
		quit(2)
		return
	out = args[0]
	mode = args[1]
	farm_json = args[2]
	Friends = load("res://modules/dynamic_farm/parcel_friends.gd")
	FriendsApi = load("res://modules/dynamic_farm/parcel_friends_api.gd")
	DmsApi = load("res://modules/dynamic_farm/parcel_dms_api.gd")
	Link = load("res://modules/dynamic_farm/parcel_social_link.gd")
	ChatPage = load("res://scenes/dynamic_farm/chat_page.gd")
	FriendsPage = load("res://scenes/dynamic_farm/friends_page.gd")
	ParcelFarm = load("res://modules/dynamic_farm/parcel_farm.gd")
	LocalStore = load("res://modules/dynamic_farm/parcel_farm_local_store.gd")
	root.size = Vector2i(DisplayServer.window_get_size())
	TranslationServer.set_locale("en")
	DirAccess.make_dir_recursive_absolute(DIR)
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = DIR.path_join("age.json")
	age.keep(true)
	UiPalette.use_dynamic_farm(mode == "df")
	print("C687_SHOT mode=%s primary=#%s pressed=#%s" % [mode, UiPalette.primary().to_html(false), UiPalette.primary_pressed().to_html(false)])
	await _social()
	await _outpost()
	await _build()
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	print("C687_SHOT done ", out)
	quit(0)

# ---------------------------------------------------------------- Requests, chat, report

func _now() -> int: return int(Time.get_unix_time_from_system() * 1000.0)

func _request(method: String, path: String, _body) -> Dictionary:
	if path == "/parcels/friends":
		return {"ok": true, "json": {"ok": true, "max_friends": 100,
			"incoming": [{"handle": "eeee5555eeee5555", "name": "Leo", "at": 1}, {"handle": "ffff6666ffff6666", "name": "Ana", "at": 2}],
			"outgoing": [{"handle": "dddd4444dddd4444", "name": "Kai", "at": 3}],
			"friends": [{"handle": MIA, "name": "Mia", "since": 1, "online": true, "unread": 0,
				"last": {"id": 4, "mine": false, "text": "See you at the pier!", "at": _now() - 50000}}]}}
	if path.begins_with("/parcels/dms?"): return {"ok": true, "json": {"ok": true, "messages": history, "more": false, "last_read": 4}}
	return {"ok": method == "POST", "json": {"ok": true}}

func _social() -> void:
	var f: Node = Friends.new()
	f.net = FakeNet.new()
	f.api = FriendsApi.new()
	f.api.request = _request
	f.dms = DmsApi.new()
	f.dms.request = _request
	f.terms = Terms.new()
	f.social = Link.new()
	f.social.name = "Social"
	f.social.transport = func(_m: Dictionary): pass
	root.add_child(f)
	await _frames(5)
	f.social.open_now()
	var view := Control.new()
	view.theme = UiKit.theme()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var now := _now()
	history = [
		{"id": 1, "mine": false, "text": "Are you at the pier?", "at": now - 300000},
		{"id": 2, "mine": true, "text": "Just got there!", "at": now - 240000},
		{"id": 3, "mine": false, "text": "I caught a huge bass lol", "at": now - 60000},
		{"id": 4, "mine": false, "text": "See you at the pier!", "at": now - 50000},
	]
	# The Requests page: Accept (compact primary)
	var requests: Control = FriendsPage.new(f, 0.0, 0.0, 1)
	view.add_child(requests)
	await _frames(15)
	await _pair("requests_accept", requests.find_child("Accept", true, false))
	requests.queue_free()
	await _frames(3)
	# The private chat: a message typed, the send key green
	var friends_page: Control = FriendsPage.new(f)
	view.add_child(friends_page)
	await _frames(10)
	var page: Control = await ChatPage.open_over(friends_page, f, MIA)
	await _frames(15)
	page.field.text = "On my way, save me a spot"
	page.field.text_changed.emit(page.field.text)
	page.field.grab_focus()
	await _frames(15)
	await _pair("chat_send", page.send_key)
	page.field.release_focus()
	page.field.text = ""
	page.field.text_changed.emit("")
	# The report drawer from a long press: a reason and one line ticked, Submit report
	var bass: Dictionary = page.messages.filter(func(m): return m.id == 3)[0]
	page.open_line_menu(bass.key)
	await _frames(10)
	page.menu_node().press("report")
	await _frames(30)
	var drawer: Control = page.report_drawer()
	drawer.choose("offensive_message")
	var lines: Array = drawer.lines
	if not lines.is_empty() and not bool(lines[0].on): drawer.tick(int(lines[0].msg))
	await _frames(10)
	await _pair("report_submit", drawer.submit)
	drawer.close_requested.emit()
	await _frames(20)
	page.queue_free()
	friends_page.queue_free()
	view.queue_free()
	f.queue_free()
	await _frames(5)

# ---------------------------------------------------------------- the NPC greeting card

func _outpost() -> void:
	var store: Object = LocalStore.new("p-shots", out.path_join("save_outpost"))
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 2, "wood": 3}, "welcomed_at": 0}), 1)
	var room: Node3D = (load("res://scenes/dynamic_farm/parcel_outpost.tscn") as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": "p-shots", "met_path": out.path_join("save_outpost/met.json")})
	root.add_child(room)
	await _wait(2.0)
	room.walk_to("npc_keeper")
	var deadline := Time.get_ticks_msec() + 20000
	while not is_instance_valid(room.town) and Time.get_ticks_msec() < deadline: await process_frame
	await _wait(1.5)
	var bar: Button = null
	for b in _buttons(root):
		if b.theme_type_variation == UiTokens.BUTTON_CTA_BAR and b.is_visible_in_tree() and not b.disabled:
			bar = b
			break
	await _pair("npc_card_bar", bar)
	if is_instance_valid(room.town): room.town.close()
	room.queue_free()
	await _frames(5)

# ---------------------------------------------------------------- Build

func _build() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(farm_json))
	var save_dir := out.path_join("save_farm")
	DirAccess.make_dir_recursive_absolute(save_dir)
	var store: Object = LocalStore.new(raw.block_id, save_dir)
	var now := _now()
	var seeded: Dictionary = ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"hoe_starter": 1, "pail": 1, "blueprint_cottage": 1, "crop_carrot": 2}
	store._save(seeded, 2)
	var scene: Node = await _open_farm(raw, store)
	var cleared := {}
	for anchor: Vector2i in scene.get_node("ParcelFarming")._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	scene.queue_free()
	await _frames(3)
	scene = await _open_farm(raw, store)
	scene.open_book()
	await _frames(10)
	if scene._book == null or not scene._book.keys.has("cottage"):
		print("C687_SHOT build: no cottage key in the book")
		scene.queue_free()
		return
	scene._book.keys["cottage"].pressed.emit()
	await _frames(10)
	var p = scene._placement
	var start: Vector2i = p.at
	var found: bool = p.reason == ""
	for r in range(1, 30):
		if found: break
		for dy in range(-r, r + 1):
			if found: break
			for cell in [start + Vector2i(-r, dy), start + Vector2i(r, dy), start + Vector2i(dy, -r), start + Vector2i(dy, r)]:
				p.move_to(cell)
				if p.reason == "":
					found = true
					break
	await _frames(20)
	var ok: Button = null
	for b in _buttons(p._bar):
		if b.text == "Build": ok = b
	await _pair("build", ok)
	scene.queue_free()
	await _frames(3)

func _open_farm(raw: Dictionary, store) -> Node:
	var scene: Node = (load(FARM_SCENE) as PackedScene).instantiate()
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
	return scene

# ---------------------------------------------------------------- helpers

func _buttons(node: Node) -> Array:
	var found: Array = []
	if node is Button: found.append(node)
	for c in node.get_children(): found.append_array(_buttons(c))
	return found

## The screen as it stands, then with `key` held down by a real press at its centre (released off the key afterwards,
## so nothing is sent).
func _pair(name: String, key: Control) -> void:
	if key == null or not is_instance_valid(key):
		print("C687_SHOT %s: key not found" % name)
		return
	await _shot(name + "_normal")
	var at := root.get_final_transform() * key.get_global_rect().get_center()
	_mouse(at, true)
	await _frames(3)
	var held := (key as BaseButton).is_pressed() if key is BaseButton else false
	await _shot(name + "_pressed", "" if held or not key is BaseButton else " (does not draw pressed)")
	_mouse(Vector2(2, 2), false, true)
	_mouse(Vector2(2, 2), false)
	await _frames(3)
	print("C687_SHOT %s key=%s rect=%s" % [name, key.name, key.get_global_rect()])

func _mouse(at: Vector2, down: bool, motion := false) -> void:
	if motion:
		var m := InputEventMouseMotion.new()
		m.position = at
		m.global_position = at
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(m)
		return
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	root.push_input(e)

func _shot(name: String, note := "") -> void:
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	n += 1
	var path := out.path_join("%s_%02d_%s.png" % [mode, n, name])
	var image := root.get_texture().get_image()
	image.save_png(path)
	print("C687_SHOT %s %dx%d%s" % [path, image.get_width(), image.get_height(), note])

func _frames(count: int) -> void:
	for i in count: await process_frame

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame
