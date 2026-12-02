extends RefCounted
## A dropdown (OptionButton) whose list never fills the screen (SEN-C-320, the owner on SEN-C-319: the birthday lists
## should scroll, not cover the whole screen). The list is at most `rows` rows tall and the rest scrolls; it opens
## with the item picked in the middle of the list, or, while nothing is picked (the placeholder, item 0), with the
## item `rest` names there. A finger (or a held mouse button) dragged up or down scrolls the list; that touch picks
## nothing (V-1032: Godot's own list only highlights the row under the finger and picks it on lifting). A tap still
## picks the row as before; items, picking and the button stay.

## Godot's own size limit, so a list stays as wide as it wants to be.
const WIDE := 16384
## How far (list units) a touch moves before it is a drag that scrolls the list rather than a tap that picks.
const DRAG_SLOP := 10.0
## A drag let go faster than this (list units a second) carries on, slowing over FLING_SECS, as far as
## its speed × FLING_CARRY but never more than FLING_MAX_LISTS list heights; so a quick swipe crosses several
## rows, not only the finger's way, and never shoots to the list's end (V-1041).
const FLING_MIN_SPEED := 200.0
const FLING_CARRY := 0.3
const FLING_SECS := 0.6
const FLING_MAX_LISTS := 1.5
## The speed is the finger's way over the last FLING_WINDOW seconds, over no less time than one frame (1/60 s):
## events are timed when they are handled, and several handled in one frame must not read as an endless speed.
## The move just before the window counts too (SEN-C-325): when frames come slower than the window (about 12 a second
## on V-1049's emulator) the window alone held only the moves handled with the lift, and read no speed.
const FLING_WINDOW := 0.1
const MIN_SPAN := 1.0 / 60.0
## The drag's state, kept on the list while a touch is down.
const _SAMPLES := &"option_rows_samples"   # [[usec, y], …] of the last FLING_WINDOW
const _FLING := &"option_rows_fling"
const _DOWN_Y := &"option_rows_down_y"
const _DOWN_SCROLL := &"option_rows_down_scroll"
const _DRAGGING := &"option_rows_dragging"
## Each item's own disabled flag while a drag holds the items off (so lifting the finger picks nothing).
const _HELD := &"option_rows_held"

## `rest`: func() -> int, the item to open on while nothing is picked; without it the list opens at its top.
static func limit(o: OptionButton, rows: int, rest := Callable()) -> void:
	var list := o.get_popup()
	list.about_to_popup.connect(func():
		# Placed by this height (below the button, as before); fit() then makes it exact.
		list.max_size = Vector2i(WIDE, height(o, rows))
		# The list is laid out after it is shown; this runs once it is up, before its first frame is drawn.
		fit.call_deferred(o, rows, opening_item(o, rest)))
	# The list sees each event first (it highlights, and picks on release); this follows it.
	list.window_input.connect(func(e: InputEvent): drag_input(o, e))
	list.popup_hide.connect(func(): _end_drag(o))

## About the list's height for `rows` rows, measured on a list of the same kind under the same button (same theme).
static func height(o: OptionButton, rows: int) -> int:
	var probe := PopupMenu.new()
	for i in mini(rows, o.item_count): probe.add_radio_check_item(o.get_item_text(i))
	# The list's own row spacing (the v3 look sets it: account_v3_look.gd style_list).
	probe.add_theme_constant_override(&"v_separation", o.get_popup().get_theme_constant(&"v_separation"))
	o.add_child(probe, false, Node.INTERNAL_MODE_BACK)
	var h := probe.get_contents_minimum_size().y
	o.remove_child(probe)
	probe.free()
	return ceili(h)

## The item the list opens on: the one picked, else `rest`'s, else the top.
static func opening_item(o: OptionButton, rest := Callable()) -> int:
	if o.selected > 0: return o.selected
	if rest.is_valid(): return clampi(int(rest.call()), 0, o.item_count - 1)
	return 0

