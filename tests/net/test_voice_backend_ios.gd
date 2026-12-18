extends GdUnitTestSuite
## VoiceBackendIOS (SGODOT-387; 亚瑟's protocol v1.1): the lines it sends (each with this launch's key, `|` in a field a
## space), VOICE_CAPS again till answered, capabilities before and after, one-off events answered every packet but
## emitted once, snapshots never answered, and PartyVoiceSession reading it as a backend. SEN-C-886: the microphone's
## state from VOICE_MIC_STATE, the first Sound with VOICE_CONNECT, and the team mode's Mic on through it.

var sent: Array = []
var key := "k3y"

func _backend() -> VoiceBackendIOS:
	sent.clear()
	key = "k3y"
	return VoiceBackendIOS.new(func(line: String): sent.append(line), func(): return key)

func test_every_line_ends_with_the_launch_key_and_a_bar_in_a_field_is_a_space() -> void:
	var b := _backend()
	b.request_permission("s1")
	b.connect_voice("s1", "wss://lk.example|x", "tok|en")
	b.connect_voice_with("s1", "wss://lk.example", "token", false)
	b.renew_lease("s1", 20000)
	b.set_microphone("s1", true)
	b.set_listening("s1", false)
	b.set_participant_volume("s1", "peer|7", 0.0)
	b.set_participant_subscribed("s1", "peer7", false)
	b.set_publish_allowed("s1", "peer7", true)
	b.disconnect_voice("s1")
	b.open_app_settings()
	assert_array(sent).is_equal([
		"VOICE_CAPS|key=k3y",
		"VOICE_PERMISSION|s1|key=k3y",
		"VOICE_CONNECT|s1|wss://lk.example x|tok en|key=k3y",
		"VOICE_CONNECT|s1|wss://lk.example|token|0|key=k3y",
		"VOICE_LEASE|s1|20000|key=k3y",
		"VOICE_MIC|s1|1|key=k3y",
		"VOICE_LISTEN|s1|0|key=k3y",
		"VOICE_VOLUME|s1|peer 7|0.0|key=k3y",   # str(float): 0.0 / 1.0, read as a Double
		"VOICE_SUBSCRIBE|s1|peer7|0|key=k3y",
		"VOICE_PUBLISH|s1|peer7|1|key=k3y",
		"VOICE_DISCONNECT|s1|key=k3y",
		"VOICE_SETTINGS|key=k3y"])
	key = "n3w"   # read again for each line: a key written after Godot started still goes out
	b.set_microphone("s1", false)
	assert_str(sent.back()).is_equal("VOICE_MIC|s1|0|key=n3w")
	key = ""   # not written yet: sent anyway (the bridge drops it; CAPS comes again till it answers)
	b.set_microphone("s1", false)
	assert_str(sent.back()).is_equal("VOICE_MIC|s1|0|key=")

func test_capabilities_say_unsupported_till_the_bridge_answers_and_caps_go_again_meanwhile() -> void:
	var b := _backend()
	assert_str(b.capabilities()).is_equal("{\"protocol\":1,\"supported\":false}")
	for i in 59: b.poll_events()
	assert_int(sent.count("VOICE_CAPS|key=k3y")).is_equal(2)   # at start and at frame 30
	b.poll_events()
	assert_int(sent.count("VOICE_CAPS|key=k3y")).is_equal(3)
	var caps := {"protocol": 1, "supported": true, "platform": "ios", "per_participant": true, "publish_permissions": true}
	b.receive("VOICE_CAPS|" + JSON.stringify(caps))
	assert_str(b.capabilities()).is_equal(JSON.stringify(caps))   # kept as the bridge said it
	for i in 60: b.poll_events()
	assert_int(sent.count("VOICE_CAPS|key=k3y")).is_equal(3)   # answered: no more
	b.receive("VOICE_CAPS|not json")   # a broken answer keeps the last good one
	assert_str(b.capabilities()).is_equal(JSON.stringify(caps))

func test_a_one_off_is_answered_every_packet_but_emitted_once_and_a_snapshot_never_answered() -> void:
	var b := _backend()
	var got: Array = []
	b.voice_event.connect(func(raw: String): got.append(raw))
	var connected := "{\"event\":\"connected\",\"session\":\"s1\"}"
	b.receive("VOICE_EVENT|3|" + connected)
	b.receive("VOICE_EVENT|3|" + connected)
	assert_array(got).is_equal([connected])
	assert_int(sent.count("VOICE_ACK|3|key=k3y")).is_equal(2)
	var people := "{\"event\":\"participants\",\"session\":\"s1\",\"participants\":[{\"name\":\"A|B\"}]}"
	b.receive("VOICE_EVENT|0|" + people)
	b.receive("VOICE_EVENT|0|" + people)
	assert_array(got).is_equal([connected, people, people])   # a `|` inside the JSON kept; snapshots each time
	assert_bool(sent.any(func(l: String): return l.begins_with("VOICE_ACK|0"))).is_false()
	b.receive("VOICE_EVENT|x|{}")
	b.receive("VOICE_EVENT|4")
	b.receive("SOMETHING_ELSE|1|{}")
	assert_int(got.size()).is_equal(3)

