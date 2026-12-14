class_name UiSubTabs
extends Container
## A second row of tabs inside a panel's page (SEN-C-641, C-640 design v3 §2, owner SEN-Q-992): the bag's Items page
## `All · Seeds · Materials · Fish`. One level lighter than the band's capsules (UiPanelTabs): text over an underline.
## The row is SIZE_TOUCH_MIN high, across its whole width; each part is its title's width plus an even share of what is
## left (so the gaps between the titles are equal), the part's full height its touch area. The selected part's title in
## `text/primary` over a LINE_H capsule underline in `surface/tag` (the band's selected capsule), LINE_PAD wider than the
## title on each side and LINE_FROM_FOOT above the row's foot; the others' titles in `text/muted`; a 1 `border` hairline
## along the row's foot. The underline moves at once (no slide). Tapping another part emits `tab_selected(index)`; the
## caller shows that page and sets `selected`. No dots on these tabs.
## SEN-C-816 (design SEN-C-784 v5 A1: the bag's row with a fifth part, `Animals`, filling the 248 line): where the even
## share leaves a part's touch area under SIZE_TOUCH_MIN across, it reaches that wide, the wider parts giving way in
## proportion to what they have over it (touch_for); the titles and the underline stay where the even share puts them.

signal tab_selected(index: int)

## Configurable defaults (docs C-640 §2).
const LINE_H := 3.0
const LINE_PAD := 10.0
const LINE_FROM_FOOT := 4.0
const HAIRLINE := 1.0

var selected := 0: set = set_selected
var _parts: Array[Button] = []
var _font: Font
var _fs := 14

func _init(titles: Array = []) -> void:
	name = "SubTabs"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var th := UiKit.theme()
	_font = th.get_font(&"font", UiTokens.STYLE_TYPE_LABEL)
	_fs = th.get_font_size(&"font_size", UiTokens.STYLE_TYPE_LABEL)
	custom_minimum_size = Vector2(0, UiTokens.SIZE_TOUCH_MIN)
	for i in titles.size():
		var part := _Part.new(str(titles[i]), self)
		part.name = "SubTab_%s" % str(titles[i])
		part.pressed.connect(func(): if i != selected: tab_selected.emit(i))
		_parts.append(part)
		add_child(part)
	set_selected(0)

func set_selected(v: int) -> void:
	selected = v
	for i in _parts.size():
		_parts[i].on = i == v
		_parts[i].queue_redraw()

## The part at `index` (its `text` is the title), or null.
func tab(index: int) -> Button: return _parts[index] if index >= 0 and index < _parts.size() else null
func count() -> int: return _parts.size()

## A title's width in the row's type.
func text_w(title: String) -> float:
	return _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x if _font != null else 0.0

## The parts' rects across `width`: each its title plus an even share of the rest. SEN-C-777 (the bag's fifth page, `Goods`):
## a part that would be narrower than SIZE_TOUCH_MIN is that wide, the others sharing what is left evenly.
func parts_for(width: float) -> Array[Rect2]:
	var widths: Array[float] = []
	for p in _parts: widths.append(text_w(p.text))
	var fixed := {}
	for _round in _parts.size() + 1:
		var free := width
		var total := 0.0
		for i in _parts.size():
			if fixed.has(i): free -= UiTokens.SIZE_TOUCH_MIN
			else: total += text_w(_parts[i].text)
		var share := maxi(1, _parts.size() - fixed.size())
		var pad := (free - total) / float(share)
		var grew := false
		for i in _parts.size():
			widths[i] = UiTokens.SIZE_TOUCH_MIN if fixed.has(i) else text_w(_parts[i].text) + pad
			if not fixed.has(i) and widths[i] < UiTokens.SIZE_TOUCH_MIN:
				fixed[i] = true
				grew = true
		if not grew: break
	var out: Array[Rect2] = []
	var x := 0.0
	for i in _parts.size():
		out.append(Rect2(x, 0.0, widths[i], size.y))
		x += widths[i]
	return out

## The parts' touch areas across `width`: parts_for's, each at least SIZE_TOUCH_MIN wide while the row has room, what a
## narrow part needs taken from the parts over it in proportion to their excess.
func touch_for(width: float) -> Array[Rect2]:
	var drawn := parts_for(width)
	var need := 0.0
	var spare := 0.0
	for r in drawn:
		need += maxf(0.0, UiTokens.SIZE_TOUCH_MIN - r.size.x)
		spare += maxf(0.0, r.size.x - UiTokens.SIZE_TOUCH_MIN)
	if need <= 0.0 or spare <= 0.0: return drawn
	var give := minf(1.0, need / spare)
	var out: Array[Rect2] = []
	var x := 0.0
	for r in drawn:
		var w := r.size.x
		if w < UiTokens.SIZE_TOUCH_MIN: w = UiTokens.SIZE_TOUCH_MIN if spare >= need else w + (UiTokens.SIZE_TOUCH_MIN - w) * spare / need
		else: w -= (w - UiTokens.SIZE_TOUCH_MIN) * give
		out.append(Rect2(x, 0.0, w, r.size.y))
		x += w
	return out

func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		var drawn := parts_for(size.x)
		var rects := touch_for(size.x)
		for i in _parts.size():
			fit_child_in_rect(_parts[i], rects[i])
			# the title's middle where the even share puts it, from the part's own left
			_parts[i].mid = drawn[i].get_center().x - rects[i].position.x
			_parts[i].share = drawn[i].size.x
		queue_redraw()

func _get_minimum_size() -> Vector2:
	var total := 0.0
	for p in _parts: total += text_w(p.text)
	return Vector2(ceilf(total), UiTokens.SIZE_TOUCH_MIN)

func _draw() -> void:
	draw_rect(Rect2(0.0, size.y - HAIRLINE, size.x, HAIRLINE), UiTokens.COLOR_BORDER)

class _Part extends Button:
	var on := false
	var row: UiSubTabs
	## Where the title's middle is across this part (its touch area may be wider than the title's share); -1 its middle.
	var mid := -1.0
	var share := -1.0

	func _init(title: String, row_: UiSubTabs) -> void:
		row = row_
		text = title
		focus_mode = Control.FOCUS_NONE
		flat = true
		auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # LOCK-23: the farm's words stay English
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		# The title is drawn here (_draw); the button only gives the part its touch area.
		for c in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color", &"font_focus_color"]:
			add_theme_color_override(c, Color.TRANSPARENT)
		custom_minimum_size = Vector2(0, UiTokens.SIZE_TOUCH_MIN)
		clip_text = true

	func _draw() -> void:
		var font := row._font
		var fs := row._fs
		if font == null: return
		var w := row.text_w(text)
		var c := mid if mid >= 0.0 else size.x * 0.5
		var base := (size.y - LINE_FROM_FOOT - LINE_H - font.get_height(fs)) * 0.5 + font.get_ascent(fs)
		draw_string(font, Vector2(c - w * 0.5, base), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			UiTokens.COLOR_TEXT_PRIMARY if on else UiTokens.COLOR_TEXT_MUTED)
		if not on: return
		var line := StyleBoxFlat.new()
		line.bg_color = UiTokens.COLOR_SURFACE_TAG
		line.set_corner_radius_all(int(ceilf(LINE_H * 0.5)))
		line.anti_aliasing = true
		var lw := minf(w + LINE_PAD * 2.0, (share if share >= 0.0 else size.x) - 4.0)
		draw_style_box(line, Rect2(c - lw * 0.5, size.y - LINE_FROM_FOOT - LINE_H, lw, LINE_H))
