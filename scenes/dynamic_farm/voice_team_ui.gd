extends RefCounted
## SEN-C-542: the dynamic farm's voice team on screen (design SEN-C-540 D-1453, README §2; the owner's SEN-Q-871: LOCK-30's
## team zone in Friends, LOCK-06 / LOCK-30's team pill and mic key on the scene layer, not in the HUD). Everything reads
## ParcelVoiceTeam (parcel_voice_team.gd) and sends through it.
## - InviteIcon: a friend row's last key, Ø36 in a 44 hit area (the friend icon's family, a 20 glyph): `invite`
##   `action/primary` with the white headphones and plus; `waiting` `action/disabled` with the grey headphones and a
##   clock, not tappable (2A); `full` `action/disabled` with light grey headphones and plus, tappable (2D: `Team is full`).
##   Its only name, for screen readers: `Invite to voice`.
## - TeamZone: Friends' card under the page header (white, radius 16, `elevation/e1`, 148 high): `Voice team` (15
##   ExtraBold) with `n/8` (13, `text/muted`) or `Voice paused` and the red `Leave` (13 ExtraBold, 44 to tap); the faces
##   (32, 6 apart, this player first; speaking: 2 white and 2.5 `action/primary` around, 1C; muted here: a Ø16
##   `text/secondary` disc with a white crossed speaker at its foot, 1E; a tap on another's face opens the member menu,
##   1D); under a line the `Mic` and `Sound` pills (40 high), or `Reconnect` back from the background (1F).
## - SceneRow: on a scene's own layer, under the place chip at the right (12 in): the team pill (30 high, glass, a 3 wide
##   `action/primary` arc at its left edge, headphones 17 and the team's count 14 Black, a Ø7 #B7E36B dot while a teammate
##   speaks) and 8 to its right the Ø40 mic key (glass; on `action/primary`; speaking a 3 wide 45% `action/primary` halo;
##   banned darker glass, the icon at 55% and a Ø16 lock at its foot; refused a Ø14 red `!` at its top right). Only
##   while in a team. The pill opens the Friends page; the key turns the microphone on / off (3A–3C).
## - InviteCard: `<name> invited you to voice chat` (14 ExtraBold) by a 40 face; the team's faces (20) and `n/8`;
##   `Not now` / `Join` (40); a 3 high `action/primary` bar shrinking to the invitation's end (2B).
## - MicCard: `Microphone is off` / `You can still listen. To talk, allow the microphone in Settings.`, `Not now` /
##   `Open Settings` (5D).
## SEN-C-824: the faces in the team zone and on the invite card show each player's own avatar picture
## (ParcelVoiceTeam.pictures); only a player without one shows the stand-in head.
## Every text is a proposal for PM's final copy (SEN-C-45).
## C-828 (SEN-C-826 §5, the owner's SEN-Q-1329; LOCK-06 / LOCK-30 V2 as revised there): in a space with the chat dock
## (parcel_room_chat.gd) the mic key stands in the dock beside the input and shows outside a team too; the scene row
## keeps the team pill alone where it was (SceneRow.key_in_dock). The dock's key not in a team opens InviteDrawer:
## `Invite to voice`, the online friends (face 36, name, `Online`) each with the invite icon (its three states as in
## Friends), or `No friends online` (C-826 §7, PM's C-826#32).

const FriendUi := preload("res://scenes/dynamic_farm/friend_ui.gd")
const HEADPHONES := preload("res://assets/ui/icons/lucide/headphones.svg")
const HEADPHONE_OFF := preload("res://assets/ui/icons/lucide/headphone-off.svg")
const MIC := preload("res://assets/ui/icons/lucide/mic.svg")
const MIC_OFF := preload("res://assets/ui/icons/lucide/mic-off.svg")
const VOLUME_X := preload("res://assets/ui/icons/lucide/volume-x.svg")
## The banned lock (5A, 5B): the kit's solid lock (body filled, keyhole cut out), as the design draws it (SEN-C-706).
const LOCK := preload("res://assets/ui/kit_icons/lock.svg")
const CLOCK := preload("res://assets/ui/icons/lucide/clock-3.svg")
const PLUS := preload("res://assets/ui/icons/lucide/plus.svg")
const VOLUME := preload("res://assets/ui/icons/lucide/volume-2.svg")
const USER_MINUS := preload("res://assets/ui/icons/lucide/user-round-minus.svg")
const BAN := preload("res://assets/ui/icons/lucide/ban.svg")
const FLAG := preload("res://assets/ui/icons/lucide/flag.svg")

const TITLE := "Voice team"
const COUNT := "%d/%d"
const PAUSED := "Voice paused"
const LEAVE := "Leave"
const MIC_ON := "Mic on"
const MIC_OFF_TEXT := "Mic off"
const SOUND_ON := "Sound on"
const SOUND_OFF := "Sound off"
const RECONNECT := "Reconnect"
const INVITE := "Invite to voice"
const INVITED := "%s invited you to voice chat"
const JOIN := "Join"
const NOT_NOW := "Not now"
const SWITCH_TITLE := "Switch teams?"
const SWITCH_BODY := "You'll leave your current voice team."
const CANCEL := "Cancel"
const MUTE := "Mute"
const UNMUTE := "Unmute"
const REMOVE := "Remove from team"
const BLOCK := "Block"
const REPORT := "Report"
## C-826 §7 (PM's C-826#32).
const NO_FRIENDS_ONLINE := "No friends online"
const CLOSE := "Close"
const ONLINE := "Online"
const MIC_TITLE := "Microphone is off"
const MIC_BODY := "You can still listen. To talk, allow the microphone in Settings."
const OPEN_SETTINGS := "Open Settings"
## 5G: the line the Block card adds while the two are in one team (not the leader / the leader).
const BLOCK_LEAVES := "You'll leave this voice team."
const BLOCK_REMOVES := "They'll be removed from your team."

