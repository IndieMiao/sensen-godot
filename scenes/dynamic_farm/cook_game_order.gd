extends "res://scenes/dynamic_farm/cook_game.gd"
## A · Add in Order (C-224; SEN-C-222 ②, judging SEN-C-221's): the recipe's steps along the top, a cue dot per step
## running right to left down the lane under the pot to the hit line, the gold and green windows drawn to scale; the tray
## holds the steps' ingredients and one decoy, shuffled by the seed. Tap an ingredient as its cue crosses the line:
## it flies into the pot (one at a time, SEN-Q-350 / Q-360). Perfect gold, Good green; a decoy is purple `Not in recipe`
## −1 and shakes; a cue gone by is a grey `Miss` and its ingredient blinks on the tray.
const MISS_GRACE_MS := 0

var lane_y := 0.0
var hit_x := 100.0
var speed := 100.0   # px per second (fx order.lane_speed_px_s)
var grades: Array = []        # per step: "", "perfect", "good", "miss"
var _added := {}              # item → t
var _order: Array = []
var _cells := {}              # item → Control on the tray
var _tray: HBoxContainer
var _strip: HBoxContainer
var _steps: Array = []        # the strip's step discs
var _decoyed := false
var _auto: Array = []         # QA autoplay: [t, item] presses still to make
var _ticked := {}             # C-692: the cues whose beat-before tick has sounded

func _init(plan_: Dictionary) -> void:
	super(plan_)
	var fx: Dictionary = Glyphs.fx().get("order", {})
	speed = float(fx.get("lane_speed_px_s", 100))
	hit_x = float(fx.get("lane_hit_x", 100))
	grades.resize((plan.steps as Array).size())
	grades.fill("")

func _ready() -> void:
	_build_strip()
	_build_tray()
	_layout()
	resized.connect(_layout)

func _layout() -> void:
	var view := size if size.x > 0.0 else get_viewport_rect().size
	lane_y = pot_point.y + 96.0
	if _strip:
		_strip.reset_size()
		_strip.position = Vector2((view.x - _strip.size.x) * 0.5, top_y + 8.0)
	if _tray:
		_tray.reset_size()
		_tray.position = Vector2((view.x - _tray.size.x) * 0.5, view.y - _tray.size.y - 96.0)

func _build_strip() -> void:
	_strip = HBoxContainer.new()
	_strip.name = "Steps"
	_strip.add_theme_constant_override(&"separation", 14)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strip)
	for i in (plan.steps as Array).size():
		var disc := _StepDisc.new(KitchenCopy.item_icon(str(plan.steps[i])), i + 1)
		disc.name = "Step%d" % (i + 1)
		_strip.add_child(disc)
		_steps.append(disc)

func _build_tray() -> void:
	var fx: Dictionary = Glyphs.fx().get("order", {})
	var px := float(fx.get("tray_button_px", 56))
	_tray = HBoxContainer.new()
	_tray.name = "Tray"
	_tray.add_theme_constant_override(&"separation", 6)
	add_child(_tray)
	for item in plan.tray:
		var b := _TrayButton.new(str(item), KitchenCopy.item_icon(str(item)), KitchenCopy.item_name(str(item)), px)
		b.name = "Tray_" + str(item)
		b.pressed.connect(func(): press(str(item)))
		_tray.add_child(b)
		_cells[str(item)] = b

## The player taps `item` on the tray now (tests and the QA autoplay call it too).
func press(item: String) -> void:
	if not can_input() or _added.has(item) or not (plan.tray as Array).has(item): return
	var t := elapsed()
	if t > int(plan.duration_ms): return
	inputs.append([t, item])
	_added[item] = t
	_order.append(item)
	var cell: Control = _cells.get(item)
	var from := cell.get_global_rect().get_center() if cell else pot_point + Vector2(0, 200)
	var decoy := item == str(plan.decoy)
	fly_in(KitchenCopy.item_icon(item), from, 0.0, not decoy)
	if cell: cell.set("spent", true)
	played.emit("order")
	if decoy:
		_decoyed = true
		var fx: Dictionary = Glyphs.fx().get("order", {})
		sfx("decoy")
		pop(KitchenCopy.NOT_IN_RECIPE + "  −1", tone("decoy"))
		shake(self, float(fx.get("decoy_shake_px", 4)), float(fx.get("decoy_shake_ms", 200)))
		return
	var i := (plan.steps as Array).find(item)
	var g := grade_of(i, t)
	grades[i] = g
	(_steps[i] as _StepDisc).grade = g
	if g == "perfect":
		sfx("perfect")
		pop("Perfect", tone("perfect"), Vector2.INF, true)
		buzz(int(Glyphs.fx().get("order", {}).get("haptic_perfect_ms", 15)))
	elif g == "good":
		sfx("good")
		pop("Good", tone("good"))
	else: pop(KitchenCopy.MISS, tone("miss"))   # a miss is silent (SEN-C-690 §2.5)

