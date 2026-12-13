class_name P0Online
extends Node
## Outpost room connection (SGODOT-227): one WebSocket to the P0 server's /v1/p0/online. The server
## picks the room (Room 1, Room 2 …); this node sends our position at 10 Hz, keeps the roster and
## feeds other players' snapshot frames (frame v1, the realtime Room's format) to an OnlineCrowd.
## Our own position is never corrected from the server (client-authoritative, like the private farm).

signal joined(info: Dictionary)          # {outpost, room, capacity, rejoined, self, epoch}
signal seat_changed(id: int, seat: String)
signal result(seq: int, ok: bool, code: String)
signal failed(code: String)
signal connection_changed(connected: bool)
signal fishing(states: Array)            # a pond room's lines of the others (11-02): OnlineCrowd.fishing_snapshot's shape
signal roster_changed                    # members changed (P0VoiceRoom puts this phone's mutes on the new peers)
signal voice_blocks(peers: Array)        # the server's blocked peers, either way, in this room (P0Voice, SGODOT-383)
## C-391: the server took us out of the room (`{t:"departed", code}`; the dynamic farm's visits, C-390: VISIT_ENDED when the
## owner turned visits off, a block came between the two or the owner's account went). No reconnect: it would be refused.
signal departed(code: String)
signal emoted(id: int, kind: String)     # C-394: another player in this room sent a fixed emote this client draws
## C-530 (the room channel, SEN-C-529): a line said in this layer (`{t:"said", epoch, id, msg, text, at}`, this client's
## own too) and the answer to one of ours (`{t:"say_result", nonce?, ok, msg?, code?, until?, retry_after?}`).
signal said(line: Dictionary)
signal say_answered(answer: Dictionary)
## SEN-C-581: this player was muted or let off mid-session in an open channel (`{t:"chat_mute", until}`; until ms, 0: off).
signal chat_muted(until: int)

const PROTOCOL := 1
const SEND_S := 0.1
## The keep-alive ping's period, in real time (the server closes a connection silent for 30 s, LIMITS.idle_ms).
const PING_S := 10.0
const RETRY_S: Array[float] = [1.0, 2.0, 5.0]
const FRAME_HEADER := 12
const FRAME_MEMBER := 26
const MAX_MEMBERS := 64
## The server's action list (realtime ACTIONS + "sit"); OnlineCrowd indexes the same list.
const ACTIONS := ["idle", "run", "walk", "labour_sow", "labour_water", "labour_harvest", "labour_drain", "labour_shelter", "emote_wave", "attack", "mine", "labour_till", "labour_clear", "fishing_wait", "fishing_reel", "sit"]

