extends SceneTree
## SEN-C-689 (SEN-C-675 ③): the one SFX bus and its volume (modules/audio/sfx_bus.gd). The bus is made on first use,
## sends to Master and plays the default 80 at 0 dB (the gather sounds as before); 0 mutes it; the volume is kept on
## this phone and put back when the bus is made again (the next launch). Every sound player in the game is on the bus:
## the gather stage's and the fishing splashes' voices, and no script or scene makes a player any other way (a sound
## added later fails here until it uses SfxBus.player()). Headless; the volume is kept in a test file, removed after.
## Loaded at run time: they use autoloads (Avatar, AppRouter), which a preload here would compile before.
var GatherStage: GDScript
var FishingPresentation: GDScript
const STORE := "user://test_sfx_bus_sound.cfg"
## Where the game's scripts and scenes live; every sound player under them must come from SfxBus.player().
const ROOTS := ["res://scenes", "res://modules", "res://assets"]
const MAKER := "res://modules/audio/sfx_bus.gd"

var checked := 0
var failed := 0

func _initialize() -> void: _run.call_deferred()

func verify(value: bool, label: String) -> void:
	checked += 1
	if not value: failed += 1
	print("PASS " if value else "FAIL ", label)

func _fresh() -> void:
	if FileAccess.file_exists(STORE): DirAccess.remove_absolute(STORE)

## As a new launch: no SFX bus yet.
func _drop_bus() -> void:
	var at := AudioServer.get_bus_index(SfxBus.NAME)
	if at >= 0: AudioServer.remove_bus(at)

