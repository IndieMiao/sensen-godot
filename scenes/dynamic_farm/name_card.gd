extends Control
## The name card over another player's head in the dynamic farm's rooms (C-330; Q-492 R5, C-327 D-819 4E): a tap on
## their figure opens it — `surface/paper`, radius 16, `elevation/e2`, its tail pointing down at the head. The host
## places it (`point_at`) and follows the figure; a tap anywhere else closes it.
## C-524 (the owner's SEN-Q-834, C-515#42; SEN-C-515 D-1388 figure 2A–2E; SEN-Q-835 R4): one row, 232 wide and 60 high —
## their face (40), the name as the name tag writes it (14 ExtraBold, cut with `…`), the friend icon (Ø36, its state
## from the server: friend_ui.gd FriendIcon) and `···`, each with a 44 hit area. `Block` / `Report` are in the `···`
## menu, which the host opens under it (more_pressed). The background, radius, elevation and tail are as before.
## C-561: without the friends (set_friend_shown(false): signed out, or the server's switch off) the icon is not there and
## the name takes its place; the card keeps its size.

signal friend_pressed
signal more_pressed
## Kept for the host's own Block / Report (the `···` menu's rows).
signal block_pressed
signal report_pressed

const FriendUi := preload("res://scenes/dynamic_farm/friend_ui.gd")
const PeopleDrawer := preload("res://scenes/p0/panels/p0_people_drawer.gd")
const WIDTH := 232.0
const HEIGHT := 60.0
const FACE := 40.0
const TAIL := Vector2(14.0, 8.0)   # the tail's base and height
const RADIUS := 16.0

var who := ""
var handle := ""
var panel: PanelContainer
var face: Control
var name_label: Label
var friend: Button
var more: Button
var _tail: Control

func _init(who_: String, handle_ := "", state := "none") -> void:
	who = who_
	handle = handle_
	name = "NameCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel = PanelContainer.new()
	panel.name = "Card"
	panel.custom_minimum_size = Vector2(WIDTH, HEIGHT)
	var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE_PAPER, RADIUS).with_margins(10, 0, 2, 0)
	sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
	sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
	sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
	panel.add_theme_stylebox_override(&"panel", sb)
	add_child(panel)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.custom_minimum_size.y = HEIGHT
	row.add_theme_constant_override(&"separation", 0)
	panel.add_child(row)
	face = FriendUi.Face.new(FACE, handle)
	row.add_child(face)
	var gap := Control.new()
	gap.custom_minimum_size.x = UiTokens.SPACE_S4
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(gap)
	name_label = UiKit.label(who, UiTokens.STYLE_BODY_XB14)
	name_label.name = "Name"
	FriendUi.ChatFont.fit_name(name_label, who)   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	PeopleDrawer._as_name(name_label)
	row.add_child(name_label)
	friend = FriendUi.FriendIcon.new(state)
	friend.pressed.connect(func(): friend_pressed.emit())
	row.add_child(friend)
	more = FriendUi.MoreKey.new()
	more.pressed.connect(func(): more_pressed.emit())
	row.add_child(more)
	_tail = Control.new()
	_tail.name = "Tail"
	_tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tail.custom_minimum_size = TAIL
	_tail.size = TAIL
	_tail.draw.connect(func(): _tail.draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(TAIL.x, 0), Vector2(TAIL.x * 0.5, TAIL.y)]),
		UiTokens.COLOR_SURFACE_PAPER))
	add_child(_tail)

## Whether the friend icon shows (C-561).
func set_friend_shown(on: bool) -> void:
	friend.visible = on

## The friend icon's state ("none", "outgoing", "incoming", "friend") and whether its action is on its way.
func set_friend(state: String, busy := false) -> void:
	friend.state = state
	friend.busy = busy

## The card's tail tip on `head` (its parent's coordinates), the card kept inside `bounds` (its parent's rect less the
## page margins); the tail stays over the head while the card slides along the edge.
func point_at(head: Vector2, bounds: Rect2) -> void:
	var s := panel.get_combined_minimum_size()
	s.x = maxf(s.x, WIDTH)
	panel.size = s
	var x := clampf(head.x - s.x * 0.5, bounds.position.x, maxf(bounds.position.x, bounds.end.x - s.x))
	var y := maxf(bounds.position.y, head.y - TAIL.y - s.y)
	position = Vector2(x, y)
	size = Vector2(s.x, s.y + TAIL.y)
	panel.position = Vector2.ZERO
	_tail.position = Vector2(clampf(head.x - x - TAIL.x * 0.5, RADIUS, s.x - RADIUS - TAIL.x), s.y)

## Whether a point (its parent's coordinates) is on the card.
func covers(p: Vector2) -> bool:
	return Rect2(position, panel.size).has_point(p)
