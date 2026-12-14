extends Node2D
## The pizza on the bench and the peel (C-439; SEN-C-435 S02 / S03): SEN-C-441's dough, sauce, cheese and topping pieces
## laid out from a PizzaShop.Work. Its own coordinates: the dough's centre at 0, radius `radius` px; the work's are the
## dough's (x right, y up, radius 1).
## The dough (SEN-C-481, GEN-003): nothing on the board while it is a ball in its bowl; put on the board it is a ball,
## growing and losing its round shading as it is rolled out (`work.rolled`), the whole disc once flat.
## The sauce and the cheese (SEN-C-481, GEN-004, SEN-C-473#20) are drawn from the work's paint, the same RASTER² samples
## the server's cells are worked out from (a sample counts as painted at Work.PAINTED, and that is where the drawn edge
## runs): the sauce is coloured here, thicker inside and thin, the dough showing through, at its edge, streaked the way
## each stroke went; the cheese is the art's shreds. Neither edge is a clean line: a fine noise wobbles it either side of
## the painted line, as a spread sauce or a scattered handful would (the same everywhere: it moves no cell).
## Baking swaps the art's raw finishes for baked or burnt ones (bake_look); SEN-C-819: what goes on after the oven is
## drawn on its own layer over the scorch, its colours as they are however long the pizza baked. A half and half order
## has the dashed divider (neutral: both halves the same brightness, GEN-007). On the cutting board (SEN-C-440, C-435 §5) the cuts are drawn
## across the pizza and the guide lines not cut yet are dashed (set_cuts); a new cut flashes white once.
## SEN-C-483 (brick oven): each sector of the pizza browns on its own (set_sectors): the crust's edge in the sector's colour
## under the toppings, and a scorch over the top where it is past right. The whole node turns with the peel (`rotation`).

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const PIECES := "res://assets/pizzeria/service/pieces/%s.tres"
## The sauce and cheese layers' visible disc spans this much of their art square; the layer is sized so that disc covers
## the dough inside its rim (RIM of its radius). The dough's own disc fills DOUGH_DISC of its art square.
const LAYER_DISC := 0.84
const RIM := 0.9
const DOUGH_DISC := 0.98
## The dough as a ball, its radius against the rolled-out dough's (SEN-C-481).
const BALL_SCALE := 0.42
## A topping piece's size in dough radii (C-435: pepperoni about 30 px on the 260 dough).
const PIECE := 0.27
const DIVIDER := Color(1, 1, 1, 0.92)
## A cut is a dark groove with a light edge across the whole pizza; a guide line is dashed white at 0.35 (C-435 §5).
const CUT := Color(0.24, 0.14, 0.08, 0.7)
const CUT_EDGE := Color(1, 0.97, 0.9, 0.55)
const CUT_GUIDE := Color(1, 1, 1, 0.35)
## A cut runs across the pizza to this share of its radius (drawn, previewed and counted the same way, C-482).
const CUT_REACH := 0.98
## Each sauce's colours (SEN-C-481): where it is thin at the edge, its body, and its deeper streaks.
const SAUCE_LOOKS := {
	"tomato": [Color("D9583A"), Color("B92D1A"), Color("7E1B10")],
	"cream": [Color("FBF4E3"), Color("F1E5C8"), Color("D8C6A0")],
	"pesto": [Color("9CBF5E"), Color("6B9734"), Color("466B1F")],
}
## The sauces' looks by their code (the rules' order: tomato, cream, SEN-C-781's pesto).
const SAUCE_ORDER := ["tomato", "cream", "pesto"]
## C-808: cooked edge, body and filling follow the actual stroke. Width in dough radii.
const LINE_LOOKS := {
	"bacon": [Color("973C30"), Color("C9524A"), Color("FFD0A8"), 0.09],
	"balsamic": [Color("6B3A2E"), Color("3E2119"), Color("93543B"), 0.03],
	"cheese_crust": [Color("B96B2D"), Color("EFC25A"), Color("FFE5A0"), 0.12],
}
## How far the drawn edge wobbles either side of the painted line, in sample value (0.5 is the line): the sauce's
## smeared, the cheese's scattered more (SEN-C-473#20).
const SAUCE_RAGGED := 0.3
const CHEESE_RAGGED := 0.42

