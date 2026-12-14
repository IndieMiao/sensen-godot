class_name UiModalPanel
extends Control
## UI v3 modal panel (C-P1–C-P4, C-L4; C-105): the bag-type panel over a `scrim/modal` scrim, full screen.
##   panel   288 wide, `surface/paper`, radius xl 20, e2 shadow; centred, its middle 4 % above the screen's
##   header  a `surface/header` band 40 high (top corners only)
##   hero    an 80 × 80 object 12 in from the left, over the band's top edge (C-86 art; an existing icon meanwhile)
##   tag     the panel's name in a UiTagPill right of the hero, centred on the band; C-302: or page tabs in its place
##           (set_tabs, UiPanelTabs: the bag's `Items · Blueprints`)
##   close   ✕ 14 in #555550, 44 hit area, 12 from the right, centred on the band
##   body    the caller's content, 28 / 20 / 24 in (top / sides / bottom)
## C-280: on a short screen the panel stays inside it — its top (the hero's over the band) under the safe area's top,
## its foot over the safe area's bottom, SCREEN_GAP from each while there is room — moving off the 4 % only when it
## must; taller than that, the part the caller gave scrolling() (the bag's slots) scrolls inside the panel and the band,
## ✕ and the rest stay put. SEN-C-665: `clear_top` (a HUD row the caller keeps in view) raises that top bound too.
## A scrim tap or ✕ emits `close_requested`; the caller calls close(), which plays M-05 and frees the node (input is
## released at once). open() plays M-04 (scrim 200 linear, panel ×0.88 → 1 in 260, back out, from its centre).
## SEN-C-684 (design SEN-C-682 D-1848 §1, owner SEN-Q-1079): `width` for a wider panel (the dynamic farm's counter and
## Scott's buy panels, 336), set_insets() for its sides and foot, and `keep_top`: once open its top stays where it opened
## and a change of height moves only its foot (the scrolling part gives way first; the top moves up only when even that
## is not enough to keep the foot on the screen).

signal close_requested
signal closed

const _HERO_OVER := 32.0      # the hero's top above the panel's (its bottom 8 under the band)
const _HERO_LEFT := 12.0
const _CLOSE_GLYPH := 14.0
const _CLOSE_STROKE := 2.5
const _CENTRE_ABOVE := 0.04   # C-L4: 4 % above the middle (the NPC card's 8 % is UiNpcCard's)
## M-06 stagger (C-185 P-01, C-186): the hero at 80, the name tag at 140, the slots from 120 each a grid step
## (MOTION_STAGGER_MS_GRID, 20) later, none after 200; each fades in over 120.
const STAGGER_HERO_MS := 80.0
const STAGGER_TAG_MS := 140.0
const STAGGER_ITEMS_FROM_MS := 120.0
const STAGGER_LAST_MS := 200.0
## C-280: the shortest a scrolling() part gets when the panel would not fit (a slot row and a half).
const SCROLL_MIN_H := 108.0
## C-280: the room kept between a panel moved to stay on the screen and the screen's (safe) edges, while it has some.
const SCREEN_GAP := float(UiTokens.SPACE_S4)
## C-280: how far the scrolling part's clip reaches past its sides (to the panel's edges), so the last column's counts show.
const SCROLL_BLEED := float(UiTokens.SIZE_PANEL_PAD)
## SEN-C-665: the room between clear_top's row and the panel's top (the hero, 32 over the band, then ends under the
## row's text: the Energy's value stays whole).
const CLEAR_GAP := float(UiTokens.SPACE_S5)

