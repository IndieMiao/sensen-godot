class_name UiSettingRow
extends PanelContainer
## SettingRow (Figma 14 · Gensen Refactor/SettingRow 1236:107894, E-12): one row of a Settings sub-page, 52 minimum,
## 16 / 10 padding, the whole row the touch target (the content never takes a touch).
##   LINK   title (ExtraBold 15), an optional line under it (Bold 12 secondary, `MIT License`), › on the right; a data
##          credit (SET-LICENSES) has its attribution under the title, word for word and wrapping, and its licence 6
##          below it as its own line (q(129): so it never reads as the attribution's last line). A value given shows
##          before the › as VALUE's does (`Notifications` · `On ›`, SGODOT-350).
##          `chevron` false (q(281) `Support code`): a LINK without its ›, the value alone on the right — the row still
##          takes the tap (it copies, it does not go anywhere).
##   VALUE  title and its value on the right (Bold 14 secondary), read-only without › (`Version` · `0.2.1 (…)`).
##   TOGGLE title, an optional line, the 48 × 28 Toggle on the right (Gensen Refactor/Toggle 1236:107861: green track
##          on, neutral off); the whole row switches it (q(133) v3 `Share anonymous map usage`).
##   SLIDER title on the left, a 0–100 slider on the right (SEN-C-689 `Sound effects`; SETTINGS-1's Sound rows, drawn
##          in the v3 switch's colours: lime filled, grey after it, a white knob). Only the slider takes touches — the
##          row itself is no button — and a horizontal drag on it never scrolls the page (a Range keeps its touches in a
##          TouchScrollContainer). `level` is its value.
## set_danger(): Kind=Danger's red title and › (`Delete account`).
## set_pending(true) (TOGGLE, C-392; SEN-C-327 D-819 5B): sent and waiting for the server — the switch shows its new side
## at half opacity and the row takes no tap until set_pending(false).
## group(rows) puts rows in a 16-radius card, 1 apart on the border colour (SettingRow's Group).
## set_paper_switch() (TOGGLE; UI v3, C-85 README §2.9, C-677): the switch drawn as the v3 pill instead — 44 × 26,
## `action/primary` on, `action/disabled` off, a white knob 2 in; pending and taps as before.
## Emits pressed (LINK), toggled(on) (TOGGLE), slid(level) while the slider moves and slid_done(level) when a drag or
## tap on it ends (SLIDER).

signal pressed
signal toggled(on: bool)
signal slid(level: int)
signal slid_done(level: int)

enum Kind { LINK, VALUE, TOGGLE, SLIDER }

const _TOGGLE_SIZE := Vector2(48, 28)
const _TOGGLE_ON := "res://assets/ui/kit_icons/toggle_on.svg"
const _TOGGLE_OFF := "res://assets/ui/kit_icons/toggle_off.svg"

## TOGGLE: whether it is on. Setting it redraws the switch; a tap on the row flips it and emits toggled.
var on := false: set = set_on
var _switch: TextureRect
## TOGGLE: waiting for the server (set_pending): no tap, the switch at half opacity.
var pending := false
const _PENDING_ALPHA := 0.5

const _MIN_H := 52.0
const _PAD_X := 16
const _PAD_Y := 10
const _SLIDER_PAD_Y := 2
const _GAP := 12
const _TEXT_GAP := 2
const _CREDIT_GAP := 6        # the attribution → its licence line (q(129))
const _CHEVRON_SIZE := 18     # › ExtraBold 18: Row Title XB15 three steps up (no 18 style exported yet)
const _GROUP_RADIUS := 16
const _GROUP_GAP := 1

var kind: Kind

