class_name PackFixture
extends RefCounted
## Resource pack fixtures for the download module's tests (SEN-C-425): game packs written as
## tools/android/resource_packs.py pck_bytes writes them, manifests in its shape, signed with an RSA key generated in
## memory for this test process only (never written to disk or the repository), and a scripted download server.

const DIR := "user://c425_pack_tests"
const ROOT := "assets/avatar/packs"
const COMMIT := "0123456789abcdef0123456789abcdef01234567"

static var _key: CryptoKey

## A throwaway RSA 3072 key, made once per test process.
static func key() -> CryptoKey:
	if _key == null: _key = Crypto.new().generate_rsa(3072)
	return _key

static func public_pem(k: CryptoKey = null) -> String:
	return (k if k != null else key()).save_to_string(true)

static func sign(data: PackedByteArray, k: CryptoKey = null) -> PackedByteArray:
	return Crypto.new().sign(HashingContext.HASH_SHA256, PackManifest.sha256(data), k if k != null else key())

static func sha(data: PackedByteArray) -> String:
	return PackManifest.sha256(data).hex_encode()

## A unique pack id, so packs mounted by one test never meet another's.
static func new_id(tag: String) -> String:
	return "c425%s%d" % [tag, randi() % 1000000]

## A game pack as Godot 4.7 writes one (format 4, relative file base, 16-byte alignment, the directory last).
static func pck(files: Dictionary) -> PackedByteArray:
	var names := files.keys()
	names.sort()
	var base := 40 + 16 * 4
	base += posmod(-base, 16)
	var data := PackedByteArray()
	var offsets := []
	for name in names:
		data.resize(data.size() + posmod(-data.size(), 16))
		offsets.append(data.size())
		data.append_array(files[name])
	var table := base + data.size()
	table += posmod(-table, 16)
	var directory := PackedByteArray()
	directory.append_array(_u32(names.size()))
	for i in names.size():
		var encoded: PackedByteArray = (names[i] as String).to_utf8_buffer()
		encoded.resize(encoded.size() + posmod(-encoded.size(), 4))
		directory.append_array(_u32(encoded.size()))
		directory.append_array(encoded)
		directory.append_array(_u64(offsets[i]))
		directory.append_array(_u64((files[names[i]] as PackedByteArray).size()))
		var md5 := HashingContext.new()
		md5.start(HashingContext.HASH_MD5)
		md5.update(files[names[i]])
		directory.append_array(md5.finish())
		directory.append_array(_u32(0))
	var blob := "GDPC".to_ascii_buffer()
	for v in [4, 4, 7, 2, PackInspector.PACK_REL_FILEBASE]: blob.append_array(_u32(v))
	blob.append_array(_u64(base))
	blob.append_array(_u64(table))
	blob.resize(base)
	blob.append_array(data)
	blob.resize(table)
	blob.append_array(directory)
	return blob

static func _u32(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, v)
	return b

