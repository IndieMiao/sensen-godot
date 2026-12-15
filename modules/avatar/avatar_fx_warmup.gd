extends Node
## SEN-C-856: an outfit's looks drawn ahead, unseen, so the first outfit with effects does not stand still. On a
## tablet's first run (Huawei MRR-W39, C-851#50) the frame an outfit with particles first showed in the dressing room
## stood 2.0–3.9 s (skin29, skin30, skin67; skin45, effects without particles, 0.7–0.9 s), the next one 0.3–0.4 s
## (merging the outfit's meshes, not this). That frame builds what the outfit is drawn with: each emitter's
## ParticleProcessMaterial set-up's compute shader (the renderer makes it as the emitter is first processed) and the
## pipelines of each new look: a figure shader in a vertex layout, and an emitter's draw pass. Making the shaders and
## materials only, without drawing, changed nothing (a desktop's lavapipe: skin30 8.9 s cold, 8.9 s after); drawn,
## a look is built for good (its shader's pipelines are kept while the shader is, the set-up's shader while a material
## with it is: skin30 0.3 s after).
## So each look an outfit has (LOOKS: the matte finish's shaders, avatar_finish.FLAT, in the vertex layouts the avatar's
## parts have; PARTICLES: the set-ups the packs' emitters have, each drawn with a draw pass of the particles' shaders;
## tests/dynamic_farm/test_avatar_fx_warmup.gd checks every part's and emitter's look in assets/avatar is one of them)
## is drawn, one more a frame, as a speck in front of a camera of a SubViewport of its own set up as the dressing room's
## (the root viewport's 3D settings, the room's environment and shadowed sun), and its materials are kept for the
## process: drawn on the map, the room finds them built. Before them
## the figures' .gdshader files (figure_shaders(), which FarmWarmup makes too) are asked for their shaders one at a time,
## as FarmWarmup's are, so a room opened before the map got to them starts their compiles on the worker threads.
## A look's frame holds for its build (on a phone's first run, a few tenths of a second each), so one is drawn only while
## the owner is quiet: FarmWarmup over, no warm-up of the owner's drawing before it (PierKitWarmup), nothing touched for
## IDLE_MS and the owner's own `idle` says so. Started by the map once it shows and by the dressing room; what is drawn is
## the process's, so whichever runs goes on from where the other stopped. Put away with its owner, it waits. The engine
## keeps the builds in its caches, so a later start draws them again quickly.

const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")
const Finish := preload("res://modules/avatar/shaders/avatar_finish.gd")
## Not preloaded: material_factory.gd's class preloads avatar_toon.gdshader.
const FACTORY := "res://modules/avatar/shaders/material_factory.gd"
## The owner counts as quiet this long after its last touch (PierKitWarmup's).
const IDLE_MS := 1500
## A warm-up of the owner's that draws first (the map's fishing kit).
const BEFORE := ["PierKitWarmup"]
## The dressing room's environment (dressing_room.tscn's, as the properties set on a new Environment;
## tests/dynamic_farm/test_avatar_fx_warmup.gd checks they are the room's): its background (the room's picture under the
## 3D) and tonemapping make what the room draws to, so the stand-in world has it (drawn without it, a speck built nothing
## the room's outfits could use: a desktop's lavapipe, skin67 4.6–6.7 s; with it, 0.4 s). And its sun's angle and shadow.
const ROOM_ENVIRONMENT := {
	"background_mode": Environment.BG_CANVAS,
	"background_canvas_max_layer": -1,
	"background_color": Color(0.94902, 0.960784, 0.956863, 1),
	"ambient_light_source": Environment.AMBIENT_SOURCE_COLOR,
	"ambient_light_color": Color(1, 1, 1, 1),
	"ambient_light_energy": 0.3,
	"tonemap_mode": Environment.TONE_MAPPER_FILMIC,
	"tonemap_exposure": 1.0,
}
const SUN_DEGREES := Vector3(-45, 30, 0)
const SUN_SHADOW_BLUR := 2.0
## The stand-in world's render size (its specks are unseen anyway), where the specks stand in front of its camera and how
## big each is at most (m; pail_warm's).
const VIEW_SIZE := Vector2i(64, 64)
const AT := Vector3(0, 0, -2.0)
const SPECK_M := 0.0001

