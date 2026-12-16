extends Node
## SEN-C-871: the profile's script (parcel_profile.gd, with the pages and the UI kit it preloads) loaded on a loader thread
## while the map shows, so the first tap on the account chip finds it loaded. Loaded on the tap itself, on the main thread,
## a phone's first profile after a start stood still 4.4–5.1 s (vivo S10; a tablet's 2.6 s of loading, 3.0 s in all), the
## next ones not at all (V-3145, C-864#95). 0.4.13 showed 0.8 s only on a first run: its age page, asked on every new
## install, had loaded P0Ui and with it most of what the profile loads; once the server keeps the answer (C-718, SEN-C-720)
## nothing loads them before the tap, and 0.4.13 itself stood 2.5 s on that tablet after a restart.
## Asked for once the map is quiet (the owner's `idle`: nothing opening, travelling or over it, none of its own scenes
## loading, and what the parcel opens with made: FarmWarmup.parcel_pending()), AppRouter has no scene loading
## (threaded_loads_pending()), the saved outfit's parts are loaded (Avatar.warming()) and no pier kit script is loading
## (PierKitWarmup.loading()). Never beside another threaded load of scripts: two loading
## the same scripts deadlocked the loader (V-1294, farm_layout_job.gd). So none starts while this one runs (loading()):
## the map leaves its trips' and its parcel's early loads be, and opens a scene once this one is in; the pier kit's script
## waits its turn, so do the farm's warm-up's reads (FarmWarmup.held, FarmWarmup.reading()). Not under the Compatibility
## renderer, whose threaded loads never finish (AppRouter.sync_loads): there the tap loads it, as before. The script is
## kept for the process, so the parcel's own profile finds it loaded too.
## SEN-C-879: on a phone's first run the parcel's warm-up was made 9–10 s after the map showed (vivo S10), the load then
## took 6 s beside its compiles, and a tap meanwhile stood 4–9 s on the main thread waiting for it (V-3160). Now a tap
## while it is not in waits for it frame by frame with the account chip held (the map's _open_profile). The first start
## of a build (first_start(): a new install, cleared data, an update) loads it before the map is made: behind the sign-in
## panel, else behind a loading layer (the map's _hold_for_profile; the owner on C-871#63: “第一次可以增加loading时间”).
## Not while the map is made or loads its first scripts: the loader's thread holds GDScript's cache for the whole of the
## profile's scripts (GDScriptCache::get_full_script), and a script the main thread loads meanwhile waits for all of it
## (started as the map began: the sign-in panel's first frames stood 2.2 s, a later start's map came 2.4 s late).
## SEN-C-880: with one low-priority loader thread (a pool of six threads or fewer: Godot's default on desktop is one a
## core, a 4-core CI runner; phones get 8, project.godot) the engine loads the profile's scripts and pictures a second
## time on that thread just after the load is done (a load task it queued for one of them and ran itself meanwhile runs
## once the thread is free). A quit meanwhile hung at exit (Linux, C-871#86) or crashed (macOS). So the load once taken
## queues a task of its own behind it (settling()), and the warm-up stays until that has run; gone with its owner before
## that (the game quitting), it waits for it.

const PROFILE := "res://scenes/dynamic_farm/parcel_profile.gd"
const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")

## The profile's script once loaded here or by profile(), kept for the process.
static var kept: GDScript
## Whether its load is on the loader's thread (taken by wait()).
static var _loading := false
## SEN-C-879: a warm-up is under way (started, its script not kept yet, not given up).
static var _warming := false
## SEN-C-879: where a start that kept the script says which build did (first_start()); tests set their own.
static var made_file := "user://profile_warmup.cfg"
## SEN-C-880: the task queued on the loader's low-priority threads as the load was taken (wait()), until it has run;
## else -1.
static var _settle := -1
## SEN-C-880: the longest the warm-up's going waits for it (settle()), in ms: it took 0.1 s on a 4-thread pool (macOS).
const SETTLE_MS := 3000
## SEN-C-880, tests: a load on the loader's thread that never ends (loading() stays true while it is on).
static var stalled := false

## The owner's: true while nothing is opening, travelling or open over it (the map's).
var idle := Callable()
## SEN-C-880: its load asked for once (a failed one is not asked again while the warm-up waits for settling()).
var _asked := false

## A warm-up under `parent` (the map), loading while `owner_idle` says so; null when the script is in already or threaded
## loads do not finish here.
static func start(parent: Node, owner_idle := Callable()) -> Node:
	if kept != null or _loading or RenderingServer.get_current_rendering_method() == "gl_compatibility": return null
	var node: Node = load("res://scenes/dynamic_farm/profile_warmup.gd").new()
	node.name = "ProfileWarmup"
	node.idle = owner_idle
	parent.add_child(node)
	_warming = true
	return node