var title := "": set = set_title
var hero: Texture2D: set = set_hero
## The caller's content (inside the 28 / 20 / 24 margins).
var body: VBoxContainer
var scrim: ColorRect
## Panel frame (scaled by the motion); hero, tag and close sit on it.
var frame: Control
var closing := false
## SEN-C-665: where the caller's top HUD row ends (safe top included; 0 none): the panel's top stays CLEAR_GAP under
## it, moving off the 4 % like a short screen's (the farm's Energy on a 640 high screen once the Eat key shows).
var clear_top := 0.0: set = set_clear_top
## SEN-C-684: the panel's width (288 by default).
var width := float(UiTokens.SIZE_PANEL_W): set = set_width
## SEN-C-684: once open(), the top stays put and a height change moves the foot only.
var keep_top := false

var _box: PanelContainer
var _pad: MarginContainer
var _placed_top := 0.0         # SEN-C-684: the frame's top as last placed (panel coordinates)
var _kept_top := -1.0          # … and the one keep_top holds, from just after open(); -1 before
var _header: PanelContainer
var _hero: TextureRect
var _tag: UiTagPill
var _tabs: Control             # C-302: page tabs in the tag's place, or null
var _close: Button
var _scroll: ScrollContainer   # C-280: the part that gives way when the panel is taller than the screen
var _scroll_box: Control       # C-280: the scroll's place in the body (its height is the scroll's)
var _reveal: Control           # C-280: what the scrolling part keeps in view as its height changes, until a drag
var _revealed_h := -1.0        # … at the scroll's height it was last brought into view

func _init(title_ := "", hero_: Texture2D = null) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim = ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = UiTokens.COLOR_SCRIM_MODAL
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(_on_scrim_input)
	add_child(scrim)
	frame = Control.new()
	frame.name = "Panel"
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.anchor_left = 0.5
	frame.anchor_right = 0.5
	frame.anchor_top = 0.5 - _CENTRE_ABOVE
	frame.anchor_bottom = 0.5 - _CENTRE_ABOVE
	frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	frame.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(frame)
	_box = PanelContainer.new()
	_box.theme_type_variation = UiTokens.PANEL_MODAL_PANEL
	_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.minimum_size_changed.connect(_fit)
	frame.add_child(_box)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override(&"separation", 0)
	_box.add_child(col)
	_header = PanelContainer.new()
	_header.theme_type_variation = UiTokens.PANEL_PANEL_HEADER
	_header.custom_minimum_size.y = UiTokens.SIZE_PANEL_HEADER_H
	_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_header)
	_pad = MarginContainer.new()
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad.add_theme_constant_override(&"margin_top", int(UiTokens.SIZE_PANEL_PAD_TOP))
	col.add_child(_pad)
	set_insets(UiTokens.SIZE_PANEL_PAD, UiTokens.SPACE_S8)
	body = VBoxContainer.new()
	body.name = "Body"
	body.add_theme_constant_override(&"separation", int(UiTokens.SPACE_S5))
	_pad.add_child(body)
	_hero = UiKit.icon(null, UiTokens.SIZE_PANEL_HERO)
	_hero.name = "Hero"
	frame.add_child(_hero)
	_tag = UiTagPill.new()
	_tag.name = "Tag"
	frame.add_child(_tag)
	_tag.minimum_size_changed.connect(_place_parts)
	_close = _Close.new()
	_close.name = "Close"
	_close.pressed.connect(func(): if not closing: close_requested.emit())
	frame.add_child(_close)
	title = title_
	hero = hero_
	resized.connect(_fit)
	_fit()

func set_title(v: String) -> void:
	title = v
	if _tag != null: _tag.text = v

func set_hero(v: Texture2D) -> void:
	hero = v
	if _hero != null:
		_hero.texture = v
		_hero.visible = v != null
		_place_parts()

func set_clear_top(v: float) -> void:
	clear_top = v
	_fit()

func set_width(v: float) -> void:
	width = v
	_fit()

## SEN-C-684: the body's inset at the sides and the foot (20 / 24 by default; the top stays 28, the hero's room).
func set_insets(side: float, bottom: float) -> void:
	_pad.add_theme_constant_override(&"margin_left", int(side))
	_pad.add_theme_constant_override(&"margin_right", int(side))
	_pad.add_theme_constant_override(&"margin_bottom", int(bottom))

