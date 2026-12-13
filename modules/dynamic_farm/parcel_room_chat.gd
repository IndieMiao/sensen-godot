extends Control
## C-530: the room channel's chat bar at the pier and Washington Square (SEN-C-513's second batch; the server is SEN-C-529,
## docs/plans/C-529.md; the design SEN-C-515 D-1388 图 4, 4A–4E; the owner's SEN-Q-835 R5, which adds it to the HUD
## under LOCK-06 / LOCK-30, and D4: the age page goes on with it). One layer in a room's HUD, over the other players'
## names and emote bubbles, under its top bar and its safety layer (whose drawers and cards cover it with their scrim):
##
## - The bar (4A / 4B): over the bottom left, where the quick bar's top would be less 8 (10 in from the left, 246 wide, the
##   action key's side kept clear): the input pill (34 high, `glass/fill`, a chat icon 16 and `Message` 13 ExtraBold at
##   60% white), and over it at most SHOWN of the latest lines (24 high, `glass/fillStrong`, white caption; the name
##   ExtraBold, another's in `action/selected`, the player's own `You` in light green). FADE_S after the last line the
##   lines fade out (M-05) to the pill alone; a new one fades them back in (M-14). The lines take no touch (a press there
##   is the scene's: the joystick); only the pill does. Shown while the room is joined and has a channel, the player
##   alone too; hidden while it reconnects, and not at all for a player the age page holds back (age_gate.gd), whose
##   join names no channel (P0Online.chat_version 0), so no line ever reaches them.
## - The pill opens the channel drawer (4C, room_chat_drawer.gd) in the safety layer's stack, as its people drawer: the
##   first time after the Terms of Service (C-526: `await terms.ensure`, Not now opens nothing). Muted (4E, the server's
##   MUTED, or SEN-C-568 the join's `muted_until` from the start), the pill is a lock and `Muted until <time>` (the short
##   line: the long one is cut at 246 wide, V-2038; PM C-568#50) and does not open; <time> is the phone's local `22:57`
##   the same day, `tomorrow 22:57` the next, else `Dec 12, 22:57`.
## - Sending (the drawer's): the line shows at once, faded, with a clock (sending); the server's `say_result` keeps it
##   (its id) and its `said` brings the line as the server cleaned it, which is what everyone sees, the player too.
##   Refused: FILTERED → no line, `Can't send that · try rewording`, the words kept in the field; TOO_FAST → no line,
##   `Slow down · try again in <n>s` and the send key counts down; MUTED → no line, the field a grey strip (lock +
##   `You can't chat until <time>`); TERMS_REQUIRED (the terms moved on) → no line, the words kept, the terms card again;
##   AGE_GATE (SEN-C-720: the server keeps no age answer for the account, or a no) → no line, the words kept,
##   `Chat isn't available for this account.`, and this phone's answer sent to the server again (ParcelAgeApi);
##   CHAT_CLOSED → the channel is gone (bar and drawer); anything else, or no answer within SEND_WAIT_S, or a send while
##   the room is away → the line stays marked `Not sent · tap to retry` (a tap sends it again). The server decides all of
##   them; the client never guesses (a line past MAX_CHARS cannot be typed).
## - A line said (`said`) also rises over its speaker's head (their name tag; the player's own head) for BUBBLE_S.
## - Kept: the latest KEEP lines of this layer, in memory only (nothing saved, no history from before one came in). A new
##   layer (not a reconnect to the same one) or leaving the room clears them; Block (the safety layer's `blocked`) hides
##   that person's lines at once. Long-pressing another's line in the drawer reports it (4D): the safety layer's Report
##   drawer with that line ticked under `Attach messages`, back to the chat once done.
## Copy: SEN-C-515 README §5 (PM settles it under SEN-C-45). Names and players' words are never translated.
## C-572 (C-530's V-1988 / V-2011 suggestions; docs/plans/C-572.md): a bubble stays whole on the screen, under the top
## bar (top_limit) and SIZE_SCREEN_EDGE in from the sides, its tail still pointing at the speaker; the latest line's foot
## is PILL_GAP over the pill (4A); the chat's toasts in the drawer widen to keep their sentence on one line (`Slow down ·
## try again in 4s` on a 360 wide phone); while the drawer covers the bar, the bar's lines wait to be rebuilt till it
## closes.
## C-577 (C-572's V-2050 / V-2027 suggestions; docs/plans/C-577.md): bubbles pushed down under the top bar (their speakers'
## name tags up there) stand one under another in the order they came, BUBBLE_GAP apart and clear of the bubbles over
## other heads, each line whole; no bubble (its tail included) comes down onto the chat bar's row (the pill, the bait chip
## beside it and the quick bar's place under it) nor, over the bar, onto its shown lines.
## C-579 (C-577's V-2079 / V-2078 / V-2077; docs/plans/C-579.md): bubbles lifted up to that floor (their speakers low on
## the screen) stand one over another the same way, BUBBLE_GAP apart, the newest line's on the floor; a bubble the stacking
## moves (up or down) has no tail.
## C-588 (C-579's V-2090 / V-2094; docs/plans/C-588.md): bubbles over heads in the open (neither pushed nor lifted) stand
## clear of one another the same way, BUBBLE_GAP apart: the newest where place() put it, with its tail, the earlier ones
## up from it in turn (with no room up there, down under it instead); moved, no tail. V-2120: a bubble with a tail takes
## the tail too, another keeps BUBBLE_GAP from its tip (in all three stackings).
## SEN-C-581 (C-525's follow-ups; SEN-C-568's known gap):
## - Muted mid-session, the pill locks at once (and unlocks when let off early): the server's `chat_mute` on this room
##   (P0Online.chat_muted, a mute placed by reports or by the ops command), and this sign-in's mute shared with the chat
##   page (ParcelFriends.muted: muted in a private chat, back in the room it is already locked). Its words stay as ever.
## - A Block from the private chat (the safety layer's `blocked` with peer -1) takes that person's bubble too, found by
##   their handle (V-2026); the player's own bubble stays.

