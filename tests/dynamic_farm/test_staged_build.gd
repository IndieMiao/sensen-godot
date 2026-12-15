extends SceneTree
## C-289: the parcel the host opens (dynamic_farm.STAGED_BUILD) lays itself out on a worker thread, frames going on
## meanwhile (the host's loading layer moves), into the same parcel as the one-frame build tests and tools still get.
## After the layout its parts come in frame by frame: the sky and ground, the scenery, the player; one's own farm's
## set-up, then its controls, its save asked for before it is up. The ground's and the scenery's pieces come in hidden
## and are shown a few a frame, each frame at most one bringing a material not drawn before.
## Freed while it works, its thread is waited for and nothing comes up; freed before its scenery is placed, that goes too.
## Loaded at run time: the scene's scripts use autoloads a preload here would compile before.
var _packed: PackedScene
var _farm: GDScript
var checks := 0
var failures := 0

## The save store the own farm is opened with, counting its enters and the frame of the first.
class CountingStore extends RefCounted:
	var inner: RefCounted
	var enters := 0
	var first_frame := -1
	func _init(store: RefCounted) -> void: inner = store
	func enter() -> Dictionary:
		enters += 1
		if first_frame < 0: first_frame = Engine.get_process_frames()
		return await inner.enter()
	func send(base_version: int, commands: Array) -> Dictionary: return await inner.send(base_version, commands)
	func read() -> Dictionary: return await inner.read()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

func _scene(raw: Dictionary, staged: bool) -> Node3D:
	var scene: Node3D = _packed.instantiate()
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "preview_only": true}
	if staged: args[_farm.STAGED_BUILD] = true
	scene.setup(args)
	return scene

## Frames drawn until `scene` is up (or has failed), at most `limit`.
func _until_up(scene: Node3D, limit := 3000) -> int:
	var frames := 0
	while scene.loading() and frames < limit:
		await process_frame
		frames += 1
	return frames

