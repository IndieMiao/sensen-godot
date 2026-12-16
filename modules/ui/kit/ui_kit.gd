class_name UiKit
## Shared helpers for the P0 UI kit (SGODOT-211). Kit code reads UiTokens and the theme variations of
## assets/ui/gensen_theme.tres only: no Color literals, no numeric font sizes (tests/ui_kit guards this).

static var _theme: Theme
static var _fonts := {}

static func theme() -> Theme:
	if _theme == null: _theme = load(UiTokens.THEME_PATH)
	return _theme

## weight: &"regular" (400), &"bold" (700) or &"extrabold" (800).
static func font(weight: StringName = &"regular") -> Font:
	if not _fonts.has(weight):
		var path := {&"regular": UiTokens.FONT_REGULAR_PATH, &"bold": UiTokens.FONT_BOLD_PATH,
			&"extrabold": UiTokens.FONT_EXTRABOLD_PATH}[weight] as String
		_fonts[weight] = load(path)
	return _fonts[weight]

## Bold Italic (Nunito has no italic face): the bold token's own font file and weight, slanted — the Bite Board
## keeper's line and the Postcards' Kindred lines. Not a FontVariation over the bold FontVariation: nested, the inner
## wght is lost and the line rendered thinner than Regular (不知火舞 on 284).
const ITALIC_SKEW := 0.2
static var _bold_italic: FontVariation
static func bold_italic() -> FontVariation:
	# 中文 has no italic: a Bold Italic line (the Bite Board keeper's, a Kindred line) is upright Bold there — the bold
	# weight, which draws Chinese through Noto Sans SC (Localization.set_cjk_fonts); 不知火舞 385 bd107de1, 0.2.23
	if TranslationServer.get_locale() == "zh_CN": return font(&"bold") as FontVariation
	if _bold_italic == null:
		var bold := font(&"bold") as FontVariation
		_bold_italic = FontVariation.new()
		_bold_italic.base_font = bold.base_font
		_bold_italic.variation_opentype = bold.variation_opentype.duplicate()
		# the slant is the x axis' y (Godot's FontVariation docs: Transform2D(1.0, slant, 0.0, 1.0, 0.0, 0.0)); the y axis'
		# x, where it was, shears each glyph upright and showed no slant at all
		_bold_italic.variation_transform = Transform2D(Vector2(1, ITALIC_SKEW), Vector2(0, 1), Vector2.ZERO)
	return _bold_italic

## A Label using one of the UiTokens.STYLE_* variations; colour defaults to the text token.
static func label(text: String, style: StringName, color := UiTokens.COLOR_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = style
	if color != UiTokens.COLOR_TEXT: l.add_theme_color_override(&"font_color", color)
	return l

## A line's height in `font` at `size` as a Label draws it. Under 中文 the lines have Chinese in them, drawn by the
## fallback (Noto Sans SC behind Nunito, Localization.set_cjk_fonts), and stand a pixel or so over Font.get_height(),
## which knows the font alone (SGODOT-468): the tallest ascent and descent of the font and its fallbacks. English:
## get_height() — GameUi's font keeps its Chinese fallback in English too, never drawn there.
static func line_height(f: Font, size: int) -> float:
	if not TranslationServer.get_locale().begins_with("zh"): return f.get_height(size)
	var up := f.get_ascent(size)
	var down := f.get_descent(size)
	for fallback in f.fallbacks:
		up = maxf(up, fallback.get_ascent(size))
		down = maxf(down, fallback.get_descent(size))
	return up + down

## Interactive controls keep a 44 px hit area even when the drawn box is smaller (UiStyleBox.inset).
static func ensure_hit_area(c: Control, min_side: float = UiTokens.SIZE_TOUCH) -> void:
	c.custom_minimum_size = Vector2(maxf(c.custom_minimum_size.x, min_side), maxf(c.custom_minimum_size.y, min_side))

static func icon(texture: Texture2D, side: float) -> TextureRect:
	var r := TextureRect.new()
	r.texture = texture
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(side, side)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r

## Two lines break at a " · " (不知火舞 on #188, q(103)): a text wider than `width` goes to the next line after the last
## " · " that still leaves the first line inside it, the dot dropped — `Pond Catch` / `Pond Crucian 1/2`,
## `Catch 2 Pond Crucian` / `Fern Pond`. A text that fits, has no " · " or no first part that fits stays as it is
## (the label still wraps by words), and so does one that sets its own lines (a "\n": the away creel's three). Toasts
## (Error toasts all, 不知火舞 11-02) and Today's rows use it, each with its own label's font.
static func break_at_dot(text: String, font: Font, font_size: int, width: float) -> String:
	if font == null or width <= 0.0 or not text.contains(" · ") or text.contains("\n"): return text
	var fits := func(t: String) -> bool: return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width
	if fits.call(text): return text
	var parts := text.split(" · ")
	for i in range(parts.size() - 1, 0, -1):
		var first := " · ".join(parts.slice(0, i))
		if fits.call(first): return first + "\n" + " · ".join(parts.slice(i))
	return text

## Colour with the alpha of an opacity token, e.g. UiKit.alpha(UiTokens.COLOR_SURFACE, UiTokens.OPACITY_SHEET_SURFACE).
static func alpha(color: Color, opacity: float) -> Color:
	return Color(color, opacity)

## Duration token (ms) in seconds, for Tweens and timers.
static func secs(ms: float) -> float:
	return ms / 1000.0

## One press = one action. Touch is emulated as a left mouse button (project default), so reacting to
## both InputEventScreenTouch and InputEventMouseButton would fire toggles and commands twice.
## SEN-C-871: here, not only on P0Ui, so a page that only needs this does not load P0Ui (5000 lines and the ~250 P0
## scripts, scenes and pictures it preloads): the dynamic farm's profile reached it through Settings, the sign-out card
## and the chat pages, and its first open stood 4.4–5.1 s on a vivo S10 once nothing else had loaded P0Ui before it.
static func is_tap(e: InputEvent) -> bool:
	return e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT
