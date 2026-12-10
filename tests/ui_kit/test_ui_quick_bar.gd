extends GdUnitTestSuite
## UiQuickBar and UiPinMenu (SGODOT-221, LOCK-04 / 05; plan §10.3, WP7-B F-04 §3).

const T := preload("res://assets/p0/icons/seed_radish.svg")
const ParcelItems := preload("res://modules/dynamic_farm/parcel_items.gd")

var bar: UiQuickBar
var events: Array

func _slots() -> Array:
	return [
		{id = "seed_radish", icon = T, title = "Radish Seeds", quantity = 24, pinned = true},
		{id = "seed_carrot", icon = T, title = "Carrot Seeds", quantity = 6},
		{id = "fert_compost", icon = T, title = "Compost", quantity = 0, pinned = true},
		{id = "seed_bean", icon = T, title = "Beans", quantity = 3},
	]

func before_test() -> void:
	bar = UiQuickBar.new()
	bar.haptics = false
	bar.position = Vector2(12, 400)
	# On the top canvas layer: an earlier suite can leave a scene in the tree (tests/scenes leaks a MapPoc whose
	# HUD would take the press), and the real-input cases need the GUI routing (as #11 5809a810).
	var top := CanvasLayer.new()
	top.layer = 128
	add_child(auto_free(top))
	top.add_child(bar)
	bar.slots = _slots()
	events = []
	for sig in ["slot_tapped", "ghost_tapped", "pin_toggled", "slots_swapped", "slot_removed", "bag_requested", "close_requested", "handle_tapped"]:
		bar.connect(sig, func(a = null, b = null): events.append([sig, a, b]))
	await await_idle_frame()

func _center(i: int) -> Vector2: return bar.cells()[i].get_global_rect().get_center()

func test_slots_draw_their_states() -> void:
	bar.selected = "seed_carrot"
	var S := UiItemCell.State
	var states := bar.cells().map(func(c): return c.state)
	assert_array(states).contains_exactly([S.DEFAULT, S.SELECTED, S.ZERO, S.DEFAULT, S.EMPTY])
	assert_bool(bar.cells()[0].pinned).is_true()
	assert_str(bar.cells()[0].quantity).is_equal("×24")
	assert_str(bar.cells()[4].quantity).is_empty()   # a ghost slot has no count

func test_a_ghost_slot_shows_the_family_without_a_count_or_pin() -> void:
	bar.slots = [{id = "compost", icon = T, title = "Compost", quantity = 6},
		{ghost = true, icon = T, title = "Seeds", pinned = true}]
	var c: UiItemCell = bar.cells()[1]
	assert_int(c.state).is_equal(UiItemCell.State.GHOST)
	assert_str(c.title).is_equal("Seeds")
	assert_str(c.quantity).is_empty()
	assert_bool(c.pinned).is_false()   # never pinned (QuickSlot State=ghost, A-08)
	assert_int(bar.cells()[2].state).is_equal(UiItemCell.State.EMPTY)
	c.tapped.emit()
	assert_array(events).contains_exactly([["ghost_tapped", 1, null]])
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	assert_int(c.state).is_equal(UiItemCell.State.GHOST)   # a ghost never floats

func test_bar_matches_the_figma_frame() -> void:
	assert_vector(bar.size).is_equal(Vector2(UiTokens.SIZE_QUICK_BAR_W, UiTokens.SIZE_QUICK_BAR_H))
	assert_float(bar.end_button().size.x).is_equal(float(UiTokens.SIZE_QUICK_END_W))
	# 5 × 52 + 56 + 5 gaps of 4 = 336 (BAR-1: bar at x 12, Bag end at x 292 of 360).
	assert_float(bar.end_button().position.x).is_equal(280.0)

func test_tap_selects_and_a_ghost_opens_the_bag_tab() -> void:
	bar.cells()[1].tapped.emit()
	bar.cells()[4].tapped.emit()
	assert_array(events).contains_exactly([["slot_tapped", "seed_carrot", null], ["ghost_tapped", 4, null]])

func test_long_press_lifts_and_fades_in_both_drop_zones() -> void:
	# LOCK-04 / 05 v1.11: the lift shows Pin (or Unpin for a pinned slot) and Remove; releasing it there does nothing.
	bar.cells()[1].gesture.emit({kind = &"lift", pos = _center(1)})
	assert_int(bar.cells()[1].state).is_equal(UiItemCell.State.LIFTED)
	var zones := bar.drop_zones()
	assert_int(zones.size()).is_equal(2)
	assert_int(zones[0].kind).is_equal(UiBarDropZone.Kind.PIN)
	assert_int(zones[1].kind).is_equal(UiBarDropZone.Kind.REMOVE)
	var top := bar.get_global_rect().position.y
	var left := bar.get_global_rect().position.x
	assert_vector(zones[0].center).is_equal(Vector2(left + 60.0, top - 96.0))
	assert_vector(zones[1].center).is_equal(Vector2(left + 156.0, top - 96.0))
	bar.cells()[1].gesture.emit({kind = &"cancel", pos = _center(1)})
	assert_array(bar.drop_zones()).is_empty()
	assert_int(bar.cells()[1].state).is_equal(UiItemCell.State.DEFAULT)
	bar.cells()[0].gesture.emit({kind = &"lift", pos = _center(0)})   # radish is pinned
	assert_int(bar.drop_zones()[0].kind).is_equal(UiBarDropZone.Kind.UNPIN)
	assert_array(events).is_empty()

func test_drag_onto_another_slot_swaps_them() -> void:
	var c := bar.cells()[0]
	c.gesture.emit({kind = &"lift", pos = _center(0)})
	c.gesture.emit({kind = &"drag_start", pos = _center(0)})
	assert_bool(bar.is_dragging()).is_true()
	assert_int(c.state).is_equal(UiItemCell.State.EMPTY)   # the source shows a gap while its ghost follows the finger
	c.gesture.emit({kind = &"drag_move", pos = _center(2)})
	assert_int(bar.cells()[2].state).is_equal(UiItemCell.State.DROP_TARGET)
	c.gesture.emit({kind = &"drop", pos = _center(2)})
	assert_array(events).contains_exactly([["slots_swapped", 0, 2]])
	assert_bool(bar.is_dragging()).is_false()
	assert_int(bar.cells()[2].state).is_equal(UiItemCell.State.ZERO)

