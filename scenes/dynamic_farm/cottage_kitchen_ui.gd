extends Node
## The cottage's stove (C-224): LOCK-20 v5's cooking panel with the owner's three minigames (SEN-Q-350) in SEN-C-222's
## shell (D-587, SEN-Q-360) — pick → play → wait → reveal → stash:
##   open      tapping the stove pushes the camera in on the first free burner (else the soonest done), the player steps
##             out of the shot; with two burners ‹ › at the sides and the `Stove 2/2` chip on top switch them (SEN-Q-343).
##   compose   the drawer (Cookbook / Experiment, `Cook`) under the A′ card: the pot's ingredients, the dish, its minigame's
##             chip (增补).
##   play      `Cook` starts the pot on the server; its saved plan is played: the drawer folds, the game's banner counts 3-2-1
##             (with a demo hand the first time a kind is played), then the round; ‹ › and the chip hide (增补). Back asks
##             `Stop cooking?` [Stop] [Keep cooking] (增补): stopping reports what was played.
##   done      `Done!` with the round's dots and score, no tier (the server's comes at collect).
##   wait      COOK-3 unchanged: the 3D pot over the scene (P0's wait pot), its countdown and bar, the bar's ticks by game
##             (Add in Order its cues, Heat Control its stages, Chop Rhythm none) in the round's colours.
##   reveal    when READY a tap on the pot collects it: the server replays the inputs and puts the dish in the bag; the
##             reveal shows the quality it gave; a tap sends the plate to the bag (`Bag ×N`) and the drawer comes back.
## A pot reported or not, left or not, cooks on: leaving mid-round reports nothing more (the inputs sent count, the rest
## are misses); a round never reported is judged on no inputs (SEN-C-222 §1).
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const Glyphs = preload("res://scenes/dynamic_farm/cook_glyphs.gd")
const Drawer = preload("res://scenes/dynamic_farm/cook_drawer.gd")
const Reveal = preload("res://scenes/dynamic_farm/cook_reveal.gd")
const WaitPot = preload("res://scenes/p0/kitchen/p0_wait_pot.gd")
const CookTimer = preload("res://scenes/p0/kitchen/p0_cook_timer.gd")
const GAMES := {
	"order": preload("res://scenes/dynamic_farm/cook_game_order.gd"),
	"heat": preload("res://scenes/dynamic_farm/cook_game_heat.gd"),
	"chop": preload("res://scenes/dynamic_farm/cook_game_chop.gd"),
}
const BAND_TOP := 0.29      # P0Kitchen's drawer band: the pot in the strip under the HUD to 29 %
const FOCUS_SIZE := 0.42    # … the shot 42 % of the room's view
const SEEN_PATH := "user://dynamic_farm_cook_seen.cfg"
## C-692: the countdown's last tick, this much higher (SEN-C-690 K1: "最后一拍可以高一点"), a fourth up.
const COUNT_LAST_PITCH := 1.335

enum Phase { IDLE, COMPOSE, INTRO, PLAY, DONE, WAIT, REVEAL }

var room   # parcel_cottage.gd
var phase := Phase.IDLE
var stove := 1
## QA only (the emulator recordings, debug builds): rounds play themselves at this skill (0 sharp … 1 sloppy); -1 off.
var autoplay := -1.0
var game: Control
var drawer: UiDrawer
var card: UiPotCard
var chip: PanelContainer
var reveal: Control
var _layer: Control
var _prev: Button
var _next: Button
var _stove_chip: UiGlassCapsule
var _banner: Control
var _done: Control
var _stop: Control
var _wait_pot: Control
var _timer: Control
var _pot_tap: Control
var _round_inputs: Array = []
var _round_stove := 0
var _collecting := false
var _stashed_in := "bag"   # SEN-C-225: where the revealed dish went (the bag or the warming cabinet)
var _cooking := false
## C-262: the dish last put on to cook (from either tab); the next compose selects it in Cookbook, so the same dish again
## needs no new pick after collecting (it was back on the first row).
var last_recipe := ""