func _run() -> void:
	_packed = load("res://scenes/dynamic_farm/dynamic_farm.tscn")
	_farm = load("res://scenes/dynamic_farm/dynamic_farm.gd")
	var raw = JSON.parse_string(FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0]))
	var whole := _scene(raw, false)
	root.add_child(whole)
	_check(whole._ground != null and whole._task == -1, "built directly, the parcel is laid out within add_child as before")
	await _until_up(whole)
	_check(whole._ready_sent and not whole._failed, "the one-frame build comes up")
	var staged := _scene(raw, true)
	root.add_child(staged)
	_check(staged._ground == null and staged._task >= 0, "for the host, add_child returns with the layout on a worker thread")
	# The frame each part comes in at, and whether the ground's pieces were all hidden then.
	var at := {}
	var waited := 0
	var ground_hidden := false
	while staged.loading() and waited < 3000:
		for part in ["_ground", "_props", "_rig"]:
			if not at.has(part) and staged.get(part) != null:
				at[part] = waited
				if part == "_ground": ground_hidden = staged._ground.get_children().all(func(piece): return not piece.visible)
		await process_frame
		waited += 1
	_check(waited > 1 and staged._ready_sent and not staged._failed, "frames go on while it is laid out, then it comes up (%d)" % waited)
	_check(at.get("_ground", -1) >= 0 and at.get("_props", -1) > at._ground and at.get("_rig", -1) > at._props,
		"after the layout the ground, the scenery and the player each come in a later frame (%s)" % str(at))
	var stages: Array = staged.load_marks.map(func(mark: Array): return mark[0])
	_check(stages.slice(0, 12) == ["ready", "layout", "planned", "ground_built", "art_built", "laid", "ground", "ground_in",
		"scenery", "scenery_in", "rig", "rig_in"], "its stages in order, the worker's among them (%s)" % str(stages))
	_check(ground_hidden, "the ground's pieces come in hidden")
	var shown := func(scene: Node3D) -> Array:
		var flags := []
		for parent in [scene._ground, scene._props]: flags.append(parent.get_children().map(func(piece): return piece.visible))
		return flags
	_check(staged._hidden.is_empty() and shown.call(staged) == shown.call(whole),
		"once up, the ground's and the scenery's pieces are shown as built directly (those hidden of themselves stay hidden)")
	var avatar := root.get_node("Avatar")
	_check(avatar._rig_scene != null and ResourceLoader.load_threaded_get_status(avatar.BASE_RIG_SCENE)
		== ResourceLoader.THREAD_LOAD_INVALID_RESOURCE, "C-371: the player's rig came from the scene read at start, none read on threads")
	for key in ["layout_sha256", "instances", "batches", "placed_triangles", "unique_triangles", "core_cells",
			"extension_cells", "reserved_placement_cells", "shadow_budget_rejected", "core_obstacles", "bank"]:
		_check(str(staged._summary.get(key)) == str(whole._summary.get(key)), "the same parcel either way: " + key)
	_check(staged._ground.get_parent() == staged and staged._ground.get_child_count() == whole._ground.get_child_count(),
		"its ground is in the scene, in as many pieces")
	_check(not staged.ahead, "built for the host with nothing started ahead, it lays itself out")
	var whole_summary: Dictionary = whole._summary.duplicate(true)
	await _test_slow_frames(raw, whole, shown)
	whole.queue_free(); staged.queue_free()
	await process_frame
	_test_show_placed(raw)
	await _test_ahead(raw, whole_summary)
	# Back while it is laid out (held there 1 s): the scene goes at once, without waiting for its worker on the main
	# thread; the layout is taken and its ground freed once it finishes. Nothing comes up.
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, 1000)
	var left := _scene(raw, true)
	var up := [false]
	left.preview_ready.connect(func(_s): up[0] = true)
	root.add_child(left)
	_check(left._task >= 0 and left._ground == null, "a scene left while laid out")
	var freeing := Time.get_ticks_msec()
	root.remove_child(left)
	left.free()
	freeing = Time.get_ticks_msec() - freeing
	_check(freeing < 500, "freed while laid out: it goes at once, the main thread not held for the layout (%d ms)" % freeing)
	_check(_farm.LayoutJob.orphans() == 1, "its layout is left to finish")
	var frames := 0
	while _farm.LayoutJob.orphans() > 0 and frames < 3000:
		await process_frame
		frames += 1
	_check(_farm.LayoutJob.orphans() == 0 and not process_frame.is_connected(_farm.LayoutJob._reaper),
		"the finished layout is taken and its ground freed; nothing is left watching frames")
	_check(not up[0], "a scene left while laid out never comes up")
	# Back in the frames the sky, then the ground are drawn first: what is not yet placed is freed with the scene.
	for waiting_for in ["ground", "scenery"]:
		var early := _scene(raw, true)
		root.add_child(early)
		var frames_left := 0
		while (early._unplaced.is_empty() or early._unplaced.has("ground") != (waiting_for == "ground")) and frames_left < 3000:
			await process_frame
			frames_left += 1
		var unplaced: Array = [early._unplaced.meadow, early._unplaced.art.root, early._unplaced.core_art.root]
		if waiting_for == "ground": unplaced.append(early._unplaced.ground)
		_check((early._ground == null) == (waiting_for == "ground") and early._props == null
			and unplaced.all(func(node): return not node.is_inside_tree()), "the %s waits for its frame" % waiting_for)
		root.remove_child(early)
		early.free()
		_check(unplaced.all(func(node): return not is_instance_valid(node)), "freed before the %s was placed, the rest goes too" % waiting_for)
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, null)
	# One's own farm: set up, then its controls a frame later; it comes up with them and its save read.
	# C-672: a folder per process (the project's checkouts on a machine share the user dir), removed at the end.
	var dir := OS.get_user_data_dir().path_join("c289_staged_build_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var own: Node3D = _packed.instantiate()
	var store := CountingStore.new(load("res://modules/dynamic_farm/parcel_farm_local_store.gd").new(raw.block_id, dir))
	own.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true,
		"farm_store": store, _farm.STAGED_BUILD: true})
	var up_frame := [-1]
	own.preview_ready.connect(func(_s): up_frame[0] = Engine.get_process_frames())
	root.add_child(own)
	var without_ui := 0
	var own_frames := 0
	# C-632: the pail's specks under the camera (checked as first seen) and the frames all of them were shown.
	var warm: Node3D = null
	var warm_seen := false
	var warm_shown := 0
	while own.loading() and own_frames < 3000:
		if own._farming != null and own._farming.store != null and own._farming._ui == null: without_ui += 1
		var found: Node3D = own._camera.get_node_or_null("PailWarm") if own._camera != null else null
		if found != null and not warm_seen:
			warm = found
			warm_seen = true
			_test_pail_warm(warm)
		if found != null and found.get_children().all(func(speck): return speck.visible): warm_shown += 1
		await process_frame
		own_frames += 1
	_check(warm_seen, "C-632: one's own farm draws the pail's specks while it loads")
	_check(warm_shown >= 1, "C-632: all of them are shown while it loads (%d frames)" % warm_shown)
	for _i in 5: await process_frame
	_check(not is_instance_valid(warm) and own._camera.get_node_or_null("PailWarm") == null,
		"C-632: the pail's specks go once drawn")
	_check(store.enters == 1 and store.first_frame >= 0 and store.first_frame < up_frame[0],
		"its save is asked for once, before it is up (%d enters, frame %d, up %d)" % [store.enters, store.first_frame, up_frame[0]])
	_check(own._ready_sent and not own._failed and own._farming.loaded(), "one's own farm comes up with its save read")
	_check(without_ui == 1, "its controls come a frame after its set-up (%d)" % without_ui)
	_check(own._farming._ui != null and own._farming._ui.is_inside_tree() and own._farming.energy_chip.get_parent() == own._header,
		"its controls are in, the Energy chip in the top bar")
	own.queue_free()
	await process_frame
	await _test_slow_save(raw, dir)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("STAGED_BUILD_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## C-300: the layout started ahead as the parcel's data is read (farm_layout_job.gd) is taken by the parcel's scene for
## that farm, the same parcel as built directly; one for another farm is not; one never taken is freed once done, its
## nodes with it. The host starts it as it opens and drops it if it goes before its scene took it. A layout asked for
## before the scene has loaded starts then (test_map_travel), or when the scene takes it (below).
func _test_ahead(raw: Dictionary, whole_summary: Dictionary) -> void:
	var Job: GDScript = _farm.LayoutJob
	var orphans_before := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	Job.start(raw)
	Job.start(raw.duplicate(true))
	_check(Job.waiting() == 1, "started twice for the same farm, one layout waits")
	_check(Job.pending() == 0, "the parcel's scene loaded already (held here), the layout starts at once")
	var early := _scene(raw, true)
	root.add_child(early)
	_check(early.ahead and Job.waiting() == 0 and early._task >= 0, "the parcel's scene takes the layout started ahead")
	await _until_up(early)
	_check(early._ready_sent and not early._failed, "laid out ahead, it comes up")
	for key in ["layout_sha256", "instances", "batches", "placed_triangles", "unique_triangles", "core_cells",
			"extension_cells", "reserved_placement_cells", "shadow_budget_rejected", "core_obstacles", "bank", "outer"]:
		_check(str(early._summary.get(key)) == str(whole_summary.get(key)), "laid out ahead, the same parcel: " + key)
	early.queue_free()
	await process_frame
	# Another farm's layout is not taken; it waits until dropped.
	var other := raw.duplicate(true)
	other.name = str(other.get("name", "")) + " (other)"
	Job.start(other)
	var mine := _scene(raw, true)
	root.add_child(mine)
	_check(not mine.ahead and Job.waiting() == 1, "a layout started for another farm is not taken")
	await _until_up(mine)
	mine.queue_free()
	# Dropped while it works (held 1 s): the main thread does not wait; done, what it made is freed.
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, 1000)
	Job.start(raw)
	var dropping := Time.get_ticks_msec()
	Job.drop(other)
	Job.drop(raw)
	dropping = Time.get_ticks_msec() - dropping
	_check(Job.waiting() == 0 and dropping < 500, "dropped, nothing waits and the main thread is not held (%d ms)" % dropping)
	var frames := 0
	while Job.orphans() > 0 and frames < 3000:
		await process_frame
		frames += 1
	await process_frame
	_check(Job.orphans() == 0 and not process_frame.is_connected(Job._reaper), "the dropped layouts finish and are taken")
	var orphans_after := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans_after <= orphans_before, "no node they made is left out of the tree (%d, before %d)" % [orphans_after, orphans_before])
	# More than MAX_WAITING started: the oldest goes.
	var farms := []
	for i in Job.MAX_WAITING + 1:
		var f := raw.duplicate(true)
		f.name = "farm %d" % i
		farms.append(f)
		Job.start(f)
	_check(Job.waiting() == Job.MAX_WAITING and Job.take(farms[0], Job.HOST_SLOPE_GAIN, 1000) == null,
		"at most %d wait; the oldest is dropped" % Job.MAX_WAITING)
	for f in farms: Job.drop(f)
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, null)
	frames = 0
	while Job.orphans() > 0 and frames < 3000:
		await process_frame
		frames += 1
	# The host: started as it opens, dropped (freed once done) when it goes before its scene is up.
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, 1000)
	var Host: PackedScene = load("res://scenes/dynamic_farm/dynamic_farm_host.tscn")
	var host_args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "preview_only": true}
	var host: Node3D = Host.instantiate()
	host.setup(host_args)
	# C-401: and once Localization's Chinese warm-up has read the system's font list (its read held here): the parcel's
	# controls lay Chinese out in UiKit's Nunito as they are built, which reads that list on this thread otherwise.
	var l10n: Node = root.get_node("Localization")
	while l10n.cjk_warming(): await process_frame   # a start-up warm-up still running
	var keep_warm: int = l10n._cjk_warm
	var hold := Semaphore.new()
	l10n._cjk_warm = WorkerThreadPool.add_task(hold.wait)
	root.add_child(host)
	var Warmup: GDScript = load("res://modules/dynamic_farm/farm_warmup.gd")
	frames = 0
	# SEN-C-856: what the parcel opens with (parcel_pending; the figures' shaders are made once it is up).
	while (Warmup.parcel_pending() or frames < 30) and frames < 600:
		await process_frame
		frames += 1
	_check(not Warmup.parcel_pending() and not is_instance_valid(host._view),
		"C-401: the shaders made, the host still waits for the font list's read before it builds the parcel")
	hold.post()
	# C-352: its scene comes up once the shaders are made (farm_warmup.gd, one at a time), the layout still running.
	frames = 0
	while not is_instance_valid(host._view) and frames < 600:
		await process_frame
		frames += 1
	_check(not l10n.cjk_warming(), "C-401: built once the read is done")
	l10n._cjk_warm = keep_warm
	_check(is_instance_valid(host._view) and host._view.ahead and Job.waiting() == 0,
		"the host starts the parcel's layout as it opens; its scene (loaded already) takes it")
	root.remove_child(host)
	host.free()
	_check(Job.waiting() == 0 and Job.orphans() == 1, "the host gone while it is laid out, its layout is left to finish")
	frames = 0
	while Job.orphans() > 0 and frames < 3000:
		await process_frame
		frames += 1
	# Its scene not up yet (still loading) when it goes: the host drops the layout it started.
	host = Host.instantiate()
	host.setup(host_args)
	host._lay_out_ahead()
	_check(Job.waiting() == 1, "the host starts the layout before its scene is up")
	host._exit_tree()
	host.free()
	_check(Job.waiting() == 0 and Job.orphans() == 1, "gone before its scene took it, the host drops it")
	ProjectSettings.set_setting(_farm.LAYOUT_DELAY_SETTING, null)
	frames = 0
	while Job.orphans() > 0 and frames < 3000:
		await process_frame
		frames += 1
	await process_frame
	_check(Job.orphans() == 0, "and it is taken once done")
	# Asked for while the parcel's scene loaded (pending) and taken by the scene before its watch came round: the scene
	# starts it with its own script, the same parcel.
	var held = Job.Job.new()
	held.farm = raw.duplicate(true)
	held.slope_gain = Job.HOST_SLOPE_GAIN
	held.delay_ms = 0
	Job._waiting.append(held)
	_check(Job.pending() == 1, "a layout asked for before its scene loaded waits, not started")
	var taker := _scene(raw, true)
	root.add_child(taker)
	_check(taker.ahead and taker._task >= 0 and Job.waiting() == 0, "the scene takes the pending layout and starts it")
	await _until_up(taker)
	_check(taker._ready_sent and not taker._failed and str(taker._summary.get("layout_sha256")) == str(whole_summary.get("layout_sha256")),
		"started by the scene, the same parcel")
	taker.queue_free()
	await process_frame
	# A bad farm laid out ahead fails as one laid out by the scene.
	var bad := raw.duplicate(true)
	bad.schema = 3
	Job.start(bad)
	var failed := _scene(bad, true)
	var errors := []
	failed.preview_error.connect(func(message): errors.append(message))
	root.add_child(failed)
	_check(failed.ahead, "a bad farm's layout started ahead is taken too")
	await _until_up(failed)
	_check(failed._failed and errors == ["Unsupported dynamic farm data version."], "and fails as before (%s)" % str(errors))
	failed.queue_free()

