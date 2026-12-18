class_name ToastLayer
extends Control
## Non-modal toast (SGODOT-211, WP7-B F-08 §3), with the q(49) ⑤ rules (SGODOT-233): one at a time, a new toast
## replaces the one showing; the same sentence again within REPEAT_MS only keeps it up longer (it does not pop
## again). Never blocks input except the toast itself (tap to dismiss early). Duration = MOTION_TOAST_BASE_MS +
## MOTION_TOAST_PER20_CHARS_MS per 20 characters, capped at MOTION_TOAST_MAX_MS, unless the caller gives seconds.
## Look: Toast R1 (1178:82265): Success a light green fill and edge with the check, Info the cream surface with the
## info glyph, Refused / Error a light red fill and edge with the alert glyph; the text in ExtraBold 14 ink. An
## optional action (`Open bag ›`, §4.8.6 Creel full) sits under the text and emits action_pressed.
## Placement (WP2 D-01, user-confirmed 2026-10-07 on SGODOT-202): the toast's bottom edge sits
## SPACE_OVERLAY_BODY above an anchor's top edge, left-aligned at SPACE_PAGE and WIDTH wide, so it stays
## clear of the main action key on the right and of the quick bar below. In a scene the anchor is the quick
## bar (default, from tokens); while a drawer is open, anchor_above() its fixed decision area and pass null
## when it closes. The toast grows upward from that edge. Confirmation-type feedback uses an info sheet.
## C-186 (C-185 §3.5 O-02, MS-18): v3 skin — white `surface/raised`, radius 16, no edge, e3 shadow; a 24 disc on the
## left: success `action/primary` with a check, info `phone/accent` with an "i", refused / error `action/danger` with a
## "!"; a `Received … ×N` toast may show the item's icon in its place (show_toast's `icon`). Motion: in from y + 12 and
## ×0.96 with a fade, 200 back-out; out up 8 with a fade, 160 cubic-in; a replaced toast fades out in 120 while the new
## one comes in. The motion is drawn by a vertex shader (MOTION_SHADER), so the card's rect — where it sits, what a tap
## hits, what hosts measure — is always the settled one. Reduced motion: 120 fades. Text, lengths and rules unchanged.
## C-402 (SEN-C-327 D-819 4B, 4D, 4F, 5B): anchor_pill() turns a layer's toast into the farm visits' notice — the place
## chip's dark glass (`COLOR_GLASS_FILL_STRONG`) as a full-round pill, centred, as wide as its sentence on one line (it
## wraps only past the screen's width less SPACE_PAGE each side), its top edge at a given y and below any of the given
## controls showing (the farm's guide bar). Info's disc is white with an ink "i"; the others keep their tone. Only the
## layers that ask for it change; durations and rules are the same.
## C-561 (SEN-C-515 D-1388 5C): anchor_pill_foot() is the same pill with its bottom edge a given distance over the layer's
## foot (a full-screen page without an input bar: the Friends page), so it covers nothing at the page's top.
## C-565 (SEN-C-515 D-1388 2B): keep_clear_of() names controls the pill makes way for only where it would meet them
## (a room's name card): the pill stays in its place over them, and goes just under one that reaches into that place.
## C-572 (C-530's V-1988): anchor_above(…, fit) lets a card grow past its width to keep its sentence on one line, up to
## the screen less SPACE_PAGE each side (a room chat drawer's `Slow down · try again in 4s` on a 360 wide phone).

signal shown(text: String, severity: Severity)
## The toast's action (its text, e.g. "Open bag") was tapped; the toast closes.
signal action_pressed(action: String)

enum Severity { SUCCESS, INFO, REFUSED, ERROR }

