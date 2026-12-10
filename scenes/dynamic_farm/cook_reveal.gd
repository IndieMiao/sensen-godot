extends Control
## The dish's quality reveal at collect (C-224; SEN-C-222 ① ⑤ and the three tiers, LOCK-20 增补 SEN-Q-360): the lid
## comes off, the plate rises from the pot to the middle (back-out), the stars stamp one after another and the tier's
## name lights — Perfect with gold rays and a short buzz, Good a small flash, Normal only the plate settling. The quality
## is the server's (the dish the collect put in the bag). A tap anywhere sends the plate on (`dismissed`).
signal dismissed

const Glyphs = preload("res://scenes/dynamic_farm/cook_glyphs.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")

const OUTLINE := 6
## The tiers' sounds (cook_minigame_fx.json sfx keys), Normal, Good, Perfect.
const SOUNDS := ["reveal_normal", "reveal_good", "reveal_perfect"]

var quality := 0
var dish := ""
var from := Vector2(180, 230)
var plate: Control
var _stars := 0.0       # stars stamped so far (0 … 2, eased)
var _rays := 0.0
var _word: Label
var _gone := false
var _shown_frame := -1  # the frame it appeared in: the collecting tap's own twin (touch + emulated mouse) lands here

func _init(dish_: String, quality_: int, from_: Vector2) -> void:
	dish = dish_
	quality = clampi(quality_, 0, 2)
	from = from_
	name = "Reveal"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

func _ready() -> void:
	_shown_frame = Engine.get_process_frames()
	var fx: Dictionary = Glyphs.fx().get("shell", {}).get("reveal", {})
	plate = _Plate.new(KitchenCopy.dish_icon(dish))
	plate.name = "Plate"
	add_child(plate)
	var center := size * Vector2(0.5, 0.42) if size.x > 0.0 else get_viewport_rect().size * Vector2(0.5, 0.42)
	plate.position = from - plate.size * 0.5
	plate.scale = Vector2.ONE * 0.5
	# Light tints of the tiers' colours on a dark outline: at least 3:1 on the dimmed scene (V-839: grey Normal was 1.23:1).
	_word = UiKit.label(KitchenCopy.QUALITY[quality], UiTokens.STYLE_TITLE_XB20, tier_color(quality))
	_word.add_theme_color_override(&"font_outline_color", Glyphs.color("reveal_outline", UiTokens.COLOR_SCRIM))
	_word.add_theme_constant_override(&"outline_size", OUTLINE)
	_word.name = "Tier"
	_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_word.modulate.a = 0.0
	add_child(_word)
	var title := UiKit.label(KitchenCopy.dish_name(dish), UiTokens.STYLE_C13_XB, Color.WHITE)
	title.name = "Dish"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(title)
	title.position = center + Vector2(-110, 70)
	title.size = Vector2(220, 20)
	_word.position = center + Vector2(-110, 124)
	_word.size = Vector2(220, 30)
	var tw := create_tween()
	tw.tween_interval(float(fx.get("lid_off_ms", 250)) / 1000.0)
	tw.tween_property(plate, "position", center - plate.size * 0.5, float(fx.get("plate_rise_ms", 350)) / 1000.0) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(plate, "scale", Vector2.ONE, float(fx.get("plate_rise_ms", 350)) / 1000.0)
	for i in quality:
		tw.tween_property(self, "_stars", float(i + 1), float(fx.get("star_stamp_ms", 180)) / 1000.0)
		tw.tween_interval(float(fx.get("star_gap_ms", 120)) / 1000.0)
	# C-692 (SEN-C-690 K15–K17): the tier's sound as its word lights (Normal: the plate just settled).
	tw.tween_callback(func(): Sfx.play(self, Glyphs.sound(SOUNDS[quality])))
	tw.tween_property(_word, "modulate:a", 1.0, 0.15)
	if quality == 2 and fx.get("perfect_rays", true):
		tw.tween_callback(func():
			if OS.has_feature("mobile"): Input.vibrate_handheld(int(fx.get("perfect_haptic_ms", 20))))
		tw.parallel().tween_property(self, "_rays", 1.0, 0.4)

## The tier word's colour (cook_minigame_fx.json colors.reveal_*).
static func tier_color(q: int) -> Color:
	return Glyphs.color(["reveal_normal", "reveal_good", "reveal_perfect"][clampi(q, 0, 2)], UiTokens.COLOR_TEXT_ON_DARK)

func _process(_dt: float) -> void: queue_redraw()

func _gui_input(e: InputEvent) -> void:
	if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
		accept_event()
		# The tap that collected the pot (W-849): its emulated mouse press arrives after the reveal is up.
		if Engine.get_process_frames() == _shown_frame: return
		dismiss()

## Sends the plate on once (a tap, or Back).
func dismiss() -> void:
	if _gone: return
	_gone = true
	dismissed.emit()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.45))
	if plate == null: return
	var c := plate.position + plate.size * 0.5
	if _rays > 0.0:
		var spin := Time.get_ticks_msec() * 0.0004
		for i in 12:
			var a := spin + TAU * i / 12.0
			draw_colored_polygon(PackedVector2Array([c, c + Vector2(cos(a - 0.08), sin(a - 0.08)) * 220.0 * _rays,
				c + Vector2(cos(a + 0.08), sin(a + 0.08)) * 220.0 * _rays]), Color(Glyphs.color("perfect"), 0.35))
	for i in 2:
		var at := c + Vector2((i - 0.5) * 40.0, 100.0)
		var lit := clampf(_stars - i, 0.0, 1.0)
		_star(at, 14.0 * (1.0 + 0.3 * (1.0 - lit) * float(lit > 0.0)), Glyphs.color("perfect") if lit > 0.0 else Color(1, 1, 1, 0.35))

func _star(at: Vector2, r: float, c: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + TAU * i / 10.0
		pts.append(at + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	draw_colored_polygon(pts, c)

## A white plate with the dish's icon on it.
class _Plate extends Control:
	var art: Texture2D
	func _init(art_: Texture2D) -> void:
		art = art_
		size = Vector2(120, 120)
		pivot_offset = size * 0.5
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		draw_circle(size * 0.5, 58.0, Color(1, 1, 1), true, -1.0, true)
		draw_arc(size * 0.5, 50.0, 0.0, TAU, 48, Color(0.9, 0.88, 0.84), 2.0, true)
		if art: draw_texture_rect(art, Rect2(size * 0.5 - Vector2(36, 36), Vector2(72, 72)), false)