## The QA switch for the emulator recordings (gather_qa_apk.sh GATHER_QA_ENTRY=kitchen): rounds play themselves at this
## skill, in debug builds only; a delivered package never has it.
const AUTOPLAY_SETTING := "sensen/dev/cook_autoplay"

func _init(room_) -> void:
	room = room_
	if OS.is_debug_build() and ProjectSettings.has_setting(AUTOPLAY_SETTING): autoplay = float(ProjectSettings.get_setting(AUTOPLAY_SETTING))

func is_open() -> bool: return phase != Phase.IDLE

## The pot on this burner in the save, or {}.
func pot() -> Dictionary: return Kitchen.pot_on(room.farm, stove)

# ---------------------------------------------------------------- open, close, switch
## Pushes in on burner `which` (default: the first free, else the soonest done) and opens what that burner is at.
func open(which := -1) -> void:
	if phase != Phase.IDLE: return
	room.close_bag()
	stove = which if which > 0 else _first_burner()
	_layer = Control.new()
	_layer.name = "KitchenLayer"
	_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room.ui_layer().add_child(_layer)
	room.ui_layer().move_child(_layer, room.ui_layer().get_child_count() - 2)   # under the toast
	room.set_room_controls(false)
	room.actor.visible = false
	_build_switch()
	_focus()
	_enter_burner()

func _first_burner() -> int:
	var n: int = room.stove_count()
	for i in range(1, n + 1):
		if Kitchen.pot_on(room.farm, i).is_empty(): return i
	var best := 1
	for i in range(1, n + 1):
		if int(Kitchen.pot_on(room.farm, i).get("ready_at", 0)) < int(Kitchen.pot_on(room.farm, best).get("ready_at", 0)): best = i
	return best

func _focus(ease := 0.0) -> void:
	room.focus("cam_stove_%d" % stove, {band = room.band_below_hud(BAND_TOP), size = room.view_size() * FOCUS_SIZE,
		release_on_move = false, ease_s = ease})

## The burner's state: nothing on it → compose; a pot → wait (its round is over or was never played here).
func _enter_burner() -> void:
	_clear_stage()
	if pot().is_empty(): _compose()
	else: _wait()

func close() -> void:
	if phase == Phase.IDLE: return
	if is_instance_valid(game) and not game.done: game.stop()
	phase = Phase.IDLE
	_clear_stage()
	if is_instance_valid(_layer): _layer.queue_free()
	_layer = null
	room.release_focus()
	room.actor.visible = true
	room.set_room_controls(true)

## Android Back: Stop cooking? in a round; a reveal moves on; else the kitchen closes. True when it took the Back.
func back() -> bool:
	match phase:
		Phase.IDLE: return false
		Phase.INTRO, Phase.PLAY:
			if is_instance_valid(_stop): _close_stop()
			else: _ask_stop()
			return true
		Phase.REVEAL:
			if is_instance_valid(reveal): reveal.dismiss()
			return true
		Phase.DONE: return true
	close()
	return true

## ‹ › and the top chip (SEN-Q-343: two burners after the extension; one burner shows neither).
func _build_switch() -> void:
	if room.stove_count() < 2: return
	_stove_chip = UiGlassCapsule.new()
	_stove_chip.name = "StoveChip"
	_layer.add_child(_stove_chip)
	_prev = _arrow("‹", -1)
	_next = _arrow("›", 1)
	_place_switch()

func _arrow(glyph: String, step: int) -> Button:
	var b := Button.new()
	b.name = "Prev" if step < 0 else "Next"
	b.text = glyph
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)
	b.theme_type_variation = UiTokens.BUTTON_CMD_SECONDARY_COMPACT
	b.pressed.connect(func(): switch(step))
	_layer.add_child(b)
	return b

func _place_switch() -> void:
	if _stove_chip == null: return
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	_stove_chip.text = "%s %d/%d" % [KitchenCopy.STOVE, stove, room.stove_count()]
	_stove_chip.reset_size()
	_stove_chip.position = Vector2((view.x - _stove_chip.size.x) * 0.5, UiTokens.SIZE_HUD_TOP + UiTokens.SIZE_HUD_H + 4.0)
	var y := pot_screen().y - UiTokens.SIZE_TOUCH_MIN * 0.5
	_prev.position = Vector2(22.0 - 8.0, y)
	_next.position = Vector2(view.x - 22.0 - UiTokens.SIZE_TOUCH_MIN + 8.0, y)
	_prev.disabled = stove <= 1
	_next.disabled = stove >= room.stove_count()

