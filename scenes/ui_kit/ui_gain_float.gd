class_name UiGainFloat
extends HBoxContainer
## UI v3 harvest float (C-W5 / M-10, C-105): the item's 24 icon and its line (`+3 Carrot Seeds`) in `TypeFloat`, white
## ExtraBold 14 with a 2 px `float/outline`, over the scene with no backing. Other tones take the v3 float colours
## (coins, energy cost / gain, XP, affinity). play(at, index): pops ×0.6 → 1 in 120, rises 40 over 800, holds to 480
## and fades in 320; a group's lines start 90 ms apart with ±6 px of x, at most 4 (UiMotion.float_text). Frees itself.
## Never takes input. The main farm's floats (UiFloatText, cream pills) are unchanged.
## C-186 (C-185 MS-06): the 2 px outline reads OUTLINE_ALPHA (0.75, the token's 0.55 was faint over bright sand, C-185
## §7); the farm merges the same item into a line still up (`+3 Carrot`) and a fifth kind into the newest line.
## C-238 (W-943, the stored sheep pen's `+1 Sheep Pen Blueprint` cut off at the right edge): play() keeps the line
## SPACE_PAGE inside its parent's width (the viewport's when the parent is not a Control), sliding it in from an edge.
## C-276 (C-238's V-955): a merge after play() (`+5 Carrot`, a fifth kind joining the line) widens it to the right; set_text
## then slides it back in by its new width (keep_on_screen). A line that still fits keeps its place.

enum Tone { ITEM, COINS, ENERGY_COST, ENERGY_GAIN, XP, AFFINITY }

const TONE_COLORS := {
	Tone.ITEM: UiTokens.COLOR_FLOAT_DEFAULT, Tone.COINS: UiTokens.COLOR_FLOAT_COINS_V3,
	Tone.ENERGY_COST: UiTokens.COLOR_FLOAT_ENERGY_COST_V3, Tone.ENERGY_GAIN: UiTokens.COLOR_FLOAT_ENERGY_GAIN_V3,
	Tone.XP: UiTokens.COLOR_FLOAT_XP_V3, Tone.AFFINITY: UiTokens.COLOR_FLOAT_AFFINITY_V3,
}
const _ICON := 24.0
## C-683: a line's height, its 24 icon's (the TypeFloat line beside it is shorter): what a stack of lines takes.
const LINE_HEIGHT := _ICON
## The float outline's opacity over the scene (C-185 §7 suggested 0.55 → 0.75; a value, not a new style).
const OUTLINE_ALPHA := 0.75

var text := "": set = set_text
var _label: Label
var _icon: TextureRect
var _played := false

func _init(text_ := "", tone := Tone.ITEM, icon_: Texture2D = null) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", int(UiTokens.SPACE_S2))
	_icon = UiKit.icon(icon_, _ICON)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_icon.visible = icon_ != null
	add_child(_icon)
	_label = UiKit.label("", UiTokens.STYLE_TYPE_FLOAT, TONE_COLORS[tone])
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override(&"font_outline_color", Color(UiTokens.COLOR_FLOAT_OUTLINE, OUTLINE_ALPHA))
	add_child(_label)
	text = text_

func set_text(v: String) -> void:
	text = v
	if _label == null: return
	_label.text = v
	if _played: keep_on_screen()

func label() -> Label: return _label

## The icon showing beside the line (null without one).
func icon() -> Texture2D: return _icon.texture if _icon.visible else null

## Still up (it frees itself when its fade ends): a merge may change its text.
func showing() -> bool: return is_inside_tree() and not is_queued_for_deletion()

## `at` = the bottom centre of where it shows, in the parent's space (the caller puts it 40 above the object).
## Lines past the fourth of a group (index ≥ 4) are not shown: the caller merges them (M-10).
func play(at: Vector2, index := 0) -> Tween:
	if index >= UiMotion.FLOAT_STACK_MAX:
		queue_free()
		return null
	size = get_combined_minimum_size()
	_played = true
	return UiMotion.float_text(self, Vector2(on_screen_x(at.x), at.y), index)

## C-276: after the text changes on a line already up, size it to the new text and move it in just enough that it stays
## SPACE_PAGE inside the parent's width (a line wider than that room is centred on it). A line that still fits keeps its
## x; the rise (position:y) and fade carry on.
func keep_on_screen() -> void:
	size = get_combined_minimum_size()
	pivot_offset.x = size.x * 0.5
	var room := _room()
	if room <= 0.0: return
	var edge := float(UiTokens.SPACE_PAGE)
	if size.x + edge * 2.0 >= room:
		position.x = (room - size.x) * 0.5
	else:
		position.x = clampf(position.x, edge, room - edge - size.x)

## `x` (the line's centre) moved in just enough that the whole line stays SPACE_PAGE inside the parent's width; a line
## wider than that room stays centred on the room. The ±6 group jitter stays inside the margin.
func on_screen_x(x: float) -> float:
	var room := _room()
	if room <= 0.0: return x
	var half := size.x * 0.5
	var edge := float(UiTokens.SPACE_PAGE)
	if half * 2.0 + edge * 2.0 >= room: return room * 0.5
	return clampf(x, edge + half, room - edge - half)

## The width the line stays inside: its parent's, else the viewport's (0 when it is not in the tree).
func _room() -> float:
	var parent := get_parent()
	if parent is Control and (parent as Control).size.x > 0.0: return (parent as Control).size.x
	return get_viewport_rect().size.x if is_inside_tree() else 0.0
