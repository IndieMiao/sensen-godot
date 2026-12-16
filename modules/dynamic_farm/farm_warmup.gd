extends RefCounted
## C-352: the shaders the parcel draws with, made early on the main thread, one at a time, and kept: its scripts'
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
## C-377: nothing on the main thread waits for these compiles, nor for a pile of them. The engine compiles each shader's
## variants as tasks on its worker pool, first come first served, and a frame waits for a compile wherever it needs the
## result: a material's first update (its uniforms, at the frame's draw), a sky or particles shader as it is made
## (Shader::get_rid). Started one a frame, 22 shaders' compiles queued up within the first frames: the first material's
## update waited 1.7–1.8 s for all of them, each later material 0.25 s for its own, the island's sky 0.4 s and the
## gathering motes' particles 0.5 s for those ahead of theirs (an install's first start, the tablet's map: C-377's
## frame log). So the next one is made only once the pool has taken up every task queued before (a task of nothing
## queued after it, done), and a material is asked for its shader alone (inspect_native_shader_code: BaseMaterial3D's
## get_shader_rid, with no RenderingServer material to update; it shows the code only in the editor). The ground's shader
## comes first, then the materials (the layout's models and meshes build with them, possibly while the map's warm-up still
## runs), then the other shaders.
## C-377: not after a start that made them all (made_file: this engine, this list, C-401: and its code): their compiles
## are read from the shader cache then, nothing piles up, and the gate only held the steps back behind the pool's other
## start-up work (a phone's later start: the 35 over 5.3 s against 1.6 s ungated, the last ones into the farm's load,
## which came up 0.9 s later). Then they are made one a frame, as before, and READ_AHEAD is not read: made by then, it was read beside
## the farm's load (a tap at 3 s: 4.2–4.6 s against 1.1 s alone), which came up 1.8 s later.
## C-377 (a phone's Mali-G77): then the pipelines of the parcel's first looks (PIPELINES). A frame draws a mesh with the
## pipeline for its material's shader, its vertex layout and the frame's buffers (their MSAA among them), and waits for it
## if it is not built yet. The engine starts building one on its worker pool as a mesh is made with a material, or put in
## a scene, for the buffers the project's settings give; that phone's driver builds them one after another on a thread of
## its own, about half a second each (the ubershader's). The parcel lowers the view to 2× MSAA
## (dynamic_farm._take_parcel_aa), not the project's 4×, so none built ahead served it: an install's first entry stood
## still 1.9–2.5 s at the ground's first draw (its pipeline built as it was drawn, behind those of the scene just put in),
## then 1.4 s at the earth edge's (simpleperf: the driver's thread busy throughout, the main thread and the pool waiting).
## So, once the shaders are made, the renderer is aimed for a frame at the parcel's MSAA (the project setting it reads
## every frame, set back right after) and a mesh with each first look's material and vertex layout is made and freed:
## their pipelines build while the map shows. The layouts are made here (LAYOUTS), not read from the models: reading the
## botanicals' model as the map came up made the map's first frame 0.4 s longer still (an install's first start: 1.55–1.64 s
## against 1.17–1.19 s without; its resources made at the main thread's frame). Read once the shaders are made, on the
## loader's threads and dropped (READ_AHEAD), it costs the map no frame, and an install's first entry is up 1.2–2.5 s
## sooner (13.2–14.2 s against 14.8–16.8 s on that phone): the parcel reads that model again as it opens.
## C-400: the engine writes a compiled shader to its shader cache only when something waits for its compile, a
## RenderingServer material's first update (ShaderRD::_compile_version_end): those a start made and nothing drew with
## were compiled again at every later start, on every thread of the pool (that phone: 2.0–7.3 s after the launch), and a
## tap at 6 s waited for them behind its scene's threaded load (tap to the host 1.1 s against 0.25 s). A material asked for
## its shader alone (C-377) left all but the parcel's first looks so. So a start that makes them waits for the gate
## (SEAL_AFTER_MS after its compiles were taken up, by then done) and then gives each a RenderingServer material, one a
## frame (sealing): that update finds the compile done and writes it to the cache. Only then does it write made_file;
## a later start reads every one from the cache.

