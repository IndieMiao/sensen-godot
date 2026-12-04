extends Node
## On-demand resource packs (autoload `Packs`, SEN-C-425; owner's SEN-C-416, plan SEN-C-419 §2.2).
##
## Fetches the signed pack manifest, downloads packs one at a time (resuming, with retries), checks each before it is
## mounted (PackInspector: exactly the signed files, art only, no clash with the base game's files or UIDs), mounts
## with ProjectSettings.load_resource_pack(path, false) (a pack only adds files), registers the pack's UIDs, keeps the
## cache under its limit and warms each newly mounted pack's listed appearances on idle frames.
##
## Interface only: nothing here shows anything to the player. Callers (SEN-C-427) decide what to show meanwhile.
##   await Packs.ensure_pack(id) -> {ok: true} or {ok: false, code, error}
##     codes: NEEDS_CONFIRMATION (pack over the ask size, Q-686: ask the player, then approve(id)), DISABLED (not set
##     up: test and tool processes), UNKNOWN_PACK,
##     NO_MANIFEST, NETWORK, HTTP_<status>, BAD_HASH, BAD_PACK, NO_SPACE, CACHE_FULL, WRITE_FAILED, MOUNT_FAILED
##   Packs.approve(id) / Packs.decline(id): the player's answer to confirmation_needed.
##   Packs.set_pinned(ids): packs the cache keeps (the home farm's, the current space's).
## Nothing goes on the network at startup: the cached manifest is loaded (and stale files removed); a fresh manifest
## is fetched with refresh_manifest() or by the first ensure_pack(). Test and tool processes do nothing at all.

signal manifest_changed(content_version: int)
signal pack_state_changed(id: String, state: String)
## A pack larger than the configured size waits for the player (Q-686). Answer with approve(id) or decline(id).
signal confirmation_needed(id: String, bytes: int)
signal pack_ready(id: String)
signal pack_failed(id: String, code: String)
signal _finished(id: String, result: Dictionary)
signal _slot_free
signal _refreshed(result: Dictionary)

const STATE_FILE := "state.json"
const SIGNATURE_SUFFIX := ".sig"
const TMP_DIR := ".tmp"
const WARM_DIR := "warm"
const MAX_SIGNATURE_BYTES := 4096
## Frames between two warmed appearances.
const WARM_GAP := 4

var config: PackConfig
var transport: Callable
## Callable(seconds) awaited between retries (a scene tree timer by default).
var wait: Callable
var space_left: Callable
## Callable(pack: Dictionary) -> void, run after a pack is first mounted (default: _warm_pack).
var warmer: Callable
## Inspect a pack on a worker thread (off for tests that want it synchronous).
var threaded_inspection := true

## The accepted manifest and its packs by id; empty until one is accepted.
var manifest: Dictionary = {}
var packs: Dictionary = {}
var content_version := 0
## id -> pack file mounted in this process (Godot cannot unmount: these files stay until the next start).
var mounted: Dictionary = {}
var pinned: Dictionary = {}
var _approved: Dictionary = {}
var _states: Dictionary = {}
var _inflight: Dictionary = {}
var _queue: Array[String] = []
var _refreshing := false
## Pack files being downloaded, checked or mounted: the cache never removes these (C-425#26).
var _busy_files: Dictionary = {}
var _store: Dictionary = {"content_version": 0, "last_used": {}}

func _ready() -> void:
	if _offline_process(): return
	setup(PackConfig.from_project(), PackHttp.transport(self))

static func _offline_process() -> bool:
	if DisplayServer.get_name() == "headless": return true
	for a in OS.get_cmdline_args():
		if str(a).to_lower().contains("gdunit"): return true
	return false

