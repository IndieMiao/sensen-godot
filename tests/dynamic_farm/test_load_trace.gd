extends SceneTree
## C-421: the runtime load trace (modules/debug/load_trace.gd). Off unless a non-release package was built with it or
## a debug build was started with --load-trace; never in the release package. When on, it notes every path once and
## never takes a load over: the resources still load as before.
const LoadTrace := preload("res://modules/debug/load_trace.gd")
const DIR := "res://tests/dynamic_farm/fixtures/load_trace/"
const WAIT_MS := 20000
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

func _run() -> void:
	var none := PackedStringArray()
	var arg := PackedStringArray(["--load-trace"])
	_check(not LoadTrace.wanted(false, false, true, none) and not LoadTrace.wanted(false, false, false, none),
		"off by default, debug build or not")
	_check(LoadTrace.wanted(true, false, false, none), "on in a package built with it (a release export of it too)")
	_check(LoadTrace.wanted(false, false, true, arg) and not LoadTrace.wanted(false, false, false, arg),
		"the start argument only in a debug build")
	_check(not LoadTrace.wanted(true, true, true, arg), "never in the release package, whatever else is set")
	_check(not bool(ProjectSettings.get_setting(LoadTrace.SETTING, false)), "the project does not set it")
	var node := root.get_node_or_null("LoadTrace")
	_check(node != null and node.recorder == null, "the autoload is there and idle in this run (no --load-trace)")

	var lines: Array[String] = []
	var rec: LoadTrace.Recorder = LoadTrace.Recorder.new()
	rec.sink = func(line: String) -> void: lines.append(line)
	ResourceLoader.add_resource_format_loader(rec, true)
	var sync = load(DIR + "sync.tres")
	_check(sync is Gradient, "a load still gets its resource from the real loader")
	_check(load(DIR + "sync.tres") == sync, "and the cache, the second time")
	_check(ResourceLoader.exists(DIR + "probe.tres"), "exists() still answers")
	ResourceLoader.load_threaded_request(DIR + "threaded.tres")
	var until := Time.get_ticks_msec() + WAIT_MS
	while ResourceLoader.load_threaded_get_status(DIR + "threaded.tres") == ResourceLoader.THREAD_LOAD_IN_PROGRESS \
			and Time.get_ticks_msec() < until:
		await process_frame
	_check(ResourceLoader.load_threaded_get(DIR + "threaded.tres") is Curve, "a threaded load too")
	ResourceLoader.remove_resource_format_loader(rec)
	_check(not ResourceLoader.exists(DIR + "missing_after_removal.tres"), "a probe once removed")

	var paths := lines.map(func(l: String) -> String: return l.split(" ")[3])
	_check(paths.count(DIR + "sync.tres") == 1, "each path once: %s" % [lines])
	_check(paths.has(DIR + "threaded.tres") and paths.has(DIR + "probe.tres"), "threaded loads and exists() probes")
	_check(not paths.has(DIR + "missing_after_removal.tres"), "nothing once removed")
	var shaped := lines.all(func(l: String) -> bool:
		return RegEx.create_from_string("^LOAD_TRACE \\d+ \\d+ res://\\S+( \\w+)?$").search(l) != null)
	_check(shaped and lines[0].begins_with("LOAD_TRACE 0 "), "lines numbered from 0 in the report's format")
	_check(rec.seen().size() == lines.size(), "seen() lists what was printed")
	print("LOAD_TRACE_CHECK checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
