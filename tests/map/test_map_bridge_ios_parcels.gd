extends GdUnitTestSuite
## SEN-C-885: the iOS map bridge's parcel layers, as MapBridgeAndroid's (test_map_bridge_parcels.gd): the same
## generation, style and request checks, over MapUnderlay.swift's loopback commands; held until READY; long messages
## both ways in PARTs.

class Recording extends MapBridgeIOS:
	var packets: Array = []
	func _put_packet(bytes: PackedByteArray) -> void: packets.append(bytes)
	func sent() -> Array:
		return packets.filter(func(b: PackedByteArray): return not _is_part(b)).map(func(b: PackedByteArray): return b.get_string_from_utf8())
	func parcel_lines() -> Array:
		return sent().filter(func(s: String): return s.begins_with("P") and not s.begins_with("POIS"))

var bridge: Recording
var received: Array
var errors: Array
var readies: Array

func before_test() -> void:
	bridge = Recording.new()
	received = []
	errors = []
	readies = []
	bridge.parcel_query_result.connect(func(r, g, s, body): received.append([r, g, s, body]))
	bridge.parcel_error.connect(func(g, s, code): errors.append([g, s, code]))
	bridge.parcel_ready.connect(func(g, s, body): readies.append([g, s, body]))

func _ready_map() -> void:
	bridge._on_packet("READY|3.0".to_utf8_buffer())

func _answer(s: String) -> void:
	bridge._on_packet(s.to_utf8_buffer())

func test_parcel_commands_wait_for_the_map_and_go_in_order() -> void:
	assert_bool(bridge.supports_parcels()).is_true()
	bridge.set_parcel_sources(10, '{"a":1}')
	bridge.set_parcel_states(10, "[]")
	assert_array(bridge.parcel_lines()).is_empty()
	_ready_map()
	assert_array(bridge.parcel_lines()).contains_exactly(['PSRC|10|{"a":1}', "PSTATES|10|[]"])
	# Ready: straight out.
	bridge.set_parcel_claims(10, "[]")
	assert_str(bridge.parcel_lines().back()).is_equal("PCLAIMS|10|[]")

func test_new_sources_before_the_map_replace_what_was_queued() -> void:
	bridge.set_parcel_sources(10, "old")
	bridge.set_parcel_states(10, "[]")
	bridge.clear_parcel_layers(10)
	bridge.set_parcel_sources(11, "new")
	_ready_map()
	assert_array(bridge.parcel_lines()).contains_exactly(["PSRC|11|new"])

func test_every_parcel_command_has_its_line() -> void:
	_ready_map()
	bridge.set_parcel_sources(10, "config")
	bridge.query_parcel_at(1, 10, Vector2(0.125, 0.875))
	bridge.set_parcel_building_highlight(10, "opaque-1", "p-1")
	bridge.set_parcel_states(10, "[]")
	bridge.set_parcel_claims(10, '[{"block_id":"p-1","nickname":"a|b"}]')
	bridge.set_starter_zone(10, "")
	bridge.set_parcel_miniatures(10, '{"parcels":[]}')
	bridge.clear_parcel_layers(10)
	assert_array(bridge.parcel_lines()).contains_exactly([
		"PSRC|10|config", "PQUERY|1|10|0.125000|0.875000", "PHL|10|opaque-1|p-1", "PSTATES|10|[]",
		'PCLAIMS|10|[{"block_id":"p-1","nickname":"a|b"}]', "PZONE|10|", 'PMINI|10|{"parcels":[]}', "PCLEAR|10"])
	# Cleared: nothing more for that generation.
	bridge.set_parcel_states(10, "[]")
	bridge.query_parcel_at(2, 10, Vector2.ZERO)
	assert_str(bridge.parcel_lines().back()).is_equal("PCLEAR|10")

func test_generations_and_requests_only_go_forward() -> void:
	_ready_map()
	bridge.set_parcel_sources(10, "config")
	bridge.set_parcel_sources(10, "again")
	bridge.set_parcel_sources(0, "zero")
	assert_array(errors).contains_exactly([[10, 0, "invalid_generation"], [0, 0, "invalid_generation"]])
	bridge.query_parcel_at(5, 10, Vector2.ZERO)
	bridge.query_parcel_at(5, 10, Vector2.ZERO)
	assert_array(errors.back()).is_equal([10, 0, "invalid_request_id"])

