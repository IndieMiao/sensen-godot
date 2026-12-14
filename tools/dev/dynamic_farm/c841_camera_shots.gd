extends SceneTree
## C-841 (the owner on SEN-C-817#20: no camera shake while fishing): a whole cast at the pier on the device stand-in save
## (no server, no map), a new account's sure bite reeled by auto play, cast from where pier_splash_shots.gd casts. Every
## frame from the cast to the panel stowing logs the panel's phase and where the deck under the player is on the screen
## (the camera's movement, px); every STRIP_S of the reel and its settling saves a picture (reel_NN.png), for the card's
## before / after strip. Desktop renders, not device evidence.
##   godot --path <project> --rendering-method gl_compatibility --resolution 360x800 \
##     --script res://tools/dev/dynamic_farm/c841_camera_shots.gd -- <empty out dir>
## Writes log.json ({frames: [{t, phase, deck: [x, y]}], by_phase: {phase: {range_px, step_px}}}) and prints
## C841_CAMERA lines: per phase, how far the deck moved over it and the largest move between two frames.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
const START := Vector3(14.2, 0, 2.8)
const POINT := Vector2(12.7, 4.65)
const STRIP_S := 0.1
var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	root.size = Vector2i(360, 800)
	var pier := _open()
	await _until(func(): return not (pier.farm.is_empty() or pier.busy), 30.0)
	await _frames(30)
	_tap(pier)
	var frames := []
	var t := 0.0
	var next_shot := 0.0
	var shots := 0
	while t < 60.0:
		await process_frame
		t += root.get_process_delta_time()
		if not pier.panel.visible: break
		var phase: String = pier.panel.phase
		var deck: Vector2 = pier.cam.unproject_position(pier.actor.position)
		frames.append({"t": snappedf(t, 0.001), "phase": phase, "deck": [snappedf(deck.x, 0.01), snappedf(deck.y, 0.01)]})
		if phase in ["playing", "settling"] and t >= next_shot:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("reel_%02d.png" % shots))
			shots += 1
			next_shot = t + STRIP_S
	var by_phase := {}
	for i in frames.size():
		var f: Dictionary = frames[i]
		var at := Vector2(f.deck[0], f.deck[1])
		var p: Dictionary = by_phase.get(f.phase, {"lo": at, "hi": at, "step_px": 0.0, "frames": 0})
		p.lo = p.lo.min(at)
		p.hi = p.hi.max(at)
		p.frames += 1
		if i > 0 and frames[i - 1].phase == f.phase:
			p.step_px = maxf(p.step_px, at.distance_to(Vector2(frames[i - 1].deck[0], frames[i - 1].deck[1])))
		by_phase[f.phase] = p
	var summary := {}
	for phase in by_phase:
		var p: Dictionary = by_phase[phase]
		summary[phase] = {"frames": p.frames, "range_px": snappedf((p.hi - p.lo).length(), 0.01), "step_px": snappedf(p.step_px, 0.01)}
		print("C841_CAMERA %s frames=%d range_px=%.2f step_px=%.2f" % [phase, p.frames, (p.hi - p.lo).length(), p.step_px])
	var file := FileAccess.open(out.path_join("log.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"frames": frames, "by_phase": summary}, " "))
	file.close()
	print("C841_CAMERA shots=%d" % shots)
	quit()

func _open() -> Node3D:
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	var t0 := Time.get_ticks_msec()
	var local := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	local.now_ms = func() -> int: return start + Time.get_ticks_msec() - t0
	local._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "welcomed_at": start - 86400000,
		"coins": 120, "level": 2, "bag": {}}), 1)   # SEN-C-754 (R6): Fishing opens at farm Lv2
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": local, "parcel_id": PARCEL})
	root.add_child(pier)
	pier.panel.auto_play = true
	return pier

func _tap(pier: Node3D) -> void:
	pier.actor.mover.position = START
	pier.actor.position = START
	pier._focus = START
	pier._place_camera()
	var plan: Dictionary = pier.cast_plan(Vector3(POINT.x, pier.water_y, POINT.y), START)
	if plan.is_empty(): return
	pier.actor.mover.position = plan.origin
	pier.actor.position = plan.origin
	pier.plan = plan
	pier._begin_fishing()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _until(done: Callable, budget_s: float) -> void:
	var played := 0.0
	while not done.call() and played < budget_s:
		await process_frame
		played += root.get_process_delta_time()
