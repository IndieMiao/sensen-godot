extends Node
## C-376: the pier's fishing kit (FishingPresentation.fishing_kit: the rod's, line's and every oval's material and the
## ovals' sphere) made and drawn while the map shows, after C-352's FarmWarmup, so a first visit to the pier after
## installing finds the kit's shaders built and draws nothing of it once it is ready. Before, a cold visit drew the kit
## step by step after ready (C-368, KitWarm): on a phone's first run three or four single frames of up to 0.9 s under
## GLES3 and 1.3 s under Vulkan (V-1371; C-368#37, #38).
## The kit is the process's (kit): the pier builds every cast from it, and a visit once it is drawn whole is hot whatever
## the pier's mark says (parcel_pier._warm_splash: the kit, its shaders built, drawn unseen on the way in, nothing after
## ready). Its shaders stay made while it is held: GL Compatibility's programs, and Forward Mobile's shaders and
## pipelines, belong to the materials' shaders.
## Drawn as the pier draws it (KitWarm's steps, GAP frames apart, each piece unseen), in a SubViewport of its own world
## set up as the pier's (environment(), sun(), a camera; the root viewport's 3D settings): GL Compatibility builds a
## program for the lights and environment it is first drawn with, Forward Mobile its pipelines for the framebuffer's
## formats. The materials are made first, one part a frame, so under Forward Mobile their compiles have started on the
## engine's worker threads before anything draws with them (as FarmWarmup's).
## A step is drawn only while the map is quiet (idle: nothing opening, travelling or over it; no touch nor camera move for
## IDLE_MS): under GLES3 its program is built in the frame that draws it. Put away with the map (its processing disabled) it
## stops where it is and picks up from there when the map shows again; the pier draws what is left (steps_done).
## Once every step is drawn it marks the drawing done for this build, renderer and driver as the pier's own stepped
## drawing does (mark_path(), key()), and goes.
const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")
## SEN-C-871: the profile's script, loaded on a loader thread too: never beside this one's (V-1294).
const ProfileWarmup := preload("res://scenes/dynamic_farm/profile_warmup.gd")
## The fishing presentation's script (with fishing_splash.gd, its ring's shader and farm_camera.gd): the map's script
## does not load it, and nothing here does before the map is quiet. V-1384: loaded on the map's _ready (start() asked
## step_count()) it cost the map's first frame 0.39-0.41 s on a phone, every run; so start() and done() leave it be
## (no step can be drawn before it is loaded), and the warm-up has it loaded on a thread (_presentation_ready).
const PRESENTATION := "res://modules/fishing/fishing_presentation.gd"
## The pier's line colour (parcel_pier.LINE_INK): the kit's line material is made in it.
const LINE_INK := Color("#2F3A33B3")
## Frames between two drawn steps (the pier's KIT_WARM_GAP).
const GAP := 6
## The map counts as quiet this long after its last touch.
const IDLE_MS := 1500
## The stand-in world's render size (its pieces are unseen anyway).
const VIEW_SIZE := Vector2i(64, 64)
## Where the pieces stand in front of the camera (the pier's SPLASH_WARM_AT).
const WARM_AT := Vector3(0, 0, -2.0)
## C-368 (V-1347): the file in the app's cache that records a finished stepped drawing for key().
const MARK := "fishing_kit_warm.txt"

## The process's kit, filled in place (by this or the pier) and held for as long as the process runs.
static var kit: Dictionary = {}
## KitWarm steps drawn so far in this process (here or at the pier); every one: done().
static var steps_done := 0

## The map's: true while nothing is opening, travelling or open over it.
var idle := Callable()
## Where the finished drawing is marked ("": the app's cache; tests set theirs).
var mark_file := ""
## The stand-in world, its camera and the drawing (null until the kit is made).
var view: SubViewport
var camera: Camera3D
var warm: Node3D
## Kit parts made so far (FishingPresentation.KIT_PARTS), their RenderingServer materials kept.
var made := 0
var _rids: Array[RID] = []
var _touched_ms := -IDLE_MS
## PRESENTATION once loaded (_presentation_ready); whether its threaded load was asked for.
var _presentation: GDScript
var _loading := false
var _load_failed := false