## The open list: exactly `rows` rows tall (its own margins measured as laid out), item `index` in its middle (or as
## near as the list's ends allow).
static func fit(o: OptionButton, rows: int, index: int) -> void:
	var list := o.get_popup()
	if not list.visible or o.item_count == 0: return
	var scroll := _scroll_of(list)
	if scroll == null: return
	_lay_out(list, scroll)
	var bar := scroll.get_v_scroll_bar()
	var row := bar.max_value / o.item_count
	if o.item_count > rows and row > 0.0:
		var h := ceili(rows * row + list.size.y - scroll.size.y)
		list.max_size = Vector2i(WIDE, h)
		list.size = Vector2i(list.size.x, h)
		_lay_out(list, scroll)
	scroll.scroll_vertical = roundi((index + 0.5) * row - bar.page * 0.5)

## A touch on the open list: pressed, moved past DRAG_SLOP, it scrolls the list with the finger and holds the items
## off until it is lifted, so the lift lands on no item. Emulated mouse events from touch (Godot's default) and a held
## mouse button both come here as mouse events.
static func drag_input(o: OptionButton, e: InputEvent) -> void:
	var list := o.get_popup()
	var scroll := _scroll_of(list)
	if scroll == null: return
	var button := e as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			# A touch that stops a moving list only stops it: its lift picks nothing either.
			if _stop_fling(list) and not list.get_meta(_DRAGGING, false):
				list.set_meta(_DRAGGING, true)
				_hold_items(o, true)
			list.set_meta(_DOWN_Y, button.position.y)
			list.set_meta(_DOWN_SCROLL, scroll.scroll_vertical)
			list.set_meta(_SAMPLES, [[Time.get_ticks_usec(), button.position.y]])
		else:
			_sample(list, button.position.y)
			if list.get_meta(_DRAGGING, false): _fling(list, scroll)
			# The list has already ignored this release (its items held off); give them back after it.
			_end_drag.call_deferred(o)
			list.remove_meta(_DOWN_Y)
		return
	var motion := e as InputEventMouseMotion
	if motion == null or not list.has_meta(_DOWN_Y) or not (motion.button_mask & MOUSE_BUTTON_MASK_LEFT): return
	var dy: float = motion.position.y - float(list.get_meta(_DOWN_Y))
	_sample(list, motion.position.y)
	if not list.get_meta(_DRAGGING, false):
		if absf(dy) < DRAG_SLOP: return
		list.set_meta(_DRAGGING, true)
		_hold_items(o, true)
	scroll.scroll_vertical = roundi(float(list.get_meta(_DOWN_SCROLL)) - dy)

## Notes where the finger is now, keeping only the last FLING_WINDOW (and the one before it) of moves.
static func _sample(list: PopupMenu, y: float) -> void:
	var now := Time.get_ticks_usec()
	var samples: Array = list.get_meta(_SAMPLES, [])
	samples.append([now, y])
	while samples.size() > 2 and float(now - int(samples[1][0])) / 1000000.0 > FLING_WINDOW: samples.pop_front()
	list.set_meta(_SAMPLES, samples)

## A drag let go fast: the list carries on the same way and slows to a stop (a new touch stops it).
static func _fling(list: PopupMenu, scroll: ScrollContainer) -> void:
	var speed := release_speed(list.get_meta(_SAMPLES, []), Time.get_ticks_usec())
	if absf(speed) < FLING_MIN_SPEED: return
	var carry := fling_carry(speed, scroll.size.y)
	var tween := list.create_tween()
	tween.tween_property(scroll, ^"scroll_vertical", roundi(scroll.scroll_vertical - carry), FLING_SECS) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	list.set_meta(_FLING, tween)

## How far (list units, + down) a release at `speed` carries a list `list_h` high: speed × FLING_CARRY, at most
## FLING_MAX_LISTS list heights either way.
static func fling_carry(speed: float, list_h: float) -> float:
	var most := FLING_MAX_LISTS * list_h
	return clampf(speed * FLING_CARRY, -most, most)

