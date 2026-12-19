extends SceneTree
## C-524: the dynamic farm's friends on the client (SEN-C-515 D-1388 figures 1, 2 and 5; the owner's SEN-Q-835, R4 by
## SEN-Q-834), headless on a scripted server (ParcelFriendsApi.request) and a scripted room (P0Online fed its messages):
## - ParcelFriendsApi: the paths, the bodies, the list read and checked, the refusals' codes;
## - ParcelFriends: what the lists say (relation, unread), each action sent at once with its key turning, its line on
##   the newest visible toast, refusals mapped to their lines; a later read toasts a new request and a request of the
##   player's that became a friendship; the read the first time toasts nothing;
## - the name card and the people drawer: the friend icon by relation (Add friend → Requested; Accept; Message opens the
##   chat, C-525), `···` holding Block / Report;
## - the Friends page: Friends / Requests with their numbers, `No friends yet` / `No requests`, Accept / Decline /
##   Cancel, a row folding away, a friend's row opening the chat (C-525; `Remove friend` moved into the chat's `···`,
##   test_private_chat.gd);
## - the profile's `Friends` row and its number; the HUD avatar's unread dot;
## C-561: the server's friends switch off (404, no friends routes): nothing of the friends shows, nothing is said, no
## poll; on again, everything comes back. A block reads the friends again at once. The Friends page's toast sits at its
## foot (D-1388 5C), clear of the tabs. One read's lines show one after another.
## - the profile's `Friends` row and its number; the HUD avatar's unread dot;
## - SEN-C-557: the chat (from a friend's icon in the room) and the Friends page (from the profile's row) open only once
##   the account agreed to the chat terms (C-526): the terms card first, Not now / Back / leaving open nothing, Continue
##   goes on; agreed (now or on another phone), straight in.
var RoomSafety: GDScript
var FriendsApi: GDScript
var Friends: GDScript
var FriendsPage: GDScript
var FriendUi: GDScript
var AgeGate: GDScript

## C-525: the chat's HTTP, an empty history.
class DmsStub extends RefCounted:
	func history(_handle: String, _before := 0) -> Variant: return {"messages": [], "more": false, "last_read": 0}
	func read(_handle: String, _id: int) -> bool: return true

class FakeCrowd extends Node:
	var actors := {}
	func roster(_members: Dictionary) -> void: pass
class FakeAccount extends RefCounted:
	var on := true
	func signed_in() -> bool: return on
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	var account := FakeAccount.new()
	var client = null

## V-1969: a stand-in Net in the tree with the real AccountSession and ApiClient; its transport adds a node under Net the
## way the real one adds its HTTPRequest, and notes whether that node made it into the tree.
class TreeNet extends Node:
	signal account_changed(signed_in: bool)
	var account := AccountSession.new()
	var client: ApiClient
	var gets: Array = []          # [path, the request's node was in the tree]
	var lists := {"friends": [], "incoming": [], "outgoing": [], "max_friends": 200}
	func _init() -> void:
		client = ApiClient.new("https://example.test/v1", func(method: String, url: String, _h, _b) -> ApiClient.Response:
			var req := Node.new()
			add_child(req)
			var in_tree := req.is_inside_tree()
			gets.append([method + " " + url.trim_prefix("https://example.test/v1"), in_tree])
			req.free()
			if not in_tree: return ApiClient.Response.new(false, 0, {}, "request failed: 33")
			return ApiClient.Response.new(true, 200, lists.duplicate(true).merged({"ok": true}), ""))

var checks := 0
var failures := 0

