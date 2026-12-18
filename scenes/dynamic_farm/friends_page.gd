extends Control
## C-524: the dynamic farm's Friends page (SOC-1 brought forward; the owner's SEN-Q-835 R1; SEN-C-515 D-1388 figures 1C,
## 1D, 1E and 5B / 5C). Full screen on `surface/paper`: the page header (‹ and `Friends`, as Settings' pages), then the
## two-way switch `Friends` / `Requests` (40 high on `surface/sunken`, the chosen one white with `elevation/e1`; each
## with its unread capsule — Requests the requests received, Friends the unread messages SEN-C-525 brings), then the
## list under it:
## - Friends: a 64 high row each — the face (44; the online dot only when the server says, SEN-C-523), the name (14
##   ExtraBold) and under it the latest message either way (SEN-C-582, 1C: 12 Bold `text/muted`, `text/primary` while
##   unread; one line, cut with …), at the right its time (`type/micro`: `14:02` today, `Yesterday`, else `Dec 3`, as the
##   report drawer's) over their unread messages' capsule (C-525). The latest chat first; friends never chatted with
##   after, in the server's order. A tap opens the chat with them
##   (chat_page.gd, over this page; C-525 moved `Remove friend` into the chat's `···`, 3G); a friend removed or blocked
##   folds away (160). None: `No friends yet`.
## - Requests: `Received` (each `Accept` — compact primary — and `Decline`), then `Sent` (a grey `Requested` and
##   `Cancel`); a group with nobody is left out, both empty: `No requests`. A key sends at once and shows `…` until
##   the answer; a row that goes folds away (160).
## Everything comes from ParcelFriends (the server's lists, read again as the page opens); its lines show on this page's
## toast while it is on top. ‹, Back and leaving close it (`closed`), dropping any chat over it.
## C-561 (V-1943; D-1388 5C and README §2 “Toast”): the toast is the dark pill at the page's foot, its bottom edge TOAST_FOOT
## over the safe bottom, so it never covers the `Friends` / `Requests` switch or takes its taps.
## SEN-C-542 (SEN-C-540 D-1453 figures 1, 2 and 5; the owner's SEN-Q-871 V1, LOCK-30): the voice team (ParcelVoiceTeam).
## - In a team: the team zone (voice_team_ui.gd TeamZone) under the header, the switch and the list 158 lower; a tap on
##   a teammate's face opens their menu — `Mute` / `Unmute` (this phone), `Remove from team` (the leader), `Block`,
##   `Report` (1D) — Block asks first (5G, the team's line added), Report opens the drawer with `Offensive voice chat`
##   and nothing chosen (5E / 5F).
## - An online friend's row ends with the invite icon (1A, 2A, 2D) while the player may invite (not in a team, or its
##   leader); the right margin there 12.
## - An invitation's card shows under the header here (2F, y 88); a refused microphone's explanation over the page (5D).

signal closed

const FriendUi := preload("res://scenes/dynamic_farm/friend_ui.gd")
const ChatPage := preload("res://scenes/dynamic_farm/chat_page.gd")
const ReportDrawer := preload("res://scenes/dynamic_farm/report_drawer.gd")
const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
const VoiceTeam := preload("res://modules/dynamic_farm/parcel_voice_team.gd")
const P0Names := preload("res://modules/p0/p0_names.gd")

const TITLE := "Friends"
const TABS := ["Friends", "Requests"]
const RECEIVED := "Received"
const SENT := "Sent"
const REQUESTED := "Requested"
const NO_FRIENDS := "No friends yet"
const NO_REQUESTS := "No requests"
const ROW_H := 64.0
const FACE := 44.0
const TAB_H := 40.0
const _TAB_GAP := 8.0
const _FOLD_MS := 160
## The toast pill's foot over the page's safe bottom (5C: 744 of 780, 36 over the foot).
const TOAST_FOOT := 36.0

