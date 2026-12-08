extends SceneTree
## C-524: the dynamic farm's friends on the client (SEN-C-515 D-1388 figures 1, 2 and 5; the owner's SEN-Q-835, R4 by
## SEN-Q-834), headless on a scripted server (ParcelFriendsApi.request) and a scripted room (P0Online fed its messages):
## - ParcelFriendsApi: the paths, the bodies, the list read and checked, the refusals' codes;
## - ParcelFriends: what the lists say (relation, unread), each action sent at once with its key turning, its line on
##   the newest visible toast, refusals mapped to their lines; a later read toasts a new request and a request of the
##   player's that became a friendship; the read the first time toasts nothing;
## - the name card and the people drawer: the friend icon by relation (Add friend → Requested; Accept; Message opens the
##   Friends page), `···` holding Block / Report;
## - the Friends page: Friends / Requests with their numbers, `No friends yet` / `No requests`, Accept / Decline /
##   Cancel, a row folding away, `Remove friend` → `Remove <name>?` → `Removed <name>`;
## - the profile's `Friends` row and its number; the HUD avatar's unread dot;
## - SEN-C-557: the Friends page (from a friend's icon in the room, from the profile's row) opens only once the account
##   agreed to the chat terms (C-526): the terms card first, Not now / Back / leaving open nothing, Continue goes on to
##   the page; agreed (now or on another phone), straight in.
var RoomSafety: GDScript
var FriendsApi: GDScript
var Friends: GDScript
var FriendsPage: GDScript
var FriendUi: GDScript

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
	icons[0].pressed.emit()   # Leo: a friend → the Friends page, until SEN-C-525's chat
	await frames()
	verify(is_instance_valid(layer.friends_page) and layer.is_open(), "a friend's icon opens the Friends page over the room (2D, until the chat)")
	verify(layer.back() and not is_instance_valid(layer.friends_page), "Back closes it")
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
	# Remove friend (until SEN-C-525: the row's menu)
	page.show_tab(0)
	await frames()
	page.list.get_node("f_aaaa1111aaaa1111").pressed.emit()
	await frames()
	var menu: Control = page.menu_node()
	verify(menu != null and menu.texts() == ["Remove friend"]
		and (menu.find_child("Remove", true, false).get_node("Text") as Label).get_theme_color(&"font_color") == UiTokens.COLOR_DANGER,
		"a friend's row: `Remove friend` in red")
	menu.press("remove")
	await frames()
	var c: Control = page.confirm_card()
	verify(c != null and (c.card.find_child("Title", true, false) as Label).text == "Remove Leo?" and not c.card.find_child("Body", true, false).visible
		and c.move.label == "Remove" and c.move.kind == UiCommandButton.Kind.DESTRUCTIVE and c.cancel.label == "Cancel",
		"`Remove Leo?`, no body, Remove in red and Cancel (5B)")
	c.cancelled.emit()
	await frames()
	verify(page.confirm_card() == null and not sent.any(func(x): return x[1] == "/parcels/friends/remove"), "Cancel sends nothing")
	page.list.get_node("f_aaaa1111aaaa1111").pressed.emit()
	await frames()
	page.menu_node().press("remove")
	await frames()
	lists.friends = lists.friends.filter(func(x): return x.handle != "aaaa1111aaaa1111")
	page.confirm_card().move_pressed.emit()
	await frames(3)
	verify(sent.back() == ["POST", "/parcels/friends/remove", {"handle": "aaaa1111aaaa1111"}] and page.toast.current_text() == "Removed Leo"
		and page.confirm_card() == null and not page.shown().has("f_aaaa1111aaaa1111"), "removed: `Removed Leo`, the row goes (5C)")
	answers["/parcels/friends/remove"] = {"ok": false, "json": {}}
	page.list.get_node("f_dddd4444dddd4444").pressed.emit()
	await frames()
	page.menu_node().press("remove")
	await frames()
	page.confirm_card().move_pressed.emit()
	await frames(3)
	verify(page.toast.current_text() == "Didn't go through · try again" and page.shown().has("f_dddd4444dddd4444"),
		"a failure: the network's line, Kim stays")
	answers.clear()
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

## SEN-C-557: the chat terms before the Friends page (C-526's ParcelChatTerms, one per sign-in).
func chat_terms_first(view: Control) -> void:
	lists.friends = [{"handle": "aaaa1111aaaa1111", "name": "Leo", "since": 1}]
	lists.incoming = []
	lists.outgoing = []
	answers.clear()
	terms_agreed = false
	terms_sent.clear()
	var f := service()
	await frames()
	var room: Control = RoomSafety.new()
	room.friends = f
	view.add_child(room)
	await frames()
	room.open_friends()
	await frames()
	var card: Control = f.chat_terms().card
	verify(is_instance_valid(card) and card.is_inside_tree() and room.is_ancestor_of(card) and room.is_open()
		and not is_instance_valid(room.friends_page), "not agreed: the terms card over the room first, no Friends page")
	verify(room.get_child(room.get_child_count() - 1) == room.toast, "the room's toast stays over the card")
	card.cancel.pressed.emit()
	await frames()
	verify(not is_instance_valid(room.friends_page) and not room.is_open() and terms_posts().is_empty(), "Not now: no Friends page, nothing agreed")
	room.open_friends()
	await frames()
	card = f.chat_terms().card
	verify(room.back() and not room.is_open(), "Back over the card: Not now")
	await frames()
	verify(not is_instance_valid(room.friends_page) and not (is_instance_valid(card) and card.is_inside_tree()), "Back: the card gone, no Friends page")
	room.open_friends()
	await frames()
	room.close()
	await frames()
	verify(not is_instance_valid(room.friends_page) and not room.is_open(), "leaving the room with the card up: no Friends page")
	room.open_friends()
	await frames()
	card = f.chat_terms().card
	card.consent.checked = true
	card.consent.toggled.emit(true)
	card.go.pressed.emit()
	await frames(3)
	verify(terms_posts() == [["POST", "/parcels/chat/terms", {"version": 1}]] and is_instance_valid(room.friends_page),
		"ticked and Continue: agreed, then the Friends page")
	room.back()
	await frames()
	terms_sent.clear()
	room.open_friends()
	await frames()
	verify(is_instance_valid(room.friends_page) and terms_sent.is_empty(), "agreed this session: straight to the Friends page, nothing asked")
	room.close()
	room.queue_free()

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
