extends SceneTree
## SEN-C-692 (the owner's SEN-C-675; the list SEN-C-690 D-1873 §1.3, §2.4–2.6): the fishing, cooking and pizzeria sounds.
## - tools/audio/play_sfx.py's catalog (assets/audio/play_sfx.json): every sound a file the game loads, in its category's
##   folder; the four loops loop; the 17 cooking names are cook_minigame_fx.json's, unchanged; kneading and sauce none.
## - Sfx: on the SFX bus at -6 dB (C-690's 0 dB, chop_hit as it plays), its own pitch jitter (none for a tune), the same
##   sound again within 40 ms heard once, at most 8 one-offs at a time, nothing without a host in the tree or a file.
## - SfxLoop: in over 80 ms, out over 150 ms, a level eased over a given time, stopped at 0, stopped at once in the
##   background and back on return.
## - The three minigames played on a stand-in clock: Add in Order (the cue's tick a beat before, Perfect / Good dings, the
##   decoy's puff, each ingredient's plop in the pot, a miss silent), Heat Control (the knob, the flame by heat, the
##   sizzle in the band, the flare's crackle and whoosh, the broth at each stage; nothing from the rest of a stopped
##   round, both loops silent after), Chop Rhythm (the metronome every beat, the chop and its ding, a slip's thud, the
##   piles' plops); the reveal's three tiers; the pizza result card's tiers.
## The pier (test_parcel_pier_splash) and the pizza shift (test_pizza_shift) check their own moments in place.
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const Glyphs = preload("res://scenes/dynamic_farm/cook_glyphs.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")

var checked := 0
var failed := 0
var now := [100000]

func _initialize() -> void: _run.call_deferred()

func verify(value: bool, label: String) -> void:
	checked += 1
	if not value: failed += 1
	print("PASS " if value else "FAIL ", label)

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

func _run() -> void:
	Sfx.clock = func() -> int: return now[0]
	_catalog()
	await _rules()
	await _loops()
	await _order()
	await _heat()
	await _chop()
	await _reveal()
	_pizza()
	Sfx.clock = Callable(Time, &"get_ticks_msec")
	Sfx.reset()
	print("PLAY_SFX checks=%d failures=%d" % [checked, failed])
	quit(1 if failed else 0)

func _catalog() -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(Sfx.CATALOG))
	var sounds: Dictionary = raw.get("sounds", {}) if raw is Dictionary else {}
	verify(sounds.size() == 39, "the catalog lists the 39 new sounds (%d)" % sounds.size())
	var bad: Array = []
	var loops: Array = []
	for name: String in sounds:
		var e: Dictionary = sounds[name]
		var s := Sfx.stream(name) as AudioStreamWAV
		var folder := str(e.path).get_base_dir().get_file()
		var right_folder: bool = {"sfx_fish": "fish", "sfx_cook": "cook", "sfx_pizza": "pizza", "sfx_coin": "reward"}.get(
			name.substr(0, name.find("_", 4)) if name != "sfx_coin" else "sfx_coin") == folder
		if s == null or not right_folder or (s.loop_mode == AudioStreamWAV.LOOP_FORWARD) != bool(e.loop) or s.get_length() <= 0.0 \
				or s.get_length() > 2.05 or not float(e.jitter) in [0.0, 0.06]:
			bad.append(name)
		if bool(e.loop): loops.append(name)
	verify(bad.is_empty(), "each loads from its category's folder, loops only if a loop, at most 2 s, jitter 0 or ±6 %% (off: %s)" % [bad])
	loops.sort()
	verify(loops == ["sfx_cook_flame_loop", "sfx_cook_sizzle_loop", "sfx_fish_reel_loop", "sfx_pizza_oven_loop"],
		"the four loops (C-690: flame, sizzle, reel, oven): %s" % [loops])
	var cook: Dictionary = Glyphs.fx().get("sfx", {})
	verify(cook.size() == 17 and cook.values().all(func(n): return sounds.has(n)),
		"cook_minigame_fx.json's 17 sfx names each have their sound, by the same name")
	verify(not sounds.has("sfx_pizza_knead") and not sounds.has("sfx_pizza_sauce") and not sounds.has("sfx_fish_cast")
		and not sounds.has("sfx_fish_plop"), "no kneading or sauce sound (C-690 Z3, Z4), no cast or float plop (C-690#13)")
	verify(Sfx.info("sfx_cook_fanfare").get("jitter") == 0.0 and Sfx.info("sfx_cook_chop").get("jitter") == 0.06
		and Sfx.info("sfx_coin").get("jitter") == 0.0, "a tune has no pitch jitter, the chop ±6 %")

