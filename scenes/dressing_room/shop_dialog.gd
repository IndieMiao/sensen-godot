extends Control
## The dressing room's shop questions (SEN-C-508; SEN-C-502 scheme A, the owner's Q-816), in leave_confirm.gd's card:
## over a `scrim/modal` scrim, a 280 wide `surface/paper` card (radius 20, e2), 22 / 20 / 20 in, its object standing out
## over its top edge, an 18 ExtraBold question and full-width 44 buttons 8 apart. ✕ at the top right, a tap on the scrim
## or Android Back keep the player where they were (`stay`). M-04 in, M-05 out. No line of explanation.
##   A-3  buy one part      the part in a Ø96 white circle (its ✦ badge for an effect part), `Buy <name>?`, `✦ Effect`,
##                          the coins now → after, `Buy · <price>` with the coin
##   A-4  short of coins    the same with the button grey: `Need <n> more coins` (the counter's words); no balance line
##                          (V-1782: the button says it already)
##   A-7  Done, unbought    the hanger, `Buy and save?`, a row per part (its thumbnail, name, ✦, price), the coins now →
##                          after, `Buy & save · <total>`, and `Save without them`
##   A-8  leaving, unbought the hanger, `Save your new look?`, the rows and coins, `Buy & save · <total>`, `Discard` (danger)
## While its command is on the way the primary reads `• • •` and nothing on the card takes a tap.

signal primary
signal secondary
signal stay

const WIDTH := 280.0
const PAD := Vector4(20, 22, 20, 20)   # left, top, right, bottom
const HERO := 72.0
const HERO_OVER := 62.0 - 6.0
const THUMB_HERO := 96.0
const THUMB_OVER := 58.0
const ROW_H := 44.0
const ROW_THUMB := 30.0
const BUSY_TEXT := "• • •"
const HERO_ART := preload("res://assets/ui/v3/hero/hero_dressing.png")
const PartsPanel = preload("res://scenes/dressing_room/parts_panel.gd")

var scrim: ColorRect
var card: PanelContainer
var title_label: Label
var effect_tag: Control
var rows_box: VBoxContainer
var balance: HBoxContainer
var balance_label: Label
var primary_button: Button
var secondary_button: Button
var close_button: Button
var hero: Control
var hero_thumb: TextureRect
var closing := false
var busy := false
var _primary_text := ""
var _primary_row: HBoxContainer
var _primary_label: Label
var _primary_coin := false
var _hero_size := HERO
var _hero_over := HERO_OVER

