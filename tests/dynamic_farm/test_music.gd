extends SceneTree
## SEN-C-814 (owner SEN-C-809; the farm's track chosen in SEN-C-811, SEN-Q-1293): the background music and its bus.
## - The table: bgm_farm_01 is the owner's D (attachment-9320) as delivered; SEN-C-821 (the owner's SEN-Q-1297, all):
##   bgm_farm_02–04 are SEN-C-811's G, H and I (attachment-9362/9363/9364) as delivered. Each an OGG imported to loop, a
##   `music` row that Sfx never plays; tools/audio/music_check.py has checked them (format, length, peak, seam, level).
## - The Music bus (MusicBus): made on first use, sending to Master, 80 % at 0 dB, 0 mutes it, its volume kept apart
##   from Sound's in the same file; the two never move each other.
## - Music: a set's tracks in order (<set>_01, _02… naturally sorted); in over 2 s, out over 1.5 s; asked again while
##   playing, nothing restarts; asked again while fading out, it comes back up where it is; a stop by a scene that did
##   not ask for it last does nothing; one track loops on itself (no turn); the farm's four take turns 01→02→03→04→01
##   with a 3 s cross-fade near each end, and each entry starts with the track after the last entry's first; the
##   background pauses it where it is.
## The farm scene's own start and stop are checked in test_parcel_farming_scene (_music).
##   godot --headless --path . --script res://tests/dynamic_farm/test_music.gd
const STORE := "user://test_music_sound_%d.cfg"
## The farm's tracks: name -> [bytes, SHA-256, length in s] of the file as delivered (D: SEN-C-814; G, H, I: SEN-C-821).
const TRACKS := {
	&"bgm_farm_01": [1524073, "28f026d943d9f913d12ca6657dd9ebebef0ac8e087345d56eded742aa6d38915", 82.30],
	&"bgm_farm_02": [1452622, "ffea0787cb447e305ccfcd03d73f21945b35b265723a61b81331e90cba8f9f03", 80.02],
	&"bgm_farm_03": [1342118, "29517f5797ab646c190cef8878e8ce8a33c029343be4d3ba59d3675509872d27", 72.91],
	&"bgm_farm_04": [1534889, "8151308955172d334169c5560908a49f2d6a8f7e24af8aeb0d22cd196b46dfa3", 79.99],
}

var checked := 0
var failed := 0

func _initialize() -> void: _run.call_deferred()

func verify(value: bool, label: String) -> void:
	checked += 1
	if not value: failed += 1
	print("PASS " if value else "FAIL ", label)

func _run() -> void:
	var store_was := SfxBus.store_path
	SfxBus.store_path = STORE % OS.get_process_id()
	if FileAccess.file_exists(SfxBus.store_path): DirAccess.remove_absolute(SfxBus.store_path)
	_table()
	_bus()
	await _one_track()
	await _turns()
	await _background()
	Music.reset()
	Sfx._streams.clear()   # the track Sfx.stream() loaded, let go before the engine quits
	await process_frame
	if FileAccess.file_exists(SfxBus.store_path): DirAccess.remove_absolute(SfxBus.store_path)
	SfxBus.store_path = store_was
	print("MUSIC checks=%d failures=%d" % [checked, failed])
	quit(1 if failed else 0)

func _table() -> void:
	for name: StringName in TRACKS:
		var want: Array = TRACKS[name]
		var path := "res://assets/audio/music/%s.ogg" % name
		var row := Sfx.row_of(name)
		verify(row.get("path") == path and row.get("music") == true and row.get("loop") == true
			and is_equal_approx(float(row.get("volume_db", 0.0)), -9.3), "the table: %s, a looping music row at -9.3 dB (%s)" % [name, row])
		var bytes := FileAccess.get_file_as_bytes(path)
		verify(bytes.size() == want[0] and FileAccess.get_sha256(path) == want[1], "%s: the file as delivered (%d bytes)" % [name, bytes.size()])
		var stream := Sfx.stream(name)
		verify(stream is AudioStreamOggVorbis and (stream as AudioStreamOggVorbis).loop and absf(stream.get_length() - float(want[2])) < 0.05,
			"%s: imported as an OGG Vorbis stream that loops, %.2f s (%.2f)" % [name, want[2], stream.get_length() if stream != null else -1.0])
	var farm: Array[StringName] = []
	farm.assign(TRACKS.keys())
	verify(Music.tracks_of(Music.FARM) == farm, "the farm's set: bgm_farm_01–04, in order (%s)" % [Music.tracks_of(Music.FARM)])
	verify(Music.tracks_of(&"bgm_town").is_empty() and not Music.play(&"bgm_town"), "a set with no track: nothing to play")
	Sfx.reset()
	verify(not Sfx.play(&"bgm_farm_01") and Sfx.played.is_empty(), "Sfx never plays a music row (it is Music's, on its own bus)")
	var music := Sfx.names().filter(func(n): return Sfx.row_of(n).get("music") == true)
	verify(music.all(func(n): return str(n).begins_with("bgm_") and ResourceLoader.exists(Sfx.row_of(n).path)),
		"every music row is a bgm_ name with its file (%s)" % [music])

