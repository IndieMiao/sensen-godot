extends GdUnitTestSuite
## ToastLayer: one at a time, a new toast replaces the old, the same sentence within 2 s only stays up longer
## (q(49) ⑤, SGODOT-233), the duration rule (WP7-B F-08 §3), the v3 look (C-185 §3.5) and action; placement above the
## quick bar / a drawer's fixed decision area (WP2 D-01, SGODOT-202).

var toasts: ToastLayer

func before_test() -> void:
	toasts = ToastLayer.new()
	add_child(auto_free(toasts))
	toasts.position = Vector2.ZERO
	toasts.size = Vector2(360, 800)   # after _ready: it anchors itself full-rect
	toasts.set_process(false)   # tests drive time with advance()

## C-338: the motion shader is compiled once, by prepare() or the first layer, and every layer's card shares it.
func test_the_motion_shader_is_compiled_once_and_shared() -> void:
	ToastLayer.prepare()
	var shader: Shader = ToastLayer._shader
	assert_object(shader).is_not_null()
	assert_object(ToastLayer._compiled.shader).is_same(shader)
	ToastLayer.prepare()
	assert_object(ToastLayer._shader).is_same(shader)
	assert_object((toasts._motion as ShaderMaterial).shader).is_same(shader)
	var other := ToastLayer.new()
	add_child(auto_free(other))
	assert_object((other._motion as ShaderMaterial).shader).is_same(shader)

func test_duration_grows_with_length_and_is_capped() -> void:
	assert_float(ToastLayer.duration_ms("Bag full")).is_equal_approx(float(UiTokens.MOTION_TOAST_BASE_MS), 0.01)
	assert_float(ToastLayer.duration_ms("x".repeat(45))).is_equal_approx(float(UiTokens.MOTION_TOAST_BASE_MS + 2 * UiTokens.MOTION_TOAST_PER20_CHARS_MS), 0.01)
	assert_float(ToastLayer.duration_ms("x".repeat(400))).is_equal_approx(float(UiTokens.MOTION_TOAST_MAX_MS), 0.01)

func test_a_new_toast_replaces_the_one_showing() -> void:
	toasts.show_toast("Sold 3 Radish")
	toasts.show_toast("Bag full · free a slot first")
	assert_str(toasts.current_text()).is_equal("Bag full · free a slot first")   # no queue (q(49) ⑤)
	toasts.advance(UiTokens.MOTION_TOAST_BASE_MS / 1000.0 + 0.01)
	assert_str(toasts.current_text()).is_equal("Bag full · free a slot first")   # 28 chars stay 0.5 s longer
	toasts.advance(UiTokens.MOTION_TOAST_PER20_CHARS_MS / 1000.0)
	assert_str(toasts.current_text()).is_empty()

func test_the_same_sentence_within_two_seconds_only_stays_up_longer() -> void:
	var pops := [0]
	toasts.shown.connect(func(_t, _s): pops[0] += 1)
	toasts.show_toast("Not ready yet", ToastLayer.Severity.REFUSED)
	toasts.advance(1.5)
	toasts.show_toast("Not ready yet", ToastLayer.Severity.REFUSED)
	assert_str(toasts.current_text()).is_equal("Not ready yet")   # no ×2
	assert_int(pops[0]).is_equal(1)   # it did not pop again
	toasts.advance(1.5)
	assert_str(toasts.current_text()).is_equal("Not ready yet")   # 1.5 s after the repeat it is still up
	toasts.advance(1.0)
	assert_str(toasts.current_text()).is_empty()
	toasts.show_toast("Not ready yet", ToastLayer.Severity.REFUSED)
	assert_int(pops[0]).is_equal(2)   # gone, so the next one pops

