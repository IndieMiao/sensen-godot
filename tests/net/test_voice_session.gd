extends GdUnitTestSuite

class Backend extends RefCounted:
	signal voice_event(raw: String)
	var calls: Array = []
	func request_permission(id: String): calls.append(["permission", id])
	func connect_voice(id: String, _url: String, _token: String): calls.append(["connect", id])
	func renew_lease(id: String, milliseconds: int): calls.append(["renew", id, milliseconds])
	func disconnect_voice(id: String): calls.append(["disconnect", id])
	func set_microphone(id: String, value: bool): calls.append(["microphone", id, value])
	func set_listening(id: String, value: bool): calls.append(["listening", id, value])

## SEN-C-542: a plugin that says whether the microphone may be used, and opens the app's settings.
class TeamBackend extends Backend:
	var allowed := false
	var mic := true   # SEN-C-740: the device has a microphone
	func microphone_allowed() -> bool: return allowed
	func has_microphone() -> bool: return mic
	func open_app_settings(): calls.append(["settings"])

## SEN-C-642: a plugin that takes the first Sound with the room (connect_voice_with).
class ListenBackend extends TeamBackend:
	func connect_voice_with(id: String, _url: String, _token: String, listen: bool): calls.append(["connect_with", id, listen])

func _fixture(responses: Array) -> Array:
	var backend := Backend.new()
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	voice.set_backend(backend)
	var transport := FakeTransport.new(responses)
	var client := ApiClient.new("https://example.test/v1", transport.callable())
	client.token = "fixture-token"
	var session := FarmSession.new(client)
	return [voice, backend, session, transport]

func _grant(room := "room-1", lease := "lease-1234") -> Dictionary:
	return {"status": 200, "json": {"url": "wss://example.test", "token": "ephemeral-token", "room": room,
		"party_id": "party-1", "lease_id": lease, "capacity": 8, "lease_ms": 20000}}

func _event(voice: PartyVoiceSession, kind: String, extra := {}) -> void:
	voice._on_native_event(JSON.stringify({"event": kind, "session": voice._native_id}.merged(extra)))

func test_permission_denial_does_not_request_voice_credentials() -> void:
	var f := _fixture([])
	f[0].join(f[2])
	_event(f[0], "permission", {"granted": false})
	assert_bool(f[0].active()).is_false()
	assert_str(f[0].error).is_equal("MICROPHONE_DENIED")
	assert_array(f[3].requests).is_empty()

func test_join_is_muted_and_old_native_events_cannot_change_new_session() -> void:
	var f := _fixture([_grant()])
	f[0].join(f[2])
	var permission_id: String = f[0]._native_id
	_event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	assert_str(f[0].state).is_equal("connecting")
	assert_bool(f[0].microphone).is_false()
	f[0]._on_native_event(JSON.stringify({"event": "connected", "session": permission_id, "microphone": true}))
	assert_bool(f[0].microphone).is_false()
	_event(f[0], "connected", {"microphone": false, "participants": [{"id": "peer"}]})
	assert_str(f[0].state).is_equal("connected")
	f[0].set_microphone(true)
	assert_that(f[1].calls[-1][0]).is_equal("microphone")

