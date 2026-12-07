extends RefCounted
## The cards of the pizza shift (C-439; SEN-C-435 v2): the order card (S01, O-1…O-7), the result card (S07, R-1…R-5),
## the shift's summary (SEN-C-479), the delivery failure card (S08), a refusal's one line with OK (§7.4), the "continue
## this order" card (S09b, §8.3) and the small yes / no card (Start over, Let customer go, Clear this step, Close the
## shop). UI v3 tokens; copy is PM's C-45 final (C-439#15 / #16; C-479#11). Every number shown comes from the save or the
## rules.

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Art = preload("res://scenes/dynamic_farm/pizza_art.gd")
const Parts = preload("res://scenes/dynamic_farm/pizza_parts.gd")

## Player-visible lines (PM's C-45 final, C-439#15 / #16; the shift's summary C-479#11).
const LINES := {
	"order_tag": "ORDER %s", "left": "LEFT", "right": "RIGHT", "tip": "Tip +%d",
	"shift_done": "Shift done", "no": "#%d", "let_go_row": "Let go", "left_row": "Left",
	"fail": "Couldn't deliver the order.", "retry": "Retry", "later": "Later", "ok": "OK",
	"continue": "Continue", "let_go": "Let customer go", "left_shop": "Customer left",
}
const TIER_COLORS := {"perfect": Color("F0C33C"), "great": Color("94C242"), "okay": Color("E3B341"), "bad": Color("D98A78")}
const PART_ICONS := {"toppings": "pepperoni", "sauce": "tomato_brush", "cheese": "mozzarella", "bake": "fire_button",
	"slices": "cutter", "box": "handoff_box"}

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

## The order card (S01): the small pizza, the order's name, a row per half with its LEFT / RIGHT pill and, when the rules
## slice (SEN-C-440), the slices chip (no bakes chip since SEN-C-483); the personality's tag (C-431#19) and every
## customer's patience bar along its foot (O-7; SEN-Q-768).
class OrderCard extends Control:
	signal tapped
	var order := {}
	var patience := -1.0: set = set_patience
	var _bar: Control
	func _init(r: Dictionary, order_: Dictionary, width: float) -> void:
		order = order_
		name = "OrderCard"
		mouse_filter = Control.MOUSE_FILTER_STOP
		var slip := Slip.new()
		slip.name = "Slip"
		slip.custom_minimum_size.x = width
		add_child(slip)
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 12)
		slip.add_child(row)
		var pic := Parts.Preview.new(order, 88.0)
		pic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pic)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override(&"separation", 6)
		row.add_child(col)
		var head := HBoxContainer.new()
		col.add_child(head)
		var title := UiKit.label(Shop.title(order), UiTokens.STYLE_TYPE_TITLE)
		title.name = "Title"
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		var tag := Shop.personality_tag(order)
		if tag != "":
			var pill := Art.pill(tag, UiTokens.COLOR_SURFACE_TAG, Color.WHITE)
			pill.name = "Personality"
			head.add_child(pill)
		for line: Dictionary in Shop.half_lines(r, order):
			var h := HBoxContainer.new()
			h.add_theme_constant_override(&"separation", 6)
			col.add_child(h)
			if line.half != "":
				var p := Art.pill(LINES.left if line.half == "L" else LINES.right, Art.LEFT_PILL if line.half == "L" else Art.RIGHT_PILL,
					UiTokens.COLOR_TEXT if line.half == "L" else Color.WHITE)
				p.name = "Half" + str(line.half)
				h.add_child(p)
			var l := UiKit.label(str(line.text), UiTokens.STYLE_TYPE_CAPTION)
			l.name = "Line" + (str(line.half) if line.half != "" else "")
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(l)
		var chips := HBoxContainer.new()
		col.add_child(chips)
		# SEN-C-483 (SEN-Q-768 plan one): an order never says how many bakes; the oven is the same one push in, turn, pull out.
		if Shop.slicing(r):
			var slices := Art.pill(Shop.slices_text(Shop.slices_wanted(order)), UiTokens.COLOR_SURFACE_SUNKEN, UiTokens.COLOR_TEXT, Art.art("cutter"))
			slices.name = "Slices"
			chips.add_child(slices)
		_bar = Control.new()
		_bar.name = "Patience"
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar.visible = false
		_bar.draw.connect(func():
			_bar.draw_rect(Rect2(Vector2.ZERO, _bar.size), UiTokens.COLOR_SURFACE_SUNKEN)
			_bar.draw_rect(Rect2(Vector2.ZERO, Vector2(_bar.size.x * patience, _bar.size.y)),
				UiTokens.COLOR_HUD_ENERGY_LOW if patience < 0.3 else UiTokens.COLOR_ACTION_PRIMARY))
		add_child(_bar)
		var t := Tag.new(LINES.order_tag % Art.number(order))
		t.position = Vector2(-6, -12)
		add_child(t)
		custom_minimum_size = slip.get_combined_minimum_size()
		size = custom_minimum_size
		slip.size = size
		_fit.call_deferred()
	## Once its wrapped lines are laid out at the card's width, the card is only as tall as they are.
	func _fit() -> void:
		var slip := get_node_or_null(^"Slip") as Control
		if slip == null: return
		slip.size.y = 0.0
		slip.reset_size()
		slip.size.x = custom_minimum_size.x
		await get_tree().process_frame
		if not is_instance_valid(slip): return
		custom_minimum_size.y = slip.get_combined_minimum_size().y
		size.y = custom_minimum_size.y
		slip.size.y = size.y
		set_patience(patience)
	func set_patience(v: float) -> void:
		patience = v
		if _bar == null: return
		_bar.visible = v >= 0.0
		_bar.position = Vector2(14, size.y - 6)
		_bar.size = Vector2(size.x - 28, 4)
		_bar.queue_redraw()
	func _gui_input(e: InputEvent) -> void:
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

