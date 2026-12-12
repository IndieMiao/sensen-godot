class_name SfxLoop
extends Node
## SEN-C-692 (SEN-C-690 D-1873 §1.3): a looping sound (the gas flame, the sizzle, the reel, the wood oven) as a node of
## the scene it belongs to, on the SFX bus at the sound's volume_db in Sfx's table. Its level (0–1 of the sound's own loudness) eases there:
## up from silence in FADE_IN_MS, down in FADE_OUT_MS, or over `ease_ms` given with the level (the flame following the
## heat key). At 0 it stops playing. Going to the background (or losing focus) stops it at once and it comes back as
## it was on the way back; leaving the scene frees it with the scene.

const FADE_IN_MS := 80.0
const FADE_OUT_MS := 150.0

var sound := ""
## Its level in full (dB): the table's volume_db.
var volume_db := -6.0
## The level it eases to (0–1).
var level := 0.0
var _now := 0.0
var _rate := 0.0     # level a millisecond toward `level`
var _away := false
var _voice: AudioStreamPlayer

## A loop of `sound` (Sfx's table: its file and level) under `host`, silent until set_level().
static func make(host: Node, sound_: String) -> SfxLoop:
	var loop := SfxLoop.new()
	loop.sound = sound_
	loop.name = "Loop_" + sound_
	loop.volume_db = float(Sfx.row_of(StringName(sound_)).get("volume_db", loop.volume_db))
	loop._voice = SfxBus.player("Voice")
	loop._voice.stream = Sfx.stream(StringName(sound_))
	loop.add_child(loop._voice)
	host.add_child(loop)
	return loop

## Eases from where it is to `v` (0–1) in `ease_ms` when given (between two audible levels), else in FADE_IN_MS up from
## silence and FADE_OUT_MS down.
func set_level(v: float, ease_ms := -1.0) -> void:
	v = clampf(v, 0.0, 1.0)
	if v == level: return
	level = v
	_aim(ease_ms)

func _aim(ease_ms := -1.0) -> void:
	var want := 0.0 if _away else level
	var ms := ease_ms if ease_ms > 0.0 and _now > 0.0 and want > 0.0 else (FADE_IN_MS if want > _now else FADE_OUT_MS)
	_rate = absf(want - _now) / ms

## How loud it is now (0–1).
func current() -> float: return _now

## Whether it is sounding.
func sounding() -> bool: return _voice != null and _voice.playing

func _process(dt: float) -> void:
	step(dt)

## One frame's easing (tests step it by hand).
func step(dt: float) -> void:
	_now = move_toward(_now, 0.0 if _away else level, _rate * dt * 1000.0)
	if _voice == null or _voice.stream == null: return
	if _now <= 0.0:
		if _voice.playing: _voice.stop()
		return
	_voice.volume_db = volume_db + linear_to_db(_now)
	if not _voice.playing: _voice.play()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_away = true
			_now = 0.0
			if _voice != null: _voice.stop()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			if _away:
				_away = false
				_aim()