func _show_switch(on: bool) -> void:
	for c in [_stove_chip, _prev, _next]: if c != null: (c as Control).visible = on

## ‹ / › : the camera pans to the next burner (0.25 s ease, SEN-C-220 §2) and the card and drawer follow it.
func switch(step: int) -> void:
	if phase not in [Phase.COMPOSE, Phase.WAIT] or _cooking or _collecting: return
	var to := clampi(stove + step, 1, room.stove_count())
	if to == stove: return
	stove = to
	_focus(0.25)
	_place_switch()
	_enter_burner()

# ---------------------------------------------------------------- compose
func _compose() -> void:
	phase = Phase.COMPOSE
	_show_switch(true)
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	drawer = Drawer.new(clampf(view.y * 0.47, 280.0, 420.0), room.rules, room.farm)
	drawer.safe_bottom = room._safe_bottom()
	drawer.stove_free = pot().is_empty()
	if last_recipe != "": drawer.show_recipe(last_recipe)
	drawer.selection_changed.connect(_refresh_card)
	drawer.cook_requested.connect(_on_cook)
	drawer.close_requested.connect(close)
	_layer.add_child(drawer)
	card = UiPotCard.new()
	card.name = "PotCard"
	chip = _game_chip()
	card.add_footer(chip)
	_layer.add_child(card)
	_refresh_card()

## The A′ card for what the drawer has chosen: the ingredients (×N; Experiment's with ✕), the dish and its time, and the
## minigame's chip in it under the dish (增补).
func _refresh_card() -> void:
	if card == null or drawer == null: return
	var slots: Array = []
	var title := ""
	var tier := 0
	var kind := ""
	var c: Dictionary = drawer.chosen()
	var k: Dictionary = room.rules.kitchen
	if drawer.tab == 1:
		for id: String in drawer.mix:
			var s := UiPotSlot.new(UiPotSlot.State.FILLED)
			s.icon = KitchenCopy.item_icon(id)
			s.quantity = "×%d" % int(drawer.mix[id]) if int(drawer.mix[id]) > 1 else ""
			s.removable = true
			s.tapped.connect(func(): drawer.remove(id))
			slots.append(s)
		for i in range(drawer.mix.size(), 3): slots.append(UiPotSlot.new(UiPotSlot.State.EMPTY))
		title = KitchenCopy.dish_name(str(c.recipe)) if not c.is_empty() else (KitchenCopy.UNKNOWN_DISH if not drawer.mix.is_empty() else "")
	elif not c.is_empty():
		var rec: Dictionary = k.recipes[c.recipe]
		var got := Kitchen.ingredients_for(room.rules, room.farm, rec)
		for key: String in rec.items:
			var s := UiPotSlot.new(UiPotSlot.State.FILLED)
			var item: String = got.get("chosen", {}).get(key, key)
			s.icon = KitchenCopy.item_icon(item if not item.begins_with("@") else str(k.groups[key.substr(1)][0]))
			s.quantity = "×%d" % int(rec.items[key]) if int(rec.items[key]) > 1 else ""
			slots.append(s)
		title = KitchenCopy.dish_name(str(c.recipe))
	if not c.is_empty():
		var rec: Dictionary = k.recipes[c.recipe]
		tier = int(rec.tier)
		kind = Kitchen.game_of(k, rec)
	card.set_slots(slots)
	card.show_result(title, tier, "%d s" % int(k.tiers[str(tier)].cook_seconds) if tier > 0 else "")
	_set_chip(kind)
	_place_card()

