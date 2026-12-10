class_name Sfx
extends Node
## SEN-C-691 (owner SEN-C-675, sound list SEN-C-690 §1.3 / §2.1–2.3): the interface, farm-work and level-up sounds,
## played by name from anywhere — `Sfx.play(Sfx.TAP)` — through one pool of voices on the SFX bus (SfxBus.player(),
## SEN-C-689), so the Settings `Sound` slider governs them and 0 silences them.
## Each sound's file, level and pitch jitter come from assets/farm/data/play_sfx.json, which tools/audio/play_sfx.py
## writes with the WAVs (levels relative to chop_hit at -6 dB; ±2 % interface, ±6 % repeated work, none melodic).
## The list's playing rules (§1.3):
##   - the same sound again within MERGE_MS is one sound (a shake and its toast in one press: one error);
##   - at most VOICES at once; a ninth takes the voice that started first;
##   - an error stops a tap that began within TAP_SUPERSEDED_MS: a grey key tapped is heard as the error only (§2.1);
##   - Reduce motion does not change what is heard; only the local player's own doings call it (nothing remote does).
## The pool is a node under the tree's root, made on first use and kept across scene changes; it plays while paused.

const TABLE := "res://assets/farm/data/play_sfx.json"
const VOICES := 8
const MERGE_MS := 40
const TAP_SUPERSEDED_MS := 80

const TAP := &"sfx_ui_tap"
const CONFIRM := &"sfx_ui_confirm"
const ERROR := &"sfx_ui_error"
const DIG := &"sfx_farm_dig"
const SOW := &"sfx_farm_sow"
const WATER := &"sfx_farm_water"
const WELL := &"sfx_farm_well"
const HARVEST := &"sfx_farm_harvest"
const PICKUP := &"item_pickup"
const LEVEL_UP := &"sfx_levelup"

## The names played, oldest first (the last PLAYED_KEPT), for tests and QA; merged repeats are not added.
static var played: Array[StringName] = []
const PLAYED_KEPT := 64

static var _pool: Sfx
static var _rows := {}
static var _streams := {}
static var _last_ms := {}

## Tests only: when 0 or more, the clock in ms that the merging and tap rules read instead of Time.get_ticks_msec(),
## so a test can say "39 ms later" without waiting on real frames (SEN-C-705). -1, the default, is the real clock.
static var test_now_ms := -1

var _voices: Array[AudioStreamPlayer] = []

func _init() -> void:
	name = "Sfx"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in VOICES:
		var voice := SfxBus.player("Voice%d" % i)
		add_child(voice)
		_voices.append(voice)

## Plays `sound` now (or as soon as the pool is in the tree). False when it is unknown, its file is missing, or the
## same sound started less than MERGE_MS ago.
static func play(sound: StringName) -> bool:
	var row := row_of(sound)
	if row.is_empty(): return false
	var stream := _stream(str(row.get("path", "")))
	if stream == null: return false
	var now := test_now_ms if test_now_ms >= 0 else Time.get_ticks_msec()
	if _last_ms.has(sound) and now - int(_last_ms[sound]) < MERGE_MS: return false
	var pool := _host()
	if pool == null: return false
	_last_ms[sound] = now
	played.append(sound)
	if played.size() > PLAYED_KEPT: played.remove_at(0)
	var jitter := float(row.get("pitch_jitter", 0.0))
	var pitch := 1.0 + (randf_range(-jitter, jitter) if jitter > 0.0 else 0.0)
	if pool.is_inside_tree(): pool._start(sound, stream, float(row.get("volume_db", 0.0)), pitch, now)
	else: pool._start.call_deferred(sound, stream, float(row.get("volume_db", 0.0)), pitch, now)
	return true

## `sound`'s row in the table ({path, volume_db, pitch_jitter}), {} when there is none.
static func row_of(sound: StringName) -> Dictionary:
	if _rows.is_empty():
		var text := FileAccess.get_file_as_string(TABLE)
		var parsed = JSON.parse_string(text) if text != "" else null
		if parsed is Dictionary and parsed.get("sounds") is Dictionary: _rows = parsed.sounds
		else: push_warning("Sfx: no sound table at %s" % TABLE)
	var row = _rows.get(str(sound), {})
	return row if row is Dictionary else {}

## The pool's voices (tests read what plays).
static func voices() -> Array[AudioStreamPlayer]:
	return _pool._voices if is_instance_valid(_pool) else ([] as Array[AudioStreamPlayer])

## Forgets what was played and when (tests between cases).
static func reset() -> void:
	played.clear()
	_last_ms.clear()

static func _stream(path: String) -> AudioStream:
	if path == "": return null
	if not _streams.has(path): _streams[path] = load(path) if ResourceLoader.exists(path) else null
	return _streams[path]

static func _host() -> Sfx:
	if is_instance_valid(_pool) and not _pool.is_queued_for_deletion(): return _pool
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return null
	_pool = Sfx.new()
	tree.root.add_child.call_deferred(_pool)   # the root may be setting up its children right now
	return _pool

func _start(sound: StringName, stream: AudioStream, volume_db: float, pitch: float, at: int) -> void:
	if sound == ERROR:
		for v in _voices:
			if v.playing and v.get_meta(&"sound", &"") == TAP and at - int(v.get_meta(&"at", 0)) < TAP_SUPERSEDED_MS: v.stop()
	var voice: AudioStreamPlayer = null
	for v in _voices:
		if not v.playing:
			voice = v
			break
	if voice == null:
		voice = _voices[0]
		for v in _voices:
			if int(v.get_meta(&"at", 0)) < int(voice.get_meta(&"at", 0)): voice = v
	voice.stop()
	voice.stream = stream
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.set_meta(&"sound", sound)
	voice.set_meta(&"at", at)
	voice.play()
