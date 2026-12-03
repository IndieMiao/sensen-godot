extends SceneTree
## C-410 desktop pictures (not device evidence; the Android run is the card's test item): Block / Report's toasts in the
## pier's and Washington Square's rooms as D-819 figure 2 draws them (2C `Blocked …` over the open people drawer, 2F
## `Report sent`), the dark glass pill under the top bar. On the local stand-in save, a room connection that never opens
## a socket (the others handed in as the server would send them) and a scripted ParcelSafetyApi (every request kept).
##   godot --path <project> --resolution 360x800 --rendering-driver opengl3 --script res://tools/dev/dynamic_farm/room_safety_toast_shots.gd -- <empty out dir>
## Writes c410_pier_blocked.png, c410_pier_report_sent.png, c410_outpost_blocked.png, c410_outpost_report_limit.png and
## prints ROOM_SAFETY_SHOTS lines (the pill's rect and the top bar's).
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const PARCEL := "p-3512001"
const DIR := "user://c410_room_safety_shots"

## The room as the server would be: what the scene sends is kept, nothing is opened.
class Room extends P0Online:
	func _init() -> void:
		transport = func(_m: Dictionary) -> void: pass
	func _connect() -> void: _reset()
	func _process(dt: float) -> void:
		if not _stopped and epoch != 0: _tick(dt)

var out := ""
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

	# ---- the pier
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	root.add_child(pier)
	for i in 600:
		if not pier.farm.is_empty() and not pier.busy: break
		await process_frame
	pier.toast.dismiss()   # the first visit's Starter Rod line
	var room := Room.new()
	pier.attach_online(room)
	room._message(JSON.stringify({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12,
		"rejoined": false, "self": 1, "epoch": 1, "spawn": [pier.actor.position.x, pier.actor.position.z]}))
	room._message(JSON.stringify({"t": "roster", "count": 3, "members": [{"id": 1, "player": "aaaa0000", "name": "Sen"},
		{"id": 2, "player": "bbbb0000", "name": "Leo"}, {"id": 3, "player": "cccc0000", "name": "Mia"}]}))
	await _pier_frames(pier, room, 90)
	var layer: Control = pier.safety
	layer.api = _api({})
	await _blocked(layer, "Leo", func(n: int) -> void: await _pier_frames(pier, room, n))
	room._message(JSON.stringify({"t": "left", "id": 2, "count": 2}))   # kept: the server takes Leo away (2C)
	await _pier_frames(pier, room, 6)
	_note(layer, pier._top, "pier blocked")
	await _shot("c410_pier_blocked.png")
	layer.toast.dismiss()
	await _pier_frames(pier, room, 20)
	await _report(layer, "Mia", func(n: int) -> void: await _pier_frames(pier, room, n))
	_note(layer, pier._top, "pier report sent")
	await _shot("c410_pier_report_sent.png")
	layer.close()
	pier.queue_free()
	await process_frame
	await process_frame

	# ---- Washington Square
	var square: Node3D = (load("res://scenes/dynamic_farm/parcel_outpost.tscn") as PackedScene).instantiate()
	square.setup({"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json")})
	root.add_child(square)
	await _square_frames(square, 60)
	var o := Room.new()
	square.attach_room(o)
	o._message(JSON.stringify({"t": "joined", "outpost": "df-post:washington_square", "room": 1, "capacity": 12, "rejoined": false,
		"self": 1, "epoch": 2}))
	o._message(JSON.stringify({"t": "roster", "count": 3, "members": [{"id": 1, "player": "me00aa", "name": "Sen", "seat": ""},
		{"id": 2, "player": "leo0bb", "name": "Leo", "seat": ""}, {"id": 3, "player": "mia0cc", "name": "Mia", "seat": ""}]}))
	await _square_frames(square, 30)
	var safe: Control = square.safety
	safe.api = _api({"/parcels/online/report": {"ok": false, "json": {"ok": false, "code": "REPORT_LIMIT"}}})
	await _blocked(safe, "Leo", func(n: int) -> void: await _square_frames(square, n))
	o._message(JSON.stringify({"t": "left", "id": 2, "count": 2}))   # kept: the server takes Leo away (2C)
	await _square_frames(square, 6)
	_note(safe, square._top, "square blocked")
	await _shot("c410_outpost_blocked.png")
	safe.toast.dismiss()
	await _square_frames(square, 20)
	await _report(safe, "Mia", func(n: int) -> void: await _square_frames(square, n))
	_note(safe, square._top, "square report limit")
	await _shot("c410_outpost_report_limit.png")
	safe.close()
	square.queue_free()
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	await process_frame
	quit()

## A scripted ParcelSafetyApi: every request kept (`answers[path]`, else ok).
func _api(answers: Dictionary) -> RefCounted:
	var a: RefCounted = (load("res://modules/dynamic_farm/parcel_safety_api.gd") as GDScript).new()
	a.request = func(_method: String, path: String, _body) -> Dictionary: return answers.get(path, {"ok": true, "json": {"ok": true}})
	return a

## 2C: the people drawer, Block on `who`'s row, Block on the card; the drawer stays with the toast over it.
func _blocked(layer: Control, who: String, step: Callable) -> void:
	layer.open_people()
	await step.call(30)
	_row(layer, who).find_child("Block", true, false).pressed.emit()
	await step.call(20)
	layer.stack.card().move_pressed.emit()
	await step.call(10)   # the toast lasts 2 s; xvfb's software GL draws the square at about 20 fps

## 2F: Report on `who`'s row, a reason, Submit report; back at the drawer with the toast.
func _report(layer: Control, who: String, step: Callable) -> void:
	_row(layer, who).find_child("Report", true, false).pressed.emit()
	await step.call(24)
	var rd: Control = layer.stack.drawer()
	rd.choose("harassment")
	rd.submit.activated.emit()
	await step.call(12)

func _row(layer: Control, who: String) -> Control:
	for r in layer.people.find_child("People", true, false).get_children():
		if r is HBoxContainer and r.find_child("Block", true, false) != null:
			for l in r.find_children("*", "Label", true, false):
				if (l as Label).text == who: return r
	return null

func _note(layer: Control, bar: Control, what: String) -> void:
	print("ROOM_SAFETY_SHOTS %s text=%s pill=%s top_bar=%s" % [what, layer.toast.current_text(),
		layer.toast._panel.get_global_rect(), bar.get_global_rect()])

## Frames go by with the others standing near the player at the pier (Leo right, Mia left).
func _pier_frames(pier: Node3D, room: Room, n: int) -> void:
	for i in n:
		tick += 1
		var me: Vector3 = pier.actor.position
		var list := [[1, me], [2, pier.walkable_point(me + Vector3(1.3, 0, -0.6))], [3, pier.walkable_point(me + Vector3(-1.4, 0, -0.9))]] \
			.filter(func(m: Array) -> bool: return room.members.has(int(m[0])))   # one the server took away is in no frame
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

func _square_frames(_square: Node3D, n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		print("ROOM_SAFETY_SHOTS %s (no display: not saved)" % name)
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(out.path_join(name))
	print("ROOM_SAFETY_SHOTS saved %s %dx%d" % [out.path_join(name), image.get_width(), image.get_height()])
