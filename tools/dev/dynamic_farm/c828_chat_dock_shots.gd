extends SceneTree
## C-828 desktop pictures of the bottom chat dock as built (parcel_room_chat.gd; design SEN-C-826, the owner's
## SEN-Q-1329): the real pier, Washington Square post and farms (one's own, a visited one) on the desktop stand-ins, a room
## connection that never opens a socket (the server's messages handed in), and stand-ins for the voice team and the
## friends service (so the mic key, the team pill, the name card's `Message` and the private chat drawer show as they do
## signed in). Not device evidence: no system keyboard on the desktop, so typing is drawn as it stands with the keyboard
## 300 high (the dock's keyboard hook) and the area under the strip is the scene, not a keyboard.
##   SENSEN_OFFLINE=1 xvfb-run -a godot --path <project> --resolution 360x780 --rendering-driver opengl3 \
##     --script res://tools/dev/dynamic_farm/c828_chat_dock_shots.gd -- <empty out dir> [pier|post|farm|visit|all]
## Writes c828_*.png (360x780) and prints C828 lines (the measured rects).
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const DIR := "user://c828_chat_dock_shots"
const FARM_SCENE := "res://scenes/dynamic_farm/dynamic_farm.tscn"

class Room extends P0Online:
	var sent: Array = []
	func _init() -> void:
		transport = func(m: Dictionary) -> void: sent.append(m.duplicate(true))
	func _connect() -> void: _reset()
	func _process(dt: float) -> void:
		if not _stopped and epoch != 0: _tick(dt)

class Terms extends RefCounted:
	var toast: ToastLayer
	func ensure(_layer: Control) -> bool: return true
	func refused() -> void: pass

class Dms extends RefCounted:
	func history(_handle: String, _before := 0) -> Dictionary:
		var now := int(Time.get_unix_time_from_system() * 1000.0)
		return {"messages": [{"id": 1, "mine": false, "text": "hey! are you at the pier too?", "at": now - 120000},
			{"id": 2, "mine": true, "text": "yes, by the tackle stall", "at": now - 90000},
			{"id": 3, "mine": false, "text": "want to fish together? I'll invite you to voice", "at": now - 60000}], "more": false}

## The friends service as the room's name card, the private chat and the invite drawer read it (signed in, Mia and Kai
## friends and online).
class Friends extends Node:
	signal changed
	signal dm_received(m: Dictionary)
	signal dm_answered(m: Dictionary)
	signal muted(until: int)
	var friends: Array = [{"handle": "bbbb0000", "name": "Mia", "online": true}, {"handle": "dddd0000", "name": "Kai", "online": true},
		{"handle": "ffff0000", "name": "Rosa_Lake", "online": true}, {"handle": "gggg0000", "name": "Leo", "online": true}]
	var incoming: Array = []
	var outgoing: Array = []
	var read := true
	var viewing := ""
	var muted_until := 0
	var social: Node = null
	var terms := Terms.new()
	var dms := Dms.new()
	var sinks: Array = []
	func shows() -> bool: return true
	func relation(handle: String) -> String: return "friend" if friends.any(func(r): return r.handle == handle) else "none"
	func row(handle: String) -> Dictionary:
		for r in friends: if r.handle == handle: return r
		return {}
	func online_of(handle: String) -> Variant: return true if relation(handle) == "friend" else null
	static func shown_name(r: Dictionary) -> String: return str(r.get("name", ""))
	func pending(_h: String) -> bool: return false
	func unread_of(_h: String) -> int: return 0
	func mark_read(_h: String, _id: int) -> void: pass
	func chat_terms() -> RefCounted: return terms
	func dms_api() -> RefCounted: return dms
	func push_sink(t: Node) -> void: sinks.append(t)
	func pop_sink(t: Node) -> void: sinks.erase(t)
	func say(text: String, severity := 0) -> void:
		for i in range(sinks.size() - 1, -1, -1):
			if is_instance_valid(sinks[i]) and (sinks[i] as CanvasItem).is_visible_in_tree():
				sinks[i].show_toast(text, severity)
				return
	func refresh() -> void: pass
	func note_muted(until: int) -> void: muted_until = until
	func send_dm(_h: String, _t: String, _n: String) -> bool: return true
	func agree_to_chat(_l: Control, _t = null) -> bool: return true