## (Re)configure: a fresh state read from config.root, the cached manifest loaded and stale files removed.
func setup(p_config: PackConfig, p_transport: Callable, p_wait := Callable(), p_space_left := Callable()) -> void:
	PackInspector.prepare()
	config = p_config
	transport = p_transport
	wait = p_wait if p_wait.is_valid() else _timer_wait
	space_left = p_space_left
	if not warmer.is_valid(): warmer = _warm_pack
	manifest = {}
	packs = {}
	content_version = 0
	mounted = {}
	_approved = {}
	_states = {}
	DirAccess.make_dir_recursive_absolute(config.root.path_join(TMP_DIR))
	DirAccess.make_dir_recursive_absolute(config.root.path_join(WARM_DIR))
	_store = _load_store()
	_load_cached_manifest()
	prune()

func _timer_wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

func state(id: String) -> String:
	if mounted.has(id): return "mounted"
	return _states.get(id, "absent")

func is_mounted(id: String) -> bool:
	return mounted.has(id)

func set_pinned(ids: Array) -> void:
	pinned = {}
	for id in ids: pinned[str(id)] = true

# --- manifest ----------------------------------------------------------------------------------------------------

## Fetch and accept the current manifest. On failure the cached one (if any) stays in use.
## {ok, content_version} or {ok: false, code, error}; STALE_MANIFEST when the server's is older than one accepted.
func refresh_manifest() -> Dictionary:
	if config == null: return _disabled()
	if _refreshing: return await _refreshed
	_refreshing = true
	var result := await _refresh_manifest()
	_refreshing = false
	_refreshed.emit(result)
	return result

## latest.json names the current manifest (SEN-C-426); the same version as the one in use is not fetched again.
func _refresh_manifest() -> Dictionary:
	var pointer := await _fetch_small(config.latest_url(), PackManifest.MAX_LATEST_BYTES)
	if not pointer.ok: return pointer
	var latest := PackManifest.parse_latest(pointer.bytes)
	if not latest.ok: return latest
	if latest.content_version < _floor():
		return _fail("STALE_MANIFEST", "latest.json names content_version %d, older than %d" % [latest.content_version, _floor()])
	if latest.content_version == content_version and not packs.is_empty():
		return {"ok": true, "content_version": content_version, "unchanged": true}
	var data := await _fetch_small(config.url(latest.manifest), PackManifest.MAX_MANIFEST_BYTES)
	if not data.ok: return data
	var sig := await _fetch_small(config.url(latest.signature), MAX_SIGNATURE_BYTES)
	if not sig.ok: return sig
	var parsed := PackManifest.parse(data.bytes, sig.bytes, config.public_key_pem, config.platform, _floor())
	if not parsed.ok: return parsed
	if parsed.content_version != latest.content_version:
		return _fail("BAD_MANIFEST", "latest.json names content_version %d, the manifest is %d" % [
			latest.content_version, parsed.content_version])
	if not (_write_atomic(_manifest_path(), data.bytes) and _write_atomic(_manifest_path() + SIGNATURE_SUFFIX, sig.bytes)):
		return {"ok": false, "code": "WRITE_FAILED", "error": "could not keep the manifest"}
	_accept(parsed)
	return {"ok": true, "content_version": content_version}

## The lowest content version still acceptable: no going back below one accepted before (replayed old manifests).
func _floor() -> int:
	return maxi(config.min_content_version, int(_store.content_version))

func _accept(parsed: Dictionary) -> void:
	manifest = parsed.manifest
	packs = parsed.packs
	content_version = parsed.content_version
	if content_version > int(_store.content_version):
		_store.content_version = content_version
		_save_store()
	prune()
	manifest_changed.emit(content_version)

func _load_cached_manifest() -> void:
	var path := _manifest_path()
	if not FileAccess.file_exists(path): return
	var parsed := PackManifest.parse(FileAccess.get_file_as_bytes(path),
		FileAccess.get_file_as_bytes(path + SIGNATURE_SUFFIX), config.public_key_pem, config.platform, _floor())
	if not parsed.ok:
		DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(path + SIGNATURE_SUFFIX)
		return
	manifest = parsed.manifest
	packs = parsed.packs
	content_version = parsed.content_version

