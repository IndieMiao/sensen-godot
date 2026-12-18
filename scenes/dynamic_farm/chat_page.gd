extends Control
## C-525: a private chat with a friend (SEN-C-513's first batch; the design SEN-C-515 D-1388 figure 3, 3A–3H, and 5A–5D
## from its `···`; the server SEN-C-523, docs/plans/C-523.md). A full-screen paper page over where it was opened (the
## Friends page's row, the name card's or the people drawer's friend icon); ‹ and Back come back there (`closed`).
## - Opened by open_over(): only for a friend, only when the age page lets this phone chat (AgeGate.chat_allowed(), as
##   the room's chat bar: otherwise nothing opens and nothing is said), and only after the Terms of Service (C-526:
##   `await terms.ensure`, Not now opens nothing).
## - The top bar (56): ‹, the face (36) with the online dot, the name (16 ExtraBold) and `Online` / `Offline` (12), `···`.
## - The messages (3A): the latest PAGE from the server as it opens, more before them when scrolled to the top. Theirs
##   white on the left, the player's own on `action/primaryTint` on the right (the room chat's bubbles: 236 at most, 14,
##   8 / 12 in, radius 16, 6 by the tail); a day's first under a `Today` / `Yesterday` / `Dec 3` capsule; under the last
##   of a run from one side its time (`14:02`, the phone's local time, 24 h). Opened, its messages are marked read
##   (ParcelFriends.mark_read), and so is each one that comes while it shows.
## - The field (3B): 64 high on paper with a line over it, the 44 pill (`Message`, at most MAX_CHARS), the Ø44 send key
##   (green with words, grey without); return sends too. With the keyboard up the field stands on it and the messages
##   end above it, the latest in view. Nothing typed is kept when the page goes.
## - Sending (3C): the message shows at once, faded, a small clock under it; the server's answer keeps it as the server
##   cleaned it. Refused (the server decides, the client never guesses): FILTERED → no message, `Can't send that · try
##   rewording`, the words back in the field (3D); TOO_FAST → no message, `Slow down · try again in <n>s`, the words back,
##   the send key counting down (3E); MUTED → no message, the field a grey strip with a lock, `You can't chat until
##   <time>` (3F); TERMS_REQUIRED → no message, the words back, the terms card again; AGE_GATE (SEN-C-720: the server
##   keeps no age answer for the account, or a no) → no message, the words back, `Chat isn't available for this
##   account.`, this phone's answer sent to the server again (ParcelAgeApi.sync_signed_in); SEN-C-782: AGE_GATE with
##   `recipient` (the friend's account has no age answer, or a no) → the same, but this phone's answer is not sent again; SEN-C-791:
##   the history refused with AGE_GATE → this phone's yes sent first and the page asked once more, still refused the same
##   line (not the failure); NOT_FRIEND → no message, the strip
##   `You're no longer friends` (3H, as when the friend removes or blocks the player while it is open); anything else,
##   no answer within SEND_WAIT_S or the social connection away → `Not sent · tap to retry` under it with the red "!"
##   (a tap sends it again, the same nonce: never twice on the server). A message not sent goes with the page.
## - `···` (3G): `Remove friend` and `Block` (red), `Report`; the page under it dimmed (`scrim/drawer`, SEN-C-582), a tap
##   there closes it. Remove asks `Remove <name>?` (5B) and Block the room's
##   `Block <name>?` card (5D); kept, the page closes and `Removed <name>` / `Blocked <name>` shows where it was opened
##   (5C); refused, `Didn't go through · try again` here. Report opens the report drawer with their latest messages under
##   `Attach messages` (5A, none ticked); a long press on one of theirs opens a small `Report` menu beside it, that one
##   ticked. Sent `Report sent`, the drawer closes back to the chat.
## - Chinese and emoji (the card asks): Nunito has no Chinese. A phone draws it with a system font Godot finds (C-338), a
##   desktop Mac draws boxes (its PingFang cannot be read); so a message or the field holding characters Nunito lacks and
##   the bundled Noto Sans SC has (Localization's CJK font) is drawn in Nunito Bold with that face behind it (ChatFont,
##   the room chat's too since C-741); other lines keep Nunito alone (a fallback adds its height to every line). Emoji
##   are the system's colour emoji font.
## Copy: SEN-C-515 README §5 and the room chat's (C-530, settled under SEN-C-45); names and players' words are never
## translated, and nothing on the page is (the dynamic farm draws English).
## SEN-C-581 (C-525's follow-ups):
## - A message sent again is one message (V-2035 2): the server answers a re-send that came while the first was still on
##   its way with the first's result, and here a refusal followed by an `ok` for the same nonce puts the message back as
##   sent (its words out of the field, its countdown off); a message the latest page already holds — the server's own
##   rows carry the nonce they were sent with — or an `ok` naming an id already shown is not shown twice.
## - This sign-in's chat mute is shared (ParcelFriends.muted_until / `muted`): muted in the room or by the server's push
##   while this is open, the field is the grey strip at once; a MUTED here tells the room's chat bar.
## C-828 (SEN-C-826 §3, the owner's SEN-Q-1329): opened from a room (its name card's friend icon), the chat is the
## private chat drawer, not the full page: the channel drawer's shell (`surface/paper`, top radius 20, DRAWER_H high,
## `scrim/drawer` over the room above it, a tap there closing it), its top row the friend's face (28), name and a green
## dot while online, and `Close`; the messages, the field, sending and its refusals are the page's own (one conversation,
## one server). With the keyboard up the drawer rises with it, under the room's top. The Friends page's `Message` keeps
## the full page.

signal closed
## A Block kept from here (the room's chat hides that person's lines, as after the room's own Block).
signal blocked(handle: String)

const FriendUi := preload("res://scenes/dynamic_farm/friend_ui.gd")
const ChatDrawer := preload("res://scenes/dynamic_farm/room_chat_drawer.gd")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const RoomChat := preload("res://modules/dynamic_farm/parcel_room_chat.gd")
const AgeApi := preload("res://modules/dynamic_farm/parcel_age_api.gd")
const ReportDrawer := preload("res://scenes/dynamic_farm/report_drawer.gd")
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
const Confirm := preload("res://scenes/p0/panels/p0_home_move_confirm.gd")
const P0Names := preload("res://modules/p0/p0_names.gd")
const CLOCK_ICON := preload("res://assets/ui/icons/lucide/clock-3.svg")
const LOCK_ICON := preload("res://assets/ui/icons/lucide/lock-keyhole.svg")