var url := ""
var player_id := ""
var access_key := ""   # the demo server's key (P0Session.access_key, SGODOT-232 D1); "" for local playtests
var version := 0       # P0Session.version, sent as x-p0-version: an old build's handshake gets 426 like its requests (q(74))
var features := ""     # P0Session.features(), sent as x-p0-features: without save_v7 the handshake gets 426 (SGODOT-397)
## The dynamic farm's rooms (C-326 / C-328, `/v1/parcels/online`): its sign-in token, sent as `authorization: Bearer`
## in place of the P0 headers. The server closes 4003 UNAUTHENTICATED when the token is no longer good (signed out,
## password changed, account deleted): that stops here as SESSION_REPLACED does — a reconnect would only be refused.
## SEN-C-614: with a bearer, 4001 and 4003 also tell Net (session_lost: the signed-in-on-another-device card, once), and
## once Net says the sign-in was taken over (its `replaced`, session_replaced) the room is left and start() / release()
## open nothing until the next sign-in. P0's rooms (no bearer) are as before.
var bearer := ""
## SEN-C-749: with a bearer, the build's versionCode (ApiClient.version), sent as `x-df-version`: the dynamic farm server's
## minimum version turns an old build's handshake away (426) as it does its requests. 0 sends none; P0's rooms never send it.
var df_version := 0
## SEN-C-761: a dynamic farm room (bearer) waits out Net's Update card (its update_blocked(): this build is below the
## server's minimum, whose handshake would only get 426 again): it leaves the room when the card comes up, opens nothing
## while it is up, and comes back where it joined when the card goes (Net's update_cleared), as a reconnect does. A
## handshake that fails asks Net to check (check_update): a WebSocketPeer cannot tell a 426 from a lost network.
var _parked := false
var outpost := ""
## The room kit this client draws there (the outpost's `art`), sent on join (SGODOT-218): the server puts a client that
## draws a kit which took a room's place (the market plaza) in that layout's instances, apart from older clients'.
var layout := ""
var spawn_at := Vector2.ZERO
## C-731 (q(311)'s server side, rooms.ts freePlace): this visit's places for its first join, in order (the spawn, then the
## places round it; room metres x / z). The server stands us on the first one nobody in the layer is near and says where
## in `joined.spawn`. Sent until a `joined` comes, then dropped: a reconnect or a rejoin after maintenance sends none.
## Empty (P0's rooms): none sent, the server stands us at `spawn_at` as before.
var spawns: Array[Vector2] = []
var appearance: Dictionary = {}
## C-394: the fixed emotes this client draws, named in the join (`emotes`): the server sends an emote only to a client that
## named it. Empty (P0's rooms, 0.4.8): none named, none sent.
var emotes: Array = []
## C-530: the room channel's version this client shows, named in the join (`chat`, SEN-C-529): the server sends a
## channel line only to a client that named one, and its `joined` then says whether the room has a channel. 0 (P0's
## rooms, 0.4.8 and every build before the channel; a player the age page holds back): none named, none sent.
var chat_version := 0
## () -> {position: Vector3, yaw: float, action: String}; read at the send rate.
var source := Callable()
## An OnlineCrowd (or anything with roster / sample / step) that draws the other players.
var crowd: Node
## Tests replace the socket send: transport.call(message: Dictionary).
var transport := Callable()
## Tests replace the ping's clock: () -> int, monotonic milliseconds (default Time.get_ticks_msec). The ping runs on
## it and not on the frames' delta (C-373): Godot clamps a frame's delta to max_physics_steps_per_frame /
## physics_ticks_per_second (8 / 60 s), so at 3 frames a second 10 s of deltas took about 25 s and a standing
## player's connection went silent past the server's 30 s idle limit.
var clock := Callable()
## C-380 (the pier's V-1346: a player who never left was gone from the roster for about 17 s): the room's own log lines,
## each led by this tag — joined, roster, peer, left (ids only), a closed socket and its code, a reset and whom it dropped,
## and a pause over STALL_MS between two polls. "" logs nothing (P0's rooms); the dynamic farm's rooms set it.
var trace := ""
const STALL_MS := 2000
var socket: WebSocketPeer
var connected := false
var epoch := 0
var self_id := 0
var room := 0
var members: Dictionary = {}   # id → {id, player, seat, appearance}, ourselves included
var _seq := 0
var _act_seq := 0
var _send_left := 0.0
var _ping_at := -1   # the clock's msec when the next ping is due; -1 until the first tick of a connection
var _retry_left := -1.0
var _attempt := 0
var _stopped := true
var _last: Dictionary = {}
var _last_tick := -1
## C-380: this join's roster is in. The server sends one roster, right after `joined`; from then on only `left` takes a
## member out — a later roster in the same join only adds and updates, it never drops someone no `left` was sent for.
var _roster_in := false
var _polled_at := -1

## Layer 2 and later say so once (SGODOT-227 28c0580b; the user, 11-02: a room is a "Layer" to the player): the toast
## for a join, "" for Layer 1 and a reconnect to the layer just left. Outposts and ponds alike.
static func layer_notice(info: Dictionary) -> String:
	var n := int(info.get("room", 1))
	return "Layer %d is full · you're in Layer %d" % [n - 1, n] if n > 1 and not bool(info.get("rejoined", false)) else ""

