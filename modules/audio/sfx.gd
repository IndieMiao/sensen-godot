class_name Sfx
extends RefCounted
## SEN-C-692 (the owner's SEN-C-675; the list SEN-C-690 D-1873, its §1.3 rules): one-off sound effects by name. The
## names and files are tools/audio/play_sfx.py's (assets/audio/play_sfx.json: the fishing, cooking and pizzeria sounds
## and the tip's coin); each plays on the SFX bus (SfxBus.player(), so the Sound slider sets it and 0 silences it) at
## the gather set's -6 dB, the loudness against chop_hit already in the file, with the sound's own pitch jitter (±6 %
## for the repeated actions, none for anything with a tune). The same sound again within MIN_GAP_MS is the one before
## (heard once); at most MAX_VOICES one-offs sound together, a new one stopping the oldest. Loops are SfxLoop.
## A name with no file plays nothing (cook_minigame_fx.json: "没有资源时不出声").

const CATALOG := "res://assets/audio/play_sfx.json"
## C-690 §1.2: 0 dB is chop_hit as it plays (gather_presentation.json common.sfx_volume_db).
const BASE_DB := -6.0
const MIN_GAP_MS := 40
const MAX_VOICES := 8
const HEARD_MAX := 64

## Replaceable for tests.
static var clock := Callable(Time, &"get_ticks_msec")
## The names played, latest last (the last HEARD_MAX; tests and QA read it).
static var heard: Array[String] = []
## How many times each name has played since reset() (tests of whole flows).
static var counts := {}
static var _catalog := {}
static var _streams := {}
static var _last := {}     # name → when it last played (ms)
static var _live: Array = []   # one-offs sounding, oldest first

## The generated catalog's entry for `name` (path, jitter, loop, db), {} when there is none.
static func info(name: String) -> Dictionary:
	if _catalog.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG))
		_catalog = (parsed as Dictionary).get("sounds", {}) if parsed is Dictionary else {}
	return _catalog.get(name, {})

## The sound's stream (kept once loaded), null when it has no file.
static func stream(name: String) -> AudioStream:
	if _streams.has(name): return _streams[name]
	var path := str(info(name).get("path", ""))
	var s: AudioStream = load(path) if path != "" and ResourceLoader.exists(path) else null
	_streams[name] = s
	return s

## Plays `name` once under `host` (in the tree), the player freed when it ends. `pitch` > 0 sets the pitch instead of
## the jitter (the countdown's last beat); `db` is added to the level. The player, or null when nothing plays (no file,
## no host, or the same sound under MIN_GAP_MS ago).
static func play(host: Node, name: String, pitch := 0.0, db := 0.0) -> AudioStreamPlayer:
	if host == null or not host.is_inside_tree(): return null
	var s := stream(name)
	if s == null: return null
	var now := int(clock.call())
	if _last.has(name) and now - int(_last[name]) < MIN_GAP_MS: return null
	_last[name] = now
	_live = _live.filter(func(v): return is_instance_valid(v) and not v.is_queued_for_deletion())
	while _live.size() >= MAX_VOICES:
		var oldest: AudioStreamPlayer = _live.pop_front()
		oldest.stop()
		oldest.queue_free()
	var voice := SfxBus.player("Sfx_" + name)
	voice.stream = s
	voice.volume_db = BASE_DB + db
	var jitter := float(info(name).get("jitter", 0.0))
	voice.pitch_scale = pitch if pitch > 0.0 else 1.0 + (randf_range(-jitter, jitter) if jitter > 0.0 else 0.0)
	host.add_child(voice)
	voice.finished.connect(voice.queue_free)
	# The end's backstop (an audio driver that never mixes, as headless): gone a little after its length (a freed
	# player's connections go with it).
	host.get_tree().create_timer(s.get_length() / voice.pitch_scale + 0.25).timeout.connect(voice.queue_free)
	voice.play()
	_live.append(voice)
	heard.append(name)
	if heard.size() > HEARD_MAX: heard.remove_at(0)
	counts[name] = int(counts.get(name, 0)) + 1
	return voice

## Plays `name` under `host` `delay` seconds from now (still in the tree then).
static func later(host: Node, name: String, delay: float) -> void:
	if host == null or not host.is_inside_tree(): return
	var id := host.get_instance_id()   # not the node itself: it may be gone by then
	host.get_tree().create_timer(delay).timeout.connect(func(): play(instance_from_id(id) as Node, name))

## A playing one-off faded out over `ms` (C-690 §1.3's 150 ms) and freed.
static func fade_out(voice: AudioStreamPlayer, ms := 150.0) -> void:
	if not is_instance_valid(voice) or voice.is_queued_for_deletion() or not voice.is_inside_tree(): return
	var tw := voice.create_tween()
	tw.tween_property(voice, "volume_db", -60.0, ms / 1000.0)
	tw.tween_callback(voice.queue_free)

## Forgets what was heard and when (tests).
static func reset() -> void:
	heard.clear()
	counts.clear()
	_last.clear()
	_live.clear()
