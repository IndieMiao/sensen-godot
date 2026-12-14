extends SceneTree
## Retired by C-828 (V-2945 suggestion): it drives C-530's channel drawer, which rooms no longer open (the bottom chat dock
## types straight in), so it no longer runs. Kept as the record of C-530 / C-572 / C-577 / C-588's pictures; the dock's
## pictures come from c828_chat_dock_shots.gd.
## C-530 desktop pictures of the room channel at the pier (SEN-C-515 D-1388 图 4: 4A the bar, 4B quiet, 4C the drawer,
## 4D the long press, 4E muted), on the local stand-in for the parcel save and a room connection that never opens a
## socket: two others (Mia, Sunflower_Fisher_2026) and their lines are handed in as the server would send them. Not
## device evidence (the Android run is the card's test item): no keyboard on the desktop, so 4C is drawn as the drawer
## stands with the keyboard 300 high (its keyboard hook).
##   godot --path <project> --resolution 360x780 --rendering-driver opengl3 --script res://tools/dev/dynamic_farm/room_chat_shots.gd -- <empty out dir>
## Writes c530_4a_bar.png … c530_4e_muted.png and prints ROOM_CHAT_SHOTS lines. C-572 adds c572_bubble_edge.png: Mia
## standing where her name is nearest the screen's top right corner, under the top bar, and saying a long line (the
## bubble kept on the screen under the bar), and c572_bubble_right.png: her name by the right edge lower down (the bubble
## in from the edge, its tail still over her).
## C-577 then c577_stack.png: Mia and two more (Kai, Rosa_Lake) standing where their names are under the top bar,
## saying lines one after another (their bubbles pushed down under the bar). Not here: a speaker down by the chat bar
## (the pier's view keeps the deck in the screen's upper half; test_room_chat.gd checks the bubble's floor).
## C-588 then c588_over.png: the same three standing close together mid-screen (their names in the open, neither under
## the top bar nor down by the chat bar), saying lines one after another (the bubbles over their heads stand clear).
## SEN-C-568: then c568_join_muted_<form>.png,
## a muted player coming in (joined's `muted_until`): the pill locked from the start, its end today (when 22:57 is still
## ahead), tomorrow and later (`Dec 12, 22:57`).
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const PARCEL := "p-3512001"
const DIR := "user://c530_room_chat_shots"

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

