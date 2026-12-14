extends PanelContainer
## SEN-C-818 (design SEN-C-799 v4 §1.5, owner SEN-Q-1290 A): the lock pill at a bag slot's or a counter cell's top left — an 18
## high `surface/raised` capsule with a hairline, the closed lock (F-07 LockToggle's lock_closed.svg) 10 and the locked count
## in `type/micro` text ink (`🔒5`). It writes the lock itself, whatever is held (24 locked of 12 reads `24`). Not the slot's
## LOCKED state (a slot not open yet): a locked item still taps, eats and uses as before. `count` 0 hides it.

const LOCK_GLYPH := preload("res://assets/ui/kit_icons/lock_closed.svg")
const HEIGHT := 18.0
const GLYPH := 10.0

var count := 0: set = set_count
var _label: Label

func _init(count_ := 0) -> void:
	name = "LockPill"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size.y = HEIGHT
	add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, HEIGHT * 0.5, UiTokens.COLOR_BORDER,
		UiTokens.STROKE_DEFAULT).with_margins(5.0, 1.0, 6.0, 1.0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(row)
	var g := UiKit.icon(LOCK_GLYPH, GLYPH)
	g.name = "Lock"
	g.modulate = UiTokens.COLOR_TEXT_PRIMARY
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	_label = UiKit.label("", UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_PRIMARY)
	_label.name = "Count"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_label)
	count = count_

func set_count(v: int) -> void:
	count = maxi(0, v)
	if _label == null: return
	_label.text = str(count)
	visible = count > 0
	reset_size()

## Its own size whenever its theme arrives or changes (a pill made before its cell is in the tree measured without it).
func _notification(what: int) -> void:
	if what in [NOTIFICATION_THEME_CHANGED, NOTIFICATION_ENTER_TREE, NOTIFICATION_VISIBILITY_CHANGED]: _fit.call_deferred()

func _fit() -> void:
	if is_inside_tree(): size = get_combined_minimum_size()

func text() -> String: return _label.text if _label != null else ""