## The .gdshader files the parcel's scripts and scenes load (all of them read, and their compiles started, as the farm
## opens), the ground's first: its layout builds with it. tests/dynamic_farm/test_shader_warmup.gd checks this is every
## one the own parcel has loaded once it is up. SEN-C-871: P0's map fog, wait pot and city row tint left it: the parcel
## loaded them only with P0Ui (through its room chat and P0Logic's place card), which loads no longer.
const SHADERS: Array[String] = [
	"res://modules/dynamic_farm/parcel_ground.gdshader",
	"res://modules/farm/shaders/garden_soil.gdshader",
	"res://modules/farm/shaders/garden_path.gdshader",
	"res://modules/dynamic_farm/island_sky.gdshader",
	"res://modules/dynamic_farm/parcel_paint.gdshader",
	"res://modules/avatar/shaders/avatar_toon.gdshader",
	"res://modules/dynamic_farm/target_cell.gdshader",
	"res://modules/dynamic_farm/crop_sway.gdshader",
	"res://assets/dynamic_farm/gathering/gather_surface.gdshader",
	"res://assets/dynamic_farm/gathering/field_props.gdshader",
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
	# SEN-C-856: the processing buildings' and the outpost's paint (SEN-C-833; their porcelain and enamel), loaded by name
	# as a building first showed.
	"res://modules/dynamic_farm/post_paint.gdshader",
	# SEN-C-856: the animal yards' own (SEN-C-839: the chicken yard's, cow barn's and sheep pen's materials), compiled as a
	# yard first showed: a phone's first sight of the chicken yard after its shader cache was cleared stood 3.1 s against
	# 1.3 s before them (C-856#4).
	"res://assets/dynamic_farm/chicken_yard/stock.gdshader",
	"res://assets/dynamic_farm/chicken_yard/yard_paint.gdshader",
	"res://assets/dynamic_farm/chicken_yard/tracks.gdshader",
]

## SEN-C-856: the figures' matte finish (avatar_finish.FLAT, SEN-C-833 / SEN-C-851): the player and every figure the
## parcel, its rooms and the dressing room draw, any outfit (a pack's effects, alpha, cutout, crystal), and the draw passes
## of an outfit's particles (AvatarMaterialFactory.PARTICLE_SHADERS). Loaded with the avatar's scripts before the parcel,
## not compiled until drawn. Made after SHADERS, KINDS and the first looks' pipelines: the host opening a parcel waits for
## those only (parcel_pending(); V-3115: waiting for these too, a tap 3 s into a first run stood 6.4 s against 2.7 s), and
## none is made while it opens (opening). Their looks are built ahead after this (avatar_fx_warmup.gd).
const FIGURES: Array[String] = [
	"res://modules/avatar/shaders/avatar_flat.gdshader",
	"res://modules/avatar/shaders/avatar_flat_double.gdshader",
	"res://modules/avatar/shaders/avatar_flat_clip.gdshader",
	"res://modules/avatar/shaders/avatar_flat_clip_double.gdshader",
	"res://modules/avatar/shaders/avatar_flat_alpha.gdshader",
	"res://modules/avatar/shaders/avatar_flat_alpha_double.gdshader",
	"res://modules/avatar/shaders/avatar_flat_fx.gdshader",
	"res://modules/avatar/shaders/avatar_flat_fx_double.gdshader",
	"res://modules/avatar/shaders/avatar_flat_fx_alpha.gdshader",
	"res://modules/avatar/shaders/avatar_flat_fx_alpha_double.gdshader",
	"res://modules/avatar/shaders/avatar_flat_fx_clip.gdshader",
	"res://modules/avatar/shaders/avatar_flat_fx_clip_double.gdshader",
	"res://modules/avatar/shaders/avatar_flat_crystal.gdshader",
	"res://modules/avatar/shaders/avatar_fx_particle_add.gdshader",
	"res://modules/avatar/shaders/avatar_fx_particle_mix.gdshader",
]

