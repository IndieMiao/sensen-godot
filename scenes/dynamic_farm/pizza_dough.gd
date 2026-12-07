extends Node2D
## The pizza on the bench and the peel (C-439; SEN-C-435 S02 / S03): SEN-C-441's dough, sauce, cheese and topping pieces
## laid out from a PizzaShop.Work. The sauce and the cheese are the art's whole-pizza layers shown through the work's
## paint (its RASTER² samples as a soft mask), so a stroke shows where it went; the toppings are the art's pieces at
## serving size; each seasoning pinch uses its own SEN-C-445 piece from the same camera.
## Its own coordinates: the dough's centre at 0, radius `radius` px; the work's are the dough's (x right, y up, radius 1).
## Baking swaps the art's raw finishes for baked or burnt ones (bake_look). The half divider and the dimmed half are the
## spec's §3.2 guide, drawn over everything. On the cutting board (SEN-C-440, C-435 §5) the cuts are drawn across the
## pizza and the guide lines not cut yet are dashed (set_cuts); a new cut flashes white once.
## SEN-C-483 (brick oven): each sector of the pizza browns on its own (set_sectors): the crust's edge in the sector's colour
## under the toppings, and a scorch over the top where it is past right. The whole node turns with the peel (`rotation`).

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const PIECES := "res://assets/pizzeria/service/pieces/%s.tres"
## The sauce and cheese layers' visible disc spans this much of their art square; the layer is sized so that disc covers
## the dough inside its rim (RIM of its radius). The dough's own disc fills DOUGH_DISC of its art square.
const LAYER_DISC := 0.84
const RIM := 0.9
const DOUGH_DISC := 0.98
## A topping piece's size in dough radii (C-435: pepperoni about 30 px on the 260 dough).
const PIECE := 0.27
const DIM := Color(0.09, 0.08, 0.06, 0.25)
const DIVIDER := Color(1, 1, 1, 0.92)
## A cut is a dark groove with a light edge across the whole pizza; a guide line is dashed white at 0.35 (C-435 §5).
const CUT := Color(0.24, 0.14, 0.08, 0.7)
const CUT_EDGE := Color(1, 0.97, 0.9, 0.55)
const CUT_GUIDE := Color(1, 1, 1, 0.35)
## A cut runs across the pizza to this share of its radius (drawn, previewed and counted the same way, C-482).
const CUT_REACH := 0.98

const MASKED := """
shader_type canvas_item;
uniform sampler2D mask : filter_linear;
uniform float span = 1.0;
uniform float turn = 0.0;
uniform vec2 tex_size = vec2(420.0);
varying vec2 local;
void vertex() { local = VERTEX; }
void fragment() {
	vec2 p = vec2(local.x * cos(turn) - local.y * sin(turn), local.x * sin(turn) + local.y * cos(turn));
	vec2 uv = p / tex_size * span + 0.5;
	float m = texture(mask, uv).r;
	COLOR.a *= smoothstep(0.32, 0.62, m);
}
"""

var radius := 130.0: set = set_radius
var work: Shop.Work
## The halves dimmed for the current tool (C-435 §3.2) and whether the order is half and half (the divider).
var dim_halves: Array = []
var divider := false
## "raw", "baked", "over" or "burnt": which finishes show (bake_look).
var finish := "raw"
## The cuts made (line angles, degrees from +x anticlockwise, the dough's way) and the guide lines for the order.
var cuts: Array = []
var cut_guides: Array = []
## The newest cut's flash (1 → 0) and its line.
var flash := 0.0: set = set_flash
var flash_line := 0.0

var _dough: Sprite2D
var _sauce: Array[Sprite2D] = []
var _cheese: Array[Sprite2D] = []
var _pieces: Node2D
var _cuts: Node2D
var _guide: Node2D
## SEN-C-483: each sector's doneness (the oven's model, target OVEN_TARGET) and the two layers that show it.
var sectors: Array = []
var _crust: Node2D
var _scorch: Node2D
var _shader: Shader
var _textures := {}

