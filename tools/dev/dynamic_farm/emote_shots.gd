extends SceneTree
## C-394 desktop pictures of the fixed emotes at the pier (SEN-C-327 图 3: 3A the ring, 3B sent, 3C cooling), on the
## local stand-in for the parcel save and a room connection that never opens a socket: two others (Mia, Leo) are handed
## in as the server would send them. Not device evidence (the Android run is the card's test item).
##   godot --path <project> --resolution 360x800 --rendering-driver opengl3 --script res://tools/dev/dynamic_farm/emote_shots.gd -- <empty out dir>
## Writes c394_3a_ring.png, c394_3b_sent.png, c394_3c_cooling.png and prints EMOTE_SHOTS lines.
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const PARCEL := "p-3512001"
const DIR := "user://c394_emote_shots"

## The room as the server would be: what the pier sends is kept, nothing is opened.
class Room extends P0Online:
	var sent: Array = []
	func _init() -> void:
		transport = func(m: Dictionary) -> void: sent.append(m.duplicate(true))
	func _connect() -> void: _reset()
	func _process(dt: float) -> void:
		if not _stopped and epoch != 0: _tick(dt)

var out := ""
var pier: Node3D
var room: Room
var tick := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ""
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	DirAccess.make_dir_recursive_absolute(DIR)
	var store := LocalStore.new(PARCEL, DIR)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": int(Time.get_unix_time_from_system() * 1000) - 86400000, "coins": 40}), 3)
	pier = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	root.add_child(pier)
	for i in 600:
		if not pier.farm.is_empty() and not pier.busy: break
		await process_frame
	pier.toast.dismiss()   # the first visit's Starter Rod line
	room = Room.new()
	pier.attach_online(room)
	room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12,
		"rejoined": false, "self": 1, "epoch": 1, "spawn": [pier.actor.position.x, pier.actor.position.z]}))
	room._message(JSON.stringify({"t": "roster", "count": 3, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}, {"id": 3, "player": "cccc0000", "name": "Sunflower_Fisherwoman"}]}))
	await _frames(120)
	print("EMOTE_SHOTS join emotes=%s" % [room.join_message().get("emotes")])
	# 3A: a tap on one's own figure opens the ring.
	var box: Rect2 = pier.actor.screen_box(pier.cam)
	print("EMOTE_SHOTS tap on self=%s box=%s" % [pier.emote_tap(box.get_center(), box.get_center(), 60), box])
	await _frames(30)
	_shot("c394_3a_ring.png")
	# 3B: Heart sent (the bubble over the head; the room told), Mia's Wave from the room over her name.
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	pier.emotes.key("heart")._gui_input(up)
	room._message(JSON.stringify({"t": "emote", "epoch": 1, "id": 2, "emote": "wave"}))
	room._message(JSON.stringify({"t": "emote", "epoch": 1, "id": 3, "emote": "laugh"}))
	await _frames(24)
	print("EMOTE_SHOTS sent=%s" % [room.sent.filter(func(m: Dictionary) -> bool: return m.t == "emote")])
	_shot("c394_3b_sent.png")
	# 3C: within the 3 s, the ring opens cooling: half opacity and the arc of what is left.
	await _frames(20)
	box = pier.actor.screen_box(pier.cam)
	pier.emote_tap(box.get_center(), box.get_center(), 60)
	await _frames(14)
	print("EMOTE_SHOTS cooling=%.2f alpha=%.2f" % [pier.emotes.key("wave").cooling, pier.emotes.key("wave").modulate.a])
	_shot("c394_3c_cooling.png")
	pier.queue_free()
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	await process_frame
	quit()

## Frames go by with the others standing near the player (Mia right, the other left).
func _frames(n: int) -> void:
	for i in n:
		tick += 1
		var me: Vector3 = pier.actor.position
		var mia: Vector3 = pier.walkable_point(me + Vector3(1.3, 0, -0.6))
		var sun: Vector3 = pier.walkable_point(me + Vector3(-1.4, 0, -0.9))
		var b := PackedByteArray()
		b.resize(P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * 3)
		b.encode_u16(0, 1)
		b.encode_u32(2, tick)
		b.encode_u32(6, 1)
		b.encode_u16(10, 3)
		var list := [[1, me], [2, mia], [3, sun]]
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

func _shot(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		print("EMOTE_SHOTS %s (no display: not saved)" % name)
		return
	var image := root.get_texture().get_image()
	image.save_png(out.path_join(name))
	print("EMOTE_SHOTS saved %s %dx%d" % [out.path_join(name), image.get_width(), image.get_height()])
