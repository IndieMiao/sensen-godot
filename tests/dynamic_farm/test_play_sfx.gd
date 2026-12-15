extends SceneTree
## SEN-C-691 (owner SEN-C-675, sound list SEN-C-690 §1.3 / §2.1–2.3): the interface, farm-work and level-up sounds and
## the player behind them (modules/audio/sfx.gd). The table tools/audio/play_sfx.py writes names every sound in the list
## this card plays, each a mono 22 050 Hz WAV in the repository, levelled against chop_hit and jittered as the list says;
## they play on the SFX bus (the `Sound` slider, SEN-C-689); the same sound again within 40 ms is one sound; at most
## eight at once; an error stops the tap it follows; a press of any v3 key taps and a shake errs, with Reduce motion on
## too; refusal and failure toasts err, information and success toasts stay silent. Headless.
## SEN-C-692 (the list's §2.4–2.6, SEN-C-690 D-1873): the fishing, cooking and pizzeria sounds in the same table and pool.
## - The table: each of the 39 a file in its category's folder (fish/, cook/, pizza/, reward/ for the tip's coin), the
##   four loops looping, the 17 cooking names cook_minigame_fx.json's; kneading and sauce none.
## - Sfx's additions: a pitch given in place of the jitter, a sound a moment later while its scene stays, a fade-out.
## - SfxLoop: in over 80 ms, out over 150 ms, a level eased over a given time, stopped at 0, stopped at once in the
##   background and back on return.
## - The three minigames played on a stand-in clock: Add in Order (the cue's tick a beat before, Perfect / Good dings, the
##   decoy's puff, each ingredient's plop in the pot, a miss silent), Heat Control (the knob, the flame by heat, the
##   sizzle in the band, the flare's crackle and whoosh, the broth at each stage; nothing from the rest of a stopped
##   round, both loops silent after), Chop Rhythm (the metronome every beat, the chop and its ding, a slip's thud, the
##   piles' plops); the reveal's three tiers; the pizza result card's tiers.
## SEN-C-812 (first batch of ElevenLabs replacements): the gathering's seven own sounds in the table too, at the
## gathering's level and jitter (gather_presentation.json, which the gathering plays them by), and the farm's day
## ambience (C-729's version B) a loop in ambient/. The table and the files one to one: each row's file there, and
## each sound file under assets/audio/ (but music/, Music's) a row of the table by its own name and folder.
## The farm playing the ambience is test_away_summary's (own parcel open, another page over it, back).
## SEN-C-813: the fishing, cooking and pizzeria sounds are ElevenLabs' files under the same names; the four loops are
## OGG imported to loop (audio/spec §2), the rest WAV.
## The pier (test_parcel_pier_splash) and the pizza shift (test_pizza_shift) check their own moments in place.
##   godot --headless --path . --script res://tests/dynamic_farm/test_play_sfx.gd
## Loaded at run time: ToastLayer and the kit use autoloads, which a preload here would compile before.
var Toasts: GDScript
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const Glyphs = preload("res://scenes/dynamic_farm/cook_glyphs.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fx = preload("res://modules/dynamic_farm/gather_fx.gd")

## SEN-C-690 §2.1–2.3, C-691's part: name -> [folder, pitch jitter]. item_pickup (R1) is the gathering's own file.
const LIST := {"sfx_ui_tap": ["ui", 0.02], "sfx_ui_confirm": ["ui", 0.02], "sfx_ui_error": ["ui", 0.02],
	"sfx_farm_dig": ["farm", 0.06], "sfx_farm_sow": ["farm", 0.06], "sfx_farm_water": ["farm", 0.06],
	"sfx_farm_well": ["farm", 0.06], "sfx_farm_harvest": ["farm", 0.06], "sfx_levelup": ["reward", 0.0],
	"item_pickup": ["gather", 0.0]}
## C-692's part (§2.4–2.6): its names' prefix -> folder.
const C692_FOLDERS := {"sfx_fish_": "fish", "sfx_cook_": "cook", "sfx_pizza_": "pizza", "sfx_coin": "reward"}
const C692_LOOPS := ["sfx_cook_flame_loop", "sfx_cook_sizzle_loop", "sfx_fish_reel_loop", "sfx_pizza_oven_loop"]
## SEN-C-812: the gathering's own sounds (SEN-C-236; item_pickup is C-691's above), in gather/.
const GATHER := ["chop_hit", "tree_crack", "tree_thud", "stone_hit", "stone_crumble", "rustle", "pluck_pop"]
## SEN-C-812: the loops in ambient/ (C-729's farm day ambience, version B).
const AMBIENT := ["amb_farm_day_loop"]
const AUDIO := "res://assets/audio"
const SOUND_EXTENSIONS := ["wav", "ogg"]

var checked := 0
var failed := 0

func _initialize() -> void: _run.call_deferred()

func verify(value: bool, label: String) -> void:
	checked += 1
	if not value: failed += 1
	print("PASS " if value else "FAIL ", label)

func _run() -> void:
	Toasts = load("res://modules/ui/kit/toast_layer.gd")
	var reduced_was := UiMotion.reduced
	_table()
	await _pool()
	_rules()
	await _kit()
	UiMotion.reduced = reduced_was
	_c692_table()
	_c812_table()
	_files()
	Sfx.test_now_ms = 100000
	await _c692_play()
	await _loops()
	await _order()
	await _heat()
	await _chop()
	await _reveal()
	_pizza()
	Sfx.test_now_ms = -1
	Sfx.reset()
	for v in Sfx.voices(): v.stop()   # a long tune (the reveal's fanfare) still sounding at exit holds its stream
	await process_frame
	print("PLAY_SFX checks=%d failures=%d" % [checked, failed])
	quit(1 if failed else 0)

## The table: every sound of this card's list, its file in the repository, its level and its jitter.
func _table() -> void:
	var text := FileAccess.get_file_as_string(Sfx.TABLE)
	var table = JSON.parse_string(text)
	verify(table is Dictionary and table.get("sounds") is Dictionary, "play_sfx.json reads")
	var all_rows: Dictionary = table.get("sounds", {}) if table is Dictionary else {}
	var rows := {}   # SEN-C-814's music rows are Music's (test_music)
	for n in all_rows:
		if not (all_rows[n] is Dictionary and all_rows[n].get("music") == true): rows[n] = all_rows[n]
	# No total here: a sound added to the table with its file is the table's and the files' (_files()); each list's names are.
	var missing := (LIST.keys() + GATHER + AMBIENT).filter(func(n): return not rows.has(n))
	verify(missing.is_empty() and rows.keys().any(func(n): return C692_FOLDERS.keys().any(func(p): return str(n).begins_with(p))),
		"the table has C-691's ten sounds (U1–U3, F1–F5, R1, R3), C-692's, the gathering's 7 and the ambience (missing: %s)" % [missing])
	for name: String in LIST:
		var row: Dictionary = Sfx.row_of(StringName(name))
		var path := str(row.get("path", ""))
		var stream = load(path) if ResourceLoader.exists(path) else null
		verify(path == "res://assets/audio/%s/%s.wav" % [LIST[name][0], name] and stream is AudioStreamWAV,
			"%s: its WAV under assets/audio/%s/ loads (%s)" % [name, LIST[name][0], path])
		if stream is AudioStreamWAV:
			var wav := stream as AudioStreamWAV
			verify(not wav.stereo and wav.mix_rate == 22050 and wav.get_length() > 0.04 and wav.get_length() < 1.0,
				"%s: mono, 22 050 Hz, %.0f ms like the gathering set" % [name, wav.get_length() * 1000.0])
		var volume := float(row.get("volume_db", 99.0))
		verify(volume > -30.0 and volume < 0.0, "%s: plays at %.1f dB, under the bus's 0" % [name, volume])
		verify(is_equal_approx(float(row.get("pitch_jitter", -1.0)), LIST[name][1]),
			"%s: pitch jitter ±%d %% (interface 2, repeated work 6, melodic none)" % [name, roundi(LIST[name][1] * 100)])
	verify(is_equal_approx(float(Sfx.row_of(Sfx.PICKUP).get("volume_db", 0.0)), -6.0), "item_pickup keeps the gathering's -6 dB")
	# The relative levels the list asks for, in the order its numbers put them (louder file = less gain).
	verify(float(Sfx.row_of(Sfx.LEVEL_UP).volume_db) > float(Sfx.row_of(Sfx.TAP).volume_db),
		"the level-up (+2) is set louder than the tap (-12)")
	verify(Sfx.row_of(&"no_such_sound").is_empty() and not Sfx.play(&"no_such_sound"), "an unknown name plays nothing")

## The pool: on the SFX bus, eight voices, the table's level, the jitter's range.
func _pool() -> void:
	Sfx.reset()
	verify(Sfx.play(Sfx.DIG), "a sound plays by name")
	await process_frame
	var voices := Sfx.voices()
	verify(voices.size() == Sfx.VOICES and voices.all(func(v): return v.bus == SfxBus.NAME),
		"the pool's %d voices are on the SFX bus (the Sound slider)" % voices.size())
	var pool: Node = voices[0].get_parent() if not voices.is_empty() else null
	verify(pool != null and pool.get_parent() == root and pool.process_mode == Node.PROCESS_MODE_ALWAYS,
		"the pool lives under the root and plays while paused")
	var dig := _voice_of(Sfx.DIG)
	verify(dig != null and dig.playing and is_equal_approx(dig.volume_db, float(Sfx.row_of(Sfx.DIG).volume_db))
		and absf(dig.pitch_scale - 1.0) <= 0.06 + 0.0001, "it plays at the table's level, within ±6 %% (%.3f)" % [dig.pitch_scale if dig else 0.0])
	Sfx.play(Sfx.LEVEL_UP)
	await process_frame
	var up := _voice_of(Sfx.LEVEL_UP)
	verify(up != null and up.pitch_scale == 1.0, "a melodic sound is never detuned")
	SfxBus.set_percent(0, false)
	verify(AudioServer.is_bus_mute(SfxBus.ensure()), "the slider at the left end mutes the bus these voices play on")
	SfxBus.set_percent(SfxBus.percent(), false)
	for v in voices: v.stop()

## SEN-C-690 §1.3: merging, the voice limit, an error over its tap. SEN-C-705: on Sfx's test clock, not real frames,
## so a slow frame on a loaded machine cannot move a case across the 40 ms or 80 ms line; nothing here awaits a frame
## between two sounds, so a short sound cannot end on its own before the check.
func _rules() -> void:
	Sfx.reset()
	Sfx.test_now_ms = 10_000
	verify(Sfx.play(Sfx.SOW) and not Sfx.play(Sfx.SOW), "the same sound again at once is one sound")
	verify(Sfx.play(Sfx.WATER), "another sound at the same moment still plays")
	Sfx.test_now_ms = 10_000 + Sfx.MERGE_MS - 1
	verify(not Sfx.play(Sfx.SOW), "the same sound %d ms on is still one sound" % (Sfx.MERGE_MS - 1))
	Sfx.test_now_ms = 10_060
	verify(Sfx.play(Sfx.SOW), "the same sound 60 ms on plays again")
	verify(Sfx.played.count(Sfx.SOW) == 2, "merged repeats are not counted as played")
	for v in Sfx.voices(): v.stop()
	# Nine at once: the ninth takes the voice that started first.
	Sfx.reset()
	var names := [Sfx.DIG, Sfx.SOW, Sfx.WATER, Sfx.WELL, Sfx.HARVEST, Sfx.CONFIRM, Sfx.PICKUP, Sfx.LEVEL_UP]
	for n in names:   # in one frame: none has ended before the ninth comes
		Sfx.test_now_ms += 1
		Sfx.play(n)
	verify(Sfx.voices().all(func(v): return v.playing), "eight at once fill the eight voices")
	Sfx.test_now_ms += 1
	Sfx.play(Sfx.TAP)
	verify(_voice_of(Sfx.TAP) != null and _voice_of(Sfx.DIG) == null and Sfx.voices().filter(func(v): return v.playing).size() == 8,
		"a ninth takes the first one's voice (the dig), still eight")
	for v in Sfx.voices(): v.stop()
	# An error stops a tap that began less than 80 ms before it, and only such a tap.
	for gap in [0, Sfx.TAP_SUPERSEDED_MS - 1, Sfx.TAP_SUPERSEDED_MS]:
		Sfx.reset()
		Sfx.test_now_ms = 20_000
		Sfx.play(Sfx.TAP)
		var tapping := _voice_of(Sfx.TAP) != null
		Sfx.test_now_ms = 20_000 + gap
		Sfx.play(Sfx.ERROR)
		var stops: bool = gap < Sfx.TAP_SUPERSEDED_MS
		verify(tapping and (_voice_of(Sfx.TAP) == null) == stops and _voice_of(Sfx.ERROR) != null,
			("an error %d ms after a tap stops the tap: one sound for a grey key" if stops
				else "an error %d ms after a tap leaves the tap playing") % gap)
		for v in Sfx.voices(): v.stop()
	Sfx.test_now_ms = -1

## The kit's hooks: M-01 press taps, M-02 shake errs (Reduce motion too), toasts by severity.
func _kit() -> void:
	var b := Button.new()
	root.add_child(b)
	await process_frame
	for reduced in [false, true]:
		UiMotion.reduced = reduced
		Sfx.reset()
		UiMotion.press(b, true)
		UiMotion.press(b, false)
		verify(Sfx.played.size() == 1 and Sfx.played[0] == Sfx.TAP, "a key going down taps, letting go is silent (reduced %s: %s)" % [reduced, Sfx.played])
		await create_timer(0.05).timeout
		Sfx.reset()
		UiMotion.shake(b)
		verify(Sfx.played.size() == 1 and Sfx.played[0] == Sfx.ERROR, "a grey key's shake errs (reduced %s)" % reduced)
		await create_timer(0.05).timeout
	b.queue_free()
	var layer: Control = Toasts.new()
	layer.size = Vector2(390, 844)
	root.add_child(layer)
	await process_frame
	for severity in [ToastLayer.Severity.INFO, ToastLayer.Severity.SUCCESS]:
		Sfx.reset()
		layer.show_toast("Note %d" % severity, severity)
		verify(Sfx.played.is_empty(), "an information or success toast is silent (%d)" % severity)
	for severity in [ToastLayer.Severity.REFUSED, ToastLayer.Severity.ERROR]:
		Sfx.reset()
		layer.show_toast("No %d" % severity, severity)
		verify(Sfx.played.size() == 1 and Sfx.played[0] == Sfx.ERROR, "a refusal or failure toast errs (%d)" % severity)
		await create_timer(0.05).timeout
		Sfx.reset()
		layer.show_toast("No %d" % severity, severity)
		verify(Sfx.played.size() == 1, "the same refusal again (a second tap) errs again (%d)" % severity)
		await create_timer(0.05).timeout
	layer.queue_free()
	await process_frame

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

## What Sfx played, as Strings, oldest first.
func _heard() -> Array:
	return Sfx.played.map(func(n): return str(n))

## How many sounds Sfx played since its reset (Sfx.played keeps only its latest).
func _total() -> int:
	var n := 0
	for k in Sfx.counts: n += int(Sfx.counts[k])
	return n

## C-692's 39 in the table: each from its category's folder, the four loops looping, at most 2 s, its jitter.
func _c692_table() -> void:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Sfx.TABLE)).sounds
	var mine := rows.keys().filter(func(n): return C692_FOLDERS.keys().any(func(p): return str(n).begins_with(p)))
	verify(mine.size() == 39, "the table lists C-692's 39 sounds (%d)" % mine.size())
	var bad: Array = []
	var loops: Array = []
	for name: String in mine:
		var e: Dictionary = rows[name]
		var prefix: String = C692_FOLDERS.keys().filter(func(p): return name.begins_with(p))[0]
		var loop := bool(e.get("loop", false))
		# SEN-C-813 (audio/spec §2): a short sound a mono WAV of at most 2 s, a loop an OGG imported to loop, up to 4 s.
		var s := Sfx.stream(StringName(name))
		var ok := false
		if loop:
			var ogg := s as AudioStreamOggVorbis
			ok = ogg != null and ogg.loop and ogg.get_length() > 0.0 and ogg.get_length() <= 4.0 \
				and str(e.path) == "res://assets/audio/%s/%s.ogg" % [C692_FOLDERS[prefix], name]
		else:
			var wav := s as AudioStreamWAV
			ok = wav != null and wav.loop_mode != AudioStreamWAV.LOOP_FORWARD and wav.get_length() > 0.0 \
				and wav.get_length() <= 2.05 and str(e.path) == "res://assets/audio/%s/%s.wav" % [C692_FOLDERS[prefix], name]
		if not ok or not float(e.pitch_jitter) in [0.0, 0.06] or float(e.volume_db) <= -30.0 or float(e.volume_db) >= 0.0:
			bad.append(name)
		if loop: loops.append(name)
	verify(bad.is_empty(), "each loads from its category's folder, a WAV of at most 2 s or a looping OGG, jitter 0 or ±6 %%, under 0 dB (off: %s)" % [bad])
	loops.sort()
	verify(loops == C692_LOOPS, "the four loops (C-690: flame, sizzle, reel, oven): %s" % [loops])
	var cook: Dictionary = Glyphs.fx().get("sfx", {})
	verify(cook.size() == 17 and cook.values().all(func(n): return rows.has(n)),
		"cook_minigame_fx.json's 17 sfx names each have their sound, by the same name")
	verify(not rows.has("sfx_pizza_knead") and not rows.has("sfx_pizza_sauce") and not rows.has("sfx_fish_cast")
		and not rows.has("sfx_fish_plop"), "no kneading or sauce sound (C-690 Z3, Z4), no cast or float plop (C-690#13)")
	verify(float(rows.sfx_cook_fanfare.pitch_jitter) == 0.0 and float(rows.sfx_cook_chop.pitch_jitter) == 0.06
		and float(rows.sfx_coin.pitch_jitter) == 0.0, "a tune has no pitch jitter, the chop ±6 %")