signal drawer_opened
signal drawer_closed

const Drawer := preload("res://scenes/dynamic_farm/room_chat_drawer.gd")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
const Terms := preload("res://modules/dynamic_farm/parcel_chat_terms.gd")
const AgeApi := preload("res://modules/dynamic_farm/parcel_age_api.gd")
const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")
const CHAT_ICON := preload("res://assets/ui/icons/lucide/message-circle.svg")
const LOCK_ICON := preload("res://assets/ui/icons/lucide/lock-keyhole.svg")

## The channel version this build shows (the join's `chat`, SEN-C-529).
const VERSION := 1

const PLACEHOLDER := "Message"
const YOU := "You"
const FILTERED := "Can't send that · try rewording"
const TOO_FAST := "Slow down · try again in %ds"
const MUTED_UNTIL := "You can't chat until %s"
## The locked pill's (SEN-C-568, C-568#50): the drawer's strip and the MUTED answer keep MUTED_UNTIL.
const PILL_MUTED_UNTIL := "Muted until %s"
const MUTED := "You can't chat right now"
const NOT_SENT := "Not sent · tap to retry"
## SEN-C-720: the server's AGE_GATE (no age answer kept with the account, or a no). A short line for now; PM settles it
## under SEN-C-45 on SEN-C-720.
const AGE_REFUSED := "Chat isn't available for this account."

## Sizes (D-1388 README §2, 4A).
const BAR_W := 246.0
const PILL_H := 34.0
const PILL_ICON := 16.0
const LINE_H := 24.0
const LINE_GAP := 4.0
## The latest line's foot to the pill's top (4A: 12 at 2x; C-572, V-1988 measured 4.5 against the design's ~6.5).
const PILL_GAP := 6.0
const LINE_PAD := 8.0
const LEFT := 10.0
## The quick bar's top (UiTokens.SIZE_QUICK_BAR_BOTTOM + SIZE_QUICK_BAR_H over the foot) less this: the pill's bottom.
const OVER_QUICK_BAR := 8.0
const SHOWN := 3
const FADE_S := 8.0
## M-14 in, M-05 out.
const FADE_IN_MS := 200
const FADE_OUT_MS := 200
const KEEP := 100
const MAX_CHARS := 200
const SEND_WAIT_S := 10.0
const BUBBLE_S := 4.0
## Between two stacked bubbles (C-577, C-579, C-588), and from a bubble's tail tip to the chat bar (C-577).
const BUBBLE_GAP := 4.0
const SELF_COLOR := Color("C9E59A")
## A name takes at most this share of a line (a longer one is cut with …).
const NAME_SHARE := 0.7

## SEN-C-720: what an AGE_GATE answer starts besides its line: this phone's answer sent to the server again when it has
## none (ParcelAgeApi.sync_signed_in, not waited for); tests count the calls.
var age_refused := func() -> void: AgeApi.sync_signed_in()
## The room (null before attach), the safety layer whose stack the drawer opens in and whose Report it uses, the terms
## gate (one a sign-in), the place for the drawer's title (`Aquatic Park`), and the scene's name tags and emotes (where
## the bubbles go).
var online: P0Online
var safety: Control
var terms: RefCounted
var place := ""
var tags: Control
var emotes: Control
## The player's own head on the screen (INF: off it); the scene sets it a frame.
var self_head := Vector2.INF
## The system's bottom inset (a gesture bar) and the top bar's bottom edge (the drawer stays under it).
var safe_bottom := 0.0
var top_limit := 120.0
## Every line kept, oldest first: {key, msg, peer, handle, name, text, at, mine, state ("sent" | "sending" | "failed"), nonce}.
var lines: Array = []
## The room has a channel and this client takes part (joined with `chat` and the room said yes).
var open := false
## Muted till then (device unix ms; 0 not muted; -1 muted with no end given).
var muted_until := 0
## The send key waits till then (device ticks ms; 0 ready).
var send_ready_at := 0
var drawer: Control
## SEN-C-581: the friends service whose chat mute this sign-in shares (the safety layer's `friends`; tests set their own).
var friends: Node
## Device clock (unix ms) and ticks (ms); tests set their own.
var now_ms := func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
var ticks_ms := func() -> int: return Time.get_ticks_msec()

var bar: Control
var pill: PanelContainer
var pill_icon: TextureRect
var pill_text: Label
var bar_lines: VBoxContainer
var bubbles: Control
var toast: ToastLayer
var _key := 0
var _nonce := 0
var _faded_in := false
var _last_line_ms := -1
var _fade: Tween
var _opening := false
## The bar's lines changed while the drawer covered them (rebuilt when it closes).
var _bar_stale := false

func _init() -> void:
	name = "RoomChat"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	bubbles = Control.new()
	bubbles.name = "ChatBubbles"
	bubbles.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bubbles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bubbles)
	_build_bar()
	toast = ToastLayer.new()
	toast.name = "ChatToasts"

# ---------------------------------------------------------------- wiring
## The room's connection: its join names the channel only for a player the age page lets through (SEN-Q-835 D4); the
## safety layer (room_safety.gd) holds the drawer, the Report drawer and the Block; `client` is the sign-in whose terms
## the first open asks (ParcelChatTerms.for_client; tests hand in their own `terms` first).
func attach(o: P0Online, safety_: Control, place_: String, client: ApiClient = null) -> void:
	online = o
	safety = safety_
	place = place_
	if terms == null and client != null: terms = Terms.for_client(client)
	if o == null: return
	o.chat_version = VERSION if AgeGate.chat_allowed() else 0
	o.joined.connect(_on_joined)
	o.connection_changed.connect(_on_connection)
	o.said.connect(_on_said)
	o.say_answered.connect(_on_answer)
	o.roster_changed.connect(_on_roster)
	o.chat_muted.connect(_on_chat_muted)
	if safety != null and safety.has_signal(&"blocked"): safety.connect(&"blocked", hide_person)
	if safety != null and safety.get("stack") is ModalStack: (safety.stack as ModalStack).closed.connect(_on_stack_closed)
	if friends == null and safety != null:   # its friends are found in its _ready (room_safety.gd)
		if safety.is_node_ready(): share_mute(safety.get("friends"))
		else: safety.ready.connect(func(): share_mute(safety.get("friends")), CONNECT_ONE_SHOT)
	elif friends != null: share_mute(friends)