func test_dropping_on_the_remove_zone_removes() -> void:
	var c := bar.cells()[1]
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	c.gesture.emit({kind = &"drag_start", pos = _center(1)})
	var zone := bar.drop_zones()[1]
	assert_bool(zone.hover).is_false()
	c.gesture.emit({kind = &"drag_move", pos = zone.center + Vector2(30, 20)})   # within 44
	assert_bool(zone.hover).is_true()
	assert_bool(bar.drop_zones()[0].hover).is_false()
	assert_vector(bar._ghost.scale).is_equal(Vector2(0.8, 0.8))
	c.gesture.emit({kind = &"drop", pos = zone.center + Vector2(30, 20)})
	assert_array(events).contains_exactly([["slot_removed", "seed_carrot", null]])
	assert_bool(bar.is_dragging()).is_false()

func test_dragged_slot_rides_above_the_finger() -> void:
	var c := bar.cells()[0]
	c.gesture.emit({kind = &"lift", pos = _center(0)})
	c.gesture.emit({kind = &"drag_start", pos = Vector2(150, 600)})
	var g: UiItemCell = bar._ghost
	assert_float(g.global_position.y + g.custom_minimum_size.y).is_equal(600.0 - 24.0)
	assert_float(g.global_position.x + g.custom_minimum_size.x * 0.5).is_equal(150.0)

func test_release_anywhere_else_flies_back_and_changes_nothing() -> void:
	var c := bar.cells()[1]
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	c.gesture.emit({kind = &"drag_start", pos = _center(1)})
	var top := bar.get_global_rect().position.y
	c.gesture.emit({kind = &"drop", pos = Vector2(_center(1).x, top - 41.0)})   # the old "40 above removes" is gone
	assert_array(events).is_empty()
	assert_bool(bar.is_dragging()).is_false()
	assert_int(c.state).is_equal(UiItemCell.State.DEFAULT)

func test_the_pin_zone_toggles_and_its_own_slot_cancels() -> void:
	var c := bar.cells()[1]
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	c.gesture.emit({kind = &"drag_start", pos = _center(1)})
	c.gesture.emit({kind = &"drop", pos = _center(1)})   # back on its own slot: nothing (v1.11)
	assert_array(events).is_empty()
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	c.gesture.emit({kind = &"drag_start", pos = _center(1)})
	var pin := bar.drop_zones()[0]
	c.gesture.emit({kind = &"drag_move", pos = pin.center})
	assert_bool(pin.hover).is_true()
	c.gesture.emit({kind = &"drop", pos = pin.center})
	assert_array(events).contains_exactly([["pin_toggled", "seed_carrot", true]])
	assert_array(bar.drop_zones()).is_empty()

func test_a_cancel_or_cancel_drag_flies_back() -> void:
	var c := bar.cells()[1]
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	c.gesture.emit({kind = &"drag_start", pos = _center(1)})
	c.gesture.emit({kind = &"cancel"})   # a second finger
	assert_bool(bar.is_dragging()).is_false()
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	c.gesture.emit({kind = &"drag_start", pos = _center(1)})
	bar.cancel_drag()   # app paused / a drawer opening
	assert_bool(bar.is_dragging()).is_false()
	assert_array(bar.drop_zones()).is_empty()
	c.gesture.emit({kind = &"lift", pos = _center(1)})
	bar.cancel_drag()   # lifted, not yet dragging
	assert_array(bar.drop_zones()).is_empty()
	assert_array(events).is_empty()

func test_swipe_up_bag_and_close() -> void:
	bar.cells()[3].gesture.emit({kind = &"swipe_up"})
	bar.end_button().pressed.emit()
	bar.bag_open = true
	assert_str(bar.end_button().get_child(1).text).is_equal("Close")
	bar.end_button().pressed.emit()
	assert_array(events).contains_exactly([["bag_requested", null, null], ["bag_requested", null, null], ["close_requested", null, null]])

func test_collapsed_bar_shows_only_the_handle_and_bag() -> void:
	bar.collapsed = true
	await await_idle_frame()
	assert_bool(bar.cells().any(func(c): return c.visible)).is_false()
	assert_bool(bar.handle_button().visible).is_true()
	# BAR-1-2: the 120×44 target is centred on the 360 screen and rises 4 above the bar.
	assert_float(bar.handle_button().get_global_rect().get_center().x).is_equal_approx(12.0 + UiTokens.SIZE_QUICK_BAR_W * 0.5, 0.5)
	assert_float(bar.handle_button().position.y).is_equal(-4.0)
	assert_float(bar.end_button().position.x).is_equal(280.0)
	bar.handle_button().pressed.emit()
	assert_array(events).contains_exactly([["handle_tapped", null, null]])

func test_capacity_dot_only_while_the_bag_is_closed() -> void:
	bar.capacity_warning = true
	assert_bool(bar.end_button().get_child(2).visible).is_true()
	bar.bag_open = true
	assert_bool(bar.end_button().get_child(2).visible).is_false()

func test_pin_menu_reads_the_new_state_and_offers_the_reverse() -> void:
	var menu := UiPinMenu.new(true)
	add_child(auto_free(menu))
	assert_str(menu.verb()).is_equal("Unpin")
	assert_str(menu._note.text).is_equal("Pinned slots stay when the bar refills")
	assert_bool(menu._badge.visible).is_true()   # Unpin carries the slot's pin badge (§10.3)
	menu.pinned = false
	assert_str(menu.verb()).is_equal("Pin")
	assert_str(menu._note.text).is_equal("Pin to keep it when the bar refills")
	assert_bool(menu._badge.visible).is_false()
	var hits := [0]
	menu.toggled.connect(func(): hits[0] += 1)
	menu.button().activated.emit()
	assert_int(hits[0]).is_equal(1)
	await await_idle_frame()
	assert_float(menu._card.size.x).is_equal(float(UiTokens.SIZE_PIN_MENU_W))

# ---------------------------------------------------------------- real GUI routing

class _Sink extends Node:
	var n := 0
	func _unhandled_input(e: InputEvent) -> void:
		if e is InputEventMouseButton or e is InputEventScreenTouch: n += 1

func test_real_tap_selects_and_never_reaches_unhandled_input() -> void:
	# The bar sits outside any scroll container; its STOP backing keeps slot touches out of the world
	# (map_poc handles map taps in _unhandled_input, SGODOT-212 note).
	var sink := _Sink.new()
	add_child(auto_free(sink))
	await _into_view()
	var at := _center(1)
	_push(_press(at, true))
	_push(_press(at, false))
	await await_idle_frame()
	assert_array(events).contains_exactly([["slot_tapped", "seed_carrot", null]])
	assert_int(sink.n).is_equal(0)