const ONLINE := "Online"
const OFFLINE := "Offline"
const TODAY := "Today"
const NO_LONGER := "You're no longer friends"
const REMOVE_FRIEND := "Remove friend"
const REMOVE_TITLE := "Remove %s?"
const REMOVE := "Remove"
const REMOVED := "Removed %s"
const BLOCK := "Block"
const REPORT := "Report"
## As the room's Block card and toasts (room_safety.gd; C-327#33).
const BLOCK_TITLE := "Block %s?"
const BLOCK_BODY := "You won't see each other.\nThey won't be told."
const BLOCKED := "Blocked %s"
const FAILED := "Didn't go through · try again"
const REPORT_SENT := "Report sent"
const REPORT_ALREADY := "You already reported this"
const REPORT_LIMIT := "Report limit reached · try tomorrow"

const TOP_H := 56.0
const FACE := 36.0
## C-828: the drawer (opened from a room): its height, the face in its top row, its top corners, the online dot.
const DRAWER_H := 480.0
const DRAWER_FACE := 28.0
const DRAWER_RADIUS := 20
const ONLINE_DOT := 8.0
const DRAWER_NAME_MAX := 200.0
const CLOSE := "Close"
const BAR_H := 64.0
## SEN-C-582 (V-2068 ①; D-1388 3D / 3E, README §2 “Toast”): the toasts are the dark pill (the Friends page's, C-561), one
## line as wide as its sentence, its bottom edge this far over the field bar (and with it over the keyboard).
const TOAST_GAP := float(UiTokens.SPACE_OVERLAY_BODY)
const FIELD_H := 44.0
const BAR_SIDE := 12.0
const BUBBLE_W := 236.0
const ROW_GAP := 8
const MAX_CHARS := 200
const SEND_WAIT_S := 10.0
## The report drawer lists at most this many of their latest messages.
const ATTACHABLE := 5
const LONG_PRESS_MS := 450
const PRESS_SLOP := 10.0
const _CONFIRM_TITLE_W := 294.0

var friends: Node
var handle := ""
## C-828: the private chat drawer over a room (else the full page).
var as_drawer := false
## C-828: the drawer's panel and scrim, its online dot; its top edge as last placed.
var drawer_panel: Panel
var scrim: ColorRect
var online_dot: Control
var _drawer_top := -1.0
var who := ""
var safe_top := 0.0
var safe_bottom := 0.0
## Oldest first: {key, id (0 until the server keeps it), mine, text, at (unix ms), state "sent" | "sending" | "failed", nonce}.
var messages: Array = []
## Older messages on the server (the first page said so).
var more := false
## The first page is in.
var loaded := false
## No longer friends (3H): the field is the strip.
var gone := false
## Muted till then (device unix ms; 0 not; -1 with no end given).
var muted_until := 0
## The send key waits till then (device ticks ms; 0 ready).
var send_ready_at := 0
## Device clock (unix ms) and ticks (ms); tests set their own.
var now_ms := func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
var ticks_ms := func() -> int: return Time.get_ticks_msec()
## SEN-C-720: what an AGE_GATE answer starts besides its toast: this phone's age answer sent to the server again when it
## has none (not waited for); tests count the calls.
var age_refused := func() -> void: AgeApi.sync_signed_in()
## SEN-C-791: what a history read refused with AGE_GATE waits for when this phone passed the age page: this phone's
## answer made the account's (ParcelAgeApi.sync), the answer the server keeps after it; tests count the calls.
var age_synced := func() -> Variant: return await AgeApi.synced_signed_in()
## Tests: () -> float, the keyboard's height in view units.
var keyboard := Callable()

var top: Control
var face: Control
var name_label: Label
var status_label: Label
var more_key: Control
var scroll: TouchScrollContainer
var list: VBoxContainer
var field_bar: PanelContainer
var field: LineEdit
var send_key: Control
var strip: PanelContainer
var strip_label: Label
var stack: ModalStack
var toast: ToastLayer
var _rows := {}         # message key → its row
var _menu := {}         # the `···` or long-press menu: {holder, menu, key?, bubble?}
var _confirm: Control
var _reporting: Control
var _busy := false
var _loading := false
var _key := 0
var _nonce := 0
var _bottom := -1.0
var _press := {}
var _field_style: StyleBoxFlat
var _wait := -1
var _reload := false       # the connection came back while a page was being read: read the latest again after it
var _older_at := 0         # ticks before which no older page is asked for again (one failed)
var _attempt := 0
var _taken := {}           # SEN-C-581: nonce → {m, ready_at}: a message a refusal took away (an `ok` after it brings it back)

## Opens the chat with `handle_` over `host` (full rect) and returns it; null when it does not open: not a friend, the
## age page holds this phone back (nothing said, as the room's chat bar), or the terms were not agreed (Not now).
## `toast` shows the terms' failed read; `terms_host` holds the terms card (default `host`): taken away, the card answers
## Not now.
static func open_over(host: Control, friends_: Node, handle_: String, safe_top_ := 0.0, safe_bottom_ := 0.0,
		toast_: ToastLayer = null, terms_host: Control = null, drawer_ := false) -> Control:
	if friends_ == null or not is_instance_valid(host) or friends_.relation(handle_) != "friend": return null
	if not AgeGate.chat_allowed(): return null
	var terms: RefCounted = friends_.chat_terms()
	if terms != null:
		if toast_ != null: terms.set("toast", toast_)
		var holder := terms_host if terms_host != null else host
		var ok: bool = await terms.call("ensure", holder)
		if not ok or (terms_host != null and (not is_instance_valid(terms_host) or not terms_host.is_inside_tree())) \
				or not is_instance_valid(host) or not host.is_inside_tree() or friends_.relation(handle_) != "friend": return null
	var page: Control = (load("res://scenes/dynamic_farm/chat_page.gd") as GDScript).new(friends_, handle_, safe_top_, safe_bottom_, drawer_)
	host.add_child(page)
	return page

func _init(friends_: Node = null, handle_ := "", safe_top_ := 0.0, safe_bottom_ := 0.0, drawer_ := false) -> void:
	as_drawer = drawer_
	friends = friends_
	handle = handle_
	safe_top = safe_top_
	safe_bottom = safe_bottom_
	who = friends.shown_name(friends.row(handle)) if friends != null else handle
	name = "ChatPage"
	theme = UiKit.theme()
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if as_drawer: _build_drawer()
	else:
		var bg := ColorRect.new()
		bg.color = UiTokens.COLOR_SURFACE_PAPER
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	_build_top()
	scroll = TouchScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_top = safe_top + TOP_H
	add_child(scroll)
	var pad := MarginContainer.new()
	pad.name = "Pad"
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in [&"margin_left", &"margin_right"]: pad.add_theme_constant_override(side, UiTokens.SPACE_PAGE)
	pad.add_theme_constant_override(&"margin_top", 12)
	pad.add_theme_constant_override(&"margin_bottom", 12)
	scroll.add_child(pad)
	list = VBoxContainer.new()
	list.name = "Messages"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", ROW_GAP)
	pad.add_child(list)
	_build_field()
	stack = ModalStack.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.closed.connect(_on_layer_closed)
	add_child(stack)
	toast = ToastLayer.new()
	add_child(toast)
	_place_bottom(safe_bottom)

