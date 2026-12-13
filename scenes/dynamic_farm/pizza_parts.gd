extends RefCounted
## The small pieces of the pizza shift's page (C-439; SEN-C-435 v2 §1–§6), drawn with the UI v3 tokens over SEN-C-441's
## art: the bench objects that act as buttons (Tool), the ingredient trays (Tray), the dough bowl (DoughBowl; SEN-C-481,
## its bin gone with SEN-C-694), the order ticket (Ticket), the step dots (Steps), the waiting bubble (Bubble), the heat
## gauge and bake stamps (Heat), the slices cut and the box's card (SliceGoal, BoxCard; SEN-C-440), the arrow to drag
## along (DragArrow), a cut's line (Trail) and the offline mark (Offline). None of them shows what the order asks for (SEN-C-480, GEN-008,
## T-05): the customer says it. Each is plain Control code; the page lays them out.

const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Art = preload("res://scenes/dynamic_farm/pizza_art.gd")

## A bench object that acts as a button (C-435 §1.3): the object 72 in an 88 hit area, its name in a pill under it.
## `selected` enlarges it and lights the pill; `recommended` bobs it and lights the pill (the next step is ready; SEN-C-694:
## no ring or glow round it);
## `disabled` greys it (a press still emits `refused`, the caller shakes it and says why).
class Tool extends Control:
	signal pressed
	signal refused
	const SIDE := 72.0
	const HIT := 88.0
	const PILL_H := 30.0
	var texture: Texture2D: set = set_texture
	var text := "": set = set_text
	var selected := false: set = set_selected
	var recommended := false: set = set_recommended
	var disabled := false: set = set_disabled
	## The Energy it costs (Open shop, SEN-C-479: `Open shop ⚡40` in its pill); 0 none.
	var cost := 0: set = set_cost
	var _label: Label
	var _bob := 0.0
	var _glow := 0.0
	var _press := 1.0
	func _init(tex: Texture2D = null, text_ := "") -> void:
		texture = tex
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(maxf(HIT, 96.0), HIT + PILL_H - 4.0)
		_label = UiKit.label(text_, UiTokens.STYLE_TYPE_BUTTON_ON_ACTION, UiTokens.COLOR_TEXT_ON_DARK)
		_label.name = "Label"
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.add_theme_color_override(&"font_outline_color", Color(0.12, 0.1, 0.07, 0.85))
		_label.add_theme_constant_override(&"outline_size", 3)
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_label)
		text = text_
	func set_texture(v: Texture2D) -> void: texture = v; queue_redraw()
	func set_text(v: String) -> void:
		text = v
		if _label: _label.text = v; _place_label()
	func set_selected(v: bool) -> void: selected = v; queue_redraw()
	func set_cost(v: int) -> void:
		cost = v
		if _label: _place_label()
		queue_redraw()
	func _cost_w() -> float:
		return 0.0 if cost <= 0 else 30.0 + UiKit.font(&"extrabold").get_string_size(str(cost), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	func set_recommended(v: bool) -> void: recommended = v; set_process(v); queue_redraw()
	func set_disabled(v: bool) -> void:
		disabled = v
		modulate = Color(1, 1, 1, 1) if not v else Color(0.72, 0.72, 0.72, 0.9)
		queue_redraw()
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED: _place_label()
	func _place_label() -> void:
		var w := _label.get_combined_minimum_size().x + 32.0
		_label.size = Vector2(w, PILL_H)
		_label.position = Vector2((size.x - w - _cost_w()) * 0.5, size.y - PILL_H)
	func _process(delta: float) -> void:
		_bob += delta * TAU / (UiTokens.MOTION_DURATION_LOOP_BOB_MS / 1000.0)
		queue_redraw()
	func _draw() -> void:
		var c := Vector2(size.x * 0.5, (size.y - PILL_H) * 0.5 + 2.0)
		var lift := -4.0 * (0.5 + 0.5 * sin(_bob)) if recommended else 0.0
		if texture != null:
			var s := SIDE * (1.06 if selected else 1.0) * _press
			draw_texture_rect(texture, Rect2(c + Vector2(-s * 0.5, -s * 0.5 + lift), Vector2(s, s)), false)
		var w := _label.size.x + _cost_w()
		var pill := Rect2(Vector2((size.x - w) * 0.5, size.y - PILL_H), Vector2(w, PILL_H))
		var on := (selected or recommended) and not disabled
		draw_style_box(UiStyleBox.make(UiPalette.primary() if on else UiTokens.COLOR_GLASS_FILL_STRONG, PILL_H * 0.5), pill)
		if cost > 0:
			var chip := Rect2(Vector2(pill.end.x - _cost_w() - 2, pill.position.y + 6), Vector2(_cost_w() - 6, PILL_H - 12))
			draw_style_box(UiStyleBox.make(UiTokens.COLOR_GLASS_FILL_STRONG, chip.size.y * 0.5), chip)
			var bolt := P0Logic.icon("energy")
			if bolt != null: draw_texture_rect(bolt, Rect2(chip.position + Vector2(4, 2), Vector2(14, 14)), false)
			draw_string(UiKit.font(&"extrabold"), chip.position + Vector2(19, 13.5), str(cost), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		var down: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch
		if not down: return
		if e.pressed:
			_press = 0.94; queue_redraw()
		else:
			_press = 1.0; queue_redraw()
			if Rect2(Vector2.ZERO, size).grow(8.0).has_point(e.position):
				if disabled:
					UiMotion.shake(self); refused.emit()
				else: pressed.emit()
		accept_event()

## An ingredient's tray on the bench rail (C-435 §3.1; SEN-C-481, GEN-003 / GEN-009): only the ingredient, no count, tick
## or progress. A tap takes the ingredient up (`picked`; the page puts it back on a second tap); the one in hand is lifted
## out of its well (`picked_now`: it rises over the well with its shadow under it; SEN-C-694: no frame round the well). A drag out of any tray (`dragged`,
## with the finger) takes it straight to the pizza: a topping laid where it is let go, sauce or cheese spread along the way.
class Tray extends Control:
	signal picked
	signal dragged(at: Vector2)
	signal dropped(at: Vector2)
	const WELL := 56.0
	## The room over the well the lifted ingredient rises into (the row's height is kept as C-439 laid it out).
	const LIFT_ROOM := 40.0
	## How high the ingredient in hand rises, and how long it takes.
	const LIFT := 14.0
	const LIFT_S := 0.12
	## How far the lift's easing (TRANS_BACK, out) overshoots 1.
	const LIFT_PEAK := 1.1
	var kind := ""
	var id := ""
	## The well's side (C-499: smaller when the trays take two rows); the page sizes the tray to it.
	var well := WELL: set = set_well
	var picked_now := false: set = set_picked_now
	## 0 resting, 1 lifted (eased between).
	var lift := 0.0: set = set_lift
	var _down := Vector2.INF
	var _dragging := false
	var _tween: Tween
	func _init(kind_: String, id_: String) -> void:
		kind = kind_
		id = id_
		name = "Tray_%s" % id_
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(WELL, WELL + LIFT_ROOM + 6.0)
	func set_well(v: float) -> void: well = v; queue_redraw()
	func set_picked_now(v: bool) -> void:
		if v == picked_now: return
		picked_now = v
		if not is_inside_tree():
			lift = 1.0 if v else 0.0
			return
		if _tween != null: _tween.kill()
		_tween = create_tween()
		_tween.tween_property(self, "lift", 1.0 if v else 0.0, LIFT_S).set_trans(Tween.TRANS_BACK if v else Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	func set_lift(v: float) -> void: lift = v; queue_redraw()
	func _well_rect() -> Rect2: return Rect2(Vector2((size.x - well) * 0.5, size.y - well), Vector2(well, well))
	## The ingredient in hand at `at` lifted (1 up): its side and its rect in the tray. It rises LIFT (scaled to the well)
	## but never past the tray's top (C-506: the trays in two rows leave less room over the well, and the lower row's
	## lifted ingredient stays under the upper row).
	func held_rect(at: float) -> Rect2:
		var side := well * 0.6 * (1.0 + 0.12 * at)
		var c := _well_rect().get_center()
		var rise := minf(LIFT * well / WELL, maxf(0.0, c.y - side * 0.5)) * at
		return Rect2(c - Vector2(side, side) * 0.5 - Vector2(0, rise), Vector2(side, side))
	## The lifted ingredient's top in the tray at its highest (the lift's overshoot included).
	func held_top() -> float: return held_rect(LIFT_PEAK).position.y
	func _draw() -> void:
		var rect := _well_rect()
		var tex := Art.well_of(kind, id)
		if tex != null: draw_texture_rect(tex, rect, false)
		if lift <= 0.01: return
		# The ingredient in hand, up out of its well: its shadow on the well, it over it, a little larger.
		var c := rect.get_center()
		var held := Art.tool_art(kind, id)
		if held == null: return
		var up := held_rect(lift)
		draw_set_transform(c + Vector2(2, 8), 0.0, Vector2(1.0, 0.4))
		draw_circle(Vector2.ZERO, up.size.x * 0.36, Color(0, 0, 0, 0.16 * lift))
		draw_set_transform(Vector2.ZERO)
		draw_texture_rect(held, up, false)
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
			if e.pressed:
				_down = e.position; _dragging = false
			else:
				if _dragging: dropped.emit(get_global_transform_with_canvas() * e.position)
				elif _down != Vector2.INF: picked.emit()
				_down = Vector2.INF; _dragging = false
			accept_event()
		elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and _down != Vector2.INF:
			if _dragging or e.position.distance_to(_down) > 10.0:
				_dragging = true
				dragged.emit(get_global_transform_with_canvas() * e.position)
			accept_event()

## The dough bowl at the foot of the bench (SEN-C-481, GEN-003): a ball of dough in it while the pizza has not started.
## A drag takes the ball out (`dragged` / `dropped` with the finger, the page puts it on the board); a tap does the same
## in one go (`tapped`). Empty, it takes no touches.
class DoughBowl extends Control:
	signal dragged(at: Vector2)
	signal dropped(at: Vector2)
	signal tapped
	const SIDE := 76.0
	var full := true: set = set_full
	var _down := Vector2.INF
	var _dragging := false
	func _init() -> void:
		name = "DoughBowl"
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(SIDE, SIDE)
		size = custom_minimum_size
	func set_full(v: bool) -> void:
		full = v
		mouse_filter = Control.MOUSE_FILTER_STOP if v else Control.MOUSE_FILTER_IGNORE
		queue_redraw()
	## The ball's centre (local), where a drag starts from.
	func ball_center() -> Vector2: return size * 0.5 - Vector2(0, 4)
	func _draw() -> void:
		var c := size * 0.5
		draw_set_transform(c + Vector2(0, SIDE * 0.3), 0.0, Vector2(1.0, 0.36))
		draw_circle(Vector2.ZERO, SIDE * 0.44, Color(0, 0, 0, 0.22))
		draw_set_transform(Vector2.ZERO)
		var bowl := Art.art("tray")
		if bowl != null: draw_texture_rect(bowl, Rect2(c - Vector2(SIDE, SIDE) * 0.5, Vector2(SIDE, SIDE)), false)
		if full and not _dragging: draw_ball(self, ball_center(), SIDE * 0.3)
	## A ball of dough of radius r at `at` (the bowl's, and the one under the finger).
	static func draw_ball(ci: CanvasItem, at: Vector2, r: float) -> void:
		var tex := Art.art("dough_raw")
		ci.draw_circle(at + Vector2(r * 0.08, r * 0.16), r * 1.02, Color(0.16, 0.09, 0.04, 0.3))
		if tex != null: ci.draw_texture_rect(tex, Rect2(at - Vector2(r, r) / 0.98, Vector2(r, r) * 2.0 / 0.98), false)
		ci.draw_arc(at, r * 0.86, 0.0, TAU, 48, Color(0.55, 0.38, 0.22, 0.22), r * 0.2, true)
		ci.draw_circle(at + Vector2(-r * 0.28, -r * 0.32), r * 0.42, Color(1, 0.98, 0.92, 0.2))
		ci.draw_circle(at + Vector2(-r * 0.34, -r * 0.4), r * 0.18, Color(1, 1, 1, 0.22))
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		if not full: return
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
			if e.pressed:
				_down = e.position; _dragging = false
			else:
				if _dragging: dropped.emit(get_global_transform_with_canvas() * e.position)
				elif _down != Vector2.INF: tapped.emit()
				_down = Vector2.INF; _dragging = false
				queue_redraw()
			accept_event()
		elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and _down != Vector2.INF:
			if _dragging or e.position.distance_to(_down) > 10.0:
				if not _dragging: queue_redraw()
				_dragging = true
				dragged.emit(get_global_transform_with_canvas() * e.position)
			accept_event()

## The order ticket at the top right (P-H3): a paper pill with the receipt and the order number, `--` and faded with no
## order. A tap opens the customer's words (SEN-C-480), a hold shows them while held (`peek` true / false). SEN-Q-768:
## while there is a customer the receipt is their face, its look their mood and the ring round it the patience left
## (every customer; no seconds shown); a new customer's ring is full again.
class Ticket extends Control:
	signal opened
	signal peek(on: bool)
	var number := "": set = set_number
	var patience := -1.0: set = set_patience
	var mood := "": set = set_mood
	var _held := false
	var _at := 0
	func _init() -> void:
		name = "Ticket"
		mouse_filter = Control.MOUSE_FILTER_STOP
		custom_minimum_size = Vector2(72, 36)
	func set_number(v: String) -> void: number = v; modulate.a = 1.0 if v != "" else 0.6; queue_redraw()
	func set_patience(v: float) -> void: patience = v; queue_redraw()
	func set_mood(v: String) -> void: mood = v; queue_redraw()
	func _draw() -> void:
		var r := Rect2(Vector2(0, 0), Vector2(size.x, 36))
		draw_style_box(UiStyleBox.make(Color(0, 0, 0, 0.14), 18.0), Rect2(r.position + Vector2(0, 2), r.size))
		draw_style_box(UiStyleBox.make(UiTokens.COLOR_SURFACE_PAPER, 18.0, Art.WARM_EDGE, 1.5), r)
		if mood != "" and patience >= 0.0: Mood.face(self, Vector2(18, 18), 14.0, mood, patience)
		else: Art.receipt(self, Vector2(18, 18), UiTokens.COLOR_TEXT_SECONDARY)
		var f := UiKit.font(&"extrabold")
		draw_string(f, Vector2(36, 24), number if number != "" else "--", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiTokens.COLOR_TEXT)
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		if number == "": return
		if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
			if e.pressed:
				_at = Time.get_ticks_msec(); _held = false
				get_tree().create_timer(0.25).timeout.connect(func():
					if _at != 0 and Time.get_ticks_msec() - _at >= 240: _held = true; peek.emit(true))
			else:
				if _held: peek.emit(false)
				elif _at != 0: opened.emit()
				_at = 0; _held = false
			accept_event()

## The step dots under the top bar (P-H4): done white, the current one larger in lime, the rest hollow. Only shows.
class Steps extends Control:
	var count := 4: set = set_count
	var current := 0: set = set_current
	func _init() -> void:
		name = "Steps"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func set_count(v: int) -> void: count = v; _size(); queue_redraw()
	func set_current(v: int) -> void: current = v; queue_redraw()
	func _size() -> void: custom_minimum_size = Vector2(16 + count * 6 + (count - 1) * 8 + 4, 16); size = custom_minimum_size
	func _draw() -> void:
		draw_style_box(UiStyleBox.make(UiTokens.COLOR_GLASS_FILL, 8.0), Rect2(Vector2.ZERO, custom_minimum_size))
		for i in count:
			var c := Vector2(10 + i * 14 + 3, 8)
			if i < current: draw_circle(c, 3.0, Color.WHITE)
			elif i == current: draw_circle(c, 4.0, UiPalette.primary())
			else: draw_arc(c, 2.5, 0, TAU, 16, Color(1, 1, 1, 0.6), 1.5, true)

## A bubble over the customer (world/bubble) while the server settles: the waiting `…` with its dots taking turns (C-W1),
## or one short line.
class Bubble extends Control:
	var text := "": set = set_text
	var waiting := false: set = set_waiting
	var still := false
	var _t := 0.0
	var _label: Label
	func _init() -> void:
		name = "Bubble"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label = UiKit.label("", UiTokens.STYLE_TYPE_HEADLINE, UiTokens.COLOR_TEXT)
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.position = Vector2(14, 6)
		add_child(_label)
	func set_text(v: String) -> void:
		text = v; waiting = false
		_label.text = v
		_label.visible = true
		var w := _label.get_combined_minimum_size().x
		size = Vector2(w + 28, 38)
		_label.size = Vector2(w, 26)
		set_process(false)
		queue_redraw()
	func set_waiting(v: bool) -> void:
		waiting = v
		if v:
			_label.visible = false
			size = Vector2(64, 38)
		set_process(v and not still)
		queue_redraw()
	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()
	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, Vector2(size.x, 32))
		draw_style_box(UiStyleBox.make(Color(0, 0, 0, 0.12), 16.0), Rect2(r.position + Vector2(0, 2), r.size))
		draw_style_box(UiStyleBox.make(UiTokens.COLOR_WORLD_BUBBLE, 16.0), r)
		var tail := size.x * 0.5
		draw_colored_polygon(PackedVector2Array([Vector2(tail - 7, 31), Vector2(tail + 7, 31), Vector2(tail, 38)]), UiTokens.COLOR_WORLD_BUBBLE)
		if waiting:
			for i in 3:
				var up := 0.0 if still else maxf(0.0, sin(_t * TAU / 1.2 - i * 0.9)) * 4.0
				draw_circle(Vector2(size.x * 0.5 + (i - 1) * 12.0, 16.0 - up), 3.5, UiTokens.COLOR_TEXT_SECONDARY)

## The heat gauge under the pizza in the brick oven (SEN-C-483 §1, S03 colours): the whole pizza's average doneness from
## raw (beige) through just right (lime: the order's oven's width either side of the target, the same for every order
## of the player's band) to past it (orange) and burnt (dark brown); the pointer follows the doneness.
class Heat extends Control:
	const BAR := Vector2(264, 20)
	## The gauge's right end in doneness (the target 100 at 100 × (1 + zero_off) is burnt through).
	var top := 140.0
	var target := 100.0
	## The green zone's half width (the oven's `width`).
	var width := 0.15: set = set_width
	## The pizza's average doneness.
	var level := 0.0: set = set_level
	func _init() -> void:
		name = "Heat"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(BAR.x, 34)
	func set_level(v: float) -> void: level = v; queue_redraw()
	func set_width(v: float) -> void: width = v; queue_redraw()
	## The zone a doneness is in: "raw", "right", "over", "burnt".
	func zone(v: float) -> String:
		if v < target * (1.0 - width): return "raw"
		if v <= target * (1.0 + width): return "right"
		return "over" if v <= target * 1.25 else "burnt"
	func _draw() -> void:
		var x0 := (size.x - BAR.x) * 0.5
		var top_y := 10.0
		var r := Rect2(Vector2(x0, top_y), BAR)
		draw_style_box(UiStyleBox.make(UiTokens.COLOR_GLASS_FILL, 10.0), r)
		var inner := r.grow(-3.0)
		var at := func(v: float) -> float: return inner.position.x + inner.size.x * clampf(v / top, 0.0, 1.0)
		var lo: float = at.call(target * (1.0 - width))
		var hi: float = at.call(target * (1.0 + width))
		var past: float = at.call(target * 1.25)
		draw_rect(Rect2(inner.position, Vector2(lo - inner.position.x, inner.size.y)), Color("EAD9B0"))
		draw_rect(Rect2(Vector2(lo, inner.position.y), Vector2(hi - lo, inner.size.y)), UiPalette.primary())
		draw_rect(Rect2(Vector2(hi, inner.position.y), Vector2(past - hi, inner.size.y)), UiTokens.COLOR_HEAT_PAST)
		draw_rect(Rect2(Vector2(past, inner.position.y), Vector2(inner.end.x - past, inner.size.y)), UiTokens.COLOR_HEAT_BURNT)
		var px: float = at.call(level)
		draw_colored_polygon(PackedVector2Array([Vector2(px - 7, top_y - 10), Vector2(px + 7, top_y - 10), Vector2(px, top_y + 2)]), Color.WHITE)
		draw_line(Vector2(px, top_y), Vector2(px, r.end.y), Color.WHITE, 2.0)

## A customer's face for their mood (SEN-Q-768 §6.1): happy, calm, impatient or angry; the patience ring round it (share
## left, 1 → 0) when `ring` is 0 or more. Drawn, so it reads at the ticket's 24 px.
class Mood extends Control:
	const COLORS := {"happy": Color("F2C94C"), "calm": Color("F2C94C"), "impatient": Color("F2A33A"), "angry": Color("E0664A")}
	var mood := "happy": set = set_mood
	var ring := -1.0: set = set_ring
	func _init(m := "happy", px := 24.0) -> void:
		name = "Mood"
		mood = m
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(px, px)
		size = custom_minimum_size
	func set_mood(v: String) -> void: mood = v; queue_redraw()
	func set_ring(v: float) -> void: ring = v; queue_redraw()
	func _draw() -> void:
		face(self, size * 0.5, minf(size.x, size.y) * 0.5, mood, ring)
	## A face of radius `r` at `c` on any canvas item (the ticket draws it too).
	static func face(ci: CanvasItem, c: Vector2, r: float, m: String, left := -1.0) -> void:
		var inner := r - (3.0 if left >= 0.0 else 0.0)
		if left >= 0.0:
			ci.draw_arc(c, r - 1.2, 0, TAU, 40, UiTokens.COLOR_SURFACE_SUNKEN, 2.4, true)
			if left > 0.0:
				var ink := UiPalette.primary() if m == "happy" else Color("E3B341") if m == "calm" else UiTokens.COLOR_HEAT_PAST
				ci.draw_arc(c, r - 1.2, -PI * 0.5, -PI * 0.5 + TAU * clampf(left, 0.0, 1.0), 40, ink, 2.4, true)
		ci.draw_circle(c, inner, COLORS.get(m, COLORS.happy))
		var ink := Color("5A3A22")
		var e := inner * 0.36
		var eye := maxf(1.2, inner * 0.11)
		ci.draw_circle(c + Vector2(-e, -inner * 0.18), eye, ink)
		ci.draw_circle(c + Vector2(e, -inner * 0.18), eye, ink)
		var w := maxf(1.2, inner * 0.1)
		var mouth := c + Vector2(0, inner * 0.3)
		match m:
			"happy": ci.draw_arc(mouth + Vector2(0, -inner * 0.22), inner * 0.42, PI * 0.2, PI * 0.8, 12, ink, w, true)
			"calm": ci.draw_line(mouth + Vector2(-inner * 0.3, 0), mouth + Vector2(inner * 0.3, 0), ink, w, true)
			_:
				ci.draw_arc(mouth + Vector2(0, inner * 0.3), inner * 0.38, PI * 1.25, PI * 1.75, 12, ink, w, true)
				if m == "angry":
					ci.draw_line(c + Vector2(-e - eye * 2, -inner * 0.42), c + Vector2(-e + eye * 1.5, -inner * 0.3), ink, w, true)
					ci.draw_line(c + Vector2(e + eye * 2, -inner * 0.42), c + Vector2(e - eye * 1.5, -inner * 0.3), ink, w, true)

## The oven's fire round the pizza in the oven (SEN-C-483 board 1): flames on the order's fire side, in the peel's
## socket (its squash gives the oven floor's perspective), not turning with the pizza. A flare (`flare`) makes them
## taller and brighter. `side` in degrees the dough's way (anticlockwise, y up).
class Fire extends Node2D:
	var side := 180.0: set = set_side
	var flare := false: set = set_flare
	var radius := 130.0
	var _t := 0.0
	func _init() -> void:
		name = "Fire"
	func set_side(v: float) -> void: side = v; queue_redraw()
	func set_flare(v: bool) -> void: flare = v; queue_redraw()
	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()
	func _draw() -> void:
		var a := deg_to_rad(-side)
		var along := Vector2(cos(a), sin(a))
		var glow := Color(1.0, 0.55, 0.15, 0.34 if flare else 0.2)
		for i in 4:
			draw_circle(along * radius * (1.25 + i * 0.06), radius * (0.62 - i * 0.12), Color(glow, glow.a * (0.5 + i * 0.2)))
		var tongues := 7
		for i in tongues:
			var off := (float(i) / (tongues - 1) - 0.5) * 1.3
			var dir := Vector2(cos(a + off), sin(a + off))
			var base := dir * radius * 1.06
			var tall := radius * (0.32 + 0.1 * sin(_t * 7.0 + i * 1.7)) * (1.8 if flare else 1.0) * (1.0 - absf(off) * 0.5)
			var side_v := Vector2(-dir.y, dir.x) * radius * 0.09
			var tip := base + dir * tall + side_v * sin(_t * 5.0 + i) * 0.6
			draw_colored_polygon(PackedVector2Array([base - side_v, tip, base + side_v]), Color(1.0, 0.62, 0.18, 0.85))
			draw_colored_polygon(PackedVector2Array([base - side_v * 0.5, base + (tip - base) * 0.6, base + side_v * 0.5]),
				Color(1.0, 0.9, 0.45, 0.9 if flare else 0.7))

## A drawn gesture hint (SEN-C-483 board 1): an arrow up the peel (push it in), round the pizza (turn it) or down the peel
## (pull it out). No words.
class Gesture extends Control:
	var kind := "up": set = set_kind
	var _t := 0.0
	func _init() -> void:
		name = "Gesture"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(120, 120)
		size = custom_minimum_size
	func set_kind(v: String) -> void: kind = v; queue_redraw()
	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()
	func _draw() -> void:
		var ink := Color(1, 1, 1, 0.55 + 0.35 * sin(_t * TAU / 1.4))
		var c := size * 0.5
		match kind:
			"turn":
				var r := minf(size.x, size.y) * 0.5 - 6.0
				draw_arc(c, r, -PI * 0.15, PI * 0.95, 32, ink, 4.0, true)
				_head(c + Vector2(cos(PI * 0.95), sin(PI * 0.95)) * r, Vector2(-sin(PI * 0.95), cos(PI * 0.95)), ink)
			_:
				var down := kind == "down"
				var a := c + Vector2(0, -size.y * 0.4 if down else size.y * 0.4)
				var b := c + Vector2(0, size.y * 0.4 if down else -size.y * 0.4)
				draw_line(a, b, ink, 4.0, true)
				_head(b, Vector2(0, 1 if down else -1), ink)
				draw_arc(a, 10.0, 0, TAU, 24, ink, 3.0, true)
	func _head(tip: Vector2, along: Vector2, ink: Color) -> void:
		var side := Vector2(-along.y, along.x)
		draw_colored_polygon(PackedVector2Array([tip + along * 10.0, tip - along * 4.0 + side * 10.0, tip - along * 4.0 - side * 10.0]), ink)

## The slices cut so far on the cutting board (C-435 §5, S04; SEN-C-440): the paper card with the cutter and the count
## (`4 slices`). It says nothing of the order's slices (SEN-C-480, T-05: no target count; the customer said it).
class SliceGoal extends Control:
	var count := 0: set = set_count
	var _card: PanelContainer
	var _label: Label
	func _init() -> void:
		name = "SliceGoal"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_card = PanelContainer.new()
		_card.name = "Card"
		_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b := Art.paper()
		b.set_content_margin_all(10)
		b.content_margin_right = 16
		_card.add_theme_stylebox_override(&"panel", b)
		add_child(_card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 8)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_card.add_child(row)
		var icon := UiKit.icon(Art.art("cutter"), 32)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
		_label = UiKit.label(text(), UiTokens.STYLE_TYPE_TITLE)
		_label.name = "Title"
		_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(_label)
		_fit()
	func set_count(v: int) -> void:
		count = v
		if _label != null:
			_label.text = text()
			_fit()
	## The count's words (only numbers, C-440#9).
	func text() -> String: return Shop.slices_text(count)
	func _fit() -> void:
		_card.reset_size()
		_card.size = _card.get_combined_minimum_size()
		custom_minimum_size = _card.size
		size = custom_minimum_size

## The box's state card over the lid (C-435 §6, S05; SEN-C-440): the box and `6 slices`. One look whatever the slices
## (SEN-C-480, T-05: it does not say whether they are the order's). C-482: no seal, so no `Ready to seal` under it.
## SEN-C-694: the paper with the warm wood edge, no green.
class BoxCard extends PanelContainer:
	func _init(slices_text: String) -> void:
		name = "BoxCard"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b := UiStyleBox.make(UiTokens.COLOR_SURFACE_PAPER, UiTokens.RADIUS_CELL, Art.WARM_EDGE, 1.5) \
			.with_margins(12, 8, 18, 8)
		add_theme_stylebox_override(&"panel", b)
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(row)
		var mark := Control.new()
		mark.name = "Mark"
		mark.custom_minimum_size = Vector2(40, 40)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.draw.connect(func():
			var box := Art.art("handoff_box")
			if box != null: mark.draw_texture_rect(box, Rect2(Vector2(0, 4), Vector2(36, 36)), false))
		row.add_child(mark)
		var l := UiKit.label(slices_text, UiTokens.STYLE_TYPE_HEADLINE, UiTokens.COLOR_STATUS_READY)
		l.name = "Slices"
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(l)

## The arrow from a thing to where it is dragged (C-482): up from the pizza to the open box (05), up from the box to the
## customer (06). Drawn from its bottom centre up to its top; no words.
class DragArrow extends Control:
	func _init() -> void:
		name = "DragArrow"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(28, 24)
		size = Vector2(28, 56)
	func _draw() -> void:
		var ink := UiPalette.primary()
		var foot := Vector2(size.x * 0.5, size.y)
		var tip := Vector2(size.x * 0.5, 0.0)
		var head := PackedVector2Array([tip, tip + Vector2(size.x * 0.5, 14.0), tip + Vector2(-size.x * 0.5, 14.0)])
		draw_line(foot, tip + Vector2(0, 10), Color(0, 0, 0, 0.18), 9.0, true)
		draw_line(foot, tip + Vector2(0, 10), ink, 6.0, true)
		draw_colored_polygon(head, ink)

## The cutter's line over the pizza while the finger is down (C-482, GEN-012): one straight line, never the finger's
## path. Not a cut yet: the straight line from the press to the finger, on the pizza only (white 0.4); a cut: the line
## it will make across the pizza, as it is then drawn and counted (white 0.85). It fades in 200 ms; a miss flashes red
## for 120 ms first (§5: a swipe that did not cross the pizza).
class Trail extends Control:
	## The line's ends (this control's space; [] none) and whether it is a cut.
	var ends: Array = []
	var cut := false
	var tint := Color(1, 1, 1, 0.4)
	func _init() -> void:
		name = "Trail"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func start() -> void:
		ends = []
		cut = false
		modulate.a = 1.0
		visible = true
		queue_redraw()
	func aim(line_ends: Array, is_cut: bool) -> void:
		ends = line_ends
		cut = is_cut
		tint = Color(1, 1, 1, 0.85 if cut else 0.4)
		queue_redraw()
	## The line goes: faded (a cut) or red first (a miss).
	func finish(missed: bool) -> void:
		var tw := create_tween()
		if missed and not ends.is_empty():
			tint = Color(Art.OFF, 0.85)
			queue_redraw()
			tw.tween_interval(0.12)
		tw.tween_property(self, "modulate:a", 0.0, 0.2)
		tw.tween_callback(func(): visible = false)
	func _draw() -> void:
		if ends.size() != 2: return
		draw_line(ends[0], ends[1], tint, 6.0, true)
		draw_circle(ends[0], 3.0, tint)
		draw_circle(ends[1], 3.0, tint)

## SEN-C-781 (C-748 final §13: the trays before the oven in two tabs): the two tab keys over the trays, the one shown lit.
## `changed(at)` when the other is tapped.
class TrayTabs extends HBoxContainer:
	signal changed(at: int)
	var at := 0: set = set_at
	var _keys: Array[Control] = []
	func _init(names: Array) -> void:
		name = "TrayTabs"
		add_theme_constant_override(&"separation", 6)
		alignment = BoxContainer.ALIGNMENT_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for i in names.size():
			var key := TrayTab.new(str(names[i]))
			key.name = "Tab%d" % i
			key.pressed.connect(_tapped.bind(i))
			add_child(key)
			_keys.append(key)
		set_at(0)
	func _tapped(k: int) -> void:
		if at == k: return
		at = k
		changed.emit(k)
	func set_at(v: int) -> void:
		at = v
		for i in _keys.size(): (_keys[i] as TrayTab).on = i == v

## One of TrayTabs' keys: its name in a pill, lit when it is the tab shown.
class TrayTab extends Control:
	signal pressed
	const H := 26.0
	var on := false: set = set_on
	var _label: Label
	func _init(text: String) -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_label = UiKit.label(text, UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_ON_DARK)
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_label)
		custom_minimum_size = Vector2(_label.get_combined_minimum_size().x + 24.0, H)
	func set_on(v: bool) -> void: on = v; queue_redraw()
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED and _label != null: _label.size = size
	func _draw() -> void:
		draw_style_box(UiStyleBox.make(UiPalette.primary() if on else UiTokens.COLOR_GLASS_FILL_STRONG, H * 0.5), Rect2(Vector2.ZERO, size))
	func _gui_input(e: InputEvent) -> void:
		if e.device == InputEvent.DEVICE_ID_EMULATION: return   # SEN-C-673: a finger comes twice (its emulated mouse too)
		if ((e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch) and not e.pressed:
			pressed.emit()
			accept_event()

## SEN-C-781 (C-748 final §13: the first time an ingredient is taken up, its gesture shown once): a finger going through it
## over the pizza twice, then gone. `kind` dot (a tap at each point), spread (rubbing over the points) or line (drawing
## along them); `points` on the screen. No words.
class Demo extends Control:
	const RUN_S := 1.3
	const RUNS := 2
	var kind := "dot"
	var points := PackedVector2Array()
	var _t := 0.0
	func _init() -> void:
		name = "GestureDemo"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func _process(dt: float) -> void:
		_t += dt
		if _t >= RUN_S * RUNS:
			queue_free()
			return
		queue_redraw()
	## Where the finger is (0 → 1 along the points) and the share of the run gone by.
	func _along(u: float) -> Vector2:
		if points.size() == 1: return points[0]
		var f := clampf(u, 0.0, 1.0) * (points.size() - 1)
		var i := mini(int(f), points.size() - 2)
		return points[i].lerp(points[i + 1], f - i)
	func _draw() -> void:
		if points.is_empty(): return
		var u := fmod(_t, RUN_S) / RUN_S
		var ink := Color(1, 1, 1, 0.9)
		var at := _along(u)
		match kind:
			"dot":
				var k := mini(int(u * points.size()), points.size() - 1)
				at = points[k]
				var pulse := fmod(u * points.size(), 1.0)
				draw_arc(at, 10.0 + 18.0 * pulse, 0.0, TAU, 32, Color(ink, 1.0 - pulse), 3.0, true)
			_:
				var trail := PackedVector2Array()
				for s in 24: trail.append(_along(u * s / 23.0))
				if trail.size() >= 2: draw_polyline(trail, Color(ink, 0.6), 5.0 if kind == "line" else 3.0, true)
		draw_circle(at + Vector2(3, 4), 15.0, Color(0, 0, 0, 0.25))
		draw_circle(at, 15.0, ink)
		draw_arc(at, 15.0, 0.0, TAU, 32, Color(0, 0, 0, 0.35), 2.0, true)

## The offline mark beside the Energy capsule (P-H5): glass disc, the cloud with its line through. No words.
class Offline extends Control:
	func _init() -> void:
		name = "Offline"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(20, 20)
	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, 10.0, UiTokens.COLOR_GLASS_FILL)
		Art.cloud(self, c, 6.0, Color.WHITE)
		draw_line(c + Vector2(-6, -6), c + Vector2(6, 6), Color.WHITE, 1.6, true)
