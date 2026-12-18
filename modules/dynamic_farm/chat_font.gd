extends RefCounted
## C-741: the one Chinese fallback for players' words in chat (private chat, C-525; the room channel's drawer, its chat
## bar and the bubbles over heads, C-530). Nunito has no Chinese and none of the full-width punctuation (，。？！：); the
## dynamic farm draws English, so UiKit's Nunito carries no fallback there (Localization.set_cjk_fonts is only for 中文),
## and a phone drew those characters with a system font it found (C-338) — on a system without them (the Sensen_P0
## emulator, U+FF1F) they were boxes (C-736#46). So a line holding a character Nunito lacks and the bundled Noto Sans SC
## has (Localization's CJK font, its weights' embolden) is drawn in Nunito with that face behind it; other lines keep
## Nunito alone (a fallback adds its height to every line, which would move the English layouts).

const L10n := preload("res://modules/ui/localization.gd")
const WEIGHTS := {&"regular": 400, &"bold": 700, &"extrabold": 800}
static var _with_cjk := {}

## Nunito at `weight` (UiKit.font's) with the bundled Chinese face behind it, for `text` holding a character Nunito
## lacks and that face has; null when Nunito alone draws it (or only the system's emoji are missing).
static func text_font(text: String, weight := &"bold") -> Font:
	var base := UiKit.font(weight)
	for i in text.length():
		var c := text.unicode_at(i)
		if c < 0x2E80 or base.has_char(c): continue
		if cjk(weight).has_char(c): return cjk(weight)
	return null

## C-888: whether the system draws the Chinese Nunito lacks. A phone does (C-338); iOS does not: Godot 4.7.2 found no
## system face for it there, and the iOS 18.6 simulator drew 测试C on the map's account chip and the profile as boxes
## (C-883#21). A test sets it to see either.
static var system_cjk := not OS.has_feature("ios")

## A player's name outside chat (the map's account chip, the profile's name): `text_font(text, weight)` where the system
## has no Chinese face (iOS), else null, so on a phone the name keeps the system's face it had (C-888).
static func name_font(text: String, weight := &"bold") -> Font:
	return null if system_cjk else text_font(text, weight)

## `c` (a Label showing a player's name, alone or in a line) set as `fit(c, text, weight)` where the system has no
## Chinese face (iOS); on a phone it is left as it is (C-888).
static func fit_name(c: Control, text: String, weight := &"extrabold") -> void:
	if not system_cjk: fit(c, text, weight)

## `text_font(text, weight)`, or Nunito at `weight` when that is null: for measuring or drawing text as it will look.
static func font_for(text: String, weight := &"bold") -> Font:
	var f := text_font(text, weight)
	return f if f != null else UiKit.font(weight)

## Nunito at `weight` with Noto Sans SC (emboldened as Localization does that weight) as its fallback.
static func cjk(weight := &"bold") -> FontVariation:
	if not _with_cjk.has(weight):
		var noto := FontVariation.new()
		noto.base_font = load(L10n.CJK_FONT)
		noto.variation_embolden = float(L10n.CJK_EMBOLDEN[WEIGHTS[weight]])
		var f := (UiKit.font(weight) as FontVariation).duplicate() as FontVariation
		f.fallbacks = [noto]
		_with_cjk[weight] = f
	return _with_cjk[weight]

## `c` (a Label or LineEdit) set to draw `text`: the Chinese fallback when it needs it; else a LineEdit keeps Nunito at
## `weight` set on it, and a Label goes back to its style's own font.
static func fit(c: Control, text: String, weight := &"bold") -> void:
	var f := text_font(text, weight)
	if f != null: c.add_theme_font_override(&"font", f)
	elif c is LineEdit: c.add_theme_font_override(&"font", UiKit.font(weight))
	else: c.remove_theme_font_override(&"font")