func test_real_long_press_only_lifts() -> void:
	# LOCK-04 / 05 v1.11: a press held and released in place lifts, shows the zones and changes nothing.
	var now := [0]
	for c in bar.cells(): c.clock = func() -> int: return now[0]
	await _into_view()
	var at := _center(1)
	_push(_press(at, true))
	await await_idle_frame()
	now[0] = GestureArbiter.LONG_PRESS_MS + 10
	bar.cells()[1]._process(0.0)
	assert_int(bar.cells()[1].state).is_equal(UiItemCell.State.LIFTED)
	assert_int(bar.drop_zones().size()).is_equal(2)
	_push(_press(at, false))
	await await_idle_frame()
	assert_array(events).is_empty()
	assert_array(bar.drop_zones()).is_empty()

## The headless test viewport is small; routed presses must land inside it.
func _into_view() -> void:
	bar.position = Vector2(12, 20)
	for i in 2: await get_tree().process_frame

## Positions are viewport (canvas) coordinates; the test window is scaled 2×, so push them as local.
func _push(e: InputEvent) -> void: get_viewport().push_input(e, true)

func _press(pos: Vector2, down: bool) -> InputEvent:
	if DisplayServer.is_touchscreen_available():
		var t := InputEventScreenTouch.new()
		t.position = pos
		t.pressed = down
		return t
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	m.position = pos
	m.global_position = pos
	m.pressed = down
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	return m

func test_pin_menu_matches_the_main_and_the_pointer_sits_under_the_card() -> void:
	# Kit components take their fonts from UiKit.theme(); the project theme is still the old app theme.
	var host := Control.new()
	host.theme = UiKit.theme()
	add_child(auto_free(host))
	var one := UiPinMenu.new(false)
	var two := UiPinMenu.new(true)
	host.add_child(one)
	host.add_child(two)
	for i in 3: await get_tree().process_frame
	for m: UiPinMenu in [one, two]:
		# PinMenu 1141:80291 is 200 × 108 in both variants (the note box keeps two lines).
		assert_float(m._card.size.x).is_equal(float(UiTokens.SIZE_PIN_MENU_W))
		assert_float(m._card.size.y).is_equal_approx(108.0, 3.0)
		assert_float(m._pointer.position.y).is_equal(m._card.size.y)
		assert_float(m.get_combined_minimum_size().y).is_equal(m._card.size.y + UiTokens.SIZE_POINTER_H)

func test_bag_only_keeps_just_the_bag_end() -> void:
	bar.bag_only = true
	await await_idle_frame()
	assert_bool(bar.cells().any(func(c): return c.visible)).is_false()
	assert_bool(bar.handle_button().visible).is_false()
	assert_bool(bar.end_button().visible).is_true()
	assert_float(bar.end_button().position.x).is_equal(280.0)

func test_pin_menu_dismisses_after_three_seconds_or_a_press_elsewhere() -> void:
	var menu := UiPinMenu.new(true)
	menu.position = Vector2(20, 40)
	add_child(auto_free(menu))
	await await_idle_frame()
	var gone := [0]
	menu.dismissed.connect(func(): gone[0] += 1)
	menu._process(UiPinMenu.DISMISS_S - 0.1)
	assert_int(gone[0]).is_equal(0)
	menu._process(0.2)
	assert_int(gone[0]).is_equal(1)
	menu._process(5.0)
	assert_int(gone[0]).is_equal(1)   # once
	var other := UiPinMenu.new(false)
	other.position = Vector2(20, 40)
	add_child(auto_free(other))
	await await_idle_frame()
	var hits := [0, 0]
	other.dismissed.connect(func(): hits[0] += 1)
	other.toggled.connect(func(): hits[1] += 1)
	var inside := other._card.get_global_rect().get_center()
	_push(_press(inside, true))
	await await_idle_frame()
	assert_int(hits[0]).is_equal(0)   # a press on the card is not "elsewhere"
	_push(_press(inside + Vector2(0, 200), true))
	await await_idle_frame()
	assert_int(hits[0]).is_equal(1)

func test_pin_badge_sits_at_the_buttons_left_like_the_main() -> void:
	var host := Control.new()
	host.theme = UiKit.theme()
	add_child(auto_free(host))
	var menu := UiPinMenu.new(true)
	host.add_child(menu)
	for i in 3: await get_tree().process_frame
	var b := menu._badge.get_rect()
	assert_vector(b.size).is_equal(Vector2(20, 20))
	assert_float(b.position.x).is_equal(18.0)
	assert_float(b.get_center().y).is_equal(menu.button().size.y * 0.5)
	assert_float(menu._verb.get_rect().get_center().x).is_equal(menu.button().size.x * 0.5)   # verb stays centred

func test_a_drag_released_back_on_its_own_slot_changes_nothing() -> void:
	# LOCK-04 / 05 v1.11: the release point decides; its own slot is a cancel.
	var now := [0]
	for c in bar.cells(): c.clock = func() -> int: return now[0]
	await _into_view()
	var at := _center(1)
	_push(_press(at, true))
	await await_idle_frame()
	now[0] = GestureArbiter.LONG_PRESS_MS + 10
	bar.cells()[1]._process(0.0)
	assert_int(bar.cells()[1].state).is_equal(UiItemCell.State.LIFTED)   # the press really reached the slot
	_push(_move(at + Vector2(30, 0)))
	assert_bool(bar.is_dragging()).is_true()
	_push(_move(at))   # back over its own slot
	_push(_press(at, false))
	await await_idle_frame()
	assert_array(events.filter(func(e): return e[0] in ["pin_toggled", "slots_swapped", "slot_removed"])).is_empty()

func _move(pos: Vector2) -> InputEvent:
	if DisplayServer.is_touchscreen_available():
		var d := InputEventScreenDrag.new()
		d.position = pos
		return d
	var m := InputEventMouseMotion.new()
	m.position = pos
	m.global_position = pos
	m.button_mask = MOUSE_BUTTON_MASK_LEFT
	return m

func test_collapsed_or_bag_only_bar_leaves_its_gap_to_the_world() -> void:
	# The "world" is a STOP catcher under the bar on the same top layer, so nothing an earlier suite left in the
	# tree (a MapPoc HUD) can take the press first (full runs, PR #12 review).
	var world := _World.new()
	world.set_anchors_preset(Control.PRESET_FULL_RECT)
	world.size = Vector2(720, 1280)
	bar.get_parent().add_child(world)
	bar.get_parent().move_child(world, 0)
	await _into_view()
	var gap := bar.get_global_rect().position + Vector2(40, bar.size.y * 0.5)   # where the first slot would be
	for mode in ["collapsed", "bag_only"]:
		bar.collapsed = mode == "collapsed"
		bar.bag_only = mode == "bag_only"
		await await_idle_frame()
		world.n = 0
		_push(_press(gap, true))
		_push(_press(gap, false))
		await await_idle_frame()
		assert_int(world.n).is_equal(2)
	bar.bag_only = false
	await await_idle_frame()
	world.n = 0
	_push(_press(gap, true))
	_push(_press(gap, false))
	await await_idle_frame()
	assert_int(world.n).is_equal(0)   # with cells shown the bar keeps its touches
	world.queue_free()

