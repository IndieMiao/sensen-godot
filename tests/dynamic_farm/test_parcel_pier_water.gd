extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-372 (C-364#109, advice 1): the pier water's way in, on the real parcel_pier and a local save (on helpers of
## test_parcel_pier.gd). C-364's warm_check.gd, kept as a regression test:
##   samples   C-359's FishingWarm draws the water and the pier's timber with the very mesh and material the pier shows
##             (the Bay's own per-view material, not the scene's unbound subresource; one of the promenade's pieces' own
##             mesh and finish), subpixel, casting no shadow, and lets them go with the warm-up;
##   delayed   the reflection's second render target (BayReflectionCapture) is not there as the pier goes in: it is made
##             only after a drawn frame (the main view with the warm-up in it), and the water turns its reflection on
##             only a draw after that;
##   bounded   the capture stays within bay_reflection's BUDGET, and BUDGET within C-364's 384×512 ceiling (the P0 pond's),
##             whatever the window: a phone's portrait, a small and a large window, landscape.
## Run under both renderers (bay_reflection binds a static sun mask only where the sun casts shadows, which ParcelPier
## turns off under GL Compatibility):
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_water.gd
##   godot --headless --rendering-method gl_compatibility --path . --script res://tests/dynamic_farm/test_parcel_pier_water.gd
## A headless run draws nothing and never sends frame_post_draw (SGODOT-460): there the test draws each frame itself, after
## every node's _process as the engine's own loop would (HeadlessDraw), so the order checked is the same.

const BayReflection = preload("res://scenes/aquatic_park/bay_reflection.gd")
const FINISH_SHADER := "res://assets/aquatic_park/pier_finish.gdshader"
## SEN-C-364's budget: the reflection's capture no larger than the P0 pond's (384×512).
const CEILING := Vector2i(384, 512)

## A headless run's draw: once each frame, after every other node's _process (as the main loop draws after them all).
class HeadlessDraw extends Node:
	func _init() -> void: process_priority = 1 << 20
	func _process(delta: float) -> void: RenderingServer.force_draw(true, delta)

var _draws := 0
var _drawer: Node

func _run() -> void:
	summary = "PARCEL_PIER_WATER"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	RenderingServer.frame_post_draw.connect(func() -> void: _draws += 1)
	if DisplayServer.get_name() == "headless":
		_drawer = HeadlessDraw.new()
		root.add_child(_drawer)
	print("%s renderer=%s display=%s" % [summary, RenderingServer.get_current_rendering_method(), DisplayServer.get_name()])
	var size := root.size
	root.size = Vector2i(360, 800)   # a 20:9 phone (1080×2400) in the game's 360-wide view
	await _way_in()
	await _bounded()
	root.size = size
	if _drawer: _drawer.free()
	_finish(router, real_router)

## The bay's capture, or null before it is made.
func _capture(bay: MeshInstance3D) -> SubViewport:
	return bay.get_node_or_null("BayReflectionCapture") as SubViewport

func _mirror_on(bay: MeshInstance3D) -> bool:
	return bay.material_override.get_shader_parameter("have_mirror") == true

func _way_in() -> void:
	var pier := _open_pier(_flaky("water_way_in"))
	var bay := pier.pier.get_node("Bay") as MeshInstance3D
	var promenade: Node = pier.pier.get_node("Promenade")
	var warm: Node3D = pier.cam.get_node_or_null("FishingWarm")
	var water := warm.get_node_or_null("BaySurface") as MeshInstance3D if warm else null
	var finish := warm.get_node_or_null("PierFinish") as MeshInstance3D if warm else null
	var surface: ShaderMaterial = bay.material_override
	_check(bay.get_script() == BayReflection and surface != null and surface == bay.surface and bay.get_active_material(0) == surface,
		"samples: the bay draws its own per-view material (material_override, bay_reflection's surface)")
	_check(water != null and finish != null, "samples: the warm-up draws the water and the pier's timber on the way in")
	if water != null:
		_check(water.mesh == bay.mesh and water.material_override == surface and water.get_active_material(0) == surface,
			"samples: the water sample is the bay's very mesh and material")
		_check(water.material_override != bay.mesh.surface_get_material(0),
			"samples: … not the scene's unbound water subresource (%s)" % bay.mesh.surface_get_material(0))
	if finish != null:
		var same: MeshInstance3D = null
		for piece: MeshInstance3D in promenade.find_children("*", "MeshInstance3D", true, false):
			if piece.mesh == finish.mesh and piece.get_active_material(0) == finish.material_override: same = piece
		var shader: Shader = (finish.material_override as ShaderMaterial).shader if finish.material_override is ShaderMaterial else null
		_check(same != null and shader != null and shader.resource_path == FINISH_SHADER,
			"samples: the timber sample is a promenade piece's very mesh (vertex format) and pier_finish material (%s)" % same)
	for sample: MeshInstance3D in [water, finish]:
		if sample == null: continue
		_check(sample.visible and sample.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and sample.scale.x * sample.mesh.get_aabb().size.length() <= 0.000101,
			"samples: %s is drawn subpixel (%.6f m across) and casts no shadow" % [sample.name, sample.scale.x * sample.mesh.get_aabb().size.length()])
	# As the pier goes in: no second render target yet, the bay not processing, the reflection off.
	_check(_capture(bay) == null, "delayed: no capture viewport as the pier goes in")
	_check(not bay.is_processing(), "delayed: the bay waits for a drawn frame before it processes")
	_check(not _mirror_on(bay), "delayed: the water's reflection is off until its capture has drawn")
	# Then frame by frame: the draws, the capture's making and the reflection's turning on, in order.
	var log: Array[String] = []
	var warm_drawn := [false]
	var gone: WeakRef = weakref(warm)
	# Connected before the bay's own _enable_texture: what a draw drew with, before anything after it turns the mirror on.
	var on_draw := func() -> void:
		if _mirror_on(bay) and not "mirror" in log: log.append("mirror")
		log.append("draw")
		if log.count("draw") == 1: warm_drawn[0] = gone.get_ref() != null and water != null and water.is_visible_in_tree()
	RenderingServer.frame_post_draw.connect(on_draw)
	bay.child_entered_tree.connect(func(node: Node) -> void: if node.name == "BayReflectionCapture": log.append("capture"))
	var draws_at := _draws
	var frames := 0
	while frames < 240 and not (_mirror_on(bay) and gone.get_ref() == null):
		await process_frame
		frames += 1
		if _mirror_on(bay) and not "mirror" in log: log.append("mirror")
	RenderingServer.frame_post_draw.disconnect(on_draw)
	print("%s way in: %s (%d frames)" % [summary, " ".join(log), frames])
	_check(_draws > draws_at, "delayed: frames were drawn (%d)" % (_draws - draws_at))
	var made := log.find("capture")
	var on := log.find("mirror")
	_check(made > 0 and log.slice(0, made).has("draw"), "delayed: the capture is made only after a drawn frame (%s)" % " ".join(log))
	_check(warm_drawn[0], "delayed: that first drawn frame had the warm-up's samples in it")
	_check(on > made and log.slice(made, on).has("draw"), "delayed: the reflection turns on only after the capture has drawn (%s)" % " ".join(log))
	_check(gone.get_ref() == null, "samples: the warm-up and its samples go once drawn")
	var capture := _capture(bay)
	_check(capture != null and surface.get_shader_parameter("pier_reflection") == capture.get_texture(),
		"delayed: the water reads that capture's texture")
	_check(bay.material_override == surface and bay.get_active_material(0) == surface, "samples: the bay keeps the material the warm-up drew")
	var compat := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	var mask := float(surface.get_shader_parameter("use_sun_mask"))
	_check(is_equal_approx(mask, 0.0 if compat else 1.0),
		"renderer: the baked sun mask is on only where the sun casts shadows (%s: mask %.3f)" % [RenderingServer.get_current_rendering_method(), mask])
	await _until_read(pier)
	await _drop(pier)

## The capture within budget at every window, resized while the pier is open (bay_reflection resizes its capture).
func _bounded() -> void:
	var budget: Vector2i = BayReflection.BUDGET
	_check(budget.x <= CEILING.x and budget.y <= CEILING.y, "bounded: the budget %s is within the card's %s" % [budget, CEILING])
	var pier := _open_pier(_flaky("water_bounded"))
	var bay := pier.pier.get_node("Bay") as MeshInstance3D
	await _until_read(pier)
	for window: Vector2i in [Vector2i(360, 800), Vector2i(450, 800), Vector2i(1080, 2400), Vector2i(2400, 1080), Vector2i(200, 200), Vector2i(360, 800)]:
		root.size = window
		var frame := Vector2.ZERO
		var at := Vector2i.ZERO
		var waited := 0
		# The capture follows a new frame at the next update (at most every bay_reflection.INTERVAL).
		while waited < 120:
			await process_frame
			waited += 1
			frame = bay.get_viewport().get_visible_rect().size
			var capture := _capture(bay)
			at = capture.size if capture else Vector2i.ZERO
			if capture and is_equal_approx(bay.last_frame.x, frame.x) and is_equal_approx(bay.last_frame.y, frame.y): break
		var want := Vector2i((frame * minf(budget.x / frame.x, budget.y / frame.y)).round()).max(Vector2i(2, 2))
		print("%s window %s view %s capture %s" % [summary, window, frame, at])
		_check(at == want, "bounded: window %s (view %s): the capture %s fills the budget at the view's shape (%s)" % [window, frame, at, want])
		_check(at.x > 0 and at.x <= budget.x and at.y <= budget.y and at.x <= CEILING.x and at.y <= CEILING.y,
			"bounded: window %s: the capture %s within %s and %s" % [window, at, budget, CEILING])
	_check(pier.pier.get_node("Bay").find_children("*", "SubViewport", true, false).size() == 1, "bounded: one capture, resized, never another")
	await _drop(pier)