func _initialize() -> void:
	# C-742: English whatever this machine's user:// language.cfg / p0_language.cfg say (no file: the game's default 中文,
	# `旅人 ffff`). As SENSEN_LANGUAGE=en, which tools/ci/dynamic_farm_tests.sh exports and Localization / use_p0 honour.
	OS.set_environment("SENSEN_LANGUAGE", "en")
	TranslationServer.set_locale("en")
	create_timer(150.0).timeout.connect(func():
		print("FAIL timed out")
		print("FRIENDS checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## The scripted server: each request noted; `answers[path]` → {ok, json}; `hold` true keeps answers until release().
var sent: Array = []
var answers := {}
var held := false
signal release
func server() -> Dictionary:
	return {"ok": true, "json": {"ok": true, "friends": lists.friends, "incoming": lists.incoming, "outgoing": lists.outgoing, "max_friends": 200}}
var lists := {"friends": [], "incoming": [], "outgoing": []}
func api() -> RefCounted:
	var a: RefCounted = FriendsApi.new()
	a.request = func(method: String, path: String, body) -> Dictionary:
		sent.append([method, path, body])
		if held: await release
		if answers.has(path): return answers[path]
		return server()
	return a

func service() -> Node:
	var f: Node = Friends.new()
	f.net = FakeNet.new()
	f.api = api()
	f.terms_api = terms_api()
	f.dms = DmsStub.new()
	root.add_child(f)
	return f

## The chat terms' scripted server (C-526's ParcelChatTermsApi): agreed or not as `terms_agreed`; a POST agrees.
var terms_sent: Array = []
var terms_agreed := true
func terms_api() -> RefCounted:
	var a: RefCounted = load("res://modules/dynamic_farm/parcel_chat_terms_api.gd").new()
	a.request = func(method: String, path: String, body) -> Dictionary:
		terms_sent.append([method, path, body])
		if method == "POST": terms_agreed = true
		return {"ok": true, "json": {"ok": true, "version": 1, "url": "", "agreed": terms_agreed, "agreed_version": 1 if terms_agreed else null, "agreed_at": null}}
	return a
func terms_posts() -> Array: return terms_sent.filter(func(x): return x[0] == "POST")

func toast() -> ToastLayer:
	var t := ToastLayer.new()
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	host.add_child(t)
	return t

func _run() -> void:
	RoomSafety = load("res://scenes/dynamic_farm/room_safety.gd")
	FriendsApi = load("res://modules/dynamic_farm/parcel_friends_api.gd")
	Friends = load("res://modules/dynamic_farm/parcel_friends.gd")
	FriendsPage = load("res://scenes/dynamic_farm/friends_page.gd")
	FriendUi = load("res://scenes/dynamic_farm/friend_ui.gd")
	AgeGate = load("res://modules/dynamic_farm/age_gate.gd")
	# C-672: the age answer's file, one per process (the project's checkouts on a machine share user://; another run's
	# keep(false) turned this run's answer); removed when the run ends.
	AgeGate.record_path = "user://test_friends_age_%d.json" % OS.get_process_id()
	AgeGate.keep(true)

	# ---- ParcelFriendsApi
	var a: RefCounted = api()
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}, {"handle": "", "name": "x"}, "junk"],
		"incoming": [{"handle": "bbbb2222bbbb2222", "name": null, "at": 7}], "outgoing": []}
	var got = await a.list()
	verify(sent.back() == ["GET", "/parcels/friends", null], "the list: GET /parcels/friends")
	verify(got.friends == [{"handle": "aaaa1111aaaa1111", "name": "Leo", "at": 5}] and got.incoming == [{"handle": "bbbb2222bbbb2222", "name": "", "at": 7}]
		and got.max_friends == 200, "rows checked: a row with no handle is dropped, no name reads \"\" (%s)" % [got])
	answers["/parcels/friends"] = {"ok": false, "json": {}}
	verify(await a.list() == null, "unread: null")
	answers.clear()
	answers["/parcels/friends/request"] = {"ok": true, "json": {"ok": true, "state": "requested"}}
	verify(await a.send_request(4) == {"ok": true, "state": "requested"} and sent.back() == ["POST", "/parcels/friends/request", {"peer": 4}],
		"a request names the room's peer id")
	answers["/parcels/friends/request"] = {"ok": false, "json": {"ok": false, "code": "REQUEST_LIMIT"}}
	verify(await a.send_request(4) == {"ok": false, "code": "REQUEST_LIMIT"}, "a refusal carries the server's code")
	answers["/parcels/friends/request"] = {"ok": false, "json": {}}
	verify(await a.send_request(4) == {"ok": false, "code": "NETWORK"}, "nothing back: NETWORK")
	answers.clear()
	var acc: Dictionary = await a.accept("bbbb2222bbbb2222")
	verify(sent.back() == ["POST", "/parcels/friends/accept", {"handle": "bbbb2222bbbb2222"}] and acc.ok and acc.list is Dictionary,
		"accept names the handle and brings the new list")
	for action in ["decline", "cancel", "remove"]:
		await a.call(action, "cccc3333cccc3333")
		verify(sent.back() == ["POST", "/parcels/friends/" + action, {"handle": "cccc3333cccc3333"}], action + " names the handle")

	# ---- ParcelFriends
	sent.clear()
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}],
		"incoming": [{"handle": "bbbb2222bbbb2222", "name": "Mia", "at": 7}], "outgoing": []}
	var f: Node = service()
	var t1 := toast()
	f.push_sink(t1)
	await frames()
	verify(f.read and f.relation("aaaa1111aaaa1111") == "friend" and f.relation("bbbb2222bbbb2222") == "incoming"
		and f.relation("dddd4444dddd4444") == "none" and f.unread() == 1, "read at once: relations and one unread request")
	verify(t1.current_text() == "", "the first read toasts nothing")
	# a request, held on its way
	held = true
	answers["/parcels/friends/request"] = {"ok": true, "json": {"ok": true, "state": "requested"}}
	f.add(9, "dddd4444dddd4444", "Kim")
	await frames()
	verify(f.pending("dddd4444dddd4444") and f.relation("dddd4444dddd4444") == "none", "on its way: pending, nothing changed yet")
	held = false
	release.emit()
	await frames(3)
	verify(not f.pending("dddd4444dddd4444") and t1.current_text() == "Friend request sent" and sent.any(func(x): return x[1] == "/parcels/friends/request"),
		"kept: `Friend request sent`")
	# the server's list does not have Kim yet (a scripted server): what the next read says wins
	lists.outgoing = [{"handle": "dddd4444dddd4444", "name": "Kim", "at": 9}]
	f.refresh()
	await frames()
	verify(f.relation("dddd4444dddd4444") == "outgoing", "Kim: Requested")
	answers["/parcels/friends/request"] = {"ok": false, "json": {"ok": false, "code": "FRIEND_LIMIT"}}
	f.add(10, "eeee5555eeee5555", "Ray")
	await frames(3)
	verify(t1.current_text() == "Friend list is full" and f.relation("eeee5555eeee5555") == "none", "FRIEND_LIMIT: `Friend list is full`, nothing changes")
	verify(Friends._refusal("PENDING_LIMIT") == Friends.FULL and Friends._refusal("PEER_FRIEND_LIMIT") == Friends.PEER_FULL
		and Friends._refusal("REQUEST_LIMIT") == Friends.TOO_MANY_TODAY and Friends._refusal("NETWORK") == Friends.FAILED,
		"each refusal its line")
	answers["/parcels/friends/request"] = {"ok": true, "json": {"ok": true, "state": "friends"}}
	f.add(10, "eeee5555eeee5555", "Ray")
	await frames(3)
	verify(t1.current_text() == "You and Ray are friends now", "their request met this one: `You and Ray are friends now`")
	answers.clear()
	# later reads: a new request arriving; Kim accepting
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}, {"handle": "dddd4444dddd4444", "name": "Kim", "since": 11}],
		"incoming": [{"handle": "bbbb2222bbbb2222", "name": "Mia", "at": 7}], "outgoing": []}
	t1.dismiss()
	f.refresh()
	await frames()
	verify(t1.current_text() == "You and Kim are friends now", "a request of the player's became a friendship: `You and Kim are friends now`")
	lists.incoming = lists.incoming + [{"handle": "ffff6666ffff6666", "name": null, "at": 12}]
	f._line_due_ms = 0   # (C-561: a later read's line waits for the one showing; here Kim's has had its time)
	f.refresh()
	await frames()
	verify(t1.current_text() == "Traveller ffff wants to be friends" and f.unread() == 2, "a new request: `<name> wants to be friends` (%s)" % t1.current_text())
	# the newest visible sink gets the line; a hidden one is skipped
	var t2 := toast()
	f.push_sink(t2)
	t1.dismiss()
	f.say("x")
	verify(t2.current_text() == "x" and t1.current_text() == "", "the newest sink shows the line")
	t2.get_parent().hide()
	f.say("y")
	verify(t1.current_text() == "y", "a hidden sink is passed over")
	f.pop_sink(t2)

	# ---- the room: name card and drawer
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var online: Node = load("res://modules/p0/p0_online.gd").new()
	online.transport = func(_m): pass
	root.add_child(online)
	online.crowd = FakeCrowd.new()
	root.add_child(online.crowd)
	online._message(JSON.stringify({"t": "joined", "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 5, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen"},
		{"id": 4, "player": "aaaa1111aaaa1111", "name": "Leo"}, {"id": 5, "player": "bbbb2222bbbb2222", "name": "Mia"},
		{"id": 6, "player": "9999000099990000", "name": "Ana"}, {"id": 7, "player": "dddd4444dddd4444", "name": "Kim"}]}))
	var layer: Control = RoomSafety.new()
	layer.friends = f
	view.add_child(layer)
	layer.setup(online, load("res://modules/dynamic_farm/parcel_safety_api.gd").new(), "Aquatic Park")
	await frames()
	verify(layer.rows().map(func(r): return [r.name, r.get("friend", "")]) == [["Sen", ""], ["Leo", "friend"], ["Mia", "incoming"], ["Ana", "none"], ["Kim", "friend"]],
		"each row's relation from the server's lists")
	layer.open_people()
	await frames()
	var rows: Array = layer.people.find_child("People", true, false).get_children().filter(func(c): return c is HBoxContainer)
	var icons: Array = rows.slice(1).map(func(r): return r.find_child("FriendIcon", true, false))
	verify(icons.map(func(i): return i.state) == ["friend", "incoming", "none", "friend"]
		and icons.map(func(i): return i.spoken()) == ["Message", "Accept", "Add friend", "Message"], "the icons' states and their spoken names")
	# SEN-C-681: SEN-C-680's clay glyphs; Requested and Message only a mid grey (V-2453), Accept's Ø8 hint dot.
	var looks := {}
	for st: String in ["none", "outgoing", "incoming", "friend"]:
		var key = FriendUi.FriendIcon.new(st)
		looks[st] = key.look()
		key.free()
	verify(looks.none.glyph.resource_path == "res://assets/ui/v3/sys/icon_sys_friend_add.png"
		and looks.outgoing.glyph.resource_path == "res://assets/ui/v3/sys/icon_sys_friend_requested.png"
		and looks.incoming.glyph.resource_path == "res://assets/ui/v3/sys/icon_sys_friend_accept.png"
		and looks.friend.glyph.resource_path == "res://assets/ui/v3/sys/icon_sys_friend_message.png", "the four states show SEN-C-680's glyphs")
	verify(looks.none.tint == Color.WHITE and looks.incoming.tint == Color.WHITE
		and [looks.outgoing.tint, looks.friend.tint].all(func(t: Color): return t.get_luminance() >= 0.6 and t.get_luminance() <= 0.7),
		"Requested and Message keep the clay light, a 0.6–0.7 grey, not near black")
	verify(looks.incoming.hint and not looks.none.hint and not looks.outgoing.hint and not looks.friend.hint
		and FriendUi.FriendIcon.HINT == 8.0, "only Accept carries the Ø8 hint dot, which tells it from Add friend")
	verify(rows[0].find_child("Face", true, false) != null and rows[0].find_child("You", true, false) != null
		and rows[0].find_child("FriendIcon", true, false) == null, "the player's own row: face, name, `You`, no icon")
	held = true
	answers["/parcels/friends/request"] = {"ok": true, "json": {"ok": true, "state": "requested"}}
	icons[2].pressed.emit()   # Ana
	await frames()
	verify(sent.back() == ["POST", "/parcels/friends/request", {"peer": 6}] and icons[2].busy and icons[2].disabled,
		"Add friend sends Ana's peer id; the icon turns, no second tap")
	lists.outgoing = [{"handle": "9999000099990000", "name": "Ana", "at": 13}]
	held = false
	release.emit()
	await frames(4)
	verify(icons[2].state == "outgoing" and not icons[2].busy and icons[2].disabled and layer.toast.current_text() == "Friend request sent",
		"sent: Requested, grey and not tappable; the room's toast says so (2B)")
	answers.clear()
	icons[1].pressed.emit()   # Mia: accept
	await frames(4)
	verify(sent.any(func(x): return x == ["POST", "/parcels/friends/accept", {"handle": "bbbb2222bbbb2222"}]), "Accept names Mia's handle (2C)")
	verify(layer.toast.current_text() == "You and Mia are friends now", "`You and Mia are friends now`")
	icons[0].pressed.emit()   # Leo: a friend → the chat (C-525)
	await frames()
	verify(is_instance_valid(layer.chat_page) and layer.is_open() and layer.chat_page.handle == "aaaa1111aaaa1111"
		, "a friend's icon opens the chat with them over the room (2D → 3A; the terms agreed already)")
	verify(layer.back() and not is_instance_valid(layer.chat_page), "Back closes it")
	await frames()
	layer.close()

	# ---- the Friends page
	sent.clear()
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}, {"handle": "dddd4444dddd4444", "name": "Kim", "since": 11}],
		"incoming": [{"handle": "ffff6666ffff6666", "name": "Tom", "at": 12}], "outgoing": [{"handle": "9999000099990000", "name": "Ana_Rose", "at": 13}]}
	f.refresh()
	await frames()
	var page: Control = FriendsPage.new(f)
	view.add_child(page)
	await frames(3)
	verify(page.header.title == "Friends" and page.tabs.half(0).name == "Friends" and page.tabs.half(1).name == "Requests", "`Friends`, its two tabs")
	verify(page.tabs.count_text(1) == "1" and page.tabs.count_text(0) == "", "Requests carries the 1 request; Friends no number (no messages yet)")
	verify(page.shown() == ["f_aaaa1111aaaa1111", "f_dddd4444dddd4444"], "Friends: a row each, the server's order (%s)" % [page.shown()])
	var leo_row: Control = page.list.get_node("f_aaaa1111aaaa1111")
	verify(is_equal_approx(leo_row.custom_minimum_size.y, 64.0) and leo_row.find_child("Name", true, false).text == "Leo"
		and leo_row.find_child("Face", true, false).online == null, "64 high, face and name; no online dot without the server's word")
	page.show_tab(1)
	await frames()
	verify(page.shown() == ["h_received", "i_ffff6666ffff6666", "h_sent", "o_9999000099990000"], "Requests: Received, then Sent (%s)" % [page.shown()])
	var tom: Control = page.list.get_node("i_ffff6666ffff6666")
	verify(tom.find_child("Accept", true, false) != null and tom.find_child("Decline", true, false) != null, "received: Accept and Decline")
	var ana: Control = page.list.get_node("o_9999000099990000")
	verify(ana.find_child("Requested", true, false).text == "Requested" and ana.find_child("Cancel", true, false) != null, "sent: `Requested` and Cancel")
	held = true
	tom.find_child("Accept", true, false).activated.emit()
	await frames()
	tom = page.list.get_node("i_ffff6666ffff6666")
	verify(tom.find_child("Accept", true, false).phase == CommandLifecycle.State.PENDING and tom.find_child("Decline", true, false).disabled,
		"Accept on its way: the dots, Decline off")
	lists.incoming = []
	lists.friends = lists.friends + [{"handle": "ffff6666ffff6666", "name": "Tom", "since": 14}]
	held = false
	release.emit()
	await frames(3)
	verify(sent.back() == ["POST", "/parcels/friends/accept", {"handle": "ffff6666ffff6666"}] and page.shown() == ["h_sent", "o_9999000099990000"]
		and page.toast.current_text() == "You and Tom are friends now", "accepted: the row folds away, the page's toast says so")
	verify(page.tabs.count_text(1) == "", "no requests left: no number")
	lists.outgoing = []
	page.list.get_node("o_9999000099990000").find_child("Cancel", true, false).pressed.emit()
	await frames(3)
	verify(sent.back() == ["POST", "/parcels/friends/cancel", {"handle": "9999000099990000"}] and page.shown() == ["e_requests"]
		and page.list.get_node("e_requests").text == "No requests", "Cancel: none left, `No requests`")
	await create_timer(0.3).timeout
	verify(page.list.get_children().size() == 1, "the rows that went are gone once folded")
	# a friend's row: the chat (C-525)
	page.show_tab(0)
	await frames()
	page.list.get_node("f_aaaa1111aaaa1111").pressed.emit()
	await frames()
	verify(is_instance_valid(page.chat) and page.chat.handle == "aaaa1111aaaa1111" and not page.has_method("menu_node"),
		"a friend's row opens the chat with them over the page (C-525; no row menu)")
	page.back()
	await frames()
	verify(not is_instance_valid(page.chat) and page.is_inside_tree(), "Back closes the chat, the page stays")
	AgeGate.keep(false)
	page.list.get_node("f_aaaa1111aaaa1111").pressed.emit()
	await frames()
	verify(not is_instance_valid(page.chat), "held back by the age page: no chat, nothing said (as the room's chat bar)")
	AgeGate.keep(true)
	var closed := [false]
	page.closed.connect(func(): closed[0] = true)
	page.back()
	verify(closed[0], "‹ / Back: closed")
	page.queue_free()
	lists = {"friends": [], "incoming": [], "outgoing": []}
	f.refresh()
	await frames()
	var empty: Control = FriendsPage.new(f)
	view.add_child(empty)
	await frames(3)
	verify(empty.shown() == ["e_friends"] and empty.list.get_node("e_friends").text == "No friends yet", "no friends: `No friends yet` (1E)")
	empty.queue_free()

	# ---- the profile's `Friends` row and the HUD dot
	lists.incoming = [{"handle": "ffff6666ffff6666", "name": "Tom", "at": 12}]
	f.refresh()
	await frames()
	var ProfilePage: GDScript = load("res://scenes/dynamic_farm/parcel_profile_page.gd")
	var profile: Control = ProfilePage.new({"profile": {"name": "Sen"}, "friends": {"count": f.unread()}})
	view.add_child(profile)
	await frames()
	verify(profile.friends_row != null and profile.friends_row.find_child("Title", true, false).text == "Friends"
		and profile.friends_count_text() == "1", "the profile's `Friends ›` row with its number (1B)")
	profile.set_friends_count(0)
	verify(profile.friends_count_text() == "", "0: no number")
	var no_row: Control = ProfilePage.new({"profile": {"name": "Sen"}})
	view.add_child(no_row)
	verify(no_row.friends_row == null, "signed out (no friends in the view): no row, the page as it was")
	profile.queue_free()
	no_row.queue_free()
	var avatar := Control.new()
	avatar.custom_minimum_size = Vector2(52, 52)
	view.add_child(avatar)
	var dot: Control = FriendUi.Dot.new(f)
	dot.pin_to(avatar)
	await frames()
	verify(dot.visible and is_equal_approx(dot.size.x, 16.0), "(%s %s) a request waiting: the Ø12 dot (a 2 white ring) on the avatar (1A)" % [dot.visible, dot.size])
	lists.incoming = []
	f.refresh()
	await frames()
	verify(not dot.visible, "none waiting: no dot")

	await chat_terms_first(view)
	await when_it_reads()
	await switched_off()
	await in_turn()
	await block_reads()
	await chinese_names()

	DirAccess.remove_absolute(AgeGate.record_path)
	print("FRIENDS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

## V-1969: the service under Net reads by itself: once the saved account is taken up at launch (no account_changed),
## every poll_seconds while in front, and the frame after coming back to the front (never inside the notification).
func when_it_reads() -> void:
	var net := TreeNet.new()
	root.add_child(net)
	var f: Node = Friends.new()
	f.name = "Friends"
	f.net = net   # (the real Net autoload is there too, signed out)
	# a scripted social connection: a real one to example.test is refused, and each refusal reads the list (SEN-C-581,
	# checked in test_private_chat.gd); here only the service's own reads are counted
	f.social = load("res://modules/dynamic_farm/parcel_social_link.gd").new()
	f.social.name = "Social"
	f.social.transport = func(_m: Dictionary) -> void: pass
	var now := [1_000_000]
	f.clock = func() -> int: return now[0]
	net.add_child(f)
	var t := toast()
	f.push_sink(t)
	await frames(3)
	verify(net.gets.is_empty() and not f.signed_in() and not f.read, "nobody signed in: nothing read")
	# Net.restore_saved_account(): the saved account is read back, then its token taken up by the client; no signal
	net.account.token = "tok-a"
	net.account.user_id = "u-a"
	await frames(3)
	verify(net.gets.is_empty() and not f.signed_in(), "the saved account read but not taken up yet: nothing read")
	net.lists.incoming = [{"handle": "aaaa1111aaaa1111", "name": "Ava", "at": 1}, {"handle": "bbbb2222bbbb2222", "name": "Bo", "at": 2}]
	net.client.token = "tok-a"
	await frames(3)
	verify(net.gets == [["GET /parcels/friends", true]] and f.read and f.unread() == 2,
		"taken up (no account_changed): read at once, 2 waiting (%s)" % [net.gets])
	verify(t.current_text() == "", "the first read toasts nothing")
	# the poll
	now[0] += int(f.poll_seconds * 1000.0) - 1000
	await frames(3)
	verify(net.gets.size() == 1, "before poll_seconds: no read")
	net.lists.incoming.append({"handle": "cccc3333cccc3333", "name": "Eli", "at": 3})
	now[0] += 1001
	await frames(3)
	verify(net.gets.size() == 2 and f.unread() == 3 and t.current_text() == "Eli wants to be friends",
		"poll_seconds after the last read: read again, `Eli wants to be friends` (%s, %s)" % [net.gets.size(), t.current_text()])
	await frames(3)
	verify(net.gets.size() == 2, "one read per poll")
	# away and back: the notification reaches Net (busy with it) first; the read waits for the next frame
	net.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	net.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	now[0] += int(f.poll_seconds * 1000.0) * 3
	await frames(3)
	verify(net.gets.size() == 2, "in the background: no poll")
	net.lists.outgoing = []
	net.lists.friends = [{"handle": "dddd4444dddd4444", "name": "Bram", "since": 4}]
	f.outgoing = [{"handle": "dddd4444dddd4444", "name": "Bram", "at": 4}]   # as if the player had asked Bram
	net.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	net.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	verify(net.gets.size() == 2, "nothing sent from inside the notification")
	await frames(3)
	verify(net.gets.size() == 3 and net.gets.back() == ["GET /parcels/friends", true] and f.relation("dddd4444dddd4444") == "friend"
		and t.current_text() == "You and Bram are friends now",
		"back in front: read on the next frame, its request in the tree; `You and Bram are friends now` (%s)" % [net.gets])
	net.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	net.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	await frames(3)
	verify(net.gets.size() == 3, "a focus pair within %d ms: no second read" % f.RESUME_GAP_MS)
	# another account (sign in on the panel emits account_changed; the frame's look catches it either way)
	net.lists = {"friends": [], "incoming": [], "outgoing": [], "max_friends": 200}
	net.account.token = "tok-b"; net.account.user_id = "u-b"; net.client.token = "tok-b"
	await frames(3)
	verify(net.gets.size() == 4 and f.unread() == 0 and f.relation("dddd4444dddd4444") == "none", "another account: its own lists read")
	net.account.token = ""; net.account.user_id = ""; net.client.token = ""
	net.account_changed.emit(false)
	verify(not f.read and f.friends.is_empty() and f.unread() == 0, "signed out: the lists are empty at once")
	now[0] += int(f.poll_seconds * 1000.0) * 2
	await frames(3)
	verify(net.gets.size() == 4, "signed out: no poll")
	net.queue_free()
	t.get_parent().queue_free()

## C-561: a service on a server whose friends switch is `on[0]` (off: every friends route answers Fastify's bare 404).
func switch_service(on: Array, now: Array) -> Node:
	var f: Node = Friends.new()
	f.net = FakeNet.new()
	f.clock = func() -> int: return now[0]
	f.terms_api = terms_api()   # (SEN-C-557's chat terms: agreed, as terms_agreed)
	f.dms = DmsStub.new()
	f.api = FriendsApi.new()
	f.api.request = func(method: String, path: String, body) -> Dictionary:
		sent.append([method, path, body])
		if not on[0]: return {"ok": false, "status": 404, "json": {"message": "Route %s:/v1%s not found" % [method, path], "error": "Not Found", "statusCode": 404}}
		if path.ends_with("/request"): return {"ok": true, "status": 200, "json": {"ok": true, "state": "requested"}}
		return {"ok": true, "status": 200, "json": {"ok": true, "friends": lists.friends, "incoming": lists.incoming, "outgoing": lists.outgoing, "max_friends": 200}}
	root.add_child(f)
	return f

func switched_off() -> void:
	# ---- the API: a bare 404 is the switch off; the friends' own 404s keep their code
	sent.clear()
	var a: RefCounted = api()
	answers["/parcels/friends"] = {"ok": false, "status": 404, "json": {"message": "Route GET:/v1/parcels/friends not found", "error": "Not Found", "statusCode": 404}}
	verify(await a.list() == FriendsApi.OFF, "the list's 404: OFF (the switch off)")
	answers["/parcels/friends"] = {"ok": false, "status": 0, "json": {}}
	verify(await a.list() == null, "nothing back: still null (unread), not OFF")
	answers["/parcels/friends/accept"] = {"ok": false, "status": 404, "json": {"error": "Not Found", "statusCode": 404}}
	verify(await a.accept("x") == {"ok": false, "code": "OFF"}, "an action's bare 404: OFF")
	answers["/parcels/friends/accept"] = {"ok": false, "status": 404, "json": {"ok": false, "code": "NOT_FOUND"}}
	verify(await a.accept("x") == {"ok": false, "code": "NOT_FOUND"}, "the friends' own 404 keeps NOT_FOUND")
	answers.clear()

	# ---- the service, off: nothing shows, nothing is said, no poll
	sent.clear()
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}], "incoming": [{"handle": "bbbb2222bbbb2222", "name": "Mia", "at": 7}], "outgoing": []}
	var on := [false]
	var now := [5_000_000]
	var f: Node = switch_service(on, now)
	var t := toast()
	f.push_sink(t)
	verify(f.enabled == null and not f.shows(), "before any answer: nothing shows (no entry for a moment on an off server)")
	await frames(3)
	verify(f.enabled == false and not f.shows() and not f.read and f.unread() == 0 and t.current_text() == "",
		"off (404): nothing shows, no unread, no line")
	var gets := sent.size()
	now[0] += int(f.poll_seconds * 1000.0) * 3
	await frames(3)
	verify(sent.size() == gets, "off: no poll")
	f.add(9, "dddd4444dddd4444", "Kim")
	f.accept("bbbb2222bbbb2222")
	await frames()
	verify(sent.size() == gets and t.current_text() == "", "off: the actions send nothing and say nothing")

	# the room: the card and the rows without the friend icon; `···` stays
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var online: Node = load("res://modules/p0/p0_online.gd").new()
	online.transport = func(_m): pass
	root.add_child(online)
	online.crowd = FakeCrowd.new()
	root.add_child(online.crowd)
	online._message(JSON.stringify({"t": "joined", "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 3, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen"},
		{"id": 4, "player": "aaaa1111aaaa1111", "name": "Leo"}, {"id": 6, "player": "9999000099990000", "name": "Ana"}]}))
	var layer: Control = RoomSafety.new()
	layer.friends = f
	view.add_child(layer)
	layer.setup(online, load("res://modules/dynamic_farm/parcel_safety_api.gd").new(), "Aquatic Park")
	await frames(3)
	gets = sent.size()   # (the room read once as it opened)
	verify(not layer.friends_shown() and layer.rows().slice(1).all(func(r): return r.friend_icon == false), "off: the rows carry no friend icon")
	layer.open_people()
	await frames()
	var rows: Array = layer.people.find_child("People", true, false).get_children().filter(func(c): return c is HBoxContainer)
	verify(rows.slice(1).all(func(r): return not r.find_child("FriendIcon", true, false).visible and r.find_child("More", true, false).visible),
		"off: the people rows are face, name and `···` (Block / Report), no friend icon")
	layer.press_friend(6)
	await frames()
	verify(sent.size() == gets and not is_instance_valid(layer.chat_page), "off: the friend icon's action does nothing")
	layer.stack.close_drawer()
	await frames()
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.position = Vector3(0, 6, 10)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	online.crowd.actors = {4: {"ready": true, "position": Vector3(0, 0, 0)}}
	await frames()
	layer.open_card(4)
	await frames()
	verify(is_instance_valid(layer.card) and not layer.card.friend.visible and layer.card.more.visible and is_equal_approx(layer.card.panel.custom_minimum_size.x, 232.0),
		"off: the name card has no friend icon; `···` and its size stay")
	layer.open_chat(4)
	verify(not is_instance_valid(layer.chat_page), "off: no chat")

	# the profile's row and the HUD dot
	var ProfilePage: GDScript = load("res://scenes/dynamic_farm/parcel_profile_page.gd")
	var profile: Control = ProfilePage.new({"profile": {"name": "Sen"}, "friends": {"count": f.unread(), "on": f.shows()}})
	view.add_child(profile)
	await frames()
	verify(profile.friends_row != null and not profile.friends_row.visible and not profile._friends_gap.visible,
		"off: the profile has no `Friends` row (nor its gap): the page as before")
	var avatar := Control.new()
	avatar.custom_minimum_size = Vector2(52, 52)
	view.add_child(avatar)
	var dot: Control = FriendUi.Dot.new(f)
	dot.pin_to(avatar)
	await frames()
	verify(not dot.visible, "off: no unread dot")

	# on again (the switch turned on, the app back in front): everything comes back, the first read says nothing
	on[0] = true
	f.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	now[0] += Friends.RESUME_GAP_MS
	await frames(3)
	verify(f.enabled == true and f.shows() and f.unread() == 1 and dot.visible and t.current_text() == "",
		"on again (read on coming back): the entries and the dot come back, no line")
	verify(layer.card.friend.visible and layer.card.friend.state == "friend", "on: the name card's friend icon is back")
	profile.set_friends_shown(f.shows())
	verify(profile.friends_row.visible and profile._friends_gap.visible, "on: the profile's row shows")
	layer.open_chat(4)
	await frames()
	verify(is_instance_valid(layer.chat_page), "on: the chat with Leo opens")
	# off while it is open: it closes, quietly; the icon goes
	on[0] = false
	f.refresh()
	await frames(3)
	verify(not is_instance_valid(layer.chat_page) and (not is_instance_valid(layer.card) or not layer.card.friend.visible),
		"turned off meanwhile: the chat closes, the icon goes")
	verify(t.current_text() == "" and layer.toast.current_text() == "" and not dot.visible, "turned off: no line, no dot")
	# off while the chat terms card (SEN-C-557) is up: the card goes, no Friends page, nothing agreed
	on[0] = true
	f.refresh()
	await frames(3)
	terms_agreed = false
	terms_sent.clear()
	f._terms = null
	layer.open_chat(4)
	await frames()
	var terms_card: Control = f.chat_terms().card
	verify(is_instance_valid(terms_card) and terms_card.is_inside_tree() and not is_instance_valid(layer.chat_page), "on, not agreed: the terms card first")
	on[0] = false
	f.refresh()
	await frames(3)
	verify(not (is_instance_valid(terms_card) and terms_card.is_inside_tree()) and not is_instance_valid(layer.chat_page) and terms_posts().is_empty(),
		"turned off with the terms card up: the card goes, no chat, nothing agreed")
	terms_agreed = true
	layer.close()
	view.queue_free()
	world.queue_free()
	online.crowd.queue_free()
	online.queue_free()
	t.get_parent().queue_free()
	f.queue_free()
	await frames()

