class_name Music
extends Node
## SEN-C-814 (owner SEN-C-809; the farm's music chosen in SEN-C-811, the owner's SEN-Q-1293): background music, on the
## Music bus (MusicBus, Settings › General › `Music`), apart from the sounds. A scene asks for a set by name —
## `Music.play(Music.FARM)` — and Music.stop() when it leaves; the player is a node under the tree's root, made on first
## use and kept across scene changes, so a scene pushed over the farm (the cottage) does not cut it.
## The tracks are the rows of Sfx's table (assets/farm/data/play_sfx.json) marked `music`, named <set>_01, <set>_02…
## (audio/spec: bgm_<scene>_<n>), OGGs under assets/audio/music/ imported to loop. A new track is a file and a row: no
## code changes.
##   - One track: it loops on itself, seamlessly (the file's own loop point).
##   - More: they take turns — CROSSFADE_MS before one ends the next comes in over it, and the set's next entry starts
##     with the track after the one the last entry started with.
##   - In over FADE_IN_MS from silence; stop() fades out over FADE_OUT_MS. Asked again for the set it is fading out,
##     it comes back up where it is rather than starting over.
##   - Going to the background (or losing focus) pauses it where it is; coming back goes on from there.

const FARM := &"bgm_farm"
const FADE_IN_MS := 2000.0
const FADE_OUT_MS := 1500.0
const CROSSFADE_MS := 3000.0
## Below this a voice is silent (its level, 0–1, of the track's own loudness).
const SILENT := 0.001

static var _player: Music
## Each set's track to start with at its next entry (set -> index).
static var _next := {}

## The set asked for last, &"" when none; `stopping` once stop() fades it out.
var set_name := &""
var stopping := false
## The instance id of the scene that asked for it last (0: none given).
var asked_by := 0
var tracks: Array[StringName] = []
## The track in `tracks` heard now.
var index := 0
var _voices: Array[AudioStreamPlayer] = []
## Per voice: its level now, the level it eases to, the rate (level per ms) and its track's volume_db.
var _level := PackedFloat32Array([0.0, 0.0])
var _target := PackedFloat32Array([0.0, 0.0])
var _rate := PackedFloat32Array([0.0, 0.0])
var _db := PackedFloat32Array([0.0, 0.0])
var _current := 0
var _away := false

func _init() -> void:
	name = "Music"
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 2:
		var voice := MusicBus.player("Voice%d" % i)
		add_child(voice)
		_voices.append(voice)

## Plays `set_` (its tracks in Sfx's table), fading in; nothing when it is playing already. False when it has no track.
## `by` (the scene asking) is the one whose stop(…, by) may stop it.
static func play(set_: StringName, by: Object = null) -> bool:
	var list := tracks_of(set_)
	if list.is_empty(): return false
	var host := _host()
	if host == null: return false
	host.asked_by = by.get_instance_id() if by != null else 0
	if host.is_inside_tree(): host._play(set_, list)
	else: host._play.call_deferred(set_, list)
	return true

## Fades out whatever is playing over `ms`; with `by`, only when `by` asked for it last (a farm left after the next
## one has started its music leaves that playing).
static func stop(ms := FADE_OUT_MS, by: Object = null) -> void:
	if not is_instance_valid(_player): return
	if by != null and _player.asked_by != by.get_instance_id(): return
	if _player.is_inside_tree(): _player._stop(ms)
	else: _player._stop.call_deferred(ms)

## The set playing (or fading in) now, &"" when none or fading out.
static func playing() -> StringName:
	if not is_instance_valid(_player) or _player.stopping: return &""
	return _player.set_name

## The track heard now, &"" when none.
static func track() -> StringName:
	if playing() == &"" or _player.tracks.is_empty(): return &""
	return _player.tracks[_player.index]