## http://host:3110/v1 → ws://host:3110/v1/p0/online (https → wss); the dynamic farm's rooms pass `/parcels/online`.
static func ws_url(base_url: String, path := "/p0/online") -> String:
	var u := base_url.strip_edges().trim_suffix("/")
	if u.begins_with("https://"): u = "wss://" + u.substr(8)
	elif u.begins_with("http://"): u = "ws://" + u.substr(7)
	return u + path

## Members of a frame v1 for this epoch ([] for a stale or malformed frame).
static func decode_frame(data: PackedByteArray, for_epoch: int) -> Array:
	if data.size() < FRAME_HEADER or data.decode_u16(0) != 1 or int(data.decode_u32(6)) != for_epoch: return []
	var n := int(data.decode_u16(10))
	if n > MAX_MEMBERS or data.size() != FRAME_HEADER + n * FRAME_MEMBER: return []
	var out := []
	for i in n:
		var at := FRAME_HEADER + i * FRAME_MEMBER
		var position := Vector3(data.decode_float(at + 2), 0, data.decode_float(at + 6))
		if not position.is_finite(): continue
		out.append({"id": int(data.decode_u16(at)), "position": position, "yaw": data.decode_float(at + 10),
			"hp": 0, "max_hp": 0, "action": int(data[at + 18]), "seq": int(data.decode_u32(at + 20)), "serial": 0})
	return out

static func frame_tick(data: PackedByteArray) -> int:
	return int(data.decode_u32(2)) if data.size() >= FRAME_HEADER else -1

func _ready() -> void:
	var net := _net()
	if net != null and net.has_signal(&"session_replaced"): net.session_replaced.connect(_on_session_replaced)
	if net != null and net.has_signal(&"update_needed"):   # SEN-C-761
		net.update_needed.connect(func(_url: String): _on_update_needed())
		net.update_cleared.connect(_on_update_cleared)

## SEN-C-614: the Net autoload (null where there is none).
func _net() -> Node:
	return get_node_or_null(^"/root/Net") if is_inside_tree() else null

## SEN-C-614: this sign-in was taken over: a dynamic farm room (bearer) is left and opens nothing until the next sign-in.
func replaced() -> bool:
	var net := _net()
	return bearer != "" and net != null and net.get(&"replaced") == true

## SEN-C-761: Net's Update card is up (a dynamic farm room only).
func update_blocked() -> bool:
	var net := _net()
	return bearer != "" and net != null and net.has_method(&"update_blocked") and bool(net.call(&"update_blocked"))

func parked() -> bool: return _parked

## The card came up: out of the room (no reconnect) until it goes.
func _on_update_needed() -> void:
	if bearer == "" or _stopped or _parked: return
	_log("park update_required")
	if socket and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_send({"t": "leave"})
		socket.close(1000, "LEAVING")
		socket.poll()
	socket = null
	_retry_left = -1.0
	_parked = true
	_reset()

## The card went: back in, as a reconnect (only if nobody stopped the room meanwhile).
func _on_update_cleared() -> void:
	if not _parked: return
	_parked = false
	if _stopped: return
	_log("unpark")
	_attempt = 0
	_connect()

func _on_session_replaced() -> void:
	if bearer == "": return
	_held = false
	if not _stopped: stop()

## Opens the socket and joins this outpost at our door position (room metres, x / z).
func start(outpost_id: String, at: Vector2) -> void:
	outpost = outpost_id
	spawn_at = at
	if replaced(): return   # SEN-C-614
	_stopped = false
	_attempt = 0
	_connect()

## The join sent once the socket opens: the outpost, our door position, our look and the kit we draw there.
func join_message() -> Dictionary:
	var join := {"t": "join", "outpost": outpost, "at": [spawn_at.x, spawn_at.y]}
	if not spawns.is_empty(): join.spawns = spawns.map(func(v: Vector2) -> Array: return [v.x, v.y])
	if not appearance.is_empty(): join.appearance = appearance
	if layout != "": join.layout = layout
	if not emotes.is_empty(): join.emotes = emotes.duplicate()
	if chat_version > 0: join.chat = chat_version
	return join

