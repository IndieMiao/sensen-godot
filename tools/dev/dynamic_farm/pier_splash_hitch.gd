extends SceneTree
## C-359: single-frame hitches around the pier's fishing splash. Five casts in a row on one pier (the game's way), each
## hooked at the bite and reeled by the panel itself, on the device stand-in save (no server, no map). Every frame longer
## than HITCH_MS is listed with the fishing phase and the splash's last entry, then a per-cast summary (the same loop as
## C-351's device harness, attachment-3501's `repeat` mode). Desktop renders,
## not device evidence; under Xvfb the GL renderer is Mesa's software one.
##   SENSEN_OFFLINE=1 MESA_SHADER_CACHE_DISABLE=true xvfb-run -a godot --path <project> --rendering-method \
##     gl_compatibility --resolution 360x800 --script res://tools/dev/dynamic_farm/pier_splash_hitch.gd -- <empty out dir> \
##     [splash|no_splash]
## no_splash: the same pier with its splash off (ParcelPier.splash_fx), the control. MESA_SHADER_CACHE_DISABLE: Mesa
## otherwise keeps compiled programs on disk between runs (and within one, by source), which hides a shader built again;
## a phone's GL driver may not. Also prints, after each cast, whether the splash's scene and shaders are still loaded.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
const CASTS := 5
const HITCH_MS := 50.0
## The cast SEN-C-349's in-game pictures framed: the player at START, the line toward POINT.
const START := Vector3(14.2, 0, 2.8)
const POINT := Vector2(12.7, 4.65)
var out := ""
var splash := true
var pier: Node3D
var cast := -1
var hitches: Array = []
var cached: Array = []
const SPLASH_DIR := "res://assets/dynamic_farm/fishing_splash/"
var _last_us := 0
var _t0_us := 0

func _initialize() -> void:
	_run.call_deferred()

func _process(_dt: float) -> bool:
	var now := Time.get_ticks_usec()
	if _last_us > 0:
		var ms := float(now - _last_us) / 1000.0
		if ms > HITCH_MS: _hitch(ms)
	_last_us = now
	return false

func _hitch(ms: float) -> void:
	var phase := "-"
	var fx := "-"
	if pier != null and is_instance_valid(pier):
		phase = str(pier.panel.phase) if pier.panel.visible else "(walking)"
		var log: Array = pier.fishing_fx_log
		if not log.is_empty(): fx = str(log.back())
	var entry := {"t_ms": (Time.get_ticks_usec() - _t0_us) / 1000, "cast": cast, "ms": snappedf(ms, 0.1), "phase": phase, "fx_last": fx}
	hitches.append(entry)
	print("HITCH ", JSON.stringify(entry))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	splash = args.size() < 2 or args[1] != "no_splash"
	_t0_us = Time.get_ticks_usec()
	print("INFO method=%s driver=%s adapter=%s window=%s splash=%s" % [RenderingServer.get_current_rendering_method(),
		RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name(),
		DisplayServer.window_get_size(), splash])
	pier = _open()
	await _until(func(): return not (pier.farm.is_empty() or pier.busy), 30.0)
	await _frames(30)
	var results := []
	for i in CASTS:
		cast = i
		print("STEP cast %d" % i)
		_tap()
		await _until(func(): return pier.panel.phase == "result", 90.0)
		results.append(pier.panel.last_result())
		await _until(func(): return not pier.panel.visible, 15.0)
		await _seconds(1.5)
		# Whether the splash's scene and shaders outlived the cast (freed, the next cast loads and builds them again).
		cached.append({"cast": i, "scene": ResourceLoader.has_cached(SPLASH_DIR + "fishing_splash.tscn"),
			"surface": ResourceLoader.has_cached(SPLASH_DIR + "surface.gdshader"), "plume": ResourceLoader.has_cached(SPLASH_DIR + "plume.gdshader")})
		print("CACHED ", JSON.stringify(cached.back()))
	cast = -1
	var per_cast := []
	for i in CASTS:
		var mine := hitches.filter(func(h): return h.cast == i)
		per_cast.append({"cast": i, "hitches": mine.size(), "max_ms": mine.map(func(h): return h.ms).max() if not mine.is_empty() else 0.0,
			"at": mine.map(func(h): return "%s/%s %.0f" % [h.phase, h.fx_last, h.ms])})
	var report := {"splash": splash, "method": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name(), "hitch_ms": HITCH_MS, "hitches": hitches, "per_cast": per_cast, "cached_after_cast": cached,
		"results": results, "fx_log": pier.fishing_fx_log.duplicate()}
	var f := FileAccess.open(out.path_join("hitch_%s.json" % ("splash" if splash else "no_splash")), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	for c in per_cast: print("CAST ", JSON.stringify(c))
	quit()

func _open() -> Node3D:
	var dir := out.path_join("save_%d" % Time.get_ticks_msec())
	DirAccess.make_dir_recursive_absolute(dir)
	var t0 := Time.get_ticks_msec()
	var local := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	local.now_ms = func() -> int: return start + Time.get_ticks_msec() - t0
	var farm := {"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": start - 86400000, "coins": 120}
	local._save(ParcelFarm.normalize(farm), 1)
	var p: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	p.setup({"store": local, "parcel_id": PARCEL})
	if "splash_fx" in p: p.splash_fx = splash   # a pier before C-359 has no switch (its splash is always on)
	root.add_child(p)
	p.panel.auto_play = true
	return p

func _tap() -> void:
	pier.panel.auto_play = true
	pier.actor.mover.position = START
	pier.actor.position = START
	pier._focus = START
	pier._place_camera()
	var plan: Dictionary = pier.cast_plan(Vector3(POINT.x, pier.water_y, POINT.y), START)
	if plan.is_empty():
		print("CAST_PLAN empty")
		return
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	pier.plan = plan
	pier._begin_fishing()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _seconds(s: float) -> void:
	var played := 0.0
	while played < s:
		await process_frame
		played += root.get_process_delta_time()

func _until(done: Callable, budget_s: float) -> void:
	var played := 0.0
	while not done.call() and played < budget_s:
		await process_frame
		played += root.get_process_delta_time()
	if not done.call(): print("UNTIL timeout %.0fs" % budget_s)
