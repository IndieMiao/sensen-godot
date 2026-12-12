extends RefCounted
## The three minigame marks (C-224, SEN-C-222 ① and ⑤: the recipe row's icon, the A′ card's chip, the opening banner):
## Add in Order three dots joined, Heat Control a flame, Chop Rhythm a knife, light clay on the chip's primary disc.
## SEN-C-681: SEN-C-680's chips (res://assets/ui/v3/color/icon_cook_<kind>.png, 192 px, the disc `ui_primary` #1F6F62;
## V-2453) replace the marks drawn here; the minigames' visual numbers are cook_minigame_fx.json.
const KINDS := ["order", "heat", "chop"]
const FX_PATH := "res://assets/farm/data/cook_minigame_fx.json"

static var _fx := {}

## The minigame look numbers (SEN-C-222 cook_minigame_fx.json): shell, order, heat, chop, colors, sfx.
static func fx() -> Dictionary:
	if _fx.is_empty():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(FX_PATH))
		_fx = raw if raw is Dictionary else {}
	return _fx

## C-692: the sound for one of the minigames' moments (cook_minigame_fx.json `sfx`: `flare` → `sfx_cook_whoosh`), the
## name Sfx plays (tools/audio/play_sfx.py made each one); "" for a moment with none.
static func sound(key: String) -> String:
	return str(fx().get("sfx", {}).get(key, ""))

static func color(key: String, fallback := Color.WHITE) -> Color:
	var hex = fx().get("colors", {}).get(key)
	return Color(str(hex)) if hex is String else fallback

## The kind's mark on its primary disc (order / heat / chop), or null for an unknown kind.
static func game_icon(kind: String) -> Texture2D:
	return UiArt.color("cook_" + kind) if KINDS.has(kind) else null