## `spec`: title, thumb (true: the part's circle as the object, false: the hanger), effect, rows [{name, price, effect,
## part}], balance [from, to] or [], primary, primary_coin, secondary, secondary_danger.
func _init(spec: Dictionary) -> void:
	name = "ShopDialog"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim = ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = UiTokens.COLOR_SCRIM_MODAL
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(_on_scrim_input)
	add_child(scrim)
	card = PanelContainer.new()
	card.name = "Card"
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := StyleBoxFlat.new()
	box.bg_color = UiTokens.COLOR_SURFACE_PAPER
	box.set_corner_radius_all(UiTokens.RADIUS_XL)
	box.shadow_color = UiTokens.ELEVATION_E2_COLOR
	box.shadow_size = 16
	box.shadow_offset = Vector2(0, 8)
	box.content_margin_left = PAD.x
	box.content_margin_right = PAD.z
	box.content_margin_bottom = PAD.w
	box.anti_aliasing = true
	var with_thumb: bool = spec.get("thumb", false)
	_hero_size = THUMB_HERO if with_thumb else HERO
	_hero_over = THUMB_OVER if with_thumb else HERO_OVER
	# The part's circle stands taller over the card than the hanger: the title keeps clear of it.
	box.content_margin_top = PAD.y + (_hero_size - _hero_over - 6.0 if with_thumb else 0.0)
	card.add_theme_stylebox_override(&"panel", box)
	card.anchor_left = 0.5
	card.anchor_right = 0.5
	card.anchor_top = 0.5 - 0.04
	card.anchor_bottom = 0.5 - 0.04
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.custom_minimum_size.x = WIDTH
	add_child(card)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override(&"separation", UiTokens.SPACE_S4)
	card.add_child(col)
	title_label = UiKit.label(str(spec.get("title", "")), UiTokens.STYLE_TYPE_HEADLINE)
	title_label.name = "Title"
	title_label.add_theme_font_size_override(&"font_size", 18)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.custom_minimum_size = Vector2(WIDTH - PAD.x - PAD.z, 30.0)
	col.add_child(title_label)
	if spec.get("effect", false):
		effect_tag = effect_pill()
		effect_tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(effect_tag)
	rows_box = VBoxContainer.new()
	rows_box.name = "Rows"
	rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows_box.add_theme_constant_override(&"separation", UiTokens.SPACE_S3)
	col.add_child(rows_box)
	for row in spec.get("rows", []): rows_box.add_child(_row(row))
	rows_box.visible = rows_box.get_child_count() > 0
	balance = HBoxContainer.new()
	balance.name = "Balance"
	balance.alignment = BoxContainer.ALIGNMENT_CENTER
	balance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	balance.add_theme_constant_override(&"separation", UiTokens.SPACE_S3)
	balance.add_child(UiKit.icon(UiArt.COIN, 18.0))
	balance_label = UiKit.label("", UiTokens.STYLE_C14_XB, UiTokens.COLOR_TEXT_PRIMARY)
	balance_label.name = "Coins"
	balance.add_child(balance_label)
	col.add_child(balance)
	set_balance(spec.get("balance", []))
	var gap := Control.new()
	gap.custom_minimum_size.y = UiTokens.SPACE_S1
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(gap)
	_primary_text = str(spec.get("primary", ""))
	_primary_coin = spec.get("primary_coin", false)
	primary_button = _button(_primary_text, UiTokens.BUTTON_CMD_PRIMARY)
	primary_button.name = "Primary"
	# `Buy · 650` and the coin after it, centred together (a Button's own icon sits at its edge, in the theme's ink).
	_primary_row = HBoxContainer.new()
	_primary_row.name = "Label"
	_primary_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_primary_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_primary_row.add_theme_constant_override(&"separation", UiTokens.SPACE_S3)
	_primary_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_primary_label = UiKit.label("", UiTokens.STYLE_TYPE_BUTTON_ON_ACTION, Color.WHITE)
	_primary_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_primary_row.add_child(_primary_label)
	var coin := UiKit.icon(UiArt.COIN, 18.0)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_primary_row.add_child(coin)
	primary_button.add_child(_primary_row)
	primary_button.pressed.connect(func(): if not closing and not busy and not primary_button.disabled: primary.emit())
	col.add_child(primary_button)
	_show_primary()
	var second := str(spec.get("secondary", ""))
	if not second.is_empty():
		secondary_button = _button(second, UiTokens.BUTTON_CMD_SECONDARY)
		secondary_button.name = "Secondary"
		if spec.get("secondary_danger", false):
			for slot in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color", &"font_focus_color"]:
				secondary_button.add_theme_color_override(slot, UiTokens.COLOR_ACTION_DANGER)
		secondary_button.pressed.connect(func(): if not closing and not busy: secondary.emit())
		col.add_child(secondary_button)
	if with_thumb:
		hero = _ThumbHero.new(spec.get("effect", false))
		hero_thumb = (hero as _ThumbHero).thumb
	else:
		hero = UiKit.icon(HERO_ART, HERO)
	hero.name = "Hero"
	hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(hero)
	close_button = UiModalPanel._Close.new()
	close_button.name = "Close"
	close_button.pressed.connect(func(): if not closing and not busy: stay.emit())
	card.add_child(close_button)
	card.sort_children.connect(_place_parts)