var friends: Node
var safe_top := 0.0
var safe_bottom := 0.0
var header: UiPageHeader
var tabs: Control
var list: VBoxContainer
var scroll: TouchScrollContainer
var toast: ToastLayer
var tab := 0
var _rows := {}        # key ("f:", "i:", "o:" + handle; "h:…", "e:…") → its node, as shown
var _pressed := {}     # handle → the key pressed ("accept", "decline", "cancel")
## C-525: the chat open over this page (chat_page.gd), and a chat being opened (the terms asked first).
var chat: Control
var _opening := false
## SEN-C-542: the voice team (ParcelVoiceTeam; tests hand in theirs), its zone, the member menu, the drawers' stack.
var team: Node
var zone: Control
var stack: ModalStack
var _menu: Control
var _tabs_top := 0.0
var _zone_on := false
var _busy := false
var _card: Control
## SEN-C-582: the device clock (unix ms) the rows' times are told by; tests set their own.
var now_ms := func() -> int: return int(Time.get_unix_time_from_system() * 1000.0)

func _init(friends_: Node = null, safe_top_ := 0.0, safe_bottom_ := 0.0, tab_ := 0, team_: Node = null) -> void:
	friends = friends_
	team = team_
	safe_top = safe_top_
	safe_bottom = safe_bottom_
	tab = tab_
	name = "FriendsPage"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = UiTokens.COLOR_SURFACE_PAPER
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	header = UiPageHeader.new(TITLE)
	header.name = "Header"
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = P0SettingsPage._HEADER_X
	header.offset_right = -P0SettingsPage._HEADER_X
	header.offset_top = P0SettingsPage._HEADER_Y + safe_top
	header.offset_bottom = header.offset_top + P0SettingsPage._HEADER_H
	header.back_pressed.connect(back)
	add_child(header)
	var tabs_top := P0SettingsPage.header_bottom(safe_top) + _TAB_GAP
	_tabs_top = tabs_top
	tabs = _Tabs.new(TABS)
	tabs.set_anchors_preset(Control.PRESET_TOP_WIDE)
	tabs.offset_left = UiTokens.SPACE_PAGE
	tabs.offset_right = -UiTokens.SPACE_PAGE
	tabs.offset_top = tabs_top
	tabs.offset_bottom = tabs_top + TAB_H
	tabs.connect(&"changed", show_tab)
	add_child(tabs)
	scroll = TouchScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.offset_top = tabs_top + TAB_H + _TAB_GAP
	scroll.offset_bottom = -safe_bottom
	add_child(scroll)
	list = VBoxContainer.new()
	list.name = "List"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 0)
	scroll.add_child(list)
	toast = ToastLayer.new()
	add_child(toast)
	toast.anchor_pill_foot(safe_bottom + TOAST_FOOT)
	stack = ModalStack.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(stack)

func _ready() -> void:
	tabs.call("select", tab)
	if team == null and friends != null and friends.get_parent() != null:
		team = load("res://modules/dynamic_farm/parcel_voice_team.gd").service()
	if team != null:
		zone = VoiceUi.TeamZone.new(team)
		zone.set_anchors_preset(Control.PRESET_TOP_WIDE)
		zone.offset_left = UiTokens.SPACE_PAGE
		zone.offset_right = -UiTokens.SPACE_PAGE
		zone.offset_top = _tabs_top
		zone.offset_bottom = _tabs_top + VoiceUi.ZONE_H
		zone.visible = false
		zone.connect(&"member_pressed", open_member_menu)
		add_child(zone)
		move_child(zone, tabs.get_index())
		team.changed.connect(_render)
		team.explain_microphone.connect(explain_microphone)
		team.push_host(self, func() -> float: return P0SettingsPage.header_bottom(safe_top))
		team.refresh()
	if friends != null:
		friends.changed.connect(_render)
		friends.push_sink(toast)
		friends.refresh()
	_render()

func _exit_tree() -> void:
	if friends != null: friends.pop_sink(toast)
	if team != null: team.pop_host(self)

