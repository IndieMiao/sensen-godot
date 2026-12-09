extends SceneTree
## C-606 (SEN-C-603): the whole pail round frame by frame on C-34's local save, not the server: the player starts a few
## cells off the well, walks up and fills the pail, then waters three dry carrots one after another (the key pressed as
## each press ends, as a player does). Every frame records the clip, the pail's visibility, the labour hold and how far
## the hand, the head and the hips moved in the rig's own space; <out>/pail_motion.json gets the frames and a summary:
## the jumps (a hand moving more in one frame than walking or the actions ever move it: a hard cut), the turns (the figure
## turning more than TURN_DEG in one frame), the pail showing or going, the frames the player stood waiting with nothing
## playing but idle, and the longest frame. The bones are read as drawn (after the skeleton's modifiers).
##   godot --path "$QA" --headless --script res://tools/dev/dynamic_farm/pail_motion_probe.gd -- <farm.json> <out> [reply_ms]
## `reply_ms` (default 0): each command's reply comes that long after it is sent, as the server's would. Scripted; not
## touch or device evidence. Under a display with --write-movie it also gives the round as a video. <out>/save is cleared.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
## The bones whose frame-to-frame movement is watched (the hand holding the pail, the head, the hips).
const BONES := ["Wrist_R", "Head_M", "Root_M"]
## A bone moving more than this in one 60 fps frame (m, in the rig's space) is a jump: the run swings the hand up to
## about 0.065 m a frame, the pail's actions less; a cut between two clips moves it 0.15 to 0.35 m.
const JUMP_M := 0.1
## The figure turning more than this in one frame (degrees) is a snap: walking turns it a few degrees a frame.
const TURN_DEG := 25.0

## The local save answering `delay_ms` after each send, as a server would.
class SlowStore extends RefCounted:
	var inner: RefCounted
	var delay_ms := 0
	var tree: SceneTree
	func _init(p_inner: RefCounted, p_delay_ms: int, p_tree: SceneTree) -> void:
		inner = p_inner
		delay_ms = p_delay_ms
		tree = p_tree
	func enter() -> Dictionary: return inner.enter()
	func send(base_version: int, commands: Array) -> Dictionary:
		var result: Dictionary = inner.send(base_version, commands)
		if delay_ms > 0: await tree.create_timer(delay_ms / 1000.0).timeout
		return result

var scene
var raw: Dictionary
var out := ""
var frames: Array = []
var _last := {}
var _started := 0
var _marks := {}
var _yaw = null

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		quit(1)
		return
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	out = args[1]
	var reply_ms := int(args[2]) if args.size() > 2 else 0
	Engine.max_fps = 60
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	create_timer(180).timeout.connect(func():
		push_error("Pail motion probe timed out")
		quit(1))
	var local := LocalStore.new(raw.block_id, save_dir)
	await _open(local)
	var farming = scene._farming
	for _i in 2:
		scene.begin_placement()
		await process_frame
		scene._placement._bar.confirmed.emit()
		while farming.busy or scene._placement != null: await process_frame
	var wells: Array = ParcelFarm.wells(farming.rules, farming.farm)
	if wells.is_empty():
		push_error("No well was built")
		quit(1)
		return
	var well_cell := Building.at_of(wells[0])
	var row := _row(farming, well_cell, 4)
	if row.is_empty():
		push_error("No four free cells beside the well")
		quit(1)
		return
	var version: int = farming.farm_version
	var commands: Array = []
	for cell: Vector2i in row: commands.append({"type": "till", "cell": ParcelFarm.key(cell)})
	version = local.send(version, commands).farm_version
	var file := save_dir.path_join(raw.block_id.validate_filename() + ".json")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(file))
	saved.farm.bag.seed_carrot = 4   # enough for the row; the save is a review fixture
	FileAccess.open(file, FileAccess.WRITE).store_string(JSON.stringify(saved))
	commands = []
	for cell: Vector2i in row: commands.append({"type": "sow", "cell": ParcelFarm.key(cell), "crop": "crop_carrot"})
	local.send(version, commands)
	scene.queue_free()
	await process_frame
	await _open(SlowStore.new(local, reply_ms, self))
	farming = scene._farming
	# Headless the rig is never on screen, and RigActivity would stop its clips (SLEEP): kept at ACTIVE, as on screen.
	for child in scene._rig.get_children():
		if child.has_method("apply_level"):
			child.set_process(false)
			child.apply_level(0)
	# The player a few cells off the well, on the far side from the row, so the round has a walk to the well.
	var start := _start_cell(well_cell, row)
	scene._walk.position = scene._walk.point(start)
	scene._actor.position = scene._walk.position
	scene._focus = scene._actor.position
	scene._place_camera()
	for _i in 30: await process_frame
	_started = Time.get_ticks_msec()
	var presses: Array = [["fill", well_cell], ["water", row[0]], ["water", row[1]], ["water", row[2]]]
	var report := {"reply_ms": reply_ms, "well": [well_cell.x, well_cell.y], "start": [start.x, start.y],
		"row": row.map(func(c): return [c.x, c.y]), "presses": []}
	for press: Array in presses:
		farming.pick(press[1])
		await _frame("pick " + press[0])
		var at := frames.size()
		farming._key.pressed_down.emit()
		farming._key.released.emit()
		await _frame("press " + press[0])
		while farming.busy or scene._labour_left > 0.0: await _frame("")
		report.presses.append({"verb": press[0], "frame": at, "ok": farming.farm_version, "pail_water": farming.farm.get("pail_water")})
	for _i in 45: await _frame("")
	report.summary = _summary()
	report.frames = frames
	FileAccess.open(out.path_join("pail_motion.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t"))
	print("PAIL_MOTION ", JSON.stringify(report.summary))
	quit(0)

