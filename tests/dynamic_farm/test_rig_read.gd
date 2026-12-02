extends SceneTree
## C-371: the base rig is read once as the Avatar service starts and kept, so create_rig never waits on the main thread
## for a read under way. Before, C-289's warm_rig read it on the loader's threads and a create_rig meanwhile waited
## for that read (load_threaded_get); with the loader's threads busy with work waiting for the main thread (as a
## layout making meshes under Compatibility) it never went on.
## - at start the scene is read and kept, nothing reads it on threads;
## - the loader's threads all held by work waiting for the main thread, a read of the rig asked for on them (as
##   warm_rig did): it finds the scene read, nothing under way, and create_rig meanwhile comes at once (before: it
##   waited until that work gave up, HOLD_LIMIT_MS);
## - each rig is whole: its skeleton, its animations, the loader and its activity.
const HOLD_LIMIT_MS := 5000
var checks := 0
var failures := 0
var _gate := Semaphore.new()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

## Work on the loader's threads waiting for the main thread to let it go (at most HOLD_LIMIT_MS, so a create_rig that
## waits for a read behind it fails this test instead of hanging it).
func _hold() -> void:
	var start := Time.get_ticks_msec()
	while not _gate.try_wait() and Time.get_ticks_msec() - start < HOLD_LIMIT_MS: OS.delay_msec(2)

## Untyped: the rig's scripts use autoloads, which a --script test's own compile precedes.
func _whole(rig: Node3D) -> bool:
	var player := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	return rig.get_node_or_null("Skeleton3D") is Skeleton3D and player != null and player.has_animation("idle") \
		and player.has_animation("walk") and rig.loader != null and rig.get_children().any(_is_activity)

func _is_activity(child: Node) -> bool:
	return child.get_script() != null and child.get_script().resource_path == "res://modules/avatar/assembly/rig_activity.gd"

func _run() -> void:
	await process_frame
	var avatar := root.get_node("Avatar")
	var path: String = avatar.BASE_RIG_SCENE
	_check(avatar._rig_scene is PackedScene and ResourceLoader.has_cached(path),
		"the rig scene is read as the service starts and kept")
	_check(ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE,
		"nothing reads it on the loader's threads")
	_check(not avatar.has_method("warm_rig") and not avatar.has_method("rig_warming"),
		"no read on threads to start or wait for (C-289's warm_rig gone)")

	# The loader's threads all held, as by a layout waiting for the main thread's next frame, and the rig asked for on
	# them, as warm_rig did.
	var tasks := []
	for i in maxi(OS.get_processor_count(), 4) * 2: tasks.append(WorkerThreadPool.add_task(_hold))
	OS.delay_msec(50)
	var asked := ResourceLoader.load_threaded_request(path) == OK
	_check(asked and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_LOADED,
		"a read of the rig asked for on the held threads finds it read, nothing under way")
	var start := Time.get_ticks_msec()
	var rigs: Array[Node3D] = []
	for i in 3: rigs.append(avatar.create_rig())
	var took := Time.get_ticks_msec() - start
	_check(took < 500, "create_rig meanwhile: at once, not waiting on the main thread (%d ms)" % took)
	_check(rigs.all(_whole), "each rig whole: skeleton, idle and walk, the loader, its activity")
	for i in tasks.size(): _gate.post()
	if asked: _check(ResourceLoader.load_threaded_get(path) == avatar._rig_scene, "the same scene the rigs come from")
	for id in tasks: WorkerThreadPool.wait_for_task_completion(id)

	# In the tree they pose as before.
	for rig in rigs: root.add_child(rig)
	await process_frame
	rigs[0].play_motion("walk")
	await process_frame
	var player := rigs[0].get_node("AnimationPlayer") as AnimationPlayer
	_check(rigs[0].skeleton != null and player.current_animation == "walk", "a rig in the tree has its skeleton and walks")
	for rig in rigs: rig.free()
	print("RIG_READ_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
