extends Control
## C-530: the room channel's chat at the pier and Washington Square (SEN-C-513's second batch; the server is SEN-C-529,
## docs/plans/C-529.md; SEN-Q-835 R5 under LOCK-06 / LOCK-30, and D4: the age page goes on with it). C-828 replaces its bar
## and channel drawer with the bottom chat dock the owner approved on SEN-C-826 (SEN-Q-1329; docs/plans/C-826.md, boards
## 1–5; LOCK-01 / LOCK-06 / LOCK-30 as revised there): the pier, the Travel Post and the farms (one's own and a visited
## one, SEN-C-827's farm channel) all show it, and every later multiplayer 3D space takes the same. One layer in a room's
## HUD, over the other players' names and emote bubbles, under its top bar and its safety layer:
##
## - The row (§1): the quick bar's top less 8 is the input's foot (bar_row_top; the same height where there is no quick
##   bar): 10 in from the left the input pill (180 × 34, `glass/fill`, a chat icon 16 and `Message` 13 ExtraBold at 60%
##   white), 6 to its right the mic key (Ø40 in a 44 hit area, centred on the pill); the row ends at 236 (the farm's main
##   key keeps its gap, the pier's bait chip stays at SIDE_KEY_X). Shown while the room is joined and has a channel, the
##   player alone too; hidden while it reconnects, and not at all for a player the age page holds back (age_gate.gd),
##   whose join names no channel (P0Online.chat_version 0), so no line ever reaches them.
## - The public screen (§1): 6 over the input, 236 wide, at most FEED_MAX_H (about 5 one-line lines), the newest at the
##   foot. Each line as C-530's: `glass/fillStrong` round 12, 8 in, 12 white, the name ExtraBold (another's in
##   `action/selected`, the player's own `You` light green); a long one in 2 lines, then cut with …. Live-stream feel: a
##   line whose top is in the screen's top FADE_BANDS shows at 55% / 85%, a line that would be cut is not drawn, nothing is
##   drawn with no lines. FADE_S after the last line the screen goes to QUIET_ALPHA (it no longer goes away); a new line
##   brings it back to full. It takes no touch (a press there is the scene's: the joystick, LOCK-01); the pill and the mic
##   key do.
## - Typing (§2): a tap on the pill (the first time after the Terms of Service, C-526) types straight in: no drawer. The
##   typing layer goes over the room (in the safety layer): the strip on the keyboard (paper, 64, a line over it; the 44
##   field, white, 2 `action/primary` focused; the Ø44 send key, green with words, grey without; return sends too) — the
##   channel drawer's and the private chat's strip —, and over it, 8 up, the public screen 280 wide and up to TYPING_MAX_H,
##   scrolled through the layer's lines (KEEP), its lines a darker glass (C-826 V-2913 ②: the scene's name tags do not show
##   through). No scrim: a tap on the scene ends typing. Scrolled up when a line comes, `New messages ↓` at its foot takes
##   it back to the latest. A tap on another's name opens their name card (room_safety.gd: the friend icon's `Message`
##   opens the private chat drawer, §3); a long press on another's line outlines it and opens `Report` beside it (4D,
##   moved here from the drawer). Android Back and Esc end typing. What was typed and not sent stays in the field till the
##   player leaves the space (§4, §6).
## - Muted (the server's MUTED, SEN-C-568 the join's `muted_until`, SEN-C-581 a mute pushed or shared with the chat page):
##   the pill is a lock and `Muted until <time>` and opens nothing; while typing, the strip is the grey `You can't chat
##   until <time>`. <time> is the phone's local `22:57` the same day, `tomorrow 22:57` the next, else `Dec 12, 22:57`.
## - Sending: the line shows at once in the typing screen, faded, with a clock (sending); the server's `say_result` keeps it
##   (its id) and its `said` brings the line as the server cleaned it, which is what everyone sees, the player too.
##   Refused: FILTERED → no line, `Can't send that · try rewording`, the words kept in the field; TOO_FAST → no line,
##   `Slow down · try again in <n>s` and the send key counts down; MUTED → no line, the grey strip; TERMS_REQUIRED (the
##   terms moved on) → no line, the words kept, the terms card again; AGE_GATE (SEN-C-720) → no line, the words kept,
##   `Chat isn't available for this account.`, and this phone's answer sent to the server again (ParcelAgeApi);
##   CHAT_CLOSED → the channel is gone; anything else, or no answer within SEND_WAIT_S, or a send while the room is away →
##   the line stays marked `Not sent · tap to retry` (a tap sends it again). The server decides; the client never guesses.
## - Folded (§4): while a play puts keys at the screen's foot (the pier's fishing from the cast to its result: Wait / Hook /
##   Reel), the scene folds the dock (fold()): the screen and the row become one Ø40 glass disc at the row's left (a chat
##   icon 18, a 44 hit area, spoken `Chat`), a Ø8 `badge/unread` dot at its top right when a line came meanwhile, and a
##   Ø16 green mic at its foot while the player's mic is on in a team. A tap types straight in (§2); a bite while typing
##   ends typing (the scene's), the words kept. Unfolded, the dock is back as it was, the lines that came meanwhile in it.
##   C-845: the chip steps aside while the safety layer has a card, drawer or menu up, and is back once they close.
## - The mic key (§5): in a team C-542's key as ever (off, on, speaking, banned, refused; a tap turns the mic on / off at
##   once); not in a team, the glass key with a white mic and a Ø16 green plus at its foot, spoken `Invite to voice`, whose
##   tap opens the `Invite to voice` drawer (voice_team_ui.gd InviteDrawer: the online friends with C-542's invite icon, or
##   `No friends online`); banned outside a team, the banned key, whose tap says the ban. Shown only while the voice team
##   shows (ParcelVoiceTeam.shows()); the team pill stays in the scene row (SceneRow.key_in_dock takes its key away).
## - A line said (`said`) also rises over its speaker's head (their name tag; the player's own head) for BUBBLE_S.
## - Kept: the latest KEEP lines of this layer, in memory only (nothing saved, no history from before one came in). A new
##   layer (not a reconnect to the same one) or leaving the room clears them and the words typed; Block (the safety layer's
##   `blocked`) hides that person's lines at once.
## Copy: SEN-C-515 README §5 and C-826 §7 as PM settled them under SEN-C-45 (C-826#32). Names and players' words are
## never translated.
## C-572 / C-577 / C-579 / C-588: the bubbles stay whole under the top bar and in from the sides, stack clear of one
## another (pushed under the top bar, lifted to the floor over the chat row, or over heads in the open), and keep their
## tails off the chat row and, over it, off the public screen (bar_lines_zone).
## SEN-C-581: a Block from the private chat (the safety layer's `blocked` with peer -1) takes that person's bubble too,
## found by their handle; the player's own bubble stays.

## Typing began / ended (the pier's bait chip steps aside meanwhile).
signal typing_started
signal typing_ended

const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
const Terms := preload("res://modules/dynamic_farm/parcel_chat_terms.gd")
const AgeApi := preload("res://modules/dynamic_farm/parcel_age_api.gd")
const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")
const Strip := preload("res://scenes/dynamic_farm/room_chat_drawer.gd")
const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
const CHAT_ICON := preload("res://assets/ui/icons/lucide/message-circle.svg")
const LOCK_ICON := preload("res://assets/ui/icons/lucide/lock-keyhole.svg")
const CLOCK_ICON := preload("res://assets/ui/icons/lucide/clock-3.svg")
const MIC_ICON := preload("res://assets/ui/icons/lucide/mic.svg")

## The channel version this build shows (the join's `chat`, SEN-C-529).
const VERSION := 1