## `✦ Effect`: a small gold-tint pill (SEN-C-502 c), in the bar and on the card.
static func effect_pill() -> PanelContainer:
	var pill := PanelContainer.new()
	pill.name = "EffectTag"
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override(&"panel", UiStyleBox.make(Color(UiTokens.COLOR_GOLD, 0.35), 9.0)
		.with_margins(7.0, 1.0, 8.0, 1.0))
	var label := UiKit.label("✦ " + L10n.text("Effect"), UiTokens.STYLE_C11_XB, UiTokens.COLOR_GOLD_INK)
	label.name = "Text"
	pill.add_child(label)
	return pill

func set_thumb(texture: Texture2D) -> void:
	if hero_thumb != null and texture != null: hero_thumb.texture = texture

## The coins now → after; [] hides the line.
func set_balance(from_to: Array) -> void:
	balance.visible = from_to.size() == 2
	if balance.visible: balance_label.text = "%d  →  %d" % [int(from_to[0]), int(from_to[1])]

## A-4: short by `need` coins: the primary grey with `Need <n> more coins`, no balance line.
func set_short(need: int) -> void:
	_primary_text = L10n.format_text("Need %d more coins", need)
	_primary_coin = false
	primary_button.disabled = true
	balance.visible = false
	_show_primary()

func is_short() -> bool:
	return primary_button.disabled and not busy

## The command is on its way: `• • •`, nothing takes a tap; back to its words when it has answered.
func set_busy(v: bool) -> void:
	busy = v
	if v: primary_button.disabled = true
	elif not _primary_text.begins_with("Need"): primary_button.disabled = false
	if secondary_button != null: secondary_button.disabled = v
	close_button.disabled = v
	_show_primary()

func _show_primary() -> void:
	var with_coin := _primary_coin and not busy
	primary_button.text = "" if with_coin else (BUSY_TEXT if busy else _primary_text)
	_primary_row.visible = with_coin
	_primary_label.text = _primary_text
	# Grey (`Need N more coins`): no green outline round the grey words.
	if primary_button.disabled and not busy: primary_button.add_theme_constant_override(&"outline_size", 0)
	else: primary_button.remove_theme_constant_override(&"outline_size")

## What the primary says (its own text, or the words beside the coin).
func primary_text() -> String:
	return _primary_label.text if _primary_row.visible else primary_button.text

func _button(text: String, variation: StringName) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = variation
	b.custom_minimum_size = Vector2(0, UiTokens.SIZE_TOUCH_MIN)
	UiMotion.press_feedback(b)
	return b

