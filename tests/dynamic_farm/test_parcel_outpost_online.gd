extends SceneTree
## C-328: Washington Square is shared (SEN-C-305 §2.2). Headless, on the local stand-in for the parcel save and a
## P0Online whose socket is replaced by a recorder (the server's messages and frames are handed in as it sends them):
## signed in, the room joins `df-post:washington_square` at `/v1/parcels/online` with the Bearer token only; another
## player walks in with their account name over the head (the nearest 8 as full rigs); the people pill left of the place
## chip counts the layer; the packing stool is the room's one seat, held by the server — taken, it has no prompt and a
## tap says so; free, a tap walks there and claims it, and the player sits once the server agrees; the joystick stands
## up. A dropped connection hides the pill and comes back into the same layer without the layer notice; a full
## layer 1 says so. The parcel save is never touched by any of it. C-410: Block / Report's toast (`Blocked Leo`) is D-819
## figure 2's dark glass pill, centred, one line, 12 under the top bar, clear of the bar, the people pill and the place chip.
## SEN-C-656: the phone button steps aside under the room's layers as the pier's: the people drawer, the first Message's
## terms card (Not now and Continue bring it back, its dot as it was) and the chat's drawer.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const ROOM_ID := "df-post:washington_square"   # parcel_outpost.gd ROOM_ID (not preloaded: it needs the autoloads)
const SCENE := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const T0 := 1795392000000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_outpost_online_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
const STOOL := "seat_stool_1"
var checks := 0
var failures := 0

## SEN-C-330's server as the safety layer asks it (ParcelSafetyApi): every Block kept.
class SafetyAnswers extends RefCounted:
	var blocked: Array = []
	func block(peer: int) -> bool:
		blocked.append(peer)
		return true

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

func _initialize() -> void:
	# C-742: English whatever this machine's user:// language.cfg / p0_language.cfg say (no file: the game's default 中文,
	# `旅人 ffff`). As SENSEN_LANGUAGE=en, which tools/ci/dynamic_farm_tests.sh exports and Localization / use_p0 honour.
	OS.set_environment("SENSEN_LANGUAGE", "en")
	TranslationServer.set_locale("en")
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

## A frame v1 as the server writes it (server/src/p0/online/frame.ts): header, then 26 bytes a member.
static func frame(tick: int, epoch: int, members: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(12 + 26 * members.size())
	b.encode_u16(0, 1)
	b.encode_u32(2, tick)
	b.encode_u32(6, epoch)
	b.encode_u16(10, members.size())
	for i in members.size():
		var m: Dictionary = members[i]
		var at := 12 + i * 26
		b.encode_u16(at, int(m.id))
		b.encode_float(at + 2, float(m.x))
		b.encode_float(at + 6, float(m.z))
		b.encode_float(at + 10, float(m.get("yaw", 0.0)))
		b[at + 18] = P0Online.ACTIONS.find(str(m.get("action", "idle")))
		b.encode_u32(at + 20, int(m.get("seq", 1)))
	return b

func _room(store: RefCounted, router: Router, extra := {}) -> Node3D:
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	var args := {"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json")}
	args.merge(extra)
	room.setup(args)
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	return room

func _steps(room: Node3D, n: int) -> void:
	for i in n:
		room.p0_frame({}, 1.0 / 30.0)
		await process_frame

var RO: GDScript   # parcel_room_online.gd, loaded once the autoloads are up

## SEN-C-330's hook as it will plug in: takes taps it wants, closes when the room goes.
class Safety extends RefCounted:
	var picks: Array = []
	var take := false
	var closed := 0
	func pick(screen: Vector2) -> bool:
		picks.append(screen)
		return take
	func close() -> void: closed += 1
	func is_open() -> bool: return false

