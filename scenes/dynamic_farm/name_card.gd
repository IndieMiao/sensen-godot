extends Control
## The name card over another player's head in the dynamic farm's rooms (C-330; Q-492 R5, C-327 D-819 4E): a tap on
## their figure opens it — `surface/paper`, radius 16, `elevation/e2`, 192 wide, its tail pointing down at the head —
## holding what their row in the people drawer holds: the name (as the name tag writes it, cut with `…`) and the text
## keys `Block` / `Report`. The host places it (`point_at`) and follows the figure; a tap anywhere else closes it.

signal block_pressed
signal report_pressed

const PeopleDrawer := preload("res://scenes/p0/panels/p0_people_drawer.gd")
const WIDTH := 192.0
const TAIL := Vector2(14.0, 8.0)   # the tail's base and height
const RADIUS := 16.0

var who := ""
var panel: PanelContainer
var name_label: Label
var block: UiNavButton
var report: UiNavButton
var _tail: Control

func _init(who_: String) -> void:
	who = who_
	name = "NameCard"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel = PanelContainer.new()
	panel.name = "Card"
	panel.custom_minimum_size.x = WIDTH
	var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE_PAPER, RADIUS).with_margins(12, 2, 4, 2)
	sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
	sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
	sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
	panel.add_theme_stylebox_override(&"panel", sb)
	add_child(panel)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.custom_minimum_size.y = PeopleDrawer.ROW_H
	row.add_theme_constant_override(&"separation", 0)
	panel.add_child(row)
	name_label = UiKit.label(who, UiTokens.STYLE_ROW_TITLE_XB15)
	name_label.name = "Name"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	PeopleDrawer._as_name(name_label)
	row.add_child(name_label)
	block = PeopleDrawer._key("Block")
	block.name = "Block"
	block.pressed.connect(func(): block_pressed.emit())
	row.add_child(block)
	report = PeopleDrawer._key("Report")
	report.name = "Report"
	report.pressed.connect(func(): report_pressed.emit())
	row.add_child(report)
	_tail = Control.new()
	_tail.name = "Tail"
	_tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tail.custom_minimum_size = TAIL
	_tail.size = TAIL
	_tail.draw.connect(func(): _tail.draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(TAIL.x, 0), Vector2(TAIL.x * 0.5, TAIL.y)]),
		UiTokens.COLOR_SURFACE_PAPER))
	add_child(_tail)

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
