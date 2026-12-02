extends RefCounted
## C-300: a parcel's layout (farm_layout.gd) on a worker thread, started as soon as the parcel's data is read: by the map
## once its read is back (dynamic_farm_map._open_host, while the walk home ends), by the host as it opens. It runs
## alongside the loading of the parcel's scene, instead of after it (C-289 attachment-2880 §6: about 1.3 s of a desktop).
## The parcel's scene takes the one waiting for its farm (take); one never taken is dropped (drop) by whoever started it,
## freed once it has finished, frame by frame, never waited for on the main thread.
## Not under the Compatibility renderer (AppRouter's sync_loads), where the parcel lays itself out in one frame.
## Light on purpose (the map preloads it): the layout's own scripts are loaded on the worker.

const LAYOUT := "res://modules/dynamic_farm/farm_layout.gd"
## dynamic_farm.gd's LAYOUT_DELAY_SETTING (development only): the layout takes this much longer (ms).
const DELAY_SETTING := "sensen/dynamic_farm/qa_layout_delay_ms"
## The slope material's gain the host's parcel is laid out with (dynamic_farm.gd: without original_slope_material).
const HOST_SLOPE_GAIN := 0.65
## At most this many layouts wait to be taken; beyond it the oldest is dropped.
const MAX_WAITING := 2

## One layout: its farm and settings, its WorkerThreadPool task and, once done, what it made (out[0], a Dictionary).
class Job extends RefCounted:
	var farm: Dictionary
	var slope_gain: float
	var delay_ms: int
	var task := -1
	var out := []

	func matches(farm_: Dictionary, slope_gain_: float, delay_ms_: int) -> bool:
		return delay_ms == delay_ms_ and is_equal_approx(slope_gain, slope_gain_) and farm == farm_

	func done() -> bool:
		return WorkerThreadPool.is_task_completed(task)

## Started and not yet taken (Job).
static var _waiting: Array = []
## The layout's scripts asked for on the loader's threads (warm) and not yet taken by a layout.
static var _warm_requested := false
## Layouts nobody takes any more, as [task, out]: freed once done (_reap).
static var _orphans: Array = []
static var _reaper := Callable()

## Whether a layout started ahead is ever taken: the parcel lays itself out on a worker thread (dynamic_farm._staged).
static func available() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility"

## The layout's scripts (LAYOUT and what it preloads) start loading on the loader's threads: the map asks as the farm is
## asked for, just before the parcel's scene. Reached only through that scene's load, a layout's load(LAYOUT) waits for
## all of it (about 5 s of a Steam Deck, C-300); on their own they take about 0.5 s. The next layout takes them.
static func warm() -> void:
	if not available() or _warm_requested or ResourceLoader.has_cached(LAYOUT): return
	_warm_requested = ResourceLoader.load_threaded_request(LAYOUT) == OK

## Starts the host's layout of `farm` on a worker thread, unless one is already waiting for it.
static func start(farm: Dictionary) -> void:
	if not available(): return
	var delay_ms := int(ProjectSettings.get_setting(DELAY_SETTING, 0))
	for job: Job in _waiting:
		if job.matches(farm, HOST_SLOPE_GAIN, delay_ms): return
	_waiting.append(begin(farm, HOST_SLOPE_GAIN, delay_ms))
	while _waiting.size() > MAX_WAITING: _abandon(_waiting.pop_front())

## A new layout of `farm` on a worker thread, not kept waiting: the caller takes it.
static func begin(farm: Dictionary, slope_gain: float, delay_ms: int) -> Job:
	var job := Job.new()
	job.farm = farm.duplicate(true)
	job.slope_gain = slope_gain
	job.delay_ms = delay_ms
	# Its own copy: the worker never reads a dictionary the main thread holds.
	var work_farm := farm.duplicate(true)
	var out := job.out
	# The scripts asked for by warm are taken here (once), else loaded on the worker.
	var warmed := _warm_requested
	_warm_requested = false
	job.task = WorkerThreadPool.add_task(func():
		var layout: GDScript = ResourceLoader.load_threaded_get(LAYOUT) if warmed else load(LAYOUT)
		if layout != null: out.append(layout.prepare(work_farm, slope_gain, delay_ms)),
		false, "Dynamic farm layout")
	return job

## The layout waiting for `farm` with these settings, taken (the caller waits for its task and frees what it made),
## else null.
static func take(farm: Dictionary, slope_gain: float, delay_ms: int) -> Job:
	for i in _waiting.size():
		var job: Job = _waiting[i]
		if job.matches(farm, slope_gain, delay_ms):
			_waiting.remove_at(i)
			return job
	return null

## The layouts waiting for `farm` are no longer wanted (the parcel never opened, or its host is gone).
static func drop(farm: Dictionary) -> void:
	for i in range(_waiting.size() - 1, -1, -1):
		var job: Job = _waiting[i]
		if job.farm == farm:
			_waiting.remove_at(i)
			_abandon(job)

## Layouts started and not taken (tests).
static func waiting() -> int:
	return _waiting.size()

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