func test_answers_from_a_departed_scene_or_an_older_tap_are_dropped() -> void:
	_ready_map()
	bridge.set_parcel_sources(10, "config")
	bridge.query_parcel_at(1, 10, Vector2.ZERO)
	_answer("PREADY|10|1|{\"source_ready\":true}")
	bridge.query_parcel_at(2, 10, Vector2.ONE)
	_answer("PRESULT|1|10|1|old-tap")
	_answer("PRESULT|2|10|0|older-style")
	_answer("PRESULT|2|10|1|current")
	assert_array(received).contains_exactly([[2, 10, 1, "current"]])
	assert_array(readies).contains_exactly([[10, 1, "{\"source_ready\":true}"]])
	# Hidden with its scene: cleared first, and its late answers revive nothing.
	bridge.set_map_visible(false)
	assert_array(bridge.sent().slice(-2)).contains_exactly(["PCLEAR|10", "VIS|0"])
	_answer("PRESULT|2|10|1|late")
	_answer("PERROR|10|1|source_timeout")
	assert_int(received.size()).is_equal(1)
	assert_array(errors).is_empty()
	bridge.set_parcel_sources(11, "next")
	_answer("PREADY|10|5|old")
	_answer("PERROR|11|0|layers_failed")
	assert_array(errors).contains_exactly([[11, 0, "layers_failed"]])

func test_answers_may_hold_bars_in_their_json() -> void:
	_ready_map()
	bridge.set_parcel_sources(10, "config")
	bridge.query_parcel_at(1, 10, Vector2.ZERO)
	_answer('PRESULT|1|10|0|{"properties":[{"name":"a|b"}]}')
	assert_array(received).contains_exactly([[1, 10, 0, '{"properties":[{"name":"a|b"}]}']])

func test_long_commands_go_in_parts_under_the_datagram_size() -> void:
	_ready_map()
	bridge.set_parcel_sources(10, "config")
	var rows := []
	for i in 1500: rows.append({"block_id": "p-%d" % i, "selected": false, "claimed": true, "own": false, "name": "小猫"})
	var batch := JSON.stringify(rows)
	bridge.packets.clear()
	bridge.set_parcel_states(10, batch)
	# The first PARTs at once, the rest over the next frames; a command after them waits behind them.
	assert_int(bridge.packets.size()).is_equal(MapBridgeIOS.PARTS_PER_FRAME)
	bridge.set_parcel_claims(10, "[]")
	for i in 8: bridge.poll()
	assert_str(bridge.packets.pop_back().get_string_from_utf8()).is_equal("PCLAIMS|10|[]")
	assert_int(bridge.packets.size()).is_greater(MapBridgeIOS.PARTS_PER_FRAME)
	var whole := PackedByteArray()
	var count := bridge.packets.size()
	for i in count:
		var packet: PackedByteArray = bridge.packets[i]
		assert_int(packet.size()).is_less_equal(MapBridgeIOS.PART_BYTES + 32)
		var head := packet.slice(0, 32).get_string_from_ascii().split("|")
		assert_str(head[0]).is_equal("PART")
		assert_int(int(head[2])).is_equal(i)
		assert_int(int(head[3])).is_equal(count)
		var start := ("PART|%s|%d|%d|" % [head[1], i, count]).length()
		whole.append_array(packet.slice(start))
	assert_str(whole.get_string_from_utf8()).is_equal("PSTATES|10|" + batch)

func test_long_answers_come_back_in_parts() -> void:
	_ready_map()
	bridge.set_parcel_sources(10, "config")
	bridge.query_parcel_at(1, 10, Vector2.ZERO)
	var names := []
	for i in 300: names.append("森森%d" % i)
	var body := JSON.stringify({"names": names})
	var bytes := ("PRESULT|1|10|0|" + body).to_utf8_buffer()
	var size := 1000
	var count := ceili(bytes.size() / float(size))
	# A lost part of an older answer is replaced by the next answer's parts.
	bridge._on_packet(("PART|6|0|3|stale").to_utf8_buffer())
	for i in count:
		var packet := ("PART|7|%d|%d|" % [i, count]).to_utf8_buffer()
		packet.append_array(bytes.slice(i * size, (i + 1) * size))
		bridge._on_packet(packet)
		if i < count - 1: assert_array(received).is_empty()
	assert_array(received).contains_exactly([[1, 10, 0, body]])

func test_the_occlusion_colour_and_surface_mode_for_the_farm_over_the_map() -> void:
	assert_bool(bridge.supports_surface_opacity()).is_true()
	assert_bool(bridge.set_godot_surface_opaque(true)).is_true()
	assert_bool(bridge.set_map_occlusion_color("red")).is_false()
	assert_bool(bridge.set_map_occlusion_color("#E7F0DF")).is_true()
	assert_array(bridge.sent()).contains(["OCCLUDE|#E7F0DF"])
	# Again with LANG's repeats: one sent before the listener was up still lands.
	bridge.packets.clear()
	for i in MapBridgeIOS.CREATE_RESEND_FRAMES: bridge.poll()
	assert_array(bridge.sent()).contains(["OCCLUDE|#E7F0DF"])