func test_background_and_membership_change_stop_native_media() -> void:
	var f := _fixture([_grant(), {"status": 200, "json": {"ok": true}}])
	f[0].join(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	f[0].invalidate_membership()
	assert_str(f[0]._native_id).is_empty()
	assert_bool(f[0].active()).is_true()
	f[0]._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_bool(f[0].active()).is_false()
	assert_str(f[0].state).is_equal("idle")

func test_expired_backend_lease_stops_media_before_retry() -> void:
	var f := _fixture([_grant()])
	f[0].join(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	f[0]._lease_deadline = 0
	f[0]._heartbeat_at = Time.get_ticks_msec() + 100000
	f[0]._process(0)
	assert_str(f[0]._native_id).is_empty()
	assert_str(f[0].state).is_equal("reconnecting")
	assert_that(f[1].calls[-1][0]).is_equal("disconnect")

func test_grants_require_room_identity_capacity_and_bounded_lease() -> void:
	var valid: Dictionary = _grant().json
	assert_bool(PartyVoiceSession._valid_grant(valid)).is_true()
	for change in [{"url": "file:///tmp/no"}, {"capacity": 300}, {"lease_ms": 0}, {"party_id": ""}]:
		assert_bool(PartyVoiceSession._valid_grant(valid.merged(change, true))).is_false()

func test_automatic_room_rejoin_preserves_user_audio_choice_but_leave_resets_it() -> void:
	var f := _fixture([_grant(), _grant("room-2"), {"status": 200, "json": {"ok": true}}])
	f[0].join(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	f[0].set_microphone(true); f[0].set_listening(false)
	f[0].invalidate_membership()
	f[0]._process(0)
	await get_tree().process_frame
	_event(f[0], "connected")
	assert_that(f[1].calls[-2]).is_equal(["microphone", f[0]._native_id, true])
	assert_that(f[1].calls[-1]).is_equal(["listening", f[0]._native_id, false])
	f[0].leave()
	assert_bool(f[0]._desired_microphone).is_false()
	assert_bool(f[0]._desired_listening).is_true()

func test_cancelled_permission_event_cannot_start_microphone_or_join() -> void:
	var f := _fixture([])
	f[0].join(f[2])
	var cancelled: String = f[0]._native_id
	f[0].leave()
	f[0]._on_native_event(JSON.stringify({"event": "permission", "session": cancelled, "granted": true}))
	assert_bool(f[0].active()).is_false()
	assert_array(f[3].requests).is_empty()

## P0's rooms and ponds (2026-11-02): join_with takes the caller's grant request; the grant names `self` (the hub's peer
## id) and `blocked` instead of a party; per person, Mute is this phone's volume and Block never subscribes, both set
## again on every connect; an older plugin without per_participant is never asked for either.
class PeopleBackend extends Backend:
	var per := true
	func capabilities() -> String: return JSON.stringify({"protocol": 1, "supported": true, "per_participant": per,
		"publish_permissions": per})
	func set_participant_volume(id: String, who: String, v: float): calls.append(["volume", id, who, v])
	func set_participant_subscribed(id: String, who: String, on: bool): calls.append(["subscribed", id, who, on])
	func set_publish_allowed(id: String, who: String, on: bool): calls.append(["publish", id, who, on])

func _p0_grant(blocked := ["7"]) -> Dictionary:
	return {"url": "wss://example.test", "token": "ephemeral-token", "room": "p0-dev-sh_tea_1-1", "lease_id": "lease-p0-1",
		"capacity": 30, "lease_ms": 20000, "self": 3, "blocked": blocked}

func _p0_fixture(per := true, grant := {}) -> Array:
	var backend := PeopleBackend.new()
	backend.per = per
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	voice.set_backend(backend)
	var asked: Array = []
	var g := grant if not grant.is_empty() else _p0_grant()
	var request := func(action: String, body: Dictionary) -> Dictionary:
		asked.append([action, body])
		return {"ok": true, "json": g if action == "join" else {"ok": true, "room": g.room, "lease_ms": 20000}}
	return [voice, backend, request, asked]

func test_p0_join_with_asks_its_own_request_and_keeps_self_and_blocked() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2])
	_event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	assert_str(f[3][0][0]).is_equal("join")
	assert_str(f[0].peer_self).is_equal("3")
	assert_array(f[0].blocked).is_equal(["7"])
	assert_int(f[0].capacity).is_equal(30)
	assert_bool(f[1].calls.any(func(c): return c[0] == "connect")).is_true()
	_event(f[0], "connected", {"participants": [{"id": "3", "local": true}, {"id": "7"}]})
	assert_bool(f[1].calls.has(["subscribed", f[0]._native_id, "7", false])).is_true()   # blocked from the grant on
	f[0].set_muted("5", true)
	assert_bool(f[1].calls.has(["volume", f[0]._native_id, "5", 0.0])).is_true()
	assert_bool(f[0].is_muted("5")).is_true()
	f[0].set_blocked(["5"])   # the hub's voice_blocks: 7 let go, 5 blocked
	assert_bool(f[1].calls.has(["subscribed", f[0]._native_id, "7", true])).is_true()
	assert_bool(f[1].calls.has(["subscribed", f[0]._native_id, "5", false])).is_true()
	f[0].leave()
	assert_str(f[0].peer_self).is_equal("")
	assert_array(f[0].blocked).is_empty()
	assert_bool(f[0].is_muted("5")).is_false()
	await get_tree().process_frame
	assert_str(f[3][-1][0]).is_equal("leave")

func test_p0_mutes_and_blocks_go_again_onto_a_reconnected_room() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	f[0].set_muted("5", true)
	f[1].calls.clear()
	f[0]._native_id = "native-2"   # a fresh native room after a reconnect
	_event(f[0], "connected")
	assert_bool(f[1].calls.has(["subscribed", "native-2", "7", false])).is_true()
	assert_bool(f[1].calls.has(["volume", "native-2", "5", 0.0])).is_true()

## LiveKit takes no one's tracks by itself (SGODOT-384, 384 046f7b43): the blocks go to the native room right after it
## is asked to connect, before it says connected — none of the blocked one's tracks go through first.
func test_p0_blocks_go_out_before_the_room_is_connected() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	assert_str(f[0].state).is_equal("connecting")
	var connect: int = f[1].calls.find(["connect", f[0]._native_id])
	assert_int(connect).is_greater_equal(0)
	assert_int(f[1].calls.find(["subscribed", f[0]._native_id, "7", false])).is_greater(connect)

## A block made while the room is still connecting goes out at once (周瑜 on #661): the plugin takes the room's tracks
## at Connected by its own list, before Godot hears of it.
func test_p0_a_block_while_connecting_goes_out_at_once() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	assert_str(f[0].state).is_equal("connecting")
	f[0].set_blocked(["7", "9"])
	f[0].set_muted("5", true)
	assert_bool(f[1].calls.has(["subscribed", f[0]._native_id, "9", false])).is_true()
	assert_bool(f[1].calls.has(["volume", f[0]._native_id, "5", 0.0])).is_true()

## P0's mic key joins with the mic on (383 6372bffe): the wish made before the room is up is taken at connect, after the
## blocks; an idle session keeps none.
func test_p0_a_mic_on_before_the_room_is_up_goes_out_at_connect() -> void:
	var f := _p0_fixture()
	f[0].set_microphone(true)
	assert_bool(f[0]._desired_microphone).is_false()
	f[0].join_with(f[2])
	f[0].set_microphone(true)
	assert_bool(f[1].calls.any(func(c): return c[0] == "microphone")).is_false()
	_event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	var block: int = f[1].calls.find(["subscribed", f[0]._native_id, "7", false])
	assert_int(block).is_greater_equal(0)
	assert_int(f[1].calls.find(["microphone", f[0]._native_id, true])).is_greater(block)

func test_p0_an_older_plugin_is_never_asked_per_person() -> void:
	var f := _p0_fixture(false)
	f[0].join_with(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	f[0].set_muted("5", true)
	f[0].set_blocked(["5"])
	assert_bool(f[0].per_participant()).is_false()
	assert_bool(f[1].calls.any(func(c): return c[0] in ["volume", "subscribed"])).is_false()

func test_p0_grant_needs_self_not_a_party_and_allows_a_big_room() -> void:
	var g := _p0_grant()
	assert_bool(PartyVoiceSession._valid_grant(g, true)).is_true()
	assert_bool(PartyVoiceSession._valid_grant(g)).is_false()   # Journey's still needs its party and at most 8
	var no_self := g.duplicate(); no_self.erase("self")
	assert_bool(PartyVoiceSession._valid_grant(no_self, true)).is_false()
	var too_big := g.duplicate(); too_big["capacity"] = 65
	assert_bool(PartyVoiceSession._valid_grant(too_big, true)).is_false()
	var bad_blocked := g.duplicate(); bad_blocked["blocked"] = "7"
	assert_bool(PartyVoiceSession._valid_grant(bad_blocked, true)).is_false()
	var party: Dictionary = _grant().json
	assert_bool(PartyVoiceSession._valid_grant(party)).is_true()

## P0's voice/join refusals (后裔 on #645): a final one ends the session with its code, no retry; VOICE_UNAVAILABLE
## (LiveKit's side) waits and tries again; a heartbeat's LEASE_EXPIRED joins again as Journey's VOICE_EXPIRED does.
func test_p0_final_refusals_end_and_only_voice_unavailable_retries() -> void:
	for code in ["VOICE_OFF", "NOT_IN_ROOM", "VOICE_NOT_HERE", "VOICE_ROOM_FULL", "AGE_GATE", "UNAUTHENTICATED"]:
		var voice := PartyVoiceSession.new()
		add_child(auto_free(voice))
		voice.set_process(false)
		voice.set_backend(PeopleBackend.new())
		voice.join_with(func(_a: String, _b: Dictionary) -> Dictionary: return {"ok": false, "json": {"code": code}})
		_event(voice, "permission", {"granted": true})
		await get_tree().process_frame
		assert_bool(voice.active()).override_failure_message(code).is_false()
		assert_str(voice.error).is_equal(code)
	var busy := PartyVoiceSession.new()
	add_child(auto_free(busy))
	busy.set_process(false)
	busy.set_backend(PeopleBackend.new())
	busy.join_with(func(_a: String, _b: Dictionary) -> Dictionary: return {"ok": false, "json": {"code": "VOICE_UNAVAILABLE"}})
	_event(busy, "permission", {"granted": true})
	await get_tree().process_frame
	assert_bool(busy.active()).is_true()
	assert_str(busy.state).is_equal("reconnecting")

func test_p0_lease_expired_on_a_heartbeat_joins_again() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	f[0]._request = func(_a: String, _b: Dictionary) -> Dictionary: return {"ok": false, "json": {"code": "LEASE_EXPIRED"}}
	f[0]._heartbeat()
	await get_tree().process_frame
	assert_bool(f[0].active()).is_true()
	assert_str(f[0].state).is_equal("reconnecting")
	assert_str(f[0]._native_id).is_equal("")

## SGODOT-384 (周瑜 on #647): a block keeps this phone's tracks from them through LiveKit's subscription permissions, as
## well as taking none of theirs — on connect, on a new list, and allowed again once off it; an older plugin without
## publish_permissions is never asked.
func test_p0_block_keeps_our_tracks_from_them_through_livekit() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2]); _event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected")
	var id: String = f[0]._native_id
	assert_bool(f[1].calls.has(["publish", id, "7", false])).is_true()   # the grant's block, on connect
	f[0].set_blocked(["5"])
	assert_bool(f[1].calls.has(["publish", id, "7", true])).is_true()   # off the list: allowed again
	assert_bool(f[1].calls.has(["publish", id, "5", false])).is_true()
	var old := _p0_fixture(false)
	old[0].join_with(old[2]); _event(old[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(old[0], "connected")
	old[0].set_blocked(["5"])
	assert_bool(old[1].calls.any(func(c): return c[0] == "publish")).is_false()

## SGODOT-384 (李元芳 on 384 f25aa80d): the Android plugin is a JNISingleton, whose methods has_method never sees — a
## script-less backend is asked capabilities() outright, only a scripted test adapter has_method. (Mute and Block read
## false on phones and never reached LiveKit.)
func test_a_native_backend_is_never_judged_by_has_method() -> void:
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	var native := Object.new()   # no script, as the JNISingleton: has_method sees nothing it can call
	voice._backend = native
	assert_bool(voice._adapter_without("capabilities")).is_false()
	assert_bool(voice._adapter_without("set_publish_allowed")).is_false()
	native.free()
	var adapter := PeopleBackend.new()
	voice._backend = adapter
	assert_bool(voice._adapter_without("capabilities")).is_false()
	assert_bool(voice._adapter_without("no_such_method")).is_true()
	assert_bool(voice.per_participant()).is_true()
	assert_bool(voice.publish_permissions()).is_true()
	voice._backend = null

## Blocks go to the native room before the mic is turned on at a connect (SGODOT-384: a track published first could be
## taken by the blocked one before the permissions arrive).
func test_blocks_are_set_before_the_microphone_on_connect() -> void:
	var f := _p0_fixture()
	f[0].join_with(f[2])
	_event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	_event(f[0], "connected", {"participants": []})
	var order: Array = f[1].calls.map(func(c): return str(c[0])).filter(func(n): return n in ["publish", "subscribed", "microphone"])
	# both of the block's calls there, both before the mic (周瑜 on #650: a missing one finds -1 and would pass)
	assert_int(order.find("subscribed")).is_greater_equal(0)
	assert_int(order.find("publish")).is_greater_equal(0)
	assert_int(order.find("microphone")).is_greater(order.find("subscribed"))
	assert_int(order.find("microphone")).is_greater(order.find("publish"))


# ---------------------------------------------------------------- SEN-C-542: the dynamic farm's voice team
func _team_fixture(responses: Array) -> Array:
	var backend := TeamBackend.new()
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	voice.set_backend(backend)
	var transport := FakeTransport.new(responses)
	var client := ApiClient.new("https://example.test/v1", transport.callable())
	client.token = "fixture-token"
	var request := func(action: String, body: Dictionary) -> Dictionary:
		var r := await client.request("POST", "/parcels/voice/" + action, body)
		return {"ok": r.is_success(), "json": r.json}
	return [voice, backend, request, transport]

func test_team_joins_listening_without_asking_for_the_microphone() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	assert_bool(f[0].listen_first).is_true()
	assert_str(f[0].state).is_equal("connecting")
	assert_array(f[1].calls.filter(func(c): return c[0] == "permission")).is_empty()
	await f[0]._connect_voice()
	assert_that(f[1].calls.filter(func(c): return c[0] == "connect").size()).is_equal(1)
	assert_bool(f[0].microphone).is_false()

func test_team_mic_on_asks_once_and_a_no_keeps_listening() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	var refused := [0]
	f[0].microphone_refused.connect(func(): refused[0] += 1)
	f[0].set_microphone(true)
	var asked: Array = f[1].calls.filter(func(c): return c[0] == "permission")
	assert_that(asked.size()).is_equal(1)
	assert_bool(f[0].asking_microphone()).is_true()
	# the system's question pauses the app: the room stays
	f[0]._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_bool(f[0].active()).is_true()
	f[0]._on_native_event(JSON.stringify({"event": "permission", "session": asked[0][1], "granted": false}))
	assert_bool(f[0].active()).is_true()
	assert_bool(f[0].microphone_denied).is_true()
	assert_str(f[0].error).is_empty()
	assert_that(refused[0]).is_equal(0)
	# pressed again: explained (5D), not asked again
	f[0].set_microphone(true)
	assert_that(refused[0]).is_equal(1)
	assert_that(f[1].calls.filter(func(c): return c[0] == "permission").size()).is_equal(1)
	# allowed in the settings meanwhile: back in front it is no longer refused
	f[1].allowed = true
	f[0]._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_bool(f[0].microphone_denied).is_false()
	f[0].set_microphone(true)
	assert_that(f[1].calls.back()).is_equal(["microphone", f[0]._native_id, true])

func test_team_mic_granted_turns_it_on() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	f[0].set_microphone(true)
	var asked: Array = f[1].calls.filter(func(c): return c[0] == "permission")
	f[0]._on_native_event(JSON.stringify({"event": "permission", "session": asked[0][1], "granted": true}))
	assert_bool(f[0].microphone_denied).is_false()
	assert_that(f[1].calls.back()).is_equal(["microphone", f[0]._native_id, true])

## SEN-C-740: a device without a microphone (the package no longer requires one): Mic on says so, nothing is asked, the
## room goes on listening.
func test_team_mic_on_without_a_microphone_says_so_and_keeps_listening() -> void:
	var f := _team_fixture([_grant()])
	f[1].mic = false
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	var failed: Array = []
	f[0].microphone_failed.connect(func(code): failed.append(code))
	var refused := [0]
	f[0].microphone_refused.connect(func(): refused[0] += 1)
	f[0].set_microphone(true)
	assert_array(failed).is_equal(["MICROPHONE_UNAVAILABLE"])
	assert_that(refused[0]).is_equal(0)
	assert_array(f[1].calls.filter(func(c): return c[0] == "permission")).is_empty()
	assert_bool(f[1].calls.has(["microphone", f[0]._native_id, true])).is_false()
	assert_bool(f[0].active()).is_true()
	assert_bool(f[0].asking_microphone()).is_false()
	assert_str(f[0].error).is_empty()
	assert_bool(f[0].microphone).is_false()
	# again: said again, still nothing asked
	f[0].set_microphone(true)
	assert_array(failed).is_equal(["MICROPHONE_UNAVAILABLE", "MICROPHONE_UNAVAILABLE"])
	assert_array(f[1].calls.filter(func(c): return c[0] == "permission")).is_empty()

## SEN-C-740: the plugin's own refusal (no microphone found after all, or LiveKit failed): listening goes on, the microphone
## off and not turned on again by a reconnect.
func test_team_plugin_microphone_errors_keep_listening() -> void:
	for code in ["MICROPHONE_UNAVAILABLE", "MICROPHONE_FAILED"]:
		var f := _team_fixture([_grant()])
		f[1].allowed = true
		f[0].join_team(f[2])
		await f[0]._connect_voice()
		_event(f[0], "connected")
		var failed: Array = []
		f[0].microphone_failed.connect(func(c): failed.append(c))
		f[0].set_microphone(true)
		assert_that(f[1].calls.back()).is_equal(["microphone", f[0]._native_id, true])
		_event(f[0], "error", {"code": code})
		assert_array(failed).is_equal([code])
		assert_bool(f[0].active()).is_true()
		assert_str(f[0].error).is_empty()
		assert_bool(f[0].microphone).is_false()
		_event(f[0], "connected")   # a reconnect
		var mics: Array = f[1].calls.filter(func(c): return c[0] == "microphone")
		assert_that(mics.back()).is_equal(["microphone", f[0]._native_id, false])

func test_no_microphone_has_its_own_line() -> void:
	assert_str(PartyVoiceSession.error_text("MICROPHONE_UNAVAILABLE")).is_not_equal(PartyVoiceSession.error_text("NO_SUCH_CODE"))

func test_team_listening_off_is_kept_till_connected() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	f[0].set_listening(false)
	assert_bool(f[0].listening).is_false()
	await f[0]._connect_voice()
	_event(f[0], "connected")
	assert_that(f[1].calls.back()).is_equal(["listening", f[0]._native_id, false])

func test_team_ban_and_terms_end_the_session() -> void:
	for code in ["VOICE_BANNED", "TERMS_REQUIRED", "AGE_GATE"]:
		var f := _team_fixture([{"status": 403, "json": {"ok": false, "code": code}}])
		f[0].join_team(f[2])
		await f[0]._connect_voice()
		assert_bool(f[0].active()).is_false()
		assert_str(f[0].error).is_equal(code)


# ---------------------------------------------------------------- SEN-C-642: listen-only grants, Sound at connect, background
func _team_grant(can_speak: Variant, room := "room-1", lease := "lease-1234") -> Dictionary:
	var g := _grant(room, lease)
	if can_speak != null: g.json["can_speak"] = can_speak
	return g

func test_team_listen_only_grant_keeps_listening_and_the_microphone_off() -> void:
	var f := _team_fixture([_team_grant(false)])
	f[1].allowed = true
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	assert_bool(f[0].active()).is_true()
	assert_bool(f[0].can_speak).is_false()
	_event(f[0], "connected")
	assert_that(f[1].calls.filter(func(c): return c[0] == "microphone").back()).is_equal(["microphone", f[0]._native_id, false])
	assert_that(f[1].calls.filter(func(c): return c[0] == "listening").back()).is_equal(["listening", f[0]._native_id, true])
	var before: int = f[1].calls.size()
	f[0].set_microphone(true)
	assert_that(f[1].calls.size()).is_equal(before)   # neither asked for nor turned on
	assert_bool(f[0].microphone).is_false()

func test_team_grant_without_can_speak_lets_the_player_talk() -> void:
	var f := _team_fixture([_team_grant(null)])
	f[1].allowed = true
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	assert_bool(f[0].can_speak).is_true()
	f[0].set_microphone(true)
	assert_that(f[1].calls.back()).is_equal(["microphone", f[0]._native_id, true])

func test_team_ban_over_a_fresh_grant_lets_the_player_talk_without_leaving() -> void:
	var f := _team_fixture([_team_grant(false), {"status": 409, "json": {"ok": false, "code": "VOICE_EXPIRED"}},
		_team_grant(true, "room-2", "lease-5678")])
	f[1].allowed = true
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	assert_bool(f[0].can_speak).is_false()
	# the ban ends: the server retires the listen-only grant at the next heartbeat
	await f[0]._heartbeat()
	assert_bool(f[0].active()).is_true()
	assert_str(f[0].state).is_equal("reconnecting")
	await f[0]._connect_voice()
	_event(f[0], "connected")
	assert_bool(f[0].can_speak).is_true()
	f[0].set_microphone(true)
	assert_that(f[1].calls.back()).is_equal(["microphone", f[0]._native_id, true])

func test_team_heartbeat_with_another_can_speak_asks_a_fresh_grant() -> void:
	var f := _team_fixture([_team_grant(true), {"status": 200, "json": {"room": "room-1", "lease_id": "lease-1234", "lease_ms": 20000, "can_speak": false}}])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	var native: String = f[0]._native_id
	await f[0]._heartbeat()
	assert_str(f[0].state).is_equal("reconnecting")
	assert_that(f[1].calls.has(["disconnect", native])).is_true()
	assert_bool(f[0].active()).is_true()

func test_team_ban_is_no_longer_a_reason_to_end_when_the_grant_comes() -> void:
	# SEN-C-638: a banned teammate's join answers a listen-only grant, not VOICE_BANNED; the session stays
	var f := _team_fixture([_team_grant(false)])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	assert_bool(f[0].active()).is_true()
	assert_str(f[0].error).is_empty()

func test_team_sound_off_enters_the_room_without_listening() -> void:
	var backend := ListenBackend.new()
	var f := _team_fixture([_grant(), _grant("room-2", "lease-5678")])
	f[0].set_backend(backend)
	f[0].join_team(f[2])
	f[0].set_listening(false)
	await f[0]._connect_voice()
	assert_that(backend.calls.filter(func(c): return c[0] == "connect_with").back()).is_equal(["connect_with", f[0]._native_id, false])
	assert_array(backend.calls.filter(func(c): return c[0] == "connect")).is_empty()
	# a reconnect (a new room after a membership change) keeps it off
	f[0].invalidate_membership()
	await f[0]._connect_voice()
	assert_that(backend.calls.filter(func(c): return c[0] == "connect_with").back()).is_equal(["connect_with", f[0]._native_id, false])

func test_journey_and_p0_still_use_connect_voice() -> void:
	var backend := ListenBackend.new()
	var f := _fixture([_grant()])
	f[0].set_backend(backend)
	f[0].join(f[2])
	_event(f[0], "permission", {"granted": true})
	await get_tree().process_frame
	assert_that(backend.calls.filter(func(c): return c[0] == "connect").size()).is_equal(1)
	assert_array(backend.calls.filter(func(c): return c[0] == "connect_with")).is_empty()

func test_team_home_over_the_microphone_question_leaves_in_the_background() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	f[0].set_microphone(true)
	assert_bool(f[0].asking_microphone()).is_true()
	f[0]._notification(Node.NOTIFICATION_APPLICATION_PAUSED)   # the system's question
	assert_bool(f[0].active()).is_true()
	assert_bool(f[0].left_in_background).is_false()
	# Home: the plugin's onMainStop ends the room as BACKGROUND
	_event(f[0], "disconnected", {"reason": "BACKGROUND"})
	assert_bool(f[0].active()).is_false()
	assert_bool(f[0].left_in_background).is_true()
	assert_bool(f[0].asking_microphone()).is_false()
	f[0].join_team(f[2])
	assert_bool(f[0].left_in_background).is_false()

func test_team_background_without_the_question_leaves_in_the_background() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	f[0]._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_bool(f[0].active()).is_false()
	assert_bool(f[0].left_in_background).is_true()


## SEN-C-642 V-2553: a ban's natural end looped GET team / leave / join every ~200 ms — a join answered after a fresh
## grant was asked released its lease, which the server hands to the session's next join too (one lease per request id),
## so the room was retired again and voice_changed came again. Kept while the room is still wanted.
func test_team_a_join_answered_after_a_fresh_grant_was_asked_keeps_its_lease() -> void:
	var f := _team_fixture([])
	var voice: PartyVoiceSession = f[0]
	var sent: Array = []
	var request := func(action: String, body: Dictionary) -> Dictionary:
		sent.append([action, body])
		if action == "join" and sent.filter(func(x): return x[0] == "join").size() == 1:
			voice.invalidate_membership()   # voice_changed while the first join is on its way
		return {"ok": true, "json": _grant().json if action == "join" else {"ok": true}}
	voice.join_team(request)
	await voice._connect_voice()
	assert_array(sent.filter(func(x): return x[0] == "leave")).is_empty()
	assert_str(voice.state).is_equal("reconnecting")
	await voice._connect_voice()   # the next join: the same lease
	assert_str(voice._lease_id).is_equal("lease-1234")
	assert_array(sent.filter(func(x): return x[0] == "leave")).is_empty()
	assert_that(sent.filter(func(x): return x[0] == "join").size()).is_equal(2)
	voice.leave()
	await get_tree().process_frame
	assert_that(sent.filter(func(x): return x[0] == "leave")).is_equal([["leave", {"lease_id": "lease-1234"}]])

func test_team_a_join_answered_after_leaving_still_lets_its_lease_go() -> void:
	var f := _team_fixture([])
	var voice: PartyVoiceSession = f[0]
	var sent: Array = []
	var request := func(action: String, body: Dictionary) -> Dictionary:
		sent.append([action, body])
		if action == "join": voice.leave()   # left while the join is on its way
		return {"ok": true, "json": _grant().json if action == "join" else {"ok": true}}
	voice.join_team(request)
	await voice._connect_voice()
	await get_tree().process_frame
	assert_that(sent.filter(func(x): return x[0] == "leave")).is_equal([["leave", {"lease_id": "lease-1234"}]])

func test_team_left_in_background_is_set_before_the_change_is_told() -> void:
	var f := _team_fixture([_grant()])
	f[0].join_team(f[2])
	await f[0]._connect_voice()
	_event(f[0], "connected")
	var seen := [false]
	f[0].changed.connect(func(): if not f[0].active(): seen[0] = f[0].left_in_background)
	_event(f[0], "disconnected", {"reason": "BACKGROUND"})
	assert_bool(seen[0]).is_true()

## V-2553 end to end against a scripted server shaped like realtime/voice.ts: one lease per request id; a join whose
## right to talk changed retires the room (voice_changed to the member, which arrives before the join's answer); a leave
## of a held lease retires it again. The ban ends on this phone's clock (the team asks a fresh grant) — a few joins, then
## connected and able to talk, no loop.
func test_team_ban_end_settles_in_a_few_joins() -> void:
	var f := _team_fixture([])
	var voice: PartyVoiceSession = f[0]
	var server := {"speak": false, "lease": "", "lease_speak": false, "n": 0, "joins": 0, "leaves": 0}
	var request := func(action: String, body: Dictionary) -> Dictionary:
		if action == "join":
			server.joins += 1
			if server.lease != "" and server.lease_speak != server.speak:   # reconcile: the old grant retired
				server.lease = ""
				voice.invalidate_membership()   # voice_changed (the team's push handler)
			if server.lease == "":
				server.n += 1
				server.lease = "lease-%04d" % server.n
				server.lease_speak = server.speak
			var g: Dictionary = _grant("room-%d" % server.n, server.lease).json
			g["can_speak"] = server.lease_speak
			return {"ok": true, "json": g}
		if action == "leave":
			server.leaves += 1
			if str(body.get("lease_id", "")) == server.lease:
				server.lease = ""
				voice.invalidate_membership()   # voice_changed
			return {"ok": true, "json": {"ok": true}}
		return {"ok": true, "json": {"room": "room-%d" % server.n, "lease_id": server.lease, "lease_ms": 20000, "can_speak": server.lease_speak}}
	f[1].allowed = true
	voice.join_team(request)
	await voice._connect_voice()
	_event(voice, "connected")
	assert_bool(voice.can_speak).is_false()
	server.speak = true   # the ban is over
	server.joins = 0
	voice.invalidate_membership()   # the team's fresh grant at the ban's end on this phone's clock
	for i in 20:
		if voice.state == "connected": break
		if voice._native_id.is_empty(): await voice._connect_voice()
		if not voice._native_id.is_empty(): _event(voice, "connected")
	assert_str(voice.state).is_equal("connected")
	assert_int(server.joins).is_less_equal(3)
	assert_int(server.leaves).is_equal(0)
	assert_bool(voice.can_speak).is_true()
	voice.set_microphone(true)
	assert_that(f[1].calls.back()).is_equal(["microphone", voice._native_id, true])
