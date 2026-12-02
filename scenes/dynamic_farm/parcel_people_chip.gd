extends PanelContainer
## The people capsule of a dynamic farm room (C-329; C-327 D-819 图 1A, LOCK-30 as the owner reconsidered it in SEN-Q-492
## R2): left of the place chip on its row, 8 apart, the same dark glass. A person 16 and the number of people in this
## layer, the player too (q(289)), in white 14 ExtraBold; 30 high, at least 52 wide. Shown only while in a room: hidden
## while connecting or reconnecting, the scene still one player's. The layer's drawer it opens (Block / Report, R1) comes
## with SEN-C-330; until then it takes no tap.
const PERSON := preload("res://assets/ui/kit_icons/count_person.svg")
const H := 30.0
const MIN_W := 52.0
const ICON := 16.0

var count := 0: set = set_count
var _label: Label

func _init() -> void:
	name = "People"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme_type_variation = UiTokens.PANEL_GLASS
	custom_minimum_size = Vector2(MIN_W, H)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", int(UiTokens.SPACE_S2))
	add_child(row)
	var icon := UiKit.icon(PERSON, ICON)
	icon.name = "Icon"
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.modulate = UiTokens.COLOR_TEXT_ON_DARK
	row.add_child(icon)
	_label = UiKit.label("", UiTokens.STYLE_C14_XB, UiTokens.COLOR_TEXT_ON_DARK)
	_label.name = "Count"
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_label)
	visible = false

func set_count(n: int) -> void:
	count = n
	if _label != null: _label.text = str(n)

func label() -> Label: return _label