## C-304: one's own farm through the host, its save slow (qa_save_delay_ms): up, still loading, the host's layer offers
## Back to map after its back_after_ms; pressed, the host goes and the farm with it, its save never asked for, and the
## held-back read does not come back to the gone farm. The same farm with its save in time never offers it.
func _test_slow_save(raw: Dictionary, dir: String) -> void:
	var farming: GDScript = load("res://scenes/dynamic_farm/parcel_farming.gd")
	ProjectSettings.set_setting(farming.SAVE_DELAY_SETTING, 1500)
	var store := CountingStore.new(load("res://modules/dynamic_farm/parcel_farm_local_store.gd").new(raw.block_id, dir))
	var host: Node3D = load("res://scenes/dynamic_farm/dynamic_farm_host.tscn").instantiate()
	host.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	host.back_after_ms = 300
	var closed := [false]
	host.closed.connect(func(_context): closed[0] = true)
	root.add_child(host)
	var frames := 0
	while not (host._loading != null and host._loading.close_button.visible) and frames < 3000:
		await process_frame
		frames += 1
	var view: Node3D = host._view
	_check(host._state == "ready" and is_instance_valid(view) and view._ready_sent and view.loading()
		and not view._farming.loaded(), "C-304: the save slow, the farm is up but still loading under the layer")
	_check(host._loading != null and host._loading.close_button.visible and host._loading.close_button.text == "Back to map",
		"C-304: Back to map shows on the layer")
	_check(store.enters == 0, "C-304: the held-back save has not been asked for yet (%d)" % store.enters)
	var farming_node: Node = view._farming
	host._loading.close_button.pressed.emit()
	await process_frame
	await process_frame
	_check(closed[0], "C-304: Back to map leaves for the map")
	host.queue_free()
	await process_frame
	_check(not is_instance_valid(view) and not is_instance_valid(farming_node), "C-304: the farm goes with the host")
	var waited := Time.get_ticks_msec()
	while Time.get_ticks_msec() - waited < 1800: await process_frame
	_check(store.enters == 0, "C-304: the held-back read never reaches the gone farm (%d)" % store.enters)
	ProjectSettings.set_setting(farming.SAVE_DELAY_SETTING, null)
	# The save in time: the farm comes up with it and the layer goes, the button never shown.
	var quick: Node3D = load("res://scenes/dynamic_farm/dynamic_farm_host.tscn").instantiate()
	quick.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true,
		"farm_store": CountingStore.new(load("res://modules/dynamic_farm/parcel_farm_local_store.gd").new(raw.block_id, dir))})
	quick.back_after_ms = 300
	root.add_child(quick)
	var offered := false
	frames = 0
	while (quick._state != "ready" or quick._loading != null) and frames < 3000:
		if quick._loading != null and quick._loading.close_button.visible: offered = true
		await process_frame
		frames += 1
	_check(quick._state == "ready" and quick._loading == null and quick._view._farming.loaded() and not offered,
		"C-304: its save in time, the farm opens and Back to map never shows")
	quick.queue_free()
	await process_frame

