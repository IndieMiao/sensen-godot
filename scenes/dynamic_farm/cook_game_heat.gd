extends "res://scenes/dynamic_farm/cook_game.gd"
## B · Heat Control (C-224; SEN-C-222 ③, judging SEN-C-221's): the stages along the top (the current one lit, a line
## under it for its progress), the thermometer on the right — the gold band is this stage's, the solid arrow the pot's
## temperature, the hollow one where the chosen heat takes it — and four heat keys Off / Low / Med / High under the pot.
## The pot steps every tick_ms with cook_games heat_step, the same step the server replays, so the arrow is the server's
## temperature. 1.5 s before a stage ends its band shows dashed; a flare sparks 0.5 s before it hits; in the band the pot
## glows gold, over it red ▲, under it blue ▼. The first 0.8 s of a stage are not judged.
const STRIP_H := 34.0

var temp := 200
var heat := 0
var _tick := 0               # ticks stepped
var _pending: Array = []     # [tick, heat] not yet in effect
var _in := []                # per stage [in, judged]
var _keys: Array = []
var _strip: HBoxContainer
var _banner: Label
var _shown_stage := 0
var _auto_skill := -1.0
var _auto_next := 0
var _auto_rng := RandomNumberGenerator.new()
var _flames := 0.0           # drawn flame size (eases to the heat's)
## C-692 (SEN-C-690 K6, K7): the gas flame's loop at the heat in effect (Off 0, Low 40 %, Med 70 %, High 100 %, easing over
## heat.flame_ease_ms as the flames), and the sizzle's while the pot is in this stage's band; both through the round only.
const FLAME_LEVELS := [0.0, 0.4, 0.7, 1.0]
var flame_loop: SfxLoop
var sizzle_loop: SfxLoop
var _warned := {}            # flare ticks whose warning crackle has sounded

func _init(plan_: Dictionary) -> void:
	super(plan_)
	temp = int(plan.start_temp)
	for st in plan.stages: _in.append([0, 0])

func _ready() -> void:
	flame_loop = SfxLoop.make(self, Glyphs.sound("flame_loop"))
	sizzle_loop = SfxLoop.make(self, Glyphs.sound("sizzle_loop"))
	_build_strip()
	_build_keys()
	_layout()
	resized.connect(_layout)

func _layout() -> void:
	var view := size if size.x > 0.0 else get_viewport_rect().size
	if _strip:
		_strip.reset_size()
		_strip.position = Vector2((view.x - _strip.size.x) * 0.5, top_y + 8.0)
	var px: Array = Glyphs.fx().get("heat", {}).get("heat_button_px", [74, 68])
	var w := float(px[0]) * 4.0 + 18.0
	for i in _keys.size():
		var k: Control = _keys[i]
		k.size = Vector2(float(px[0]), float(px[1]))
		k.position = Vector2((view.x - w) * 0.5 + i * (float(px[0]) + 6.0), view.y - float(px[1]) - 96.0)

func _build_strip() -> void:
	_strip = HBoxContainer.new()
	_strip.name = "Stages"
	_strip.add_theme_constant_override(&"separation", 4)
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strip)
	for i in (plan.stages as Array).size():
		var l := UiKit.label(KitchenCopy.stage_name(str(plan.stages[i].name)), UiTokens.STYLE_TYPE_LABEL, UiTokens.COLOR_TEXT_SECONDARY)
		l.name = "Stage%d" % (i + 1)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(84, STRIP_H)
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_strip.add_child(l)

func _build_keys() -> void:
	for h in 4:
		var b := _HeatKey.new(h, KitchenCopy.HEATS[h])
		b.name = "Heat_" + KitchenCopy.HEATS[h]
		b.pressed.connect(func(): set_heat(h))
		add_child(b)
		_keys.append(b)
	_refresh_keys()

func _refresh_keys() -> void:
	for i in _keys.size(): (_keys[i] as _HeatKey).on = i == heat

## The player turns the heat to `h` now (tests and the QA autoplay call it too): it holds from the next tick.
func set_heat(h: int) -> void:
	if not can_input() or h == heat or h < 0 or h > 3: return
	var t := elapsed()
	if t > int(plan.duration_ms): return
	inputs.append([t, h])
	_pending.append([CookGames.tdiv(t, int(plan.tick_ms)) + 1, h])
	heat = h
	_refresh_keys()
	sfx("knob")
	played.emit("heat")
	buzz(int(Glyphs.fx().get("heat", {}).get("haptic_shift_ms", 10)))

