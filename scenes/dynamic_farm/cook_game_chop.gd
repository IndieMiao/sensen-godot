extends "res://scenes/dynamic_farm/cook_game.gd"
## C · Chop Rhythm (C-224; SEN-C-222 ④, judging SEN-C-221's): a 2D board slides up under the pot (no camera of its own,
## SEN-C-222 §4); the ingredients along the top, two dots a bar; notes slide right to left on the board's lane to the
## knife line. Tap anywhere on the board as a note reaches it: the knife falls, a slice turns over, Perfect gold or Good
## green; a tap with no note near is a red `Slip` −1 and the board shakes; a note let by fades grey. Three count-in dots
## light on the beat before the first bar. When the last bar is cut the piles fly into the pot one after another (the
## locked line's timing for Chop Rhythm, SEN-Q-350 / Q-360).
var note_speed := 200.0
var knife_x := 70.0
var _taken := {}              # note index → "perfect" / "good"
var _board: Control
var _knife_down := 0.0
var _bar_grades: Array = []   # per bar: [perfect, good, notes]
var _auto: Array = []
var _shake := 0.0
var _beat := -1               # C-692: the last metronome beat that sounded

func _init(plan_: Dictionary) -> void:
	super(plan_)
	note_speed = float(Glyphs.fx().get("chop", {}).get("note_speed_px_s", 200))
	for b in plan.bars: _bar_grades.append([0, 0, 0])
	for n in plan.notes: _bar_grades[_bar_of(int(n))][2] += 1

func _ready() -> void:
	_board = Control.new()
	_board.name = "Board"
	_board.mouse_filter = Control.MOUSE_FILTER_STOP
	_board.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed):
			chop())
	add_child(_board)
	_layout()
	resized.connect(_layout)
	var slide := float(Glyphs.fx().get("chop", {}).get("board_slide_ms", 350)) / 1000.0
	var rest := _board.position.y
	_board.position.y = size.y
	create_tween().tween_property(_board, "position:y", rest, slide).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _layout() -> void:
	var view := size if size.x > 0.0 else get_viewport_rect().size
	if _board:
		_board.position = Vector2(16.0, pot_point.y + 84.0)
		_board.size = Vector2(view.x - 32.0, maxf(220.0, view.y - _board.position.y - 92.0))

## The bar a time falls in.
func _bar_of(t: int) -> int:
	var k := 0
	for i in (plan.bars as Array).size():
		if t >= int(plan.bars[i].from_ms): k = i
	return k

## The player chops now (a tap on the board; tests and the QA autoplay call it too).
func chop() -> void:
	if not can_input(): return
	var t := elapsed()
	if t > int(plan.duration_ms): return
	inputs.append(t)
	_knife_down = 1.0
	played.emit("chop")
	var i := CookGames.chop_match(plan, _taken, t)
	if i < 0:
		sfx("slip")
		pop(KitchenCopy.SLIP + "  −1", Glyphs.color("too_hot"), _board_point(Vector2(knife_x, 40.0)))
		_shake = 1.0
		buzz(int(Glyphs.fx().get("chop", {}).get("haptic_slip_ms", 25)))
		return
	var g := "perfect" if absi(t - int(plan.notes[i])) <= int(plan.perfect_ms) else "good"
	_taken[i] = g
	var b := _bar_of(int(plan.notes[i]))
	_bar_grades[b][0 if g == "perfect" else 1] += 1
	sfx("chop")
	if g == "perfect":
		sfx("perfect")
		pop("Perfect", tone("perfect"), _board_point(Vector2(knife_x, -10.0)), true)
		buzz(int(Glyphs.fx().get("chop", {}).get("haptic_perfect_ms", 15)))
	else:
		sfx("good")
		pop("Good", tone("good"), _board_point(Vector2(knife_x, -10.0)))

func _board_point(local: Vector2) -> Vector2:
	return (_board.position if _board else Vector2.ZERO) + local

func _step(t: int) -> void:
	# C-692 (SEN-C-690 K12): the metronome on every beat, the count-in's and the bars' (chop.metronome; off: silent).
	if Glyphs.fx().get("chop", {}).get("metronome", true) and running and not done:
		var beat := CookGames.tdiv(t, int(plan.beat_ms))
		if beat != _beat:
			_beat = beat
			sfx("metronome")
	while not _auto.is_empty() and t >= int(_auto[0]):
		_auto.pop_front()
		chop()
	_knife_down = maxf(0.0, _knife_down - 0.15)
	_shake = maxf(0.0, _shake - 0.1)
	if _board: _board.position.x = 16.0 + sin(_shake * 30.0) * float(Glyphs.fx().get("chop", {}).get("slip_shake_px", 3)) * _shake

func _ended() -> void:
	# the piles into the pot, one after another
	var gap := float(Glyphs.fx().get("chop", {}).get("into_pot_gap_ms", 100)) / 1000.0
	var seen := {}
	var k := 0
	for b in plan.bars:
		if seen.has(b.item): continue
		seen[b.item] = true
		fly_in(KitchenCopy.item_icon(str(b.item)), _board_point(Vector2(40.0 + k * 30.0, _board.size.y - 40.0)), k * gap)
		k += 1