var out := ""
var pier: Node3D
var room: Room
var tick := 0
var msg := 100
## C-572: Mia's spot when set (else beside the player).
var mia_at := Vector3.INF
## C-577: more in the room (peer → spot).
var others := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ""
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	DirAccess.make_dir_recursive_absolute(DIR)
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = DIR.path_join("age.json")
	age.keep(true)
	var store := LocalStore.new(PARCEL, DIR)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"bait_worm": 3},
		"welcomed_at": int(Time.get_unix_time_from_system() * 1000) - 86400000, "coins": 40}), 3)
	pier = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	root.add_child(pier)
	for i in 600:
		if not pier.farm.is_empty() and not pier.busy: break
		await process_frame
	pier.toast.dismiss()
	room = Room.new()
	pier.chat.terms = Terms.new()
	pier.attach_online(room)
	room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12,
		"rejoined": false, "self": 1, "epoch": 1, "chat": true, "spawn": [pier.actor.position.x, pier.actor.position.z]}))
	room._message(JSON.stringify({"t": "roster", "count": 3, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}, {"id": 3, "player": "cccc0000", "name": "Sunflower_Fisher_2026"}]}))
	await _frames(120)
	print("ROOM_CHAT_SHOTS join chat=%s" % [room.join_message().get("chat")])
	_said(2, "morning all")
	await _frames(10)
	_said(2, "anyone selling bait?")
	await _frames(10)
	_said(3, "jasmine has some at the post")
	await _frames(10)
	pier.chat.send("thx!")
	room._message(JSON.stringify({"t": "say_result", "nonce": room.sent.back().nonce, "ok": true, "msg": 900}))
	room._message(JSON.stringify({"t": "said", "epoch": 1, "id": 1, "msg": 900, "text": "thx!", "at": _now()}))
	await _frames(20)
	var pill: Rect2 = pier.chat.pill_rect()
	print("ROOM_CHAT_SHOTS pill=%s lines=%d view=%s" % [pill, pier.chat.bar_lines.get_child_count(), pier.chat.size])
	_shot("c530_4a_bar.png")
	# 4B: 8 s later only the pill.
	var later := Time.get_ticks_msec() + 9000
	pier.chat.ticks_ms = func() -> int: return later
	await _frames(30)
	pier.chat.ticks_ms = func() -> int: return Time.get_ticks_msec()
	_shot("c530_4b_quiet.png")
	# 4C: the drawer, the keyboard up (300 high), a line typed.
	pier.chat.open_drawer()
	await _frames(20)
	var d: Control = pier.chat.drawer
	d.keyboard = func() -> float: return 300.0
	d.field.grab_focus()
	d.field.text = "is the post busy?"
	d.field.text_changed.emit(d.field.text)
	await _frames(30)
	print("ROOM_CHAT_SHOTS drawer=%s field=%s" % [d.get_global_rect(), d.field_bar.get_global_rect()])
	_shot("c530_4c_drawer.png")
	# 4D: no keyboard, a long press on Sunflower's line.
	d.field.release_focus()
	d.keyboard = func() -> float: return 0.0
	await _frames(20)
	var key := int(pier.chat.lines.filter(func(l): return int(l.peer) == 3)[0].key)
	d.open_menu(key, d.row(key).find_child("Bubble", true, false))
	await _frames(10)
	_shot("c530_4d_report.png")
	d.close_menu()
	# 5A from the chat: the Report drawer with the line attached.
	pier.chat.report(key)
	await _frames(30)
	_shot("c530_5a_report_attach.png")
	pier.safety.stack.close_drawer()
	await _frames(10)
	# 4E: muted.
	pier.chat.open_drawer()
	await _frames(10)
	pier.chat.drawer.field.text = "hello"
	pier.chat.drawer.field.text_changed.emit("hello")
	pier.chat.drawer.send_key.pressed.emit()
	var until := _now() + 3 * 3600 * 1000
	room._message(JSON.stringify({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "MUTED", "until": until}))
	await _frames(10)
	_shot("c530_4e_muted_drawer.png")
	pier.chat.drawer.close.pressed.emit()
	await _frames(20)
	_said(2, "anyone selling bait?")
	await _frames(20)
	_shot("c530_4e_muted.png")
	# Too fast: the send key's count.
	pier.chat.muted_until = 0
	await _frames(5)
	pier.chat.open_drawer()
	await _frames(10)
	pier.chat.drawer.field.text = "hi again"
	pier.chat.drawer.field.text_changed.emit("hi again")
	pier.chat.drawer.send_key.pressed.emit()
	room._message(JSON.stringify({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "TOO_FAST", "retry_after": 4}))
	pier.chat.drawer.field.text = "hi again?"
	pier.chat.drawer.field.text_changed.emit("hi again?")
	pier.chat.send("not sent line")
	room._message(JSON.stringify({"t": "say_result", "nonce": room.sent.back().nonce, "ok": false, "code": "NOT_IN_ROOM"}))
	await _frames(10)
	_shot("c530_3e_too_fast.png")
	pier.chat.drawer.close.pressed.emit()
	await _frames(20)
	# C-572: a bubble by the screen's top right corner.
	mia_at = _corner_spot()
	await _frames(30)
	_said(2, "the water looks calm today, good for trout and carp")
	await _frames(20)
	var tag: Control = pier.player_tags.tag(2)
	var b: Control = pier.chat.bubble(2)
	print("ROOM_CHAT_SHOTS edge tag=%s bubble=%s bounds=%s top_bar=%s" % [tag.get_rect() if tag else null, b.get_rect() if b else null,
		pier.chat.bubble_bounds() if pier.chat.has_method("bubble_bounds") else "-", pier._top.get_global_rect()])
	_shot("c572_bubble_edge.png")
	mia_at = _corner_spot(140.0)
	await _frames(30)
	_said(2, "anyone selling bait? I'll trade carp")
	await _frames(20)
	tag = pier.player_tags.tag(2)
	b = pier.chat.bubble(2)
	print("ROOM_CHAT_SHOTS right tag=%s bubble=%s" % [tag.get_rect() if tag else null, b.get_rect() if b else null])
	_shot("c572_bubble_right.png")
	await _frames(10)
	# C-577: three names under the top bar speaking at once.
	room._message(JSON.stringify({"t": "roster", "count": 5, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}, {"id": 3, "player": "cccc0000", "name": "Sunflower_Fisher_2026"},
		{"id": 4, "player": "dddd0000", "name": "Kai"}, {"id": 5, "player": "eeee0000", "name": "Rosa_Lake"}]}))
	var top: float = pier.chat.top_limit
	mia_at = _spot_at(Vector2(pier.chat.size.x * 0.40, top - 4.0))
	others[4] = _spot_at(Vector2(pier.chat.size.x * 0.55, top - 10.0))
	others[5] = _spot_at(Vector2(pier.chat.size.x * 0.68, top - 2.0))
	await _frames(40)
	_said(2, "anyone selling bait? I'll trade carp")
	await _frames(4)
	_said(4, "the water looks calm today, good for trout")
	await _frames(4)
	_said(5, "morning all")
	await _frames(20)
	for id in [2, 4, 5]:
		var t: Control = pier.player_tags.tag(id)
		var bb: Control = pier.chat.bubble(id)
		print("ROOM_CHAT_SHOTS stack %d tag=%s bubble=%s" % [id, t.get_rect() if t else null, bb.get_rect() if bb else null])
	print("ROOM_CHAT_SHOTS stack top_limit=%s bounds=%s" % [top, pier.chat.bubble_bounds()])
	_shot("c577_stack.png")
	# C-588: the same three close together mid-screen, speaking one after another.
	await _frames(int(4.5 * 60))
	var mid: float = pier.chat.size.y * 0.42
	mia_at = _spot_at(Vector2(pier.chat.size.x * 0.42, mid))
	others[4] = _spot_at(Vector2(pier.chat.size.x * 0.50, mid + 12.0))
	others[5] = _spot_at(Vector2(pier.chat.size.x * 0.58, mid + 4.0))
	await _frames(40)
	_said(2, "anyone selling bait? I'll trade carp")
	await _frames(4)
	_said(4, "the water looks calm today, good for trout")
	await _frames(4)
	_said(5, "morning all")
	await _frames(20)
	for id in [2, 4, 5]:
		var t: Control = pier.player_tags.tag(id)
		var bb: Control = pier.chat.bubble(id)
		print("ROOM_CHAT_SHOTS over %d tag=%s bubble=%s tail=%s" % [id, t.get_rect() if t else null, bb.get_rect() if bb else null, bb.tail_x if bb else null])
	_shot("c588_over.png")
	others.clear()
	room._message(JSON.stringify({"t": "roster", "count": 3, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}, {"id": 3, "player": "cccc0000", "name": "Sunflower_Fisher_2026"}]}))
	await _frames(int(4.5 * 60))
	for form in [["today", 0], ["tomorrow", 1], ["date", 4]]:
		var at := _local_at(form[1], 22, 57)
		if at <= _now():
			print("ROOM_CHAT_SHOTS c568_join_muted_%s skipped: 22:57 has gone by today" % form[0])
			continue
		room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12,
			"rejoined": true, "self": 1, "epoch": 1, "chat": true, "muted_until": at, "spawn": [pier.actor.position.x, pier.actor.position.z]}))
		await _frames(20)
		print("ROOM_CHAT_SHOTS c568 %s pill=`%s`" % [form[0], pier.chat.pill_text.text])
		_shot("c568_join_muted_%s.png" % form[0])
	pier.queue_free()
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	await process_frame
	quit()

