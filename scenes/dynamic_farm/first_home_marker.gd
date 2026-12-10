extends Control
## C-286 (playtest G01, SEN-C-285): the glowing ring over the house the dynamic farm map lights up for a player without a
## home (claim_controller.gd `example`). It rides on the camera like the place pins (geo_native_camera.gd geo_screen) and
## takes no input: a tap on it reaches the map, which picks the house under it as any building tap does. Gold, as the
## native map fills a claimable selected building (C-28). `burst()` is the celebration card's sparkle (G04).
## A world-side light marker, as LOCK-08 lets guidance be; not a MapDestination pin (LOCK-24 untouched).

## The ring on the house and the two pulses widening from it, every PULSE_S seconds (half a period apart).
const RING_R := 14.0
const RING_W := 3.0
const CORE_R := 5.0
const PULSE_R := 40.0
const PULSE_S := 1.6
const PULSE_ALPHA := 0.55
const GLOW := UiTokens.COLOR_GOLD
const CORE := UiTokens.COLOR_GOLD_DEEP
## The celebration's sparkle: BURST_DOTS dots fly BURST_DISTANCE px out from the hero and fade in BURST_S seconds.
const BURST_DOTS := 12
const BURST_DISTANCE := 96.0
const BURST_S := 0.7
## Gold, the primary (UiPalette, read when it bursts: SEN-C-687) and white.
static func burst_colors() -> Array: return [UiTokens.COLOR_GOLD, UiPalette.primary(), Color.WHITE]

var camera: Control
## The lit house's centre [lng, lat].
var center: Array = []
var _phase := 0.0

func _ready() -> void:
	name = "FirstHomeMarker"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

func show_at(at: Array, map_camera: Control) -> void:
	center = at; camera = map_camera
	visible = true
	queue_redraw()

## The house's screen point (this control's coordinates); Vector2.INF without one or past a tilted horizon.
func screen_point() -> Vector2:
	if camera == null or not camera.has_method("geo_screen") or center.size() != 2: return Vector2.INF
	return camera.geo_screen(float(center[0]), float(center[1]))

func _process(delta: float) -> void:
	if not visible: return
	_phase = fmod(_phase + delta / PULSE_S, 1.0)
	queue_redraw()

func _draw() -> void:
	var at := screen_point()
	if at == Vector2.INF or not Rect2(Vector2.ZERO, size).grow(PULSE_R).has_point(at): return
	for k in 2:
		var t := fmod(_phase + 0.5 * k, 1.0)
		var eased := 1.0 - pow(1.0 - t, 2.0)
		draw_circle(at, lerpf(RING_R, PULSE_R, eased), Color(GLOW, PULSE_ALPHA * (1.0 - t)))
	draw_circle(at, RING_R, Color(GLOW, 0.45))
	draw_arc(at, RING_R, 0.0, TAU, 48, Color.WHITE, RING_W, true)
	draw_circle(at, CORE_R, CORE)

## A one-off sparkle round `at` in `parent` (the celebration card's panel); the dots free themselves.
static func burst(parent: Control, at: Vector2) -> void:
	if parent == null or not parent.is_inside_tree(): return
	var colors := burst_colors()
	for i in BURST_DOTS:
		var dot := Panel.new()
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var side := 8.0 if i % 2 == 0 else 6.0
		var box := StyleBoxFlat.new()
		box.bg_color = colors[i % colors.size()]
		box.set_corner_radius_all(int(side))
		dot.add_theme_stylebox_override("panel", box)
		dot.size = Vector2(side, side)
		dot.position = at - dot.size * 0.5
		parent.add_child(dot)
		var angle := TAU * float(i) / float(BURST_DOTS)
		var to := dot.position + Vector2.from_angle(angle) * BURST_DISTANCE * (1.0 if i % 2 == 0 else 0.75)
		var t := dot.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_property(dot, "position", to, BURST_S)
		t.tween_property(dot, "modulate:a", 0.0, BURST_S).set_ease(Tween.EASE_IN)
		t.chain().tween_callback(dot.queue_free)