const OUTLINE := Color("CFCBBE")
const SPEAK_DOT := Color("B7E36B")
const ZONE_H := 148.0
## The page's tabs and list move down this far while the zone shows (148 and 10 under it).
const ZONE_SHIFT := 158.0

# ---------------------------------------------------------------- the invite icon (1A, 2A, 2D)
class InviteIcon extends Button:
	const DISC := 36.0
	const GLYPH := 20.0
	var state := "invite": set = set_state
	func _init(state_ := "invite") -> void:
		name = "InviteIcon"
		flat = true
		focus_mode = Control.FOCUS_NONE
		tooltip_text = INVITE
		custom_minimum_size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		state = state_
		UiMotion.press_feedback(self)
	func set_state(v: String) -> void:
		state = v if v in ["invite", "waiting", "full"] else "invite"
		disabled = state == "waiting"
		queue_redraw()
	func spoken() -> String: return INVITE
	func _draw() -> void:
		var c := size * 0.5
		var on := state == "invite"
		draw_circle(c, DISC * 0.5, UiPalette.primary() if on else UiTokens.COLOR_ACTION_DISABLED, true, -1.0, true)
		var ink: Color = Color.WHITE if on else (UiTokens.COLOR_ACTION_DISABLED_INK if state == "waiting" else Color("B4B3AC"))
		var g := Vector2(GLYPH, GLYPH) * 0.86
		draw_texture_rect(HEADPHONES, Rect2(c - g * 0.5 + Vector2(-2, 0), g), false, ink)
		var s := Vector2(11, 11)
		var at := c + Vector2(5.5, -10.5)
		draw_circle(at + s * 0.5, 6.5, UiPalette.primary() if on else UiTokens.COLOR_ACTION_DISABLED, true, -1.0, true)
		draw_texture_rect(CLOCK if state == "waiting" else PLUS, Rect2(at, s), false, ink)

# ---------------------------------------------------------------- a face in the team zone (1B–1F)
class Member extends Control:
	const SIDE := 32.0
	var handle := ""
	var speaking := false: set = set_speaking
	var muted := false: set = set_muted
	## Its menu is open (1D): a dark ring round the face.
	var selected := false: set = set_selected
	var face: FriendUi.Face
	signal pressed
	func _init(handle_ := "") -> void:
		handle = handle_
		name = "Member_" + handle_
		custom_minimum_size = Vector2(SIDE + 8, SIDE + 8)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_STOP
		face = FriendUi.Face.new(SIDE, handle_)
		face.position = Vector2(4, 4)
		add_child(face)
		add_child(MemberMarks.new(self))
	func set_speaking(v: bool) -> void:
		speaking = v
		for c in get_children(): if c is CanvasItem: (c as CanvasItem).queue_redraw()
	func set_muted(v: bool) -> void:
		muted = v
		for c in get_children(): if c is CanvasItem: (c as CanvasItem).queue_redraw()
	func set_selected(v: bool) -> void:
		selected = v
		for c in get_children(): if c is CanvasItem: (c as CanvasItem).queue_redraw()
	func _has_point(point: Vector2) -> bool:   # 44 to tap
		var grow := (UiTokens.SIZE_TOUCH_MIN - size.x) * 0.5
		return Rect2(Vector2(-grow, -grow), size + Vector2(grow, grow) * 2.0).has_point(point)
	func _gui_input(e: InputEvent) -> void:
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed):
			accept_event()
			pressed.emit()

## A Member's speaking ring and muted badge, drawn over its face.
class MemberMarks extends Control:
	const SIDE := 32.0
	var m: Control
	func _init(m_: Control) -> void:
		m = m_
		name = "Marks"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func _draw() -> void:
		var c := Vector2(4, 4) + Vector2(SIDE, SIDE) * 0.5
		var r := SIDE * 0.5
		if m.get("selected"):
			draw_arc(c, r + 1.0, 0.0, TAU, 48, Color.WHITE, 2.0, true)
			draw_arc(c, r + 3.25, 0.0, TAU, 48, UiTokens.COLOR_TEXT, 2.5, true)
		elif m.get("speaking"):
			draw_arc(c, r + 1.0, 0.0, TAU, 48, Color.WHITE, 2.0, true)
			draw_arc(c, r + 3.25, 0.0, TAU, 48, UiPalette.primary(), 2.5, true)
		if m.get("muted"):
			var at := Vector2(4 + SIDE - 5, 4 + SIDE - 5)
			draw_circle(at, 8.0 + 1.5, Color.WHITE, true, -1.0, true)
			draw_circle(at, 8.0, UiTokens.COLOR_TEXT_SECONDARY, true, -1.0, true)
			draw_texture_rect(VOLUME_X, Rect2(at - Vector2(5, 5), Vector2(10, 10)), false, Color.WHITE)

