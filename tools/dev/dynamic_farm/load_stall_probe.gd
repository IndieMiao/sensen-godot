extends SceneTree
## C-289: how long the main thread stalls while a parcel opens. Opens dynamic_farm_host.tscn on the given farm as the
## map does (AppRouter.open_instance) and prints, once the parcel is ready, the time it took, the longest gap between two
## frames (the loading indicator stands still that long) and frames with no loading layer up.
##   godot --headless --path . --script res://tools/dev/dynamic_farm/load_stall_probe.gd -- <farm.json> [delay_ms] [own|preview] [lead_ms]
## delay_ms (optional): the parcel's layout takes this much longer (dynamic_farm.LAYOUT_DELAY_SETTING), a slow device.
## own: one's own parcel on the device save (LOCAL_SAVE_SETTING, user://: run it with a private HOME); ready once the
## save is applied.
## lead_ms: the map's early loads start this long before the host opens, as during the farm's read and the walk home: the
## farm's scene (dynamic_farm_map._preload_farm_view; C-300: the layout's scripts first, farm_layout_job.warm) and the
## host's (_preload_scene, pushed if loaded by then, as _open_scene). The time is counted from the host's opening.
## C-300: as the map's _open_host does, the parcel's layout is asked for (farm_layout_job.gd) just before the host is
## asked for, where the build has it; "enter_ms" adds lead_ms: from Enter (the read starting) to the farm ready.
const HOST := "res://scenes/dynamic_farm/dynamic_farm_host.tscn"
const LAYOUT_DELAY_SETTING := "sensen/dynamic_farm/qa_layout_delay_ms"
const LOCAL_SAVE_SETTING := "sensen/dynamic_farm/local_farm_save"
const LAYOUT_JOB := "res://modules/dynamic_farm/farm_layout_job.gd"
var _last_us := 0
var _gaps: Array[float] = []
var _uncovered := 0
var _ready_ms := -1.0
var _up := false
var _started_us := 0
var _router: Node

func _initialize() -> void:
	_run.call_deferred()

func _frame() -> void:
	var now := Time.get_ticks_usec()
	# The first frame's wait counts as a gap too: the main thread held before it is a frozen loading layer as well.
	_gaps.append((now - (_last_us if _last_us > 0 else _started_us)) / 1000.0)
	_last_us = now
	if _ready_ms < 0 and _up_and_loaded(): _ready_ms = (now - _started_us) / 1000.0
	if _ready_ms < 0 and not _covered(): _uncovered += 1

## Up, its save applied on one's own parcel (or given up on).
func _up_and_loaded() -> bool:
	if not _up: return false
	var farming = _router.top_instance().get("_view").get("_farming")
	return farming == null or farming.loaded() or farming.unavailable

## A loading layer (AppRouter's or the host's) is up.
func _covered() -> bool:
	if is_instance_valid(_router.get("_loading")): return true
	var host: Node = _router.top_instance()
	return host != null and is_instance_valid(host.get("_loading"))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var raw = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var delay_ms := int(args[1]) if args.size() > 1 else 0
	var own := args.size() > 2 and args[2] == "own"
	var lead_ms := int(args[3]) if args.size() > 3 else 0
	# Loaded before anything else, as the map has it preloaded: a script loaded on the main thread while the farm's scene
	# loads on the loader's threads waits for that load (seconds).
	var job: GDScript = load(LAYOUT_JOB) if ResourceLoader.exists(LAYOUT_JOB) else null
	if lead_ms > 0:
		# As the map's trip home (_preload_scene): the host's scene on the loader's threads, pushed once there if loaded.
		ResourceLoader.load_threaded_request(HOST, "PackedScene")
		# As dynamic_farm_map._preload_farm_view: the layout's scripts first (C-300 warm), then the scene.
		var view := func(): ResourceLoader.load_threaded_request("res://scenes/dynamic_farm/dynamic_farm.tscn", "PackedScene")
		if job == null or not job.warm(view): view.call()
		await create_timer(lead_ms / 1000.0).timeout
	ProjectSettings.set_setting(LAYOUT_DELAY_SETTING, delay_ms)
	ProjectSettings.set_setting(LOCAL_SAVE_SETTING, own)
	_started_us = Time.get_ticks_usec()
	_router = root.get_node("AppRouter")
	process_frame.connect(_frame)
	var ahead := job != null
	if ahead: job.start(raw)
	var host_args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel" if own else "preview_only": true,
		"english_ui": true, "return_context": {}}
	var packed: PackedScene = null
	if lead_ms > 0 and ResourceLoader.load_threaded_get_status(HOST) == ResourceLoader.THREAD_LOAD_LOADED:
		packed = ResourceLoader.load_threaded_get(HOST)
	if packed == null or _router.push_packed(packed, host_args) == null: _router.open_instance(HOST, host_args)
	var host: Node
	while host == null:
		await process_frame
		host = _router.top_instance()
	host.preview_ready.connect(func(_s): _up = true)
	host.preview_error.connect(func(m): push_error(m); quit(1))
	var limit := Time.get_ticks_msec() + 120000
	while _ready_ms < 0 and Time.get_ticks_msec() < limit: await process_frame
	process_frame.disconnect(_frame)
	await process_frame
	var longest := 0.0
	for g in _gaps: longest = maxf(longest, g)
	print("LOAD_STALL ", JSON.stringify({"ready_ms": roundf(_ready_ms), "enter_ms": roundf(_ready_ms) + lead_ms, "layout_ahead": ahead, "frames": _gaps.size(), "longest_gap_ms": roundf(longest),
		"gaps_over_100ms": _gaps.filter(func(g): return g > 100.0).map(func(g): return roundf(g)),
		"frames_uncovered": _uncovered, "covered_after_ready": _covered(), "delay_ms": delay_ms, "lead_ms": lead_ms}))
	quit(0 if _ready_ms >= 0 else 1)