func close_button() -> Button: return _close
func tag() -> UiTagPill: return _tag
func tabs() -> Control: return _tabs

## C-302: page tabs (UiPanelTabs) in the tag's place, right of the hero, centred on the band; the tag hides.
func set_tabs(t: Control) -> void:
	if _tabs != null and _tabs != t: _tabs.queue_free()
	_tabs = t
	_tag.visible = t == null
	if t != null:
		frame.add_child(t)
		frame.move_child(_close, -1)
		t.minimum_size_changed.connect(_place_parts)
	_place_parts()
func hero_rect() -> TextureRect: return _hero
func header() -> Control: return _header
func scroll_part() -> ScrollContainer: return _scroll
## C-302: the scrolling() part's box in the body (what hides or shows that part with its clip), or null.
func scroll_box() -> Control: return _scroll_box

## C-280: puts `part` in the body inside a vertical scroll that is as tall as `part` while the panel fits the screen and
## gives way (down to SCROLL_MIN_H) when it does not. The scroll does not clip; a box SCROLL_BLEED wider on each side does
## (rows are cut at the scroll's top and bottom, a count past the last column's disc still shows). One per panel.
func scrolling(part: Control) -> ScrollContainer:
	_scroll_box = Control.new()
	_scroll_box.name = String(part.name) + "Box" if part.name != &"" else "ScrollBox"
	_scroll_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var clip := Control.new()
	clip.name = "Clip"
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.clip_contents = true
	clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip.offset_left = -SCROLL_BLEED
	clip.offset_right = SCROLL_BLEED
	_scroll_box.add_child(clip)
	_scroll = TouchScrollContainer.new()
	_scroll.name = String(part.name) + "Scroll" if part.name != &"" else "Scroll"
	_scroll.clip_contents = false
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER   # no bar: the grid keeps its 248
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.offset_left = SCROLL_BLEED
	_scroll.offset_right = -SCROLL_BLEED
	_scroll.add_child(part)
	clip.add_child(_scroll)
	body.add_child(_scroll_box)
	part.minimum_size_changed.connect(_fit)
	# After the sort, not in it: a scroll set while the container sorts would not move the rows (its re-sort is dropped).
	_scroll.sort_children.connect(func(): _show_reveal.call_deferred())
	_scroll.scroll_started.connect(func(): _reveal = null)   # the player's own drag wins
	_fit()
	return _scroll

## SEN-C-816: the height the scrolling() part's box has once the panel fits the screen (its content's, or less where it
## gives way); 0 without one. Fits the panel first, so it is current right after the part's content changed.
func scroll_height() -> float:
	if _scroll_box == null: return 0.0
	_fit()
	return _scroll_box.custom_minimum_size.y

## SEN-C-641 (C-640 §2.1): the scrolling() part back at its top, nothing kept in view (a page of it changed).
func scroll_to_top() -> void:
	_reveal = null
	if _scroll != null: _scroll.scroll_vertical = 0

## C-280: scrolls the scrolling() part so `c` (inside it) is in view, now and whenever the part's height changes after
## (the Eat key showing under the slots), until the player drags it.
func reveal(c: Control) -> void:
	_reveal = c
	_revealed_h = -1.0
	_show_reveal()

## M-04. Call once it is in the tree. SEN-C-684: with keep_top, the top it settles at over the next two frames (its
## wrapped lines measured at the panel's width) is the one it keeps.
func open() -> void:
	UiMotion.panel_in(frame, scrim)
	if keep_top and is_inside_tree(): _keep_top_soon()

func _keep_top_soon() -> void:
	for i in 2: await get_tree().process_frame
	if not is_inside_tree() or closing: return
	_fit()
	_kept_top = floorf(_placed_top)   # on a whole pixel: the room under it is whole too (no 0.5 nudge from a rounded size)
	_fit()