## SEN-C-581: the sign-in's chat mute shared with the chat page through `f` (a ParcelFriends; null: none).
func share_mute(f: Node) -> void:
	if f == null or not f.has_signal(&"muted"): return
	friends = f
	if not f.is_connected(&"muted", _on_shared_mute): f.connect(&"muted", _on_shared_mute)

## Told elsewhere (the chat page's MUTED, the social connection's push): the pill and the drawer follow.
func _on_shared_mute(until: int) -> void:
	if until == muted_until: return
	muted_until = until
	_refresh_bar()
	_refresh_drawer()

## The server's push on this room: muted till `until`, or let off (0).
func _on_chat_muted(until: int) -> void:
	muted_until = until
	_tell_mute()
	_refresh_bar()
	_refresh_drawer()

func _tell_mute() -> void:
	if is_instance_valid(friends) and friends.has_method(&"note_muted"): friends.call("note_muted", muted_until)

func _on_joined(info: Dictionary) -> void:
	var was_open := open
	open = online != null and online.chat_version > 0 and info.get("chat") == true
	if not bool(info.get("rejoined", false)) or not was_open: _clear()
	# SEN-C-568: a muted player's join says till when; none: not muted (lifted meanwhile, or never)
	var until = info.get("muted_until")
	var told := open and (until is int or until is float)
	muted_until = int(until) if told and float(until) > 0 else 0
	# SEN-C-581: a join without it may only mean the look-up failed: not told. SEN-C-590: 0 says not muted (lifted
	# while away), so the chat page's strip goes too.
	if told: _tell_mute()
	if not open: _close_drawer()
	_refresh_bar()
	_refresh_drawer()

## The connection dropped: the bar goes till the room is back; lines on their way are not sent.
func _on_connection(connected: bool) -> void:
	if connected: return
	for l in lines:
		if l.state == "sending": l.state = "failed"
	bar.visible = false
	_refresh_drawer()

func _on_roster() -> void:
	_refresh_drawer()

## Leaving the room or a page over it: the drawer and the bubbles go, the lines with them (nothing is kept).
func close() -> void:
	_close_drawer()
	_clear()
	open = false
	bar.visible = false

# ---------------------------------------------------------------- lines in
func _on_said(m: Dictionary) -> void:
	if online == null or not open: return
	var peer := int(m.get("id", -1))
	var member: Dictionary = online.members.get(peer, {})
	var mine := peer == online.self_id
	if member.is_empty() and not mine: return   # not in the roster (yet): the server only sends those one sees
	var msg := int(m.get("msg", 0))
	var line: Dictionary = {}
	if mine:
		for l in lines:
			if l.mine and int(l.msg) == msg and msg > 0: line = l
	if line.is_empty():
		line = _line(peer, str(member.get("player", "")), RoomOnline.NameTags.tag_text(member), mine)
		lines.append(line)
	line.msg = msg
	line.text = str(m.text)
	line.at = int(m.get("at", now_ms.call()))
	line.state = "sent"
	_trim()
	_last_line_ms = int(ticks_ms.call())
	_refresh_bar(true)
	_refresh_drawer()
	show_bubble(-1 if mine else peer, str(m.text))

func _line(peer: int, handle: String, who: String, mine: bool) -> Dictionary:
	_key += 1
	return {"key": _key, "msg": 0, "peer": peer, "handle": handle, "name": YOU if mine else who, "text": "", "at": 0,
		"mine": mine, "state": "sent", "nonce": 0}

func _trim() -> void:
	while lines.size() > KEEP: lines.pop_front()

func _clear() -> void:
	lines.clear()
	for b in bubbles.get_children(): b.queue_free()
	_last_line_ms = -1
	_refresh_bar()
	_refresh_drawer()

## Block (the safety layer's): their lines go from the bar and the drawer, and their bubble — by its peer, or by the handle
## when the Block came from the private chat (peer -1, SEN-C-581); never the player's own.
func hide_person(peer: int, handle: String) -> void:
	lines = lines.filter(func(l): return not (int(l.peer) == peer or (handle != "" and str(l.handle) == handle)))
	for b in bubbles.get_children():
		var p := int(b.get_meta(&"peer", -1))
		if p >= 0 and (p == peer or (handle != "" and str(b.get_meta(&"handle", "")) == handle)): b.queue_free()
	_refresh_bar()
	_refresh_drawer()

# ---------------------------------------------------------------- sending
## A line from the drawer's field: shown at once as sending; false when it could not go (the words stay in the field).
func send(text: String) -> bool:
	var t := text.strip_edges()
	if t == "" or online == null or not open or muted() or waiting_s() > 0: return false
	var line := _line(online.self_id, "", YOU, true)
	line.text = t
	line.at = now_ms.call()
	lines.append(line)
	_trim()
	_go(line)
	return true

## A line marked `Not sent` sent again (a tap on it).
func retry(key: int) -> void:
	for l in lines:
		if int(l.key) == key and l.state == "failed":
			lines.erase(l)
			lines.append(l)
			_go(l)
			return

func _go(line: Dictionary) -> void:
	_nonce += 1
	line.nonce = _nonce
	line.state = "sending"
	line.msg = 0
	if online == null or not online.say_line(str(line.text), _nonce): line.state = "failed"
	else: _expire(line, _nonce)
	_refresh_drawer()

## No answer in SEND_WAIT_S: not sent.
func _expire(line: Dictionary, nonce: int) -> void:
	if not is_inside_tree(): return
	await get_tree().create_timer(SEND_WAIT_S).timeout
	if int(line.nonce) == nonce and line.state == "sending" and int(line.msg) == 0:
		line.state = "failed"
		_refresh_drawer()