const PLACEHOLDER := "Message"
const YOU := "You"
const FILTERED := "Can't send that · try rewording"
const TOO_FAST := "Slow down · try again in %ds"
const MUTED_UNTIL := "You can't chat until %s"
## The locked pill's (SEN-C-568, C-568#50): the strip and the MUTED answer keep MUTED_UNTIL.
const PILL_MUTED_UNTIL := "Muted until %s"
const MUTED := "You can't chat right now"
const NOT_SENT := "Not sent · tap to retry"
## SEN-C-720: the server's AGE_GATE (no age answer kept with the account, or a no).
const AGE_REFUSED := "Chat isn't available for this account."
## C-826 §7, settled by PM on C-826#32 (C-45).
const NEW_MESSAGES := "New messages ↓"
const CHAT_SPOKEN := "Chat"
const REPORT := "Report"

## Sizes (C-826 §1, 360 wide, logical px).
const LEFT := 10.0
const PILL_W := 180.0
const PILL_H := 34.0
const PILL_ICON := 16.0
## A locked input's line too long for one line: two at this size.
const PILL_SMALL_PX := 11
const MIC_GAP := 6.0
const MIC_SIDE := 40.0
## The row's right end: the pill, the gap and the mic disc (236).
const ROW_END := LEFT + PILL_W + MIC_GAP + MIC_SIDE
## The pier's bait chip beside the row stays where it stood beside C-530's pill (§1: x≈264).
const SIDE_KEY_X := 264.0
## The public screen: 236 wide, its foot FEED_GAP over the pill, at most FEED_MAX_H.
const FEED_W := 236.0
const FEED_MAX_H := 136.0
const FEED_GAP := 6.0
## Kept for the bubbles' floor and older callers: the screen's foot to the pill (C-572's 6).
const PILL_GAP := FEED_GAP
## Typing: 280 wide, at most TYPING_MAX_H, TYPING_GAP over the strip.
const TYPING_W := 280.0
const TYPING_MAX_H := 212.0
const TYPING_GAP := 8.0
const STRIP_H := 64.0
## A line: round 12, 8 in at the sides, 3 over and under (a one-line line LINE_H high: five stand in FEED_MAX_H), 12 px
## words, at most 2 lines.
const LINE_H := 24.0
const LINE_GAP := 4.0
const LINE_PAD := 8.0
const LINE_PAD_Y := 3.0
const LINE_RADIUS := 12
const LINE_PX := 12
const LINE_MAX := 2
## A line whose top is within these of the screen's top shows at these alphas (55%, then 85%).
const FADE_BANDS := [26.0, 52.0]
const FADE_ALPHAS := [0.55, 0.85]
## Typing: the lines' glass darker (C-826 V-2913 ②).
const TYPING_GLASS_ALPHA := 0.9
const OVER_QUICK_BAR := 8.0
const FADE_S := 8.0
const QUIET_ALPHA := 0.6
## M-14 in, M-05 out.
const FADE_IN_MS := 200
const FADE_OUT_MS := 200
const KEEP := 100
const MAX_CHARS := 200
const SEND_WAIT_S := 10.0
const BUBBLE_S := 4.0
## Between two stacked bubbles (C-577, C-579, C-588), and from a bubble's tail tip to the chat row (C-577).
const BUBBLE_GAP := 4.0
const SELF_COLOR := Color("C9E59A")
## A name takes at most this share of a line (a longer one is cut with …).
const NAME_SHARE := 0.7
## The folded chip (§4): Ø40 in a 44 hit area, a chat icon 18, the unread dot Ø8, the mic badge Ø16.
const FOLD_SIDE := 40.0
const FOLD_ICON := 18.0
const UNREAD_DOT := 8.0
const MIC_BADGE := 16.0
## A long press on another's line (typing): the outline and `Report` (as the drawer's, 4D).
const LONG_PRESS_MS := 450
const PRESS_SLOP := 10.0
const MENU_ROW_H := 44.0

## SEN-C-720: what an AGE_GATE answer starts besides its line: this phone's answer sent to the server again when it has
## none (ParcelAgeApi.sync_signed_in, not waited for); tests count the calls.
var age_refused := func() -> void: AgeApi.sync_signed_in()
## The room (null before attach), the safety layer the typing layer goes into and whose name card and Report it uses, the
## terms gate (one a sign-in), the place (kept for the scenes' own titles), and the scene's name tags and emotes (where the
## bubbles go).
var online: P0Online
var safety: Control
var terms: RefCounted
var place := ""
var tags: Control
var emotes: Control
## The voice team (ParcelVoiceTeam; the scene hands VoiceTeam.service() in, tests their own): the mic key reads it.
var team: Node
## The player's own head on the screen (INF: off it); the scene sets it a frame.
var self_head := Vector2.INF
## The system's bottom inset (a gesture bar) and the top bar's bottom edge.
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
## Typing (§2): the typing layer is up over the room.
var typing := false
## The scene asked to fold the dock (§4: a play's keys at the foot).
var folded := false
## A line came while folded (§4: the chip's dot).
var unread := false
## What was typed and not sent (kept till the player leaves the space, §4 / §6).
var draft := ""
## SEN-C-581: the friends service whose chat mute this sign-in shares (the safety layer's `friends`; tests set their own).
var friends: Node
## Device clock (unix ms) and ticks (ms); tests set their own.
var now_ms := func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
var ticks_ms := func() -> int: return Time.get_ticks_msec()
## Tests: () -> float, the keyboard's height in view units.
var keyboard := Callable()

var bar: Control
var feed: Control
var pill: PanelContainer
var pill_icon: TextureRect
var pill_text: Label
var mic: DockMic
var chip: FoldChip
var bubbles: Control
var toast: ToastLayer
## The typing layer (in the safety layer while typing): the catcher, the screen, `New messages`, the strip, the menu.
var typing_layer: Control
var catcher: Control
var typing_scroll: TouchScrollContainer
var typing_list: VBoxContainer
var new_pill: PanelContainer
var strip: PanelContainer
var field: LineEdit
var send_key: Control
var muted_strip: PanelContainer
var muted_label: Label
## The open long-press menu: {holder, menu, key, line}; {} none.
var menu := {}
## The invite drawer the solo mic key opened (voice_team_ui.gd InviteDrawer), null when none.
var invite_drawer: Control
var _key := 0
var _nonce := 0
var _last_line_ms := -1
var _quiet := false
var _fade: Tween
var _opening := false
var _typing_rows := {}     # line key → its row in the typing screen
var _typing_keys: Array = []
var _press := {}           # a press on a line while typing: {key, at, ms, row}
var _field_style: StyleBoxFlat
var _wait := -1
var _strip_bottom := -1.0
var _away := false         # the connection dropped: the dock waits for the room to come back (joined)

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
	_build_typing()
	toast = ToastLayer.new()
	toast.name = "ChatToasts"

# ---------------------------------------------------------------- wiring
## The room's connection: its join names the channel only for a player the age page lets through (SEN-Q-835 D4); the
## safety layer (room_safety.gd) holds the typing layer, the name card, the Report drawer and the Block; `client` is the
## sign-in whose terms the first tap asks (ParcelChatTerms.for_client; tests hand in their own `terms` first).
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
	if safety != null and "chat_layer" in safety: safety.set("chat_layer", self)   # Back / is_open / close reach the typing
	if friends == null and safety != null:   # its friends are found in its _ready (room_safety.gd)
		if safety.is_node_ready(): share_mute(safety.get("friends"))
		else: safety.ready.connect(func(): share_mute(safety.get("friends")), CONNECT_ONE_SHOT)
	elif friends != null: share_mute(friends)