func _ready() -> void:
	if as_drawer: _place_drawer(drawer_top(0.0))
	if friends != null:
		friends.changed.connect(_friends_changed)
		friends.dm_received.connect(_on_dm)
		friends.dm_answered.connect(_on_answer)
		if friends.get("social") != null: friends.social.connection_changed.connect(_on_connection)
		if friends.has_signal(&"muted"):
			friends.muted.connect(_on_muted)
			muted_until = int(friends.muted_until)
		friends.push_sink(toast)
		friends.viewing = handle
	_friends_changed()
	load_latest()

func _exit_tree() -> void:
	close_menu()
	if friends != null:
		friends.pop_sink(toast)
		if friends.viewing == handle: friends.viewing = ""

## ‹ / Android Back: a menu, then a drawer or card, then the page.
func back() -> void:
	if not _menu.is_empty():
		close_menu()
		return
	if not stack.is_empty():
		if not _busy: stack.back()
		return
	closed.emit()

# ---------------------------------------------------------------- the drawer (C-828)
## The scrim over the room (a tap closes the drawer) and the drawer's paper with its top corners round.
func _build_drawer() -> void:
	scrim = ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = UiTokens.COLOR_SCRIM_DRAWER
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			scrim.accept_event()
			if _menu.is_empty() and stack.is_empty(): closed.emit())
	add_child(scrim)
	drawer_panel = Panel.new()
	drawer_panel.name = "Drawer"
	drawer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	drawer_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_SURFACE_PAPER
	sb.corner_radius_top_left = DRAWER_RADIUS
	sb.corner_radius_top_right = DRAWER_RADIUS
	sb.anti_aliasing = true
	drawer_panel.add_theme_stylebox_override(&"panel", sb)
	add_child(drawer_panel)

## The drawer's top edge: DRAWER_H under the screen's foot, risen by the keyboard's height `kb` while it is up, never over
## the room's top (safe_top and a margin).
func drawer_top(kb: float) -> float:
	var view_h := size.y if size.y > 0.0 else get_viewport_rect().size.y
	return maxf(safe_top + float(UiTokens.SPACE_PAGE), view_h - DRAWER_H - maxf(0.0, kb))

func _place_drawer(top_y: float) -> void:
	if not as_drawer or is_equal_approx(top_y, _drawer_top): return
	_drawer_top = top_y
	drawer_panel.offset_top = top_y
	scrim.set_anchors_preset(Control.PRESET_TOP_WIDE)
	scrim.offset_top = 0.0
	scrim.offset_bottom = top_y
	top.offset_top = top_y + 4.0
	top.offset_bottom = top_y + 4.0 + TOP_H
	scroll.offset_top = top_y + 4.0 + TOP_H

# ---------------------------------------------------------------- the top bar
func _build_top() -> void:
	top = Control.new()
	top.name = "Top"
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = safe_top
	top.offset_bottom = safe_top + TOP_H
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	var line := ColorRect.new()
	line.color = UiTokens.COLOR_BORDER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	line.offset_top = -1.0
	top.add_child(line)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 4.0
	row.offset_right = -4.0
	row.add_theme_constant_override(&"separation", 8)
	top.add_child(row)
	var back_key := _BackKey.new()
	back_key.pressed.connect(back)
	if as_drawer:   # C-828: no ‹; the face, the name, its dot and Close
		row.offset_left = float(UiTokens.SPACE_PAGE)
		row.offset_right = -float(UiTokens.SPACE_PAGE)
	else: row.add_child(back_key)
	face = FriendUi.Face.new(DRAWER_FACE if as_drawer else FACE, handle, null)
	row.add_child(face)
	var names := VBoxContainer.new()
	names.name = "Names"
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	names.add_theme_constant_override(&"separation", 0)
	row.add_child(names)
	name_label = UiKit.label(who, UiTokens.STYLE_ROW_TITLE_XB15)
	name_label.name = "Name"
	ChatFont.fit_name(name_label, who)   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
	name_label.add_theme_font_size_override(&"font_size", 16)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	names.add_child(name_label)
	status_label = UiKit.label("", UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_TEXT_MUTED)
	status_label.name = "Status"
	names.add_child(status_label)
	more_key = FriendUi.MoreKey.new()
	more_key.pressed.connect(open_more)
	if not as_drawer:
		row.add_child(more_key)
		return
	# C-828: the name and its green dot on one line, `Close` at the right
	names.remove_child(name_label)
	var name_line := HBoxContainer.new()
	name_line.name = "NameLine"
	name_line.add_theme_constant_override(&"separation", 6)
	names.add_child(name_line)
	names.move_child(name_line, 0)
	name_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# a Label that may cut asks no width of its own: as wide as the name, at most what the row leaves (then …)
	var name_font := name_label.get_theme_font(&"font") if name_label.has_theme_font_override(&"font") else UiKit.font(&"extrabold")
	name_label.custom_minimum_size.x = minf(ceilf(name_font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x) + 2.0, DRAWER_NAME_MAX)
	name_line.add_child(name_label)
	online_dot = Control.new()
	online_dot.name = "OnlineDot"
	online_dot.custom_minimum_size = Vector2(ONLINE_DOT, ONLINE_DOT)
	online_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	online_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	online_dot.draw.connect(func(): online_dot.draw_circle(Vector2(ONLINE_DOT, ONLINE_DOT) * 0.5, ONLINE_DOT * 0.5, UiPalette.primary(), true, -1.0, true))
	online_dot.visible = false
	name_line.add_child(online_dot)
	status_label.visible = false
	var close_key := UiNavButton.new(CLOSE, true)
	close_key.name = "Close"
	close_key.chevron = false
	close_key.pressed.connect(back)
	row.add_child(close_key)

## The face's dot and the line under the name follow the friend's presence; no longer friends (3H), neither shows
## (SEN-C-582: the design note's sentence, on every way the chat learns it).
func _friends_changed() -> void:
	if friends == null: return
	var online = friends.online_of(handle) if not gone else null
	if as_drawer:   # C-828: the green dot after the name, none on the face
		online_dot.visible = online == true
		status_label.text = (ONLINE if online else OFFLINE) if online is bool else ""
		status_label.visible = false
	else:
		face.set("online", online)
		status_label.text = (ONLINE if online else OFFLINE) if online is bool else ""
		status_label.visible = online is bool
	if friends.read and friends.relation(handle) != "friend" and not gone: no_longer_friends()