func _init(kind_ := Kind.LINK, title := "", line := "", value := "", credit := "", chevron_ := true) -> void:
	kind = kind_
	custom_minimum_size.y = _MIN_H
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The padding is on a margin box inside, not on the panel's style: the panel would take it off Hit too (刘邦 on #292).
	add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, 0))
	var pad := MarginContainer.new()
	pad.name = "Pad"
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in [&"margin_left", &"margin_right"]: pad.add_theme_constant_override(side, _PAD_X)
	# SLIDER: 2 above and below, so its 44 touch height fits the paper row's 48 (and the classic 52).
	for side in [&"margin_top", &"margin_bottom"]: pad.add_theme_constant_override(side, _SLIDER_PAD_Y if kind == Kind.SLIDER else _PAD_Y)
	add_child(pad)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", _GAP)
	pad.add_child(row)
	var texts := VBoxContainer.new()
	texts.name = "Texts"
	texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override(&"separation", _TEXT_GAP)
	row.add_child(texts)
	texts.add_child(_text("Title", title, UiTokens.STYLE_ROW_TITLE_XB15, UiTokens.COLOR_TEXT))
	if credit != "":
		var lines := VBoxContainer.new()
		lines.name = "Credit"
		lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lines.add_theme_constant_override(&"separation", _CREDIT_GAP)
		lines.add_child(_text("Attribution", credit, UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_SECONDARY))
		if line != "": lines.add_child(_text("Line", line, UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_SECONDARY))
		texts.add_child(lines)
	elif line != "":
		texts.add_child(_text("Line", line, UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_SECONDARY))
	if kind == Kind.VALUE:
		row.add_child(_value(value))
		return
	if kind == Kind.TOGGLE:
		_switch = TextureRect.new()
		_switch.name = "Toggle"
		_switch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_switch.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_switch.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_switch.custom_minimum_size = _TOGGLE_SIZE
		_switch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_switch)
		set_on(on)
	elif kind == Kind.SLIDER:
		slider = _Slider.new()
		slider.name = "Slider"
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(func(v: float): slid.emit(int(v)))
		slider.drag_ended.connect(func(_changed: bool): slid_done.emit(int(slider.value)))
		row.add_child(slider)
		return   # no Hit: the row is no button, only the slider takes touches
	else:
		if value != "": row.add_child(_value(value))
		if chevron_:
			var chevron := UiKit.label("›", UiTokens.STYLE_ROW_TITLE_XB15, UiTokens.COLOR_SECONDARY)
			chevron.name = "Chevron"
			chevron.add_theme_font_size_override(&"font_size", _CHEVRON_SIZE)
			chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(chevron)
	# The whole row is the target, edge to edge: a flat button over the content (a drag in a TouchScrollContainer cancels it).
	var hit := Button.new()
	hit.name = "Hit"
	hit.flat = true
	hit.focus_mode = Control.FOCUS_NONE
	for st in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus", &"disabled"]: hit.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	hit.pressed.connect(func():
		if pending: return
		if kind == Kind.TOGGLE:
			on = not on
			toggled.emit(on)
		else: pressed.emit())
	add_child(hit)

## SettingRow Kind=Danger (9:104929, `Delete account`): the title and its › in the danger red, the line as it was.
func set_danger() -> void:
	for id in ["Title", "Chevron"]:
		var l := find_child(id, true, false) as Label
		if l: l.add_theme_color_override(&"font_color", UiTokens.COLOR_DANGER)

func set_pending(v: bool) -> void:
	pending = v
	if _switch != null: _switch.modulate.a = _PENDING_ALPHA if v else 1.0

func set_on(v: bool) -> void:
	on = v
	if _pill != null:
		_pill.on = v
		_pill.queue_redraw()
	elif _switch != null: _switch.texture = load(_TOGGLE_ON if v else _TOGGLE_OFF)

## The v3 switch (C-85 README §2.9): 44 × 26 pill, lime on, grey off, a white knob 2 in from its ends.
const PAPER_SWITCH := Vector2(44, 26)
const _KNOB_INSET := 2.0
var _pill: _PaperSwitch

class _PaperSwitch extends Control:
	var on := false
	func _draw() -> void:
		var r := size.y * 0.5
		var track := UiStyleBox.make(UiTokens.COLOR_ACTION_PRIMARY if on else UiTokens.COLOR_ACTION_DISABLED, r)
		draw_style_box(track, Rect2(Vector2.ZERO, size))
		var knob := r - UiSettingRow._KNOB_INSET
		var cx := size.x - r if on else r
		draw_circle(Vector2(cx, r + 1.0), knob, UiTokens.ELEVATION_E1_COLOR, true, -1.0, true)
		draw_circle(Vector2(cx, r), knob, UiTokens.COLOR_SURFACE_RAISED, true, -1.0, true)