func _bus() -> void:
	var at := AudioServer.get_bus_index(MusicBus.NAME)
	if at >= 0: AudioServer.remove_bus(at)
	at = MusicBus.ensure()
	verify(at > 0 and AudioServer.get_bus_name(at) == "Music" and AudioServer.get_bus_send(at) == &"Master" and MusicBus.ensure() == at,
		"the Music bus is made on first use, once, and sends to Master")
	verify(MusicBus.percent() == 80 and is_zero_approx(AudioServer.get_bus_volume_db(at)) and not AudioServer.is_bus_mute(at),
		"nothing kept: 80 %, 0 dB")
	var sfx := SfxBus.ensure()
	MusicBus.set_percent(0)
	verify(AudioServer.is_bus_mute(at) and not AudioServer.is_bus_mute(sfx) and SfxBus.percent() == 80, "Music at 0: its bus muted, the SFX bus not")
	SfxBus.set_percent(30)
	verify(MusicBus.percent() == 0 and SfxBus.percent() == 30 and AudioServer.is_bus_mute(at), "Sound at 30: Music still 0, each kept on its own")
	AudioServer.remove_bus(at)
	at = MusicBus.ensure()
	verify(AudioServer.is_bus_mute(at), "the next launch: the Music bus made muted, as kept")
	MusicBus.set_percent(40)
	verify(is_equal_approx(AudioServer.get_bus_volume_db(at), linear_to_db(0.5)) and SfxBus.percent() == 30, "Music 40 %: half the amplitude")
	MusicBus.set_percent(80)
	SfxBus.set_percent(80)
	var voice := MusicBus.player("Probe")
	verify(voice.bus == &"Music" and voice.name == "Probe", "MusicBus.player(): a named player on the Music bus")
	voice.free()

func _host() -> Music:
	for _i in 2: await process_frame   # the player joins the root deferred, then plays
	var m := Music.player()
	if m != null: m.set_process(false)   # stepped by hand below
	return m

## The farm's set as one track (02–04 taken out of the table for the case, put back after).
func _one_track() -> void:
	var others := {}
	for name: StringName in TRACKS:
		if name != &"bgm_farm_01":
			others[str(name)] = Sfx._rows[str(name)]
			Sfx._rows.erase(str(name))
	verify(Music.tracks_of(Music.FARM) == ([&"bgm_farm_01"] as Array[StringName]), "one track: the set is bgm_farm_01 alone")
	verify(Music.play(Music.FARM), "the farm's music asked for")
	var m: Music = await _host()
	verify(m != null and m.get_parent() == root and m.voices().all(func(v): return v.bus == &"Music"),
		"the player sits under the root, its two voices on the Music bus")
	var v := m.voice()
	verify(Music.playing() == Music.FARM and Music.track() == &"bgm_farm_01" and v.playing and v.stream == Sfx.stream(&"bgm_farm_01"),
		"bgm_farm_01 plays")
	var l0 := m.level(m.voices().find(v))   # the frames before it was stepped by hand
	m.step(1.0)
	verify(l0 < 0.2 and absf(m.level(m.voices().find(v)) - l0 - 0.5) < 0.001 and v.volume_db < -9.3 - 4.0,
		"1 s in: half way up (%.2f dB)" % v.volume_db)
	m.step(1.0)
	verify(is_equal_approx(m.level(m.voices().find(v)), 1.0) and is_equal_approx(v.volume_db, -9.3), "2 s in: at its -9.3 dB")
	v.seek(40.0)
	Music.play(Music.FARM)
	await process_frame
	verify(m.voice() == v and v.get_playback_position() >= 39.9, "asked again while playing: it goes on, nothing restarts")
	v.seek(81.0)
	m.step(0.02)
	verify(m.voice() == v and not m.voices()[1 - m.voices().find(v)].playing, "one track near its end: no turn, it loops on itself")
	var other := Node.new()
	Music.stop(Music.FADE_OUT_MS, other)
	await process_frame
	verify(Music.playing() == Music.FARM, "a stop by a scene that did not ask for it: still playing")
	other.free()
	v.seek(20.0)
	Music.stop()
	await process_frame
	verify(Music.playing() == &"" and v.playing, "stop(): fading out")
	m.step(0.75)
	verify(absf(m.level(m.voices().find(v)) - 0.5) < 0.01 and v.playing, "0.75 s later: half way down")
	Music.play(Music.FARM)
	await process_frame
	verify(Music.playing() == Music.FARM and m.voice() == v and v.get_playback_position() >= 19.9, "asked again while fading: back up where it was")
	m.step(2.0)
	verify(is_equal_approx(v.volume_db, -9.3), "and at its level again")
	Music.stop()
	await process_frame
	m.step(1.5)
	verify(not v.playing and not m.voices().any(func(x): return x.playing), "1.5 s after stop(): silent, stopped")
	var farm := Node.new()
	Music.play(Music.FARM, farm)
	await process_frame
	m.step(2.0)
	verify(m.voice().playing and m.voice().get_playback_position() < 1.0, "a later entry starts again from the top")
	var next_farm := Node.new()
	Music.play(Music.FARM, next_farm)   # the next farm asks before the last one leaves
	Music.stop(Music.FADE_OUT_MS, farm)
	await process_frame
	verify(Music.playing() == Music.FARM, "the farm left after the next one asked: its stop leaves the music playing")
	Music.stop(Music.FADE_OUT_MS, next_farm)
	await process_frame
	verify(Music.playing() == &"", "the next farm leaving stops it")
	farm.free()
	next_farm.free()
	Music.reset()
	for name: String in others: Sfx._rows[name] = others[name]