## A small file (manifest, signature) in memory, retried like a pack. {ok, bytes} or {ok: false, code, error}.
func _fetch_small(url: String, limit: int) -> Dictionary:
	var attempt := 0
	while true:
		var got := {"bytes": PackedByteArray(), "code": ""}
		var on_response := func(status: int, _start: int) -> bool:
			if status != 200:
				got.code = "HTTP_%d" % status
				return false
			return true
		var on_chunk := func(chunk: PackedByteArray) -> bool:
			if got.bytes.size() + chunk.size() > limit:
				got.code = "BAD_MANIFEST"
				return false
			got.bytes.append_array(chunk)
			return true
		var r: Dictionary = await transport.call(url, 0, on_response, on_chunk)
		var code: String = got.code if got.code != "" else ("" if r.get("ok", false) else "NETWORK")
		if code == "": return {"ok": true, "bytes": got.bytes}
		if code == "BAD_MANIFEST" or code.begins_with("HTTP_4") or attempt >= config.retry_delays.size():
			return {"ok": false, "code": code, "error": "%s: %s" % [url.get_file(), r.get("error", code)]}
		await wait.call(float(config.retry_delays[attempt]))
		attempt += 1
	return {}

# --- packs -------------------------------------------------------------------------------------------------------

## Make a pack available: download it if needed (queued, one at a time), check it and mount it.
## Concurrent calls for the same pack share one result. approved: the player agreed to a large download.
func ensure_pack(id: String, approved := false) -> Dictionary:
	if config == null: return _disabled()
	if mounted.has(id): return {"ok": true}
	if approved: _approved[id] = true
	if _inflight.has(id):
		while true:
			var args: Array = await _finished
			if args[0] == id: return args[1]
	_inflight[id] = true
	var result := await _ensure(id)
	_inflight.erase(id)
	if result.ok:
		pack_ready.emit(id)
	elif result.code != "NEEDS_CONFIRMATION":
		_set_state(id, "failed")
		pack_failed.emit(id, result.code)
	_finished.emit(id, result)
	return result

func approve(id: String) -> Dictionary:
	return await ensure_pack(id, true)

func decline(id: String) -> void:
	_approved.erase(id)
	if _states.get(id, "") == "awaiting_confirmation": _set_state(id, "absent")

func _ensure(id: String) -> Dictionary:
	if packs.is_empty():
		var refreshed := await refresh_manifest()
		if packs.is_empty():
			return _fail("NO_MANIFEST" if refreshed.ok else refreshed.code, refreshed.get("error", "no manifest"))
	if not packs.has(id): return _fail("UNKNOWN_PACK", "%s is not in the manifest" % id)
	var pack: Dictionary = packs[id]
	_busy_files[pack.file] = true
	var result := await _fetch_and_mount(pack)
	_busy_files.erase(pack.file)
	return result

func _fetch_and_mount(pack: Dictionary) -> Dictionary:
	var id: String = pack.id
	var final := config.root.path_join(pack.file)
	if not FileAccess.file_exists(final):
		if int(pack.bytes) > config.ask_above_bytes and not _approved.has(id):
			_set_state(id, "awaiting_confirmation")
			confirmation_needed.emit(id, int(pack.bytes))
			return _fail("NEEDS_CONFIRMATION", "%s is %d bytes" % [id, pack.bytes])
		_set_state(id, "queued")
		_queue.append(id)
		while _queue[0] != id:
			await _slot_free
		_set_state(id, "downloading")
		var result := await _download(pack)
		_queue.pop_front()
		_slot_free.emit()
		if not result.ok: return result
	return await _mount(pack)

func _download(pack: Dictionary) -> Dictionary:
	var part := config.root.path_join(TMP_DIR).path_join(pack.file + ".part")
	var final := config.root.path_join(pack.file)
	var room := make_room(int(pack.bytes) - PackDownloader.file_size(part), pack.id)
	if not room: return _fail("CACHE_FULL", "the pack cache cannot make room for %s" % pack.id)
	var d := PackDownloader.new(transport, wait, space_left)
	d.retry_delays = config.retry_delays
	d.space_reserve_bytes = config.space_reserve_bytes
	# pack.file is <id>-<sha256 12>.pck (PackManifest.check_pack): a plain name, inside the cache and the base URL.
	return await d.fetch_file(config.url(pack.file), part, final, int(pack.bytes), str(pack.sha256))

