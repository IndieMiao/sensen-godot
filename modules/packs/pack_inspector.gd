class_name PackInspector
extends RefCounted
## Checks a downloaded resource pack before it is mounted (SEN-C-425; plan SEN-C-419 §2.2): it must be exactly the
## files its signed manifest entry lists, and carry art only. The same rules as tools/android/resource_packs.py
## check_pack (SEN-C-424 §3), applied again on the device, plus what only the running game can know: which UIDs and
## files the base game already has.
##
## Suffixes are compared case-insensitively, as Godot recognises extensions (`.GD`, `.Tscn` are refused too, V-1558).
## Nothing in a pack is loaded or run here: binary resources are read as data up to their resource table.

const PCK_FORMATS := [3, 4]
const PACK_DIR_ENCRYPTED := 1
const PACK_REL_FILEBASE := 2
const FILE_ENCRYPTED := 1
const FILE_REMOVAL := 2
const SOURCE_SUFFIXES := [".import", ".remap", ".json", ".res", ".scn"]
const CONVERTED_SUFFIXES := {
	".godot/imported/": [".ctex", ".ctexarray", ".scn", ".res", ".mesh"],
	".godot/exported/": [".res", ".scn"],
}
const RESOURCE_SUFFIXES := [".res", ".scn", ".mesh"]
## Base-game scripts a pack resource may name as its class (data-only Resource classes; the code is in the base game).
const ALLOWED_SCRIPTS := ["res://modules/avatar/assembly/part_def.gd"]
const CODE_TYPES := ["GDExtension", "Shader", "VisualShader", "ShaderInclude"]
const SCRIPT_SUFFIXES := [".gd", ".gdc", ".cs", ".gdextension"]
const INVALID_UID := -1   # 2^64 - 1 as Godot's signed 64-bit int
const MAX_STRING := 4096

static var _script_strings: RegEx
static var _path_pattern: RegEx
static var _line_pattern: RegEx
static var _scheme_pattern: RegEx

# --- game pack ---------------------------------------------------------------------------------------------------

## A Godot 4 game pack's directory: {ok, entries: {res-relative path: [offset, size, flags]}} or {ok: false, error}.
static func read_pck(blob: PackedByteArray) -> Dictionary:
	if blob.size() < 40 or blob.slice(0, 4).get_string_from_ascii() != "GDPC":
		return {"ok": false, "error": "not a Godot game pack"}
	var version := blob.decode_u32(4)
	var flags := blob.decode_u32(20)
	var base := blob.decode_u64(24)
	var at := blob.decode_u64(32)
	if not version in PCK_FORMATS: return {"ok": false, "error": "unsupported game pack format %d" % version}
	if flags & PACK_DIR_ENCRYPTED or flags & ~(PACK_DIR_ENCRYPTED | PACK_REL_FILEBASE):
		return {"ok": false, "error": "encrypted or unknown game pack layout"}
	if not flags & PACK_REL_FILEBASE: base = 0
	if base < 0 or at < 0 or at + 4 > blob.size(): return {"ok": false, "error": "truncated game pack"}
	var count := blob.decode_u32(at)
	at += 4
	var entries := {}
	for i in count:
		if at + 4 > blob.size(): return {"ok": false, "error": "truncated game pack"}
		var length := blob.decode_u32(at)
		at += 4
		if length > MAX_STRING or at + length + 36 > blob.size(): return {"ok": false, "error": "truncated game pack"}
		var name = text(blob.slice(at, at + length))
		at += length
		if name == null: return {"ok": false, "error": "control, NUL or non-UTF-8 byte in an entry name"}
		name = (name as String).trim_prefix("res://")
		var offset := blob.decode_u64(at)
		var size := blob.decode_u64(at + 8)
		var file_flags := blob.decode_u32(at + 32)
		at += 36
		if not entry_name_ok(name): return {"ok": false, "error": "unexpected entry name %s" % name}
		if file_flags & FILE_ENCRYPTED: return {"ok": false, "error": "encrypted entry %s" % name}
		if file_flags & FILE_REMOVAL: return {"ok": false, "error": "removal entry %s" % name}
		if entries.has(name): return {"ok": false, "error": "duplicate entry %s" % name}
		if offset < 0 or size < 0 or base + offset + size > blob.size():
			return {"ok": false, "error": "entry %s past the end" % name}
		entries[name] = [base + offset, size, file_flags]
	return {"ok": true, "entries": entries}

