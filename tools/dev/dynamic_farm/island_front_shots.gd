extends SceneTree
## C-341 review pictures at the Aquatic Park pier, on the device stand-in save (no server, no map). Not device evidence.
##   01 the default view from the entrance, a tap (the ring) on the bay in front of the island at the pier's foot, which
##      lies outside the model's water_polygon: before C-341 it cast nothing and the player stood still;
##   02 after that tap: the player walked to the nearest spot (C-297's rule) and the line is out;
##   03 a plain bite reeled the wrong way until the fish got away: the card says "Fish escaped / No fish this time."
##      (it said "Reeling in…" before C-341).
## Also writes taps.json (the tap, the spot and the line's landing).
##   xvfb-run -a godot --path <project> --resolution 360x640 --script res://tools/dev/dynamic_farm/island_front_shots.gd -- <empty out dir>
## SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(360, 640)
	var t0 := Time.get_ticks_msec()
	var local := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	local.now_ms = func() -> int: return start + Time.get_ticks_msec() - t0
	# Past the account's two sure bites (C-252), so a bite can get away.
	local._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"rod_starter": 1}, "welcomed_at": start - 86400000, "coins": 120, "level": 2,
		"fishing": {"cast": null, "casts": 2, "caught": {}, "landed_at": null, "gifted_at": start - 86400000,
			"bought": {"day": null, "counts": {}}, "last": null, "bites": 2}}), 1)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": local, "parcel_id": PARCEL})
	root.add_child(pier)
	pier.panel.auto_play = false
	await _frames(60)
	var view: Rect2 = pier.get_viewport().get_visible_rect()
	var screen: Vector2 = view.size * Vector2(0.35, 0.86)
	var bay: Vector3 = pier.ground_at(screen, pier.water_y)
	var ring := Marker.new()
	ring.at = screen
	var layer := CanvasLayer.new()
	layer.layer = 100
	layer.add_child(ring)
	root.add_child(layer)
	await _frames(2)
	await _shot("01_default_view_tap_island_front")
	var plan: Dictionary = pier.cast_plan(bay, Vector3.INF, true)
	var report := {"tap_screen": [screen.x, screen.y], "tap_water": [bay.x, bay.z],
		"in_water_polygon": Geometry2D.is_point_in_polygon(Vector2(bay.x, bay.z), pier.water_polygon),
		"on_bay": pier._on_bay(screen, bay), "plan_before_c341": pier.cast_plan(bay).is_empty() == false,
		"spot": plan.get("spot"), "target": [plan.target.x, plan.target.z] if plan.has("target") else null,
		"taken": pier.tap_scene(screen)}
	ring.queue_free()
	await _until(func(): return pier.panel.visible and pier.panel.phase == "waiting", 30.0)
	await _frames(5)
	await _shot("02_walked_to_nearest_spot_and_cast")
	# The bite: hooked at once, then reeled against the fish until it gets away.
	await _until(func():
		if pier.panel.phase == "hook": pier.panel._action()
		return pier.panel.phase in ["playing", "settling", "result"], 30.0)
	var lines := {}
	await _until(func():
		var m: Dictionary = pier.panel.model
		if pier.panel.phase == "playing" and m.has("fish"): pier.panel.held = float(m.fish) < float(m.bar)
		if pier.panel.phase == "settling": lines[pier.panel._status.text] = true
		return pier.panel.phase == "result", 60.0)
	await _frames(30)
	report["while_sending"] = lines.keys()
	report["result_card"] = [pier.panel._notice_heading.text, pier.panel._status.text]
	report["save_last"] = str(pier.farm.get("fishing", {}).get("last"))
	await _shot("03_escaped_result_card")
	var f := FileAccess.open(out.path_join("taps.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("island front shots: ", JSON.stringify(report))
	quit()

## A ring where the tap went.
class Marker extends Control:
	var at := Vector2.ZERO
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_preset(Control.PRESET_FULL_RECT)
	func _draw() -> void:
		draw_arc(at, 14.0, 0.0, TAU, 40, Color(1, 0.25, 0.2), 3.0, true)
		draw_circle(at, 3.0, Color(1, 0.25, 0.2))

func _frames(n: int) -> void:
	for i in n: await process_frame

## Waits on the wall clock (each frame may call `done` for its side effects).
func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-341_%s.png" % name))
