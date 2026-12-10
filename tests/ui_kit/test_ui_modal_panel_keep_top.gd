extends GdUnitTestSuite
## SEN-C-684 (design SEN-C-682 D-1848 §1, owner SEN-Q-1079): the modal panel's `width`, set_insets() and `keep_top` (once
## open, a change of height moves only the foot; the scrolling part gives way first), ToastLayer.anchor_below() (a toast
## under a panel's foot; SEN-C-688: above or over its top band when the foot leaves no room) and UiKeeperBar.in_panel (the
## bar at the top of a panel's body).

## A 360 × 780 screen to host on (a full-rect child takes its size).
func _screen() -> Control:
	var top := CanvasLayer.new()
	add_child(auto_free(top))
	var host := Control.new()
	host.theme = UiKit.theme()
	host.size = Vector2(360, 780)
	top.add_child(host)
	return host

func _panel(keep := true, h := 360.0) -> Array:
	var panel := UiModalPanel.new("Jasmine's Market", null)
	panel.width = 336.0
	panel.set_insets(12.0, 16.0)
	panel.keep_top = keep
	var block := Control.new()
	block.custom_minimum_size = Vector2(0, h)
	panel.body.add_child(block)
	_screen().add_child(panel)
	return [panel, block]

## The frame's foot as laid out (M-04's scale only draws it smaller meanwhile).
func _foot(panel: UiModalPanel) -> float: return panel.frame.position.y + panel.frame.size.y

func _settle(frames := 4) -> void:
	for i in frames: await get_tree().process_frame

func test_width_and_insets_size_the_frame_the_body_and_place_the_close() -> void:
	var panel: UiModalPanel = _panel()[0]
	await _settle()
	assert_float(panel.frame.size.x).is_equal(336.0)
	assert_float(panel.body.size.x).is_equal(336.0 - 24.0)
	assert_float(panel.body.get_global_rect().position.x - panel.frame.get_global_rect().position.x).is_equal(12.0)
	# ✕ 12 from the right edge, as on a 288 panel.
	var glyph_right := panel.close_button().position.x + UiTokens.SIZE_TOUCH_MIN * 0.5 + 7.0
	assert_float(336.0 - glyph_right).is_equal_approx(float(UiTokens.SPACE_S5), 0.5)
	# The default stays the 288 panel.
	var plain := UiModalPanel.new("Bag", null)
	_screen().add_child(plain)
	await _settle(1)
	assert_float(plain.frame.size.x).is_equal(float(UiTokens.SIZE_PANEL_W))

func test_kept_top_stays_while_the_foot_moves() -> void:
	var parts := _panel()
	var panel: UiModalPanel = parts[0]
	var block: Control = parts[1]
	panel.open()
	await _settle()
	var top := panel.frame_top()
	var foot := _foot(panel)
	block.custom_minimum_size.y = 440.0   # a picked card coming in
	await _settle(2)
	assert_float(panel.frame_top()).is_equal_approx(top, 0.5)
	assert_float(_foot(panel)).is_equal_approx(foot + 80.0, 1.0)
	block.custom_minimum_size.y = 300.0   # a card folding away
	await _settle(2)
	assert_float(panel.frame_top()).is_equal_approx(top, 0.5)

func test_without_keep_top_the_panel_stays_centred() -> void:
	var parts := _panel(false)
	var panel: UiModalPanel = parts[0]
	var block: Control = parts[1]
	panel.open()
	await _settle()
	var top := panel.frame_top()
	block.custom_minimum_size.y = 440.0
	await _settle(2)
	assert_float(panel.frame_top()).is_equal_approx(top - 40.0, 1.0)

func test_kept_top_lets_the_scrolling_part_give_way_before_it_moves() -> void:
	var parts := _panel(true, 100.0)
	var panel: UiModalPanel = parts[0]
	var block: Control = parts[1]
	var grid := Control.new()
	grid.custom_minimum_size = Vector2(0, 300)
	panel.scrolling(grid)
	panel.open()
	await _settle()
	var top := panel.frame_top()
	# Taller than the room under the kept top: the scroll gives way, the top stays, the foot stays on the screen.
	assert_float(panel.size.y).is_equal(780.0)
	block.custom_minimum_size.y = 100.0 + (780.0 - panel.over_bottom() - _foot(panel)) + 60.0
	await _settle(2)
	assert_float(panel.frame_top()).is_equal_approx(top, 0.5)
	assert_float(panel.scroll_box().size.y).is_less(300.0)
	assert_float(_foot(panel)).is_less_equal(780.0 - panel.over_bottom() + 0.5)

