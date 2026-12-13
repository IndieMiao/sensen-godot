extends Node
## C-524: the signed-in player's friends in the dynamic farm (SEN-C-515 D-1388 figures 1, 2 and 5; the owner's SEN-Q-835,
## all nine as recommended, R4 by SEN-Q-834). One service for the whole package (service(): a child of the Net autoload),
## shared by the name card and the people drawer (room_safety.gd), the Friends page (friends_page.gd), the profile's
## `Friends` row and the unread dot on the HUD avatar.
## - The server decides everything (ParcelFriendsApi, C-522): what shows is the list as last read. It is read when
##   the service starts or the account changes, when the app comes back to the front, when a page that shows it opens
##   (refresh()), after every action, and `poll_seconds` (60, sensen/dynamic_farm/friends_poll_seconds) after the last
##   read while signed in and in front. "The account changed" is looked at every frame, so the saved account restored
##   at launch (which emits nothing) starts the reads too. Nothing is kept on the device; signed out, the lists are empty.
## - Every action sends at once, no Save (README §4): the key shows it is on its way (pending()), the list changes only
##   with the server's answer. Kept: `Friend request sent`, `You and <name> are friends now` (accepting, or a request
##   that met theirs), `Removed <name>`; refused: the line for the server's reason (FULL, PEER_FULL, TOO_MANY_TODAY,
##   GONE) or `Didn't go through · try again`, and nothing changes. A request to someone who blocked the player, or who
##   declined within 7 days, comes back `requested` like any other (C-522): it shows the same.
## - Read after the first read this launch: a request that was not there before shows `<name> wants to be friends`, and
##   one of the player's own requests that became a friendship shows `You and <name> are friends now` (README 1A, 1D).
## - unread(): the incoming requests now and the friends' messages not read yet (C-525): the HUD avatar's dot and the
##   profile row's number; the Requests tab counts the requests, the Friends tab and each friend's row the messages.
## Notices go to the toast layer last given to push_sink() that is still in the tree and visible (the page or the room
## on top), so one line shows once. Every text is a proposal for PM's final copy (SEN-C-45).
## C-561 (SEN-C-524 V-1933, V-1943, V-1981):
## - The server's friends switch (SEN-C-551) off, its friends routes do not exist (404): `enabled` turns false, the lists
##   empty, and shows() says no — the profile's `Friends` row, the friend icons on the name card and the people rows,
##   the unread dots and the Friends page all go, with no line. Nothing shows until a read has come back (`enabled` null
##   at first), so a switched-off server never shows an entry for a moment. While off there is no poll; coming back to
##   the front or another account reads again (the switch may have been turned on meanwhile). A read failing for any
##   other reason (no network) leaves `enabled` as it was.
## - The lines one read brings (several requests arriving at once) show one after another, each for its own time
##   (ToastLayer.duration_ms), not the last only.
## SEN-C-557 (C-526, docs/plans/C-526.md): the chat terms for this account — one ParcelChatTerms per sign-in, built on
## first use and dropped when the account changes, shared by every chat place (the Friends page now; SEN-C-525's
## messages and SEN-C-530's room chat). agree_to_chat() before the Friends page opens.
## C-525 (SEN-C-523's server; SEN-C-515 D-1388 figure 3): the social connection (ParcelSocialLink, a child) is open while
## signed in with the app in front and closed in the background (APPLICATION_PAUSED; back in front it opens again).
## While it is open the server pushes what changes — a friend's presence (online, their place, last seen), a friend
## added or removed, the requests' count, a message, a send's answer — so the poll is not needed and waits; the lists
## themselves are read again on a push that changes them. The unread messages are the server's counts (the list's
## `unread`, the connection's `unread`), one more for each message that comes while its chat is not the one being
## read (`viewing`, set by the chat page); the chat page marks them read. Private messages, the Terms of Service gate
## (one a sign-in, chat_terms()) and the chat's HTTP (ParcelDmsApi) are handed out from here.
## SEN-C-581 (C-525's follow-ups):
## - The social connection refused at its handshake (`refused`: a token no longer good gets HTTP 401 there, the friends
##   switch turned off gets 404) reads the list at once: 401 (UNAUTHENTICATED) stops the connection as its 4003 does and
##   the poll with it, till the next resume or sign-in; 404 turns the friends off (C-561), which closes an open chat in
##   a second or two rather than at the next poll (the switch only changes with a server restart, which drops the
##   connection first).
## - This sign-in's chat mute (muted_until, as the chats keep theirs: device unix ms, -1 with no end, 0 not muted), shared
##   by the chat page and the room's chat bar: either one told it (a MUTED answer, a room's join, the server's
##   `chat_mute` push on either connection) says `muted`, so the other locks or unlocks at once.
## SEN-C-614 (SEN-C-609, one device per account): the social connection stopped by the server (4001, 4003) and a read
## answered 401 tell Net (session_lost: the signed-in-on-another-device card, once). From then until the next sign-in
## (Net's `replaced`) the connection stays closed, coming back to the front included, and nothing is read.
## SEN-C-582 (D-1388 1C): each friend's latest message (`last_dm`, either way) for the Friends row's second line and time:
## the list's `last` (the server's, hidden messages left out), then each message that comes or that the server takes.