## The same sentence again within this long only keeps the toast up (q(49) ⑤).
const REPEAT_MS := 2000
## Toast · R1 width (Figma 1178:82265, WP2 accepted; both placement demos 1182:82260 use it).
const WIDTH := UiTokens.SIZE_TOAST_W
## At the foot of a drawer with no decision area (q(16); GUESTBOOK-DELETED, 不知火舞 a414d0da): 232 wide. A constant
## until the next token export adds it.
const NARROW_WIDTH := 232.0
const _GLYPHS := {
	Severity.SUCCESS: preload("res://assets/ui/kit_icons/success.svg"),
	Severity.INFO: preload("res://assets/ui/kit_icons/info.svg"),
	Severity.REFUSED: preload("res://assets/ui/kit_icons/alert.svg"),
	Severity.ERROR: preload("res://assets/ui/kit_icons/alert.svg"),
}
const _ICON_GAP := 8.0   # the 24 disc, then the text
## C-891: a toast saying a player's name (`Blocked 测试C`, `You and 测试C are friends now`) where the system has no
## Chinese face (iOS) draws its text as C-888's names do.
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
## Draws the card offset and scaled about `pivot` (canvas space) without moving the Control (C-186, MS-18).
const MOTION_SHADER := """shader_type canvas_item;
uniform vec2 pivot = vec2(0.0);
uniform float amount = 1.0;
uniform vec2 offset = vec2(0.0);
void vertex() {
	vec2 w = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	w = pivot + (w - pivot) * amount + offset;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 0.0, 1.0)).xy;
}
"""
static var _shader: Shader
## The first material on MOTION_SHADER compiles it, on the main thread; kept for as long as the game runs.
static var _compiled: ShaderMaterial

## Compiles MOTION_SHADER once, before a layer's first _ready (C-338: the farm compiles it a frame before its controls
## are built, so a cold entry's controls frame does not also compile a shader).
static func prepare() -> void:
	if _shader != null: return
	_shader = Shader.new()
	_shader.code = MOTION_SHADER
	_compiled = ShaderMaterial.new()
	_compiled.shader = _shader
const _LINE_GAP := 4.0
## C-402 (4D): the pill under a control it keeps clear of (the guide bar), and its padding left and right.
const PILL_GAP := UiTokens.SPACE_S4
const PILL_PAD_X := UiTokens.SPACE_PAGE

var _anchor: WeakRef
## anchor_pill(): the dark glass pill, its top edge at `_pill_top` and under `_pill_below`'s showing controls.
var _pill := false
var _pill_top := 0.0
var _pill_below: Array = []
var _pill_foot := -1.0   # anchor_pill_foot: the pill's bottom edge this far over the layer's foot; -1: from the top
var _pill_clear: Array = []   # keep_clear_of(): weak refs to the controls the pill moves under only where it meets them
var _bottom_y := -1.0   # anchor_bottom: the toast's bottom edge, layer-local; -1 when it sits above an anchor
var _top_y := -1.0      # anchor_below (SEN-C-684): the toast's top edge, layer-local; -1 when not set
## anchor_below (SEN-C-688), layer-local: the panel's top band (the toast goes above or over it when the foot leaves no
## room), the part of it the toast stays clear of (✕'s hit area), and the highest the toast's top may sit (the safe top).
var _band := Rect2()
var _keep_off := Rect2()
var _ceiling := 0.0
var _width := WIDTH
var _fit := false   # anchor_above(…, fit): wider than _width when the sentence needs it on one line

var _current := {}
var _left := 0.0
var _clock_ms := 0
var _panel: PanelContainer
var _glyph: TextureRect
var _disc: _Disc
var _label: Label
var _action: Label
var _motion: ShaderMaterial
var _tween: Tween
## Settled on screen at least once since it was last shown (a replacement fades the old one out only then).
var _leaving := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # fill the parent whatever size it had when added
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = card(Severity.INFO, "")
	_panel.visible = false
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.gui_input.connect(_on_panel_input)
	_glyph = _panel.find_child("Glyph", true, false)
	_disc = _panel.find_child("Disc", true, false) as _Disc
	_label = _panel.find_child("Text", true, false)
	_action = _panel.find_child("Action", true, false)
	_action.mouse_filter = Control.MOUSE_FILTER_STOP
	_action.gui_input.connect(_on_action_input)
	add_child(_panel)
	prepare()
	_motion = ShaderMaterial.new()
	_motion.shader = _shader
	_panel.material = _motion
	for n in _panel.find_children("*", "CanvasItem", true, false): (n as CanvasItem).use_parent_material = true
	# Wrapped text settles its height after layout; keep the bottom edge fixed whenever it changes.
	_panel.minimum_size_changed.connect(_place)
	resized.connect(_place)