## Each set-up's material, as far as its shader goes (the engine's material key: modes, flags and features; not colours,
## numbers or textures), as the properties it sets on a new StandardMaterial3D. tests/dynamic_farm/test_shader_warmup.gd
## checks this is exactly the set-ups the parcel draws, its scripts load and its art folders' models carry (V-1271).
const KINDS := {
	# A model's own material (the glTF import: every default).
	"model": {},
	# Art.material(): opaque vertex paint in linear colour (the glTF models).
	"art": {"vertex_color_use_as_albedo": true},
	# Matte wet and dry beds and the transition between them.
	"bed": {"diffuse_mode": BaseMaterial3D.DIFFUSE_TOON},
	# The player's blob shadow (blob_shadow.gd): unshaded, alpha-blended, not shadowed.
	"blob_shadow": {"shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED, "transparency": BaseMaterial3D.TRANSPARENCY_ALPHA,
		"disable_receive_shadows": true},
	# The models' imported variants. Two-sided: the garden's crops and tilled soil, regrowth, fieldkit, buildings;
	# painted so too: gathering's models.
	"model_two_sided": {"cull_mode": BaseMaterial3D.CULL_DISABLED},
	"art_two_sided": {"vertex_color_use_as_albedo": true, "cull_mode": BaseMaterial3D.CULL_DISABLED},
	# The chicken yard's straw and signs (alpha-scissored).
	"model_cutout_two_sided": {"transparency": BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR,
		"cull_mode": BaseMaterial3D.CULL_DISABLED},
	# The cottage kitchen's: clamped textures, glowing embers, contact shadows (unshaded, alpha-blended, two-sided).
	"model_clamped": {"texture_repeat": false},
	"model_two_sided_clamped": {"cull_mode": BaseMaterial3D.CULL_DISABLED, "texture_repeat": false},
	"art_two_sided_clamped": {"vertex_color_use_as_albedo": true, "cull_mode": BaseMaterial3D.CULL_DISABLED,
		"texture_repeat": false},
	"model_glow": {"emission_enabled": true},
	# SEN-C-793: the land's outline and its wash on the owner's farm (ParcelFarming._land_material) share it.
	"contact_shadow": {"shading_mode": BaseMaterial3D.SHADING_MODE_UNSHADED,
		"transparency": BaseMaterial3D.TRANSPARENCY_ALPHA, "cull_mode": BaseMaterial3D.CULL_DISABLED},
}

## C-377: the looks the parcel draws first (its ground, the ground's earth edge, then its meadow and scenery: the fieldkit's
## painted botanicals), whose pipelines are built ahead: [what it is drawn with (a .gdshader file or a set-up,
## as made here), its vertex layout (LAYOUTS)].
const PIPELINES := [
	["res://modules/dynamic_farm/parcel_ground.gdshader", "ground"],
	["res://modules/dynamic_farm/parcel_paint.gdshader", "ground"],
	["res://modules/dynamic_farm/parcel_paint.gdshader", "model"],
]
## The vertex layouts, as a triangle's arrays: farm_mesh's ground (normal and colour, indexed) and the glTF models' (the
## importer's: normal, tangent and colour, indexed, compressed). tests/dynamic_farm/test_shader_warmup.gd checks they are
## the ground's, the earth edge's and the meadow's.
const LAYOUTS := {
	"ground": {"tangent": false, "flags": 0},
	"model": {"tangent": true, "flags": Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES},
}
## C-377: the model read ahead, before the pipelines (the parcel's meadow and scenery: parcel_fieldkit's botanicals).
const READ_AHEAD := "res://assets/dynamic_farm/fieldkit/parcel_botanicals.glb"
## SEN-C-856: the animal yards (SEN-C-839: the chicken yard, cow barn and sheep pen), their animals and their drops,
## whose pipelines are built ahead with the first looks'. A yard's first sight drew each of its looks with a pipeline built
## there and then for the parcel's MSAA: a phone's first sight of the chicken yard stood 3.6 s (V-3109, vivo S10), its
## shaders made ahead or not (3.8 s); on a desktop's lavapipe, 6 pipelines built as it was drawn. Each yard's model, each
## animal's and each drop's (the art file's `scene` and `model`, yard_scenes()) is read on the loader's threads once the
## botanicals' is, then, while the renderer aims at the parcel's MSAA, put unseen (UNSEEN_LAYER, not in its camera's
## cull mask) in a world of its own drawn once: the renderer starts every pipeline of its meshes' looks on its worker
## pool as it first takes them up, for the buffers it aims at, and the yards go with that world the next frame. Their
## shaders stay made (SHADERS, KINDS), so do their pipelines.
## Before the dressing room's way of drawing is first used (AvatarFxWarmup): from then on the renderer starts each new
## look's pipelines for it too, ahead of the parcel's own (V-3109: the chicken yard's first sight 5.5 s against 3.6 s).
const YARD_ART := "res://assets/farm/data/dynamic_farm_art.json"
const UNSEEN_LAYER := 1 << 19
## The parcel's MSAA at most (dynamic_farm._take_parcel_aa lowers a view above it to it), and the project setting the
## renderer builds pipelines ahead for.
const PARCEL_MSAA := Viewport.MSAA_2X
const MSAA_SETTING := "rendering/anti_aliasing/quality/msaa_3d"