## C-731 (SEN-C-532#89 B): the visit's first join names the door's spawn and the places round it (rooms.ts freePlace
## stands the newcomer on the first free one); its `joined.spawn` stands the player there; later joins name none.
func _spread(room: Node3D, o: P0Online) -> void:
	var join := o.join_message()
	var places: Array = join.get("spawns", [])
	var door: Vector3 = P0RoomAnchors.vec(room.anchor_data("spawn").get("position", [0, 0, 0]))
	var exit: Vector3 = room.to_room(room.anchor("exit").global_position)
	var bounds: Array = []
	for r in JSON.parse_string(FileAccess.get_file_as_string("res://assets/farm/data/dynamic_farm.json")).online.rooms:
		if str(r.id) == ROOM_ID: bounds = r.bounds
	_check(places.size() >= 6 and places.size() <= 13 and Array(places[0]) == [door.x, door.z] and Array(join.at) == [door.x, door.z],
		"C-731: the first join names the door's spawn first, then the places round it (%d)" % places.size())
	var apart := true
	var inside := true
	var off_door := true
	for i in places.size():
		var p := Vector2(float(places[i][0]), float(places[i][1]))
		inside = inside and p.x >= float(bounds[0]) and p.x <= float(bounds[1]) and p.y >= float(bounds[2]) and p.y <= float(bounds[3])
		off_door = off_door and p.distance_to(Vector2(exit.x, exit.z)) >= Vector2(door.x, door.z).distance_to(Vector2(exit.x, exit.z)) - 0.02
		for j in i: apart = apart and p.distance_to(Vector2(float(places[j][0]), float(places[j][1]))) >= 0.75
		var w: Vector3 = Vector3(p.x, 0, p.y) + room.room.position
		inside = inside and room.bp.is_walkable(room.bp.world_to_cell(w))
	_check(inside and apart and off_door, "… each on the floor inside the room's bounds, 0.75 m or more apart, none nearer the door than the spawn")
	var second := Vector2(float(places[1][0]), float(places[1][1])) if places.size() > 1 else Vector2.ZERO
	var on_screen := true
	var area := Rect2(Vector2.ZERO, room._view())
	for pl in places:
		on_screen = on_screen and area.has_point(room.cam.unproject_position(Vector3(float(pl[0]), 0, float(pl[1])) + room.room.position))
	_check(on_screen, "… each in view when the player comes in")
	o._message(JSON.stringify({"t": "joined", "outpost": ROOM_ID, "room": 1, "capacity": 12, "rejoined": false, "self": 2, "epoch": 1,
		"spawn": [second.x, second.y]}))
	var at: Vector3 = room.to_room(room.actor.position)
	_check(Vector2(at.x, at.z).distance_to(second) < 0.01 and absf(room.actor.position.y - room.floor_y) < 0.01,
		"the server's place for the player: they stand there (%s)" % at)
	_check(not o.join_message().has("spawns"), "a later join (a reconnect) names no places")
	o._message(JSON.stringify({"t": "joined", "outpost": ROOM_ID, "room": 1, "capacity": 12, "rejoined": true, "self": 2, "epoch": 2,
		"spawn": [door.x, door.z]}))
	at = room.to_room(room.actor.position)
	_check(Vector2(at.x, at.z).distance_to(second) < 0.01, "… and its `joined` leaves the player where they stand")

## C-731 (SEN-C-532#89 B): Leo stands on the player at the door: a tap on his name (over the player's figure and by the
## door's `Map` strip) is his name card, not the emote ring and not the way out; Leo in front of the player, a tap on
## him is his card too; with nobody in front, a tap on the player's own figure is still the ring.
func _stacked(room: Node3D, o: P0Online, tick: int) -> int:
	var safety: Control = room.safety as Control
	var me: Vector3 = room.to_room(room.actor.position)
	for i in 30:
		o._frame(frame(tick, 2, [{"id": 2, "x": me.x, "z": me.z, "seq": tick}]))
		tick += 1
		await _steps(room, 1)
	var tag: Control = room.player_tag(2)
	_check(tag != null and tag.visible, "C-731: Leo on the player's spot, his name over them")
	if tag != null:
		var c: Vector2 = tag.get_global_transform_with_canvas() * (tag.size * 0.5)
		var under: String = room.prompt_at(c)
		_check(not room.emote_tap(c, c, 10) and not room.emotes.ring_open, "a tap on Leo's name opens no emote ring")
		_check(room.tap_scene(c) and safety.card_peer == 2 and not room._leaving and room._walk.is_empty(),
			"… it is his name card, not the prompt under it (%s)" % under)
		safety.call("close")
	# Leo in the doorway: his name over the door's open `Map` strip (the player at the door, it is the one in reach).
	var exit: Vector3 = room.to_room(room.anchor("exit").global_position)
	for i in 30:
		o._frame(frame(tick, 2, [{"id": 2, "x": exit.x, "z": exit.z, "seq": tick}]))
		tick += 1
		await _steps(room, 1)
	tag = room.player_tag(2)
	var strip: Control = room._bars.get("exit")
	var both := Rect2()
	if tag != null and strip != null and strip.visible: both = tag.get_global_rect().intersection(strip.hit_rect())
	var p := both.get_center()
	_check(both.has_area() and room.prompt_at(p) == "exit", "Leo's name lies over the door's open `Map` strip (%s)" % both)
	_check(room.tap_scene(p) and safety.card_peer == 2 and not room._leaving and room._walk.is_empty(),
		"… a tap there is his name card, not the way out to the map")
	safety.call("close")
	var toward := Vector3(room.cam.global_basis.z.x, 0, room.cam.global_basis.z.z).normalized()
	var front := me + toward * 0.4
	for i in 30:
		o._frame(frame(tick, 2, [{"id": 2, "x": front.x, "z": front.z, "seq": tick}]))
		tick += 1
		await _steps(room, 1)
	var body: Vector2 = room.cam.unproject_position(room.actor.position + Vector3(0, 0.8, 0))
	_check(not room.emote_tap(body, body, 10) and room.tap_scene(body) and safety.card_peer == 2,
		"Leo in front of the player: a tap on them both is his name card")
	safety.call("close")
	for i in 40:
		o._frame(frame(tick, 2, [{"id": 2, "x": 0.17, "z": 0.8, "seq": tick}]))
		tick += 1
		await _steps(room, 1)
	_check(room.emote_tap(body, body, 10) and room.emotes.ring_open, "Leo gone from the player: a tap on the player is the emote ring")
	room.emotes.close_ring()
	return tick

