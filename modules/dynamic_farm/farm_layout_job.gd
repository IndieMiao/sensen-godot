extends RefCounted
## C-300: a parcel's layout (farm_layout.gd) on a worker thread, asked for as soon as the parcel's data is read: by the map
## once its read is back (dynamic_farm_map._open_host, while the walk home ends), by the host as it opens. The parcel's
## scene takes the one waiting for its farm (take); one never taken is dropped (drop) by whoever started it, freed once
## it has finished, frame by frame, never waited for on the main thread.
## The layout's scripts and the parcel's scene (VIEW, which preloads them) are never loaded at the same time: two
## threaded loads of the same scripts deadlocked the loader (V-1294: the app froze on an Android emulator 10 entries out
## of 11; on a desktop, 2 runs out of 6 hung or crashed on exit). The map loads the layout's scripts first, on their own
## (warm, about 0.5 s of a desktop), then the scene (warm's `then`; the host waits for warm too); the layout starts on a
## worker thread with the script the main thread holds by then, alongside the scene's load. The worker loads no script.
## Without warm (its load failed, or a host opened on its own) a layout waits (pending) until the scene has loaded, or
## the scene starts it itself (launch) when it takes it first.
## Not under the Compatibility renderer (AppRouter's sync_loads): there the parcel starts its layout on a worker thread
## once its scene is up (C-301), none ahead.
## Light on purpose (the map preloads it): it preloads nothing.

const LAYOUT := "res://modules/dynamic_farm/farm_layout.gd"
## The parcel's scene (dynamic_farm_host.VIEW_SCENE, dynamic_farm_map.FARM_VIEW): loaded, its scripts are LAYOUT's too.
const VIEW := "res://scenes/dynamic_farm/dynamic_farm.tscn"
## dynamic_farm.gd's LAYOUT_DELAY_SETTING (development only): the layout takes this much longer (ms).
const DELAY_SETTING := "sensen/dynamic_farm/qa_layout_delay_ms"
## The slope material's gain the host's parcel is laid out with (dynamic_farm.gd: without original_slope_material).
const HOST_SLOPE_GAIN := 0.65
## At most this many layouts wait to be taken; beyond it the oldest is dropped.
const MAX_WAITING := 2

## One layout: its farm and settings, its WorkerThreadPool task (-1 while pending) and, once done, what it made (out[0],
## a Dictionary).
class Job extends RefCounted:
	var farm: Dictionary
	var slope_gain: float
	var delay_ms: int
	var task := -1
	var out := []

	func matches(farm_: Dictionary, slope_gain_: float, delay_ms_: int) -> bool:
		return delay_ms == delay_ms_ and is_equal_approx(slope_gain, slope_gain_) and farm == farm_

	func pending() -> bool:
		return task < 0

	func done() -> bool:
		return task >= 0 and WorkerThreadPool.is_task_completed(task)

## Started and not yet taken (Job).
static var _waiting: Array = []
## Layouts nobody takes any more, as [task, out]: freed once done (_reap).
static var _orphans: Array = []
static var _reaper := Callable()
static var _watcher := Callable()
## LAYOUT on the loader's threads (warm), the callables to call once it is in, and the script it gave.
static var _warming := false
static var _after_warm: Array[Callable] = []
static var _script: GDScript

## Whether a layout is started ahead: not under the Compatibility renderer (C-301: there the parcel's own worker-thread
## layout, dynamic_farm._staged, starts once its scene is up).
static func available() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"

## The layout's scripts (LAYOUT and what it preloads) start loading on the loader's threads, on their own: `then` is
## called (main thread) once they are in or have failed, and the parcel's scene is to be asked for only then. False when
## there is nothing to wait for (`then` is not called): the scripts are at hand, the scene is already loading (it loads
## them itself), or no layout is started ahead (not available).
static func warm(then: Callable) -> bool:
	if not available() or _script != null: return false
	if not _warming:
		if ResourceLoader.load_threaded_get_status(VIEW) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return false
		if ResourceLoader.has_cached(LAYOUT): # loaded already, and nothing is loading it: at hand at once
			_script = load(LAYOUT) as GDScript
			return false
		if ResourceLoader.load_threaded_request(LAYOUT) != OK: return false
		_warming = true
	_after_warm.append(then)
	_watch()
	return true

## The layout's scripts are loading on their own (warm): the parcel's scene is not to be asked for meanwhile.
static func warming() -> bool:
	return _warming

## The script warm gave is let go once no layout waits for it: the parcel's scene took its layout (take; it holds its
## own), or the trip is over (the map's _drop_ahead, the host gone).
static func release() -> void:
	if _waiting.is_empty(): _script = null

## Starts the host's layout of `farm` on a worker thread, unless one is already waiting for it: now if the layout's
## script is at hand (warm, or the parcel's scene has loaded), else once it is (pending meanwhile).
static func start(farm: Dictionary) -> void:
	if not available(): return
	var delay_ms := int(ProjectSettings.get_setting(DELAY_SETTING, 0))
	for job: Job in _waiting:
		if job.matches(farm, HOST_SLOPE_GAIN, delay_ms): return
	var job := Job.new()
	job.farm = farm.duplicate(true)
	job.slope_gain = HOST_SLOPE_GAIN
	job.delay_ms = delay_ms
	_waiting.append(job)
	while _waiting.size() > MAX_WAITING: _abandon(_waiting.pop_front())
	_watch()

