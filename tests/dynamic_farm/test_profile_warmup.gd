extends SceneTree
## SEN-C-871: the profile's script loads on a loader thread while its owner is quiet (profile_warmup.gd), and nothing it
## loads is P0Ui (5000 lines and the ~250 P0 scripts, scenes and pictures it preloads: a phone's first profile stood
## 4.4–5.1 s once nothing had loaded P0Ui before the tap). Under a stand-in owner, in a new process: nothing is asked for
## while the owner is busy, nor while the pier kit's script or one of AppRouter's scenes is loading beside it; then the
## script's load goes to a loader thread; wait() takes it and keeps it, and the warm-up goes; a second start does nothing;
## profile() hands the kept script. SEN-C-879: nor while the farm's warm-up reads a model on the loader's threads, which
## holds its own reads while this one loads (FarmWarmup.held); pending() until the script is in; the first start of a
## build (first_start()) until a start of it has kept the script (made_file). SEN-C-880: kept by a tap's load on the main
## thread (profile()) too; the warm-up goes only once the task it queued behind the engine's own loads for the script has
## run (settling()), and the process quits as soon as it has (with six pool threads or fewer the engine loads the
## profile's scripts a second time after the load is taken: a quit meanwhile hung the Linux merge check at exit, C-871#86,
## and crashes on macOS). test_profile_warmup_exit quits with the load under way.
const P0_UI := "res://scenes/p0/p0_ui.gd"
const PROFILE := "res://scenes/dynamic_farm/parcel_profile.gd"
const WARM := "res://scenes/dynamic_farm/profile_warmup.gd"
const FARM_WARM := "res://modules/dynamic_farm/farm_warmup.gd"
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
	var FarmWarm: GDScript = load(FARM_WARM)
	Warm.made_file = "user://test_profile_warmup_%d.cfg" % Time.get_ticks_usec()
	_check(Warm.first_start() and not Warm.pending(), "no start of this build has kept the script: a first start")
	var owner := Node.new()
	owner.name = "StandInMap"
	root.add_child(owner)
	var node: Node = Warm.start(owner, func() -> bool: return not busy)
	_check(node != null and node.get_parent() == owner and Warm.pending(), "started under its owner, pending")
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
	FarmWarm._read = 1   # READ_AHEAD on the loader's threads
	for i in 5: await process_frame
	_check(FarmWarm.reading() and not Warm.loading() and not ResourceLoader.has_cached(PROFILE),
		"nor while the farm's warm-up reads a model")
	FarmWarm._read = 0
	# Its own flag, not loading(): that takes a load already done (a fast desktop's within the frame).
	var frames := 0
	while not Warm._loading and frames < 10:
		await process_frame
		frames += 1
	_check(Warm._loading and ResourceLoader.load_threaded_get_status(PROFILE) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE,
		"the owner quiet: the profile's script loads on a loader thread (frame %d)" % frames)
	_check(FarmWarm.held and Warm.pending() and Warm.first_start(), "the farm's warm-up holds its reads meanwhile")
	Warm.wait()
	_check(not Warm.loading() and Warm.kept != null and Warm.kept.resource_path == PROFILE and Warm.kept.can_instantiate(),
		"wait(): the load taken, the script kept")
	_check(Warm._settle >= 0, "a task queued behind what the engine still loads for it")
	_check(not FarmWarm.held and not Warm.pending(), "the farm's warm-up's reads let go, nothing pending")
	var made := ConfigFile.new()
	_check(not Warm.first_start() and made.load(Warm.made_file) == OK and made.get_value("warmup", "build", "") == Warm.build_key()
			and Warm.build_key().begins_with("%d " % ApiClient.build_version()),
		"kept: this build's later starts are not first ones (%s)" % Warm.build_key())
	made.set_value("warmup", "build", "1 another-engine")
	made.save(Warm.made_file)
	_check(Warm.first_start(), "another build's (an update): a first start again")
	DirAccess.remove_absolute(Warm.made_file)
	var until := Time.get_ticks_msec() + 5000
	while is_instance_valid(node) and Time.get_ticks_msec() < until: await process_frame
	_check(not is_instance_valid(node) and Warm._settle == -1 and not Warm.settling(),
		"the warm-up goes once the script is kept and its task behind the engine's loads has run")
	_check(not ResourceLoader.has_cached(P0_UI), "the profile's scripts do not load P0Ui")
	_check(Warm.start(owner, Callable()) == null, "a second start does nothing")
	_check(Warm.profile() == Warm.kept, "profile(): the kept script")
	var script_was: GDScript = Warm.kept
	Warm.kept = null
	_check(Warm.first_start() and Warm.profile() == script_was and not Warm.first_start(),
		"a tap that loads it on the main thread: this build's later starts are not first ones either")
	DirAccess.remove_absolute(Warm.made_file)
	# A load taken that failed (nothing kept: the tap loads it) is not asked for again while the warm-up waits for its
	# task behind the engine's loads; the warm-up goes, nothing kept.
	Warm.kept = null
	var failing: Node = Warm.start(owner, func() -> bool: return true)
	failing.set(&"_asked", true)
	Warm._loading = true   # as asked; the loader has no such load: taken, it gives nothing
	until = Time.get_ticks_msec() + 5000
	while is_instance_valid(failing) and Time.get_ticks_msec() < until: await process_frame
	_check(not is_instance_valid(failing) and Warm.kept == null and not Warm.loading() and not Warm.pending(),
		"a load that failed: not asked for again, the warm-up goes")
	Warm.kept = script_was
	DirAccess.remove_absolute(Warm.made_file)
	owner.free()
	print("PROFILE_WARMUP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