class _World extends Control:
	var n := 0
	func _ready() -> void: mouse_filter = Control.MOUSE_FILTER_STOP
	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton or e is InputEventScreenTouch: n += 1

func test_slot_at_finds_the_slot_under_a_finger_filled_or_empty() -> void:
	# SGODOT-225: a bag item dragged over the bar lands on the slot under the finger, a gap included.
	await await_idle_frame()
	var cells := bar.cells()
	assert_int(bar.slot_at(cells[1].get_global_rect().get_center())).is_equal(1)
	assert_int(bar.slot_at(cells[4].get_global_rect().get_center())).is_equal(4)   # empty
	assert_int(bar.slot_at(cells[2].get_global_rect().position + Vector2(1, 1 - GestureArbiter.DROP_SLOT_GROW))).is_equal(2)   # in the grown edge, nearer slot 2 than slot 1
	assert_int(bar.slot_at(Vector2(-200, -200))).is_equal(-1)
	bar.collapsed = true
	assert_int(bar.slot_at(cells[1].get_global_rect().get_center())).is_equal(-1)

func test_set_drop_target_lights_a_slot_even_an_empty_one() -> void:
	var cells := bar.cells()
	bar.set_drop_target(4)
	assert_int(cells[4].state).is_equal(UiItemCell.State.DROP_TARGET)
	bar.set_drop_target(1)
	assert_int(cells[1].state).is_equal(UiItemCell.State.DROP_TARGET)
	assert_int(cells[4].state).is_equal(UiItemCell.State.EMPTY)
	bar.set_drop_target(-1)
	assert_int(cells[1].state).is_equal(UiItemCell.State.DEFAULT)

func test_flash_rings_the_slot_of_a_new_item_once() -> void:
	# QuickSlot State=new 1663:101150 (§10.3.3 ④): color/new ring in then out over 600 ms; unknown ids are ignored.
	var cells := bar.cells()
	bar.flash("seed_none")
	bar.flash("seed_carrot")
	await get_tree().create_timer(0.2).timeout
	assert_bool(cells[1].is_flashing()).is_true()
	assert_bool(cells[0].is_flashing()).is_false()
	await get_tree().create_timer(0.6).timeout
	assert_bool(cells[1].is_flashing()).is_false()
	assert_vector(cells[1].size).is_equal(Vector2(UiTokens.SIZE_QUICK_SLOT_W, UiTokens.SIZE_QUICK_SLOT_H))   # no size change
	bar.collapsed = true
	bar.flash("seed_carrot")
	await get_tree().create_timer(0.2).timeout
	assert_bool(cells[1].is_flashing()).is_false()


## B7 (不知火舞 286 6e15f758, option B): a slot's name breaks only between words over the slot's full 52 (`Grapevine` /
## `Cutting`, never `Grapevin` / `e Cutting`); a word wider than that at C10 sets the whole name in C9, the floor.
func test_a_slot_name_breaks_between_words_and_steps_down_to_c9_only() -> void:
	assert_str(String(UiItemCell.quick_name_style("Grapevine Cutting"))).is_equal(String(UiTokens.STYLE_C10_B))
	assert_str(String(UiItemCell.quick_name_style("Radish Seeds"))).is_equal(String(UiTokens.STYLE_C10_B))
	assert_str(String(UiItemCell.quick_name_style("Salt-Grilled Fish"))).is_equal(String(UiTokens.STYLE_C10_B))   # breaks at the hyphen
	assert_str(String(UiItemCell.quick_name_style("Chamomile Seeds"))).is_equal(String(UiTokens.STYLE_C9_B))
	assert_str(String(UiItemCell.quick_name_style("Strawberry"))).is_equal(String(UiTokens.STYLE_C9_B))
	bar.slots = [{id = "cutting_grapevine", icon = T, title = "Grapevine Cutting", quantity = 1},
		{id = "seed_chamomile", icon = T, title = "Chamomile Seeds", quantity = 5}]
	await get_tree().process_frame
	var label := bar.cells()[0]._name as Label
	assert_int(label.autowrap_mode).is_equal(TextServer.AUTOWRAP_WORD)
	assert_float(label.size.x).is_equal(float(UiTokens.SIZE_QUICK_SLOT_W))
	assert_int(label.get_line_count()).is_equal(2)
	assert_str(String((bar.cells()[1]._name as Label).theme_type_variation)).is_equal(String(UiTokens.STYLE_C9_B))

## Every item name's words fit a slot at C9 (the floor): a new name that does not is a naming matter for 李白, not a
## smaller size (不知火舞 B7).
func test_every_item_name_fits_a_slot_at_c9() -> void:
	var th := UiKit.theme()
	var font := th.get_font(&"font", UiTokens.STYLE_C9_B)
	var fs := th.get_font_size(&"font_size", UiTokens.STYLE_C9_B)
	var c := P0Logic.content()
	var names: Array = []
	for cr in c.get("crops", []): names.append_array([str(cr.get("seed_name", "")), str(cr.get("name", ""))])
	for k in c.get("goods", {}): names.append(str(c.goods[k].get("name", "")))
	for k in c.get("materials", {}): names.append(str(c.materials[k].get("name", "")))
	for r in c.get("cooking", {}).get("recipes", []): names.append(str(r.get("name", "")))
	for k in c.get("tools", {}).get("names", {}): names.append(str(c.tools.names[k]))
	for n in names:
		for word in str(n).replace("-", "- ").split(" ", false):
			assert_float(font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x).override_failure_message(str(n)) \
				.is_less_equal(float(UiTokens.SIZE_QUICK_SLOT_W))


## C-77 (Q-109): a slot's name follows the cell's own auto-translation, not the global locale alone. A UI that switches
## translation off (the dynamic farm's parcel) keeps the English title without changing the locale; a translating UI
## (the main farm's P0Ui) shows 中文 as before and re-reads it when the locale or the mode changes.
func test_a_slot_name_follows_the_cells_auto_translation() -> void:
	var kept := TranslationServer.get_locale()
	var t := Translation.new()
	t.locale = "zh_CN"
	t.add_message("Carrot Seeds", "胡萝卜种子")
	TranslationServer.add_translation(t)
	TranslationServer.set_locale("zh_CN")
	await await_idle_frame()
	var name_of := func(b: UiQuickBar) -> String: return str((b.cells()[1]._name as Label).text).replace("\n", "")
	assert_str(name_of.call(bar)).is_equal("胡萝卜种子")   # translating: 中文, refreshed on the locale change
	var english := Control.new()
	english.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var other := UiQuickBar.new()
	other.slots = _slots()   # filled before it joins the tree
	english.add_child(other)
	add_child(auto_free(english))
	await await_idle_frame()
	assert_str(name_of.call(other)).is_equal("Carrot Seeds")
	assert_str(TranslationServer.get_locale()).is_equal("zh_CN")   # the locale is left alone
	assert_str(name_of.call(bar)).is_equal("胡萝卜种子")
	english.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_INHERIT
	await await_idle_frame()
	assert_str(name_of.call(other)).is_equal("胡萝卜种子")
	TranslationServer.set_locale(kept)
	TranslationServer.remove_translation(t)
	await await_idle_frame()
	assert_str(name_of.call(bar)).is_equal("Carrot Seeds")

