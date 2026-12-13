extends RefCounted
## The cards of the pizza shift (C-439; SEN-C-435 v2): the customer's speech (SEN-C-480: the order said at the counter, a
## change of mind, the verdict) and the ticket's words in place of the order card, the result card (S07, R-1…R-5), the
## shift's summary (SEN-C-479), the delivery failure card (S08), a refusal's one line with OK (§7.4), the "continue this
## order" card (S09b, §8.3) and the small yes / no card (Start over, Let customer go, Clear this step, Close the shop). UI
## v3 tokens; copy is PM's C-45 final (C-439#15 / #16; C-479#11; SEN-C-480's words SEN-Q-790). Every number shown comes
## from the save or the rules; nothing shows the order's answer (no picture of it, no list of its parts, GEN-002 /
## GEN-008).

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Talk = preload("res://modules/dynamic_farm/pizza_talk.gd")
const Art = preload("res://scenes/dynamic_farm/pizza_art.gd")
const Parts = preload("res://scenes/dynamic_farm/pizza_parts.gd")

## Player-visible lines (PM's C-45 final, C-439#15 / #16; the shift's summary C-479#11; Okay! and What? SEN-C-480, as in
## the reference's 好的 / 什么？).
const LINES := {
	"order_tag": "ORDER %s", "tip": "Tip +%d",
	"shift_done": "Shift done", "no": "#%d", "let_go_row": "Let go", "left_row": "Left",
	"fail": "Couldn't deliver the order.", "retry": "Retry", "later": "Later", "ok": "OK",
	"continue": "Continue", "let_go": "Let customer go", "left_shop": "Customer left",
	"okay": "Okay!", "what": "What?",
	# SEN-C-753 (C-748 final §13; the author's draft for PM's C-45 final): the clue key, XP, the level, the recipe book.
	"clue": "Clue?", "xp": "+%d XP", "level": "Pizza Lv %d", "level_up": "Level up! Pizza Lv %d", "new_item": "New: %s",
	"new_recipe": "New recipe: %s", "new_recipes": "%d new recipes to find", "new_recipe_one": "1 new recipe to find",
	"book": "Recipes", "close": "Close", "recipes": "Recipes", "ingredients": "Ingredients", "to_find": "%d more to find",
	"tried": "Tried %s: %d right", "lv": "Lv %d",
	"wrong": {"where": "placement", "layer": "cheese side", "count": "amount"},
	"where": {"even": "Every slice", "inner": "Inner ring", "outer": "Outer ring", "cover": "Whole face",
		# SEN-C-781 (the author's draft for PM's C-45 final)
		"center": "Right in the middle", "pile": "A pile in the middle", "slices": "One per slice", "stripes": "Straight strips",
		"zigzag": "Zigzags through the middle", "ring": "All round the crust"},
	"layer": {"under": "under the cheese", "over": "on the cheese", "after": "after the oven"},
	"gesture": {"spread": "rub it on", "line": "drag to draw"},
	"hidden": "Hidden", "hidden_to_find": "%d hidden to find", "looks": "Shop looks", "look_at": "%d recipes",
	"look_hidden": "%d hidden recipes", "new_look": "New for the shop: %s", "found": "%d / %d found",
	"looks_names": {"neon_sign": "Neon sign", "patio": "Patio seats", "stone_oven": "Stone oven", "menu_board": "Menu board",
		"critic_award": "Critic's award"},
}
const TIER_COLORS := {"perfect": Color("F0C33C"), "great": Color("94C242"), "okay": Color("E3B341"), "bad": Color("D98A78")}

## The order slip: the paper card with its warm foot.
class Slip extends PanelContainer:
	func _init() -> void:
		var b := Art.paper()
		b.set_content_margin_all(14)
		add_theme_stylebox_override(&"panel", b)
		mouse_filter = Control.MOUSE_FILTER_STOP

## The slanted ORDER tag over a card's top left corner.
class Tag extends Control:
	var text := ""
	func _init(text_: String) -> void:
		text = text_
		name = "OrderTag"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var f := UiKit.font(&"extrabold")
		size = Vector2(f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 16, 20)
		rotation_degrees = -6.0
	func _draw() -> void:
		draw_style_box(UiStyleBox.make(Art.TAG_RED, 5.0), Rect2(Vector2.ZERO, size))
		draw_string(UiKit.font(&"extrabold"), Vector2(8, 15), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)