# ---------------------------------------------------------------- the field
func _build_field() -> void:
	field_bar = PanelContainer.new()
	field_bar.name = "Field"
	field_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	var bg := StyleBoxFlat.new()
	bg.bg_color = UiTokens.COLOR_SURFACE_PAPER
	bg.border_color = UiTokens.COLOR_BORDER
	bg.border_width_top = 1
	bg.content_margin_left = BAR_SIDE
	bg.content_margin_right = BAR_SIDE
	bg.content_margin_top = 10
	bg.content_margin_bottom = 10
	field_bar.add_theme_stylebox_override(&"panel", bg)
	add_child(field_bar)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override(&"separation", 8)
	field_bar.add_child(row)
	field = LineEdit.new()
	field.name = "Input"
	field.placeholder_text = RoomChat.PLACEHOLDER
	field.max_length = MAX_CHARS
	field.custom_minimum_size.y = FIELD_H
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	field.select_all_on_focus = false
	field.keep_editing_on_text_submit = true   # return sends and the keyboard stays for the next message (V-2055)
	field.add_theme_font_override(&"font", UiKit.font(&"bold"))
	field.add_theme_font_size_override(&"font_size", 14)
	field.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT)
	field.add_theme_color_override(&"font_placeholder_color", UiTokens.COLOR_TEXT_MUTED)
	field.add_theme_color_override(&"caret_color", UiPalette.primary())
	_field_style = StyleBoxFlat.new()
	_field_style.bg_color = UiTokens.COLOR_SURFACE_RAISED
	_field_style.set_corner_radius_all(int(FIELD_H * 0.5))
	_field_style.content_margin_left = 16
	_field_style.content_margin_right = 16
	_field_style.anti_aliasing = true
	for s in [&"normal", &"focus", &"read_only"]: field.add_theme_stylebox_override(s, _field_style)
	field.focus_entered.connect(_restyle_field)
	field.focus_exited.connect(_restyle_field)
	field.focus_entered.connect(ChatDrawer.forget_ime)   # SEN-C-582: a fresh read of the keyboard as it comes up / goes down
	field.focus_exited.connect(ChatDrawer.forget_ime)
	field.text_changed.connect(func(_t):
		ChatFont.fit(field, field.text)
		_refresh_send())
	field.text_submitted.connect(func(_t): _send_field())
	row.add_child(field)
	send_key = ChatDrawer.SendKey.new()
	send_key.name = "Send"
	send_key.pressed.connect(_send_field)
	row.add_child(send_key)
	strip = PanelContainer.new()
	strip.name = "Strip"
	strip.custom_minimum_size.y = FIELD_H
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ss := StyleBoxFlat.new()
	ss.bg_color = UiTokens.COLOR_SURFACE_SUNKEN
	ss.set_corner_radius_all(int(FIELD_H * 0.5))
	ss.content_margin_left = 16
	ss.content_margin_right = 16
	strip.add_theme_stylebox_override(&"panel", ss)
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override(&"separation", 8)
	strip.add_child(line)
	var lock := UiKit.icon(LOCK_ICON, 16)
	lock.modulate = UiTokens.COLOR_TEXT_MUTED
	lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(lock)
	strip_label = UiKit.label("", UiTokens.STYLE_C13_XB, UiTokens.COLOR_TEXT_MUTED)
	strip_label.name = "Text"
	strip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(strip_label)
	strip.visible = false
	row.add_child(strip)
	_restyle_field()

func _restyle_field() -> void:
	var on := field.has_focus()
	_field_style.border_color = UiPalette.primary() if on else ChatDrawer.FIELD_EDGE
	_field_style.set_border_width_all(2 if on else 1)   # README's 1.5 at rest: 1 here (no half pixels in a StyleBoxFlat)
	field.queue_redraw()

func _refresh_send() -> void:
	var wait := waiting_s()
	send_key.set("wait", wait)
	send_key.set("armed", wait == 0 and field.text.strip_edges() != "")

## The field, or the strip: muted (3F) or no longer friends (3H).
func _refresh_field() -> void:
	var is_muted := muted()
	var closed_ := gone or is_muted
	field.visible = not closed_
	send_key.visible = not closed_
	strip.visible = closed_
	strip_label.text = NO_LONGER if gone else (muted_text() if is_muted else "")
	if closed_ and field.has_focus(): field.release_focus()
	_refresh_send()

func _send_field() -> void:
	if not bool(send_key.get("armed")): return
	if send(field.text):
		field.text = ""
		ChatFont.fit(field, "")   # the placeholder back in Nunito alone
		ChatDrawer.sync_ime(field)   # the keyboard's own copy follows (V-2035)
		_refresh_send()

## Words a refusal hands back (FILTERED, TOO_FAST, TERMS_REQUIRED): in the field again, unless it has new ones.
func keep_text(text: String) -> void:
	if field.text.strip_edges() != "": return
	field.text = text
	field.caret_column = text.length()
	ChatFont.fit(field, text)
	ChatDrawer.sync_ime(field)
	_refresh_send()

## Seconds the send key still waits (TOO_FAST), 0 ready.
func waiting_s() -> int:
	return maxi(0, ceili((send_ready_at - int(ticks_ms.call())) / 1000.0))

func muted() -> bool:
	if muted_until == 0: return false
	if muted_until > 0 and int(now_ms.call()) >= muted_until:
		muted_until = 0
		return false
	return true

## SEN-C-581: muted or let off elsewhere (the room, the server's push).
func _on_muted(until: int) -> void:
	if until == muted_until: return
	muted_until = until
	_refresh_field()

func muted_text() -> String:
	if muted_until <= 0: return RoomChat.MUTED
	return RoomChat.MUTED_UNTIL % RoomChat.until_text(muted_until, int(now_ms.call()))   # SEN-C-568's three forms

## 3H: the friend is gone (removed or blocked the player, or the server said so): the strip, nothing more to send.
func no_longer_friends() -> void:
	gone = true
	more = false
	for m in messages.duplicate():
		if m.mine and m.state != "sent": messages.erase(m)
	_render()
	_refresh_field()
	_friends_changed()