## C-301 (V-1291): the host's frames slow (SLOW_FRAMES), the parcel is laid out and comes in within add_child, nothing
## hidden, as built directly: the same parcel. One laid out ahead and under way (C-300) is waited for instead.
func _test_slow_frames(raw: Dictionary, whole: Node3D, shown: Callable) -> void:
	var slow := _scene(raw, true)
	slow._args[_farm.SLOW_FRAMES] = func() -> bool: return true
	root.add_child(slow)
	_check(slow._task == -1 and slow._ground != null and slow._props != null and slow._rig != null and slow._hidden.is_empty(),
		"C-301: frames slow, it is laid out and comes in within add_child, nothing hidden")
	var hidden_seen := false
	var frames := 0
	while slow.loading() and frames < 3000:
		await process_frame
		frames += 1
		hidden_seen = hidden_seen or not slow._hidden.is_empty()
	var stages: Array = slow.load_marks.map(func(mark: Array): return mark[0])
	_check(slow._ready_sent and not slow._failed and stages.has("frames_slow"),
		"C-301: frames slow, the parcel comes up (%s)" % str(stages))
	_check(not hidden_seen, "C-301: frames slow, nothing is hidden on the way up")
	_check(shown.call(slow) == shown.call(whole) and str(slow._summary.get("layout_sha256")) == str(whole._summary.get("layout_sha256")),
		"C-301: the same parcel, shown as built directly")
	_check(not slow.ahead, "C-301: frames slow, nothing started ahead, it lays itself out here")
	slow.queue_free()
	await process_frame
	# A layout started ahead (C-300) and under way already is taken and waited for, not laid out again here.
	var Job: GDScript = _farm.LayoutJob
	Job.start(raw)
	var taker := _scene(raw, true)
	taker._args[_farm.SLOW_FRAMES] = func() -> bool: return true
	root.add_child(taker)
	_check(taker.ahead and Job.waiting() == 0 and taker._task >= 0, "C-301: frames slow, the layout under way ahead is taken")
	await _until_up(taker)
	_check(taker._ready_sent and not taker._failed
		and str(taker._summary.get("layout_sha256")) == str(whole._summary.get("layout_sha256")),
		"C-301: frames slow, laid out ahead, the same parcel comes up")
	taker.queue_free()
	await process_frame

