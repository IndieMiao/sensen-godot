extends GdUnitTestSuite
## SEN-C-425: the check before a downloaded pack is mounted. Exactly the signed files, art only (no script in any
## form, suffixes compared case-insensitively), no file or UID the base game already has, dependencies only inside the
## pack or in the base game. Resources are Godot's own ResourceSaver output, plain and compressed.

const ROOT := PackFixture.ROOT

func after() -> void:
	PackFixture.clear(PackFixture.DIR)

func _dir(id := "c425insp") -> String:
	return "%s/%s" % [ROOT, id]

func _inspect(files: Dictionary, uids := {}, id := "c425insp") -> PackedStringArray:
	var p := PackFixture.pack(id, files, uids)
	return PackInspector.inspect(p.blob, p.entry)

func _joined(problems: PackedStringArray) -> String:
	return " | ".join(problems)

func test_art_pack_passes() -> void:
	assert_array(Array(_inspect(PackFixture.art_files(_dir())))).is_empty()
	assert_array(Array(_inspect(PackFixture.art_files(_dir(), true)))).is_empty()   # Godot's compressed resources

func test_bad_hash_is_refused() -> void:
	var p := PackFixture.pack("c425insp", PackFixture.art_files(_dir()))
	var blob: PackedByteArray = p.blob.duplicate()
	blob[blob.size() / 2] ^= 0xff
	assert_str(_joined(PackInspector.inspect(blob, p.entry))).contains("size or hash differs")

func test_files_must_be_exactly_the_signed_ones() -> void:
	var files := PackFixture.art_files(_dir())
	var p := PackFixture.pack("c425insp", files)
	# Same pack bytes, but the signed list names another hash for one file and leaves one out.
	var entry: Dictionary = p.entry.duplicate(true)
	entry.files[0].sha256 = "0".repeat(64)
	entry.files.pop_back()
	var text := _joined(PackInspector.inspect(p.blob, entry))
	assert_str(text).contains("differs from the manifest")
	assert_str(text).contains("not in the manifest")

func test_embedded_script_is_refused() -> void:
	var script := GDScript.new()
	script.source_code = "extends Resource\nfunc _init():\n\tpass\n"
	script.reload()
	var res := Resource.new()
	res.set_script(script)
	for compress in [false, true]:
		var files := PackFixture.art_files(_dir())
		files[_dir() + "/parts/evil.res"] = PackFixture.saved(res, compress)
		assert_str(_joined(_inspect(files))).contains("evil.res: embedded GDScript")

func test_script_reference_is_refused() -> void:
	var res := Resource.new()
	res.set_script(load("res://modules/avatar/data/slot_def.gd"))
	var files := PackFixture.art_files(_dir())
	files[_dir() + "/parts/evil.res"] = PackFixture.saved(res)
	var text := _joined(_inspect(files))
	assert_str(text).contains("references script res://modules/avatar/data/slot_def.gd")

func test_embedded_shader_is_refused() -> void:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = "shader_type spatial;"
	var files := PackFixture.art_files(_dir())
	files[_dir() + "/parts/shader.res"] = PackFixture.saved(m)
	assert_str(_joined(_inspect(files))).contains("embedded Shader")

func test_script_path_in_property_data_is_refused_in_any_case() -> void:
	var res := Resource.new()
	res.set_meta("note", "res://evil.GD")
	var files := PackFixture.art_files(_dir())
	files[_dir() + "/parts/meta.res"] = PackFixture.saved(res)
	assert_str(_joined(_inspect(files))).contains("script reference in property data (res://evil.GD)")

func test_code_and_non_art_entries_are_refused_in_any_case() -> void:
	# Godot recognises extensions case-insensitively (V-1558): .GD and .Tscn are scripts and text scenes too.
	for name in ["evil.gd", "evil.GD", "evil.Gdc", "scene.Tscn", "mat.TRES", "x.gdshader", "raw.png", "lib.CS"]:
		var files := PackFixture.art_files(_dir())
		files[_dir() + "/" + name] = "extends Node".to_utf8_buffer()
		assert_str(_joined(_inspect(files))).override_failure_message(name).contains("%s: not art" % name)
	var files := PackFixture.art_files(_dir())
	files["project.binary"] = PackedByteArray([1])
	files[".godot/uid_cache.bin"] = PackedByteArray([0, 0, 0, 0])
	files[".godot/imported/x.GDC"] = PackedByteArray([0])
	var text := _joined(_inspect(files))
	assert_str(text).contains("project.binary: outside")
	assert_str(text).contains(".godot/uid_cache.bin: outside")
	assert_str(text).contains(".godot/imported/x.GDC: not art")

func test_mappings_stay_in_the_pack() -> void:
	var files := PackFixture.art_files(_dir())
	files[_dir() + "/source/a.png.import"] = "[remap]\npath=\"user://evil.ctex\"\n".to_utf8_buffer()
	files[_dir() + "/source/b.png.import"] = "[remap]\npath=\"res://.godot/imported/missing.ctex\"\n".to_utf8_buffer()
	var text := _joined(_inspect(files))
	assert_str(text).contains("a.png.import: redirects to \"user://evil.ctex\"")
	assert_str(text).contains("a.png.import: names a user:// path")
	assert_str(text).contains("b.png.import: points outside the pack")