## The current stage's index at tick `tick`.
func stage_at(tick: int) -> int: return CookGames.heat_stage(plan, tick)

## The heat the pot is set to now (the last one in effect).
var _effective := 0

func _step(t: int) -> void:
	var live := running and not done   # not the rest of a stopped round stepped through at once (_ended): no sounds
	var want := CookGames.tdiv(t, int(plan.tick_ms))
	while _tick < mini(want, int(plan.ticks)):
		_tick += 1
		while not _pending.is_empty() and int(_pending[0][0]) <= _tick:
			_effective = int(_pending.pop_front()[1])
		temp = CookGames.heat_step(plan, temp, _effective, _tick)
		var k := stage_at(_tick)
		if _tick - int(plan.stages[k].from_tick) >= int(plan.grace_ticks):
			_in[k][1] += 1
			if temp >= int(plan.stages[k].lo) and temp <= int(plan.stages[k].hi): _in[k][0] += 1
		if (plan.flares as Array).has(_tick):
			if live: sfx("flare")
			pop("!", Glyphs.color("too_hot"), pot_point + Vector2(0, -50), true)
			buzz(int(Glyphs.fx().get("heat", {}).get("haptic_flare_ms", 30)))
		if _auto_skill >= 0.0: _autostep(_tick)
	# The flare's crackle as its sparks show (heat.flare_warn_ms before it).
	for f in plan.flares:
		var to_ms := int(f) * int(plan.tick_ms) - t
		if live and to_ms > 0 and to_ms <= int(Glyphs.fx().get("heat", {}).get("flare_warn_ms", 500)) and not _warned.has(f):
			_warned[f] = true
			sfx("flare_warn")
	var now := stage_at(_tick)
	if now != _shown_stage:
		_shown_stage = now
		if live: sfx("broth")   # the next stage's broth poured in
		pop(KitchenCopy.stage_name(str(plan.stages[now].name)), Glyphs.color("ui_primary"), pot_point + Vector2(0, 40), true)
	for i in _strip.get_child_count():
		var l := _strip.get_child(i) as Label
		l.add_theme_color_override(&"font_color", Glyphs.color("ui_primary") if i == now else UiTokens.COLOR_TEXT_SECONDARY)
	var target := float(Glyphs.fx().get("heat", {}).get("flame_scale", [0, 0.6, 0.85, 1.1])[_effective])
	_flames = lerpf(_flames, target, 0.2)
	_loops()

## The flame's and the sizzle's levels now (silent once the round is over).
func _loops() -> void:
	if flame_loop == null: return   # never shown
	var on := running and not done
	var st: Dictionary = plan.stages[stage_at(maxi(_tick, 1))]
	flame_loop.set_level(float(FLAME_LEVELS[_effective]) if on else 0.0, float(Glyphs.fx().get("heat", {}).get("flame_ease_ms", 200)))
	sizzle_loop.set_level(1.0 if on and temp >= int(st.lo) and temp <= int(st.hi) else 0.0)

## Stopped early (Stop cooking?, leaving): the pot goes Off from here (`[t, 0]`, the rest of the round counts as missed,
## SEN-C-222 §1), and the rest of the round is stepped as the judge will step it, so Done! says what the server will.
func _ended() -> void:
	_loops()   # the round is over: the flame and the sizzle fade out
	var t := stopped_at
	if t >= int(plan.duration_ms): return
	if heat != 0 and inputs.size() < int(plan.max_inputs):
		inputs.append([t, 0])
		_pending.append([CookGames.tdiv(t, int(plan.tick_ms)) + 1, 0])
		heat = 0
		_refresh_keys()
	var auto := _auto_skill
	_auto_skill = -1.0
	_step(int(plan.duration_ms))
	_auto_skill = auto

## Per stage, the share of judged ticks in its band (%), as the judge's detail.stages.
func stage_scores() -> Array:
	return _in.map(func(p): return CookGames.tdiv(int(p[0]) * 100, maxi(1, int(p[1]))))

func results() -> Array:
	var out: Array = []
	for pct in stage_scores():
		out.append("perfect" if int(pct) >= int(plan.perfect_pct) else ("good" if int(pct) >= int(plan.good_pct) else "miss"))
	return out

