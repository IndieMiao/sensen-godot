extends RefCounted
## C-524: the small pieces the dynamic farm's friends share (SEN-C-515 D-1388, README §2; the owner's SEN-Q-834 / Q-835):
## - Face: a player's round avatar (PlayerChip's place) — a light disc, a grey head and shoulders in a colour of their
##   own (from their handle), 32 / 40 / 44 across; with `online` set, the Ø12 dot at its foot (online `action/primary`,
##   offline #B9B5A9, a 2 white ring). SEN-C-824: with `picture` set (the player's own avatar photo, cut round) the photo
##   is drawn on the light disc instead of the grey head and shoulders; the voice team's faces set it
##   (ParcelTeamPictures), the other places still draw everybody this way.
## - FriendIcon: the friend key, Ø36 in a 44 hit area, no words (the four states' names are for screen readers only):
##   "none" `action/primary` with the white person-plus (Add friend); "outgoing" `action/disabled` with the grey
##   person-and-clock, not tappable (Requested); "incoming" `action/primary` with the white person-check (Accept);
##   "friend" white with a 1.5 outline and the dark message bubble (Message). On its way: a turning arc instead.
##   SEN-C-681: the glyphs are SEN-C-680's light clay ones (res://assets/ui/v3/sys/icon_sys_friend_<state>.png, 96 px),
##   not lucide outlines. Per V-2453 (C-681#3) "outgoing" and "friend" multiply them only to a mid grey (GREY, 0.65),
##   never to near black, so the clay keeps its light and shade; "incoming" carries a Ø8 `badge/notify` dot with a white
##   ring at the disc's top right (SEN-C-515's review), which tells it from "none" at a glance.
## - MoreKey: `···`, 44; while its menu is open it sits on a sunken disc (2G).
## - Menu: the white pop-up (radius 12, `elevation/e2`, rows 44, 14 ExtraBold; `Block` and `Remove friend` in
##   `action/danger`); picked(id).
## - Count: the unread capsule (`badge/unread`, 18 high and at least 18 wide, `type/micro` white); 0 hides it.

const PLUS := preload("res://assets/ui/v3/sys/icon_sys_friend_add.png")
const CLOCK := preload("res://assets/ui/v3/sys/icon_sys_friend_requested.png")
const CHECK := preload("res://assets/ui/v3/sys/icon_sys_friend_accept.png")
const MESSAGE := preload("res://assets/ui/v3/sys/icon_sys_friend_message.png")
const ELLIPSIS := preload("res://assets/ui/icons/lucide/ellipsis.svg")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const NAMES := {"none": "Add friend", "outgoing": "Requested", "incoming": "Accept", "friend": "Message"}
const OFFLINE := Color("B9B5A9")
const OUTLINE := Color("CFCBBE")
## The shoulders' colours, one per handle (the design's sample people).
const SHIRTS := [Color("7FA8DE"), Color("EE8A6E"), Color("F2C14E"), Color("C39BD3"), Color("8CC36A"), Color("6CC2C0")]

class Face extends Control:
	var side := 40.0
	var handle := ""
	## null: no dot (the server says nothing about it); true / false: the dot.
	var online: Variant = null: set = set_online
	## SEN-C-824: the player's avatar photo (round), null for the stand-in head and shoulders.
	var picture: Texture2D: set = set_picture
	func _init(side_ := 40.0, handle_ := "", online_: Variant = null) -> void:
		side = side_
		handle = handle_
		online = online_
		name = "Face"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(side, side)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # the 256 px photo drawn 20–44 across
	func set_online(v: Variant) -> void:
		online = v
		queue_redraw()
	func set_picture(v: Texture2D) -> void:
		if v == picture: return
		picture = v
		queue_redraw()
	func shirt() -> Color:
		return SHIRTS[absi(hash(handle)) % SHIRTS.size()] if handle != "" else SHIRTS[0]
	func _draw() -> void:
		var c := Vector2(side, side) * 0.5
		var r := side * 0.5
		draw_circle(c, r, UiTokens.COLOR_SURFACE_SUNKEN, true, -1.0, true)
		if picture != null: draw_texture_rect(picture, Rect2(Vector2.ZERO, Vector2(side, side)), false)
		else: _draw_stand_in(c, r)
		if online is bool:
			var d := 12.0
			var at := Vector2(side - d * 0.5, side - d * 0.5)
			draw_circle(at, d * 0.5 + 2.0, Color.WHITE, true, -1.0, true)
			draw_circle(at, d * 0.5, UiPalette.primary() if online else OFFLINE, true, -1.0, true)
	## The grey head and shoulders in the handle's shirt colour.
	func _draw_stand_in(c: Vector2, r: float) -> void:
		# shoulders: the lower part of a disc under the head, inside the face
		var pts := PackedVector2Array()
		var sr := r * 0.78
		var sc := c + Vector2(0, r * 0.98)
		for i in 33:
			var a := PI + PI * float(i) / 32.0
			var p := sc + Vector2(cos(a), sin(a)) * sr
			if (p - c).length() <= r: pts.append(p)
			else: pts.append(c + (p - c).normalized() * r)
		draw_colored_polygon(pts, shirt())
		draw_circle(c + Vector2(0, -r * 0.18), r * 0.36, Color("C9C6BD"), true, -1.0, true)