## C-561 (V-1981): one read with two new requests: Cara, then Dana, each for its own time; the Friends page's toast at
## its foot, clear of the tabs (V-1943, D-1388 5C).
func in_turn() -> void:
	var on := [true]
	var now := [9_000_000]
	lists = {"friends": [], "incoming": [], "outgoing": []}
	var f: Node = switch_service(on, now)
	await frames(3)
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var page: Control = FriendsPage.new(f, 24.0, 20.0)
	view.add_child(page)
	await frames(3)
	lists.incoming = [{"handle": "cccc3333cccc3333", "name": "Cara", "at": 1}, {"handle": "dddd4444dddd4444", "name": "Dana", "at": 2}]
	f.refresh()
	await frames(2)
	verify(page.toast.current_text() == "Cara wants to be friends", "one read, two requests: Cara first (%s)" % page.toast.current_text())
	var first_ms := int(ToastLayer.duration_ms("Cara wants to be friends"))
	now[0] += first_ms - 100
	await frames(2)
	verify(page.toast.current_text() == "Cara wants to be friends", "Cara keeps her time")
	now[0] += 100 + Friends.LINE_GAP_MS
	await frames(2)
	verify(page.toast.current_text() == "Dana wants to be friends", "then Dana (%s)" % page.toast.current_text())
	verify(f.unread() == 2, "the dot and the numbers as before: 2")
	# the toast at the page's foot, clear of the tabs
	var panel: Control = page.toast._panel
	var r := panel.get_global_rect()
	var foot: float = page.get_global_rect().end.y - 20.0 - FriendsPage.TOAST_FOOT
	verify(page.toast.is_pill() and is_equal_approx(r.end.y, foot) and absf(r.get_center().x - page.get_global_rect().get_center().x) <= 1.0,
		"the pill centred, its foot %d over the safe bottom (5C) (%s, %s)" % [FriendsPage.TOAST_FOOT, r, foot])
	verify(not r.intersects(page.tabs.get_global_rect()) and not r.intersects(page.header.get_global_rect()), "it covers neither the tabs nor the header")
	var tab_point: Vector2 = page.tabs.half(1).get_global_rect().get_center()
	verify(not page.toast.covers(tab_point), "a tap on `Requests` reaches the tab while the toast shows")
	view.queue_free()
	f.queue_free()
	await frames()

