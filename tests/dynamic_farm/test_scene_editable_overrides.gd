extends SceneTree
## SEN-C-855 (C-839 V-3027, C-839#54): a scene that changes a node INSIDE an instanced scene or GLB must mark that
## instance `[editable path="<instance>"]`. Without it the project directory still applies the change (so the editor,
## art reviews and unit tests look right), but the exported pack drops it: D-2396 (42a3c453) set material_override on
## 18 GLB child nodes of chicken_yard.tscn and cow_barn.tscn with `[node name=… parent="<instance>" index="0"]` and no
## editable line, and after --export-pack all 18 were back on the GLB's own material (on the phone too).
## Checked by export on 4.7.2 (C-855): an override of an inner node and a new node added under an inner node are both
## lost in the pack without the editable line and kept with it; a new node added directly under the instance root
## needs no editable line and is kept.
##
## This is a static check of the .tscn text, so it needs no import or export. It flags, per scene:
##   - an override entry (no type=, no instance=) whose node lies inside an instance declared in this scene, and
##   - a new node (type=/instance=) whose parent is an inner node of such an instance,
## when that instance has no `[editable path=…]`. Inherited scenes (the root itself is an instance) are not flagged
## for the root's own nodes; that is a different, working form.
##
## Scans every .tscn under res://assets, res://scenes and res://modules (exported content; tools/, tests/ and addons/
## are not shipped). The fixtures below hold the rule to the D-2396 form and to the forms that must pass.
##   godot --headless --path . --script res://tests/dynamic_farm/test_scene_editable_overrides.gd
##   … -- /abs/or/res/path/a.tscn /some/dir   # scan only these files / directories instead
## Arguments ending in .json (the parcel fixtures dynamic_farm_tests.sh passes to every file) are ignored.
const ROOTS := ["res://assets", "res://scenes", "res://modules"]
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_fixtures()
	var targets: Array[String] = []
	for arg in OS.get_cmdline_user_args():
		if arg.ends_with(".json"):
			continue
		targets.append(arg)
	var files: Array[String] = []
	if targets.is_empty():
		for root: String in ROOTS:
			_collect(root, files)
		# A scan that found nothing is a broken scan, not a clean project.
		_check(files.size() > 100, "default scan found the project's scenes (%d .tscn)" % files.size())
	else:
		for target in targets:
			if target.ends_with(".tscn"):
				files.append(target)
			else:
				_collect(target, files)
		_check(not files.is_empty(), "the given paths hold .tscn files")
	var flagged := 0
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		if text.is_empty():
			_check(false, "%s: could not read" % path)
			continue
		var problems := find_problems(text)
		flagged += problems.size()
		for problem: String in problems:
			print("MISSING_EDITABLE ", path, " ", problem)
		_check(problems.is_empty(), "%s: %d change(s) inside an instance without [editable path=…] (lost on export)" % [path, problems.size()])
	print("SCENE_EDITABLE_OVERRIDES scenes=%d flagged=%d checks=%d failures=%d" % [files.size(), flagged, checks, failures])
	quit(1 if failures else 0)