## The voice team as the dock's mic key and the scene row read it.
class Team extends Node:
	signal changed
	signal explain_microphone
	signal card_changed
	var friends: Friends
	var team_members: Array = []
	var mic := false
	var talking := false
	var is_banned := false
	func shows() -> bool: return true
	func in_team() -> bool: return team_members.size() >= 2
	func members() -> Array: return team_members
	func anyone_speaking() -> bool: return talking
	func can_speak() -> bool: return not is_banned
	func microphone_on() -> bool: return mic
	func speaking(_h: String) -> bool: return talking
	func self_handle() -> String: return "aaaa0000"
	func microphone_refused() -> bool: return false
	func banned() -> bool: return is_banned
	func banned_text() -> String: return "Voice chat is off for you until Nov 20."
	func invite_state(handle: String) -> String: return "waiting" if handle == "dddd0000" else "invite"
	func invite(_h: String, _l: Control = null) -> void: pass
	func toggle_microphone() -> void:
		if is_banned:
			friends.say(banned_text())
			return
		mic = not mic
		changed.emit()
	func push_host(_h: Control, _top: Callable) -> void: pass
	func pop_host(_h: Control) -> void: pass
	func invite_card() -> Control: return null
	func set_team(n: int) -> void:
		team_members = []
		for i in n: team_members.append({"handle": "aaaa0000" if i == 0 else "m%d" % i})
		changed.emit()

var out := ""
var only := "all"
var friends: Friends
var team: Team
var _msg := 100

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ""
	only = args[1] if args.size() > 1 else "all"
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	DirAccess.make_dir_recursive_absolute(DIR)
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = DIR.path_join("age.json")
	age.keep(true)
	friends = Friends.new()
	root.add_child(friends)
	team = Team.new()
	team.friends = friends
	root.add_child(team)
	if only in ["all", "pier"]: await _pier()
	if only in ["all", "post"]: await _post()
	if only in ["all", "farm"]: await _farm(false)
	if only in ["all", "visit"]: await _farm(true)
	print("C828 done")
	quit()

func _said(room: P0Online, id: int, text: String) -> void:
	_msg += 1
	room._message(JSON.stringify({"t": "said", "epoch": 1, "id": id, "msg": _msg, "text": text, "at": int(Time.get_unix_time_from_system() * 1000.0)}))

## The scene's chat and its scene row on the stand-in team and friends.
func _wire(chat: Control, row: Control, safety: Control) -> void:
	chat.team = team
	chat.terms = Terms.new()
	if safety != null:
		safety.set("friends", friends)
		friends.push_sink(safety.get("toast"))
		chat.share_mute(friends)
	if row != null:
		row.set("team", team)
		team.changed.connect(row.sync)
		row.sync()

func _report(tag: String, chat: Control) -> void:
	print("C828 %s row=%s pill=%s mic=%s feed=%s lines=%s mode=%s" % [tag, chat.row_rect(), chat.pill_rect(), chat.mic_rect(),
		Rect2(chat.bar.position + chat.feed.position, chat.feed.size), chat.feed_lines().map(func(c: Control) -> Rect2: return c.get_rect()), chat.mode()])