## A warm-up under `parent` (the map), drawing while `map_idle` says so; null when the kit is drawn already.
static func start(parent: Node, map_idle := Callable()) -> Node:
	if done(): return null
	var node: Node = load("res://scenes/dynamic_farm/pier_kit_warmup.gd").new()
	node.name = "PierKitWarmup"
	node.idle = map_idle
	parent.add_child(node)
	return node

static func step_count() -> int:
	return (load(PRESENTATION).KitWarm.STEPS as Array).size()

## Every step drawn. With none drawn (a step is drawn only once PRESENTATION is loaded) the script is not loaded to say no.
static func done() -> bool:
	return steps_done > 0 and steps_done >= step_count()

## Every step drawn (the pier's own drawing finished).
static func all_drawn() -> void:
	steps_done = step_count()

## Tests: a new process's state (no kit, nothing drawn).
static func forget() -> void:
	kit = {}
	steps_done = 0

## C-368 (V-1347): what a finished stepped drawing is recorded under: the build and engine, the renderer (`method`, ""
## the running one) and the driver.
## C-381 (C-368#126): and the kit itself (FishingPresentation.kit_digest: its materials' settings, colours and drawing
## steps), so a build with a changed kit is cold once on the same engine and driver. The project's version
## (application/config/version) is unset in the packages and the Android versionCode cannot be read from a script, so
## the build is told apart by its kit, the part of it this mark is about. Asked only where PRESENTATION is loaded (the
## pier, a finished drawing).
static func key(method := "") -> String:
	return "%s|kit=%s|%s|%s|%s|%s" % [ProjectSettings.get_setting("application/config/version", ""),
		load(PRESENTATION).kit_digest(LINE_INK), Engine.get_version_info().string,
		method if method != "" else RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_api_version()]

## The mark's file (`path`, "" the app's cache).
static func mark_path(path := "") -> String:
	return path if path != "" else OS.get_cache_dir().path_join(MARK)

static func mark(path := "", method := "") -> void:
	var f := FileAccess.open(mark_path(path), FileAccess.WRITE)
	if f == null: return
	f.store_string(key(method))
	f.close()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouseButton \
		or event is InputEventMouseMotion and event.button_mask != 0:
		touched()

## A touch, or the map's camera moving (a drag on the native map, a flight): not quiet for IDLE_MS.
func touched() -> void:
	_touched_ms = Time.get_ticks_msec()

## Quiet: the farm's own warm-up over, the map idle and untouched for IDLE_MS.
func quiet() -> bool:
	if FarmWarmup.pending(): return false
	if Time.get_ticks_msec() - _touched_ms < IDLE_MS: return false
	return not idle.is_valid() or bool(idle.call())

func _process(_dt: float) -> void:
	if done() and warm == null:   # drawn at the pier before this began drawing
		_finish()
		return
	var go := quiet()
	if is_instance_valid(warm): warm.active = go
	if not _presentation_ready(go) or not go: return
	var presentation := _presentation
	var parts: Array = presentation.KIT_PARTS
	if made < parts.size():
		presentation.add_kit_part(kit, parts[made], LINE_INK)
		_keep(parts[made])
		made += 1
		return
	if view == null:
		_build_view()
		return
	if warm == null:
		warm = presentation.KitWarm.new(kit, LINE_INK)
		warm.gap = GAP
		warm.step = steps_done
		warm.finished.connect(_drawn)
		camera.add_child(warm)
		warm.position = WARM_AT
		warm.start()
	warm.step = maxi(warm.step, steps_done)   # the pier may have drawn some meanwhile
	steps_done = maxi(steps_done, warm.step)
	# This frame's drawing (a step may be added below, in the KitWarm's own _process): the world renders only in frames
	# the warm-up runs, never while the map is put away.
	view.render_target_update_mode = SubViewport.UPDATE_ONCE

