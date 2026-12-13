extends RefCounted
## SEN-C-441's pizza pieces by ingredient, the shift's shared looks (the paper card, a pill, the Energy chip, the order
## number) and the few glyphs it draws itself (C-439): a tick, the `!`, the receipt, the cloud. Shared by pizza_parts.gd's
## controls, pizza_cards.gd and the page.

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const PIECES := "res://assets/pizzeria/service/pieces/%s.tres"
const WARM_EDGE := Color("D9C39A")
const TAG_RED := Color("B5523B")
const LEFT_PILL := Color("E9C77B")
const RIGHT_PILL := Color(0.851, 0.376, 0.29, 0.85)
const OFF := Color("EE8A5B")

static var _art := {}
static func art(id: String) -> Texture2D:
	if not _art.has(id): _art[id] = load(PIECES % id) if ResourceLoader.exists(PIECES % id) else placeholder(id)
	return _art[id]

## SEN-C-781: what art() has kept (the placeholders it drew among them) goes with the shift page, not held by this
## static to the engine's exit; the next art() loads or draws it again.
static func release() -> void:
	_art.clear()

## SEN-C-781 (C-748 final §0: the second batch's ingredients and the shop looks are drawn by an art card later; the play
## first): a placeholder for an ingredient, its tray, its spoon or brush, or a shop look, by its id and colour. Only these;
## any other id without art is null as before.
const PLACEHOLDERS := {"bacon": Color("C9524A"), "shrimp": Color("F2A285"), "basil": Color("3F8F45"), "parmesan": Color("F0E2B0"),
	"arugula": Color("5E9C3D"), "burrata": Color("F7F3E6"), "balsamic": Color("3E2119"), "truffle": Color("5B4636"),
	"cheese_crust": Color("EFC25A"), "pesto": Color("6F9A38")}
const LOOK_PLACEHOLDERS := {"neon_sign": Color("FF5FA2"), "patio": Color("4FA3D9"), "stone_oven": Color("8C8378"),
	"menu_board": Color("2F3B33"), "critic_award": Color("E8B93A")}
static func placeholder(id: String) -> Texture2D:
	var look := id.trim_prefix("look_")
	if id.begins_with("look_") and LOOK_PLACEHOLDERS.has(look): return _disc(LOOK_PLACEHOLDERS[look], "look")
	var base := id.trim_prefix("well_").trim_suffix("_spoon").trim_suffix("_brush")
	if not PLACEHOLDERS.has(base): return null
	var shape := "well" if id.begins_with("well_") else "ring" if base == "cheese_crust" else "strip" if base == "bacon" else "disc"
	return _disc(PLACEHOLDERS[base], shape)

## A 144² picture: a disc of `color` with a darker rim and a light on it; a strip (bacon), a ring (the crust), on a tray's
## wooden well, or on a shop look's paper square.
static func _disc(color: Color, shape: String) -> Texture2D:
	const N := 144
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := Vector2(N, N) * 0.5
	for y in N:
		for x in N:
			var p := Vector2(x + 0.5, y + 0.5)
			var d := p.distance_to(c) / (N * 0.5)
			var out := Color(0, 0, 0, 0)
			match shape:
				"well", "look":
					var back := Color("C99A62") if shape == "well" else UiTokens.COLOR_SURFACE_PAPER
					if absf(p.x - c.x) < N * 0.47 and absf(p.y - c.y) < N * 0.47: out = back
					if d < 0.62: out = color.darkened(0.25)
					if d < 0.55: out = color
				"ring":
					if d < 0.92 and d > 0.7: out = color if d < 0.86 else color.darkened(0.25)
				"strip":
					if absf(p.y - c.y) < N * 0.16 and absf(p.x - c.x) < N * 0.44:
						out = color if absf(p.y - c.y) < N * 0.12 else color.darkened(0.25)
						if absf(p.y - c.y + N * 0.03) < N * 0.025: out = Color("F3D9C4")
				_:
					if d < 0.84: out = color.darkened(0.25)
					if d < 0.76: out = color
			if out.a > 0.0 and shape != "strip" and p.distance_to(c - Vector2(N, N) * 0.16) < N * 0.12: out = out.lerp(Color.WHITE, 0.3)
			img.set_pixel(x, y, out)
	return ImageTexture.create_from_image(img)

## The art's object for an ingredient: its tray (well), and the tool shown when it is picked.
static func well_of(kind: String, id: String) -> Texture2D:
	match kind:
		"sauce": return art("well_" + id)
		"cheese": return art("well_mozzarella")
		"topping", "season", "after", "crust": return art("well_" + id)
	return art("tray")

static func tool_art(kind: String, id: String) -> Texture2D:
	match kind:
		"sauce": return art("cream_spoon" if id == "cream" else "pesto_spoon" if id == "pesto" else "sauce_spoon")
		"cheese": return art("cheese_button")
		"topping", "season", "after", "crust": return art(id)
	return art("tray")