## SEN-C-879: a warm-up is under way and its script not in yet (it may still be waiting for its owner to be quiet).
static func pending() -> bool:
	return _warming and kept == null

## The script's load is on the loader's thread (one that has ended is taken here, so a frame-by-frame wait for it ends
## whether or not the warm-up still runs).
static func loading() -> bool:
	if _loading and not stalled and ResourceLoader.load_threaded_get_status(PROFILE) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		wait()
	return _loading

## The load on the loader's thread, if any, waited for and its script kept: before any other threaded load starts.
static func wait() -> void:
	if not _loading: return
	_loading = false
	FarmWarmup.held = false
	kept = ResourceLoader.load_threaded_get(PROFILE) as GDScript
	_settle = WorkerThreadPool.add_task(func() -> void: pass, false)   # SEN-C-880: behind what the engine still loads
	if kept != null: _made()

## SEN-C-880: the engine may still load for the profile on its low-priority threads: the task wait() queued behind it
## has not run yet.
static func settling() -> bool:
	if _settle >= 0 and WorkerThreadPool.is_task_completed(_settle):
		WorkerThreadPool.wait_for_task_completion(_settle)
		_settle = -1
	return _settle >= 0

## SEN-C-880: settling() waited out on this thread, SETTLE_MS at most.
static func settle() -> void:
	var until := Time.get_ticks_msec() + SETTLE_MS
	while settling() and Time.get_ticks_msec() < until: OS.delay_msec(1)

## The profile's script for a tap: kept, the load under way waited for, else loaded here (SEN-C-880: a start that loads
## it so says so too, made_file, as one whose warm-up got it in).
static func profile() -> GDScript:
	wait()
	if kept == null:
		kept = load(PROFILE)
		if kept != null: _made()
	return kept

## Tests: a new process's state (the loaded script stays in ResourceLoader's cache while anything holds it).
static func forget() -> void:
	wait()
	settle()
	kept = null
	_warming = false

## SEN-C-879: no start of this build has kept the script yet (made_file, written once one has): a new install, cleared
## data or an update.
static func first_start() -> bool:
	var config := ConfigFile.new()
	return config.load(made_file) != OK or config.get_value("warmup", "build", "") != build_key()

## This build: its versionCode (ApiClient.build_version(), 0 off the packages) and its engine.
static func build_key() -> String:
	return "%d %s" % [ApiClient.build_version(), Engine.get_version_info().hash]

## Kept by the warm-up: this build's later starts are not first ones.
static func _made() -> void:
	if not first_start(): return
	var config := ConfigFile.new()
	config.set_value("warmup", "build", build_key())
	config.save(made_file)

## Quiet: no other threaded load under way (the farm's warm-up's reads among them), the owner idle (SEN-C-879: the map's
## says when the parcel's warm-up is made, FarmWarmup.parcel_pending(), unless a tap or a first start wants it sooner).
func quiet() -> bool:
	if FarmWarmup.reading(): return false
	var router := get_node_or_null(^"/root/AppRouter")
	if router != null and router.has_method(&"threaded_loads_pending") and router.threaded_loads_pending(): return false
	var avatar := get_node_or_null(^"/root/Avatar")
	if avatar != null and avatar.has_method(&"warming") and avatar.warming(): return false
	var kit := get_parent().get_node_or_null(^"PierKitWarmup") if get_parent() != null else null
	if kit != null and kit.has_method(&"loading") and kit.loading(): return false
	return not idle.is_valid() or bool(idle.call())

func _process(_dt: float) -> void:
	if _loading:
		if loading(): return
		# taken (failed: nothing kept, and the tap loads it)
	elif kept == null and not _asked:   # else taken by wait() or profile(), or failed
		if not quiet(): return
		_asked = true
		if ResourceLoader.has_cached(PROFILE):
			kept = load(PROFILE)
			_made()
		else:
			_loading = ResourceLoader.load_threaded_request(PROFILE, "GDScript") == OK
			FarmWarmup.held = _loading
			if _loading: return
	if not settling(): queue_free()   # SEN-C-880: once what the engine still loads for it is in

## Gone with the map while the load is under way: waited for, not left running (C-781: loads still on their threads as
## the engine shut down aborted it); SEN-C-880: and what the engine still loads for it after it (settle()).
func _exit_tree() -> void:
	wait()
	settle()
	_warming = false