## Leaves the room on purpose (no reconnect, no seat kept); the socket keeps polling until the close completes.
func stop() -> void:
	_log("stop")
	_stopped = true
	_parked = false
	if socket and socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_send({"t": "leave"})
		socket.close(1000, "LEAVING")
		socket.poll()   # flush now: a room that frees this node never polls again
	_reset()

## SYS-MAINT / SYS-UPDATE (q(74), SGODOT-233): while a whole-screen card is up the client leaves the room itself (the
## server does not close it), and comes back into it when the card goes — where it joined, as a reconnect does.
var _held := false

func hold() -> void:
	if _stopped: return
	stop()
	_held = true

func release() -> void:
	if not _held: return
	_held = false
	start(outpost, spawn_at)

## Claims a seat; `at` is its position in room metres (the server moves us onto it before seating us).
func sit(seat: String, at := Vector2.INF) -> int:
	_act_seq += 1
	var m := {"t": "act", "seq": _act_seq, "epoch": epoch, "action": "sit", "node": seat}
	if at.is_finite(): m["at"] = [at.x, at.y]
	_send(m)
	return _act_seq

func stand() -> int:
	_act_seq += 1
	_send({"t": "act", "seq": _act_seq, "epoch": epoch, "action": "stand"})
	return _act_seq

## A pond room's line (pond multiplayer, 11-02): {phase: casting|waiting|hook|playing|result|none, target?: [x, z],
## held?, fish?, outcome?, fish_id?} as the fishing panel moves; the server shows it to the others in the room only.
func fish(state: Dictionary) -> void:
	if epoch == 0: return
	var m := state.duplicate()
	m["t"] = "fish"
	m["epoch"] = epoch
	_send(m)

## C-394: a fixed emote to the others in the room (the server counts one every 2.75 s at most); false while not joined
## (the player's own bubble shows all the same: only they see it).
func emote(kind: String) -> bool:
	if epoch == 0: return false
	_send({"t": "emote", "epoch": epoch, "emote": kind})
	return true

## C-530: a line to the room's channel (`{t:"say", epoch, text, nonce}`); the server answers say_answered with the same
## nonce, and a line it passes comes back to everyone in the layer, this client too, as said. false while not joined.
func say_line(text: String, nonce: int) -> bool:
	if epoch == 0 or chat_version <= 0: return false
	_send({"t": "say", "epoch": epoch, "text": text, "nonce": nonce})
	return true

func seat_of(id: int) -> String:
	return str(members.get(id, {}).get("seat", ""))

func _connect() -> void:
	_reset()
	_retry_left = -1.0
	if update_blocked():   # SEN-C-761: the handshake would only be refused (426): wait for the card to go
		_log("park update_required")
		_parked = true
		return
	socket = WebSocketPeer.new()
	socket.handshake_headers = handshake_headers()
	if socket.connect_to_url(url) != OK: _retry()

## The upgrade's headers: the dynamic farm's Bearer token and its versionCode (`x-df-version`, SEN-C-749: an old build's
## handshake gets 426 like its requests; none for 0), else P0's player, key, version and features.
func handshake_headers() -> PackedStringArray:
	if bearer != "":
		var df := PackedStringArray(["authorization: Bearer " + bearer])
		df.append_array(ApiClient.version_headers(df_version))
		return df
	var headers := PackedStringArray(["x-p0-player: " + player_id])
	if access_key != "": headers.append("x-p0-key: " + access_key)
	if version > 0: headers.append("x-p0-version: %d" % version)
	if features != "": headers.append("x-p0-features: " + features)
	return headers

func _reset() -> void:
	if connected: connection_changed.emit(false)
	if not members.is_empty(): _log("reset dropped=%s" % [_ids(members)])
	connected = false
	epoch = 0
	self_id = 0
	members.clear()
	_roster_in = false
	_last = {}
	_last_tick = -1
	_ping_at = -1
	if crowd: crowd.call("roster", {})

