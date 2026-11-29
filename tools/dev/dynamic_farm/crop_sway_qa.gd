extends Node
## C-141 crop sway on one's own parcel (ported from the C-140 prototype, attachment-1155), for frame-rate measurement
## and the review recording on the emulator. Like own_parcel_qa.gd it opens `sensen/dynamic_farm/qa_parcel` with
## `own_parcel` on the device save, but first writes a save whose whole core is planted with carrots (core obstacles
## cleared, the protected path and spawn ring left free, as tilling allows), then walks the player round a loop with the stick and switches the
## sway between off (the plant layers on the imported StandardMaterial3D, as before C-141) and on.
##
## The build bakes the mode in (`sensen/dynamic_farm/crop_sway_qa_mode`); `user://crop_sway_qa.json` can override it:
##   {"mode": "measure"}  warm up, then sway off / on / off / on, `phase_s` (30) each; wall-clock frame times, draw
##                        calls and primitives per phase go to the log (`CROP_SWAY_FPS`) and
##                        `user://crop_sway_result.json`.
##   {"mode": "baseline"} the same walk and phases on the parcel without carrots (what the field itself costs).
##   {"mode": "split"}    C-265: the measure field and walk, sway on, `phase_s` each: everything, then without the plant
##                        layers, the soil blocks, the collars, all crop art, and everything at half the 3D resolution
##                        (scaling_3d_scale 0.5; a diagnosis of fill against geometry, never a shipped setting). Splits
##                        the GPU time, triangles and draws between the layers on the device itself.
##   {"mode": "options"}  C-267: the measure field and walk, sway on, `phase_s` each: the GPU-load options in OPTIONS, the
##                        game as it is first. Each changes how the field looks and none saved GPU on the vivo S10 (V-929),
##                        so the game takes none of them (C-267#40); only the QA applies them.
##   {"mode": "option_shots"} C-267: the measure field, the player standing at the start, sway off: a still per option
##                        at zoom 0.6, 1 and 1.4 (user://shots/opt-<option>-zoom<z>.png), then the app quits.
##   {"mode": "scene_split"} C-269: the measure field and walk, sway on, `phase_s` each: the game as it is, then without
##                        one part of the rest of the scene at a time (SCENE_SPLIT: the sun's shadow, the ground, the
##                        scenery, the meadow, the sky, the HUD), and half resolution and coarse LODs alone and paired.
##                        What split leaves out, for the GPU without counters; a diagnosis only, never a shipped setting.
## Every measured phase also logs Godot's TIME_PROCESS, the longest main-loop step of each second, averaged
## (`script_peak_ms_avg`) and at most (`script_peak_ms_max`): that step includes submitting the frame and waiting for
## the swapchain, so it follows the longest frame whatever made it long. The frames of 34 ms or more (two vsync
## intervals missed at 60 Hz) are counted.
## C-267 splits every frame: `process` is all nodes' _process (this node runs first, a marker node last), `physics`
## all _physics_process steps before it, `other` the rest (timers, tweens, deferred calls, rendering and the swapchain
## wait). Per phase: the slowest node-process frame (`process_ms_max`), the longest physics (`physics_ms_max`), and the
## `slowest` frames (SLOWEST_KEPT, longest first) with their split, clock, player position and render counters,
## and the render pipelines Godot compiled during the phase (`pipelines`) and in each of those frames: `draw` ones were
## compiled while drawing, which stalls the frame (the others are made ahead, on load or in the background).
##   {"mode": "record"}   stand still with sway on, walk with it on, then off, then on at a closer zoom; a small
##                        tag names the state. Some columns are left unripe so only ripe carrots sway. Runs on game
##                        time (the scene steps at most 0.1 s a frame) and saves every frame to `user://frames/`,
##                        so a slow emulator still gives a real-speed video at 10 frames per game second.
##   {"mode": "shots"}    C-208: the record field, the player standing at the start: stills at zoom 1, 0.6 and 1.4
##                        with the sway off (the plant layers on the imported material, as C-139 drew them), then
##                        one at zoom 1 with it on, to user://shots/<name>.png; then the app quits. Two builds give
##                        the same stills, so a change in what the carrots draw shows as a frame difference.
## `hitch_ms` (0, off; a build can bake it in, HITCH_SETTING) logs every measured frame at least that long
## (`CROP_SWAY_HITCH`, with its split) as it happens.
## C-269: a JSON line longer than LOG_PART_CHARS goes out as `<TAG> PART i/n <slice>` lines, the slices in order
## (vivo's logcat cuts a line at about 1000 characters); joined they are the JSON the one line would have carried.
## The script also runs on builds before C-267 (no ParcelCropArt.LOD_BIAS): there the game's chunks are at Godot's bias 1.
## C-269: the game's 3D MSAA is the one the parcel set on the viewport (dynamic_farm.gd's 2× lease), not the project's 4×;
## every phase and the summary carry Godot's video, texture and buffer memory (`*_mem_mb`).
## `vsync` (true; a build can bake it in, VSYNC_SETTING) false asks for an uncapped frame rate; `quit` (false) true ends a measured run when it is done. Staged only by gather_qa_apk.sh with
## GATHER_QA_ENTRY=sway; never the main scene of a delivered package.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const PARCEL_SETTING := "sensen/dynamic_farm/qa_parcel"
const CONFIG_PATH := "user://crop_sway_qa.json"
## The staged build's default mode (gather_qa_apk.sh, GATHER_QA_SWAY_MODE).
const MODE_SETTING := "sensen/dynamic_farm/crop_sway_qa_mode"
## C-269: the staged build's default `hitch_ms` (gather_qa_apk.sh, GATHER_QA_SWAY_HITCH_MS).
const HITCH_SETTING := "sensen/dynamic_farm/crop_sway_qa_hitch_ms"
## C-269: the staged build's default `vsync` (gather_qa_apk.sh, GATHER_QA_SWAY_VSYNC).
const VSYNC_SETTING := "sensen/dynamic_farm/crop_sway_qa_vsync"
## C-269: the longest JSON slice one log line carries.
const LOG_PART_CHARS := 700
const RESULT_PATH := "user://crop_sway_result.json"
const SAVE_DIR := "user://dynamic_farm_local"
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
## A waypoint is reached this close (m); one the player cannot get nearer to for STUCK_S is skipped.
const ARRIVE_M := 0.4
const STUCK_S := 3.0
## Shots (C-208): [name, sway, zoom] in order; each is saved this many frames after its zoom and sway change (the redraw
## and the camera settle first).
const SHOTS := [["off-zoom1", false, 1.0], ["off-zoom0.6", false, 0.6], ["off-zoom1.4", false, 1.4], ["on-zoom1", true, 1.0]]
const SHOT_SETTLE_FRAMES := 6
## Split (C-265): [phase, crop layers hidden, 3D resolution scale]. Layers: "plants" (the six stage layers), "soil"
## (dry and wet blocks), "collars" (the contact pads under them).
const SPLIT := [["all", [], 1.0], ["no_plants", ["plants"], 1.0], ["no_soil", ["soil"], 1.0], ["no_collars", ["collars"], 1.0],
	["no_crop_art", ["plants", "soil", "collars"], 1.0], ["half_res", [], 0.5]]
