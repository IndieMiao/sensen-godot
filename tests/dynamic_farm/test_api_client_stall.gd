extends SceneTree
## C-263: ApiClient's real transport counts its wait in live frames, not a stall of the main thread. HTTPRequest steps
## its connection once a frame while the engine's own timer counts the whole stall, so a transition that held one frame
## longer than the 10 s timeout ended in a timeout with nothing sent (C-256#9: the server saw zero requests). A local
## server on its own thread records every complete request and answers it (or keeps the line open without a word)
## while the test holds the main thread with OS.delay_msec. The waits are shortened through make_http_transport's
## test-only arguments; the stall is always longer than the wait.

const WAIT_S := 1.0
const AUTH_WAIT_S := 2.0
const STALL_MS := 1600

var checks := 0
var failures := 0

var _server: Thread
var _tcp: TCPServer
var _port := 0
var _stop := false
var _answer := true
var _lock := Mutex.new()
var _requests: Array = []   # [{method, path, body}] seen by the server, complete requests only
var _host: Node

func _initialize() -> void: _run.call_deferred()

func verify(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

## A server on a thread: every connection's complete request is recorded; answered at once (`answer`) or held open.
func _serve(answer: bool) -> void:
	_stop_server()
	_answer = answer
	_lock.lock(); _requests.clear(); _lock.unlock()
	_tcp = TCPServer.new()
	if _tcp.listen(0, "127.0.0.1") != OK:
		verify(false, "local server listens"); return
	_port = _tcp.get_local_port()
	_stop = false
	_server = Thread.new()
	_server.start(_server_loop)

func _server_loop() -> void:
	var peers: Array = []   # [{peer, got, done}]
	while not _stop:
		if _tcp.is_connection_available(): peers.append({"peer": _tcp.take_connection(), "got": PackedByteArray(), "done": false})
		for p in peers:
			if p.done: continue
			var peer: StreamPeerTCP = p.peer
			peer.poll()
			if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:   # the client gave up (a timeout's cancel)
				p.done = true; continue
			var n := peer.get_available_bytes()
			if n > 0:
				var chunk: Array = peer.get_data(n)
				if chunk[0] == OK: p.got.append_array(chunk[1])
			var row := _complete(p.got)
			if row.is_empty(): continue
			p.done = true
			_lock.lock(); _requests.append(row); var count := _requests.size(); _lock.unlock()
			if _answer:
				var reply := JSON.stringify({"ok": true, "n": count})
				peer.put_data(("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [reply.length(), reply]).to_utf8_buffer())
		OS.delay_msec(2)
	for p in peers: (p.peer as StreamPeerTCP).disconnect_from_host()
	_tcp.stop()

## The request in `raw` once its headers and Content-Length body are all in, else {}.
static func _complete(raw: PackedByteArray) -> Dictionary:
	var text := raw.get_string_from_utf8()
	var end := text.find("\r\n\r\n")
	if end < 0: return {}
	var head := text.substr(0, end)
	var length := 0
	for line in head.split("\r\n"):
		if line.to_lower().begins_with("content-length:"): length = int(line.substr(15).strip_edges())
	var body := text.substr(end + 4)
	if body.to_utf8_buffer().size() < length: return {}
	var first := head.split("\r\n")[0].split(" ")
	return {"method": first[0], "path": first[1] if first.size() > 1 else "", "body": body}

func _stop_server() -> void:
	_stop = true
	if _server != null and _server.is_started(): _server.wait_to_finish()
	_server = null

func _seen() -> Array:
	_lock.lock(); var out := _requests.duplicate(true); _lock.unlock()
	return out

func _client() -> ApiClient:
	return ApiClient.new("http://127.0.0.1:%d/v1" % _port, ApiClient.make_http_transport(_host, WAIT_S, AUTH_WAIT_S))

## Starts `method path` through ApiClient; the returned array gets [Response, ms] when it completes.
func _start(client: ApiClient, method: String, path: String, body: Variant = null) -> Array:
	var out := []
	var t0 := Time.get_ticks_msec()
	var go := func():
		var r: ApiClient.Response = await client.request(method, path, body)
		out.append_array([r, Time.get_ticks_msec() - t0])
	go.call()
	return out

func _until(out: Array, max_ms := 8000) -> void:
	var until := Time.get_ticks_msec() + max_ms
	while out.is_empty() and Time.get_ticks_msec() < until: await process_frame

func _frames(n: int) -> void:
	for i in n: await process_frame

func _run() -> void:
	_host = Node.new()
	root.add_child(_host)
	await process_frame

	# Why: the engine's own timer counts the stall, and nothing reaches the server (C-256#9 reproduced here).
	_serve(true)
	var plain := HTTPRequest.new()
	plain.timeout = WAIT_S
	_host.add_child(plain)
	var plain_got := []
	plain.request_completed.connect(func(r, _c, _h, _b): plain_got.append(r))
	plain.request("http://127.0.0.1:%d/v1/parcels/mine" % _port)
	OS.delay_msec(STALL_MS)
	await _until(plain_got)
	await _frames(5)
	verify(plain_got == [HTTPRequest.RESULT_TIMEOUT] and _seen().is_empty(), "control: the engine timer runs out over a stall with zero requests at the server")
	plain.queue_free()

	# AC1: a stall longer than the whole wait right after the request: it still goes out and takes its answer.
	_serve(true)
	var out := _start(_client(), "GET", "/parcels/mine")
	OS.delay_msec(STALL_MS)
	await _until(out)
	var r: ApiClient.Response = out[0] if not out.is_empty() else null
	verify(r != null and r.is_success() and r.json.get("ok") == true, "a stall longer than the wait right after the request: 200")
	verify(_seen().size() == 1 and _seen()[0].method == "GET" and _seen()[0].path == "/v1/parcels/mine", "the server got the request once")

	# AC1: the request reached the server and its answer came during the stall: taken, not a timeout.
	_serve(true)
	out = _start(_client(), "GET", "/parcels/mine")
	var until := Time.get_ticks_msec() + 3000
	while _seen().is_empty() and Time.get_ticks_msec() < until: await process_frame
	OS.delay_msec(STALL_MS)
	await _until(out)
	r = out[0] if not out.is_empty() else null
	verify(r != null and r.is_success(), "an answer that came during a stall is taken after it")

	# AC3: a state-changing POST through a stall is sent exactly once, with its body.
	_serve(true)
	out = _start(_client(), "POST", "/parcels/mine/commands", {"base_version": 3, "commands": [{"type": "claim_seed_aid"}]})
	OS.delay_msec(STALL_MS)
	await _until(out)
	await _frames(30)
	r = out[0] if not out.is_empty() else null
	var seen := _seen()
	verify(r != null and r.is_success(), "a POST through a stall: 200")
	verify(seen.size() == 1 and seen[0].method == "POST" and JSON.parse_string(seen[0].body) == {"base_version": 3.0, "commands": [{"type": "claim_seed_aid"}]}, "the POST reached the server once with its body; ApiClient adds no retry")

	# AC2: sent, and the server never answers: given up after the wait in live time, with the same error as before.
	_serve(false)
	out = _start(_client(), "GET", "/parcels/mine")
	await _until(out)
	r = out[0] if not out.is_empty() else null
	verify(r != null and not r.ok and r.status == 0 and r.error == "transport error: %d" % HTTPRequest.RESULT_TIMEOUT, "no answer: transport error 13 (RESULT_TIMEOUT), as before")
	verify(not out.is_empty() and int(out[1]) >= int(WAIT_S * 1000) - 50 and int(out[1]) < int(WAIT_S * 1000) + 1500, "no answer: given up after about the wait (%s ms)" % (str(out[1]) if out.size() > 1 else "-"))
	verify(_seen().size() == 1, "no answer: the request did reach the server once")

	# Sign-in keeps its longer wait.
	_serve(false)
	out = _start(_client(), "POST", "/auth/guest", {})
	await _until(out)
	verify(out.size() > 1 and not out[0].ok and int(out[1]) >= int(AUTH_WAIT_S * 1000) - 50, "an /auth/ request waits its own longer time (%s ms)" % (str(out[1]) if out.size() > 1 else "-"))

	# The defaults are the real ones: 10 s, 30 s for sign-in.
	var req_waits := []
	var probe := Node.new(); root.add_child(probe)
	probe.child_entered_tree.connect(func(c): if c is P0HttpRequest: req_waits.append(c.wait_s))
	var dead := ApiClient.new("http://127.0.0.1:9/v1", ApiClient.make_http_transport(probe))
	dead.request("GET", "/parcels/mine")
	dead.request("POST", "/auth/guest", {})
	await _frames(2)
	verify(req_waits == [ApiClient.TIMEOUT_S, ApiClient.AUTH_TIMEOUT_S], "default waits stay 10 s and 30 s for /auth/")
	probe.queue_free()

	_stop_server()
	_host.queue_free()
	await _frames(2)
	print("DYNAMIC API STALL ", checks - failures, "/", checks)
	quit(1 if failures else 0)