## C-632: one's own farm, staged, draws the pail gesture's every mesh while it loads, unseen: a speck of each, as the
## gesture draws it (its mesh, materials and shadow), in front of the camera, placed hidden and shown a look a frame.
## C-659: the gathering grip's too (its tools and the plants held up), and the gathering motes' emitters.
func _test_pail_warm(warm: Node3D) -> void:
	_check(warm.position == load("res://modules/dynamic_farm/pail_warm.gd").AT and warm.position.z < 0.0,
		"C-632: in front of the camera (%s)" % str(warm.position))
	var first: Array = warm.get_children().map(func(speck): return speck.visible)
	_check(not first.is_empty() and first.all(func(visible): return not visible), "C-632: they come in hidden (%s)" % str(first))
	var gesture: Node = _farm.PAIL_GESTURE.instantiate()
	var grip: Node = _farm.GATHER_GRIP.instantiate()
	var pail: Array = gesture.find_children("*", "MeshInstance3D", true, false)
	var held: Array = grip.find_children("*", "MeshInstance3D", true, false)
	var pieces: Array = pail + held
	var specks: Array = warm.get_children()
	var same := pail.size() == 4 and specks.size() > pieces.size()
	for i in mini(pieces.size(), specks.size()):
		var piece: MeshInstance3D = pieces[i]
		var speck = specks[i]
		same = same and speck is MeshInstance3D and speck.mesh == piece.mesh and speck.cast_shadow == piece.cast_shadow \
			and speck.global_basis.get_scale().length() < 0.001
		for s in piece.mesh.get_surface_count():
			var a := piece.get_active_material(s)
			var b: Material = speck.get_active_material(s) if speck is MeshInstance3D else null
			# the pour's material is the scene's own (local to it): the same shader
			same = same and (a == b or a is ShaderMaterial and b is ShaderMaterial and a.shader == b.shader)
	_check(same, "C-632: a speck of each of the gesture's meshes (the pail's two, its water, the pour), drawn as it")
	# C-659: the plants pulled up are held with the grip's own shader (gather_surface), which nothing drew before.
	var plants := 0
	for name: String in load("res://modules/dynamic_farm/gather_fx.gd").HELD.values():
		var plant := grip.get_node("Hand/Grip/" + name) as Node3D
		for part: MeshInstance3D in plant.find_children("pg_*", "MeshInstance3D", true, false):
			if held.has(part) and part.material_override is ShaderMaterial: plants += 1
	_check(held.size() > 4 and plants == 4, "C-659: and of the gathering grip's meshes, the four held plants among them (%d, %d)"
		% [held.size(), plants])
	gesture.free()
	grip.free()
	# V-2221: then a watered cell's looks (ParcelCropArt.water_looks), its fading soil block and its drops splashing on
	var looks := load("res://modules/dynamic_farm/parcel_crop_art.gd").water_looks() as Array
	var water := specks.slice(pieces.size(), pieces.size() + 2)
	var alike := water.size() == looks.size() and looks.size() == 2
	for i in mini(water.size(), looks.size()):
		alike = alike and water[i].get_class() == looks[i].get_class() and water[i].cast_shadow == looks[i].cast_shadow \
			and water[i].global_basis.get_scale().length() < 0.001
	var drops = water[1] if water.size() == 2 else null
	_check(alike and water[0].mesh == looks[0].mesh and drops is CPUParticles3D and drops.emitting and not drops.one_shot
		and drops.local_coords, "C-632: and a speck of a watered cell's fading soil and its drops (%s)" % str(water))
	for look: Node in looks: look.free()
	# C-659: then each emitter of the gathering's bank (GatherStage.BURSTS), with its own process material and card,
	# bursting on about its speck.
	var bank: Node = load("res://scenes/dynamic_farm/gather_stage.gd").BURSTS.instantiate()
	var emitters: Array = bank.get_children().filter(func(node): return node is GPUParticles3D)
	var motes := specks.slice(pieces.size() + 2)
	var bursting := motes.size() == emitters.size() and emitters.size() == 7
	for i in mini(motes.size(), emitters.size()):
		var mote = motes[i]
		bursting = bursting and mote is GPUParticles3D and mote.process_material == emitters[i].process_material \
			and mote.draw_pass_1 == emitters[i].draw_pass_1 and mote.emitting and not mote.one_shot and mote.local_coords \
			and mote.global_basis.get_scale().length() < 0.001
	_check(bursting, "C-659: and a speck of each gathering mote's emitter, bursting on (%s)" % str(motes))
	bank.free()

