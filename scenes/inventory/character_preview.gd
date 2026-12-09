class_name BagCharacterPreview
extends TextureRect
## The committed local outfit, rendered only while the character page is visible.

const MAX_RENDER_SCALE := 4.0
const MAX_RENDER_EDGE := 1024
## C-616: the figure's anti-aliasing, the dressing room's (the project's msaa_3d, 4x). Vulkan guarantees only 1x and 4x
## samples; 2x, which this used to ask for, is missing on Mali phones (vivo S10) and lavapipe, where the renderer falls
## back to none and the figure's edge came out as hard steps beside the dressing room's smooth one.
const EDGE_MSAA := Viewport.MSAA_4X

var viewport: SubViewport
var rig: AvatarRig
var _active := false
var _camera: Camera3D
var _pending_outfit: AvatarConfig
var _outfit_dirty := true
var _application_paused := false
var _visibility_sources: Array[Node] = []
var _yaw := 0.0   # a turn the player gave the figure (radians, around its own up axis), kept across rig rebuilds

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var linear := linear_render()
	material = edge_blend(linear)
	custom_minimum_size = Vector2(112, 196)
	viewport = SubViewport.new()
	viewport.name = "CharacterViewport"
	viewport.size = Vector2i(112, 196)
	viewport.transparent_bg = true
	viewport.msaa_3d = EDGE_MSAA
	viewport.use_hdr_2d = linear
	viewport.own_world_3d = true
	viewport.handle_input_locally = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	texture = viewport.get_texture()
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("f3f0ff")
	environment.environment.ambient_light_energy = 0.72
	viewport.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-38, -24, 0)
	light.light_energy = 1.05
	light.shadow_enabled = true
	viewport.add_child(light)
	var camera := Camera3D.new()
	_camera = camera
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.18
	camera.near = 0.1
	camera.far = 12.0
	camera.position = Vector3(0, 1.0, 4.0)
	viewport.add_child(camera)
	camera.look_at(Vector3(0, 1.0, 0))
	camera.make_current()
	_watch_visibility()
	Avatar.outfit_saved.connect(_outfit_changed)
	resized.connect(_resize_viewport)
	_sync_visibility()

## C-616: how the figure's texture lands on the page. The figure renders alone into a transparent viewport, so on its
## anti-aliased edge the colour is already scaled by how much of the pixel the figure covers (resolved against the
## viewport's clear black, alpha 0). Drawn with the usual alpha blend, that edge is darkened a second time and leaves a
## dark rim against the page (the profile's room). Premultiplied blending adds the edge colour as it is and lets the
## page show through by the rest, as the dressing room gets by drawing its 3D straight over its canvas background.
## Compatibility (GL) resolves the samples in sRGB: its texture is sRGB × coverage and goes on as it is.
## Mobile and Forward+ resolve them in linear light; their usual 8-bit sRGB output holds sRGB(linear × coverage), lighter
## than sRGB × coverage (a pale halo), with the alpha from a 2-bit buffer (1/3, 2/3 for 4x). There the viewport renders
## HDR (16-bit float, linear, exact coverage) and the shader takes the colour back out and encodes it sRGB × coverage.
## The modulate (a page fading in) is premultiplied too, so a fade still fades the figure instead of washing it out.
const EDGE_BLEND_CODE := """shader_type canvas_item;
render_mode blend_premul_alpha;

uniform bool linear_render = false;
varying vec4 tint;

void vertex() {
	tint = vec4(COLOR.rgb * COLOR.a, COLOR.a);
}

vec3 to_srgb(vec3 c) {
	c = clamp(c, 0.0, 1.0);
	return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, 12.92 * c, lessThan(c, vec3(0.0031308)));
}

void fragment() {
	vec4 render = texture(TEXTURE, UV);
	if (linear_render && render.a > 0.0) {
		render.rgb = to_srgb(render.rgb / render.a) * render.a;
	}
	COLOR = render * tint;
}
"""
static var _edge_shader: Shader