# ---------------------------------------------------------------- the messages
## The latest page; the player's own still on their way stay at the end.
func load_latest() -> void:
	var api: RefCounted = friends.dms_api() if friends != null else null
	if api == null: return
	_loading = true
	var r = await _history(api)
	_loading = false
	if not is_inside_tree(): return
	if _reload and r != null and r.get("gone") != true:
		_reload = false   # what this read brought is older than the connection coming back: read again
		load_latest()
		return
	_reload = false
	if r == null:
		toast.show_toast(FAILED, ToastLayer.Severity.ERROR)
		return
	if r.get("gone") == true:
		no_longer_friends()
		return
	if r.get("age_gate") == true:
		toast.show_toast(RoomChat.AGE_REFUSED, ToastLayer.Severity.REFUSED)
		return
	var kept := {}   # the nonces of the player's own the server has (SEN-C-581: sent, its answer missed while away)
	for m in r.messages: if bool(m.mine) and str(m.get("nonce", "")) != "": kept[str(m.nonce)] = true
	var mine_on_way := messages.filter(func(m): return (m.state != "sent" or int(m.id) == 0) and not kept.has(str(m.nonce)))
	var got: Array = []
	for m in r.messages: got.append(_message(int(m.id), bool(m.mine), str(m.text), int(m.at)))
	var seen := {}
	for m in got: seen[int(m.id)] = true
	for m in messages:   # a message that came over the connection while the page was read
		if int(m.id) > 0 and not seen.has(int(m.id)) and int(m.id) > _last_id(got): got.append(m)
	var to_end := not loaded or _at_end()
	messages = got + mine_on_way
	more = bool(r.more)
	loaded = true
	_render(to_end)
	_read_up_to_latest()

## Older messages, before the first one shown (scrolled to the top).
func load_older() -> void:
	if not loaded or not more or _loading or messages.is_empty(): return
	var first := 0
	for m in messages:
		if int(m.id) > 0:
			first = int(m.id)
			break
	var api: RefCounted = friends.dms_api() if friends != null else null
	if first == 0 or api == null or int(ticks_ms.call()) < _older_at: return
	_loading = true
	var r = await _history(api, first)
	_loading = false
	if not is_inside_tree(): return
	if r == null or r.get("age_gate") == true:
		_older_at = int(ticks_ms.call()) + 5000   # not read: not asked again at once (the list stays at the top)
		if r != null: toast.show_toast(RoomChat.AGE_REFUSED, ToastLayer.Severity.REFUSED)
		return
	if r.get("gone") == true:
		no_longer_friends()
		return
	var older: Array = []
	for m in r.messages:
		if int(m.id) < first: older.append(_message(int(m.id), bool(m.mine), str(m.text), int(m.at)))
	more = bool(r.more)
	var from_end := scroll.get_v_scroll_bar().max_value - scroll.scroll_vertical
	messages = older + messages
	_render()
	_hold_from_end.call_deferred(from_end)

## A history page (ParcelDmsApi.history). SEN-C-791: refused with AGE_GATE although this phone passed the age page (the
## server keeps none for the account, or its answer did not get there): this phone's answer sent first (age_synced), the
## page asked once more after a yes; still refused, the caller shows the age line, as a message refused on sending.
func _history(api: RefCounted, before := 0) -> Variant:
	var r = await api.history(handle, before)
	if not (r is Dictionary) or r.get("age_gate") != true or not AgeGate.passed(): return r
	var kept = await age_synced.call()
	if kept != true or not is_inside_tree(): return r
	return await api.history(handle, before)

func _hold_from_end(from_end: float) -> void:
	if not is_inside_tree(): return
	await get_tree().process_frame
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value - from_end)

static func _last_id(rows: Array) -> int:
	var n := 0
	for m in rows: n = maxi(n, int(m.id))
	return n

func _message(id: int, mine: bool, text: String, at: int) -> Dictionary:
	_key += 1
	return {"key": _key, "id": id, "mine": mine, "text": text, "at": at, "state": "sent", "nonce": ""}

func _read_up_to_latest() -> void:
	var last := 0
	for m in messages: if not m.mine: last = maxi(last, int(m.id))
	if friends != null and (last > 0 or friends.unread_of(handle) > 0): friends.mark_read(handle, last)

## A friend's message over the social connection: theirs at the end, marked read while this shows.
func _on_dm(m: Dictionary) -> void:
	if str(m.from) != handle: return
	for x in messages: if int(x.id) == int(m.id): return
	var at_end := _at_end()
	messages.append(_message(int(m.id), false, str(m.text), int(m.at)))
	_render(at_end)
	if friends.viewing == handle: friends.mark_read(handle, int(m.id))   # not counted unread while this is open

func _at_end() -> bool:
	var bar := scroll.get_v_scroll_bar()
	return bar.value >= bar.max_value - scroll.size.y - 24.0

## Rebuilds the rows (a chat page holds a page or two of messages); `to_end` scrolls to the latest.
func _render(to_end := false) -> void:
	if _menu.has("bubble"): close_menu()   # its bubble is built again; the `···` menu stays
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	_rows.clear()
	var now := int(now_ms.call())
	for i in messages.size():
		var m: Dictionary = messages[i]
		var prev: Dictionary = messages[i - 1] if i > 0 else {}
		var next: Dictionary = messages[i + 1] if i + 1 < messages.size() else {}
		if prev.is_empty() or day_of(int(prev.at)) != day_of(int(m.at)): list.add_child(_day_pill(int(m.at), now))
		var last_of_run: bool = next.is_empty() or bool(next.mine) != bool(m.mine) or day_of(int(next.at)) != day_of(int(m.at))
		var row := _row(m, last_of_run)
		_rows[int(m.key)] = row
		list.add_child(row)
	if to_end: _to_end.call_deferred()

func _to_end() -> void:
	if not is_inside_tree(): return
	await get_tree().process_frame
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)

## A `Today` / `Yesterday` / `Dec 3` capsule over a day's first message.
func _day_pill(at: int, now: int) -> Control:
	var box := CenterContainer.new()
	box.name = "Day_%d" % day_of(at)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_SURFACE_SUNKEN
	sb.set_corner_radius_all(9)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.anti_aliasing = true
	pill.add_theme_stylebox_override(&"panel", sb)
	var l := UiKit.label(day_text(at, now), UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_SECONDARY)
	l.name = "Text"
	pill.add_child(l)
	box.add_child(pill)
	return box