## C-400: how long after its compiles were taken up (the gate after it done) a made one is sealed, and what made_file says
## a start that made and sealed them all with (an earlier one did not seal them).
const SEAL_AFTER_MS := 1500
const MADE_VERSION := "sealed"

## The shaders and materials made so far (kept), the .gdshader files' RenderingServer shaders, the frame callback while
## some are still to come, and the worker pool's task queued after the last one's compile (-1: none).
static var _made: Array[Resource] = []
static var _rids: Array[RID] = []
static var _step := Callable()
static var _gate := -1
## C-400: when each made one's compiles were taken up (msec, a start that waits for the gate), the materials made to seal
## the .gdshader files (kept), how many are sealed, the frame callback while some are still to seal, and SEAL_AFTER_MS
## (tests: 0).
static var _taken: Array[int] = []
static var _sealed: Array[Material] = []
static var _seal := 0
static var _sealing := Callable()
static var seal_after_ms := SEAL_AFTER_MS
## C-377: READ_AHEAD not asked for yet (0), being read on the loader's threads (1), read, not readable or not read (2); the first
## looks' pipelines started; the MSAA setting's own value while the renderer is aimed at the parcel's.
static var _read := 0
static var _piped := false
static var _msaa_was = null
## SEN-C-856: the yards' models not asked for yet (0), being read on the loader's threads (1), read or not read (2); the
## ones asked for; the world they were put in while the renderer aims at the parcel's MSAA (null: not yet, or gone).
static var _yards_read := 0
static var _yards: Array[String] = []
static var _yard_view: SubViewport
## SEN-C-879: the yards still to be asked for, one at a time (_yards: those asked for).
static var _yard_queue: Array[String] = []
## SEN-C-856: set by the host while it waits to open a parcel (parcel_pending()) and builds it: the yards are not read
## then, nor waited for (the parcel reads its own as it opens), so they add nothing to its load; those still being read
## are dropped once read (_dropping, while sealing). Nor are FIGURES made meanwhile.
static var opening := false
## SEN-C-856: set by the dressing room while it is open: what comes after the parcel's shaders and KINDS (the yards read
## and put in their world, the first looks' pipelines, FIGURES) waits until it closes, then goes on where it stopped. V-3123
## (vivo S10, first run, the room entered 4 s in and outfits put on at once): built beside an outfit's first showing, they
## held it longer than before them (skin29 5.9 s against 10.7 s).
static var dressing := false
static var _dropping: Array[String] = []
## SEN-C-879: set while the profile's script loads on a loader thread (profile_warmup.gd): READ_AHEAD and the yards are
## not asked for until it is in (V-1294: never two threaded loads at once); it waits for those under way (reading()).
static var held := false
## SEN-C-879: set by the map while its profile is open or a tap waits for it: as while dressing, nothing more is asked
## for, put in a world or made; the read under way goes on (the tap waits for it, reading()). Read beside it, the yards
## held the profile's first frame on a phone's first run (vivo S10, 11 s after the map showed: 1.8 s against 0.3 s).
static var paused := false
## C-377: where a start that made them all says so (a test's own file), and whether this one waits for the gate.
static var made_file := "user://farm_warmup.cfg"
static var _gated := true
## C-401: made_key()'s hash of the shaders' code, read once.
static var _code_md5 := ""

static func material(kind: String) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	for property: String in KINDS[kind]: m.set(property, KINDS[kind][property])
	return m

## What is made, in order: a .gdshader file's path or a set-up's name (KINDS). The ground's shader, the materials, then
## the other shaders.
static func order() -> Array[String]:
	var out: Array[String] = [SHADERS[0]]
	out.append_array(KINDS.keys())
	out.append_array(SHADERS.slice(1))
	out.append_array(FIGURES)
	return out

## Makes them one at a time from the next frame on, on the main thread, each once the worker pool has taken up the
## compiles before it: asking a .gdshader file for its RenderingServer shader, or a material for its shader, starts that
## compile there and then. Not under the Compatibility renderer, whose shaders compile on first draw anyway
## (AppRouter.sync_loads).
static func start() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or _step.is_valid() or done(): return
	if RenderingServer.get_current_rendering_method() == "gl_compatibility": return
	_gated = not made_before()
	_step = Callable(load("res://modules/dynamic_farm/farm_warmup.gd"), &"_make_next")
	tree.process_frame.connect(_step)