## C-561 (V-1933 2): a block that went through reads the friends again at once.
func block_reads() -> void:
	sent.clear()
	var on := [true]
	var now := [12_000_000]
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 5}], "incoming": [], "outgoing": []}
	var f: Node = switch_service(on, now)
	await frames(3)
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var online: Node = load("res://modules/p0/p0_online.gd").new()
	online.transport = func(_m): pass
	root.add_child(online)
	online.crowd = FakeCrowd.new()
	root.add_child(online.crowd)
	online._message(JSON.stringify({"t": "joined", "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen"},
		{"id": 4, "player": "aaaa1111aaaa1111", "name": "Leo"}]}))
	var safety: RefCounted = load("res://modules/dynamic_farm/parcel_safety_api.gd").new()
	safety.request = func(_m, _p, _b): return {"ok": true, "json": {"ok": true}}
	var layer: Control = RoomSafety.new()
	layer.friends = f
	view.add_child(layer)
	layer.setup(online, safety, "Aquatic Park")
	await frames(3)
	verify(f.relation("aaaa1111aaaa1111") == "friend", "Leo is a friend")
	layer.confirm_block(4)
	await frames()
	lists.friends = []   # the server unlinks them with the block
	var before := sent.size()
	layer._block(4, "Leo", layer._confirm)
	await frames(3)
	verify(layer.toast.current_text() == "Blocked Leo" and sent.size() > before and sent.back()[1] == "/parcels/friends"
		and f.relation("aaaa1111aaaa1111") == "none", "blocked: the friends read again at once, Leo is gone (no poll waited for)")
	layer.close()
	view.queue_free()
	online.crowd.queue_free()
	online.queue_free()
	f.queue_free()