func _row(m: Dictionary, last_of_run: bool) -> Control:
	var mine := bool(m.mine)
	var failed := str(m.state) == "failed"
	var sending := str(m.state) == "sending"
	var col := VBoxContainer.new()
	col.name = "Message_%d" % int(m.key)
	col.add_theme_constant_override(&"separation", 4)
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_END if mine else BoxContainer.ALIGNMENT_BEGIN
	line.add_theme_constant_override(&"separation", 6)
	col.add_child(line)
	if failed:
		var dot := ChatDrawer.DangerDot.new()
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(dot)
	var bubble := PanelContainer.new()
	bubble.name = "Bubble"
	bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	bubble.add_theme_stylebox_override(&"panel", bubble_style(mine, false))
	var text := UiKit.label(str(m.text), UiTokens.STYLE_BODY_B14)
	text.name = "Text"
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ChatFont.fit(text, text.text)
	var natural := text.get_theme_font(&"font").get_string_size(text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, text.get_theme_font_size(&"font_size")).x
	text.custom_minimum_size.x = minf(ceilf(natural) + 1.0, BUBBLE_W - 24.0)
	bubble.add_child(text)
	if sending: bubble.modulate.a = 0.6
	line.add_child(bubble)
	var key := int(m.key)
	if failed:
		var note := UiKit.label(RoomChat.NOT_SENT, UiTokens.STYLE_C12_XB, UiTokens.COLOR_ACTION_DANGER)
		note.name = "NotSent"
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		col.add_child(note)
		bubble.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e): retry(key))
	elif sending:
		var clock := UiKit.icon(CLOCK_ICON, 12)
		clock.name = "Sending"
		clock.modulate = UiTokens.COLOR_TEXT_MUTED
		clock.size_flags_horizontal = Control.SIZE_SHRINK_END
		col.add_child(clock)
	elif last_of_run:
		var when := UiKit.label(RoomChat.clock_text(int(m.at)), UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_MUTED)
		when.name = "Time"
		when.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if mine else HORIZONTAL_ALIGNMENT_LEFT
		col.add_child(when)
	if not mine and int(m.id) > 0:
		bubble.gui_input.connect(func(e: InputEvent): _press_input(e, key, bubble))
	return col

## The room chat's bubble (room_chat_drawer.gd): theirs white with `elevation/e1`, the player's on `action/primaryTint`;
## radius 16, 6 by the tail; 8 / 12 in; outlined (2 `action/primary`) while its long-press menu is open.
static func bubble_style(mine: bool, picked: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_ACTION_PRIMARY_TINT if mine else UiTokens.COLOR_SURFACE_RAISED
	sb.set_corner_radius_all(ChatDrawer.BUBBLE_RADIUS)
	if mine: sb.corner_radius_bottom_right = ChatDrawer.TAIL_RADIUS
	else: sb.corner_radius_bottom_left = ChatDrawer.TAIL_RADIUS
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.anti_aliasing = true
	if not mine:
		sb.shadow_color = UiTokens.ELEVATION_E1_COLOR
		sb.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
	if picked:
		sb.border_color = UiPalette.primary()
		sb.set_border_width_all(2)
	return sb

func row(key: int) -> Control: return _rows.get(key)

## The local day a moment falls on (the phone's time zone).
static func day_of(unix_ms: int) -> int:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return floori((unix_ms / 1000.0 + bias) / 86400.0)

## A day's capsule: `Today`, `Yesterday` (ReportDrawer's), else `Dec 3`.
static func day_text(unix_ms: int, now_ms_: int) -> String:
	var d := day_of(unix_ms)
	var today := day_of(now_ms_)
	if d == today: return TODAY
	if d == today - 1: return ReportDrawer.YESTERDAY
	return ReportDrawer.time_text(unix_ms, now_ms_)

# ---------------------------------------------------------------- sending
## A message from the field: shown at once as sending; false when it could not go (the words stay in the field).
func send(text: String) -> bool:
	var t := text.strip_edges()
	if t == "" or gone or muted() or waiting_s() > 0: return false
	_key += 1
	var m := {"key": _key, "id": 0, "mine": true, "text": t, "at": int(now_ms.call()), "state": "sending", "nonce": ""}
	messages.append(m)
	_go(m)
	return true

## A message marked `Not sent` sent again (a tap on it): to the end, the same nonce.
func retry(key: int) -> void:
	for m in messages:
		if int(m.key) == key and m.state == "failed":
			messages.erase(m)
			messages.append(m)
			_go(m)
			return

func _go(m: Dictionary) -> void:
	if str(m.nonce) == "":
		_nonce += 1
		m.nonce = "c%d_%d" % [int(now_ms.call()), _nonce]
	m.state = "sending"
	_attempt += 1
	m.attempt = _attempt   # a retry keeps the nonce; its wait is its own
	if friends == null or not friends.send_dm(handle, str(m.text), str(m.nonce)): m.state = "failed"
	else: _expire(m, _attempt)
	_render(true)

## No answer within SEND_WAIT_S: not sent.
func _expire(m: Dictionary, attempt: int) -> void:
	if not is_inside_tree(): return
	await get_tree().create_timer(SEND_WAIT_S).timeout
	if int(m.get("attempt", 0)) == attempt and m.state == "sending" and messages.has(m):
		m.state = "failed"
		_render()

## The social connection dropped: whatever is on its way is not sent. Back (the app in front again, the network back):
## the latest page read again, for what came meanwhile.
func _on_connection(connected: bool) -> void:
	if connected:
		if gone: return
		if _loading: _reload = true
		else: load_latest()
		return
	var any := false
	for m in messages:
		if m.state == "sending":
			m.state = "failed"
			any = true
	if any: _render()

func _on_answer(r: Dictionary) -> void:
	var nonce := str(r.get("nonce", ""))
	var m: Dictionary = {}
	for x in messages:   # a message marked `Not sent` after SEND_WAIT_S is taken back when the answer comes late
		if x.mine and str(x.nonce) == nonce and nonce != "" and int(x.id) == 0: m = x
	if m.is_empty():
		if r.get("ok") == true and _taken.has(nonce): _bring_back(_taken[nonce], r)
		return
	if r.get("ok") == true:
		_keep_sent(m, r)
		if _shown(int(m.id), m): messages.erase(m)   # the latest page read meanwhile has it already
		_render(_at_end())
		return
	var code := str(r.get("code", ""))
	match code:
		"FILTERED", "EMPTY", "TOO_LONG":
			messages.erase(m)
			toast.show_toast(RoomChat.FILTERED, ToastLayer.Severity.REFUSED)
			keep_text(str(m.text))
		"TOO_FAST":
			messages.erase(m)
			var s := maxi(1, ceili(float(r.get("retry_after", 1))))
			send_ready_at = int(ticks_ms.call()) + s * 1000
			toast.show_toast(RoomChat.TOO_FAST % s, ToastLayer.Severity.REFUSED)
			keep_text(str(m.text))
		"MUTED":
			messages.erase(m)
			var until = r.get("until")
			muted_until = int(until) if (until is int or until is float) and float(until) > 0 else -1
			if friends != null and friends.has_method(&"note_muted"): friends.note_muted(muted_until)   # the room's bar too
			_refresh_field()
		"TERMS_REQUIRED":
			messages.erase(m)
			keep_text(str(m.text))
			_ask_terms_again()
		"AGE_GATE":
			messages.erase(m)
			keep_text(str(m.text))
			toast.show_toast(RoomChat.AGE_REFUSED, ToastLayer.Severity.REFUSED)
			if r.get("recipient") != true: age_refused.call()   # SEN-C-782: the friend's age, not this account's
		"NOT_FRIEND":
			messages.erase(m)
			if friends != null: friends.drop(handle)
			no_longer_friends()
		_:
			m.state = "failed"
	if not messages.has(m) and nonce != "": _taken[nonce] = {"m": m, "ready_at": send_ready_at}
	_render()

## The server kept `m` (its answer `r`): its id, its words as the server cleaned them, its time.
static func _keep_sent(m: Dictionary, r: Dictionary) -> void:
	m.id = int(r.get("id", 0))
	if r.get("text") is String: m.text = str(r.text)
	if r.get("at") is float or r.get("at") is int: m.at = int(r.at)
	m.state = "sent"

## A message other than `except` shown with this server id.
func _shown(id: int, except: Dictionary = {}) -> bool:
	if id <= 0: return false
	for x in messages: if not is_same(x, except) and int(x.id) == id: return true
	return false

## SEN-C-581: an `ok` after a refusal took the message away (`t`: {m, ready_at}): it was sent after all — back in its place
## as sent, its words out of the field (unless others were typed), the countdown that refusal started off.
func _bring_back(t: Dictionary, r: Dictionary) -> void:
	var m: Dictionary = t.m
	var typed := str(m.text)   # as the refusal put it back in the field
	_taken.erase(str(m.nonce))
	_keep_sent(m, r)
	if not _shown(int(m.id)):
		var at := messages.size()
		while at > 0 and (int(messages[at - 1].id) == 0 or int(messages[at - 1].id) > int(m.id)): at -= 1
		messages.insert(at, m)
	if field.text != "" and field.text.strip_edges() == typed.strip_edges():
		field.text = ""
		ChatFont.fit(field, "")   # the placeholder back in Nunito alone
		ChatDrawer.sync_ime(field)
	if send_ready_at == int(t.ready_at): send_ready_at = 0
	_refresh_send()
	_render(_at_end())

## TERMS_REQUIRED (the terms moved on): the card again over this page (C-526).
func _ask_terms_again() -> void:
	var terms: RefCounted = friends.chat_terms() if friends != null else null
	if terms == null: return
	terms.call("refused")
	terms.set("toast", toast)
	await terms.call("ensure", self)

# ---------------------------------------------------------------- the keyboard
func _process(_dt: float) -> void:
	var wait := waiting_s()
	if wait != _wait:
		_wait = wait
		_refresh_send()
	if muted_until != 0 and not gone and (not muted() or strip_label.text != muted_text()): _refresh_field()   # over, or its day changed
	var kb := keyboard_height() if field.has_focus() else 0.0
	if as_drawer: _place_drawer(drawer_top(kb))
	_place_bottom(maxf(safe_bottom, kb))
	if loaded and more and not _loading and scroll.scroll_vertical <= 4 and scroll.get_v_scroll_bar().max_value > scroll.size.y:
		load_older()

## The field stands on `bottom` (the gesture bar, or the keyboard's top); the messages end over it, the latest kept in view.
func _place_bottom(bottom: float) -> void:
	if is_equal_approx(bottom, _bottom): return
	var at_end := _bottom < 0.0 or _at_end()
	_bottom = bottom
	field_bar.offset_top = -(BAR_H + bottom)
	field_bar.offset_bottom = -bottom
	scroll.offset_bottom = -(BAR_H + bottom)
	toast.anchor_pill_foot(BAR_H + bottom + TOAST_GAP)   # SEN-C-582: the dark pill, on its line, over the field
	if at_end: _to_end.call_deferred()

func keyboard_height() -> float:
	if keyboard.is_valid(): return float(keyboard.call())
	if not is_inside_tree() or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): return 0.0
	var px := ChatDrawer.keyboard_px()   # Godot's figure, or the window's own inset when that reads 0 (V-2055)
	if px <= 0: return 0.0
	return float(px) * get_viewport_rect().size.y / maxf(1.0, float(DisplayServer.window_get_size().y))