signal changed
## C-525: a friend's message came over the social connection ({from, id, text, at}).
signal dm_received(m: Dictionary)
## C-525: the server's answer to a message sent ({nonce, ok, id?, at?, text?, code?, until?, retry_after?}).
signal dm_answered(m: Dictionary)
## SEN-C-581: this sign-in's chat mute changed (muted_until's value).
signal muted(until: int)

const NODE_NAME := "Friends"
const Api := preload("res://modules/dynamic_farm/parcel_friends_api.gd")
const Link := preload("res://modules/dynamic_farm/parcel_social_link.gd")
const DmsApi := preload("res://modules/dynamic_farm/parcel_dms_api.gd")
const POLL_SETTING := "sensen/dynamic_farm/friends_poll_seconds"
const POLL_SECONDS := 60.0
## Coming back to the front reads again, but not more often than this (a dialog's focus changes come in pairs).
const RESUME_GAP_MS := 5000
## C-561: between one line of a read and the next, after the first is done (its exit, `motion/duration/quick` 160).
const LINE_GAP_MS := 200
## SEN-C-581: a social connection refused at its handshake reads the list, not more often than this (offline it keeps
## being refused, every 30 s at most).
const REFUSED_READ_MS := 10000

const SENT := "Friend request sent"
const WANTS := "%s wants to be friends"
const NOW_FRIENDS := "You and %s are friends now"
const FULL := "Friend list is full"
const PEER_FULL := "Their friend list is full"
const TOO_MANY_TODAY := "Too many requests today · try tomorrow"
const GONE := "This request is no longer available"
const REMOVED := "Removed %s"
const FAILED := "Didn't go through · try again"

## Tests: a scripted server (ParcelFriendsApi with its `request` set); null builds one on Net's client while signed in.
var api: RefCounted
var _net_api: RefCounted
## Tests: the Net autoload (or a stand-in with `account` and `client`); found at run time otherwise.
var net: Node
## Tests: a scripted ParcelChatTermsApi (its `request` set); null builds one on Net's client.
var terms_api: RefCounted
var _terms: RefCounted
var poll_seconds := float(ProjectSettings.get_setting(POLL_SETTING, POLL_SECONDS))
## As last read: [{handle, name, at, online?}] in the server's order.
var friends: Array = []
var incoming: Array = []
var outgoing: Array = []
var max_friends := 0
## Read at least once for this account (before that the pages show no empty state).
var read := false
## C-561: whether the server has the friends (its switch, SEN-C-551): null until a read comes back, true once a list
## came back, false when the routes are not there (404). The server's, so kept when the account changes.
var enabled: Variant = null
## Tests: the clock (ms).
var clock := Callable(Time, &"get_ticks_msec")
## C-525: the social connection (a child, made in _ready; tests give it a transport).
var social: Node
## C-525: a friend's presence as last pushed or read: handle → {online, place?, last_seen?}.
var presence := {}
## C-525: a friend's messages not read yet: handle → count (none: not there).
var dm_unread := {}
## C-525: the friend whose chat is open on top (the chat page sets it while it shows); "" none.
var viewing := ""
## SEN-C-581: this sign-in's chat mute as last told (device unix ms; -1 with no end given; 0 not muted).
var muted_until := 0
## SEN-C-582: a friend's latest message, either way: handle → {id, mine, text, at (unix ms)}; never chatted: not there.
var last_dm := {}
## Tests: a scripted ParcelDmsApi and a ParcelChatTerms of their own; null builds them for this sign-in.
var dms: RefCounted
var terms: RefCounted
var _net_dms: RefCounted
var _paused := false
var _asked := 0            # lists asked for so far (reads and actions)
var _marked := {}          # handle → _asked when its chat was marked read: a list asked for before then has old counts
var _last_asked := {}      # SEN-C-582: handle → _asked when its last_dm came by a push: a list asked for before then may lack it
var _sent_to := {}         # SEN-C-582: nonce → the friend a message went to, till the server answers

