extends SceneTree
## C-525: private messages on the client (SEN-C-515 D-1388 figures 3 and 5; the server SEN-C-523), headless on a scripted
## server (the friends' and the chat's HTTP stand-ins) and a scripted social connection (ParcelSocialLink with a
## transport: what it sends is kept, the server's messages are handed in). Checked:
## - ParcelDmsApi: the paths and bodies, the history read and checked, report / block answers;
## - ParcelSocialLink: open, ping, the retries' waits, 4001 / 4003 stopping it, nothing sent while away;
## - ParcelFriends with the connection: open while signed in and in front, closed in the background and open again on
##   resume; presence, unread counts, a friend removed, the requests' count and a message pushed; the poll waiting while
##   it is open; unread() with the messages;
## - the chat page: opened only after the age page and the terms; the history with its day capsule and times, read as it
##   opens; sending (faded with a clock, then kept as the server cleaned it); FILTERED / TOO_FAST / MUTED / NOT_FRIEND /
##   TERMS_REQUIRED / a failure / no answer / the connection dropping; a tap re-sending with the same nonce; a message
##   coming in and read; `···` with Remove friend / Block / Report; Remove and Block closing it with their line where it
##   was opened; Report with `Offensive chat` and `Attach messages`; the long press; the keyboard; older messages.
## - SEN-C-581: a close before the connection opened says `refused`; the service then reads its list — 401 stops the
##   connection and the poll till the next resume (no reconnect every 30 s), 404 turns the friends off — at most every
##   REFUSED_READ_MS; a re-send refused (TOO_FAST) before the first send's `ok` comes back as sent, once, its words out of
##   the field and the countdown off; a message whose answer was lost while away shows once when the latest page has it
##   (its nonce), a late `ok` for it adds nothing; the sign-in's mute shared (told elsewhere: the strip at once).
##   godot --headless --path . --script res://tests/dynamic_farm/test_private_chat.gd
var Friends: GDScript
var FriendsApi: GDScript
var DmsApi: GDScript
var Link: GDScript
var ChatPage: GDScript
var FriendsPage: GDScript
var AgeGate: GDScript

class FakeAccount extends RefCounted:
	var on := true
	func signed_in() -> bool: return on
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	var account := FakeAccount.new()
	var client = null

## The Terms gate as ParcelChatTerms is asked: `agree`, counted; refused() counted.
class TermsStub extends RefCounted:
	var asked := 0
	var refusals := 0
	var agree := true
	var toast: ToastLayer
	func ensure(_layer: Control) -> bool:
		asked += 1
		await Engine.get_main_loop().process_frame
		return agree
	func refused() -> void: refusals += 1