func _game_chip() -> PanelContainer:
	var p := PanelContainer.new()
	p.name = "GameChip"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override(&"panel", UiStyleBox.make(Color(Glyphs.color("ui_primary"), 0.12), 11.0).with_margins(6, 3, 10, 3))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(row)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(16, 16)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(icon)
	var l := UiKit.label("", UiTokens.STYLE_C12_B, Glyphs.color("ui_primary"))
	l.name = "Name"
	row.add_child(l)
	return p

func _set_chip(kind: String) -> void:
	if chip == null: return
	chip.visible = kind != ""
	if kind == "": return
	(chip.find_child("Icon", true, false) as TextureRect).texture = Glyphs.game_icon(kind)
	(chip.find_child("Name", true, false) as Label).text = str(KitchenCopy.GAMES.get(kind, kind))

## The card centred under the pot, its bottom 8 over the drawer (LOCK-20 ⑤); the chip is its last row.
func _place_card() -> void:
	if card == null: return
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	card.reset_size()
	var bottom := (view.y - drawer.height - drawer.safe_bottom - 8.0) if is_instance_valid(drawer) else pot_screen().y + 150.0
	card.position = Vector2((view.x - card.size.x) * 0.5, bottom - card.size.y - 10.0)

func _on_cook(recipe: String, pick: Dictionary) -> void:
	if phase != Phase.COMPOSE or room.busy: return
	var command := {"type": "cook", "stove": stove, "recipe": recipe}
	if not pick.is_empty(): command.pick = pick
	drawer.cook_button.phase = CommandLifecycle.State.SUBMITTING
	_cooking = true
	_show_switch(false)
	var result: Dictionary = await room.send(command)
	_cooking = false
	if phase != Phase.COMPOSE: return
	_show_switch(true)
	if not result.get("ok", false):
		drawer.cook_button.phase = CommandLifecycle.State.IDLE
		room.toast(_refusal(str(result.get("code", ""))))
		drawer.set_farm(room.farm)
		return
	last_recipe = recipe
	_play()

static func _refusal(code: String) -> String:
	match code:
		"NOT_ENOUGH": return "Not enough ingredients"
		"STOVE_BUSY": return KitchenCopy.STOVE_BUSY
		"LOCKED": return "Not built yet"
		"VERSION_CONFLICT": return "Your farm was updated. Try again."
		"NETWORK": return "Can't reach the server. Try again."
	return "That didn't work."

# ---------------------------------------------------------------- play
## The pot is on: the drawer folds, the game slides in, its banner counts down, then the round.
func _play() -> void:
	var p := pot()
	if p.is_empty(): return
	phase = Phase.INTRO
	_show_switch(false)
	var shell: Dictionary = Glyphs.fx().get("shell", {})
	if is_instance_valid(drawer):
		var d := drawer
		drawer = null
		var tw := d.create_tween()
		tw.tween_property(d, "position:y", d.position.y + d.size.y, float(shell.get("drawer_hide_ms", 250)) / 1000.0)
		tw.tween_callback(d.queue_free)
	if is_instance_valid(card): card.queue_free()
	if is_instance_valid(chip): chip.queue_free()
	card = null
	chip = null
	var plan: Dictionary = p.game
	game = GAMES[str(plan.kind)].new(plan)
	game.name = "Game"
	game.pot_point = pot_screen()
	game.top_y = UiTokens.SIZE_HUD_TOP + UiTokens.SIZE_HUD_H + room._safe_top()
	game.finished.connect(_on_round_over)
	_layer.add_child(game)
	game.modulate.a = 0.0
	game.create_tween().tween_property(game, "modulate:a", 1.0, float(shell.get("game_ui_in_ms", 300)) / 1000.0)
	_banner = _intro_banner(str(plan.kind))
	_layer.add_child(_banner)
	var beats := int(shell.get("countdown_beats", 3))
	var beat := float(shell.get("countdown_beat_ms", 500)) / 1000.0
	var first := _first_time(str(plan.kind))
	if first: _demo_hand(str(plan.kind), beats * beat)
	for i in beats:
		if phase != Phase.INTRO: return
		(_banner.find_child("Count", true, false) as Label).text = str(beats - i)
		# C-692 (SEN-C-690 K1): the tick on each beat, the last one a little higher.
		if is_instance_valid(game): Sfx.play(game, Glyphs.sound("countdown_tick"), COUNT_LAST_PITCH if i == beats - 1 else 1.0)
		await room.get_tree().create_timer(beat).timeout
	if phase != Phase.INTRO or not is_instance_valid(game): return
	if is_instance_valid(_banner): _banner.queue_free()
	phase = Phase.PLAY
	game.begin()
	if autoplay >= 0.0: game.autoplay(autoplay, int(plan.seed) ^ 0x5eed)