var _pending := {}         # handle → the action on its way
var _reading := false
var _read_again := false
var _actions := 0          # bumped by each answer: a read begun before it may hold the old list and is dropped
var _sinks: Array = []     # ToastLayers, the newest last
var _resumed_ms := -RESUME_GAP_MS
var _first := true         # the first read this launch / account: nothing toasts
var _seen := ""            # the account the lists belong to (_identity())
var _in_front := true
var _resume_read := false  # came back to the front: read on the next frame
var _next_read_ms := 0     # the poll: the next read is due at this clock time (0: the first frame reads)
var _lines: Array = []     # [text, severity]: one read's lines waiting their turn (C-561)
var _line_due_ms := 0      # the clock time the line showing now is done
var _refused_ms := -REFUSED_READ_MS   # the clock time a refusal last read the list

## The one service, created under the Net autoload on first use (null without Net).
static func service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	var host := tree.root.get_node_or_null("Net") if tree != null else null
	if host == null: return null
	var existing := host.get_node_or_null(NODE_NAME)
	if existing != null: return existing
	var s: Node = load("res://modules/dynamic_farm/parcel_friends.gd").new()
	s.name = NODE_NAME
	host.add_child(s)
	return s

## The account is looked at every frame (cheap): restoring the saved account at launch says nothing (Net's
## restore_saved_account() does not emit account_changed), so the service may well start before it is signed in
## (SEN-C-524 V-1969). account_changed only makes the look happen at once.
func _ready() -> void:
	if net == null: net = get_node_or_null("/root/Net")
	if social == null:
		social = Link.new()
		social.name = "Social"
	if social.get_parent() == null: add_child(social)
	social.message.connect(_on_social)
	social.connection_changed.connect(func(_on): changed.emit())
	social.refused.connect(_on_refused)
	social.stopped.connect(func(why: String): _session_lost(why, social.bearer))
	if net != null and net.has_signal("account_changed"): net.account_changed.connect(func(_on): _look())
	if net != null and net.has_signal("session_replaced"): net.session_replaced.connect(_on_session_replaced)
	_seen = _identity()   # signed in already: the first frame reads (_next_read_ms 0), unless a page read first

## Nothing reads here: a notification reaches every node while their parents are busy with it, so a read's HTTP node
## could not be added under Net (`Parent node is busy setting up children`, V-1969). The next frame reads (_process).
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_in_front = false
			if what == NOTIFICATION_APPLICATION_PAUSED:   # the background: the social connection closes (C-525)
				_paused = true
				if social != null: social.stop()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_in_front = true
			_resume_read = true
			if what == NOTIFICATION_APPLICATION_RESUMED:
				_paused = false
				if social != null: social.stopped_for = ""   # another phone took over before: this one is in front again