func ticks() -> Array:
	var out: Array = []
	var r := results()
	for i in (plan.stages as Array).size():
		out.append({"at": int(plan.stages[i].from_tick) * int(plan.tick_ms), "hit": r[i] != "miss"})
	return out

func score_line() -> String:
	return " · ".join(stage_scores().map(func(p): return "%d%%" % int(p)))

## QA autoplay: the server's calibration bot's controller (cook_bot.ts heatBot) with a skill's reaction time.
func autoplay(skill: float, seed: int) -> void:
	_auto_skill = skill
	_auto_rng.seed = seed

func _autostep(tick: int) -> void:
	var ms := tick * int(plan.tick_ms)
	if ms < _auto_next: return
	var st: Dictionary = plan.stages[stage_at(tick)]
	var mid := CookGames.tdiv(int(st.lo) + int(st.hi), 2)
	var hold := 0
	for i in 4:
		if absi(int(plan.targets[i]) - mid) < absi(int(plan.targets[hold]) - mid): hold = i
	var want := heat
	if temp < int(st.lo) + 20: want = 3 if mid - temp > 120 else hold + (1 if temp < mid else 0)
	elif temp > int(st.hi) - 20: want = 0 if temp - mid > 120 else hold - (1 if temp > mid else 0)
	elif absi(temp - mid) < 40: want = hold
	want = clampi(want, 0, 3)
	if want != heat:
		set_heat(want)
		_auto_next = ms + int(250.0 * pow(4.4, _auto_skill) * _auto_rng.randf_range(0.6, 1.4))

## The thermometer: 300 tall beside the pot, but never over the HUD and the stage strip under it (SEN-C-222 ③ B1, V-839)
## nor down into the heat keys.
func thermometer_rect() -> Rect2:
	var view := size if size.x > 0.0 else get_viewport_rect().size
	var top := maxf(pot_point.y - 150.0, top_y + 8.0 + STRIP_H + 12.0)
	var px: Array = Glyphs.fx().get("heat", {}).get("heat_button_px", [74, 68])
	var bottom := minf(top + 300.0, view.y - float(px[1]) - 96.0 - 24.0)
	return Rect2(view.x - 44.0, top, 18.0, maxf(bottom - top, 120.0))