## SEN-C-684: the frame's top as placed now, in the panel's coordinates.
func frame_top() -> float: return _placed_top

## M-06, with open(): the hero, the tag and `items` (the body's slots) fade in one after another (STAGGER_*). Reduced:
## they are simply there. Container children keep their layout; only their opacity moves.
func stagger(items: Array = []) -> void:
	_stagger(items, [[_hero, STAGGER_HERO_MS], [_tabs if _tabs != null else _tag, STAGGER_TAG_MS]])

## SEN-C-641 (C-640 §2): M-06 for `items` alone, as on opening — a page of the body changed (the bag's second-row tabs),
## the hero and the band staying as they are.
func stagger_items(items: Array) -> void:
	_stagger(items, [])

func _stagger(items: Array, parts: Array) -> void:
	if not is_inside_tree() or UiMotion.reduced: return
	for i in items.size():
		parts.append([items[i], minf(STAGGER_ITEMS_FROM_MS + UiTokens.MOTION_STAGGER_MS_GRID * i, STAGGER_LAST_MS)])
	for part in parts:
		if not is_instance_valid(part[0]): continue   # freed meanwhile (a list rebuilt before the panel came in)
		var c := part[0] as CanvasItem
		if c == null: continue
		c.modulate.a = 0.0
		var tw := UiMotion.tween(c, UiTokens.MOTION_EASING_STANDARD)
		tw.tween_interval(UiMotion.secs(float(part[1])))
		tw.tween_property(c, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))

## M-05, then `closed` and the node frees itself. Touches go through at once.
func close() -> void:
	if closing: return
	closing = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_input(frame, false)
	if not is_inside_tree():
		closed.emit()
		queue_free()
		return
	UiMotion.panel_out(frame, scrim, func():
		closed.emit()
		queue_free())

func _set_input(n: Node, on: bool) -> void:
	for c in n.get_children():
		if c is Control: (c as Control).mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		_set_input(c, on)

func _fit() -> void:
	if _box == null: return
	var content := 0.0
	if _scroll != null and _scroll.get_child_count() > 0:
		content = (_scroll.get_child(0) as Control).get_combined_minimum_size().y
		_scroll_box.custom_minimum_size.y = content
	var want := _box.get_combined_minimum_size()
	var view := size.y
	var top := over_top()
	# SEN-C-684: a kept top leaves the room under it (the foot moves, not the top).
	var kept := keep_top and _kept_top >= 0.0 and view > 0.0
	var room := view - (maxf(top, _kept_top) if kept else top) - over_bottom()
	# A panel just over the room takes the two gaps first; only past them does the scrolling part give way.
	var tight := not kept and want.y > room and want.y <= room + 2.0 * SCREEN_GAP
	if _scroll != null and view > 0.0 and want.y > room + (0.0 if kept else 2.0 * SCREEN_GAP):
		_scroll_box.custom_minimum_size.y = maxf(minf(content, SCROLL_MIN_H), content - (want.y - room))
		want = _box.get_combined_minimum_size()
	frame.custom_minimum_size = Vector2(width, want.y)
	# C-L4's centre 4 % above the middle, moved down (or up) just enough to keep the panel on the screen.
	var shift := 0.0
	if view > 0.0:
		var from := view * (0.5 - _CENTRE_ABOVE) - want.y * 0.5
		var to := clampf(from, top, maxf(top, view - over_bottom() - want.y))
		if tight: to = top - SCREEN_GAP + (room + 2.0 * SCREEN_GAP - want.y) * 0.5
		if kept: to = clampf(_kept_top, top, maxf(top, view - over_bottom() - want.y))
		shift = to - from
		_placed_top = to
	frame.offset_top = shift
	frame.offset_bottom = shift
	_place_parts()

