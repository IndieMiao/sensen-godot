class_name PackManifest
extends RefCounted
## The signed resource pack manifest (SEN-C-425), as tools/android/resource_packs.py writes it (SEN-C-424 §1):
## `manifest.json` signed into `manifest.json.sig` (RSA, PKCS#1 v1.5 over SHA-256).
## parse() checks the signature first, then every field the client relies on; anything unexpected refuses the whole
## manifest. A manifest whose content_version is below `floor` (the highest one accepted before, or the app's
## minimum) is refused as stale, so an old signed manifest cannot be replayed to roll content back.

const FORMAT := 1
const ENGINE := "4.7.2"
## tools/android/dynamic_farm_export.py ON_DEMAND (test_resource_packs keeps the two in step): a pack is one direct
## subdirectory of one of these, named as its id.
const ON_DEMAND_ROOTS := ["assets/avatar/packs"]
const MAX_MANIFEST_BYTES := 8 * 1024 * 1024
const MAX_SIGNATURE_BYTES := 4096
const MAX_LATEST_BYTES := 4096

static var _id_pattern: RegEx
static var _hex_pattern: RegEx
static var _commit_pattern: RegEx
static var _relative_pattern: RegEx

## {ok: true, manifest, packs: {id: pack}, content_version} or {ok: false, code, error}.
## Codes: BAD_SIGNATURE, BAD_MANIFEST, STALE_MANIFEST.
static func parse(data: PackedByteArray, signature: PackedByteArray, public_pem: String, platform: String,
		floor := 1) -> Dictionary:
	if data.is_empty() or data.size() > MAX_MANIFEST_BYTES:
		return fail("BAD_MANIFEST", "manifest size %d" % data.size())
	if not verify_signature(data, signature, public_pem):
		return fail("BAD_SIGNATURE", "manifest signature does not verify")
	var json := JSON.new()
	if json.parse(data.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return fail("BAD_MANIFEST", "not a JSON object")
	var m: Dictionary = json.data
	if _int(m.get("format")) != FORMAT: return fail("BAD_MANIFEST", "unknown manifest format")
	if str(m.get("engine", "")) != ENGINE: return fail("BAD_MANIFEST", "packs built for another engine version")
	if str(m.get("platform", "")) != platform: return fail("BAD_MANIFEST", "packs built for another platform")
	var version := _int(m.get("content_version"))
	if version < 1: return fail("BAD_MANIFEST", "content_version must be a positive integer")
	if version < floor:
		return fail("STALE_MANIFEST", "content_version %d is older than %d" % [version, floor])
	if not m.get("source_commit") is String or not _matches(_commit(), m.source_commit):
		return fail("BAD_MANIFEST", "expected the full source commit")
	if not m.get("packs") is Array: return fail("BAD_MANIFEST", "packs must be a list")
	var packs := {}
	var files := {}
	for entry in m.packs:
		var problem := check_pack(entry)
		if problem != "": return fail("BAD_MANIFEST", problem)
		if packs.has(entry.id) or files.has(entry.file):
			return fail("BAD_MANIFEST", "pack %s listed twice" % entry.id)
		entry.bytes = _int(entry.bytes)
		for f in entry.files:
			f.bytes = _int(f.bytes)
		packs[entry.id] = entry
		files[entry.file] = true
	return {"ok": true, "manifest": m, "packs": packs, "content_version": version}

## latest.json, the download host's pointer to the current manifest (SEN-C-426): not signed, so it is trusted for
## nothing but where to look; the manifest it names must verify, carry the same content_version and not be older.
## {ok, content_version, manifest, signature} or {ok: false, code: BAD_MANIFEST, error}.
static func parse_latest(data: PackedByteArray) -> Dictionary:
	if data.is_empty() or data.size() > MAX_LATEST_BYTES: return fail("BAD_MANIFEST", "latest.json size %d" % data.size())
	var json := JSON.new()
	if json.parse(data.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return fail("BAD_MANIFEST", "latest.json is not a JSON object")
	var l: Dictionary = json.data
	var version := _int(l.get("content_version"))
	if version < 1: return fail("BAD_MANIFEST", "latest.json content_version must be a positive integer")
	for key in ["manifest", "signature"]:
		if not l.get(key) is String or not relative_path_ok(l[key]):
			return fail("BAD_MANIFEST", "latest.json %s must be a plain relative path" % key)
	return {"ok": true, "content_version": version, "manifest": l.manifest, "signature": l.signature}

## A plain path under the download base: letters, digits, `._-/`, no empty, `.` or `..` part (so no scheme, host,
## absolute path or way out of the base).
static func relative_path_ok(path: String) -> bool:
	if path.is_empty() or path.length() > 256 or not _matches(_relative(), path): return false
	for part in path.split("/"):
		if part in ["", ".", ".."]: return false
	return true

static func fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error}

static func verify_signature(data: PackedByteArray, signature: PackedByteArray, public_pem: String) -> bool:
	if signature.is_empty() or signature.size() > MAX_SIGNATURE_BYTES: return false
	var key := CryptoKey.new()
	if key.load_from_string(public_pem, true) != OK: return false
	return Crypto.new().verify(HashingContext.HASH_SHA256, sha256(data), signature, key)

static func sha256(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

## "" when a manifest pack entry is well formed, else why not.
static func check_pack(entry) -> String:
	if not entry is Dictionary: return "a pack entry is not an object"
	var id = entry.get("id")
	if not id is String or not _matches(_id(), id): return "unexpected pack id %s" % str(id)
	var directory = entry.get("directory")
	if not directory is String or directory.get_file() != id or not directory.get_base_dir() in ON_DEMAND_ROOTS:
		return "%s: directory %s is not an on-demand directory named %s" % [id, str(directory), id]
	var digest = entry.get("sha256")
	if not digest is String or not _matches(_hex(), digest): return "%s: bad sha256" % id
	if str(entry.get("file", "")) != "%s-%s.pck" % [id, digest.substr(0, 12)]: return "%s: unexpected pack file name" % id
	if _int(entry.get("bytes")) < 1: return "%s: bad size" % id
	var prefix := "res://%s/" % directory
	var uids = entry.get("uids")
	if not uids is Dictionary: return "%s: uids must be an object" % id
	for uid in uids:
		if not uid is String or not uid.begins_with("uid://") or ResourceUID.text_to_id(uid) == ResourceUID.INVALID_ID:
			return "%s: bad uid %s" % [id, str(uid)]
		if not _in_pack(uids[uid], prefix): return "%s: a uid names a file outside the pack" % id
	var files = entry.get("files")
	if not files is Array or files.is_empty(): return "%s: files must be a non-empty list" % id
	var seen := {}
	for f in files:
		if not f is Dictionary or not f.get("path") is String or seen.has(f.path): return "%s: bad file entry" % id
		if _int(f.get("bytes")) < 0 or not f.get("sha256") is String or not _matches(_hex(), f.sha256):
			return "%s: bad file entry %s" % [id, f.path]
		seen[f.path] = true
	var warm = entry.get("warm", [])
	if not warm is Array: return "%s: warm must be a list" % id
	for path in warm:
		if not _in_pack(path, prefix): return "%s: warm names a file outside the pack" % id
	return ""

## A res:// path inside the pack directory: the prefix, then a plain relative path (no empty, `.` or `..` part, so
## `res://<pack>/../../modules/x` cannot point back into the base game, C-425#26).
static func _in_pack(path, prefix: String) -> bool:
	return path is String and (path as String).begins_with(prefix) \
		and PackInspector.entry_name_ok((path as String).trim_prefix("res://"))

## Build the patterns once on the main thread (inspection runs on worker threads, C-425#26).
static func prepare() -> void:
	_id(); _hex(); _commit(); _relative()

## A JSON number that is a whole number, as an int; -1 otherwise.
static func _int(value) -> int:
	if value is int: return value
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 9.0e15: return int(value)
	return -1

static func _matches(re: RegEx, text: String) -> bool:
	var m := re.search(text)
	return m != null and m.get_start() == 0 and m.get_end() == text.length()

static func _id() -> RegEx:
	if _id_pattern == null: _id_pattern = RegEx.create_from_string("^[a-z0-9][a-z0-9_-]{0,63}$")
	return _id_pattern

static func _hex() -> RegEx:
	if _hex_pattern == null: _hex_pattern = RegEx.create_from_string("^[0-9a-f]{64}$")
	return _hex_pattern

static func _relative() -> RegEx:
	if _relative_pattern == null: _relative_pattern = RegEx.create_from_string("^[A-Za-z0-9._/-]+$")
	return _relative_pattern

static func _commit() -> RegEx:
	if _commit_pattern == null: _commit_pattern = RegEx.create_from_string("^[0-9a-f]{40}$")
	return _commit_pattern