## A stored name or string: Godot reads up to the first NUL, so a NUL inside (or any control byte) could make it read
## something other than what is checked here. null when refused.
static func text(raw: PackedByteArray):
	var end := raw.size()
	while end > 0 and raw[end - 1] == 0: end -= 1
	for i in end:
		if raw[i] < 0x20 or raw[i] == 0x7f: return null
	var bytes := raw.slice(0, end)
	var s := bytes.get_string_from_utf8()
	if s.to_utf8_buffer() != bytes: return null
	return s

## A plain relative path: no empty, `.` or `..` part, no backslash, scheme or control byte.
static func entry_name_ok(name: String) -> bool:
	if name.is_empty() or "\\" in name or ":" in name: return false
	for part in name.split("/"):
		if part in ["", ".", ".."]: return false
	return true

# --- the whole check ---------------------------------------------------------------------------------------------

## Why a pack (its bytes and its signed manifest entry) must not be mounted; empty when it may.
## known_uid(uid text) -> the path the running game already has for a UID ("" if none);
## base_has(res:// path) -> whether the base game has that file. Both default to the running engine's answers.
static func inspect(blob: PackedByteArray, pack: Dictionary, known_uid := Callable(), base_has := Callable()) -> PackedStringArray:
	if not known_uid.is_valid(): known_uid = registered_path
	if not base_has.is_valid(): base_has = base_has_file
	var problems := PackedStringArray()
	if blob.size() != int(pack.bytes) or PackManifest.sha256(blob).hex_encode() != str(pack.sha256):
		problems.append("%s: size or hash differs from the manifest" % pack.file)
		return problems
	var read := read_pck(blob)
	if not read.ok:
		problems.append("%s: %s" % [pack.file, read.error])
		return problems
	var entries: Dictionary = read.entries
	var files := {}
	for name in entries:
		var e: Array = entries[name]
		files[name] = blob.slice(e[0], e[0] + e[1])
	# Exactly the listed files, byte for byte.
	var listed := {}
	for f in pack.files:
		listed[f.path] = f
	for name in files:
		if not listed.has(name):
			problems.append("%s: not in the manifest" % name)
		elif (files[name] as PackedByteArray).size() != int(listed[name].bytes) \
				or PackManifest.sha256(files[name]).hex_encode() != str(listed[name].sha256):
			problems.append("%s: differs from the manifest" % name)
	for name in listed:
		if not files.has(name): problems.append("%s: listed in the manifest but missing" % name)
	# The pack's UIDs must not be the base game's (or another pack's) for another file.
	for uid in pack.uids:
		var known: String = known_uid.call(uid)
		if known != "" and known != str(pack.uids[uid]):
			problems.append("%s: %s is already %s" % [pack.uids[uid], uid, known])
	problems.append_array(check_files(str(pack.directory), files, pack.uids, known_uid, base_has))
	return problems

## check_pack of resource_packs.py: refuse anything but art. files: {res-relative path: bytes}.
static func check_files(directory: String, files: Dictionary, uid_paths: Dictionary, known_uid: Callable,
		base_has: Callable) -> PackedStringArray:
	var problems := PackedStringArray()
	var sources := {}
	for name in files:
		if (name as String).begins_with(directory + "/"): sources[source_path(name)] = true
	var names := files.keys()
	names.sort()
	for name in names:
		var data: PackedByteArray = files[name]
		var lower := (name as String).to_lower()
		if not entry_name_ok(name):
			problems.append("unexpected entry name %s" % name)
			continue
		var allowed: Array = []
		var converted := false
		for prefix in CONVERTED_SUFFIXES:
			if (name as String).begins_with(prefix):
				allowed = CONVERTED_SUFFIXES[prefix]
				converted = true
		if not converted:
			if not (name as String).begins_with(directory + "/"):
				problems.append("%s: outside %s" % [name, directory])
				continue
			allowed = SOURCE_SUFFIXES
		if not _ends_with_any(lower, allowed):
			problems.append("%s: not art (allowed here: %s)" % [name, ", ".join(allowed)])
			continue
		if base_has.call("res://" + name):
			problems.append("%s: already in the base game" % name)
		if lower.ends_with(".import") or lower.ends_with(".remap"):
			problems.append_array(_mapping_problems(name, data, files))
		elif lower.ends_with(".json"):
			var json := JSON.new()
			if json.parse(data.get_string_from_utf8()) != OK: problems.append("%s: not JSON" % name)
		elif lower.ends_with(".ctex") or lower.ends_with(".ctexarray"):
			var magic := data.slice(0, 4).get_string_from_ascii()
			if not magic in ["GST2", "GSTL"]: problems.append("%s: not a compressed texture" % name)
		elif _ends_with_any(lower, RESOURCE_SUFFIXES):
			var info := resource_info(data)
			if info.has("error"):
				problems.append("%s: %s" % [name, info.error])
				continue
			problems.append_array(resource_problems(name, info))
			problems.append_array(_dependency_problems(name, info, directory, sources, uid_paths, known_uid, base_has))
	return problems

