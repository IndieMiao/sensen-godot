extends GdUnitTestSuite
## P0Online (SGODOT-227): the outpost room client. Frame v1 decoding against bytes written by the P0
## server's encoder (tests/fixtures/p0/frame_v1.hex), the join / roster / seat messages, and inputs
## sent only when something changed.

class FakeCrowd extends Node:
	var rosters: Array = []
	var samples: Array = []
	func roster(members: Dictionary) -> void: rosters.append(members.duplicate())
	func sample(id: int, state: Dictionary) -> void: samples.append([id, state])

var online: P0Online
var crowd: FakeCrowd
var sent: Array

func before_test() -> void:
	online = auto_free(P0Online.new())
	crowd = auto_free(FakeCrowd.new())
	online.crowd = crowd
	sent = []
	online.transport = func(m: Dictionary): sent.append(m)

func _fixture() -> PackedByteArray:
	return FileAccess.get_file_as_string("res://tests/fixtures/p0/frame_v1.hex").strip_edges().hex_decode()

func _join(epoch := 3, self_id := 1, room := 1, rejoined := false) -> void:
	online._message(JSON.stringify({"t": "joined", "outpost": "sh_tea_1", "room": room, "capacity": 12, "rejoined": rejoined, "self": self_id, "epoch": epoch}))

func test_ws_url_follows_the_p0_server_url() -> void:
	assert_str(P0Online.ws_url("http://127.0.0.1:3110/v1")).is_equal("ws://127.0.0.1:3110/v1/p0/online")
	assert_str(P0Online.ws_url("https://p0.example.com/v1/")).is_equal("wss://p0.example.com/v1/p0/online")

## C-328: the dynamic farm's rooms (`/v1/parcels/online`) take the sign-in token alone; P0's headers are unchanged.
func test_the_dynamic_farm_handshake_is_the_bearer_token_alone() -> void:
	assert_str(P0Online.ws_url("https://farm.example.com/dynamicfarm/v1", "/parcels/online")).is_equal("wss://farm.example.com/dynamicfarm/v1/parcels/online")
	online.player_id = "p-1"
	online.access_key = "k"
	online.version = 7
	assert_array(Array(online.handshake_headers())).is_equal(["x-p0-player: p-1", "x-p0-key: k", "x-p0-version: 7"])
	online.bearer = "tok"
	assert_array(Array(online.handshake_headers())).is_equal(["authorization: Bearer tok"])

func test_decodes_the_server_frame_bytes() -> void:
	var states := P0Online.decode_frame(_fixture(), 3)
	assert_int(states.size()).is_equal(2)
	assert_int(states[0].id).is_equal(1)
	assert_vector(states[0].position).is_equal_approx(Vector3(1.25, 0, -2.5), Vector3.ONE * 0.0001)
	assert_float(states[0].yaw).is_equal_approx(0.75, 0.0001)
	assert_str(P0Online.ACTIONS[states[0].action]).is_equal("walk")
	assert_int(states[0].seq).is_equal(7)
	assert_str(P0Online.ACTIONS[states[1].action]).is_equal("sit")
	assert_int(P0Online.frame_tick(_fixture())).is_equal(42)

func test_frames_for_another_epoch_or_truncated_are_ignored() -> void:
	assert_array(P0Online.decode_frame(_fixture(), 2)).is_empty()
	assert_array(P0Online.decode_frame(_fixture().slice(0, 30), 3)).is_empty()

func test_sit_matches_the_crowd_action_index() -> void:
	assert_int(P0Online.ACTIONS.find("sit")).is_equal(load("res://modules/net/online_crowd.gd").SIT_ACTION)
	assert_array(P0Online.ACTIONS.slice(0, OnlineSpace.ACTIONS.size())).is_equal(OnlineSpace.ACTIONS)

func test_roster_feeds_the_crowd_without_ourselves_and_frames_skip_us() -> void:
	_join(3, 1)
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [{"id": 1, "player": "me-000001", "seat": ""}, {"id": 4, "player": "them-00004", "seat": ""}]}))
	assert_array(crowd.rosters[-1].keys()).is_equal([4])
	online._frame(_fixture())
	assert_int(crowd.samples.size()).is_equal(1)
	assert_int(crowd.samples[0][0]).is_equal(4)
	online._frame(_fixture())   # same tick again: dropped
	assert_int(crowd.samples.size()).is_equal(1)
	online._message(JSON.stringify({"t": "left", "id": 4, "count": 1}))
	assert_bool(crowd.rosters[-1].is_empty()).is_true()