# ---------------------------------------------------------------- MS-10 refill (C-185 §3.1 D / §4, C-211)

func _farm_bar() -> UiQuickBar:
	var farm := UiQuickBar.new(true)
	farm.haptics = false
	farm.position = Vector2(12, 600)
	bar.get_parent().add_child(farm)
	farm.slots = [{id = "a", icon = T, title = "A", quantity = 1}, {id = "b", icon = T, title = "B", quantity = 2},
		{id = "c", icon = T, title = "C", quantity = 3}]
	return farm

## C-604: the keyboard's 1–5 tap the tiles from the left: on the farm bar the Seeds end, then the slots (an empty one as a
## ghost); past the last, nothing; collapsed, hidden or bag-only, nothing. The plain bar's 1–5 are its five slots.
func test_keys_tap_the_tiles_from_the_left() -> void:
	var farm := _farm_bar()
	var seen := []
	farm.seeds_pressed.connect(func(): seen.append("seeds"))
	farm.slot_tapped.connect(func(id: String): seen.append(id))
	farm.ghost_tapped.connect(func(i: int): seen.append(i))
	await await_idle_frame()
	for i in 6: farm.key_tile(i)
	assert_array(seen).contains_exactly(["seeds", "a", "b", "c", 3])
	seen.clear()
	for flag in ["collapsed", "bag_only"]:
		farm.set(flag, true)
		farm.key_tile(1)
		farm.set(flag, false)
	farm.visible = false
	farm.key_tile(1)
	assert_array(seen).is_empty()
	bar.key_tile(0)
	bar.key_tile(4)
	assert_array(events).contains_exactly([["slot_tapped", "seed_radish", null], ["ghost_tapped", 4, null]])

## An item used up: its icon fades where it was (120), the items after it slide left into the gap (300) and the slot
## left empty shows its frame once they are past; a new item pops in 0.6 → 1 (200).
func test_farm_bar_refills_used_up_slots_and_pops_new_items() -> void:
	UiMotion.reduced = false
	var farm := _farm_bar()
	await await_idle_frame()
	var cells := farm.cells()
	var home: float = cells[0]._surface.position.x
	var pitch: float = cells[1].position.x - cells[0].position.x
	farm.slots = [{id = "b", icon = T, title = "B", quantity = 2}, {id = "c", icon = T, title = "C", quantity = 3}]
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_not_null()
	assert_float(cells[0]._surface.position.x).is_equal_approx(home + pitch, 0.5)   # B starts where it was
	assert_float(cells[1]._surface.position.x).is_equal_approx(home + pitch, 0.5)   # C too
	assert_float(cells[2]._surface.modulate.a).is_equal(0.0)                        # the emptied slot waits
	await await_millis(700)
	assert_float(cells[0]._surface.position.x).is_equal_approx(home, 0.5)
	assert_float(cells[1]._surface.position.x).is_equal_approx(home, 0.5)
	assert_float(cells[2]._surface.modulate.a).is_equal(1.0)
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_null()
	farm.slots = [{id = "b", icon = T, title = "B", quantity = 2}, {id = "c", icon = T, title = "C", quantity = 3},
		{id = "d", icon = T, title = "D", quantity = 1}]
	assert_float(cells[2]._surface.scale.x).is_equal_approx(UiTokens.MOTION_SCALE_SLOT_ENTER, 0.01)
	assert_float(cells[0]._surface.position.x).is_equal_approx(home, 0.5)   # the others stay
	await await_millis(400)
	assert_vector(cells[2]._surface.scale).is_equal_approx(Vector2.ONE, Vector2(0.01, 0.01))
	farm.queue_free()

## C-287 (SEN-C-285 G10): the Seeds end names the seed (without a last ` Seeds` when it does not fit) and counts it as the
## slots do, the count rolling for the same seed; without one it reads `Seeds` and a quiet ×0 over the dimmed icon.
func test_farm_seeds_end_names_and_counts_the_seed() -> void:
	UiMotion.reduced = false
	var farm := _farm_bar()
	farm.seeds_item = {id = "seed_carrot", icon = T, title = "Carrot Seeds", quantity = 3}
	await await_idle_frame()
	var end := farm.seeds_end()
	var label := end.get_node("Label") as Label
	var qty := end.get_node("Quantity") as Label
	var icon := end.get_node("Icon") as TextureRect
	assert_str(label.text).is_equal("Carrot")
	assert_str(qty.text).is_equal("×3")
	assert_float(icon.modulate.a).is_equal(1.0)
	# Name and count under the icon, the count inside the tile at the right (as a slot's).
	assert_float(label.get_global_rect().position.y).is_greater_equal(icon.get_global_rect().end.y - 4.0)
	assert_float(qty.get_global_rect().position.y).is_greater_equal(label.get_global_rect().position.y)
	assert_float(qty.get_global_rect().end.y).is_less_equal(end.get_global_rect().end.y)
	assert_int(qty.horizontal_alignment).is_equal(HORIZONTAL_ALIGNMENT_RIGHT)
	assert_str(farm.seeds_word("Corn")).is_equal("Corn")
	assert_str(farm.seeds_word("Pumpkin Seeds")).is_equal("Pumpkin")
	farm.seeds_item = {id = "seed_carrot", icon = T, title = "Carrot Seeds", quantity = 2}
	assert_bool(UiMotion.rolling(qty)).is_true()
	await await_millis(500)
	assert_str(qty.text).is_equal("×2")
	farm.seeds_item = {id = "seed_corn", icon = T, title = "Corn Seeds", quantity = 5}
	assert_bool(UiMotion.rolling(qty)).is_false()
	assert_str(label.text).is_equal("Corn")
	assert_str(qty.text).is_equal("×5")
	farm.seeds_item = {icon = T}
	assert_str(label.text).is_equal("Seeds")
	assert_str(qty.text).is_equal("×0")
	assert_float(icon.modulate.a).is_equal_approx(UiTokens.OPACITY_ZERO_ICON, 0.001)
	assert_object(icon.texture).is_same(T)
	assert_bool(end.visible).is_true()
	farm.queue_free()

