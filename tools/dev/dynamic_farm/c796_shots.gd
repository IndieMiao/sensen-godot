extends SceneTree
## SEN-C-796 pictures for PM Office (the card asks for the spots' place and look on phone-width frames): the Aquatic Park pier
## on the device stand-in save (no server, no map) at Fishing 7 with the Carbon Rod, so the Dock … Deep Water signs are open
## and Night Rail … Salmon Point locked. Frames: arrival at the foot; the middle of the arm; the belvedere; a tap on the water
## by Night Rail (Lv9, locked: the walk goes to the nearest open spot); a catch at Deep Water (the first bite lands, auto reel;
## its coins after the fish; 0.9 coins carried in the save so even a carp shows them). Desktop
## frames by script, not device evidence; a 360 × 800 view drawn × 3 (1080 × 2400).
##   xvfb-run -a -s "-screen 0 1200x2500x24" godot --path . --resolution 1080x2400 \
##     --script res://tools/dev/dynamic_farm/c796_shots.gd -- <empty out dir>
## SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-c796"
const SCALE := 3
## A point on the fishing edge in each spot (tests/dynamic_farm/test_parcel_fishing.gd _spots, the shared cases' AT).
const AT := {"dock": [2.21, 6.3], "spinner_point": [-1.52, 5.75], "mackerel_run": [4.55, 2.74], "deep_water": [1.0, 0.93],
	"night_rail": [8.43, 0.98], "reed_corner": [5.49, -2.14], "worm_bank": [12.27, 2.12], "deep_channel": [10.89, -2.77],
	"eel_rocks": [16.22, 1.88], "salmon_point": [16.06, -2.49]}
var out := ""
var _t0 := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(400).timeout.connect(func():
		push_error("c796_shots timed out")
		quit(1))
	root.size = Vector2i(360 * SCALE, 800 * SCALE)
	root.content_scale_size = Vector2i(360, 800)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	# Full motion: under reduced motion the catch line over the head fades at once (UiMotion.float_text).
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	_t0 = Time.get_ticks_msec()
	var store := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	store.now_ms = func() -> int: return start + Time.get_ticks_msec() - _t0
	var rules := ParcelFarm.rules()
	var xp7 := float(rules.skills.list.fishing.xp[5])   # Fishing 7 exactly
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"rod_starter": 1, "rod_carbon": 1}, "welcomed_at": start - 30 * 86400000, "coins": 820, "level": 4,
		"energy": {"value": 200, "at": start, "rested_on": null}, "skills": {"xp": {"fishing": xp7}, "firsts": []},
		"fishing": {"cast": null, "casts": 0, "caught": {}, "landed_at": null, "gifted_at": start - 86400000,
			"bought": {"day": null, "counts": {}}, "last": null, "bites": 0, "carry": 0.9}}), 1)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	root.add_child(pier)
	pier.panel.auto_play = true
	await _until(func(): return not pier.farm.is_empty(), 30.0)
	await _frames(60)
	await _shot("01_arrival_foot")
	for stop in [["02_arm_middle", "night_rail"], ["03_belvedere", "worm_bank"]]:
		pier.walk_to(_deck(AT[stop[1]]))
		await _until(func(): return not pier.actor.mover.is_moving(), 30.0)
		await _frames(60)
		await _shot(stop[0])
	# By Night Rail (Lv9, locked at Fishing 7) a tap on the water walks to the nearest open spot instead (Deep Water's
	# neighbour side or Mackerel Run): the frame after the walk shows where the line went in.
	pier._cast_toward(_water(pier, AT.night_rail), false)
	await _until(func(): return pier.panel.visible, 30.0)
	await _frames(40)
	print("C796_SHOTS from night rail cast at: ", pier.cast_spot())
	await _shot("04_tap_by_locked_night_rail")
	await pier.panel.close()
	await _frames(10)
	# A catch at Deep Water (Lv7, the Carbon Rod in the bag): walked there first; the first bite lands; its coins after the fish.
	pier.walk_to(_deck(AT.deep_water))
	await _until(func(): return not pier.actor.mover.is_moving(), 30.0)
	await _frames(10)
	pier._cast_toward(_water(pier, AT.deep_water), false)
	await _until(func(): return pier.panel.visible, 30.0)
	print("C796_SHOTS deep water cast at: ", pier.cast_spot())
	await _until(func(): return pier.panel.phase == "playing" and int(pier.panel.model.get("step", 0)) > 30, 40.0)
	await _shot("05_reel_deep_water")
	var said := {}
	pier.panel.stowed.connect(func(line: Dictionary): said.merge(line), CONNECT_ONE_SHOT)
	await _until(func(): return not said.is_empty(), 60.0)
	print("C796_SHOTS catch line: ", said.get("text", ""))
	await _frames(3)
	var f = pier.world_hints.get_node_or_null(^"FishingResult")
	print("C796_SHOTS float: ", f != null, " ", f.modulate.a if f else -1.0, " ", f.position if f else Vector2.ZERO)
	await _shot("06_catch_deep_water")
	print("C796_SHOTS fishing: ", JSON.stringify(ParcelFarm.normalize(store.read().farm).get("fishing")))
	print("C796_SHOTS coins: ", ParcelFarm.normalize(store.read().farm).get("coins"))
	quit(0)

func _deck(p: Array) -> Vector3:
	return Vector3(float(p[0]), 0.0, float(p[1]))

## A point on the water ~2.5 m out from edge point `p` (inside water_polygon, off the deck).
func _water(pier: Node3D, p: Array) -> Vector3:
	var at := Vector2(float(p[0]), float(p[1]))
	for r in [2.5, 3.0, 2.0, 3.5]:
		for a in range(0, 360, 10):
			var w := at + Vector2.from_angle(deg_to_rad(a)) * float(r)
			if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon) \
					and Geometry2D.is_point_in_polygon(at + (w - at) * 0.3, pier.walk_polygon) == false:
				return Vector3(w.x, pier.water_y, w.y)
	return Vector3(at.x, pier.water_y, at.y)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-796_%s.png" % name))
	print("C796_SHOTS ", name)