func _retry() -> void:
	_reset()
	_retry_left = RETRY_S[mini(_attempt, RETRY_S.size() - 1)]
	_attempt += 1

func _process(dt: float) -> void:
	if trace != "":
		var now_ms := _now_ms()
		if _polled_at >= 0 and now_ms - _polled_at > STALL_MS: _log("stall ms=%d" % (now_ms - _polled_at))
		_polled_at = now_ms
	if _stopped:
		if socket:   # finish the close handshake
			socket.poll()
			if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED: socket = null
		return
	if _retry_left >= 0.0:
		_retry_left -= dt
		if _retry_left < 0.0: _connect()
		return
	if socket == null: return
	socket.poll()
	match socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not connected:
				connected = true
				_attempt = 0
				connection_changed.emit(true)
				_send(join_message())
			while not _stopped and socket.get_available_packet_count() > 0:   # C-391: `departed` stops it mid-read
				var packet := socket.get_packet()
				if socket.was_string_packet(): _message(packet.get_string_from_utf8())
				else: _frame(packet)
			if not _stopped: _tick(dt)
		WebSocketPeer.STATE_CLOSED:
			var code := socket.get_close_code()
			_log("closed code=%d connected=%s" % [code, connected])
			if not connected and _attempt == 0:   # the handshake failed: a wrong demo key (401) looks like this too
				push_warning("P0Online: %s refused the connection or is unreachable (a demo server needs the right x-p0-key)" % url)
			socket = null
			closed_now(code)

## The socket closed with `code` (tests call it themselves): 4001 / 4002 / 4003 stop it, anything else is tried again.
func closed_now(code: int) -> void:
	var was_open := connected
	if code == 4001: failed.emit("SESSION_REPLACED")   # another device took over: no reconnect
	if code == 4003: failed.emit("UNAUTHENTICATED")    # the dynamic farm's token is no longer good: no reconnect
	if code == 4001 or code == 4002 or code == 4003:
		_stopped = true
		_reset()
		if bearer != "" and code != 4002: _session_lost("SESSION_REPLACED" if code == 4001 else "UNAUTHENTICATED")
	else:
		_retry()
		if bearer != "" and not was_open: _check_update()

## SEN-C-761: a dynamic farm handshake failed (never open): Net asks the server whether this build is below its minimum
## (rate-limited there); if so the card comes up and this room parks instead of retrying.
func _check_update() -> void:
	var net := _net()
	if net != null and net.has_method(&"check_update"): net.call(&"check_update")

## SEN-C-614: a dynamic farm room closed 4001 / 4003: Net puts up its card (once a sign-in).
func _session_lost(why: String) -> void:
	var net := _net()
	if net != null and net.has_method(&"session_lost"): net.session_lost(why, bearer)

func _tick(dt: float) -> void:
	var now_ms := _now_ms()
	if _ping_at < 0: _ping_at = now_ms + int(PING_S * 1000.0)
	if now_ms >= _ping_at:
		_ping_at = now_ms + int(PING_S * 1000.0)
		_send({"t": "ping", "at": Time.get_ticks_msec()})
	_send_left -= dt
	if epoch == 0 or _send_left > 0.0 or not source.is_valid(): return
	_send_left = SEND_S
	var s: Dictionary = source.call()
	var p: Vector3 = s.get("position", Vector3.ZERO)
	var now := {"x": snappedf(p.x, 0.01), "z": snappedf(p.z, 0.01), "yaw": snappedf(float(s.get("yaw", 0.0)), 0.01), "action": str(s.get("action", "idle"))}
	if now == _last: return   # nothing changed: the ping keeps the socket alive
	_last = now
	_seq += 1
	_send({"t": "input", "seq": _seq, "epoch": epoch, "x": now.x, "z": now.z, "yaw": now.yaw, "action": now.action})

func _now_ms() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()

