extends SceneTree
## SEN-C-801: the dressing room pictures' looks list (tools/dev/dynamic_farm/dressing_shots.gd parse_looks, LOOKS).
## - the repository's list: at least two looks besides the default one, which between them change the hair, the outfit
##   (the top and what is worn below it: one cloth part is both) and the shoes, each part one a player wears here;
## - a list naming a part a player cannot wear here, of another slot, an unknown slot, a look the same as the default
##   one, a name taken or not fit for a file name, or anything unknown is refused with why;
## - the pictures' names: the default look's as before (dress_1_full), another's with its name (dress_dark_1_full);
## - the whole command headless (dressing_shots.sh --headless, the repository's list): the default look first, then
##   each look in the list's order, each wearing its parts and pictured from the default look's four cameras; a bad
##   list (--looks) stops it before anything is written.
## The pictures themselves need a window (the tool's header); their bytes are checked on the card, not here.
const SHOTS := "res://tools/dev/dynamic_farm/dressing_shots.gd"
const SHOTS_SH := "res://tools/dev/dynamic_farm/dressing_shots.sh"
## Removed again when the run ends; one per process.
var DIR := "user://c801_dressing_looks_%d" % OS.get_process_id()
var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(170.0).timeout.connect(func():
		print("FAIL timed out")
		print("DRESSING_LOOKS checks=%d failures=%d" % [checks + 1, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func _remove_tree(dir: String) -> void:
	for sub in DirAccess.get_directories_at(dir): _remove_tree(dir.path_join(sub))
	for file in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)

func _run() -> void:
	var avatar: Node = root.get_node("Avatar")
	var Shots: GDScript = load(SHOTS)
	var catalog = avatar.catalog
	var table = avatar.slot_table
	var defaults: Dictionary = table.default_config().slots

	# The repository's list.
	var parsed: Dictionary = Shots.parse_looks(FileAccess.get_file_as_string(Shots.LOOKS), catalog, table)
	verify(not parsed.has("error"), "the repository's looks list reads: %s" % parsed.get("error", ""))
	var looks: Array = parsed.get("looks", [])
	verify(looks.size() >= 2, "at least two looks besides the default one (%d)" % looks.size())
	var changed := {}
	for look: Dictionary in looks:
		for slot in look.parts:
			var id: String = look.parts[slot]
			if id != defaults[slot]: changed[slot] = true
			verify(catalog.parts_for_slot(slot).any(func(meta): return meta.id == id),
				"%s's %s %s is in the players' %s pool" % [look.name, slot, id, slot])
	for slot in [&"hairHat", &"cloth", &"shoes"]:
		verify(changed.has(slot), "the looks between them change %s" % slot)

	# Refused lists.
	var bad := {
		"not an object": "[]",
		"a key besides looks": '{"looks": [], "more": 1}',
		"a look without a name": '{"looks": [{"parts": {"cloth": "cloth1"}}]}',
		"a capital in the name": '{"looks": [{"name": "Dark", "parts": {"cloth": "cloth1"}}]}',
		"a dash in the name": '{"looks": [{"name": "a-b", "parts": {"cloth": "cloth1"}}]}',
		"a double underscore": '{"looks": [{"name": "a__b", "parts": {"cloth": "cloth1"}}]}',
		"the name default": '{"looks": [{"name": "default", "parts": {"cloth": "cloth1"}}]}',
		"a name twice":
			'{"looks": [{"name": "a", "parts": {"cloth": "cloth1"}}, {"name": "a", "parts": {"shoes": "shoes1"}}]}',
		"an unknown key": '{"looks": [{"name": "a", "parts": {"cloth": "cloth1"}, "colour": "red"}]}',
		"a note not text": '{"looks": [{"name": "a", "note": 3, "parts": {"cloth": "cloth1"}}]}',
		"no parts": '{"looks": [{"name": "a", "parts": {}}]}',
		"an unknown slot": '{"looks": [{"name": "a", "parts": {"pants": "cloth1"}}]}',
		"an unknown part": '{"looks": [{"name": "a", "parts": {"cloth": "cloth999"}}]}',
		"a part of another slot": '{"looks": [{"name": "a", "parts": {"cloth": "shoes1"}}]}',
		"an NPC-only part": '{"looks": [{"name": "a", "parts": {"cloth": "cloth11_npc_mei"}}]}',
		"the default look": '{"looks": [{"name": "a", "parts": {"cloth": "cloth0", "shoes": "shoes0"}}]}',
	}
	var pack_part := ""
	for meta in catalog._by_id.values():
		if meta.unreleased and meta.slot == &"cloth":
			pack_part = meta.id
			break
	verify(pack_part != "", "the catalogue has a pack outfit to refuse")
	bad["a pack part"] = '{"looks": [{"name": "a", "parts": {"cloth": "%s"}}]}' % pack_part
	for label in bad:
		var refused: Dictionary = Shots.parse_looks(bad[label], catalog, table)
		verify(refused.has("error") and not refused.has("looks"), "refused, %s: %s" % [label, refused.get("error", "")])
	var empty: Dictionary = Shots.parse_looks('{"looks": []}', catalog, table)
	verify(empty.get("looks") == [], "an empty list: the default look only")

	# Picture names.
	verify(Shots.picture_name("default", "dress_1_full") == "dress_1_full",
		"the default look's pictures keep their names")
	verify(Shots.picture_name("dark", "dress_4_feet") == "dress_dark_4_feet", "another look's pictures carry its name")

	# The command, headless.
	DirAccess.make_dir_recursive_absolute(DIR)
	var dir := ProjectSettings.globalize_path(DIR)
	var sh := ProjectSettings.globalize_path(SHOTS_SH)
	var godot := "GODOT_BIN=" + OS.get_executable_path()
	var output := []
	var code := OS.execute("env", [godot, "bash", sh, dir.path_join("run"), "--headless"], output, true)
	var report = JSON.parse_string(FileAccess.get_file_as_string(DIR.path_join("run/shots.json")))
	verify(code == 0 and report is Dictionary, "the command runs headless (exit %d)" % code)
	if code != 0: print("".join(output))
	if report is Dictionary: _check_report(report, looks, defaults)
	var list := dir.path_join("bad.json")
	var f := FileAccess.open(list, FileAccess.WRITE)
	f.store_string('{"looks": [{"name": "a", "parts": {"cloth": "cloth999"}}]}')
	f.close()
	output.clear()
	code = OS.execute("env", [godot, "bash", sh, dir.path_join("bad"), "--looks", list, "--headless"], output, true)
	verify(code != 0 and not FileAccess.file_exists(DIR.path_join("bad/shots.json")),
		"a bad list stops the command before anything is written (exit %d)" % code)
	verify("".join(output).contains("cloth999"), "and says what is wrong")
	output.clear()
	var missing := dir.path_join("none.json")
	code = OS.execute("env", [godot, "bash", sh, dir.path_join("none"), "--looks", missing], output, true)
	verify(code == 2, "a looks list that is not there: usage error (exit %d)" % code)

	_remove_tree(DIR)
	print("DRESSING_LOOKS checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _check_report(report: Dictionary, looks: Array, defaults: Dictionary) -> void:
	var names: Array = report.looks.map(func(look): return look.name)
	verify(names == ["default"] + looks.map(func(look): return look.name),
		"the default look first, then the list's in its order: %s" % [names])
	var cameras := {}
	for entry: Dictionary in report.looks:
		var want := defaults.duplicate()
		for look: Dictionary in looks:
			if look.name == entry.name:
				for slot in look.parts: want[slot] = look.parts[slot]
		var worn := true
		for slot in want:
			if String(entry.outfit.get(String(slot), "")) != want[slot]: worn = false
		verify(worn, "%s is worn as listed: %s" % [entry.name, JSON.stringify(entry.outfit)])
		verify(entry.pictures.size() == 4, "%s: four pictures %s" % [entry.name, entry.pictures])
		for i in entry.pictures.size():
			var shot: Dictionary = report.shots.get(entry.pictures[i], {})
			verify(shot.get("look") == entry.name, "%s belongs to %s" % [entry.pictures[i], entry.name])
			if entry.name == "default": cameras[i] = shot.get("camera")
			else:
				verify(shot.get("camera") == cameras.get(i), "%s has the default look's camera" % entry.pictures[i])