## SEN-C-427: Godot's export writes each .import and .remap with one NUL after the text (every such entry of a pack
## build_resource_packs.sh made had it, and every one was refused before). That one passes; a NUL inside does not.
func test_an_exported_mapping_ends_with_one_nul() -> void:
	var files := PackFixture.art_files(_dir())
	var name := _dir() + "/source/T.png.import"
	var exported: PackedByteArray = files[name].duplicate()
	exported.append(0)
	files[name] = exported
	assert_array(Array(_inspect(files))).is_empty()
	var inside: PackedByteArray = exported.duplicate()
	inside[8] = 0
	files[name] = inside
	assert_str(_joined(_inspect(files))).contains("T.png.import: not text")
	var two: PackedByteArray = exported.duplicate()
	two.append(0)
	files[name] = two
	assert_str(_joined(_inspect(files))).contains("T.png.import: not text")

func test_broken_files_are_refused() -> void:
	var files := PackFixture.art_files(_dir())
	files[_dir() + "/bad.json"] = "{".to_utf8_buffer()
	files[_dir() + "/bad.res"] = "[gd_resource]".to_utf8_buffer()
	files[".godot/imported/bad.ctex"] = PackedByteArray([1, 2, 3, 4])
	var text := _joined(_inspect(files))
	assert_str(text).contains("bad.json: not JSON")
	assert_str(text).contains("bad.res: not a binary resource")
	assert_str(text).contains("bad.ctex: not a compressed texture")

func test_dependencies() -> void:
	var m := PackFixture.material()
	m.albedo_texture = load("res://icon.svg")   # in the base game: fine
	var files := PackFixture.art_files(_dir())
	files[_dir() + "/parts/base_dep.res"] = PackFixture.saved(m)
	assert_array(Array(_inspect(files))).is_empty()
	var other := Resource.new()
	other.resource_path = "res://%s/c425other/x.res" % ROOT
	var a := PackFixture.material()
	a.set_meta("dep", other)
	files[_dir() + "/parts/cross.res"] = PackFixture.saved(a)
	var missing := Resource.new()
	missing.resource_path = "res://%s/parts/MISSING.res" % _dir()
	var b := PackFixture.material()
	b.set_meta("dep", missing)
	files[_dir() + "/parts/own.res"] = PackFixture.saved(b)
	var absent := Resource.new()
	absent.resource_path = "res://modules/c425_not_there.res"
	var c := PackFixture.material()
	c.set_meta("dep", absent)
	files[_dir() + "/parts/base.res"] = PackFixture.saved(c)
	# A resource with a path is in the resource cache, which counts as the base game having it: take them out.
	for r in [other, missing, absent]: r.resource_path = ""
	var text := _joined(_inspect(files))
	assert_str(text).contains("cross.res: depends on another pack")
	assert_str(text).contains("own.res: depends on %s/parts/MISSING.res, which is not in the pack" % _dir())
	assert_str(text).contains("base.res: depends on modules/c425_not_there.res, which is not in the base game")

func test_entries_the_base_game_has_are_refused() -> void:
	# skin01 is in the project (the editor's base game here): a pack may add files, never shadow one.
	var files := PackFixture.art_files(_dir("skin01"))
	assert_str(_joined(_inspect(files, {}, "skin01"))).contains("skin01/parts_manifest.json: already in the base game")

func test_uid_clashing_with_the_base_game_is_refused() -> void:
	var uid := ResourceUID.id_to_text(ResourceLoader.get_resource_uid("res://icon.svg"))
	assert_str(uid).starts_with("uid://")
	var files := PackFixture.art_files(_dir())
	var text := _joined(_inspect(files, {uid: "res://%s/parts/cloth.res" % _dir()}))
	assert_str(text).contains("%s is already res://icon.svg" % uid)
	# The pack's own new UID is fine.
	var fresh := ResourceUID.id_to_text(ResourceUID.create_id())
	assert_array(Array(_inspect(files, {fresh: "res://%s/parts/cloth.res" % _dir()}))).is_empty()

func test_crafted_game_packs_are_refused() -> void:
	var files := {_dir() + "/a.json": "{}".to_utf8_buffer()}
	for bad in ["../x.json", "a\\b.json", "res:x.json", "a//b.json"]:
		var blob := PackFixture.pck({bad: "{}".to_utf8_buffer()})
		assert_bool(PackInspector.read_pck(blob).ok).override_failure_message(bad).is_false()
	# Godot reads a name up to its first NUL: "a.gd<NUL>.json" would be checked as .json and read as .gd.
	var nul := PackFixture.pck({_dir() + "/a.gd~.json": "{}".to_utf8_buffer()})
	var tilde := nul.rfind(0x7e)
	nul[tilde] = 0
	assert_bool(PackInspector.read_pck(nul).ok).is_false()
	var blob := PackFixture.pck(files)
	var encrypted := blob.duplicate()
	encrypted.encode_u32(20, PackInspector.PACK_REL_FILEBASE | PackInspector.PACK_DIR_ENCRYPTED)
	assert_bool(PackInspector.read_pck(encrypted).ok).is_false()
	assert_bool(PackInspector.read_pck(blob.slice(0, blob.size() - 10)).ok).is_false()
	assert_bool(PackInspector.read_pck("not a pack".to_utf8_buffer()).ok).is_false()
	assert_bool(PackInspector.read_pck(blob).ok).is_true()