func _init(sauce_kinds := 1) -> void:
	_shader = Shader.new()
	_shader.code = MASKED
	_dough = Sprite2D.new()
	_dough.name = "Dough"
	_dough.texture = piece("dough_raw")
	add_child(_dough)
	_crust = Sectors.new()
	_crust.name = "Crust"
	_crust.dough = self
	add_child(_crust)
	for code in sauce_kinds:
		var s := _layer(["tomato_layer", "cream_layer"][mini(code, 1)])
		s.name = "Sauce%d" % (code + 1)
		_sauce.append(s)
	# The cheese art is a ring of shreds; a second, smaller and turned, fills its middle.
	for i in 2:
		var c := _layer("cheese_raw")
		c.name = "Cheese%d" % i
		if i == 1: c.rotation_degrees = 90.0
		_cheese.append(c)
	_pieces = Pieces.new()
	_pieces.name = "Pieces"
	_pieces.dough = self
	add_child(_pieces)
	_scorch = Sectors.new()
	_scorch.name = "Scorch"
	_scorch.dough = self
	_scorch.over = true
	add_child(_scorch)
	_cuts = Cuts.new()
	_cuts.name = "Cuts"
	_cuts.dough = self
	add_child(_cuts)
	_guide = Guide.new()
	_guide.name = "Guide"
	_guide.dough = self
	add_child(_guide)
	set_radius(radius)

func piece(id: String) -> Texture2D:
	if not _textures.has(id):
		_textures[id] = load(PIECES % id) if ResourceLoader.exists(PIECES % id) else null
	return _textures[id]

func _layer(art: String) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = piece(art)
	var m := ShaderMaterial.new()
	m.shader = _shader
	s.material = m
	add_child(s)
	return s

func set_radius(v: float) -> void:
	radius = v
	if _dough == null: return
	_fit(_dough, 2.0 * radius / DOUGH_DISC)
	for s in _sauce: _fit(s, 2.0 * radius * RIM / LAYER_DISC)
	_fit(_cheese[0], 2.0 * radius * RIM / LAYER_DISC)
	_fit(_cheese[1], 2.0 * radius * RIM / LAYER_DISC * 0.55)
	_masks()
	_pieces.queue_redraw()
	_guide.queue_redraw()

## Scales a sprite so its texture is `px` wide, and tells its mask how much of the dough it spans and how it is turned
## (the mask is the dough's, read where each of the layer's points lands).
func _fit(s: Sprite2D, px: float) -> void:
	if s.texture == null: return
	var w := float(s.texture.get_width())
	s.scale = Vector2.ONE * px / w
	if s.material is ShaderMaterial:
		var m := s.material as ShaderMaterial
		m.set_shader_parameter("tex_size", s.texture.get_size())
		m.set_shader_parameter("span", px / (2.0 * radius))
		m.set_shader_parameter("turn", s.rotation)

## The work changed: masks and pieces again.
func show_work(w: Shop.Work) -> void:
	work = w
	_masks()
	_pieces.queue_redraw()

## Only the paint changed (a stroke under way): the masks.
func show_paint() -> void:
	_masks()

func _masks() -> void:
	if work == null:
		for s in _sauce + _cheese: s.visible = false
		return
	for code in _sauce.size():
		_set_mask(_sauce[code], work.sauce_raster(code + 1))
	for c in _cheese: _set_mask(c, work.cheese)

## The raster as the layer's mask (a sample per texel, the shader's linear filter smooths it).
func _set_mask(s: Sprite2D, raster: PackedFloat32Array) -> void:
	var n := Shop.RASTER
	var bytes := PackedByteArray()
	bytes.resize(n * n)
	var any := false
	for i in n * n:
		var v := clampf(raster[i], 0.0, 1.0)
		bytes[i] = int(v * 255.0)
		if v > 0.0: any = true
	s.visible = any
	if not any: return
	var image := Image.create_from_data(n, n, false, Image.FORMAT_L8, bytes)
	var m := s.material as ShaderMaterial
	var tex = m.get_shader_parameter("mask")
	if tex is ImageTexture and (tex as ImageTexture).get_size() == Vector2(n, n): (tex as ImageTexture).update(image)
	else: m.set_shader_parameter("mask", ImageTexture.create_from_image(image))