func _run() -> void:
	RO = load("res://modules/dynamic_farm/parcel_room_online.gd")
	_clean()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 2}, "welcomed_at": T0}), 3)
	var saved := FileAccess.get_file_as_string(store._path)

	# 1. Signed in: the room joins the dynamic farm's room with the token as its identity.
	var client := ApiClient.new("http://127.0.0.1:9/v1")
	client.token = "token-of-mia"
	var signed: Node3D = await _room(store, router, {"client": client})
	var o: P0Online = signed.online
	_check(o != null and o.url == "ws://127.0.0.1:9/v1/parcels/online" and o.outpost == ROOM_ID,
		"signed in, the room joins df-post:washington_square at /v1/parcels/online (%s %s)" % [o.url if o else "", o.outpost if o else ""])
	_check(o != null and Array(o.handshake_headers()) == ["authorization: Bearer token-of-mia"], "the handshake carries the Bearer token only")
	_check(o != null and o.join_message().has("appearance"), "the join carries the saved outfit")
	_check(not signed.find_child("People", true, false).visible, "no pill before the room is joined")
	await _spread(signed, o)
	o.stop()
	router.pop_instance()
	await process_frame
	# Without an account (the device stand-in), no room at all.
	var alone: Node3D = await _room(store, router)
	_check(alone.online == null, "no account: no room, the player is alone as before")
	router.pop_instance()
	await process_frame

	# 2. The room with a recorded connection.
	var room: Node3D = await _room(store, router)
	var sent: Array = []
	o = P0Online.new()
	o.transport = func(m: Dictionary): sent.append(m)
	room.attach_room(o)
	var pill: Control = room.find_child("People", true, false)
	var row: Control = room.find_child("PlaceRow", true, false)
	_check(pill != null and row != null and row.get_child(0) == pill and row.get_child(1).name == "Place",
		"the people pill sits left of the place chip on its row (LOCK-30, SEN-Q-492 R2)")
	_check(int(row.get("theme_override_constants/separation")) == 8, "8 between the pill and the chip")
	_check(pill.custom_minimum_size == Vector2(52, 30), "the pill is 30 high, at least 52 wide (D-819)")
	o._message(JSON.stringify({"t": "joined", "outpost": ROOM_ID, "room": 1, "capacity": 12, "rejoined": false, "self": 1, "epoch": 2}))
	o._message(JSON.stringify({"t": "roster", "count": 2, "members": [
		{"id": 1, "player": "me00aa", "name": "Mia", "seat": ""}, {"id": 2, "player": "leo0bb", "name": "Leo", "seat": ""}]}))
	_check(pill.visible and str(room.find_child("Count", true, false).text) == "2", "joined: the pill counts the layer, the player included")
	_check(room._toasts.current_text() == "", "layer 1: no notice")
	# C-530: the room channel's bar (parcel_room_chat.gd, its own test test_room_chat.gd) is on the square's room too: its
	# drawer titled as the people drawer; no bar while the room names no channel.
	_check(room.chat != null and room.chat.online == o and room.chat.title() == "Washington Square · Layer 1" and not room.chat.bar.visible,
		"C-530: the chat on the square's room (%s), no bar without a channel" % [room.chat.title() if room.chat else ""])
	# Leo walks in: his frames move him, his rig wears his name.
	var tick := 1
	for i in 40:
		o._frame(frame(tick, 2, [{"id": 1, "x": -2.6, "z": 1.29}, {"id": 2, "x": -1.0 + i * 0.03, "z": 0.8, "action": "run", "seq": tick}]))
		tick += 1
		await _steps(room, 1)
	var crowd: Node = room.crowd
	var leo: Array = crowd.rigs.filter(func(e): return int(e.id) == 2)
	_check(crowd.actors.has(2) and not crowd.actors.has(1), "the crowd draws Leo, not the player")
	var tag: Control = room.player_tag(2)
	var tag_text := str((tag.get_child(0) as Label).text) if tag != null else ""
	_check(tag != null and tag.visible and tag_text == "Leo", "Leo's account name rides over his head (%s)" % tag_text)
	_check(tag != null and is_equal_approx(tag.size.y, 22.0) and tag.size.x <= 120.0, "the tag is 22 high, at most 120 wide (%s)" % [tag.size if tag else Vector2.ZERO])
	if tag != null:
		var head: Vector2 = room.cam.unproject_position(room.crowd.to_global((leo[0].root as Node3D).position + Vector3(0, RO.NameTags.HEAD_M, 0)))
		_check(absf(tag.position.y + tag.size.y + RO.NameTags.ABOVE - head.y) < 1.5 and absf(tag.position.x + tag.size.x * 0.5 - head.x) < 1.5,
			"the tag sits 6 above Leo's head, centred")
	_check(room.player_tag(1) == null, "no tag over the player")
	tick = await _emotes(room, o, sent, tick)
	# C-329 (C-328's V-1257): the names draw over the world prompts (the door's `Map` strip covered a name at the door).
	var layer: Control = room._player_tags
	_check(layer.get_index() > room._markers_root.get_index() and layer.get_index() < room._top.get_index() and layer.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"the names draw over the prompts and the door's strip, under the top bar, and take no tap")
	_check(not leo.is_empty() and not (leo[0].label as Label3D).visible, "the crowd's own 3D label stays off here")
	_check(not leo.is_empty() and (leo[0].root as Node3D).position.x > -0.5, "Leo walked: his rig follows his frames")
	# SEN-C-330 (V-1320): a tap on Leo's figure where it is drawn (the room node sits off the world's origin) is his name card.
	var real_safety: Control = room.safety as Control
	_check(not room.room.position.is_zero_approx(), "the room sits off the origin (%s)" % room.room.position)
	if not leo.is_empty() and real_safety != null:
		var body: Vector2 = room.cam.unproject_position((leo[0].root as Node3D).global_position + Vector3(0, 0.9, 0))
		_check(room.tap_scene(body) and real_safety.card_peer == 2 and is_instance_valid(real_safety.card) and not is_instance_valid(room.town)
			and room._walk.is_empty(), "a tap on Leo's drawn figure opens his name card, nothing else")
		var card_name := real_safety.card.find_child("Name", true, false) as Label if is_instance_valid(real_safety.card) else null
		_check(card_name != null and card_name.text == "Leo", "the card names Leo")
		# C-410 (D-819 figure 2): Block on his card, kept: `Blocked Leo` is the dark glass pill under the top bar.
		var answers := SafetyAnswers.new()
		real_safety.set("api", answers)
		real_safety.card.block_pressed.emit()   # C-524: its `···` menu's Block
		await _steps(room, 1)
		real_safety.stack.card().move_pressed.emit()
		await _steps(room, 2)
		var t: ToastLayer = real_safety.toast
		var toast_pill: Control = t._panel
		var box := toast_pill.get_theme_stylebox(&"panel") as UiStyleBox
		var bar_rect: Rect2 = room._top.get_global_rect()
		var place: Control = room._top.find_child("Place", true, false)
		_check(answers.blocked == [2] and t.current_text() == "Blocked Leo" and t.current_severity() == ToastLayer.Severity.SUCCESS
			and t.is_pill() and box.bg_color == UiTokens.COLOR_GLASS_FILL_STRONG and is_equal_approx(toast_pill.size.y, UiTokens.SIZE_TOAST_MIN_H)
			and t.label().get_line_count() == 1 and absf(toast_pill.position.x * 2.0 + toast_pill.size.x - t.size.x) <= 1.0,
			"C-410: `Blocked Leo` is D-819 figure 2's dark glass pill, centred, one line (%s)" % toast_pill.get_global_rect())
		_check(is_equal_approx(toast_pill.get_global_rect().position.y, bar_rect.end.y + UiTokens.SPACE_S5)
			and is_equal_approx(t.pill_top(), room.safety_toast_top())
			and [room._top, pill, place].all(func(c: Control) -> bool: return not toast_pill.get_global_rect().intersects(c.get_global_rect())),
			"… 12 under the top bar, clear of the bar, the people pill and the place chip (bar %s, pill %s)" % [bar_rect, toast_pill.get_global_rect()])
		t.dismiss()
		real_safety.call("close")
		_check(not real_safety.is_open(), "the card closes with the layer")
		tick = await _stacked(room, o, tick)
	_check(RO.NameTags.tag_text({"name": "", "player": "leo0bb"}) == "Traveller leo0", "no nickname: Traveller and the handle's first four")
	o._message(JSON.stringify({"t": "peer", "member": {"id": 2, "player": "leo0bb", "name": "Sunflower_Fisherwoman_of_the_Bay", "seat": ""}}))
	await _steps(room, 2)
	tag = room.player_tag(2)
	_check(tag != null and tag.size.x <= 120.0 and str((tag.get_child(0) as Label).text) == "Sunflower_Fisherwoman_of_the_Bay",
		"a long name is cut to 120 wide (%s)" % [tag.size if tag else Vector2.ZERO])
	# SEN-C-396: a renamed player's `peer` (the same id, a new name) retitles the tag over the same figure, no reconnect.
	var leo_root: Node = (leo[0].root as Node) if not leo.is_empty() else null
	o._message(JSON.stringify({"t": "peer", "member": {"id": 2, "player": "leo0bb", "name": "Leo", "seat": ""}}))
	await _steps(room, 2)
	tag = room.player_tag(2)
	leo = crowd.rigs.filter(func(e): return int(e.id) == 2)
	_check(tag != null and str((tag.get_child(0) as Label).text) == "Leo" and not leo.is_empty() and leo[0].root == leo_root
		and o.members.size() == 2, "renamed back, the same Leo's tag reads Leo at once")
	_check(room.anchor(STOOL) != null and room._marker(STOOL, {}).get("kind", "") == "seat", "the free stool has its i-seat prompt")
	# Leo sits on the stool: lifted onto it; its prompt goes and a tap on it says it is taken.
	o._message(JSON.stringify({"t": "seat", "id": 2, "seat": STOOL}))
	o._frame(frame(tick, 2, [{"id": 2, "x": 1.05, "z": 2.6, "yaw": PI / 2, "action": "sit", "seq": tick}]))
	tick += 1
	await _steps(room, 20)
	var stool_y: float = room.seat_root_y(STOOL) - room.room.position.y
	_check(stool_y > room.floor_y - room.room.position.y + 0.15 and absf(room.anchor(STOOL).position.y - 0.617) < 0.001,
		"the stool is a real seat: its top, above the floor (%.3f)" % stool_y)
	_check(absf(room._crowd_height(2) - stool_y) < 0.001, "Leo is drawn on the stool")
	_check(not leo.is_empty() and str(leo[0].animation) == "sit_idle", "Leo's rig sits (%s)" % [leo[0].animation if not leo.is_empty() else ""])
	_check(room._marker(STOOL, {}).is_empty(), "taken, the stool has no prompt")
	var stool_at: Vector2 = room.cam.unproject_position(room.anchor(STOOL).global_position)
	# SEN-C-330 (Q-492 R5): Leo sits over the stool's top, so a tap there is on him: his name card, not the seat.
	if real_safety != null:
		room.tap_scene(stool_at)
		_check(real_safety.card_peer == 2 and room._toasts.current_text() == "", "a tap on Leo seated on the stool is his name card")
		real_safety.call("close")
	var legs_at: Vector2 = room.cam.unproject_position(room.anchor(STOOL).global_position - Vector3(0, 0.6, 0))   # its legs by the floor, under Leo
	room.tap_scene(legs_at)
	_check(room._toasts.current_text() == "No free seat", "a tap on the taken stool says so (%s)" % room._toasts.current_text())
	# Leo gets up; the player taps the stool, walks there and claims it; seated once the server agrees.
	o._message(JSON.stringify({"t": "seat", "id": 2, "seat": ""}))
	o._frame(frame(tick, 2, [{"id": 2, "x": 1.7, "z": 1.0, "action": "idle", "seq": tick}]))
	tick += 1
	_check(room._marker(STOOL, {}).get("kind", "") == "seat", "free again, the stool's prompt is back")
	await _steps(room, 20)   # Leo walks off the stool first (a tap on him would be his name card, SEN-C-330)
	_check(real_safety == null or real_safety.figure_at(real_safety._to_layer(stool_at)) == -1, "nobody over the stool now")
	_check(room.tap_scene(stool_at), "a tap on the free stool is taken")
	var deadline := Time.get_ticks_msec() + 20000
	while sent.filter(func(m): return str(m.t) == "act").is_empty() and Time.get_ticks_msec() < deadline: await _steps(room, 1)
	var claim: Array = sent.filter(func(m): return str(m.t) == "act")
	_check(not claim.is_empty() and str(claim[-1].action) == "sit" and str(claim[-1].node) == STOOL and (claim[-1].at as Array).size() == 2,
		"walked to the stool, the player asks the server for it")
	_check(room.seat == "", "not seated before the server agrees")
	if not claim.is_empty(): o._message(JSON.stringify({"t": "result", "seq": claim[-1].seq, "ok": true, "code": ""}))
	_check(room.seat == STOOL, "seated once the server agrees")
	var me: Rect2 = room.actor.screen_box(room.cam)
	_check(not room.emote_tap(me.get_center(), me.get_center(), 10) and not room.emotes.ring_open, "C-394: seated, a tap on oneself opens no emote ring")
	await _steps(room, 15)
	_check(absf(room.actor.position.y - room.seat_root_y(STOOL)) < 0.03, "the player is up on the stool")
	room.p0_joystick(Vector2(1, 0))
	room.p0_joystick(Vector2.ZERO)
	_check(room.seat == "" and sent.any(func(m): return str(m.t) == "act" and str(m.action) == "stand"), "the joystick stands up and tells the server")
	await _steps(room, 30)
	# A taken claim: someone else got there first.
	room.walk_to(STOOL)
	deadline = Time.get_ticks_msec() + 20000
	var acts := sent.filter(func(m): return str(m.t) == "act").size()
	while sent.filter(func(m): return str(m.t) == "act").size() == acts and Time.get_ticks_msec() < deadline: await _steps(room, 1)
	var second: Dictionary = sent.filter(func(m): return str(m.t) == "act")[-1]
	o._message(JSON.stringify({"t": "result", "seq": second.seq, "ok": false, "code": "SEAT_TAKEN"}))
	_check(room.seat == "" and room._toasts.current_text() == "Someone's sitting there", "a refused claim leaves the player standing and says so")
	# 3. The connection drops: the pill goes; back in the same layer, no notice; the pill returns.
	o.connected = true
	o._retry()
	await process_frame
	await _steps(room, 1)
	_check(not pill.visible and crowd.actors.is_empty() and room.player_tag(2) == null, "connection lost: the pill, the others and their tags go")
	room._toasts.dismiss()
	o._message(JSON.stringify({"t": "joined", "outpost": ROOM_ID, "room": 1, "capacity": 12, "rejoined": true, "self": 3, "epoch": 3}))
	o._message(JSON.stringify({"t": "roster", "count": 2, "members": [
		{"id": 3, "player": "me00aa", "name": "Mia", "seat": ""}, {"id": 2, "player": "leo0bb", "name": "Leo", "seat": ""}]}))
	_check(pill.visible and str(room.find_child("Count", true, false).text) == "2" and o.room == 1, "reconnected into the same layer")
	_check(room._toasts.current_text() == "", "a reconnect to the same layer says nothing")
	o._message(JSON.stringify({"t": "joined", "outpost": ROOM_ID, "room": 2, "capacity": 12, "rejoined": false, "self": 1, "epoch": 4}))
	_check(room._toasts.current_text() == "Layer 1 is full · you're in Layer 2", "layer 1 full: the notice (%s)" % room._toasts.current_text())
	# 4. SEN-C-330's hooks: the pill's tap, a scene tap offered to the safety layer first, its close when the room goes.
	var taps := [0]
	room.people_pressed.connect(func(): taps[0] += 1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	pill._gui_input(up)
	_check(taps[0] == 1, "a tap on the pill is people_pressed")
	_check(pill.mouse_filter == Control.MOUSE_FILTER_STOP and pill._has_point(Vector2(10, -6)), "the pill takes taps over its 44 high area")
	# The room's own layer (room_safety.gd): on this connection, in the HUD; the pill opens its people drawer, Back shuts it.
	var real: Control = room.safety as Control
	_check(real != null and real.name == "RoomSafety" and real.online == o and real.place == "Washington Square"
		and real.get_parent().get_parent().name == "RoomHud",
		"joined, the room's Block / Report layer sits in its HUD on this connection")
	_check(real != null and real.is_open() and real.people != null and real.people.title.text == "Washington Square · Layer 2",
		"the pill's tap opens the people drawer (SEN-C-330), `Washington Square · Layer 2`")
	await _steps(room, 1)
	_check(not room.phone_key.visible, "SEN-C-656: no phone button under the people drawer, as at the pier")
	_check(real != null and is_equal_approx(real.safe_bottom, RO.safe_bottom(room._view().y)) and is_equal_approx(real.people.safe_bottom, real.safe_bottom),
		"C-380: its drawer over the gesture bar, from the rooms' shared inset (as the pier's)")
	_check(room.is_back_navigation_locked() and not real.is_open() and not room._leaving, "Android Back closes the drawer, the room stays")
	if real != null: await _phone_under_chat(room)
	var safety := Safety.new()
	room.safety = safety
	var keeper_at: Vector2 = room.cam.unproject_position(room.anchor("npc_keeper").global_position + Vector3(0, 1.0, 0))
	safety.take = true
	_check(room.tap_scene(keeper_at) and safety.picks.size() == 1 and room._walk.is_empty(), "a tap the safety layer takes goes no further")
	safety.take = false
	_check(room.tap_scene(keeper_at) and safety.picks.size() == 2 and not room._walk.is_empty(), "a tap it leaves walks on as before")
	room.p0_joystick(Vector2(1, 0))
	room.p0_joystick(Vector2.ZERO)
	# 5. Jasmine still trades through the player's own save; the room never wrote it.
	_check(saved != "" and FileAccess.get_file_as_string(store._path) == saved, "the parcel save is untouched by the room")
	var read: Dictionary = await store.read()
	_check(read.ok and int(read.farm_version) == 3 and int(read.farm.bag.get("crop_carrot", 0)) == 2, "the save reads as before")
	o.stop()
	router.pop_instance()
	await process_frame
	_check(safety.closed == 1, "leaving the room closes the safety layer once (%d)" % safety.closed)
	RouterFixture.restore(root, router, real_router)
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_OUTPOST_ONLINE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## SEN-C-656 (C-598#147): the room chat's terms card goes straight over the safety layer; the phone button steps aside
## under it and under the chat's drawer (as the pier's), and is back once they go. The room's chat open as a join with a
## channel leaves it (test_room_chat.gd has the join), the terms' server scripted.
func _phone_under_chat(room: Node3D) -> void:
	var key: Control = room.phone_key
	var chat: Control = room.chat
	var real: Control = room.safety as Control
	key.seen_path = DIR.path_join("phone.json")
	key.show_save(PARCEL, ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"blueprint_cottage": 1}, "welcomed_at": T0}), T0 + 60000)
	var agreed := [false]
	var api: RefCounted = (load("res://modules/dynamic_farm/parcel_chat_terms_api.gd") as GDScript).new()
	api.request = func(method: String, _path: String, body) -> Dictionary:
		await process_frame
		if method == "GET": return {"ok": true, "json": {"ok": true, "version": 1, "url": "", "agreed": agreed[0], "agreed_version": null, "agreed_at": null}}
		agreed[0] = true
		return {"ok": true, "json": {"ok": true, "version": int(body.version), "agreed_at": 1}}
	var gate: RefCounted = (load("res://modules/dynamic_farm/parcel_chat_terms.gd") as GDScript).new(api)
	chat.terms = gate
	chat.open = true
	await _steps(room, 1)
	var badge: bool = key.button.badge
	_check(key.visible and key.button.visible and not real.is_open(), "SEN-C-656: nothing open, the phone button shows")
	for answer in [false, true]:
		chat.open_drawer()
		for i in 20:
			if gate.card != null: break
			await _steps(room, 1)
		await _steps(room, 1)
		var card: Control = gate.card
		_check(card != null and card.get_parent() == real and real.is_open() and not key.visible,
			"the terms card over the square: no phone button (%s)" % ("Not now" if not answer else "Continue"))
		_check(card != null and card.cancel.is_visible_in_tree() and not card.cancel.disabled, "… `Not now` whole and live under it")
		if card == null: return
		if answer:
			card.consent.checked = true
			card.consent.toggled.emit(true)
			card.go.activated.emit()
			for i in 20:
				if chat.drawer != null: break
				await _steps(room, 1)
			await _steps(room, 1)
			_check(gate.card == null and chat.drawer != null and real.stack.drawer() == chat.drawer and not key.visible,
				"Continue: the chat's drawer, no phone button under it (as the pier's)")
			if chat.drawer != null: chat.drawer.close.pressed.emit()
		else:
			card.cancel.activated.emit()
		await _steps(room, 2)
		_check(gate.card == null and chat.drawer == null and not real.is_open() and key.visible and key.button.badge == badge,
			"%s: the phone button back, its dot as it was" % ("Continue, then Close" if answer else "Not now"))
	chat.open = false