## C-185 §3.5 (C-186): one white card for every tone, radius 16, no edge, the e3 shadow; the tone is the 24 disc's
## colour (success action/primary, info phone/accent, refused / error action/danger). An item icon replaces the mark.
func test_tones_follow_the_v3_skin() -> void:
	for sev in [ToastLayer.Severity.SUCCESS, ToastLayer.Severity.INFO, ToastLayer.Severity.ERROR]:
		toasts.show_toast("Sold out · restocks in 9h 12m %d" % sev, sev)
		var box := toasts._panel.get_theme_stylebox(&"panel") as UiStyleBox
		assert_str(box.bg_color.to_html()).is_equal(UiTokens.COLOR_SURFACE_RAISED.to_html())
		assert_float(box.border_width).is_equal(0.0)
		assert_float(box.corner_radius.x).is_equal(float(UiTokens.RADIUS_LG))
		assert_str(box.shadow_color.to_html()).is_equal(UiTokens.ELEVATION_E3_COLOR.to_html())
		var want: Color = {ToastLayer.Severity.SUCCESS: UiTokens.COLOR_ACTION_PRIMARY,
			ToastLayer.Severity.INFO: UiTokens.COLOR_PHONE_ACCENT, ToastLayer.Severity.ERROR: UiTokens.COLOR_ACTION_DANGER}[sev]
		assert_str(ToastLayer.disc_color(sev).to_html()).is_equal(want.to_html())
		assert_int(toasts._disc.severity).is_equal(sev)
		assert_bool(toasts._disc.item).is_false()
		assert_object(toasts._glyph.texture).is_null()
		assert_float(toasts._disc.custom_minimum_size.x).is_equal(float(UiTokens.SIZE_TOAST_ICON_V3))
	assert_int(toasts.current_severity()).is_equal(ToastLayer.Severity.ERROR)
	var seeds := P0Logic.icon("seed_carrot")
	toasts.show_toast("Received Carrot Seeds ×3", ToastLayer.Severity.SUCCESS, "", 0.0, seeds)
	assert_bool(toasts._disc.item).is_true()
	assert_object(toasts._glyph.texture).is_same(seeds)

