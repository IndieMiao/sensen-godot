extends SceneTree
## C-398 desktop pictures of C-394's fixed emotes in the farm's visitor room (farm_room.gd), on the r4 fixture and room
## connections that never open a socket: the other side is handed in as the server would send it. Not device evidence
## (the Android runs are the card's test items).
##   1 the visitor on Mia's farm: a tap on one's own figure, the ring of four over the head; Mia beside with her house tag
##   2 the visitor sent Heart (the bubble over the head); Mia's Laugh from the room over her name tag
##   3 the owner on one's own farm: the ring; Leo (a visitor) beside
##   4 the owner sent Thumbs up; Leo's Wave over his name tag
##   SENSEN_OFFLINE=1 godot --path <project> --resolution 360x800 --rendering-driver opengl3 \
##     --script res://tools/dev/dynamic_farm/farm_emote_shots.gd -- <empty out dir>
## Writes c398_1_visitor_ring.png … c398_4_owner_sent.png and prints FARM_EMOTE_SHOTS lines.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const OWNER := "h-mia-0001"
const DIR := "user://c398_farm_emote_shots"

## The room as the server would be: what the farm sends is kept, nothing is opened.
class Room extends P0Online:
	var sent: Array = []
	func _init() -> void:
		transport = func(m: Dictionary) -> void: sent.append(m.duplicate(true))
	func _connect() -> void: _reset()

var out := ""
var tick := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ""
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	await _side(true)
	await _side(false)
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	quit()

func _side(visitor: bool) -> void:
	var raw := Fixture.farm()
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	if visitor:
		var farm := {"v": ParcelFarm.STATE_VERSION, "level": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}}
		var net: Node = root.get_node("Net")
		net.client.token = ""
		scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "visit": {"ok": true,
			"room": "df-farm:sf:" + str(raw.block_id), "visitors": 8, "owner": {"handle": OWNER, "name": "Mia"},
			"parcel": {"community_id": "sf", "layer": 1, "parcel_id": raw.block_id, "dataset_version": raw.dataset_version,
				"center": [-122.45, 37.73], "farm": farm}, "server_time": int(Time.get_unix_time_from_system() * 1000.0)}})
	else:
		DirAccess.make_dir_recursive_absolute(DIR)
		var store := LocalStore.new(raw.block_id, DIR)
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
	var room := Room.new()
	scene._build_visits(null, room)
	var other := 2 if visitor else 4
	room._message(JSON.stringify({"t": "joined", "epoch": 1, "self": 1, "room": 1, "capacity": 9}))
	room._message(JSON.stringify({"t": "roster", "members": [{"id": 1, "player": "h-leo-0002" if visitor else OWNER, "name": "Leo" if visitor else "Mia"},
		{"id": other, "player": OWNER if visitor else "h-leo-0002", "name": "Mia" if visitor else "Leo"}]}))
	await _frames(scene, room, other, 90)
	print("FARM_EMOTE_SHOTS %s join emotes=%s" % ["visitor" if visitor else "owner", room.join_message().get("emotes")])
	var box: Rect2 = scene.self_box()
	print("FARM_EMOTE_SHOTS tap on self=%s box=%s" % [scene.visits.emote_tap(box, box.get_center(), box.get_center(), 60,
		scene._camera.global_position.distance_to(scene._actor.global_position)), box])
	await _frames(scene, room, other, 30)
	_shot("c398_1_visitor_ring.png" if visitor else "c398_3_owner_ring.png")
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	scene.visits.emotes.key("heart" if visitor else "thumbs_up")._gui_input(up)
	room._message(JSON.stringify({"t": "emote", "epoch": 1, "id": other, "emote": "laugh" if visitor else "wave"}))
	await _frames(scene, room, other, 24)
	print("FARM_EMOTE_SHOTS sent=%s" % [room.sent.filter(func(m: Dictionary) -> bool: return m.t == "emote")])
	_shot("c398_2_visitor_sent.png" if visitor else "c398_4_owner_sent.png")
	room.stop()
	scene.queue_free()
	await process_frame

## Frames go by with the other side standing beside the player.
func _frames(scene: Node, room: Room, other: int, n: int) -> void:
	for i in n:
		tick += 1
		var me: Vector3 = room.source.call().position
		var b := PackedByteArray()
		b.resize(P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER)
		b.encode_u16(0, 1)
		b.encode_u32(2, tick)
		b.encode_u32(6, 1)
		b.encode_u16(10, 1)
		var at := P0Online.FRAME_HEADER
		b.encode_u16(at, other)
		b.encode_float(at + 2, me.x + 1.5)
		b.encode_float(at + 6, me.z - 0.4)
		b.encode_float(at + 10, PI)
		b[at + 18] = 0
		b.encode_u32(at + 20, tick)
		room._frame(b)
		await process_frame

func _shot(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		print("FARM_EMOTE_SHOTS %s (no display: not saved)" % name)
		return
	var image := root.get_texture().get_image()
	image.save_png(out.path_join(name))
	print("FARM_EMOTE_SHOTS saved %s %dx%d" % [out.path_join(name), image.get_width(), image.get_height()])