func _mount(pack: Dictionary) -> Dictionary:
	var final := config.root.path_join(pack.file)
	var problems: PackedStringArray
	if threaded_inspection:
		var box := {"problems": PackedStringArray()}
		var task := WorkerThreadPool.add_task(func(): box.problems = inspect_file(final, pack))
		while not WorkerThreadPool.is_task_completed(task):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(task)
		problems = box.problems
	else:
		problems = inspect_file(final, pack)
	if not problems.is_empty():
		DirAccess.remove_absolute(final)
		push_warning("Packs: refusing %s: %s" % [pack.file, "; ".join(problems.slice(0, 5))])
		return _fail("BAD_PACK", "; ".join(problems))
	if not ProjectSettings.load_resource_pack(ProjectSettings.globalize_path(final), false):
		return _fail("MOUNT_FAILED", "could not mount %s" % pack.file)
	# With replace_files=false the pack's own UID cache is not read: register the manifest's (SEN-C-424 §2).
	for uid in pack.uids:
		var uid_id := ResourceUID.text_to_id(uid)
		if not ResourceUID.has_id(uid_id): ResourceUID.add_id(uid_id, str(pack.uids[uid]))
	mounted[pack.id] = pack.file
	_touch(pack.file)
	_set_state(pack.id, "mounted")
	if warmer.is_valid(): warmer.call(pack)
	return {"ok": true}

## Why a pack file on disk must not be mounted (empty when it may): re-read and checked at every mount, so a cached
## file changed since it was downloaded is refused too.
static func inspect_file(path: String, pack: Dictionary) -> PackedStringArray:
	if not FileAccess.file_exists(path): return PackedStringArray(["%s is missing" % path.get_file()])
	return PackInspector.inspect(FileAccess.get_file_as_bytes(path), pack)

# --- cache -------------------------------------------------------------------------------------------------------

## Bytes the cache holds (whole packs and partial downloads).
func cache_bytes() -> int:
	var total := 0
	for name in DirAccess.get_files_at(config.root):
		if name.ends_with(".pck"): total += PackDownloader.file_size(config.root.path_join(name))
	for name in DirAccess.get_files_at(config.root.path_join(TMP_DIR)):
		total += PackDownloader.file_size(config.root.path_join(TMP_DIR).path_join(name))
	return total

## Room for `needed` more bytes under the cache limit, deleting least recently used packs that are not mounted, pinned
## or `keep`. False when that is not enough (nothing is deleted then).
func make_room(needed: int, keep := "") -> bool:
	var excess := cache_bytes() + needed - config.cache_limit_bytes
	if excess <= 0: return true
	var protected := _busy_files.duplicate()
	for id in mounted: protected[mounted[id]] = true
	for id in pinned.keys() + [keep]:
		if packs.has(id): protected[packs[id].file] = true
	var candidates := []
	for name in DirAccess.get_files_at(config.root):
		if name.ends_with(".pck") and not protected.has(name):
			candidates.append([float(_store.last_used.get(name, 0.0)), name])
	candidates.sort()
	var freeable := 0
	var chosen := []
	for c in candidates:
		if freeable >= excess: break
		freeable += PackDownloader.file_size(config.root.path_join(c[1]))
		chosen.append(c[1])
	if freeable < excess: return false
	for name in chosen:
		_remove_pack_file(name)
	_save_store()
	return true