## The avatar parts' vertex layouts (uncompressed, indexed: the glTF parts and the merged outfit): normal, tangent and
## UV, with vertex colour (the dressing room's skin contacts) or a second UV.
const PLAIN := Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_NORMAL | Mesh.ARRAY_FORMAT_TANGENT | Mesh.ARRAY_FORMAT_TEX_UV
const COLOURED := PLAIN | Mesh.ARRAY_FORMAT_COLOR
const UV2 := PLAIN | Mesh.ARRAY_FORMAT_TEX_UV2
const SHADERS_DIR := "res://modules/avatar/shaders/"
## Each look a part has: [its matte shader (avatar_finish.FLAT's), its vertex layout]. The effects' first, then by use.
const LOOKS := [
	[SHADERS_DIR + "avatar_flat_fx.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_fx.gdshader", UV2],
	[SHADERS_DIR + "avatar_flat_fx_double.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_fx_double.gdshader", UV2],
	[SHADERS_DIR + "avatar_flat_fx_alpha_double.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_fx_clip_double.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_crystal.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_crystal.gdshader", COLOURED],
	[SHADERS_DIR + "avatar_flat.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat.gdshader", COLOURED],
	[SHADERS_DIR + "avatar_flat.gdshader", UV2],
	[SHADERS_DIR + "avatar_flat_alpha.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_alpha.gdshader", COLOURED],
	[SHADERS_DIR + "avatar_flat_clip_double.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_double.gdshader", PLAIN],
	[SHADERS_DIR + "avatar_flat_double.gdshader", COLOURED],
]

const RING := ParticleProcessMaterial.EMISSION_SHAPE_RING
const SPHERE := ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
const SPHERE_SURFACE := ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
const BOX := ParticleProcessMaterial.EMISSION_SHAPE_BOX
const CURVE := "CurveTexture"
const RAMP := "GradientTexture1D"
## Each set-up an outfit pack's emitter's ParticleProcessMaterial has, as far as its shader goes (the engine's material
## key: modes, flags and which of its curves are textures; not numbers or colours), as the properties it sets on a new
## ParticleProcessMaterial, a texture as the class of a new one. The most used first.
const PARTICLES: Array[Dictionary] = [
	{},
	{"emission_shape": RING, "scale_curve": CURVE, "color_ramp": RAMP},
	{"color_ramp": RAMP},
	{"emission_shape": RING, "color_ramp": RAMP},
	{"emission_shape": SPHERE_SURFACE, "scale_curve": CURVE, "color_ramp": RAMP},
	{"emission_shape": SPHERE, "scale_curve": CURVE, "color_ramp": RAMP},
	{"emission_shape": SPHERE, "color_ramp": RAMP, "turbulence_enabled": true},
	{"emission_shape": RING, "scale_curve": CURVE, "turbulence_enabled": true,
		"sub_emitter_mode": ParticleProcessMaterial.SUB_EMITTER_AT_END, "sub_emitter_amount_at_end": 12},
	{"emission_shape": BOX, "scale_curve": CURVE, "turbulence_enabled": true},
	{"emission_shape": RING, "scale_curve": CURVE, "turbulence_enabled": true},
	{"emission_shape": SPHERE_SURFACE, "color_ramp": RAMP},
	{"emission_shape": RING, "color_ramp": RAMP, "turbulence_enabled": true},
	{"emission_shape": RING, "scale_curve": CURVE, "color_ramp": RAMP, "turbulence_enabled": true},
	{"emission_shape": SPHERE_SURFACE, "color_ramp": RAMP, "turbulence_enabled": true},
	{"emission_shape": SPHERE, "scale_curve": CURVE, "color_ramp": RAMP, "color_initial_ramp": RAMP},
]
## The particles' draw passes (AvatarMaterialFactory.PARTICLE_SHADERS' blends) on a quad: the first set-up is drawn
## with each, the others with the first.
const DRAW_BLENDS := ["add", "mix"]

