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
