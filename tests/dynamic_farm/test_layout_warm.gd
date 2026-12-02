extends SceneTree
## C-300 (V-1294): the layout's scripts (farm_layout.gd and what it preloads) and the parcel's scene, which preloads
## them, are never loaded at the same time: two threaded loads of the same scripts deadlocked the loader (an Android
## emulator froze 10 entries out of 11). In a fresh process, as the map's Enter does: the scripts load first, on their
## own (farm_layout_job.warm); the parcel's scene is asked for only once they are in, by the map's callback and by a
## host opened meanwhile (it waits); the layout asked for meanwhile starts then, with the script the main thread holds,
## alongside the scene's load, and the parcel's scene takes it.
## C-375: a host that leaves the tree (not yet freed) just before the scripts are in never asks for its scene: nobody
## would take that request.
## Loaded at run time: the scene's scripts use autoloads a preload here would compile before.
const JOB := "res://modules/dynamic_farm/farm_layout_job.gd"
const HOST := "res://scenes/dynamic_farm/dynamic_farm_host.tscn"
const FARM := "res://tests/dynamic_farm/fixtures/r4/p-5402049.json"
const OTHER_FARM := "res://tests/dynamic_farm/fixtures/r4/p-3139010.json"
const WAIT_MS := 60000
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

func _run() -> void:
	var Job: GDScript = load(JOB)
	# The host's own scene first (it holds none of the layout's scripts): nothing loads on the main thread later.
	var Host: PackedScene = load(HOST)
	var farm = JSON.parse_string(FileAccess.get_file_as_string(FARM))
	_check(not ResourceLoader.has_cached(Job.LAYOUT) and not ResourceLoader.has_cached(Job.VIEW),
		"a fresh process: neither the layout's scripts nor the parcel's scene loaded")
	var view_when_called := [-1]
	var map_callback := func():
		view_when_called[0] = ResourceLoader.load_threaded_get_status(Job.VIEW)
		ResourceLoader.load_threaded_request(Job.VIEW, "PackedScene") # as dynamic_farm_map._request_farm_view
	_check(Job.warm(map_callback) and Job.warming(), "Enter: the layout's scripts start loading on their own")
	_check(not Job.warm(func(): pass) or Job.warming(), "asked again meanwhile, the same load")
	Job.start(farm)
	_check(Job.waiting() == 1 and Job.pending() == 1, "the parcel's data read meanwhile: its layout waits for the scripts")
	# A host opened while they load (the walk home was short): it does not ask for its scene yet.
	var host: Node3D = Host.instantiate()
	host.setup({"farm": farm, "dataset": farm.dataset_version, "block_id": farm.block_id, "preview_only": true})
	root.add_child(host)
	_check(host._view_after_warm and not host._view_requested, "a host opened meanwhile waits to ask for its scene")
	# C-375: another parcel's host, opened meanwhile too, leaves the tree (Back; not yet freed) in the last frame of the
	# scripts' load: its wait resumes in the next frame, after the scripts are in.
	var other = JSON.parse_string(FileAccess.get_file_as_string(OTHER_FARM))
	var gone: Node3D = Host.instantiate()
	gone.setup({"farm": other, "dataset": other.dataset_version, "block_id": other.block_id, "preview_only": true})
	root.add_child(gone)
	_check(gone._view_after_warm and not gone._view_requested, "the other host waits to ask for its scene too")
	var overlap := false
	var until := Time.get_ticks_msec() + WAIT_MS
	while Job.warming() and Time.get_ticks_msec() < until:
		if ResourceLoader.load_threaded_get_status(Job.VIEW) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE: overlap = true
		await process_frame
		if Job.warming() and gone.is_inside_tree():
			# This frame's watch has seen the scripts still loading: wait here until they are in, then leave.
			while ResourceLoader.load_threaded_get_status(Job.LAYOUT) == ResourceLoader.THREAD_LOAD_IN_PROGRESS \
					and Time.get_ticks_msec() < until:
				OS.delay_msec(1)
			root.remove_child(gone)
	_check(not Job.warming() and not overlap, "the parcel's scene was never asked for while the scripts loaded")
	for i in 3: await process_frame
	_check(not gone.is_inside_tree() and gone._leaving and not gone._view_requested and not gone._view_after_warm,
		"the host gone before the scripts were in never asks for its scene (nobody would take it)")
	gone.free()
	_check(view_when_called[0] == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE and Job._script != null,
		"the scripts in, the map's callback runs (the scene not yet asked for) and the script is held")
	_check(Job.pending() == 0 and ResourceLoader.load_threaded_get_status(Job.VIEW) == ResourceLoader.THREAD_LOAD_IN_PROGRESS,
		"the layout starts at once, alongside the parcel's scene's load")
	until = Time.get_ticks_msec() + WAIT_MS
	while host._state != "ready" and host._state != "error" and Time.get_ticks_msec() < until:
		await process_frame
	_check(not host._view_after_warm and host._state == "ready", "the host asked for its scene once they were in, and is up")
	_check(is_instance_valid(host._view) and host._view.ahead and Job.waiting() == 0 and Job._script == null,
		"its scene took the layout started ahead; the held script let go")
	host.queue_free()
	await process_frame
	until = Time.get_ticks_msec() + WAIT_MS
	while Job.orphans() > 0 and Time.get_ticks_msec() < until: await process_frame
	# Loaded already, nothing to wait for: the scene is asked for at once.
	_check(not Job.warm(func(): pass) and not Job.warming(), "the scripts in the cache, no load first")
	Job.release()
	print("LAYOUT_WARM_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