## A part's row: a white 44 high card (radius 12): its thumbnail in a Ø30 circle, name, ✦, and its price at the right
## (none for a part not on sale: Buy & save leaves it off).
func _row(row: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.name = "Row"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size.y = ROW_H
	panel.add_theme_stylebox_override(&"panel", UiStyleBox.make(Color.WHITE, 12.0).with_margins(8.0, 4.0, 12.0, 4.0))
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override(&"separation", UiTokens.SPACE_S4)
	panel.add_child(h)
	var thumb := _Circle.new(ROW_THUMB)
	thumb.name = "Thumb"
	thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(thumb)
	panel.set_meta(&"thumb", thumb)
	panel.set_meta(&"part", str(row.get("part", "")))
	var name_label := UiKit.label(str(row.get("name", "")), UiTokens.STYLE_C13_XB, UiTokens.COLOR_TEXT_PRIMARY)
	name_label.name = "Name"
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(name_label)
	if row.get("effect", false):
		var star := UiKit.label("✦", UiTokens.STYLE_C12_XB, UiTokens.COLOR_GOLD_DEEP)
		star.name = "Effect"
		star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(star)
	var price := int(row.get("price", 0))
	if price > 0:
		var coin := UiKit.icon(UiArt.COIN, 14.0)
		coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(coin)
		var p := UiKit.label(str(price), UiTokens.STYLE_C13_XB, UiTokens.COLOR_GOLD_INK if row.get("effect", false) else UiTokens.COLOR_TEXT_PRIMARY)
		p.name = "Price"
		p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(p)
	return panel

## Puts a part's thumbnail into its row once rendered.
func set_row_thumb(part: String, texture: Texture2D) -> void:
	for r in rows_box.get_children():
		if str(r.get_meta(&"part", "")) == part and texture != null: (r.get_meta(&"thumb") as _Circle).texture = texture

func row_parts() -> Array:
	return rows_box.get_children().map(func(r): return str(r.get_meta(&"part", "")))

## The object and ✕ sit on the card, outside its column (PanelContainer lays every child out; put them back).
func _place_parts() -> void:
	hero.size = Vector2(_hero_size, _hero_size)
	hero.position = Vector2((card.size.x - _hero_size) * 0.5, -_hero_over)
	var hit := UiTokens.SIZE_TOUCH_MIN
	close_button.size = Vector2(hit, hit)
	close_button.position = Vector2(card.size.x - 12.0 - 7.0 - hit * 0.5, 12.0 + 7.0 - hit * 0.5)

## M-04. Call once it is in the tree.
func open() -> void:
	UiMotion.panel_in(card, scrim)

## M-05, then frees itself; touches go through at once.
func close() -> void:
	if closing: return
	closing = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for b in [primary_button, secondary_button, close_button]:
		if b != null: (b as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not is_inside_tree():
		queue_free()
		return
	UiMotion.panel_out(card, scrim, queue_free)

func _on_scrim_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not e.pressed:
		scrim.accept_event()
		if not closing and not busy: stay.emit()

## A round thumbnail: the cells' #ECEBE5 circle with the part's render in it.
class _Circle extends Control:
	var texture: Texture2D: set = set_texture
	var side := 30.0
	var fill := PartsPanel.SLOT_TINT

	func _init(side_: float) -> void:
		side = side_
		custom_minimum_size = Vector2(side, side)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_texture(v: Texture2D) -> void:
		texture = v
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, side * 0.5, fill, true, -1.0, true)
		if texture != null:
			var t := side * 0.74
			draw_texture_rect(texture, Rect2(c - Vector2.ONE * t * 0.5, Vector2.ONE * t), false)

## A-3's object: the part in a Ø96 white circle with a soft shadow, the gold ✦ badge for an effect part.
class _ThumbHero extends Control:
	var thumb: TextureRect
	var effect := false

	func _init(effect_: bool) -> void:
		effect = effect_
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb = TextureRect.new()
		thumb.name = "Thumb"
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(thumb)
		resized.connect(func():
			var t := size.x * 0.72
			thumb.size = Vector2(t, t)
			thumb.position = (size - thumb.size) * 0.5)

	func _draw() -> void:
		var c := size * 0.5
		var r := size.x * 0.5
		draw_circle(c + Vector2(0, 3), r, Color(0, 0, 0, 0.10), true, -1.0, true)
		draw_circle(c, r, Color.WHITE, true, -1.0, true)
		if effect:
			draw_arc(c, r - 2.0, 0.0, TAU, 64, PartsPanel.GOLD, 2.0, true)
			var bc := Vector2(size.x - 14.0, 14.0)
			draw_circle(bc, 12.0, Color.WHITE, true, -1.0, true)
			draw_circle(bc, 10.5, PartsPanel.GOLD, true, -1.0, true)
			var k := 7.0 * 0.32
			draw_colored_polygon(PackedVector2Array([bc + Vector2(0, -7), bc + Vector2(k, -k), bc + Vector2(7, 0), bc + Vector2(k, k),
				bc + Vector2(0, 7), bc + Vector2(-k, k), bc + Vector2(-7, 0), bc + Vector2(-k, -k)]), Color.WHITE)
