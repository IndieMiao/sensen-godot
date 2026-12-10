extends SceneTree
## SEN-C-614 (the owner's SEN-C-609: one device per account, the last sign-in wins): the client when the account signs in
## on another device. Headless, on the Net autoload with a scripted transport. Checked:
## - ApiClient: a 401 UNAUTHENTICATED to a request with a token tells `unauthenticated` (with that token); not without a
##   token, not on /auth/ routes, not for another 401 code or another status;
## - Net.session_lost: the first time for a signed-in account the card (`Signed in on another device.`, one `OK`), the
##   saved account file gone at once (a restart asks for a sign-in even without OK), session_replaced once; every later
##   connection or 401 adds nothing; a 401 to a token from before a switch of account and a guest's 401 do nothing;
##   signing out, changing the password or deleting the account on this phone (the server closes this phone's connections too) is
##   not another device, neither while its answer is awaited nor for the old token's closes after it;
## - OK: the account cleared, account_changed(false), the scenes over the first page taken off (pop_to_root), then
##   replaced_confirmed; restoring finds no account; the next sign-in starts afresh. Android Back is OK (AppRouter);
## - launch: the saved token refused (401 to /users/me): no account, the card once;
## - AppRouter.pop_to_root: every instance freed, none between resumed, the first page resumed once;
## - the social connection (ParcelSocialLink 4001 / 4003 → stopped) and a friends read refused (401) tell Net; once
##   replaced the connection stays closed, back in front too, and nothing is polled;
## - the dynamic farm's rooms (P0Online with a bearer): 4001 / 4003 tell Net; replaced, a running room is left and
##   start() / release() open nothing; P0's rooms (no bearer) are as before;
## - the map: OK with the map on top puts up the sign-in panel (as after Sign out); not under a scene, nor twice;
##   godot --headless --path . --script res://tests/dynamic_farm/test_session_replaced.gd

const NetScript := preload("res://modules/net/net_service.gd")
const Card := preload("res://scenes/dynamic_farm/session_replaced_card.gd")
const Link := preload("res://modules/dynamic_farm/parcel_social_link.gd")
const FriendsApi := preload("res://modules/dynamic_farm/parcel_friends_api.gd")
const RouterFixture := preload("res://tests/dynamic_farm/app_router_fixture.gd")
## C-672 (as C-671's test_cottage): the saved account's file, one per process. Every checkout of the project on a
## machine shares one user:// (app_userdata/SensenAvatar), so a fixed file let another run write or delete it mid-run.
## Cleared again when the run ends.
var ACCOUNT := "user://test_session_replaced_account_%d.json" % OS.get_process_id()
const LINE := "Signed in on another device."

