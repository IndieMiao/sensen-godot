class_name UiBoardCard
extends VBoxContainer
## Board request row (SGODOT-224; Compact/Information row on BOARD-READY 1498:96193, BOARD-SHORT 1498:96574 and
## BOARD-DONE 1498:96382, E-11; the Stall Board uses the same row). It sits on the sheet: no card surface and no edge
## (amber only marks a gap, on the NeedTile). Top to bottom, 3 apart:
##   title    C12 ExtraBold ink; with `info` a › after it, and a tap on the line opens the request (BOARD-1)
##   status   C10 Bold secondary: Open / Tracked / Ready to deliver / Done
##   facts    C11 Bold secondary, one line each: "4 Fine fish · any kind", "3 crops · 6 each"; with `fact_icon` the first
##            line has it in front, 12 square, 4 apart (q(128): a place, `Lotus Tea House · Shanghai`)
##   Reward   C10 Bold secondary (70) + C11 ExtraBold ink, right-aligned (78), 152 wide
##   needs    UiNeedTile S in a wrap (gap 10 / 12), 4 above and below
##   command  one Compact/Command 152 wide: Deliver / Track, or unavailable with the gap (LOCK-10,
##            "Need 1 more Fine fish")
## Done (delivered while the drawer is open): status Done, the Reward line stays, no needs and no command; the coins
## float up from where the button was (UiFloatText, Coins tone, by the host — 不知火舞 on 224).
## C-186 (C-185 §3.6): with `status_tone` in the data ("open", "tracked", "ready", "done") the status is a tag — Open and
## Done grey, Tracked blue, Ready to deliver lime tint; without it the line is as before (P0's Stall Board).
## C-696 (owner SEN-Q-1099 / Q-1100 / Q-1108 / Q-1115, C-695 v7; only the dynamic farm's Request Board, `compact` true —
## P0's Stall Board keeps the layout above): top left the title › with the status tag on its line and the Reward line
## under it; top right the key (Compact/Command, 104 wide, 44 hit area), centred beside those two lines, 8 from them;
## under them the needs in UiNeedGrid's four equal columns. No fact lines (the counts are on the tiles). A Reward too
## long for its column (`330 coins · Bonus resets in 9h 12m`) breaks after its ` · `. An unavailable key keeps its verb
## in the grey look (`reason_beside`): the gap is not written (SEN-Q-1108), the amber tiles show it.

signal command_pressed
signal unavailable_pressed(reason: String)
signal info_pressed
signal need_pressed(item_id: String, tile: UiNeedTile)

const _GAP := 3
const _REWARD_LABEL_W := 70.0
const _REWARD_VALUE_W := 78.0
const _REWARD_GAP := 4
const _COMMAND_W := 152.0
const _NEEDS_PAD := 4
const _FACT_ICON := 12.0
const _FACT_ICON_GAP := 4
## C-696 compact layout: the key's width, its gap to the lines beside it, the needs' gap under them.
const _COMPACT_COMMAND_W := 104.0
const _COMPACT_KEY_GAP := 8
const _COMPACT_NEEDS_TOP := 4

var request_id := ""

var _title_line: HBoxContainer
var _title: Label
var _chevron: Label
var _status: Label
var _facts: VBoxContainer
var _reward_row: HBoxContainer
var _reward: Label
var _needs: MarginContainer
var _command: UiCommandButton
var _info := false
## C-696: the dynamic farm's compact layout (see above); false is P0's Stall Board row.
var compact := false
var _reward_text := ""