func _draw() -> void:
	var view := size
	var k := stage_at(maxi(_tick, 1))
	var st: Dictionary = plan.stages[k]
	# the thermometer on the right, 0–1000 bottom to top
	var bar := thermometer_rect()
	var y_of := func(v: float) -> float: return bar.end.y - bar.size.y * clampf(v / 1000.0, 0.0, 1.0)
	draw_style_box(UiStyleBox.make(Color(UiTokens.COLOR_SURFACE, 0.95), 9.0), bar.grow(3.0))
	var band := Rect2(bar.position.x, y_of.call(float(st.hi)), bar.size.x, y_of.call(float(st.lo)) - y_of.call(float(st.hi)))
	var inside := temp >= int(st.lo) and temp <= int(st.hi)
	draw_rect(band, Color(Glyphs.color("perfect"), 0.95 if inside else 0.6))
	# the next stage's band, dashed, from next_band_preview_ms before it starts
	if k + 1 < (plan.stages as Array).size():
		var nxt: Dictionary = plan.stages[k + 1]
		var left_ms := int(nxt.from_tick) * int(plan.tick_ms) - elapsed()
		if left_ms <= int(Glyphs.fx().get("heat", {}).get("next_band_preview_ms", 1500)):
			var r := Rect2(bar.position.x - 4.0, y_of.call(float(nxt.hi)), bar.size.x + 8.0, y_of.call(float(nxt.lo)) - y_of.call(float(nxt.hi)))
			for i in 6:
				var a := r.position + Vector2(r.size.x * i / 6.0, 0)
				draw_line(a, a + Vector2(r.size.x / 12.0, 0), Glyphs.color("ui_primary"), 2.0)
				draw_line(a + Vector2(0, r.size.y), a + Vector2(r.size.x / 12.0, r.size.y), Glyphs.color("ui_primary"), 2.0)
	var fill := Glyphs.color("perfect") if inside else (Glyphs.color("too_hot") if temp > int(st.hi) else Glyphs.color("too_cold"))
	var ty: float = y_of.call(float(temp))
	draw_rect(Rect2(bar.position.x + 6.0, ty, 6.0, bar.end.y - ty), fill)
	draw_colored_polygon(PackedVector2Array([Vector2(bar.position.x - 2.0, ty), Vector2(bar.position.x - 14.0, ty - 7.0),
		Vector2(bar.position.x - 14.0, ty + 7.0)]), fill)
	if Glyphs.fx().get("heat", {}).get("show_target_marker", true):
		var gy: float = y_of.call(float(plan.targets[heat]))
		draw_polyline(PackedVector2Array([Vector2(bar.end.x + 2.0, gy), Vector2(bar.end.x + 14.0, gy - 7.0),
			Vector2(bar.end.x + 14.0, gy + 7.0), Vector2(bar.end.x + 2.0, gy)]), UiTokens.COLOR_TEXT_PRIMARY, 2.0, true)
	# out of the band: ▲ red / ▼ blue beside the pot, no words
	if not inside:
		var c := pot_point + Vector2(64, -30)
		var up := temp > int(st.hi)
		var pts := [c + Vector2(-8, 6), c + Vector2(8, 6), c + Vector2(0, -8)] if up else [c + Vector2(-8, -6), c + Vector2(8, -6), c + Vector2(0, 8)]
		draw_colored_polygon(PackedVector2Array(pts), fill)
	else:
		draw_arc(pot_point, 66.0, 0.0, TAU, 48, Color(Glyphs.color("perfect"), 0.5), 4.0, true)
	# a flare coming: sparks over the pot
	for f in plan.flares:
		var to_ms := int(f) * int(plan.tick_ms) - elapsed()
		if to_ms > 0 and to_ms <= int(Glyphs.fx().get("heat", {}).get("flare_warn_ms", 500)):
			for i in 5:
				var a := TAU * i / 5.0 + elapsed() * 0.01
				draw_circle(pot_point + Vector2(cos(a), sin(a) * 0.5) * 40.0 + Vector2(0, -20), 3.0, Glyphs.color("too_hot"), true, -1.0, true)
	# the flames under the pot, by heat
	if _flames > 0.05:
		for i in 3:
			var x := pot_point.x + (i - 1) * 26.0
			var h := 26.0 * _flames * (0.85 + 0.15 * sin(elapsed() * 0.02 + i))
			var base := pot_point.y + 64.0
			draw_colored_polygon(PackedVector2Array([Vector2(x - 9, base), Vector2(x + 9, base), Vector2(x, base - h)]), Color("F29B38"))
	# the stage progress under the strip
	if _strip:
		var l := _strip.get_child(k) as Control
		var from := int(st.from_tick) * int(plan.tick_ms)
		var to := (int(plan.stages[k + 1].from_tick) * int(plan.tick_ms)) if k + 1 < (plan.stages as Array).size() else int(plan.duration_ms)
		var share := clampf(float(elapsed() - from) / maxf(1.0, float(to - from)), 0.0, 1.0)
		var r := l.get_global_rect()
		r.position -= get_global_rect().position
		draw_line(Vector2(r.position.x, r.end.y), Vector2(r.position.x + r.size.x * share, r.end.y), Glyphs.color("perfect"), 3.0)

## One heat key: its word under 0–3 flames, dark when it is the heat the pot is on.
class _HeatKey extends Button:
	var level := 0
	var word := ""
	var on := false:
		set(v): on = v; queue_redraw()
	func _init(level_: int, word_: String) -> void:
		level = level_
		word = word_
		flat = true
		focus_mode = Control.FOCUS_NONE
		text = ""
		tooltip_text = word_
	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size)
		draw_style_box(UiStyleBox.make(Color("3A2E26") if on else UiTokens.COLOR_SURFACE, 12.0), r)
		var ink := Color.WHITE if on else UiTokens.COLOR_TEXT_PRIMARY
		for i in level:
			var x := size.x * 0.5 + (i - (level - 1) * 0.5) * 12.0
			draw_colored_polygon(PackedVector2Array([Vector2(x - 4, 26), Vector2(x + 4, 26), Vector2(x, 14)]), Color("F29B38"))
		var font := UiKit.font(&"bold")
		var w := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(font, Vector2((size.x - w) * 0.5, size.y - 14.0), word, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