const MASKED := """
shader_type canvas_item;
// The work's paint (r: the sample's value, what is scored; g, b: the stroke's way as cos 2θ, sin 2θ).
uniform sampler2D mask : filter_linear;
uniform float span = 1.0;
uniform float turn = 0.0;
uniform vec2 tex_size = vec2(420.0);
// The painted line (Work.PAINTED) and how far the drawn edge wobbles round it.
uniform float painted = 0.5;
uniform float ragged = 0.3;
// 0: the sauce, coloured here; 1: the art's texture (the cheese).
uniform int mode = 0;
uniform vec4 thin_color : source_color = vec4(0.85, 0.35, 0.23, 1.0);
uniform vec4 body_color : source_color = vec4(0.73, 0.18, 0.1, 1.0);
uniform vec4 deep_color : source_color = vec4(0.5, 0.1, 0.06, 1.0);
// A tiling noise picture (noise_texture()): every wobble and streak is read from it, never worked out per pixel from
// large numbers (a hash like that turned to contour lines on a phone GPU's lower precision, SEN-C-481 W-1740).
uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
// The edge's noise, in the noise picture's repeats across the dough (the picture has 64 bumps across).
uniform float grain = 0.4;
uniform float seed = 0.0;
varying vec2 local;
varying vec4 tint;
void vertex() { local = VERTEX; tint = COLOR; }
float fbm(highp vec2 p) {
	return texture(noise, p).r * 0.62 + texture(noise, p * 2.13 + vec2(0.37, 0.71)).r * 0.38;
}
void fragment() {
	highp vec2 p = vec2(local.x * cos(turn) - local.y * sin(turn), local.x * sin(turn) + local.y * cos(turn));
	highp vec2 uv = p / tex_size * span + 0.5;
	vec4 m = texture(mask, uv);
	float edge = painted + (fbm(uv * grain + seed) - 0.5) * 2.0 * ragged;
	float shown = smoothstep(edge - 0.04, edge + 0.04, m.r);
	// Nothing past the dough's edge (the mask's border samples would otherwise smear out past it).
	shown *= 1.0 - smoothstep(0.995, 1.01, length(uv * 2.0 - 1.0));
	if (mode == 1) {
		COLOR.a *= shown;
	} else {
		vec2 way2 = m.gb * 2.0 - 1.0;
		float a = 0.5 * atan(way2.y, way2.x);
		vec2 along = vec2(cos(a), sin(a));
		// Streaks: fine noise smeared along the way the stroke went here (a few reads stepping along it, so a curved
		// stroke's streaks curve with it); blotches where it lies thicker or thinner.
		float streak = 0.0;
		for (int k = -3; k <= 3; k++) streak += texture(noise, (uv + along * float(k) * 0.016) * 0.9 + seed * 0.31).r;
		streak = clamp(0.5 + (streak / 7.0 - 0.5) * 2.0, 0.0, 1.0);
		float blot = fbm(uv * 0.11 + seed * 0.17);
		float thick = clamp((m.r - edge) / 0.3, 0.0, 1.0) * mix(0.55, 1.0, smoothstep(0.25, 0.65, blot));
		vec3 c = mix(thin_color.rgb, body_color.rgb, smoothstep(0.05, 0.7, thick));
		c = mix(c, deep_color.rgb, clamp((streak - 0.42) * 2.2, 0.0, 1.0) * 0.75 * thick);
		c = mix(c, thin_color.rgb, clamp((0.38 - streak) * 2.5, 0.0, 1.0) * 0.6);
		c += vec3(1.0, 0.92, 0.85) * pow(clamp(streak * 1.1, 0.0, 1.0), 6.0) * 0.28 * thick;
		COLOR = vec4(c * tint.rgb, shown * mix(0.55, 0.96, thick) * tint.a);
	}
}
"""

var radius := 130.0: set = set_radius
var work: Shop.Work
## The order is half and half: the dashed divider (the same for every tool, nothing dimmed: GEN-007, T-05).
var divider := false
## "raw", "baked", "over" or "burnt": which finishes show (bake_look).
var finish := "raw"
## The cuts made (line angles, degrees from +x anticlockwise, the dough's way) and the guide lines for the order.
var cuts: Array = []
var cut_guides: Array = []
## The newest cut's flash (1 → 0) and its line.
var flash := 0.0: set = set_flash
var flash_line := 0.0
## SEN-C-819: the ingredients that go on after the oven (the rules' `after`): a drawn one (the balsamic) is a stroke, not
## an "after" piece, so it is known by its id.
var after_ids: Array = []
## A piece being dragged (its action index): drawn by the page under the finger, not here.
var lifted := -1: set = set_lifted

