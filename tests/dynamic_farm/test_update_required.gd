extends SceneTree
## SEN-C-749: the dynamic farm's minimum version on the client (the server is server/src/parcels/version_gate.ts). Headless,
## on the Net autoload with a scripted transport. Checked:
## - the build's versionCode: from the package's staged setting (ApiClient.VERSION_SETTING); none here (the editor), so
##   none sent; set, every request carries `x-df-version`, and so do the rooms' and the social connection's handshakes;
## - a 426 {code: "update_required", url} to a request: Net's whole-screen card once (`Update required`, one `Update`, no
##   other text), over the loading layer and the signed-in-elsewhere card; another 426 adds no card, its url is kept;
##   a 426 without that code, another status or a success puts none up;
## - Update opens the latest url (each press, through ExternalLink by default) and the card stays; Android Back is taken
##   and does nothing;
## - a test's fresh transport (as a restart) drops it.
## SEN-C-761 (C-749's follow-ups):
## - only an https download url opens (http, other schemes, junk: nothing opens; the card stays all the same);
## - the card comes down by itself once a /parcels request sent after it came up succeeds (not one sent before, not
##   another route); Net checks on coming back to the front and every UPDATE_RECHECK_S while it is up, rate-limited
##   otherwise; update_cleared says so;
## - while it is up a dynamic farm room opens nothing (leaves, parks, a due retry parks too) and comes back when it goes;
##   a failed handshake asks Net to check; P0's rooms are as before; the social connection stays closed till it goes.
##   godot --headless --path . --script res://tests/dynamic_farm/test_update_required.gd

const NetScript := preload("res://modules/net/net_service.gd")
const Card := preload("res://scenes/dynamic_farm/update_required_card.gd")
const Link := preload("res://modules/dynamic_farm/parcel_social_link.gd")
## Loaded at run time: it names the Avatar autoload, unknown while this script compiles.
const ROOM_ONLINE := "res://modules/dynamic_farm/parcel_room_online.gd"
var ACCOUNT := "user://test_update_required_account_%d.json" % OS.get_process_id()
const URL_A := "https://download.example.test/dynamicfarm-0.5.0.apk"
const URL_B := "https://download.example.test/dynamicfarm-0.5.1.apk"