func _rules() -> void:
	Sfx.reset()
	var host := Node.new()
	root.add_child(host)
	var v := Sfx.play(host, "sfx_cook_chop")
	verify(v != null and v.bus == &"SFX" and is_equal_approx(v.volume_db, -6.0) and absf(v.pitch_scale - 1.0) <= 0.0601
		and v.get_parent() == host, "a one-off: on the SFX bus at -6 dB, its pitch within ±6 %% (%.3f)" % (v.pitch_scale if v else 0.0))
	var fan := Sfx.play(host, "sfx_cook_fanfare")
	verify(fan != null and is_equal_approx(fan.pitch_scale, 1.0), "a tune at its own pitch")
	now[0] += 20
	verify(Sfx.play(host, "sfx_cook_chop") == null and Sfx.counts.sfx_cook_chop == 1, "the same sound again within 40 ms: heard once")
	now[0] += 25
	verify(Sfx.play(host, "sfx_cook_chop") != null and Sfx.counts.sfx_cook_chop == 2, "45 ms after: heard again")
	verify(is_equal_approx(Sfx.play(host, "sfx_cook_tick", 1.335).pitch_scale, 1.335), "a pitch given: that pitch")
	verify(Sfx.play(host, "no_such_sound") == null and Sfx.play(Node.new(), "sfx_cook_plop") == null,
		"no file, or a host not in the tree: nothing")
	var names: Array = (JSON.parse_string(FileAccess.get_file_as_string(Sfx.CATALOG)).sounds as Dictionary).keys()
	for n in names: Sfx.play(host, n)
	await process_frame
	var live := host.get_children().filter(func(c): return c is AudioStreamPlayer and not c.is_queued_for_deletion())
	verify(live.size() == Sfx.MAX_VOICES, "at most 8 one-offs at a time, the oldest stopped (%d)" % live.size())
	await _wait(2.4)
	verify(host.get_child_count() == 0, "each one-off is gone after it has played")
	host.queue_free()

func _loops() -> void:
	var host := Node.new()
	root.add_child(host)
	var loop := SfxLoop.make(host, "sfx_cook_flame_loop")
	loop.set_process(false)
	var voice := loop.get_child(0) as AudioStreamPlayer
	verify(voice.bus == &"SFX" and not loop.sounding(), "a loop: on the SFX bus, silent until given a level")
	loop.set_level(1.0)
	loop.step(0.04)
	verify(is_equal_approx(loop.current(), 0.5) and loop.sounding(), "in: half way after 40 ms (of 80)")
	loop.step(0.05)
	verify(is_equal_approx(loop.current(), 1.0) and is_equal_approx(voice.volume_db, -6.0), "in: full at 80 ms, -6 dB")
	loop.set_level(0.4, 200.0)
	loop.step(0.1)
	verify(is_equal_approx(loop.current(), 0.7), "a level eased over 200 ms, half way at 100 (the flame's heat change)")
	loop.set_level(0.0)
	loop.step(0.075)
	verify(is_equal_approx(loop.current(), 0.35) and loop.sounding(), "out: half way 75 ms in (of 150), still sounding")
	loop.step(0.08)
	verify(loop.current() == 0.0 and not loop.sounding(), "out: silent and stopped at 150 ms")
	loop.set_level(1.0)
	loop.step(0.1)
	loop._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	verify(loop.current() == 0.0 and not loop.sounding(), "to the background: stopped at once")
	loop.step(0.1)
	verify(not loop.sounding(), "and stays so while away")
	loop._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	loop.step(0.1)
	verify(loop.current() == 1.0 and loop.sounding(), "back: in again to its level")
	host.queue_free()
	await process_frame

func _clock() -> Callable:
	return func() -> int: return now[0]