## ‹ / Android Back: the chat over it first (its own menu, drawer or card first), then the page.
func back() -> void:
	if is_instance_valid(chat):
		chat.call("back")
		return
	if is_instance_valid(_menu):
		close_menu()
		return
	if is_instance_valid(_card):
		_card.queue_free()
		return
	if stack.has_card() or stack.drawer() != null:
		if not _busy: stack.close_drawer()
		return
	closed.emit()

func show_tab(i: int) -> void:
	if i == tab and list.get_child_count() > 0: return
	tab = clampi(i, 0, TABS.size() - 1)
	tabs.call("select", tab)
	for k in _rows: if is_instance_valid(_rows[k]): _rows[k].queue_free()
	_rows.clear()
	for c in list.get_children():
		list.remove_child(c)
		c.queue_free()
	scroll.scroll_vertical = 0
	_render()

# ---------------------------------------------------------------- the lists
func _render() -> void:
	if friends == null: return
	_place_zone()
	tabs.call("set_count", 1, friends.incoming.size())
	tabs.call("set_count", 0, friends.messages_unread())
	var want: Array = []   # [key, make: Callable, signature]
	if tab == 0:
		var now := int(now_ms.call())
		for r in by_latest(friends.friends):
			var last: Dictionary = friends.last_of(r.handle)
			var when := ReportDrawer.time_text(int(last.at), now) if not last.is_empty() else ""
			want.append(["f:" + r.handle, _friend_row.bind(r, when),
				[r.name, friends.online_of(r.handle), friends.unread_of(r.handle), last.get("id", 0), when, invite_state(r.handle)]])
		if want.is_empty() and friends.read: want.append(["e:friends", _empty.bind(NO_FRIENDS), []])
	else:
		if not friends.incoming.is_empty(): want.append(["h:received", _group.bind(RECEIVED), []])
		for r in friends.incoming:
			want.append(["i:" + r.handle, _incoming_row.bind(r), [r.name, friends.pending(r.handle), _pressed.get(r.handle, "")]])
		if not friends.outgoing.is_empty(): want.append(["h:sent", _group.bind(SENT), []])
		for r in friends.outgoing:
			want.append(["o:" + r.handle, _outgoing_row.bind(r), [r.name, friends.pending(r.handle)]])
		if want.is_empty() and friends.read: want.append(["e:requests", _empty.bind(NO_REQUESTS), []])
	var keep := {}
	for w in want: keep[w[0]] = true
	for k in _rows.keys():
		if not keep.has(k):
			_fold(_rows[k])
			_rows.erase(k)
	var i := 0
	for w in want:
		var node: Control = _rows.get(w[0])
		if node != null and node.get_meta(&"signature", []) != w[2]:
			var fresh: Control = w[1].call()
			list.add_child(fresh)
			list.move_child(fresh, node.get_index())
			list.remove_child(node)
			node.queue_free()
			node = fresh
		elif node == null:
			node = w[1].call()
			list.add_child(node)
		node.set_meta(&"signature", w[2])
		node.name = w[0].replace(":", "_")
		_rows[w[0]] = node
		list.move_child(node, i)
		i += 1
	for h in _pressed.keys(): if not friends.pending(h): _pressed.erase(h)

## A row that goes: it folds to nothing and fades (160), then leaves.
func _fold(node: Control) -> void:
	if not is_instance_valid(node): return
	node.set_meta(&"folding", true)
	node.name = "Folding_%d" % node.get_instance_id()
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.clip_contents = true
	if UiMotion.reduced or not is_inside_tree():
		node.queue_free()
		return
	node.custom_minimum_size.y = node.size.y
	var tw := UiMotion.tween(node, UiTokens.MOTION_EASING_EXIT)
	tw.tween_property(node, "custom_minimum_size:y", 0.0, UiMotion.secs(_FOLD_MS))
	tw.parallel().tween_property(node, "modulate:a", 0.0, UiMotion.secs(_FOLD_MS))
	tw.tween_callback(node.queue_free)

## The rows shown now (not folding away), in order: their keys.
func shown() -> Array:
	return list.get_children().filter(func(c): return not c.has_meta(&"folding")).map(func(c): return str(c.name))

