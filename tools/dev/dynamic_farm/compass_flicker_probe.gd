extends SceneTree
## C-296: the pier's deck compass (the model's "Dock fittings", SEN-C-233) as the walking camera sees it.
## "depth": the picture held still while only the depth mapping changes, as it does while the camera follows the player
## (fit_ground_depth moves the orthographic camera along its view axis and refits near and far): the camera steps back
## along that axis with near and far moved and stretched to match, so every surface stays where it is on screen. Any
## pixel that changes then is two surfaces fighting over the same depth; the probe counts them in the compass and in a
## patch of plain deck beside it. "moving": the focus moves by fractions of a pixel (the follow camera's easing), and the
## mean change of the compass's centre and of the deck between neighbouring frames (edges moving count here too).
## Each runs as built, with the level of detail off and with shadows off. Desktop render (the Mobile renderer on this
## machine, lavapipe under xvfb), not device evidence.
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/compass_flicker_probe.gd -- <empty out dir>
## Run with a display (or a virtual one: xvfb-run); SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const CameraRules = preload("res://modules/farm/farm_camera.gd")
## The compass's centre in the model's own coordinates (muni_pier.glb, "Dock fittings" node space).
const COMPASS_LOCAL := Vector3(-0.552, 0.01, -0.001)
const FRAMES := 48
const PATCH := 6   # half-width in pixels of the measured squares
var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://compass_probe"
	var dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	root.size = Vector2i(360, 800)
	var store := LocalStore.new("p-probe", dir)
	var start := int(Time.get_unix_time_from_system() * 1000.0)
	store.now_ms = func() -> int: return start + Time.get_ticks_msec()
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": start - 86400000, "coins": 0, "level": 2}), 1)
	var pier: Node3D = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": "p-probe"})
	root.add_child(pier)
	await _frames(30)
	var fittings := _find(pier, "Dock fittings") as MeshInstance3D
	if fittings == null:
		print("COMPASS_PROBE no Dock fittings mesh (stand-in pier?)")
		quit(1)
		return
	var centre: Vector3 = fittings.global_transform * COMPASS_LOCAL
	pier.set_process(false)
	pier.actor.position = centre + Vector3(-0.9, 0, 0.2)
	pier._hud.visible = false
	var sun := _first(pier, "DirectionalLight3D") as DirectionalLight3D
	var variants := [["as_built", {}], ["lod_off", {"lod": 0.0}], ["shadows_off", {"shadows": false}]]
	var report := {}
	for v in variants:
		var opts: Dictionary = v[1]
		root.mesh_lod_threshold = float(opts.get("lod", 1.0))
		sun.shadow_enabled = bool(opts.get("shadows", true))
		report[v[0]] = {"depth": await _depth_only(pier, centre, str(v[0])), "moving": await _measure(pier, centre, str(v[0]))}
	root.mesh_lod_threshold = 1.0
	sun.shadow_enabled = true
	print("COMPASS_PROBE ", JSON.stringify(report))
	var f := FileAccess.open(out.path_join("compass_probe.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	quit()

## The picture held still, the depth mapping changed each frame (FRAMES frames): pixels of the compass (its whole disc)
## and of plain deck (the same size beside it) that differ from the first frame by more than 8/255 in any channel, the
## most in any one frame and in how many frames any did, and the largest change.
func _depth_only(pier: Node3D, centre: Vector3, tag: String) -> Dictionary:
	var cam: Camera3D = pier.cam
	pier._focus = centre + Vector3(0.6, 0, -0.4)
	pier._place_camera()
	var base_pos := cam.position
	var base_near := cam.near
	var base_far := cam.far
	var forward := -cam.global_basis.z
	var first: Image = null
	var worst_c := 0
	var worst_d := 0
	var frames_c := 0
	var frames_d := 0
	var largest := 0.0
	for i in FRAMES:
		var back := 0.37 * i
		var stretch := 1.0 + 0.11 * (i % 7)
		cam.position = base_pos - forward * back
		cam.near = base_near + back
		cam.far = base_near + back + (base_far - base_near) * stretch
		await _frames(2)
		var img := root.get_texture().get_image()
		var at := cam.unproject_position(centre)
		var side := cam.unproject_position(centre + Vector3(1.6, 0, 1.2))
		var r := int(ceil(_px_per_m(cam) * 0.58))
		if first == null:
			first = img
			img.save_png(out.path_join("%s_depth_first.png" % tag))
			var crop0 := img.get_region(Rect2i(Vector2i(at) - Vector2i(40, 40), Vector2i(80, 80)))
			crop0.resize(320, 320, Image.INTERPOLATE_NEAREST)
			crop0.save_png(out.path_join("%s_depth_first_centre_x4.png" % tag))
			continue
		var c := _changed(first, img, at, r)
		var d := _changed(first, img, side, r)
		worst_c = maxi(worst_c, c[0])
		worst_d = maxi(worst_d, d[0])
		largest = maxf(largest, c[1])
		if c[0] > 0: frames_c += 1
		if d[0] > 0: frames_d += 1
		if c[0] > 0 and frames_c == 1:
			var crop := img.get_region(Rect2i(Vector2i(at) - Vector2i(40, 40), Vector2i(80, 80)))
			crop.resize(320, 320, Image.INTERPOLATE_NEAREST)
			crop.save_png(out.path_join("%s_depth_changed_centre_x4.png" % tag))
	return {"compass_changed_px_max": worst_c, "compass_frames_changed": frames_c, "compass_largest_change": snappedf(largest, 0.1),
		"deck_changed_px_max": worst_d, "deck_frames_changed": frames_d, "frames": FRAMES - 1, "compass_radius_px": int(ceil(_px_per_m(cam) * 0.58))}

func _px_per_m(cam: Camera3D) -> float:
	return float(root.size.x) / cam.size   # KEEP_WIDTH

## [pixels within `r` of `at` where `b` differs from `a` by more than 8/255 in a channel, the largest difference (0..255)].
func _changed(a: Image, b: Image, at: Vector2, r: int) -> Array:
	var n := 0
	var top := 0.0
	for y in range(-r, r + 1):
		for x in range(-r, r + 1):
			if x * x + y * y > r * r: continue
			var p := (Vector2i(at.round()) + Vector2i(x, y)).clamp(Vector2i.ZERO, a.get_size() - Vector2i.ONE)
			var ca := a.get_pixelv(p)
			var cb := b.get_pixelv(p)
			var dm := maxf(absf(ca.r - cb.r), maxf(absf(ca.g - cb.g), absf(ca.b - cb.b))) * 255.0
			top = maxf(top, dm)
			if dm > 8.0: n += 1
	return [n, top]

## Moves the focus about the compass by sub-pixel steps (the follow camera's easing), FRAMES frames; returns the mean and
## largest frame-to-frame change (0..255 per channel) of the compass's centre and of plain deck beside it.
func _measure(pier: Node3D, centre: Vector3, tag: String) -> Dictionary:
	var cam: Camera3D = pier.cam
	var prev_c := PackedFloat32Array()
	var prev_d := PackedFloat32Array()
	var sum_c := 0.0
	var sum_d := 0.0
	var max_c := 0.0
	var max_d := 0.0
	var px_m := cam.size / float(root.size.x)   # metres per pixel across (KEEP_WIDTH)
	for i in FRAMES:
		var t := float(i) / FRAMES
		pier._focus = centre + Vector3(cos(t * TAU) * 7.3 * px_m, 0, sin(t * TAU * 2.0) * 5.1 * px_m) + Vector3(0.6, 0, -0.4) * t
		pier._place_camera()
		await _frames(2)
		var img := root.get_texture().get_image()
		var at := cam.unproject_position(centre)
		var beside := cam.unproject_position(centre + Vector3(1.2, 0, 0.9))
		var c := _patch(img, at)
		var d := _patch(img, beside)
		if i == 0 or i == FRAMES / 2:
			img.save_png(out.path_join("%s_%02d.png" % [tag, i]))
			var crop := img.get_region(Rect2i(Vector2i(at) - Vector2i(40, 40), Vector2i(80, 80)))
			crop.resize(320, 320, Image.INTERPOLATE_NEAREST)
			crop.save_png(out.path_join("%s_%02d_centre_x4.png" % [tag, i]))
		if not prev_c.is_empty():
			var dc := _diff(c, prev_c)
			var dd := _diff(d, prev_d)
			sum_c += dc
			sum_d += dd
			max_c = maxf(max_c, dc)
			max_d = maxf(max_d, dd)
		prev_c = c
		prev_d = d
	var n := float(FRAMES - 1)
	return {"centre_mean": snappedf(sum_c / n, 0.01), "centre_max": snappedf(max_c, 0.01),
		"deck_mean": snappedf(sum_d / n, 0.01), "deck_max": snappedf(max_d, 0.01)}

func _patch(img: Image, at: Vector2) -> PackedFloat32Array:
	var out_px := PackedFloat32Array()
	for y in range(-PATCH, PATCH + 1):
		for x in range(-PATCH, PATCH + 1):
			var p := Vector2i(at.round()) + Vector2i(x, y)
			var c := img.get_pixelv(p.clamp(Vector2i.ZERO, img.get_size() - Vector2i.ONE))
			out_px.append_array([c.r * 255.0, c.g * 255.0, c.b * 255.0])
	return out_px

func _diff(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var s := 0.0
	for i in a.size(): s += absf(a[i] - b[i])
	return s / a.size()

func _find(n: Node, name: String) -> Node:
	if n.name == name: return n
	for c in n.get_children():
		var f := _find(c, name)
		if f != null: return f
	return null

func _first(n: Node, cls: String) -> Node:
	if n.is_class(cls): return n
	for c in n.get_children():
		var f := _first(c, cls)
		if f != null: return f
	return null

func _frames(n: int) -> void:
	for i in n: await process_frame