func _order() -> void:
	Sfx.reset()
	var games: Dictionary = ParcelFarm.rules().kitchen.games
	var plan := CookGames.plan_game(games, "order", {"tier": 1, "steps": ["water", "crop_potato", "crop_cabbage"]}, 79)
	var g: Control = load("res://scenes/dynamic_farm/cook_game_order.gd").new(plan)
	var t := [0]
	g.clock = func() -> int: return t[0]
	root.add_child(g)
	g.begin()
	var beat := int(Glyphs.fx().shell.countdown_beat_ms)
	t[0] = int(plan.cues[0]) - beat - 1
	now[0] += 100
	g._process(0.0)
	verify(not Sfx.heard.has("sfx_cook_tick"), "order: no tick before a beat ahead of the first cue")
	t[0] += 2
	g._process(0.0)
	verify(Sfx.heard.count("sfx_cook_tick") == 1, "order: the tick a beat before the cue (K1)")
	t[0] = int(plan.cues[0])
	now[0] += 100
	g.press(str(plan.steps[0]))
	verify(Sfx.heard.back() == "sfx_cook_ding_high", "order: Perfect's high ding (K3)")
	verify(not Sfx.counts.has("sfx_cook_plop"), "order: the ingredient still flying, no plop yet")
	await _wait(0.45)
	verify(Sfx.counts.get("sfx_cook_plop", 0) == 1, "order: the ingredient plops into the pot as it lands (K2)")
	t[0] = int(plan.cues[1]) + int(plan.perfect_ms) + 1
	now[0] += 100
	g.press(str(plan.steps[1]))
	verify(g.grades[1] == "good" and Sfx.heard.back() == "sfx_cook_ding_mid", "order: Good's mid ding (K4)")
	await _wait(0.45)
	now[0] += 100
	g.press(str(plan.decoy))
	verify(Sfx.heard.back() == "sfx_cook_puff_low", "order: the decoy's low puff (K5)")
	await _wait(0.45)
	verify(Sfx.counts.get("sfx_cook_plop", 0) == 2, "order: the decoy lands with no plop (%d)" % Sfx.counts.get("sfx_cook_plop", 0))
	t[0] = int(plan.cues[2]) - beat + 1
	now[0] += 100
	g._process(0.0)
	var before := Sfx.heard.size()
	t[0] = int(plan.cues[2]) + int(plan.good_ms) + 10
	now[0] += 100
	g._process(0.0)
	verify(g.grades[2] == "miss" and Sfx.heard.size() == before, "order: a cue let by is silent")
	g.queue_free()
	await process_frame

func _heat() -> void:
	Sfx.reset()
	var games: Dictionary = ParcelFarm.rules().kitchen.games
	var plan := CookGames.plan_game(games, "heat", {"tier": 1, "stages": ["sear", "grill"]}, 77)
	var g: Control = load("res://scenes/dynamic_farm/cook_game_heat.gd").new(plan)
	var t := [0]
	g.clock = func() -> int: return t[0]
	root.add_child(g)
	g.begin()
	g._process(0.0)
	verify(g.flame_loop.level == 0.0, "heat: Off, the flame silent")
	t[0] = 100
	now[0] += 100
	g.set_heat(3)
	verify(Sfx.heard.back() == "sfx_cook_knob", "heat: the knob's click (K11)")
	t[0] = 300
	g._process(0.0)
	verify(g.flame_loop.level == 1.0 and g.flame_loop.sound == "sfx_cook_flame_loop", "heat: High, the flame at full (K6)")
	now[0] += 100
	g.set_heat(1)
	t[0] = 500
	g._process(0.0)
	verify(is_equal_approx(g.flame_loop.level, 0.4), "heat: Low, the flame at 40 %")
	# Through the round on the stand-in clock: the sizzle follows the band, the flare and the stages sound.
	var flares: Array = plan.flares
	var in_band := 0
	var sizzle_right := 0
	var sizzle_wrong := 0
	var stop_at := int(plan.duration_ms) * 9 / 10
	while t[0] < stop_at:
		t[0] += 50
		now[0] += 50
		var h := 3 if g.temp < int(plan.stages[g.stage_at(maxi(g._tick, 1))].lo) else 0
		if h != g.heat: g.set_heat(h)
		g._process(0.0)
		var st: Dictionary = plan.stages[g.stage_at(maxi(g._tick, 1))]
		var inside: bool = g.temp >= int(st.lo) and g.temp <= int(st.hi)
		if inside: in_band += 1
		if (g.sizzle_loop.level == 1.0) == inside: sizzle_right += 1
		else: sizzle_wrong += 1
	verify(in_band > 0 and sizzle_wrong == 0, "heat: the sizzle exactly while the pot is in the band (K7; %d in, %d frames wrong)" % [in_band, sizzle_wrong])
	var due_flares := flares.filter(func(f): return int(f) * int(plan.tick_ms) <= stop_at).size()
	verify(Sfx.counts.get("sfx_cook_whoosh", 0) == due_flares and Sfx.counts.get("sfx_cook_crackle", 0) >= due_flares,
		"heat: each flare's crackle before it and its whoosh (K8, K9: %d flares)" % due_flares)
	verify(Sfx.counts.get("sfx_cook_pour", 0) == (plan.stages as Array).size() - 1, "heat: the broth poured at each new stage (K10)")
	var heard := Sfx.heard.size()
	g.stop()
	verify(Sfx.heard.size() == heard, "heat: the rest of a stopped round is stepped through without a sound")
	verify(g.flame_loop.level == 0.0 and g.sizzle_loop.level == 0.0, "heat: both loops fade out with the round")
	g.queue_free()
	await process_frame