## C-380 (the pier's V-1346: a player who never left was gone for about 17 s): in a join, only their `left` takes a member
## out. The join's own roster is the whole room; a later one (the server sends none) adds and updates, drops nobody; a
## new join's roster is the whole room again.
func test_no_member_is_dropped_without_their_left() -> void:
	var said := []
	online.roster_changed.connect(func(): said.append(online.members.size()))
	_join(3, 1)
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [{"id": 1, "player": "me-000001", "seat": ""}, {"id": 4, "player": "them-00004", "seat": ""}]}))
	online._message(JSON.stringify({"t": "peer", "count": 3, "member": {"id": 5, "player": "kai-000005", "seat": ""}}))
	assert_array(online.members.keys()).contains_exactly_in_any_order([1, 4, 5])
	online._message(JSON.stringify({"t": "roster", "count": 1, "members": [{"id": 1, "player": "me-000001", "seat": ""}]}))
	assert_array(online.members.keys()).contains_exactly_in_any_order([1, 4, 5])
	assert_array(crowd.rosters[-1].keys()).contains_exactly_in_any_order([4, 5])
	online._message(JSON.stringify({"t": "peer", "count": 3, "member": null}))   # nothing to add: nothing changes
	assert_array(online.members.keys()).contains_exactly_in_any_order([1, 4, 5])
	online._frame(_fixture())   # a frame without someone is no leave either
	assert_array(online.members.keys()).contains_exactly_in_any_order([1, 4, 5])
	online._message(JSON.stringify({"t": "left", "id": 5, "count": 2}))
	assert_array(online.members.keys()).contains_exactly_in_any_order([1, 4])
	assert_array(crowd.rosters[-1].keys()).is_equal([4])
	_join(4, 2, 2)   # another layer: its roster is the room
	online._message(JSON.stringify({"t": "roster", "count": 1, "members": [{"id": 2, "player": "me-000001", "seat": ""}]}))
	assert_array(online.members.keys()).is_equal([2])
	assert_array(said).is_equal([2, 3, 3, 2, 1])

## SGODOT-218: the join names the kit drawn there (the market plaza's own instances); none set, the join is as before.
func test_the_join_names_the_kit_drawn_there() -> void:
	online.outpost = "sh_market_1"
	online.spawn_at = Vector2(1, 2)
	assert_dict(online.join_message()).is_equal({"t": "join", "outpost": "sh_market_1", "at": [1.0, 2.0]})
	online.layout = "market_plaza"
	online.appearance = {"hair": "h1"}
	assert_dict(online.join_message()).is_equal({"t": "join", "outpost": "sh_market_1", "at": [1.0, 2.0],
		"appearance": {"hair": "h1"}, "layout": "market_plaza"})

## C-731: a visit's places (the dynamic farm's square) go with its joins until the first `joined`, then never again (a
## reconnect stands where the server keeps it); none set (P0's rooms), the join names none.
func test_the_visit_places_go_with_its_first_join_only() -> void:
	online.outpost = "df-post:washington_square"
	online.spawn_at = Vector2(1, 2)
	assert_bool(online.join_message().has("spawns")).is_false()
	online.spawns = [Vector2(1, 2), Vector2(2, 2.5)]
	assert_array(online.join_message().spawns).is_equal([[1.0, 2.0], [2.0, 2.5]])
	assert_array(online.join_message().at).is_equal([1.0, 2.0])
	_join()
	assert_bool(online.join_message().has("spawns")).is_false()

## C-394: the fixed emotes. The join names the emotes this client draws (none named: P0's rooms and 0.4.8 get none sent);
## emote() goes out only while joined; another's emote is told for this epoch, from someone in the room, never our own.
func test_emotes_are_named_in_the_join_sent_while_joined_and_told_from_the_room() -> void:
	online.outpost = "df-pier:aquatic_park"
	online.spawn_at = Vector2(1, 2)
	assert_bool(online.join_message().has("emotes")).is_false()
	online.emotes = ["wave", "heart"]
	assert_array(online.join_message().emotes).is_equal(["wave", "heart"])
	assert_bool(online.emote("heart")).is_false()
	assert_array(sent).is_empty()
	_join()
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [{"id": 1, "player": "me-000001"}, {"id": 4, "player": "them-00004"}]}))
	assert_bool(online.emote("heart")).is_true()
	assert_dict(sent[-1]).is_equal({"t": "emote", "epoch": 3, "emote": "heart"})
	var told := []
	online.emoted.connect(func(id, kind): told.append([id, kind]))
	online._message(JSON.stringify({"t": "emote", "epoch": 3, "id": 4, "emote": "wave"}))
	online._message(JSON.stringify({"t": "emote", "epoch": 2, "id": 4, "emote": "wave"}))
	online._message(JSON.stringify({"t": "emote", "epoch": 3, "id": 1, "emote": "wave"}))
	online._message(JSON.stringify({"t": "emote", "epoch": 3, "id": 9, "emote": "wave"}))
	assert_array(told).is_equal([[4, "wave"]])

func test_joined_reports_room_and_rejoin() -> void:
	var got := []
	online.joined.connect(func(info): got.append(info))
	_join(5, 2, 2, true)
	assert_int(online.room).is_equal(2)
	assert_int(online.epoch).is_equal(5)
	assert_bool(got[0].rejoined).is_true()

