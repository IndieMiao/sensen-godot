extends Node
## SEN-C-856: an outfit's looks built ahead, unseen, so the first outfit with effects does not stand still. On a
## tablet's first run (Huawei MRR-W39, C-851#50) the frame an outfit with particles first showed in the dressing room
## stood 2.0–3.9 s (skin29, skin30, skin67; skin45, effects without particles, 0.7–0.9 s), the next one 0.3–0.4 s
## (merging the outfit's meshes, not this). That frame builds what the outfit is drawn with: each emitter's
## ParticleProcessMaterial set-up's compute shader and pipeline, and the pipelines of each new look (a figure shader in a
## vertex layout, an emitter's draw pass). So each look an outfit has (LOOKS: the matte finish's shaders,
## avatar_finish.FLAT, in the vertex layouts the avatar's parts have; PARTICLES: the set-ups the packs' emitters have;
## DRAW_BLENDS: their draw passes; checked by tests/dynamic_farm/test_avatar_fx_warmup.gd against assets/avatar) is built
## ahead, one step at a time, and its materials are kept for the process.
## Nothing is drawn (V-3109, vivo S10: drawn, each build held the map's frame, up to 2.2 s): the engine builds them on its
## worker threads. A set-up's material made (its RenderingServer material asked for) compiles its shader there and then
## and starts its compute pipeline on the worker pool. A look put in a world as a mesh starts its pipelines there when the
## renderer next takes it up, for the ways of drawing it has seen; so each look is put unseen (FarmWarmup.UNSEEN_LAYER,
## not in its camera's cull mask) in a SubViewport of the warm-up's own, the view drawn once, and taken out the step after.
## The dressing room draws another way: its canvas background takes the renderer off its one-pass post-processing
## (RenderForwardMobile use_separate_post_pass), and from the first time anything draws so, the renderer builds every new
## look's pipelines for both ways, those for the room's first. Done on the map (D-2462, an empty frame in the room's
## environment), every model a farm then loaded waited for both: entering the farm took 11 % longer (V-3115, 15.4 s
## against 17.1 s). So the map never draws the room's way: there the set-ups are made and the looks built for the way
## the map and the farm draw (their shadows too, the room's as well); the room part, each look built once more for the
## room's way, is taken in the dressing room (start(..., true)) once it has drawn a few frames, ROOM_GAP_MS apart.
## Before them the figures' .gdshader files (figure_shaders(), which FarmWarmup makes too) are asked for their shaders
## one at a time, as FarmWarmup's are, so a room opened before the map got to them starts their compiles on the worker
## threads.
## On the map a step is taken only GAP_MS after the last (about what a phone's driver takes to build what one step hands
## it, so the builds do not pile up ahead of what opens next) and only while it is quiet: FarmWarmup over, no warm-up of
## the map's drawing before it (PierKitWarmup), nothing touched for IDLE_MS and the map's own `idle` says so. In the room,
## which nothing loads behind, only the gap. The steps are the process's, so whichever runs goes on from where the other
## stopped; put away with its owner, it waits. The engine keeps the builds in its caches, so a later start builds them
## again quickly.

const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")
const Finish := preload("res://modules/avatar/shaders/avatar_finish.gd")
## Not preloaded: material_factory.gd's class preloads avatar_toon.gdshader.
const FACTORY := "res://modules/avatar/shaders/material_factory.gd"
## The owner counts as quiet this long after its last touch (PierKitWarmup's).
const IDLE_MS := 1500
## The least time between two steps (ms): about what a phone's driver takes to build what one step hands it (V-3109), so
## the builds do not pile up ahead of what the owner opens next. In the room a step builds one pipeline a look, not three.
const GAP_MS := 1500
const ROOM_GAP_MS := 750
## Frames the room has drawn before its part starts: it has then drawn its way, so a look put in is built for it.
const ROOM_AFTER_FRAMES := 5
## A warm-up of the owner's that draws first (the map's fishing kit).
const BEFORE := ["PierKitWarmup"]
## The stand-in world's render size (nothing in it is seen) and where a look stands in front of its camera.
const VIEW_SIZE := Vector2i(16, 16)
const AT := Vector3(0, 0, -2.0)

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
## The particles' draw passes (AvatarMaterialFactory.PARTICLE_SHADERS' blends), each a look on a quad.
const DRAW_BLENDS := ["add", "mix"]