func _pier() -> void:
	var store := LocalStore.new("p-c828", DIR)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"bait_worm": 3},
		"welcomed_at": start - 86400000, "coins": 146, "level": 2}), 1)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": "p-c828"})
	root.add_child(pier)
	pier.panel.auto_play = true
	for i in 600:
		if not pier.farm.is_empty() and not pier.busy: break
		await process_frame
	pier.toast.dismiss()
	var room := Room.new()
	pier.attach_online(room)
	_wire(pier.chat, pier._voice_row, pier.safety)   # the room's safety layer comes with the room
	room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12,
		"rejoined": false, "self": 1, "epoch": 1, "chat": true, "spawn": [pier.actor.position.x, pier.actor.position.z]}))
	room._message(JSON.stringify({"t": "roster", "count": 5, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}, {"id": 3, "player": "cccc0000", "name": "Sunflower_Fisher_2026"},
		{"id": 4, "player": "dddd0000", "name": "Kai"}, {"id": 5, "player": "ffff0000", "name": "Rosa_Lake"}]}))
	# Mia and Kai on the deck beside the player (their figures and name tags; the name card points at Mia's head)
	var mia_at: Vector3 = pier.walkable_point(pier.actor.position + Vector3(1.4, 0, -1.0))
	var kai_at: Vector3 = pier.walkable_point(pier.actor.position + Vector3(-1.4, 0, -1.2))
	for i in 120:
		if i % 4 == 0: room._frame(_frame_bytes(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z},
			{"id": 2, "x": mia_at.x, "z": mia_at.z}, {"id": 4, "x": kai_at.x, "z": kai_at.z}]))
		await process_frame
	var chat: Control = pier.chat
	_said(room, 4, "今天码头鱼好多")
	await _frames(4)
	_said(room, 5, "the water looks calm today, good for trout and carp")
	await _frames(4)
	_said(room, 1, "thx! heading there")
	await _frames(40)
	_report("pier", chat)
	await _shot("c828_1a_pier_dock.png")
	var real: Callable = chat.ticks_ms
	var later := Time.get_ticks_msec() + 9000
	chat.ticks_ms = func() -> int: return later
	await _frames(30)
	await _shot("c828_1b_pier_quiet.png")
	chat.ticks_ms = real
	_said(room, 2, "morning all")
	await _frames(4)
	_said(room, 2, "who wants to team up for voice?")
	await _frames(20)
	# typing: the strip on a 300 high keyboard (none on the desktop), the screen 280 wide over it
	chat.keyboard = func() -> float: return 300.0
	chat.start_typing()
	await _frames(4)
	chat.field.text = "is the post busy?"
	chat.field.text_changed.emit(chat.field.text)
	await _frames(20)
	print("C828 typing strip=%s screen=%s" % [chat.strip.get_global_rect(), chat.typing_scroll.get_global_rect()])
	await _shot("c828_1c_pier_typing.png")
	chat.field.text = ""
	chat.field.text_changed.emit("")
	var kai: Dictionary = chat.lines.filter(func(l): return int(l.peer) == 4)[0]
	chat.open_menu(int(kai.key))
	await _frames(6)
	await _shot("c828_3b_pier_report_menu.png")
	chat.close_menu()
	var mia: Dictionary = chat.lines.filter(func(l): return int(l.peer) == 2).back()
	chat.tap_line(int(mia.key), 12.0)
	await _frames(10)
	var card: Control = pier.safety.card
	print("C828 name card=%s friend icon=%s" % [card.get_global_rect() if card else null, card.friend.visible if card else null])
	await _shot("c828_3c_pier_name_card.png")
	pier.safety.press_friend(2)   # the card's friend icon: `Message` → the private chat drawer
	for i in 60:
		if is_instance_valid(pier.safety.chat_page): break
		await process_frame
	await _frames(30)
	await _shot("c828_3d_pier_private_drawer.png")
	pier.safety.back()
	await _frames(10)
	chat.keyboard = Callable()
	# the mic key: not in a team (the invite drawer), in a team off / on, banned; the chat muted
	chat.press_mic()
	await _frames(30)
	await _shot("c828_6a_mic_solo_invite.png")
	pier.safety.back()
	team.set_team(3)
	await _frames(10)
	await _shot("c828_6b_mic_team_off.png")
	team.mic = true
	team.talking = true
	team.changed.emit()
	await _frames(10)
	await _shot("c828_6c_mic_team_on.png")
	team.mic = false
	team.talking = false
	team.is_banned = true
	team.changed.emit()
	chat.press_mic()
	await _frames(10)
	await _shot("c828_6d_mic_banned.png")
	team.is_banned = false
	team.changed.emit()
	pier.safety.toast.dismiss()
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60000
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var midnight := now - ((now + bias) % 86400000) + 86400000
	room._message(JSON.stringify({"t": "chat_mute", "until": midnight - 63 * 60000}))
	await _frames(10)
	await _shot("c828_7a_chat_muted.png")
	room._message(JSON.stringify({"t": "chat_mute", "until": midnight + 4 * 86400000 + 22 * 3600000}))
	await _frames(10)
	await _shot("c828_7b_chat_muted_later.png")
	room._message(JSON.stringify({"t": "chat_mute", "until": 0}))
	await _frames(6)
	# fishing: folded at the cast, the dot and the mic badge while reeling, back after
	var spots := _spots(pier)
	pier.tap_scene(pier.cam.unproject_position(spots[0]))
	await _until(func(): return pier.panel.visible and pier.panel.phase == "waiting", 30.0)
	await _frames(40)
	var key: Control = pier.panel.get("_primary")
	print("C828 fishing chip=%s key=%s" % [chat.chip_rect(), key.get_global_rect() if key else null])
	await _shot("c828_5a_fish_wait_folded.png")
	await _until(func(): return pier.panel.phase == "playing" and int(pier.panel.model.get("step", 0)) > 40, 20.0)
	_said(room, 4, "nice one!")
	team.mic = true
	team.changed.emit()
	await _frames(6)
	await _shot("c828_5b_fish_reel_folded.png")
	# V-2951: the chip tapped while reeling: typing over the panel (its layer over the input shield), the keyboard 300 high
	chat.keyboard = func() -> float: return 300.0
	chat.start_typing()
	await _frames(4)
	chat.field.text = "one sec, reeling"
	chat.field.text_changed.emit(chat.field.text)
	await _frames(10)
	print("C828 fishing typing strip=%s screen=%s" % [chat.strip.get_global_rect(), chat.typing_scroll.get_global_rect()])
	await _shot("c828_5d_fish_reel_typing.png")
	chat.end_typing()
	chat.keyboard = Callable()
	await _frames(4)
	await _until(func(): return not pier.panel.visible, 60.0)
	await _frames(30)
	print("C828 after fishing mode=%s" % chat.mode())
	await _shot("c828_5c_fish_done_restored.png")
	team.mic = false
	team.set_team(0)
	room.stop()
	pier.queue_free()
	await _frames(10)