## The opening banner: the kind's mark and name, the count (SEN-C-222 ①).
func _intro_banner(kind: String) -> Control:
	var p := PanelContainer.new()
	p.name = "Banner"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override(&"panel", UiStyleBox.make(Color(UiTokens.COLOR_SURFACE, 0.96), 18.0, Glyphs.color("ui_primary"), 2.0).with_margins(18, 12, 18, 12))
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(col)
	var icon := TextureRect.new()
	icon.texture = Glyphs.game_icon(kind)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(40, 40)
	col.add_child(icon)
	var name := UiKit.label(str(KitchenCopy.GAMES.get(kind, kind)), UiTokens.STYLE_TITLE_XB20, Glyphs.color("ui_primary"))
	name.name = "Name"
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(name)
	var count := UiKit.label("3", UiTokens.STYLE_QUANTITY_XB32)
	count.name = "Count"
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(count)
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	p.reset_size()
	p.position = Vector2((view.x - 200.0) * 0.5, view.y * 0.36)
	p.custom_minimum_size.x = 200.0
	return p

## The first time a kind is played on this device: a pointing hand shows where to tap during the count (SEN-C-222 ①).
func _first_time(kind: String) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(SEEN_PATH)
	if cfg.get_value("seen", kind, false): return false
	cfg.set_value("seen", kind, true)
	cfg.save(SEEN_PATH)
	return true

func _demo_hand(kind: String, secs: float) -> void:
	var hand := _Hand.new()
	hand.name = "DemoHand"
	_layer.add_child(hand)
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	var at := Vector2(view.x * 0.5, view.y - 150.0) if kind != "heat" else Vector2(view.x * 0.62, view.y - 130.0)
	if kind == "chop": at = Vector2(view.x * 0.5, view.y * 0.72)
	hand.position = at
	var loops := int(Glyphs.fx().get("shell", {}).get("first_time_demo_loops", 2))
	var tw := hand.create_tween()
	for i in loops:
		tw.tween_property(hand, "scale", Vector2.ONE * 0.85, secs / loops * 0.5)
		tw.tween_property(hand, "scale", Vector2.ONE, secs / loops * 0.5)
	tw.tween_callback(hand.queue_free)