var _dough: Sprite2D
var _ball: Node2D
var _sauce: Array[Sprite2D] = []
var _cheese: Array[Sprite2D] = []
var _pieces: Node2D
var _after: Node2D
var _cuts: Node2D
var _guide: Node2D
## SEN-C-753 (SEN-C-745 §5.5): the dashed placement hint for the ingredient in hand in its first uses: {id, where (cover,
## even, inner, outer), n (circles a half)}; {} draws none.
var hint := {}
var _hint: Node2D
## SEN-C-483: each sector's doneness (the oven's model, target OVEN_TARGET) and the two layers that show it.
var sectors: Array = []
var _crust: Node2D
var _scorch: Node2D
var _shader: Shader
var _textures := {}

func _init(sauce_kinds := 1) -> void:
	_shader = Shader.new()
	_shader.code = MASKED
	_ball = Ball.new()
	_ball.name = "BallShade"
	_ball.dough = self
	_ball.under = true
	add_child(_ball)
	_dough = Sprite2D.new()
	_dough.name = "Dough"
	_dough.texture = piece("dough_raw")
	add_child(_dough)
	var lit := Ball.new()
	lit.name = "BallLight"
	lit.dough = self
	add_child(lit)
	_crust = Sectors.new()
	_crust.name = "Crust"
	_crust.dough = self
	add_child(_crust)
	for code in sauce_kinds:
		var look: Array = SAUCE_LOOKS[SAUCE_ORDER[mini(code, SAUCE_ORDER.size() - 1)]]
		var s := _layer(["tomato_layer", "cream_layer"][mini(code, 1)], 0, SAUCE_RAGGED, code * 0.37)
		s.name = "Sauce%d" % (code + 1)
		var m := s.material as ShaderMaterial
		m.set_shader_parameter("thin_color", look[0])
		m.set_shader_parameter("body_color", look[1])
		m.set_shader_parameter("deep_color", look[2])
		_sauce.append(s)
	# The cheese art is a ring of shreds; a second, smaller and turned, fills its middle.
	for i in 2:
		var c := _layer("cheese_raw", 1, CHEESE_RAGGED, 0.53 + i * 0.29)
		c.name = "Cheese%d" % i
		(c.material as ShaderMaterial).set_shader_parameter("grain", 0.7)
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
	_after = Pieces.new()
	_after.name = "AfterPieces"
	_after.dough = self
	_after.after = true
	add_child(_after)
	_cuts = Cuts.new()
	_cuts.name = "Cuts"
	_cuts.dough = self
	add_child(_cuts)
	_guide = Guide.new()
	_guide.name = "Guide"
	_guide.dough = self
	add_child(_guide)
	_hint = Hint.new()
	_hint.name = "Hint"
	_hint.dough = self
	add_child(_hint)
	set_radius(radius)

static var _noise: Texture2D
## The paint's tiling noise picture (256², a bump about every 4 px), made once: the edges' wobble and the sauce's streaks
## and blotches all read it.
static func noise_texture() -> Texture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
		n.seed = 481
		n.frequency = 1.0 / 4.0
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.fractal_octaves = 3
		var image := n.get_seamless_image(256, 256)
		image.convert(Image.FORMAT_L8)
		image.generate_mipmaps()
		_noise = ImageTexture.create_from_image(image)
	return _noise

func piece(id: String) -> Texture2D:
	if not _textures.has(id):
		_textures[id] = load(PIECES % id) if ResourceLoader.exists(PIECES % id) else null
	return _textures[id]