func _init(compact_ := false) -> void:
	compact = compact_
	add_theme_constant_override(&"separation", _GAP)
	_title_line = HBoxContainer.new()
	_title_line.add_theme_constant_override(&"separation", 4)
	_title_line.gui_input.connect(func(e: InputEvent): if _info and UiShopRow._released(e): info_pressed.emit())
	add_child(_title_line)
	_title = UiKit.label("", UiTokens.STYLE_C12_XB)
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_line.add_child(_title)
	_chevron = UiKit.label("›", UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	_chevron.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_line.add_child(_chevron)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_line.add_child(fill)
	_status = UiKit.label("", UiTokens.STYLE_C10_B, UiTokens.COLOR_SECONDARY)
	add_child(_status)
	_facts = VBoxContainer.new()
	_facts.add_theme_constant_override(&"separation", _GAP)
	_facts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_facts)
	_reward_row = HBoxContainer.new()
	_reward_row.add_theme_constant_override(&"separation", _REWARD_GAP)
	_reward_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var reward_label := UiKit.label("Reward", UiTokens.STYLE_C10_B, UiTokens.COLOR_SECONDARY)
	reward_label.custom_minimum_size.x = _REWARD_LABEL_W
	reward_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reward_row.add_child(reward_label)
	_reward = UiKit.label("", UiTokens.STYLE_C11_XB)
	_reward.custom_minimum_size.x = _REWARD_VALUE_W
	_reward.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reward.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reward_row.add_child(_reward)
	add_child(_reward_row)
	_needs = MarginContainer.new()
	_needs.add_theme_constant_override(&"margin_top", _COMPACT_NEEDS_TOP if compact else _NEEDS_PAD)
	_needs.add_theme_constant_override(&"margin_bottom", 0 if compact else _NEEDS_PAD)
	add_child(_needs)
	_command = UiCommandButton.new("", UiCommandButton.Kind.PRIMARY, true)
	_command.sends = true   # Deliver / Track (§10.7.1 Offline)
	_command.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_command.activated.connect(func(): command_pressed.emit())
	_command.unavailable_pressed.connect(func(r: String): unavailable_pressed.emit(r))
	add_child(_command)
	if compact: _compact_layout()

## C-696: the title line (with the status tag) and the Reward line on the left, the key on the right; then the needs.
func _compact_layout() -> void:
	add_theme_constant_override(&"separation", 0)
	var top := HBoxContainer.new()
	top.name = "Top"
	top.add_theme_constant_override(&"separation", _COMPACT_KEY_GAP)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left := VBoxContainer.new()
	left.name = "Lines"
	left.add_theme_constant_override(&"separation", _GAP)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in [_title_line, _status, _facts, _reward_row, _command]: remove_child(c)
	# The tag follows the title › on its line (8 after the chevron), the rest of the line stays tappable.
	_title_line.add_child(_status)
	_title_line.move_child(_status, 2)
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_line.add_theme_constant_override(&"separation", 4)
	left.add_child(_title_line)
	left.add_child(_reward_row)
	_reward.autowrap_mode = TextServer.AUTOWRAP_OFF
	_reward.size_flags_horizontal = Control.SIZE_FILL
	_reward.clip_text = true   # its width is set by _fit_reward, never wider than its room (the row must not grow)
	(_reward_row.get_child(0) as Control).size_flags_vertical = Control.SIZE_SHRINK_BEGIN   # `Reward` beside the value's first line
	_reward.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_reward_row.resized.connect(_fit_reward)
	top.add_child(left)
	_command.size_flags_horizontal = Control.SIZE_SHRINK_END
	_command.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_command.reason_beside = true
	top.add_child(_command)
	add_child(top)
	move_child(top, 0)
	_facts.visible = false
	add_child(_facts)   # kept (show_request fills it) but never shown in this layout
	_facts.visible = false

## C-696: a Reward wider than its room breaks after its ` · ` (the dot kept at the end of the first line); the value is as
## wide as its longest line (at least 78, right-aligned), never wider than the room left of the key.
func _fit_reward() -> void:
	if not compact or _reward_text == "": return
	var room := _reward_row.size.x - _REWARD_LABEL_W - _REWARD_GAP
	var font := _reward.get_theme_font(&"font")
	var fs := _reward.get_theme_font_size(&"font_size")
	if font == null: return
	var text := _reward_text
	var wide := func(t: String) -> float:
		var w := 0.0
		for line in t.split("\n"): w = maxf(w, ceilf(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x))
		return w
	if room > 0.0 and text.contains(" · ") and wide.call(text) > room: text = text.replace(" · ", " ·\n")
	# Before the row has its width the value stays 78 (it must not size the row); then its longest line, inside the room.
	var w: float = _REWARD_VALUE_W if room <= 0.0 else minf(maxf(_REWARD_VALUE_W, wide.call(text)), maxf(_REWARD_VALUE_W, room))
	if _reward.text != text: _reward.text = text
	if not is_equal_approx(_reward.custom_minimum_size.x, w): _reward.custom_minimum_size.x = w