## SEN-C-812: the gathering's seven at the level and jitter the gathering plays them at (gather_presentation.json's
## common), each a short mono file in gather/; the ambience a loop in ambient/, quieter than the bus.
func _c812_table() -> void:
	var common := Fx.common()
	var level := float(common.get("sfx_volume_db", 0.0))
	var jitter := float(common.get("sfx_pitch_jitter", 0.0))
	var off: Array = []
	for name: String in GATHER:
		var row: Dictionary = Sfx.row_of(StringName(name))
		var stream := Sfx.stream(StringName(name))
		if str(row.get("path", "")) != "%s/gather/%s.wav" % [AUDIO, name] or stream != Fx.sound(name) \
				or not is_equal_approx(float(row.get("volume_db", 99.0)), level) \
				or not is_equal_approx(float(row.get("pitch_jitter", -1.0)), jitter) or bool(row.get("loop", false)) \
				or not (stream is AudioStreamWAV and not stream.stereo and stream.get_length() > 0.04 and stream.get_length() < 2.05):
			off.append(name)
	verify(GATHER.size() == 7 and off.is_empty(),
		"the gathering's 7: gather/<name>.wav, the very file the gathering plays, at its %.1f dB and ±%d %% (off: %s)" % [level, roundi(jitter * 100), off])
	for name: String in AMBIENT:
		var row: Dictionary = Sfx.row_of(StringName(name))
		var stream := Sfx.stream(StringName(name))
		var volume := float(row.get("volume_db", 99.0))
		verify(str(row.get("path", "")).begins_with("%s/ambient/%s." % [AUDIO, name]) and row.get("loop") == true
			and row.get("music") != true and float(row.get("pitch_jitter", -1.0)) == 0.0,
			"%s: in ambient/, a loop, not music, never detuned (%s)" % [name, row.get("path", "")])
		var loops: bool = (stream is AudioStreamOggVorbis and stream.loop) \
			or (stream is AudioStreamWAV and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD)
		verify(loops and stream.get_length() > 10.0, "%s: its file loads and loops (%.1f s)" % [name, stream.get_length() if stream else 0.0])
		verify(volume > -30.0 and volume < 0.0, "%s: plays at %.1f dB, under the bus's 0" % [name, volume])
	verify(load("res://scenes/dynamic_farm/dynamic_farm.gd").get_script_constant_map().get("AMBIENCE") == AMBIENT[0],
		"the farm loops the ambience by that name")