func _base_row(r: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = ROW_H
	row.add_theme_constant_override(&"separation", UiTokens.SPACE_S5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var face: Control = FriendUi.Face.new(FACE, str(r.handle), friends.online_of(str(r.handle)))
	row.add_child(face)
	var name_l := UiKit.label(friends.shown_name(r), UiTokens.STYLE_BODY_XB14)
	name_l.name = "Name"
	ChatPage.ChatFont.fit_name(name_l, name_l.text)   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_l.clip_text = true
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name_l)
	return row

## A row's frame: 16 in, a 1 px line under it.
func _framed(content: Control, tappable := false) -> Control:
	var box: Control = _Lined.new() if not tappable else _LinedButton.new()
	box.custom_minimum_size.y = ROW_H
	box.mouse_filter = Control.MOUSE_FILTER_STOP if tappable else Control.MOUSE_FILTER_PASS
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = UiTokens.SPACE_PAGE
	content.offset_right = -UiTokens.SPACE_PAGE
	box.add_child(content)
	return box

## SEN-C-582: the friends, the latest chat first (by its time, then its id); those never chatted with after, as listed.
func by_latest(rows: Array) -> Array:
	var talked: Array = []
	var others: Array = []
	for r in rows: (talked if not friends.last_of(str(r.handle)).is_empty() else others).append(r)
	talked.sort_custom(func(a, b):
		var x: Dictionary = friends.last_of(str(a.handle))
		var y: Dictionary = friends.last_of(str(b.handle))
		return int(x.at) > int(y.at) if int(x.at) != int(y.at) else int(x.id) > int(y.id))
	return talked + others

func _friend_row(r: Dictionary, when := "") -> Control:
	var row := _base_row(r)
	var handle := str(r.handle)
	var unread_n: int = friends.unread_of(handle)
	var last: Dictionary = friends.last_of(handle)
	if not last.is_empty():
		# the name over the latest message (1C): both in the middle column, the row's height unchanged
		var name_l: Label = row.get_node(^"Name")
		var col := VBoxContainer.new()
		col.name = "Middle"
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override(&"separation", 2)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.remove_child(name_l)
		col.add_child(name_l)
		var said := str(last.text).replace("\n", " ")
		var line := UiKit.label(said, UiTokens.STYLE_CAPTION_B12)
		line.name = "Last"
		# set either way: UiKit.label leaves `text/primary` (the same value as COLOR_TEXT) to the theme's own colour
		line.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_PRIMARY if unread_n > 0 else UiTokens.COLOR_TEXT_MUTED)
		line.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		line.clip_text = true
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ChatPage.ChatFont.fit(line, said)   # a friend's Chinese words: Nunito with Noto Sans SC behind it (C-525)
		col.add_child(line)
		row.add_child(col)
		row.move_child(col, 1)
	var side := VBoxContainer.new()
	side.name = "Side"
	side.alignment = BoxContainer.ALIGNMENT_CENTER
	side.add_theme_constant_override(&"separation", 4)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if when != "":
		var time_l := UiKit.label(when, UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_MUTED)
		time_l.name = "Time"
		time_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		time_l.size_flags_horizontal = Control.SIZE_SHRINK_END
		side.add_child(time_l)
	var unread: Control = FriendUi.Count.new(unread_n)
	unread.name = "Unread"
	unread.size_flags_horizontal = Control.SIZE_SHRINK_END
	side.add_child(unread)
	row.add_child(side)
	var state := invite_state(handle)
	if state != "":   # SEN-C-542 (1A, 2A, 2D): the last key, the right margin 12
		var icon := VoiceUi.InviteIcon.new(state)
		icon.pressed.connect(func(): if team != null: team.invite(handle))
		row.add_child(icon)
	var box: Control = _framed(row, true)
	if state != "": (row as Control).offset_right = -12.0
	box.connect(&"pressed", func(): open_chat(handle))
	return box

