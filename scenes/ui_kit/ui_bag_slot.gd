class_name UiBagSlot
extends Control
## UI v3 bag slot (C-P5 / C-P6, C-105): a Ø72 `surface/slot` disc with the item's 48 icon and its count (`x20`,
## `type/micro` in `text/primary`) at the bottom right, inside the slot (C-358: its right edge on the slot's, no longer 4
## past it, so a two-digit count in a panel's last column stays off the panel's edge). States: EMPTY, FILLED,
## SELECTED (a 3 `action/primary` ring, M-03), NEW (a Ø8 `badge/unread` dot), LOCKED (50 % and a 16 lock), ADD (a +).
## A tap on a filled slot emits `tapped(id)`; presses play M-01. Data in: `item` {id, icon, qty}.
## SEN-C-818 (design SEN-C-799 v4 §1.2, §1.5; LOCK-12 reconsidered on SEN-Q-1290, dynamic farm only): `locked` > 0 draws the
## lock pill (ui_lock_pill.gd) at the disc's top left, clear of the new dot, the count and the ring. A `holdable` slot (what
## can be locked) runs a GestureArbiter in CELL mode: held still for its LONG_PRESS_MS (450) it emits `held(id)` on the `lift`
## (the finger still down, a light buzz on a phone) and the lift is no tap; moving past TAP_SLOP first is the scroll's, a
## release before is the tap as ever. A slot that is not holdable keeps its tap as it was.

signal tapped(id: String)
signal held(id: String)

const LockPill := preload("res://scenes/ui_kit/ui_lock_pill.gd")
## Where the lock pill's top left sits on the slot (design SEN-C-799 v4 L4: just past the disc's edge, at its top).
const LOCK_PILL_AT := Vector2(-2, 2)
## The quick bar's buzz (ui_quick_bar.gd), the lift's.
const HOLD_BUZZ_MS := 20

enum State { EMPTY, FILLED, SELECTED, NEW, LOCKED, ADD }

const LOCK := preload("res://assets/ui/kit_icons/lock.svg")
const _RING := 3.0
const _DOT := 8.0
const _LOCK := 16.0
const _PLUS := 20.0
const _PLUS_STROKE := 3.5

var item := {}: set = set_item
var state: State = State.EMPTY: set = set_state
var is_new := false: set = set_is_new
## SEN-C-818: how many of the item are locked (0: no pill).
var locked := 0: set = set_locked
## SEN-C-818: a long press emits held() (the item can be locked); off, the slot only taps.
var holdable := false
## Milliseconds for the arbiter; tests inject a fake clock.
var clock := Callable(Time, &"get_ticks_msec")
var _icon: TextureRect
var _pill: PanelContainer
var _arbiter := GestureArbiter.new(GestureArbiter.Mode.CELL)
var _qty: Label
var _ring_alpha := 0.0
var _down := false

func _init(item_ := {}) -> void:
	custom_minimum_size = Vector2.ONE * UiTokens.SIZE_PANEL_SLOT
	mouse_filter = Control.MOUSE_FILTER_STOP
	_icon = UiKit.icon(null, UiTokens.SIZE_PANEL_SLOT_ICON)
	_icon.size = Vector2.ONE * UiTokens.SIZE_PANEL_SLOT_ICON
	_icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	add_child(_icon)
	_qty = UiKit.label("", UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_PRIMARY)
	_qty.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_qty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_qty.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	# C-358: anchored at the slot's bottom right, growing up and left, and fitted again whenever its size changes (its
	# text, its theme): a slot built before it has its theme (the cottage's bag) measured it wrong and drew it up to 21
	# past the slot, against the panel's edge.
	_qty.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_qty.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_qty.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_qty.minimum_size_changed.connect(_fit_qty)
	add_child(_qty)
	_pill = LockPill.new()
	_pill.position = LOCK_PILL_AT
	add_child(_pill)
	set_process(false)
	item = item_

func set_item(v: Dictionary) -> void:
	item = v
	if _icon == null: return
	_icon.texture = v.get("icon")
	var q := int(v.get("qty", 0))
	_qty.text = "x%d" % q if q > 0 else ""
	if state in [State.EMPTY, State.FILLED]: state = State.FILLED if not v.is_empty() else State.EMPTY
	queue_redraw()

func set_state(v: State) -> void:
	var was := state
	state = v
	if _icon == null: return
	_icon.visible = state != State.ADD and not item.is_empty()
	_icon.modulate.a = 0.5 if state == State.LOCKED else 1.0
	# M-03: the ring fades in, the icon grows ×1.06 (back out); clearing reverses (ease in).
	var on := state == State.SELECTED
	if (was == State.SELECTED) != on and is_inside_tree() and not UiMotion.reduced:
		_icon.pivot_offset = _icon.size * 0.5
		var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD if on else UiTokens.MOTION_EASING_EXIT)
		tw.tween_method(_set_ring, _ring_alpha, 1.0 if on else 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS))
		tw.parallel().tween_property(_icon, "scale", Vector2.ONE * (UiTokens.MOTION_SELECT_SCALE if on else 1.0),
			UiMotion.secs(UiTokens.MOTION_DURATION_FAST_MS)).set_trans(Tween.TRANS_BACK)
	else:
		_ring_alpha = 1.0 if on else 0.0
		_icon.scale = Vector2.ONE * (UiTokens.MOTION_SELECT_SCALE if on else 1.0)
	queue_redraw()