## What a start that made them all wrote: this engine's build, this list, its .gdshader files' code (C-401: an update
## that changed a shader's code, or a file it includes, with the list the same, compiles that shader anew: not from the
## shader cache, so the first start after it waits for the pool again) and that it sealed them (C-400: MADE_VERSION).
## `code` is shader_code()'s.
static func made_key(code = null) -> String:
	if code == null:
		if _code_md5.is_empty(): _code_md5 = _md5(shader_code())
		return "%s %s %s %s" % [Engine.get_version_info().hash, str(order()).md5_text(), _code_md5, MADE_VERSION]
	return "%s %s %s %s" % [Engine.get_version_info().hash, str(order()).md5_text(), _md5(code), MADE_VERSION]

## C-401: SHADERS' code and the code they include (#include "…", followed on), by path.
static func shader_code() -> Dictionary:
	var code := {}
	var queue: Array[String] = SHADERS.duplicate()
	queue.append_array(FIGURES)
	while not queue.is_empty():
		var path: String = queue.pop_front()
		if code.has(path): continue
		code[path] = FileAccess.get_file_as_string(path)
		for line: String in code[path].split("\n"):
			line = line.strip_edges()
			if not line.begins_with("#include"): continue
			var included := line.get_slice("\"", 1)
			if included.is_empty(): continue
			queue.append(included if included.begins_with("res://") else path.get_base_dir().path_join(included).simplify_path())
	return code

static func _md5(code: Dictionary) -> String:
	var paths := code.keys()
	paths.sort()
	var context := HashingContext.new()
	context.start(HashingContext.HASH_MD5)
	for path: String in paths:
		context.update(("%s\n%d\n" % [path, code[path].length()]).to_utf8_buffer())
		context.update(code[path].to_utf8_buffer())
	return context.finish().hex_encode()

static func made_before() -> bool:
	var config := ConfigFile.new()
	return config.load(made_file) == OK and config.get_value("warmup", "made", "") == made_key()

static func count() -> int:
	return parcel_count() + FIGURES.size()

## SEN-C-856: what the parcel opens with (SHADERS and KINDS), made before the first looks' pipelines.
static func parcel_count() -> int:
	return SHADERS.size() + KINDS.size()

static func done() -> bool:
	return _made.size() == count() and _gate < 0 and _piped

## Started and not done yet (the last compile may still be under way).
static func pending() -> bool:
	return _step.is_valid()

## SEN-C-856: started, and what the parcel opens with (parcel_count(), the first looks' pipelines) not done yet: what the
## host opening a parcel waits for. FIGURES come after.
static func parcel_pending() -> bool:
	return _step.is_valid() and (_made.size() < parcel_count() or not _piped)

static func _make_next() -> void:
	if _gate >= 0:
		if not WorkerThreadPool.is_task_completed(_gate): return
		WorkerThreadPool.wait_for_task_completion(_gate)
		_gate = -1
		_taken.append(Time.get_ticks_msec())
	# SEN-C-856: the parcel's, then the first looks' pipelines, then FIGURES (none while the host opens a parcel, nor while
	# the dressing room is open).
	var made_to := parcel_count() if not _piped else count()
	if _made.size() == parcel_count() and not _piped:
		if not _pipe(): return
		return
	if _made.size() < made_to and _piped and (opening or dressing or paused): return
	if _made.size() < made_to:
		var next: String = order()[_made.size()]
		if next.begins_with("res://"):
			var shader: Shader = load(next)
			_made.append(shader)
			_rids.append(shader.get_rid())
		else:
			var made := material(next)
			_made.append(made)
			made.inspect_native_shader_code() # its shader, made once per set-up while a material with it exists
		if _gated: _gate = WorkerThreadPool.add_task(Callable(load("res://modules/dynamic_farm/farm_warmup.gd"), &"_queued"), true)
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_step): tree.process_frame.disconnect(_step)
	_step = Callable()
	if _gated and tree != null and not _sealing.is_valid():
		_sealing = Callable(load("res://modules/dynamic_farm/farm_warmup.gd"), &"_seal_next")
		tree.process_frame.connect(_sealing)

