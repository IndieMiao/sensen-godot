extends SceneTree
## C-351 review pictures of the pier's fishing splash (SEN-C-349's, played by FishingPresentation) on the device stand-in
## save (no server, no map), cast from where SEN-C-349's in-game pictures were; desktop renders, not device evidence.
## A new account's sure bite (C-252: it cannot get away, so the reel is held and let go by hand), then a plain bite
## reeled the wrong way:
##   01 waiting (WAIT rings)       02 the bite (BITE)            03 the reel's start (LIFT)
##   04 reeling, held (REEL 100 %) 05 reeling, let go (REEL 60 %) 06 the catch leaves the water (BREACH)
##   07 a fish gets away (ESCAPE)
## Also writes log.json: what the splash and its sounds did, in order, and where the gauge stood against the rings.
##   SENSEN_OFFLINE=1 xvfb-run -a godot --path <project> --rendering-method gl_compatibility --resolution 720x1600 \
##     --script res://tools/dev/dynamic_farm/pier_splash_shots.gd -- <empty out dir>
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
var out := ""
var report := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(720, 1600)
	var pier := _open("sure", {"bag": {}})
	await _until(func(): return not (pier.farm.is_empty() or pier.busy), 30.0)
	await _frames(30)
	_tap(pier)
	await _until(func(): return pier.panel.visible and pier.panel.phase == "waiting" and is_instance_valid(pier.view) and pier.view._cast_age > 1.6, 40.0)
	await _shot("01_wait")
	await _until(func(): return pier.panel.phase == "hook", 40.0)
	await _seconds(0.15)
	await _shot("02_bite")
	pier.panel._action()
	await _until(func(): return pier.panel.phase == "playing", 20.0)
	await _seconds(0.22)
	await _shot("03_lift")
	await _seconds(1.0)
	pier.panel.held = true
	await _seconds(1.2)
	report["gauge"] = _gauge(pier)
	await _shot("04_reel_held")
	pier.panel.held = false
	await _seconds(1.2)
	await _shot("05_reel_let_go")
	pier.panel.auto_play = true
	await _until(func(): return pier.panel.phase == "result", 60.0)
	await _seconds(0.2)
	await _shot("06_breach")
	report["landed"] = pier.fishing_fx_log.duplicate()
	await _until(func(): return not pier.panel.visible, 10.0)
	await _seconds(1.0)
	root.remove_child(pier)
	pier.free()
	# A plain bite (past the two sure ones) hooked and reeled against the fish until it gets away.
	pier = _open("plain", {"bag": {"rod_starter": 1}, "fishing": {"cast": null, "casts": 2, "caught": {}, "landed_at": null,
		"gifted_at": 0, "bought": {"day": null, "counts": {}}, "last": null, "bites": 2}})
	await _until(func(): return not (pier.farm.is_empty() or pier.busy), 30.0)
	await _frames(30)
	_tap(pier)
	await _until(func():
		if pier.panel.phase == "hook": pier.panel._action()
		return pier.panel.phase in ["playing", "settling", "result"], 60.0)
	await _until(func():
		var m: Dictionary = pier.panel.model
		if pier.panel.phase == "playing" and m.has("fish"): pier.panel.held = float(m.fish) < float(m.bar)
		return pier.panel.phase == "result", 60.0)
	await _seconds(0.12)
	await _shot("07_escape")
	report["escaped"] = pier.fishing_fx_log.duplicate()
	var f := FileAccess.open(out.path_join("log.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("pier splash shots: ", JSON.stringify(report))
	quit()

func _open(tag: String, extra: Dictionary) -> Node3D:
	var dir := out.path_join("save_" + tag)
	DirAccess.make_dir_recursive_absolute(dir)
	var t0 := Time.get_ticks_msec()
	var local := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	local.now_ms = func() -> int: return start + Time.get_ticks_msec() - t0
	var farm := {"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": start - 86400000, "coins": 120}
	farm.merge(extra, true)
	if farm.has("fishing"): farm.fishing.gifted_at = start - 86400000
	local._save(ParcelFarm.normalize(farm), 1)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": local, "parcel_id": PARCEL})
	root.add_child(pier)
	pier.panel.auto_play = true
	return pier

## The cast SEN-C-349's in-game pictures framed (its review capture): the player at START, the line toward POINT.
const START := Vector3(14.2, 0, 2.8)
const POINT := Vector2(12.7, 4.65)
func _tap(pier: Node3D) -> void:
	pier.panel.auto_play = false
	pier.actor.mover.position = START
	pier.actor.position = START
	pier._focus = START
	pier._place_camera()
	var plan: Dictionary = pier.cast_plan(Vector3(POINT.x, pier.water_y, POINT.y), START)
	report["cast_" + str(report.size())] = plan.get("spot")
	if plan.is_empty(): return
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	pier.plan = plan
	pier._begin_fishing()

## The gauge's rect and the reel's rings round the float, on screen, and whether they meet.
func _gauge(pier: Node3D) -> Dictionary:
	var view = pier.view
	var c := Vector3(view.bobber_position.x, pier.water_y, view.bobber_position.z)
	var rings := Rect2(pier.cam.unproject_position(c), Vector2.ZERO)
	for k in 16: rings = rings.expand(pier.cam.unproject_position(c + Vector3(cos(TAU * k / 16.0), 0, sin(TAU * k / 16.0)) * 1.05))
	var g: Rect2 = pier.panel._gauge.get_global_rect()
	return {"gauge": str(g), "rings": str(rings), "player": str(pier.panel.player_rect), "meet": g.intersects(rings)}

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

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
