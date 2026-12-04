extends SceneTree
## C-422: headless smoke of a package's content. Loads every scene under scenes/dynamic_farm and instantiates it (not in
## the tree, so nothing starts or connects), then loads every script, scene and .tres resource the package carries.
## Each one prints `PACK_SMOKE <kind> ok|FAIL <path>`; the last line is `PACK_SMOKE_END scenes=… failed=…`.
##
## Run it against a project directory: an exported package's `assets/` unpacked (it holds project.binary), or a source
## copy. The script lives outside that project:
##   godot --headless --path <dir> --script <absolute path>/pack_smoke.gd
## With `-- --paths <file>` it also loads each `res://` path listed there, one per line or as a CSV's first column (C-421's
## `used.csv`: what the real-device walk loaded), as kind `walked`.
## Compare two packages' FAIL lines (for example before and after leaving content out): a FAIL only in the second is
## something the left-out content broke. Engine errors (missing dependencies, parse errors) go to stderr as usual.

const FARM_SCENES := "res://scenes/dynamic_farm/"
const SKIP := [".godot", ".import"]


func _initialize() -> void:
	# Autoloads are in the tree from the first frame.
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func _run() -> void:
	var files := PackedStringArray()
	_walk("res://", files)
	files.sort()
	var scenes := 0
	var failed := 0
	for path in files:
		if not path.begins_with(FARM_SCENES) or not (path.ends_with(".tscn") or path.ends_with(".scn")): continue
		scenes += 1
		var packed := ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_REUSE) as PackedScene
		var node: Node = packed.instantiate() if packed != null else null
		failed += _report("farm_scene", node != null, path)
		if node != null: node.free()
	for path in files:
		var kind := ""
		if path.ends_with(".gd"): kind = "script"
		elif path.ends_with(".tscn") or path.ends_with(".scn"): kind = "scene"
		elif path.ends_with(".tres") or path.ends_with(".res"): kind = "resource"
		else: continue
		var res := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REUSE)
		var ok := res != null
		if ok and res is Script: ok = (res as Script).can_instantiate() or (res.has_method("is_abstract") and res.call("is_abstract"))
		failed += _report(kind, ok, path)
	var walked := 0
	var args := OS.get_cmdline_user_args()
	var at := args.find("--paths")
	if at >= 0 and at + 1 < args.size():
		for line in FileAccess.get_file_as_string(args[at + 1]).split("\n"):
			var path := line.get_slice(",", 0).strip_edges()
			if not path.begins_with("res://"): continue
			walked += 1
			failed += _report("walked", ResourceLoader.exists(path) and ResourceLoader.load(path) != null, path)
	print("PACK_SMOKE_END files=%d farm_scenes=%d walked=%d failed=%d" % [files.size(), scenes, walked, failed])
	quit(0)


func _report(kind: String, ok: bool, path: String) -> int:
	print("PACK_SMOKE %s %s %s" % [kind, "ok" if ok else "FAIL", path])
	return 0 if ok else 1


## The project's resource paths: an exported `x.tscn.remap`, `x.png.import` or `x.gdc` stands for `x.tscn`, `x.png`,
## `x.gd`.
func _walk(dir: String, out: PackedStringArray) -> void:
	for sub in DirAccess.get_directories_at(dir):
		if sub.begins_with("."): continue
		_walk(dir.path_join(sub), out)
	for file in DirAccess.get_files_at(dir):
		var path := dir.path_join(file)
		if path.ends_with(".remap") or path.ends_with(".import"): path = path.get_basename()
		elif path.ends_with(".gdc"): path = path.get_basename() + ".gd"
		elif path.ends_with(".uid"): continue
		if not out.has(path): out.append(path)
