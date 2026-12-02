extends MeshInstance3D
## One postcard of the pier seen from below the waterline. The water, UI, float
## and spray never enter it. Their motion must not wake a second world render.
const MIRROR_LAYER := 1 << 18
const BUDGET := Vector2i(192, 288)
const INTERVAL := 0.20
const PLAYER_STEP_M := 0.04

var capture: SubViewport
var mirror: Camera3D
var surface: ShaderMaterial
var elapsed := INTERVAL
var dirty := true
var last_pose := Transform3D()
var last_player_position := Vector3.ZERO
var last_frame := Vector2.ZERO
var last_size := 0.0
var last_aspect := -1
var first_capture := true
var sun: DirectionalLight3D
var light_age := 0.0
var last_sun := Vector3.INF
var last_sunlight := Color(-1, -1, -1)
var last_fill := Color(-1, -1, -1)
var last_mask := -1.0
@onready var promenade := get_node("../Promenade")

func _ready() -> void:
	surface = get_active_material(0).duplicate() as ShaderMaterial
	material_override = surface
	for piece in promenade.find_children("*", "MeshInstance3D", true, false):
		piece.set_instance_shader_parameter("bay_level", global_position.y)
		_include(piece)
	# The player's outfit can finish assembling after the pier opens.
	get_tree().node_added.connect(_on_node_added)
	_bind_daylight.call_deferred()
	# Let the main view (including FishingWarm) draw before allocating a
	# second render target and asking for the mirror's first pipelines.
	set_process(false)
	RenderingServer.frame_post_draw.connect(set_process.bind(true), CONNECT_ONE_SHOT)

func _create_capture(target_size: Vector2i) -> void:
	capture = SubViewport.new()
	capture.name = "BayReflectionCapture"
	capture.size = target_size
	capture.render_target_update_mode = SubViewport.UPDATE_DISABLED
	capture.positional_shadow_atlas_size = 0
	capture.canvas_cull_mask = 0
	capture.world_3d = get_world_3d()
	add_child(capture)
	mirror = Camera3D.new()
	mirror.name = "MirroredPierCamera"
	mirror.cull_mask = MIRROR_LAYER
	mirror.projection = Camera3D.PROJECTION_ORTHOGONAL
	mirror.near = 0.05
	mirror.far = 200.0
	capture.add_child(mirror)
	surface.set_shader_parameter("pier_reflection", capture.get_texture())

func _bind_daylight() -> void:
	# ParcelPier builds its sun before the promenade; the standalone preview
	# puts it afterwards. Bind once after both scene trees finish entering.
	var rig := get_parent().get_parent()
	if rig:
		for child in rig.get_children():
			if child is DirectionalLight3D:
				sun = child
				break
	_sync_daylight()

func _sync_daylight() -> void:
	var direction := Vector3.UP
	var direct := Color.BLACK
	var mask := 0.0
	if is_instance_valid(sun):
		direction = sun.global_basis.z.normalized()
		if sun.is_visible_in_tree(): direct = sun.light_color.srgb_to_linear() * sun.light_energy
		# Only use the static shadow where the real light agrees with its bake.
		if sun.shadow_enabled:
			mask = smoothstep(0.985, 0.999, direction.dot(Vector3(.409, .682, .606).normalized()))
	var env := get_world_3d().environment
	var fill := env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy if env else Color(.543, .570, .640)
	if direction != last_sun or direct != last_sunlight or fill != last_fill or mask != last_mask:
		surface.set_shader_parameter("sun_to", direction)
		surface.set_shader_parameter("sunlight", Vector3(direct.r, direct.g, direct.b))
		surface.set_shader_parameter("sky_fill", Vector3(fill.r, fill.g, fill.b))
		surface.set_shader_parameter("use_sun_mask", mask)
		last_sun = direction
		last_sunlight = direct
		last_fill = fill
		last_mask = mask

func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D and node.get_viewport() == get_viewport():
		var player := get_node_or_null(^"../../Player")
		if player and player.is_ancestor_of(node):
			_include(node)

func _include(piece: MeshInstance3D) -> void:
	piece.layers |= MIRROR_LAYER
	dirty = true

func _process(delta: float) -> void:
	light_age += delta
	if light_age >= INTERVAL:
		light_age = 0.0
		_sync_daylight()
	elapsed = minf(INTERVAL, elapsed + delta)
	if elapsed < INTERVAL or not is_visible_in_tree(): return
	var source := get_viewport().get_camera_3d()
	if not source or source.projection != Camera3D.PROJECTION_ORTHOGONAL: return
	var frame := get_viewport().get_visible_rect().size
	if frame.x <= 0 or frame.y <= 0: return
	var pose := source.get_camera_transform()
	# The camera can stay still while the player walks inside its safe box.
	# Measure from the last capture so a series of tiny steps adds up.
	var player := get_node_or_null(^"../../Player") as Node3D
	var player_position := player.global_position if player else Vector3.ZERO
	var player_moved := player_position.distance_squared_to(last_player_position) >= PLAYER_STEP_M * PLAYER_STEP_M
	if not dirty and not player_moved and pose.is_equal_approx(last_pose) and frame == last_frame and is_equal_approx(source.size, last_size) and source.keep_aspect == last_aspect: return
	dirty = false
	elapsed = 0.0
	last_pose = pose
	last_player_position = player_position
	last_frame = frame
	last_size = source.size
	last_aspect = source.keep_aspect
	var ratio := minf(BUDGET.x / frame.x, BUDGET.y / frame.y)
	var target_size := Vector2i((frame * ratio).round()).max(Vector2i(2, 2))
	if not capture: _create_capture(target_size)
	elif capture.size != target_size: capture.size = target_size
	mirror.keep_aspect = source.keep_aspect
	mirror.size = source.size * 1.12 # Guard band for ripple displacement and throttled pans.
	# Reflection changes handedness. Flip the right axis to give the actual
	# capture camera a proper rotation; its own basis also projects the lookup.
	var flip := Vector3(1, -1, 1)
	var axes := Basis(-pose.basis.x * flip, pose.basis.y * flip, pose.basis.z * flip)
	var eye := pose.origin * flip + Vector3.UP * (2.0 * global_position.y)
	mirror.global_transform = Transform3D(axes, eye)
	var half_size := mirror.get_camera_projection().get_viewport_half_extents()
	surface.set_shader_parameter("mirror_eye", eye)
	surface.set_shader_parameter("mirror_u", axes.x / (2.0 * half_size.x))
	surface.set_shader_parameter("mirror_v", -axes.y / (2.0 * half_size.y))
	capture.render_target_update_mode = SubViewport.UPDATE_ONCE
	if first_capture:
		first_capture = false
		RenderingServer.frame_post_draw.connect(_enable_texture, CONNECT_ONE_SHOT)

func _enable_texture() -> void:
	if is_inside_tree(): surface.set_shader_parameter("have_mirror", true)