## SEN-C-581: the sign-in's chat mute shared with the chat page through `f` (a ParcelFriends; null: none).
func share_mute(f: Node) -> void:
	if f == null or not f.has_signal(&"muted"): return
	friends = f
	if not f.is_connected(&"muted", _on_shared_mute): f.connect(&"muted", _on_shared_mute)

## Told elsewhere (the chat page's MUTED, the social connection's push): the pill and the strip follow.
func _on_shared_mute(until: int) -> void:
	if until == muted_until: return
	muted_until = until
	_refresh_bar()
	_refresh_typing()

## The server's push on this room: muted till `until`, or let off (0).
func _on_chat_muted(until: int) -> void:
	muted_until = until
	_tell_mute()
	_refresh_bar()
	_refresh_typing()

func _tell_mute() -> void:
	if is_instance_valid(friends) and friends.has_method(&"note_muted"): friends.call("note_muted", muted_until)

func _on_joined(info: Dictionary) -> void:
	var was_open := open
	_away = false
	open = online != null and online.chat_version > 0 and info.get("chat") == true
	if not bool(info.get("rejoined", false)) or not was_open:
		_clear()
		draft = ""
		if is_instance_valid(field): field.text = ""
	# SEN-C-568: a muted player's join says till when; none: not muted (lifted meanwhile, or never)
	var until = info.get("muted_until")
	var told := open and (until is int or until is float)
	muted_until = int(until) if told and float(until) > 0 else 0
	# SEN-C-581: a join without it may only mean the look-up failed: not told. SEN-C-590: 0 says not muted (lifted
	# while away), so the chat page's strip goes too.
	if told: _tell_mute()
	if not open: end_typing()
	_refresh_bar()
	_refresh_typing()

## The connection dropped: the dock goes till the room is back (typing ends, the words kept); lines on their way are
## not sent.
func _on_connection(connected: bool) -> void:
	if connected: return
	for l in lines:
		if l.state == "sending": l.state = "failed"
	_away = true
	end_typing()
	_refresh_bar()
	_refresh_typing()

func _on_roster() -> void:
	_refresh_typing()

## Leaving the room or a page over it: typing ends, the bubbles and the lines go and so do the words typed (nothing is
## kept).
func close() -> void:
	end_typing()
	_close_invite()
	_clear()
	draft = ""
	if is_instance_valid(field): field.text = ""
	open = false
	_refresh_bar()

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
	if not mine and mode() == "folded": unread = true   # C-828 (§4): the folded chip's dot till it opens again
	_refresh_bar(true)
	_refresh_typing()
	show_bubble(-1 if mine else peer, str(m.text))

func _line(peer: int, handle: String, who: String, mine: bool) -> Dictionary:
	_key += 1
	return {"key": _key, "msg": 0, "peer": peer, "handle": handle, "name": YOU if mine else who, "text": "", "at": 0,
		"mine": mine, "state": "sent", "nonce": 0}

func _trim() -> void:
	while lines.size() > KEEP: lines.pop_front()

func _clear() -> void:
	lines.clear()
	unread = false
	for b in bubbles.get_children(): b.queue_free()
	_last_line_ms = -1
	_refresh_bar()
	_refresh_typing()

## Block (the safety layer's): their lines go from the public screen, and their bubble — by its peer, or by the handle
## when the Block came from the private chat (peer -1, SEN-C-581); never the player's own.
func hide_person(peer: int, handle: String) -> void:
	lines = lines.filter(func(l): return not (int(l.peer) == peer or (handle != "" and str(l.handle) == handle)))
	for b in bubbles.get_children():
		var p := int(b.get_meta(&"peer", -1))
		if p >= 0 and (p == peer or (handle != "" and str(b.get_meta(&"handle", "")) == handle)): b.queue_free()
	_refresh_bar()
	_refresh_typing()

# ---------------------------------------------------------------- sending
## A line from the typing strip's field: shown at once as sending; false when it could not go (the words stay in the field).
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
	_refresh_typing()

## No answer in SEND_WAIT_S: not sent.
func _expire(line: Dictionary, nonce: int) -> void:
	if not is_inside_tree(): return
	await get_tree().create_timer(SEND_WAIT_S).timeout
	if int(line.nonce) == nonce and line.state == "sending" and int(line.msg) == 0:
		line.state = "failed"
		_refresh_typing()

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
		_refresh_typing()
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
			end_typing()
			_refresh_bar()
		_:
			line.state = "failed"
	_refresh_typing()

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
	if code != "MUTED": keep_text(text)

func _ask_terms_again() -> void:
	if terms == null or not is_instance_valid(safety): return
	if safety.get("toast") is ToastLayer: terms.set("toast", safety.toast)
	await terms.call("ensure", safety)

## A toast in the chat's place: over the typing strip while typing, else the room's own (the safety layer's).
func say(text: String, severity := ToastLayer.Severity.INFO) -> void:
	_keep_typing_nodes()
	if typing and toast.is_inside_tree():
		toast.anchor_above(strip, ToastLayer.WIDTH, true)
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


# ---------------------------------------------------------------- typing (§2)
## C-604: Enter on the keyboard: the pill as tapped (while the dock shows).
func open_typing() -> void:
	if not shows(): return
	start_typing()

## The pill (or the folded chip): the terms first (the first time), then the typing layer over the room, its field
## focused (the system keyboard comes up). Muted, nothing.
func start_typing() -> void:
	if not open or muted() or _opening or typing or not is_instance_valid(safety): return
	if is_instance_valid(emotes) and emotes.has_method("close_ring"): emotes.call("close_ring")
	_opening = true
	var ok := true
	if terms != null:
		if safety.get("toast") is ToastLayer: terms.set("toast", safety.toast)   # a status it cannot read says so here
		ok = await terms.call("ensure", safety)
	_opening = false
	if not ok or not open or not is_inside_tree() or not is_instance_valid(safety): return
	_show_typing()

## The typing layer and the toasts go into the safety layer while typing: a safety layer freed meanwhile (a room swapped
## under the chat) took them along; they are built again and typing counts as ended.
func _keep_typing_nodes() -> void:
	if not is_instance_valid(typing_layer):
		typing = false
		menu = {}
		_typing_rows = {}
		_typing_keys = []
		_build_typing()
	if not is_instance_valid(toast):
		toast = ToastLayer.new()
		toast.name = "ChatToasts"

func _show_typing() -> void:
	_keep_typing_nodes()
	if typing or not is_instance_valid(safety): return
	typing = true
	unread = false
	_close_invite()
	_host_typing()
	if toast.get_parent() != null: toast.get_parent().remove_child(toast)
	typing_layer.add_child(toast)   # over the strip: the toasts sit over the field
	field.text = draft
	field.caret_column = draft.length()
	ChatFont.fit(field, draft)
	_typing_keys = []
	_strip_bottom = -1.0
	_refresh_typing()
	_place_typing()
	_scroll_to_end()
	if field.is_visible_in_tree() and field.editable:
		field.grab_focus()
		field.edit()
	_refresh_bar()
	typing_started.emit()

## Typing ends (a tap on the scene, Back, Esc, a bite, a page over the room): the keyboard goes down, the words stay in
## `draft` till the player leaves the space.
func end_typing() -> void:
	_keep_typing_nodes()
	if not typing: return
	typing = false
	close_menu()
	_press = {}
	if is_instance_valid(field):
		draft = field.text
		if field.has_focus(): field.release_focus()
	if toast.get_parent() != null:
		toast.dismiss()
		toast.get_parent().remove_child(toast)
	if typing_layer.get_parent() != null: typing_layer.get_parent().remove_child(typing_layer)
	_refresh_bar(_last_line_ms >= 0 and int(ticks_ms.call()) - _last_line_ms < int(FADE_S * 1000.0))
	typing_ended.emit()

