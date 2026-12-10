extends RefCounted
## The three minigame marks (C-224, SEN-C-222 ① and ⑤: the recipe row's icon, the A′ card's chip, the opening banner):
## Add in Order three dots joined, Heat Control a flame, Chop Rhythm a knife, white on the chip's primary disc.
## Drawn here until the art card brings them (SEN-C-222 §10); the minigames' visual numbers are cook_minigame_fx.json.
const SIZE := 96
const FX_PATH := "res://assets/farm/data/cook_minigame_fx.json"

static var _cache := {}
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

## The kind's mark on a primary disc (`chip`) or bare in white on clear (`chip` false), SIZE across.
static func game_icon(kind: String, chip := true) -> Texture2D:
	var key := "%s:%s" % [kind, chip]
	if _cache.has(key): return _cache[key]
	var img := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var ink := Color.WHITE
	var disc := color("ui_primary", Color("1F6F62"))
	for y in SIZE:
		for x in SIZE:
			var p := Vector2(x + 0.5, y + 0.5) / SIZE
			var a := _cover(kind, p)
			var d := p.distance_to(Vector2(0.5, 0.5))
			if chip:
				var base := clampf((0.5 - d) * SIZE, 0.0, 1.0)
				if base <= 0.0: continue
				img.set_pixel(x, y, Color(disc.lerp(ink, a), base))
			elif a > 0.0:
				img.set_pixel(x, y, Color(ink, a))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

## How much of the unit-square point `p` the kind's mark covers (0–1, a pixel's soft edge).
static func _cover(kind: String, p: Vector2) -> float:
	var edge := 1.0 / SIZE * 1.5
	match kind:
		"order":
			# three dots rising left to right, joined by a line
			var pts := [Vector2(0.3, 0.64), Vector2(0.5, 0.46), Vector2(0.7, 0.34)]
			var best := INF
			for q: Vector2 in pts: best = minf(best, p.distance_to(q) - 0.085)
			for i in 2: best = minf(best, _segment(p, pts[i], pts[i + 1]) - 0.03)
			return clampf(-best / edge, 0.0, 1.0)
		"heat":
			# a flame: a round bottom narrowing to a point at the top
			var c := Vector2(0.5, 0.6)
			var r := 0.2
			var d := p.distance_to(c) - r
			if p.y < c.y:
				var t := clampf((c.y - p.y) / 0.38, 0.0, 1.0)
				var half := r * (1.0 - t) * sqrt(1.0 - t * 0.2)
				d = minf(d, absf(p.x - c.x - 0.04 * t) - half) if t < 1.0 else d
			return clampf(-d / edge, 0.0, 1.0)
		"chop":
			# a knife: a blade from upper left to lower right, a darker handle at the end
			var a := Vector2(0.26, 0.3)
			var b := Vector2(0.62, 0.62)
			var blade := _segment(p, a, b) - 0.075
			var handle := _segment(p, b + Vector2(0.04, 0.04), Vector2(0.76, 0.76)) - 0.05
			return clampf(-minf(blade, handle) / edge, 0.0, 1.0)
	return 0.0

static func _segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)