var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("UPDATE_REQUIRED checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## The scripted server: `status[path]` → [status, json] (default 200 {ok}); every request's headers kept.
var status := {}
var sent: Array = []
func transport(_method: String, url: String, headers: PackedStringArray, _body: String) -> ApiClient.Response:
	var path := url.trim_prefix("https://update.test/v1")
	sent.append({"path": path, "headers": Array(headers)})
	var answer: Array = status.get(path, status.get(path.get_slice("?", 0), [200, {"ok": true}]))
	return ApiClient.Response.new(true, int(answer[0]), answer[1])

func net() -> Node: return root.get_node("Net")

func card() -> CanvasLayer:
	var c = net().update_card
	return c if is_instance_valid(c) and c.is_inside_tree() and not c.is_queued_for_deletion() else null

func live_cards() -> int:
	return net().get_children().filter(func(k): return k is Card and not k.is_queued_for_deletion()).size()

func fresh_net() -> Node:
	var n := net()
	n.use_transport(transport, "https://update.test/v1", ACCOUNT)
	status = {}
	sent = []
	return n

func _run() -> void:
	AccountSession.new().clear(ACCOUNT)
	await version_headers()
	await connections()
	await update_card()
	await back_key()
	await https_only()
	await clears()
	await rooms_wait()
	await social_waits()
	AccountSession.new().clear(ACCOUNT)
	print("UPDATE_REQUIRED checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

static func version_of(headers: Array) -> Array:
	return headers.filter(func(h): return str(h).begins_with(ApiClient.VERSION_HEADER + ":"))

func version_headers() -> void:
	verify(not ProjectSettings.has_setting(ApiClient.VERSION_SETTING) and ApiClient.build_version() == 0,
		"the editor: no staged versionCode, version 0")
	var n := fresh_net()
	verify(n.client.version == 0, "Net's client: version 0 here")
	await n.client.request("GET", "/parcels/mine")
	verify(sent.size() == 1 and version_of(sent[0].headers).is_empty(), "version 0: no x-df-version")
	ProjectSettings.set_setting(ApiClient.VERSION_SETTING, 2026121201)
	verify(ApiClient.build_version() == 2026121201, "a package's staged setting is the build's version")
	var c := ApiClient.new("https://update.test/v1", transport)
	ProjectSettings.set_setting(ApiClient.VERSION_SETTING, null)
	verify(c.version == 2026121201, "a client made in that package carries it")
	c.token = "tok"
	sent = []
	await c.request("GET", "/parcels/mine")
	await c.request("POST", "/parcels/mine/commands", {"commands": []})
	await c.request("GET", "/users/me")
	verify(sent.size() == 3 and sent.all(func(s): return version_of(s.headers) == ["x-df-version: 2026121201"]),
		"every request: `x-df-version: 2026121201`")
	verify(sent[0].headers.has("authorization: Bearer tok"), "beside the sign-in token")
	verify(ApiClient.version_headers(0).is_empty() and ApiClient.version_headers(-3).is_empty(), "no header for 0 or less")

func connections() -> void:
	var RoomOnline = load(ROOM_ONLINE)
	var c := ApiClient.new("https://update.test/v1", transport)
	c.token = "tok"
	c.version = 2026121201
	var room: P0Online = RoomOnline.connection(c)
	verify(room.df_version == 2026121201 and room.version == 0 and Array(room.handshake_headers()) == ["authorization: Bearer tok", "x-df-version: 2026121201"],
		"a room's handshake: the token and the versionCode")
	room.free()
	c.version = 0
	room = RoomOnline.connection(c)
	verify(Array(room.handshake_headers()) == ["authorization: Bearer tok"], "version 0: the token alone, as before")
	room.free()
	var p0 := P0Online.new()
	p0.player_id = "p-1"
	p0.version = 7
	verify(Array(p0.handshake_headers()) == ["x-p0-player: p-1", "x-p0-version: 7"], "P0's rooms: unchanged (x-p0-version)")
	p0.bearer = "tok"
	verify(Array(p0.handshake_headers()) == ["authorization: Bearer tok"], "P0's own version never goes out as the dynamic farm's")
	p0.free()
	var link := Link.new()
	link.bearer = "tok"
	link.version = 2026121201
	verify(Array(link.handshake_headers()) == ["authorization: Bearer tok", "x-df-version: 2026121201"],
		"the social connection's handshake: the token and the versionCode")
	link.version = 0
	verify(Array(link.handshake_headers()) == ["authorization: Bearer tok"], "version 0: the token alone, as before")
	link.free()
	# ParcelFriends hands Net's client's version to the social connection it opens
	var src := FileAccess.get_file_as_string("res://modules/dynamic_farm/parcel_friends.gd")
	verify(src.contains("social.version = client.version"), "ParcelFriends passes the client's version on")

func update_card() -> void:
	var n := fresh_net()
	var opened: Array = []
	n.open_url = func(u: String): opened.append(u)
	var needed: Array = []
	n.update_needed.connect(func(u: String): needed.append(u))
	status = {"/parcels/a": [426, {"ok": false, "code": "maintenance"}], "/parcels/b": [503, {"ok": false, "code": "update_required"}],
		"/parcels/c": [400, {"code": "SCHEMA"}]}
	for p in ["/parcels/a", "/parcels/b", "/parcels/c", "/parcels/d"]: await n.client.request("GET", p)
	await frames()
	verify(card() == null and needed.is_empty(), "a 426 without update_required, another status or a success: no card")
	status["/parcels/mine"] = [426, {"ok": false, "code": "update_required", "url": URL_A}]
	var r: ApiClient.Response = await n.client.request("GET", "/parcels/mine")
	await frames()
	var c := card()
	verify(r.status == 426 and str(r.json.code) == "update_required", "the answer reaches its caller unchanged")
	verify(c != null and c.layer > 125 and needed == [URL_A], "426 update_required: the card, over the loading layer and the signed-in-elsewhere card")
	verify(c != null and c.title_text() == "Update required" and c.texts() == ["Update required"], "the card's only text: `Update required`")
	var keys := c.find_children("*", "Button", true, false) if c != null else []
	verify(keys.size() == 1 and keys[0].text == "Update", "one key: Update")
	status["/parcels/mine"] = [426, {"ok": false, "code": "update_required", "url": URL_B}]
	await n.client.request("GET", "/parcels/mine")
	await frames()
	verify(live_cards() == 1 and needed.size() == 1 and n.update_url == URL_B, "another 426: no second card, the latest url kept")
	if keys.size() == 1:
		keys[0].emit_signal("pressed")
		keys[0].emit_signal("pressed")
	await frames()
	verify(opened == [URL_B, URL_B] and card() != null, "Update opens the download url, each press; the card stays")
	# no replacement: the app's one door to the browser (ExternalLink, quiet here: recorded, never opened)
	n.open_url = Callable()
	var asked_before := ExternalLink.asked.size()
	n.open_update()
	verify(Array(ExternalLink.asked.slice(asked_before)) == [URL_B] and ExternalLink.shell_opens == 0,
		"by default Update goes through ExternalLink.open, not straight to the system browser")
	fresh_net()
	await frames()
	verify(card() == null and n.update_url == "", "a fresh start: no card")

func back_key() -> void:
	var n := fresh_net()
	var router: Node = root.get_node("AppRouter")
	verify(not n.take_back(), "Back with no card: not taken")
	status["/parcels/mine"] = [426, {"ok": false, "code": "update_required", "url": URL_A}]
	await n.client.request("GET", "/parcels/mine")
	await frames()
	verify(n.take_back() and card() != null, "Back on the card: taken, the card stays")
	router.handle_back()
	await frames(4)
	verify(card() != null, "Android Back through AppRouter: the card stays")
	fresh_net()
	await frames()

const REFUSE := [426, {"ok": false, "code": "update_required", "url": URL_A}]

func card_up(n: Node, url := URL_A) -> void:
	status["/parcels/mine"] = [426, {"ok": false, "code": "update_required", "url": url}]
	await n.client.request("GET", "/parcels/mine")
	await frames()

func https_only() -> void:
	var n := fresh_net()
	var opened: Array = []
	n.open_url = func(u: String): opened.append(u)
	for bad in ["http://download.example.test/a.apk", "javascript:alert(1)", "file:///sdcard/a.apk", "intent://x#Intent;end",
			"market://details?id=x", "ftp://x.test/a", "https://", "https:// x.test/a.apk", "httpsx://x.test", "//x.test/a.apk"]:
		fresh_net()
		n.open_url = func(u: String): opened.append(u)
		await card_up(n, bad)
		n.open_update()
		verify(opened.is_empty() and card() != null and n.update_url == bad, "not https (%s): nothing opens, the card stays" % bad)
	var asked_before := ExternalLink.asked.size()
	n.open_url = Callable()
	n.open_update()
	verify(ExternalLink.asked.size() == asked_before, "nor through ExternalLink")
	fresh_net()
	n.open_url = func(u: String): opened.append(u)
	await card_up(n, "  HTTPS://Download.example.test/a.apk ")
	n.open_update()
	verify(opened == ["HTTPS://Download.example.test/a.apk"], "https in any case, blanks trimmed: opens")
	verify(NetScript.safe_update_url(URL_A) and not NetScript.safe_update_url("http://x.test") and not NetScript.safe_update_url(""),
		"safe_update_url: https only")
	fresh_net()
	await frames()

func clears() -> void:
	var n := fresh_net()
	var now := [100000]
	n.clock = func() -> int: return now[0]
	var cleared := [0]
	n.update_cleared.connect(func(): cleared[0] += 1)
	await card_up(n)
	verify(n.update_blocked(), "card up: update_blocked")
	# an answer to a request sent before the card came up says nothing of the minimum now
	n._on_update_lifted(n.client.sent_requests)
	await frames()
	verify(card() != null and cleared[0] == 0, "a late success to a request sent before the card: the card stays")
	status["/users/me"] = [200, {"ok": true}]
	await n.client.request("GET", "/users/me")
	await frames()
	verify(card() != null and cleared[0] == 0, "a success off the dynamic farm routes: the card stays")
	await n.client.request("GET", "/parcels/mine")
	await frames()
	verify(card() != null, "another 426: the card stays")
	status["/parcels/mine"] = [200, {"ok": true}]
	await n.client.request("GET", "/parcels/mine")
	await frames()
	verify(card() == null and not n.update_blocked() and cleared[0] == 1 and live_cards() == 0,
		"the minimum lowered: the next /parcels success takes the card down, update_cleared once")
	# back in front: Net asks at once
	await card_up(n)
	status["/parcels/rules"] = REFUSE
	sent = []
	n._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await frames()
	verify(sent.size() == 1 and str(sent[0].path).begins_with(NetScript.UPDATE_CHECK_ROUTE + "?have=") and card() != null,
		"back in front with the card up: one check (GET /parcels/rules), still refused, the card stays")
	status["/parcels/rules"] = [200, {"version": "x"}]
	n._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await frames()
	verify(card() == null and cleared[0] == 2, "back in front after the minimum was lowered: the card comes down")
	sent = []
	n._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await frames()
	verify(sent.is_empty(), "no card: coming back to the front asks nothing")
	# the engine propagates the notification down the tree; the real transport adds its HTTPRequest under Net,
	# which a node in the middle of propagating refuses ("Parent node is busy setting up children", V-2741)
	var hosted := []
	n.use_transport(func(m: String, url: String, h: PackedStringArray, b: String) -> ApiClient.Response:
		var req := Node.new()
		n.add_child(req)
		hosted.append(req.get_parent() == n)
		if req.get_parent() == n: n.remove_child(req)
		req.free()
		return transport(m, url, h, b), "https://update.test/v1", ACCOUNT)
	await card_up(n)
	status["/parcels/rules"] = [200, {"version": "x"}]
	hosted.clear()
	sent = []
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await frames()
	verify(hosted == [true] and sent.size() == 1 and card() == null and cleared[0] == 3,
		"back in front through the tree's own propagation: the check's request is hosted under Net, goes out, the card comes down")
	n.use_transport(transport, "https://update.test/v1", ACCOUNT)
	# every UPDATE_RECHECK_S while it is up
	await card_up(n)
	status["/parcels/rules"] = REFUSE
	sent = []
	verify(n.is_processing(), "card up: Net's recheck runs")
	n._process(NetScript.UPDATE_RECHECK_S - 1.0)
	await frames()
	verify(sent.is_empty(), "before UPDATE_RECHECK_S: no check")
	n._process(1.0)
	await frames()
	verify(sent.size() == 1 and card() != null, "after UPDATE_RECHECK_S: one check")
	status["/parcels/rules"] = [200, {"version": "x"}]
	n._process(NetScript.UPDATE_RECHECK_S)
	await frames()
	verify(card() == null and not n.is_processing(), "the next one succeeds: the card down, the recheck stops")
	# a room's handshake failures ask at most once every UPDATE_CHECK_GAP_MS
	now[0] += NetScript.UPDATE_CHECK_GAP_MS
	sent = []
	n.check_update()
	n.check_update()
	await frames()
	verify(sent.size() == 1, "check_update: once")
	now[0] += NetScript.UPDATE_CHECK_GAP_MS - 1
	n.check_update()
	await frames()
	verify(sent.size() == 1, "again within UPDATE_CHECK_GAP_MS: nothing")
	now[0] += 1
	n.check_update()
	await frames()
	verify(sent.size() == 2, "after it: once more")
	status["/parcels/rules"] = REFUSE
	now[0] += 1
	n.check_update(true)
	await frames()
	verify(card() != null and n.update_url == URL_A, "a check refused 426: the card comes up")
	n.clock = Callable()
	fresh_net()
	await frames()

func rooms_wait() -> void:
	var n := fresh_net()
	var RoomOnline = load(ROOM_ONLINE)
	var c := ApiClient.new("https://update.test/v1", transport)
	c.token = "tok"
	var room: P0Online = RoomOnline.connection(c)
	room.url = "ws://127.0.0.1:9/v1/parcels/online"   # nothing there
	room.transport = func(_m: Dictionary): pass
	root.add_child(room)
	var p0 := P0Online.new()   # P0's room: no bearer
	p0.url = room.url
	root.add_child(p0)
	await card_up(n)
	room.start("df-room", Vector2.ZERO)
	verify(room.parked() and room.socket == null and not room._stopped, "card up: a room started opens nothing, it waits")
	room._process(10.0)
	verify(room.socket == null and room._retry_left < 0.0, "and stays so: no retry")
	p0.start("outpost", Vector2.ZERO)
	verify(not p0.parked() and p0.socket != null, "P0's room (no bearer): as before")
	p0.stop()
	status["/parcels/mine"] = [200, {"ok": true}]
	await n.client.request("GET", "/parcels/mine")
	verify(not room.parked() and room.socket != null, "the card down: the room connects again")
	await frames()
	# the card comes up while it is in (or between retries): it leaves and waits; a due retry waits too
	await card_up(n)
	verify(room.parked() and room.socket == null and room._retry_left < 0.0, "the card comes up: the room left, waiting, no retry")
	status["/parcels/mine"] = [200, {"ok": true}]
	await n.client.request("GET", "/parcels/mine")
	await frames()
	room._retry_left = 0.01
	await card_up(n)
	room._parked = false   # as if the card came up between two retries
	room._retry_left = 0.01
	room._process(0.1)
	verify(room.parked() and room.socket == null, "a retry that falls due while the card is up: waits instead")
	# stopped meanwhile (the space went away): the card going opens nothing
	room.stop()
	status["/parcels/mine"] = [200, {"ok": true}]
	await n.client.request("GET", "/parcels/mine")
	await frames()
	verify(room._stopped and room.socket == null, "stopped while waiting: nothing opens when the card goes")
	# a page over the space (hold / release) while the card is up: still waits
	room.start("df-room", Vector2.ZERO)
	await card_up(n)
	room.hold()
	room.release()
	verify(room.parked() and room.socket == null, "hold / release while the card is up: still waiting")
	room.stop()
	# a failed handshake (closed, never open) asks Net to check
	fresh_net()
	status["/parcels/rules"] = REFUSE
	room.start("df-room", Vector2.ZERO)
	room.socket = null
	sent = []
	room.closed_now(-1)
	await frames(3)
	verify(sent.size() == 1 and str(sent[0].path).begins_with(NetScript.UPDATE_CHECK_ROUTE) and card() != null and room.parked(),
		"a failed handshake: Net checks, 426: the card up, the room waits")
	sent = []
	p0.start("outpost", Vector2.ZERO)
	p0.socket = null
	p0.closed_now(-1)
	await frames()
	verify(sent.is_empty(), "P0's room: a failed handshake asks nothing")
	p0.stop()
	room.stop()
	room.queue_free()
	p0.queue_free()
	fresh_net()
	await frames()

## A stand-in for the friends service's Net: signed in, with an Update card up or not.
class FakeAccount extends RefCounted:
	func signed_in() -> bool: return true
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	signal session_replaced
	var account := FakeAccount.new()
	var client = null
	var replaced := false
	var blocked := false
	func update_blocked() -> bool: return blocked
	func session_lost(_why := "", _token := "") -> bool: return false

func social_waits() -> void:
	var f: Node = load("res://modules/dynamic_farm/parcel_friends.gd").new()
	var fake := FakeNet.new()
	root.add_child(fake)
	f.net = fake
	var api: RefCounted = load("res://modules/dynamic_farm/parcel_friends_api.gd").new()
	api.request = func(_m: String, _p: String, _b) -> Dictionary:
		await process_frame
		return {"ok": true, "json": {"ok": true, "friends": [], "incoming": [], "outgoing": [], "max_friends": 200}}
	f.api = api
	f.social = Link.new()
	f.social.name = "Social"
	f.social.transport = func(_m: Dictionary): pass
	root.add_child(f)
	await frames(4)
	verify(f.social.running(), "the social connection open while signed in")
	fake.blocked = true
	await frames(2)
	verify(not f.social.running(), "the Update card up: the social connection closes")
	await frames(4)
	verify(not f.social.running(), "and is not opened again while it is up")
	fake.blocked = false
	await frames(2)
	verify(f.social.running(), "the card down: open again")
	f.queue_free()
	fake.queue_free()
	await frames()