## `set_`'s tracks, in order: the table's music rows named <set>_<n>.
static func tracks_of(set_: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var prefix := str(set_) + "_"
	for n in Sfx.names():
		var row := Sfx.row_of(n)
		if row.get("music") == true and str(n).begins_with(prefix) and str(n).trim_prefix(prefix).is_valid_int(): out.append(n)
	out.sort_custom(func(a, b): return str(a).naturalnocasecmp_to(str(b)) < 0)
	return out

## The player (tests read and step it), null before anything played.
static func player() -> Music:
	return _player if is_instance_valid(_player) else null

## Tests between cases: silent at once, the turns forgotten.
static func reset() -> void:
	_next.clear()
	if not is_instance_valid(_player): return
	_player.set_name = &""
	_player.stopping = false
	_player.tracks.clear()
	for i in 2:
		_player._voices[i].stop()
		_player._voices[i].stream = null
		_player._level[i] = 0.0
		_player._target[i] = 0.0

static func _host() -> Music:
	if is_instance_valid(_player) and not _player.is_queued_for_deletion(): return _player
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null: return null
	_player = Music.new()
	tree.root.add_child.call_deferred(_player)   # the root may be setting up its children right now
	return _player

## The voices (tests read what plays): [0] and [1], the one heard now voice().
func voices() -> Array[AudioStreamPlayer]: return _voices
func voice() -> AudioStreamPlayer: return _voices[_current]
## A voice's level now (0–1).
func level(i: int) -> float: return _level[i]

func _play(set_: StringName, list: Array[StringName]) -> void:
	if set_ == set_name and not stopping and list == tracks: return
	if set_ == set_name and _sounding(voice()):
		# Fading out (or the table grew): back up where it is.
		stopping = false
		tracks = list
		index = mini(index, tracks.size() - 1)
		_aim(_current, 1.0, FADE_IN_MS)
		_aim(1 - _current, 0.0, FADE_OUT_MS)
		return
	set_name = set_
	stopping = false
	tracks = list
	index = int(_next.get(set_, 0)) % tracks.size()
	_next[set_] = (index + 1) % tracks.size()
	_start(index, FADE_IN_MS)

func _stop(ms: float) -> void:
	stopping = true
	for i in 2: _aim(i, 0.0, ms)

## Starts track `at` from its beginning on the voice not heard now, in over `ms`; the other goes out over the same.
func _start(at: int, ms: float) -> void:
	var row := Sfx.row_of(tracks[at])
	var stream := Sfx.stream(tracks[at])
	if stream == null:
		push_warning("Music: no file for %s" % tracks[at])
		return
	var old := _current
	_current = 1 - _current if _sounding(_voices[_current]) else _current
	var v := _voices[_current]
	v.stop()
	v.stream = stream
	_db[_current] = float(row.get("volume_db", 0.0))
	_level[_current] = 0.0
	v.volume_db = _db[_current] + linear_to_db(SILENT)
	v.stream_paused = _away
	v.play()
	_aim(_current, 1.0, ms)
	if old != _current: _aim(old, 0.0, ms)

## Playing, or paused in the background (a paused player is not `playing`).
static func _sounding(v: AudioStreamPlayer) -> bool:
	return v.playing or (v.stream_paused and v.has_stream_playback())

func _aim(i: int, to: float, ms: float) -> void:
	_target[i] = to
	_rate[i] = absf(to - _level[i]) / maxf(ms, 1.0)

func _process(dt: float) -> void:
	step(dt)

## One frame (tests step it by hand): the levels eased, a silent voice stopped, the next track's turn when one is near
## its end.
func step(dt: float) -> void:
	if _away: return
	for i in 2:
		var v := _voices[i]
		_level[i] = move_toward(_level[i], _target[i], _rate[i] * dt * 1000.0)
		if _level[i] <= SILENT and _target[i] <= 0.0:
			if _sounding(v): v.stop()
			continue
		v.volume_db = _db[i] + linear_to_db(maxf(_level[i], SILENT))
	if stopping or set_name == &"" or tracks.size() < 2: return
	var v := voice()
	if v.playing and v.stream != null and v.stream.get_length() - v.get_playback_position() <= CROSSFADE_MS / 1000.0:
		index = (index + 1) % tracks.size()
		_start(index, CROSSFADE_MS)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_away = true
			for v in _voices: v.stream_paused = true
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_away = false
			for v in _voices: v.stream_paused = false
		NOTIFICATION_EXIT_TREE:
			# The engine quitting (SEN-C-781): nothing still playing or held when the audio server shuts down.
			if _player != self: return
			for v in _voices:
				v.stop()
				v.stream = null
