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
## SEN-C-816 (owner SEN-Q-1350, LOCK-12: C-777's `Goods` and this card's `Animals` make six, past the 248 line at
## SIZE_TOUCH_MIN a part): where the parts at their own width (the title plus PART_PAD each side, at least
## SIZE_TOUCH_MIN) are wider than the row, the row scrolls sideways (scrolls): a drag past TAP_SLOP moves it with the
## finger and the part it began on does not fire; an edge with parts past it fades (FADE, the panel's paper); setting
## `selected` brings that part into view at once. Where they fit, the row is laid out as above.
## SEN-C-816 (V-2958, SEN-Q-1350's "the right edge fades: there is more"): a scrolling row's clip reaches `bleed` past its
## sides (the caller's panel padding, as UiModalPanel.scrolling's); at rest its first part starts at the row's own left,
## so at the start the part past the right edge shows a piece of its title under the fade instead of bare paper.

signal tab_selected(index: int)

## Configurable defaults (docs C-640 §2).
const LINE_H := 3.0
const LINE_PAD := 10.0
const LINE_FROM_FOOT := 4.0
const HAIRLINE := 1.0
const PART_PAD := 12.0
const FADE := 24.0

var scroll_x := 0.0: set = set_scroll_x
## How far a scrolling row shows past its sides (its clip, _strip); 0 where the parts fit.
var bleed := 0.0: set = set_bleed

var selected := 0: set = set_selected
var _parts: Array[Button] = []
var _font: Font
var _fs := 14
var _press_x := INF
var _dragged := false
var _reveal := true
var _fade_left: TextureRect
var _fade_right: TextureRect
var _strip: Control   # the parts and the fades, clipped (bleed past the row's sides while it scrolls)

func _init(titles: Array = []) -> void:
	name = "SubTabs"
	mouse_filter = Control.MOUSE_FILTER_PASS   # the parts pass a drag on to the row (_gui_input)
	_strip = Control.new()
	_strip.name = "Strip"
	_strip.clip_contents = true
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strip)
	var th := UiKit.theme()
	_font = th.get_font(&"font", UiTokens.STYLE_TYPE_LABEL)
	_fs = th.get_font_size(&"font_size", UiTokens.STYLE_TYPE_LABEL)
	custom_minimum_size = Vector2(0, UiTokens.SIZE_TOUCH_MIN)
	for i in titles.size():
		var part := _Part.new(str(titles[i]), self)
		part.name = "SubTab_%s" % str(titles[i])
		part.pressed.connect(func(): if i != selected and not _dragged: tab_selected.emit(i))
		_parts.append(part)
		_strip.add_child(part)
	_fade_left = _fade(true)
	_fade_right = _fade(false)
	set_selected(0)

func set_selected(v: int) -> void:
	selected = v
	for i in _parts.size():
		_parts[i].on = i == v
		_parts[i].queue_redraw()
	_reveal = true
	queue_sort()

func set_scroll_x(v: float) -> void:
	scroll_x = clampf(v, 0.0, max_scroll())
	queue_sort()

func set_bleed(v: float) -> void:
	bleed = maxf(0.0, v)
	_reveal = true
	queue_sort()

## How far the parts show past the row's sides now: `bleed` while it scrolls, else 0.
func reach() -> float: return bleed if scrolls() else 0.0

## The part at `index` (its `text` is the title), or null.
func tab(index: int) -> Button: return _parts[index] if index >= 0 and index < _parts.size() else null
func count() -> int: return _parts.size()

## The part at `index`'s rect in the row's own coordinates, after the scroll (past 0 or size.x: in the bleed or hidden).
func shown(index: int) -> Rect2:
	var t := tab(index)
	return Rect2(t.position + _strip.position, t.size) if t != null else Rect2()

## A title's width in the row's type.
func text_w(title: String) -> float:
	return _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs).x if _font != null else 0.0

## A part's own width: its title plus PART_PAD each side, at least SIZE_TOUCH_MIN.
func own_w(title: String) -> float:
	return maxf(UiTokens.SIZE_TOUCH_MIN, text_w(title) + PART_PAD * 2.0)

