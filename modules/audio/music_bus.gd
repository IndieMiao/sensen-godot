class_name MusicBus
extends RefCounted
## SEN-C-814 (owner SEN-C-809, story card's 5th card): the `Music` audio bus the background music plays through, and its
## volume — Settings › General › `Music`, 0–100, 80 by default, kept on this phone next to `Sound` (SfxBus's file, its
## own key). It works as the SFX bus does (SfxBus's helpers): made on first use, sending to Master, the default 80 at
## 0 dB, 0 mutes it. The two buses are apart: the Sound slider never moves the music and Music never the sounds.
## Only Music (music.gd) plays on it, through player().

const NAME := &"Music"
const DEFAULT_PERCENT := SfxBus.DEFAULT_PERCENT
const _KEY := "music_percent"

## The bus's index, made (sending to Master, at the kept volume) when it is not there yet.
static func ensure() -> int:
	return SfxBus.bus_index(NAME, _KEY)

## A player on the Music bus (the bus made if needed).
static func player(name := "") -> AudioStreamPlayer:
	ensure()
	return SfxBus.player_on(NAME, name)

## The kept volume, DEFAULT_PERCENT when none is kept (or the file cannot be read).
static func percent() -> int:
	return SfxBus.percent_of(_KEY)

## Sets the bus to `p` (0–100) at once; `keep` also writes it down for the next launch.
static func set_percent(p: int, keep := true) -> void:
	SfxBus.set_percent_on(ensure(), _KEY, p, keep)