## The finger's speed (list units a second, + down) as it lifts: its way over the last FLING_WINDOW, over that span
## but at least MIN_SPAN. Where the window starts between two moves (always, when frames come slower than the window),
## the finger's place then is read on the line between them, so the way includes that part of their step at their
## real pace: the finger's true speed there, never more. A finger held still before lifting lifts where its last move
## was, so it has none.
static func release_speed(samples: Array, now_usec: int) -> float:
	if samples.size() < 2: return 0.0
	var start_usec := now_usec - roundi(FLING_WINDOW * 1000000.0)
	var first := samples.size()
	for i in samples.size():
		if int(samples[i][0]) >= start_usec:
			first = i
			break
	if first == samples.size(): return 0.0
	var start_y := float(samples[first][1])
	if first > 0:
		# The window starts between the move before it and its first: the place on the line between them.
		var t0 := int(samples[first - 1][0])
		var t1 := int(samples[first][0])
		var y0 := float(samples[first - 1][1])
		start_y = lerpf(y0, start_y, float(start_usec - t0) / float(t1 - t0)) if t1 > t0 else start_y
	else:
		start_usec = int(samples[0][0])
		if samples.size() - first < 2: return 0.0
	var span := float(int(samples[-1][0]) - start_usec) / 1000000.0
	return (float(samples[-1][1]) - start_y) / maxf(span, MIN_SPAN)

## Stops a moving list; true if it was still moving.
static func _stop_fling(list: PopupMenu) -> bool:
	var tween = list.get_meta(_FLING) if list.has_meta(_FLING) else null
	list.remove_meta(_FLING)
	if tween is Tween and (tween as Tween).is_running():
		(tween as Tween).kill()
		return true
	return false

## Whether the current touch on the list is a drag (scrolling, picking nothing).
static func dragging(o: OptionButton) -> bool:
	return o.get_popup().get_meta(_DRAGGING, false)

static func _end_drag(o: OptionButton) -> void:
	var list := o.get_popup()
	if list.get_meta(_DRAGGING, false): _hold_items(o, false)
	list.remove_meta(_DRAGGING)
	if not list.visible:
		list.remove_meta(_DOWN_Y)
		_stop_fling(list)

## Held off, the items cannot be picked or highlighted (none is lit); they keep their look (the disabled colours and marks are set
## to the normal ones for the drag).
static func _hold_items(o: OptionButton, hold: bool) -> void:
	var list := o.get_popup()
	if hold:
		var was: Array[bool] = []
		for i in list.item_count:
			was.append(list.is_item_disabled(i))
			list.set_item_disabled(i, true)
		list.set_meta(_HELD, was)
		list.set_focused_item(-1)   # nor does the row first touched stay lit
		list.add_theme_color_override(&"font_disabled_color", list.get_theme_color(&"font_color"))
		for mark in [&"radio_checked", &"radio_unchecked"]:
			list.add_theme_icon_override(StringName(mark + "_disabled"), list.get_theme_icon(mark))
	elif list.has_meta(_HELD):
		var was: Array = list.get_meta(_HELD)
		for i in mini(was.size(), list.item_count): list.set_item_disabled(i, was[i])
		list.remove_meta(_HELD)
		list.remove_theme_color_override(&"font_disabled_color")
		for mark in [&"radio_checked_disabled", &"radio_unchecked_disabled"]: list.remove_theme_icon_override(mark)

## Sorts the containers from the list down to its scroll container now, outermost first, rather than later this frame.
static func _lay_out(list: PopupMenu, scroll: ScrollContainer) -> void:
	var chain: Array[Container] = []
	var n: Node = scroll
	while n != null and n != list:
		if n is Container: chain.push_front(n)
		n = n.get_parent()
	for c in chain: c.notification(Container.NOTIFICATION_SORT_CHILDREN)

## The list's own scroll container (an internal node of PopupMenu).
static func _scroll_of(list: PopupMenu) -> ScrollContainer:
	var found := list.find_children("*", "ScrollContainer", true, false)
	return null if found.is_empty() else found[0] as ScrollContainer

## The rows the open list shows (its height over one row), for tests and shots.
static func rows_shown(o: OptionButton) -> float:
	var scroll := _scroll_of(o.get_popup())
	if scroll == null or o.item_count == 0: return 0.0
	var bar := scroll.get_v_scroll_bar()
	return bar.page / (bar.max_value / o.item_count)

## The item in the middle of the open list, for tests and shots.
static func middle_item(o: OptionButton) -> int:
	var scroll := _scroll_of(o.get_popup())
	if scroll == null or o.item_count == 0: return -1
	var bar := scroll.get_v_scroll_bar()
	var row := bar.max_value / o.item_count
	return clampi(floori((scroll.scroll_vertical + bar.page * 0.5) / row), 0, o.item_count - 1)