## Remove files the accepted manifest no longer lists (after an app or content update), partial downloads of them
## and their warm marks. Mounted files stay until the next start. Without a manifest nothing is removed.
func prune() -> void:
	if packs.is_empty(): return
	var listed := _busy_files.duplicate()
	for id in packs: listed[packs[id].file] = true
	for id in mounted: listed[mounted[id]] = true
	for name in DirAccess.get_files_at(config.root):
		if name.ends_with(".pck") and not listed.has(name): _remove_pack_file(name)
	var tmp := config.root.path_join(TMP_DIR)
	for name in DirAccess.get_files_at(tmp):
		if not (name.ends_with(".part") and listed.has(name.trim_suffix(".part"))):
			DirAccess.remove_absolute(tmp.path_join(name))
	var warm := config.root.path_join(WARM_DIR)
	for name in DirAccess.get_files_at(warm):
		if not listed.has(name.trim_suffix(".txt")): DirAccess.remove_absolute(warm.path_join(name))
	_save_store()

func _remove_pack_file(name: String) -> void:
	DirAccess.remove_absolute(config.root.path_join(name))
	DirAccess.remove_absolute(config.root.path_join(WARM_DIR).path_join(name + ".txt"))
	_store.last_used.erase(name)

func _touch(file: String) -> void:
	_store.last_used[file] = Time.get_unix_time_from_system()
	_save_store()

# --- warm-up -----------------------------------------------------------------------------------------------------

## The pack's first appearances (manifest `warm`: res:// paths in the pack) drawn unseen once, on idle frames, so their
## pipelines are built before the player sees them (plan SEN-C-419 §2.2; the base game's warm-ups are untouched).
## One mark per pack file, renderer and driver.
func _warm_pack(pack: Dictionary) -> void:
	var paths: Array = pack.get("warm", [])
	if paths.is_empty() or not is_inside_tree(): return
	var mark := config.root.path_join(WARM_DIR).path_join(pack.file + ".txt")
	var key := warm_key()
	if FileAccess.file_exists(mark) and FileAccess.get_file_as_string(mark) == key: return
	var view := SubViewport.new()
	view.size = Vector2i(64, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var camera := Camera3D.new()
	camera.position = Vector3(0, 0, 3)
	view.add_child(camera)
	add_child(view)
	for path in paths:
		for i in WARM_GAP: await get_tree().process_frame
		var res := load(path)
		var node: Node3D = null
		if res is PackedScene:
			var inst := (res as PackedScene).instantiate()
			if inst is Node3D: node = inst
			elif inst != null: inst.free()
		elif res is Mesh:
			var mi := MeshInstance3D.new()
			mi.mesh = res
			node = mi
		if node != null:
			view.add_child(node)
			await get_tree().process_frame
			await get_tree().process_frame
			node.queue_free()
	view.queue_free()
	DirAccess.make_dir_recursive_absolute(mark.get_base_dir())
	_write_atomic(mark, key.to_utf8_buffer())

static func warm_key() -> String:
	return "%s|%s|%s|%s" % [Engine.get_version_info().string, RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_api_version()]

# --- files -------------------------------------------------------------------------------------------------------

func _manifest_path() -> String:
	return config.root.path_join("manifest.json")

func _load_store() -> Dictionary:
	var store := {"content_version": 0, "last_used": {}}
	var path := config.root.path_join(STATE_FILE)
	if FileAccess.file_exists(path):
		var data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if data is Dictionary:
			store.content_version = maxi(0, int(data.get("content_version", 0)))
			if data.get("last_used") is Dictionary: store.last_used = data.last_used
	return store

func _save_store() -> void:
	_write_atomic(config.root.path_join(STATE_FILE), JSON.stringify(_store).to_utf8_buffer())

static func _write_atomic(path: String, data: PackedByteArray) -> bool:
	var tmp := path + ".new"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null: return false
	var ok := f.store_buffer(data)
	f.close()
	if not ok:
		DirAccess.remove_absolute(tmp)
		return false
	DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp, path) == OK

func _set_state(id: String, value: String) -> void:
	if _states.get(id, "") == value: return
	_states[id] = value
	pack_state_changed.emit(id, value)

static func _fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error}

## Not set up: a test or tool process, where the autoload does nothing (C-425#25).
static func _disabled() -> Dictionary:
	return _fail("DISABLED", "the pack service is not set up in this process")