func _incoming_row(r: Dictionary) -> Control:
	var row := _base_row(r)
	var handle := str(r.handle)
	var busy: bool = friends.pending(handle)
	var accept := UiCommandButton.new("Accept", UiCommandButton.Kind.PRIMARY, true)
	accept.name = "Accept"
	accept.fit_text = true
	accept.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	accept.sends = true
	if busy and _pressed.get(handle, "") == "accept": accept.phase = CommandLifecycle.State.PENDING
	accept.disabled = busy
	accept.activated.connect(func(): _do("accept", handle))
	row.add_child(accept)
	row.add_child(_text_key("Decline", handle, "decline", busy))
	return _framed(row)

func _outgoing_row(r: Dictionary) -> Control:
	var row := _base_row(r)
	var handle := str(r.handle)
	var busy: bool = friends.pending(handle)
	var asked := UiKit.label(REQUESTED, UiTokens.STYLE_C13_XB, UiTokens.COLOR_ACTION_DISABLED_INK)
	asked.name = "Requested"
	asked.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(asked)
	row.add_child(_text_key("Cancel", handle, "cancel", busy))
	return _framed(row)

## A text key (13 ExtraBold, 44 to tap); on its way it shows `…` at the same width.
func _text_key(text: String, handle: String, action: String, busy: bool) -> UiNavButton:
	var k := UiNavButton.new(text, true)
	k.name = text
	k.chevron = false
	k.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	k.disabled = busy
	if busy and _pressed.get(handle, "") == action:
		k.custom_minimum_size.x = k.get_combined_minimum_size().x
		k.label = "…"
	k.pressed.connect(func(): _do(action, handle))
	return k

func _group(title: String) -> Control:
	var l := UiKit.label(title, UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_TEXT_MUTED)
	l.custom_minimum_size.y = 36.0
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	var m := MarginContainer.new()
	m.add_theme_constant_override(&"margin_left", UiTokens.SPACE_PAGE)
	m.add_theme_constant_override(&"margin_right", UiTokens.SPACE_PAGE)
	m.add_theme_constant_override(&"margin_bottom", 4)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(l)
	return m

func _empty(text: String) -> Control:
	var l := UiKit.label(text, UiTokens.STYLE_BODY_XB14, UiTokens.COLOR_SECONDARY)
	l.name = "Empty"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size.y = 48.0
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l

func _do(action: String, handle: String) -> void:
	if friends == null or friends.pending(handle): return
	_pressed[handle] = action
	match action:
		"accept": friends.accept(handle)
		"decline": friends.decline(handle)
		"cancel": friends.cancel(handle)
	_render()

# ---------------------------------------------------------------- the chat (C-525)
## The chat with a friend over this page: after the age page and the terms (ChatPage.open_over; nothing when held back).
func open_chat(handle: String) -> void:
	if friends == null or _opening or is_instance_valid(chat): return
	_opening = true
	var page: Control = await ChatPage.open_over(self, friends, handle, safe_top, safe_bottom, toast)
	_opening = false
	if page == null: return
	if not is_inside_tree():
		page.queue_free()
		return
	chat = page
	page.connect(&"closed", func():
		if chat == page: chat = null
		page.queue_free())

# ---------------------------------------------------------------- SEN-C-542: the voice team
## A friend row's invite icon state ("" none): ParcelVoiceTeam.invite_state.
func invite_state(handle: String) -> String:
	return str(team.invite_state(handle)) if team != null else ""

## The team zone shows while in a team; the switch and the list move under it (ZONE_SHIFT).
func _place_zone() -> void:
	var on: bool = team != null and zone != null and team.shows() and team.in_team()
	if zone != null: zone.visible = on
	if on == _zone_on: return
	_zone_on = on
	var shift := VoiceUi.ZONE_SHIFT if on else 0.0
	tabs.offset_top = _tabs_top + shift
	tabs.offset_bottom = _tabs_top + shift + TAB_H
	scroll.offset_top = _tabs_top + shift + TAB_H + _TAB_GAP
	if not on:
		close_menu()
		if stack.drawer() != null or stack.has_card(): stack.close_drawer()

