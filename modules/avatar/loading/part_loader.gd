class_name PartLoader
extends Node

signal load_finished(request_id: int, part_id: String, resource: Resource)
signal load_failed(request_id: int, part_id: String, err: int)
## An on-demand pack fetch() asked for is mounted: its parts load now (SEN-C-427).
signal pack_ready(pack: String)
## It could not be mounted (Packs' code: NETWORK, NO_SPACE, NEEDS_CONFIRMATION …); asking again tries again.
signal pack_failed(pack: String, code: String)

var catalog: PartCatalog
var cache: PartCache
var content_repo: ContentRepo = ContentRepo.new()

var _next_id := 1
var _by_path: Dictionary = {}   # res_path -> {waiters: Array[{rid: int, part_id: String}]}
var _cancelled: Dictionary = {} # request_id -> true
var _fetching: Dictionary = {}  # pack -> true while fetch() waits for it
## pack -> the manifest version it was mounted without a waited-for part's file under (MISSING, SEN-C-430#7): asked for
## again only once the manifest changes, not on every retry.
var _missing: Dictionary = {}

## Whether the part's art is here to load: an on-demand pack's part only once its pack is mounted. An unknown id is
## "available" (its request fails as before).
func is_available(part_id: String) -> bool:
	var meta = catalog.part(part_id) if catalog else null
	return meta == null or content_repo.is_available(meta)

## Download and mount the pack of an on-demand part not here yet; pack_ready or pack_failed tells when it is done
## (pack_ready on the next frame when the part is here already: a caller still waiting for it goes on). A pack already
## being fetched is not asked for twice, nor one mounted without a waited-for part's file until the manifest changes.
func fetch(part_id: String) -> void:
	var meta = catalog.part(part_id) if catalog else null
	if meta == null or _fetching.has(meta.pack): return
	if content_repo.is_available(meta):
		pack_ready.emit.call_deferred(meta.pack)
		return
	var pack: String = meta.pack
	if _missing.has(pack) and _missing[pack] == content_repo.manifest_version(): return
	_missing.erase(pack)
	_fetching[pack] = true
	var result: Dictionary = await content_repo.fetch(pack)
	_fetching.erase(pack)
	if result.get("ok", false) and content_repo.is_available(meta):
		pack_ready.emit(pack)
	elif result.get("ok", false):   # mounted without this part's file: the manifest's pack is not the one the index knows
		_missing[pack] = content_repo.manifest_version()
		pack_failed.emit(pack, "MISSING")
	else:
		pack_failed.emit(pack, str(result.get("code", "NETWORK")))

func fetching(pack: String) -> bool:
	return _fetching.has(pack)

func request_part(part_id: String) -> int:
	var rid := _next_id
	_next_id += 1
	var meta = catalog.part(part_id) if catalog else null
	if meta == null:
		call_deferred("_fail", rid, part_id, ERR_DOES_NOT_EXIST)
		return rid
	if not content_repo.is_available(meta):
		call_deferred("_fail", rid, part_id, ERR_UNAVAILABLE)
		return rid
	if cache:
		var hit := cache.get_part(part_id)
		if hit != null:
			call_deferred("_deliver", rid, part_id, hit)
			return rid
	if _by_path.has(meta.res_path):
		_by_path[meta.res_path].waiters.append({"rid": rid, "part_id": part_id})
		return rid
	if AppRouter.sync_loads:   # Compatibility: threaded loads never finished there (0.3.3 h1); loaded here, delivered as one
		var res := load(meta.res_path)
		if res == null:
			call_deferred("_fail", rid, part_id, ERR_CANT_ACQUIRE_RESOURCE)
			return rid
		if cache: cache.put(part_id, res, PartCache.estimate_resource_bytes(meta.res_path))
		call_deferred("_deliver", rid, part_id, res)
		return rid
	var err := ResourceLoader.load_threaded_request(meta.res_path)
	if err != OK:
		call_deferred("_fail", rid, part_id, err)
		return rid
	_by_path[meta.res_path] = {"waiters": [{"rid": rid, "part_id": part_id}]}
	set_process(true)
	return rid

## Whether `part_id`'s resource is still loading on a thread (it is neither delivered nor failed yet).
func loading(part_id: String) -> bool:
	var meta = catalog.part(part_id) if catalog else null
	return meta != null and _by_path.has(meta.res_path)

func cancel(request_id: int) -> void:
	_cancelled[request_id] = true

func _process(_delta: float) -> void:
	if _by_path.is_empty():
		set_process(false)
		return
	for path in _by_path.keys():
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		var entry = _by_path[path]
		_by_path.erase(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var res := ResourceLoader.load_threaded_get(path)
			if cache:
				var cached_parts: Dictionary = {}
				for w in entry.waiters:
					if not cached_parts.has(w.part_id):
						cache.put(w.part_id, res, PartCache.estimate_resource_bytes(path))
						cached_parts[w.part_id] = true
			for w in entry.waiters:
				_deliver(w.rid, w.part_id, res)
		else:
			# 取走失败的加载令牌，释放引擎内部句柄（否则 ObjectDB 泄漏）
			var _discard := ResourceLoader.load_threaded_get(path)
			for w in entry.waiters:
				_fail(w.rid, w.part_id, ERR_CANT_ACQUIRE_RESOURCE)

## SEN-C-781: the loader goes (AvatarService with the tree, at the engine's exit) with loads still on their threads: they
## are waited for and let go here, not left running into the engine's shutdown (the dynamic_farm checks' exit 134 after
## every check had passed came with an NPC's parts still loading).
func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE: return
	for path in _by_path.keys(): ResourceLoader.load_threaded_get(path)
	_by_path.clear()

func _deliver(rid: int, part_id: String, res: Resource) -> void:
	if _cancelled.erase(rid):
		return
	load_finished.emit(rid, part_id, res)

func _fail(rid: int, part_id: String, err: int) -> void:
	if _cancelled.erase(rid):
		return
	load_failed.emit(rid, part_id, err)