## One toast card, as the layer shows it (the gallery and the layer share it): glyph, text, the optional action line.
static func card(severity: Severity, text: String, action := "", icon: Texture2D = null) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override(&"separation", int(_LINE_GAP))
	panel.add_child(col)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", int(_ICON_GAP))
	col.add_child(row)
	var disc := _Disc.new()
	disc.name = "Disc"
	disc.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(disc)
	var g := UiKit.icon(null, UiTokens.SIZE_TOAST_ICON_V3)
	g.name = "Glyph"
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	disc.add_child(g)
	var l := UiKit.label("", UiTokens.STYLE_C14_XB, UiTokens.COLOR_TEXT)
	l.name = "Text"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	var a := UiKit.label("", UiTokens.STYLE_C12_XB, UiTokens.COLOR_INFO)
	a.name = "Action"
	var actions := MarginContainer.new()
	actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_theme_constant_override(&"margin_left", int(UiTokens.SIZE_TOAST_ICON_V3 + _ICON_GAP))
	actions.add_child(a)
	col.add_child(actions)
	fill(panel, severity, text, action, icon)
	return panel

## Puts a severity, text and action on a card() (an action reads `Open bag ›`). `icon` (an item's) replaces the disc's
## tone mark (`Received Carrot Seeds ×3`).
static func fill(panel: PanelContainer, severity: Severity, text: String, action := "", icon: Texture2D = null) -> void:
	panel.add_theme_stylebox_override(&"panel", panel_style(severity))
	var disc := panel.find_child("Disc", true, false) as _Disc
	disc.severity = severity
	disc.item = icon != null
	disc.queue_redraw()
	(panel.find_child("Glyph", true, false) as TextureRect).texture = icon
	var l := panel.find_child("Text", true, false) as Label
	l.text = keep_units(text)
	ChatFont.fit_name(l, l.text)   # C-891: a Chinese name (`Blocked 测试C`) on iOS, Noto Sans SC behind Nunito
	var a := panel.find_child("Action", true, false) as Label
	a.text = (action + " ›") if action != "" and not action.ends_with("›") else action
	a.get_parent().visible = action != ""

static var _number_unit: RegEx
## A number never wraps away from the word after it (不知火舞 on 344, 66948360: `Request complete ·` / `+20 coins`, not
## `… +20` / `coins`): the space after a figure becomes a no-break space, in every toast. Only the label shows it;
## what the toast says (current_text) keeps plain spaces.
static func keep_units(text: String) -> String:
	if _number_unit == null:
		_number_unit = RegEx.new()
		_number_unit.compile("(\\d) (?=\\p{L})")
	return _number_unit.sub(text, "$1\u00a0", true)

## The panel's style (C-185 §3.5): white `surface/raised`, radius 16, no edge, the e3 shadow, the R1 padding. The tone
## lives in the disc (disc_color); `severity` is kept for callers.
static func panel_style(_severity: Severity = Severity.INFO) -> UiStyleBox:
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, UiTokens.RADIUS_LG)
	box.shadow_color = UiTokens.ELEVATION_E3_COLOR
	box.shadow_size = UiTokens.ELEVATION_E3_BLUR * 0.5
	box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E3_OFFSET_Y)
	return box.with_margins(UiTokens.SIZE_TOAST_PAD_LEFT, UiTokens.SIZE_TOAST_PAD_TOP, UiTokens.SIZE_TOAST_PAD_RIGHT, UiTokens.SIZE_TOAST_PAD_BOTTOM)

## The disc's colour per tone: success `action/primary`, info `phone/accent`, refused / error `action/danger`.
static func disc_color(severity: Severity) -> Color:
	match severity:
		Severity.SUCCESS: return UiPalette.primary()
		Severity.REFUSED, Severity.ERROR: return UiTokens.COLOR_ACTION_DANGER
	return UiTokens.COLOR_PHONE_ACCENT