func test_only_the_last_64_one_offs_are_remembered() -> void:
	var b := _backend()
	var got: Array = []
	b.voice_event.connect(func(raw: String): got.append(raw))
	for n in range(1, 66): b.receive("VOICE_EVENT|%d|{\"event\":\"error\"}" % n)
	assert_int(got.size()).is_equal(65)
	b.receive("VOICE_EVENT|65|{\"event\":\"error\"}")   # remembered
	assert_int(got.size()).is_equal(65)
	b.receive("VOICE_EVENT|1|{\"event\":\"error\"}")   # long forgotten: taken as new
	assert_int(got.size()).is_equal(66)

func test_the_voice_session_reads_it_as_a_native_backend() -> void:
	var b := _backend()
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	voice.set_backend(b)
	assert_bool(voice.supported()).is_false()   # no CAPS yet: no mic key
	b.receive("VOICE_CAPS|{\"protocol\":1,\"supported\":true,\"platform\":\"ios\",\"per_participant\":true,\"publish_permissions\":true}")
	assert_bool(voice.supported()).is_true()
	assert_bool(voice.per_participant()).is_true()
	voice._process(0.016)   # the session polls the bridge each frame
	assert_int(b._frames).is_equal(1)

func test_the_microphone_state_is_the_bridges_last_word() -> void:
	var b := _backend()
	var moved := [0]
	b.microphone_changed.connect(func(): moved[0] += 1)
	assert_bool(b.microphone_allowed()).is_false()   # not said yet: asked for at Mic on
	assert_bool(b.has_microphone()).is_true()   # not said yet: the bridge refuses one it does not find
	b.receive("VOICE_MIC_STATE|0|0")
	assert_bool(b.has_microphone()).is_false()
	assert_int(moved[0]).is_equal(0)
	b.receive("VOICE_MIC_STATE|1|1")
	assert_bool(b.microphone_allowed()).is_true()
	assert_bool(b.has_microphone()).is_true()
	assert_int(moved[0]).is_equal(1)
	b.receive("VOICE_MIC_STATE|1|1")   # the same again (each time the app is in front): no news
	assert_int(moved[0]).is_equal(1)
	b.receive("VOICE_MIC_STATE|1")   # broken: ignored
	assert_bool(b.microphone_allowed()).is_true()

func test_team_mode_asks_at_mic_on_and_a_yes_from_settings_clears_the_refusal() -> void:
	var b := _backend()
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	voice.set_backend(b)
	b.receive("VOICE_CAPS|{\"protocol\":1,\"supported\":true,\"platform\":\"ios\",\"listen_only\":true,\"connect_listening\":true,\"microphone_check\":true}")
	b.receive("VOICE_MIC_STATE|0|1")
	assert_bool(voice._connects_listening()).is_true()
	voice.join_team(func(_a: String, _b: Dictionary) -> Dictionary: return {"ok": false, "json": {}})
	sent.clear()
	voice.set_microphone(true)   # not allowed yet: the system's question
	assert_int(sent.size()).is_equal(1)
	assert_str(sent[0]).starts_with("VOICE_PERMISSION|")
	var ask := str(sent[0]).split("|")[1]
	b.receive("VOICE_EVENT|1|" + JSON.stringify({"event": "permission", "session": ask, "granted": false}))
	assert_bool(voice.microphone_denied).is_true()
	var explained := [0]
	voice.microphone_refused.connect(func(): explained[0] += 1)
	sent.clear()
	voice.set_microphone(true)   # refused before: the team explains, nothing asked again
	assert_int(explained[0]).is_equal(1)
	assert_bool(sent.any(func(l: String): return l.begins_with("VOICE_PERMISSION"))).is_false()
	voice.open_app_settings()
	assert_str(sent.back()).is_equal("VOICE_SETTINGS|key=k3y")
	b.receive("VOICE_MIC_STATE|1|1")   # allowed in Settings, said once the app is back in front
	assert_bool(voice.microphone_denied).is_false()
	voice.leave()

func test_no_microphone_on_the_device_says_so_at_mic_on() -> void:
	var b := _backend()
	var voice := PartyVoiceSession.new()
	add_child(auto_free(voice))
	voice.set_process(false)
	voice.set_backend(b)
	b.receive("VOICE_CAPS|{\"protocol\":1,\"supported\":true,\"platform\":\"ios\",\"listen_only\":true,\"microphone_check\":true}")
	b.receive("VOICE_MIC_STATE|0|0")
	voice.join_team(func(_a: String, _b: Dictionary) -> Dictionary: return {"ok": false, "json": {}})
	var failed: Array = []
	voice.microphone_failed.connect(func(code: String): failed.append(code))
	sent.clear()
	voice.set_microphone(true)
	assert_array(failed).is_equal(["MICROPHONE_UNAVAILABLE"])
	assert_array(sent).is_empty()
	voice.leave()
