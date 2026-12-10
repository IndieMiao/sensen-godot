extends Control
## One minigame round over the pushed-in stove (C-224; SEN-C-222 D-587, SEN-Q-360): the shared part of Add in Order,
## Heat Control and Chop Rhythm. The host (cottage_kitchen_ui.gd) gives the pot's saved plan and where the pot's mouth
## is on the screen, calls begin() after the opening countdown, and gets `finished(inputs)` when the plan's time is up
## or the player stops (stop(): what was played counts, the rest is a miss). Inputs are milliseconds from begin() on this
## device's clock, as the server replays them (cook_games.ts); the live Perfect / Good floats are this side's own
## judging, the dish's quality is the server's at collect. `clock` is replaceable for tests.
## Every kind draws itself as 2D overlays (no camera of its own, SEN-C-222 §4) and lists its result dots for Done! and
## the waiting bar's ticks (results(), ticks()).
signal finished(inputs: Array)
signal played(kind: String)   # an input landed (tests, haptics)

const Glyphs = preload("res://scenes/dynamic_farm/cook_glyphs.gd")
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")

var plan := {}
## The pot's mouth on the screen (the host's 3D pot, pushed in).
var pot_point := Vector2(180, 230)
## The safe top (the HUD's bottom) the game's top strip sits under.
var top_y := 100.0
var inputs: Array = []
var clock := Callable(Time, &"get_ticks_msec")
var running := false
var done := false
## When the round ended (ms from begin()): its full time, or earlier when the player stopped.
var stopped_at := 0
var _t0 := 0

func _init(plan_: Dictionary) -> void:
	plan = plan_
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Starts the round: t = 0 now.
func begin() -> void:
	_t0 = int(clock.call())
	running = true

## Whether another input counts: the round is on and the judge's max_inputs is not reached (past it the server drops
## them, so the live game takes none either).
func can_input() -> bool:
	return running and not done and inputs.size() < int(plan.get("max_inputs", 0))

## Milliseconds since begin().
func elapsed() -> int:
	return int(clock.call()) - _t0 if running else 0

func _process(_dt: float) -> void:
	if not running or done: return
	var t := elapsed()
	_step(mini(t, int(plan.duration_ms)))
	queue_redraw()
	if t >= int(plan.duration_ms): stop()

## Ends the round now (time up, or the player stopped): `finished` with what was played.
func stop() -> void:
	if done: return
	stopped_at = mini(elapsed(), int(plan.duration_ms))
	done = true
	running = false
	_ended()
	finished.emit(inputs.duplicate(true))

## The kind's work each frame, at `t` ms.
func _step(_t: int) -> void: pass

## The kind's last word when the round ends (misses for what was not played).
func _ended() -> void: pass

## Result dots for Done! (one per step / stage / bar): "perfect", "good" or "miss".
func results() -> Array: return []

## Where the waiting bar marks the round (ms from the pot's start) with each mark's result; [] draws none (SEN-C-222:
## Add in Order its cues, Heat Control its stages, Chop Rhythm none).
func ticks() -> Array: return []

## The judge's score line for Done! (`7 / 8`, `94% · 81%`).
func score_line() -> String: return ""

# ---------------------------------------------------------------- shared look
## A word that pops over the pot and fades (Perfect / Good / Miss / Not in recipe / Slip): `big` scales up and back.
func pop(text: String, tint: Color, at := Vector2.INF, big := false) -> void:
	var l := UiKit.label(text, UiTokens.STYLE_TYPE_HEADLINE, tint)
	l.name = "Pop"
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_color_override(&"font_outline_color", Color(1, 1, 1, 0.9))
	l.add_theme_constant_override(&"outline_size", 6)
	add_child(l)
	var size_now := l.get_combined_minimum_size()
	var where := (pot_point + Vector2(0, -70)) if at == Vector2.INF else at
	l.position = where - size_now * 0.5
	l.pivot_offset = size_now * 0.5
	var fx: Dictionary = Glyphs.fx().get("order", {})
	var tw := l.create_tween()
	if big:
		l.scale = Vector2.ONE * 0.6
		tw.tween_property(l, "scale", Vector2.ONE * float(fx.get("pop_scale", 1.2)), float(fx.get("pop_ms", 300)) / 2000.0)
		tw.tween_property(l, "scale", Vector2.ONE, float(fx.get("pop_ms", 300)) / 2000.0)
	tw.tween_property(l, "position:y", l.position.y - 24.0, 0.5)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.2)
	tw.tween_callback(l.queue_free)

## Shakes the node sideways (a decoy, a slip).
func shake(node: CanvasItem, px: float, ms: float) -> void:
	if node == null: return
	var base: Vector2 = node.get("position")
	var tw := create_tween()
	for i in 4: tw.tween_property(node, "position:x", base.x + (px if i % 2 == 0 else -px), ms / 4000.0)
	tw.tween_property(node, "position:x", base.x, ms / 4000.0)

## An ingredient's icon flying in an arc from `from` into the pot's mouth (the locked line: ingredients go into the pot,
## visibly; their timing by game per SEN-Q-350 / Q-360).
## C-692: `plop` its K2 sound as it lands in the pot (not for a decoy: its own sound is at the tap).
func fly_in(icon: Texture2D, from: Vector2, delay := 0.0, plop := true) -> void:
	var fx: Dictionary = Glyphs.fx().get("order", {})
	var t := TextureRect.new()
	t.texture = icon
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.size = Vector2(36, 36)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.position = from - t.size * 0.5
	t.modulate.a = 0.0 if delay > 0.0 else 1.0
	add_child(t)
	var arc := float(fx.get("fly_arc_px", 120))
	var secs := float(fx.get("fly_ms", 350)) / 1000.0
	var to := pot_point
	var tw := t.create_tween()
	if delay > 0.0:
		tw.tween_interval(delay)
		tw.tween_property(t, "modulate:a", 1.0, 0.01)
	tw.tween_method(func(k: float):
		var p := from.lerp(to, k) + Vector2(0, -arc * 4.0 * k * (1.0 - k))
		t.position = p - t.size * 0.5
		t.scale = Vector2.ONE * lerpf(1.0, 0.6, k), 0.0, 1.0, secs).set_ease(Tween.EASE_OUT)
	if plop: tw.tween_callback(sfx.bind("drop_in_pot"))
	tw.tween_callback(t.queue_free)

## C-692: the moment's sound (cook_minigame_fx.json `sfx`, SEN-C-690 §2.5), played on the SFX bus; `pitch` > 0 instead
## of the sound's jitter.
func sfx(key: String, pitch := 0.0) -> void:
	Sfx.play(self, Glyphs.sound(key), pitch)

## A short buzz on phones (SEN-C-222's haptics).
func buzz(ms: int) -> void:
	if ms > 0 and OS.has_feature("mobile"): Input.vibrate_handheld(ms)

## The colour for a result word.
static func tone(grade: String) -> Color:
	match grade:
		"perfect": return Glyphs.color("perfect", UiTokens.COLOR_GOLD_DEEP)
		"good": return Glyphs.color("good", UiPalette.primary())
		"decoy": return Glyphs.color("decoy")
	return Glyphs.color("miss", UiTokens.COLOR_DISABLED_INK)