class FriendIcon extends Button:
	const DISC := 36.0
	const GLYPH := 20.0
	## The incoming state's hint dot (SEN-C-515's review: Ø8) and its white ring.
	const HINT := 8.0
	const HINT_RING := 1.5
	## How far "outgoing" and "friend" darken the light clay glyph (V-2453: 0.6–0.7, not near black).
	const GREY := Color(0.65, 0.65, 0.65)
	var state := "none": set = set_state
	var busy := false: set = set_busy
	var _spin := 0.0
	func _init(state_ := "none") -> void:
		name = "FriendIcon"
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		state = state_
		UiMotion.press_feedback(self)
	func set_state(v: String) -> void:
		state = v if NAMES.has(v) else "none"
		tooltip_text = NAMES[state]   # its only name: the screen reader's
		disabled = state == "outgoing" or busy
		queue_redraw()
	func set_busy(v: bool) -> void:
		busy = v
		disabled = state == "outgoing" or busy
		queue_redraw()
	## The screen reader's name for the state (no words on the key).
	func spoken() -> String: return NAMES[state]
	func _process(dt: float) -> void:
		if not busy or not is_visible_in_tree(): return
		_spin = fmod(_spin + TAU * dt, TAU)
		queue_redraw()
	## What the state's key shows over its disc: the glyph, its multiplier and whether the hint dot is on.
	func look() -> Dictionary:
		match state:
			"incoming": return {"glyph": CHECK, "tint": Color.WHITE, "hint": true}
			"outgoing": return {"glyph": CLOCK, "tint": GREY, "hint": false}
			"friend": return {"glyph": MESSAGE, "tint": GREY, "hint": false}
		return {"glyph": PLUS, "tint": Color.WHITE, "hint": false}
	func _draw() -> void:
		var c := size * 0.5
		var r := DISC * 0.5
		var ink := Color.WHITE   # the turning arc's colour
		match state:
			"none", "incoming":
				draw_circle(c, r, UiPalette.primary(), true, -1.0, true)
			"outgoing":
				draw_circle(c, r, UiTokens.COLOR_ACTION_DISABLED, true, -1.0, true)
				ink = UiTokens.COLOR_ACTION_DISABLED_INK
			"friend":
				draw_circle(c, r, UiTokens.COLOR_SURFACE_RAISED, true, -1.0, true)
				draw_arc(c, r - 0.75, 0.0, TAU, 48, OUTLINE, 1.5, true)
				ink = UiTokens.COLOR_TEXT
		if busy:
			var sr := GLYPH * 0.5 - 1.5
			draw_arc(c, sr, 0.0, TAU, 32, Color(ink, 0.35), 2.5, true)
			draw_arc(c, sr, _spin, _spin + TAU * 0.25, 12, ink, 2.5, true)
			return
		var l := look()
		var g := Vector2(GLYPH, GLYPH)
		draw_texture_rect(l.glyph, Rect2(c - g * 0.5, g), false, l.tint)
		if l.hint: draw_hint(c)
	## The Ø8 dot on the disc's edge at its top right (45°), ringed in white.
	func hint_center(c: Vector2) -> Vector2:
		return c + Vector2(1, -1).normalized() * (DISC * 0.5 - HINT * 0.25)
	func draw_hint(c: Vector2) -> void:
		var at := hint_center(c)
		draw_circle(at, HINT * 0.5 + HINT_RING, Color.WHITE, true, -1.0, true)
		draw_circle(at, HINT * 0.5, UiTokens.COLOR_BADGE_NOTIFY, true, -1.0, true)

class MoreKey extends Button:
	var open := false: set = set_open
	func _init() -> void:
		name = "More"
		flat = true
		focus_mode = Control.FOCUS_NONE
		tooltip_text = "More"
		custom_minimum_size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		UiMotion.press_feedback(self)
	func set_open(v: bool) -> void:
		open = v
		queue_redraw()
	func _draw() -> void:
		var c := size * 0.5
		if open: draw_circle(c, 16.0, UiTokens.COLOR_SURFACE_SUNKEN, true, -1.0, true)
		var g := Vector2(20, 20)
		draw_texture_rect(ELLIPSIS, Rect2(c - g * 0.5, g), false, UiTokens.COLOR_TEXT)