func _process(_delta: float) -> void:
	if not _lines.is_empty() and int(clock.call()) >= _line_due_ms: _next_line()
	if _look(): return
	_keep_social()
	if _seen == "" or not _in_front or replaced():
		_resume_read = false
		return
	var now := int(clock.call())
	if _resume_read:
		_resume_read = false
		if now - _resumed_ms >= RESUME_GAP_MS:
			_resumed_ms = now
			refresh()
			return
	if now >= _next_read_ms and not _reading and enabled != false:   # off: no poll (C-561)
		if social_connected() or token_refused(): _next_read_ms = now + int(maxf(5.0, poll_seconds) * 1000.0)   # pushed, or only refused
		else: refresh()

## C-525: the social connection open while signed in and not in the background (stopped by the server for another
## phone or a bad token: not again till the next resume or sign-in).
func _keep_social() -> void:
	if social == null: return
	if _seen == "" or _paused or enabled != true or replaced() or update_blocked():   # C-561: the friends switch off (or not read yet): no connection
		if social.running(): social.stop()   # SEN-C-761: nor while Net's Update card is up (back when it goes)
		return
	if social.running() or social.stopped_for != "": return
	var client = net.client if net != null else null
	if client is ApiClient:
		social.version = client.version   # SEN-C-749
		social.start(Link.url_for(client), client.token)
	elif social.transport.is_valid(): social.start("test://social", "test")

func social_connected() -> bool: return social != null and social.connected

## SEN-C-581: the social connection refused at its handshake: the list's answer says why (401, 404; see refresh()).
func _on_refused() -> void:
	var now := int(clock.call())
	if now - _refused_ms < REFUSED_READ_MS: return
	_refused_ms = now
	refresh()

## SEN-C-614: this sign-in was taken over (Net's `replaced`, until the next sign-in).
func replaced() -> bool: return net != null and net.get("replaced") == true

## SEN-C-761: Net's Update card is up (this build is below the server's minimum): the social connection stays closed
## (its handshake would only get 426 again) and opens again when the card goes.
func update_blocked() -> bool: return net != null and net.has_method("update_blocked") and bool(net.call("update_blocked"))

## SEN-C-614: the server stopped the connection or refused a read: Net puts up its card (once a sign-in).
## `token`: the one the connection or read carried (one from before a new sign-in, e.g. a password changed here, is not).
func _session_lost(why: String, token: String) -> void:
	if net != null and net.has_method("session_lost"): net.session_lost(why, token)

## SEN-C-614: the sign-in was taken over (by any connection or request): the social connection closes for good.
func _on_session_replaced() -> void:
	if social != null and social.running(): social.stop_for("SESSION_REPLACED")

## SEN-C-581: the server said this sign-in's token is no longer good (4003 on the connection, 401 to a read).
func token_refused() -> bool: return social != null and social.stopped_for == "UNAUTHENTICATED"

## Starts over when the account is not the one the lists belong to. True if it did.
func _look() -> bool:
	if _identity() == _seen: return false
	_reset()
	return true

## Who is signed in: "" when nobody is, or while the saved account is still being taken up (Net's client does not
## carry its token yet).
func _identity() -> String:
	if net == null or net.account == null or not net.account.signed_in(): return ""
	var who := "%s|%s" % [net.account.get("user_id"), net.account.get("token")]
	if api != null: return who
	if net.client == null or str(net.client.get("token")) != str(net.account.get("token")): return ""
	return who

func signed_in() -> bool:
	return _identity() != ""

## C-561: the friends' entries show (signed in, and the server's last answer had the friends).
func shows() -> bool:
	return enabled == true and signed_in()

## The server has no friends (its switch off): everything of them goes, quietly.
func _turn_off() -> void:
	enabled = false
	friends = []
	incoming = []
	outgoing = []
	max_friends = 0
	read = false
	_pending.clear()
	_lines.clear()
	_first = true   # turned on again later: that first read toasts nothing
	_actions += 1   # a read already on its way may still bring the old lists: dropped
	presence.clear()   # C-525: no messages either
	dm_unread.clear()
	_forget_last()
	if social != null: social.stop()
	changed.emit()