func _now() -> int: return int(Time.get_unix_time_from_system() * 1000.0)

## Unix ms of hour:minute in the phone's local time, `days` after today.
func _local_at(days: int, hour: int, minute: int) -> int:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var today := floori((_now() / 1000.0 + bias) / 86400.0)
	return ((today + days) * 86400 + hour * 3600 + minute * 60 - bias) * 1000

func _said(id: int, text: String) -> void:
	msg += 1
	room._message(JSON.stringify({"t": "said", "epoch": 1, "id": id, "msg": msg, "text": text, "at": _now()}))

## Frames go by with the others standing near the player (Mia right, Sunflower left).
func _frames(n: int) -> void:
	for i in n:
		tick += 1
		var me: Vector3 = pier.actor.position
		var mia: Vector3 = mia_at if mia_at.is_finite() else pier.walkable_point(me + Vector3(1.3, 0, -0.6))
		var sun: Vector3 = pier.walkable_point(me + Vector3(-1.4, 0, -0.9))
		var list := [[1, me], [2, mia], [3, sun]]
		for id in others: list.append([id, others[id]])
		var b := PackedByteArray()
		b.resize(P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * list.size())
		b.encode_u16(0, 1)
		b.encode_u32(2, tick)
		b.encode_u32(6, 1)
		b.encode_u16(10, list.size())
		for k in list.size():
			var at := P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * k
			b.encode_u16(at, int(list[k][0]))
			b.encode_float(at + 2, (list[k][1] as Vector3).x)
			b.encode_float(at + 6, (list[k][1] as Vector3).z)
			b.encode_float(at + 10, PI)
			b[at + 18] = 0
			b.encode_u32(at + 20, tick)
		room._frame(b)
		await process_frame