func _chop() -> void:
	Sfx.reset()
	var games: Dictionary = ParcelFarm.rules().kitchen.games
	var plan := CookGames.plan_game(games, "chop", {"tier": 1, "bars": ["crop_carrot", "crop_carrot"]}, 78)
	var g: Control = load("res://scenes/dynamic_farm/cook_game_chop.gd").new(plan)
	var t := [0]
	g.clock = func() -> int: return t[0]
	root.add_child(g)
	g.begin()
	var last := 0
	while t[0] < int(plan.notes[0]):
		g._process(0.0)
		last = t[0]
		t[0] += 10
		now[0] += 10
	var beats := CookGames.tdiv(last, int(plan.beat_ms)) + 1
	verify(Sfx.counts.get("sfx_cook_metronome", 0) == beats and beats >= 2, "chop: the metronome on every beat from the count-in (K12: %d)" % beats)
	t[0] = int(plan.notes[0])
	now[0] += 100
	g.chop()
	verify(Sfx.heard.slice(-2) == ["sfx_cook_chop", "sfx_cook_ding_high"], "chop: on the note, the knife's chop and Perfect's ding (K13, K3)")
	t[0] = int(plan.notes[0]) + int(plan.good_ms) + 5
	if CookGames.chop_match(plan, g._taken, t[0]) < 0:
		now[0] += 100
		g.chop()
		verify(Sfx.heard.back() == "sfx_cook_thud", "chop: a slip's dull thud (K14)")
	now[0] += 100
	var plops := int(Sfx.counts.get("sfx_cook_plop", 0))
	g.stop()
	await _wait(0.6)
	verify(int(Sfx.counts.get("sfx_cook_plop", 0)) == plops + 1, "chop: the pile flies into the pot with its plop (K2)")
	g.queue_free()
	await process_frame

func _reveal() -> void:
	var Reveal: GDScript = load("res://scenes/dynamic_farm/cook_reveal.gd")
	for q in 3:
		Sfx.reset()
		var r: Control = Reveal.new("carrot_cake", q, Vector2(180, 300))
		root.add_child(r)
		await _wait(1.3)
		var want: String = ["sfx_cook_plate", "sfx_cook_chime", "sfx_cook_fanfare"][q]
		verify(Sfx.heard == [want], "reveal %d: %s once, as the tier lights (K%d)" % [q, want, 15 + q])
		r.queue_free()
	await process_frame

func _pizza() -> void:
	var page: GDScript = load("res://scenes/dynamic_farm/pizza_shift.gd")
	var m: Dictionary = page.get_script_constant_map()
	verify(m.RESULT_SOUNDS == {"perfect": "sfx_cook_fanfare", "great": "sfx_cook_chime"} and m.TIP_COINS_MAX == 3,
		"pizza: the result card's Perfect / Great as the reveal's (Z17; Okay and Bad the plate), up to 3 tip coins (Z18)")