func _collect(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		_check(false, "%s: cannot open" % dir_path)
		return
	if dir.file_exists(".gdignore"):
		return
	dir.include_hidden = false
	var names := dir.get_files()
	names.sort()
	for file_name in names:
		if file_name.ends_with(".tscn"):
			out.append(dir_path.path_join(file_name))
	var subdirs := dir.get_directories()
	subdirs.sort()
	for sub in subdirs:
		if sub == "node_modules":
			continue
		_collect(dir_path.path_join(sub), out)

## One line per offending entry: "<node path> (instance <R>, props a,b)".
static func find_problems(text: String) -> Array[String]:
	var entries: Array[Dictionary] = []
	var own := {} # node paths this scene declares itself (type=, instance= or the root) -> true
	var instances := {} # instance roots declared in this scene (not an inherited root) -> true
	var editable := {}
	var current := {}
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("[node ") or line.begins_with("[editable "):
			var attrs := parse_header(line)
			if line.begins_with("[editable "):
				editable[str(attrs.get("path", ""))] = true
				current = {}
				continue
			var parent = attrs.get("parent") # null for the root
			var node_name := str(attrs.get("name", ""))
			var path := "."
			if parent != null:
				path = node_name if parent == "." else "%s/%s" % [parent, node_name]
			var declares: bool = parent == null or attrs.has("type") or attrs.has("instance") or attrs.has("instance_placeholder")
			if declares:
				own[path] = true
			if parent != null and (attrs.has("instance") or attrs.has("instance_placeholder")):
				instances[path] = true
			current = {"path": path, "parent": parent, "declares": declares, "props": []}
			entries.append(current)
		elif line.begins_with("["):
			current = {}
		elif not current.is_empty() and line.contains("=") and not line.begins_with(";"):
			current.props.append(line.get_slice("=", 0).strip_edges())
	var problems: Array[String] = []
	for entry in entries:
		var parent = entry.parent
		if parent == null:
			continue
		if entry.declares and (parent == "." or own.has(parent)):
			continue # a new node under one of this scene's own nodes (an instance root included)
		var owner := _owning_instance(str(parent), own, instances)
		if owner == "" or editable.has(owner):
			continue
		problems.append("%s (instance %s, props %s)" % [entry.path, owner, ",".join(entry.props)])
	return problems

## The instance this scene declares that owns `parent`: the nearest of parent's own prefixes (itself included)
## this scene declares, if that one is an instance. "" when the nearest is an ordinary node or the root.
static func _owning_instance(parent: String, own: Dictionary, instances: Dictionary) -> String:
	if parent == ".":
		return ""
	var parts := parent.split("/")
	for count in range(parts.size(), 0, -1):
		var prefix := "/".join(parts.slice(0, count))
		if own.has(prefix):
			return prefix if instances.has(prefix) else ""
	return ""

## key=value attributes of a one-line `[node …]` / `[editable …]` header. Quoted strings are unescaped;
## other values (ExtResource("id"), [..] arrays, numbers) are kept as written.
static func parse_header(line: String) -> Dictionary:
	var out := {}
	var body := line.substr(1, line.length() - 2) if line.ends_with("]") else line.substr(1)
	var i := body.find(" ")
	if i < 0:
		return out
	var n := body.length()
	while i < n:
		while i < n and body[i] == " ":
			i += 1
		var eq := body.find("=", i)
		if eq < 0:
			break
		var key := body.substr(i, eq - i).strip_edges()
		i = eq + 1
		var value := ""
		if i < n and body[i] == "\"":
			i += 1
			while i < n and body[i] != "\"":
				if body[i] == "\\" and i + 1 < n:
					i += 1
				value += body[i]
				i += 1
			i += 1
		else:
			var depth := 0
			var quoted := false
			var start := i
			while i < n:
				var c := body[i]
				if quoted:
					if c == "\\":
						i += 1
					elif c == "\"":
						quoted = false
				elif c == "\"":
					quoted = true
				elif c == "(" or c == "[":
					depth += 1
				elif c == ")" or c == "]":
					depth -= 1
				elif c == " " and depth <= 0:
					break
				i += 1
			value = body.substr(start, i - start)
		out[key] = value
	return out

func _fixtures() -> void:
	var head := "[gd_scene format=3]\n\n[ext_resource type=\"PackedScene\" path=\"res://x/BD-05A.glb\" id=\"BD-05A\"]\n" \
		+ "[ext_resource type=\"Material\" path=\"res://x/coop_enamel.tres\" id=\"mat\"]\n\n" \
		+ "[node name=\"ChickenYard\" type=\"Node3D\"]\n\n[node name=\"Furnishings\" type=\"Node3D\" parent=\".\"]\n\n" \
		+ "[node name=\"RaisedCoop\" parent=\"Furnishings\" instance=ExtResource(\"BD-05A\")]\nposition = Vector3(4, 0, 0.75)\n\n"
	var override := "[node name=\"BD-05A\" parent=\"Furnishings/RaisedCoop\" index=\"0\"]\nmaterial_override = ExtResource(\"mat\")\n"
	var editable := "\n[editable path=\"Furnishings/RaisedCoop\"]\n"
	# The D-2396 form (chicken_yard.tscn as delivered in 42a3c453).
	var d2396 := find_problems(head + override)
	_check(d2396.size() == 1 and d2396[0].begins_with("Furnishings/RaisedCoop/BD-05A (instance Furnishings/RaisedCoop, props material_override"),
		"fixture: D-2396 override of a GLB child without editable is flagged (%s)" % [d2396])
	_check(find_problems(head + override + editable).is_empty(), "fixture: the same override with [editable path] passes")
	# cow_barn.tscn's form: the instance straight under the root, override without index.
	var barn := "[gd_scene format=3]\n\n[node name=\"CattleYard\" type=\"Node3D\"]\n\n" \
		+ "[node name=\"Perimeter\" parent=\".\" instance=ExtResource(\"Perimeter\")]\n\n" \
		+ "[node name=\"yard_perimeter\" parent=\"Perimeter\"]\nmaterial_override = ExtResource(\"paddock\")\n"
	_check(find_problems(barn).size() == 1, "fixture: cow_barn form (instance under the root) is flagged")
	_check(find_problems(barn + "\n[editable path=\"Perimeter\"]\n").is_empty(), "fixture: cow_barn form with editable passes")
	# A new node directly under an instance root is kept by export: no editable needed.
	_check(find_problems(head + "[node name=\"Added\" type=\"Marker3D\" parent=\"Furnishings/RaisedCoop\"]\n").is_empty(),
		"fixture: a new node under the instance root passes")
	# A new node under an inner node of the instance is lost on export without editable.
	var inner := "[node name=\"Added\" type=\"Marker3D\" parent=\"Furnishings/RaisedCoop/BD-05A\"]\n"
	_check(find_problems(head + inner).size() == 1, "fixture: a new node under an inner node without editable is flagged")
	_check(find_problems(head + inner + editable).is_empty(), "fixture: a new node under an inner node with editable passes")
	# Children of that new node hang off a node this scene declares.
	_check(find_problems(head + inner + "[node name=\"Child\" type=\"Node3D\" parent=\"Furnishings/RaisedCoop/BD-05A/Added\"]\n" + editable).is_empty(),
		"fixture: a child of a declared node under an editable instance passes")
	# Editable on a different instance does not cover this one.
	_check(find_problems(head + override + "\n[editable path=\"Furnishings\"]\n").size() == 1, "fixture: editable on another path does not count")
	# Inherited scene: the root is the instance; overriding its nodes works without editable.
	var inherited := "[gd_scene format=3]\n\n[node name=\"Tree\" instance=ExtResource(\"geo\")]\n\n" \
		+ "[node name=\"leaves\" parent=\".\" index=\"0\"]\nmaterial_override = ExtResource(\"mat\")\n\n" \
		+ "[node name=\"trunk\" parent=\"Body\"]\nvisible = false\n"
	_check(find_problems(inherited).is_empty(), "fixture: overrides in an inherited scene pass")
	# Ordinary own nodes with groups / unique_id in the header parse and pass.
	var plain := "[gd_scene format=3]\n\n[node name=\"Root\" type=\"Node3D\" unique_id=12]\n\n" \
		+ "[node name=\"A b\" type=\"Node3D\" parent=\".\" groups=[\"x y\", \"z\"] unique_id=3]\n\n" \
		+ "[node name=\"C\" type=\"MeshInstance3D\" parent=\"A b\"]\n"
	_check(find_problems(plain).is_empty(), "fixture: plain own nodes pass")
	var attrs := parse_header("[node name=\"A b\" type=\"Node3D\" parent=\"P/Q\" groups=[\"x y\", \"z\"] instance=ExtResource(\"g h\") index=\"0\"]")
	_check(attrs.get("name") == "A b" and attrs.get("parent") == "P/Q" and attrs.get("instance") == "ExtResource(\"g h\")" \
		and attrs.get("index") == "0" and attrs.get("groups") == "[\"x y\", \"z\"]", "fixture: header attributes parse (%s)" % [attrs])