## A new layout of `farm` on a worker thread with `layout` (farm_layout.gd, loaded), not kept waiting: the caller takes it.
static func begin(farm: Dictionary, slope_gain: float, delay_ms: int, layout: GDScript) -> Job:
	var job := Job.new()
	job.farm = farm.duplicate(true)
	job.slope_gain = slope_gain
	job.delay_ms = delay_ms
	launch(job, layout)
	return job

## Starts a pending layout with `layout` (farm_layout.gd, loaded): the worker only lays out, it loads no script.
static func launch(job: Job, layout: GDScript) -> void:
	if not job.pending(): return
	# Its own copy: the worker never reads a dictionary the main thread holds.
	var work_farm := job.farm.duplicate(true)
	var out := job.out
	var slope_gain := job.slope_gain
	var delay_ms := job.delay_ms
	job.task = WorkerThreadPool.add_task(func():
		if layout != null: out.append(layout.prepare(work_farm, slope_gain, delay_ms)),
		false, "Dynamic farm layout")

## farm_layout.gd, loaded: the one warm gave, else the one the parcel's scene has loaded (its threaded load done, or the
## scene held: compiled and in the cache, loading it here takes no time). Else null: never loaded alongside that scene.
static func layout_script() -> GDScript:
	if _script != null: return _script
	if _warming: return null
	var status := ResourceLoader.load_threaded_get_status(VIEW)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS or not ResourceLoader.has_cached(LAYOUT): return null
	if status != ResourceLoader.THREAD_LOAD_LOADED and not ResourceLoader.has_cached(VIEW): return null
	return load(LAYOUT) as GDScript

## Frame by frame: takes what warm loaded (then calls those waiting for it) and starts the pending layouts once their
## script is at hand; stops once nothing is warming or pending.
static func _watch() -> void:
	if _warming and ResourceLoader.load_threaded_get_status(LAYOUT) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_warming = false
		# Taken either way (a failed one too, so no request is left behind); failed, layouts wait for the scene.
		_script = ResourceLoader.load_threaded_get(LAYOUT) as GDScript
		var calls := _after_warm
		_after_warm = []
		for then in calls:
			if then.is_valid(): then.call()
	var todo := _waiting.filter(func(job: Job): return job.pending())
	var layout := layout_script() if not todo.is_empty() else null
	if layout != null:
		for job: Job in todo: launch(job, layout)
		todo.clear()
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return
	if not _watcher.is_valid(): _watcher = _watch
	var watching := tree.process_frame.is_connected(_watcher)
	var busy := _warming or not todo.is_empty()
	if not busy and watching: tree.process_frame.disconnect(_watcher)
	elif busy and not watching: tree.process_frame.connect(_watcher)

## The layout waiting for `farm` with these settings, taken (the caller launches it if still pending, waits for its task
## and frees what it made), else null.
static func take(farm: Dictionary, slope_gain: float, delay_ms: int) -> Job:
	for i in _waiting.size():
		var job: Job = _waiting[i]
		if job.matches(farm, slope_gain, delay_ms):
			_waiting.remove_at(i)
			release()
			return job
	return null

## The layouts waiting for `farm` are no longer wanted (the parcel never opened, or its host is gone).
static func drop(farm: Dictionary) -> void:
	for i in range(_waiting.size() - 1, -1, -1):
		var job: Job = _waiting[i]
		if job.farm == farm:
			_waiting.remove_at(i)
			_abandon(job)

## Layouts asked for and not taken, pending or started (tests).
static func waiting() -> int:
	return _waiting.size()

## Layouts asked for and not yet started: their parcel's scene is still loading (tests).
static func pending() -> int:
	return _waiting.filter(func(job: Job): return job.pending()).size()

## Layouts left to finish (tests).
static func orphans() -> int:
	return _orphans.size()

static func _abandon(job: Job) -> void:
	orphan(job.task, job.out)

## A layout's task nobody waits for any more: waited for once it has finished, what it made freed then.
static func orphan(task: int, out: Array) -> void:
	if task < 0: return
	_orphans.append([task, out])
	var tree := Engine.get_main_loop() as SceneTree
	if not _reaper.is_valid(): _reaper = _reap
	if tree != null and not tree.process_frame.is_connected(_reaper): tree.process_frame.connect(_reaper)
	_reap()

## Takes the orphaned layouts that have finished (their tasks waited for, what they made freed); stops once none is left.
static func _reap() -> void:
	for i in range(_orphans.size() - 1, -1, -1):
		var entry: Array = _orphans[i]
		if not WorkerThreadPool.is_task_completed(entry[0]): continue
		WorkerThreadPool.wait_for_task_completion(entry[0])
		for laid in entry[1]: free_laid(laid)
		_orphans.remove_at(i)
	var tree := Engine.get_main_loop() as SceneTree
	if _orphans.is_empty() and tree != null and _reaper.is_valid() and tree.process_frame.is_connected(_reaper):
		tree.process_frame.disconnect(_reaper)

## Frees what a layout made that never went into the scene.
static func free_laid(laid) -> void:
	if not laid is Dictionary: return
	for value in laid.values():
		var node = value.get("root") if value is Dictionary else value
		if node is Node and is_instance_valid(node) and not node.is_inside_tree(): node.free()