## SEN-C-812: the table and the files one to one. Every row but Music's names a file that is there, under its folder
## by its own name; every sound file under assets/audio/ but music/ is some row's, and no two rows share a file.
func _files() -> void:
	var rows: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Sfx.TABLE)).sounds
	var by_path := {}
	var bad_rows: Array = []
	for name: String in rows:
		var row: Dictionary = rows[name]
		if row.get("music") == true: continue
		var path := str(row.get("path", ""))
		if path.get_file().get_basename() != name or not path.get_extension() in SOUND_EXTENSIONS \
				or path.get_base_dir().get_base_dir() != AUDIO or path.get_base_dir().get_file() == "music" \
				or not FileAccess.file_exists(path) or Sfx.stream(StringName(name)) == null or by_path.has(path):
			bad_rows.append(name)
		by_path[path] = name
	verify(bad_rows.is_empty() and by_path.size() == rows.keys().filter(func(n): return rows[n].get("music") != true).size(),
		"each of the table's %d sounds: its own file, assets/audio/<folder>/<name>.wav or .ogg, there and loading (off: %s)" % [by_path.size(), bad_rows])
	var files: Array = []
	var dir := DirAccess.open(AUDIO)
	for folder in (dir.get_directories() if dir else PackedStringArray()):
		if folder == "music": continue
		for file in DirAccess.get_files_at("%s/%s" % [AUDIO, folder]):
			if file.get_extension() in SOUND_EXTENSIONS: files.append("%s/%s/%s" % [AUDIO, folder, file])
	var stray := files.filter(func(f): return not by_path.has(f))
	verify(not files.is_empty() and stray.is_empty() and files.size() == by_path.size(),
		"each of the %d sound files under assets/audio/ (but music/) is a row of the table (stray: %s)" % [files.size(), stray])