## C-400: seals the next made one once SEAL_AFTER_MS have passed since its compiles were taken up: a RenderingServer
## material with its shader (a set-up's own, or a ShaderMaterial of a .gdshader file's, kept), whose first update at this
## frame's end writes the compile to the shader cache. Then writes made_file.
static func _seal_next() -> void:
	_drop_yards()
	if _seal < _made.size():
		if Time.get_ticks_msec() - _taken[_seal] < seal_after_ms: return
		var made: Resource = _made[_seal]
		if made is Shader:
			var shaded := ShaderMaterial.new()
			shaded.shader = made
			_sealed.append(shaded)
			shaded.get_rid()
		else:
			(made as Material).get_rid()
		_seal += 1
		return
	if not _dropping.is_empty(): return
	var config := ConfigFile.new()
	config.set_value("warmup", "made", made_key())
	config.save(made_file)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.process_frame.is_connected(_sealing): tree.process_frame.disconnect(_sealing)
	_sealing = Callable()

## Sealing still (a start that made them, after it is done).
static func sealing() -> bool:
	return _sealing.is_valid()

## SEN-C-879: a figure's shader (FIGURES) made and maybe still compiling on the worker pool: its compiles not all taken
## up yet (the gate), or taken up less than seal_after_ms ago (by then done, as _seal_next takes it). The profile's figure
## draws with them: opened meanwhile, its first frame waited for them (a phone's first run: 1.4–1.7 s against 0.3 s).
static func figures_compiling() -> bool:
	if not _gated or not _piped or _made.size() <= parcel_count(): return false
	if _gate >= 0: return true
	return not _taken.is_empty() and Time.get_ticks_msec() - _taken.back() < seal_after_ms

## SEN-C-879: READ_AHEAD or a yard still being read on the loader's threads (a dropped one too).
static func reading() -> bool:
	if _read == 1: return true
	return (_yards + _dropping).any(func(path: String) -> bool:
		return ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS)

## The gate's task: done once the pool has started every task queued before it.
static func _queued() -> void:
	pass

## C-377: reads READ_AHEAD on the loader's threads and drops it, then starts the first looks' pipelines once the renderer
## aims at the parcel's MSAA (from the frame after it is set); true once started.
## C-389, the cost of aiming it so: the setting is the whole project's, not the parcel view's. For the frame it is set
## (from this setting it to setting it back), every mesh made or put in a scene anywhere else, the map's among them, has
## its pipelines built ahead for the parcel's MSAA too, not for the MSAA its own view draws with, and builds those as it
## is first drawn, as if none were built ahead. That is one frame a start, after the shaders, usually while the map
## shows, and little else is made in it. Replace this with the engine's own way once it can build pipelines ahead for a
## given viewport's MSAA (or framebuffer format) without the project setting; drop it if the parcel comes to draw with
## the project's MSAA (dynamic_farm._take_parcel_aa).
static func _pipe() -> bool:
	if _read == 0:
		if (held or paused) and _gated: return false
		_read = 1 if _gated and ResourceLoader.load_threaded_request(READ_AHEAD) == OK else 2
		return false
	if _read == 1:
		if ResourceLoader.load_threaded_get_status(READ_AHEAD) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return false
		ResourceLoader.load_threaded_get(READ_AHEAD)
		_read = 2
	# SEN-C-856: none of what follows while the dressing room is open (dressing; SEN-C-879: the map's profile, paused): the
	# setting aimed at the parcel's MSAA goes back to its own until then. Once the yards are in their world, they go the
	# next frame as ever.
	if (dressing or paused) and not opening and not is_instance_valid(_yard_view):
		if _msaa_was != null: ProjectSettings.set_setting(MSAA_SETTING, _msaa_was)
		_msaa_was = null
		return false
	# SEN-C-856: then the yards, on the loader's threads too. SEN-C-879: one at a time, so what opens meanwhile waits for one
	# yard's builds at most (paused), not for all of them.
	if _yards_read == 0:
		_yards.clear()
		_yard_queue = yard_scenes() if _gated and not opening else ([] as Array[String])
		_yards_read = 2 if _yard_queue.is_empty() else 1
	if _yards_read == 1:
		if opening:
			_dropping.append_array(_yards)
			_yards.clear()
			_yard_queue.clear()
		for path: String in _yards:
			if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return false
		if not _yard_queue.is_empty():
			if held: return false
			var path: String = _yard_queue.pop_front()
			if ResourceLoader.load_threaded_request(path) == OK: _yards.append(path)
			return false
		_yards_read = 2
	var tree := Engine.get_main_loop() as SceneTree
	var msaa: int = mini(tree.root.msaa_3d, PARCEL_MSAA) if tree != null else PARCEL_MSAA
	if _msaa_was == null and ProjectSettings.get_setting(MSAA_SETTING) != msaa:
		_msaa_was = ProjectSettings.get_setting(MSAA_SETTING)
		ProjectSettings.set_setting(MSAA_SETTING, msaa)
		return false
	# SEN-C-856: the frame after the yards were put in their world (drawn at its end, the setting still aimed): they go.
	if is_instance_valid(_yard_view):
		_yard_view.queue_free()
		_yard_view = null
		return _aimed_back()
	for look: Array in PIPELINES:
		var made: Resource = _made[order().find(look[0])]
		var material := made as Material
		if made is Shader:
			var shaded := ShaderMaterial.new()
			shaded.shader = made
			material = shaded
		var surface := RenderingServer.mesh_get_surface(layout(look[1]).get_rid(), 0)
		surface["material"] = material.get_rid()
		RenderingServer.free_rid(RenderingServer.mesh_create_from_surfaces([surface]))
	_yard_view = _put_yards(tree)
	if _yard_view != null: return false
	return _aimed_back()

