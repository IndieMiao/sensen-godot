class_name UiSecondAction
extends Button
## The secondary action capsule (C-302; SEN-C-294 R4, owner SEN-Q-462): when the target in front has a second action,
## a small clay capsule left of the main action key (LOCK-02's key itself unchanged) with the action's icon and verb;
## a tap does that action. The owner shows it only while the target has the action and hides it once the player leaves.
## Its first user is Flatten on tilled soil (C-292): the hoe and `Flatten`.
## Configurable defaults (SEN-C-294 README §6): the capsule CAPSULE_H high (46 at 1.5×) in a SIZE_TOUCH_MIN touch area,
## the icon ICON across, PAD_X in on each side, GAP between icon and verb; the clay face of the bar's end tiles.

const CAPSULE_H := 30.0
const ICON := 18.0
const PAD_X := 10.0
const GAP := 4.0

var verb := "": set = set_verb
var glyph: Texture2D: set = set_glyph
var _icon: TextureRect
var _label: Label

func _init() -> void:
	name = "SecondAction"
	focus_mode = Control.FOCUS_NONE
	theme = UiKit.theme()
	var inset := (UiTokens.SIZE_TOUCH_MIN - CAPSULE_H) * 0.5
	var up := UiClay.face(CAPSULE_H * 0.5, UiTokens.COLOR_BAR_END_TILE)
	var down := UiClay.face_pressed(CAPSULE_H * 0.5)
	for box: StyleBoxFlat in [up, down]:
		box.expand_margin_top = -inset
		box.expand_margin_bottom = -inset
	for st in [&"normal", &"hover", &"focus", &"disabled"]: add_theme_stylebox_override(st, up)
	for st in [&"pressed", &"hover_pressed"]: add_theme_stylebox_override(st, down)
	_icon = UiKit.icon(null, ICON)
	_icon.name = "Icon"
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	_label = UiKit.label("", UiTokens.STYLE_C13_B, UiTokens.COLOR_HUD_CLAY_INK)
	_label.name = "Verb"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_label)
	visible = false
	UiMotion.press_feedback(self)
	_layout()

func set_verb(v: String) -> void:
	verb = v
	if _label != null: _label.text = v
	_layout()

func set_glyph(v: Texture2D) -> void:
	glyph = v
	if _icon != null: _icon.texture = v
	_layout()

func label() -> Label: return _label

func _layout() -> void:
	if _label == null: return
	var text_w := _label.get_combined_minimum_size().x
	var w := PAD_X * 2.0 + ICON + GAP + text_w
	custom_minimum_size = Vector2(ceilf(w), UiTokens.SIZE_TOUCH_MIN)
	size = custom_minimum_size
	_icon.position = Vector2(PAD_X, (UiTokens.SIZE_TOUCH_MIN - ICON) * 0.5)
	_icon.size = Vector2(ICON, ICON)
	_label.position = Vector2(PAD_X + ICON + GAP, 0.0)
	_label.size = Vector2(text_w, UiTokens.SIZE_TOUCH_MIN)