## SEN-C-557: the chat terms before the chat from the room (C-525) and the Friends page from the profile (C-526's
## ParcelChatTerms, one per sign-in).
func chat_terms_first(view: Control) -> void:
	lists.friends = [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 1}]
	lists.incoming = []
	lists.outgoing = []
	answers.clear()
	terms_agreed = false
	terms_sent.clear()
	var f := service()
	await frames()
	var online: Node = load("res://modules/p0/p0_online.gd").new()
	online.transport = func(_m): pass
	view.add_child(online)
	online._message(JSON.stringify({"t": "joined", "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen"},
		{"id": 4, "player": "aaaa1111aaaa1111", "name": "Leo"}]}))
	var room: Control = RoomSafety.new()
	room.friends = f
	view.add_child(room)
	room.setup(online, load("res://modules/dynamic_farm/parcel_safety_api.gd").new(), "Aquatic Park")
	await frames()
	room.open_chat(4)
	await frames()
	var card: Control = f.chat_terms().card
	verify(is_instance_valid(card) and card.is_inside_tree() and room.is_ancestor_of(card) and room.is_open()
		and not is_instance_valid(room.chat_page), "not agreed: the terms card over the room first, no chat")
	verify(room.get_child(room.get_child_count() - 1) == room.toast, "the room's toast stays over the card")
	card.cancel.pressed.emit()
	await frames()
	verify(not is_instance_valid(room.chat_page) and not room.is_open() and terms_posts().is_empty(), "Not now: no chat, nothing agreed")
	room.open_chat(4)
	await frames()
	card = f.chat_terms().card
	verify(room.back() and not room.is_open(), "Back over the card: Not now")
	await frames()
	verify(not is_instance_valid(room.chat_page) and not (is_instance_valid(card) and card.is_inside_tree()), "Back: the card gone, no chat")
	room.open_chat(4)
	await frames()
	room.close()
	await frames()
	verify(not is_instance_valid(room.chat_page) and not room.is_open(), "leaving the room with the card up: no chat")
	room.open_chat(4)
	await frames()
	card = f.chat_terms().card
	card.consent.checked = true
	card.consent.toggled.emit(true)
	card.go.pressed.emit()
	await frames(3)
	verify(terms_posts() == [["POST", "/parcels/chat/terms", {"version": 1}]] and is_instance_valid(room.chat_page),
		"ticked and Continue: agreed, then the chat")
	room.back()
	await frames()
	terms_sent.clear()
	room.open_chat(4)
	await frames()
	verify(is_instance_valid(room.chat_page) and terms_sent.is_empty(), "agreed this session: straight to the chat, nothing asked")
	room.close()
	room.queue_free()
	online.queue_free()

	# the profile's `Friends` row, a new sign-in (its own ParcelChatTerms)
	terms_agreed = false
	terms_sent.clear()
	var g := service()
	await frames()
	var profile: Control = load("res://scenes/dynamic_farm/parcel_profile.gd").new()
	profile.friends = g
	view.add_child(profile)
	await frames()
	profile.top().friends_row.pressed.emit()
	await frames()
	card = g.chat_terms().card
	verify(is_instance_valid(card) and card.is_inside_tree() and profile.is_ancestor_of(card) and profile.top().name == "ParcelProfilePage",
		"the profile's Friends row, not agreed: the terms card over the profile")
	profile.back()
	await frames()
	verify(profile.top().name == "ParcelProfilePage" and not (is_instance_valid(card) and card.is_inside_tree()) and terms_posts().is_empty(),
		"Back: Not now, still on the profile")
	terms_agreed = true   # agreed on another phone
	profile.top().friends_row.pressed.emit()
	await frames()
	verify(profile.top().get_script() == FriendsPage and g.chat_terms().card == null, "agreed (another phone): no card, straight to the Friends page")
	profile.close()
	await frames()