## Back in a round: `Stop cooking?` (SEN-C-222 §1): Stop reports what was played and the pot cooks on; Keep cooking goes on.
func _ask_stop() -> void:
	var sheet := PanelContainer.new()
	sheet.name = "StopCooking"
	sheet.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, 18.0).with_margins(16, 16, 16, 16))
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 10)
	sheet.add_child(col)
	var title := UiKit.label(KitchenCopy.STOP_TITLE, UiTokens.STYLE_TITLE_XB20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var stop := UiCommandButton.new(KitchenCopy.STOP, UiCommandButton.Kind.SECONDARY)
	stop.name = "Stop"
	stop.activated.connect(func():
		_close_stop()
		if is_instance_valid(game) and not game.done:
			if not game.running: game.begin()
			game.stop())
	col.add_child(stop)
	var keep := UiCommandButton.new(KitchenCopy.KEEP)
	keep.name = "Keep"
	keep.activated.connect(_close_stop)
	col.add_child(keep)
	var scrim := ColorRect.new()
	scrim.name = "StopScrim"
	scrim.color = Color(0, 0, 0, 0.4)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.add_child(sheet)
	_layer.add_child(scrim)
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	sheet.custom_minimum_size.x = 260.0
	sheet.reset_size()
	sheet.position = (view - sheet.size) * 0.5
	_stop = scrim

func _close_stop() -> void:
	if is_instance_valid(_stop): _stop.queue_free()
	_stop = null

## The round is over: its inputs go to the server now; `Done!` shows the round's dots and score, then the wait.
func _on_round_over(inputs: Array) -> void:
	_close_stop()
	if is_instance_valid(_banner): _banner.queue_free()
	phase = Phase.DONE
	_round_inputs = inputs
	_round_stove = stove
	_report(stove, inputs)
	var shell: Dictionary = Glyphs.fx().get("shell", {})
	_done = _done_stamp(game.results(), game.score_line())
	_layer.add_child(_done)
	_done.scale = Vector2.ONE * 1.3
	_done.create_tween().tween_property(_done, "scale", Vector2.ONE, float(shell.get("done_stamp_ms", 350)) / 1000.0) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await room.get_tree().create_timer((float(shell.get("done_stamp_ms", 350)) + float(shell.get("done_hold_ms", 900))) / 1000.0).timeout
	if phase != Phase.DONE: return
	_wait()

## Reports a round's inputs; a lost reply (no network, or the save moved on: the refusal brings the save) is tried again,
## twice more, so a played round is not judged on nothing.
func _report(at: int, inputs: Array) -> void:
	for attempt in 3:
		var result: Dictionary = await room.send({"type": "cook_inputs", "stove": at, "inputs": inputs})
		if result.get("ok", false) or str(result.get("code", "")) not in ["NETWORK", "VERSION_CONFLICT"]: return
		if not is_instance_valid(room) or not room.is_inside_tree(): return
		await room.get_tree().create_timer(0.5 * (attempt + 1)).timeout

func _done_stamp(results: Array, score: String) -> Control:
	var p := PanelContainer.new()
	p.name = "Done"
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, 18.0, Glyphs.color("ui_primary"), 2.0).with_margins(24, 12, 24, 12))
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	p.add_child(col)
	var word := UiKit.label(KitchenCopy.DONE, UiTokens.STYLE_TITLE_XB20, Glyphs.color("ui_primary"))
	word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(word)
	var dots := HBoxContainer.new()
	dots.name = "Dots"
	dots.alignment = BoxContainer.ALIGNMENT_CENTER
	dots.add_theme_constant_override(&"separation", 6)
	col.add_child(dots)
	for g in results:
		var d := ColorRect.new()
		d.custom_minimum_size = Vector2(14, 14)
		d.color = GAMES.order.tone(str(g))
		dots.add_child(d)
	var s := UiKit.label(score, UiTokens.STYLE_C12_B, UiTokens.COLOR_TEXT_SECONDARY)
	s.name = "Score"
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(s)
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	p.custom_minimum_size.x = 160.0
	p.reset_size()
	p.position = Vector2((view.x - p.size.x) * 0.5, view.y * 0.42)
	p.pivot_offset = p.size * 0.5
	return p

# ---------------------------------------------------------------- wait, collect, reveal
## COOK-3 as P0's: the 3D pot over the scene (its tumble), the countdown under it and the bar with the round's ticks;
## when the dish is done (READY) a tap on the pot collects it.
func _wait() -> void:
	_clear_stage()
	var p := pot()
	if p.is_empty():
		_compose()
		return
	phase = Phase.WAIT
	_show_switch(true)
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	_wait_pot = WaitPot.new()
	_wait_pot.name = "WaitPot"
	_layer.add_child(_wait_pot)
	var node: Node3D = room.pot_node(stove)
	var basis: Basis = node.global_transform.basis if node else Basis()
	_wait_pot.setup(room.cam.global_transform.basis, basis, "pot_normal", maxf(1.0, room.get_viewport().get_final_transform().get_scale().x))
	if node: room.pot_node(stove).visible = false
	_wait_pot.fly_in(pot_screen(), 0.6)
	_timer = CookTimer.new()
	_timer.name = "Timer"
	_layer.add_child(_timer)
	_timer.total_ms = float(int(p.ready_at) - int(p.started_at))
	var marks := _ticks(p)
	_timer.heat_at = marks.map(func(m): return float(m.at))
	for i in marks.size(): _timer.results[i] = bool(marks[i].hit)
	card = UiPotCard.new()
	card.name = "PotCard"
	card.show_result(KitchenCopy.dish_name(str(p.recipe)), int(room.rules.kitchen.recipes.get(str(p.recipe), {}).get("tier", 0)))
	chip = _game_chip()
	card.add_footer(chip)
	_layer.add_child(card)
	_set_chip(str(p.game.kind))
	_pot_tap = Control.new()
	_pot_tap.name = "PotTap"
	_pot_tap.position = WaitPot.BOX.position + Vector2((view.x - 360.0) * 0.5, 0)
	_pot_tap.size = WaitPot.BOX.size
	_pot_tap.mouse_filter = Control.MOUSE_FILTER_STOP
	_pot_tap.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT) or (e is InputEventScreenTouch and e.pressed):
			collect())
	_layer.add_child(_pot_tap)

