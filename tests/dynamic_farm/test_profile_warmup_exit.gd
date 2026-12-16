extends SceneTree
## SEN-C-880: the game quits while the profile's warm-up loads its script on a loader thread (profile_warmup.gd). Its
## owner goes with the load under way: the warm-up takes the load and waits until the task it queued behind the engine's
## own loads for the script has run; the process then quits at once. With six pool threads or fewer the engine loads the
## profile's scripts a second time just after the load is taken, and a quit meanwhile hung at exit on Linux (C-871#86) and
## crashed on macOS: run with worker_pool/max_threads 2 or 4 (override.cfg) to see it, as the 4-core merge check does.
const PROFILE := "res://scenes/dynamic_farm/parcel_profile.gd"
const WARM := "res://scenes/dynamic_farm/profile_warmup.gd"
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

func _run() -> void:
	var Warm: GDScript = load(WARM)
	Warm.made_file = "user://test_profile_warmup_exit_%d.cfg" % Time.get_ticks_usec()
	var owner := Node.new()
	owner.name = "StandInMap"
	root.add_child(owner)
	var node: Node = Warm.start(owner, func() -> bool: return true)
	var frames := 0
	while not Warm._loading and frames < 30:
		await process_frame
		frames += 1
	_check(node != null and Warm._loading and ResourceLoader.load_threaded_get_status(PROFILE) == ResourceLoader.THREAD_LOAD_IN_PROGRESS,
		"the profile's script loads on a loader thread (frame %d)" % frames)
	var gone := Time.get_ticks_msec()
	owner.free()
	print("PROFILE_WARMUP_EXIT_GONE ", JSON.stringify({"ms": Time.get_ticks_msec() - gone, "threads":
		ProjectSettings.get_setting("threading/worker_pool/max_threads")}))
	_check(not is_instance_valid(node) and not Warm.loading() and Warm.kept != null and Warm.kept.resource_path == PROFILE,
		"its owner gone: the load taken, the script kept")
	_check(not Warm.settling() and not Warm.pending(), "and the engine's loads for it after it waited for")
	DirAccess.remove_absolute(Warm.made_file)
	print("PROFILE_WARMUP_EXIT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