var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(150.0).timeout.connect(func():
		print("FAIL timed out")
		print("PRIVATE_CHAT checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## The scripted HTTP: each request noted; `answers[path]` → {ok, json}, else the lists / an empty history.
var sent: Array = []
var answers := {}
var lists := {"friends": [], "incoming": [], "outgoing": []}
var history := {}   # handle → [{id, mine, text, at}] oldest first
var page_size := 3
func request(method: String, path: String, body) -> Dictionary:
	sent.append([method, path, body])
	await process_frame
	if answers.has(path): return answers[path]
	if path == "/parcels/friends": return {"ok": true, "json": lists.merged({"ok": true, "max_friends": 200})}
	if path.begins_with("/parcels/dms?with="):
		var q := path.split("with=")[1]
		var handle := q.split("&")[0]
		var before := int(q.split("before=")[1]) if q.contains("before=") else 0
		var all: Array = history.get(handle, [])
		var older := all.filter(func(m): return before == 0 or not (m is Dictionary) or int(m.get("id", 0)) < before)
		var page := older.slice(maxi(0, older.size() - page_size))
		return {"ok": true, "json": {"ok": true, "messages": page, "more": older.size() > page.size(), "last_read": 0}}
	return {"ok": true, "json": {"ok": true}}

func api(script: GDScript) -> RefCounted:
	var a: RefCounted = script.new()
	a.request = request
	return a

## What the scripted connection sent.
var wire: Array = []
func service() -> Node:
	var f: Node = Friends.new()
	f.net = FakeNet.new()
	f.api = api(FriendsApi)
	f.dms = api(DmsApi)
	f.terms = TermsStub.new()
	f.social = Link.new()
	f.social.name = "Social"
	f.social.transport = func(m: Dictionary): wire.append(m)
	root.add_child(f)
	return f

func host() -> Control:
	var h := Control.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(h)
	return h

const LEO := "aaaa1111aaaa1111"
const MIA := "bbbb2222bbbb2222"
const DAY := 86400000

func _run() -> void:
	Friends = load("res://modules/dynamic_farm/parcel_friends.gd")
	FriendsApi = load("res://modules/dynamic_farm/parcel_friends_api.gd")
	DmsApi = load("res://modules/dynamic_farm/parcel_dms_api.gd")
	Link = load("res://modules/dynamic_farm/parcel_social_link.gd")
	ChatPage = load("res://scenes/dynamic_farm/chat_page.gd")
	FriendsPage = load("res://scenes/dynamic_farm/friends_page.gd")
	AgeGate = load("res://modules/dynamic_farm/age_gate.gd")
	AgeGate.record_path = "user://test_private_chat_age.json"
	AgeGate.keep(true)
	await the_api()
	await the_link()
	var f := await the_service()
	await the_chat(f)
	await leaving(f)
	await refused_handshake()
	await sent_once()
	print("PRIVATE_CHAT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

# ---------------------------------------------------------------- ParcelDmsApi
func the_api() -> void:
	var a: RefCounted = api(DmsApi)
	page_size = 10
	history[LEO] = [{"id": 1, "mine": false, "text": "hi", "at": 5}, {"id": 2, "mine": true, "text": "yo", "at": 6}, "junk", {"id": 0, "text": "x"}]
	var got = await a.history(LEO)
	verify(sent.back() == ["GET", "/parcels/dms?with=" + LEO, null] and got.messages == [{"id": 1, "mine": false, "text": "hi", "at": 5},
		{"id": 2, "mine": true, "text": "yo", "at": 6}] and not got.more, "history: GET /parcels/dms?with=<handle>, rows checked (%s)" % [got])
	await a.history(LEO, 7)
	verify(sent.back()[1] == "/parcels/dms?with=%s&before=7" % LEO, "older: &before=<first id>")
	answers["/parcels/dms?with=" + MIA] = {"ok": false, "json": {"ok": false, "code": "NOT_FOUND"}}
	verify((await a.history(MIA)) == {"gone": true}, "not a friend (404): gone")
	answers.clear()
	verify(await a.read(LEO, 2) and sent.back() == ["POST", "/parcels/dms/read", {"with": LEO, "id": 2}], "read: POST /parcels/dms/read {with, id}")
	verify(await a.report(LEO, "offensive_message", [1]) == "sent" and sent.back() == ["POST", "/parcels/dms/report",
		{"with": LEO, "reason": "offensive_message", "messages": [1]}], "report: POST /parcels/dms/report {with, reason, messages}")
	verify(await a.report(LEO, "other") == "sent" and not sent.back()[2].has("messages"), "no messages ticked: none sent")
	answers["/parcels/dms/report"] = {"ok": true, "json": {"ok": true, "already": true}}
	verify(await a.report(LEO, "harassment") == "already", "already reported: already")
	answers["/parcels/dms/report"] = {"ok": false, "json": {"ok": false, "code": "REPORT_LIMIT"}}
	verify(await a.report(LEO, "harassment") == "limit", "REPORT_LIMIT: limit")
	answers["/parcels/dms/report"] = {"ok": false, "json": {}}
	verify(await a.report(LEO, "harassment") == "failed", "nothing back: failed")
	answers.clear()
	verify(await a.block(LEO) == "blocked" and sent.back() == ["POST", "/parcels/dms/block", {"with": LEO}], "block: POST /parcels/dms/block {with}")
	answers["/parcels/dms/block"] = {"ok": false, "json": {"ok": false, "code": "NOT_FOUND"}}
	verify(await a.block(LEO) == "gone", "block, not a friend: gone")
	answers.clear()
	history.clear()
	page_size = 3

# ---------------------------------------------------------------- ParcelSocialLink
func the_link() -> void:
	verify(Link.url_for(ApiClient.new("https://example.test/v1")) == "wss://example.test/v1/parcels/social", "the address: wss://…/v1/parcels/social")
	var l: Node = Link.new()
	var now := [1000]
	l.clock = func() -> int: return now[0]
	var out: Array = []
	l.transport = func(m: Dictionary): out.append(m)
	var got: Array = []
	l.message.connect(func(m): got.append(m))
	root.add_child(l)
	l.start("test://social", "tok")
	verify(l.running() and not l.connected and not l.send({"t": "dm"}), "started, not open yet: nothing sent")
	l.open_now()
	verify(l.connected and l.send({"t": "x"}) and out.back() == {"t": "x"}, "open: sent")
	now[0] += int(Link.PING_S * 1000.0)
	await frames()
	verify(out.back().get("t") == "ping", "a ping every %d s" % Link.PING_S)
	l.receive("{\"t\":\"hello\",\"protocol\":1}")
	l.receive("not json")
	verify(got == [{"t": "hello", "protocol": 1.0}], "the server's messages handed on, a broken one dropped")
	l.closed_now(1006)
	verify(not l.connected and l.running(), "dropped: tried again")
	var tries: Array = []
	for i in 6:
		var at: int = l._retry_at
		tries.append((at - now[0]) / 1000)
		now[0] = at
		await frames()
		l.closed_now(1006)
	verify(tries == [1, 2, 5, 10, 30, 30], "the waits: 1, 2, 5, 10, 30, 30 s (%s)" % [tries])
	l.open_now()
	l.closed_now(4001)
	verify(not l.running() and l.stopped_for == "SESSION_REPLACED", "4001 (another phone): stopped")
	l.start("test://social", "tok")
	l.open_now()
	l.closed_now(4003)
	verify(not l.running() and l.stopped_for == "UNAUTHENTICATED", "4003 (the token): stopped")
	l.queue_free()

# ---------------------------------------------------------------- SEN-C-581
## The handshake refused (a close before it opened): `refused`; the service reads its list and the answer says why.
func refused_handshake() -> void:
	var l: Node = Link.new()
	l.transport = func(_m: Dictionary): pass
	root.add_child(l)
	var refusals := [0]
	l.refused.connect(func(): refusals[0] += 1)
	l.start("test://social", "tok")
	l.closed_now(-1)
	verify(refusals[0] == 1 and l.running() and l.stopped_for == "", "closed before it ever opened (refused at the handshake): `refused`, tried again")
	l.open_now()
	l.closed_now(1006)
	verify(refusals[0] == 1 and l.running(), "dropped after it opened: not refused, tried again")
	l.stop_for("UNAUTHENTICATED")
	verify(not l.running() and l.stopped_for == "UNAUTHENTICATED", "stop_for: stopped, its reason kept")
	l.queue_free()

	answers.clear()
	lists = {"friends": [{"handle": LEO, "name": "Leo", "since": 5}], "incoming": [], "outgoing": []}
	var f := service()
	var now := [5_000_000]
	f.clock = func() -> int: return now[0]
	await frames(3)
	verify(f.social.running() and f.shows(), "signed in, the list read: the connection opening")
	var reads := func() -> int: return sent.filter(func(x): return x[1] == "/parcels/friends").size()
	var before: int = reads.call()
	answers["/parcels/friends"] = {"ok": false, "status": 401, "json": {"ok": false, "code": "UNAUTHENTICATED"}}
	f.social.closed_now(-1)
	await frames(3)
	verify(reads.call() == before + 1 and f.token_refused() and not f.social.running(),
		"refused, the list read answers 401: the connection stopped as for 4003, not tried again (V-2026)")
	f.social._process(0.0)
	now[0] += int(f.poll_seconds * 1000.0) * 2
	await frames(3)
	verify(reads.call() == before + 1 and not f.social.running(), "the token no longer good: no reconnect, no poll")
	answers.clear()
	f.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	f.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	await frames(3)
	verify(f.social.running() and not f.token_refused(), "back in front: tried again (a new sign-in or token may be there)")
	before = reads.call()
	f.social.closed_now(-1)
	await frames(3)
	f.social.closed_now(-1)
	await frames(3)
	verify(reads.call() == before + 1 and f.social.running(), "refused (the list reads fine: tried again), then again within %d ms: one read" % f.REFUSED_READ_MS)
	now[0] += f.REFUSED_READ_MS
	answers["/parcels/friends"] = {"ok": false, "status": 404, "json": {"message": "Route GET:/v1/parcels/friends not found"}}
	f.social.closed_now(-1)
	await frames(3)
	verify(reads.call() == before + 2 and f.enabled == false and not f.shows() and not f.social.running(),
		"refused with the friends switch turned off (404): the friends go at once, not at the next poll (V-2075)")
	answers.clear()
	f.queue_free()
	await frames()

## A message sent again shows once (V-2035 2); the mute shared with the room.
func sent_once() -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	lists = {"friends": [{"handle": LEO, "name": "Leo", "since": 5}], "incoming": [], "outgoing": []}
	history[LEO] = [{"id": 40, "mine": false, "text": "hey", "at": now - 1000}]
	page_size = 10
	var f := service()
	await frames(3)
	f.social.open_now()
	var h := host()
	var page: Control = await ChatPage.open_over(h, f, LEO)
	await frames(4)
	page.send("this one will stall")
	var m: Dictionary = page.messages.back()
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": m.nonce, "ok": false, "code": "UNAVAILABLE"}))
	await frames()
	page.retry(m.key)
	# the re-send answered first (before C-581's server fix: its repeat rule), then the first send's ok
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": m.nonce, "ok": false, "code": "TOO_FAST", "retry_after": 28}))
	await frames()
	verify(not page.messages.has(m) and page.field.text == "this one will stall" and page.waiting_s() > 0, "the re-send refused: taken away, the words back, counting down")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": m.nonce, "ok": true, "id": 41, "at": now, "text": "this one will stall"}))
	await frames()
	verify(page.messages.filter(func(x): return int(x.id) == 41).size() == 1 and m.state == "sent" and page.messages.back() == m
		and page.field.text == "" and page.waiting_s() == 0, "then its ok: back as sent, once; the words out of the field, the countdown off")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": m.nonce, "ok": true, "id": 41, "at": now, "text": "this one will stall"}))
	await frames()
	verify(page.messages.filter(func(x): return int(x.id) == 41).size() == 1, "the same ok again: still one")
	# sent, the answer lost while away: the latest page has it (with its nonce) — one message, sent
	page.send("lost answer")
	var n: Dictionary = page.messages.back()
	f.social.closed_now(1006)
	await frames()
	verify(n.state == "failed", "the connection dropped: `Not sent`")
	history[LEO] = [{"id": 40, "mine": false, "text": "hey", "at": now - 1000}, {"id": 41, "mine": true, "text": "this one will stall", "at": now, "nonce": m.nonce},
		{"id": 42, "mine": true, "text": "lost answer", "at": now, "nonce": n.nonce}]
	f.social.open_now()
	await frames(4)
	var lost: Array = page.messages.filter(func(x): return x.text == "lost answer")
	verify(lost.size() == 1 and lost[0].id == 42 and lost[0].state == "sent" and page.messages.filter(func(x): return int(x.id) == 41).size() == 1,
		"back: the latest page has it, shown once and sent (%s)" % [page.messages.map(func(x): return [x.id, x.state])])
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": n.nonce, "ok": true, "id": 42, "at": now, "text": "lost answer"}))
	await frames()
	verify(page.messages.filter(func(x): return x.text == "lost answer").size() == 1, "its late ok: nothing added")
	# an ok naming an id the page already shows (read meanwhile): the one on its way goes
	page.send("raced")
	var r: Dictionary = page.messages.back()
	page.messages.insert(page.messages.size() - 1, page._message(43, true, "raced", now))
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": r.nonce, "ok": true, "id": 43, "at": now, "text": "raced"}))
	await frames()
	verify(page.messages.filter(func(x): return int(x.id) == 43).size() == 1 and not page.messages.has(r), "an ok naming one already shown: one message")
	# the mute shared with the room's chat bar
	var until := now + 3600000
	f.note_muted(until)
	await frames()
	verify(page.muted_until == until and page.strip.visible and not page.field.visible, "muted in the room (told to the service): the strip at once")
	f.note_muted(0)
	await frames()
	verify(page.field.visible and not page.strip.visible, "let off: the field back")
	page.queue_free()
	h.queue_free()
	f.queue_free()
	await frames()

# ---------------------------------------------------------------- ParcelFriends with the connection
func the_service() -> Node:
	lists = {"friends": [{"handle": LEO, "name": "Leo", "since": 5, "online": true, "unread": 2},
		{"handle": MIA, "name": "Mia", "since": 6, "online": false, "last_seen": 99, "unread": 0}],
		"incoming": [{"handle": "cccc3333cccc3333", "name": "Tom", "at": 7}], "outgoing": []}
	var f := service()
	await frames(3)
	verify(f.social.running() and f.read, "signed in: the list read, the social connection opening")
	verify(f.unread_of(LEO) == 2 and f.messages_unread() == 2 and f.unread() == 3 and f.online_of(LEO) == true and f.online_of(MIA) == false,
		"the list's unread and online: Leo 2, the dot counts 2 messages + 1 request")
	f.social.open_now()
	var reads := sent.filter(func(x): return x[1] == "/parcels/friends").size()
	f.social.receive(JSON.stringify({"t": "friends", "friends": [{"handle": LEO, "online": false, "last_seen": 1}, {"handle": MIA, "online": true, "place": "home"}]}))
	f.social.receive(JSON.stringify({"t": "unread", "dms": {MIA: 4}, "requests": 1}))
	verify(f.online_of(LEO) == false and f.online_of(MIA) == true and f.unread_of(LEO) == 0 and f.unread_of(MIA) == 4 and f.unread() == 5,
		"pushed on connecting: presence and unread (Mia 4)")
	f.social.receive(JSON.stringify({"t": "presence", "handle": LEO, "online": true, "place": "df-pier:aquatic_park"}))
	verify(f.online_of(LEO) == true and f.presence[LEO].place == "df-pier:aquatic_park", "a presence push")
	f.social.receive(JSON.stringify({"t": "dm", "from": LEO, "id": 40, "text": "hey", "at": 1}))
	verify(f.unread_of(LEO) == 1, "a message while its chat is not open: one more unread")
	f.viewing = LEO
	f.social.receive(JSON.stringify({"t": "dm", "from": LEO, "id": 41, "text": "hey", "at": 2}))
	verify(f.unread_of(LEO) == 1, "while its chat is open: not counted")
	f.viewing = ""
	await frames(3)
	verify(sent.filter(func(x): return x[1] == "/parcels/friends").size() == reads, "requests' count unchanged: no read")
	f.social.receive(JSON.stringify({"t": "requests", "count": 2}))
	await frames(3)
	verify(sent.filter(func(x): return x[1] == "/parcels/friends").size() == reads + 1, "requests' count changed: the lists read again")
	# the poll waits while the connection is open
	reads = sent.filter(func(x): return x[1] == "/parcels/friends").size()
	var now := [f.clock.call()]
	f.clock = func() -> int: return now[0]
	now[0] += int(f.poll_seconds * 1000.0) * 2
	await frames(3)
	verify(sent.filter(func(x): return x[1] == "/parcels/friends").size() == reads, "connected: no poll")
	# the background and back
	f.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	await frames()
	verify(not f.social.running() and not f.social_connected(), "in the background: closed")
	f.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	await frames()
	verify(f.social.running(), "back in front: opening again")
	f.social.open_now()
	f.social.closed_now(4001)
	await frames(3)
	verify(not f.social.running(), "another phone took over: not again by itself")
	f.propagate_notification(NOTIFICATION_APPLICATION_PAUSED)
	f.propagate_notification(NOTIFICATION_APPLICATION_RESUMED)
	await frames()
	verify(f.social.running(), "this phone in front again: opening again")
	f.social.open_now()
	f.clock = Callable(Time, &"get_ticks_msec")
	# a list read on its way when a chat is marked read: its old count is not taken back
	lists.friends[0]["unread"] = 5
	f.refresh()
	f.mark_read(LEO, 0)
	await frames(3)
	verify(f.unread_of(LEO) == 0, "a list asked for before the chat was read: its count for that chat dropped")
	f.refresh()
	await frames(3)
	verify(f.unread_of(LEO) == 5, "the next list's count taken")
	return f

# ---------------------------------------------------------------- the chat page
func the_chat(f: Node) -> void:
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	lists = {"friends": [{"handle": LEO, "name": "Leo", "since": 5, "online": true, "unread": 1},
		{"handle": MIA, "name": "Mia", "since": 6, "online": true, "unread": 0}], "incoming": [], "outgoing": []}
	f.refresh()
	await frames(3)
	history[LEO] = [{"id": 10, "mine": false, "text": "old one", "at": now - 2 * DAY}, {"id": 11, "mine": false, "text": "Are you at the pier?", "at": now - DAY},
		{"id": 12, "mine": true, "text": "Just got there!", "at": now - 60000}, {"id": 13, "mine": false, "text": "I caught a huge bass lol 你好 🎣", "at": now - 30000},
		{"id": 14, "mine": false, "text": "See you at the pier!", "at": now - 20000}]
	var h := host()
	# the gates
	AgeGate.keep(false)
	verify(await ChatPage.open_over(h, f, LEO) == null and f.terms.asked == 0, "held back by the age page: nothing opens, nothing asked")
	AgeGate.keep(true)
	f.terms.agree = false
	verify(await ChatPage.open_over(h, f, LEO) == null and f.terms.asked == 1, "Not now on the terms: nothing opens")
	f.terms.agree = true
	verify(await ChatPage.open_over(h, f, "dddd4444dddd4444") == null, "not a friend: nothing opens")
	sent.clear()
	var page: Control = await ChatPage.open_over(h, f, LEO)
	await frames(4)
	verify(page != null and page.name_label.text == "Leo" and page.status_label.text == "Online" and page.face.online == true
		and page.auto_translate_mode == Node.AUTO_TRANSLATE_MODE_DISABLED, "agreed: the chat, `Leo` and `Online` with the dot (3A)")
	verify(page.messages.map(func(m): return m.id) == [12, 13, 14] and page.more, "the latest page, more before it (%s)" % [page.messages.map(func(m): return m.id)])
	verify(sent.has(["POST", "/parcels/dms/read", {"with": LEO, "id": 14}]) and f.unread_of(LEO) == 0 and f.viewing == LEO,
		"read as it opens: up to their latest, the unread gone")
	var rows: Array = page.list.get_children()
	verify(rows.size() == 4 and rows[0].name.begins_with("Day_") and (rows[0].find_child("Text", true, false) as Label).text == "Today",
		"a `Today` capsule over the day's first")
	var leo_last: Control = page.row(page.messages[2].key)
	verify(page.row(page.messages[0].key).find_child("Time", true, false) != null and page.row(page.messages[1].key).find_child("Time", true, false) == null
		and leo_last.find_child("Time", true, false) != null, "the time only under the last of a run from one side")
	verify((page.row(page.messages[1].key).find_child("Text", true, false) as Label).text == "I caught a huge bass lol 你好 🎣",
		"their words as written (Chinese and emoji kept)")
	var chinese: Label = page.row(page.messages[1].key).find_child("Text", true, false)
	verify(chinese.get_theme_font(&"font").has_char("你".unicode_at(0)) and ChatPage.text_font("See you!") == null and ChatPage.text_font("🎣") == null
		and page.row(page.messages[2].key).find_child("Text", true, false).get_theme_font(&"font") == UiKit.font(&"bold"),
		"Chinese drawn with the bundled face behind Nunito; English and emoji-only lines Nunito alone")
	verify(ChatPage.day_text(now - DAY, now) == "Yesterday" and ChatPage.day_text(1733184000000, now).begins_with("Dec "), "`Yesterday`, `Dec 3`")
	# older messages
	page.load_older()
	await frames(4)
	verify(page.messages.map(func(m): return m.id) == [10, 11, 12, 13, 14] and not page.more
		and sent.any(func(x): return x[1] == "/parcels/dms?with=%s&before=12" % LEO), "scrolled to the top: older ones before")
	# sending
	wire.clear()
	page.field.text = "On my way"
	page.field.text_changed.emit(page.field.text)
	verify(page.send_key.armed, "words in the field: the send key green")
	var ime: Array = []   # V-2035: what the system keyboard was told
	var Drawer: GDScript = load("res://scenes/dynamic_farm/room_chat_drawer.gd")
	Drawer.ime_sync = func(args: Array): ime.append([args[0], args[4], args.size()])
	page.field.grab_focus()
	page._send_field()
	await frames()
	verify(ime == [["", 0, 5]], "sent while typing: the keyboard told the field is empty again, the caret alone, no selection end (V-2035, V-2055)")
	var m: Dictionary = page.messages.back()
	verify(page.field.text == "" and m.state == "sending" and wire.back().t == "dm" and wire.back().to == LEO and wire.back().text == "On my way"
		and str(wire.back().nonce).length() > 0, "sent at once over the connection: {t:dm, to, text, nonce}")
	var b: Control = page.row(m.key).find_child("Bubble", true, false)
	verify(is_equal_approx(b.modulate.a, 0.6) and page.row(m.key).find_child("Sending", true, false) != null, "on its way: faded, a clock (3C)")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": m.nonce, "ok": true, "id": 20, "at": now, "text": "On my way"}))
	await frames()
	verify(m.state == "sent" and m.id == 20 and is_equal_approx(page.row(m.key).find_child("Bubble", true, false).modulate.a, 1.0), "kept: solid")
	# refusals
	page.send("you are such an idiot lol")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": page.messages.back().nonce, "ok": false, "code": "FILTERED"}))
	await frames()
	verify(ime.back() == ["you are such an idiot lol", 25, 5], "the words handed back: the keyboard told them too")
	Drawer.ime_sync = Callable()
	page.field.release_focus()
	verify(page.messages.back().id == 20 and page.toast.current_text() == "Can't send that · try rewording" and page.field.text == "you are such an idiot lol",
		"FILTERED: no message, `Can't send that · try rewording`, the words back (3D)")
	page.field.text = ""
	page.send("hurry")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": page.messages.back().nonce, "ok": false, "code": "TOO_FAST", "retry_after": 4}))
	await frames()
	verify(page.toast.current_text() == "Slow down · try again in 4s" and page.field.text == "hurry" and page.waiting_s() == 4
		and page.send_key.wait == 4 and not page.send_key.armed and not page.send("again"), "TOO_FAST: `Slow down · try again in 4s`, the key counting down (3E)")
	page.send_ready_at = 0
	page.field.text = ""
	page.send("wait for me")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": page.messages.back().nonce, "ok": false, "code": "UNAVAILABLE"}))
	await frames()
	var failed: Dictionary = page.messages.back()
	verify(failed.state == "failed" and page.row(failed.key).find_child("NotSent", true, false).text == "Not sent · tap to retry"
		and page.row(failed.key).find_child("NotSentDot", true, false) != null, "a failure: `Not sent · tap to retry` and the red ! (3C)")
	var nonce: String = failed.nonce
	wire.clear()
	page.retry(failed.key)
	verify(failed.state == "sending" and wire.back().nonce == nonce, "a tap sends it again, the same nonce")
	f.social.closed_now(1006)
	await frames()
	verify(failed.state == "failed", "the connection dropped: not sent")
	page.retry(failed.key)
	verify(failed.state == "failed", "sent while the connection is away: not sent at once")
	sent.clear()
	f.social.open_now()
	await frames(3)
	verify(sent.any(func(x): return x[1] == "/parcels/dms?with=" + LEO) and page.messages.has(failed),
		"the connection back: the latest read again (what came meanwhile), the one not sent kept")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": nonce, "ok": true, "id": 21, "at": now, "text": "wait for me"}))
	await frames()
	verify(failed.state == "sent" and failed.id == 21, "its answer coming late: kept after all")
	page.send("anyone?")
	var slow: Dictionary = page.messages.back()
	await create_timer(ChatPage.SEND_WAIT_S + 0.3).timeout
	verify(slow.state == "failed", "no answer in %d s: not sent" % ChatPage.SEND_WAIT_S)
	page.messages.erase(slow)
	# terms moved on
	f.terms.asked = 0
	page.send("hello")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": page.messages.back().nonce, "ok": false, "code": "TERMS_REQUIRED", "version": 2}))
	await frames(3)
	verify(f.terms.refusals == 1 and f.terms.asked == 1 and page.field.text == "hello" and page.messages.back().id == 21,
		"TERMS_REQUIRED: the terms card again, the words back")
	page.field.text = ""
	# a message coming in
	sent.clear()
	f.social.receive(JSON.stringify({"t": "dm", "from": LEO, "id": 30, "text": "where r u", "at": now}))
	await frames(3)
	verify(page.messages.back().id == 30 and not page.messages.back().mine and f.unread_of(LEO) == 0
		and sent.has(["POST", "/parcels/dms/read", {"with": LEO, "id": 30}]), "theirs coming in: at the end, read")
	f.social.receive(JSON.stringify({"t": "dm", "from": MIA, "id": 31, "text": "psst", "at": now}))
	verify(page.messages.back().id == 30 and f.unread_of(MIA) == 1, "another friend's: not here, unread for them")
	# muted
	var until := now + 3600000
	page.send("ok")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": page.messages.back().nonce, "ok": false, "code": "MUTED", "until": until}))
	await frames()
	verify(page.strip.visible and not page.field.visible and page.strip_label.text == "You can't chat until %s" % load("res://modules/dynamic_farm/parcel_room_chat.gd").until_text(until, int(page.now_ms.call()))
		and not page.send("x"), "MUTED: the grey strip `You can't chat until <time>`, nothing goes (3F)")
	verify(f.muted_until == until, "MUTED here: the sign-in's mute told (the room's chat bar locks too, SEN-C-581)")
	page.muted_until = -1
	page._refresh_field()
	verify(page.strip_label.text == "You can't chat right now", "muted with no end: `You can't chat right now`")
	f.social.receive(JSON.stringify({"t": "chat_mute", "until": 0}))
	await frames()
	verify(page.muted_until == 0 and f.muted_until == 0 and page.field.visible and not page.strip.visible,
		"let off early (the server's chat_mute, until 0): the field back at once (SEN-C-581)")
	# the keyboard
	page.keyboard = func() -> float: return 300.0
	page.field.grab_focus()
	await frames(2)
	verify(is_equal_approx(page.field_bar.offset_bottom, -300.0) and is_equal_approx(page.scroll.offset_bottom, -(300.0 + ChatPage.BAR_H)),
		"the keyboard up: the field stands on it, the messages end over it (3B)")
	page.field.release_focus()
	await frames(2)
	verify(is_equal_approx(page.field_bar.offset_bottom, 0.0), "down: back at the foot")
	page.keyboard = Callable()
	# V-2055 2: Godot's own height reading 0 with the keyboard up (after a sign-in): the window's inset instead
	Drawer.ime_inset = func() -> int: return 840
	Drawer._ime_read_ms = -100000
	verify(Drawer.keyboard_px() == 840, "Godot's keyboard height 0: the window's own keyboard inset is read (V-2055)")
	Drawer.ime_inset = func() -> int: return 0
	verify(Drawer.keyboard_px() == 840, "read at most every %d ms" % Drawer.IME_READ_MS)
	Drawer._ime_read_ms = -100000
	verify(Drawer.keyboard_px() == 0, "the keyboard down: 0")
	Drawer.ime_inset = Callable()
	verify(page.field.keep_editing_on_text_submit, "return sends and keeps the keyboard (V-2055)")
	# `···` (3G)
	page.open_more()
	var menu: Control = page.menu_node()
	verify(menu != null and menu.texts() == ["Remove friend", "Block", "Report"]
		and (menu.find_child("Remove", true, false).get_node("Text") as Label).get_theme_color(&"font_color") == UiTokens.COLOR_DANGER
		and (menu.find_child("Block", true, false).get_node("Text") as Label).get_theme_color(&"font_color") == UiTokens.COLOR_DANGER
		and (menu.find_child("Report", true, false).get_node("Text") as Label).get_theme_color(&"font_color") == UiTokens.COLOR_TEXT,
		"`···`: Remove friend and Block in red, Report (3G)")
	page.back()
	verify(page.menu_node() == null, "Back closes the menu")
	# Report (5A)
	page.open_more()
	page.menu_node().press("report")
	await frames()
	var d: Control = page.report_drawer()
	verify(d != null and d.rows.has("offensive_message") and d.lines.map(func(l): return l.msg) == [30, 14, 13, 11, 10]
		and not d.lines.any(func(l): return l.on), "Report: `Offensive chat` and their latest 5 under `Attach messages`, none ticked (5A)")
	d.choose("offensive_message")
	d.tick(13)
	d.submitted.emit("offensive_message")
	await frames(3)
	verify(sent.back() == ["POST", "/parcels/dms/report", {"with": LEO, "reason": "offensive_message", "messages": [13]}]
		and page.report_drawer() == null and page.toast.current_text() == "Report sent", "sent with the ticked one: `Report sent`, back to the chat")
	# the long press
	var theirs: Dictionary = page.messages.filter(func(x): return x.id == 14)[0]
	page.open_line_menu(theirs.key)
	verify(page.menu_node() != null and page.menu_node().texts() == ["Report"], "a long press on theirs: `Report` only beside it")
	page.menu_node().press("report")
	await frames()
	d = page.report_drawer()
	verify(d != null and d.attached() == [14], "Report from it: that one ticked")
	d.close_requested.emit()
	await frames()
	# Remove friend (5B / 5C)
	var t := ToastLayer.new()
	h.add_child(t)
	f.push_sink(t)
	h.move_child(page, -1)
	page.confirm_remove()
	var c: Control = page.confirm_card()
	verify(c != null and (c.card.find_child("Title", true, false) as Label).text == "Remove Leo?" and not c.card.find_child("Body", true, false).visible
		and c.move.label == "Remove" and c.move.kind == UiCommandButton.Kind.DESTRUCTIVE, "`Remove Leo?`, Remove in red, Cancel (5B)")
	c.cancelled.emit()
	await frames()
	verify(page.confirm_card() == null and not sent.any(func(x): return x[1] == "/parcels/friends/remove"), "Cancel: nothing sent")
	answers["/parcels/friends/remove"] = {"ok": false, "json": {}}
	page.confirm_remove()
	page.confirm_card().move_pressed.emit()
	await frames(4)
	verify(page.is_inside_tree() and page.toast.current_text() == "Didn't go through · try again" and t.current_text() == "",
		"a failure: `Didn't go through · try again` in the chat, it stays")
	answers.clear()
	var closed := [false]
	page.closed.connect(func():
		closed[0] = true
		page.queue_free())
	lists.friends = lists.friends.filter(func(x): return x.handle != LEO)
	page.confirm_remove()
	page.confirm_card().move_pressed.emit()
	await frames(4)
	verify(closed[0] and sent.any(func(x): return x == ["POST", "/parcels/friends/remove", {"handle": LEO}]) and t.current_text() == "Removed Leo"
		and f.relation(LEO) == "none", "removed: the chat closes, `Removed Leo` where it was opened (5C)")
	# Block (5D) and no longer friends (3H)
	lists.friends = [{"handle": MIA, "name": "Mia", "since": 6}]
	f.refresh()
	await frames(3)
	history[MIA] = [{"id": 31, "mine": false, "text": "psst", "at": now}]
	page = await ChatPage.open_over(h, f, MIA)
	await frames(3)
	verify(f.unread_of(MIA) == 0, "Mia's chat: her unread read")
	var blocked := [""]
	page.blocked.connect(func(handle: String): blocked[0] = handle)
	page.closed.connect(func(): page.queue_free())
	page.confirm_block()
	c = page.confirm_card()
	verify((c.card.find_child("Title", true, false) as Label).text == "Block Mia?" and (c.card.find_child("Body", true, false) as Label).text == "You won't see each other.\nThey won't be told."
		and c.move.label == "Block", "Block: the room's card (5D)")
	t.dismiss()
	lists.friends = []
	c.move_pressed.emit()
	await frames(4)
	verify(sent.any(func(x): return x == ["POST", "/parcels/dms/block", {"with": MIA}]) and blocked[0] == MIA and not is_instance_valid(page)
		and t.current_text() == "Blocked Mia" and f.relation(MIA) == "none", "blocked: the chat closes, `Blocked Mia`, she is gone from the list")
	lists.friends = [{"handle": MIA, "name": "Mia", "since": 6}]
	f.refresh()
	await frames(3)
	page = await ChatPage.open_over(h, f, MIA)
	await frames(3)
	page.closed.connect(func(): page.queue_free())
	f.social.receive(JSON.stringify({"t": "friend", "handle": MIA, "state": "removed"}))
	await frames()
	verify(page.gone and page.strip.visible and page.strip_label.text == "You're no longer friends" and not page.field.visible,
		"removed by her while open: `You're no longer friends` (3H)")
	page.back()
	await frames()
	verify(not is_instance_valid(page), "Back: the chat closes")
	lists.friends = [{"handle": MIA, "name": "Mia", "since": 6}]
	f.refresh()
	await frames(3)
	page = await ChatPage.open_over(h, f, MIA)
	await frames(3)
	page.send("still there?")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": page.messages.back().nonce, "ok": false, "code": "NOT_FRIEND"}))
	await frames()
	verify(page.gone and page.strip_label.text == "You're no longer friends" and page.messages.back().text != "still there?",
		"NOT_FRIEND: no message, `You're no longer friends`")
	page.queue_free()
	f.pop_sink(t)
	h.queue_free()
	await frames()

## The Friends page: the friends' unread on their rows and tab; the chat over it; signed out nothing is kept.
func leaving(f: Node) -> void:
	lists = {"friends": [{"handle": LEO, "name": "Leo", "since": 5, "online": true, "unread": 3}], "incoming": [], "outgoing": []}
	f.refresh()
	await frames(3)
	var h := host()
	var page: Control = FriendsPage.new(f)
	h.add_child(page)
	await frames(4)
	var row: Control = page.list.get_node("f_" + LEO)
	verify(page.tabs.count_text(0) == "3" and row.find_child("Unread", true, false).text() == "3" and row.find_child("Face", true, false).online == true,
		"Friends: the tab and Leo's row carry his 3 unread, his online dot (1C)")
	row.pressed.emit()
	await frames(4)
	verify(is_instance_valid(page.chat) and f.unread_of(LEO) == 0, "his row opens the chat; read")
	await frames(2)
	verify(page.tabs.count_text(0) == "" and page.list.get_node("f_" + LEO).find_child("Unread", true, false).visible == false, "no unread left: no numbers")
	page.back()
	await frames()
	verify(not is_instance_valid(page.chat) and page.is_inside_tree(), "Back: the chat closes, the page stays")
	f.dm_unread[LEO] = 2
	f.net.account.on = false
	f.net.account_changed.emit(false)
	await frames()
	verify(f.unread() == 0 and f.presence.is_empty() and not f.social.running(), "signed out: nothing kept, the connection closed")
	h.queue_free()
	await frames()