## The customer speaking (SEN-C-480, the owner's 对话气泡): the NPC card's look (UiNpcCard: the `NpcCard` paper, the name
## on a tag pill over its top edge, the words in body bold text/secondary) with a tail up to the customer (`tail_x` from
## its left), and the keys under the words (`key_list`:
## [{id, text, kind?}], a `link` one as a link under them). `key_pressed(id)`; a press elsewhere on it is `tapped`.
## SEN-C-637 (the owner's SEN-C-636): what they say comes a line at a time (`said`: the lines, or one text); a tap on the
## card (or `tap()`, the page's tap elsewhere) brings the next line (`line_shown`, and `finished` with the last); until the
## last a small triangle sits in its bottom right corner (no words) and the keys wait: they come with the last line, where
## a tap is `tapped` again.
## Its height is worked out at its width as it enters the tree (and again with each line), so its first frame is already
## its size (SEN-C-480#6: the old order card stood a column high for a frame, over the customer).
class TalkCard extends Control:
	signal key_pressed(id: String)
	signal tapped
	signal line_shown(at: int)
	signal finished
	const TAIL := 10.0
	const PAD := Vector4(16, 20, 16, 14)
	## The "more to come" triangle (pointing down): its width, its height, its inset from the right and from the bottom; its
	## bob (px, period s).
	const MORE := Vector4(10, 6, 14, 6)
	const BOB := Vector2(2.0, 0.9)
	var line := "": set = set_line
	var lines: Array = []
	var at := 0
	var tail_x := -1.0: set = set_tail_x
	var keys := {}
	var _width := 0.0
	var _box: PanelContainer
	var _line: Label
	var _tag: UiTagPill
	var _key_nodes: Array[Control] = []
	var _more: Control
	var _t := 0.0
	func _init(who: String, said: Variant, width: float, key_list := []) -> void:
		name = "TalkCard"
		mouse_filter = Control.MOUSE_FILTER_STOP
		lines = (said as Array).map(func(l): return str(l)) if said is Array else [str(said)]
		if lines.is_empty(): lines = [""]
		_width = width
		_box = PanelContainer.new()
		_box.name = "Box"
		_box.theme_type_variation = UiTokens.PANEL_NPC_CARD
		_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_box)
		var pad := MarginContainer.new()
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for side: Array in [["left", PAD.x], ["top", PAD.y], ["right", PAD.z], ["bottom", PAD.w]]:
			pad.add_theme_constant_override("margin_" + side[0], int(side[1]))
		_box.add_child(pad)
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_theme_constant_override(&"separation", int(UiTokens.SPACE_S4))
		pad.add_child(col)
		_line = UiKit.label(lines[0], UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT_SECONDARY)
		_line.name = "Line"
		_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(_line)
		line = lines[0]
		var row: HBoxContainer = null
		for k: Dictionary in key_list:
			var id := str(k.id)
			if k.get("link", false):
				var link := LinkButton.new()
				link.name = id
				link.text = str(k.text)
				link.underline = LinkButton.UNDERLINE_MODE_ALWAYS
				link.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_MUTED)
				link.add_theme_font_override(&"font", UiKit.font(&"bold"))
				link.add_theme_font_size_override(&"font_size", 14)
				link.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
				link.pressed.connect(func(): key_pressed.emit(id))
				col.add_child(link)
				keys[id] = link
				_key_nodes.append(link)
				continue
			if row == null:
				row = HBoxContainer.new()
				row.name = "Keys"
				row.add_theme_constant_override(&"separation", 8)
				col.add_child(row)
				_key_nodes.append(row)
			var key := UiCommandButton.new(str(k.text), k.get("kind", UiCommandButton.Kind.PRIMARY))
			key.name = id
			key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			key.activated.connect(func(): key_pressed.emit(id))
			row.add_child(key)
			keys[id] = key
		_more = Control.new()
		_more.name = "More"
		_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_more.size = Vector2(MORE.x, MORE.y)
		_more.draw.connect(func():
			_more.draw_colored_polygon(PackedVector2Array([Vector2.ZERO, Vector2(MORE.x, 0), Vector2(MORE.x * 0.5, MORE.y)]),
				UiTokens.COLOR_TEXT_MUTED))
		add_child(_more)
		_tag = UiTagPill.new(who)
		_tag.name = "NameTag"
		_tag.visible = who != ""
		add_child(_tag)
		_show_keys()
	func _ready() -> void: _fit()
	func _notification(what: int) -> void:
		if what == NOTIFICATION_THEME_CHANGED and is_inside_tree(): _fit()
	func set_line(v: String) -> void:
		line = v
		if _line == null: return
		_line.text = v
		if is_inside_tree(): _fit()
	func set_tail_x(v: float) -> void: tail_x = v; queue_redraw()
	## The last line is up (the keys are there; a tap is `tapped`).
	func is_last() -> bool: return at >= lines.size() - 1
	## The next line, true when there was one.
	func advance() -> bool:
		if is_last(): return false
		at += 1
		_show_keys()
		line = lines[at]
		line_shown.emit(at)
		if is_last(): finished.emit()
		return true
	## A tap on it (or on the page around it): the next line, or with the last up `tapped`.
	func tap() -> void:
		if not advance(): tapped.emit()
	## The keys and the triangle: the keys with the last line, the triangle before it.
	func _show_keys() -> void:
		for k in _key_nodes: k.visible = is_last()
		_more.visible = not is_last()
		set_process(not is_last())
	func _process(dt: float) -> void:
		_t += dt
		_place_more()
	## Bottom right inside the card, bobbing a little.
	func _place_more() -> void:
		_more.position = Vector2(size.x - MORE.z - MORE.x, size.y - MORE.w - MORE.y + sin(_t * TAU / BOB.y) * BOB.x)
	## The words wrapped at the card's width now, the card as tall as they and the keys are (never a frame taller).
	func _fit() -> void:
		var inner := _width - PAD.x - PAD.z
		_line.custom_minimum_size.x = inner
		_line.size = Vector2(inner, _line.size.y)
		var h := _box.get_combined_minimum_size().y
		custom_minimum_size = Vector2(_width, h)
		size = custom_minimum_size
		_box.position = Vector2.ZERO
		_box.size = size
		_tag.size = _tag.get_combined_minimum_size()
		_tag.position = Vector2(PAD.x, -_tag.size.y * 0.5)
		_place_more()
		queue_redraw()
	## The words' wrapped lines now (SEN-C-637: never more than two).
	func line_count() -> int: return _line.get_line_count()
	func _draw() -> void:
		if tail_x < 0.0: return
		var x := clampf(tail_x, 24.0, size.x - 24.0)
		draw_colored_polygon(PackedVector2Array([Vector2(x - TAIL, 0), Vector2(x + TAIL, 0), Vector2(x, -TAIL)]), UiTokens.COLOR_SURFACE_PAPER)
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		if ((e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch) and not e.pressed:
			tap()
			accept_event()

## The ticket's words (SEN-C-480, GEN-002 / GEN-008: the order card is only what the customer said): the paper slip with
## its ORDER tag and the customer's name, each thing they said as they said it (Talk.receipt). A tap closes it.
class Receipt extends Control:
	signal tapped
	var _slip: PanelContainer
	var _lines: Array[Label] = []
	var _width := 0.0
	func _init(who: String, said: Array, number: String, width: float) -> void:
		name = "Receipt"
		mouse_filter = Control.MOUSE_FILTER_STOP
		_width = width
		_slip = Slip.new()
		_slip.name = "Slip"
		_slip.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(_slip)
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 8)
		_slip.add_child(col)
		var who_l := UiKit.label(who, UiTokens.STYLE_TYPE_TITLE)
		who_l.name = "Who"
		who_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		col.add_child(who_l)
		for i in said.size():
			var l := UiKit.label(str(said[i]), UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT_SECONDARY)
			l.name = "Said%d" % i
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(l)
			_lines.append(l)
		var t := Tag.new(LINES.order_tag % number)
		t.position = Vector2(-6, -12)
		add_child(t)
	func _ready() -> void: _fit()
	func _notification(what: int) -> void:
		if what == NOTIFICATION_THEME_CHANGED and is_inside_tree(): _fit()
	## As TalkCard: wrapped at its width before its first frame.
	func _fit() -> void:
		var inner := _width - 28.0
		for l in _lines:
			l.custom_minimum_size.x = inner
			l.size = Vector2(inner, l.size.y)
		custom_minimum_size = Vector2(_width, _slip.get_combined_minimum_size().y)
		size = custom_minimum_size
		_slip.size = size
	func said() -> Array: return _lines.map(func(l): return l.text)
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		if ((e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch) and not e.pressed:
			tapped.emit()
			accept_event()

## A bottom sheet card (S07, S08, refusals): the screen's width less 24, on the safe bottom, warm edge, radius xl.
class Sheet extends PanelContainer:
	var body: VBoxContainer
	func _init(width: float) -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size.x = width
		var b := Art.paper(UiTokens.RADIUS_XL)
		b.border_width_left = 3
		b.border_width_top = 3
		b.border_width_right = 3
		b.set_content_margin_all(20)
		add_theme_stylebox_override(&"panel", b)
		body = VBoxContainer.new()
		body.add_theme_constant_override(&"separation", 12)
		add_child(body)

## The result card (S07), after the customer's verdict (SEN-C-480: what was off is in their words, not in marks): the
## server's grade, the pizza's name (the order's `name`, SEN-C-478; an order from before has none), the coins and the tip
## apart, and Energy back when the rules give any. No item (SEN-Q-762) and no keys: the shift goes on by itself
## (SEN-Q-763). Only what the server returned in `pizza.last`.
class ResultCard extends Sheet:
	var coins_label: Label
	func _init(width: float, last: Dictionary, dish := "", r := {}) -> void:
		super(width)
		name = "ResultCard"
		var tier := str(last.get("tier", "okay"))
		var top := VBoxContainer.new()
		top.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_child(top)
		var medal := _Medal.new(TIER_COLORS.get(tier, UiTokens.COLOR_GOLD))
		medal.name = "Medal"
		medal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		top.add_child(medal)
		var name_l := UiKit.label(Shop.TIER_NAMES.get(tier, tier.capitalize()), UiTokens.STYLE_TYPE_DISPLAY)
		name_l.name = "Tier"
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		top.add_child(name_l)
		if dish != "":
			var dish_l := UiKit.label(dish, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
			dish_l.name = "Dish"
			dish_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			dish_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			dish_l.custom_minimum_size.x = width - 46.0
			top.add_child(dish_l)
		var sep := HSeparator.new()
		body.add_child(sep)
		var gains := HBoxContainer.new()
		gains.name = "Gains"
		gains.alignment = BoxContainer.ALIGNMENT_CENTER
		gains.add_theme_constant_override(&"separation", 10)
		body.add_child(gains)
		gains.add_child(UiKit.icon(P0Logic.icon("coin"), 32))
		# The server's coins include the tip; the tip is its own item beside them (SEN-Q-741), so the coins show without it.
		var tip_coins := maxi(0, int(last.get("tip", 0)))
		coins_label = UiKit.label("+%d" % (int(last.get("coins", 0)) - tip_coins), UiTokens.STYLE_TYPE_DISPLAY, UiTokens.COLOR_GOLD_INK)
		coins_label.name = "Coins"
		gains.add_child(coins_label)
		# SEN-Q-768: the tip is the customer's mood at the hand-over × the grade; the mood's face beside it (a slow pizza's
		# Tip +0 says why). A settlement from before it has no mood: the tip only when there was one.
		var mood := str(last.get("mood", ""))
		if tip_coins > 0 or mood != "":
			var tip := HBoxContainer.new()
			tip.name = "Tip"
			tip.add_theme_constant_override(&"separation", 4)
			tip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			if mood != "": tip.add_child(Parts.Mood.new(mood, 26.0))
			tip.add_child(Art.pill(LINES.tip % tip_coins, UiTokens.COLOR_WARM, UiTokens.COLOR_GOLD_INK))
			gains.add_child(tip)
		if int(last.get("energy", 0)) > 0:
			gains.add_child(_cell(P0Logic.icon("energy"), "+%d" % int(last.energy), "Energy"))
		# SEN-C-753: the order's XP; a recipe found out (SEN-C-745: the new recipe card there and then); which ingredient
		# was off and how (call 21: placement, cheese side or amount; never how it should go).
		if last.has("xp"):
			var xp := Art.pill(LINES.xp % roundi(float(last.xp)), UiTokens.COLOR_SURFACE_SUNKEN, UiTokens.COLOR_TEXT)
			xp.name = "XP"
			xp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			gains.add_child(xp)
		if str(last.get("learned", "")) != "":
			var found := Art.pill(LINES.new_recipe % Shop.recipe_name(r, str(last.learned)), UiTokens.COLOR_WARM, UiTokens.COLOR_GOLD_INK)
			found.name = "NewRecipe"
			found.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			body.add_child(found)
		var wrong: Array = last.get("wrong", []) if last.get("wrong") is Array else []
		if not wrong.is_empty():
			var row := HFlowContainer.new()
			row.name = "Wrong"
			row.alignment = FlowContainer.ALIGNMENT_CENTER
			row.add_theme_constant_override(&"h_separation", 6)
			row.add_theme_constant_override(&"v_separation", 6)
			for w in wrong:
				if not w is Array or w.size() < 2: continue
				var why: String = LINES.wrong.get(str(w[1]), str(w[1]))
				var chip := HBoxContainer.new()
				chip.add_theme_constant_override(&"separation", 2)
				var tex := Art.art(str(w[0]))
				if tex != null: chip.add_child(UiKit.icon(tex, 22))
				chip.add_child(UiKit.label(why, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY))
				row.add_child(chip)
			body.add_child(row)
	func _cell(icon: Texture2D, text: String, id: String) -> Control:
		var h := HBoxContainer.new()
		h.name = id
		h.add_theme_constant_override(&"separation", 2)
		h.add_child(UiKit.icon(icon, 32))
		h.add_child(UiKit.label(text, UiTokens.STYLE_TYPE_HEADLINE))
		return h

## The grade's medal (R-2): the tier's disc with a baked pizza in it.
class _Medal extends Control:
	var tint := Color.WHITE
	func _init(tint_: Color) -> void:
		tint = tint_
		custom_minimum_size = Vector2(72, 72)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c + Vector2(0, 3), 36.0, Color(0, 0, 0, 0.15))
		draw_circle(c, 36.0, tint)
		draw_arc(c, 33.0, 0, TAU, 48, Color(1, 1, 1, 0.7), 2.0, true)
		var tex := Art.art("dough_baked")
		if tex != null: draw_texture_rect(tex, Rect2(c - Vector2(24, 24), Vector2(48, 48)), false)
		var layer := Art.art("tomato_layer")
		if layer != null: draw_texture_rect(layer, Rect2(c - Vector2(22, 22), Vector2(44, 44)), false)
		var pep := Art.art("pepperoni")
		if pep != null:
			for p in [Vector2(-9, -6), Vector2(8, -8), Vector2(0, 8)]: draw_texture_rect(pep, Rect2(c + p - Vector2(7, 7), Vector2(14, 14)), false)

## The shift's summary (SEN-Q-763 #4: after the fifth, or a shift run out while away): a row per customer in the order
## they came (#1 to #5: the grade and the coins without the tip; Let go; Left for one whose order ran out), the shift's
## coins and its tips apart (as the result card has them), then OK (back to Open shop). No count of the five beyond the
## rows. Only what the server kept in `pizza.last_shift` (Shop.shift_summary).
class ShiftCard extends Sheet:
	signal ok_pressed
	signal book_pressed
	func _init(width: float, sum: Dictionary, r := {}, raw := {}, farm := {}) -> void:
		super(width)
		name = "ShiftCard"
		var title := UiKit.label(LINES.shift_done, UiTokens.STYLE_TYPE_TITLE)
		title.name = "Title"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(title)
		var rows := VBoxContainer.new()
		rows.name = "Rows"
		rows.add_theme_constant_override(&"separation", 6)
		body.add_child(rows)
		for e: Dictionary in Array(sum.get("results", [])):
			rows.add_child(_row(e))
		body.add_child(HSeparator.new())
		var gains := HBoxContainer.new()
		gains.name = "Gains"
		gains.alignment = BoxContainer.ALIGNMENT_CENTER
		gains.add_theme_constant_override(&"separation", 10)
		body.add_child(gains)
		gains.add_child(UiKit.icon(P0Logic.icon("coin"), 32))
		var tips := maxi(0, int(sum.get("tip", 0)))
		var coins := UiKit.label("+%d" % (int(sum.get("coins", 0)) - tips), UiTokens.STYLE_TYPE_DISPLAY, UiTokens.COLOR_GOLD_INK)
		coins.name = "Total"
		gains.add_child(coins)
		if tips > 0:
			var tip := Art.pill(LINES.tip % tips, UiTokens.COLOR_WARM, UiTokens.COLOR_GOLD_INK)
			tip.name = "Tip"
			tip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			gains.add_child(tip)
		# SEN-C-753: the shift's XP and the level it settled at (the level-up card: each new ingredient with its traits and
		# its placement drawn in words, the recipes now to find; the new trays join next shift).
		if sum.has("xp"):
			var xp := Art.pill(LINES.xp % int(sum.xp), UiTokens.COLOR_SURFACE_SUNKEN, UiTokens.COLOR_TEXT)
			xp.name = "XP"
			xp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			gains.add_child(xp)
		var from := int(sum.get("level_from", 0))
		var to := int(sum.get("level", from))
		if from > 0 and to > from:
			var up := VBoxContainer.new()
			up.name = "LevelUp"
			up.add_theme_constant_override(&"separation", 6)
			body.add_child(up)
			var head := UiKit.label(LINES.level_up % to, UiTokens.STYLE_TYPE_HEADLINE, UiTokens.COLOR_GOLD_INK)
			head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			up.add_child(head)
			for id in Shop.opened_between(raw, from, to): up.add_child(IngredientRow.new(str(id), r, width - 46.0, true))
			var n := Shop.recipes_between(r, from, to).filter(func(id): return r.recipes[id].get("hidden") != true).size()
			if n > 0:
				var more := UiKit.label(LINES.new_recipe_one if n == 1 else LINES.new_recipes % n, UiTokens.STYLE_TYPE_BODY_BOLD,
					UiTokens.COLOR_TEXT_SECONDARY)
				more.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				up.add_child(more)
		# SEN-C-781: a shop look the recipes found out this shift earned (the codex at 10, 20, 30, 42 and the hidden three).
		if not farm.is_empty():
			var learned: Array = Array(sum.get("learned", [])).filter(func(id): return r.get("recipes", {}).has(str(id)))
			var less := {"regular": learned.filter(func(id): return r.recipes[str(id)].get("hidden") != true).size(),
				"hidden": learned.filter(func(id): return r.recipes[str(id)].get("hidden") == true).size()}
			var before := Shop.looks_earned(r, farm, less)
			for id in Shop.looks_earned(r, farm):
				if before.has(id): continue
				var look := HBoxContainer.new()
				look.name = "NewLook_" + str(id)
				look.alignment = BoxContainer.ALIGNMENT_CENTER
				look.add_theme_constant_override(&"separation", 6)
				look.add_child(UiKit.icon(Art.art("look_" + str(id)), 32))
				look.add_child(UiKit.label(LINES.new_look % str(LINES.looks_names.get(str(id), str(id).capitalize())),
					UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_GOLD_INK))
				body.add_child(look)
		var keys := HBoxContainer.new()
		keys.add_theme_constant_override(&"separation", 8)
		body.add_child(keys)
		if not r.get("recipes", {}).is_empty():
			var book := UiCommandButton.new(LINES.book, UiCommandButton.Kind.SECONDARY)
			book.name = "Book"
			book.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			book.activated.connect(func(): book_pressed.emit())
			keys.add_child(book)
		var ok := UiCommandButton.new(LINES.ok, UiCommandButton.Kind.PRIMARY)
		ok.name = "OK"
		ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ok.activated.connect(func(): ok_pressed.emit())
		keys.add_child(ok)
	## One customer: #n, their grade (its colour's dot) or how they went, and the coins they paid without the tip.
	func _row(e: Dictionary) -> PanelContainer:
		var p := PanelContainer.new()
		p.name = "Row%d" % int(e.get("no", 0))
		p.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_SUNKEN, 18.0).with_margins(12, 4, 12, 4))
		var h := HBoxContainer.new()
		h.add_theme_constant_override(&"separation", 10)
		p.add_child(h)
		var no := UiKit.label(LINES.no % int(e.get("no", 0)), UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT_SECONDARY)
		no.name = "No"
		no.custom_minimum_size.x = 28
		h.add_child(no)
		var result := str(e.get("result", ""))
		var tier := str(e.get("tier", ""))
		var dot := Control.new()
		dot.name = "Dot"
		dot.custom_minimum_size = Vector2(12, 12)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tint: Color = TIER_COLORS.get(tier, UiTokens.COLOR_GOLD) if result == "served" else UiTokens.COLOR_TEXT_MUTED
		dot.draw.connect(func(): dot.draw_circle(dot.size * 0.5, 6.0, tint))
		h.add_child(dot)
		var text: String = Shop.TIER_NAMES.get(tier, tier.capitalize()) if result == "served" \
			else LINES.let_go_row if result == "dropped" else LINES.left_row
		var what := UiKit.label(text, UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT if result == "served" else UiTokens.COLOR_TEXT_MUTED)
		what.name = "Result"
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(what)
		if result == "served":
			var paid := UiKit.label("+%d" % (int(e.get("coins", 0)) - maxi(0, int(e.get("tip", 0)))), UiTokens.STYLE_TYPE_BODY_BOLD,
				UiTokens.COLOR_GOLD_INK)
			paid.name = "Coins"
			h.add_child(paid)
		return p

