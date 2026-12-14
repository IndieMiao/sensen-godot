extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-372 (C-364#109, advice 1): the pier water's way in, on the real parcel_pier and a local save (on helpers of
## test_parcel_pier.gd). C-364's warm_check.gd, kept as a regression test; SEN-C-833 (owner SEN-C-764#40, LOCK-24 pier
## water 2026-12-14, project memory art/flat-toon-style) made the bay flat paint with white shores and no mirror:
##   samples   C-359's FishingWarm draws the water and the pier's timber with the very mesh and material the pier shows
##             (the bay's flat bay_water material, the one the scene binds to its mesh, no per-view copy; one of the
##             promenade's pieces' own mesh and finish), subpixel, casting no shadow, and lets them go with the warm-up;
##   no mirror the bay has no reflection script, its shader no mirror inputs, and no second render target or camera
##             (SubViewport, Camera3D besides the pier's own) is ever made: not as the pier goes in, not after its
##             frames are drawn, not as the window changes (a phone's portrait, a small and a large window, landscape).
## Run under both renderers (the bay draws the same flat material under each):
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_water.gd
##   godot --headless --rendering-method gl_compatibility --path . --script res://tests/dynamic_farm/test_parcel_pier_water.gd
## A headless run draws nothing and never sends frame_post_draw (SGODOT-460): there the test draws each frame itself, after
## every node's _process as the engine's own loop would (HeadlessDraw), so the order checked is the same.

const WATER_SHADER := "res://scenes/aquatic_park/bay_water.gdshader"
const FINISH_SHADER := "res://assets/aquatic_park/pier_finish.gdshader"
## The old mirror's inputs (C-364's reflection script, removed in SEN-C-833): none of them is left in the flat water.
const MIRROR_UNIFORMS: Array[String] = ["pier_reflection", "have_mirror", "use_sun_mask"]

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
	await _windows()
	root.size = size
	if _drawer: _drawer.free()
	_finish(router, real_router)

## Every render target and camera the pier's world has made besides the pier's own camera: [] for a mirrorless bay.
func _extra_views(pier: Node3D) -> Array[Node]:
	var found: Array[Node] = []
	found.append_array(pier.find_children("*", "SubViewport", true, false))
	for camera: Node in pier.find_children("*", "Camera3D", true, false):
		if camera != pier.cam: found.append(camera)
	return found

## The flat bay: no script, the scene's own material on its mesh (no override, no per-view copy), bay_water with its
## contact field and none of the mirror's inputs.
func _flat(bay: MeshInstance3D) -> bool:
	var surface := bay.get_active_material(0) as ShaderMaterial
	if bay.get_script() != null or bay.material_override != null or surface == null: return false
	if surface != bay.mesh.surface_get_material(0) or surface.shader == null or surface.shader.resource_path != WATER_SHADER:
		return false
	if not surface.get_shader_parameter("contact_field") is Texture2D: return false
	for uniform: Dictionary in surface.shader.get_shader_uniform_list():
		if uniform.name in MIRROR_UNIFORMS: return false
	return true

func _way_in() -> void:
	var pier := _open_pier(_flaky("water_way_in"))
	var bay := pier.pier.get_node("Bay") as MeshInstance3D
	var promenade: Node = pier.pier.get_node("Promenade")
	var warm: Node3D = pier.cam.get_node_or_null("FishingWarm")
	var water := warm.get_node_or_null("BaySurface") as MeshInstance3D if warm else null
	var finish := warm.get_node_or_null("PierFinish") as MeshInstance3D if warm else null
	var surface := bay.get_active_material(0)
	_check(_flat(bay), "samples: the bay draws the scene's flat bay_water material, with no reflection script or mirror input (%s)"
		% surface)
	_check(water != null and finish != null, "samples: the warm-up draws the water and the pier's timber on the way in")
	if water != null:
		_check(water.mesh == bay.mesh and water.material_override == surface and water.get_active_material(0) == surface,
			"samples: the water sample is the bay's very mesh and material")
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
	_check(_extra_views(pier).is_empty(), "no mirror: no second render target or camera as the pier goes in (%s)" % [_extra_views(pier)])
	# Then frame by frame until the warm-up has drawn and gone: never a second view, the samples in the first drawn frame.
	var made: Array[String] = []
	var warm_drawn := [false]
	var draws := [0]
	var gone: WeakRef = weakref(warm)
	var sample: WeakRef = weakref(water)   # freed with the warm-up: never captured itself
	var on_draw := func() -> void:
		draws[0] += 1
		if draws[0] == 1:
			var drawn := sample.get_ref() as MeshInstance3D
			warm_drawn[0] = gone.get_ref() != null and drawn != null and drawn.is_visible_in_tree()
	RenderingServer.frame_post_draw.connect(on_draw)
	var watch := func(node: Node) -> void:
		if pier.is_ancestor_of(node) and (node is SubViewport or (node is Camera3D and node != pier.cam)):
			made.append(str(node.get_path()))
	pier.get_tree().node_added.connect(watch)
	var draws_at := _draws
	var frames := 0
	# The warm-up goes with the splash's own warm-up; then a few more drawn frames, as the old mirror waited a draw.
	while frames < 240 and not (gone.get_ref() == null and draws[0] >= 4):
		await process_frame
		frames += 1
	RenderingServer.frame_post_draw.disconnect(on_draw)
	pier.get_tree().node_added.disconnect(watch)
	print("%s way in: %d draws (%d frames), made %s" % [summary, draws[0], frames, made])
	_check(_draws > draws_at, "samples: frames were drawn (%d)" % (_draws - draws_at))
	_check(warm_drawn[0], "samples: the first drawn frame had the warm-up's samples in it")
	_check(gone.get_ref() == null, "samples: the warm-up and its samples go once drawn")
	_check(made.is_empty() and _extra_views(pier).is_empty(),
		"no mirror: no second render target or camera made after drawn frames (%s)" % [made])
	_check(_flat(bay) and bay.get_active_material(0) == surface, "samples: the bay keeps the material the warm-up drew")
	print("%s renderer=%s bay %s" % [summary, RenderingServer.get_current_rendering_method(), WATER_SHADER])
	await _until_read(pier)
	await _drop(pier)

## The window changing while the pier is open: still the same flat material, still no second view (the old mirror
## resized a capture to each window; there is none to resize).
func _windows() -> void:
	var pier := _open_pier(_flaky("water_windows"))
	var bay := pier.pier.get_node("Bay") as MeshInstance3D
	await _until_read(pier)
	var surface := bay.get_active_material(0)
	for window: Vector2i in [Vector2i(360, 800), Vector2i(450, 800), Vector2i(1080, 2400), Vector2i(2400, 1080), Vector2i(200, 200), Vector2i(360, 800)]:
		root.size = window
		for i in 8: await process_frame
		var frame := bay.get_viewport().get_visible_rect().size
		print("%s window %s view %s" % [summary, window, frame])
		_check(_extra_views(pier).is_empty(), "no mirror: window %s (view %s): no second render target or camera (%s)"
			% [window, frame, _extra_views(pier)])
		_check(_flat(bay) and bay.get_active_material(0) == surface, "windows: window %s: the bay keeps its flat material" % window)
	await _drop(pier)