# ---------------------------------------------------------------- a 40 high pill (Mic, Sound)
class Pill extends Button:
	## "off" (white, outline), "on" (`action/primary`), "sunken" (Sound off), "banned" (sunken, lock), "refused" (off and `!`).
	var look := "off": set = set_look
	var icon_tex: Texture2D
	var _label: Label
	var _icon: TextureRect
	func _init(name_: String) -> void:
		name = name_
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size.y = 40.0
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", 6)
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(row)
		_icon = TextureRect.new()
		_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_icon.custom_minimum_size = Vector2(18, 18)
		_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_icon)
		_label = UiKit.label("", UiTokens.STYLE_C13_XB)
		_label.name = "Text"
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(_label)
		UiMotion.press_feedback(self)
	func show_as(text_: String, tex: Texture2D, look_: String) -> void:
		_label.text = text_
		icon_tex = tex
		_icon.texture = tex
		look = look_
	func text_shown() -> String: return _label.text
	func set_look(v: String) -> void:
		look = v
		var ink := UiTokens.COLOR_TEXT
		var bg := UiTokens.COLOR_SURFACE_RAISED
		var border := OUTLINE
		match look:
			"on":
				bg = UiPalette.primary()
				border = UiPalette.primary()
				ink = Color.WHITE
			"sunken":
				bg = UiTokens.COLOR_SURFACE_SUNKEN
				border = UiTokens.COLOR_SURFACE_SUNKEN
			"banned":
				bg = UiTokens.COLOR_SURFACE_SUNKEN
				border = UiTokens.COLOR_SURFACE_SUNKEN
				ink = UiTokens.COLOR_ACTION_DISABLED_INK
		var sb := UiStyleBox.make(bg, 20.0, border, 1.5)
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]: add_theme_stylebox_override(st, sb)
		if _label != null: _label.add_theme_color_override(&"font_color", ink)
		if _icon != null: _icon.modulate = ink
		queue_redraw()
	func _draw() -> void:
		if look != "refused": return
		var at := Vector2(size.x - 14.0, 4.0)
		draw_circle(at, 7.0, UiTokens.COLOR_ACTION_DANGER, true, -1.0, true)
		var f := get_theme_default_font()
		draw_string(f, at + Vector2(-2.5, 4.5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)

# ---------------------------------------------------------------- Friends' team zone (1B–1G, 5A)
class TeamZone extends PanelContainer:
	signal member_pressed(handle: String, at: Control)
	var team: Node
	var title: Label
	var count: Label
	var leave_key: Button
	var faces: HBoxContainer
	var mic: Pill
	var sound: Pill
	var reconnect: UiCommandButton
	var toggles: HBoxContainer
	var _faces_sig := []
	func _init(team_: Node = null) -> void:
		team = team_
		name = "TeamZone"
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size.y = ZONE_H
		var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, 16.0).with_margins(12, 0, 12, 0)
		sb.shadow_color = UiTokens.ELEVATION_E1_COLOR
		sb.shadow_size = UiTokens.ELEVATION_E1_BLUR
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
		add_theme_stylebox_override(&"panel", sb)
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 0)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(col)
		var head := HBoxContainer.new()
		head.name = "Head"
		head.custom_minimum_size.y = 44.0
		head.add_theme_constant_override(&"separation", 6)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(head)
		title = UiKit.label(TITLE, UiTokens.STYLE_ROW_TITLE_XB15)
		title.name = "Title"
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		head.add_child(title)
		count = UiKit.label("", UiTokens.STYLE_C13_B, UiTokens.COLOR_TEXT_MUTED)
		count.name = "Count"
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(count)
		# the red text key (13 ExtraBold `action/danger`, no box), 44 to tap
		leave_key = Button.new()
		leave_key.name = "Leave"
		leave_key.flat = true
		leave_key.focus_mode = Control.FOCUS_NONE
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			leave_key.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		var leave_text := UiKit.label(LEAVE, UiTokens.STYLE_C13_XB, UiTokens.COLOR_ACTION_DANGER)
		leave_text.name = "Text"
		leave_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		leave_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		leave_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		leave_text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		leave_key.add_child(leave_text)
		leave_key.custom_minimum_size = Vector2(maxf(UiTokens.SIZE_TOUCH_MIN, leave_text.get_combined_minimum_size().x + 4.0), UiTokens.SIZE_TOUCH_MIN)
		leave_key.pressed.connect(func(): if team != null: team.leave())
		UiMotion.press_feedback(leave_key)
		head.add_child(leave_key)
		faces = HBoxContainer.new()
		faces.name = "Faces"
		faces.custom_minimum_size.y = 48.0
		faces.add_theme_constant_override(&"separation", 6 - 8)   # 32 faces 6 apart (each 40 with its ring's room)
		faces.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(faces)
		var line := ColorRect.new()
		line.color = UiTokens.COLOR_BORDER
		line.custom_minimum_size.y = 1.0
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(line)
		var foot := MarginContainer.new()
		foot.custom_minimum_size.y = 55.0
		foot.add_theme_constant_override(&"margin_top", 8)
		foot.add_theme_constant_override(&"margin_bottom", 7)
		foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(foot)
		toggles = HBoxContainer.new()
		toggles.name = "Toggles"
		toggles.add_theme_constant_override(&"separation", 8)
		toggles.mouse_filter = Control.MOUSE_FILTER_IGNORE
		foot.add_child(toggles)
		mic = Pill.new("Mic")
		mic.pressed.connect(func(): if team != null: team.toggle_microphone())
		toggles.add_child(mic)
		sound = Pill.new("Sound")
		sound.pressed.connect(func(): if team != null: team.set_listening(not team.listening()))
		toggles.add_child(sound)
		reconnect = UiCommandButton.new(RECONNECT, UiCommandButton.Kind.PRIMARY)
		reconnect.name = "Reconnect"
		reconnect.custom_minimum_size.y = 40.0
		reconnect.activated.connect(func(): if team != null: team.reconnect())
		foot.add_child(reconnect)
	func _ready() -> void:
		if team != null:
			team.changed.connect(sync)
			if team.get("pictures") != null: team.pictures.arrived.connect(func(_h): _show_pictures())
		sync()
	func _process(_dt: float) -> void:
		if team != null and is_visible_in_tree(): _sync_faces()   # the speaking rings follow the voice room
	func sync() -> void:
		if team == null: return
		var paused: bool = team.paused
		count.text = PAUSED if paused else COUNT % [team.members().size(), team.team_max()]
		leave_key.disabled = team.pending("team")
		toggles.visible = not paused
		reconnect.visible = paused
		faces.modulate.a = 0.5 if paused else 1.0
		if not team.can_speak(): mic.show_as(MIC_OFF_TEXT, LOCK, "banned")   # banned, or a listen-only grant (SEN-C-642)
		elif team.microphone_on(): mic.show_as(MIC_ON, MIC, "on")
		else: mic.show_as(MIC_OFF_TEXT, MIC_OFF, "refused" if team.microphone_refused() else "off")
		if team.listening(): sound.show_as(SOUND_ON, HEADPHONES, "off")
		else: sound.show_as(SOUND_OFF, HEADPHONE_OFF, "sunken")
		_sync_faces()
	func _sync_faces() -> void:
		var me: String = team.self_handle()
		var sig := []
		for m in team.members_shown():
			sig.append([m.handle, team.speaking(m.handle) and not team.paused, team.is_muted(m.handle), str(m.get("avatar", ""))])
		if sig == _faces_sig: return
		var handles := sig.map(func(x): return x[0])
		if handles != _faces_sig.map(func(x): return x[0]):
			for c in faces.get_children():
				faces.remove_child(c)
				c.queue_free()
			for h in handles:
				var f := Member.new(str(h))
				if str(h) != me: f.pressed.connect(func(): member_pressed.emit(str(h), f))
				faces.add_child(f)
		_faces_sig = sig
		for i in sig.size():
			var f: Member = faces.get_child(i)
			f.speaking = sig[i][1]
			f.muted = sig[i][2]
		_show_pictures()
	## SEN-C-824: each face shows its player's own avatar picture (the stand-in until it is here, or without one).
	func _show_pictures() -> void:
		if team == null or team.get("pictures") == null: return
		var shown: Array = team.members_shown()
		for c in faces.get_children():
			var f := c as Member
			var m: Array = shown.filter(func(x): return x.handle == f.handle)
			f.face.picture = team.pictures.of(m[0]) if not m.is_empty() else null
	func face(handle: String) -> Control:
		for c in faces.get_children(): if (c as Member).handle == handle: return c
		return null