## The result card (S07): the server's grade, the pizza's name (the order's `name`, SEN-C-478; an order from before has
## none), each part's result (two to a row past four), the coins and the tip apart, and Energy back when the rules give
## any. No item (SEN-Q-762) and no keys: the shift goes on by itself (SEN-Q-763). Only what the server returned in
## `pizza.last`.
class ResultCard extends Sheet:
	var coins_label: Label
	func _init(width: float, last: Dictionary, dish := "") -> void:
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
			top.add_child(dish_l)
		var parts: Dictionary = last.get("parts", {}) if last.get("parts") is Dictionary else {}
		var keys_shown: Array = ["toppings", "sauce", "cheese", "bake", "slices", "box"].filter(func(k): return parts.has(k))
		# More than four parts (with the slices and the box, SEN-C-440) go two to a row, so the card stays the height it
		# was with four and the customer above it stays in view.
		var grid := GridContainer.new()
		grid.name = "Parts"
		grid.columns = 2 if keys_shown.size() > 4 else 1
		grid.add_theme_constant_override(&"h_separation", 8)
		grid.add_theme_constant_override(&"v_separation", 8)
		body.add_child(grid)
		for k in keys_shown:
			var row := _part_row(k, float(parts[k]), grid.columns > 1)
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			grid.add_child(row)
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
	## A part's pill: its icon, its name, the server's mark; `half` (two to a row) is narrower: a smaller icon, the name
	## cut short rather than the pill widening the card.
	func _part_row(k: String, v: float, half := false) -> PanelContainer:
		var p := PanelContainer.new()
		p.name = "Part_" + k
		p.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE_SUNKEN, 22.0)
			.with_margins(6 if half else 10, 4, 8 if half else 12, 4))
		var h := HBoxContainer.new()
		h.add_theme_constant_override(&"separation", 6 if half else 10)
		p.add_child(h)
		h.add_child(UiKit.icon(Art.art(PART_ICONS.get(k, "pepperoni")), 26 if half else 32))
		var l := UiKit.label(Shop.PART_NAMES.get(k, k.capitalize()), UiTokens.STYLE_TYPE_BODY_BOLD)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if half:
			l.clip_text = true
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		h.add_child(l)
		var mark := _Mark.new(v)
		mark.name = "Mark"
		h.add_child(mark)
		return p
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
	func _init(width: float, sum: Dictionary) -> void:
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
		var ok := UiCommandButton.new(LINES.ok, UiCommandButton.Kind.PRIMARY)
		ok.name = "OK"
		ok.activated.connect(func(): ok_pressed.emit())
		body.add_child(ok)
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

## A part's result: a green tick (full), a yellow half (part), an orange cross (none), as the server scored it.
class _Mark extends Control:
	var v := 0.0
	func _init(v_: float) -> void:
		v = v_
		custom_minimum_size = Vector2(24, 24)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := size * 0.5
		if v >= 0.999: Art.tick(self, c, 11.0, UiTokens.COLOR_STATUS_READY)
		elif v >= 0.2:
			draw_circle(c, 11.0, Color.WHITE)
			draw_arc(c, 10.0, 0, TAU, 32, UiTokens.COLOR_AMBER, 2.0, true)
			var pts := PackedVector2Array([c])
			for k in 17: pts.append(c + Vector2.from_angle(-PI * 0.5 + PI * k / 16.0) * 10.0)
			draw_colored_polygon(pts, UiTokens.COLOR_AMBER)
		else:
			draw_circle(c, 11.0, Art.OFF)
			draw_line(c + Vector2(-4, -4), c + Vector2(4, 4), Color.WHITE, 2.2, true)
			draw_line(c + Vector2(4, -4), c + Vector2(-4, 4), Color.WHITE, 2.2, true)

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

## Continue this order (S09b): the order in small with the step it was left at, Continue and Let customer go. An order
## that ran out (the server let the customer go) reads Customer left with OK only.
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
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 14)
		col.add_child(row)
		var pic := Parts.Preview.new(order, 88.0)
		if gone: pic.modulate = Color(0.6, 0.6, 0.6, 0.8)
		row.add_child(pic)
		var side := VBoxContainer.new()
		side.alignment = BoxContainer.ALIGNMENT_CENTER
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(side)
		var title := UiKit.label(LINES.left_shop if gone else Shop.title(order), UiTokens.STYLE_TYPE_TITLE)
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

