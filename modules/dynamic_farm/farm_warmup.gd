extends RefCounted
## C-352: the shaders the parcel draws with, made early on the main thread, one a frame, and kept: its scripts'
## .gdshader files (SHADERS) and its StandardMaterial3D set-ups (KINDS).
## A shader whose compile is still running when the parcel's layout (dynamic_farm._lay_out, on a worker thread) builds
## meshes with it makes the layout wait for the compile while it holds the mobile renderer's shader lock
## (SceneShaderForwardMobile's singleton_mutex); the main thread, running the layout's queued rendering commands at its
## next frame (RenderingServer::sync), waits for that lock in turn: an install's first entry stood still 3.2–3.7 s on
## a tablet's loading layer, not drawing (V-1296; a phone without its shader cache, 0.7 s). The .gdshader files are
## preloaded by the parcel's scripts, so made only when a farm opens, their compile running into the layout however
## long the map showed before (V-1296's 30 s). Reading one is not enough: a Shader makes its RenderingServer shader, and
## so starts its compile, only when first asked for it (Shader::get_rid; V-1318: read only, as D-990 did, the stall
## stayed). Made beforehand here, each compile runs on the engine's worker threads without anything waiting for it, and
## the parcel finds the shader already made: the same Shader resource while it is kept (ResourceLoader's cache), the
## same StandardMaterial3D shader while a material with its set-up exists (one per set-up). Once compiled the engine
## keeps the shader on disk too (user://shader_cache), so a later start makes it again quickly. Started by the map once
## it shows (and by the host for entries without a map); a repeated start does nothing.

## The .gdshader files the parcel's scripts and scenes load (all of them read, and their compiles started, as the farm
## opens), the ground's first: its layout builds with it. tests/dynamic_farm/test_shader_warmup.gd checks this is every
## one the own parcel has loaded once it is up.
const SHADERS: Array[String] = [
	"res://modules/dynamic_farm/parcel_ground.gdshader",
	"res://modules/farm/shaders/garden_soil.gdshader",
	"res://modules/farm/shaders/garden_path.gdshader",
	"res://modules/dynamic_farm/island_sky.gdshader",
	"res://modules/avatar/shaders/avatar_toon.gdshader",
	"res://modules/dynamic_farm/target_cell.gdshader",
	"res://modules/dynamic_farm/crop_sway.gdshader",
	"res://assets/dynamic_farm/gathering/gather_surface.gdshader",
	"res://assets/dynamic_farm/gathering/motes/burst.gdshader",
	"res://assets/dynamic_farm/watering/pour_water.gdshader",
	"res://modules/fishing/water.gdshader",
	"res://modules/fishing/street_bank.gdshader",
	"res://modules/fishing/bank_plants.gdshader",
	"res://modules/fishing/shore_rock.gdshader",
	"res://modules/fishing/lily_leaf.gdshader",
	"res://modules/fishing/fishing_float_ring.gdshader",
	"res://modules/ponds/pond_water.gdshader",
	"res://modules/ponds/pond_stone.gdshader",
	"res://modules/ponds/pond_lily.gdshader",
	"res://modules/map/shaders/map_fog.gdshader",
	"res://scenes/p0/kitchen/p0_wait_pot_layer.gdshader",
	"res://scenes/p0/panels/p0_city_row_tint.gdshader",
]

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

## The shaders and materials made so far (kept), their RenderingServer shaders and materials, and the frame callback
## while some are still to come.
static var _made: Array[Resource] = []
static var _rids: Array[RID] = []
static var _step := Callable()

static func material(kind: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	for property: String in KINDS[kind]: m.set(property, KINDS[kind][property])
	return m

## Makes the shaders, then the materials, one a frame from the next frame on, on the main thread; asking each for its
## RenderingServer shader (a material for its RenderingServer material, made with its shader) starts that compile there
## and then. Not under the Compatibility renderer, whose shaders
## compile on first draw anyway (AppRouter.sync_loads).
static func start() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _step.is_valid() or done(): return
	if RenderingServer.get_current_rendering_method() == "gl_compatibility": return
	_step = Callable(load("res://modules/dynamic_farm/farm_warmup.gd"), &"_make_next")
	tree.process_frame.connect(_step)

static func count() -> int:
	return SHADERS.size() + KINDS.size()

static func done() -> bool:
	return _made.size() == count()

## Started and not done yet.
static func pending() -> bool:
	return _step.is_valid()

static func _make_next() -> void:
	var i := _made.size()
	if i < SHADERS.size():
		var shader: Shader = load(SHADERS[i])
		_made.append(shader)
		_rids.append(shader.get_rid())
	else:
		var made := material(KINDS.keys()[i - SHADERS.size()])
		_made.append(made)
		_rids.append(made.get_rid()) # its RenderingServer material, made with its set-up's shader
	if not done(): return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_step): tree.process_frame.disconnect(_step)
	_step = Callable()