## The R1 glyph textures (kept for callers that draw a tone mark elsewhere; the toast draws its own disc).
static func glyph(severity: Severity) -> Texture2D: return _GLYPHS[severity]

## Sit above `c` (a drawer's fixed decision area, or a collapsed quick bar handle); null = the quick bar. `width` wide,
## or with `fit` as wide as the sentence on one line when that is wider (C-572).
func anchor_above(c: Control, width := WIDTH, fit := false) -> void:
	_pill = false
	_anchor = weakref(c) if c != null else null
	_bottom_y = -1.0
	_top_y = -1.0
	_width = width
	_fit = fit
	_place()

## Sit with the bottom edge at layer-local `y`, `width` wide: the foot of a drawer with no decision area (q(16)).
func anchor_bottom(y: float, width := WIDTH) -> void:
	_pill = false
	_anchor = null
	_bottom_y = y
	_top_y = -1.0
	_width = width
	_fit = false
	_place()

## SEN-C-684 (SEN-C-682 D-1848 §1): sit with the top edge at layer-local `y`, `width` wide, growing down — under the foot
## of a modal panel with no decision area, clear of its keys and cells. Kept on the layer: where the foot leaves no room,
## the card rises just enough to show whole (SPACE_S4 over the layer's bottom).
## SEN-C-688: given the panel's top `band` (layer-local: its header, the hero and name tag's strip), a toast the foot leaves
## no room for (whole, SPACE_S4 over the layer's bottom) goes SPACE_S4 above the band while its top stays at or under
## `ceiling`; else over the band, centred on it, clear of `keep_off` (✕'s hit area) — never over the panel's cells or keys.
func anchor_below(y: float, width := WIDTH, band := Rect2(), keep_off := Rect2(), ceiling := 0.0) -> void:
	_pill = false
	_anchor = null
	_bottom_y = -1.0
	_top_y = y
	_band = band
	_keep_off = keep_off
	_ceiling = ceiling
	_width = width
	_fit = false
	_place()

## C-402: the dark glass pill (4D), centred, its top edge at layer-local `top`, or PILL_GAP under the lowest of `below`
## (Controls, e.g. the guide bar) showing there — looked at again each frame while the pill is up, so a bar that comes
## meanwhile pushes it down.
func anchor_pill(top: float, below: Array = []) -> void:
	_pill = true
	_pill_foot = -1.0
	_pill_top = top
	_pill_below = below.filter(func(c): return c is Control).map(func(c): return weakref(c))
	_anchor = null
	_bottom_y = -1.0
	_top_y = -1.0
	if _panel != null and _panel.visible: _render_look()
	_place()

## C-561: the pill (anchor_pill's look), centred, its bottom edge `foot` over the layer's bottom edge.
func anchor_pill_foot(foot: float) -> void:
	_pill = true
	_pill_foot = maxf(foot, 0.0)
	_pill_below = []
	_anchor = null
	_bottom_y = -1.0
	_top_y = -1.0
	if _panel != null and _panel.visible: _render_look()
	_place()

## C-565: the pill's place, but under any of `controls` (showing) that its rect there would meet: a name card reaching
## up into the toasts' place under the top bar pushes the pill under it; one lower on the screen leaves the pill above
## it (2B). Looked at again each frame while the pill is up; [] lets it go back. Before or after anchor_pill().
func keep_clear_of(controls: Array) -> void:
	_pill_clear = controls.filter(func(c): return c is Control).map(func(c): return weakref(c))
	_place()

## Whether anchor_pill() or anchor_pill_foot() set this layer's look.
func is_pill() -> bool: return _pill