## C-309: every dynamic-farm seed reads whole on the Seeds end's one line: `Sweet Potato Seeds` read `weet Potat` (cut at
## both ends) once C-287 named the seed there. The name steps down to C9 at most and is no longer clipped; at its style it
## fits the tile but for the glyphs' side bearings (a pixel), centred.
func test_farm_seeds_end_shows_every_seed_whole() -> void:
	var farm := _farm_bar()
	await await_idle_frame()
	var end := farm.seeds_end()
	var label := end.get_node("Label") as Label
	assert_str(farm.seeds_word("Sweet Potato Seeds")).is_equal("Sweet Potato")
	assert_str(String(farm.seeds_style("Sweet Potato"))).is_equal(String(UiTokens.STYLE_C9_B))
	assert_str(String(farm.seeds_style("Strawberry"))).is_equal(String(UiTokens.STYLE_C10_B))
	assert_str(String(farm.seeds_style("Carrot"))).is_equal(String(UiTokens.STYLE_C11_B))
	var th := UiKit.theme()
	var names: Dictionary = ParcelItems.NAMES.duplicate()
	names["seed_carrot"] = "Carrot Seeds"
	for id in names:
		if not str(id).begins_with("seed_"): continue
		farm.seeds_item = {id = id, icon = T, title = names[id], quantity = 1}
		await await_idle_frame()
		var style := StringName(label.theme_type_variation)
		var w := th.get_font(&"font", style).get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			th.get_font_size(&"font_size", style)).x
		assert_bool(label.clip_text).override_failure_message(str(id)).is_false()
		assert_float(w).override_failure_message("%s: %s %.0f" % [id, label.text, w]).is_less_equal(UiTokens.SIZE_QUICK_END_FARM_W + 1.0)
		var r := label.get_global_rect()
		assert_float(absf(r.get_center().x - end.get_global_rect().get_center().x)).override_failure_message(str(id)).is_less(0.6)
	farm.seeds_item = {id = "seed_carrot", icon = T, title = "Carrot Seeds", quantity = 1}
	assert_str(String(label.theme_type_variation)).is_equal(String(UiTokens.STYLE_C11_B))
	farm.queue_free()

## C-678 (C-84 §5): with Reduce motion nothing slides or pops — the used-up icon fades out where it was while each slot's
## new item fades in where it is (120); an emptied slot shows its frame at once; an unchanged slot stays as it is.
func test_farm_bar_refill_fades_with_reduced_motion() -> void:
	UiMotion.reduced = true
	var farm := _farm_bar()
	await await_idle_frame()
	var cells := farm.cells()
	var home: float = cells[0]._surface.position.x
	farm.slots = [{id = "b", icon = T, title = "B", quantity = 2}, {id = "c", icon = T, title = "C", quantity = 3}]
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_not_null()   # A fades out where it was
	assert_float(cells[0]._surface.position.x).is_equal(home)            # B does not slide…
	assert_vector(cells[0]._surface.scale).is_equal(Vector2.ONE)
	assert_float(cells[0]._surface.modulate.a).is_equal(0.0)             # …it fades in
	assert_float(cells[1]._surface.modulate.a).is_equal(0.0)
	assert_float(cells[2]._surface.modulate.a).is_equal(1.0)             # the emptied slot's frame at once
	await await_millis(60)
	assert_float(cells[0]._surface.modulate.a).is_between(0.01, 0.99)
	await await_millis(200)
	assert_float(cells[0]._surface.modulate.a).is_equal(1.0)
	assert_float(cells[1]._surface.modulate.a).is_equal(1.0)
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_null()
	farm.slots = [{id = "b", icon = T, title = "B", quantity = 2}, {id = "c", icon = T, title = "C", quantity = 3},
		{id = "d", icon = T, title = "D", quantity = 1}]
	assert_vector(cells[2]._surface.scale).is_equal(Vector2.ONE)         # a new item: no pop…
	assert_float(cells[2]._surface.modulate.a).is_equal(0.0)             # …a fade
	assert_float(cells[0]._surface.modulate.a).is_equal(1.0)             # the others stay
	await await_millis(200)
	assert_float(cells[2]._surface.modulate.a).is_equal(1.0)
	UiMotion.reduced = false
	farm.queue_free()

## The Bag end's coloured bag (C-211, C-185 §3.1 D / §7): the grey SYS_BAG coloured by its own light, orange.
func test_bag_end_icon_is_the_grey_bag_coloured_orange() -> void:
	var tex := UiArt.bag_end()
	assert_object(tex).is_not_null()
	assert_object(UiArt.bag_end()).is_same(tex)
	var img := tex.get_image()
	var grey := UiArt.SYS_BAG.get_image()
	if grey.is_compressed(): grey.decompress()
	assert_vector(Vector2(img.get_size())).is_equal(Vector2(grey.get_size()))
	var c := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
	assert_float(c.r).is_greater(c.g)
	assert_float(c.g).is_greater(c.b)
	assert_float(img.get_pixel(0, 0).a).is_equal(grey.get_pixel(0, 0).a)   # its shape kept

## C-338: the Bag end is baked (tools/ui/bake_bag_end.gd): the same pixels as the tint, none made when a bar is built
## (tinting read the grey bag back from the GPU, a phone's farm entry waiting on it for up to a second).
func test_bag_end_is_the_tint_baked() -> void:
	var baked := UiArt.bag_end().get_image().duplicate() as Image
	if baked.is_compressed(): baked.decompress()
	baked.convert(Image.FORMAT_RGBA8)
	var made := UiArt.tinted(UiArt.SYS_BAG, UiTokens.COLOR_BAR_BAG_SHADE, UiTokens.COLOR_BAR_BAG_LIGHT)
	assert_object(made).is_not_same(UiArt.SYS_BAG)
	var tint := made.get_image().duplicate() as Image
	tint.convert(Image.FORMAT_RGBA8)
	assert_vector(Vector2(baked.get_size())).is_equal(Vector2(tint.get_size()))
	assert_bool(baked.get_data() == tint.get_data()).is_true()
	var before := UiArt._tints.size()
	var farm := UiQuickBar.new(true)
	farm.bag_icon = UiArt.bag_end()
	add_child(farm)
	assert_int(UiArt._tints.size()).is_equal(before)
	farm.queue_free()