# ---------------------------------------------------------------- the scene's team pill and mic key (3A–3C, 5B, 5D)
class TeamPill extends PanelContainer:
	signal pressed
	var count_label: Label
	var speaking := false: set = set_speaking
	var _dot: Control
	func _init() -> void:
		name = "TeamPill"
		theme_type_variation = UiTokens.PANEL_GLASS
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		custom_minimum_size = Vector2(52, 30)
		var line := HBoxContainer.new()
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
		add_child(line)
		var icon := UiKit.icon(HEADPHONES, 17.0)
		icon.name = "Icon"
		icon.modulate = UiTokens.COLOR_TEXT_ON_DARK
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(icon)
		count_label = UiKit.label("", UiTokens.STYLE_TYPE_HUD_NUMBER_ON_DARK)
		count_label.name = "Count"
		count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(count_label)
		_dot = Control.new()
		_dot.name = "Speaking"
		_dot.custom_minimum_size = Vector2(7, 7)
		_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dot.draw.connect(func(): _dot.draw_circle(Vector2(3.5, 3.5), 3.5, SPEAK_DOT, true, -1.0, true))
		_dot.visible = false
		line.add_child(_dot)
	func set_count(n: int) -> void: count_label.text = str(n)
	func set_speaking(v: bool) -> void:
		speaking = v
		if _dot != null: _dot.visible = v
	func _draw() -> void:
		# the left edge's 3 wide `action/primary` arc (apart from the people pill's person, V-1884's suggestion)
		var r := size.y * 0.5
		draw_arc(Vector2(r, r), r - 1.5, PI * 0.62, PI * 1.38, 16, UiPalette.primary(), 3.0, true)
	func _has_point(point: Vector2) -> bool:
		var grow := maxf(0.0, (UiTokens.SIZE_TOUCH_MIN - size.y) * 0.5)
		return Rect2(Vector2(0, -grow), size + Vector2(0, grow * 2.0)).has_point(point)
	func _gui_input(e: InputEvent) -> void:
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed):
			accept_event()
			pressed.emit()