func _on_answer(r: Dictionary) -> void:
	var nonce := int(r.get("nonce", -1))
	var line: Dictionary = {}
	# a line marked `Not sent` after SEND_WAIT_S is taken back by its nonce when the answer comes late (V-1967 1): it went
	for l in lines:
		if l.mine and int(l.nonce) == nonce and int(l.msg) == 0 and l.state in ["sending", "failed"]: line = l
	if line.is_empty(): return
	if r.get("ok") == true:
		line.msg = int(r.get("msg", 0))   # sending again till its `said` comes back (one row, not a second one)
		line.state = "sending"
		_refresh_drawer()
		return
	if line.state == "failed" and not code_removes(str(r.get("code", ""))): return   # already marked as not sent
	var code := str(r.get("code", ""))
	match code:
		"FILTERED", "TOO_FAST", "MUTED", "TERMS_REQUIRED", "EMPTY", "AGE_GATE":
			lines.erase(line)
			_refused(code, r, str(line.text))
		"CHAT_CLOSED":
			lines.erase(line)
			open = false
			_close_drawer()
			_refresh_bar()
		_:
			line.state = "failed"
	_refresh_drawer()

## A refusal that takes the line away (the words go back to the field or the channel closes) rather than marking it.
static func code_removes(code: String) -> bool:
	return code in ["FILTERED", "TOO_FAST", "MUTED", "TERMS_REQUIRED", "EMPTY", "CHAT_CLOSED", "AGE_GATE"]

func _refused(code: String, r: Dictionary, text: String) -> void:
	match code:
		"FILTERED", "EMPTY":
			say(FILTERED, ToastLayer.Severity.REFUSED)
		"TOO_FAST":
			var s := maxi(1, ceili(float(r.get("retry_after", 1))))
			send_ready_at = int(ticks_ms.call()) + s * 1000
			say(TOO_FAST % s, ToastLayer.Severity.REFUSED)
		"MUTED":
			var until = r.get("until")
			muted_until = int(until) if (until is int or until is float) and float(until) > 0 else -1
			_tell_mute()
			_refresh_bar()
		"TERMS_REQUIRED":
			if terms != null: terms.call("refused")
			_ask_terms_again()
		"AGE_GATE":
			say(AGE_REFUSED, ToastLayer.Severity.REFUSED)
			age_refused.call()
	if is_instance_valid(drawer) and code != "MUTED": drawer.call("keep_text", text)

func _ask_terms_again() -> void:
	if terms == null or not is_instance_valid(safety): return
	if safety.get("toast") is ToastLayer: terms.set("toast", safety.toast)
	await terms.call("ensure", safety)

## A toast in the chat's place: over the drawer's field while it is open, else the room's own (the safety layer's).
func say(text: String, severity := ToastLayer.Severity.INFO) -> void:
	if is_instance_valid(drawer) and toast.is_inside_tree():
		toast.anchor_above(drawer.call("input_bar"), ToastLayer.WIDTH, true)
		toast.show_toast(text, severity)
	elif is_instance_valid(safety) and safety.get("toast") is ToastLayer:
		(safety.toast as ToastLayer).show_toast(text, severity)

## Seconds the send key still waits (TOO_FAST), 0 ready.
func waiting_s() -> int:
	return maxi(0, ceili((send_ready_at - int(ticks_ms.call())) / 1000.0))

## Muted now (the server's MUTED, till its time).
func muted() -> bool:
	if muted_until == 0: return false
	if muted_until > 0 and int(now_ms.call()) >= muted_until:
		muted_until = 0
		return false
	return true

## The muted line: `You can't chat until 18:30` (until_text), or without an end.
func muted_text() -> String:
	if muted_until <= 0: return MUTED
	return MUTED_UNTIL % until_text(muted_until, int(now_ms.call()))

## The locked pill's line: `Muted until 18:30` (until_text), or without an end.
func pill_muted_text() -> String:
	if muted_until <= 0: return MUTED
	return PILL_MUTED_UNTIL % until_text(muted_until, int(now_ms.call()))

## SEN-C-568: when a mute ends, in the phone's local time (24 h): `22:57` the same day as `now_ms`, `tomorrow 22:57` the
## next, `Dec 12, 22:57` later.
static func until_text(unix_ms: int, now_ms: int) -> String:
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(floori(unix_ms / 1000.0) + bias)
	var days := floori((unix_ms / 1000.0 + bias) / 86400.0) - floori((now_ms / 1000.0 + bias) / 86400.0)
	if days <= 0: return clock_text(unix_ms)
	if days == 1: return "tomorrow " + clock_text(unix_ms)
	return "%s %d, %s" % [MONTHS[int(t.month) - 1], int(t.day), clock_text(unix_ms)]