var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("SIGNED_ELSEWHERE checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## The scripted server: `status[path]` → [status, json] (default 200 {ok}); every request kept as [method, path, auth].
var status := {}
var sent: Array = []
func transport(method: String, url: String, headers: PackedStringArray, _body: String) -> ApiClient.Response:
	var path := url.trim_prefix("https://replaced.test/v1")
	var auth := ""
	for h in headers: if h.begins_with("authorization: Bearer "): auth = h.trim_prefix("authorization: Bearer ")
	sent.append([method, path, auth])
	var answer: Array = status.get(path, [200, {"ok": true}])
	return ApiClient.Response.new(true, int(answer[0]), answer[1])

## A router stand-in counting pop_to_root (the map's own resume is checked apart).
class Router extends Node:
	var pops := 0
	func pop_to_root() -> void: pops += 1

## A stand-in for the friends service's Net: session_lost counted, `replaced` and session_replaced as Net's.
class FakeAccount extends RefCounted:
	func signed_in() -> bool: return true
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	signal session_replaced
	var account := FakeAccount.new()
	var client = null
	var replaced := false
	var lost: Array = []
	var tokens: Array = []
	func session_lost(why := "SESSION_REPLACED", token := "") -> bool:
		lost.append(why)
		tokens.append(token)
		if replaced: return false
		replaced = true
		session_replaced.emit()
		return true

## The first page as AppRouter resumes it.
class Page extends Node:
	var resumes := 0
	var suspends := 0
	func resume() -> void: resumes += 1
	func suspend() -> void: suspends += 1

## The map with only what _on_replaced looks at.
class MapProbe extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	var outs := 0
	var gone := true
	func _ready() -> void:
		_hud = Control.new(); add_child(_hud)
	func account_gone() -> bool: return gone
	func _signed_out(_notice := "") -> void: outs += 1

func net() -> Node: return root.get_node("Net")

func card() -> CanvasLayer:
	var c = net().replaced_card
	return c if is_instance_valid(c) and c.is_inside_tree() and not c.is_queued_for_deletion() else null

func live_cards() -> int:
	return net().get_children().filter(func(k): return k is CanvasLayer and not k.is_queued_for_deletion()).size()

func fresh_net() -> Node:
	var n := net()
	n.use_transport(transport, "https://replaced.test/v1", ACCOUNT)
	status = {}
	sent = []
	return n

func signed_in() -> Node:
	var n := fresh_net()
	await n.sign_in_with({"token": "tok-a", "user_id": "u1", "player_id": "p1", "email": "a@example.com"})
	return n

func _run() -> void:
	AccountSession.new().clear(ACCOUNT)
	await api_client()
	await session_lost()
	await confirm()
	await back_key()
	await launch()
	await pop_to_root()
	await friends()
	await rooms()
	await map()
	AccountSession.new().clear(ACCOUNT)
	print("SIGNED_ELSEWHERE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

func api_client() -> void:
	var told: Array = []
	var c := ApiClient.new("https://replaced.test/v1", transport)
	c.unauthenticated = func(t: String): told.append(t)
	c.token = "tok"
	status = {"/a": [401, {"code": "UNAUTHENTICATED"}], "/auth/token": [401, {"code": "UNAUTHENTICATED"}],
		"/b": [401, {"code": "INVALID_CREDENTIALS"}], "/c": [403, {"code": "UNAUTHENTICATED"}]}
	var r: ApiClient.Response = await c.request("GET", "/a")
	verify(told == ["tok"] and r.status == 401 and r.json.code == "UNAUTHENTICATED", "401 UNAUTHENTICATED: told, with the token sent; the answer unchanged")
	await c.request("DELETE", "/auth/token")
	await c.request("GET", "/b")
	await c.request("GET", "/c")
	await c.request("GET", "/d")
	verify(told.size() == 1, "not told for /auth/, another 401 code, another status or a success")
	c.token = ""
	await c.request("GET", "/a")
	verify(told.size() == 1, "not told for a request without a token")

func session_lost() -> void:
	var n := await signed_in()
	verify(FileAccess.file_exists(ACCOUNT) and not n.replaced and card() == null, "signed in: the account saved, no card")
	var replaced := [0]
	n.session_replaced.connect(func(): replaced[0] += 1)
	status["/parcels/friends"] = [401, {"code": "UNAUTHENTICATED"}]
	await n.client.request("GET", "/parcels/friends")
	await frames()
	var c := card()
	verify(n.replaced and n.replaced_reason == "UNAUTHENTICATED" and replaced[0] == 1, "a 401 to this sign-in's token: replaced, session_replaced once")
	verify(c != null and c.layer > 120 and c.title_text() == LINE, "the card: `%s`, over the loading layer" % LINE)
	var keys := c.find_children("*", "Button", true, false) if c != null else []
	verify(keys.size() == 1 and keys[0].text == "OK", "one key: OK")
	verify(not FileAccess.file_exists(ACCOUNT) and n.account.signed_in(), "the saved file is gone at once; the account kept until OK")
	await n.client.request("GET", "/parcels/friends")
	verify(not n.session_lost("SESSION_REPLACED") and replaced[0] == 1, "another 401 or connection: nothing more")
	verify(live_cards() == 1, "one card only")
	# A request sent before a switch of account: the previous token's 401 is not this sign-in's.
	n = await signed_in()
	verify(not n.replaced and card() == null, "a new sign-in: not replaced, no card")
	n.client.token = "tok-old"
	await n.client.request("GET", "/parcels/friends")
	n.client.token = "tok-a"
	verify(not n.replaced and card() == null, "a 401 to an earlier token: nothing")
	verify(not n.session_lost("UNAUTHENTICATED", "tok-old") and not n.replaced, "a connection opened with an earlier token: nothing")
	# Changing the password here: the server drops every token and closes this phone's connections too; the answer's
	# new token is taken (sign_in_with), and the connections' closes meanwhile or after are not another device.
	status["/auth/email/password"] = [200, {"token": "tok-b", "user_id": "u1", "player_id": "p1", "email": "a@example.com"}]
	var lost_during := [true]
	n.client.transport = func(m: String, u: String, h: PackedStringArray, b: String) -> ApiClient.Response:
		if u.ends_with("/auth/email/password"): lost_during[0] = n.session_lost("UNAUTHENTICATED", "tok-a")
		return transport(m, u, h, b)
	var changed: Dictionary = await n.change_password("old-pass", "new-pass-1")
	n.client.transport = transport
	verify(changed.ok and n.account.token == "tok-b" and not lost_during[0], "password changed here: its own closes meanwhile are not another device")
	verify(not n.session_lost("UNAUTHENTICATED", "tok-a") and not n.replaced and card() == null and FileAccess.file_exists(ACCOUNT),
		"after it, a close of a connection with the old token: nothing; the new token saved")
	# Deleting the account here likewise.
	status["/users/me"] = [200, {"ok": true, "deleted": true}]
	n.client.transport = func(m: String, u: String, h: PackedStringArray, b: String) -> ApiClient.Response:
		if m == "DELETE" and u.ends_with("/users/me"): lost_during[0] = n.session_lost("UNAUTHENTICATED", "tok-b")
		return transport(m, u, h, b)
	var deleted: Dictionary = await n.delete_account("new-pass-1", false)
	n.client.transport = transport
	verify(deleted.ok and not lost_during[0] and not n.replaced and card() == null and not n.account.signed_in(), "account deleted here: no card")
	status.erase("/users/me")
	# Signing out here (V-2170): the server drops this token and closes this phone's connections (4003) while the DELETE is
	# answered, and reads still on their way with it come back 401 — before and after it. Not another device.
	n = await signed_in()
	status["/parcels/mine"] = [401, {"code": "UNAUTHENTICATED"}]
	n.client.transport = func(m: String, u: String, h: PackedStringArray, b: String) -> ApiClient.Response:
		if m == "DELETE" and u.ends_with("/auth/token"):
			lost_during[0] = n.session_lost("UNAUTHENTICATED", "tok-a")
			n.client.request("GET", "/parcels/mine")   # a read answered 401 meanwhile
		return transport(m, u, h, b)
	await n.sign_out(false)
	await n.client.request("GET", "/parcels/mine")   # its token gone: sent without one
	n.client.token = "tok-a"
	await n.client.request("GET", "/parcels/mine")   # a read sent before, answered after
	n.client.token = ""
	n.client.transport = transport
	verify(not lost_during[0] and not n.replaced and card() == null and not n.account.signed_in(),
		"signed out here: its own 4003 and 401s, during and after it, are not another device (no card)")
	status.erase("/parcels/mine")
	# No account (a guest, P0): nothing.
	n = fresh_net()
	n.client.token = "guest"
	status["/x"] = [401, {"code": "UNAUTHENTICATED"}]
	await n.client.request("GET", "/x")
	verify(not n.replaced and card() == null and not n.session_lost("SESSION_REPLACED"), "no account signed in: nothing")

func confirm() -> void:
	var router := Router.new()
	var real := RouterFixture.install(root, router)
	var n := await signed_in()
	var events: Array = []
	n.account_changed.connect(func(on: bool): events.append("account_changed:%s" % on))
	n.replaced_confirmed.connect(func(): events.append("confirmed:%d" % router.pops))
	verify(n.session_lost("SESSION_REPLACED"), "4001 (a connection): replaced")
	await frames()
	var ok: Button = card().ok_button
	ok.pressed.emit()
	await frames(4)
	verify(card() == null and not n.account.signed_in() and n.client.token == "", "OK: the card goes, the account and the token with it")
	verify(events == ["account_changed:false", "confirmed:1"], "OK: account_changed(false), the scenes over the map taken off, then replaced_confirmed")
	verify(not await n.restore_saved_account(), "a restart finds no account: sign in again")
	verify(sent.filter(func(s): return s[0] == "DELETE").is_empty(), "nothing sent to sign out (the server dropped the token)")
	n.confirm_replaced()
	verify(not n.take_back(), "the card gone: Back is the page's again")
	await frames()
	verify(events.size() == 2, "OK taken once")
	RouterFixture.restore(root, router, real)
	n.account_changed.get_connections().map(func(c): n.account_changed.disconnect(c.callable))
	n.replaced_confirmed.get_connections().map(func(c): n.replaced_confirmed.disconnect(c.callable))

func back_key() -> void:
	var n := await signed_in()
	var router: Node = root.get_node("AppRouter")
	verify(not n.take_back(), "Back with no card: not taken")
	n.session_lost("UNAUTHENTICATED")
	var done := [0]
	n.replaced_confirmed.connect(func(): done[0] += 1, CONNECT_ONE_SHOT)
	router.handle_back()
	await frames(4)
	verify(done[0] == 1 and card() == null and not n.account.signed_in(), "Android Back on the card: as OK")

func launch() -> void:
	var n := fresh_net()
	AccountSession.new().adopt({"token": "tok-saved", "user_id": "u1", "player_id": "p1"}, ACCOUNT)
	status["/users/me"] = [401, {"code": "UNAUTHENTICATED"}]
	var ok: bool = await n.restore_saved_account()
	await frames()
	verify(not ok and not n.account.signed_in() and not FileAccess.file_exists(ACCOUNT), "launch, the saved token refused: no account")
	verify(n.replaced and card() != null and card().title_text() == LINE, "launch: the same card")
	n.confirm_replaced()
	await frames(4)
	verify(card() == null, "launch: OK closes it")

func pop_to_root() -> void:
	var router: Node = root.get_node("AppRouter")
	var first := Page.new()
	root.add_child(first)
	var before := current_scene
	current_scene = first
	var middle := Page.new()
	var top := Page.new()
	for p in [middle, top]:
		router._stack.append(p)
		root.add_child(p)
	await router.pop_to_root()
	await frames()
	verify(router.instance_depth() == 0 and not is_instance_valid(middle) and not is_instance_valid(top), "pop_to_root: every scene over the first page freed")
	verify(first.resumes == 1, "the first page resumed once; none between")
	await router.pop_to_root()
	verify(first.resumes == 1, "nothing over it: nothing resumed")
	current_scene = before
	first.queue_free()

func friends() -> void:
	var f: Node = load("res://modules/dynamic_farm/parcel_friends.gd").new()
	var fake := FakeNet.new()
	root.add_child(fake)
	f.net = fake
	var api: RefCounted = FriendsApi.new()
	var reads := [0]
	var list_status := [200]
	api.request = func(_m: String, _p: String, _b) -> Dictionary:
		reads[0] += 1
		await process_frame
		if list_status[0] == 401: return {"ok": false, "status": 401, "json": {"code": "UNAUTHENTICATED"}}
		return {"ok": true, "json": {"ok": true, "friends": [], "incoming": [], "outgoing": [], "max_friends": 200}}
	f.api = api
	f.social = Link.new()
	f.social.name = "Social"
	f.social.transport = func(_m: Dictionary): pass
	f.poll_seconds = 5.0
	var now := [0]
	f.clock = func() -> int: return now[0]
	f.social.clock = func() -> int: return now[0]
	root.add_child(f)
	await frames(4)
	verify(f.social.running(), "friends: the social connection open while signed in")
	f.social.open_now()
	f.social.closed_now(4001)
	await frames()
	verify(fake.lost == ["SESSION_REPLACED"] and fake.tokens == [f.social.bearer] and not f.social.running(),
		"4001 on the social connection: Net told (SESSION_REPLACED, with the connection's token), stopped")
	f._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	var reads_before: int = reads[0]
	now[0] += 60000
	await frames(4)
	verify(not f.social.running() and reads[0] == reads_before, "replaced: back in front the connection stays closed, nothing polled")
	f.queue_free()
	fake.queue_free()
	await frames()
	# 4003 and a refused read tell Net too.
	var l := Link.new()
	l.transport = func(_m: Dictionary): pass
	root.add_child(l)
	var why: Array = []
	l.stopped.connect(func(w: String): why.append(w))
	l.start("test://social", "t")
	l.open_now()
	l.closed_now(4003)
	l.start("test://social", "t2")
	l.closed_now(1006)
	verify(why == ["UNAUTHENTICATED"], "the link says `stopped` for 4003 (UNAUTHENTICATED), not for a drop")
	l.queue_free()
	var f2: Node = load("res://modules/dynamic_farm/parcel_friends.gd").new()
	var fake2 := FakeNet.new()
	root.add_child(fake2)
	f2.net = fake2
	list_status[0] = 401
	f2.api = api
	f2.social = Link.new()
	f2.social.transport = func(_m: Dictionary): pass
	root.add_child(f2)
	await frames(4)
	f2.refresh()
	await frames(4)
	verify(fake2.lost.has("UNAUTHENTICATED"), "a friends read refused 401: Net told (UNAUTHENTICATED)")
	f2.queue_free()
	fake2.queue_free()
	await frames()

func rooms() -> void:
	var n := await signed_in()
	var lost := [0]
	n.session_replaced.connect(func(): lost[0] += 1)
	var p0 := P0Online.new()   # P0's room: no bearer
	root.add_child(p0)
	p0.closed_now(4001)
	verify(not n.replaced and card() == null, "P0's room (no bearer) closed 4001: as before, Net not told")
	p0.queue_free()
	var room := P0Online.new()
	room.bearer = "tok-a"
	room.url = "ws://127.0.0.1:9/v1/parcels/online"
	room.transport = func(_m: Dictionary): pass
	root.add_child(room)
	var other := P0Online.new()
	other.bearer = "tok-a"
	other.url = room.url
	root.add_child(other)
	other.start("df-room", Vector2.ZERO)
	var codes: Array = []
	room.failed.connect(func(c: String): codes.append(c))
	var stale := P0Online.new()
	stale.bearer = "tok-old"
	root.add_child(stale)
	stale.closed_now(4003)
	verify(not n.replaced and card() == null, "a room opened with an earlier token closed 4003: nothing")
	stale.queue_free()
	room.closed_now(4001)
	await frames()
	verify(codes == ["SESSION_REPLACED"] and n.replaced and lost[0] == 1 and card() != null, "a dynamic farm room closed 4001: Net told, the card")
	verify(other._stopped, "replaced: another room still open is left")
	other.start("df-room", Vector2.ZERO)
	other.release()
	verify(other._stopped and other.socket == null, "replaced: start() and release() open nothing")
	var third := P0Online.new()
	third.bearer = "tok-a"
	root.add_child(third)
	third.closed_now(4003)
	verify(lost[0] == 1 and live_cards() == 1, "another room's 4003 meanwhile: still one card")
	for o in [room, other, third]: o.queue_free()
	n.confirm_replaced()
	await frames(4)

func map() -> void:
	var m := MapProbe.new()
	root.add_child(m)
	m._on_replaced()
	verify(m.outs == 1, "the map on top, OK: the sign-in panel, as after Sign out")
	m._gated = true
	m._on_replaced()
	verify(m.outs == 1, "already on the sign-in panel: not again")
	m._gated = false
	m._suspended = true
	m._on_replaced()
	verify(m.outs == 1, "under a scene: left to resume()")
	m._suspended = false
	m.gone = false
	m._on_replaced()
	verify(m.outs == 1, "signed in again meanwhile: nothing")
	m.queue_free()
	await frames()