## The MSAA setting its own again; the pipelines started.
static func _aimed_back() -> bool:
	if _msaa_was != null: ProjectSettings.set_setting(MSAA_SETTING, _msaa_was)
	_msaa_was = null
	_piped = true
	return true

## SEN-C-856: the yards dropped while the host opened a parcel, let go of once read.
static func _drop_yards() -> void:
	for path: String in _dropping.duplicate():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		if status == ResourceLoader.THREAD_LOAD_LOADED: ResourceLoader.load_threaded_get(path)
		_dropping.erase(path)

## SEN-C-856: the yards' models, animals' and drops' (YARD_ART's livestock buildings' `scene`, its animals' and drops'
## `model`), those in the build.
static func yard_scenes() -> Array[String]:
	var out: Array[String] = []
	var raw = JSON.parse_string(FileAccess.get_file_as_string(YARD_ART)) if FileAccess.file_exists(YARD_ART) else null
	if not raw is Dictionary: return out
	for group: Array in [["buildings", "scene"], ["animals", "model"], ["drops", "model"]]:
		var entries = raw.get(group[0])
		if not entries is Dictionary: continue
		for name in entries:
			var entry = entries[name]
			var path := str(entry.get(group[1], "")) if entry is Dictionary else ""
			if path.is_empty() or out.has(path) or not ResourceLoader.exists(path): continue
			out.append(path)
	return out

## SEN-C-856: each yard read (_yards) put unseen in a world of its own, drawn once this frame; null when none was read.
static func _put_yards(tree: SceneTree) -> SubViewport:
	var models: Array[Node] = []
	for path: String in _yards:
		if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_LOADED: continue
		var packed := ResourceLoader.load_threaded_get(path) as PackedScene
		if packed != null: models.append(packed.instantiate())
	_yards.clear()
	if models.is_empty() or tree == null:
		for model in models: model.free()
		return null
	var view := SubViewport.new()
	view.name = "FarmWarmupYards"
	view.size = Vector2i(16, 16)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var camera := Camera3D.new()
	camera.cull_mask = ~UNSEEN_LAYER & 0xFFFFF
	view.add_child(camera)
	for model in models:
		for shape: Node in [model] + model.find_children("*", "VisualInstance3D", true, false):
			if shape is VisualInstance3D: (shape as VisualInstance3D).layers = UNSEEN_LAYER
		view.add_child(model)
	tree.root.add_child(view)
	return view

## A triangle in the vertex layout `kind` (LAYOUTS).
static func layout(kind: String) -> ArrayMesh:
	var triangle := SurfaceTool.new()
	triangle.begin(Mesh.PRIMITIVE_TRIANGLES)
	for corner in [Vector3.ZERO, Vector3.RIGHT, Vector3.BACK]:
		triangle.set_normal(Vector3.UP)
		if LAYOUTS[kind].tangent: triangle.set_tangent(Plane(Vector3.RIGHT, 1.0))
		triangle.set_color(Color.WHITE)
		triangle.add_vertex(corner)
	triangle.index()
	return triangle.commit(null, LAYOUTS[kind].flags)