## Android Back: a menu, then typing; false when neither was up.
func back() -> bool:
	if not menu.is_empty():
		close_menu()
		return true
	if typing:
		end_typing()
		return true
	if is_instance_valid(invite_drawer):
		_close_invite()
		return true
	return false

## Words a refusal hands back (FILTERED, TOO_FAST, TERMS_REQUIRED): in the field again to change and send.
func keep_text(text: String) -> void:
	draft = text
	if not is_instance_valid(field): return
	field.text = text
	field.caret_column = text.length()
	ChatFont.fit(field, text)
	Strip.sync_ime(field)
	_refresh_send()

func _send_field() -> void:
	if not send_key.get("armed"): return
	if send(field.text):
		field.text = ""
		draft = ""
		ChatFont.fit(field, "")   # the placeholder back in Nunito alone
		Strip.sync_ime(field)
		_refresh_send()

func _refresh_send() -> void:
	if not is_instance_valid(send_key): return
	var wait := waiting_s()
	send_key.set("wait", wait)
	send_key.set("armed", wait == 0 and field.text.strip_edges() != "")

func _build_typing() -> void:
	typing_layer = Control.new()
	typing_layer.name = "ChatTyping"
	typing_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	typing_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	typing_layer.theme = UiKit.theme()
	# No scrim (§2): an invisible catcher, whose tap on the scene ends typing.
	catcher = Control.new()
	catcher.name = "Catcher"
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			catcher.accept_event()
			end_typing())
	typing_layer.add_child(catcher)
	typing_scroll = TouchScrollContainer.new()
	typing_scroll.name = "Screen"
	typing_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	typing_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	typing_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	typing_layer.add_child(typing_scroll)
	typing_list = VBoxContainer.new()
	typing_list.name = "Lines"
	typing_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	typing_list.add_theme_constant_override(&"separation", int(LINE_GAP))
	typing_scroll.add_child(typing_list)
	new_pill = PanelContainer.new()
	new_pill.name = "NewMessages"
	new_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	var nsb := StyleBoxFlat.new()
	nsb.bg_color = UiTokens.COLOR_SURFACE_RAISED
	nsb.set_corner_radius_all(14)
	nsb.content_margin_left = 12
	nsb.content_margin_right = 12
	nsb.content_margin_top = 5
	nsb.content_margin_bottom = 5
	nsb.shadow_color = UiTokens.ELEVATION_E1_COLOR
	nsb.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
	nsb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
	nsb.anti_aliasing = true
	new_pill.add_theme_stylebox_override(&"panel", nsb)
	var nl := UiKit.label(NEW_MESSAGES, UiTokens.STYLE_C12_XB, UiTokens.COLOR_TEXT)
	nl.name = "Text"
	nl.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	ChatFont.fit(nl, nl.text, &"extrabold")   # the arrow is not in Nunito
	new_pill.add_child(nl)
	new_pill.gui_input.connect(func(e: InputEvent):
		if _released(e):
			new_pill.accept_event()
			_scroll_to_end())
	new_pill.visible = false
	typing_layer.add_child(new_pill)
	_build_strip()

## The strip on the keyboard: the channel drawer's and the private chat's (room_chat_drawer.gd): paper, 64, a line over it,
## the 44 field and the Ø44 send key; muted, the grey strip.
func _build_strip() -> void:
	strip = PanelContainer.new()
	strip.name = "Field"
	strip.mouse_filter = Control.MOUSE_FILTER_STOP
	strip.custom_minimum_size.y = STRIP_H
	var bg := StyleBoxFlat.new()
	bg.bg_color = UiTokens.COLOR_SURFACE_PAPER
	bg.border_color = UiTokens.COLOR_BORDER
	bg.border_width_top = 1
	bg.content_margin_top = 10
	bg.content_margin_bottom = 10
	bg.content_margin_left = UiTokens.SPACE_PAGE
	bg.content_margin_right = UiTokens.SPACE_PAGE
	strip.add_theme_stylebox_override(&"panel", bg)
	typing_layer.add_child(strip)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override(&"separation", 8)
	strip.add_child(row)
	field = LineEdit.new()
	field.name = "Input"
	field.placeholder_text = PLACEHOLDER
	field.max_length = MAX_CHARS
	field.custom_minimum_size.y = Strip.FIELD_H
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	field.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	field.select_all_on_focus = false
	field.keep_editing_on_text_submit = true   # return sends and the keyboard stays for the next line (V-2055)
	field.add_theme_font_override(&"font", UiKit.font(&"bold"))
	field.add_theme_font_size_override(&"font_size", 14)
	field.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT)
	field.add_theme_color_override(&"font_placeholder_color", UiTokens.COLOR_TEXT_MUTED)
	field.add_theme_color_override(&"caret_color", UiPalette.primary())
	_field_style = StyleBoxFlat.new()
	_field_style.bg_color = UiTokens.COLOR_SURFACE_RAISED
	_field_style.set_corner_radius_all(int(Strip.FIELD_H * 0.5))
	_field_style.content_margin_left = 16
	_field_style.content_margin_right = 16
	_field_style.anti_aliasing = true
	for s in [&"normal", &"focus", &"read_only"]: field.add_theme_stylebox_override(s, _field_style)
	field.focus_entered.connect(_restyle_field)
	field.focus_exited.connect(_restyle_field)
	field.focus_entered.connect(Strip.forget_ime)   # SEN-C-582: a fresh read of the keyboard as it comes up / goes down
	field.focus_exited.connect(Strip.forget_ime)
	field.text_changed.connect(func(_t):
		ChatFont.fit(field, field.text)
		_refresh_send())
	field.text_submitted.connect(func(_t): _send_field())
	field.gui_input.connect(func(e: InputEvent):   # Esc in the field is Back (V-2154)
		if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
			field.accept_event()
			end_typing())
	row.add_child(field)
	send_key = Strip.SendKey.new()
	send_key.name = "Send"
	send_key.pressed.connect(_send_field)
	row.add_child(send_key)
	muted_strip = PanelContainer.new()
	muted_strip.name = "Muted"
	muted_strip.custom_minimum_size.y = Strip.FIELD_H
	muted_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	muted_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ms := StyleBoxFlat.new()
	ms.bg_color = UiTokens.COLOR_SURFACE_SUNKEN
	ms.set_corner_radius_all(int(Strip.FIELD_H * 0.5))
	ms.content_margin_left = 16
	ms.content_margin_right = 16
	muted_strip.add_theme_stylebox_override(&"panel", ms)
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 8)
	muted_strip.add_child(line)
	var lock := UiKit.icon(LOCK_ICON, 16)
	lock.modulate = UiTokens.COLOR_TEXT_MUTED
	lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(lock)
	muted_label = UiKit.label("", UiTokens.STYLE_C13_XB, UiTokens.COLOR_TEXT_MUTED)
	muted_label.name = "Text"
	muted_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	muted_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	muted_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(muted_label)
	muted_strip.visible = false
	row.add_child(muted_strip)
	_restyle_field()

func _restyle_field() -> void:
	var on := field.has_focus()
	_field_style.border_color = UiPalette.primary() if on else Strip.FIELD_EDGE
	_field_style.set_border_width_all(2 if on else 1)
	field.queue_redraw()