## The account changed (or the service started): what showed belonged to the last one.
func _reset() -> void:
	_seen = _identity()
	friends = []
	incoming = []
	outgoing = []
	max_friends = 0
	read = false
	_pending.clear()
	_lines.clear()
	_first = true
	_actions += 1
	_net_api = null   # a new account: a new client
	_net_dms = null
	presence.clear()
	dm_unread.clear()
	_marked.clear()
	_forget_last()
	viewing = ""
	if social != null:
		social.stop()
		social.stopped_for = ""
	_terms = null     # and its own agreement to the chat terms
	muted_until = 0
	changed.emit()
	if _seen != "": refresh()

func _api() -> RefCounted:
	if not signed_in(): return null
	if api != null: return api
	if _net_api == null: _net_api = Api.new(net.client)
	return _net_api

## This account's ParcelChatTerms (SEN-C-557); null signed out. Tests may hand in their own (`terms`).
func chat_terms() -> RefCounted:
	if terms != null: return terms
	if not signed_in(): return null
	if _terms == null:
		var terms_api_: RefCounted = terms_api if terms_api != null else load("res://modules/dynamic_farm/parcel_chat_terms_api.gd").new(net.client)
		_terms = load("res://modules/dynamic_farm/parcel_chat_terms.gd").new(terms_api_)
	return _terms

## Before a chat place opens (SEN-C-557): true once this account has agreed to the current terms — asked over `layer`
## the first time (the card; Not now is false), `toast` showing a failed read or post. Signed out, or the account
## changed meanwhile: false.
func agree_to_chat(layer: Control, toast: ToastLayer = null) -> bool:
	var gate := chat_terms()
	if gate == null: return false
	gate.toast = toast
	var ok: bool = await gate.ensure(layer)
	return ok and gate == chat_terms()

# ---------------------------------------------------------------- what shows
## "friend", "incoming" (they asked), "outgoing" (the player asked) or "none".
func relation(handle: String) -> String:
	if handle == "": return "none"
	for k in ["friends", "incoming", "outgoing"]:
		for r in get(k): if str(r.handle) == handle: return {"friends": "friend", "incoming": "incoming", "outgoing": "outgoing"}[k]
	return "none"

## An action for `handle` is on its way.
func pending(handle: String) -> bool: return _pending.has(handle)

## What the HUD avatar's dot and the profile row count: the incoming requests and the friends' unread messages.
func unread() -> int: return incoming.size() + messages_unread()

## C-525: the friends' messages not read yet, all of them (the Friends tab), or one friend's (their row).
func messages_unread() -> int:
	var n := 0
	for h in dm_unread: if relation(str(h)) == "friend": n += int(dm_unread[h])
	return n

func unread_of(handle: String) -> int: return int(dm_unread.get(handle, 0))

## C-525: a friend online (true / false) as last pushed or read; null when the server has said nothing.
func online_of(handle: String) -> Variant:
	var p: Dictionary = presence.get(handle, {})
	if p.get("online") is bool: return p.online
	var r := row(handle)
	return r.get("online") if r.get("online") is bool else null

## A row of a list by handle, {} when not there.
func row(handle: String) -> Dictionary:
	for k in ["friends", "incoming", "outgoing"]:
		for r in get(k): if str(r.handle) == handle: return r
	return {}

# ---------------------------------------------------------------- toasts
## `toast` shows this service's lines while it is the newest in the tree and visible (pop_sink when it goes).
func push_sink(toast: Node) -> void:
	_sinks.erase(toast)
	_sinks.append(toast)

func pop_sink(toast: Node) -> void: _sinks.erase(toast)

func say(text: String, severity := ToastLayer.Severity.INFO) -> void:
	for i in range(_sinks.size() - 1, -1, -1):
		var t = _sinks[i]
		if not is_instance_valid(t):
			_sinks.remove_at(i)
			continue
		if (t as CanvasItem).is_visible_in_tree():
			t.show_toast(text, severity)
			return