## C-267 GPU-load options: [name, what changes]. `msaa`: the 3D MSAA (the project's is 4×, the parcel's 2×, so since
## C-269 `msaa_2x` is the game as it is; C-267's runs had "game" at 4×); `shadows`: the sun's soft
## shadow filter (the project's is SOFT_LOW); `lod_bias`: the crop layers' chunks draw carrot_stages.glb's imported
## LODs as Godot picks them with this bias (1: its default, the project's 1 px threshold; smaller: coarser) instead of
## ParcelCropArt.LOD_BIAS (always full detail).
const OPTIONS := [["game", {}], ["msaa_2x", {"msaa": Viewport.MSAA_2X}], ["msaa_off", {"msaa": Viewport.MSAA_DISABLED}],
	["hard_shadows", {"shadows": RenderingServer.SHADOW_QUALITY_HARD}], ["auto_lod", {"lod_bias": 1.0}],
	["coarse_lod", {"lod_bias": 0.25}]]
const OPTION_SHOT_ZOOMS := [0.6, 1.0, 1.4]
## C-269 scene split: [phase, part left out (`_cut`; "" none), 3D resolution scale, OPTIONS-style changes]. The last
## phases pair fewer vertices (coarse LODs) with fewer pixels (half resolution): when the GPU waits on both, only the
## pair saves much.
const SCENE_SPLIT := [["game", "", 1.0, {}], ["no_shadow", "shadow", 1.0, {}], ["no_ground", "ground", 1.0, {}],
	["no_scenery", "scenery", 1.0, {}], ["no_meadow", "meadow", 1.0, {}], ["no_sky", "sky", 1.0, {}], ["no_hud", "hud", 1.0, {}],
	["half_res", "", 0.5, {}], ["coarse_lod", "", 1.0, {"lod_bias": 0.25}], ["coarse_lod_half_res", "", 0.5, {"lod_bias": 0.25}],
	["no_shadow_half_res", "shadow", 0.5, {}]]