func _files(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null: return
	d.include_hidden = false
	for sub in d.get_directories(): _files(dir.path_join(sub), out)
	for f in d.get_files():
		if f.ends_with(".gd") or f.ends_with(".tscn"): out.append(dir.path_join(f))

func _run() -> void:
	GatherStage = load("res://scenes/dynamic_farm/gather_stage.gd")
	FishingPresentation = load("res://modules/fishing/fishing_presentation.gd")
	var store_was := SfxBus.store_path
	SfxBus.store_path = STORE
	_fresh()
	_drop_bus()

	# Made on first use, at the default.
	verify(AudioServer.get_bus_index(SfxBus.NAME) == -1, "no SFX bus before anything plays")
	var at := SfxBus.ensure()
	verify(at > 0 and AudioServer.get_bus_name(at) == "SFX" and AudioServer.get_bus_send(at) == &"Master",
		"the SFX bus is made on first use and sends to Master")
	verify(SfxBus.ensure() == at and AudioServer.bus_count == at + 1, "asked again: the same bus, not a second one")
	verify(SfxBus.percent() == 80, "nothing kept: 80%")
	verify(is_zero_approx(AudioServer.get_bus_volume_db(at)) and not AudioServer.is_bus_mute(at),
		"80% plays at 0 dB, unmuted: the gather sounds as before")
	var voice := SfxBus.player("Probe")
	verify(voice.bus == &"SFX" and voice.name == "Probe", "SfxBus.player(): a named player on the SFX bus")
	voice.free()

	# The slider's range.
	SfxBus.set_percent(100)
	verify(is_equal_approx(AudioServer.get_bus_volume_db(at), linear_to_db(1.25)) and AudioServer.get_bus_volume_db(at) < 2.0,
		"100%%: +1.9 dB (%.2f)" % AudioServer.get_bus_volume_db(at))
	SfxBus.set_percent(40)
	verify(is_equal_approx(AudioServer.get_bus_volume_db(at), linear_to_db(0.5)) and not AudioServer.is_bus_mute(at),
		"40%%: half the amplitude (%.2f dB)" % AudioServer.get_bus_volume_db(at))
	SfxBus.set_percent(0)
	verify(AudioServer.is_bus_mute(at), "0% (the left end): the bus is muted, nothing is heard")
	verify(SfxBus.percent() == 0, "and kept")
	SfxBus.set_percent(1)
	verify(not AudioServer.is_bus_mute(at) and AudioServer.get_bus_volume_db(at) < -35.0, "1%: heard again, very quietly")
	SfxBus.set_percent(-5)
	verify(SfxBus.percent() == 0, "below 0 is 0")
	SfxBus.set_percent(250)
	verify(SfxBus.percent() == 100, "over 100 is 100")

	# Kept on the phone: a drag that has not ended changes only what is heard.
	SfxBus.set_percent(35)
	SfxBus.set_percent(70, false)
	verify(SfxBus.percent() == 35 and is_equal_approx(AudioServer.get_bus_volume_db(at), linear_to_db(70.0 / 80.0)),
		"not kept: heard at 70%, 35% stays kept")
	_drop_bus()
	at = SfxBus.ensure()
	verify(is_equal_approx(AudioServer.get_bus_volume_db(at), linear_to_db(35.0 / 80.0)), "the next launch: the bus made at the kept 35%")
	SfxBus.set_percent(0)
	_drop_bus()
	at = SfxBus.ensure()
	verify(AudioServer.is_bus_mute(at), "muted is kept across launches too")
	var f := FileAccess.open(STORE, FileAccess.WRITE)
	f.store_string("not a config")
	f = null
	verify(SfxBus.percent() == 80, "an unreadable file: 80%")
	_fresh()

	# The players the game has: the gather stage (SEN-C-236's sounds) and the fishing splashes.
	SfxBus.set_percent(80)
	var stage: Node3D = GatherStage.new()
	root.add_child(stage)
	var voices := stage.find_children("Voice*", "AudioStreamPlayer", false, false)
	verify(voices.size() == int(GatherStage.get_script_constant_map()["VOICES"]) and voices.all(func(v): return v.bus == &"SFX"),
		"the gather stage's %d voices are on the SFX bus" % voices.size())
	stage._sound("item_pickup")
	var playing: AudioStreamPlayer = voices[0] if not voices.is_empty() else null
	verify(stage.played.has("sound item_pickup") and playing != null and playing.stream != null and is_equal_approx(playing.volume_db, -6.0),
		"a gather sound still plays at its own -6 dB on the bus")
	stage.queue_free()
	var fishing: Node3D = FishingPresentation.new()
	fishing.splash_fx = true   # the angler's own splashes (a remote angler's are silent)
	root.add_child(fishing)
	fishing.splash_sounds = {"bite": "sfx_fish_bite", "reel": "sfx_fish_reel_loop"}   # the pier's (C-692)
	fishing.prebuild()   # what a host does ahead of the cast (C-368)
	var own := fishing.find_children("*", "AudioStreamPlayer", true, false)
	verify(own.size() == 1 and own[0].bus == &"SFX",
		"the fishing splashes' one player of their own (the reel's loop, C-692) is on the SFX bus (%d)" % own.size())
	Sfx.reset()
	fishing._sound("bite")
	verify(Sfx.played.size() == 1 and Sfx.played[0] == &"sfx_fish_bite", "a splash's one-off plays through Sfx's voices on the SFX bus (C-692)")
	Sfx.reset()
	fishing.queue_free()

	# No sound player made any other way, in a script or a scene.
	var files := []
	for dir in ROOTS: _files(dir, files)
	var made := RegEx.create_from_string("AudioStreamPlayer(2D|3D)?\\s*\\.new\\s*\\(")
	var node := RegEx.create_from_string("\\[node [^\\]]*type=\"AudioStreamPlayer(2D|3D)?\"")
	var offenders := []
	for path in files:
		if path == MAKER: continue
		var text := FileAccess.get_file_as_string(path)
		if path.ends_with(".gd"):
			if made.search(text) != null: offenders.append(path)
		else:
			for m in node.search_all(text):
				var rest := text.substr(m.get_end())
				var next := rest.find("\n[")
				var block := rest if next < 0 else rest.substr(0, next)
				if not block.contains("bus = &\"SFX\""): offenders.append(path)
	verify(files.size() > 100 and offenders.is_empty(),
		"no script or scene makes a sound player off the SFX bus (%d files read; off it: %s)" % [files.size(), offenders])
	var stage_text := FileAccess.get_file_as_string("res://scenes/dynamic_farm/gather_stage.gd")
	var fishing_text := FileAccess.get_file_as_string("res://modules/fishing/fishing_presentation.gd")
	var loop_text := FileAccess.get_file_as_string("res://modules/audio/sfx_loop.gd")
	verify(stage_text.contains("SfxBus.player(") and fishing_text.contains("Sfx.play(") and loop_text.contains("SfxBus.player("),
		"the gather stage takes its players from SfxBus; the fishing splashes play through Sfx and SfxLoop, which do (C-692)")
	var music_text := FileAccess.get_file_as_string("res://modules/audio/music.gd")
	var music_bus_text := FileAccess.get_file_as_string("res://modules/audio/music_bus.gd")
	verify(music_text.contains("MusicBus.player(") and not music_text.contains("SfxBus.player(") and music_bus_text.contains("SfxBus.player_on(NAME"),
		"the music's players are SfxBus's too, on its own Music bus, not the SFX one (SEN-C-814)")

	await process_frame
	_fresh()
	SfxBus.store_path = store_was
	_drop_bus()
	print("SFX_BUS checks=%d failures=%d" % [checked, failed])
	quit(1 if failed else 0)