func _message(text: String) -> void:
	var m = JSON.parse_string(text)
	if not (m is Dictionary): return
	match str(m.get("t", "")):
		"joined":
			epoch = int(m.epoch)
			self_id = int(m.self)
			room = int(m.room)
			_last = {}
			_last_tick = -1
			_roster_in = false
			spawns = []   # C-731: the visit's first join only
			_log("joined room=%d self=%d epoch=%d" % [room, self_id, epoch])
			joined.emit(m)
		"roster":
			var listed := {}
			for member in m.get("members", []):
				if member is Dictionary: listed[int(member.id)] = member
			if _roster_in:   # not expected in a join: nobody is dropped without their `left`
				var kept := _ids(members).filter(func(id): return not listed.has(id))
				_log("roster again ids=%s kept=%s" % [_ids(listed), kept])
			else:
				members.clear()
				_log("roster ids=%s" % [_ids(listed)])
			members.merge(listed, true)
			_roster_in = true
			_roster()
		"peer":
			var member = m.get("member")
			if member is Dictionary and not member.is_empty():
				members[int(member.id)] = member
				_log("peer id=%d" % int(member.id))
				_roster()
		"left":
			_log("left id=%d known=%s" % [int(m.id), members.has(int(m.id))])
			members.erase(int(m.id))
			_roster()
		"seat":
			if members.has(int(m.id)): members[int(m.id)].seat = str(m.seat)
			seat_changed.emit(int(m.id), str(m.seat))
		"result":
			result.emit(int(m.seq), bool(m.ok), str(m.get("code", "")))
		"error":
			failed.emit(str(m.get("code", "")))
		"departed":
			_log("departed code=%s" % str(m.get("code", "")))
			stop()
			departed.emit(str(m.get("code", "")))
		"voice_blocks":
			# peer ids as LiveKit identities: "4" (the server sends strings; a number from JSON is a float, never "4.0")
			voice_blocks.emit((m.get("blocked", []) as Array).map(func(i): return str(int(i)) if (i is float or i is int) else str(i))
				if m.get("blocked") is Array else [])
		"emote":
			var id := int(m.get("id", -1))
			if int(m.get("epoch", -1)) != epoch or id == self_id or not members.has(id): return
			emoted.emit(id, str(m.get("emote", "")))
		"said":
			if int(m.get("epoch", -1)) != epoch or not (m.get("text") is String): return
			said.emit(m)
		"say_result":
			say_answered.emit(m)
		"chat_mute":
			var until = m.get("until")
			chat_muted.emit(int(until) if (until is int or until is float) and float(until) > 0 else 0)
		"fishing":
			if int(m.get("epoch", -1)) != epoch: return
			var states: Array = m.get("members", []) if m.get("members", []) is Array else []
			if crowd and crowd.has_method("fishing_snapshot"): crowd.call("fishing_snapshot", states)
			fishing.emit(states)

func _frame(data: PackedByteArray) -> void:
	var tick := frame_tick(data)
	if tick <= _last_tick: return
	var states := decode_frame(data, epoch)
	if states.is_empty() and data.size() != FRAME_HEADER: return
	_last_tick = tick
	if crowd == null: return
	for state in states:
		if int(state.id) != self_id and members.has(int(state.id)): crowd.call("sample", int(state.id), state)

func _roster() -> void:
	roster_changed.emit()
	if crowd == null: return
	var others := {}
	for id in members:
		if int(id) != self_id: others[int(id)] = members[id]
	crowd.call("roster", others)

## C-380: one line of the room's log (`trace` set): "<trace> <what>", ids only, never a name or a handle.
func _log(what: String) -> void:
	if trace != "": print("%s %s %s" % [trace, outpost, what])

static func _ids(of: Dictionary) -> Array:
	var out := of.keys().map(func(id): return int(id))
	out.sort()
	return out

func _send(message: Dictionary) -> void:
	if transport.is_valid(): transport.call(message)
	elif socket and socket.get_ready_state() == WebSocketPeer.STATE_OPEN: socket.send_text(JSON.stringify(message))

func _exit_tree() -> void:
	if not _stopped: stop()
