extends GdUnitTestSuite
## C-302 (SEN-C-294 R2 / R4, owner SEN-Q-462): the modal panel's page tabs in the tag's place (UiPanelTabs,
## UiModalPanel.set_tabs) and the second action's capsule (UiSecondAction).

func test_tabs_take_the_tags_place_and_report_a_tap_on_another_tab() -> void:
	var panel := UiModalPanel.new("Bag", null)
	panel.size = Vector2(360, 800)
	add_child(auto_free(panel))
	var tabs := UiPanelTabs.new(["Items", "Blueprints"])
	panel.set_tabs(tabs)
	await await_idle_frame()
	assert_object(panel.tabs()).is_same(tabs)
	assert_bool(panel.tag().visible).is_false()
	assert_float(tabs.position.x).is_equal_approx(panel.tag().position.x, 0.5)
	# Centred on the band; within the panel, left of ✕.
	assert_float(tabs.position.y + tabs.size.y * 0.5).is_equal_approx(UiTokens.SIZE_PANEL_HEADER_H * 0.5, 0.5)
	assert_float(tabs.position.x + tabs.size.x).is_less_equal(panel.close_button().position.x)
	var picked := []
	tabs.tab_selected.connect(func(i: int): picked.append(i))
	tabs.tab(0).pressed.emit()   # the selected one: nothing
	tabs.tab(1).pressed.emit()
	assert_array(picked).contains_exactly([1])
	tabs.selected = 1
	assert_bool(tabs.tab(1).get("on")).is_true()
	assert_bool(tabs.tab(0).get("on")).is_false()
	tabs.set_dot(1, true)
	assert_bool(tabs.has_dot(1)).is_true()
	assert_bool(tabs.has_dot(0)).is_false()
	# Each tab: its text PAD_X in on each side, a touch-high hit area.
	for i in 2:
		assert_float(tabs.tab(i).size.y).is_equal(float(UiTokens.SIZE_TOUCH_MIN))
		assert_float(tabs.tab(i).size.x).is_greater(UiPanelTabs.PAD_X * 2.0)

func test_second_action_is_a_30_capsule_in_a_44_touch_area() -> void:
	var b := UiSecondAction.new()
	add_child(auto_free(b))
	b.verb = "Flatten"
	b.glyph = preload("res://assets/p0/icons/seed_radish.svg")
	await await_idle_frame()
	assert_bool(b.visible).is_false()   # its owner shows it
	assert_str(b.label().text).is_equal("Flatten")
	assert_float(b.size.y).is_equal(float(UiTokens.SIZE_TOUCH_MIN))
	var box := b.get_theme_stylebox(&"normal") as StyleBoxFlat
	assert_float(UiTokens.SIZE_TOUCH_MIN + box.expand_margin_top + box.expand_margin_bottom).is_equal_approx(UiSecondAction.CAPSULE_H, 0.01)
	assert_float(b.size.x).is_greater(b.label().get_combined_minimum_size().x + UiSecondAction.ICON)