func results() -> Array:
	var out: Array = []
	for g in _bar_grades:
		var best := int(g[2]) * 2
		var got := int(g[0]) * 2 + int(g[1])
		out.append("perfect" if best > 0 and got * 100 >= int(plan.perfect_pct) * best else ("good" if best > 0 and got * 100 >= int(plan.good_pct) * best else "miss"))
	return out

func score_line() -> String:
	var r := CookGames.judge_chop(plan, inputs)
	return "%d / %d" % [int(r.score), int(r.max)]

## QA autoplay: a chop on every note with a skill's error, a few missed and slipped (cook_bot.ts).
func autoplay(skill: float, seed: int) -> void:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var sigma := 18.0 * pow(7.0, skill)
	for n in plan.notes:
		if r.randf() < 0.22 * pow(skill, 1.5): continue
		_auto.append(maxi(0, int(int(n) + r.randfn(0.0, sigma))))
	for i in roundi(4.0 * skill): _auto.append(r.randi_range(0, int(plan.duration_ms)))
	_auto.sort()

func _draw() -> void:
	if _board == null: return
	var t := elapsed()
	var o := _board.position
	var w := _board.size.x
	# the board
	draw_style_box(UiStyleBox.make(Color("D7A86E"), 18.0), Rect2(o, _board.size))
	draw_style_box(UiStyleBox.make(Color("C99A60"), 14.0), Rect2(o + Vector2(10, 10), _board.size - Vector2(20, 20)))
	# the ingredients along the top of the screen: an icon a kind, two dots a bar coloured by how it went
	var kinds: Array = []
	for b in plan.bars:
		if not kinds.has(b.item): kinds.append(b.item)
	var top := Vector2(size.x * 0.5 - kinds.size() * 40.0, top_y + 10.0)
	var current := _bar_of(t)
	for i in kinds.size():
		var at := top + Vector2(i * 80.0 + 20.0, 18.0)
		draw_circle(at, 18.0, UiTokens.COLOR_SURFACE, true, -1.0, true)
		if str(plan.bars[current].item) == str(kinds[i]): draw_arc(at, 18.0, 0.0, TAU, 40, Glyphs.color("ui_primary"), 2.5, true)
		draw_texture_rect(KitchenCopy.item_icon(str(kinds[i])), Rect2(at - Vector2(12, 12), Vector2(24, 24)), false)
		var dots := 0
		var r := results()
		for b in (plan.bars as Array).size():
			if str(plan.bars[b].item) != str(kinds[i]): continue
			var c := UiTokens.COLOR_BORDER
			if b < current or done: c = tone(r[b])
			draw_circle(at + Vector2(26.0 + dots * 10.0, 0), 4.0, c, true, -1.0, true)
			dots += 1
	# the count-in dots over the board before the first bar
	if t < int(plan.lead_ms):
		var beats := maxi(1, CookGames.tdiv(int(plan.lead_ms), int(plan.beat_ms)))
		var lit := CookGames.tdiv(t, int(plan.beat_ms)) + 1
		for i in beats + 1:
			draw_circle(o + Vector2(w * 0.5 + (i - beats * 0.5) * 18.0, -14.0), 5.0, UiTokens.COLOR_TEXT_PRIMARY if i < lit else UiTokens.COLOR_SURFACE, true, -1.0, true)
	# the lane with the notes and the knife line
	var lane_y := o.y + 34.0
	draw_style_box(UiStyleBox.make(Color(UiTokens.COLOR_SURFACE, 0.9), 14.0), Rect2(o.x + 10.0, lane_y - 14.0, w - 20.0, 28.0))
	var kx := o.x + knife_x
	var good_px := float(plan.good_ms) * note_speed / 1000.0
	draw_rect(Rect2(kx - good_px, lane_y - 10.0, good_px * 2.0, 20.0), Color(tone("good"), 0.25))
	draw_line(Vector2(kx, lane_y - 18.0), Vector2(kx, lane_y + 18.0), UiTokens.COLOR_TEXT_PRIMARY, 3.0)
	for i in (plan.notes as Array).size():
		var x := kx + float(int(plan.notes[i]) - t) * note_speed / 1000.0
		if x < o.x + 10.0 or x > o.x + w - 10.0: continue
		var gone := t > int(plan.notes[i]) + int(plan.good_ms) and not _taken.has(i)
		if _taken.has(i): continue
		draw_circle(Vector2(x, lane_y), 8.0, UiTokens.COLOR_DISABLED_INK if gone else Glyphs.color("ui_primary"), true, -1.0, true)
	# the ingredient on the board and the knife
	var item := str(plan.bars[current].item)
	var body := Rect2(o.x + knife_x + 20.0, o.y + _board.size.y * 0.5, 120.0, 52.0)
	draw_texture_rect(KitchenCopy.item_icon(item), Rect2(body.position, Vector2(52, 52)), false)
	var cut := 0
	for k in _taken: if _bar_of(int(plan.notes[k])) == current: cut += 1
	for s in mini(cut, 8):
		draw_rect(Rect2(o.x + knife_x - 30.0 + s * 4.0, body.position.y + 8.0, 3.0, 36.0), Color("F2C26B"))
	var drop := 30.0 * _knife_down
	draw_rect(Rect2(kx - 3.0, body.position.y - 70.0 + drop, 6.0, 60.0), Color("C9D1D6"))
	draw_rect(Rect2(kx - 5.0, body.position.y - 100.0 + drop, 10.0, 32.0), Color("5A4032"))
