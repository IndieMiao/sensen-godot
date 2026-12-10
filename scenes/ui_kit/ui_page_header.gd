class_name UiPageHeader
extends HBoxContainer
## PageHeader (Figma 14 · Gensen Refactor/PageHeader 1236:107871, E-12): the header of a full-screen Settings sub-page —
## the 44 round back of ProfileTopBar (LOCK-22: the same geometry) and the title, ExtraBold 18, 12 apart, 48 high.
## `paper` (UI v3 page type, C-85 ③ / README §2.2; the dynamic farm's Settings, C-677): the v3 profile's top bar instead
## — a white Ø40 disc with the e1 shadow (the README's glass back on a light page) and its ‹ in the text ink, in a 44
## hit area, then the name tag (UiTagPill) 8 after it; 44 high. `title` still reads and sets the words.
## Emits back_pressed.

signal back_pressed

const _GAP := 12
const _H := 48.0
const _TITLE_SIZE := 18   # ExtraBold 18: Row Title XB15 three steps up (no 18 style exported yet)
## paper: the white disc's diameter, inside the 44 hit area.
const PAPER_DISC := 40.0

var title := "": set = set_title
var paper := false

var _title: Label
var _tag: UiTagPill

func _init(title_ := "", paper_ := false) -> void:
	paper = paper_
	if paper:
		add_theme_constant_override(&"separation", UiTokens.SPACE_S4)
		custom_minimum_size.y = UiTokens.SIZE_TOUCH_MIN
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var back := UiGlassButton.new(null, UiGlassButton.Glyph.BACK)
		back.name = "Back"
		back.tooltip_text = "Back"
		back.ink = UiTokens.COLOR_TEXT
		var inset := (UiTokens.SIZE_TOUCH_MIN - PAPER_DISC) * 0.5
		var disc := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, PAPER_DISC * 0.5).with_inset(inset, inset, inset, inset)
		disc.shadow_color = UiTokens.ELEVATION_E1_COLOR
		disc.shadow_size = UiTokens.ELEVATION_E1_BLUR
		disc.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
		var down := disc.duplicate() as UiStyleBox
		down.bg_color = UiTokens.COLOR_SURFACE_SUNKEN
		for st in [&"normal", &"hover", &"focus", &"disabled"]: back.add_theme_stylebox_override(st, disc)
		for st in [&"pressed", &"hover_pressed"]: back.add_theme_stylebox_override(st, down)
		back.pressed.connect(func(): back_pressed.emit())
		add_child(back)
		_tag = UiTagPill.new()
		_tag.name = "Title"
		_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(_tag)
		title = title_
		return
	add_theme_constant_override(&"separation", _GAP)
	custom_minimum_size.y = _H
	var back := UiProfileTopBar._Round.new(UiProfileTopBar._Round.Glyph.BACK)
	back.name = "Back"
	back.pressed.connect(func(): back_pressed.emit())
	add_child(back)
	_title = UiKit.label("", UiTokens.STYLE_ROW_TITLE_XB15)
	_title.add_theme_font_size_override(&"font_size", _TITLE_SIZE)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_title)
	title = title_

func set_title(v: String) -> void:
	title = v
	if _title != null: _title.text = v
	if _tag != null: _tag.text = v