## Pieces placed for the host are shown by material: each call those with materials shown already and the first with
## new ones; a piece hidden of itself is left hidden.
func _test_show_placed(raw: Dictionary) -> void:
	var scene := _scene(raw, true)
	var materials := [StandardMaterial3D.new(), StandardMaterial3D.new(), StandardMaterial3D.new()]
	var group := Node3D.new()
	var pieces := []
	for i in [0, 0, 1, 0, 2, 1]:
		var piece := MeshInstance3D.new()
		piece.mesh = BoxMesh.new()
		piece.material_override = materials[i]
		group.add_child(piece)
		pieces.append(piece)
	var off := MeshInstance3D.new()
	off.visible = false
	group.add_child(off)
	scene._place(group)
	_check(group.visible and pieces.all(func(piece): return not piece.visible),
		"placed for the host, its pieces are hidden")
	var steps := []
	for step in 4:
		scene._show_placed()
		steps.append(pieces.map(func(piece): return piece.visible))
	_check(steps == [[true, true, false, true, false, false], [true, true, true, true, false, true],
		[true, true, true, true, true, true], [true, true, true, true, true, true]],
		"shown a material at a time, with every piece already drawn with it (%s)" % str(steps))
	_check(not off.visible and scene._hidden.is_empty(), "a piece hidden of itself stays hidden")
	scene.free()
