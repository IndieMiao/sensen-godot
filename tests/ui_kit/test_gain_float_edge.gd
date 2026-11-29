extends GdUnitTestSuite
## C-238 (W-943): a gain float near the screen edge (the stored sheep pen's `+1 Sheep Pen Blueprint` at the right)
## slides in so the whole line stays SPACE_PAGE inside its parent; one in the middle keeps its place.

func _host() -> Control:
	var c := Control.new()
	c.size = Vector2(360, 640)
	add_child(auto_free(c))
	return c

func _float(host: Control, at: Vector2) -> UiGainFloat:
	var f := UiGainFloat.new("+1 Sheep Pen Blueprint", UiGainFloat.Tone.ITEM, UiArt.COIN)
	host.add_child(f)
	f.play(at)
	return f

func test_a_line_at_the_right_edge_slides_in() -> void:
	var f := _float(_host(), Vector2(350, 300))
	assert_float(f.position.x + f.size.x).is_less_equal(360.0 - UiTokens.SPACE_PAGE + 0.01)
	assert_float(f.position.x).is_greater_equal(float(UiTokens.SPACE_PAGE))

func test_a_line_at_the_left_edge_slides_in() -> void:
	var f := _float(_host(), Vector2(4, 300))
	assert_float(f.position.x).is_equal_approx(float(UiTokens.SPACE_PAGE), 0.01)

func test_a_line_in_the_middle_keeps_its_place() -> void:
	var f := _float(_host(), Vector2(180, 300))
	assert_float(f.position.x + f.size.x * 0.5).is_equal_approx(180.0, 0.01)

func test_a_line_wider_than_the_room_is_centred() -> void:
	var host := _host()
	host.size = Vector2(120, 640)
	var f := _float(host, Vector2(110, 300))
	assert_float(f.position.x + f.size.x * 0.5).is_equal_approx(60.0, 0.01)

## C-276 (C-238's V-955): a merge after play() widens a line to the right; it slides back in by its new width.
func _merged(host: Control, at: Vector2) -> UiGainFloat:
	var f := UiGainFloat.new("+1 Carrot", UiGainFloat.Tone.ITEM, UiArt.COIN)
	host.add_child(f)
	f.play(at)
	return f

func _right(f: UiGainFloat) -> float:
	return f.position.x + f.get_combined_minimum_size().x

func test_a_count_merge_near_the_right_edge_slides_back_in() -> void:
	var f := _merged(_host(), Vector2(300, 300))
	assert_float(_right(f)).is_less_equal(360.0 - UiTokens.SPACE_PAGE + 0.01)
	f.text = "+12345 Carrot"   # announce_gains adds to a line still up (`+N Carrot`)
	assert_float(f.size.x).is_equal_approx(f.get_combined_minimum_size().x, 0.01)
	assert_float(_right(f)).is_less_equal(360.0 - UiTokens.SPACE_PAGE + 0.01)
	assert_float(f.position.x).is_greater_equal(float(UiTokens.SPACE_PAGE))
	assert_str(f.text).is_equal("+12345 Carrot")

func test_a_fifth_kind_joining_near_the_right_edge_slides_back_in() -> void:
	var f := _merged(_host(), Vector2(300, 300))
	f.text += " · +1 Sheep Pen Blueprint"   # past four lines a kind joins the newest line
	assert_float(_right(f)).is_less_equal(360.0 - UiTokens.SPACE_PAGE + 0.01)
	assert_float(f.position.x).is_greater_equal(float(UiTokens.SPACE_PAGE))
	assert_str(f.text).is_equal("+1 Carrot · +1 Sheep Pen Blueprint")

func test_a_merge_in_the_middle_keeps_its_place() -> void:
	var f := _merged(_host(), Vector2(120, 300))
	var x := f.position.x
	var y := f.position.y
	f.text = "+12 Carrot"
	assert_float(f.position.x).is_equal_approx(x, 0.01)
	assert_float(f.position.y).is_equal_approx(y, 0.01)

func test_a_merge_wider_than_the_room_is_centred() -> void:
	var f := _merged(_host(), Vector2(300, 300))
	f.text += " · +1 Sheep Pen Blueprint · +1 Cottage Blueprint · +1 Well Blueprint · +1 Pail"
	assert_float(f.position.x + f.size.x * 0.5).is_equal_approx(180.0, 0.01)

func test_text_set_before_play_does_not_move_the_line() -> void:
	var host := _host()
	var f := UiGainFloat.new("+1 Carrot", UiGainFloat.Tone.ITEM, UiArt.COIN)
	host.add_child(f)
	f.position = Vector2(340, 10)
	f.text = "+1 Sheep Pen Blueprint"
	assert_float(f.position.x).is_equal_approx(340.0, 0.01)