## Kept for the process: the figures' Shaders asked for so far (figure_shaders()' order), and each step's materials.
static var _shaders: Array[Shader] = []
static var _kept: Array[Resource] = []
## The map part's steps taken so far, in steps() order (set-ups, then looks), and the room part's (looks(), in order).
static var drawn := 0
static var room_drawn := 0
## The worker pool's task queued after the last figure shader's compile (-1: none), as FarmWarmup's: the next is asked
## for only once the pool has taken up the compiles before it, so they do not pile up ahead of a material's first draw.
static var _gate := -1
## The warm-up taking the steps (one at a time: the map's or the room's), the frame it last took one in, and when (msec).
static var _drawer: Node
static var _drawer_frame := -10
static var _step_ms := -1000000000
## GAP_MS and ROOM_GAP_MS (tests: their own).
static var gap_ms := GAP_MS
static var room_gap_ms := ROOM_GAP_MS

## The owner's: true while nothing is opening, travelling or open over it (the map's).
var idle := Callable()
## Started by the dressing room: takes the room part too.
var in_room := false
## The stand-in world and its camera (null until the first look).
var view: SubViewport
var camera: Camera3D
## The look put in the world by the last step, taken out at the next (null: none), the frame it was put in and which
## counter it was ("map", "room").
var _look: Node3D
var _look_frame := -1
var _look_part := ""
var _closing := false
var _touched_ms := -IDLE_MS
var _frames := 0

## A warm-up under `parent` (the map; the dressing room with `room`), building while `owner_idle` says so (on the map);
## null when its part is built. Not under the Compatibility renderer, which builds a look as it first draws it anyway
## (FarmWarmup.start).
static func start(parent: Node, owner_idle := Callable(), room := false) -> Node:
	if (room_done() if room else map_done()) or RenderingServer.get_current_rendering_method() == "gl_compatibility":
		return null
	var node: Node = load("res://modules/avatar/avatar_fx_warmup.gd").new()
	node.name = "AvatarFxWarmup"
	node.idle = owner_idle
	node.in_room = room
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

## The looks, in order: ["draw", blend] for each of DRAW_BLENDS, ["mesh", shader, layout] for each of LOOKS.
static func looks() -> Array:
	var out := []
	for blend: String in DRAW_BLENDS: out.append(["draw", blend])
	for look: Array in LOOKS: out.append(["mesh", look[0], look[1]])
	return out

## The map part's steps, in order: ["particles", set-up] for each of PARTICLES, then the looks.
static func steps() -> Array:
	var out := []
	for i in PARTICLES.size(): out.append(["particles", i])
	out.append_array(looks())
	return out

## The map part taken (the room part needs the room).
static func map_done() -> bool:
	return drawn >= steps().size()

## Both parts taken.
static func room_done() -> bool:
	return map_done() and room_drawn >= looks().size()

static func done() -> bool:
	return room_done()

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

## The look `step` (looks()) as a mesh, unseen (FarmWarmup.UNSEEN_LAYER), its material kept for the process. A draw pass
## is the particles' shader on a quad, the layout an emitter's draw pass has.
static func look(step: Array) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var material: Material
	if step[0] == "draw":
		mesh.mesh = QuadMesh.new()
		material = load(FACTORY).particle({"blend": step[1]})
	else:
		mesh.mesh = triangle(step[2])
		var shaded := ShaderMaterial.new()
		shaded.shader = load(step[1])
		material = shaded
	mesh.material_override = material
	_kept.append(material)
	mesh.name = "Look"
	mesh.layers = FarmWarmup.UNSEEN_LAYER
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mesh.position = AT
	return mesh

