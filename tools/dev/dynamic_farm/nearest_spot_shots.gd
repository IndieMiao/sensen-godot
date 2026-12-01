extends SceneTree
## C-297 review pictures of fishing from the nearest spot at the Aquatic Park pier, on the device stand-in save (no server,
## no map): from the entrance a tap on the water far out beyond the belvedere fishes from the nearest spot at the foot of
## the pier (01), not from the belvedere by the tap as before C-297; then the save answers the next cast as the server
## does when someone else holds that spot (SPOT_TAKEN) and the player walks on to the next free spot and casts there (02,
## the other player drawn as a second figure on the taken spot: the pier itself shows no other players yet). The plans
## (where each tap stood and cast, every spot that fishes) go to plans.json for the top-down diagram. Not device evidence.
##   xvfb-run -a godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/nearest_spot_shots.gd -- <empty out dir>
## SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
var out := ""
var _t0 := 0

## The save behind the pier, refusing the next `crowd` casts as someone else's spot (the server's SPOT_TAKEN).
class CrowdStore extends RefCounted:
	var inner: RefCounted
	var crowd := 0
	var spots: Array = []
	func _init(store: RefCounted) -> void: inner = store
	func read() -> Dictionary: return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary:
		await (Engine.get_main_loop() as SceneTree).process_frame
		for c: Dictionary in commands:
			if str(c.type) != "cast_line": continue
			spots.append(c.get("spot"))
			if crowd > 0:
				crowd -= 1
				var now: Dictionary = inner.read()
				return {"ok": false, "code": "SPOT_TAKEN", "index": 0, "detail": {"taken": [c.get("spot")], "spacing_m": 1.0},
					"farm": now.farm, "farm_version": now.farm_version, "server_time": now.server_time}
		return inner.send(base_version, commands)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(360, 800)
	_t0 = Time.get_ticks_msec()
	var local := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	local.now_ms = func() -> int: return start + Time.get_ticks_msec() - _t0
	local._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {}, "welcomed_at": start - 86400000, "coins": 120, "level": 2}), 1)
	var store := CrowdStore.new(local)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	root.add_child(pier)
	pier.panel.auto_play = false
	await _frames(60)
	var report := {"entrance": [pier.actor.position.x, pier.actor.position.z], "spots": [], "plans": []}
	for at: Vector2 in pier.fish_spots(): report.spots.append([at.x, at.y])
	# 01: far water east of the belvedere, tapped from the entrance (as a tap far up the screen lands).
	var far := Vector3(20.0, pier.water_y, 0.0)
	var old := _old_edge_point(pier, far)
	var first: Dictionary = pier.cast_plan(far)
	report.plans.append({"name": "far tap from the entrance", "from": report.entrance, "tap": [far.x, far.z], "spot": first.spot,
		"target": [first.target.x, first.target.z], "before_c297": [old.x, old.y]})
	pier.plan = first
	pier.walk_to(first.origin)
	await _until(func(): return pier.panel.visible and pier.panel.phase == "waiting", 30.0)
	await _frames(40)
	await _shot("01_far_tap_nearest_spot")
	await pier.panel.close()
	await _frames(10)
	# 02: someone else holds that spot: the next cast is refused (SPOT_TAKEN) and the player walks on to the next free spot.
	store.crowd = 1
	var other: Node3D = (load("res://scenes/p0/p0_actor.gd") as GDScript).new()   # at run time: P0Actor uses autoloads
	other.name = "OtherPlayer"
	pier.add_child(other)
	other.setup(pier.bp, pier.grid, pier.cam, first.origin)
	other.face(first.target)
	pier.plan = pier.cast_plan(far)
	pier._begin_fishing()
	await _until(func(): return store.spots.size() >= 3 and pier.panel.visible and pier.panel.phase == "waiting", 30.0)
	await _frames(40)
	var second: Array = store.spots[2] if store.spots.size() > 2 else []
	report.plans.append({"name": "the same tap with the spot taken", "from": first.spot, "tap": [far.x, far.z], "spot": second,
		"taken": first.spot, "target": [pier.panel.landing.x, pier.panel.landing.z]})
	await _shot("02_spot_taken_moves_aside")
	await pier.panel.close()
	# Taps either side of the belvedere, from its middle (for the diagram).
	for t in [Vector3(14.0, pier.water_y, -6.5), Vector3(14.0, pier.water_y, 6.0)]:
		var p: Dictionary = pier.cast_plan(t, Vector3(14.0, 0, 0))
		report.plans.append({"name": "from the belvedere's middle", "from": [14.0, 0.0], "tap": [t.x, t.z], "spot": p.spot, "target": [p.target.x, p.target.z]})
	var f := FileAccess.open(out.path_join("plans.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, " "))
	f.close()
	print("nearest spot shots: ", JSON.stringify(report.plans))
	quit()

## Where the pier stood for a tap before C-297: the point of fish_edge nearest the tap.
func _old_edge_point(pier: Node3D, w: Vector3) -> Vector2:
	var t := Vector2(w.x, w.z)
	var edge: PackedVector2Array = pier.fish_edge
	var best := edge[0]
	for i in edge.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(t, edge[i], edge[i + 1])
		if q.distance_squared_to(t) < best.distance_squared_to(t): best = q
	return best

func _frames(n: int) -> void:
	for i in n: await process_frame

func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-297_%s.png" % name))