## Unix ms as the phone's local HH:MM.
static func clock_text(unix_ms: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var t := Time.get_datetime_dict_from_unix_time(floori(unix_ms / 1000.0) + bias * 60)
	return "%02d:%02d" % [int(t.hour), int(t.minute)]

# ---------------------------------------------------------------- the drawer
## C-604: Enter on the keyboard: the pill as tapped (while the bar shows), and the drawer's field then takes the typing.
func open_typing() -> void:
	if bar == null or not bar.is_visible_in_tree(): return
	open_drawer(true)

## The pill: the terms first (the first time), then the drawer in the safety layer's stack. Muted, nothing. `typing`
## (C-604): the field has the focus once the drawer is up.
func open_drawer(typing := false) -> void:
	if not open or muted() or _opening or is_instance_valid(drawer) or not is_instance_valid(safety): return
	if is_instance_valid(emotes) and emotes.has_method("close_ring"): emotes.call("close_ring")
	_opening = true
	var ok := true
	if terms != null:
		if safety.get("toast") is ToastLayer: terms.set("toast", safety.toast)   # a status it cannot read says so here
		ok = await terms.call("ensure", safety)
	_opening = false
	if not ok or not open or not is_inside_tree() or not is_instance_valid(safety): return
	_show_drawer()
	if typing and is_instance_valid(drawer): drawer.call(&"type_in")

func _show_drawer() -> void:
	var stack: ModalStack = safety.get("stack")
	if stack == null: return
	var d: Control = Drawer.new(self)
	d.theme = UiKit.theme()
	stack.open_drawer(d)
	drawer = d
	if toast.get_parent() != null: toast.get_parent().remove_child(toast)
	safety.add_child(toast)   # over the stack: the toasts sit over the drawer's field
	_refresh_bar()
	drawer_opened.emit()

func _close_drawer() -> void:
	if is_instance_valid(drawer) and is_instance_valid(safety):
		var stack: ModalStack = safety.get("stack")
		if stack != null and stack.drawer() == drawer: stack.close_drawer()
	_drawer_gone()

func _on_stack_closed(_layer: int, content: Control) -> void:
	if content == drawer: _drawer_gone()

func _drawer_gone() -> void:
	if drawer == null: return
	drawer = null
	if toast.get_parent() != null:
		toast.dismiss()
		toast.get_parent().remove_child(toast)
	_refresh_bar(_bar_stale and _last_line_ms >= 0 and int(ticks_ms.call()) - _last_line_ms < int(FADE_S * 1000.0))
	drawer_closed.emit()

func _refresh_drawer() -> void:
	if is_instance_valid(drawer): drawer.call("refresh")

## The drawer's title: `Aquatic Park · Layer 1` (the people drawer's).
func title() -> String:
	var layer := maxi(1, online.room) if online != null else 1
	return "%s · Layer %d" % [place, layer] if place != "" else "Layer %d" % layer

## A line's long press (4D): the safety layer's Report with that line ticked among the person's latest; the chat opens
## again once the report is done or closed.
func report(key: int) -> void:
	var line: Dictionary = {}
	for l in lines: if int(l.key) == key: line = l
	if line.is_empty() or bool(line.mine) or not is_instance_valid(safety) or not safety.has_method("start_report"): return
	var theirs := lines.filter(func(l): return int(l.peer) == int(line.peer) and not l.mine and int(l.msg) > 0)
	theirs = theirs.slice(maxi(0, theirs.size() - 5))
	var attach: Array = []
	for l in theirs:
		attach.append({"msg": int(l.msg), "text": str(l.text), "at": int(l.at), "on": int(l.key) == key})
	attach.reverse()   # the latest first
	drawer = null   # the Report drawer takes the stack's place; the chat comes back after
	if toast.get_parent() != null: toast.get_parent().remove_child(toast)
	safety.call("start_report", int(line.peer), attach, func(): if open: _show_drawer())
	drawer_closed.emit()

# ---------------------------------------------------------------- the bar
func _build_bar() -> void:
	bar = Control.new()
	bar.name = "ChatBar"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.visible = false
	add_child(bar)
	bar_lines = VBoxContainer.new()
	bar_lines.name = "Lines"
	bar_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_lines.add_theme_constant_override(&"separation", int(LINE_GAP))
	bar_lines.modulate.a = 0.0
	bar.add_child(bar_lines)
	pill = PanelContainer.new()
	pill.name = "Pill"
	pill.mouse_filter = Control.MOUSE_FILTER_STOP
	pill.custom_minimum_size = Vector2(BAR_W, PILL_H)
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_GLASS_FILL
	sb.set_corner_radius_all(int(PILL_H * 0.5))
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.anti_aliasing = true
	pill.add_theme_stylebox_override(&"panel", sb)
	pill.gui_input.connect(_pill_input)
	bar.add_child(pill)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 8)
	pill.add_child(row)
	pill_icon = UiKit.icon(CHAT_ICON, PILL_ICON)
	pill_icon.name = "Icon"
	pill_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pill_icon)
	pill_text = UiKit.label(PLACEHOLDER, UiTokens.STYLE_C13_XB, UiTokens.COLOR_TEXT_ON_DARK)
	pill_text.name = "Text"
	pill_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	pill_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pill_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(pill_text)

func _pill_input(e: InputEvent) -> void:
	var up: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed)
	if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.get("pressed") == true: pill.accept_event()
	if up:
		pill.accept_event()
		open_drawer()

## The bar's state: shown with the channel, the pill (muted or not), the latest lines (`fresh`: one just came in).
func _refresh_bar(fresh := false) -> void:
	if bar == null: return
	bar.visible = open and online != null and online.epoch > 0
	var is_muted := muted()
	pill_icon.texture = LOCK_ICON if is_muted else CHAT_ICON
	pill_text.text = pill_muted_text() if is_muted else PLACEHOLDER
	pill_text.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_ON_DARK if is_muted else Color(1, 1, 1, 0.6))
	# C-572: under the drawer the lines are not seen; a busy room's lines are built once it closes (V-2011).
	if is_instance_valid(drawer) and bar.visible:
		_bar_stale = true
		return
	_bar_stale = false
	var shown := lines.filter(func(l): return l.state == "sent")
	shown = shown.slice(maxi(0, shown.size() - SHOWN))
	for c in bar_lines.get_children():
		bar_lines.remove_child(c)
		c.queue_free()
	for l in shown: bar_lines.add_child(_bar_line(l))
	if fresh: _fade_lines(true)
	elif shown.is_empty(): bar_lines.modulate.a = 0.0
	_place_bar()