func set_paper_switch() -> void:
	if _switch == null or _pill != null: return
	_switch.texture = null
	_switch.custom_minimum_size = PAPER_SWITCH
	_pill = _PaperSwitch.new()
	_pill.name = "Pill"
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_switch.add_child(_pill)
	set_on(on)

## SLIDER: its slider and its value (0–100). Setting `level` moves the knob without emitting slid.
var slider: HSlider
var level: int:
	get: return int(slider.value) if slider != null else 0
	set(v):
		if slider == null: return
		slider.set_value_no_signal(clampi(v, 0, 100))
		slider.queue_redraw()

const SLIDER_SIZE := Vector2(148, 44)   # the 44 touch height (UiTokens.SIZE_TOUCH); the track 148 wide
const SLIDER_TRACK := 6.0
const SLIDER_KNOB := 22.0

## The slider drawn as vectors (crisp at any scale): a 6-high track, lime up to the knob and grey after it, the white
## Ø22 knob with the v3 switch knob's e1 shadow and a 1 border-colour edge, so it reads on the white card. Slider's own
## drawing is empty; a clear grabber image of the knob's size keeps Slider's touch maths on the knob drawn here.
class _Slider extends HSlider:
	func _init() -> void:
		min_value = 0
		max_value = 100
		step = 1
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = UiSettingRow.SLIDER_SIZE
		var side := int(UiSettingRow.SLIDER_KNOB)
		var knob := ImageTexture.create_from_image(Image.create_empty(side, side, false, Image.FORMAT_RGBA8))   # clear
		for icon in [&"grabber", &"grabber_highlight", &"grabber_disabled"]: add_theme_icon_override(icon, knob)
		for box in [&"slider", &"grabber_area", &"grabber_area_highlight"]: add_theme_stylebox_override(box, StyleBoxEmpty.new())
		value_changed.connect(func(_v: float): queue_redraw())
	func _draw() -> void:
		var r := UiSettingRow.SLIDER_KNOB * 0.5
		var y := size.y * 0.5
		var t := UiSettingRow.SLIDER_TRACK
		var cx := r + float(value / max_value) * (size.x - 2.0 * r)
		draw_style_box(UiStyleBox.make(UiTokens.COLOR_ACTION_DISABLED, t * 0.5), Rect2(0.0, y - t * 0.5, size.x, t))
		if value > 0.0: draw_style_box(UiStyleBox.make(UiTokens.COLOR_ACTION_PRIMARY, t * 0.5), Rect2(0.0, y - t * 0.5, cx, t))
		draw_circle(Vector2(cx, y + 1.0), r, UiTokens.ELEVATION_E1_COLOR, true, -1.0, true)
		draw_circle(Vector2(cx, y), r, UiTokens.COLOR_BORDER, true, -1.0, true)
		draw_circle(Vector2(cx, y), r - UiTokens.STROKE_DEFAULT, UiTokens.COLOR_SURFACE_RAISED, true, -1.0, true)

static func _value(text: String) -> Label:
	var v := UiKit.label(text, UiTokens.STYLE_BODY_B14, UiTokens.COLOR_SECONDARY)
	v.name = "Value"
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return v

static func _text(name_: String, text: String, style: StringName, color: Color) -> Label:
	var l := UiKit.label(text, style, color)
	l.name = name_
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

## SettingRow's Group: the rows in one card, radius 16, 1 apart on the border colour, the rows' corners clipped to it.
## The card is the kit's white card with its 1 stroke on the border colour (as the other pages' cards, e.g. the
## kitchen's upgrades); the rows sit in an inner clip 1 in, radius 15, so they end where the stroke begins. SEN-C-630:
## the rows used to be clipped to the card's outer curve, which painted them over the stroke at all four corners.
static func group(rows: Array) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "Group"
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, _GROUP_RADIUS,
		UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT).with_margins(
		UiTokens.STROKE_DEFAULT, UiTokens.STROKE_DEFAULT, UiTokens.STROKE_DEFAULT, UiTokens.STROKE_DEFAULT))
	var clip := PanelContainer.new()
	clip.name = "Clip"
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	clip.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_BORDER, _GROUP_RADIUS - UiTokens.STROKE_DEFAULT))
	card.add_child(clip)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override(&"separation", _GROUP_GAP)
	clip.add_child(col)
	for r in rows: col.add_child(r)
	return card
