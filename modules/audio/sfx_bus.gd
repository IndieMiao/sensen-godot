class_name SfxBus
extends RefCounted
## SEN-C-689 (the owner's SEN-C-675, answered in C-675#4): the one `SFX` audio bus every sound effect plays through, and
## its volume — Settings › General › `Sound`, 0–100, 80 by default, kept on this phone (not the account).
## Every sound player comes from player() (tests/dynamic_farm/test_sfx_bus.gd fails on an AudioStreamPlayer made any
## other way), so a sound added later is on the bus and follows the slider without anything else to wire.
## The bus is made on first use (no default_bus_layout.tres: the packages that never play a sound keep none) and sends
## to Master. The default 80 plays at 0 dB, so the sounds there before (the gather set, SEN-C-236) sound as they did;
## above it up to +1.9 dB (100), below it the amplitude in proportion (50: -4.1 dB, 10: -18 dB) and 0 mutes the bus.
## SEN-C-814: the music has its own `Music` bus and slider (MusicBus, Settings › General › `Music`), made and kept the
## same way by the helpers here (bus_index, percent_of, set_percent_on, player_on), in the same file under its own key.

const NAME := &"SFX"
const DEFAULT_PERCENT := 80
## Where the volume is kept; tests point it elsewhere.
static var store_path := "user://sound.cfg"
const _SECTION := "sound"
const _KEY := "sfx_percent"

## The bus's index, made (sending to Master, at the kept volume) when it is not there yet.
static func ensure() -> int:
	return bus_index(NAME, _KEY)

## A sound player on the bus (the bus made if needed). The only way the game makes one.
static func player(name := "") -> AudioStreamPlayer:
	ensure()
	return player_on(NAME, name)

## The kept volume, DEFAULT_PERCENT when none is kept (or the file cannot be read).
static func percent() -> int:
	return percent_of(_KEY)

## Sets the bus to `p` (0–100) at once; `keep` also writes it down for the next launch.
static func set_percent(p: int, keep := true) -> void:
	set_percent_on(ensure(), _KEY, p, keep)

## The bus gain for `p`: 0 dB at the default, the amplitude in proportion around it.
static func gain_db(p: int) -> float:
	if p <= 0: return -80.0
	return linear_to_db(float(p) / DEFAULT_PERCENT)

# ---------------------------------------------------------------- shared with MusicBus (SEN-C-814)
## Bus `bus`'s index, made (sending to Master, at the volume kept under `key`) when it is not there yet.
static func bus_index(bus: StringName, key: String) -> int:
	var at := AudioServer.get_bus_index(bus)
	if at >= 0: return at
	at = AudioServer.bus_count
	AudioServer.add_bus(at)
	AudioServer.set_bus_name(at, bus)
	AudioServer.set_bus_send(at, &"Master")
	_apply(at, percent_of(key))
	return at

## A player on bus `bus` (which the caller has made). Every sound player in the game is made here.
static func player_on(bus: StringName, name := "") -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	if name != "": voice.name = name
	voice.bus = bus
	return voice

## The volume kept under `key`, DEFAULT_PERCENT when none is kept (or the file cannot be read).
static func percent_of(key: String) -> int:
	var cfg := ConfigFile.new()
	if cfg.load(store_path) != OK: return DEFAULT_PERCENT
	return clampi(int(cfg.get_value(_SECTION, key, DEFAULT_PERCENT)), 0, 100)

## Sets the bus at `at` to `p` (0–100) at once; `keep` also writes it down under `key` for the next launch.
static func set_percent_on(at: int, key: String, p: int, keep := true) -> void:
	p = clampi(p, 0, 100)
	_apply(at, p)
	if not keep: return
	var cfg := ConfigFile.new()
	cfg.load(store_path)   # missing the first time: a new file
	cfg.set_value(_SECTION, key, p)
	var err := cfg.save(store_path)
	if err != OK: push_warning("SfxBus: could not keep the volume (%s)" % error_string(err))

static func _apply(at: int, p: int) -> void:
	AudioServer.set_bus_mute(at, p <= 0)
	AudioServer.set_bus_volume_db(at, gain_db(p))
