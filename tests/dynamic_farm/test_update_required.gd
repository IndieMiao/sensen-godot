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
	var answer: Array = status.get(path, [200, {"ok": true}])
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
