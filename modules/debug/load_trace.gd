extends Node
## C-421: the runtime load trace. When on, every path the ResourceLoader is asked about is printed once, in order, as
## `LOAD_TRACE <n> <ms since start> <path> [type hint]` (on Android: logcat, tag godot), so a walk through the game
## lists the resources it actually uses (tools/android/load_trace_report.py maps the paths back to source files).
## Lines go to stderr (printerr), which Android logs at error level, so a phone whose log.tag lets only errors through
## (the test vivo's is E, C-289#82) still keeps them; device settings are not changed for a capture.
##
## Off by default. On only in a package built with `build_worker_apk.sh ... --load-trace` (it stages
## sensen/debug/load_trace=true; the release package refuses it at staging and readback), or in a debug build started
## with the user argument --load-trace (`godot ... -- --load-trace`). Never in the release package: the fixed server
## setting (the release package's alone) turns it off whatever else is set.
##
## How: a ResourceFormatLoader at the front of the list that only watches. The ResourceLoader asks every loader
## whether it recognizes a path before loading it; this one notes the path and always answers no, so the real loader
## still does the loading. It sees load(), preload() of resources, ext_resources of a scene (scripts included), threaded
## loads, and also ResourceLoader.exists() probes (counted as used: conservative). Not seen: a script another script
## preloads or names by class_name (GDScript loads it through its own cache, not the ResourceLoader; on the C-421 walk
## dynamic_farm.gd's preloaded modules/avatar/assembly scripts left no line), FileAccess reads of res:// files (JSON
## data), and what loads before the first autoload (project settings' resources, the boot splash).
## First in [autoload], so it registers before the other autoloads' scripts are loaded.

const SETTING := "sensen/debug/load_trace"
## Set only in the release package (tools/android/dynamic_farm_export.py RELEASE_SETTINGS).
const RELEASE_SETTING := "sensen/network/fixed_server"
const ARG := "--load-trace"
const PREFIX := "LOAD_TRACE"

## Notes each path once; the order and the first time are kept. Called from loader threads too.
class Recorder extends ResourceFormatLoader:
	var _seen := {}
	var _mutex := Mutex.new()
	var _start := Time.get_ticks_msec()
	## Where a line goes: printerr by default (see above); tests collect them.
	var sink := func(line: String) -> void: printerr(line)

	func _recognize_path(path: String, type: StringName) -> bool:
		_mutex.lock()
		var n := -1
		if not _seen.has(path):
			n = _seen.size()
			_seen[path] = n
		_mutex.unlock()
		if n >= 0:
			sink.call("%s %d %d %s%s" % [PREFIX, n, Time.get_ticks_msec() - _start, path,
				(" " + type) if type != &"" else ""])
		return false

	func _get_recognized_extensions() -> PackedStringArray:
		return PackedStringArray()

	func _handles_type(_type: StringName) -> bool:
		return false

	func seen() -> Array:
		_mutex.lock()
		var paths := _seen.keys()
		_mutex.unlock()
		return paths

var recorder: Recorder

## Whether the trace runs: never in the release package; else when the package was built with it, or a debug build
## was started with --load-trace.
static func wanted(setting_on: bool, release: bool, debug_build: bool, user_args: PackedStringArray) -> bool:
	if release: return false
	return setting_on or (debug_build and user_args.has(ARG))

func _init() -> void:
	if not wanted(bool(ProjectSettings.get_setting(SETTING, false)), bool(ProjectSettings.get_setting(RELEASE_SETTING, false)),
			OS.is_debug_build(), OS.get_cmdline_user_args()):
		return
	recorder = Recorder.new()
	ResourceLoader.add_resource_format_loader(recorder, true)
	printerr("%s_BEGIN engine=%s app=%s version=%s" % [PREFIX, Engine.get_version_info().string,
		ProjectSettings.get_setting("application/config/name", ""), ProjectSettings.get_setting("application/config/version", "")])

func _exit_tree() -> void:
	if recorder:
		ResourceLoader.remove_resource_format_loader(recorder)
		printerr("%s_END paths=%d" % [PREFIX, recorder.seen().size()])
		recorder = null