## The ingredient itself, small (the badge, the order card).
static func icon_of(kind: String, id: String) -> Texture2D:
	match kind:
		"sauce": return art("cream_brush" if id == "cream" else "pesto_brush" if id == "pesto" else "tomato_brush")
		"cheese": return art("mozzarella")
		"topping", "season", "after", "crust": return art(id)
	return null

static func ingredient_name(kind: String, id: String) -> String:
	match kind:
		"sauce": return Shop.SAUCE_NAMES.get(id, id.capitalize())
		"cheese": return "Cheese"
		"topping": return Shop.TOPPING_NAMES.get(id, id.capitalize())
		"season": return Shop.SEASONING_NAMES.get(id, id.capitalize())
		"after", "crust": return Shop.item_name(id)
	return id

# ---------------------------------------------------------------- looks
## The order's number as the ticket and the ORDER tag show it: its place in the shift (01 to 05, SEN-Q-763); an order
## from before the shifts, its order number.
static func number(order: Dictionary) -> String:
	var n := int(order.get("no", 0)) if int(order.get("no", 0)) >= 1 else int(order.get("id", 0))
	return "%02d" % n if n < 100 else str(n)

## The order slip's paper (surface/paper, e2 shadow) with the concept's warm edge along its foot (3).
static func paper(radius := UiTokens.RADIUS_LG) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = UiTokens.COLOR_SURFACE_PAPER
	b.set_corner_radius_all(int(radius))
	b.border_color = WARM_EDGE
	b.border_width_bottom = 3
	b.shadow_color = UiTokens.COLOR_SHADOW_CARD
	b.shadow_size = 12
	b.shadow_offset = Vector2(0, 4)
	b.anti_aliasing = true
	return b

## A small pill: an optional icon and one micro line.
static func pill(text: String, bg: Color, ink: Color, icon: Texture2D = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override(&"panel", UiStyleBox.make(bg, 11.0).with_margins(8, 2, 8, 2))
	var h := HBoxContainer.new()
	h.add_theme_constant_override(&"separation", 4)
	p.add_child(h)
	if icon != null: h.add_child(UiKit.icon(icon, 16))
	var l := UiKit.label(text, UiTokens.STYLE_TYPE_MICRO, ink)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	return p

## The Energy a call costs, the bell's and Next customer's chip: the Energy glyph and the number, 18 high.
static func energy_chip(n: int) -> Control:
	var c := Cost.new()
	c.n = n
	return c

class Cost extends Control:
	var n := 0
	func _ready() -> void:
		name = "Cost"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var f := UiKit.font(&"extrabold")
		custom_minimum_size = Vector2(26 + f.get_string_size(str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x, 18)
		size = custom_minimum_size
	func _draw() -> void:
		draw_style_box(UiStyleBox.make(UiTokens.COLOR_GLASS_FILL_STRONG, 9.0), Rect2(Vector2.ZERO, size))
		var bolt := P0Logic.icon("energy")
		if bolt != null: draw_texture_rect(bolt, Rect2(Vector2(5, 2), Vector2(14, 14)), false)
		draw_string(UiKit.font(&"extrabold"), Vector2(20, 13.5), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)

# ---------------------------------------------------------------- drawn glyphs
## A white tick in a disc.
static func tick(c: CanvasItem, at: Vector2, r: float, disc: Color) -> void:
	c.draw_circle(at, r, disc)
	c.draw_polyline(PackedVector2Array([at + Vector2(-r * 0.45, 0), at + Vector2(-r * 0.1, r * 0.38), at + Vector2(r * 0.5, -r * 0.35)]), Color.WHITE, 2.0, true)

## A white `!` in the orange disc.
static func bang(c: CanvasItem, at: Vector2, r: float) -> void:
	c.draw_circle(at, r, OFF)
	c.draw_line(at + Vector2(0, -r * 0.5), at + Vector2(0, r * 0.12), Color.WHITE, 2.2, true)
	c.draw_circle(at + Vector2(0, r * 0.45), 1.3, Color.WHITE)

## A receipt (the order ticket's glyph).
static func receipt(c: CanvasItem, at: Vector2, ink: Color) -> void:
	var r := Rect2(at - Vector2(6, 8), Vector2(12, 16))
	c.draw_rect(r, ink, false, 1.6)
	for i in 3: c.draw_line(r.position + Vector2(3, 4 + i * 4), r.position + Vector2(9, 4 + i * 4), ink, 1.4)

static func cloud(c: CanvasItem, at: Vector2, r: float, ink: Color) -> void:
	c.draw_circle(at + Vector2(-r * 0.5, r * 0.2), r * 0.5, ink)
	c.draw_circle(at + Vector2(r * 0.1, -r * 0.15), r * 0.62, ink)
	c.draw_circle(at + Vector2(r * 0.65, r * 0.25), r * 0.42, ink)
	c.draw_rect(Rect2(at + Vector2(-r * 0.5, r * 0.2), Vector2(r * 1.15, r * 0.48)), ink)