## The pill's top edge, layer-local: `_pill_top`, or under the controls given showing there (their laid-out height:
## a container that once held more keeps a taller rect).
func pill_top() -> float:
	var top := _pill_top
	var inv := get_global_transform().affine_inverse()
	for ref in _pill_below:
		var c := (ref as WeakRef).get_ref() as Control
		if c == null or not c.is_visible_in_tree(): continue
		var at := inv * c.get_global_rect().position
		var h := minf(c.size.y, c.get_combined_minimum_size().y) if c is Container else c.size.y
		if h <= 0.0: continue
		top = maxf(top, at.y + h + PILL_GAP)
	return top

## Layer-local y of the edge the toast sits above.
func anchor_top() -> float:
	var c: Control = _anchor.get_ref() if _anchor != null else null
	if c != null and c.is_visible_in_tree():
		return (get_global_transform().affine_inverse() * c.get_global_rect().position).y
	return size.y - UiTokens.SIZE_QUICK_BAR_BOTTOM - UiTokens.SIZE_QUICK_BAR_H

static func duration_ms(text: String) -> float:
	var ms := UiTokens.MOTION_TOAST_BASE_MS + UiTokens.MOTION_TOAST_PER20_CHARS_MS * floorf(text.length() / 20.0)
	return minf(ms, UiTokens.MOTION_TOAST_MAX_MS)

## Show `text` now (it replaces any toast showing). The same text again within REPEAT_MS keeps the toast up, without
## popping it again. `action` adds the action line (`Open bag ›`); `seconds` > 0 overrides the length rule; `icon` (an
## item's) takes the disc's place (C-185 §3.5: `Received Carrot Seeds ×3`).
func show_toast(text: String, severity := Severity.INFO, action := "", seconds := 0.0, icon: Texture2D = null) -> void:
	if text == "": return
	# C-691 (SEN-C-690 U3): a refusal or a failure says it with the error sound too, the same sentence again as well (a
	# second tap on the same refused key); information and success toasts stay silent.
	if severity == Severity.REFUSED or severity == Severity.ERROR: Sfx.play(Sfx.ERROR)
	var secs := seconds if seconds > 0.0 else duration_ms(text) / 1000.0
	if not _current.is_empty() and _current.text == text and _clock_ms - int(_current.at) <= REPEAT_MS:
		_current.at = _clock_ms
		_left = secs
		return
	var replacing := not _current.is_empty() and _panel != null and _panel.visible and not _leaving
	if replacing: _fade_ghost()
	_current = {text = text, severity = severity, action = action, at = _clock_ms, icon = icon}
	_left = secs
	_render()
	shown.emit(text, severity)

## Closes the toast now: what it says is gone at once (current_text() is ""), the card plays its exit (MS-18).
func dismiss() -> void:
	_current = {}
	if _panel == null or not _panel.visible or _leaving: return
	_leaving = true
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kill_tween()
	if not is_inside_tree():
		_panel.visible = false
		_leaving = false
		return
	var ms := UiTokens.MOTION_DURATION_FAST_MS if UiMotion.reduced else UiTokens.MOTION_DURATION_QUICK_MS
	_tween = UiMotion.tween(_panel, UiTokens.MOTION_EASING_EXIT)
	if not UiMotion.reduced:
		_motion.set_shader_parameter(&"pivot", _pivot())
		_tween.tween_method(func(v: float): _motion.set_shader_parameter(&"offset", Vector2(0, -v)), 0.0,
			float(UiTokens.MOTION_OFFSET_TOAST_EXIT), UiMotion.secs(ms))
	_tween.parallel().tween_property(_panel, "modulate:a", 0.0, UiMotion.secs(ms))
	_tween.tween_callback(func():
		_panel.visible = false
		_leaving = false
		_reset_motion())

## Whether the toast showing covers canvas point `p` (a host whose input shield lies over the layer passes a tap on
## the toast through to dismiss(), as a tap on the card itself would).
func covers(p: Vector2) -> bool:
	return not _current.is_empty() and _panel != null and _panel.visible and not _leaving and _panel.get_global_rect().has_point(p)

func current_text() -> String: return "" if _current.is_empty() else str(_current.text)
func current_severity() -> int: return -1 if _current.is_empty() else int(_current.severity)
func current_action() -> String: return "" if _current.is_empty() else str(_current.action)

