extends RefCounted
## C-352: the shaders of the parcel's StandardMaterial3D materials, made early on the main thread, one a frame, and kept.
## The parcel's layout (dynamic_farm._lay_out, on a worker thread) gives its art the shared vertex-paint material, its
## ground edges theirs, and loads models carrying their own imported materials (the own parcel's garden, buildings and
## regrowth among them); each first use of one of these shaders made the engine compile it there and then, and the main
## thread waited for the compile at its next frame (an install's first entry: 1.7–4.7 s of a tablet's loading layer
## standing still, C-289#98). Made beforehand here, its compile runs on the
## engine's worker threads without anything waiting for it, and the layout's materials find the shader already made
## (one shader per distinct set-up, shared while any material with that set-up exists, hence kept). Once compiled the
## engine keeps the shader on disk too (user://), so a later start makes it again quickly.
## Started by the map once it shows (and by the host for entries without a map); a repeated start does nothing.

## Each set-up's material, as far as its shader goes (the engine's material key: modes, flags and features; not colours,
## numbers or textures), as the properties it sets on a new StandardMaterial3D. tests/dynamic_farm/test_shader_warmup.gd
## checks this is exactly the set-ups the parcel draws, its scripts load and its art folders' models carry (V-1271).
const KINDS := {
	# A model's own material (the glTF import: every default).
	"model": {},
	# Art.material(): opaque vertex paint in linear colour (the glTF models).
	"art": {"vertex_color_use_as_albedo": true},
	# farm_mesh's ground edges: vertex paint in sRGB (the procedural meshes).
	"ground_edge": {"vertex_color_use_as_albedo": true, "vertex_color_is_srgb": true},
	# The player's blob shadow (blob_shadow.gd): unshaded, alpha-blended, not shadowed.
	"blob_shadow": {"shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED, "transparency": BaseMaterial3D.TRANSPARENCY_ALPHA,
		"disable_receive_shadows": true},
	# The models' imported variants. Two-sided: the garden's crops and tilled soil, regrowth, fieldkit, buildings;
	# painted so too: gathering's models.
	"model_two_sided": {"cull_mode": BaseMaterial3D.CULL_DISABLED},
	"art_two_sided": {"vertex_color_use_as_albedo": true, "cull_mode": BaseMaterial3D.CULL_DISABLED},
	# The chicken yard's straw and signs (alpha-scissored), the sheep pen (nearest-filtered textures).
	"model_cutout_two_sided": {"transparency": BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR,
		"cull_mode": BaseMaterial3D.CULL_DISABLED},
	"model_nearest": {"texture_filter": BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS_ANISOTROPIC},
	# The cottage kitchen's: clamped textures, glowing embers, contact shadows (unshaded, alpha-blended, two-sided).
	"model_clamped": {"texture_repeat": false},
	"model_two_sided_clamped": {"cull_mode": BaseMaterial3D.CULL_DISABLED, "texture_repeat": false},
	"art_two_sided_clamped": {"vertex_color_use_as_albedo": true, "cull_mode": BaseMaterial3D.CULL_DISABLED,
		"texture_repeat": false},
	"model_glow": {"emission_enabled": true},
	"contact_shadow": {"shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED,
		"transparency": BaseMaterial3D.TRANSPARENCY_ALPHA, "cull_mode": BaseMaterial3D.CULL_DISABLED},
}

## The materials made so far (their shaders kept), and the frame callback while some are still to come.
static var _made: Array[Material] = []
static var _step := Callable()

static func material(kind: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	for property: String in KINDS[kind]: m.set(property, KINDS[kind][property])
	return m

## Makes the materials one a frame from the next frame on (the engine makes a new material's shader at the end of the
## frame it was made in, on the main thread, and starts its compile there). Not under the Compatibility renderer, whose
## shaders compile on first draw anyway (AppRouter.sync_loads).
static func start() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _step.is_valid() or _made.size() == KINDS.size(): return
	if RenderingServer.get_current_rendering_method() == "gl_compatibility": return
	_step = Callable(load("res://modules/dynamic_farm/farm_warmup.gd"), &"_make_next")
	tree.process_frame.connect(_step)

static func done() -> bool:
	return _made.size() == KINDS.size()

## Started and not done yet.
static func pending() -> bool:
	return _step.is_valid()

static func _make_next() -> void:
	_made.append(material(KINDS.keys()[_made.size()]))
	if not done(): return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_step): tree.process_frame.disconnect(_step)
	_step = Callable()
