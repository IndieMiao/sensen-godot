class_name UiPanelTabs
extends HBoxContainer
## Page tabs on a modal panel's band (C-302; SEN-C-294 R2, owner SEN-Q-462): they take the tag's place (LOCK-12 C-L4:
## hero, band, ✕ unchanged) and switch the panel's body between its pages, e.g. the bag's `Items · Blueprints`.
## A tab is a PILL_H capsule centred in a band-high touch area: the selected one the tag's dark `surface/tag` with white
## text (UiTagPill's look), the others a light capsule with ink text. A tab may carry a DOT_D blue dot at its top right
## (the bag's Blueprints tab: blueprints that can be placed now, the same condition as the Bag end's disc).
## Tapping another tab emits `tab_selected(index)`; the caller shows that page and sets `selected`.

signal tab_selected(index: int)

## Configurable defaults (SEN-C-294 README §6): the capsule 25 high (38 at 1.5×), its text 10 in on each side, 2 apart.
const PILL_H := 25.0
const PAD_X := 10.0
const GAP := 2
## The dot on a tab: `bar/blueprintDisc` (the blueprint paper's #4F7FB3), 8 across, its centre this far in from the
## capsule's corner. An unselected tab is the raised surface with the border.
const DOT_D := 8.0
const DOT_IN := 2.0
const DOT_COLOR := UiTokens.COLOR_BAR_BLUEPRINT_DISC
const LIGHT := UiTokens.COLOR_SURFACE_RAISED

var selected := 0: set = set_selected
var _tabs: Array[Button] = []
var _dots := {}

func _init(titles: Array = []) -> void:
	name = "Tabs"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", GAP)
	for i in titles.size():
		var tab := _Tab.new(str(titles[i]))
		tab.name = "Tab_%s" % str(titles[i])
		tab.pressed.connect(func(): if i != selected: tab_selected.emit(i))
		_tabs.append(tab)
		add_child(tab)
	set_selected(0)

func set_selected(v: int) -> void:
	selected = v
	for i in _tabs.size():
		_tabs[i].on = i == v
		_tabs[i].queue_redraw()

## The tab at `index` (its `text` is the title).
func tab(index: int) -> Button: return _tabs[index] if index >= 0 and index < _tabs.size() else null
func count() -> int: return _tabs.size()

## Shows or hides the blue dot on tab `index`.
func set_dot(index: int, shown: bool) -> void:
	if index < 0 or index >= _tabs.size(): return
	_tabs[index].dot = shown
	_tabs[index].queue_redraw()

func has_dot(index: int) -> bool: return index >= 0 and index < _tabs.size() and _tabs[index].dot

class _Tab extends Button:
	var on := false
	var dot := false

	func _init(title: String) -> void:
		text = title
		focus_mode = Control.FOCUS_NONE
		flat = true
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		# The text is drawn on the capsule (_draw); the button only sizes the touch area to it.
		for c in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color", &"font_focus_color"]:
			add_theme_color_override(c, Color.TRANSPARENT)
		var th := UiKit.theme()
		add_theme_font_override(&"font", th.get_font(&"font", UiTokens.STYLE_TYPE_LABEL_ON_DARK))
		add_theme_font_size_override(&"font_size", th.get_font_size(&"font_size", UiTokens.STYLE_TYPE_LABEL_ON_DARK))
		# The capsule: the text PAD_X in on each side (Button's own minimum counts the text alone).
		var font := th.get_font(&"font", UiTokens.STYLE_TYPE_LABEL_ON_DARK)
		var fs := th.get_font_size(&"font_size", UiTokens.STYLE_TYPE_LABEL_ON_DARK)
		var w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x if font != null else 0.0
		custom_minimum_size = Vector2(ceilf(w + PAD_X * 2.0), UiTokens.SIZE_TOUCH_MIN)
		UiMotion.press_feedback(self)

	func _draw() -> void:
		var r := Rect2(0.0, (size.y - PILL_H) * 0.5, size.x, PILL_H)
		var box := StyleBoxFlat.new()
		box.set_corner_radius_all(int(PILL_H * 0.5))
		box.anti_aliasing = true
		box.bg_color = UiTokens.COLOR_SURFACE_TAG if on else LIGHT
		if not on:
			box.border_color = UiTokens.COLOR_BORDER
			box.set_border_width_all(1)
		draw_style_box(box, r)
		var font := get_theme_font(&"font")
		var fs := get_theme_font_size(&"font_size")
		if font != null:
			var ink := UiTokens.COLOR_TEXT_ON_DARK if on else UiTokens.COLOR_HUD_CLAY_INK
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var base := r.position.y + (PILL_H - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
			draw_string(font, Vector2((size.x - w) * 0.5, base), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ink)
		if dot:
			draw_circle(Vector2(r.end.x - DOT_IN, r.position.y + DOT_IN), DOT_D * 0.5 + 1.0, Color.WHITE, true, -1.0, true)
			draw_circle(Vector2(r.end.x - DOT_IN, r.position.y + DOT_IN), DOT_D * 0.5, DOT_COLOR, true, -1.0, true)