## The bar's marks for the pot's saved plan and inputs (SEN-C-222 ④): Add in Order its cues, Heat Control its stages,
## Chop Rhythm none; each in the round's colour (judged here on what was reported, for show only).
func _ticks(p: Dictionary) -> Array:
	var plan: Dictionary = p.game
	var inputs: Array = p.inputs if p.get("inputs") is Array else (_round_inputs if _round_stove == stove else [])
	var r := CookGames.judge(plan, inputs)
	var out: Array = []
	match str(plan.kind):
		"order":
			for i in (plan.cues as Array).size():
				out.append({"at": int(plan.cues[i]), "hit": str(r.detail.grades[i]) != "miss"})
		"heat":
			for i in (plan.stages as Array).size():
				out.append({"at": int(plan.stages[i].from_tick) * int(plan.tick_ms), "hit": int(r.detail.stages[i]) >= int(plan.good_pct)})
	return out

func _process(_dt: float) -> void:
	if phase == Phase.IDLE: return
	if is_instance_valid(game) and phase in [Phase.INTRO, Phase.PLAY]: game.pot_point = pot_screen()
	if phase == Phase.WAIT and is_instance_valid(_timer):
		var p := pot()
		if p.is_empty(): return
		var now: int = room.server_now()
		_timer.elapsed_ms = clampf(float(now - int(p.started_at)), 0.0, _timer.total_ms)
		var mouth: Vector2 = _wait_pot.mouth_screen()
		_timer.place(mouth.x, mouth.y + 127.0)
		if card:
			card.reset_size()
			card.position = Vector2(mouth.x - card.size.x * 0.5, mouth.y + 170.0)
	if phase == Phase.COMPOSE: _place_card()
	if _stove_chip: _place_switch()

## The dish a collect put away and where (SEN-C-225: the warming cabinet while it has room, else the bag), from the bag and
## the cabinet before it: {id, where}.
static func collected(farm: Dictionary, bag_before: Dictionary, cabinet_before: Dictionary) -> Dictionary:
	var cabinet: Dictionary = Kitchen.kitchen(farm).get("cabinet", {})
	for id: String in cabinet:
		if int(cabinet[id]) > int(cabinet_before.get(id, 0)): return {"id": id, "where": "cabinet"}
	var bag: Dictionary = farm.get("bag", {})
	for id: String in bag:
		if id.begins_with("dish_") and int(bag[id]) > int(bag_before.get(id, 0)): return {"id": id, "where": "bag"}
	return {"id": "", "where": "bag"}

## Where a collected dish went and how many are there now: `Bag · Herbal Tea ×1`, `Cabinet · Herbal Tea ×1`.
static func stash_line(farm: Dictionary, dish: String, where: String) -> String:
	if where == "cabinet":
		return KitchenCopy.IN_CABINET % [KitchenCopy.item_name(dish), int(Kitchen.kitchen(farm).get("cabinet", {}).get(dish, 0))]
	return KitchenCopy.IN_BAG % [KitchenCopy.item_name(dish), int(farm.get("bag", {}).get(dish, 0))]