## Option shots wait this long first (s), past the welcome gifts' flight across the screen.
const OPTION_SHOTS_AFTER_S := 4.0
## A frame this long or longer missed at least two vsync intervals at 60 Hz (V-885's count).
const SLOW_FRAME_MS := 34.0
## C-267: the longest frames kept per phase with their split.
const SLOWEST_KEPT := 5
## RenderingServer's pipeline compilation counters (Godot 4.4+), by when the pipeline was compiled.
const PIPELINES := {"canvas": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS,
	"mesh": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH,
	"surface": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE,
	"draw": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW,
	"specialization": RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION}

var config := {"mode": "measure", "vsync": true, "warmup_s": 15.0, "phase_s": 30.0, "hitch_ms": 0.0}
var scene: Node
var farming: Node
var loop: Array[Vector3] = []
var waypoint := 0
var best_gap := INF
var stuck_s := 0.0
var walking := false
var started := false
var clock := 0.0
## Measure: [{name, sway, until}], the running phase's samples and every phase's result.
var phases: Array = []
var phase := -1
var samples := {}
var results: Array = []
var tag: Label
var carrots := {}
## The plant layers' sway materials, put back when the sway is switched on again.
var sway_materials := []
var next_beat := 0.0
## Wall-clock time: Godot caps a frame's delta (8 physics steps), so on a slow device delta falls behind real time.
var started_us := 0
var last_us := 0
var frame_index := 0
## Shots: the still being taken and frames drawn since it was set up.
var shot := 0
var shot_frames := 0
## C-267: when this frame's node processing began, when the marker (the last node) ended it, and the physics time
## since the last frame (all in µs).
var process_begin_us := 0
var process_end_us := 0
var physics_us := 0
var physics_begin_us := 0
## The pipeline counters as last read.
var pipelines_seen := {}
## C-269: the viewport's 3D MSAA when the parcel was ready (the game's), and what the scene split changes, as it found it.
var game_msaa := -1
var cut_saved := {}

func _ready() -> void:
	# C-267: first in every _process / _physics_process pass; the marker child is last.
	process_priority = -(1 << 30)
	process_physics_priority = -(1 << 30)
	add_child(FrameMarker.new(self))
	# The prints go to the error stream: some devices (vivo) let only error-level lines into logcat.
	var raw_config = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH)) if FileAccess.file_exists(CONFIG_PATH) else null
	config.mode = str(ProjectSettings.get_setting(MODE_SETTING, config.mode))
	config.hitch_ms = float(ProjectSettings.get_setting(HITCH_SETTING, config.hitch_ms))
	config.vsync = bool(ProjectSettings.get_setting(VSYNC_SETTING, config.vsync))
	if raw_config is Dictionary: config.merge(raw_config, true)
	if not bool(config.vsync):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	var path := str(ProjectSettings.get_setting(PARCEL_SETTING, ""))
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if not path.is_empty() else null
	if not raw is Dictionary:
		push_error("QA parcel missing: " + path)
		return
	var data := Data.decode(raw)
	if not data.ok:
		push_error("QA parcel invalid: " + str(data.get("error")))
		return
	var walk := Walk.new(data)
	_plant(data, walk, str(config.mode) in ["record", "shots"], str(config.mode) == "baseline")
	_plan_loop(data, walk)
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.get("dataset_version"), "block_id": raw.get("block_id"), "own_parcel": true})
	scene.back_requested.connect(func(): get_tree().quit())
	scene.preview_error.connect(func(message): push_error(message))
	add_child(scene)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_log("CROP_SWAY_QA start", {"mode": config.mode, "vsync": config.vsync, "carrots": carrots,
		"renderer": RenderingServer.get_current_rendering_method(), "driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name(), "api": RenderingServer.get_video_adapter_api_version(),
		"window": DisplayServer.window_get_size(), "loop": loop.size()})