## The text label (hosts and tests read what is showing).
func label() -> Label: return _label

func _process(delta: float) -> void: advance(delta)

## Drive time explicitly (tests call this directly).
func advance(delta: float) -> void:
	_clock_ms += int(delta * 1000.0)
	if _current.is_empty(): return
	_left -= delta
	if _left <= 0.0:
		dismiss()
		return
	if _pill and (not _pill_below.is_empty() or not _pill_clear.is_empty()) and _panel != null \
			and not is_equal_approx(_panel.position.y, _pill_y(_panel.size)): _place()

func _render() -> void:
	if _panel == null: return
	fill(_panel, _current.severity, str(_current.text), str(_current.action), _current.get("icon") as Texture2D)
	_render_look()
	_kill_tween()
	_leaving = false
	_panel.visible = true
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.reset_size()   # a size set for a longer text never shrinks on its own
	_place()
	_enter()

## MS-18 in: from y + 12 and ×0.96 about the bottom middle, fading in, 200 back-out (reduced: a 120 fade).
func _enter() -> void:
	_reset_motion()
	if not is_inside_tree():
		_panel.modulate.a = 1.0
		return
	_panel.modulate.a = 0.0
	if UiMotion.reduced:
		_tween = UiMotion.tween(_panel, UiTokens.MOTION_EASING_LINEAR)
		_tween.tween_property(_panel, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
		return
	var ms := UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS)
	_motion.set_shader_parameter(&"pivot", _pivot())
	_tween = UiMotion.tween(_panel, UiTokens.MOTION_EASING_POP)
	_tween.tween_method(_enter_step, 0.0, 1.0, ms)
	_tween.parallel().tween_property(_panel, "modulate:a", 1.0, ms).set_trans(Tween.TRANS_CUBIC)

## One step of MS-18's entrance (0 → 1): ×0.96 → 1 and y + 12 → 0, drawn by the shader.
func _enter_step(v: float) -> void:
	_motion.set_shader_parameter(&"amount", lerpf(UiTokens.MOTION_SCALE_TOAST_ENTER, 1.0, v))
	_motion.set_shader_parameter(&"offset", Vector2(0, UiTokens.MOTION_OFFSET_TOAST_ENTER * (1.0 - v)))

## A replaced toast: a copy of the card as it is fades out in 120 where it was, over nothing else.
func _fade_ghost() -> void:
	if not is_inside_tree(): return
	var ghost := _panel.duplicate() as Control
	ghost.name = "LeavingToast"
	ghost.material = null
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n in ghost.find_children("*", "Control", true, false): (n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var from_disc := _disc as _Disc
	var to_disc := ghost.find_child("Disc", true, false) as _Disc
	if from_disc != null and to_disc != null:
		to_disc.severity = from_disc.severity
		to_disc.item = from_disc.item
		to_disc.on_dark = from_disc.on_dark
	add_child(ghost)
	move_child(ghost, _panel.get_index())
	ghost.position = _panel.position
	ghost.size = _panel.size
	var tw := UiMotion.tween(ghost, UiTokens.MOTION_EASING_EXIT)
	tw.tween_property(ghost, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
	tw.tween_callback(ghost.queue_free)

func _pivot() -> Vector2:
	var r := _panel.get_global_rect()
	return Vector2(r.get_center().x, r.end.y)

func _reset_motion() -> void:
	if _motion == null: return
	_motion.set_shader_parameter(&"amount", 1.0)
	_motion.set_shader_parameter(&"offset", Vector2.ZERO)

func _kill_tween() -> void:
	if _tween != null and _tween.is_valid(): _tween.kill()
	_tween = null

## The pill's look over fill()'s card (anchor_pill), or the card as fill() left it.
func _render_look() -> void:
	if _panel == null: return
	pill_look(_panel, _pill)
	if _disc != null:
		_disc.on_dark = _pill
		_disc.queue_redraw()

## C-402 (4D): a card() as the dark glass pill — `COLOR_GLASS_FILL_STRONG`, full round, the e3 shadow, SPACE_PAGE each
## side; white ExtraBold 14 text; a 20 disc. `on` false gives fill()'s card back.
static func pill_look(panel: PanelContainer, on := true) -> void:
	var text := panel.find_child("Text", true, false) as Label
	var disc := panel.find_child("Disc", true, false) as Control
	if not on:
		text.remove_theme_color_override(&"font_color")
		disc.custom_minimum_size = Vector2.ONE * UiTokens.SIZE_TOAST_ICON_V3
		return
	var box := UiStyleBox.make(UiTokens.COLOR_GLASS_FILL_STRONG, UiTokens.RADIUS_PILL)
	box.shadow_color = UiTokens.ELEVATION_E3_COLOR
	box.shadow_size = UiTokens.ELEVATION_E3_BLUR * 0.5
	box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E3_OFFSET_Y)
	panel.add_theme_stylebox_override(&"panel", box.with_margins(PILL_PAD_X, UiTokens.SIZE_TOAST_PAD_TOP, PILL_PAD_X,
		UiTokens.SIZE_TOAST_PAD_BOTTOM))
	text.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_ON_DARK)
	disc.custom_minimum_size = Vector2.ONE * UiTokens.SIZE_TOAST_ICON
	if disc is _Disc: (disc as _Disc).on_dark = true