## Whether the parts at their own width are wider than `width` (the row scrolls).
func scrolls_at(width: float) -> bool:
	var total := 0.0
	for p in _parts: total += own_w(p.text)
	return total > width + 0.5

func scrolls() -> bool: return scrolls_at(size.x)

## How far the row scrolls: the parts past its width (0 where they fit).
func max_scroll() -> float:
	if not scrolls(): return 0.0
	var total := 0.0
	for p in _parts: total += own_w(p.text)
	return maxf(0.0, total - size.x)

## The parts' rects across `width`, before the scroll: where the parts at their own width do not fit, each at its own
## width from the row's left. Else each its title plus an even share of the rest. SEN-C-777 (the bag's fifth page, `Goods`):
## a part that would be narrower than SIZE_TOUCH_MIN is that wide, the others sharing what is left evenly.
func parts_for(width: float) -> Array[Rect2]:
	if scrolls_at(width):
		var own: Array[Rect2] = []
		var at := 0.0
		for p in _parts:
			own.append(Rect2(at, 0.0, own_w(p.text), size.y))
			at += own_w(p.text)
		return own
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
	if scrolls_at(width): return drawn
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
	if what == NOTIFICATION_RESIZED:
		_reveal = true
	elif what == NOTIFICATION_SORT_CHILDREN:
		var drawn := parts_for(size.x)
		var rects := touch_for(size.x)
		if _reveal and size.x > 0.0 and selected >= 0 and selected < rects.size():
			_reveal = false
			# the selected part clear of the fades where it can be (none past the first and the last part)
			var r := rects[selected]
			var at := scroll_x
			if at > r.position.x + reach() - FADE: at = r.position.x + reach() - FADE
			if at < r.end.x - reach() + FADE - size.x: at = r.end.x - reach() + FADE - size.x
			scroll_x = at   # clamped
		scroll_x = scroll_x
		var b := reach()
		_strip.position = Vector2(-b, 0.0)
		_strip.size = Vector2(size.x + 2.0 * b, size.y)
		for i in _parts.size():
			_parts[i].position = rects[i].position + Vector2(b - scroll_x, 0.0)
			_parts[i].size = rects[i].size
			# the title's middle where the even share puts it, from the part's own left
			_parts[i].mid = drawn[i].get_center().x - rects[i].position.x
			_parts[i].share = drawn[i].size.x
		var fade_h := maxf(0.0, size.y - HAIRLINE)
		_fade_left.position = Vector2.ZERO
		_fade_right.position = Vector2(_strip.size.x - FADE, 0.0)
		for f in [_fade_left, _fade_right]: (f as TextureRect).size = Vector2(FADE, fade_h)
		_fade_left.visible = scroll_x > 0.5
		_fade_right.visible = scroll_x < max_scroll() - 0.5
		queue_redraw()

## A drag along the row (from a part: they pass it on) past TAP_SLOP scrolls it with the finger; the part it began on
## does not fire on release (its `pressed` reads _dragged; the release reaches the part first, then the row).
func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_press_x = e.position.x if e.pressed else INF
		_dragged = false
	elif e is InputEventMouseMotion and _press_x != INF and max_scroll() > 0.0:
		if not _dragged and absf(e.position.x - _press_x) > GestureArbiter.TAP_SLOP: _dragged = true
		if _dragged:
			scroll_x = scroll_x - e.relative.x
			accept_event()

## It scrolls where the parts do not fit, so it asks no width of its own.
func _get_minimum_size() -> Vector2:
	return Vector2(0.0, UiTokens.SIZE_TOUCH_MIN)

## An edge's fade, the panel's paper to clear over FADE: shown while parts are past that edge.
func _fade(left: bool) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, UiTokens.COLOR_SURFACE_PAPER if left else Color(UiTokens.COLOR_SURFACE_PAPER, 0.0))
	g.set_color(1, Color(UiTokens.COLOR_SURFACE_PAPER, 0.0) if left else UiTokens.COLOR_SURFACE_PAPER)
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(1, 0)
	tex.width = int(FADE)
	tex.height = 4
	var r := TextureRect.new()
	r.name = "FadeLeft" if left else "FadeRight"
	r.texture = tex
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.visible = false
	_strip.add_child(r)
	return r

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
		mouse_filter = Control.MOUSE_FILTER_PASS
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