## The typing screen's lines again (a line in, an answer, the roster, a mute): rows kept while their line is as it was
## (a busy room adds one every second or two), held at the latest when it was there.
func _refresh_typing() -> void:
	_keep_typing_nodes()
	if not typing: return
	var is_muted := muted()
	field.visible = not is_muted
	send_key.visible = not is_muted
	muted_strip.visible = is_muted
	muted_label.text = muted_text() if is_muted else ""
	if is_muted and field.has_focus(): field.release_focus()
	var at_end := typing_at_end()
	var keys := lines.map(func(l): return int(l.key))
	var kept := {}
	for l in lines:
		var row: Control = _typing_rows.get(int(l.key))
		if row != null and row.get_meta(&"look", "") == _look(l): kept[int(l.key)] = row
	if not menu.is_empty() and not kept.has(int(menu.key)): close_menu()
	for key in _typing_rows:
		if not kept.has(key):
			var gone: Control = _typing_rows[key]
			typing_list.remove_child(gone)
			gone.queue_free()
	_typing_rows = kept
	for i in lines.size():
		var key := int(lines[i].key)
		if not _typing_rows.has(key):
			_typing_rows[key] = _typing_row(lines[i])
			typing_list.add_child(_typing_rows[key])
		if (_typing_rows[key] as Control).get_index() != i: typing_list.move_child(_typing_rows[key], i)
	var grew := keys != _typing_keys
	var came := grew and not keys.is_empty() and (_typing_keys.is_empty() or int(keys[-1]) != int(_typing_keys[-1]))
	_typing_keys = keys
	_refresh_send()
	_place_typing()
	if at_end or (came and bool(lines[-1].mine)): _scroll_to_end()
	elif came: new_pill.visible = true

## What a line's row shows (its row is built again when this changes).
static func _look(l: Dictionary) -> String:
	return "%s|%s|%s|%s" % [l.state, l.name, l.text, int(l.msg) > 0]

## The typing screen scrolled to its foot (within a few px).
func typing_at_end() -> bool:
	var bar_ := typing_scroll.get_v_scroll_bar()
	return bar_.value >= bar_.max_value - typing_scroll.size.y - 4.0

func _scroll_to_end() -> void:
	new_pill.visible = false
	if not is_inside_tree(): return
	await get_tree().process_frame
	if not is_instance_valid(typing_scroll): return
	typing_scroll.scroll_vertical = int(typing_scroll.get_v_scroll_bar().max_value)

func _typing_row(l: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.name = "Line_%d" % int(l.key)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := _chip(l, TYPING_W, true)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var key := int(l.key)
	p.gui_input.connect(func(e: InputEvent): _press_input(e, key, p))
	row.add_child(p)
	row.set_meta(&"look", _look(l))
	return row

## A line's row in the typing screen (tests, shots).
func typing_row(key: int) -> Control:
	var row: Control = _typing_rows.get(key)
	return row.get_child(0) if row != null and row.get_child_count() > 0 else null

## The typing layer in place: the strip on the keyboard (or the gesture bar), the screen TYPING_GAP over it.
func _place_typing() -> void:
	if not typing: return
	var view := typing_layer.size if typing_layer.size.y > 0.0 else get_viewport_rect().size
	var kb := keyboard_height() if field.has_focus() else 0.0   # SEN-C-582 (V-2061 ①): read only while typed in
	var bottom := maxf(safe_bottom, kb)
	strip.position = Vector2(0, view.y - bottom - STRIP_H)
	strip.size = Vector2(view.x, STRIP_H)
	var foot := strip.position.y - TYPING_GAP
	var h := minf(typing_list.get_combined_minimum_size().y, TYPING_MAX_H)
	typing_scroll.position = Vector2(LEFT, foot - h)
	typing_scroll.size = Vector2(TYPING_W, h)
	var s := new_pill.get_combined_minimum_size()
	new_pill.size = s
	new_pill.position = Vector2(LEFT + (TYPING_W - s.x) * 0.5, foot - s.y - 6.0)
	if not is_equal_approx(bottom, _strip_bottom):
		_strip_bottom = bottom
		if toast.is_inside_tree(): toast.anchor_above(strip, ToastLayer.WIDTH, true)

func keyboard_height() -> float:
	if keyboard.is_valid(): return float(keyboard.call())
	if not is_inside_tree() or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): return 0.0
	var px := Strip.keyboard_px()   # Godot's figure, or the window's own inset when that reads 0 (V-2055)
	if px <= 0: return 0.0
	return float(px) * get_viewport_rect().size.y / maxf(1.0, float(DisplayServer.window_get_size().y))

# ---------------------------------------------------------------- a line's tap / long press while typing
func _press_input(e: InputEvent, key: int, p: Control) -> void:
	if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
		if e.pressed:
			_press = {"key": key, "at": e.position, "ms": int(ticks_ms.call())}
			_hold(key, p, int(_press.ms))
		elif not _press.is_empty() and int(_press.key) == key:
			var at: Vector2 = _press.at
			_press = {}
			if (e.position - at).length() <= PRESS_SLOP: tap_line(key, e.position.x)
	elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and not _press.is_empty():
		if (e.position - (_press.at as Vector2)).length() > PRESS_SLOP: _press = {}

func _hold(key: int, p: Control, ms: int) -> void:
	await get_tree().create_timer(LONG_PRESS_MS / 1000.0).timeout
	if _press.is_empty() or int(_press.key) != key or int(_press.ms) != ms or not is_instance_valid(p): return
	_press = {}
	open_menu(key)

## A tap on a line's chip at `x` (its own coordinates): a line not sent goes again; another's name opens their name card
## (§3: its friend icon's `Message` opens the private chat drawer).
func tap_line(key: int, x: float) -> void:
	var line := _line_of(key)
	if line.is_empty(): return
	if str(line.state) == "failed":
		retry(key)
		return
	var p := typing_row(key)
	if bool(line.mine) or p == null or x > float(p.get_meta(&"name_end", 0.0)): return
	if is_instance_valid(safety) and safety.has_method("open_card"): safety.call("open_card", int(line.peer))

func _line_of(key: int) -> Dictionary:
	for l in lines: if int(l.key) == key: return l
	return {}

## The `Report` menu beside another's line `key` (its chip outlined), over the typing layer; a tap off it closes it.
func open_menu(key: int) -> void:
	close_menu()
	var line := _line_of(key)
	var p := typing_row(key)
	if line.is_empty() or bool(line.mine) or int(line.msg) <= 0 or p == null or not typing: return
	p.add_theme_stylebox_override(&"panel", _chip_style(true, true))
	var holder := Control.new()
	holder.name = "MenuHolder"
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.gui_input.connect(func(e: InputEvent): if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: close_menu())
	typing_layer.add_child(holder)
	var m := PanelContainer.new()
	m.name = "Menu"
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_SURFACE_RAISED
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
	sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
	sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
	sb.anti_aliasing = true
	m.add_theme_stylebox_override(&"panel", sb)
	var item := UiKit.label(REPORT, UiTokens.STYLE_BODY_XB14)
	item.name = "Report"
	item.custom_minimum_size = Vector2(72, MENU_ROW_H)
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	item.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e):
		close_menu()
		report(key))
	m.add_child(item)
	holder.add_child(m)
	var r := typing_layer.get_global_transform().affine_inverse() * p.get_global_rect()
	var s := m.get_combined_minimum_size()
	var view := typing_layer.size if typing_layer.size.y > 0.0 else get_viewport_rect().size
	m.position = Vector2(minf(r.end.x + 8.0, view.x - UiTokens.SPACE_PAGE - s.x), clampf(r.position.y, 0.0, view.y - s.y))
	m.size = s
	menu = {"holder": holder, "menu": m, "key": key, "chip": p}

func close_menu() -> void:
	if menu.is_empty(): return
	if is_instance_valid(menu.chip): (menu.chip as Control).add_theme_stylebox_override(&"panel", _chip_style(true, false))
	if is_instance_valid(menu.holder): (menu.holder as Node).queue_free()
	menu = {}