func _post() -> void:
	var store := LocalStore.new("p-c828-post", DIR)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"crop_carrot": 2},
		"welcomed_at": start - 86400000, "coins": 146}), 1)
	var post: Node3D = (load("res://scenes/dynamic_farm/parcel_outpost.tscn") as PackedScene).instantiate()
	post.setup({"store": store, "parcel_id": "p-c828-post", "met_path": DIR.path_join("met.json")})
	root.add_child(post)
	await _frames(180)
	var room := Room.new()
	post.attach_room(room)
	_wire(post.chat, post._voice_row, post.safety)
	room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": "df-post:washington_square", "room": 1, "capacity": 12,
		"rejoined": false, "self": 1, "epoch": 1, "chat": true}))
	room._message(JSON.stringify({"t": "roster", "count": 4, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}, {"id": 4, "player": "dddd0000", "name": "Kai"}, {"id": 5, "player": "ffff0000", "name": "Rosa_Lake"}]}))
	await _frames(90)
	team.set_team(2)
	_said(room, 4, "jasmine's coffee is free today")
	await _frames(4)
	_said(room, 5, "anyone trading carrots?")
	await _frames(4)
	_said(room, 1, "I have 2, meet at the counter")
	await _frames(4)
	_said(room, 2, "好的 我也来")
	await _frames(30)
	_report("post", post.chat)
	await _shot("c828_2a_post_dock.png")
	team.set_team(0)
	room.stop()
	post.queue_free()
	await _frames(10)