## Step i put in at t: as the judge grades it (cook_games judge_order): in order and within the windows.
func grade_of(i: int, t: int) -> String:
	var steps: Array = plan.steps
	for j in i:
		if not _added.has(steps[j]) or _order.find(steps[j]) > _order.find(steps[i]): return "miss"
	var dt := absi(t - int(plan.cues[i]))
	if dt <= int(plan.perfect_ms): return "perfect"
	if dt <= int(plan.good_ms): return "good"
	return "miss"

func _step(t: int) -> void:
	# C-692 (SEN-C-690 K1): the countdown's tick a beat (the countdown's) before each cue still to play.
	var before := int(Glyphs.fx().get("order", {}).get("cue_tick_beats_before", 1)) * int(Glyphs.fx().get("shell", {}).get("countdown_beat_ms", 500))
	for i in (plan.cues as Array).size():
		var at := int(plan.cues[i]) - before
		if at >= 0 and t >= at and not _ticked.has(i):
			_ticked[i] = true
			if grades[i] == "": sfx("countdown_tick")
	# A cue gone past its green window unplayed: a grey Miss, and its ingredient blinks on the tray to be put in late.
	for i in (plan.steps as Array).size():
		if grades[i] == "" and t > int(plan.cues[i]) + int(plan.good_ms) + MISS_GRACE_MS:
			grades[i] = "miss"
			(_steps[i] as _StepDisc).grade = "miss"
			pop(KitchenCopy.MISS, tone("miss"), Vector2(hit_x, lane_y - 26.0))
			var cell: Control = _cells.get(str(plan.steps[i]))
			if cell: cell.call("blink", int(Glyphs.fx().get("order", {}).get("late_hint_blinks", 2)))
	while not _auto.is_empty() and t >= int(_auto[0][0]):
		press(str(_auto.pop_front()[1]))
	var current := -1
	for i in grades.size():
		if grades[i] == "":
			current = i
			break
	for i in _steps.size(): (_steps[i] as _StepDisc).current = i == current

func _ended() -> void:
	for i in grades.size():
		if grades[i] == "":
			grades[i] = "miss"
			(_steps[i] as _StepDisc).grade = "miss"

func results() -> Array: return grades.map(func(g): return g if g != "" else "miss")

func ticks() -> Array:
	var out: Array = []
	for i in (plan.cues as Array).size(): out.append({"at": int(plan.cues[i]), "hit": grades[i] == "perfect" or grades[i] == "good"})
	return out

func score_line() -> String:
	var r := CookGames.judge_order(plan, inputs)
	return "%d / %d" % [int(r.score), int(r.max)]

## QA autoplay (the emulator recordings, never in a release): presses at each cue with a skill's error (0 sharp …
## 1 sloppy), as the server's calibration bot plays.
func autoplay(skill: float, seed: int) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var sigma := 60.0 * pow(7.0, skill)
	for i in (plan.steps as Array).size():
		_auto.append([clampi(int(int(plan.cues[i]) + r.randfn(0.0, sigma)), 0, int(plan.duration_ms)), str(plan.steps[i])])
	if skill > 0.6 and plan.decoy != "": _auto.append([r.randi_range(800, int(plan.duration_ms) - 800), str(plan.decoy)])
	_auto.sort_custom(func(a, b): return int(a[0]) < int(b[0]))