class MicKey extends Button:
	const SIDE := 40.0
	## "off", "on", "speaking", "banned", "refused".
	var look := "off": set = set_look
	func _init() -> void:
		name = "MicKey"
		flat = true
		focus_mode = Control.FOCUS_NONE
		tooltip_text = MIC_OFF_TEXT
		custom_minimum_size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		UiMotion.press_feedback(self)
	func set_look(v: String) -> void:
		look = v
		tooltip_text = MIC_ON if look in ["on", "speaking"] else MIC_OFF_TEXT
		queue_redraw()
	func _draw() -> void:
		var c := size * 0.5
		var r := SIDE * 0.5
		var on := look in ["on", "speaking"]
		if look == "speaking": draw_circle(c, r + 3.0, Color(UiPalette.primary(), 0.45), true, -1.0, true)
		var fill := UiPalette.primary() if on else UiTokens.COLOR_GLASS_FILL
		if look == "banned": fill = Color(UiTokens.COLOR_GLASS_FILL.r, UiTokens.COLOR_GLASS_FILL.g, UiTokens.COLOR_GLASS_FILL.b, 0.82)
		draw_circle(c, r, fill, true, -1.0, true)
		var g := Vector2(20, 20)
		draw_texture_rect(MIC if on else MIC_OFF, Rect2(c - g * 0.5, g), false, Color(1, 1, 1, 0.55 if look == "banned" else 1.0))
		if look == "banned":
			var at := c + Vector2(r * 0.72, r * 0.72)
			draw_circle(at, 8.0, UiTokens.COLOR_SURFACE_SUNKEN, true, -1.0, true)
			draw_texture_rect(LOCK, Rect2(at - Vector2(5, 5), Vector2(10, 10)), false, UiTokens.COLOR_ACTION_DISABLED_INK)
		elif look == "refused":
			var at := c + Vector2(r * 0.72, -r * 0.72)
			draw_circle(at, 7.0, UiTokens.COLOR_ACTION_DANGER, true, -1.0, true)
			draw_string(get_theme_default_font(), at + Vector2(-2.5, 4.5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)

## The row on a scene's own layer (full rect, taking no input itself): the team pill and the mic key under `below`
## (the place chip, or the row holding it), its right edge 12 in. Shown only while in a team (3A); followed each frame.
## It also holds the invite card in that scene (card_top()).
class SceneRow extends Control:
	const GAP := 6.0
	signal team_pressed
	## The pill and key came up (in a team) or went away: the scene's guide bar moves under them or back.
	signal shown_changed
	var team: Node
	var below: Control
	var box: HBoxContainer
	var pill: TeamPill
	var key: MicKey
	var _mic_card: Control
	## open_team(): the Friends page over the scene (scenes without a profile: the outposts, the pier, the cottage).
	var page: Control
	var _layer: CanvasLayer
	var _opening := false
	## SEN-C-542 × SEN-C-623: `below` and the controls here, the lowest one showing sets the row's top (the pier, the
	## Travel Post and the cottage: the coins capsule hung under their top bar at the right, the row under it).
	var also_below: Array = []
	## C-828: () -> bool, the scene's chat dock holds the mic key now (has_mic()): the row shows the team pill alone.
	var key_in_dock := Callable()
	func _init(team_: Node = null, below_: Control = null, also_below_: Array = []) -> void:
		team = team_
		below = below_
		also_below = also_below_
		name = "VoiceTeamRow"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box = HBoxContainer.new()
		box.name = "Row"
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override(&"separation", 8 - 2)   # the key's 44 hit area holds its 40 disc 2 in
		add_child(box)
		pill = TeamPill.new()
		pill.pressed.connect(func(): team_pressed.emit())
		box.add_child(pill)
		key = MicKey.new()
		key.pressed.connect(func(): if team != null: team.toggle_microphone())
		box.add_child(key)
		box.visible = false
	func _ready() -> void:
		theme = UiKit.theme()
		if team != null:
			team.changed.connect(sync)
			team.explain_microphone.connect(explain_microphone)
			team.push_host(self, card_top)
		sync()
	## 5D over the scene: the microphone was refused before and the key was pressed again.
	func explain_microphone() -> void:
		if not is_visible_in_tree() or not box.visible or is_instance_valid(_mic_card): return
		_mic_card = Confirm.mic(team)
		add_child(_mic_card)
	func mic_card() -> Control: return _mic_card if is_instance_valid(_mic_card) else null
	## 3A in a scene without a profile: the Friends page (its team zone at the top) over the scene, after the chat terms
	## (SEN-C-557, as from the profile); ‹ and Back (back()) close it.
	func open_team() -> Control:
		var friends: Node = load("res://modules/dynamic_farm/parcel_friends.gd").service()
		if friends == null or not friends.shows() or _opening or is_instance_valid(page): return null
		_opening = true
		_layer = CanvasLayer.new()
		_layer.name = "VoiceTeamPage"
		_layer.layer = 90
		add_child(_layer)
		var host := Control.new()
		host.theme = UiKit.theme()
		host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_layer.add_child(host)
		var ok: bool = await friends.agree_to_chat(host, null)
		_opening = false
		if not is_instance_valid(_layer) or not is_inside_tree(): return null
		if not ok:
			_drop_page()
			return null
		var m := UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
			get_viewport().get_visible_rect().size, 0.0) if OS.has_feature("android") or OS.has_feature("ios") else Vector4.ZERO
		page = load("res://scenes/dynamic_farm/friends_page.gd").new(friends, m.y, m.w, 0, team)
		page.connect(&"closed", _drop_page)
		host.add_child(page)
		return page
	func _drop_page() -> void:
		if is_instance_valid(_layer): _layer.queue_free()
		_layer = null
		page = null
	## Android Back: the Friends page (its own layers first), then the explanation card; false when none was open.
	func back() -> bool:
		if is_instance_valid(page):
			page.call("back")
			return true
		if is_instance_valid(_layer):   # the terms card while it asks: Not now
			_drop_page()
			return true
		if is_instance_valid(_mic_card):
			_mic_card.queue_free()
			return true
		return false
	func _exit_tree() -> void:
		if team != null: team.pop_host(self)
	func _process(_dt: float) -> void:
		if team == null: return
		if box.visible:
			pill.speaking = team.anyone_speaking()
			var look := _look()
			if look != key.look: key.look = look
		var own_key := not (key_in_dock.is_valid() and bool(key_in_dock.call()))
		if key.visible != own_key: key.visible = own_key
		_place()
	func _look() -> String:
		if not team.can_speak(): return "banned"   # banned, or a listen-only grant (SEN-C-642)
		if team.microphone_on(): return "speaking" if team.speaking(team.self_handle()) else "on"
		return "refused" if team.microphone_refused() else "off"
	func sync() -> void:
		if team == null: return
		var was := box.visible
		box.visible = team.shows() and team.in_team()
		key.visible = not (key_in_dock.is_valid() and bool(key_in_dock.call()))
		pill.set_count(team.members().size())
		key.look = _look()
		_place()
		if box.visible != was: shown_changed.emit()
	## Under `below` (its laid-out rect), the right edge 12 in.
	func _place() -> void:
		var top := _below_bottom()
		top = top + GAP if top > -INF else 0.0
		var s := box.get_combined_minimum_size()
		box.size = s
		box.position = Vector2(size.x - UiTokens.SIZE_SCREEN_EDGE - s.x + 2.0, top - (s.y - MicKey.SIDE) * 0.5)
	## The invite card's top edge here: under the HUD (140), under this row while in a team (188; 2B).
	func card_top() -> float:
		_place()
		if box.visible: return card_top_under()
		var top := _below_bottom()
		return (top if top > -INF else 0.0) + 10.0
	## The lowest bottom edge here of `below` (in the tree) and of `also_below` (showing); -INF with none.
	func _below_bottom() -> float:
		var bottom := -INF
		var inv := get_global_transform().affine_inverse()
		if is_instance_valid(below) and below.is_inside_tree():
			bottom = (inv * Vector2(0, below.get_global_rect().end.y)).y
		for c in also_below:
			if c is Control and is_instance_valid(c) and (c as Control).is_visible_in_tree():
				bottom = maxf(bottom, (inv * Vector2(0, (c as Control).get_global_rect().end.y)).y)
		return bottom
	## Where the scene's toast pill goes while this row shows: under it (3C).
	func toast_below() -> Control: return box
	## Where a card under this row starts (as the invite card, 12 under the 40 disc), or -1 while it is hidden.
	func card_top_under() -> float:
		if not box.visible: return -1.0
		_place()
		return box.position.y + box.size.y - 2.0 + 12.0
	## SEN-C-542 (V-2255): the invite card is up in this scene (not on a page over it).
	func holds_card() -> bool:
		var c: Control = team.invite_card() if team != null else null
		return c != null and c.is_inside_tree() and is_ancestor_of(c)