## One ingredient for the level-up card and the ingredient codex (SEN-C-753): its tray art and name, its traits (the words
## customers' clues use) and where it goes (every slice, the inner or outer ring; under or on the cheese). `placing` shows
## the placement (the level-up card and the codex outside a shift; SEN-C-745 call 20).
class IngredientRow extends PanelContainer:
	func _init(id: String, r: Dictionary, width: float, placing := true) -> void:
		name = "Item_" + id
		custom_minimum_size.x = width
		add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_SUNKEN, 14.0).with_margins(10, 6, 10, 6))
		var h := HBoxContainer.new()
		h.add_theme_constant_override(&"separation", 8)
		add_child(h)
		var tex := Art.art(id)
		if tex != null: h.add_child(UiKit.icon(tex, 32))
		# The words' width: the row less its margins, the icon and the gap.
		var text_w := width - 20.0 - (40.0 if tex != null else 0.0)
		var v := VBoxContainer.new()
		v.add_theme_constant_override(&"separation", 0)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UiKit.label(Shop.item_name(id), UiTokens.STYLE_TYPE_BODY_BOLD))
		var traits: Array = r.get("traits", {}).get(id, []) if r.get("traits", {}).get(id) is Array else []
		if not traits.is_empty():
			var words := UiKit.label(", ".join(traits), UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
			words.name = "Traits"
			words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			words.custom_minimum_size.x = text_w
			v.add_child(words)
		var pl := Shop.placement(r, id)
		if placing and not pl.is_empty():
			var where: String = LINES.where.get(str(pl.get("where", "")), "")
			var layer: String = LINES.layer.get(str(pl.get("layer", "")), "")
			var gesture: String = LINES.gesture.get(str(pl.get("gesture", "")), "")
			var how := UiKit.label(", ".join([where, layer, gesture].filter(func(x): return x != "")), UiTokens.STYLE_TYPE_CAPTION,
				UiTokens.COLOR_TEXT_SECONDARY)
			how.name = "Placement"
			# Wrapped in the row (SEN-C-781 review: the longer placements stretched the card past a 360 wide screen).
			how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			how.custom_minimum_size.x = text_w
			v.add_child(how)

## A shop look of the codex (SEN-C-781): its placeholder picture, its name and what earns it (so many recipes known, or the
## hidden ones); faded until earned.
class LookTile extends VBoxContainer:
	func _init(look: Dictionary, earned: bool) -> void:
		var id := str(look.get("id", ""))
		name = "Look_" + id
		custom_minimum_size.x = 88
		add_theme_constant_override(&"separation", 2)
		modulate = Color.WHITE if earned else Color(1, 1, 1, 0.45)
		var pic := UiKit.icon(Art.art("look_" + id), 56)
		pic.name = "Picture"
		pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		add_child(pic)
		var what := UiKit.label(str(LINES.looks_names.get(id, id.capitalize())), UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT)
		what.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		what.custom_minimum_size.x = 88
		add_child(what)
		var need: String = LINES.look_hidden % int(look.hidden) if look.has("hidden") else LINES.look_at % int(look.get("regular", 0))
		var at := UiKit.label(need, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
		at.name = "Need"
		at.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(at)

## The recipe book (SEN-C-753; SEN-C-745 §4): the recipes up to the pizza level, known ones with what is in them, one
## heard of with the clues the customer gave and the tries kept (no answer), how many are still to find; then the
## ingredients open (their traits, and where they go only outside a shift: `placing`). From the counter's Recipes key
## and the shift's summary; Close goes back.
class RecipeBook extends Sheet:
	signal closed
	func _init(width: float, r: Dictionary, raw: Dictionary, farm: Dictionary, placing := true) -> void:
		super(width)
		name = "RecipeBook"
		var level := Shop.level_of(farm)
		var title := UiKit.label(LINES.recipes, UiTokens.STYLE_TYPE_TITLE)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(title)
		var lv := UiKit.label(LINES.level % level, UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT_SECONDARY)
		lv.name = "Level"
		lv.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(lv)
		var scroll := ScrollContainer.new()
		scroll.name = "Scroll"
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size = Vector2(width - 40.0, 420)
		body.add_child(scroll)
		var list := VBoxContainer.new()
		list.name = "List"
		list.add_theme_constant_override(&"separation", 6)
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(list)
		var logs := Shop.recipe_logs(farm)
		var hidden := 0
		var secret := 0
		var regular := 0
		for id: String in r.get("recipes", {}):
			var rec: Dictionary = r.recipes[id]
			if rec.get("hidden") != true: regular += 1
			if int(rec.get("level", 99)) > level: continue
			var log: Dictionary = logs.get(id, {}) if logs.get(id) is Dictionary else {}
			if Shop.knows(r, logs, id): list.add_child(_recipe_row(id, rec, r, width - 46.0, true, log))
			elif int(log.get("asked", 0)) > 0: list.add_child(_recipe_row(id, rec, r, width - 46.0, false, log))
			# SEN-C-781: a hidden recipe (only the critic orders one) counts apart until heard of.
			elif rec.get("hidden") == true: secret += 1
			else: hidden += 1
		for n: Array in [[hidden, LINES.to_find, "ToFind"], [secret, LINES.hidden_to_find, "HiddenToFind"]]:
			if int(n[0]) <= 0: continue
			var rest := UiKit.label(str(n[1]) % int(n[0]), UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT_SECONDARY)
			rest.name = str(n[2])
			rest.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			list.add_child(rest)
		# SEN-C-781 (C-748 final §13): the codex's shop looks, those earned lit (placeholders until the art card).
		if not Array(r.get("looks", [])).is_empty():
			var looks_head := UiKit.label(LINES.looks, UiTokens.STYLE_TYPE_HEADLINE)
			looks_head.name = "LooksTitle"
			list.add_child(looks_head)
			var counts := Shop.known_counts(r, farm)
			var found := UiKit.label(LINES.found % [int(counts.regular), regular], UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
			found.name = "Found"
			list.add_child(found)
			var earned := Shop.looks_earned(r, farm)
			var shelf := HFlowContainer.new()
			shelf.name = "Looks"
			shelf.add_theme_constant_override(&"h_separation", 8)
			shelf.add_theme_constant_override(&"v_separation", 8)
			list.add_child(shelf)
			for l: Dictionary in Array(r.looks): shelf.add_child(LookTile.new(l, earned.has(str(l.id))))
		var head := UiKit.label(LINES.ingredients, UiTokens.STYLE_TYPE_HEADLINE)
		head.name = "IngredientsTitle"
		list.add_child(head)
		for group in Shop.GROUPS:
			for id in Shop.open_of(raw, group, level): list.add_child(IngredientRow.new(str(id), r, width - 46.0, placing))
		var close := UiCommandButton.new(LINES.close, UiCommandButton.Kind.PRIMARY)
		close.name = "Close"
		close.activated.connect(func(): closed.emit())
		body.add_child(close)
	## A recipe: known, its name and ingredients; heard of, its name, the clues said and the combinations tried.
	func _recipe_row(id: String, rec: Dictionary, r: Dictionary, width: float, known: bool, log: Dictionary) -> PanelContainer:
		var p := PanelContainer.new()
		p.name = "Recipe_" + id
		p.custom_minimum_size.x = width
		p.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_SUNKEN, 14.0).with_margins(10, 6, 10, 6))
		var v := VBoxContainer.new()
		v.add_theme_constant_override(&"separation", 2)
		p.add_child(v)
		var top := HBoxContainer.new()
		v.add_child(top)
		var n := UiKit.label(str(rec.get("name", id)), UiTokens.STYLE_TYPE_BODY_BOLD, UiTokens.COLOR_TEXT if known else UiTokens.COLOR_TEXT_SECONDARY)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(n)
		if rec.get("hidden") == true:
			var tag := Art.pill(LINES.hidden, UiTokens.COLOR_WARM, UiTokens.COLOR_GOLD_INK)
			tag.name = "Hidden"
			top.add_child(tag)
		top.add_child(UiKit.label(LINES.lv % int(rec.get("level", 1)), UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY))
		var line := ""
		if known:
			line = Talk.recipe_items(r, {"kind": "named", "recipe": id})
		else:
			line = Talk._sentences(Talk.clue_lines(r, {"kind": "guess", "recipe": id}))
		var what := UiKit.label(line, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
		what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		what.custom_minimum_size.x = width - 20.0
		v.add_child(what)
		if not known:
			for t in Array(log.get("tries", [])):
				if not t is Dictionary: continue
				var tried := UiKit.label(LINES.tried % [", ".join(Array(t.get("items", [])).map(func(x): return Shop.item_name(str(x)))), int(t.get("right", 0))],
					UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
				tried.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				tried.custom_minimum_size.x = width - 20.0
				v.add_child(tried)
		return p

## The delivery failed (S08): the broken cloud, the one line, Later and Retry.
class FailCard extends Sheet:
	signal retry_pressed
	signal later_pressed
	var retry: UiCommandButton
	func _init(width: float) -> void:
		super(width)
		name = "FailCard"
		var glyph := Control.new()
		glyph.custom_minimum_size = Vector2(0, 32)
		glyph.draw.connect(func():
			var c := Vector2(glyph.size.x * 0.5, 16)
			Art.cloud(glyph, c, 14.0, UiTokens.COLOR_TEXT_SECONDARY)
			glyph.draw_line(c + Vector2(-14, -12), c + Vector2(14, 14), UiTokens.COLOR_TEXT_SECONDARY, 2.0, true))
		body.add_child(glyph)
		var l := UiKit.label(LINES.fail, UiTokens.STYLE_TYPE_HEADLINE)
		l.name = "Line"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		body.add_child(l)
		var keys := HBoxContainer.new()
		keys.add_theme_constant_override(&"separation", 10)
		body.add_child(keys)
		var later := UiCommandButton.new(LINES.later, UiCommandButton.Kind.SECONDARY)
		later.name = "Later"
		later.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		later.activated.connect(func(): later_pressed.emit())
		keys.add_child(later)
		retry = UiCommandButton.new(LINES.retry, UiCommandButton.Kind.PRIMARY)
		retry.name = "Retry"
		retry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		retry.activated.connect(func(): retry_pressed.emit())
		keys.add_child(retry)

## A refusal the server gave for good (§7.4: the order has gone, already settled, the pizza refused): one line and OK.
class NoticeCard extends Sheet:
	signal ok_pressed
	func _init(width: float, text: String) -> void:
		super(width)
		name = "NoticeCard"
		var l := UiKit.label(text, UiTokens.STYLE_TYPE_HEADLINE)
		l.name = "Line"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(l)
		var ok := UiCommandButton.new(LINES.ok, UiCommandButton.Kind.PRIMARY)
		ok.name = "OK"
		ok.activated.connect(func(): ok_pressed.emit())
		body.add_child(ok)

## Continue this order (S09b): the customer's name and the step it was left at (SEN-C-480: no picture of the order), Continue
## and Let customer go. An order that ran out (the server let the customer go) reads Customer left with OK only.
class ResumeCard extends Control:
	signal continue_pressed
	signal let_go_pressed
	signal ok_pressed
	func _init(order: Dictionary, step: int, steps: int, width: float, gone := false) -> void:
		name = "ResumeCard"
		mouse_filter = Control.MOUSE_FILTER_STOP
		var slip := Slip.new()
		slip.custom_minimum_size.x = width
		add_child(slip)
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", 12)
		slip.add_child(col)
		var side := VBoxContainer.new()
		side.alignment = BoxContainer.ALIGNMENT_CENTER
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_child(side)
		var title := UiKit.label(LINES.left_shop if gone else Talk.name_of(order), UiTokens.STYLE_TYPE_TITLE)
		title.name = "Title"
		side.add_child(title)
		if not gone:
			var dots := Parts.Steps.new()
			dots.count = steps
			dots.current = step
			dots.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			side.add_child(dots)
		if gone:
			var ok := UiCommandButton.new(LINES.ok, UiCommandButton.Kind.PRIMARY)
			ok.name = "OK"
			ok.activated.connect(func(): ok_pressed.emit())
			col.add_child(ok)
		else:
			var go := UiCommandButton.new(LINES.continue, UiCommandButton.Kind.PRIMARY)
			go.name = "Continue"
			go.activated.connect(func(): continue_pressed.emit())
			col.add_child(go)
			var let := LinkButton.new()
			let.name = "LetGo"
			let.text = LINES.let_go
			let.underline = LinkButton.UNDERLINE_MODE_ALWAYS
			let.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT_MUTED)
			let.add_theme_font_override(&"font", UiKit.font(&"bold"))
			let.add_theme_font_size_override(&"font_size", 14)
			let.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			let.pressed.connect(func(): let_go_pressed.emit())
			col.add_child(let)
		var t := Tag.new(LINES.order_tag % Art.number(order))
		t.position = Vector2(-6, -12)
		add_child(t)
		custom_minimum_size = slip.get_combined_minimum_size()
		size = custom_minimum_size
		slip.size = size

## A small question card (Start over, Let customer go, Clear this step): the question, an optional line, Cancel and
## the action (danger or primary). Centred over the modal scrim by the page.
class AskCard extends PanelContainer:
	signal answered(yes: bool)
	func _init(question: String, detail: String, yes_text: String, no_text: String, danger := true) -> void:
		name = "AskCard"
		theme = UiKit.theme()
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size.x = 288
		add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, UiTokens.RADIUS_CARD)
			.with_margins(UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE))
		var col := VBoxContainer.new()
		col.add_theme_constant_override(&"separation", UiTokens.SPACE_S5)
		add_child(col)
		var q := UiKit.label(question, UiTokens.STYLE_ROW_TITLE_XB15)
		q.name = "Question"
		q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(q)
		if detail != "":
			var d := UiKit.label(detail, UiTokens.STYLE_BODY_B14, UiTokens.COLOR_TEXT_SECONDARY)
			d.name = "Detail"
			d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(d)
		var keys := HBoxContainer.new()
		keys.add_theme_constant_override(&"separation", 8)
		col.add_child(keys)
		var no := UiCommandButton.new(no_text, UiCommandButton.Kind.SECONDARY)
		no.name = "No"
		no.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		no.activated.connect(func(): answered.emit(false))
		keys.add_child(no)
		var yes := UiCommandButton.new(yes_text, UiCommandButton.Kind.DESTRUCTIVE if danger else UiCommandButton.Kind.PRIMARY)
		yes.name = "Yes"
		yes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		yes.activated.connect(func(): answered.emit(true))
		keys.add_child(yes)