## 1D: a teammate's face pressed: their menu under it.
func open_member_menu(handle: String, at: Control) -> void:
	if team == null or _busy: return
	close_menu()
	var muted: bool = team.is_muted(handle)
	var rows: Array = [{"id": "unmute" if muted else "mute", "text": VoiceUi.UNMUTE if muted else VoiceUi.MUTE,
		"icon": VoiceUi.VOLUME if muted else VoiceUi.VOLUME_X}]
	if team.is_leader(): rows.append({"id": "remove_member", "text": VoiceUi.REMOVE, "icon": VoiceUi.USER_MINUS})
	rows.append({"id": "block", "text": VoiceUi.BLOCK, "icon": VoiceUi.BAN})
	rows.append({"id": "report", "text": VoiceUi.REPORT, "icon": VoiceUi.FLAG})
	var holder := Control.new()
	holder.name = "MemberMenu"
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.gui_input.connect(func(e: InputEvent): if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: close_menu())
	var shade := ColorRect.new()
	shade.color = UiTokens.COLOR_SCRIM_DRAWER
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(shade)
	add_child(holder)
	var menu: Control = FriendUi.Menu.new(rows, friends.shown_name(team.member_row(handle)))
	holder.add_child(menu)
	menu.connect(&"picked", func(id: String):
		close_menu()
		_member_picked(id, handle))
	var s := menu.get_combined_minimum_size()
	var r := Rect2((get_global_transform_with_canvas().affine_inverse() * at.get_global_rect().position), at.size)
	menu.position = Vector2(clampf(r.position.x, UiTokens.SPACE_PAGE, maxf(UiTokens.SPACE_PAGE, size.x - UiTokens.SPACE_PAGE - s.x)), r.end.y + 4.0)
	menu.size = s
	_menu = holder
	if at.get("selected") != null:
		at.set("selected", true)
		holder.tree_exiting.connect(func(): if is_instance_valid(at): at.set("selected", false))

func member_menu() -> Control: return _menu.get_child(1) if is_instance_valid(_menu) else null

func close_menu() -> void:
	if is_instance_valid(_menu): _menu.queue_free()
	_menu = null

func _member_picked(id: String, handle: String) -> void:
	match id:
		"mute": team.set_muted(handle, true)
		"unmute": team.set_muted(handle, false)
		"remove_member": team.kick(handle)
		"block": confirm_block(handle)
		"report": start_report(handle)

## 5G: `Block <name>?`, C-515's lines and the team's (`You'll leave this voice team.` / `They'll be removed from your
## team.`); Block blocks (and splits the team), Cancel goes back.
func confirm_block(handle: String) -> void:
	var who: String = friends.shown_name(team.member_row(handle))
	var body := ChatPage.BLOCK_BODY + "\n" + (VoiceUi.BLOCK_REMOVES if team.is_leader() else VoiceUi.BLOCK_LEAVES)
	var c := VoiceUi.Confirm.new(L10n.format_text("Block %s?", who), body, VoiceUi.BLOCK, true)
	c.yes.connect(func():
		if _busy: return
		_busy = true
		c.key.phase = CommandLifecycle.State.PENDING
		await team.block(handle)
		_busy = false
		if is_instance_valid(c) and stack.card() == c: stack.close_card())
	c.no.connect(func(): if not _busy: stack.close_card())
	stack.open_card(c, {"scrim": 0.0, "scrim_closes": false})

func block_card() -> Control: return stack.card() if stack.has_card() else null

## 5E / 5F: the report drawer with the voice reasons, none chosen; sent, it closes and says so.
func start_report(handle: String) -> void:
	var who: String = friends.shown_name(team.member_row(handle))
	var d: UiDrawer = ReportDrawer.new(who, [], false, true)
	d.theme = UiKit.theme()
	d.safe_bottom = safe_bottom
	d.close_requested.connect(func(): if not _busy: stack.close_drawer())
	d.connect(&"submitted", func(reason: String): _report(handle, reason, d))
	stack.open_drawer(d)

func report_drawer() -> Control: return stack.drawer()