## C-692's additions to Sfx, on the stand-in clock: a given pitch, later while the scene stays, a fade-out.
func _c692_play() -> void:
	Sfx.reset()
	verify(Sfx.play(&"sfx_cook_chop"), "a cooking sound plays by name")
	await process_frame
	var chop := _voice_of(&"sfx_cook_chop")
	verify(chop != null and chop.bus == SfxBus.NAME and is_equal_approx(chop.volume_db, float(Sfx.row_of(&"sfx_cook_chop").volume_db))
		and absf(chop.pitch_scale - 1.0) <= 0.0601, "on the SFX bus at the table's level, its pitch within ±6 %%")
	Sfx.play(&"sfx_cook_fanfare")
	verify(_voice_of(&"sfx_cook_fanfare").pitch_scale == 1.0, "a tune at its own pitch")
	Sfx.test_now_ms += 20
	verify(not Sfx.play(&"sfx_cook_chop") and Sfx.counts.sfx_cook_chop == 1, "the same sound again within 40 ms: heard once")
	Sfx.test_now_ms += 25
	verify(Sfx.play(&"sfx_cook_chop") and Sfx.counts.sfx_cook_chop == 2, "45 ms after: heard again")
	Sfx.play(&"sfx_cook_tick", 1.335)
	verify(is_equal_approx(_voice_of(&"sfx_cook_tick").pitch_scale, 1.335), "a pitch given: that pitch (the countdown's last beat)")
	for v in Sfx.voices(): v.stop()
	# Later: while its host stays in the tree; not once the host has gone.
	var host := Node.new()
	root.add_child(host)
	Sfx.reset()
	Sfx.later(host, &"sfx_coin", 0.05)
	verify(Sfx.played.is_empty(), "later: nothing yet")
	await _wait(0.1)
	verify(_heard() == ["sfx_coin"], "later: the coin once its moment comes")
	Sfx.test_now_ms += 100
	Sfx.later(host, &"sfx_coin", 0.05)
	host.queue_free()
	await _wait(0.1)
	verify(Sfx.counts.sfx_coin == 1, "later: a scene gone by then, nothing")
	var page := Control.new()
	root.add_child(page)
	Sfx.test_now_ms += 100
	Sfx.later(page, &"sfx_coin", 0.05)
	page.hide()   # another page over it (the router's suspend)
	await _wait(0.1)
	verify(Sfx.counts.sfx_coin == 1, "later: a page hidden by then, nothing")
	page.queue_free()
	# The fade-out: down over 150 ms and stopped, its voice free again.
	Sfx.reset()
	Sfx.play(&"sfx_pizza_flare")
	await process_frame
	var flare := _voice_of(&"sfx_pizza_flare")
	verify(flare != null and Sfx.playing(&"sfx_pizza_flare"), "the flare plays")
	Sfx.fade_out(&"sfx_pizza_flare")
	verify(not Sfx.playing(&"sfx_pizza_flare"), "a fading sound no longer counts as playing")
	await _wait(0.08)
	verify(flare.playing and flare.volume_db < float(Sfx.row_of(&"sfx_pizza_flare").volume_db), "half way: still heard, quieter")
	await _wait(0.15)
	verify(not flare.playing and not flare.has_meta(&"fade"), "after 150 ms: stopped, the voice free")
	Sfx.test_now_ms += 100
	Sfx.play(&"sfx_pizza_flare")
	await process_frame
	verify(Sfx.playing(&"sfx_pizza_flare") and is_equal_approx(_voice_of(&"sfx_pizza_flare").volume_db, float(Sfx.row_of(&"sfx_pizza_flare").volume_db)),
		"played again: at its full level")
	for v in Sfx.voices(): v.stop()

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
	var full := float(Sfx.row_of(&"sfx_cook_flame_loop").volume_db)
	verify(is_equal_approx(loop.current(), 1.0) and is_equal_approx(voice.volume_db, full), "in: full at 80 ms, the table's %.1f dB" % full)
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
	Sfx.test_now_ms += 100
	g._process(0.0)
	verify(not _heard().has("sfx_cook_tick"), "order: no tick before a beat ahead of the first cue")
	t[0] += 2
	g._process(0.0)
	verify(_heard().count("sfx_cook_tick") == 1, "order: the tick a beat before the cue (K1)")
	t[0] = int(plan.cues[0])
	Sfx.test_now_ms += 100
	g.press(str(plan.steps[0]))
	verify(_heard().back() == "sfx_cook_ding_high", "order: Perfect's high ding (K3)")
	verify(not Sfx.counts.has("sfx_cook_plop"), "order: the ingredient still flying, no plop yet")
	await _wait(0.45)
	verify(Sfx.counts.get("sfx_cook_plop", 0) == 1, "order: the ingredient plops into the pot as it lands (K2)")
	t[0] = int(plan.cues[1]) + int(plan.perfect_ms) + 1
	Sfx.test_now_ms += 100
	g.press(str(plan.steps[1]))
	verify(g.grades[1] == "good" and _heard().back() == "sfx_cook_ding_mid", "order: Good's mid ding (K4)")
	await _wait(0.45)
	Sfx.test_now_ms += 100
	g.press(str(plan.decoy))
	verify(_heard().back() == "sfx_cook_puff_low", "order: the decoy's low puff (K5)")
	await _wait(0.45)
	verify(Sfx.counts.get("sfx_cook_plop", 0) == 2, "order: the decoy lands with no plop (%d)" % Sfx.counts.get("sfx_cook_plop", 0))
	t[0] = int(plan.cues[2]) - beat + 1
	Sfx.test_now_ms += 100
	g._process(0.0)
	var before := _total()
	t[0] = int(plan.cues[2]) + int(plan.good_ms) + 10
	Sfx.test_now_ms += 100
	g._process(0.0)
	verify(g.grades[2] == "miss" and _total() == before, "order: a cue let by is silent")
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
	Sfx.test_now_ms += 100
	g.set_heat(3)
	verify(_heard().back() == "sfx_cook_knob", "heat: the knob's click (K11)")
	t[0] = 300
	g._process(0.0)
	verify(g.flame_loop.level == 1.0 and g.flame_loop.sound == "sfx_cook_flame_loop", "heat: High, the flame at full (K6)")
	Sfx.test_now_ms += 100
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
		Sfx.test_now_ms += 50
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
	var heard := _total()
	g.stop()
	verify(_total() == heard, "heat: the rest of a stopped round is stepped through without a sound")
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
		Sfx.test_now_ms += 10
	var beats := CookGames.tdiv(last, int(plan.beat_ms)) + 1
	verify(Sfx.counts.get("sfx_cook_metronome", 0) == beats and beats >= 2, "chop: the metronome on every beat from the count-in (K12: %d)" % beats)
	t[0] = int(plan.notes[0])
	Sfx.test_now_ms += 100
	g.chop()
	verify(_heard().slice(-2) == ["sfx_cook_chop", "sfx_cook_ding_high"], "chop: on the note, the knife's chop and Perfect's ding (K13, K3)")
	t[0] = int(plan.notes[0]) + int(plan.good_ms) + 5
	if CookGames.chop_match(plan, g._taken, t[0]) < 0:
		Sfx.test_now_ms += 100
		g.chop()
		verify(_heard().back() == "sfx_cook_thud", "chop: a slip's dull thud (K14)")
	Sfx.test_now_ms += 100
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
		verify(_heard() == [want], "reveal %d: %s once, as the tier lights (K%d)" % [q, want, 15 + q])
		r.queue_free()
	await process_frame

func _pizza() -> void:
	var page: GDScript = load("res://scenes/dynamic_farm/pizza_shift.gd")
	var m: Dictionary = page.get_script_constant_map()
	verify(m.RESULT_SOUNDS == {"perfect": "sfx_cook_fanfare", "great": "sfx_cook_chime"} and m.TIP_COINS_MAX == 3,
		"pizza: the result card's Perfect / Great as the reveal's (Z17; Okay and Bad the plate), up to 3 tip coins (Z18)")

func _voice_of(sound: StringName) -> AudioStreamPlayer:
	for v in Sfx.voices():
		if v.playing and v.get_meta(&"sound", &"") == sound: return v
	return null