class Menu extends PanelContainer:
	signal picked(id: String)
	const ROW_H := 44.0
	const RADIUS := 12.0
	const MIN_W := 140.0
	const DANGER := ["block", "remove"]
	## rows: [{id, text, icon?}]; ids in DANGER draw in `action/danger`. SEN-C-542 (D-1453 1D): `head`, a 40 high name
	## row (12 Bold, `text/muted`) over them; a row's `icon` (a Texture2D) 18 before its text, in the text's colour.
	func _init(rows: Array = [], head := "") -> void:
		name = "Menu"
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size.x = MIN_W
		var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, RADIUS).with_margins(0, 4, 0, 4)
		sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
		sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
		add_theme_stylebox_override(&"panel", sb)
		var col := VBoxContainer.new()
		col.name = "Rows"
		col.add_theme_constant_override(&"separation", 0)
		if head == "": add_child(col)
		else:
			var body := VBoxContainer.new()
			body.name = "Body"
			body.add_theme_constant_override(&"separation", 0)
			add_child(body)
			var h := UiKit.label(head, UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_TEXT_MUTED)
			h.name = "Head"
			ChatFont.fit_name(h, head, &"bold")   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
			h.custom_minimum_size.y = 40.0
			h.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			h.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			var m := MarginContainer.new()
			m.add_theme_constant_override(&"margin_left", UiTokens.SPACE_PAGE)
			m.add_theme_constant_override(&"margin_right", UiTokens.SPACE_PAGE)
			m.add_child(h)
			body.add_child(m)
			var line := ColorRect.new()
			line.color = UiTokens.COLOR_BORDER
			line.custom_minimum_size.y = 1.0
			body.add_child(line)
			body.add_child(col)
		for r in rows:
			var b := Button.new()
			b.name = str(r.id).capitalize().replace(" ", "")
			b.flat = true
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size.y = ROW_H
			for st in [&"normal", &"focus"]: b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
			var ink := UiTokens.COLOR_DANGER if DANGER.has(str(r.id)) else UiTokens.COLOR_TEXT
			var l := UiKit.label(str(r.text), UiTokens.STYLE_BODY_XB14, ink)
			l.name = "Text"
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var lead := 0.0
			if r.get("icon") is Texture2D:
				var icon := UiKit.icon(r.icon, 18.0)
				icon.name = "Icon"
				icon.modulate = ink
				icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
				icon.position = Vector2(UiTokens.SPACE_PAGE, (ROW_H - 18.0) * 0.5)
				b.add_child(icon)
				lead = 18.0 + 10.0
			l.offset_left = UiTokens.SPACE_PAGE + lead
			l.offset_right = -UiTokens.SPACE_PAGE
			b.add_child(l)
			b.custom_minimum_size.x = l.get_combined_minimum_size().x + UiTokens.SPACE_PAGE * 2 + lead
			var id := str(r.id)
			b.pressed.connect(func(): picked.emit(id))
			col.add_child(b)
	func texts() -> Array:
		return find_child("Rows", true, false).get_children().map(func(b): return (b.get_node("Text") as Label).text)
	func press(id: String) -> void:
		for b in find_child("Rows", true, false).get_children():
			if b.name == id.capitalize().replace(" ", ""): (b as Button).pressed.emit()

class Count extends PanelContainer:
	var value := 0: set = set_value
	var _label: Label
	func _init(v := 0) -> void:
		name = "Count"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		custom_minimum_size = Vector2(18, 18)
		add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_BADGE_UNREAD, 9.0).with_margins(5, 0, 5, 0))
		_label = UiKit.label("", UiTokens.STYLE_TYPE_MICRO, Color.WHITE)
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(_label)
		value = v
	func set_value(v: int) -> void:
		value = maxi(0, v)
		if _label != null: _label.text = str(value) if value < 100 else "99+"
		visible = value > 0
	func text() -> String: return _label.text

## The Ø12 unread dot (`badge/unread`, a 2 white ring, no number) at a HUD avatar's top right (SEN-Q-835 R3, D-1388 1A):
## shown while the friends' unread() is above 0 (and `gate`, when given, says the avatar shows); no key is added.
class Dot extends Control:
	const SIDE := 12.0
	var friends: Node
	var gate := Callable()
	func _init(friends_: Node = null, gate_ := Callable()) -> void:
		name = "UnreadDot"
		friends = friends_
		gate = gate_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(SIDE + 4, SIDE + 4)
		size = custom_minimum_size
		visible = false
	func _ready() -> void:
		if friends != null: friends.changed.connect(sync)
		sync()
	func sync() -> void:
		visible = friends != null and friends.unread() > 0 and (not gate.is_valid() or bool(gate.call()))
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, SIDE * 0.5 + 2.0, Color.WHITE, true, -1.0, true)
		draw_circle(c, SIDE * 0.5, UiTokens.COLOR_BADGE_UNREAD, true, -1.0, true)
	## Over `host`'s top-right corner (its centre on the corner, pulled in by `inset`), following its size.
	func pin_to(host: Control, inset := 2.0) -> void:
		host.add_child(self)
		var place := func(): position = Vector2(host.size.x - custom_minimum_size.x * 0.5 - inset, -custom_minimum_size.y * 0.5 + inset)
		host.resized.connect(place)
		place.call()