func _report(handle: String, reason: String, d: Control) -> void:
	if _busy: return
	_busy = true
	d.call("set_pending", true)
	var said: String = await team.report(handle, reason)
	_busy = false
	if not is_inside_tree(): return
	if is_instance_valid(d): d.call("set_pending", false)
	if said == "failed":
		toast.show_toast(VoiceTeam.FAILED, ToastLayer.Severity.ERROR)   # the drawer stays, its reason chosen
		return
	if is_instance_valid(d) and stack.drawer() == d: stack.close_drawer()
	match said:
		"limit": toast.show_toast(VoiceTeam.REPORT_LIMIT, ToastLayer.Severity.ERROR)
		"sent": toast.show_toast(VoiceTeam.REPORT_SENT, ToastLayer.Severity.SUCCESS)
		_: toast.show_toast(VoiceTeam.REPORT_ALREADY, ToastLayer.Severity.INFO)

## 5D: Mic on after the system refused the microphone: why, and the way to Settings.
func explain_microphone() -> void:
	if not is_visible_in_tree() or is_instance_valid(_card): return
	_card = VoiceUi.mic_card(team)
	add_child(_card)

func mic_card() -> Control: return _card if is_instance_valid(_card) else null

# ---------------------------------------------------------------- pieces
## A row with a 1 px line along its foot.
class _Lined extends Control:
	func _init() -> void: resized.connect(queue_redraw)
	func _draw() -> void: draw_rect(Rect2(0, size.y - 1.0, size.x, 1.0), UiTokens.COLOR_BORDER)

class _LinedButton extends Button:
	func _init() -> void:
		flat = true
		focus_mode = Control.FOCUS_NONE
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		resized.connect(queue_redraw)
	func _draw() -> void:
		if is_pressed() or button_pressed: draw_rect(Rect2(Vector2.ZERO, size), UiTokens.COLOR_SURFACE_SUNKEN)
		draw_rect(Rect2(0, size.y - 1.0, size.x, 1.0), UiTokens.COLOR_BORDER)

## The page's two-way switch: 40 high on `surface/sunken` (radius 20, 3 in), the chosen half white with
## `elevation/e1`; each half its title (13 ExtraBold; the other `text/secondary`) and its unread capsule.
class _Tabs extends PanelContainer:
	signal changed(index: int)
	var _halves: Array = []
	var _counts: Array = []
	var selected := 0
	func _init(titles: Array) -> void:
		name = "Tabs"
		add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_SUNKEN, 20.0).with_margins(3, 3, 3, 3))
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 0)
		add_child(row)
		for i in titles.size():
			var b := Button.new()
			b.name = str(titles[i])
			b.focus_mode = Control.FOCUS_NONE
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size.y = 34.0
			var inner := HBoxContainer.new()
			inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.alignment = BoxContainer.ALIGNMENT_CENTER
			inner.add_theme_constant_override(&"separation", 6)
			inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var t := UiKit.label(str(titles[i]), UiTokens.STYLE_C13_XB)
			t.name = "Title"
			t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			inner.add_child(t)
			var n: Control = FriendUi.Count.new(0)
			inner.add_child(n)
			b.add_child(inner)
			var at := i
			b.pressed.connect(func(): if at != selected: changed.emit(at))
			row.add_child(b)
			_halves.append(b)
			_counts.append(n)
		select(0)
	func select(i: int) -> void:
		selected = i
		for j in _halves.size():
			var b: Button = _halves[j]
			var on := j == selected
			var sb: StyleBox = StyleBoxEmpty.new()
			if on:
				var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, 17.0)
				box.shadow_color = UiTokens.ELEVATION_E1_COLOR
				box.shadow_size = UiTokens.ELEVATION_E1_BLUR
				box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
				sb = box
			for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]: b.add_theme_stylebox_override(st, sb)
			(b.find_child("Title", true, false) as Label).add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT if on else UiTokens.COLOR_SECONDARY)
	func set_count(i: int, n: int) -> void: _counts[i].value = n
	func count_text(i: int) -> String: return _counts[i].text() if _counts[i].visible else ""
	func half(i: int) -> Button: return _halves[i]