func _turns() -> void:
	# A tenth track (the same row, for the order only): _10 sorts after _04, not after _01.
	Sfx._rows["bgm_farm_10"] = Sfx.row_of(&"bgm_farm_01").duplicate()
	verify(Music.tracks_of(Music.FARM) == ([&"bgm_farm_01", &"bgm_farm_02", &"bgm_farm_03", &"bgm_farm_04", &"bgm_farm_10"] as Array[StringName]),
		"a set's tracks in order: _01, _02, _03, _04, _10")
	Sfx._rows.erase("bgm_farm_10")
	Music.play(Music.FARM)
	var m: Music = await _host()
	var first := m.voice()
	m.step(2.0)
	verify(Music.track() == &"bgm_farm_01" and first.stream == Sfx.stream(&"bgm_farm_01"), "four tracks: the first entry starts with _01")
	first.seek(first.stream.get_length() - 2.5)
	m.step(0.02)
	var second := m.voice()
	verify(second != first and Music.track() == &"bgm_farm_02" and second.stream == Sfx.stream(&"bgm_farm_02") and second.playing
		and first.playing, "3 s before its end: _02 comes in on the other voice, _01 still heard")
	m.step(1.5)
	verify(absf(m.level(m.voices().find(second)) - 0.5) < 0.02 and absf(m.level(m.voices().find(first)) - 0.5) < 0.02,
		"half way through the cross-fade: both at half")
	m.step(1.5)
	verify(not first.playing and second.playing and is_equal_approx(second.volume_db, -9.3), "after 3 s: _02 alone at its level")
	# Each end hands over to the next track on the other voice: _02 → _03 → _04 → back to _01.
	for next: StringName in [&"bgm_farm_03", &"bgm_farm_04", &"bgm_farm_01"]:
		var was := m.voice()
		was.seek(was.stream.get_length() - 2.0)
		m.step(0.02)
		var now := m.voice()
		verify(Music.track() == next and now != was and now.stream == Sfx.stream(next) and now.playing,
			"the end of the track before: %s comes in on the other voice" % next)
		m.step(3.0)
		verify(not was.playing and now.playing and is_equal_approx(now.volume_db, -9.3), "%s alone at its level after the cross-fade" % next)
	# Each later entry starts with the track after the one the last entry started with, round to _01 again.
	for next: StringName in [&"bgm_farm_02", &"bgm_farm_03", &"bgm_farm_04", &"bgm_farm_01"]:
		Music.stop()
		await process_frame
		m.step(3.0)
		Music.play(Music.FARM)
		await process_frame
		verify(Music.track() == next and m.voice().stream == Sfx.stream(next) and m.voice().get_playback_position() < 1.0,
			"the next entry starts with %s, from the top" % next)
	Music.reset()

func _background() -> void:
	Music.play(Music.FARM)
	var m: Music = await _host()
	m.step(1.0)
	var v := m.voice()
	var level := m.level(m.voices().find(v))
	m.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	verify(v.stream_paused and v.has_stream_playback(), "to the background: paused where it is")
	m.step(1.0)
	verify(is_equal_approx(m.level(m.voices().find(v)), level), "nothing moves while away")
	m.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	verify(not v.stream_paused and v.playing, "back: it goes on")
	m.step(1.0)
	verify(is_equal_approx(m.level(m.voices().find(v)), 1.0), "and finishes coming in")