## C-561 (V-1981): lines that came together (one read's) show one after another, each for its own time.
func _say_in_turn(lines: Array) -> void:
	if lines.is_empty(): return
	_lines.append_array(lines)
	if int(clock.call()) >= _line_due_ms: _next_line()

func _next_line() -> void:
	if _lines.is_empty(): return
	var l: Array = _lines.pop_front()
	say(str(l[0]), l[1])
	_line_due_ms = int(clock.call()) + int(ToastLayer.duration_ms(str(l[0]))) + LINE_GAP_MS

static func shown_name(r: Dictionary) -> String:
	var chosen := str(r.get("name", "")).strip_edges()
	return chosen if chosen != "" else L10n.format_text("Traveller %s", str(r.get("handle", "")).substr(0, 4))

# ---------------------------------------------------------------- reading
## Reads the lists again; a read already on its way is followed by one more.
func refresh() -> void:
	if _reading:
		_read_again = true
		return
	var a := _api()
	if a == null: return
	_next_read_ms = int(clock.call()) + int(maxf(5.0, poll_seconds) * 1000.0)   # any read puts the poll's off
	_reading = true
	var actions := _actions
	_asked += 1
	var asked := _asked
	var who := _seen
	var got = await a.list()
	_reading = false
	if not is_inside_tree(): return
	if got is String and got == Api.OFF: _turn_off()
	elif got is String and got == Api.UNAUTHENTICATED:
		if social != null and social.stopped_for == "": social.stop_for("UNAUTHENTICATED")   # no reconnect (SEN-C-581)
		_session_lost("UNAUTHENTICATED", who.get_slice("|", 1))   # SEN-C-614: the token this read went with
	elif got is Dictionary and actions == _actions: _adopt(got, asked)
	if _read_again:
		_read_again = false
		refresh()

func _adopt(got: Dictionary, seq := 0) -> void:
	enabled = true
	if not _first:
		var asked := _handles(outgoing)
		var had := _handles(incoming).merged(_handles(friends))
		var lines: Array = []
		for r in got.friends:
			if asked.has(r.handle): lines.append([NOW_FRIENDS % shown_name(r), ToastLayer.Severity.SUCCESS])
		for r in got.incoming:
			if not had.has(r.handle): lines.append([WANTS % shown_name(r), ToastLayer.Severity.INFO])
		_say_in_turn(lines)
	_first = false
	friends = got.friends
	incoming = got.incoming
	outgoing = got.outgoing
	max_friends = int(got.get("max_friends", 0))
	read = true
	_take_rows(friends, seq)
	changed.emit()

## C-525: the friends' presence and unread counts as the list has them (the server's, when it gives them); a friend no
## longer listed is forgotten. A chat marked read after the list was asked for (`seq`) keeps its count here.
func _take_rows(rows: Array, seq := 0) -> void:
	var listed := _handles(rows)
	for h in presence.keys(): if not listed.has(h): presence.erase(h)
	for h in dm_unread.keys(): if not listed.has(h): dm_unread.erase(h)
	for h in last_dm.keys(): if not listed.has(h): last_dm.erase(h)
	for r in rows:
		var h := str(r.handle)
		if r.get("last") is Dictionary:
			if int(r.last.id) >= int(last_dm.get(h, {}).get("id", 0)): last_dm[h] = r.last
		elif r.has("unread") and int(_last_asked.get(h, -1)) < seq:
			last_dm.erase(h)   # the server's list says they have not chatted (or it is hidden now)
		if r.get("online") is bool:
			var p := {"online": r.online}
			if r.has("place"): p["place"] = r.place
			if r.has("last_seen"): p["last_seen"] = r.last_seen
			presence[h] = p
		if r.has("unread") and int(_marked.get(h, -1)) < seq:
			if int(r.unread) > 0 and h != viewing: dm_unread[h] = int(r.unread)
			else: dm_unread.erase(h)

static func _handles(rows: Array) -> Dictionary:
	var out := {}
	for r in rows: out[str(r.handle)] = true
	return out