## The finishes for where the baking is (PizzaShop.doneness, or "raw" before the oven): raw dough and cheese until the
## first bake is out, baked after it, a shade darker one bake over, the art's burnt crust and cheese past that.
func bake_look(look: String) -> void:
	finish = look
	_dough.texture = piece("dough_raw" if look == "raw" else "dough_burnt" if look == "burnt" else "dough_baked")
	var cheese_art := "cheese_raw" if look == "raw" else "cheese_burnt" if look == "burnt" else "cheese_baked"
	for c in _cheese: c.texture = piece(cheese_art)
	var shade := Color.WHITE if look in ["raw", "right", "baked"] else Color(0.86, 0.8, 0.74) if look == "over" else Color(0.62, 0.55, 0.5)
	for s in _sauce: s.modulate = shade
	_pieces.modulate = shade
	set_radius(radius)

## The brick oven's sectors (their doneness, [] for none): sector k is centred on 360k/n degrees, the dough's way.
func set_sectors(list: Array) -> void:
	sectors = list
	_crust.queue_redraw()
	_scorch.queue_redraw()

## A sector's colour for its doneness (100 just right): none while raw, golden to right, browner past it, dark burnt.
static func sector_color(d: float) -> Color:
	if d <= 40.0: return Color(0.79, 0.54, 0.24, 0.0)
	if d <= 100.0: return Color(0.79, 0.54, 0.24, 0.55 * (d - 40.0) / 60.0)
	if d <= 125.0: return Color(0.79, 0.54, 0.24, 0.55).lerp(Color(0.54, 0.29, 0.12, 0.75), (d - 100.0) / 25.0)
	return Color(0.54, 0.29, 0.12, 0.75).lerp(Color(0.23, 0.13, 0.08, 0.9), clampf((d - 125.0) / 15.0, 0.0, 1.0))

## A point in this node's space as the dough's (x right, y up, radius 1).
func to_dough(local: Vector2) -> Vector2:
	return Vector2(local.x, -local.y) / radius

func from_dough(p: Vector2) -> Vector2:
	return Vector2(p.x, -p.y) * radius

## The point is on the dough (inside its rim).
func on_dough(local: Vector2) -> bool:
	return to_dough(local).length() <= 1.0

func set_guide(halves: Array, split: bool) -> void:
	dim_halves = halves
	divider = split
	_guide.queue_redraw()

## The cuts and the order's guide lines (both [] off the cutting board).
func set_cuts(lines: Array, guides: Array) -> void:
	cuts = lines
	cut_guides = guides
	_cuts.queue_redraw()

## The cut along `line` flashes white (C-435 §5: the snapped cut's light sweep).
func flash_cut(line: float) -> void:
	flash_line = line
	var tw := create_tween()
	tw.tween_method(set_flash, 1.0, 0.0, 0.32)

func set_flash(v: float) -> void:
	flash = v
	if _cuts != null: _cuts.queue_redraw()

## The ends of the cut along `line` (degrees, the dough's way) in this node's space: the one straight line across the
## pizza that is drawn, previewed while the finger is down and counted (C-482, GEN-012).
func cut_ends(line: float) -> Array:
	var dir := Vector2(cos(deg_to_rad(line)), -sin(deg_to_rad(line))) * radius * CUT_REACH
	return [-dir, dir]
