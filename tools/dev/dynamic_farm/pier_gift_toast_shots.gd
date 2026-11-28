extends SceneTree
## C-268 review pictures of the Starter Rod toast at the pier, on the device stand-in save (no server, no map):
##   A — the save's reads on the way in all fail (C-256), so a tap on the water reads again, gives the rod and casts at
##       once: the toast comes up with the fishing panel (C-261#58: it lay under the Wait key);
##   B — a first visit whose read works: the toast on arrival, no panel (where it was before C-268).
## Not device or map evidence; the model is SEN-C-233's when the build has it.
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/pier_gift_toast_shots.gd -- <empty out dir> [tag]
## Run with a display (or a virtual one: xvfb-run); SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
var out := ""
var tag := ""
var _t0 := 0

## The stand-in save behind a line whose next `fail_reads` reads time out (ApiClient's NETWORK).
class FlakyStore extends RefCounted:
	var inner: RefCounted
	var fail_reads := 0
	func _init(store: RefCounted) -> void: inner = store
	func read() -> Dictionary:
		await (Engine.get_main_loop() as SceneTree).process_frame
		if fail_reads > 0:
			fail_reads -= 1
			return {"ok": false, "code": "NETWORK", "index": 0}
		return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary:
		await (Engine.get_main_loop() as SceneTree).process_frame
		return inner.send(base_version, commands)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	tag = args[1] if args.size() > 1 else ""
	var size := Vector2i(DisplayServer.window_get_size())
	root.size = size
	_t0 = Time.get_ticks_msec()
	# A: every read on the way in fails; the tap on the water reads again, gives the rod and casts.
	var store := _store("a")
	store.fail_reads = 3
	var pier := _open(store)
	await _until(func(): return pier.toast.current_text() == "Could not reach your farm.", 15.0)
	var spot := _spot(pier)
	pier.tap_scene(pier.cam.unproject_position(spot))
	await _until(func(): return pier.panel.visible, 30.0)
	await _frames(20)
	await _shot("A_gift_with_panel")
	await _close(pier)
	# B: a first visit that reads at once: the gift's toast on arrival.
	pier = _open(_store("b"))
	await _until(func(): return pier.toast.current_text().begins_with("Received"), 15.0)
	await _frames(20)
	await _shot("B_gift_on_arrival")
	await _close(pier)
	quit()

func _store(name: String) -> FlakyStore:
	var dir := out.path_join("save_" + name)
	DirAccess.make_dir_recursive_absolute(dir)
	var inner := LocalStore.new(PARCEL, dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	inner.now_ms = func() -> int: return start + Time.get_ticks_msec() - _t0
	inner._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": start - 86400000, "coins": 40, "level": 2}), 1)
	return FlakyStore.new(inner)

func _open(store: FlakyStore) -> Node3D:
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	pier.read_retry_s = 0.05
	root.add_child(pier)
	return pier

func _close(pier: Node3D) -> void:
	if pier.panel.visible: await pier.panel.close()
	await _until(func(): return not pier.busy and not pier._reading, 10.0)
	root.remove_child(pier)
	pier.free()
	await _frames(5)

## A point on the water off the edge, a quarter of the way along it.
func _spot(pier: Node3D) -> Vector3:
	var edge: PackedVector2Array = pier.fish_edge
	var total := 0.0
	for i in edge.size() - 1: total += edge[i].distance_to(edge[i + 1])
	var left := total * 0.25
	for i in edge.size() - 1:
		var seg := edge[i].distance_to(edge[i + 1])
		if left > seg:
			left -= seg
			continue
		var along: Vector2 = (edge[i + 1] - edge[i]).normalized()
		var at: Vector2 = edge[i] + along * left
		for side in [1.0, -1.0]:
			var w: Vector2 = at + Vector2(-along.y, along.x) * float(side) * 2.5
			if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon):
				return Vector3(w.x, pier.water_y, w.y)
		break
	return Vector3.ZERO

func _frames(n: int) -> void:
	for i in n: await process_frame

func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var file := "C-268_%s%s_%dx%d.png" % [name, ("_" + tag) if tag != "" else "", root.size.x, root.size.y]
	root.get_texture().get_image().save_png(out.path_join(file))
	print("shot ", file)