# ---------------------------------------------------------------- the invite card (2B, 2F)
class InviteCard extends PanelContainer:
	var team: Node
	var invite := {}
	var join_key: UiCommandButton
	var not_now: UiCommandButton
	var _left_ms := 0.0
	var _total_ms := 60000.0
	var _bar: Control
	var _confirm: Control
	## The inviter's face, then the team's (SEN-C-824: each shows its player's own picture).
	var _faces: Array = []
	func _init(team_: Node = null, invite_: Dictionary = {}, left_ms := 60000) -> void:
		team = team_
		invite = invite_
		name = "InviteCard"
		mouse_filter = Control.MOUSE_FILTER_STOP
		set_anchors_preset(Control.PRESET_TOP_WIDE)
		offset_left = 12.0
		offset_right = -12.0
		_left_ms = clampf(float(left_ms), 0.0, 60000.0)
		_total_ms = maxf(_left_ms, 1.0) if left_ms > 60000 else 60000.0
		var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE_PAPER, 16.0).with_margins(12, 12, 12, 12)
		sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
		sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
		add_theme_stylebox_override(&"panel", sb)
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 10)
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(col)
		var top := HBoxContainer.new()
		top.add_theme_constant_override(&"separation", 10)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(top)
		_faces.append(FriendUi.Face.new(40.0, str(invite.get("from", ""))))
		top.add_child(_faces[0])
		var words := VBoxContainer.new()
		words.add_theme_constant_override(&"separation", 4)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(words)
		var who: String = load("res://modules/dynamic_farm/parcel_friends.gd").shown_name({"handle": invite.get("from", ""), "name": invite.get("name", "")})
		var title := UiKit.label(L10n.format_text(INVITED, who), UiTokens.STYLE_BODY_XB14)
		title.name = "Title"
		FriendUi.ChatFont.fit_name(title, title.text)   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
		title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		words.add_child(title)
		var people := HBoxContainer.new()
		people.name = "Members"
		people.add_theme_constant_override(&"separation", 4)
		people.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(people)
		var members: Array = invite.get("members", [])
		for m in members:
			_faces.append(FriendUi.Face.new(20.0, str(m.handle)))
			people.add_child(_faces[-1])
		_show_pictures()
		var n := UiKit.label(COUNT % [members.size(), team.team_max() if team != null else 8], UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_TEXT_MUTED)
		n.name = "Count"
		n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		people.add_child(n)
		var keys := HBoxContainer.new()
		keys.add_theme_constant_override(&"separation", 8)
		keys.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(keys)
		not_now = UiCommandButton.new(NOT_NOW, UiCommandButton.Kind.SECONDARY)
		not_now.name = "NotNow"
		not_now.custom_minimum_size.y = 40.0
		not_now.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		not_now.activated.connect(_not_now)
		keys.add_child(not_now)
		join_key = UiCommandButton.new(JOIN, UiCommandButton.Kind.PRIMARY)
		join_key.name = "Join"
		join_key.custom_minimum_size.y = 40.0
		join_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		join_key.sends = true
		join_key.activated.connect(func(): _join(false))
		keys.add_child(join_key)
		_bar = Control.new()
		_bar.name = "Countdown"
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar.draw.connect(_draw_bar)
		add_child(_bar)
	func _ready() -> void:
		theme = UiKit.theme()
		if team != null and team.get("pictures") != null: team.pictures.arrived.connect(func(_h): _show_pictures())
		if UiMotion.reduced: return
		modulate.a = 0.0
		var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD)
		tw.tween_property(self, "modulate:a", 1.0, UiMotion.secs(160))
	func _process(dt: float) -> void:
		_left_ms = maxf(0.0, _left_ms - dt * 1000.0)
		if _bar != null:
			_bar.position = Vector2(12, size.y - 3.0)
			_bar.size = Vector2(maxf(0.0, size.x - 24.0), 3.0)
			_bar.queue_redraw()
		if _left_ms <= 0.0 and not is_instance_valid(_confirm): queue_free()
	func _draw_bar() -> void:
		var w := _bar.size.x * (_left_ms / _total_ms)
		_bar.draw_rect(Rect2(0, 0, w, 3.0), UiPalette.primary())
	## SEN-C-824: the inviter and the team's members with their own pictures (the inviter's sha256 is the team's).
	func _show_pictures() -> void:
		if team == null or team.get("pictures") == null: return
		var members: Array = invite.get("members", [])
		for f in _faces:
			var m: Array = members.filter(func(x): return x.handle == f.handle)
			f.picture = team.pictures.of(m[0]) if not m.is_empty() else null
	func _not_now() -> void:
		if team != null: team.decline(invite)
		queue_free()
	func _join(switch_: bool) -> void:
		if team == null: return
		join_key.phase = CommandLifecycle.State.PENDING
		var code: String = await team.accept(invite, switch_)
		if not is_inside_tree(): return
		join_key.phase = CommandLifecycle.State.IDLE
		if code == "IN_TEAM":
			ask_switch()
			return
		if code == "TERMS": return   # the chat terms' card answered Not now: the invitation stays for another Join
		queue_free()
	## 2C: already in a team — `Switch teams?` first; Join leaves the old team and joins this one.
	func ask_switch() -> void:
		var host := get_parent() as Control
		if host == null: return
		var c := Confirm.new(SWITCH_TITLE, SWITCH_BODY, JOIN, false)
		c.yes.connect(func():
			c.queue_free()
			_join(true))
		c.no.connect(func():
			c.queue_free()
			_not_now())
		host.add_child(c)
		_confirm = c
	func confirm() -> Control: return _confirm if is_instance_valid(_confirm) else null