func _place() -> void:
	if _panel == null or not _panel.visible: return
	if _pill:
		_place_pill()
		return
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var w := minf(maxf(_width, line_width(_label) if _fit else 0.0), size.x - UiTokens.SPACE_PAGE * 2.0)
	_panel.custom_minimum_size = Vector2(w, UiTokens.SIZE_TOAST_MIN_H)
	var h := _panel.get_combined_minimum_size().y
	_panel.size = Vector2(w, h)
	if _top_y >= 0.0:
		_panel.position = _below(w, h)
		return
	var bottom := _bottom_y if _bottom_y >= 0.0 else anchor_top() - UiTokens.SPACE_OVERLAY_BODY
	_panel.position = Vector2(UiTokens.SPACE_PAGE, bottom - h)

## anchor_below()'s place for a card `w` × `h` (SEN-C-684, SEN-C-688): under the foot where it fits whole; else above the
## panel's band where that fits under the ceiling; else over the band; with no band, raised just enough to show whole.
func _below(w: float, h: float) -> Vector2:
	var floor_y := size.y - UiTokens.SPACE_S4
	if _top_y + h <= floor_y or not _band.has_area(): return Vector2(UiTokens.SPACE_PAGE, minf(_top_y, floor_y - h))
	var above := _band.position.y - UiTokens.SPACE_S4 - h
	if above >= _ceiling: return Vector2(UiTokens.SPACE_PAGE, above)
	var at := Vector2(_band.get_center().x - w * 0.5, maxf(_band.get_center().y - h * 0.5, _ceiling))
	if _keep_off.has_area() and Rect2(at, Vector2(w, h)).intersects(_keep_off): at.x = _keep_off.position.x - w
	at.x = maxf(at.x, _band.position.x)
	return at

## A card's width with `label`'s sentence on one line (the R1 padding, the disc and its gap, the text).
static func line_width(label: Label) -> float:
	var f := label.get_theme_font(&"font")
	var text := f.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x
	return ceilf(text + UiTokens.SIZE_TOAST_PAD_LEFT + UiTokens.SIZE_TOAST_PAD_RIGHT + UiTokens.SIZE_TOAST_ICON_V3 + _ICON_GAP) + 1.0