## Away (a placement, the bag) the bar keeps what it last showed; back on screen, it refills before the player's eyes.
func test_farm_bar_refills_on_return_what_changed_while_away() -> void:
	UiMotion.reduced = false
	var farm := _farm_bar()
	await await_idle_frame()
	var cells := farm.cells()
	var home: float = cells[0]._surface.position.x
	farm.visible = false
	farm.slots = [{id = "b", icon = T, title = "B", quantity = 2}, {id = "c", icon = T, title = "C", quantity = 3}]
	assert_float(cells[0]._surface.position.x).is_equal(home)   # nothing moves unseen
	farm.visible = true
	await await_idle_frame()
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_not_null()
	assert_float(cells[0]._surface.position.x).is_greater(home + 1.0)
	await await_millis(700)
	assert_float(cells[0]._surface.position.x).is_equal_approx(home, 0.5)
	farm.visible = false
	farm.visible = true
	await await_idle_frame()
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_null()   # nothing changed: nothing plays again
	farm.queue_free()

## The bar's own drag moving slots (a swap) is not a refill: nothing pops, slides or fades for it.
func test_farm_bar_own_swap_does_not_refill() -> void:
	UiMotion.reduced = false
	var farm := _farm_bar()
	await await_idle_frame()
	farm._own_change = true
	farm.slots = [{id = "b", icon = T, title = "B", quantity = 2}, {id = "a", icon = T, title = "A", quantity = 1},
		{id = "c", icon = T, title = "C", quantity = 3}]
	assert_object(farm.get_node_or_null(^"RefillGhost")).is_null()
	assert_vector(farm.cells()[0]._surface.scale).is_equal(Vector2.ONE)
	assert_float(farm.cells()[0]._surface.position.x).is_equal(farm.cells()[2]._surface.position.x)
	farm.queue_free()

## C-302 (SEN-C-294 R3, owner SEN-Q-462): the item the action key uses is framed in gold (`bar/inUse`) on its slot, or on
## the Seeds end when it is the seed shown; one frame at a time, none for an item the bar does not hold.
func test_farm_bar_frames_the_item_in_use() -> void:
	var farm := _farm_bar()
	farm.seeds_item = {id = "seed_x", icon = T, title = "X Seeds", quantity = 2}
	await await_idle_frame()
	assert_object(farm.in_use_target()).is_null()
	farm.in_use = "b"
	assert_object(farm.in_use_target()).is_same(farm.cells()[1])
	var frame := farm.cells()[1]._surface.get_node(^"InUse") as Panel
	var box := frame.get_theme_stylebox(&"panel") as StyleBoxFlat
	assert_str(box.border_color.to_html()).is_equal(UiTokens.COLOR_BAR_IN_USE.to_html())
	assert_bool(box.draw_center).is_false()
	farm.in_use = "seed_x"
	assert_object(farm.in_use_target()).is_same(farm.seeds_end())
	assert_bool(frame.visible).is_false()
	farm.in_use = "nothing_on_the_bar"
	assert_object(farm.in_use_target()).is_null()
	farm.in_use = "a"
	farm.collapsed = true
	assert_object(farm.in_use_target()).is_null()
	farm.queue_free()

## C-302 (SEN-C-294 D2): the Bag end's blue disc writes how many blueprints can be placed, none at 0, not while the bag
## is open, and takes the capacity dot's place.
func test_farm_bag_end_disc_counts_blueprints() -> void:
	var farm := _farm_bar()
	await await_idle_frame()
	var disc := farm.blueprint_disc()
	assert_bool(disc.visible).is_false()
	farm.capacity_warning = true
	farm.blueprints = 2
	assert_bool(disc.visible).is_true()
	assert_str(disc.get("text")).is_equal("2")
	assert_bool(farm._end_dot.visible).is_false()   # the disc wins the corner
	assert_float(disc.size.x).is_equal_approx(26.0 / 1.5, 0.01)
	farm.bag_open = true
	assert_bool(disc.visible).is_false()
	farm.bag_open = false
	farm.blueprints = 0
	assert_bool(disc.visible).is_false()
	assert_bool(farm._end_dot.visible).is_true()
	farm.queue_free()

# ---------------------------------------------------------------- SEN-C-660 two-line names on the farm bar

## The ink of `text` at `font` / `fs` against its baseline: [top, bottom] from the glyphs' boxes (a pixel of padding
## around each, so boxes that only meet still leave the ink apart).
static func _ink(text: String, font: Font, fs: int) -> Vector2:
	var ts := TextServerManager.get_primary_interface()
	var line := TextLine.new()
	line.add_string(text, font, fs)
	var ink := Vector2.ZERO
	for g: Dictionary in ts.shaped_text_get_glyphs(line.get_rid()):
		var off: Vector2 = ts.font_get_glyph_offset(g.font_rid, Vector2i(fs, 0), g.index)
		var size: Vector2 = ts.font_get_glyph_size(g.font_rid, Vector2i(fs, 0), g.index)
		if size.y <= 0.0: continue
		ink = Vector2(minf(ink.x, off.y), maxf(ink.y, off.y + size.y))
	return ink

## Where a centred label's line `i` sits: its baseline in the label's parent's space, as Label draws it.
static func _baseline(l: Label, i: int) -> float:
	var font := l.get_theme_font(&"font")
	var fs := l.get_theme_font_size(&"font_size")
	var spacing := l.get_theme_constant(&"line_spacing")
	var lines := l.get_line_count()
	var block := lines * font.get_height(fs) + (lines - 1) * spacing
	return l.position.y + (l.size.y - block) * 0.5 + font.get_ascent(fs) + i * (font.get_height(fs) + spacing)