func _farm(visitor: bool) -> void:
	var raw := Fixture.farm()
	var scene: Node = (load(FARM_SCENE) as PackedScene).instantiate()
	var owner := "bbbb0000"
	var store: Variant = null
	if visitor:
		var farm := {"v": ParcelFarm.STATE_VERSION, "level": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}}
		var net: Node = root.get_node("Net")
		net.client.token = ""
		scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "visit": {"ok": true,
			"room": "df-farm:sf:" + str(raw.block_id), "visitors": 8, "owner": {"handle": owner, "name": "Mia"},
			"parcel": {"community_id": "sf", "layer": 1, "parcel_id": raw.block_id, "dataset_version": raw.dataset_version,
				"center": [-122.45, 37.73], "farm": farm}, "server_time": int(Time.get_unix_time_from_system() * 1000.0)}})
	else:
		store = LocalStore.new(raw.block_id, DIR)
		var now := int(Time.get_unix_time_from_system() * 1000.0)
		store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
			"welcomed_at": now - 8 * 86400000, "energy": {"value": 100, "at": now, "rested_on": null}}), 1)
		scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	for i in 2400:
		if state.ready and scene.get_node("ParcelFarming").loaded(): break
		await process_frame
	await _frames(60)
	# the farm's room as signed in (the desktop stand-in has no account): a connection handed in
	var room := Room.new()
	if scene.visits == null: scene._build_visits(store, room)
	var v: Node = scene.visits
	_wire(v.chat, scene._voice_row, v.safety)
	var me := {"id": 1, "player": "aaaa0000", "name": "Me"}
	room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": str(v.room_id), "room": 1, "capacity": 9,
		"rejoined": false, "self": 1, "epoch": 1, "chat": true, "spawn": [0, 0]}))
	var members := [me]
	if visitor: members.append({"id": 2, "player": owner, "name": "Mia"})
	room._message(JSON.stringify({"t": "roster", "count": members.size(), "members": members}))
	await _frames(30)
	var chat: Control = v.chat
	if visitor:
		room._message(JSON.stringify({"t": "roster", "count": 3, "members": members + [{"id": 4, "player": "dddd0000", "name": "Kai"}]}))
		await _frames(4)
		_said(room, 2, "welcome to my farm!")
		await _frames(4)
		_said(room, 4, "the carrots look great")
		await _frames(4)
		_said(room, 1, "where did you get the barn?")
		await _frames(4)
		_said(room, 2, "blueprint from Scott, level 3")
		await _frames(30)
		_report("visit", chat)
		await _shot("c828_4a_visit_dock.png")
	else:
		await _frames(10)
		_report("farm alone", chat)
		await _shot("c828_3a_farm_alone.png")
		room._message(JSON.stringify({"t": "roster", "count": 2, "members": [me, {"id": 6, "player": "gggg0000", "name": "Leo"}]}))
		await _frames(4)
		_said(room, 6, "hi! just visiting")
		await _frames(4)
		_said(room, 1, "welcome, the pond is behind the house")
		await _frames(4)
		_said(room, 6, "牛好可爱")
		team.set_team(2)
		team.mic = true
		team.talking = true
		team.changed.emit()
		await _frames(30)
		_report("farm visitor", chat)
		var till: Control = scene._farming.get("_key") if scene._farming != null else null
		print("C828 farm main key=%s" % [till.get_global_rect() if till is Control else "?"])
		await _shot("c828_3b_farm_visitor.png")
		team.mic = false
		team.talking = false
		team.set_team(0)
	room.stop()
	scene.queue_free()
	await _frames(20)

var _tick_no := 0
func _frame_bytes(epoch: int, members: Array) -> PackedByteArray:
	_tick_no += 1
	var b := PackedByteArray()
	b.resize(P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * members.size())
	b.encode_u16(0, 1)
	b.encode_u32(2, _tick_no)
	b.encode_u32(6, epoch)
	b.encode_u16(10, members.size())
	for i in members.size():
		var m: Dictionary = members[i]
		var at := P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * i
		b.encode_u16(at, int(m.id))
		b.encode_float(at + 2, float(m.x))
		b.encode_float(at + 6, float(m.z))
		b.encode_float(at + 10, 0.0)
		b[at + 18] = 0
		b.encode_u32(at + 20, _tick_no)
	return b

func _spots(pier: Node3D) -> Array:
	var outv := []
	var edge: PackedVector2Array = pier.fish_edge
	var total := 0.0
	for i in edge.size() - 1: total += edge[i].distance_to(edge[i + 1])
	for share in [0.15, 0.6]:
		var left: float = total * float(share)
		for i in edge.size() - 1:
			var seg := edge[i].distance_to(edge[i + 1])
			if left > seg:
				left -= seg
				continue
			var along: Vector2 = (edge[i + 1] - edge[i]).normalized()
			var at: Vector2 = edge[i] + along * left
			for side in [1.0, -1.0]:
				var w: Vector2 = at + Vector2(-along.y, along.x) * float(side) * 2.5
				if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon):
					outv.append(Vector3(w.x, pier.water_y, w.y))
					break
			break
	return outv

func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end: await process_frame

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	if out == "" or DisplayServer.get_name() == "headless":
		print("C828 %s (no display)" % name)
		return
	root.get_texture().get_image().save_png(out.path_join(name))
	print("C828 saved %s" % name)
