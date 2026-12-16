extends Node
## SEN-C-871: the profile's script (parcel_profile.gd, with the pages and the UI kit it preloads) loaded on a loader thread
## while the map shows, so the first tap on the account chip finds it loaded. Loaded on the tap itself, on the main thread,
## a phone's first profile after a start stood still 4.4–5.1 s (vivo S10; a tablet's 2.6 s of loading, 3.0 s in all), the
## next ones not at all (V-3145, C-864#95). 0.4.13 showed 0.8 s only on a first run: its age page, asked on every new
## install, had loaded P0Ui and with it most of what the profile loads; once the server keeps the answer (C-718, SEN-C-720)
## nothing loads them before the tap, and 0.4.13 itself stood 2.5 s on that tablet after a restart.
## Asked for once the map is quiet (the owner's `idle`: nothing opening, travelling or over it, none of its own scenes
## loading) and what the parcel opens with is made (FarmWarmup.parcel_pending(): its reads on the loader's threads done),
## AppRouter has no scene loading (threaded_loads_pending()), the saved outfit's parts are loaded (Avatar.warming()) and
## no pier kit script is loading (PierKitWarmup.loading()). Never beside another threaded load of scripts: two loading
## the same scripts deadlocked the loader (V-1294, farm_layout_job.gd). So none starts while this one runs (loading()):
## the map leaves its trips' and its parcel's early loads be, and opens a scene once this one is in; the pier kit's script
## waits its turn. A tap meanwhile waits for the rest of it (profile()). Not under the Compatibility renderer, whose
## threaded loads never finish (AppRouter.sync_loads): there the tap loads it, as before. The script is kept for the
## process, so the parcel's own profile finds it loaded too.

const PROFILE := "res://scenes/dynamic_farm/parcel_profile.gd"
const FarmWarmup := preload("res://modules/dynamic_farm/farm_warmup.gd")

## The profile's script once loaded here or by profile(), kept for the process.
static var kept: GDScript
## Whether its load is on the loader's thread (taken by wait()).
static var _loading := false

## The owner's: true while nothing is opening, travelling or open over it (the map's).
var idle := Callable()

## A warm-up under `parent` (the map), loading while `owner_idle` says so; null when the script is in already or threaded
## loads do not finish here.
static func start(parent: Node, owner_idle := Callable()) -> Node:
	if kept != null or _loading or RenderingServer.get_current_rendering_method() == "gl_compatibility": return null
	var node: Node = load("res://scenes/dynamic_farm/profile_warmup.gd").new()
	node.name = "ProfileWarmup"
	node.idle = owner_idle
	parent.add_child(node)
	return node

## The script's load is on the loader's thread (one that has ended is taken here, so a frame-by-frame wait for it ends
## whether or not the warm-up still runs).
static func loading() -> bool:
	if _loading and ResourceLoader.load_threaded_get_status(PROFILE) != ResourceLoader.THREAD_LOAD_IN_PROGRESS: wait()
	return _loading

## The load on the loader's thread, if any, waited for and its script kept: before any other threaded load starts.
static func wait() -> void:
	if not _loading: return
	_loading = false
	kept = ResourceLoader.load_threaded_get(PROFILE) as GDScript

## The profile's script for a tap: kept, the load under way waited for, else loaded here.
static func profile() -> GDScript:
	wait()
	if kept == null: kept = load(PROFILE)
	return kept

## Tests: a new process's state (the loaded script stays in ResourceLoader's cache while anything holds it).
static func forget() -> void:
	wait()
	kept = null

## Quiet: the parcel's part of the farm's warm-up made, no other threaded load under way, the owner idle.
func quiet() -> bool:
	if FarmWarmup.parcel_pending(): return false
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
		queue_free()   # taken (failed: nothing kept, and the tap loads it)
		return
	if kept != null:   # taken by wait() or profile()
		queue_free()
		return
	if not quiet(): return
	if ResourceLoader.has_cached(PROFILE): kept = load(PROFILE)
	else: _loading = ResourceLoader.load_threaded_request(PROFILE, "GDScript") == OK
	if not _loading: queue_free()

## Gone with the map while the load is under way: waited for, not left running (C-781: loads still on their threads as
## the engine shut down aborted it).
func _exit_tree() -> void:
	wait()
