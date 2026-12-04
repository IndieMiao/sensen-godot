class_name PackDownloader
extends RefCounted
## Downloads one file of known size and SHA-256 (SEN-C-425; plan SEN-C-419 §2.2):
## - into `<part>` first, renamed to its final name only after the size and SHA-256 match, so a final file is always
##   whole;
## - resuming: an interrupted download keeps its part file, and the next attempt (now or a later request, after an
##   app restart too) asks for the rest with Range; a server that answers 200 instead starts the file over;
## - retrying a dropped connection or server error after each of `retry_delays` (1, 2, 5 s by default), then giving up
##   until the next request (never retrying without end);
## - a whole file with the wrong SHA-256 is deleted and downloaded again at most `hash_retries` times (1): each try is
##   the whole pack, and on mobile data nobody was asked for more than one download (C-425#26);
## - out of disk space (checked before and while writing, or a failed write): the part file is deleted, nothing half
##   written stays, and the result is NO_SPACE.
## Result: {ok: true} or {ok: false, code, error}; codes NETWORK, HTTP_<status>, BAD_HASH, NO_SPACE, WRITE_FAILED.

## Callable(url, offset, on_response, on_chunk) -> Dictionary, see PackHttp.
var transport: Callable
## Callable(seconds) awaited between attempts.
var wait: Callable
## Callable(directory) -> free bytes there (-1 when unknown).
var space_left: Callable
var retry_delays: Array = PackConfig.DEFAULT_RETRY_DELAYS.duplicate()
var space_reserve_bytes := PackConfig.DEFAULT_SPACE_RESERVE_MB * PackConfig.MB
var hash_retries := 1
## Called with (received bytes, total) as a download progresses.
var progress := Callable()

func _init(p_transport: Callable, p_wait := Callable(), p_space_left := Callable()) -> void:
	transport = p_transport
	wait = p_wait
	space_left = p_space_left if p_space_left.is_valid() else free_space

static func free_space(directory: String) -> int:
	var dir := DirAccess.open(directory)
	return dir.get_space_left() if dir != null else -1

static func file_size(path: String) -> int:
	return FileAccess.get_size(path) if FileAccess.file_exists(path) else 0

static func file_sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		ctx.update(f.get_buffer(1024 * 1024))
	return ctx.finish().hex_encode()

func fetch_file(url: String, part: String, final: String, expected_bytes: int, expected_sha: String) -> Dictionary:
	var attempt := 0
	var bad_hashes := 0
	var last := {}
	while true:
		var have := file_size(part)
		if have > expected_bytes:
			DirAccess.remove_absolute(part)
			have = 0
		if have < expected_bytes:
			if not _room(part, expected_bytes - have):
				DirAccess.remove_absolute(part)
				return _fail("NO_SPACE", "not enough space for %s" % final.get_file())
			last = await _attempt(url, part, have, expected_bytes)
			if last.code in ["NO_SPACE", "WRITE_FAILED"]:
				DirAccess.remove_absolute(part)
				return last
			if last.code == "RANGE":
				DirAccess.remove_absolute(part)
			elif last.ok and file_size(part) < expected_bytes:
				last = _fail("NETWORK", "response ended at %d of %d bytes" % [file_size(part), expected_bytes])
			if not last.ok:
				if last.code.begins_with("HTTP_4"): return last   # not there: retrying will not help
				if attempt >= retry_delays.size(): return last
				await _pause(retry_delays[attempt])
				attempt += 1
				continue
		if file_sha256(part) == expected_sha:
			DirAccess.remove_absolute(final)
			if DirAccess.rename_absolute(part, final) != OK:
				DirAccess.remove_absolute(part)
				return _fail("WRITE_FAILED", "could not move %s into place" % final.get_file())
			return {"ok": true}
		DirAccess.remove_absolute(part)   # a whole file with the wrong bytes: start over
		last = _fail("BAD_HASH", "%s: SHA-256 differs" % final.get_file())
		bad_hashes += 1
		if bad_hashes > hash_retries or attempt >= retry_delays.size(): return last
		await _pause(retry_delays[attempt])
		attempt += 1
	return last

func _room(part: String, needed: int) -> bool:
	var left: int = space_left.call(part.get_base_dir())
	return left < 0 or left >= needed + space_reserve_bytes

func _attempt(url: String, part: String, have: int, expected_bytes: int) -> Dictionary:
	var state := {"file": null, "code": "", "written": have}
	var on_response := func(status: int, start: int) -> bool:
		var f: FileAccess
		if status == 206 and start == have:
			f = FileAccess.open(part, FileAccess.READ_WRITE) if have > 0 else FileAccess.open(part, FileAccess.WRITE)
			if f != null: f.seek_end()
		elif status == 200:
			f = FileAccess.open(part, FileAccess.WRITE)
			state.written = 0
		elif status == 416 or status == 206:
			state.code = "RANGE"   # the part file does not fit what the server has: start over
			return false
		else:
			state.code = "HTTP_%d" % status
			return false
		if f == null:
			state.code = "WRITE_FAILED"
			return false
		state.file = f
		return true
	var on_chunk := func(chunk: PackedByteArray) -> bool:
		var f: FileAccess = state.file
		if state.written + chunk.size() > expected_bytes:
			state.code = "RANGE"   # longer than the manifest says: not the file we want
			return false
		if not _room(part, chunk.size()):
			state.code = "NO_SPACE"
			return false
		if not f.store_buffer(chunk) or f.get_error() != OK:
			state.code = "NO_SPACE"
			return false
		state.written += chunk.size()
		if progress.is_valid(): progress.call(state.written, expected_bytes)
		return true
	var result: Dictionary = await transport.call(url, have, on_response, on_chunk)
	if state.file != null:
		(state.file as FileAccess).close()
	if state.code != "":
		return _fail(state.code, "%s: %s" % [url.get_file(), state.code])
	if not result.get("ok", false):
		return _fail("NETWORK", str(result.get("error", "network error")))
	return {"ok": true, "code": ""}

func _pause(seconds) -> void:
	if wait.is_valid():
		await wait.call(float(seconds))

static func _fail(code: String, error: String) -> Dictionary:
	return {"ok": false, "code": code, "error": error}
