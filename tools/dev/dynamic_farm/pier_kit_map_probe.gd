extends SceneTree
## C-376: a pier's first visit in a fresh process, after the map phase, with and without the map's kit warm-up
## (PierKitWarmup). Both modes first run C-352's FarmWarmup to its end, as the map does; "map" then draws the fishing kit
## under a stand-in map (always idle) to its end, puts the map away and opens the pier; "none" opens the pier straight
## after FarmWarmup (the kit drawn by the pier itself: cold, step by step after ready, C-368); "hot" as "none" with the
## mark of an earlier run's drawing (C-368's hot visit: the whole kit drawn on the way in). Reports the map phase's
## frames (kit warm-up), the pier's way in (add_child to ready), every frame after ready for FRAMES_AFTER frames over
## HITCH_MS, and one cast's first frames (tap, open, the two after). Desktop renders, not device evidence: under Xvfb GL is
## Mesa's llvmpipe and Vulkan lavapipe.
##   SENSEN_OFFLINE=1 MESA_SHADER_CACHE_DISABLE=true xvfb-run -a godot --path <project> --rendering-method \
##     gl_compatibility --resolution 360x800 --script res://tools/dev/dynamic_farm/pier_kit_map_probe.gd -- <empty out dir> map|none|hot
## (Vulkan: --rendering-method mobile --rendering-driver vulkan, with VK_ICD_FILENAMES pointing at lavapipe.)
## Each run needs a fresh user dir's shader cache to be a first visit: point the project's user dir somewhere empty
## (HOME / XDG_DATA_HOME) per run.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const FarmWarmup = preload("res://modules/dynamic_farm/farm_warmup.gd")
const KitWarmup = preload("res://scenes/dynamic_farm/pier_kit_warmup.gd")
const PARCEL := "p-review"
const HITCH_MS := 50.0
const FRAMES_AFTER := 60
const START := Vector3(14.2, 0, 2.8)
const POINT := Vector2(12.7, 4.65)
var out := ""
var mode := "map"
var _last_us := 0
var _frame_ms: Array = []
var _logging := false

func _initialize() -> void:
	_run.call_deferred()

func _process(_dt: float) -> bool:
	var now := Time.get_ticks_usec()
	if _last_us > 0 and _logging: _frame_ms.append(snappedf(float(now - _last_us) / 1000.0, 0.1))
	_last_us = now
	return false

func _log() -> Array:
	var got := _frame_ms.duplicate()
	_frame_ms.clear()
	return got

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	mode = args[1] if args.size() > 1 else "map"
	var report := {"mode": mode, "method": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(), "adapter": RenderingServer.get_video_adapter_name(),
		"window": str(DisplayServer.window_get_size())}
	print("INFO ", JSON.stringify(report))
	# The map phase: FarmWarmup, then (map) the kit.
	var map := Node.new()
	map.name = "StandInMap"
	root.add_child(map)
	await _frames(5)
	_logging = true
	FarmWarmup.start()
	while FarmWarmup.pending(): await process_frame
	report["farm_warmup_frames"] = _log().size()
	if mode == "map":
		var node: Node = KitWarmup.start(map, func() -> bool: return true)
		node.mark_file = out.path_join("map_mark.txt")
		var gone: WeakRef = weakref(node)
		while gone.get_ref() != null: await process_frame
		var frames := _log()
		report["kit_warmup_frames"] = frames.size()
		report["pipelines_after_kit"] = _pipelines()
		report["kit_warmup_max_ms"] = frames.max() if not frames.is_empty() else 0.0
		report["kit_warmup_over_hitch"] = frames.filter(func(ms: float) -> bool: return ms > HITCH_MS)
	map.process_mode = Node.PROCESS_MODE_DISABLED
	await _frames(30)
	_log()
	# The pier.
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	var t0 := Time.get_ticks_msec()
	var local := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	local.now_ms = func() -> int: return start + Time.get_ticks_msec() - t0
	local._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": start - 86400000,
		"coins": 120}), 1)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": local, "parcel_id": PARCEL})
	pier.kit_mark_path = out.path_join("pier_mark.txt")
	if mode == "hot": KitWarmup.mark(pier.kit_mark_path)   # C-368's hot visit: the mark of an earlier run, nothing drawn on the map
	report["pipelines_before_pier"] = _pipelines()
	var in_us := Time.get_ticks_usec()
	root.add_child(pier)
	pier.panel.auto_play = true
	report["kit_state"] = "ready" if pier.kit_ready else "hot" if pier.kit_hot else "cold"
	while not pier._settled: await process_frame
	report["way_in_ms"] = snappedf(float(Time.get_ticks_usec() - in_us) / 1000.0, 0.1)
	report["way_in_frames"] = _log()
	report["pipelines_at_ready"] = _pipelines()
	await _frames(FRAMES_AFTER)
	var after := _log()
	report["pipelines_after_ready"] = _pipelines()
	report["after_ready_max_ms"] = after.max()
	report["after_ready_over_hitch"] = []
	for i in after.size():
		if after[i] > HITCH_MS: report.after_ready_over_hitch.append({"frame": i + 1, "ms": after[i]})
	# One cast: the tap's frame, the opening one and the two after.
	pier.actor.mover.position = START
	pier.actor.position = START
	var plan: Dictionary = pier.cast_plan(Vector3(POINT.x, pier.water_y, POINT.y), START)
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	await _frames(2)
	_log()
	pier.plan = plan
	pier._begin_fishing()
	await _frames(4)
	report["cast_frames_ms"] = _log()
	report["pipelines_after_cast_open"] = _pipelines()
	await _until(func() -> bool: return pier.panel.phase == "result", 90.0)
	report["cast_result"] = pier.panel.phase
	_logging = false
	var f := FileAccess.open(out.path_join("probe_%s_%s.json" % [mode, report.method]), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("REPORT ", JSON.stringify(report))
	quit()

## Pipelines compiled so far (Forward Mobile; 0 under GL Compatibility), by where the engine compiled them.
func _pipelines() -> Dictionary:
	return {"canvas": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_CANVAS),
		"mesh": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_MESH),
		"surface": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SURFACE),
		"draw": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_DRAW),
		"specialization": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION)}

func _frames(n: int) -> void:
	for i in n: await process_frame

func _until(done: Callable, budget_s: float) -> void:
	var played := 0.0
	while not done.call() and played < budget_s:
		await process_frame
		played += root.get_process_delta_time()