## SEN-C-660 (C-649 V-2354 ②): on the farm's frosted bar a name on two lines sets its lines 2 closer, still centred on
## the name band: the first line's glyphs clear the icon's box and the second's clear the ×1, which keeps its place, as
## does the icon. One-line names and the plain (P0) bar are drawn as before.
func test_farm_two_line_names_clear_the_icon_and_the_count() -> void:
	var themed := Control.new()   # the game's theme, as the farm's UI root carries it
	themed.theme = UiKit.theme()
	bar.get_parent().add_child(themed)
	var farm := UiQuickBar.new(true)
	farm.haptics = false
	farm.position = Vector2(12, 600)
	themed.add_child(farm)
	var names := ["Starter Spade", "Sweet Potato", "Strawberry Seeds", "Pail"]
	var slots := []
	for n in names: slots.append({id = n, icon = T, title = n, quantity = 1})
	farm.slots = slots
	bar.slots = [{id = "plain", icon = T, title = "Sweet Potato", quantity = 1}]
	await await_idle_frame()
	for i in names.size():
		var cell := farm.cells()[i]
		var l: Label = cell._name
		var qty: Label = cell._qty
		var base := UiKit.theme().get_constant(&"line_spacing", l.theme_type_variation)
		var font := l.get_theme_font(&"font")
		var fs := l.get_theme_font_size(&"font_size")
		assert_float(cell._icon.position.y).is_equal(0.0)   # the icon at the slot's top padding, as one-line slots
		assert_float(cell._icon.size.y).is_equal(float(UiTokens.SIZE_QUICK_SLOT_ICON))
		assert_float(qty.position.y + qty.size.y * 0.5).is_equal(float(UiTokens.SIZE_QUICK_SLOT_ICON) + 22.0 + 6.0)
		if names[i] == "Pail":
			assert_int(l.get_line_count()).is_equal(1)
			assert_bool(l.has_theme_constant_override(&"line_spacing")).is_false()
			continue
		assert_int(l.get_line_count()).override_failure_message(names[i]).is_equal(2)
		assert_int(l.get_theme_constant(&"line_spacing")).is_equal(base - UiItemCell.QUICK_TWO_LINE_TIGHTEN)
		var words: PackedStringArray = names[i].split(" ")
		var first := _baseline(l, 0) + _ink(words[0], font, fs).x
		var second := _baseline(l, 1) + _ink(words[1], font, fs).y
		var icon_bottom := cell._icon.position.y + cell._icon.size.y
		var qf := qty.get_theme_font(&"font")
		var qfs := qty.get_theme_font_size(&"font_size")
		var qty_top := qty.position.y + (qty.size.y - qf.get_height(qfs)) * 0.5 + qf.get_ascent(qfs) + _ink(qty.text, qf, qfs).x
		assert_float(first).override_failure_message("%s: first line at %.2f, icon to %.2f" % [names[i], first, icon_bottom]).is_greater_equal(icon_bottom)
		assert_float(second).override_failure_message("%s: second line to %.2f, ×1 from %.2f" % [names[i], second, qty_top]).is_less_equal(qty_top)
	assert_bool((bar.cells()[0]._name as Label).has_theme_constant_override(&"line_spacing")).is_false()   # P0's bar
	themed.queue_free()

# ---------------------------------------------------------------- SEN-C-702 a two-line Chinese name on the farm bar

## The outline of `text` at `font` / `fs` against its baseline: [top, bottom] of its glyphs' contours (control points
## included, so never inside the curve). Read at 8× the size and scaled back: the shape a phone draws (×3, ×4), not the
## 1× hinting, which pulls a 10 px Chinese glyph's top up by half a pixel more.
static func _outline(text: String, font: Font, fs: int) -> Vector2:
	var ts := TextServerManager.get_primary_interface()
	var line := TextLine.new()
	line.add_string(text, font, fs)
	var ink := Vector2(INF, -INF)
	for g: Dictionary in ts.shaped_text_get_glyphs(line.get_rid()):
		for p: Vector3 in ts.font_get_glyph_contours(g.font_rid, fs * 8, g.index).get("points", []):
			ink = Vector2(minf(ink.x, p.y / 8.0), maxf(ink.y, p.y / 8.0))
	return ink

## Where label `l`'s character `at` has its line's baseline, in the label's parent's space, as the label draws it: the
## line's top from Label's own layout, plus that line's ascent (a Chinese line's is Noto Sans SC's, taller than Nunito's),
## the label at its pixel-snapped position.
static func _drawn_baseline(l: Label, at: int, line_text: String) -> float:
	var ts := TextServerManager.get_primary_interface()
	var line := TextLine.new()
	line.add_string(line_text, l.get_theme_font(&"font"), l.get_theme_font_size(&"font_size"))
	var y := roundf(l.position.y) if l.get_viewport().gui_snap_controls_to_pixels else l.position.y
	return y + l.get_character_bounds(at).position.y + ts.shaped_text_get_ascent(line.get_rid())

## SEN-C-702 (C-660 V-2528 / V-2509): under P0's 中文 (Noto Sans SC behind Nunito) 「小萝卜种子」 is shown 「小萝卜」 /
## 「种子」, the bar's tightest two-line name: its first line cleared the icon's box by 0.5–0.67 px in C-660's renders.
## The first line's glyphs clear the icon's box, the second's clear the ×1's, and the icon's box clears the ×1: none
## of the three touch. A tighter leading, another font or a moved icon that closes a gap fails here first.
func test_farm_two_line_chinese_name_clears_the_icon_and_the_count() -> void:
	var locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	Localization.set_cjk_fonts(true)
	var themed := Control.new()   # the game's theme, as the farm's UI root carries it
	themed.theme = UiKit.theme()
	bar.get_parent().add_child(themed)
	var farm := UiQuickBar.new(true)
	farm.haptics = false
	farm.position = Vector2(12, 600)
	themed.add_child(farm)
	farm.slots = [{id = "zh_seed", icon = T, title = "小萝卜种子", quantity = 1}]
	await await_idle_frame()
	var cell: UiItemCell = farm.cells()[0]
	var l: Label = cell._name
	var qty: Label = cell._qty
	assert_str(l.text).is_equal("小萝卜\n种子")
	assert_int(l.get_line_count()).is_equal(2)
	var base := UiKit.theme().get_constant(&"line_spacing", l.theme_type_variation)
	assert_int(l.get_theme_constant(&"line_spacing")).is_equal(base - UiItemCell.QUICK_TWO_LINE_TIGHTEN)
	assert_str(qty.text).is_equal("×1")
	var font := l.get_theme_font(&"font")
	var fs := l.get_theme_font_size(&"font_size")
	var ts := TextServerManager.get_primary_interface()
	var shaped := TextLine.new()
	shaped.add_string("萝", font, fs)
	assert_str(ts.font_get_name(ts.shaped_text_get_glyphs(shaped.get_rid())[0].font_rid)).is_equal("Noto Sans SC")   # the bundled fallback, not a system font
	var first := _drawn_baseline(l, 0, "小萝卜") + _outline("小萝卜", font, fs).x
	var second := _drawn_baseline(l, 4, "种子") + _outline("种子", font, fs).y
	var icon_bottom := cell._icon.position.y + cell._icon.size.y
	var qty_top := _drawn_baseline(qty, 1, qty.text) + _outline(qty.text, qty.get_theme_font(&"font"), qty.get_theme_font_size(&"font_size")).x
	assert_float(first).override_failure_message("小萝卜 from %.2f, icon box to %.2f" % [first, icon_bottom]).is_greater(icon_bottom)
	assert_float(second).override_failure_message("种子 to %.2f, ×1 from %.2f" % [second, qty_top]).is_less(qty_top)
	assert_float(icon_bottom).override_failure_message("icon box to %.2f, ×1 from %.2f" % [icon_bottom, qty_top]).is_less(qty_top)
	themed.queue_free()
	Localization.set_cjk_fonts(false)
	TranslationServer.set_locale(locale)
