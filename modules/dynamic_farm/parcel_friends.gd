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
## - unread(): the incoming requests now (SEN-C-525 adds the unread messages): the HUD avatar's dot, the profile row's
##   and the Requests tab's numbers.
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

signal changed

const NODE_NAME := "Friends"
const Api := preload("res://modules/dynamic_farm/parcel_friends_api.gd")
const POLL_SETTING := "sensen/dynamic_farm/friends_poll_seconds"
const POLL_SECONDS := 60.0
## Coming back to the front reads again, but not more often than this (a dialog's focus changes come in pairs).
const RESUME_GAP_MS := 5000
## C-561: between one line of a read and the next, after the first is done (its exit, `motion/duration/quick` 160).
const LINE_GAP_MS := 200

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
	if net != null and net.has_signal("account_changed"): net.account_changed.connect(func(_on): _look())
	_seen = _identity()   # signed in already: the first frame reads (_next_read_ms 0), unless a page read first

## Nothing reads here: a notification reaches every node while their parents are busy with it, so a read's HTTP node
## could not be added under Net (`Parent node is busy setting up children`, V-1969). The next frame reads (_process).
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_in_front = false
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_in_front = true
			_resume_read = true

func _process(_delta: float) -> void:
	if not _lines.is_empty() and int(clock.call()) >= _line_due_ms: _next_line()
	if _look(): return
	if _seen == "" or not _in_front:
		_resume_read = false
		return
	var now := int(clock.call())
	if _resume_read:
		_resume_read = false
		if now - _resumed_ms >= RESUME_GAP_MS:
			_resumed_ms = now
			refresh()
			return
	if now >= _next_read_ms and not _reading and enabled != false: refresh()   # off: no poll (C-561)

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
	_terms = null     # and its own agreement to the chat terms
	changed.emit()
	if _seen != "": refresh()

func _api() -> RefCounted:
	if not signed_in(): return null
	if api != null: return api
	if _net_api == null: _net_api = Api.new(net.client)
	return _net_api

## This account's ParcelChatTerms (SEN-C-557); null signed out.
func chat_terms() -> RefCounted:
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
	return ok and gate == _terms

# ---------------------------------------------------------------- what shows
## "friend", "incoming" (they asked), "outgoing" (the player asked) or "none".
func relation(handle: String) -> String:
	if handle == "": return "none"
	for k in ["friends", "incoming", "outgoing"]:
		for r in get(k): if str(r.handle) == handle: return {"friends": "friend", "incoming": "incoming", "outgoing": "outgoing"}[k]
	return "none"

## An action for `handle` is on its way.
func pending(handle: String) -> bool: return _pending.has(handle)

## The incoming requests now; SEN-C-525 adds the unread messages.
func unread() -> int: return incoming.size()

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
	var got = await a.list()
	_reading = false
	if not is_inside_tree(): return
	if got is String and got == Api.OFF: _turn_off()
	elif got is Dictionary and actions == _actions: _adopt(got)
	if _read_again:
		_read_again = false
		refresh()

func _adopt(got: Dictionary) -> void:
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
	changed.emit()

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
func remove(handle: String) -> void: await _act("remove", handle)

func _act(action: String, handle: String) -> void:
	var a := _api()
	if a == null or not shows() or pending(handle): return
	var who := row(handle)
	_pending[handle] = action
	changed.emit()
	var r: Dictionary
	match action:
		"accept": r = await a.accept(handle)
		"decline": r = await a.decline(handle)
		"cancel": r = await a.cancel(handle)
		_: r = await a.remove(handle)
	_pending.erase(handle)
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
		if action == "accept": say(NOW_FRIENDS % shown_name(who), ToastLayer.Severity.SUCCESS)
		elif action == "remove": say(REMOVED % shown_name(who), ToastLayer.Severity.SUCCESS)
		changed.emit()
		if not (r.get("list") is Dictionary): refresh()
		return
	if str(r.code) == "OFF":
		_turn_off()
		return
	if str(r.code) == "NOT_FOUND":
		# already gone (withdrawn, handled, expired, or no longer friends): the list as it is now
		if action != "remove": say(GONE)
	else: say(_refusal(str(r.code)), ToastLayer.Severity.ERROR)
	changed.emit()
	refresh()

static func _refusal(code: String) -> String:
	match code:
		"FRIEND_LIMIT", "PENDING_LIMIT": return FULL
		"PEER_FRIEND_LIMIT": return PEER_FULL
		"REQUEST_LIMIT": return TOO_MANY_TODAY
		"NOT_FOUND": return GONE
	return FAILED