## The walkable spot whose name tag would sit nearest the screen's top right corner (on the screen, its head lower than
## `low`).
func _corner_spot(low := 0.0) -> Vector3:
	var view: Vector2 = pier.chat.size
	var me: Vector3 = pier.actor.position
	var best := me
	var score := -INF
	for dx in range(-24, 25, 2):
		for dz in range(-24, 25, 2):
			var p: Vector3 = pier.walkable_point(me + Vector3(dx, 0, dz))
			if pier.cam.is_position_behind(p): continue
			var at: Vector2 = pier.cam.unproject_position(p + Vector3(0, 1.9, 0))
			if at.x < 0.0 or at.x > view.x - 4.0 or at.y < low or at.y > view.y * 0.5: continue
			var sc := at.x - at.y * 1.5
			if sc > score:
				score = sc
				best = p
	return best

## C-577: the walkable spot whose name tag (the head, 1.9 up) would sit nearest `target` on the screen.
func _spot_at(target: Vector2) -> Vector3:
	var me: Vector3 = pier.actor.position
	var best := me
	var score := INF
	for dx in range(-24, 25):
		for dz in range(-24, 25):
			var p: Vector3 = pier.walkable_point(me + Vector3(dx, 0, dz))
			if pier.cam.is_position_behind(p): continue
			var d: float = pier.cam.unproject_position(p + Vector3(0, 1.9, 0)).distance_to(target)
			if d < score:
				score = d
				best = p
	return best

func _shot(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		print("ROOM_CHAT_SHOTS %s (no display: not saved)" % name)
		return
	var image := root.get_texture().get_image()
	image.save_png(out.path_join(name))
	print("ROOM_CHAT_SHOTS saved %s %dx%d" % [out.path_join(name), image.get_width(), image.get_height()])
