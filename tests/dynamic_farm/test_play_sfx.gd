extends SceneTree
## SEN-C-691 (owner SEN-C-675, sound list SEN-C-690 §1.3 / §2.1–2.3): the interface, farm-work and level-up sounds and
## the player behind them (modules/audio/sfx.gd). The table tools/audio/play_sfx.py writes names every sound in the list
## this card plays, each a mono 22 050 Hz WAV in the repository, levelled against chop_hit and jittered as the list says;
## they play on the SFX bus (the `Sound` slider, SEN-C-689); the same sound again within 40 ms is one sound; at most
## eight at once; an error stops the tap it follows; a press of any v3 key taps and a shake errs, with Reduce motion on
## too; refusal and failure toasts err, information and success toasts stay silent. Headless.
##   godot --headless --path . --script res://tests/dynamic_farm/test_play_sfx.gd
## Loaded at run time: ToastLayer and the kit use autoloads, which a preload here would compile before.
var Toasts: GDScript

## SEN-C-690 §2.1–2.3, this card's part: name -> [folder, pitch jitter]. item_pickup (R1) is the gathering's own file.
const LIST := {"sfx_ui_tap": ["ui", 0.02], "sfx_ui_confirm": ["ui", 0.02], "sfx_ui_error": ["ui", 0.02],
	"sfx_farm_dig": ["farm", 0.06], "sfx_farm_sow": ["farm", 0.06], "sfx_farm_water": ["farm", 0.06],
	"sfx_farm_well": ["farm", 0.06], "sfx_farm_harvest": ["farm", 0.06], "sfx_levelup": ["reward", 0.0],
	"item_pickup": ["gather", 0.0]}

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
	Sfx.test_now_ms = -1
	Sfx.reset()
	print("PLAY_SFX checks=%d failures=%d" % [checked, failed])
	quit(1 if failed else 0)

## The table: every sound of this card's list, its file in the repository, its level and its jitter.
func _table() -> void:
	var text := FileAccess.get_file_as_string(Sfx.TABLE)
	var table = JSON.parse_string(text)
	verify(table is Dictionary and table.get("sounds") is Dictionary, "play_sfx.json reads")
	var rows: Dictionary = table.get("sounds", {}) if table is Dictionary else {}
	verify(rows.keys().size() == LIST.size() and LIST.keys().all(func(n): return rows.has(n)),
		"the table has this card's ten sounds (U1–U3, F1–F5, R1, R3): %s" % [rows.keys()])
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

func _voice_of(sound: StringName) -> AudioStreamPlayer:
	for v in Sfx.voices():
		if v.playing and v.get_meta(&"sound", &"") == sound: return v
	return null