## C-280: the least the panel's top sits under the screen's: the safe area's top, SCREEN_GAP and the hero's 32 over the band.
## SEN-C-665: and CLEAR_GAP under clear_top (the hero may reach over that row's lower part, as it does at the 4 %).
func over_top() -> float:
	return maxf(_safe_inset(true) + SCREEN_GAP + (_HERO_OVER if _hero != null and _hero.visible else 0.0),
		clear_top + CLEAR_GAP if clear_top > 0.0 else 0.0)

## C-280: the least the panel's foot sits over the screen's: the safe area's bottom and SCREEN_GAP.
func over_bottom() -> float:
	return _safe_inset(false) + SCREEN_GAP

## The system inset (status bar, gesture bar) in UI units; 0 on desktop (as ParcelFarming._safe_top / _safe_bottom).
func _safe_inset(top: bool) -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	var m := UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0)
	return m.y if top else m.w

func _show_reveal() -> void:
	if _scroll == null or _reveal == null: return
	if not is_instance_valid(_reveal) or not _scroll.is_ancestor_of(_reveal):
		_reveal = null
		return
	var y := 0.0
	var n: Node = _reveal
	while n != null and n.get_parent() != _scroll:
		y += (n as Control).position.y
		n = n.get_parent()
	# Once per height (a sort follows every scroll step too): the wheel or a fling may move it on afterwards.
	var h := _scroll.size.y
	if h <= 0.0 or is_equal_approx(h, _revealed_h): return
	if y < _scroll.scroll_vertical: _scroll.scroll_vertical = int(y)
	elif y + _reveal.size.y > _scroll.scroll_vertical + h: _scroll.scroll_vertical = int(ceilf(y + _reveal.size.y - h))
	if y >= _scroll.scroll_vertical - 0.5 and y + _reveal.size.y <= _scroll.scroll_vertical + h + 0.5: _revealed_h = h

func _place_parts() -> void:
	if frame == null or _close == null: return
	var band := UiTokens.SIZE_PANEL_HEADER_H
	var left := _HERO_LEFT
	if _hero.visible:
		_hero.position = Vector2(_HERO_LEFT, band + UiTokens.SPACE_S4 - UiTokens.SIZE_PANEL_HERO)
		left = _HERO_LEFT + UiTokens.SIZE_PANEL_HERO
	else: left = UiTokens.SIZE_PANEL_PAD
	var tag_size := _tag.get_combined_minimum_size()
	_tag.size = tag_size
	_tag.position = Vector2(left, (band - tag_size.y) * 0.5)
	if _tabs != null:
		var tabs_size := _tabs.get_combined_minimum_size()
		_tabs.size = tabs_size
		_tabs.position = Vector2(left, (band - tabs_size.y) * 0.5)
	var hit := UiTokens.SIZE_TOUCH_MIN
	_close.size = Vector2(hit, hit)
	_close.position = Vector2(width - UiTokens.SPACE_S5 - _CLOSE_GLYPH * 0.5 - hit * 0.5, band * 0.5 - hit * 0.5)

func _on_scrim_input(e: InputEvent) -> void:
	var released: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) \
		or (e is InputEventScreenTouch and not e.pressed and not DisplayServer.is_touchscreen_available())
	if not released: return
	scrim.accept_event()
	if not closing: close_requested.emit()

## ✕ 14 drawn in #555550 (C-I5: a glyph, not generated art) in a 44 transparent hit area.
class _Close extends Button:
	func _init() -> void:
		focus_mode = Control.FOCUS_NONE
		flat = true
		for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		UiMotion.press_feedback(self)

	func _draw() -> void:
		var c := size * 0.5
		var h := UiModalPanel._CLOSE_GLYPH * 0.5
		draw_line(c + Vector2(-h, -h), c + Vector2(h, h), UiTokens.COLOR_CLOSE_GLYPH, UiModalPanel._CLOSE_STROKE, true)
		draw_line(c + Vector2(-h, h), c + Vector2(h, -h), UiTokens.COLOR_CLOSE_GLYPH, UiModalPanel._CLOSE_STROKE, true)
