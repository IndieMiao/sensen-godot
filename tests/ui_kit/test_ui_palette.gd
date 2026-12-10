extends GdUnitTestSuite
## SEN-C-687 (owner SEN-Q-1076 "改为方案C"): the dynamic farm's primary is scheme C — #6E9A2A, pressed #5E8622, white on
## it with no outline (SEN-C-674 v3 preview; SEN-C-533 D-1398 / V-1841 3.32:1, pressed 4.28:1). P0 keeps #94C242 with
## the §2.1 outline: the palette is P0's until the dynamic farm's map turns it on, and P0's again when it is off.

const MAP := "res://scenes/dynamic_farm/dynamic_farm_map.tscn"

func after_test() -> void:
	UiPalette.use_dynamic_farm(false)

func _html(c: Color) -> String:
	return c.to_html(false).to_upper()

func _bg(type: StringName, state := &"normal") -> String:
	return _html(UiKit.theme().get_stylebox(state, type).get(&"bg_color"))

func _edge(type: StringName, state: StringName) -> String:
	return _html(UiKit.theme().get_stylebox(state, type).get(&"border_color"))

func _outline(type: StringName) -> int:
	return UiKit.theme().get_constant(&"outline_size", type)

## WCAG 2.1 relative luminance contrast, as SEN-C-533's contrast.py computes it.
func _contrast(a: Color, b: Color) -> float:
	var lum := func(c: Color) -> float:
		var ch := func(v: float) -> float: return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055, 2.4)
		return 0.2126 * ch.call(c.r) + 0.7152 * ch.call(c.g) + 0.0722 * ch.call(c.b)
	var la: float = lum.call(a)
	var lb: float = lum.call(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

func test_the_tokens_are_scheme_c() -> void:
	assert_str(_html(UiTokens.COLOR_ACTION_PRIMARY_DYNAMIC_FARM)).is_equal("6E9A2A")
	assert_str(_html(UiTokens.COLOR_ACTION_PRIMARY_PRESSED_DYNAMIC_FARM)).is_equal("5E8622")
	# P0's own stay (the dynamic farm overrides, it does not replace them)
	assert_str(_html(UiTokens.COLOR_ACTION_PRIMARY)).is_equal("94C242")
	assert_str(_html(UiTokens.COLOR_ACTION_PRIMARY_PRESSED)).is_equal("7DAA32")
	# the contrast the owner saw in SEN-Q-1076's options
	assert_float(_contrast(Color.WHITE, UiTokens.COLOR_ACTION_PRIMARY_DYNAMIC_FARM)).is_equal_approx(3.32, 0.005)
	assert_float(_contrast(Color.WHITE, UiTokens.COLOR_ACTION_PRIMARY_PRESSED_DYNAMIC_FARM)).is_equal_approx(4.28, 0.005)

func test_p0_palette_by_default() -> void:
	assert_bool(UiPalette.dynamic_farm).is_false()
	assert_str(_html(UiPalette.primary())).is_equal("94C242")
	assert_str(_html(UiPalette.primary_pressed())).is_equal("7DAA32")
	assert_int(UiPalette.on_primary_outline_size(2)).is_equal(2)
	assert_str(_bg(&"CmdPrimary")).is_equal("94C242")
	assert_int(_outline(&"CmdPrimary")).is_equal(3)

func test_the_dynamic_farm_recolours_the_theme_and_drops_the_outline() -> void:
	UiPalette.use_dynamic_farm(true)
	assert_str(_html(UiPalette.primary())).is_equal("6E9A2A")
	assert_str(_html(UiPalette.primary_pressed())).is_equal("5E8622")
	assert_int(UiPalette.on_primary_outline_size(2)).is_equal(0)
	for type in [&"CmdPrimary", &"CmdPrimaryCompact", &"CtaBar"]:
		assert_str(_bg(type)).override_failure_message(type).is_equal("6E9A2A")
		assert_str(_bg(type, &"hover")).override_failure_message(type).is_equal("6E9A2A")
		assert_str(_bg(type, &"pressed")).override_failure_message(type).is_equal("5E8622")
		assert_str(_html(UiKit.theme().get_color(&"font_color", type))).is_equal("FFFFFF")
	# the selected chip's and segment's primary edge go with it
	assert_str(_edge(&"FilterChip", &"pressed")).is_equal("6E9A2A")
	assert_str(_edge(&"SegmentTab", &"pressed")).is_equal("6E9A2A")
	for type in UiPalette.ON_PRIMARY_OUTLINED: assert_int(_outline(type)).override_failure_message(type).is_equal(0)
	# danger is not part of it: its fill and outline stay
	assert_str(_bg(&"CmdDestructive")).is_equal(_html(UiTokens.COLOR_ACTION_DANGER))
	assert_int(_outline(&"CmdDestructive")).is_equal(3)
	# twice is once
	UiPalette.recolor(UiKit.theme(), true)
	assert_str(_bg(&"CmdPrimary", &"pressed")).is_equal("5E8622")

func test_off_again_restores_p0_exactly() -> void:
	var before := [_bg(&"CmdPrimary"), _bg(&"CmdPrimary", &"pressed"), _bg(&"CtaBar"), _edge(&"FilterChip", &"pressed"),
		_outline(&"CmdPrimary"), _outline(&"CtaBar"), _outline(&"TypeButtonOnAction")]
	UiPalette.use_dynamic_farm(true)
	UiPalette.use_dynamic_farm(false)
	assert_array([_bg(&"CmdPrimary"), _bg(&"CmdPrimary", &"pressed"), _bg(&"CtaBar"), _edge(&"FilterChip", &"pressed"),
		_outline(&"CmdPrimary"), _outline(&"CtaBar"), _outline(&"TypeButtonOnAction")]).is_equal(before)
	assert_array(before).is_equal(["94C242", "7DAA32", "94C242", "94C242", 3, 3, 3])

## Parts drawn in the primary in code (check box, switch, report drawer's selected line) take the palette's.
func test_parts_in_the_primary_follow() -> void:
	UiPalette.use_dynamic_farm(true)
	var c: UiCheckbox = auto_free(UiCheckbox.new("Remember me"))
	add_child(c)
	c.checked = true
	var box := c.box.get_theme_stylebox(&"panel") as UiStyleBox
	assert_array([_html(box.bg_color), _html(box.border_color)]).is_equal(["6E9A2A", "6E9A2A"])
	UiPalette.use_dynamic_farm(false)
	c.checked = true
	box = c.box.get_theme_stylebox(&"panel") as UiStyleBox
	assert_str(_html(box.bg_color)).is_equal("94C242")

## The map turns the dynamic farm's palette on as it enters the tree and off as it leaves.
func test_the_dynamic_farm_map_turns_it_on_while_it_is_up() -> void:
	var map: Control = (load(MAP) as PackedScene).instantiate()
	add_child(map)
	assert_bool(UiPalette.dynamic_farm).is_true()
	assert_str(_bg(&"CmdPrimary")).is_equal("6E9A2A")
	map.free()
	assert_bool(UiPalette.dynamic_farm).is_false()
	assert_str(_bg(&"CmdPrimary")).is_equal("94C242")