## Set-up `i`'s material made and kept: its shader compiled, its compute pipeline started on the worker pool.
static func make_particles(i: int) -> ParticleProcessMaterial:
	var material := particles(i)
	material.get_rid()
	_kept.append(material)
	return material

## Tests: a new process's state.
static func forget() -> void:
	if _gate >= 0: WorkerThreadPool.wait_for_task_completion(_gate)
	_gate = -1
	_shaders.clear()
	_kept.clear()
	drawn = 0
	room_drawn = 0
	_drawer = null
	_drawer_frame = -10
	_step_ms = -1000000000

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

## On the map: FarmWarmup over, nothing touched lately, no warm-up of the map's drawing before it, the map idle. In the
## room: FarmWarmup over (held while the room is open, FarmWarmup.dressing: a room opened before it was done takes its
## part on a later visit).
func quiet() -> bool:
	if FarmWarmup.pending(): return false
	if in_room: return true
	if Time.get_ticks_msec() - _touched_ms < IDLE_MS: return false
	var parent := get_parent()
	if parent != null and BEFORE.any(func(name: String) -> bool: return parent.has_node(name)): return false
	return not idle.is_valid() or bool(idle.call())

## The step this warm-up takes next: ["particles", i], ["map", i] or ["room", i] (i into looks()); [] when its part is
## all taken. A look the room built (both ways) is not built again on the map.
func _next() -> Array:
	var set_ups := PARTICLES.size()
	if drawn < set_ups: return ["particles", drawn]
	if in_room:
		if room_drawn < looks().size(): return ["room", room_drawn]
		return []
	while drawn < steps().size() and drawn - set_ups < room_drawn: drawn += 1
	if drawn < steps().size(): return ["map", drawn - set_ups]
	return []

func _process(_dt: float) -> void:
	_frames += 1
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
	# The last look has been taken up by the renderer (the view was drawn at the end of its step's frame): out it goes.
	if is_instance_valid(_look):
		_look.queue_free()
		_look = null
	var step := _next()
	if step.is_empty():
		_closing = true
		return
	if not quiet(): return
	if step[0] == "room" and _frames <= ROOM_AFTER_FRAMES: return
	# Another one took a step lately (the map's and the room's both up): it goes on.
	var frame := Engine.get_process_frames()
	var mine := is_instance_valid(_drawer) and _drawer == self
	if not mine and is_instance_valid(_drawer) and frame - _drawer_frame <= 2: return
	var now := Time.get_ticks_msec()
	if now - _step_ms < (room_gap_ms if step[0] == "room" else gap_ms): return
	_drawer = self
	_drawer_frame = frame
	_step_ms = now
	if step[0] == "particles":
		drawn += 1
		make_particles(step[1])
		return
	if step[0] == "room": room_drawn += 1
	else: drawn += 1
	if view == null: _build_view()
	_look = look(looks()[step[1]])
	_look_frame = frame
	_look_part = step[0]
	camera.add_child(_look)
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

## A look put in this frame goes undrawn with its owner: not counted (V-3112), and let go of (V-3118: an owner only taken
## out of the tree would keep it).
func _exit_tree() -> void:
	if is_instance_valid(_look) and _look_frame == Engine.get_process_frames():
		if _look_part == "room": room_drawn -= 1
		else: drawn -= 1
		_look.queue_free()
		_look = null

func _finish() -> void:
	set_process(false)
	set_process_input(false)
	queue_free()

## The stand-in world: the root viewport's 3D settings (what it draws to, as the map's), no environment (so it draws the
## map's way, never the room's), a camera that sees nothing put in it (FarmWarmup.UNSEEN_LAYER).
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
	camera = Camera3D.new()
	camera.name = "AvatarFxCamera"
	camera.cull_mask = ~FarmWarmup.UNSEEN_LAYER & 0xFFFFF
	view.add_child(camera)
	camera.make_current()