func _bar_line(l: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.name = "Line_%d" % int(l.key)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_GLASS_FILL_STRONG
	sb.set_corner_radius_all(int(LINE_H * 0.5))
	sb.content_margin_left = LINE_PAD
	sb.content_margin_right = LINE_PAD
	sb.anti_aliasing = true
	p.add_theme_stylebox_override(&"panel", sb)
	var rt := RichTextLabel.new()
	rt.name = "Text"
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.autowrap_mode = TextServer.AUTOWRAP_OFF
	rt.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	rt.text_direction = Control.TEXT_DIRECTION_LTR
	var size_px := 12
	var who := str(l.name)
	var text := str(l.text)
	# players' names and words: Noto Sans SC behind Nunito when they hold Chinese (C-741), measured as drawn
	var bold := ChatFont.font_for(who, &"extrabold")
	var plain := ChatFont.font_for(text, &"bold")
	rt.add_theme_font_override(&"normal_font", plain)
	rt.add_theme_font_override(&"bold_font", bold)
	rt.add_theme_font_size_override(&"normal_font_size", size_px)
	rt.add_theme_font_size_override(&"bold_font_size", size_px)
	rt.add_theme_color_override(&"default_color", UiTokens.COLOR_TEXT_ON_DARK)
	var name_color := SELF_COLOR if bool(l.mine) else UiTokens.COLOR_ACTION_SELECTED
	# one line, cut with … to the bar's width (the name kept whole up to NAME_SHARE of it)
	var room_w := BAR_W - LINE_PAD * 2.0
	who = _cut(who, bold, size_px, room_w * NAME_SHARE)
	var who_w := bold.get_string_size(who + " ", HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	text = _cut(text.replace("\n", " "), plain, size_px, room_w - who_w)
	rt.text = "[b][color=#%s]%s[/color][/b] %s" % [name_color.to_html(false), _escape(who), _escape(text)]
	rt.custom_minimum_size.y = LINE_H
	rt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(rt)
	p.custom_minimum_size.y = LINE_H
	return p

static func _escape(s: String) -> String:
	return s.replace("[", "[lb]")

## `s` cut with … to `w` wide in `font` at `size`: the longest start that fits with the …, found by halving (C-572: it
## was measured again for every character cut, a long line's hundreds of times).
static func _cut(s: String, font: Font, size: int, w: float) -> String:
	if font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= w: return s
	var lo := 1   # kept even when nothing fits
	var hi := s.length() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if font.get_string_size(s.substr(0, mid) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= w: lo = mid
		else: hi = mid - 1
	return s.substr(0, lo).strip_edges(false, true) + "…"

func _fade_lines(show: bool) -> void:
	if _fade != null and _fade.is_valid(): _fade.kill()
	_faded_in = show
	_fade = create_tween()
	_fade.tween_property(bar_lines, ^"modulate:a", 1.0 if show else 0.0, UiKit.secs(FADE_IN_MS if show else FADE_OUT_MS)) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if show else Tween.EASE_IN)

func _place_bar() -> void:
	var view := size if size.y > 0.0 else get_viewport_rect().size
	var bottom := view.y - safe_bottom - float(UiTokens.SIZE_QUICK_BAR_BOTTOM + UiTokens.SIZE_QUICK_BAR_H) - OVER_QUICK_BAR
	pill.size = Vector2(BAR_W, PILL_H)
	pill.position = Vector2(0, -PILL_H)
	var h := bar_lines.get_combined_minimum_size().y
	bar_lines.position = Vector2(0, -PILL_H - (PILL_GAP + h if h > 0.0 else 0.0))
	bar_lines.size = Vector2(BAR_W, h)
	bar.position = Vector2(LEFT, bottom)
	bar.size = Vector2(BAR_W, 0)

## The pill's rect in this layer (tests, shots).
func pill_rect() -> Rect2: return Rect2(bar.position + pill.position, pill.size)

func _process(dt: float) -> void:
	if bar.visible:
		_place_bar()
		if _faded_in and _last_line_ms >= 0 and int(ticks_ms.call()) - _last_line_ms >= int(FADE_S * 1000.0): _fade_lines(false)
		# the mute over, or its day changed (`tomorrow 22:57` at midnight: `22:57`)
		if muted_until != 0 and (not muted() or pill_text.text != pill_muted_text()): _refresh_bar()
	_step_bubbles(dt)

# ---------------------------------------------------------------- bubbles over heads
## The line `text` over `peer`'s name tag (-1: over the player's head) for BUBBLE_S, in place of one already there.
func show_bubble(peer: int, text: String) -> void:
	var old := bubbles.get_node_or_null("Bubble_%d" % peer)
	if old != null:
		bubbles.remove_child(old)
		old.queue_free()
	var b := Bubble.new(text)
	b.name = "Bubble_%d" % peer
	b.set_meta(&"peer", peer)
	if peer >= 0 and online != null: b.set_meta(&"handle", str(online.members.get(peer, {}).get("player", "")))
	b.visible = false
	bubbles.add_child(b)

func bubble(peer: int) -> Control:
	var b := bubbles.get_node_or_null("Bubble_%d" % peer)
	return b if b != null and not b.is_queued_for_deletion() else null

func _step_bubbles(dt: float) -> void:
	var room := bubble_bounds()
	var lines_zone := bar_lines_zone()
	var taken: Array[Rect2] = []
	var over: Array = []
	var pushed: Array = []
	var lifted: Array = []
	for b in bubbles.get_children():
		if b.is_queued_for_deletion(): continue
		var peer := int(b.get_meta(&"peer", -1))
		if peer >= 0 and (online == null or not online.members.has(peer)):
			b.queue_free()
			continue
		b.left -= dt
		if b.left <= 0.0:
			b.leave()
			continue
		b.place(_tip(peer), room, lines_zone)
		if not b.visible: continue
		if b.pushed: pushed.append(b)
		elif b.lifted: lifted.append(b)
		else: over.append(b)
	# C-588: the ones over their speakers' heads, newest first (it keeps its place and tail), each in the first place
	# up from where place() put it clear of those already standing; with no room up there, the first one down
	for i in range(over.size() - 1, -1, -1):
		_stack_over(over[i], taken, room, lines_zone)
		taken.append(_taken_by(over[i]))
	# C-577: the ones pushed under the top bar, in the order they came (a new line's bubble is the last child), each in
	# the first place down from there clear of those already standing
	for b in pushed:
		_stack(b, taken, room, lines_zone)
		taken.append(_taken_by(b))
	# C-579: the ones lifted up to the floor, newest first (it keeps the floor), each in the first place up from there
	# clear of those already standing
	for i in range(lifted.size() - 1, -1, -1):
		_stack_up(lifted[i], taken, room)
		taken.append(_taken_by(lifted[i]))

## `b` (pushed down under the top bar) moved down till it is BUBBLE_GAP clear of every rect in `taken`; no further down
## than its floor (room's bottom; the lines' top over the bar): with no room left there it stays on the floor.
func _stack(b: Control, taken: Array[Rect2], room: Rect2, lines_zone: Rect2) -> void:
	_moved_to(b, Vector2(b.position.x, minf(_down_from(b, taken), _floor_y(b, room, lines_zone))).round())

## `b` (lifted up to its floor, C-579) moved up till it is BUBBLE_GAP clear of every rect in `taken`; no further up than
## room's top: with no room left there it stays at the top.
func _stack_up(b: Control, taken: Array[Rect2], room: Rect2) -> void:
	_moved_to(b, Vector2(b.position.x, maxf(_up_from(b, taken), room.position.y)).round())

## `b` (over its speaker's head, C-588) moved up till it is BUBBLE_GAP clear of every rect in `taken`; when that would
## take it over room's top, down till clear instead, no further than its floor; with no room either way, at the top.
func _stack_over(b: Control, taken: Array[Rect2], room: Rect2, lines_zone: Rect2) -> void:
	var y := _up_from(b, taken)
	if y < room.position.y:
		var down := _down_from(b, taken)
		y = down if down <= _floor_y(b, room, lines_zone) else room.position.y
	_moved_to(b, Vector2(b.position.x, y).round())

## What `b` takes as it stands: its rect and, with a tail, the tail down to its tip (C-588 V-2120: as C-577 keeps the
## tail tip BUBBLE_GAP over the chat bar, another bubble keeps BUBBLE_GAP from it).
func _taken_by(b: Control) -> Rect2:
	var r: Rect2 = b.get_rect()
	if b.tail_x >= 0.0: r.size.y += Bubble.TAIL
	return r

## `b`'s height where it stands at `at`: with its tail (only where place() put it; moved, it has none).
func _height_at(b: Control, at: Vector2) -> float:
	return b.size.y + (Bubble.TAIL if b.tail_x >= 0.0 and at.is_equal_approx(b.position) else 0.0)

## The lowest y for `b`'s top in `room`: its foot on its floor (room's bottom; the lines' top over the bar).
func _floor_y(b: Control, room: Rect2, lines_zone: Rect2) -> float:
	return maxf(room.position.y, b.floor_in(room, lines_zone) - b.size.y)

## The first y down from where `b` stands at which it (its tail included while it has one) is BUBBLE_GAP clear of every
## rect in `taken` (their tails included).
func _down_from(b: Control, taken: Array[Rect2]) -> float:
	var at := b.position
	var moved := true
	var guard := taken.size() + 1
	while moved and guard > 0:
		moved = false
		guard -= 1
		var mine := Rect2(at, Vector2(b.size.x, _height_at(b, at))).grow(BUBBLE_GAP * 0.5)
		for r in taken:
			if mine.intersects(r.grow(BUBBLE_GAP * 0.5)) and r.end.y + BUBBLE_GAP > at.y:
				at.y = r.end.y + BUBBLE_GAP
				moved = true
				break
	return at.y

## The first y up from where `b` stands at which it (its tail included while it has one) is BUBBLE_GAP clear of every
## rect in `taken` (their tails included).
func _up_from(b: Control, taken: Array[Rect2]) -> float:
	var at := b.position
	var moved := true
	var guard := taken.size() + 1
	while moved and guard > 0:
		moved = false
		guard -= 1
		var mine := Rect2(at, Vector2(b.size.x, _height_at(b, at))).grow(BUBBLE_GAP * 0.5)
		for r in taken:
			if mine.intersects(r.grow(BUBBLE_GAP * 0.5)) and r.position.y - BUBBLE_GAP < at.y + mine.size.y - BUBBLE_GAP:
				at.y = r.position.y - BUBBLE_GAP - b.size.y
				moved = true
				break
	return at.y

## `b` at `at`; moved off where place() put it, its tail would point at nothing there: none (C-577's V-2077).
func _moved_to(b: Control, at: Vector2) -> void:
	if at.is_equal_approx(b.position): return
	b.position = at
	b.tail_x = -1.0

## Where a bubble may stand (C-572, V-1988 S1): under the top bar (top_limit, the drawer's and the room toasts' top),
## SIZE_SCREEN_EDGE in from the sides; C-577 (V-2027 3): its tail tip BUBBLE_GAP over the chat bar's row (the pill's top
## where the bar stands, hidden or not: the bait chip beside it, the quick bar's place under it), so it never sits on it.
func bubble_bounds() -> Rect2:
	var view := size if size.y > 0.0 else get_viewport_rect().size
	var edge := float(UiTokens.SIZE_SCREEN_EDGE)
	var bottom := bar_row_top(view) - Bubble.TAIL - BUBBLE_GAP
	return Rect2(edge, top_limit, maxf(0.0, view.x - edge * 2.0), maxf(0.0, bottom - top_limit))

## The pill's top in this layer (where _place_bar puts it).
func bar_row_top(view := Vector2.ZERO) -> float:
	if view == Vector2.ZERO: view = size if size.y > 0.0 else get_viewport_rect().size
	return view.y - safe_bottom - float(UiTokens.SIZE_QUICK_BAR_BOTTOM + UiTokens.SIZE_QUICK_BAR_H) - OVER_QUICK_BAR - PILL_H

## The bar's shown lines (C-577), the bar's width from their top to the pill, made for Bubble.place: a bubble over it in
## width keeps its tail tip BUBBLE_GAP over it. Empty while the bar is hidden or its lines faded out.
func bar_lines_zone() -> Rect2:
	if not bar.visible or bar_lines.get_child_count() == 0 or (not _faded_in and bar_lines.modulate.a <= 0.0): return Rect2()
	var top := bar.position.y + bar_lines.position.y
	var bottom := bar.position.y + pill.position.y
	if bottom - top <= 0.0: return Rect2()
	return Rect2(LEFT, top - Bubble.TAIL - BUBBLE_GAP, BAR_W, bottom - top + Bubble.TAIL + BUBBLE_GAP)

## Where a bubble's tail points: over the name tag (another) or the head (the player), over an emote bubble showing there.
func _tip(peer: int) -> Vector2:
	var at := Vector2.INF
	if peer < 0: at = self_head - Vector2(0, 6) if self_head.is_finite() else Vector2.INF
	else:
		var tag: Control = tags.call("tag", peer) if is_instance_valid(tags) and tags.has_method("tag") else null
		if tag != null and tag.visible: at = Vector2(tag.position.x + tag.size.x * 0.5, tag.position.y - 6.0)
	if not at.is_finite(): return at
	var emote: Control = emotes.call("bubble", peer) if is_instance_valid(emotes) and emotes.has_method("bubble") else null
	if emote != null and emote.visible: at.y = minf(at.y, emote.position.y - 4.0)
	return at

## A line over a head: white, radius 12, 12 Bold, at most BUBBLE_W wide in two lines (then …), a tail 6 down, e1.
## C-572: kept inside place()'s bounds; moved aside, its tail still under the speaker (clear of the rounded corners);
## pushed down past the speaker (a head under the top bar), no tail (C-577: `pushed`, stacked by the layer; C-579:
## `lifted` up to the floor, stacked up by the layer; C-588: the others stacked up clear of one another, the newest in
## place; moved by the stacking, no tail). A line that wraps shows both its lines: Godot's
## Label counts one line_spacing (-1 in C12B) fewer in its minimum height than it needs to show two lines, so the
## second was left blank and the first cut with … (C-530's pictures).
class Bubble extends PanelContainer:
	const BUBBLE_W := 180.0
	const TAIL := 6.0
	const RADIUS := 12.0
	var left := BUBBLE_S
	var leaving := false
	var label: Label
	## The tail's middle from the bubble's left edge (-1: none).
	var tail_x := -1.0
	## Pushed down under the top bar (its speaker's head up there) at the last place().
	var pushed := false
	## Lifted up to its floor (its speaker low on the screen, by the chat bar) at the last place() (C-579).
	var lifted := false
	var _drawn_tail := -1.0   # tail_x as last drawn
	var _wraps := false   # wider than one line: two lines' height once in the tree

	func _init(text: String) -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = UiTokens.COLOR_WORLD_BUBBLE
		sb.set_corner_radius_all(int(RADIUS))
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		sb.shadow_color = UiTokens.ELEVATION_E1_COLOR
		sb.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
		sb.anti_aliasing = true
		add_theme_stylebox_override(&"panel", sb)
		label = UiKit.label(text.replace("\n", " "), UiTokens.STYLE_C12_B)
		label.name = "Text"
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.max_lines_visible = 2
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ChatFont.fit(label, label.text)   # their words: Noto Sans SC behind Nunito when they hold Chinese (C-741)
		add_child(label)
		var font := ChatFont.font_for(label.text)
		var natural := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		label.custom_minimum_size.x = minf(ceilf(natural) + 1.0, BUBBLE_W - 20.0)
		_wraps = natural + 1.0 > BUBBLE_W - 20.0
		modulate.a = 0.0
		var t := create_tween()
		t.tween_property(self, ^"modulate:a", 1.0, UiKit.secs(FADE_IN_MS))

	## tail_x as it stands once the layer has placed (and maybe stacked) it this frame (the layer's _process runs first).
	func _process(_dt: float) -> void:
		if not is_equal_approx(tail_x, _drawn_tail): queue_redraw()

	func _draw() -> void:
		_drawn_tail = tail_x
		if tail_x < 0.0: return
		var mid := tail_x
		draw_colored_polygon(PackedVector2Array([Vector2(mid - TAIL, size.y - 1.0), Vector2(mid + TAIL, size.y - 1.0), Vector2(mid, size.y + TAIL)]),
			UiTokens.COLOR_WORLD_BUBBLE)

	func leave() -> void:
		if leaving: return
		leaving = true
		var t := create_tween()
		t.tween_property(self, ^"modulate:a", 0.0, UiKit.secs(FADE_OUT_MS))
		t.tween_callback(queue_free)

	## Its foot's lowest line in `bounds`: the bounds' bottom, or over `keep_off` when it stands over it in width.
	func floor_in(bounds: Rect2, keep_off := Rect2()) -> float:
		var y := bounds.end.y
		if keep_off.has_area() and position.x < keep_off.end.x and position.x + size.x > keep_off.position.x:
			y = minf(y, keep_off.position.y)
		return y

	## Its tail's tip at `tip` (INF: hidden), the bubble kept whole inside `bounds` (an empty one: anywhere) and, where
	## it stands over `keep_off` in width, above it (C-577).
	func place(tip: Vector2, bounds := Rect2(), keep_off := Rect2()) -> void:
		visible = tip.is_finite()
		pushed = false
		lifted = false
		if not visible: return
		if _wraps and label.custom_minimum_size.y <= 0.0:
			# a line's height as its text shapes it: Noto Sans SC behind Nunito (C-741) stands taller than the font's
			# own height, which left room for one line of Chinese and an … (C-746)
			var f := label.get_theme_font(&"font")
			var line := f.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).y
			label.custom_minimum_size.y = ceilf(line * 2.0 + float(label.get_theme_constant(&"line_spacing")))
		reset_size()
		var at := Vector2(tip.x - size.x * 0.5, tip.y - TAIL - size.y)
		if bounds.has_area():
			pushed = at.y < bounds.position.y
			at.x = clampf(at.x, bounds.position.x, maxf(bounds.position.x, bounds.end.x - size.x))
			position.x = roundf(at.x)
			var lowest := maxf(bounds.position.y, floor_in(bounds, keep_off) - size.y)
			lifted = not pushed and at.y > lowest
			at.y = clampf(at.y, bounds.position.y, lowest)
		position = at.round()
		tail_x = -1.0
		if tip.y >= position.y + size.y:   # the speaker under it: the tail points down at them
			tail_x = clampf(tip.x - position.x, RADIUS + TAIL, maxf(RADIUS + TAIL, size.x - RADIUS - TAIL))