## A paint layer: `mode` 0 the sauce (coloured by the shader; the art only sizes it), 1 the art's texture (the cheese);
## its edge wobbles `ragged` round the painted line, `seed` keeps layers from wobbling alike.
func _layer(art: String, mode: int, ragged: float, seed: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = piece(art)
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("ragged", ragged)
	m.set_shader_parameter("seed", seed)
	m.set_shader_parameter("painted", Shop.Work.PAINTED)
	m.set_shader_parameter("noise", noise_texture())
	s.material = m
	add_child(s)
	return s

func set_radius(v: float) -> void:
	radius = v
	if _dough == null: return
	_fit(_dough, 2.0 * radius / DOUGH_DISC * dough_scale())
	_dough.visible = work == null or work.dough != Shop.Work.BALL
	for s in _sauce: _fit(s, 2.0 * radius * RIM / LAYER_DISC)
	_fit(_cheese[0], 2.0 * radius * RIM / LAYER_DISC)
	_fit(_cheese[1], 2.0 * radius * RIM / LAYER_DISC * 0.55)
	_masks()
	redraw_pieces()
	_guide.queue_redraw()
	for b in [_ball, get_node_or_null(^"BallLight")]:
		if b != null: b.queue_redraw()

## The dough's size against the rolled-out dough: a ball (BALL_SCALE) growing evenly as it is rolled out; 1 once flat
## (and for a pizza from before the dough, SEN-C-481).
func dough_scale() -> float:
	if work == null or work.dough == Shop.Work.FLAT: return 1.0
	return lerpf(BALL_SCALE, 1.0, clampf(work.rolled, 0.0, 1.0))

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

## The work changed: the dough, the masks and the pieces again.
func show_work(w: Shop.Work) -> void:
	work = w
	set_radius(radius)
	if _hint != null: _hint.queue_redraw()

## The dashed hint for what is in hand ({} for none, SEN-C-753).
func set_hint(h: Dictionary) -> void:
	hint = h
	_hint.queue_redraw()

## Where the hint's circles go (dough coordinates): n a half, spread round each half (the inner ring's inside it, the outer
## ring's out by the rim), at two radii in turn so neighbours never overlap; the same spots the server takes as right.
## SEN-C-781: one a slice (n a half, in the middle of each slice of the order), one right in the middle (the burrata, a
## pile of arugula); the drawn ones have no circles (hint_lines).
static func hint_spots(where: String, n: int) -> Array:
	var out: Array = []
	if where in ["center", "pile"]: return [Vector2.ZERO]
	if where in ["stripes", "zigzag", "ring"]: return out
	var radii: Array = [0.28, 0.46] if where == "inner" else [0.66, 0.8] if where == "outer" else [0.6, 0.6] if where == "slices" \
		else [0.42, 0.66]
	for h in 2:
		for k in n:
			var a := deg_to_rad((90.0 if h == 0 else 270.0) + (k + 0.5) * 180.0 / n)
			out.append(Vector2(cos(a), sin(a)) * float(radii[k % 2]))
	return out

## SEN-C-781: the dashed lines the hint draws for a drawn ingredient (dough coordinates, [[from, to], …]): n parallel strips
## a half across it (bacon), three zigzags through the middle (the balsamic); the crust's ring is the rim's dashed circle.
static func hint_lines(where: String, n: int) -> Array:
	var out: Array = []
	match where:
		"stripes":
			for h in 2:
				for k in n:
					var y := -0.5 + (k + 0.5) * 1.0 / n
					var x0 := -0.85 if h == 0 else 0.15
					out.append([Vector2(x0, y), Vector2(x0 + 0.7, y)])
		"zigzag":
			for k in 3:
				var a := deg_to_rad(60.0 + 30.0 * k)
				out.append([Vector2(cos(a), sin(a)) * -0.7, Vector2(cos(a), sin(a)) * 0.7])
	return out

## Only the dough's rolling changed.
func show_dough() -> void:
	set_radius(radius)

## Only the paint changed (a stroke under way): the masks.
func show_paint() -> void:
	_masks()

## Only the toppings and pinches changed (a stroke being drawn).
func redraw_pieces() -> void:
	_pieces.queue_redraw()
	_after.queue_redraw()

func set_lifted(i: int) -> void:
	lifted = i
	if _pieces != null: redraw_pieces()

## SEN-C-819: the piece went on after the oven (a leaf, a shaving, the burrata, the balsamic's zigzag).
func after_piece(p: Dictionary) -> bool:
	return p.k == "after" or after_ids.has(str(p.get("id", "")))

func _masks() -> void:
	if work == null:
		for s in _sauce + _cheese: s.visible = false
		return
	for code in _sauce.size():
		_set_mask(_sauce[code], work.sauce_raster(code + 1), work.sauce_way)
	for c in _cheese: _set_mask(c, work.cheese)

## The raster as the layer's mask, a sample per texel (the shader's linear filter smooths it): red the sample's value
## (exactly what the cells are worked out from), green and blue the way of the strokes over it (the sauce's streaks).
func _set_mask(s: Sprite2D, raster: PackedFloat32Array, way := PackedVector2Array()) -> void:
	var n := Shop.RASTER
	var bytes := PackedByteArray()
	bytes.resize(n * n * 3)
	var any := false
	for i in n * n:
		var v := clampf(raster[i], 0.0, 1.0)
		bytes[i * 3] = int(v * 255.0)
		var w := way[i] if i < way.size() else Vector2(1, 0)
		bytes[i * 3 + 1] = int(round((w.x * 0.5 + 0.5) * 255.0))
		bytes[i * 3 + 2] = int(round((w.y * 0.5 + 0.5) * 255.0))
		if v > 0.0: any = true
	s.visible = any
	if not any: return
	var image := Image.create_from_data(n, n, false, Image.FORMAT_RGB8, bytes)
	s.set_meta("mask_image", image)
	var m := s.material as ShaderMaterial
	var tex = m.get_shader_parameter("mask")
	if tex is ImageTexture and (tex as ImageTexture).get_size() == Vector2(n, n): (tex as ImageTexture).update(image)
	else: m.set_shader_parameter("mask", ImageTexture.create_from_image(image))

## The finishes for where the baking is (PizzaShop.doneness, or "raw" before the oven): raw dough and cheese until the
## first bake is out, baked after it, a shade darker one bake over, the art's burnt crust and cheese past that. The shade
## is the sauce's and what was on the pizza in the oven; what goes on after it keeps its colours (SEN-C-819).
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

## The divider for a half and half order (on the bench), none elsewhere.
func set_divider(split: bool) -> void:
	divider = split
	_guide.queue_redraw()

## The painted mask a layer shows (the image its texture was last made from), for checks: "sauce1", "sauce2", "cheese".
func mask_image(layer: String) -> Image:
	var s: Sprite2D = _cheese[0] if layer == "cheese" else _sauce[int(layer.trim_prefix("sauce")) - 1]
	return s.get_meta("mask_image") as Image if s.visible and s.has_meta("mask_image") else null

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
## The toppings and pinches, in the order they were put down: those on the pizza in the oven, or (`after`, SEN-C-819)
## those put on after it, over the scorch and not shaded.
class Pieces extends Node2D:
	var dough: Node2D
	var after := false
	## The pieces this layer draws (not the one being dragged).
	func shown() -> Array:
		if dough.work == null: return []
		return dough.work.pieces.filter(func(p): return int(p.i) != dough.lifted and dough.after_piece(p) == after)
	func _draw() -> void:
		var side: float = dough.radius * PIECE
		for p: Dictionary in shown():
			if p.k == "line":
				draw_set_transform(Vector2.ZERO)  # Stroke points are in dough space, even after a rotated topping.
				_line(p)
				continue
			var at: Vector2 = dough.from_dough(Vector2(p.x, p.y))
			var tex: Texture2D = dough.piece(str(p.id))
			if tex == null: continue
			# A pinch has no stored rotation; turn successive pinches without changing the recipe or save.
			var angle := float(p.i) * 137.5 if p.k == "season" else float(p.r)
			draw_set_transform(at, deg_to_rad(angle), Vector2.ONE)
			# SEN-C-753 (SEN-C-745 call 16): a piece under the cheese shows through it, faded.
			draw_texture_rect(tex, Rect2(-side * 0.5, -side * 0.5, side, side), false, Color(1, 1, 1, 0.55) if p.get("u") == true else Color.WHITE)
		draw_set_transform(Vector2.ZERO)
	## SEN-C-781: a drawn stroke along its points, its edge under it (faded under the cheese).
	func _line(p: Dictionary) -> void:
		var pts := PackedVector2Array()
		for j in range(0, p.pts.size() - 1, 2): pts.append(dough.from_dough(Vector2(p.pts[j], p.pts[j + 1])))
		if pts.size() < 2: return
		var look: Array = LINE_LOOKS.get(p.id, LINE_LOOKS.bacon)
		var a := 0.55 if p.get("u") == true else 1.0
		var w: float = dough.radius * float(look[3])
		var edge := Color(look[0], a)
		var body := Color(look[1], a)
		var filling := Color(look[2], a)
		draw_polyline(pts, edge, w + 3.0, true)
		draw_polyline(pts, body, w, true)
		if p.id == "balsamic":
			for tip in [pts[0], pts[-1]]:
				draw_circle(tip, w * 0.64, body, true, -1.0, true)
			draw_polyline(pts, filling, w * 0.22, true)
		elif p.id == "cheese_crust":
			draw_polyline(pts, filling, w * 0.52, true)
		else:
			# Marbling bends along the rasher, independently of how often the input was sampled.
			var fat := PackedVector2Array()
			var distance := 0.0
			for i in pts.size():
				if i > 0: distance += pts[i].distance_to(pts[i - 1])
				var normal := pts[maxi(0, i - 1)].direction_to(pts[mini(i + 1, pts.size() - 1)]).orthogonal()
				fat.append(pts[i] + normal * w * (0.16 + 0.13 * sin(distance * 1.8 / maxf(w, 1.0))))
			draw_polyline(fat, filling, w * 0.24, true)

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

## The first uses' hint (SEN-C-745 call 19): the area the ingredient in hand goes in (a dashed ring: the face's edge for a
## sauce or the cheese, the inner ring's edge, the outer ring's), and a dashed circle a piece wide for each piece; a circle
## with a piece of it already there is gone. Only by what is in hand: the same whatever the order wants.
class Hint extends Node2D:
	var dough: Node2D
	const INK := Color(1, 1, 1, 0.85)
	func _draw() -> void:
		var h: Dictionary = dough.hint
		if h.is_empty() or dough.work == null or not dough.work.is_flat(): return
		var r: float = dough.radius
		var where := str(h.get("where", "cover"))
		match where:
			"cover": _dashed(Vector2.ZERO, r * 0.93, 3.0)
			"inner": _dashed(Vector2.ZERO, r * 0.55, 2.5)
			"outer": _dashed(Vector2.ZERO, r * 0.45, 2.5)
			"center": _dashed(Vector2.ZERO, r * 0.25, 2.5)
			"pile": _dashed(Vector2.ZERO, r * 0.45, 2.5)
			"ring": _dashed(Vector2.ZERO, r * 0.96, 3.0)
		if where in ["cover", "ring"]: return
		for l: Array in dough.hint_lines(where, int(h.get("n", 2))):
			_dashed_line(dough.from_dough(l[0]), dough.from_dough(l[1]), 2.5)
		var id := str(h.get("id", ""))
		var mine: Array = dough.work.pieces.filter(func(p): return str(p.id) == id)
		var side: float = PIECE * 0.5
		for at: Vector2 in dough.hint_spots(where, int(h.get("n", 5))):
			if mine.any(func(p): return Vector2(float(p.x), float(p.y)).distance_to(at) < side): continue
			_dashed(dough.from_dough(at), r * side, 2.0)
	func _dashed(c: Vector2, rad: float, w: float) -> void:
		var steps := maxi(12, int(rad / 3.0))
		for i in steps:
			if i % 2 == 1: continue
			draw_arc(c, rad, TAU * i / steps, TAU * (i + 1) / steps, 4, INK, w, true)
	func _dashed_line(a: Vector2, b: Vector2, w: float) -> void:
		var n := maxi(2, int(a.distance_to(b) / 10.0))
		for i in n:
			if i % 2 == 0: draw_line(a.lerp(b, float(i) / n), a.lerp(b, float(i + 1) / n), INK, w, true)

## The half-and-half divider: a dashed line down the rolled-out dough's middle, both halves as bright as each other.
class Guide extends Node2D:
	var dough: Node2D
	func _draw() -> void:
		var r: float = dough.radius
		if dough.divider and dough.work != null and dough.work.is_flat():
			var y := -r * RIM
			while y < r * RIM:
				draw_line(Vector2(0, y), Vector2(0, minf(y + 8.0, r * RIM)), DIVIDER, 2.5, true)
				y += 13.0

## The dough as a ball (SEN-C-481): its shadow on the board (`under`, drawn before the dough) or the light on its top and
## the shade round its foot (over it), fading out as it is rolled out; nothing once flat.
class Ball extends Node2D:
	var dough: Node2D
	var under := false
	func _draw() -> void:
		var w = dough.work
		if w == null or w.dough == Shop.Work.BALL or w.dough == Shop.Work.FLAT: return
		var plump := 1.0 - clampf(float(w.rolled), 0.0, 1.0)
		var r: float = dough.radius * dough.dough_scale()
		if under:
			draw_circle(Vector2(r * 0.06, r * 0.14), r * 1.02, Color(0.16, 0.09, 0.04, 0.3 * plump))
			return
		draw_arc(Vector2.ZERO, r * 0.86, 0.0, TAU, 64, Color(0.55, 0.38, 0.22, 0.22 * plump), r * 0.2, true)
		draw_circle(Vector2(-r * 0.28, -r * 0.32), r * 0.42, Color(1, 0.98, 0.92, 0.2 * plump))
		draw_circle(Vector2(-r * 0.34, -r * 0.4), r * 0.18, Color(1, 1, 1, 0.22 * plump))