func menu_node() -> Control: return menu.get("menu") if not menu.is_empty() else null

## A line's long press (4D, now on the public screen): the safety layer's Report with that line ticked among the person's
## latest; typing comes back once the report is done or closed.
func report(key: int) -> void:
	var line := _line_of(key)
	if line.is_empty() or bool(line.mine) or not is_instance_valid(safety) or not safety.has_method("start_report"): return
	var theirs := lines.filter(func(l): return int(l.peer) == int(line.peer) and not l.mine and int(l.msg) > 0)
	theirs = theirs.slice(maxi(0, theirs.size() - 5))
	var attach: Array = []
	for l in theirs:
		attach.append({"msg": int(l.msg), "text": str(l.text), "at": int(l.at), "on": int(l.key) == key})
	attach.reverse()   # the latest first
	end_typing()   # the Report drawer takes the room; typing comes back after
	safety.call("start_report", int(line.peer), attach, func(): if open: _show_typing())

# ---------------------------------------------------------------- the dock (§1)
## The dock shows (the row or the folded chip): the channel open, the room joined and not away.
func shows() -> bool:
	return open and online != null and online.epoch > 0 and not _away

## "typing", "folded" or "bar".
func mode() -> String:
	if typing: return "typing"
	return "folded" if folded else "bar"

## C-828 (V-2945): the folded chip goes into `host` (a full-rect Control on a layer over the play's own input: the pier's
## phone layer, over the fishing panel's input shield), so a tap on it reaches it; it stands where it would stand here.
## C-828 (V-2951): typing from the folded chip goes onto that layer too (the play's input shield under it), so the
## send key, the field and a tap on the scene (ending typing) all take their touches there and the screen stands over the
## play's own gauge; unfolded, typing stays in the safety layer (under the name card it opens).
func put_chip_in(host: Control) -> void:
	if host == null or chip.get_parent() == host: return
	chip.get_parent().remove_child(chip)
	host.add_child(chip)
	_place_bar()

## Where the typing layer stands now: over the play's input with the dock folded (the chip's host), else the safety layer.
func _typing_host() -> Control:
	if folded and chip.get_parent() != self and chip.get_parent() is Control: return chip.get_parent() as Control
	return safety if is_instance_valid(safety) else null

func _host_typing() -> void:
	var host := _typing_host()
	if host == null or typing_layer.get_parent() == host: return
	if typing_layer.get_parent() != null: typing_layer.get_parent().remove_child(typing_layer)
	host.add_child(typing_layer)
	_strip_bottom = -1.0

## §4: a play puts keys at the screen's foot (`on`), or took them away: the dock folds to the chip / comes back.
func fold(on: bool) -> void:
	if on == folded: return
	folded = on
	if not on: unread = false
	if typing: _host_typing()   # the play over (or begun) while typing: the layer to where it now belongs
	_refresh_bar()

func _build_bar() -> void:
	bar = Control.new()
	bar.name = "ChatBar"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.visible = false
	add_child(bar)
	feed = Control.new()
	feed.name = "Lines"
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(feed)
	pill = PanelContainer.new()
	pill.name = "Pill"
	pill.mouse_filter = Control.MOUSE_FILTER_STOP
	pill.custom_minimum_size = Vector2(PILL_W, PILL_H)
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
	mic = DockMic.new()
	mic.pressed.connect(press_mic)
	mic.visible = false
	bar.add_child(mic)
	chip = FoldChip.new()
	chip.pressed.connect(start_typing)
	chip.visible = false
	add_child(chip)

func _pill_input(e: InputEvent) -> void:
	if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.get("pressed") == true: pill.accept_event()
	if _released(e):
		pill.accept_event()
		start_typing()

static func _released(e: InputEvent) -> bool:
	return (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed)

## The dock's state: the row (or the chip) with the channel, the pill (muted or not), the screen's lines (`fresh`: one
## just came in).
func _refresh_bar(fresh := false) -> void:
	if bar == null: return
	var showing := shows()
	bar.visible = showing and mode() == "bar"
	chip.visible = _chip_shows()
	var is_muted := muted()
	pill_icon.texture = LOCK_ICON if is_muted else CHAT_ICON
	_set_pill_text(pill_muted_text() if is_muted else PLACEHOLDER)
	pill_text.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_ON_DARK if is_muted else Color(1, 1, 1, 0.6))
	pill_icon.modulate = Color.WHITE if is_muted else Color(1, 1, 1, 0.6)
	_sync_mic()
	_build_feed()
	if fresh: _set_quiet(false)
	_place_bar()

## The input's words: on one line at 13 ExtraBold; a locked line too long for the 180 input (`Muted until tomorrow 22:57`,
## `Muted until Dec 12, 22:57`: C-828 narrowed C-530's 246 pill) on two at PILL_SMALL_PX, broken after `until`, never cut
## with … (V-2038).
func _set_pill_text(t: String) -> void:
	var font := UiKit.font(&"extrabold")
	var one := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x <= pill_room()
	pill_text.add_theme_font_size_override(&"font_size", 13 if one else PILL_SMALL_PX)
	pill_text.autowrap_mode = TextServer.AUTOWRAP_OFF if one else TextServer.AUTOWRAP_WORD_SMART
	pill_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if one else TextServer.OVERRUN_NO_TRIMMING
	pill_text.add_theme_constant_override(&"line_spacing", 0 if one else -2)
	pill_text.text = t if one or not t.contains(" until ") else t.replace(" until ", " until\n")

## The input's room for its words: 180 less its 12 sides, the icon and the gap.
static func pill_room() -> float:
	return PILL_W - 24.0 - PILL_ICON - 8.0

## The folded chip shows: the dock up and folded, and this layer showing (the chip may stand on another layer).
## C-845 (C-828's V-2948): not while the safety layer has something up (a name card, a drawer such as Report, a menu, the
## terms card): on the pier's phone layer the chip stands over that layer, so it steps aside as the phone key does, and
## comes back once they close.
func _chip_shows() -> bool:
	return shows() and mode() == "folded" and is_visible_in_tree() and not _safety_open()

func _safety_open() -> bool:
	return is_instance_valid(safety) and safety.has_method(&"is_open") and bool(safety.call(&"is_open"))

## The screen's lines (§1): the sent ones, newest at the foot, as many as stand whole in FEED_MAX_H.
func _build_feed() -> void:
	for c in feed.get_children():
		feed.remove_child(c)
		c.queue_free()
	if not bar.visible: return
	var y := FEED_MAX_H
	for i in range(lines.size() - 1, -1, -1):
		var l: Dictionary = lines[i]
		if l.state != "sent": continue
		var c := _chip(l, FEED_W, false)
		feed.add_child(c)
		feed.move_child(c, 0)
		var s := c.get_combined_minimum_size()
		if y - s.y < 0.0:   # a line that would be cut is not drawn (§1)
			feed.remove_child(c)
			c.free()
			break
		y -= s.y
		c.position = Vector2(0, y)
		c.size = s
		y -= LINE_GAP
	# the live-stream feel: the lines near the top fade (FADE_BANDS)
	for c in feed.get_children():
		var top := (c as Control).position.y
		(c as Control).modulate.a = 1.0
		for b in FADE_BANDS.size():
			if top < float(FADE_BANDS[b]):
				(c as Control).modulate.a = float(FADE_ALPHAS[b])
				break

## The screen's lines as shown (tests, shots): oldest first.
func feed_lines() -> Array:
	return feed.get_children()