## SEN-C-427: Godot's export writes a .import or .remap file with one NUL after its text (seen in every such entry of
## the packs build_resource_packs.sh makes); that one is no part of it. Any other NUL still makes it "not text".
static func _mapping_problems(name: String, data: PackedByteArray, files: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	if not data.is_empty() and data[data.size() - 1] == 0: data = data.slice(0, data.size() - 1)
	var content := data.get_string_from_utf8()
	if content.to_utf8_buffer() != data:
		problems.append("%s: not text" % name)
		return problems
	var section := content.split("\n[deps]", true, 1)[0]
	for m in _line().search_all(section):
		var key := m.get_string(1)
		var value := m.get_string(2)
		if (key == "path" or key.begins_with("path.")) and not _is_res_literal(value):
			problems.append("%s: redirects to %s, not a res:// path" % [name, value])
	var schemes := {}
	for m in _scheme().search_all(content):
		var scheme := m.get_string(1)
		if not scheme in ["res", "uid"]: schemes[scheme] = true
	for scheme in schemes:
		problems.append("%s: names a %s:// path" % [name, scheme])
	for target in targets(section):
		if not files.has(target): problems.append("%s: points outside the pack at %s" % [name, target])
	return problems

static func _is_res_literal(value: String) -> bool:
	return value.length() >= 8 and value.begins_with("\"res://") and value.ends_with("\"") \
		and not "\"" in value.substr(1, value.length() - 2)

## The res-relative paths a .import or .remap section points at.
static func targets(section: String) -> PackedStringArray:
	var out := PackedStringArray()
	for m in _path().search_all(section):
		out.append(m.get_string(1).trim_prefix("res://"))
	return out

## x.png.import and x.tscn.remap stand for x.png and x.tscn.
static func source_path(name: String) -> String:
	var lower := name.to_lower()
	if lower.ends_with(".import"): return name.substr(0, name.length() - 7)
	if lower.ends_with(".remap"): return name.substr(0, name.length() - 6)
	return name

static func _dependency_problems(name: String, info: Dictionary, directory: String, sources: Dictionary,
		uid_paths: Dictionary, known_uid: Callable, base_has: Callable) -> PackedStringArray:
	var problems := PackedStringArray()
	for i in info.external.size():
		var path: String = info.external[i][1]
		var uid: String = info.external_uids[i]
		if uid != "":
			# Godot loads an external resource by its UID when the UID is known, whatever path is written.
			if uid_paths.has(uid) and str(uid_paths[uid]) != path:
				problems.append("%s: %s names %s, not %s" % [name, uid, uid_paths[uid], path])
			var known: String = known_uid.call(uid)
			if known != "" and known != path:
				problems.append("%s: %s is %s in the game, not %s" % [name, uid, known, path])
		if not path.begins_with("res://"):
			problems.append("%s: depends on %s, not a res:// path" % [name, path])
			continue
		var rel := path.trim_prefix("res://")
		var owner := on_demand_root(rel)
		if owner != "" and owner != directory:
			problems.append("%s: depends on another pack (%s)" % [name, rel])
		elif owner == directory and not sources.has(rel):
			problems.append("%s: depends on %s, which is not in the pack" % [name, rel])
		elif owner == "" and not base_has.call(path):
			problems.append("%s: depends on %s, which is not in the base game" % [name, rel])
	return problems

## The on-demand pack directory (root/name) a project path lies in, or "".
static func on_demand_root(path: String) -> String:
	for root in PackManifest.ON_DEMAND_ROOTS:
		var prefix: String = root + "/"
		if path.begins_with(prefix) and "/" in path.substr(prefix.length()):
			return prefix + path.substr(prefix.length()).get_slice("/", 0)
	return ""

## The running game's path for a UID text, "" when it has none.
static func registered_path(uid: String) -> String:
	var id := ResourceUID.text_to_id(uid)
	if id == ResourceUID.INVALID_ID or not ResourceUID.has_id(id): return ""
	return ResourceUID.get_id_path(id)

## Whether the running game (its base package, or the project in the editor) has a file.
static func base_has_file(path: String) -> bool:
	return FileAccess.file_exists(path) or ResourceLoader.exists(path) \
		or FileAccess.file_exists(path + ".import") or FileAccess.file_exists(path + ".remap")

# --- binary resources --------------------------------------------------------------------------------------------

## A binary resource (format 5 or 6, as .res/.scn/.mesh, plain RSRC or compressed RSCC) read up to its resource table:
## {type, script_class, external: [[type, path]], external_uids: [uid text or ""], internal: [types], inline: [strings]}
## or {error}.
static func resource_info(data: PackedByteArray) -> Dictionary:
	# Offsets in the resource table count from the file's start (after RSRC) or the decompressed stream's start.
	var stream: PackedByteArray
	var begin := 0
	var magic := data.slice(0, 4).get_string_from_ascii()
	if magic == "RSCC":
		var out = decompressed(data)
		if out is String: return {"error": out}
		stream = out
	elif magic == "RSRC":
		stream = data
		begin = 4
	else:
		return {"error": "not a binary resource"}
	var r := _Reader.new(stream)
	r.at = begin
	var big_endian := r.u32()
	r.u32()  # real_t is 64-bit
	var major := r.u32()
	r.u32()  # minor
	var version := r.u32()
	if r.failed or big_endian != 0 or major != 4 or not version in [5, 6]:
		return {"error": "unsupported binary resource format"}
	var main_type = r.string()
	r.skip(8)  # import md5
	var flags := r.u32()
	r.skip(8)  # uid
	var script_class = r.string() if flags & 8 else ""
	r.skip(4 * 11)
	for i in r.count():
		r.string()  # property names
	var external := []
	var uids := []
	for i in r.count():
		var kind = r.string()
		var path = r.string()
		external.append([str(kind), str(path)])
		var uid := r.u64() if flags & 2 else INVALID_UID
		uids.append("" if uid == INVALID_UID else ResourceUID.id_to_text(uid & 0x7FFFFFFFFFFFFFFF))
	var offsets := []
	for i in r.count():
		r.string()
		offsets.append(r.u64())
	var internal := []
	for offset in offsets:
		r.at = offset
		internal.append(str(r.string()))
	if r.failed: return {"error": r.error if r.error != "" else "truncated binary resource"}
	if not internal.is_empty() and internal[-1] != main_type: return {"error": "binary resource main type mismatch"}
	var start: int = stream.size()
	for o in offsets: start = mini(start, o)
	return {"type": main_type, "script_class": script_class, "external": external, "external_uids": uids,
		"internal": internal, "inline": inline_scripts(stream, start)}

## The stream inside a compressed resource (Godot's FileAccessCompressed: RSCC, mode, block size, total, block sizes),
## or the reason it cannot be read.
static func decompressed(data: PackedByteArray):
	if data.size() < 16: return "truncated compressed resource"
	var mode := data.decode_u32(4)
	var block := data.decode_u32(8)
	var total := data.decode_u32(12)
	if block <= 0: return "malformed compressed resource"
	# FileAccess.CompressionMode: FASTLZ 0, DEFLATE 1, ZSTD 2, GZIP 3; Godot writes ZSTD.
	if not mode in [0, 1, 2, 3]: return "unsupported resource compression mode %d" % mode
	var count: int = total / block + 1
	var at := 16 + 4 * count
	if at > data.size(): return "truncated compressed resource"
	var out := PackedByteArray()
	for i in count:
		var size := data.decode_u32(16 + 4 * i)
		if at + size > data.size(): return "truncated compressed resource"
		var expect: int = mini(block, total - i * block)
		if expect > 0:
			var chunk := data.slice(at, at + size).decompress(expect, mode)
			if chunk.size() != expect: return "corrupt compressed resource"
			out.append_array(chunk)
		at += size
	if out.size() != total: return "corrupt compressed resource"
	return out

## Length-prefixed strings from `start` on that end like a script path (any case) or a script type.
static func inline_scripts(stream: PackedByteArray, start: int) -> Array:
	var found := []
	var hex := stream.hex_encode()
	var at := start * 2
	while true:
		var m := _scripts().search(hex, at)
		if m == null: break
		if m.get_start() % 2:
			at = m.get_start() + 1
			continue
		at = m.get_end()
		var begin: int = m.get_start() / 2
		var end: int = m.get_end() / 2
		for length in range(end - begin, mini(MAX_STRING, end - start - 4) + 1):
			if stream.decode_u32(end - length - 4) == length:
				found.append(stream.slice(end - length, end - 1).get_string_from_utf8())
				break
	return found

static func is_script_type(kind: String) -> bool:
	return kind.ends_with("Script") or kind == "GDExtension"

## What makes a binary resource more than art: an embedded script or shader, or a script other than ALLOWED_SCRIPTS.
static func resource_problems(name: String, info: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	for kind in info.internal:
		if is_script_type(kind) or kind in CODE_TYPES: problems.append("%s: embedded %s" % [name, kind])
	var allowed_script := false
	for ext in info.external:
		var kind: String = ext[0]
		var path: String = ext[1]
		if path in ALLOWED_SCRIPTS:
			allowed_script = true
		elif is_script_type(kind) or _ends_with_any(path.to_lower(), SCRIPT_SUFFIXES):
			problems.append("%s: references script %s" % [name, path])
	if str(info.script_class) != "" and not allowed_script:
		problems.append("%s: script class %s without an allowed script" % [name, info.script_class])
	for s in info.inline:
		if not s in info.internal: problems.append("%s: script reference in property data (%s)" % [name, s])
	return problems

## Build the patterns once on the main thread: inspection runs on worker threads (C-425#26).
static func prepare() -> void:
	_scripts(); _path(); _line(); _scheme()
	PackManifest.prepare()

static func _ends_with_any(text: String, suffixes: Array) -> bool:
	for s in suffixes:
		if text.ends_with(s): return true
	return false

# A script-like string ending in NUL: a script extension in any case, or a script type.
static func _scripts() -> RegEx:
	if _script_strings == null:
		var alternatives := []
		for ext in SCRIPT_SUFFIXES:
			alternatives.append(_hex_of(ext, true))
		for kind in ["Script", "GDExtension"]:
			alternatives.append(_hex_of(kind, false))
		_script_strings = RegEx.create_from_string("(?:%s)00" % "|".join(alternatives))
	return _script_strings

static func _hex_of(s: String, any_case: bool) -> String:
	var out := ""
	for c in s:
		var low := c.to_lower().to_ascii_buffer().hex_encode()
		var up := c.to_upper().to_ascii_buffer().hex_encode()
		out += "(?:%s|%s)" % [low, up] if any_case and low != up else c.to_ascii_buffer().hex_encode()
	return out

static func _path() -> RegEx:
	if _path_pattern == null: _path_pattern = RegEx.create_from_string("\"(res://[^\"]*)\"")
	return _path_pattern

static func _line() -> RegEx:
	if _line_pattern == null: _line_pattern = RegEx.create_from_string("(?m)^([\\w./-]+)=(.*)$")
	return _line_pattern

static func _scheme() -> RegEx:
	if _scheme_pattern == null: _scheme_pattern = RegEx.create_from_string("([A-Za-z][\\w+.-]*)://")
	return _scheme_pattern

## Little-endian reader over a resource stream; a read past the end sets `failed` instead of raising.
class _Reader:
	var data: PackedByteArray
	var at := 0
	var failed := false
	var error := ""

	func _init(p_data: PackedByteArray) -> void:
		data = p_data

	func _ok(size: int) -> bool:
		if failed or at < 0 or size < 0 or at + size > data.size():
			failed = true
			return false
		return true

	func skip(size: int) -> void:
		if _ok(size): at += size

	func u32() -> int:
		if not _ok(4): return 0
		at += 4
		return data.decode_u32(at - 4)

	func u64() -> int:
		if not _ok(8): return 0
		at += 8
		return data.decode_u64(at - 8)

	## Counts are bounded by what is left, so a corrupt count cannot loop for long.
	func count() -> int:
		var n := u32()
		if n > data.size() - at:
			failed = true
			return 0
		return n

	func string():
		var length := u32()
		if length > PackInspector.MAX_STRING or not _ok(length):
			failed = true
			return ""
		at += length
		var s = PackInspector.text(data.slice(at - length, at))
		if s == null:
			failed = true
			error = "control or NUL byte in a resource string"
			return ""
		return s
