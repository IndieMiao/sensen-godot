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
## SEN-C-692 (the list's §2.4–2.6) adds the fishing, cooking and pizzeria sounds to the same table, a pitch given in
## place of the jitter (the countdown's last beat), a sound played a moment later while its scene stays, and a fade-out
## (§1.3's 150 ms: the pizza's flare cut short). Its loops are SfxLoop, in their own scenes.
## SEN-C-814: the table's rows marked `music` are background tracks, played by Music on the Music bus, never here.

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
## How many times each name (as a String) has played since reset(), for tests of whole flows.
static var counts := {}
## §1.3: a fade-out's length.
const FADE_OUT_MS := 150.0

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

## SEN-C-781: the pool leaves the tree only when the engine quits; its voices stop and the sounds kept here are let go
## then, so none is still playing or held by these statics when the audio server shuts down.
func _exit_tree() -> void:
	if _pool != self: return
	for v in _voices:
		v.stop()
		v.stream = null
	_streams.clear()

## Plays `sound` now (or as soon as the pool is in the tree). False when it is unknown, its file is missing, or the
## same sound started less than MERGE_MS ago. `pitch` > 0 plays it at that pitch instead of its jitter.
static func play(sound: StringName, pitch := 0.0) -> bool:
	var row := row_of(sound)
	if row.is_empty() or row.get("music") == true: return false   # music plays on its own bus (Music, SEN-C-814)
	var stream := _stream(str(row.get("path", "")))
	if stream == null: return false
	var now := test_now_ms if test_now_ms >= 0 else Time.get_ticks_msec()
	if _last_ms.has(sound) and now - int(_last_ms[sound]) < MERGE_MS: return false
	var pool := _host()
	if pool == null: return false
	_last_ms[sound] = now
	played.append(sound)
	if played.size() > PLAYED_KEPT: played.remove_at(0)
	counts[str(sound)] = int(counts.get(str(sound), 0)) + 1
	if pitch <= 0.0:
		var jitter := float(row.get("pitch_jitter", 0.0))
		pitch = 1.0 + (randf_range(-jitter, jitter) if jitter > 0.0 else 0.0)
	if pool.is_inside_tree(): pool._start(sound, stream, float(row.get("volume_db", 0.0)), pitch, now)
	else: pool._start.call_deferred(sound, stream, float(row.get("volume_db", 0.0)), pitch, now)
	return true

## Plays `sound` `delay` seconds from now if `host` is still in the tree and shown then (a scene's moment that comes
## later, as a pizza's tip coins after its result card; gone with the scene, or hidden under another page, nothing plays).
static func later(host: Node, sound: StringName, delay: float) -> void:
	if host == null or not host.is_inside_tree(): return
	var id := host.get_instance_id()   # not the node itself: it may be freed by then
	var then := func() -> void:
		var still := instance_from_id(id) as Node
		if still == null or not still.is_inside_tree(): return
		if still is CanvasItem and not (still as CanvasItem).is_visible_in_tree(): return
		if still is Node3D and not (still as Node3D).is_visible_in_tree(): return
		play(sound)
	host.get_tree().create_timer(delay).timeout.connect(then)

## Fades out over `ms` whatever of `sound` is playing (§1.3: nothing cut dead), its voice free again at the end.
static func fade_out(sound: StringName, ms := FADE_OUT_MS) -> void:
	if not is_instance_valid(_pool) or not _pool.is_inside_tree(): return
	for v in _pool._voices:
		if v.playing and v.get_meta(&"sound", &"") == sound and not v.has_meta(&"fade"):
			var tw := v.create_tween()
			tw.tween_property(v, "volume_db", -60.0, ms / 1000.0)
			tw.tween_callback(v.stop)
			tw.tween_callback(v.remove_meta.bind(&"fade"))
			v.set_meta(&"fade", tw)

## Whether `sound` is playing now (and not fading out).
static func playing(sound: StringName) -> bool:
	if not is_instance_valid(_pool): return false
	return _pool._voices.any(func(v): return v.playing and v.get_meta(&"sound", &"") == sound and not v.has_meta(&"fade"))

## `sound`'s file, null when it has none (SfxLoop's loops; the pier hands the reel's to its splash).
static func stream(sound: StringName) -> AudioStream:
	return _stream(str(row_of(sound).get("path", "")))

## Every name in the table (SEN-C-814: Music finds a set's tracks among them).
static func names() -> Array[StringName]:
	row_of(&"")   # read the table
	var out: Array[StringName] = []
	for n in _rows.keys(): out.append(StringName(n))
	return out

## `sound`'s row in the table ({path, volume_db, pitch_jitter, loop; music for a background track}), {} when there is
## none.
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
	counts.clear()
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
	if voice.has_meta(&"fade"):
		(voice.get_meta(&"fade") as Tween).kill()
		voice.remove_meta(&"fade")
	voice.stream = stream
	voice.volume_db = volume_db
	voice.pitch_scale = pitch
	voice.set_meta(&"sound", sound)
	voice.set_meta(&"at", at)
	voice.play()