# ---------------------------------------------------------------- actions
## The friend icon of someone in this room (peer: the room's id; handle and name as the roster has them): a request.
func add(peer: int, handle: String, name_: String) -> void:
	var a := _api()
	if a == null or not shows() or handle == "" or pending(handle): return
	_pending[handle] = "request"
	changed.emit()
	var r: Dictionary = await a.send_request(peer)
	_pending.erase(handle)
	_actions += 1
	if r.ok:
		var who := {"handle": handle, "name": name_, "at": 0}
		if r.state == "friends":
			incoming = incoming.filter(func(x): return x.handle != handle)
			if relation(handle) != "friend": friends = friends + [who]
			say(NOW_FRIENDS % shown_name(who), ToastLayer.Severity.SUCCESS)
		else:
			if relation(handle) == "none": outgoing = outgoing + [who]
			say(SENT, ToastLayer.Severity.SUCCESS)
	elif str(r.code) == "OFF":
		_turn_off()
		return
	else: say(_refusal(str(r.code)), ToastLayer.Severity.ERROR)
	changed.emit()
	refresh()

func accept(handle: String) -> void: await _act("accept", handle)
func decline(handle: String) -> void: await _act("decline", handle)
func cancel(handle: String) -> void: await _act("cancel", handle)
## Removes a friend: true when the server did (or they were no longer one). `quiet` (the chat's `Remove friend`, which
## closes the chat and says it itself) shows no line.
func remove(handle: String, quiet := false) -> bool: return await _act("remove", handle, quiet)

func _act(action: String, handle: String, quiet := false) -> bool:
	var a := _api()
	if a == null or not shows() or pending(handle): return false
	var who := row(handle)
	_asked += 1
	var asked := _asked
	_pending[handle] = action
	changed.emit()
	var seen := _seen
	var r: Dictionary
	match action:
		"accept": r = await a.accept(handle)
		"decline": r = await a.decline(handle)
		"cancel": r = await a.cancel(handle)
		_: r = await a.remove(handle)
	_pending.erase(handle)
	if seen != _seen: return false   # another account meanwhile: its lists are not this answer's
	_actions += 1
	if r.ok:
		if r.get("list") is Dictionary:
			_first = false
			var l: Dictionary = r.list
			friends = l.friends
			incoming = l.incoming
			outgoing = l.outgoing
			max_friends = int(l.get("max_friends", max_friends))
			read = true
			_take_rows(friends, asked)
		if action == "accept": say(NOW_FRIENDS % shown_name(who), ToastLayer.Severity.SUCCESS)
		elif action == "remove" and not quiet: say(REMOVED % shown_name(who), ToastLayer.Severity.SUCCESS)
		changed.emit()
		if not (r.get("list") is Dictionary): refresh()
		return true
	if str(r.code) == "OFF":
		_turn_off()
		return false
	if str(r.code) == "NOT_FOUND":
		# already gone (withdrawn, handled, expired, or no longer friends): the list as it is now
		if action != "remove": say(GONE)
		changed.emit()
		refresh()
		return action == "remove"
	if not quiet: say(_refusal(str(r.code)), ToastLayer.Severity.ERROR)
	changed.emit()
	refresh()
	return false

## C-525: a friend is no longer one (blocked from their chat, or the server said so): gone from the list at once, the
## next read has the rest.
func drop(handle: String) -> void:
	friends = friends.filter(func(x): return str(x.handle) != handle)
	presence.erase(handle)
	dm_unread.erase(handle)
	last_dm.erase(handle)
	_actions += 1
	changed.emit()
	refresh()

# ---------------------------------------------------------------- C-525: private messages
## A message to a friend over the social connection; false while it is not open (nothing is queued).
func send_dm(handle: String, text: String, nonce: String) -> bool:
	if social == null: return false
	var went: bool = social.send({"t": "dm", "to": handle, "text": text, "nonce": nonce})
	if went: _sent_to[nonce] = handle
	return went

## The friend's messages are read up to `id`: none unread here at once, the server told.
func mark_read(handle: String, id: int) -> void:
	_marked[handle] = _asked
	if dm_unread.has(handle):
		dm_unread.erase(handle)
		changed.emit()
	var a := dms_api()
	if a != null and id > 0:
		await a.read(handle, id)
		_marked[handle] = _asked   # a list asked for before the server had the mark has the old count too