func test_seat_messages_update_members() -> void:
	_join()
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [{"id": 1, "player": "me-000001", "seat": ""}, {"id": 4, "player": "them-00004", "seat": ""}]}))
	online._message(JSON.stringify({"t": "seat", "id": 4, "seat": "seat_table1_1"}))
	assert_str(online.seat_of(4)).is_equal("seat_table1_1")
	assert_int(online.sit("seat_table1_2")).is_equal(1)
	assert_dict(sent[-1]).is_equal({"t": "act", "seq": 1, "epoch": 3, "action": "sit", "node": "seat_table1_2"})

func test_inputs_are_sent_only_when_something_changed() -> void:
	var pos := {"position": Vector3(1, 0, -1), "yaw": 0.5, "action": "walk"}
	online.source = func(): return pos
	_join()
	online._tick(0.2)
	assert_int(sent.filter(func(m): return m.t == "input").size()).is_equal(1)
	online._tick(0.2)   # same position and action
	assert_int(sent.filter(func(m): return m.t == "input").size()).is_equal(1)
	pos.position = Vector3(1.5, 0, -1)   # lambdas capture by value: mutate, don't reassign
	online._tick(0.2)
	var inputs := sent.filter(func(m): return m.t == "input")
	assert_int(inputs.size()).is_equal(2)
	assert_dict(inputs[1]).contains_key_value("x", 1.5)
	assert_int(int(inputs[1].epoch)).is_equal(3)

func test_the_handshake_carries_the_demo_key_only_when_there_is_one() -> void:
	var o: P0Online = auto_free(P0Online.new())
	o.url = "ws://127.0.0.1:9/v1/p0/online"
	o.player_id = "key-test-player"
	o.start("sh_tea_1", Vector2.ZERO)
	assert_array(o.socket.handshake_headers).is_equal(PackedStringArray(["x-p0-player: key-test-player"]))
	o.stop()
	o.access_key = "demo-key-1"
	o.start("sh_tea_1", Vector2.ZERO)
	assert_array(o.socket.handshake_headers).contains(["x-p0-key: demo-key-1"])
	o.stop()

## C-373: the ping runs on real time. `frames` frames each `frame_ms` of real time apart, each with the delta Godot hands
## _process for it (clamped to max_physics_steps_per_frame / physics_ticks_per_second); the clock's msec of each ping.
func _ping_times(frames: int, frame_ms: int, dt: float) -> Array:
	var t := {"ms": 5000}
	online.clock = func(): return t.ms
	var pings: Array = []
	online.transport = func(m: Dictionary):
		if m.t == "ping": pings.append(t.ms)
	_join()
	for i in frames:
		online._tick(dt)
		t.ms += frame_ms
	return pings

func test_slow_frames_still_ping_every_ten_seconds_of_real_time() -> void:
	# 2 frames a second (the software-rendered emulator of SEN-C-330#40 ran at 3 to 5): Godot's delta is 8/60 s a frame,
	# so 10 s of deltas would take 37.5 s, past the server's 30 s idle limit
	var clamped := float(Engine.max_physics_steps_per_frame) / Engine.physics_ticks_per_second
	var pings := _ping_times(600, 500, clamped)   # 5 minutes
	assert_int(pings.size()).is_equal(29)
	var at := 5000
	for p in pings:
		assert_int(int(p) - at).is_between(10000, 10500)
		at = int(p)

func test_pings_at_a_normal_frame_rate_are_not_more_often() -> void:
	var pings := _ping_times(3600, 16, 0.016)   # 57.6 s at 60 frames a second
	assert_int(pings.size()).is_equal(5)
	var at := 5000
	for p in pings:
		assert_int(int(p) - at).is_between(10000, 10016)
		at = int(p)

func test_a_new_connection_waits_a_full_period_for_its_ping() -> void:
	var t := {"ms": 0}
	online.clock = func(): return t.ms
	_join()
	online._tick(0.1)
	t.ms = 9000
	online._reset()   # the connection dropped: the next one sends its join, then pings 10 s after its first tick
	online._tick(0.1)
	t.ms = 18000
	online._tick(0.1)
	assert_int(sent.filter(func(m): return m.t == "ping").size()).is_equal(0)
	t.ms = 19000
	online._tick(0.1)
	assert_int(sent.filter(func(m): return m.t == "ping").size()).is_equal(1)

## C-391: the server takes a visitor out of a farm's room (`departed`, C-390): the room stops for good, no reconnect.
func test_departed_stops_the_room_for_good() -> void:
	online.outpost = "df-farm:sf:p-3512001"
	online._stopped = false
	_join()
	online._message(JSON.stringify({"t": "roster", "members": [{"id": 1, "player": "a"}, {"id": 2, "player": "b"}]}))
	var codes: Array = []
	online.departed.connect(func(code: String): codes.append(code))
	online._message(JSON.stringify({"t": "departed", "code": "VISIT_ENDED"}))
	assert_array(codes).is_equal(["VISIT_ENDED"])
	assert_bool(online._stopped).is_true()
	assert_int(online.epoch).is_equal(0)
	assert_dict(online.members).is_empty()
	assert_float(online._retry_left).is_less(0.0)