## MS-18: the card's rect is the settled one at once (the motion is drawn), a dismissed toast says nothing at once while
## it fades out, and a replaced one leaves a fading copy behind.
func test_motion_never_moves_the_card_and_dismiss_is_immediate() -> void:
	toasts.show_toast("Rest used today")
	var settled := toasts._panel.position
	assert_float(toasts._panel.modulate.a).is_less(1.0)   # fading in
	toasts.show_toast("Bag full · free a slot first")
	assert_int(toasts.find_children("LeavingToast", "", false, false).size()).is_equal(1)
	assert_float(toasts._panel.position.x).is_equal(settled.x)
	await get_tree().create_timer(UiTokens.MOTION_DURATION_BASE_MS / 1000.0 + 0.1).timeout
	assert_float(toasts._panel.modulate.a).is_equal_approx(1.0, 0.001)
	assert_int(toasts.find_children("LeavingToast", "", false, false).size()).is_equal(0)
	toasts.dismiss()
	assert_str(toasts.current_text()).is_empty()
	assert_bool(toasts._panel.visible).is_true()   # still fading out
	assert_int(toasts._panel.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	await get_tree().create_timer(UiTokens.MOTION_DURATION_QUICK_MS / 1000.0 + 0.1).timeout
	assert_bool(toasts._panel.visible).is_false()

func test_the_action_line_emits_and_closes() -> void:
	var got := []
	toasts.action_pressed.connect(func(a): got.append(a))
	toasts.show_toast("Creel full · 0 free slots · Sell or cook first", ToastLayer.Severity.ERROR, "Open bag")
	assert_str(toasts._action.text).is_equal("Open bag ›")
	assert_bool(toasts._action.is_visible_in_tree()).is_true()
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = false
	toasts._action.gui_input.emit(tap)
	assert_array(got).is_equal(["Open bag"])
	assert_str(toasts.current_text()).is_empty()
	toasts.show_toast("Sold 3 Radish")
	assert_bool(toasts._action.is_visible_in_tree()).is_false()

func test_layer_never_blocks_input_and_tapping_the_toast_dismisses_it() -> void:
	assert_int(toasts.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	toasts.show_toast("Rest used today")
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = false
	toasts._panel.gui_input.emit(tap)
	assert_str(toasts.current_text()).is_empty()

func _bottom() -> float: return toasts._panel.position.y + toasts._panel.size.y

func test_toast_sits_above_the_quick_bar_left_of_the_action_key() -> void:
	toasts.show_toast("Rest used today")
	var bar_top := 800.0 - UiTokens.SIZE_QUICK_BAR_BOTTOM - UiTokens.SIZE_QUICK_BAR_H   # 708, Figma demo 1182:82261
	assert_float(_bottom()).is_equal_approx(bar_top - UiTokens.SPACE_OVERLAY_BODY, 0.5)
	assert_float(toasts._panel.position.x).is_equal(float(UiTokens.SPACE_PAGE))
	assert_float(toasts._panel.size.x).is_equal(float(ToastLayer.WIDTH))
	# The main action key starts at x 249 in the same demo; the toast must end before it.
	assert_float(toasts._panel.position.x + toasts._panel.size.x).is_less(249.0)

func test_drawer_anchor_puts_the_toast_above_its_fixed_area_and_null_restores_the_bar() -> void:
	var fixed := Control.new()
	toasts.add_child(fixed)
	fixed.position = Vector2(16, 724)   # "Fixed decision area" in Figma demo 1182:82389
	fixed.size = Vector2(328, 60)
	toasts.anchor_above(fixed)
	toasts.show_toast("Need 2 more Copper Ore")
	assert_float(_bottom()).is_equal_approx(724.0 - UiTokens.SPACE_OVERLAY_BODY, 0.5)
	fixed.visible = false   # a hidden anchor falls back to the quick bar
	toasts.anchor_above(fixed)
	assert_float(_bottom()).is_equal_approx(700.0, 0.5)
	fixed.visible = true
	toasts.anchor_above(fixed)
	toasts.anchor_above(null)
	assert_float(_bottom()).is_equal_approx(700.0, 0.5)

func test_long_text_grows_upward_from_the_same_edge() -> void:
	toasts.show_toast("Bag full · Radish Seeds ×12 sent to Inbox · 24h to claim")
	await await_idle_frame()
	await await_idle_frame()
	assert_float(toasts._panel.size.y).is_greater(float(UiTokens.SIZE_TOAST_MIN_H))
	assert_float(_bottom()).is_equal_approx(700.0, 0.5)

## A figure stays with the word after it when the toast wraps (不知火舞 on SGODOT-344, 66948360): `Request complete ·` over
## `+20 coins`. Only the shown label carries the no-break space; what the toast says keeps plain spaces.
func test_a_number_never_wraps_away_from_its_unit() -> void:
	assert_str(ToastLayer.keep_units("Request complete · +20 coins")).is_equal("Request complete · +20 coins")
	assert_str(ToastLayer.keep_units("Harvest 3 of 5 · bag full")).is_equal("Harvest 3 of 5 · bag full")
	assert_str(ToastLayer.keep_units("Next request in 9h 12m")).is_equal("Next request in 9h 12m")   # no figure before a space
	assert_str(ToastLayer.keep_units("Bag full · free a slot first")).is_equal("Bag full · free a slot first")
	toasts.show_toast("Request complete · +20 coins", ToastLayer.Severity.SUCCESS)
	assert_str(toasts.current_text()).is_equal("Request complete · +20 coins")
	assert_str(toasts.label().text).is_equal("Request complete · +20 coins")

## C-402 (SEN-C-327 D-819 4B / 4D / 4F / 5B): anchor_pill() is the farm visits' notice — the dark glass pill, full round,
## centred, as wide as its sentence on one line, its top edge at the given y; Info's disc white with an ink "i".
func test_the_pill_is_dark_glass_centred_and_one_line() -> void:
	toasts.theme = UiKit.theme()   # the game's ExtraBold 14: one line is 40 high
	toasts.anchor_pill(110.0)
	assert_bool(toasts.is_pill()).is_true()
	for text in ["Leo is visiting", "Ava and Kai are visiting", "Kai and 2 others are visiting",
			"Didn't go through · try again", "Can't visit this farm right now", "Mia's farm is full · try again later"]:
		toasts.show_toast(text)
		var p := toasts._panel
		var box := p.get_theme_stylebox(&"panel") as UiStyleBox
		assert_str(box.bg_color.to_html()).is_equal(UiTokens.COLOR_GLASS_FILL_STRONG.to_html())
		assert_float(box.corner_radius.x).is_equal(float(UiTokens.RADIUS_PILL))
		assert_float(p.position.y).is_equal(110.0)
		assert_float(absf(p.position.x * 2.0 + p.size.x - 360.0)).is_less_equal(1.0)
		assert_float(p.size.x).is_less_equal(360.0 - UiTokens.SPACE_PAGE * 2.0)
		assert_int(toasts.label().get_line_count()).is_equal(1)
		assert_float(p.size.y).is_equal(float(UiTokens.SIZE_TOAST_MIN_H))
		assert_str(toasts.label().get_theme_color(&"font_color").to_html()).is_equal(UiTokens.COLOR_TEXT_ON_DARK.to_html())
	assert_bool(toasts._disc.on_dark).is_true()
	assert_float(toasts._disc.custom_minimum_size.x).is_equal(float(UiTokens.SIZE_TOAST_ICON))
	var short := toasts._panel.size.x
	toasts.show_toast("Leo is visiting")
	assert_float(toasts._panel.size.x).is_less(short)   # as wide as its sentence
	toasts.show_toast("x ".repeat(60))   # past the screen's width: that width, and it wraps
	assert_float(toasts._panel.size.x).is_equal(360.0 - UiTokens.SPACE_PAGE * 2.0)
	toasts.anchor_above(null)   # back to the card: white, left, 232 wide
	toasts.show_toast("Rest used today")
	assert_bool(toasts.is_pill()).is_false()
	assert_str((toasts._panel.get_theme_stylebox(&"panel") as UiStyleBox).bg_color.to_html()).is_equal(UiTokens.COLOR_SURFACE_RAISED.to_html())
	assert_float(toasts._panel.position.x).is_equal(float(UiTokens.SPACE_PAGE))
	assert_float(toasts._panel.size.x).is_equal(float(ToastLayer.WIDTH))
	assert_bool(toasts._disc.on_dark).is_false()

## C-402 (V-1436): the pill stays under the controls given while they show (the guide bar), also one that comes while
## the pill is up, and goes back up when they go.
func test_the_pill_stays_under_the_guide_bar() -> void:
	var guide := Control.new()
	toasts.add_child(guide)
	guide.position = Vector2(32, 110)
	guide.size = Vector2(296, 50)
	guide.visible = false
	toasts.anchor_pill(110.0, [guide, null])
	toasts.show_toast("Leo is visiting")
	assert_float(toasts._panel.position.y).is_equal(110.0)
	guide.visible = true
	toasts.advance(0.016)
	assert_float(toasts._panel.position.y).is_equal(110.0 + 50.0 + ToastLayer.PILL_GAP)
	assert_bool(toasts._panel.get_rect().intersects(guide.get_rect())).is_false()
	guide.visible = false
	toasts.advance(0.016)
	assert_float(toasts._panel.position.y).is_equal(110.0)

## C-565 (SEN-C-515 D-1388 2B): keep_clear_of() — the pill stays in its place over a name card lower on the screen, goes
## just under one reaching into its place (also one that moves there while the pill is up), and back up when it goes.
func test_the_pill_makes_way_only_for_a_card_in_its_place() -> void:
	var card := Control.new()
	toasts.add_child(card)
	card.position = Vector2(64, 200)
	card.size = Vector2(232, 68)
	toasts.anchor_pill(110.0)
	toasts.keep_clear_of([card, null])
	toasts.show_toast("Friend request sent", ToastLayer.Severity.SUCCESS)
	assert_float(toasts._panel.position.y).is_equal(110.0)   # 2B: the toast in its place, over the card
	assert_bool(toasts._panel.get_rect().intersects(card.get_rect())).is_false()
	card.position.y = 60.0   # its figure near the top bar: the card reaches into the toast's place
	toasts.advance(0.016)
	assert_float(toasts._panel.position.y).is_equal(128.0 + ToastLayer.PILL_GAP)
	assert_bool(toasts._panel.get_rect().intersects(card.get_rect())).is_false()
	card.visible = false
	toasts.advance(0.016)
	assert_float(toasts._panel.position.y).is_equal(110.0)
	card.visible = true
	toasts.keep_clear_of([])
	toasts.advance(0.016)
	assert_float(toasts._panel.position.y).is_equal(110.0)   # let go: back in its place, whatever the card

## C-891 (C-888#32): a toast saying a Chinese name. Where the system has no Chinese face (iOS: boxes) its text draws
## Nunito ExtraBold with Noto Sans SC behind it, the pill measured in it; where it has one (a phone) the text keeps its
## style's Nunito as before, and an English toast keeps it on iOS too.
func test_a_chinese_name_draws_with_noto_sans_sc_where_the_system_has_none() -> void:
	toasts.theme = UiKit.theme()
	toasts.anchor_pill(110.0)
	var system_before: bool = ToastLayer.ChatFont.system_cjk
	var with_cjk: Font = ToastLayer.ChatFont.cjk(&"extrabold")
	for system in [true, false]:
		ToastLayer.ChatFont.system_cjk = system
		for text in ["Blocked 测试C", "You and 测试C are friends now"]:
			toasts.show_toast(text, ToastLayer.Severity.SUCCESS)
			var l := toasts.label()
			assert_bool(l.has_theme_font_override(&"font")).is_equal(not system)
			if not system:
				assert_object(l.get_theme_font(&"font")).is_same(with_cjk)
				var w := with_cjk.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size(&"font_size")).x
				assert_float(toasts._panel.size.x).is_greater_equal(w)
			assert_int(l.get_line_count()).is_equal(1)
	ToastLayer.ChatFont.system_cjk = false
	toasts.show_toast("Blocked Leo", ToastLayer.Severity.SUCCESS)
	assert_bool(toasts.label().has_theme_font_override(&"font")).is_false()   # back to its style's Nunito
	var card := ToastLayer.card(ToastLayer.Severity.SUCCESS, "Blocked 测试C")
	assert_object((card.find_child("Text", true, false) as Label).get_theme_font(&"font")).is_same(with_cjk)
	card.free()
	ToastLayer.ChatFont.system_cjk = system_before