# ---------------------------------------------------------------- `···` (3G) and the long press (3G / 5A)
func open_more() -> void:
	_open_menu([{"id": "remove", "text": REMOVE_FRIEND}, {"id": "block", "text": BLOCK}, {"id": "report", "text": REPORT}],
		more_key, _more_picked, false, true)
	more_key.set("open", true)

func _more_picked(id: String) -> void:
	match id:
		"remove": confirm_remove()
		"block": confirm_block()
		_: start_report()

func _press_input(e: InputEvent, key: int, bubble: Control) -> void:
	if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
		if e.pressed:
			_press = {"key": key, "at": e.position, "ms": int(ticks_ms.call())}
			_hold(key, bubble, int(_press.ms))
		else: _press = {}
	elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and not _press.is_empty():
		if (e.position - (_press.at as Vector2)).length() > PRESS_SLOP: _press = {}

func _hold(key: int, bubble: Control, ms: int) -> void:
	await get_tree().create_timer(LONG_PRESS_MS / 1000.0).timeout
	if _press.is_empty() or int(_press.key) != key or int(_press.ms) != ms or not is_instance_valid(bubble): return
	_press = {}
	open_line_menu(key)

## A long press on one of theirs: it is outlined and a menu with `Report` only opens beside it.
func open_line_menu(key: int) -> void:
	var r := row(key)
	var bubble: Control = r.find_child("Bubble", true, false) if r != null else null
	if bubble == null: return
	var id := 0
	for m in messages: if int(m.key) == key: id = int(m.id)
	_open_menu([{"id": "report", "text": REPORT}], bubble, func(_id: String): start_report(id), true)
	bubble.add_theme_stylebox_override(&"panel", bubble_style(false, true))
	_menu["bubble"] = bubble

## `scrim` (SEN-C-582, `···`): the page under the menu dimmed (`scrim/drawer`); a tap there closes it, as without.
func _open_menu(rows: Array, at: Control, picked: Callable, beside := false, scrim := false) -> void:
	close_menu()
	var holder := ColorRect.new()
	holder.name = "MenuHolder"
	holder.color = UiTokens.COLOR_SCRIM_DRAWER if scrim else Color.TRANSPARENT
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.gui_input.connect(func(e: InputEvent): if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: close_menu())
	add_child(holder)
	var menu: Control = FriendUi.Menu.new(rows)
	holder.add_child(menu)
	menu.connect(&"picked", func(id: String):
		close_menu()
		picked.call(id))
	_menu = {"holder": holder, "menu": menu}
	var s := menu.get_combined_minimum_size()
	var inv := get_global_transform_with_canvas().affine_inverse()
	var r := Rect2(inv * at.get_global_rect().position, at.size)
	var x := r.end.x + 8.0 if beside else r.end.x - s.x
	var y := r.position.y if beside else r.end.y
	x = clampf(x, UiTokens.SPACE_PAGE, maxf(UiTokens.SPACE_PAGE, size.x - UiTokens.SPACE_PAGE - s.x))
	if y + s.y > size.y - _bottom - BAR_H: y = maxf(safe_top, r.position.y - s.y)
	menu.position = Vector2(x, y)
	menu.size = s

