extends SceneTree
## C-572 (C-530's V-2011: the drawer open in a full pier at ~40 lines a minute ran 7.6% slower on a vivo phone): what one
## line costs the client's CPU at the pier with the channel drawer open, on the local stand-in for the parcel save and a
## room connection that never opens a socket (room_chat_shots.gd's). A full room (the player and 11 others standing
## near), the drawer open and holding KEEP lines; as many frames with no line in (the base), then LINES lines, one each
## GAP frames: every frame timed, the call that hands a line in (the chat's bar and drawer brought up to date) counted in
## its frame; then the parts (an unchanged refresh, a row, a bubble). A desktop measure of the work, not of a phone's frame
## rate (the Android run measures that):
## --fixed-fps 60 keeps one physics step a frame, so frames with and without a line do the same scene work:
##   godot --headless --fixed-fps 60 --path <project> --script res://tools/dev/dynamic_farm/room_chat_bench.gd [-- <lines> <gap frames>]
## Prints ROOM_CHAT_BENCH lines (µs: mean, median, p90, max; per_line_extra: the busy frames' mean less the base's, times
## the gap).
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const PARCEL := "p-3512001"
const DIR := "user://c572_room_chat_bench"
const OTHERS := 11
const WORDS := ["anyone selling bait?", "morning all", "jasmine has some at the post", "the water looks calm today, good for trout",
	"brb", "who caught the golden carp?", "lol", "see you at the square later, bring the worm bait and some snacks for the trip"]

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

var pier: Node3D
var room: Room
var tick := 0
var msg := 100

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var lines := int(args[0]) if args.size() > 0 else 200
	var gap := int(args[1]) if args.size() > 1 else 6
	DirAccess.make_dir_recursive_absolute(DIR)
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = DIR.path_join("age.json")
	age.keep(true)
	var store := LocalStore.new(PARCEL, DIR)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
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
	var members := [{"id": 1, "player": "aaaa0000", "name": "Me"}]
	for k in OTHERS: members.append({"id": k + 2, "player": "p%07d" % (k + 2), "name": "Fisher_%d" % (k + 2)})
	room._message(JSON.stringify({"t": "roster", "count": members.size(), "members": members}))
	await _frames(60)
	for i in int(pier.chat.KEEP): _said()
	pier.chat.open_drawer()
	await _frames(60)
	var base: Array = []
	for i in lines * gap: base.append(await _frame_us())
	var call: Array = []
	var busy: Array = []   # every frame while lines come in, the call that hands one in counted in its frame
	for i in lines:
		var t := Time.get_ticks_usec()
		_said()
		var c := Time.get_ticks_usec() - t
		call.append(c)
		busy.append(c + await _frame_us())
		for k in gap - 1: busy.append(await _frame_us())
	print("ROOM_CHAT_BENCH drawer=%s rows=%d lines=%d gap=%d" % [is_instance_valid(pier.chat.drawer),
		pier.chat.drawer.list.get_child_count() if is_instance_valid(pier.chat.drawer) else -1, lines, gap])
	print("ROOM_CHAT_BENCH base_frames %s" % _stats(base))
	print("ROOM_CHAT_BENCH busy_frames %s" % _stats(busy))
	print("ROOM_CHAT_BENCH line_call %s" % _stats(call))
	print("ROOM_CHAT_BENCH per_line_extra_us=%d" % int((_mean(busy) - _mean(base)) * gap))
	# Its parts: the drawer brought up to date with nothing new (a roster change), one row built, one bubble.
	var idle: Array = []
	var row: Array = []
	var bub: Array = []
	var d: Control = pier.chat.drawer
	for i in 50:
		var t := Time.get_ticks_usec()
		d.refresh()
		idle.append(Time.get_ticks_usec() - t)
		t = Time.get_ticks_usec()
		var r: Control = d._line_row(pier.chat.lines.back())
		row.append(Time.get_ticks_usec() - t)
		r.free()
		t = Time.get_ticks_usec()
		pier.chat.show_bubble(2, "the water looks calm today, good for trout")
		bub.append(Time.get_ticks_usec() - t)
		await _frame_us()
	print("ROOM_CHAT_BENCH drawer_refresh_unchanged %s" % _stats(idle))
	print("ROOM_CHAT_BENCH drawer_row_build %s" % _stats(row))
	print("ROOM_CHAT_BENCH bubble_build %s" % _stats(bub))
	pier.queue_free()
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	await process_frame
	quit()

func _said() -> void:
	msg += 1
	var id := 2 + (msg % OTHERS)
	room._message(JSON.stringify({"t": "said", "epoch": 1, "id": id, "msg": msg, "text": WORDS[msg % WORDS.size()],
		"at": int(Time.get_unix_time_from_system() * 1000.0)}))

func _frame_us() -> int:
	var t := Time.get_ticks_usec()
	await _frames(1)
	return Time.get_ticks_usec() - t

static func _stats(a: Array) -> String:
	var s := a.duplicate()
	s.sort()
	var n := s.size()
	return "mean=%d median=%d p90=%d max=%d n=%d" % [int(_mean(a)), s[n / 2], s[mini(n - 1, int(n * 0.9))], s[n - 1], n]

static func _mean(a: Array) -> float:
	var t := 0.0
	for v in a: t += float(v)
	return t / maxf(1.0, a.size())

## Frames go by with everyone standing near the player (their spots found once).
var _spots: Array = []
func _frames(n: int) -> void:
	for i in n:
		tick += 1
		var me: Vector3 = pier.actor.position
		if _spots.is_empty():
			for k in OTHERS + 1: _spots.append(me if k == 0 else pier.walkable_point(me + Vector3(cos(k) * 1.8, 0, sin(k) * 1.2)))
		var b := PackedByteArray()
		var count := OTHERS + 1
		b.resize(P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * count)
		b.encode_u16(0, 1)
		b.encode_u32(2, tick)
		b.encode_u32(6, 1)
		b.encode_u16(10, count)
		for k in count:
			var at := P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * k
			var p: Vector3 = _spots[k]
			b.encode_u16(at, k + 1)
			b.encode_float(at + 2, p.x)
			b.encode_float(at + 6, p.z)
			b.encode_float(at + 10, PI)
			b[at + 18] = 0
			b.encode_u32(at + 20, tick)
		room._frame(b)
		await process_frame