# ---------------------------------------------------------------- a centred card (2C, 5D, 5G)
## The confirm card (SEN-C-327 2B / C-515 5B): a scrim, the card 328 wide in the middle, the title (20 ExtraBold), the
## body (14, `text/secondary`), Cancel (or `no_text`) and the key — `action/danger` (`danger`) or `action/primary`.
class Confirm extends Control:
	signal yes
	signal no
	var card: PanelContainer
	var key: UiCommandButton
	var cancel: UiCommandButton
	func _init(title_: String, body: String, key_text: String, danger: bool, no_text := CANCEL) -> void:
		name = "Confirm"
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_STOP
		var scrim := ColorRect.new()
		scrim.name = "Scrim"
		scrim.color = UiTokens.COLOR_SCRIM_MODAL
		scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(scrim)
		var center := CenterContainer.new()
		center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(center)
		card = PanelContainer.new()
		card.name = "Card"
		card.custom_minimum_size.x = 296.0
		var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE_PAPER, 20.0).with_margins(20, 20, 20, 20)
		sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
		sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
		card.add_theme_stylebox_override(&"panel", sb)
		center.add_child(card)
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 10)
		card.add_child(col)
		var t := UiKit.label(title_, UiTokens.STYLE_BODY_XB14)
		t.name = "Title"
		FriendUi.ChatFont.fit_name(t, title_)   # C-888: `Block <name>?` with a Chinese name on iOS
		t.add_theme_font_size_override(&"font_size", 17)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		col.add_child(t)
		if body != "":
			var b := UiKit.label(body, UiTokens.STYLE_BODY_R14, UiTokens.COLOR_TEXT_SECONDARY)
			b.name = "Body"
			b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			b.custom_minimum_size.x = 256.0
			col.add_child(b)
		var keys := HBoxContainer.new()
		keys.add_theme_constant_override(&"separation", 10)
		col.add_child(keys)
		cancel = UiCommandButton.new(no_text, UiCommandButton.Kind.SECONDARY)
		cancel.name = "Cancel"
		cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cancel.activated.connect(func(): no.emit())
		keys.add_child(cancel)
		key = UiCommandButton.new(key_text, UiCommandButton.Kind.DESTRUCTIVE if danger else UiCommandButton.Kind.PRIMARY)
		key.name = "Key"
		key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		key.sends = true
		key.activated.connect(func(): yes.emit())
		keys.add_child(key)
	func _ready() -> void: theme = UiKit.theme()
	## 5D: the microphone was refused; `Open Settings` opens this app's page there, `Not now` closes.
	static func mic(team: Node) -> Control:
		var c := Confirm.new(MIC_TITLE, MIC_BODY, OPEN_SETTINGS, false, NOT_NOW)
		c.name = "MicCard"
		c.yes.connect(func():
			if team != null: team.open_app_settings()
			c.queue_free())
		c.no.connect(func(): c.queue_free())
		return c
	func texts() -> Array:
		return find_children("*", "Label", true, false).map(func(l): return (l as Label).text).filter(func(t): return t != "")

