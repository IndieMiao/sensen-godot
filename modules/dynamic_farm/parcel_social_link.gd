extends Node
## C-525: the dynamic farm's social connection on the client (the server is SEN-C-523, `WebSocket /v1/parcels/social`,
## docs/plans/C-523.md). ParcelFriends keeps one under it: open while signed in with the app in front, closed in the
## background, and the friends' presence, unread counts, requests and private messages come through it.
## - start(url, bearer) opens it with the sign-in token in the handshake (`authorization: Bearer`, and `x-df-version`
##   with the build's versionCode, SEN-C-749); stop() closes it
##   (no reconnect). A ping every PING_S keeps it alive (the server closes one silent for 60 s).
## - A drop (a lost network, the server restarting, 503 at the connection limit) is tried again after 1 / 2 / 5 / 10 / 30 s;
##   4001 (another phone took over) and 4003 (the token is no longer good) stop it till the next start() — coming back
##   to the front, or another sign-in.
## - `message(m)` hands on every JSON object the server sends; send(m) → false while not connected (nothing is queued).
## SEN-C-581 (C-525's V-2026): a token no longer good is refused at the handshake with HTTP 401, which a WebSocketPeer cannot
## tell from a lost network (closed, never open). Such a close says `refused` and is tried again as ever; ParcelFriends
## then reads its list (the server's answer tells: 401, the token is no longer good → stop_for("UNAUTHENTICATED"), as
## 4003; 404, the friends switch is off) instead of reconnecting every 30 s till the account changes.

signal message(m: Dictionary)
signal connection_changed(connected: bool)
## SEN-C-581: it closed before it ever opened (the handshake refused, or nothing there); tried again all the same.
signal refused
## SEN-C-614: the server stopped it (4001 another device signed in: SESSION_REPLACED; 4003: UNAUTHENTICATED).
signal stopped(why: String)

const PATH := "/parcels/social"
const PING_S := 15.0
const RETRY_S: Array[float] = [1.0, 2.0, 5.0, 10.0, 30.0]

var url := ""
var bearer := ""
## SEN-C-749: the build's versionCode (ApiClient.version), sent as `x-df-version` in the handshake; 0 sends none.
var version := 0
var socket: WebSocketPeer
var connected := false
## Tests replace the socket: transport.call(message: Dictionary) sends; open_now() / closed_now(code) / receive(text)
## stand for the socket's events.
var transport := Callable()
## Tests: () -> int, monotonic ms (Time.get_ticks_msec).
var clock := Callable()
## Why it stopped by itself (4001 "SESSION_REPLACED", 4003 "UNAUTHENTICATED"); "" otherwise.
var stopped_for := ""

var _stopped := true
var _attempt := 0
var _retry_at := -1
var _ping_at := -1
var _opened := false   # this attempt's socket opened

## The social connection's address for an ApiClient's base (`https://…/v1` → `wss://…/v1/parcels/social`).
static func url_for(client: ApiClient) -> String:
	return P0Online.ws_url(client.base_url, PATH) if client != null else ""

func start(url_: String, bearer_: String) -> void:
	if not _stopped and url_ == url and bearer_ == bearer: return
	stop()
	url = url_
	bearer = bearer_
	_stopped = false
	stopped_for = ""
	_attempt = 0
	_connect()

func stop() -> void:
	_stopped = true
	_retry_at = -1
	if socket != null and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		socket.close(1000, "LEAVING")
		socket.poll()
	socket = null
	_set_connected(false)

func running() -> bool: return not _stopped

## SEN-C-581: stops till the next start() as 4001 / 4003 do (`why`: SESSION_REPLACED, UNAUTHENTICATED).
func stop_for(why: String) -> void:
	stop()
	stopped_for = why

func send(m: Dictionary) -> bool:
	if not connected: return false
	if transport.is_valid():
		transport.call(m)
		return true
	if socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN: return false
	return socket.send_text(JSON.stringify(m)) == OK

func _connect() -> void:
	_retry_at = -1
	_ping_at = -1
	_opened = false
	if transport.is_valid(): return   # a test says when it opens (open_now)
	socket = WebSocketPeer.new()
	socket.handshake_headers = handshake_headers()
	if url == "" or bearer == "" or socket.connect_to_url(url) != OK:
		socket = null
		_retry()

## The handshake's headers: the sign-in token and the build's versionCode (SEN-C-749).
func handshake_headers() -> PackedStringArray:
	var headers := PackedStringArray(["authorization: Bearer " + bearer])
	headers.append_array(ApiClient.version_headers(version))
	return headers

func _retry() -> void:
	_set_connected(false)
	if _stopped: return
	_retry_at = _now() + int(RETRY_S[mini(_attempt, RETRY_S.size() - 1)] * 1000.0)
	_attempt += 1

func _process(_dt: float) -> void:
	if _stopped: return
	if _retry_at >= 0:
		if _now() >= _retry_at: _connect()
		return
	if connected and _now() >= _ping_at:
		_ping_at = _now() + int(PING_S * 1000.0)
		send({"t": "ping", "at": _now()})
	if socket == null: return
	socket.poll()
	match socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not connected: open_now()
			while socket != null and socket.get_available_packet_count() > 0:
				var packet := socket.get_packet()
				if socket.was_string_packet(): receive(packet.get_string_from_utf8())
		WebSocketPeer.STATE_CLOSED:
			var code := socket.get_close_code()
			socket = null
			closed_now(code)

## The socket opened (tests call it themselves).
func open_now() -> void:
	_attempt = 0
	_opened = true
	_ping_at = _now() + int(PING_S * 1000.0)
	_set_connected(true)

## The socket closed with `code`.
func closed_now(code: int) -> void:
	socket = null
	if code == 4001 or code == 4003:
		stopped_for = "SESSION_REPLACED" if code == 4001 else "UNAUTHENTICATED"
		_stopped = true
		_set_connected(false)
		stopped.emit(stopped_for)
		return
	_retry()
	if not _opened: refused.emit()

## One text message from the server.
func receive(text: String) -> void:
	var json := JSON.new()
	if json.parse(text) != OK: return
	var m = json.data
	if m is Dictionary and m.get("t") is String: message.emit(m)

func _set_connected(on: bool) -> void:
	if connected == on: return
	connected = on
	connection_changed.emit(on)

func _now() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()

func _exit_tree() -> void:
	stop()