## Kept for the process: the figures' Shaders asked for so far (figure_shaders()' order), and each drawn look's materials.
static var _shaders: Array[Shader] = []
static var _kept: Array[Resource] = []
## Looks drawn so far, in steps() order.
static var drawn := 0
## The worker pool's task queued after the last figure shader's compile (-1: none), as FarmWarmup's: the next is asked
## for only once the pool has taken up the compiles before it, so they do not pile up ahead of a material's first draw.
static var _gate := -1
## The warm-up drawing (one at a time: the map's or the room's) and the frame it last drew in.
static var _drawer: Node
static var _drawer_frame := -10

## The owner's: true while nothing is opening, travelling or open over it.
var idle := Callable()
## The stand-in world, its camera and the speck drawn this frame (null until the first look).
var view: SubViewport
var camera: Camera3D
## The newest speck, drawn once so far (null: none), and whether the last one's second drawing is under way.
var _last: Node3D
var _closing := false
var _touched_ms := -IDLE_MS

## A warm-up under `parent` (the map, the dressing room), drawing while `owner_idle` says so; null when all are drawn. Not
## under the Compatibility renderer, which builds a look as it first draws it anyway (FarmWarmup.start).
static func start(parent: Node, owner_idle := Callable()) -> Node:
	if done() or RenderingServer.get_current_rendering_method() == "gl_compatibility": return null
	var node: Node = load("res://modules/avatar/avatar_fx_warmup.gd").new()
	node.name = "AvatarFxWarmup"
	node.idle = owner_idle
	parent.add_child(node)
	return node

## The figures' .gdshader files: the matte finish's (avatar_finish.FLAT) and the particles' draw passes.
static func figure_shaders() -> Array[String]:
	var out: Array[String] = []
	for shader: Shader in Finish.FLAT.values():
		if not out.has(shader.resource_path): out.append(shader.resource_path)
	for path: String in (load(FACTORY).PARTICLE_SHADERS as Dictionary).values():
		if not out.has(path): out.append(path)
	return out

## The looks drawn, in order: ["particles", set-up, draw blend] for each set-up (the first once more for each other
## blend), then ["mesh", shader, layout] for each of LOOKS.
static func steps() -> Array:
	var out := []
	for i in PARTICLES.size(): out.append(["particles", i, DRAW_BLENDS[0]])
	for blend: String in DRAW_BLENDS.slice(1): out.append(["particles", 0, blend])
	for look: Array in LOOKS: out.append(["mesh", look[0], look[1]])
	return out

static func done() -> bool:
	return drawn >= steps().size()

## The dressing room's environment (ROOM_ENVIRONMENT).
static func room_environment() -> Environment:
	var environment := Environment.new()
	for property: String in ROOM_ENVIRONMENT: environment.set(property, ROOM_ENVIRONMENT[property])
	return environment

## A new ParticleProcessMaterial with set-up `i` (PARTICLES).
static func particles(i: int) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	for property: String in PARTICLES[i]:
		var value = PARTICLES[i][property]
		m.set(property, ClassDB.instantiate(value) if value is String else value)
	return m

## A triangle in the vertex layout `format` (PLAIN, COLOURED, UV2).
static func triangle(format: int) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner in [Vector3.ZERO, Vector3.RIGHT, Vector3.BACK]:
		tool.set_normal(Vector3.UP)
		tool.set_tangent(Plane(Vector3.RIGHT, 1.0))
		tool.set_uv(Vector2.ZERO)
		if format & Mesh.ARRAY_FORMAT_COLOR: tool.set_color(Color.WHITE)
		if format & Mesh.ARRAY_FORMAT_TEX_UV2: tool.set_uv2(Vector2.ZERO)
		tool.add_vertex(corner)
	tool.index()
	return tool.commit()

## The speck of look `step` (steps()), its materials kept for the process.
static func speck(step: Array) -> Node3D:
	var node: GeometryInstance3D
	if step[0] == "particles":
		var emitter := GPUParticles3D.new()
		emitter.process_material = particles(step[1])
		var quad := QuadMesh.new()
		quad.material = load(FACTORY).particle({"blend": step[2]})
		emitter.draw_pass_1 = quad
		emitter.amount = 1
		emitter.local_coords = true
		_kept.append_array([emitter.process_material, quad.material])
		node = emitter
	else:
		var mesh := MeshInstance3D.new()
		mesh.mesh = triangle(step[2])
		var material := ShaderMaterial.new()
		material.shader = load(step[1])
		mesh.material_override = material
		_kept.append(material)
		node = mesh
	node.name = "Speck"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.position = AT
	node.scale = Vector3.ONE * SPECK_M
	return node

