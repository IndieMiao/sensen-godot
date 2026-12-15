class_name UiStepper
extends Control
## Compact/Stepper 1245:108953 (SGODOT-224, C1-01): the quantity picker left of an outlined Buy on a counter row.
## A 76 × 34 white pill (radius 17, hairline) inside a 44 px touch row: − value +. `value` stays in [1, max_value];
## the − / + ends grey out at the limits. Emits `changed(value)`.
## SEN-C-818 (design SEN-C-799 v4 §1.3, §9): `min_value` is the bottom (1 unless set; the lock card's edit goes to 0), and
## with `hold_repeat` on an end held down steps on (after HOLD_DELAY_S, every HOLD_EVERY_S, faster after HOLD_FAST_AFTER steps)
## until it is let go or reaches its limit; a held end's release does not step once more. Off (the counter rows), as before.

signal changed(value: int)
## With `limits_say_why` on, a grey end still takes a tap and says so (`limit_pressed(-1 / 1)`): the recipe card's
## Batch Cook stepper toasts what stops one more pot (q(200) ⑤). Off (the counter rows), a grey end is disabled.
signal limit_pressed(dir: int)
var limits_say_why := false:
	set(v):
		limits_say_why = v
		_refresh()

# Stepper surface: − at x 5 (20 wide), the value box at x 26 (24 wide), + at x 51 (20 wide); glyphs 16 XB.
const _W := 76.0
const _END_W := 25.0

var value := 1: set = set_value
var max_value := 99: set = set_max_value
var min_value := 1: set = set_min_value
var hold_repeat := false
const HOLD_DELAY_S := 0.4
const HOLD_EVERY_S := 0.09
const HOLD_FAST_S := 0.04
const HOLD_FAST_AFTER := 10
var _hold_dir := 0
var _hold_steps := 0
var _hold_left := 0.0

var _minus: Button
var _plus: Button
var _value: Label

func _init(max_ := 99) -> void:
	custom_minimum_size = Vector2(_W, UiTokens.SIZE_TOUCH)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var surface := Panel.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED,
		UiTokens.RADIUS_COMPACT_COMMAND, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT))
	surface.position = Vector2(0, (UiTokens.SIZE_TOUCH - UiTokens.SIZE_COMMAND_COMPACT) * 0.5)
	surface.size = Vector2(_W, UiTokens.SIZE_COMMAND_COMPACT)
	add_child(surface)
	_minus = _end("−", 0.0)
	_minus.pressed.connect(func(): _pressed_end(-1))
	_minus.button_down.connect(func(): _hold_start(-1))
	_minus.button_up.connect(_hold_stop)
	_plus = _end("+", _W - _END_W)
	_plus.pressed.connect(func(): _pressed_end(1))
	_plus.button_down.connect(func(): _hold_start(1))
	_plus.button_up.connect(_hold_stop)
	set_process(false)
	_value = UiKit.label("1", UiTokens.STYLE_C12_XB)
	_value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_value.position = Vector2(_END_W, 0)
	_value.size = Vector2(_W - _END_W * 2.0, UiTokens.SIZE_TOUCH)
	add_child(_value)
	max_value = max_
	_refresh()

## One end: a flat button the full 44 px tall (touch row), its glyph centred.
func _end(glyph: String, x: float) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.position = Vector2(x, 0)
	b.size = Vector2(_END_W, UiTokens.SIZE_TOUCH)
	var l := UiKit.label(glyph, UiTokens.STYLE_C14_XB, UiTokens.COLOR_SECONDARY)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(l)
	add_child(b)
	return b

func set_value(v: int) -> void:
	var c := clampi(v, min_value, maxi(min_value, max_value))
	var moved := c != value
	value = c
	_refresh()
	if moved: changed.emit(value)

func set_max_value(v: int) -> void:
	max_value = maxi(maxi(1, min_value), v)
	if value > max_value: set_value(max_value)
	else: _refresh()

func set_min_value(v: int) -> void:
	min_value = maxi(0, v)
	if max_value < min_value: max_value = min_value
	if value < min_value: set_value(min_value)
	else: _refresh()

func _step(d: int) -> void: set_value(value + d)

func _press(d: int) -> void:
	var at_limit := value <= min_value if d < 0 else value >= max_value
	if at_limit:
		limit_pressed.emit(d)
		return
	_step(d)

func _refresh() -> void:
	if _value == null: return
	_value.text = str(value)
	var grey := {_minus: value <= min_value, _plus: value >= max_value}
	for b in [_minus, _plus]:
		(b as Button).disabled = grey[b] and not limits_say_why
		(b.get_child(0) as Label).add_theme_color_override(&"font_color", UiTokens.COLOR_DISABLED_INK if grey[b] else UiTokens.COLOR_SECONDARY)

## Whether an end is greyed (at its limit), whether or not it still takes a tap.
func end_grey(dir: int) -> bool: return value <= min_value if dir < 0 else value >= max_value

## A tap on an end steps once; the release of an end held into repeating does not.
func _pressed_end(d: int) -> void:
	if hold_repeat and _hold_steps > 0:
		_hold_steps = 0
		return
	_press(d)

func _hold_start(d: int) -> void:
	if not hold_repeat: return
	_hold_dir = d
	_hold_steps = 0
	_hold_left = HOLD_DELAY_S
	set_process(true)

func _hold_stop() -> void:
	_hold_dir = 0
	set_process(false)

func _process(delta: float) -> void:
	if _hold_dir == 0 or not hold_repeat:
		set_process(false)
		return
	_hold_left -= delta
	while _hold_left <= 0.0 and _hold_dir != 0:
		if end_grey(_hold_dir):
			_hold_stop()
			return
		_step(_hold_dir)
		_hold_steps += 1
		_hold_left += HOLD_FAST_S if _hold_steps >= HOLD_FAST_AFTER else HOLD_EVERY_S

## Whether an end is being held into repeating steps (tests).
func holding() -> bool: return _hold_dir != 0