## The save: every core cell outside the protected path holds a carrot, ripe unless `mixed` leaves the western
## fifth of the core young (stages 2 to 5 by row); every core obstacle is cleared. `empty` plants nothing.
func _plant(data: Dictionary, walk: RefCounted, mixed: bool, empty := false) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var state := ParcelFarm.empty_state()
	state.welcomed_at = now
	var plan := Scenery.plan(data, walk)
	if plan.ok:
		for item: Dictionary in plan.core_obstacles.layout: state.cleared.append(ParcelFarm.key(item.cell))
	var path := Space.protected_path(data)
	var core: Array = data.cells.filter(func(c): return c.zone == "core")
	var min_x := 1 << 20
	var max_x := -1
	for c: Dictionary in core:
		min_x = mini(min_x, c.x)
		max_x = maxi(max_x, c.x)
	var unripe_below := min_x + (max_x - min_x + 1) / 5 if mixed else min_x
	var hour := 3600 * 1000
	carrots = {"ripe": 0, "growing": 0}
	for c: Dictionary in core:
		var cell := Vector2i(c.x, c.y)
		if path.has(cell) or empty: continue
		var key := ParcelFarm.key(cell)
		state.tilled.append(key)
		var crop := {"crop": "crop_carrot", "planted_at": now - 120000, "ripe_at": now - 60000}
		if cell.x < unripe_below:
			# A fifth of the growing time per stage (ParcelCropArt.stage_of): rows land on stages 2 to 5.
			var share := 0.15 + 0.2 * float(posmod(cell.y, 4))
			crop = {"crop": "crop_carrot", "planted_at": now - int(share * hour), "ripe_at": now + int((1.0 - share) * hour)}
			carrots.growing += 1
		else:
			carrots.ripe += 1
		state.crops[key] = crop
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var file := FileAccess.open(SAVE_DIR.path_join(str(data.block_id).validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": data.block_id, "farm_version": 1, "farm": state}))
	file.close()

## A rectangle through the core at a quarter and three quarters of its extent, corners snapped to core cells.
func _plan_loop(data: Dictionary, walk: RefCounted) -> void:
	var core: Array = data.cells.filter(func(c): return c.zone == "core")
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c: Dictionary in core:
		lo = lo.min(Vector2(c.x, c.y))
		hi = hi.max(Vector2(c.x, c.y))
	for corner: Vector2 in [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.75, 0.75), Vector2(0.25, 0.75)]:
		var want := lo + (hi - lo) * corner
		var best: Vector2i
		var best_d := INF
		for c: Dictionary in core:
			var d := Vector2(c.x, c.y).distance_squared_to(want)
			if d < best_d:
				best_d = d
				best = Vector2i(c.x, c.y)
		loop.append(walk.point(best))

func _process(delta: float) -> void:
	var begin_us := Time.get_ticks_usec()
	# The last frame's node processing, measured from its start here to the marker's end.
	var process_ms := maxf(process_end_us - process_begin_us, 0) / 1000.0
	var physics_ms := physics_us / 1000.0
	process_begin_us = begin_us
	physics_us = 0
	if scene == null: return
	if farming == null: farming = scene.get("_farming")
	if not started:
		if farming == null or not farming.loaded() or not bool(scene.get("_ready_sent")): return
		started = true
		game_msaa = get_viewport().msaa_3d
		started_us = Time.get_ticks_usec()
		last_us = started_us
		if str(config.mode) == "record": _start_record()
		elif str(config.mode) in ["shots", "option_shots"]: DirAccess.make_dir_recursive_absolute("user://shots")
		else: _start_measure()
	var now_us := Time.get_ticks_usec()
	var frame_ms := (now_us - last_us) / 1000.0
	last_us = now_us
	# Record mode follows game time, the scene's own clamped step (dynamic_farm.gd: at most 0.1 s a frame).
	if str(config.mode) == "record": clock += clampf(delta, 0.0, 0.1)
	else: clock = (now_us - started_us) / 1000000.0
	if clock >= next_beat:
		next_beat += 5.0
		printerr("CROP_SWAY_BEAT ", JSON.stringify({"clock": snappedf(clock, 0.1), "fps": Engine.get_frames_per_second(),
			"phase": phases[phase].name if phase >= 0 and phase < phases.size() else "", "sway": farming.sway}))
	if str(config.mode) == "record": _record_step()
	elif str(config.mode) == "shots": _shots_step()
	elif str(config.mode) == "option_shots": _option_shots_step()
	else: _measure_step(frame_ms, process_ms, physics_ms)
	scene.set("_movement", _steer(delta) if walking else Vector2.ZERO)

## Stick input toward the current waypoint, in the camera's screen axes like the scene's own stick.
func _steer(delta: float) -> Vector2:
	var at: Vector3 = scene.player_position()
	var to := loop[waypoint] - at
	to.y = 0
	if to.length() < ARRIVE_M or stuck_s > STUCK_S:
		waypoint = (waypoint + 1) % loop.size()
		best_gap = INF
		stuck_s = 0.0
		to = loop[waypoint] - at
		to.y = 0
	if to.length() < best_gap - 0.05:
		best_gap = to.length()
		stuck_s = 0.0
	else:
		stuck_s += delta
	var camera: Camera3D = scene.get("_camera")
	var right := camera.global_basis.x
	right.y = 0
	var forward := -camera.global_basis.z
	forward.y = 0
	var dir := to.normalized()
	return Vector2(dir.dot(right.normalized()), -dir.dot(forward.normalized())).normalized()

## On: the sway material, shakes from walking. Off: the imported material the plant layers drew with before C-141.
func _set_sway(on: bool) -> void:
	farming.set_sway(on)
	var layers: Array = farming.get("_crop_art")._stages
	if sway_materials.is_empty():
		for layer in layers: sway_materials.append(null if layer == null else layer.material_override)
	for i in layers.size():
		if layers[i] != null: layers[i].material_override = sway_materials[i] if on else null
	if tag != null: tag.text = "Sway ON" if on else "Sway OFF"

func _start_measure() -> void:
	var t := float(config.warmup_s)
	var split := str(config.mode) == "split"
	phases.append({"name": "warmup", "sway": split or str(config.mode) in ["options", "scene_split"], "until": t})
	if str(config.mode) == "scene_split":
		for step: Array in SCENE_SPLIT:
			t += float(config.phase_s)
			phases.append({"name": step[0], "sway": true, "cut": step[1], "scale": step[2], "option": step[3], "until": t})
	elif split:
		for step: Array in SPLIT:
			t += float(config.phase_s)
			phases.append({"name": step[0], "sway": true, "hide": step[1], "scale": step[2], "until": t})
	elif str(config.mode) == "options":
		for option: Array in OPTIONS:
			t += float(config.phase_s)
			phases.append({"name": option[0], "sway": true, "option": option[1], "until": t})
	else:
		for i in 4:
			t += float(config.phase_s)
			phases.append({"name": ("off" if i % 2 == 0 else "on") + str(i / 2 + 1), "sway": i % 2 == 1, "until": t})
	walking = true
	_begin_phase(0)

func _begin_phase(index: int) -> void:
	phase = index
	_set_sway(phases[index].sway)
	_show_layers(phases[index].get("hide", []))
	get_viewport().scaling_3d_scale = float(phases[index].get("scale", 1.0))
	_apply_option(phases[index].get("option", {}))
	_cut(phases[index].get("cut", ""))
	samples = {"frame": PackedFloat32Array(), "gpu": PackedFloat32Array(), "cpu": PackedFloat32Array(),
		"fps": PackedFloat32Array(), "draws": PackedFloat32Array(), "primitives": PackedFloat32Array(),
		"process": PackedFloat32Array(), "since": clock, "next_fps": clock + 1.0,
		"node_process": PackedFloat32Array(), "physics": PackedFloat32Array(), "slowest": [],
		"pipelines": {"canvas": 0, "mesh": 0, "surface": 0, "draw": 0, "specialization": 0}}

## Split: hides the named crop layers ("plants", "soil", "collars") and shows the rest.
func _show_layers(hidden: Array) -> void:
	var art = farming.get("_crop_art")
	var groups := {"plants": art._stages.filter(func(layer): return layer != null), "soil": art._soil.values(), "collars": [art._contact]}
	for group: String in groups:
		for layer: Node3D in groups[group]: layer.visible = not group in hidden

func _measure_step(frame_ms: float, process_ms: float, physics_ms: float) -> void:
	if phase < 0 or phase >= phases.size(): return
	# Skip the first half second of a phase: the material switch and the redraw land there.
	if clock - float(samples.since) > 0.5:
		var vp := get_viewport().get_viewport_rid()
		samples.frame.append(frame_ms)
		samples.node_process.append(process_ms)
		samples.physics.append(physics_ms)
		samples.gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		samples.cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
		samples.draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		samples.primitives.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		if clock >= float(samples.next_fps):
			samples.process.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
			samples.fps.append(Performance.get_monitor(Performance.TIME_FPS))
			samples.next_fps = float(samples.next_fps) + 1.0
		var compiled := _pipelines_since()
		for kind: String in compiled: samples.pipelines[kind] += compiled[kind]
		_keep_slow(frame_ms, process_ms, physics_ms, compiled)
		if float(config.get("hitch_ms", 0.0)) > 0.0 and frame_ms >= float(config.hitch_ms):
			printerr("CROP_SWAY_HITCH ", JSON.stringify({"phase": phases[phase].name, "clock": snappedf(clock, 0.01),
				"frame_ms": snappedf(frame_ms, 0.01), "process_ms": snappedf(process_ms, 0.01), "physics_ms": snappedf(physics_ms, 0.01),
				"pipelines": compiled}))
	else:
		_pipelines_since()
	if clock < float(phases[phase].until): return
	if phases[phase].name != "warmup": _finish_phase()
	if phase + 1 < phases.size():
		_begin_phase(phase + 1)
		return
	phase = phases.size()
	walking = false
	_show_layers([])
	get_viewport().scaling_3d_scale = 1.0
	_apply_option({})
	_cut("")
	var summary := {"mode": config.mode, "vsync": config.vsync, "carrots": carrots,
		"crop_instances": farming.get("_crop_art").counts(), "phases": results, "memory": _memory(),
		"renderer": RenderingServer.get_current_rendering_method(), "driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name(), "window": DisplayServer.window_get_size()}
	var file := FileAccess.open(RESULT_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(summary, " "))
	file.close()
	_log("CROP_SWAY_DONE", summary)
	if bool(config.get("quit", false)): get_tree().quit()

func _finish_phase() -> void:
	var frames: PackedFloat32Array = samples.frame
	var elapsed := 0.0
	var slow := 0
	for ms in frames:
		elapsed += ms
		if ms >= SLOW_FRAME_MS: slow += 1
	var result := {"phase": phases[phase].name, "sway": phases[phase].sway, "frames": frames.size(),
		"fps_avg": frames.size() * 1000.0 / maxf(elapsed, 0.001), "frame_ms_avg": elapsed / maxf(frames.size(), 1),
		"frame_ms_p99": _percentile(frames, 0.99), "frame_ms_max": _percentile(frames, 1.0), "frames_over_34ms": slow,
		"script_peak_ms_avg": _mean(samples.process), "script_peak_ms_max": _percentile(samples.process, 1.0), "fps_1pct_low": 1000.0 / maxf(_slowest_mean(frames, 0.01), 0.001),
		"time_fps_avg": _mean(samples.fps), "gpu_ms_avg": _mean(samples.gpu), "gpu_ms_p99": _percentile(samples.gpu, 0.99),
		"cpu_render_ms_avg": _mean(samples.cpu), "draw_calls_avg": _mean(samples.draws),
		"primitives_avg": _mean(samples.primitives), "shakes": int(farming.sway_triggers),
		"process_ms_avg": _mean(samples.node_process), "process_ms_max": _percentile(samples.node_process, 1.0),
		"physics_ms_avg": _mean(samples.physics), "physics_ms_max": _percentile(samples.physics, 1.0), "slowest": samples.slowest,
		"pipelines": samples.pipelines}
	result.merge(_memory())
	results.append(result)
	_log("CROP_SWAY_FPS", result)

## C-267: keeps the phase's SLOWEST_KEPT longest frames, longest first, with their split and where the player was.
func _keep_slow(frame_ms: float, process_ms: float, physics_ms: float, compiled: Dictionary) -> void:
	var slowest: Array = samples.slowest
	if slowest.size() >= SLOWEST_KEPT and frame_ms <= float(slowest[-1].frame_ms): return
	var at: Vector3 = scene.player_position()
	slowest.append({"clock": snappedf(clock, 0.01), "frame_ms": snappedf(frame_ms, 0.01), "process_ms": snappedf(process_ms, 0.01),
		"physics_ms": snappedf(physics_ms, 0.01), "other_ms": snappedf(frame_ms - process_ms - physics_ms, 0.01),
		"at": [snappedf(at.x, 0.1), snappedf(at.z, 0.1)], "waypoint": waypoint,
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT), "nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"pipelines": compiled.keys().map(func(kind): return "%s+%d" % [kind, compiled[kind]])})
	slowest.sort_custom(func(a, b): return float(a.frame_ms) > float(b.frame_ms))
	if slowest.size() > SLOWEST_KEPT: slowest.resize(SLOWEST_KEPT)

## Pipelines compiled since the last call, by kind (only the kinds that grew).
func _pipelines_since() -> Dictionary:
	var grown := {}
	for kind: String in PIPELINES:
		var total := RenderingServer.get_rendering_info(PIPELINES[kind])
		if int(pipelines_seen.get(kind, total)) < total: grown[kind] = total - int(pipelines_seen[kind])
		pipelines_seen[kind] = total
	return grown

func _physics_process(_delta: float) -> void:
	physics_begin_us = Time.get_ticks_usec()

## C-267: the last node of every _process and _physics_process pass; ends the owner's measured spans.
class FrameMarker extends Node:
	var qa: Node
	func _init(owner_qa: Node) -> void:
		qa = owner_qa
		name = "FrameMarker"
		process_priority = 1 << 30
		process_physics_priority = 1 << 30
	func _process(_delta: float) -> void:
		qa.process_end_us = Time.get_ticks_usec()
	func _physics_process(_delta: float) -> void:
		qa.physics_us += Time.get_ticks_usec() - qa.physics_begin_us

static func _mean(values: PackedFloat32Array) -> float:
	var total := 0.0
	for v in values: total += v
	return total / maxf(values.size(), 1)

static func _percentile(values: PackedFloat32Array, share: float) -> float:
	if values.is_empty(): return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[mini(int(share * sorted.size()), sorted.size() - 1)]

## Mean of the slowest `share` of frames (ms): its reciprocal is the "1% low" frame rate.
static func _slowest_mean(values: PackedFloat32Array, share: float) -> float:
	if values.is_empty(): return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var count := maxi(1, int(ceil(sorted.size() * share)))
	var total := 0.0
	for i in count: total += sorted[sorted.size() - 1 - i]
	return total / count

## Record (game seconds): 0-5 still, sway on; 5-22 walking, on; 22-34 walking, off; 34-52 walking closer, on; then
## the app quits. The camera stays on the player; every frame goes to user://frames/ as JPEG.
func _start_record() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	tag = Label.new()
	tag.add_theme_font_size_override(&"font_size", 14)
	tag.add_theme_color_override(&"font_color", Color.WHITE)
	tag.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.8))
	tag.add_theme_constant_override(&"outline_size", 4)
	tag.position = Vector2(16, 140)
	layer.add_child(tag)
	DirAccess.make_dir_recursive_absolute("user://frames")
	_set_sway(true)

func _record_step() -> void:
	var on := clock < 22.0 or clock >= 34.0
	if bool(farming.sway) != on: _set_sway(on)
	walking = clock >= 5.0 and clock < 52.0
	if clock >= 34.0 and float(scene.get("_zoom")) != 0.6:
		scene.set("_zoom", 0.6)
	scene.set("_focus", scene.player_position())
	# The last drawn frame (this frame's state draws after _process).
	var image := get_viewport().get_texture().get_image()
	if image != null: image.save_jpg("user://frames/%05d.jpg" % frame_index, 0.88)
	frame_index += 1
	if clock >= 54.0:
		printerr("CROP_SWAY_RECORDED ", frame_index)
		get_tree().quit()

## Options (C-267): applies `option` (an OPTIONS entry's changes; {} is the game as it is) to the viewport, the sun's
## shadow filter and the crop layers' chunks.
func _apply_option(option: Dictionary) -> void:
	get_viewport().msaa_3d = int(option.get("msaa", game_msaa if game_msaa >= 0 else get_viewport().msaa_3d))
	RenderingServer.directional_soft_shadow_filter_set_quality(int(option.get("shadows",
		ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"))))
	var art = farming.get("_crop_art")
	var layers: Array = art._stages.filter(func(layer): return layer != null) + art._soil.values() + [art._contact]
	# C-269: a build before C-267 has no LOD_BIAS (nor Layer.lod_bias): there the game is Godot's default bias, 1.
	var full = (art.get_script() as Script).get_script_constant_map().get("LOD_BIAS")
	var bias := float(option.get("lod_bias", 1.0 if full == null else full))
	for layer in layers:
		if "lod_bias" in layer: layer.lod_bias = bias
		else:
			for batch: MultiMeshInstance3D in layer.chunks.values(): batch.lod_bias = bias

## Scene split (C-269): leaves out `part` of the scene ("" nothing): the sun's shadow, the ground, the scenery (props
## and the core's obstacles), the meadow, the sky (a plain background instead) or the HUD. What an earlier call left
## out comes back as it was first found.
func _cut(part: String) -> void:
	var sun: DirectionalLight3D = scene.find_children("*", "DirectionalLight3D", false, false)[0]
	var env: Environment = (scene.get("_environment") as WorldEnvironment).environment
	var nodes := {"ground": [scene.get("_ground")], "scenery": [scene.get("_props"), scene.get_node_or_null("CoreObstacles")],
		"meadow": [scene.get_node_or_null("MeadowDrifts")], "hud": [scene.get("_canvas")]}
	if cut_saved.is_empty():
		cut_saved = {"shadow": sun.shadow_enabled, "sky": env.background_mode}
		for key: String in nodes: cut_saved[key] = nodes[key].map(func(node): return node != null and node.visible)
	sun.shadow_enabled = bool(cut_saved.shadow) and part != "shadow"
	env.background_mode = Environment.BG_COLOR if part == "sky" else int(cut_saved.sky)
	for key: String in nodes:
		for i in nodes[key].size():
			if nodes[key][i] != null: nodes[key][i].visible = bool(cut_saved[key][i]) and key != part

## C-269: Godot's own count of the GPU memory it holds (MB).
static func _memory() -> Dictionary:
	var mb := func(info: int): return snappedf(RenderingServer.get_rendering_info(info) / 1048576.0, 0.1)
	return {"video_mem_mb": mb.call(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED),
		"texture_mem_mb": mb.call(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED),
		"buffer_mem_mb": mb.call(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED)}

## C-269: prints `tag` and `value` as JSON on one line, or in LOG_PART_CHARS slices (`<tag> PART i/n`) when longer.
static func _log(tag: String, value: Variant) -> void:
	var text := JSON.stringify(value)
	if text.length() <= LOG_PART_CHARS:
		printerr(tag, " ", text)
		return
	var parts := ceili(text.length() / float(LOG_PART_CHARS))
	for i in parts: printerr("%s PART %d/%d %s" % [tag, i + 1, parts, text.substr(i * LOG_PART_CHARS, LOG_PART_CHARS)])

## Option shots (C-267): per option and zoom, the change applied, the camera held on the standing player and the frame
## drawn SHOT_SETTLE_FRAMES later saved; after the last one the app quits.
func _option_shots_step() -> void:
	var count := OPTIONS.size() * OPTION_SHOT_ZOOMS.size()
	if shot >= count or clock < OPTION_SHOTS_AFTER_S: return
	var option: Array = OPTIONS[shot / OPTION_SHOT_ZOOMS.size()]
	var zoom: float = OPTION_SHOT_ZOOMS[shot % OPTION_SHOT_ZOOMS.size()]
	if shot_frames == 0:
		_set_sway(false)
		_apply_option(option[1])
	scene.set("_zoom", zoom)
	scene.set("_focus", scene.player_position())
	shot_frames += 1
	if shot_frames <= SHOT_SETTLE_FRAMES: return
	var image := get_viewport().get_texture().get_image()
	var file := "opt-%s-zoom%s.png" % [option[0], zoom]
	if image != null: image.save_png("user://shots/" + file)
	printerr("CROP_SWAY_SHOT ", JSON.stringify({"name": file, "option": option[0], "zoom": zoom,
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}))
	shot += 1
	shot_frames = 0
	if shot >= count:
		_apply_option({})
		printerr("CROP_SWAY_SHOTS ", count)
		get_tree().quit()

## Shots: each still's sway and zoom are set, the camera held on the standing player, and the frame drawn
## SHOT_SETTLE_FRAMES later saved; after the last one the app quits.
func _shots_step() -> void:
	if shot >= SHOTS.size(): return
	var take: Array = SHOTS[shot]
	if shot_frames == 0: _set_sway(bool(take[1]))
	scene.set("_zoom", float(take[2]))
	scene.set("_focus", scene.player_position())
	shot_frames += 1
	if shot_frames <= SHOT_SETTLE_FRAMES: return
	var image := get_viewport().get_texture().get_image()
	if image != null: image.save_png("user://shots/%s.png" % take[0])
	printerr("CROP_SWAY_SHOT ", JSON.stringify({"name": take[0], "sway": take[1], "zoom": take[2],
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)}))
	shot += 1
	shot_frames = 0
	if shot >= SHOTS.size():
		printerr("CROP_SWAY_SHOTS ", SHOTS.size())
		get_tree().quit()