## The sectors' browning (SEN-C-483): under the toppings the crust's edge (radius 0.84–1) in each sector's colour; `over`
## the whole sector darkened where it is past right.
class Sectors extends Node2D:
	var dough: Node2D
	var over := false
	func _draw() -> void:
		var list: Array = dough.sectors
		var n := list.size()
		if n == 0: return
		var r: float = dough.radius
		var span := TAU / n
		for k in n:
			var d := float(list[k])
			var c: Color = dough.sector_color(d)
			if over:
				if d <= 100.0: continue
				c.a = clampf((d - 100.0) / 40.0, 0.0, 1.0) * 0.45
			if c.a <= 0.0: continue
			# The dough's angles run anticlockwise with y up; the canvas's y is down.
			var a0 := -(k * span) - span * 0.5
			var pts := PackedVector2Array()
			var steps := 8
			var outer := r * 0.99
			var inner := 0.0 if over else r * 0.84
			for i in steps + 1: pts.append(Vector2(cos(a0 + span * i / steps), sin(a0 + span * i / steps)) * outer)
			for i in range(steps, -1, -1): pts.append(Vector2(cos(a0 + span * i / steps), sin(a0 + span * i / steps)) * inner)
			if over: pts = PackedVector2Array([Vector2.ZERO] + Array(pts.slice(0, steps + 1)))
			draw_colored_polygon(pts, c)
## The toppings and pinches, in the order they were put down.
class Pieces extends Node2D:
	var dough: Node2D
	## A piece being dragged (its action index): drawn by the page under the finger, not here.
	var lifted := -1
	func _draw() -> void:
		if dough.work == null: return
		var side: float = dough.radius * PIECE
		for p: Dictionary in dough.work.pieces:
			if int(p.i) == lifted: continue
			var at: Vector2 = dough.from_dough(Vector2(p.x, p.y))
			var tex: Texture2D = dough.piece(str(p.id))
			if tex == null: continue
			# A pinch has no stored rotation; turn successive pinches without changing the recipe or save.
			var angle := float(p.i) * 137.5 if p.k == "season" else float(p.r)
			draw_set_transform(at, deg_to_rad(angle), Vector2.ONE)
			draw_texture_rect(tex, Rect2(-side * 0.5, -side * 0.5, side, side), false)
		draw_set_transform(Vector2.ZERO)

## The cuts across the pizza and the dashed guide lines not cut yet (C-435 §5).
class Cuts extends Node2D:
	var dough: Node2D
	func _draw() -> void:
		var r: float = dough.radius * CUT_REACH
		for g in dough.cut_guides:
			if dough.cuts.any(func(c): return absf(fposmod(float(c) - float(g) + 90.0, 180.0) - 90.0) <= 3.0): continue
			var dir := _dir(float(g))
			var s := -r
			while s < r:
				draw_line(dir * s, dir * minf(s + 9.0, r), CUT_GUIDE, 2.5, true)
				s += 15.0
		for c in dough.cuts:
			var ends: Array = dough.cut_ends(float(c))
			var side := Vector2(-_dir(float(c)).y, _dir(float(c)).x)
			draw_line(ends[0] + side, ends[1] + side, CUT_EDGE, 2.0, true)
			draw_line(ends[0], ends[1], CUT, 2.5, true)
		if dough.flash > 0.0:
			var ends: Array = dough.cut_ends(dough.flash_line)
			draw_line(ends[0], ends[1], Color(1, 1, 1, 0.85 * dough.flash), 6.0, true)
	## A line's direction in this node's space (y down; the line's angle is the dough's, y up).
	func _dir(deg: float) -> Vector2:
		return Vector2(cos(deg_to_rad(deg)), -sin(deg_to_rad(deg)))

## The half-and-half guide: the dimmed half and the dashed divider.
class Guide extends Node2D:
	var dough: Node2D
	func _draw() -> void:
		var r: float = dough.radius
		for h in dough.dim_halves:
			var pts := PackedVector2Array([Vector2.ZERO])
			var from := PI * 0.5 if h == "L" else -PI * 0.5
			for k in 33: pts.append(Vector2.from_angle(from + PI * k / 32.0) * r * RIM)
			draw_colored_polygon(pts, DIM)
		if dough.divider:
			var y := -r * RIM
			while y < r * RIM:
				draw_line(Vector2(0, y), Vector2(0, minf(y + 8.0, r * RIM)), DIVIDER, 2.5, true)
				y += 13.0