## 5D: the microphone was refused; `Open Settings` opens this app's page there, `Not now` closes.
static func mic_card(team: Node) -> Control: return Confirm.mic(team)

# ---------------------------------------------------------------- the dock's invite drawer (C-828; SEN-C-826 6A)
## Not in a team, the chat dock's mic key opens this in the room's stack: the kit's drawer, `Invite to voice` (20
## ExtraBold) with `Close` and a line under it; one row an online friend (face 36, name 15 ExtraBold, `Online` 12 in
## `action/primary`), the invite icon at the row's end (invite / waiting / full, as Friends'; a tap invites through the
## team, its terms card over `layer`); none online, `No friends online`. Follows the team and the friends as they change.
class InviteDrawer extends UiDrawer:
	const PeopleDrawer := preload("res://scenes/p0/panels/p0_people_drawer.gd")
	const ROW_H := 56.0
	const MAX_H := 480.0
	var team: Node
	var layer: Control
	var list: VBoxContainer
	var close_key: Control
	var _shown := ""
	func _init(team_: Node = null, layer_: Control = null) -> void:
		team = team_
		layer = layer_
		super(_height(0))
		name = "InviteDrawer"
		pad = UiTokens.SPACE_PAGE
		var head := HBoxContainer.new()
		head.name = "Head"
		var t := UiKit.label(INVITE, UiTokens.STYLE_TITLE_XB20)
		t.name = "Title"
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(t)
		close_key = PeopleDrawer._key(CLOSE)
		close_key.name = "Close"
		close_key.connect(&"pressed", func(): close_requested.emit())
		head.add_child(close_key)
		body.add_child(head)
		body.add_child(PeopleDrawer._line())
		var scroll := TouchScrollContainer.new()
		scroll.name = "Scroll"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(scroll)
		list = VBoxContainer.new()
		list.name = "Rows"
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(list)
		sync()
	func _ready() -> void:
		super._ready()
		if team != null:
			team.changed.connect(sync)
			var f = team.get("friends")
			if f != null and f.has_signal(&"changed"): f.connect(&"changed", sync)
	static func _height(rows: int) -> float:
		return minf(MAX_H, 104.0 + maxf(1, rows) * ROW_H)   # the handle band, the title row and its line, the rows, the foot
	## The online friends (the friends list's order), each with its invite state.
	func online_friends() -> Array:
		var f = team.get("friends") if team != null else null
		if f == null: return []
		var out: Array = []
		for r in f.get("friends"):
			if f.call("online_of", str(r.handle)) == true: out.append(r)
		return out
	func sync() -> void:
		var rows := online_friends()
		var key := ",".join(rows.map(func(r): return "%s:%s" % [r.handle, team.call("invite_state", str(r.handle))]))
		if key == _shown and list.get_child_count() > 0: return
		_shown = key
		for c in list.get_children():
			list.remove_child(c)
			c.queue_free()
		if rows.is_empty():
			var none := UiKit.label(NO_FRIENDS_ONLINE, UiTokens.STYLE_BODY_B14, UiTokens.COLOR_TEXT_MUTED)
			none.name = "None"
			none.custom_minimum_size.y = ROW_H
			none.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			list.add_child(none)
		for r in rows: list.add_child(_row(r))
		height = _height(rows.size())
	func _row(r: Dictionary) -> Control:
		var handle := str(r.handle)
		var row := HBoxContainer.new()
		row.name = "Row_" + handle
		row.custom_minimum_size.y = ROW_H
		row.add_theme_constant_override(&"separation", 12)
		var face := FriendUi.Face.new(36.0, handle, null)
		var pics = team.get("pictures") if team != null else null
		if pics != null and pics.has_method(&"of"): face.picture = pics.call("of", r)   # SEN-C-824: the friend's own picture
		row.add_child(face)
		var names := VBoxContainer.new()
		names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		names.add_theme_constant_override(&"separation", 0)
		row.add_child(names)
		var f = team.get("friends")
		var n := UiKit.label(str(f.call("shown_name", r)) if f != null and f.has_method(&"shown_name") else str(r.get("name", handle)),
			UiTokens.STYLE_ROW_TITLE_XB15)
		n.name = "Name"
		FriendUi.ChatFont.fit_name(n, n.text)   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
		n.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		names.add_child(n)
		var o := UiKit.label(ONLINE, UiTokens.STYLE_C12_XB, UiPalette.primary())
		o.name = "Online"
		names.add_child(o)
		var state := str(team.call("invite_state", handle))
		if state != "":
			var icon := InviteIcon.new(state)
			icon.pressed.connect(func(): team.call("invite", handle, layer))
			row.add_child(icon)
		return row
	func rows() -> Array: return list.get_children()
