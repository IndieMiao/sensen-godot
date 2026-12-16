extends SceneTree
## SEN-C-871: the profile's script loads on a loader thread while its owner is quiet (profile_warmup.gd), and nothing it
## loads is P0Ui (5000 lines and the ~250 P0 scripts, scenes and pictures it preloads: a phone's first profile stood
## 4.4–5.1 s once nothing had loaded P0Ui before the tap). Under a stand-in owner, in a new process: nothing is asked for
## while the owner is busy, nor while the pier kit's script or one of AppRouter's scenes is loading beside it; then the
## script's load goes to a loader thread; wait() takes it and keeps it, and the warm-up goes; a second start does nothing;
## profile() hands the kept script.
const P0_UI := "res://scenes/p0/p0_ui.gd"
const PROFILE := "res://scenes/dynamic_farm/parcel_profile.gd"
const WARM := "res://scenes/dynamic_farm/profile_warmup.gd"
var checks := 0
var failures := 0
var busy := true

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

## A stand-in PierKitWarmup whose script is still loading.
static func kit_loading() -> Node:
	var source := GDScript.new()
	source.source_code = "extends Node\nfunc loading() -> bool: return true\n"
	source.reload()
	var kit: Node = source.new()
	kit.name = "PierKitWarmup"
	return kit

func _run() -> void:
	_check(not ResourceLoader.has_cached(P0_UI) and not ResourceLoader.has_cached(PROFILE),
		"a new process: neither P0Ui nor the profile loaded yet")
	var Warm: GDScript = load(WARM)
	var owner := Node.new()
	owner.name = "StandInMap"
	root.add_child(owner)
	var node: Node = Warm.start(owner, func() -> bool: return not busy)
	_check(node != null and node.get_parent() == owner, "started under its owner")
	for i in 5: await process_frame
	_check(not Warm.loading() and Warm.kept == null and not ResourceLoader.has_cached(PROFILE),
		"nothing asked for while the owner is busy")
	var kit := kit_loading()
	owner.add_child(kit)
	busy = false
	for i in 5: await process_frame
	_check(not Warm.loading() and not ResourceLoader.has_cached(PROFILE), "nor while the pier kit's script is loading")
	kit.free()
	var router: Node = root.get_node_or_null(^"AppRouter")
	_check(router != null and router.has_method(&"threaded_loads_pending") and not router.threaded_loads_pending(),
		"AppRouter: no scene loading")
	router.set(&"_navigation_pending", true)
	for i in 5: await process_frame
	_check(router.threaded_loads_pending() and not Warm.loading() and not ResourceLoader.has_cached(PROFILE),
		"nor while AppRouter loads a scene")
	router.set(&"_navigation_pending", false)
	# Its own flag, not loading(): that takes a load already done (a fast desktop's within the frame).
	var frames := 0
	while not Warm._loading and frames < 10:
		await process_frame
		frames += 1
	_check(Warm._loading and ResourceLoader.load_threaded_get_status(PROFILE) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE,
		"the owner quiet: the profile's script loads on a loader thread (frame %d)" % frames)
	Warm.wait()
	_check(not Warm.loading() and Warm.kept != null and Warm.kept.resource_path == PROFILE and Warm.kept.can_instantiate(),
		"wait(): the load taken, the script kept")
	await process_frame
	await process_frame
	_check(not is_instance_valid(node), "the warm-up goes once the script is kept")
	_check(not ResourceLoader.has_cached(P0_UI), "the profile's scripts do not load P0Ui")
	_check(Warm.start(owner, Callable()) == null, "a second start does nothing")
	_check(Warm.profile() == Warm.kept, "profile(): the kept script")
	owner.free()
	await _loader_quiet()
	print("PROFILE_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## Until no resource has come into or gone from the cache for 0.5 s (at most 20 s). With six pool threads or fewer
## (desktop's default is one a core, so a 4-core CI runner; phones get 8, project.godot) the loader reloads the
## profile's scripts a second time on its thread after the load is taken, loading their pictures and shaders again
## (GDScriptCache's last-resort reload). A quit meanwhile hung the Linux merge check at exit (C-871#86) and crashes on
## macOS.
func _loader_quiet() -> void:
	var count := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
	var since := Time.get_ticks_msec()
	var until := since + 20000
	while Time.get_ticks_msec() - since < 500 and Time.get_ticks_msec() < until:
		await process_frame
		var now := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
		if now != count:
			count = now
			since = Time.get_ticks_msec()