## Whether PRESENTATION is loaded (_presentation); `go`: the map is quiet. Already loaded (the pier opened, a test): taken
## as it is. Otherwise loaded on a loader thread, asked for in the first quiet frame (after FarmWarmup, whose compiles
## use the worker threads) and looked at in every frame the warm-up runs after: the frame that takes it does not parse
## it. Only with no loader thread to be had is it loaded in a quiet frame itself, as before.
func _presentation_ready(go: bool) -> bool:
	if _presentation != null: return true
	if _loading:
		var status := ResourceLoader.load_threaded_get_status(PRESENTATION)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return false
		_loading = false
		if status == ResourceLoader.THREAD_LOAD_LOADED: _presentation = ResourceLoader.load_threaded_get(PRESENTATION)
		else: _load_failed = true
		if _presentation != null: return true
	if not go: return false
	if not _load_failed and not ResourceLoader.has_cached(PRESENTATION):
		if ProfileWarmup.loading(): return false
		_loading = ResourceLoader.load_threaded_request(PRESENTATION, "GDScript") == OK
		if _loading: return false
		_load_failed = true
	_presentation = load(PRESENTATION)
	return _presentation != null

## PRESENTATION's load is on a loader thread (SEN-C-871: ProfileWarmup waits for it).
func loading() -> bool:
	return _loading

## Put away with the map (its processing disabled) or gone with it: the steps drawn so far are the process's (the pier
## goes on from there).
func _notification(what: int) -> void:
	if what in [NOTIFICATION_DISABLED, NOTIFICATION_EXIT_TREE] and is_instance_valid(warm):
		steps_done = maxi(steps_done, warm.step)

## A part's materials asked for their RenderingServer materials: each one's shader made, under Forward Mobile its
## compile started.
func _keep(part: String) -> void:
	match part:
		"rod": _rids.append((kit.rod as Material).get_rid())
		"line": _rids.append((kit.line as Material).get_rid())
		"ovals":
			for material: Material in kit.ovals.values(): _rids.append(material.get_rid())

## The stand-in world: the pier's environment and sun, an orthographic camera, the root viewport's 3D settings (the
## framebuffer's formats; the pier draws on the root viewport, opaque).
func _build_view() -> void:
	view = SubViewport.new()
	view.name = "PierKitView"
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
	var env := WorldEnvironment.new()
	env.environment = environment()
	view.add_child(env)
	view.add_child(sun())
	camera = Camera3D.new()
	camera.name = "PierKitCamera"
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_WIDTH
	view.add_child(camera)
	camera.make_current()

func _drawn() -> void:
	all_drawn()
	mark(mark_file)
	printerr("C376_KIT_WARM map drawn key=%s" % key())
	_finish()

func _finish() -> void:
	set_process(false)
	set_process_input(false)
	queue_free()

## The pier's environment (parcel_pier._build_world).
static func environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.54, 0.75, 0.83)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("c4e5ed")
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.ambient_light_energy = 0.57
	return e

## The pier's sun (parcel_pier._build_world): shadowed but under GL Compatibility.
static func sun() -> DirectionalLight3D:
	var light := DirectionalLight3D.new()
	light.name = "Sun"
	light.rotation_degrees = Vector3(-43, 34, 0)
	light.light_color = Color("fff4e0")
	light.light_energy = 0.90
	light.shadow_bias = 0.06
	light.shadow_normal_bias = 0.52
	light.shadow_blur = 0.80
	light.shadow_enabled = RenderingServer.get_current_rendering_method() != "gl_compatibility"
	light.directional_shadow_max_distance = 40.0
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	return light