func menu_node() -> Control: return _menu.get("menu") if not _menu.is_empty() else null

func close_menu() -> void:
	if _menu.is_empty(): return
	if is_instance_valid(_menu.get("bubble")): (_menu.bubble as Control).add_theme_stylebox_override(&"panel", bubble_style(false, false))
	if is_instance_valid(_menu.holder): (_menu.holder as Node).queue_free()
	_menu = {}
	if more_key != null: more_key.set("open", false)

# ---------------------------------------------------------------- Remove friend (5B / 5C) and Block (5D)
func confirm_remove() -> void:
	_ask(REMOVE_TITLE, "", REMOVE, _remove)

func confirm_block() -> void:
	_ask(BLOCK_TITLE, BLOCK_BODY, BLOCK, _block)

## The confirm card (SEN-C-327 2B, as the room's Block): `title` with the name, `body` ("" none), the red key and Cancel;
## Cancel and the scrim go back to the chat.
func _ask(title_: String, body: String, key: String, act: Callable) -> void:
	if _busy: return
	var c: Control = Confirm.new()
	c.name = "Confirm"
	c.theme = UiKit.theme()
	var body_label := c.card.find_child("Body", true, false) as Label
	if body == "": body_label.hide()
	else: body_label.text = body
	c.move.label = key
	c.move.kind = UiCommandButton.Kind.DESTRUCTIVE
	c.move.sends = true
	c.cancelled.connect(func(): if not _busy: stack.close_card())
	c.move_pressed.connect(func(): act.call(c))
	stack.open_card(c, {"scrim": 0.0, "scrim_closes": false})
	_confirm = c
	var title := c.card.find_child("Title", true, false) as Label
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	ChatFont.fit_name(title, who)   # C-888: before it is measured
	title.text = P0Names.title(title_, who, title.get_theme_font(&"font"), title.get_theme_font_size(&"font_size"), _CONFIRM_TITLE_W)

func confirm_card() -> Control: return _confirm if is_instance_valid(_confirm) and stack.card() == _confirm else null

func _remove(c: Control) -> void:
	if _busy or friends == null: return
	_busy = true
	c.move.phase = CommandLifecycle.State.PENDING
	var ok: bool = await friends.remove(handle, true)
	_busy = false
	if not is_inside_tree(): return
	if is_instance_valid(c) and stack.card() == c: stack.close_card()
	if ok: _leave(REMOVED % who)
	else: toast.show_toast(FAILED, ToastLayer.Severity.ERROR)

func _block(c: Control) -> void:
	if _busy or friends == null: return
	_busy = true
	c.move.phase = CommandLifecycle.State.PENDING
	var api: RefCounted = friends.dms_api()
	var said: String = await api.block(handle) if api != null else "failed"
	_busy = false
	if not is_inside_tree(): return
	if is_instance_valid(c) and stack.card() == c: stack.close_card()
	if said == "blocked":
		friends.drop(handle)
		blocked.emit(handle)
		_leave(BLOCKED % who)
		return
	if said == "gone": no_longer_friends()
	toast.show_toast(FAILED, ToastLayer.Severity.ERROR)

## Done here (removed, blocked): the page goes and `line` shows where it was opened (5C).
func _leave(line: String) -> void:
	if friends != null: friends.pop_sink(toast)
	closed.emit()
	if friends != null: friends.say(line, ToastLayer.Severity.SUCCESS)

# ---------------------------------------------------------------- Report (5A)
## The report drawer: their latest messages under `Attach messages` (`id` ticked: the long-pressed one).
func start_report(id := 0) -> void:
	if _busy: return
	var theirs := messages.filter(func(m): return not m.mine and int(m.id) > 0)
	theirs = theirs.slice(maxi(0, theirs.size() - ATTACHABLE))
	var lines: Array = []
	for m in theirs: lines.append({"msg": int(m.id), "text": str(m.text), "at": int(m.at), "on": int(m.id) == id and id > 0})
	lines.reverse()   # the latest first
	var d: UiDrawer = ReportDrawer.new(who, lines, true)
	d.theme = UiKit.theme()
	d.safe_bottom = safe_bottom
	d.close_requested.connect(func(): if not _busy: stack.close_drawer())
	d.connect(&"submitted", func(reason: String): _report(reason, d))
	stack.open_drawer(d)
	_reporting = d

func report_drawer() -> Control: return _reporting if is_instance_valid(_reporting) and stack.drawer() == _reporting else null

func _report(reason: String, d: Control) -> void:
	if _busy or friends == null: return
	var api: RefCounted = friends.dms_api()
	if api == null:
		toast.show_toast(FAILED, ToastLayer.Severity.ERROR)
		return
	_busy = true
	d.call("set_pending", true)
	var said: String = await api.report(handle, reason, d.call("attached"))
	_busy = false
	if not is_inside_tree(): return
	if is_instance_valid(d): d.call("set_pending", false)
	match said:
		"failed":
			toast.show_toast(FAILED, ToastLayer.Severity.ERROR)   # the drawer stays, its reason chosen
			return
		"limit":
			_close_report(d)
			toast.show_toast(REPORT_LIMIT, ToastLayer.Severity.ERROR)
		"gone":
			_close_report(d)
			no_longer_friends()
			toast.show_toast(FAILED, ToastLayer.Severity.ERROR)
		_:
			_close_report(d)
			toast.show_toast(REPORT_SENT if said == "sent" else REPORT_ALREADY,
				ToastLayer.Severity.SUCCESS if said == "sent" else ToastLayer.Severity.INFO)

func _close_report(d: Control) -> void:
	if is_instance_valid(d) and stack.drawer() == d: stack.close_drawer()

func _on_layer_closed(_layer: int, content: Control) -> void:
	if content == _confirm: _confirm = null
	if content == _reporting: _reporting = null

## ‹ without its round (the design's top bar: a plain chevron, 44 to tap).
class _BackKey extends Button:
	func _init() -> void:
		name = "Back"
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		UiMotion.press_feedback(self)
	func _draw() -> void:
		var c := size * 0.5
		draw_polyline(PackedVector2Array([c + Vector2(3, -7), c + Vector2(-4, 0), c + Vector2(3, 7)]), UiTokens.COLOR_TEXT,
			UiTokens.STROKE_DEFAULT * 2.0, true)