## C-394: the fixed emotes here as at the pier (the pier's test has the rest): the join names them, a tap on one's own figure
## opens the ring of four over the head, no HUD key; a key goes to the room and shows its bubble over the head; Leo's
## emote shows over his name tag and his rig hops; a greeting up takes the ring and bubbles down; Back folds the ring.
func _emotes(room: Node3D, o: P0Online, sent: Array, tick: int) -> int:
	var Emotes: GDScript = load("res://modules/dynamic_farm/parcel_emotes.gd")
	_check(o.join_message().get("emotes", []) == Emotes.KINDS, "C-394: the join names the four emotes (%s)" % [o.join_message().get("emotes")])
	var layer: Control = room.emotes
	_check(layer != null and layer.get_index() == room._player_tags.get_index() + 1 and layer.get_index() < room._top.get_index(),
		"the emote layer is over the names, under the top bar")
	var me: Rect2 = room.actor.screen_box(room.cam)
	var at := Vector2(me.end.x + 4.0, me.get_center().y)
	_check(room.emote_tap(at, at, 40) and layer.ring_open, "a tap on one's own figure opens the ring")
	var head: Vector2 = Emotes.head_of(me)
	var keys_ok := true
	for k: String in Emotes.KINDS: keys_ok = keys_ok and layer.key(k).visible and layer.key(k).get_global_rect().end.y <= head.y
	_check(keys_ok, "… its four keys over the head")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	layer.key("thumbs_up")._gui_input(up)
	var told := sent.filter(func(m): return str(m.t) == "emote")
	_check(told.size() == 1 and told[0].emote == "thumbs_up" and int(told[0].epoch) == 2 and not layer.ring_open and layer.bubble(Emotes.SELF) != null,
		"Thumbs up goes to the room, its bubble over the head (%s)" % [told])
	o._message(JSON.stringify({"t": "emote", "epoch": 2, "id": 2, "emote": "heart"}))
	var hop := [0.0]
	for i in 10:
		o._frame(frame(tick + i, 2, [{"id": 2, "x": 0.2, "z": 0.8, "action": "idle", "seq": tick + i}]))
		await _steps(room, 1)
		for e in room.crowd.rigs: if int(e.id) == 2: hop[0] = maxf(hop[0], (e.rig as Node3D).position.y)
	var b: Control = layer.bubble(2)
	var tag: Control = room.player_tag(2)
	_check(b != null and b.visible and tag != null and absf(b.get_global_rect().end.y - (tag.get_global_rect().position.y - 6.0)) <= 2.5,
		"Leo's Heart shows 6 over his name tag")
	_check(hop[0] > 0.05, "… and his rig hops (%.3f)" % hop[0])
	room.open_town("market")
	await _steps(room, 1)
	_check(not layer.visible and not room.can_emote(), "a greeting up: the bubbles go down with the names, no ring")
	if is_instance_valid(room.town): room.town.close()
	await _steps(room, 2)
	layer.cooldown_left = 0.0
	me = room.actor.screen_box(room.cam)
	_check(room.emote_tap(me.get_center(), me.get_center(), 10), "the ring again")
	_check(room.is_back_navigation_locked() and not layer.ring_open and not room._leaving, "Android Back folds the ring, the room stays")
	# V-1418: a device's tap outside the ring (the emulated mouse press, then the touch) on Jasmine's counter folds the
	# ring and goes no further: nobody walks there, no greeting.
	_check(room.emote_tap(me.get_center(), me.get_center(), 10), "the ring once more")
	var size_was := root.size
	root.size = Vector2i(room._view())   # headless: a 0 × 0 window drops what push_input hands the GUI
	var counter: Vector2 = room.cam.unproject_position(room.anchor("npc_keeper").global_position + Vector3(0, 1.0, 0))
	for pressed in [true, false]:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_LEFT
		m.pressed = pressed
		m.position = counter
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(m)
		var t := InputEventScreenTouch.new()
		t.pressed = pressed
		t.position = counter
		root.push_input(t)
		await _steps(room, 1)
	await _steps(room, 2)
	_check(not layer.ring_open and room._walk.is_empty() and not is_instance_valid(room.town) and layer.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"a device's tap outside the ring on the counter folds it and goes no further (walk %s)" % [room._walk])
	root.size = size_was
	layer.close()
	return tick + 10

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