## C-888 (C-886#73): a Chinese name in the friends' places. Where the system has no Chinese face (iOS: boxes) the
## Friends page's row, the name card, the people drawer's row, the `···` menu's head, the team's Block confirm and the
## report drawer draw Nunito with Noto Sans SC behind it; where it has one (a phone) they keep their style's Nunito as
## before, and an English name keeps it on iOS too. C-894: so do a visit's people drawer title and the name tags.
func chinese_names() -> void:
	const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
	const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
	var ReportDrawer: GDScript = load("res://scenes/dynamic_farm/report_drawer.gd")   # run time: P0Names uses Localization
	const RoomPeopleDrawer := preload("res://scenes/dynamic_farm/room_people_drawer.gd")
	const NameCard := preload("res://scenes/dynamic_farm/name_card.gd")
	const Ui := preload("res://scenes/dynamic_farm/friend_ui.gd")
	const Visit := preload("res://modules/dynamic_farm/parcel_visit.gd")
	var RoomOnline: GDScript = load("res://modules/dynamic_farm/parcel_room_online.gd")
	var system_before: bool = ChatFont.system_cjk
	lists = {"friends": [{"handle": "aaaa1111aaaa1111", "name": "测试D", "since": 5}, {"handle": "dddd4444dddd4444", "name": "Kim", "since": 11}],
		"incoming": [], "outgoing": []}
	var f: Node = service()
	f.refresh()
	await frames()
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	for system in [true, false]:
		ChatFont.system_cjk = system
		var where := "a phone" if system else "iOS"
		var page: Control = FriendsPage.new(f)
		view.add_child(page)
		await frames(3)
		var zh: Label = page.list.get_node("f_aaaa1111aaaa1111").find_child("Name", true, false)
		var en: Label = page.list.get_node("f_dddd4444dddd4444").find_child("Name", true, false)
		verify(zh.text == "测试D" and zh.has_theme_font_override(&"font") != system
			and (zh.get_theme_font(&"font") == ChatFont.cjk(&"extrabold")) != system and not en.has_theme_font_override(&"font"),
			"%s: the Friends page draws 测试D %s; Kim keeps Nunito" % [where, "in its style's Nunito" if system else "in Nunito with Noto Sans SC"])
		page.queue_free()
		var card: Control = NameCard.new("测试D", "aaaa1111aaaa1111")
		var menu: Control = Ui.Menu.new([{"id": "block", "text": "Block"}], "测试D")
		var confirm: Control = VoiceUi.Confirm.new("Block 测试D?", "", "Block", true)
		var people: Control = RoomPeopleDrawer.new("Aquatic Park", [{"peer": 1, "name": "Sen", "self": true},
			{"peer": 4, "name": "测试D", "handle": "aaaa1111aaaa1111", "friend": "friend"}])
		var report: Control = ReportDrawer.new("测试D")
		for c in [people, report]: view.add_child(c)
		await frames()
		var shown := {"the name card": [card.name_label, &"extrabold"], "the `···` menu's head": [menu.find_child("Head", true, false), &"bold"],
			"the Block confirm": [confirm.find_child("Title", true, false), &"extrabold"],
			"the people drawer's row": [people.row_node(4).find_child("Name", true, false), &"extrabold"],
			"the report drawer's title": [report.title, &"extrabold"], "its private note": [report.find_child("Private", true, false), &"regular"]}
		for what in shown:
			var l: Label = shown[what][0]
			verify(l != null and l.text.contains("测试D") and l.has_theme_font_override(&"font") != system
				and (l.get_theme_font(&"font") == ChatFont.cjk(shown[what][1])) != system,
				"%s: %s draws 测试D %s" % [where, what, "in its style's Nunito" if system else "in Nunito with Noto Sans SC"])
		verify(not people.list.get_node("Self").find_child("Name", true, false).has_theme_font_override(&"font"), "%s: Sen's own row keeps Nunito" % where)
		# C-894: a visit's people drawer titled by the owner (`测试D's farm`), and the name tags over the heads
		var visit: Control = RoomPeopleDrawer.new(Visit.FARM_TITLE % "测试D", [])
		view.add_child(visit)
		verify(visit.title.has_theme_font_override(&"font") != system and (visit.title.get_theme_font(&"font") == ChatFont.cjk(&"extrabold")) != system
			and not people.title.has_theme_font_override(&"font"),
			"%s: the people drawer's title `测试D's farm` draws %s; `Aquatic Park` keeps Nunito" % [where, "in its style's Nunito" if system else "in Nunito with Noto Sans SC"])
		visit.queue_free()
		var tags: Control = RoomOnline.NameTags.new()
		view.add_child(tags)
		for id in [1, 2]: tags._fill(tags._tag(id), ["测试D", "Kim"][id - 1], true)
		var zh_tag := tags.tag(1).get_child(0) as Label
		var en_tag := tags.tag(2).get_child(0) as Label
		var tag_w: float = ChatFont.cjk(&"bold").get_string_size("测试D", HORIZONTAL_ALIGNMENT_LEFT, -1, RoomOnline.NameTags.FONT).x
		verify(zh_tag.text == "测试D" and zh_tag.has_theme_font_override(&"font") != system
			and (zh_tag.get_theme_font(&"font") == ChatFont.cjk(&"bold")) != system and (system or zh_tag.custom_minimum_size.x >= floorf(tag_w))
			and not en_tag.has_theme_font_override(&"font"),
			"%s: the name tag 测试D draws %s, sized to it; Kim keeps Nunito" % [where, "in its style's Nunito" if system else "in Nunito with Noto Sans SC"])
		tags.queue_free()
		# C-891 (C-888#32): the service's toast saying the name, and a Block's
		var toast := ToastLayer.new()
		view.add_child(toast)
		f.push_sink(toast)
		for line in [Friends.NOW_FRIENDS % "测试D", "Blocked 测试D"]:
			f.say(line, ToastLayer.Severity.SUCCESS)
			var l := toast.label()
			verify(toast.current_text() == line and l.has_theme_font_override(&"font") != system
				and (l.get_theme_font(&"font") == ChatFont.cjk(&"extrabold")) != system,
				"%s: the toast `%s` draws 测试D %s" % [where, line, "in its style's Nunito" if system else "in Nunito with Noto Sans SC"])
		f.say(Friends.SENT, ToastLayer.Severity.SUCCESS)
		verify(not toast.label().has_theme_font_override(&"font"), "%s: an English toast keeps Nunito" % where)
		f.pop_sink(toast)
		toast.queue_free()
		for c in [card, menu, confirm]: c.free()
		for c in [people, report]: c.queue_free()
		await frames()
	ChatFont.system_cjk = system_before
	view.queue_free()
	f.queue_free()