func _open(store: RefCounted) -> void:
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var ready := [false]
	scene.preview_ready.connect(func(_summary): ready[0] = true)
	scene.preview_error.connect(func(message):
		push_error(message)
		quit(1))
	root.add_child(scene)
	while not ready[0] or scene._farming.farm.is_empty(): await process_frame

## One frame, then what it showed: the clip and its time, the pail, the hold, the bones' movement since the last frame.
func _frame(note: String) -> void:
	var before := Time.get_ticks_usec()
	await process_frame
	var rig: Node3D = scene._rig
	var player := rig.get_node("AnimationPlayer") as AnimationPlayer
	var pail = rig.get_node_or_null("BucketGesture")
	var hand = pail.get_node_or_null("Hand/Grip/Pail") if pail != null else null
	var entry := {"i": frames.size(), "ms": Time.get_ticks_msec() - _started, "dt_ms": (Time.get_ticks_usec() - before) / 1000.0,
		"clip": player.current_animation, "at": snappedf(player.current_animation_position, 0.001) if player.is_playing() else -1.0,
		"pail": pail != null and pail.visible, "labour": snappedf(scene._labour_left, 0.001), "busy": scene._farming.busy,
		"version": scene._farming.farm_version, "moved": {}, "pail_at": null, "pail_scale": null, "turned": 0.0}
	if hand != null and pail.visible:
		entry.pail_at = _round(rig.to_local(hand.global_position))
		entry.pail_scale = snappedf(hand.global_basis.get_scale().x, 0.001)
	for bone: String in BONES:
		var p: Vector3 = rig.to_local(_mark(rig, bone).global_position)
		if _last.has(bone): entry.moved[bone] = snappedf(p.distance_to(_last[bone]), 0.0001)
		_last[bone] = p
	var forward: Vector3 = rig.global_basis.z
	var yaw := atan2(forward.x, forward.z)
	if _yaw != null: entry.turned = snappedf(rad_to_deg(absf(angle_difference(_yaw, yaw))), 0.1)
	_yaw = yaw
	if not note.is_empty(): entry.note = note
	frames.append(entry)

## A bone's place as drawn: a BoneAttachment3D on it (the skeleton's own bone poses leave the modifiers out).
func _mark(rig: Node3D, bone: String) -> Node3D:
	if not _marks.has(bone):
		var mark := BoneAttachment3D.new()
		mark.bone_name = bone
		mark.use_external_skeleton = true
		mark.external_skeleton = NodePath("../Skeleton3D")
		rig.add_child(mark)
		_marks[bone] = mark
	return _marks[bone]

## The jumps, the turns, the pail's changes, the waits with nothing but idle between a press and the next, the longest frame.
func _summary() -> Dictionary:
	var jumps: Array = []
	var pail: Array = []
	var clips: Array = []
	var turns: Array = []
	var slowest := {"dt_ms": 0.0}
	var held_idle := 0
	for i in frames.size():
		var f: Dictionary = frames[i]
		var most := 0.0
		for bone: String in f.moved: most = maxf(most, f.moved[bone])
		if most > JUMP_M: jumps.append({"i": i, "ms": f.ms, "clip": f.clip, "from": frames[i - 1].clip if i > 0 else "", "moved": f.moved})
		if f.turned > TURN_DEG: turns.append({"i": i, "ms": f.ms, "clip": f.clip, "turned": f.turned})
		if i > 0 and f.pail != frames[i - 1].pail: pail.append({"i": i, "ms": f.ms, "shown": f.pail, "clip": f.clip})
		if i == 0 or f.clip != frames[i - 1].clip: clips.append({"i": i, "ms": f.ms, "clip": f.clip, "moved": f.moved})
		if f.busy and f.clip == "idle" and f.labour <= 0.0: held_idle += 1
		if i > 0 and f.dt_ms > slowest.dt_ms: slowest = {"i": i, "ms": f.ms, "dt_ms": f.dt_ms, "clip": f.clip}
	return {"frames": frames.size(), "jumps": jumps, "turns": turns, "pail": pail, "clips": clips, "busy_idle_frames": held_idle,
		"slowest": slowest}

static func _round(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]

## A clear core cell 4 to 7 cells off the well, as far from the row as possible.
func _start_cell(well: Vector2i, row: Array) -> Vector2i:
	var data: Dictionary = scene._data
	var best := well
	var best_d := -1.0
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var d := Vector2(at).distance_to(Vector2(well))
		if d < 4.0 or d > 7.0 or not scene._walk.clear_position(scene._walk.point(at)): continue
		var away := Vector2(at).distance_to(Vector2(row[0]))
		if away > best_d and not scene._paths.route(scene._walk.point(at), scene._paths.stand_cells([well])).is_empty():
			best = at
			best_d = away
	return best

## `count` free core cells in a row along x nearest the well (off the path, obstacles and buildings), or [].
func _row(farming, well: Vector2i, count: int) -> Array:
	var data: Dictionary = scene._data
	var taken := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	var best: Array = []
	var best_d := INF
	for cell: Dictionary in data.cells:
		var row: Array = []
		for dx in count: row.append(Vector2i(cell.x + dx, cell.y))
		var ok := row.all(func(at: Vector2i) -> bool:
			return data.by_cell.has(at) and data.by_cell[at].zone == "core" and not farming._path.has(at) and not obstacles.has(at) \
				and not taken.has(at))
		var d := Vector2(row[0]).distance_to(Vector2(well))
		if ok and d >= 2.0 and d < best_d:
			best = row
			best_d = d
	return best