func set_locked(v: int) -> void:
	locked = maxi(0, v)
	if _pill != null: _pill.count = locked

## The lock pill's text ("" when hidden), for tests and frames.
func lock_text() -> String: return _pill.text() if _pill != null and _pill.visible else ""

func set_is_new(v: bool) -> void:
	is_new = v
	queue_redraw()

func _set_ring(a: float) -> void:
	_ring_alpha = a
	queue_redraw()

func _notification(what: int) -> void:
	# A scroll container took over the drag: the lift is no tap.
	if what == NOTIFICATION_SCROLL_BEGIN and (_down or _arbiter.is_active()):
		_down = false
		_arbiter.reset()
		set_process(false)
		UiMotion.press(self, false)

## The count's box its own size, its right edge on the slot's and its baseline on the slot's bottom.
func _fit_qty() -> void:
	var s := _qty.get_combined_minimum_size()
	_qty.offset_left = -s.x
	_qty.offset_top = -s.y
	_qty.offset_right = 0.0
	_qty.offset_bottom = 0.0

func _draw() -> void:
	var c := size * 0.5
	var r := minf(size.x, size.y) * 0.5
	draw_circle(c, r, UiTokens.COLOR_SURFACE_SLOT, true, -1.0, true)
	if _ring_alpha > 0.0:
		draw_arc(c, r - _RING * 0.5, 0.0, TAU, 64, Color(UiPalette.primary(), _ring_alpha), _RING, true)
	match state:
		State.LOCKED:
			draw_texture_rect(LOCK, Rect2(c - Vector2.ONE * _LOCK * 0.5, Vector2.ONE * _LOCK), false, UiTokens.COLOR_TEXT_MUTED)
		State.ADD:
			var h := _PLUS * 0.5
			draw_line(c - Vector2(h, 0), c + Vector2(h, 0), UiTokens.COLOR_TEXT_SECONDARY, _PLUS_STROKE, true)
			draw_line(c - Vector2(0, h), c + Vector2(0, h), UiTokens.COLOR_TEXT_SECONDARY, _PLUS_STROKE, true)
	if is_new:
		draw_circle(c + Vector2(r, -r) * 0.72, _DOT * 0.5, UiTokens.COLOR_BADGE_UNREAD, true, -1.0, true)

func _has_point(p: Vector2) -> bool:
	return p.distance_to(size * 0.5) <= maxf(minf(size.x, size.y), UiTokens.SIZE_TOUCH_MIN) * 0.5

func _gui_input(e: InputEvent) -> void:
	if holdable and not item.is_empty():
		_hold_input(e)
		return
	var touch := DisplayServer.is_touchscreen_available()
	var is_press: bool = (touch and e is InputEventScreenTouch) or \
		(not touch and e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT)
	if not is_press: return
	if e.pressed:
		_down = true
		UiMotion.press(self, true)
	elif _down:
		_down = false
		UiMotion.press(self, false)
		if _has_point(e.position) and not item.is_empty() and state != State.LOCKED: tapped.emit(str(item.get("id", "")))
	accept_event()

## SEN-C-818: a holdable slot's press through its arbiter (CELL): tap on a quick still release, held() on the lift, nothing
## once the finger moved past the slop (the scroll container takes it) or a second finger came down.
func _hold_input(e: InputEvent) -> void:
	for o: Dictionary in _arbiter.feed(e, clock.call()):
		match o.kind:
			&"tap":
				_release()
				if _has_point(e.position if "position" in e else size * 0.5) and state != State.LOCKED: tapped.emit(str(item.get("id", "")))
			&"cancel", &"long_press", &"drop":
				_release()
	var down: bool = (e is InputEventScreenTouch or e is InputEventMouseButton) and e.pressed
	if down and _arbiter.is_active() and not _down:
		_down = true
		UiMotion.press(self, true)
	set_process(_arbiter.is_active())
	# Held (lifted): the touch is the slot's, the scroll behind must not take it.
	if _arbiter.is_lifted() or _arbiter.is_dragging(): accept_event()
	elif e is InputEventScreenTouch or e is InputEventMouseButton: accept_event()

func _process(_delta: float) -> void:
	for o: Dictionary in _arbiter.tick(clock.call()):
		if o.kind == &"lift":
			_release()
			if OS.has_feature("mobile"): Input.vibrate_handheld(HOLD_BUZZ_MS)
			held.emit(str(item.get("id", "")))
	if not _arbiter.is_active(): set_process(false)

func _release() -> void:
	if not _down: return
	_down = false
	UiMotion.press(self, false)