## Collects the done pot: the server judges it and puts the dish away (the bag, or the warming cabinet first with
## SEN-C-225); the reveal shows the quality it gave.
func collect() -> void:
	if phase != Phase.WAIT or _collecting: return
	var p := pot()
	if p.is_empty() or room.server_now() < int(p.ready_at): return
	_collecting = true
	var at := stove
	var before: Dictionary = room.farm.get("bag", {}).duplicate()
	var kept: Dictionary = Kitchen.kitchen(room.farm).get("cabinet", {}).duplicate()
	var result: Dictionary = await room.send({"type": "collect_dish", "stove": at})
	_collecting = false
	var got := collected(room.farm, before, kept) if result.get("ok", false) else {}
	# Closed or moved on while the reply was on its way: the dish is put away all the same, nothing to reveal here.
	if phase != Phase.WAIT or stove != at or _layer == null:
		if result.get("ok", false): room.toast(stash_line(room.farm, str(got.id), str(got.where)))
		return
	if not result.get("ok", false):
		room.toast("Not ready yet" if str(result.get("code", "")) == "NOT_READY" else _refusal(str(result.get("code", ""))))
		return
	var dish := str(got.id)
	_stashed_in = str(got.where)
	var parsed := Kitchen.parse_dish(dish)
	_clear_stage()
	phase = Phase.REVEAL
	_show_switch(false)
	reveal = Reveal.new(str(parsed.get("recipe", p.recipe)), int(parsed.get("quality", 0)), pot_screen())
	reveal.dismissed.connect(_stash.bind(dish))
	_layer.add_child(reveal)

## The plate flies to the bag; the top strip names where it went and how many there are (C-220: the bag here, the warming
## cabinet with SEN-C-225); then the drawer comes back for the next pot.
func _stash(dish: String) -> void:
	var shell: Dictionary = Glyphs.fx().get("shell", {})
	if is_instance_valid(reveal) and reveal.plate != null:
		var plate: Control = reveal.plate
		var view: Vector2 = room.get_viewport().get_visible_rect().size
		var tw := plate.create_tween().set_parallel(true)
		tw.tween_property(plate, "position", Vector2(24.0, view.y - 80.0), float(shell.get("stash_fly_ms", 400)) / 1000.0)
		tw.tween_property(plate, "scale", Vector2.ONE * 0.2, float(shell.get("stash_fly_ms", 400)) / 1000.0)
		await tw.finished
		var r := reveal
		reveal = null
		if is_instance_valid(r): r.queue_free()
	room.toast(stash_line(room.farm, dish, _stashed_in))
	if phase == Phase.REVEAL:
		phase = Phase.COMPOSE
		_enter_burner()

# ---------------------------------------------------------------- shared
## The burner's pot mouth on the screen (its use_stove_N point, a little over it).
func pot_screen() -> Vector2:
	var a: Marker3D = room.anchor("pot_%d" % stove)
	if a == null: return room.get_viewport().get_visible_rect().size * Vector2(0.5, 0.3)
	return room.cam.unproject_position(a.global_position + Vector3(0, 0.12, 0))

func _clear_stage() -> void:
	for n in [drawer, card, chip, game, _banner, _done, _stop, _timer, _pot_tap, reveal]:
		if is_instance_valid(n): (n as Node).queue_free()
	if is_instance_valid(_wait_pot):
		_wait_pot.queue_free()
		var node: Node3D = room.pot_node(stove)
		if node: node.visible = true
	for i in range(1, Kitchen.MAX_STOVES + 1):
		var n: Node3D = room.pot_node(i)
		if n and phase != Phase.WAIT: n.visible = true
	drawer = null
	card = null
	chip = null
	game = null
	_banner = null
	_done = null
	_stop = null
	_timer = null
	_pot_tap = null
	_wait_pot = null
	reveal = null

## A simple pointing hand (the first time's demo): a disc and a finger.
class _Hand extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		draw_circle(Vector2(0, 14), 14.0, Color(1, 0.92, 0.82, 0.95), true, -1.0, true)
		draw_rect(Rect2(-5, -16, 10, 28), Color(1, 0.92, 0.82, 0.95))
		draw_arc(Vector2(0, 14), 14.0, 0.0, TAU, 32, Color(0.35, 0.28, 0.22), 2.0, true)