## The chat's HTTP (history, read, report, block) for this sign-in; null signed out.
func dms_api() -> RefCounted:
	if not signed_in(): return null
	if dms != null: return dms
	if _net_dms == null: _net_dms = DmsApi.new(net.client)
	return _net_dms

func _on_social(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"friends":
			for f in m.get("friends", []): _presence(f)
			changed.emit()
		"presence":
			_presence(m)
			changed.emit()
		"unread":
			dm_unread.clear()
			var counts = m.get("dms")
			if counts is Dictionary:
				for h in counts:
					var n = counts[h]
					if (n is float or n is int) and int(n) > 0 and str(h) != viewing: dm_unread[str(h)] = int(n)
			changed.emit()
			var asked = m.get("requests")
			if (asked is float or asked is int) and int(asked) != incoming.size(): refresh()
		"friend":
			var h := str(m.get("handle", ""))
			if h == "": return
			if m.get("state") == "removed":
				drop(h)
				return
			_presence(m)
			refresh()
		"requests":
			var n = m.get("count")
			if not (n is float or n is int) or int(n) != incoming.size(): refresh()
		"dm":
			var from := str(m.get("from", ""))
			if from == "" or not (m.get("text") is String): return
			var got := {"from": from, "id": int(m.get("id", 0)), "text": str(m.text), "at": int(m.get("at", 0))}
			if from != viewing: dm_unread[from] = int(dm_unread.get(from, 0)) + 1
			_take_last(from, got.id, false, got.text, got.at)
			changed.emit()
			dm_received.emit(got)
		"dm_result":
			var to = _sent_to.get(str(m.get("nonce", "")))
			# kept after a refusal: a re-send's refusal may come before the first send's ok (SEN-C-581)
			if m.get("ok") == true: _sent_to.erase(str(m.get("nonce", "")))
			if to != null and m.get("ok") == true and m.get("text") is String:
				_take_last(str(to), int(m.get("id", 0)), true, str(m.text), int(m.get("at", 0)))
				changed.emit()
			dm_answered.emit(m)
		"chat_mute":   # SEN-C-581: muted or let off mid-session (until 0)
			var until = m.get("until")
			note_muted(int(until) if (until is int or until is float) and float(until) > 0 else 0)

## SEN-C-581: this sign-in's chat mute as a chat learnt it (`until` as muted_until); `muted` when it changed.
func note_muted(until: int) -> void:
	if until == muted_until: return
	muted_until = until
	muted.emit(until)

## SEN-C-582: a message that came or went is the latest with that friend (unless the list already has a newer one).
func _take_last(handle: String, id: int, mine: bool, text: String, at: int) -> void:
	if id < int(last_dm.get(handle, {}).get("id", 0)): return
	last_dm[handle] = {"id": id, "mine": mine, "text": text, "at": at}
	_last_asked[handle] = _asked

func _forget_last() -> void:
	last_dm.clear()
	_last_asked.clear()
	_sent_to.clear()

## SEN-C-582: a friend's latest message ({id, mine, text, at}), {} when they have not chatted.
func last_of(handle: String) -> Dictionary: return last_dm.get(handle, {})

func _presence(f) -> void:
	if not (f is Dictionary) or not (f.get("handle") is String) or not (f.get("online") is bool): return
	var p := {"online": bool(f.online)}
	if f.get("place") is String: p["place"] = str(f.place)
	if f.get("last_seen") is float or f.get("last_seen") is int: p["last_seen"] = int(f.last_seen)
	presence[str(f.handle)] = p

static func _refusal(code: String) -> String:
	match code:
		"FRIEND_LIMIT", "PENDING_LIMIT": return FULL
		"PEER_FRIEND_LIMIT": return PEER_FULL
		"REQUEST_LIMIT": return TOO_MANY_TODAY
		"NOT_FOUND": return GONE
	return FAILED
