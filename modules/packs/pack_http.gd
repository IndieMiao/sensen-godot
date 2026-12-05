class_name PackHttp
extends RefCounted
## The streaming HTTP transport of the resource pack downloader (SEN-C-425): a GET with an optional
## `Range: bytes=<offset>-`, its body handed over chunk by chunk as it arrives, so an interrupted download keeps what
## it received and resumes from there (the download host supports Range, server/deploy/downloads). Requests carry
## no account, token or device identifier (plan SEN-C-419 §4.2).
##
## A transport is a Callable(url, offset, on_response, on_chunk) -> Dictionary:
##   on_response(status: int, start: int) -> bool    start: the Content-Range start (-1 none); false aborts
##   on_chunk(bytes: PackedByteArray) -> bool        false aborts
##   result {ok: bool, status: int, error: String}   ok: the response ended normally (it may still be short)
## Tests use a scripted fake with the same shape.

const CONNECT_TIMEOUT_S := 15.0
## A response that sends nothing for this long counts as a dropped connection.
const IDLE_TIMEOUT_S := 20.0
## Reading stops for the frame after this long, so a fast download does not hold a frame.
const FRAME_BUDGET_MS := 4
const READ_CHUNK := 256 * 1024

static func transport(host: Node, connect_timeout_s := CONNECT_TIMEOUT_S, idle_timeout_s := IDLE_TIMEOUT_S) -> Callable:
	return func(url: String, offset: int, on_response: Callable, on_chunk: Callable) -> Dictionary:
		return await fetch(host, url, offset, on_response, on_chunk, connect_timeout_s, idle_timeout_s)

## {tls, host, port, path} of an http(s) URL; empty when it is not one.
static func split_url(url: String) -> Dictionary:
	var tls := url.begins_with("https://")
	if not tls and not url.begins_with("http://"): return {}
	var rest := url.substr(8 if tls else 7)
	var slash := rest.find("/")
	var authority := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	if authority.is_empty() or "@" in authority: return {}
	var host := authority
	var port := 443 if tls else 80
	var colon := authority.rfind(":")
	if colon > 0 and not "]" in authority.substr(colon):
		if not authority.substr(colon + 1).is_valid_int(): return {}
		host = authority.substr(0, colon)
		port = authority.substr(colon + 1).to_int()
	if port <= 0 or port > 65535: return {}
	return {"tls": tls, "host": host, "port": port, "path": path}

## Content-Range start ("bytes 100-199/200" -> 100), -1 when absent or unreadable.
static func range_start(headers: Dictionary) -> int:
	for key in headers:
		if str(key).to_lower() == "content-range":
			var value := str(headers[key]).strip_edges()
			if not value.begins_with("bytes "): return -1
			var first := value.substr(6).get_slice("-", 0)
			return first.to_int() if first.is_valid_int() else -1
	return -1

static func fetch(host: Node, url: String, offset: int, on_response: Callable, on_chunk: Callable,
		connect_timeout_s := CONNECT_TIMEOUT_S, idle_timeout_s := IDLE_TIMEOUT_S) -> Dictionary:
	var parts := split_url(url)
	if parts.is_empty(): return {"ok": false, "status": 0, "error": "unsupported url"}
	var tree := host.get_tree()
	var http := HTTPClient.new()
	http.read_chunk_size = READ_CHUNK
	var err := http.connect_to_host(parts.host, parts.port, TLSOptions.client() if parts.tls else null)
	if err != OK: return {"ok": false, "status": 0, "error": "connect error %d" % err}
	var deadline := Time.get_ticks_msec() + int(connect_timeout_s * 1000)
	while http.get_status() in [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING]:
		http.poll()
		if Time.get_ticks_msec() > deadline: return _close(http, "connect timeout")
		await tree.process_frame
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		return _close(http, "connect failed (status %d)" % http.get_status())
	var headers := PackedStringArray(["User-Agent: SensenPacks/1", "Accept-Encoding: identity"])
	if offset > 0: headers.append("Range: bytes=%d-" % offset)
	err = http.request(HTTPClient.METHOD_GET, parts.path, headers)
	if err != OK: return _close(http, "request error %d" % err)
	deadline = Time.get_ticks_msec() + int(idle_timeout_s * 1000)
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		http.poll()
		if Time.get_ticks_msec() > deadline: return _close(http, "response timeout")
		await tree.process_frame
	if not http.has_response(): return _close(http, "no response (status %d)" % http.get_status())
	var status := http.get_response_code()
	if not on_response.call(status, range_start(http.get_response_headers_as_dictionary())):
		http.close()
		return {"ok": true, "status": status, "error": "", "aborted": true}
	deadline = Time.get_ticks_msec() + int(idle_timeout_s * 1000)
	while http.get_status() == HTTPClient.STATUS_BODY:
		var frame_end := Time.get_ticks_msec() + FRAME_BUDGET_MS
		var got := false
		while http.get_status() == HTTPClient.STATUS_BODY and Time.get_ticks_msec() < frame_end:
			http.poll()
			# A connection cut mid-body leaves STATUS_BODY here: reading then only logs an engine error (SEN-C-427).
			if http.get_status() != HTTPClient.STATUS_BODY: break
			var chunk := http.read_response_body_chunk()
			if chunk.is_empty(): break
			got = true
			if not on_chunk.call(chunk):
				http.close()
				return {"ok": false, "status": status, "error": "aborted while writing", "aborted": true}
		if got:
			deadline = Time.get_ticks_msec() + int(idle_timeout_s * 1000)
		elif Time.get_ticks_msec() > deadline:
			return _close(http, "read timeout", status)
		await tree.process_frame
	var final := http.get_status()
	http.close()
	if final in [HTTPClient.STATUS_CONNECTED, HTTPClient.STATUS_DISCONNECTED]:
		return {"ok": true, "status": status, "error": ""}
	return {"ok": false, "status": status, "error": "connection lost (status %d)" % final}

static func _close(http: HTTPClient, error: String, status := 0) -> Dictionary:
	http.close()
	return {"ok": false, "status": status, "error": error}