func _draw() -> void:
	var view := size
	var left := 16.0
	var right := view.x - 16.0
	var lane := Rect2(left, lane_y - 17.0, right - left, 34.0)
	draw_style_box(UiStyleBox.make(Color(UiTokens.COLOR_SURFACE, 0.92), 17.0), lane)
	var good_px := float(plan.good_ms) * speed / 1000.0
	var perfect_px := float(plan.perfect_ms) * speed / 1000.0
	draw_rect(Rect2(hit_x - good_px, lane.position.y + 4.0, good_px * 2.0, lane.size.y - 8.0), Color(tone("good"), 0.28))
	draw_rect(Rect2(hit_x - perfect_px, lane.position.y + 4.0, perfect_px * 2.0, lane.size.y - 8.0), Color(tone("perfect"), 0.45))
	draw_line(Vector2(hit_x, lane.position.y - 6.0), Vector2(hit_x, lane.end.y + 6.0), UiTokens.COLOR_TEXT_PRIMARY, 3.0)
	var t := elapsed()
	var font := UiKit.font(&"extrabold")
	for i in (plan.cues as Array).size():
		if grades[i] != "" and grades[i] != "miss": continue
		if grades[i] == "miss" and t > int(plan.cues[i]) + 1500: continue
		var x := hit_x + float(int(plan.cues[i]) - t) * speed / 1000.0
		if x < left - 20.0 or x > right + 20.0: continue
		var c := UiTokens.COLOR_DISABLED_INK if grades[i] == "miss" else Glyphs.color("ui_primary", UiPalette.primary())
		draw_circle(Vector2(x, lane_y), 13.0, c, true, -1.0, true)
		var label := str(i + 1)
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(font, Vector2(x - w * 0.5, lane_y + 5.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)

## One step of the recipe strip: the ingredient's icon in a disc with its number, the current one ringed, gold / green /
## grey with ✓ ★ × once played.
class _StepDisc extends Control:
	var icon: Texture2D
	var number := 1
	var grade := "":
		set(v): grade = v; queue_redraw()
	var current := false:
		set(v):
			if v != current: current = v; queue_redraw()
	func _init(icon_: Texture2D, number_: int) -> void:
		icon = icon_
		number = number_
		custom_minimum_size = Vector2(40, 48)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var c := Vector2(20, 20)
		var ring := UiTokens.COLOR_BORDER
		match grade:
			"perfect": ring = Color("D9A21B")
			"good": ring = Color("4C9A5B")
			"miss": ring = UiTokens.COLOR_DISABLED_INK
		if current: ring = Color("1F6F62")
		draw_circle(c, 19.0, UiTokens.COLOR_SURFACE, true, -1.0, true)
		draw_arc(c, 18.0, 0.0, TAU, 40, ring, 3.0 if current else 2.0, true)
		if icon: draw_texture_rect(icon, Rect2(c - Vector2(13, 13), Vector2(26, 26)), false, Color(1, 1, 1, 0.45 if grade == "miss" else 1.0))
		draw_circle(Vector2(33, 6), 8.0, ring if grade != "" else Color("1F6F62"), true, -1.0, true)
		var font := UiKit.font(&"extrabold")
		var mark := {"perfect": "★", "good": "✓", "miss": "×"}.get(grade, str(number)) as String
		var w := font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string(font, Vector2(33 - w * 0.5, 10), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)

## A tray cell: the ingredient's icon and name in a 56 button (the fx's tray_button_px), pressed down 0.92; spent once
## played; `blink` rings it to say "put me in" after its cue went by.
class _TrayButton extends Button:
	var item := ""
	var art: Texture2D
	var spent := false:
		set(v): spent = v; queue_redraw()
	var _blink := 0.0
	func _init(item_: String, icon_: Texture2D, name_: String, px: float) -> void:
		item = item_
		art = icon_
		tooltip_text = name_
		flat = true
		focus_mode = Control.FOCUS_NONE
		custom_minimum_size = Vector2(px, px + 14.0)
		text = ""
		var l := UiKit.label(name_, UiTokens.STYLE_TYPE_MICRO, UiTokens.COLOR_TEXT_SECONDARY)
		l.name = "Name"
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		add_child(l)
		button_down.connect(func(): scale = Vector2.ONE * 0.92)
		button_up.connect(func(): scale = Vector2.ONE)
		resized.connect(func(): pivot_offset = size * 0.5)
	func blink(times: int) -> void:
		if times <= 0: return
		var tw := create_tween()
		for i in times:
			tw.tween_property(self, "_blink", 1.0, 0.15)
			tw.tween_property(self, "_blink", 0.0, 0.15)
		tw.tween_callback(queue_redraw)
	func _process(_dt: float) -> void:
		if _blink > 0.0: queue_redraw()
	func _draw() -> void:
		var r := Rect2(Vector2(size.x * 0.5 - 26.0, 0.0), Vector2(52, 52))
		draw_style_box(UiStyleBox.make(Color(UiTokens.COLOR_SURFACE, 0.5 if spent else 1.0), 26.0), r)
		if art: draw_texture_rect(art, r.grow(-10.0), false, Color(1, 1, 1, 0.35 if spent else 1.0))
		if _blink > 0.0: draw_arc(r.get_center(), 28.0, 0.0, TAU, 40, Color(Color("1F6F62"), _blink), 2.5, true)