## §1: FADE_S after the last line the screen goes to QUIET_ALPHA; a new line brings it back.
func _set_quiet(on: bool) -> void:
	if on == _quiet and (_fade == null or not _fade.is_valid()): return
	_quiet = on
	if _fade != null and _fade.is_valid(): _fade.kill()
	_fade = create_tween()
	_fade.tween_property(feed, ^"modulate:a", QUIET_ALPHA if on else 1.0, UiKit.secs(FADE_OUT_MS if on else FADE_IN_MS)) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN if on else Tween.EASE_OUT)

## The screen is quiet (QUIET_ALPHA).
func quiet() -> bool: return _quiet

## A line on the public screen (§1): `glass/fillStrong` round 12, LINE_PAD in at the sides and LINE_PAD_Y over and
## under, 12 white words after the name (ExtraBold; another's `action/selected`, the player's own light green); at most
## `w` wide, a long one in LINE_MAX lines and then cut with …; `typing`: the darker glass, and a line sending (faded, a
## clock) or not sent (`Not sent · tap to retry`) shown as such. The name's right end is kept as meta `name_end`.
func _chip(l: Dictionary, w: float, typing_: bool) -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "Line_%d" % int(l.key)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	p.add_theme_stylebox_override(&"panel", _chip_style(typing_, false))
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override(&"separation", 0)
	p.add_child(col)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 4)
	col.add_child(row)
	var state := str(l.state)
	var who := str(l.name)
	var text := str(l.text).replace("\n", " ")
	# players' names and words: Noto Sans SC behind Nunito when they hold Chinese (C-741), measured as drawn
	var bold := ChatFont.font_for(who, &"extrabold")
	var plain := ChatFont.font_for(text, &"bold")
	var room := w - LINE_PAD * 2.0 - (16.0 if state == "sending" else 0.0)
	who = _cut(who, bold, LINE_PX, room * NAME_SHARE)
	var name_w := bold.get_string_size(who + " ", HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_PX).x
	var natural := name_w + plain.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_PX).x
	var count := 1
	if natural > room:
		text = _cut_lines(who, text, bold, plain, LINE_PX, room, LINE_MAX)
		count = _lines_of(who, text, bold, plain, LINE_PX, room)
	var line_h := maxf(bold.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_PX).y,
		plain.get_string_size(text if text != "" else " ", HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_PX).y)
	var rt := RichTextLabel.new()
	rt.name = "Text"
	rt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rt.bbcode_enabled = true
	rt.fit_content = false
	rt.scroll_active = false
	rt.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	rt.text_direction = Control.TEXT_DIRECTION_LTR
	rt.add_theme_font_override(&"normal_font", plain)
	rt.add_theme_font_override(&"bold_font", bold)
	rt.add_theme_font_size_override(&"normal_font_size", LINE_PX)
	rt.add_theme_font_size_override(&"bold_font_size", LINE_PX)
	rt.add_theme_color_override(&"default_color", UiTokens.COLOR_TEXT_ON_DARK)
	rt.add_theme_constant_override(&"line_separation", 0)
	var name_color := SELF_COLOR if bool(l.mine) else UiTokens.COLOR_ACTION_SELECTED
	rt.text = "[b][color=#%s]%s[/color][/b] %s" % [name_color.to_html(false), _escape(who), _escape(text)]
	if count <= 1:
		rt.autowrap_mode = TextServer.AUTOWRAP_OFF
		rt.custom_minimum_size = Vector2(ceilf(minf(natural, room)) + 1.0, ceilf(line_h))
	else:
		rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rt.custom_minimum_size = Vector2(room, ceilf(line_h * count))
	rt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(rt)
	if state == "sending":
		var clock := UiKit.icon(CLOCK_ICON, 12)
		clock.name = "Sending"
		clock.modulate = Color(1, 1, 1, 0.7)
		clock.size_flags_vertical = Control.SIZE_SHRINK_END
		row.add_child(clock)
		p.modulate.a = 0.6
	elif state == "failed":
		var note := UiKit.label(NOT_SENT, UiTokens.STYLE_C12_XB, Color("FF9E8A"))
		note.name = "NotSent"
		note.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		col.add_child(note)
	p.custom_minimum_size.y = LINE_H
	p.set_meta(&"name_end", LINE_PAD + name_w)
	return p