## Whether this renderer resolves 3D in linear light (Mobile, Forward+), not in sRGB (Compatibility).
static func linear_render() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"

static func edge_blend(linear: bool) -> ShaderMaterial:
	if _edge_shader == null:
		_edge_shader = Shader.new()
		_edge_shader.code = EDGE_BLEND_CODE
	var blend := ShaderMaterial.new()
	blend.shader = _edge_shader
	blend.set_shader_parameter("linear_render", linear)
	return blend

func set_active(value: bool) -> void:
	_active = value
	if is_inside_tree():
		_watch_visibility()
		_sync_visibility()

func _watch_visibility() -> void:
	_disconnect_visibility()
	var ancestor: Node = self
	while ancestor:
		if ancestor.has_signal("visibility_changed"):
			ancestor.connect("visibility_changed", _sync_visibility)
			_visibility_sources.append(ancestor)
		ancestor = ancestor.get_parent()

func _disconnect_visibility() -> void:
	for source in _visibility_sources:
		if is_instance_valid(source) and source.is_connected("visibility_changed", _sync_visibility):
			source.disconnect("visibility_changed", _sync_visibility)
	_visibility_sources.clear()

func _exit_tree() -> void:
	_disconnect_visibility()

func _ensure_rig() -> void:
	if rig != null: return
	rig = Avatar.create_rig()
	rig.name = "SavedCharacter"
	rig.rotation_degrees.y = 12
	rig.rotate_y(_yaw)
	viewport.add_child(rig)
	rig.config_applied.connect(func(_config):
		rig.play_motion("idle")
		_sync_visibility())

## Turn the figure by `angle` radians around its up axis (the profile's drag, int10c 256 ⑦).
func turn_by(angle: float) -> void:
	_yaw += angle
	if rig != null: rig.rotate_y(angle)

## How far the figure has been turned from its resting pose, radians.
func yaw() -> float: return _yaw

func _outfit_changed(config: AvatarConfig) -> void:
	_pending_outfit = config.duplicate_config()
	_outfit_dirty = true
	_sync_visibility()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_application_paused = true
		_sync_visibility()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_application_paused = false
		_sync_visibility()
	elif what in [NOTIFICATION_ENABLED, NOTIFICATION_DISABLED]: _sync_visibility()

func _sync_visibility() -> void:
	if viewport == null: return
	var live := _active and GameUi._visible_branch(self) and not _application_paused
	if live:
		_ensure_rig()
		if _outfit_dirty:
			_outfit_dirty = false
			rig.apply_config(_pending_outfit if _pending_outfit != null else Avatar.load_outfit())
	set_process(live)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if live else SubViewport.UPDATE_DISABLED
	if rig != null: rig.process_mode = Node.PROCESS_MODE_INHERIT if live else Node.PROCESS_MODE_DISABLED
	if live: _resize_viewport()

func _process(_delta: float) -> void:
	# Screen scale can change without a logical Control resize (window/DPI change).
	_resize_viewport()

func _resize_viewport() -> void:
	if viewport == null or not is_inside_tree(): return
	var screen := get_viewport().get_screen_transform() * get_global_transform_with_canvas()
	var pixel_scale := maxf(screen.x.length(), screen.y.length())
	var density := clampf(pixel_scale, 1.0, MAX_RENDER_SCALE)
	var target := Vector2(maxf(1, size.x), maxf(1, size.y)) * density
	var longest := maxf(target.x, target.y)
	if longest > MAX_RENDER_EDGE: target *= float(MAX_RENDER_EDGE) / longest
	var pixels := Vector2i(maxi(1, roundi(target.x)), maxi(1, roundi(target.y)))
	if viewport.size != pixels: viewport.size = pixels
	if _camera: _camera.size = maxf(2.18, 1.18 * size.y / maxf(1, size.x))