## Tests: a new process's state.
static func forget() -> void:
	if _gate >= 0: WorkerThreadPool.wait_for_task_completion(_gate)
	_gate = -1
	_shaders.clear()
	_kept.clear()
	drawn = 0
	_drawer = null
	_drawer_frame = -10

## The gate's task: done once the pool has started every task queued before it.
static func _queued() -> void:
	pass

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton \
		or event is InputEventMouseMotion and event.button_mask != 0:
		touched()

## A touch, or the owner's camera moving: not quiet for IDLE_MS.
func touched() -> void:
	_touched_ms = Time.get_ticks_msec()

func quiet() -> bool:
	if FarmWarmup.pending(): return false
	if Time.get_ticks_msec() - _touched_ms < IDLE_MS: return false
	var parent := get_parent()
	if parent != null and BEFORE.any(func(name: String) -> bool: return parent.has_node(name)): return false
	return not idle.is_valid() or bool(idle.call())

func _process(_dt: float) -> void:
	if _closing:
		_finish()
		return
	if _gate >= 0:
		if not WorkerThreadPool.is_task_completed(_gate): return
		WorkerThreadPool.wait_for_task_completion(_gate)
		_gate = -1
	var figures := figure_shaders()
	if _shaders.size() < figures.size():
		# Asking for a shader does not hold the frame: whenever FarmWarmup is not making its own.
		if FarmWarmup.pending(): return
		var shader: Shader = load(figures[_shaders.size()])
		_shaders.append(shader)
		shader.get_rid()
		_gate = WorkerThreadPool.add_task(Callable(load("res://modules/avatar/avatar_fx_warmup.gd"), &"_queued"), true)
		return
	if done() and _last == null:
		_finish()
		return
	if not quiet(): return
	# Another one drew lately (the map's and the room's both up): it goes on. Taking over from another, a speck of this
	# one's added before is not counted (the other drew on from its step).
	var frame := Engine.get_process_frames()
	var mine := is_instance_valid(_drawer) and _drawer == self
	if not mine and is_instance_valid(_drawer) and frame - _drawer_frame <= 2: return
	if not mine:
		_drawer = self
		if is_instance_valid(_last): _last.queue_free()
		_last = null
	_drawer_frame = frame
	if view == null:
		_build_view()
		return
	# A look counts once drawn twice: its first frame does not build all it is drawn with (a desktop's lavapipe: each
	# speck freed after its one frame left skin29 1.0–1.2 s; kept and drawn on, 0.4 s). Every speck stays until all are
	# drawn, then goes with the view.
	if _last != null:
		drawn += 1
		_last = null
	if done():
		_closing = true
	else:
		_last = speck(steps()[drawn])
		camera.add_child(_last)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _finish() -> void:
	set_process(false)
	set_process_input(false)
	queue_free()

## The stand-in world, set up as the dressing room's: the root viewport's 3D settings (the framebuffer's formats), the
## room's environment and shadowed sun, a camera.
func _build_view() -> void:
	view = SubViewport.new()
	view.name = "AvatarFxView"
	view.size = VIEW_SIZE
	view.own_world_3d = true
	view.transparent_bg = false
	view.handle_input_locally = false
	view.gui_disable_input = true
	view.audio_listener_enable_3d = false
	var root := get_viewport()
	if root != null:
		view.msaa_3d = root.msaa_3d
		view.screen_space_aa = root.screen_space_aa
		view.use_taa = root.use_taa
		view.use_debanding = root.use_debanding
		view.use_hdr_2d = root.use_hdr_2d
		view.scaling_3d_mode = root.scaling_3d_mode
		view.scaling_3d_scale = root.scaling_3d_scale
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	var environment := WorldEnvironment.new()
	environment.environment = room_environment()
	view.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = SUN_DEGREES
	sun.shadow_enabled = true
	sun.shadow_blur = SUN_SHADOW_BLUR
	view.add_child(sun)
	camera = Camera3D.new()
	camera.name = "AvatarFxCamera"
	view.add_child(camera)
	camera.make_current()