func _chip_style(typing_: bool, picked: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_GLASS_FILL_STRONG
	if typing_: sb.bg_color.a = TYPING_GLASS_ALPHA
	sb.set_corner_radius_all(LINE_RADIUS)
	sb.content_margin_left = LINE_PAD
	sb.content_margin_right = LINE_PAD
	sb.content_margin_top = LINE_PAD_Y
	sb.content_margin_bottom = LINE_PAD_Y
	sb.anti_aliasing = true
	if picked:
		sb.border_color = UiPalette.primary()
		sb.set_border_width_all(2)
	return sb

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

## How many lines `who` and `text` (`who` bold, a space, then `text`) take wrapped at `w` (word-smart, as the label).
static func _lines_of(who: String, text: String, bold: Font, plain: Font, size: int, w: float) -> int:
	var p := TextParagraph.new()
	p.width = w
	p.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	p.add_string(who + " ", bold, size)
	p.add_string(text, plain, size)
	return p.get_line_count()

## `text` after `who` cut with … to stand in `most` lines at `w`: the longest start that does, by halving.
static func _cut_lines(who: String, text: String, bold: Font, plain: Font, size: int, w: float, most: int) -> String:
	if _lines_of(who, text, bold, plain, size, w) <= most: return text
	var lo := 0
	var hi := text.length() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if _lines_of(who, text.substr(0, mid).strip_edges(false, true) + "…", bold, plain, size, w) <= most: lo = mid
		else: hi = mid - 1
	return text.substr(0, lo).strip_edges(false, true) + "…"

func _place_bar() -> void:
	var top := bar_row_top()
	bar.position = Vector2(LEFT, top)
	bar.size = Vector2(ROW_END - LEFT, PILL_H)
	pill.position = Vector2.ZERO
	pill.size = Vector2(PILL_W, PILL_H)
	mic.size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
	mic.position = Vector2(PILL_W + MIC_GAP - (UiTokens.SIZE_TOUCH_MIN - MIC_SIDE) * 0.5, (PILL_H - UiTokens.SIZE_TOUCH_MIN) * 0.5)
	feed.position = Vector2(0, -FEED_GAP - FEED_MAX_H)
	feed.size = Vector2(FEED_W, FEED_MAX_H)
	chip.size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
	var at := Vector2(LEFT - (UiTokens.SIZE_TOUCH_MIN - FOLD_SIDE) * 0.5, top + (PILL_H - UiTokens.SIZE_TOUCH_MIN) * 0.5)
	if chip.get_parent() == self: chip.position = at
	elif chip.get_parent() is Control and is_inside_tree() and chip.is_inside_tree():   # on another layer: the same place on the screen
		chip.position = (chip.get_parent() as Control).get_global_transform_with_canvas().affine_inverse() * (get_global_transform_with_canvas() * at)

## The pill's rect in this layer (tests, shots, the pier's bait chip).
func pill_rect() -> Rect2: return Rect2(bar.position + pill.position, pill.size)

## The row's rect in this layer: the pill to the mic disc's right edge (ROW_END).
func row_rect() -> Rect2: return Rect2(bar.position, Vector2(ROW_END - LEFT, PILL_H))

## The mic disc's rect (Ø40) in this layer.
func mic_rect() -> Rect2:
	var c := bar.position + mic.position + mic.size * 0.5
	return Rect2(c - Vector2(MIC_SIDE, MIC_SIDE) * 0.5, Vector2(MIC_SIDE, MIC_SIDE))

## The folded chip's disc (Ø40) in this layer (wherever the chip stands, put_chip_in).
func chip_rect() -> Rect2:
	var c := chip.position + chip.size * 0.5
	if chip.get_parent() != self and chip.is_inside_tree() and is_inside_tree():
		c = get_global_transform_with_canvas().affine_inverse() * (chip.get_global_transform_with_canvas() * (chip.size * 0.5))
	return Rect2(c - Vector2(FOLD_SIDE, FOLD_SIDE) * 0.5, Vector2(FOLD_SIDE, FOLD_SIDE))

func _process(dt: float) -> void:
	if chip.visible != _chip_shows(): chip.visible = _chip_shows()   # this layer hidden or shown by its scene
	if bar.visible or chip.visible:
		_place_bar()
		if not _quiet and _last_line_ms >= 0 and int(ticks_ms.call()) - _last_line_ms >= int(FADE_S * 1000.0): _set_quiet(true)
		# the mute over, or its day changed (`tomorrow 22:57` at midnight: `22:57`)
		if muted_until != 0 and (not muted() or pill_text.text.replace("\n", " ") != pill_muted_text()): _refresh_bar()
		_sync_mic()
	if typing and not is_instance_valid(typing_layer):
		_keep_typing_nodes()
		_refresh_bar()
	if typing:
		var wait := waiting_s()
		if wait != _wait:
			_wait = wait
			_refresh_send()
		if muted() != muted_strip.visible or (muted() and muted_label.text != muted_text()): _refresh_typing()
		_place_typing()
		if new_pill.visible and typing_at_end(): new_pill.visible = false
	_step_bubbles(dt)

# ---------------------------------------------------------------- the mic key (§5)
## The mic key's look from the voice team: hidden ("") while it does not show; in a team C-542's; else "banned" or "solo".
func mic_look() -> String:
	if team == null or not is_instance_valid(team) or not bool(team.call("shows")): return ""
	if bool(team.call("in_team")):
		if not bool(team.call("can_speak")): return "banned"
		if bool(team.call("microphone_on")): return "speaking" if bool(team.call("speaking", team.call("self_handle"))) else "on"
		return "refused" if bool(team.call("microphone_refused")) else "off"
	return "banned" if bool(team.call("banned")) else "solo"

## The mic key shows in the dock (the scene row leaves its own key out meanwhile: SceneRow.key_in_dock).
func has_mic() -> bool:
	return shows() and mic_look() != ""

func _sync_mic() -> void:
	var look := mic_look()
	mic.visible = look != ""
	if look != "" and look != mic.look:
		mic.look = look
		if look == "solo": mic.tooltip_text = VoiceUi.INVITE   # spoken `Invite to voice` (C-826 §7)
	chip.mic_on = look in ["on", "speaking"]
	chip.unread = unread
	chip.queue_redraw()

## The mic key: in a team the mic on / off (at once, C-542); banned outside one, the ban's line; else the invite drawer.
func press_mic() -> void:
	if team == null or not is_instance_valid(team): return
	if bool(team.call("in_team")):
		team.call("toggle_microphone")
	elif bool(team.call("banned")):
		var f = team.get("friends")
		if f != null: f.call("say", str(team.call("banned_text")), ToastLayer.Severity.INFO)
	else: open_invite()
	_sync_mic()

## Not in a team (6A): the `Invite to voice` drawer in the safety layer's stack.
func open_invite() -> void:
	if not is_instance_valid(safety): return
	var stack: ModalStack = safety.get("stack")
	if stack == null or (is_instance_valid(invite_drawer) and stack.drawer() == invite_drawer): return
	var d: Control = VoiceUi.InviteDrawer.new(team, safety)
	d.theme = UiKit.theme()
	d.set("safe_bottom", safe_bottom)
	d.connect(&"close_requested", _close_invite)
	stack.open_drawer(d)
	invite_drawer = d

func _close_invite() -> void:
	if not is_instance_valid(invite_drawer):
		invite_drawer = null
		return
	if is_instance_valid(safety):
		var stack: ModalStack = safety.get("stack")
		if stack != null and stack.drawer() == invite_drawer: stack.close_drawer()
	invite_drawer = null

## C-826 §5: the mic key in the dock: C-542's looks and the new "solo" (not in a team): glass, a white mic and a Ø16
## green plus at its foot, spoken `Invite to voice`.
class DockMic extends VoiceUi.MicKey:
	const PLUS := preload("res://assets/ui/icons/lucide/plus.svg")
	const MIC := preload("res://assets/ui/icons/lucide/mic.svg")
	func _draw() -> void:
		if look != "solo":
			super._draw()
			return
		var c := size * 0.5
		var r := SIDE * 0.5
		draw_circle(c, r, UiTokens.COLOR_GLASS_FILL, true, -1.0, true)
		var g := Vector2(20, 20)
		draw_texture_rect(MIC, Rect2(c - g * 0.5, g), false, Color.WHITE)
		var at := c + Vector2(r * 0.72, r * 0.72)
		draw_circle(at, 8.0, UiPalette.primary(), true, -1.0, true)
		draw_arc(at, 8.0, 0, TAU, 24, Color(UiTokens.COLOR_GLASS_FILL, 0.62), 1.5, true)
		draw_texture_rect(PLUS, Rect2(at - Vector2(5, 5), Vector2(10, 10)), false, Color.WHITE)

## C-826 §4: the folded dock: a Ø40 glass disc (44 to tap) with the chat icon 18, a Ø8 `badge/unread` dot at its top
## right when a line came meanwhile, a Ø16 green mic at its foot while the mic is on; spoken `Chat`.
class FoldChip extends Control:
	signal pressed
	var unread := false
	var mic_on := false
	func _init() -> void:
		name = "ChatFolded"
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = CHAT_SPOKEN
		set("accessibility_name", CHAT_SPOKEN)
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, FOLD_SIDE * 0.5, UiTokens.COLOR_GLASS_FILL, true, -1.0, true)
		draw_texture_rect(CHAT_ICON, Rect2(c - Vector2(FOLD_ICON, FOLD_ICON) * 0.5, Vector2(FOLD_ICON, FOLD_ICON)), false, Color.WHITE)
		if unread:
			var at := c + Vector2(14, -14)
			draw_circle(at, UNREAD_DOT * 0.5 + 1.5, Color(UiTokens.COLOR_GLASS_FILL, 0.62), true, -1.0, true)
			draw_circle(at, UNREAD_DOT * 0.5, UiTokens.COLOR_UNREAD_BADGE, true, -1.0, true)
		if mic_on:
			var at := c + Vector2(14.4, 14.4)
			draw_circle(at, MIC_BADGE * 0.5, UiPalette.primary(), true, -1.0, true)
			draw_texture_rect(MIC_ICON, Rect2(at - Vector2(5, 5), Vector2(10, 10)), false, Color.WHITE)
	func _gui_input(e: InputEvent) -> void:
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.get("pressed") == true: accept_event()
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed):
			accept_event()
			pressed.emit()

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

## The public screen's lines (C-577; C-828 the screen of §1), the screen's width from the top line to the pill, made for
## Bubble.place: a bubble over it in width keeps its tail tip BUBBLE_GAP over it. Empty while the row is hidden (folded,
## typing, away) or the screen has no lines.
func bar_lines_zone() -> Rect2:
	if not bar.visible or feed.get_child_count() == 0: return Rect2()
	var top := bar.position.y + feed.position.y + (feed.get_child(0) as Control).position.y
	var bottom := bar.position.y + pill.position.y
	if bottom - top <= 0.0: return Rect2()
	return Rect2(LEFT, top - Bubble.TAIL - BUBBLE_GAP, FEED_W, bottom - top + Bubble.TAIL + BUBBLE_GAP)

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