static func _u64(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(8)
	b.encode_u64(0, v)
	return b

## A binary resource saved by Godot itself (ResourceSaver), as bytes.
static func saved(resource: Resource, compress := false) -> PackedByteArray:
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := DIR.path_join("saved_%d.res" % randi())
	var err := ResourceSaver.save(resource, path, ResourceSaver.FLAG_COMPRESS if compress else 0)
	assert(err == OK)
	var bytes := FileAccess.get_file_as_bytes(path)
	DirAccess.remove_absolute(path)
	return bytes

static func material(color := Color(0.2, 0.6, 0.3)) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m

## Art only: a material, a part list and an imported texture (its .import and compressed texture).
static func art_files(directory: String, compress := false) -> Dictionary:
	var tag := directory.get_file()
	var ctex := ".godot/imported/T_%s.png-0123.etc2.ctex" % tag
	var ctex_bytes := "GST2".to_ascii_buffer()
	ctex_bytes.resize(16)
	return {
		directory + "/parts/cloth.res": saved(material(), compress),
		directory + "/parts_manifest.json": JSON.stringify({"pack": tag}).to_utf8_buffer(),
		directory + "/source/T.png.import": ("[remap]\n\nimporter=\"texture\"\npath.etc2=\"res://%s\"\n" % ctex).to_utf8_buffer(),
		ctex: ctex_bytes,
	}

## {entry: manifest pack entry, blob: pack bytes} for an id and its files.
static func pack(id: String, files: Dictionary, uids := {}) -> Dictionary:
	var blob := pck(files)
	var digest := sha(blob)
	var listed := []
	var names := files.keys()
	names.sort()
	for name in names:
		listed.append({"path": name, "bytes": (files[name] as PackedByteArray).size(), "sha256": sha(files[name])})
	return {"blob": blob, "entry": {"id": id, "directory": "%s/%s" % [ROOT, id], "file": "%s-%s.pck" % [id, digest.substr(0, 12)],
		"bytes": blob.size(), "sha256": digest, "uids": uids, "files": listed}}

static func manifest_bytes(entries: Array, version := 1, extra := {}) -> PackedByteArray:
	var m := {"format": 1, "engine": "4.7.2", "platform": "android", "content_version": version,
		"source_commit": COMMIT, "packs": entries}
	m.merge(extra, true)
	return (JSON.stringify(m, " ", true) + "\n").to_utf8_buffer()

static func config(root: String, base := "https://packs.test/farm/packs") -> PackConfig:
	var c := PackConfig.new()
	c.root = root
	c.base_url = base
	c.public_key_pem = public_pem()
	c.platform = "android"
	return c

static func clear(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path): return
	for d in DirAccess.get_directories_at(path): clear(path.path_join(d))
	for f in DirAccess.get_files_at(path): DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


## A download host serving files by URL, honouring Range, scripted to drop connections or be offline.
class Server:
	var files: Dictionary = {}
	## Bytes to send before dropping the connection, one entry per coming request (-1: no drop).
	var drops: Array = []
	var offline := false
	var honour_range := true
	var chunk := 1000
	## Wait a frame before each chunk, as a real download does.
	var yield_frames := false
	var requests: Array = []

	func serve(url: String, data: PackedByteArray) -> void:
		files[url] = data

	## Publish as the download host lays it out (SEN-C-426, C-425#15): the signed manifest and its signature under
	## manifests/<version>/, latest.json pointing at them, and the packs it lists.
	func publish(base: String, packs: Array, version := 1, k: CryptoKey = null) -> PackedByteArray:
		var data := PackFixture.manifest_bytes(packs.map(func(p): return p.entry), version)
		serve("%s/manifests/%d/manifest.json" % [base, version], data)
		serve("%s/manifests/%d/manifest.json.sig" % [base, version], PackFixture.sign(data, k))
		point(base, version)
		for p in packs:
			serve(base + "/" + p.entry.file, p.blob)
		return data

	## latest.json naming version's manifest (or other paths, for tests of a bad pointer).
	func point(base: String, version: int, manifest := "", signature := "") -> void:
		var m := manifest if manifest != "" else "manifests/%d/manifest.json" % version
		var s := signature if signature != "" else m + ".sig"
		serve(base + "/latest.json", JSON.stringify({"content_version": version, "manifest": m, "signature": s}).to_utf8_buffer())

	func pack_requests() -> Array:
		return requests.filter(func(r): return (r.url as String).ends_with(".pck"))

	func transport() -> Callable:
		return func(url: String, offset: int, on_response: Callable, on_chunk: Callable) -> Dictionary:
			requests.append({"url": url, "offset": offset})
			if offline: return {"ok": false, "status": 0, "error": "offline"}
			if not files.has(url):
				on_response.call(404, -1)
				return {"ok": true, "status": 404, "error": ""}
			var data: PackedByteArray = files[url]
			var status := 200
			var start := 0
			if offset > 0 and honour_range:
				if offset >= data.size():
					on_response.call(416, -1)
					return {"ok": true, "status": 416, "error": ""}
				status = 206
				start = offset
			if not on_response.call(status, start if status == 206 else -1):
				return {"ok": true, "status": status, "error": "", "aborted": true}
			var drop: int = drops.pop_front() if not drops.is_empty() else -1
			var at := start
			while at < data.size():
				if drop >= 0 and at - start >= drop: return {"ok": false, "status": status, "error": "connection dropped"}
				if yield_frames: await (Engine.get_main_loop() as SceneTree).process_frame
				var n := mini(chunk, data.size() - at)
				if drop >= 0: n = mini(n, start + drop - at)
				if not on_chunk.call(data.slice(at, at + n)):
					return {"ok": false, "status": status, "error": "aborted", "aborted": true}
				at += n
			return {"ok": true, "status": status, "error": ""}