## Draw one request. `d`: {id, title, info (bool), status, facts (Array[String]), fact_icon (Texture2D, optional),
## reward ("36 coins"), needs
## (Array of {id, name, have, need, icon}), command (label, "" for none), reason (the gap; "" when it can go),
## done (bool: delivered — status Done, no needs, no command)}.
func show_request(d: Dictionary) -> void:
	request_id = str(d.get("id", ""))
	_info = bool(d.get("info", false))
	_title.text = str(d.get("title", ""))
	_chevron.visible = _info
	_title_line.mouse_filter = Control.MOUSE_FILTER_STOP if _info else Control.MOUSE_FILTER_IGNORE
	_status.text = str(d.get("status", ""))
	_tag_status(str(d.get("status_tone", "")))
	for c in _facts.get_children():
		_facts.remove_child(c)
		c.free()   # out of the tree and nothing points at it: no orphan left until the next frame
	for f in d.get("facts", []):
		if str(f) == "": continue
		var line := UiKit.label(str(f), UiTokens.STYLE_C11_B, UiTokens.COLOR_SECONDARY)
		if _facts.get_child_count() == 0 and d.get("fact_icon", null) is Texture2D:
			var row := HBoxContainer.new()
			row.add_theme_constant_override(&"separation", _FACT_ICON_GAP)
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var icon := TextureRect.new()
			icon.name = "FactIcon"
			icon.texture = d.fact_icon
			icon.custom_minimum_size = Vector2(_FACT_ICON, _FACT_ICON)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			icon.modulate = UiTokens.COLOR_SECONDARY
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(icon)
			row.add_child(line)
			_facts.add_child(row)
		else: _facts.add_child(line)
	_facts.visible = _facts.get_child_count() > 0 and not compact
	_reward_text = str(d.get("reward", ""))
	_reward.text = _reward_text
	_reward_row.visible = _reward.text != ""
	_fit_reward()
	var done := bool(d.get("done", false))
	for c in _needs.get_children():
		_needs.remove_child(c)
		c.free()
	var tiles: Array = []
	if not done:
		for n in d.get("needs", []):
			var tile := UiNeedTile.new(str(n.get("name", "")), int(n.get("have", 0)), int(n.get("need", 1)), UiNeedTile.Size.S, n.get("icon", null))
			var id := str(n.get("id", ""))
			tile.pressed.connect(func(): need_pressed.emit(id, tile))
			tiles.append(tile)
	if not tiles.is_empty(): _needs.add_child(UiNeedGrid.new(tiles) if compact else UiNeedTile.group(tiles))
	_needs.visible = not tiles.is_empty()
	var label := str(d.get("command", ""))
	_command.visible = not done and label != ""
	_command.label = label
	_command.reason = str(d.get("reason", ""))
	_command.min_width = _COMPACT_COMMAND_W if compact else _COMMAND_W   # kept through PENDING and Offline; a longer gap grows it

func command_button() -> UiCommandButton: return _command
func status_label() -> Label: return _status

const _TAG_COLORS := {"open": [UiTokens.COLOR_SURFACE_SUNKEN, UiTokens.COLOR_TEXT_SECONDARY],
	"done": [UiTokens.COLOR_SURFACE_SUNKEN, UiTokens.COLOR_TEXT_SECONDARY],
	"tracked": [UiTokens.COLOR_ROLE_TACKLE_TINT, UiTokens.COLOR_ROLE_TACKLE],
	"ready": [UiTokens.COLOR_PRIMARY_TINT, UiTokens.COLOR_PRIMARY_INK]}

## The status as a pill tag (C-185 §3.6), or the plain secondary line when `tone` is none of the four.
func _tag_status(tone: String) -> void:
	if not _TAG_COLORS.has(tone):
		_status.remove_theme_stylebox_override(&"normal")
		_status.add_theme_color_override(&"font_color", UiTokens.COLOR_SECONDARY)
		_status.size_flags_horizontal = Control.SIZE_FILL
		return
	var c: Array = _TAG_COLORS[tone]
	_status.add_theme_stylebox_override(&"normal", UiStyleBox.make(c[0], UiTokens.RADIUS_PILL).with_margins(8, 1, 8, 2))
	_status.add_theme_color_override(&"font_color", c[1])
	_status.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

## A page fact above the rows (BOARD-READY `Requests today  4/6`): C11 Bold secondary label, C12 ExtraBold value
## right-aligned, 25 high.
static func fact_row(label: String, value: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 25
	row.add_theme_constant_override(&"separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := UiKit.label(label, UiTokens.STYLE_C11_B, UiTokens.COLOR_SECONDARY)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var v := UiKit.label(value, UiTokens.STYLE_C12_XB)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(v)
	return row
func need_tiles() -> Array: return _needs.find_children("*", "UiNeedTile", true, false)