## The pill: one line as wide as its sentence, centred; past the screen's width less SPACE_PAGE each side, that width and
## the sentence wraps.
func _place_pill() -> void:
	var widest := maxf(size.x - UiTokens.SPACE_PAGE * 2.0, 0.0)
	# Measured on the label itself: the containers' cached minimum sizes catch up with a new text only a frame later.
	var lead := UiTokens.SIZE_TOAST_ICON + _ICON_GAP + PILL_PAD_X * 2.0
	var pad_y := UiTokens.SIZE_TOAST_PAD_TOP + UiTokens.SIZE_TOAST_PAD_BOTTOM
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	var line := _label.get_minimum_size()
	var w := ceilf(line.x + lead)
	var h := maxf(UiTokens.SIZE_TOAST_MIN_H, ceilf(line.y + pad_y))
	if w > widest:
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		w = widest
		var f := _label.get_theme_font(&"font")
		var lines := f.get_multiline_string_size(_label.text, HORIZONTAL_ALIGNMENT_LEFT, w - lead,
			_label.get_theme_font_size(&"font_size"))
		h = maxf(UiTokens.SIZE_TOAST_MIN_H, ceilf(lines.y + pad_y))
	_panel.custom_minimum_size = Vector2(w, UiTokens.SIZE_TOAST_MIN_H)
	_panel.size = Vector2(w, h)
	_panel.position = Vector2(roundf((size.x - w) * 0.5), _pill_y(Vector2(w, h)))

## The pill's top edge for a pill of `pill` size: pill_top(), then PILL_GAP under each keep_clear_of() control its rect
## would meet there (layer-local), lowest last.
## anchor_pill_foot(): its bottom edge `_pill_foot` over the layer's foot instead.
func _pill_y(pill: Vector2) -> float:
	if _pill_foot >= 0.0: return size.y - _pill_foot - pill.y
	var top := pill_top()
	if _pill_clear.is_empty(): return top
	var inv := get_global_transform().affine_inverse()
	var rects: Array[Rect2] = []
	for ref in _pill_clear:
		var c := (ref as WeakRef).get_ref() as Control
		if c == null or not c.is_visible_in_tree() or c.size.y <= 0.0: continue
		rects.append(inv * c.get_global_rect())
	rects.sort_custom(func(a: Rect2, b: Rect2): return a.position.y < b.position.y)
	var x := roundf((size.x - pill.x) * 0.5)
	for r in rects:
		if Rect2(x, top, pill.x, pill.y).intersects(r): top = r.end.y + PILL_GAP
	return top

func _on_panel_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		dismiss()
		accept_event()

## The disc left of the text (24): a tone colour with a white check / "i" / "!", or the item icon (Glyph) on white.
class _Disc extends Control:
	var severity := ToastLayer.Severity.INFO
	var item := false
	## C-402 (4D): on the dark pill, Info's disc is white with an ink "i" (the other tones keep theirs).
	var on_dark := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2.ONE * UiTokens.SIZE_TOAST_ICON_V3

	func _draw() -> void:
		if item: return   # the item's icon (the Glyph child) on the white card
		var r := size.x * 0.5
		var c := size * 0.5
		var white_info := on_dark and severity == ToastLayer.Severity.INFO
		draw_circle(c, r, UiTokens.COLOR_SURFACE_RAISED if white_info else ToastLayer.disc_color(severity), true, -1.0, true)
		var w := 2.2 * r / 10.0
		var ink := UiTokens.COLOR_TEXT if white_info else UiTokens.COLOR_SURFACE_RAISED
		match severity:
			ToastLayer.Severity.SUCCESS:
				draw_polyline(PackedVector2Array([c + Vector2(-4.4, 0.4) * r / 10.0, c + Vector2(-1.4, 3.3) * r / 10.0,
					c + Vector2(4.4, -2.8) * r / 10.0]), ink, w, true)
			ToastLayer.Severity.INFO:
				draw_circle(c + Vector2(0, -4.5) * r / 10.0, w * 0.65, ink, true, -1.0, true)
				draw_line(c + Vector2(0, -0.6) * r / 10.0, c + Vector2(0, 3.8) * r / 10.0, ink, w, true)
			_:
				draw_line(c + Vector2(0, -4.5) * r / 10.0, c + Vector2(0, 0.6) * r / 10.0, ink, w, true)
				draw_circle(c + Vector2(0, 4.5) * r / 10.0, w * 0.65, ink, true, -1.0, true)

func _on_action_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		var act := current_action()
		dismiss()
		accept_event()
		if act != "": action_pressed.emit(act)