func test_anchor_below_puts_the_toast_under_a_foot_and_keeps_it_on_the_layer() -> void:
	var toasts := ToastLayer.new()
	_screen().add_child(toasts)
	toasts.set_process(false)
	toasts.anchor_below(600.0, ToastLayer.NARROW_WIDTH)
	toasts.show_toast("Received Carrot Seeds ×3")
	await _settle(2)   # its wrapped line measured
	assert_float(toasts._panel.position.y).is_equal_approx(600.0, 0.5)
	assert_float(toasts._panel.size.x).is_equal(ToastLayer.NARROW_WIDTH)
	# No room under the foot: the card rises just enough to show whole.
	toasts.anchor_below(770.0, ToastLayer.NARROW_WIDTH)
	assert_float(toasts._panel.position.y + toasts._panel.size.y).is_equal_approx(780.0 - UiTokens.SPACE_S4, 0.5)
	# Another anchor lets it go.
	toasts.anchor_bottom(500.0)
	assert_float(toasts._panel.position.y + toasts._panel.size.y).is_equal_approx(500.0, 0.5)

## SEN-C-688: with the panel's top band given, a toast the foot leaves no room for goes 8 above the band (under the ceiling),
## else over the band, centred, clear of ✕'s hit area; with room under the foot it stays there.
func test_anchor_below_without_room_under_the_foot_goes_above_the_band_or_over_it() -> void:
	var toasts := ToastLayer.new()
	_screen().add_child(toasts)
	toasts.set_process(false)
	var band := Rect2(12.0, 300.0, 336.0, 40.0)
	var close := Rect2(299.0, 298.0, 44.0, 44.0)
	toasts.anchor_below(600.0, ToastLayer.NARROW_WIDTH, band, close)
	toasts.show_toast("Received Carrot Seeds ×3")
	await _settle(2)
	var card: Rect2 = toasts._panel.get_rect()
	# 1. Room under the foot: 8 under it as before, at the page's left.
	assert_float(card.position.y).is_equal_approx(600.0, 0.5)
	assert_float(card.position.x).is_equal(float(UiTokens.SPACE_PAGE))
	# 2. No room under it, room over the band: its bottom 8 above the band.
	toasts.anchor_below(770.0, ToastLayer.NARROW_WIDTH, band, close)
	card = toasts._panel.get_rect()
	assert_float(card.end.y).is_equal_approx(300.0 - UiTokens.SPACE_S4, 0.5)
	assert_float(card.position.x).is_equal(float(UiTokens.SPACE_PAGE))
	# 3. Neither (the SEN-C-684#53 640 frame: the band at 41): over the band, centred on it, off ✕.
	var high := Rect2(12.0, 41.0, 336.0, 40.0)
	var high_close := Rect2(299.0, 39.0, 44.0, 44.0)
	toasts.anchor_below(770.0, ToastLayer.NARROW_WIDTH, high, high_close)
	card = toasts._panel.get_rect()
	assert_float(card.get_center().x).is_equal_approx(high.get_center().x, 0.5)
	assert_float(card.get_center().y).is_equal_approx(high.get_center().y, 0.5)
	assert_bool(card.intersects(high_close)).is_false()
	# The room over the band counts only under the ceiling (the safe area's top).
	var band_60 := Rect2(12.0, 60.0, 336.0, 40.0)
	toasts.anchor_below(770.0, ToastLayer.NARROW_WIDTH, band_60, Rect2(), 0.0)
	assert_float(toasts._panel.get_rect().end.y).is_equal_approx(60.0 - UiTokens.SPACE_S4, 0.5)
	toasts.anchor_below(770.0, ToastLayer.NARROW_WIDTH, band_60, Rect2(), 30.0)
	assert_float(toasts._panel.get_rect().get_center().y).is_equal_approx(band_60.get_center().y, 0.5)
	assert_float(toasts._panel.position.y).is_greater_equal(30.0)
	# ✕ where the centred card would meet it: the card moves left of it, still on the band.
	var wide_close := Rect2(270.0, 39.0, 44.0, 44.0)
	toasts.anchor_below(770.0, ToastLayer.NARROW_WIDTH, high, wide_close)
	card = toasts._panel.get_rect()
	assert_bool(card.intersects(wide_close)).is_false()
	assert_float(card.position.x).is_greater_equal(high.position.x)

func test_keeper_bar_in_a_panel_drops_its_title_row_close_and_width() -> void:
	var b := UiKeeperBar.new(UiKeeperBar.Role.MARKET)
	b.title = "Jasmine's Market"
	b.keeper = "Market · Jasmine"
	b.line = "Got something to sell?"
	b.in_panel = true
	var host := VBoxContainer.new()
	host.theme = UiKit.theme()
	host.size = Vector2(312, 200)
	add_child(auto_free(host))
	host.add_child(b)
	await _settle(2)
	assert_bool(b._title_row.visible).is_false()
	assert_bool(b._close.visible).is_false()
	assert_bool(b._keeper.is_visible_in_tree()).is_true()
	assert_bool(b._bubble.is_visible_in_tree()).is_true()
	assert_float(b.size.x).is_equal(312.0)
	b.in_panel = false
	assert_bool(b._title_row.visible).is_true()
	assert_bool(b._close.visible).is_true()
	assert_float(b.custom_minimum_size.x).is_equal(float(UiTokens.SIZE_QUICK_BAR_W))
