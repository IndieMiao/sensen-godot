extends P0FishingPanel
## The pier's fishing panel (C-232): the old polished panel (one thumb button: Cast → Hook → hold to Reel, the gauge
## beside the float, the outcome notice; LOCK-24) on the parcel save. Only the backend changes, as P0FishingPanel did for
## P0: `cast_line` gets the server's line (bite time; tier and seed from the bite on, C-241) back; the bite and hook window are timed on this
## device from the server's bite time; the reel runs locally on the cast's seed (ParcelFishing.step, the server's own
## steps) and sends `reel_line` with how long after the bite it hooked and one bit per step. The server replays the bits
## and decides; the result is the save's `fishing.last`. A stall or Stop after the bite sends `cancel_line` (C-260,
## SEN-Q-395: the player gave up — got away, nothing back); before the bite it gives all 5 back. A missed bite is a
## failed reel, not giving up: it sends `reel_line` hooked just after the window (got away, 3 back — 5 in the newbie
## period), once the server's clock is past the window too; turned down as early, again until this cast's deadline (C-275).
## A reel's trace turned down as early is sent again the same way (C-278).
## C-279: a cast whose answer was lost (NETWORK) may be in the water all the same, its Energy spent: the panel reads the save
## at once, and before the next cast while that read has not come in (`_unsure`), and fishes on the line the server holds
## (as on ALREADY_CASTING) instead of casting over it — a cast over it would take it in as given up (C-260: nothing back, a
## sure bite of C-252 spent on it).
## C-297: `cast_line` carries the spot the pier walked the player to (host.cast_spot); the server checks it fishes.
## C-241: until the bite the server's save holds the cast without its tier and seed (so a client cannot line in a cast it
## does not like for free); at the bite the panel reads the save again (host.read_line) and reels on what it shows. A
## Hook tapped before that answer is timed at the tap and the reel starts when the answer is in.
## C-252 (SEN-Q-375, P0 q(219)): one of the account's first two bites (ParcelFishing.sure_bite, `_sure`) keeps its hook
## window open and its reel off zero with no time limit, and a stalled frame is skipped — the server lands it anyway.
## It looks like any other bite: no words or marks (the Hook key's pop is P0's, SGODOT-480).
## FishingPresentation (pose, rod, line, float, landing arc) reads phase, held, model, landing and last_result().
## C-347 (the owner on SEN-Q-534, SEN-C-298 §2.2 step 8–9; LOCK-24 back to P0's way): a settled cast does not stay on a
## result card with an Again key. As P0's on_catch, the notice, key, hint and gauge fold away at once, the landing arc (or
## the ripples) plays out (STOW_S), then the panel closes itself and says `stowed` with the result's line (the catch's
## C-296 line, or C-341's failure line) for the pier to float over the player's head; the player walks free and casts
## again with a tap on the water. A Stop (X, Back) closes as before, without a line.
## It extends P0FishingPanel for its look only: the gauge kept off the player's box (player_rect, set by the pier each
## frame) and the Hook key's pop; nothing of the P0 runtime (rt stays null).
## SEN-C-796: a cast at a locked fishing spot is refused `Fishing Lv7 needed` / `Carbon Rod needed`; a catch at a spot with
## coins per cast says them after the fish (`Got Salmon ×1 · +14 coins`, one `· +1 coin`; last.coins).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
## Player-visible lines as PM finalised them on C-232#28 (C-45: short, no working shown). C-296: a catch says what it
## put in the bag ("caught": the bag's gains, "gain" each, joined by "gains_sep").
## C-347: a result floats (caught, escaped, missed, stopped) instead of a card; "unreachable_after" is the toast for a reel
## whose answer was lost (new; for PM under C-45).
## C-368 (V-1347): the frames between the panel's opening (the cast's set-up) and the cast going out (_parcel_cast).
const SEND_AFTER_FRAMES := 2
const LINES := {
	"ready": "Cast when you are ready.",
	# SEN-C-754 (R6): Fishing opens at a farm level (2); copy until PM finalises it (C-45).
	"locked": "Fishing opens at Farm Lv%d.",
	"casting": "Casting...",
	"watch": "Tap when a fish bites!",
	"bite": "A bite! Tap to hook!",
	"reel": "Keep the fish in the green bar.",
	"missed": "Missed the bite.",
	"escaped_line": "Reeling in…",
	"escaped": "No fish this time.",
	"escaped_head": "Fish escaped",
	"caught": "Got %s",
	"gain": "%s ×%d",
	"gains_sep": ", ",
	"saving": "Saving...",
	"stopped": "Fishing stopped.",
	"interrupted_head": "Fishing interrupted",
	"interrupted": "Cast again.",
	"no_energy": "Not enough Energy to cast.",
	"no_rod": "You need a fishing rod.",
	"no_bait": "That bait has run out.",
	"unreachable": "Couldn't reach the server. Tap Cast to retry.",
	"unreachable_after": "Couldn't reach the server.",
	# SEN-C-796: a locked fishing spot (the C-775 `Fishing Lv5 needed` form) and a catch's coins per cast; copy for PM (C-45).
	"spot_level": "Fishing Lv%d needed",
	"spot_rod": "%s needed",
	"spot_coins": "%s · +%d coins",
	"spot_coin": "%s · +%d coin",   # C-796#21: one coin is singular
}
## C-347: how long a settled cast stays before the panel stows (P0's on_catch): the landed fish's arc (1.25 s), the
## ripples of one that got away, a line in before the bite.
const STOW_S := {"caught": 1.3, "escaped": 0.7, "cancelled": 0.15}

## C-347: the panel closed itself after a settled cast, with the result's line: {text, icon (the fish's, or null), fish
## ("" none), refusal (why the server did not take it, "" when it did)}.
signal stowed(line: Dictionary)
## How often the bite read is tried again while the save still hides the cast, and how long past the hook window a
## tapped Hook waits for it before the line comes in.
const REVEAL_RETRY_S := 0.25
const REVEAL_GRACE_MS := 4000
## C-275, C-278: a reel_line turned down as early (REEL_INPUT too_fast: the device's bite came before the server's) is sent
## again until the server takes it, at least this long after the last try and doubling up to REEL_RETRY_MAX_S, and
## never past this cast's deadline on the server's clock as the device reckons it (_send_until_taken).
const REEL_RETRY_S := 0.4
const REEL_RETRY_MAX_S := 3.2

## The pier: send(commands) -> the store's result, farm (the save it holds), server_now() and selected_bait().
var host: Node
var _line := {}
var _bite_local := 0
var _hook_local := 0
var _hook_ms := 0
## When Hook was tapped (this device's clock), -1 before; the reel starts once the cast shows its tier and seed.
var _hook_at := -1
var _revealing := false
## C-279: the last cast's answer was lost and no read since has shown whether the server holds the line.
var _unsure := false
## C-296: the bag as it was before this cast's reel went to the server (null before then); a catch's line lists what the
## save's bag gained over it, so it always matches the bag.
var _bag_before = null
## C-268: an empty strip along the top of the hint line over the thumb key (kept in place whether the hint shows or not):
## the pier's toasts sit above it while the panel is open, so a toast (the Starter Rod's on a cast that read the save
## again) never lies under the Wait / Hook key.
var _toast_dock: Control
## C-324: the phase the thumb key's press now down began in ("" with none). The key acts on the lift: a press that began
## in another phase than the one it lifts in is no tap. (C-347: a settled cast has no key to lift on any more; the panel
## stows and only a tap on the water casts again.)
var _pressed_in := ""
## C-347: casts begun on this panel, so a stow waiting out a settled cast's arc does not close a later one.
var _cast_no := 0
## C-347: the settled cast's line for the float ({} before it settles).
var _outcome := {}

func _ready() -> void:
	super._ready()
	# The key's own press and lift; `pressed` (its tap) comes between them.
	_primary.button_down.connect(func(): _pressed_in = phase)
	_primary.button_up.connect(func(): _pressed_in = "")
	_toast_dock = Control.new()
	_toast_dock.name = "ToastDock"
	_toast_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_dock)

func _fit() -> void:
	super._fit()
	# C-645: the Stop key (X) at the top row's right end, the pier's bar ending short of it (host.stop_key_at), not over
	# its Energy capsule.
	if host != null and host.has_method("stop_key_at"): _close_button.global_position = host.stop_key_at(_close_button.size)
	if _toast_dock == null: return
	_toast_dock.position = Vector2(0, _guide.position.y)
	_toast_dock.size = Vector2(_root.size.x, 1)

## What the pier's toasts sit above while the panel is open (ToastLayer.anchor_above).
func toast_dock() -> Control:
	return _toast_dock

## C-348: the screen band the pier frames the player and the float in (P0 pond's _fishing_band): under the notice at its
## two-line height (NOTICE_H; it grows at the bite, and the framing must not drift with it), over the hint line above the key.
const NOTICE_H := 68.0
func view_band() -> Rect2:
	var notice := _message_card.get_global_rect()
	var top := notice.position.y + maxf(notice.size.y, NOTICE_H)
	return Rect2(0.0, top, get_viewport().get_visible_rect().size.x, maxf(1.0, _guide.get_global_rect().position.y - top))

## The last settled cast for the landing arc ({outcome, fish_id, tier}).
func last_result() -> Dictionary:
	return _last

## Open at the edge and cast right away (the tap on the water was the Cast).
func open_parcel(pier: Node, target: Vector3, title: String) -> void:
	host = pier
	landing = target
	place_name = title
	site_id = "aquatic_park"
	phase = "ready"
	model = {}
	_last = {}
	_gauge.model = {}
	for n in [_message_card, _primary, _guide, _gauge]: n.visible = true
	show()
	_fit.call_deferred()
	opened.emit(site_id)
	_parcel_cast()

func _action() -> void:
	var began := _pressed_in
	_pressed_in = ""
	if _suppress_next_click:
		_suppress_next_click = false
		return
	if busy or phase == "playing": return
	if began != "" and began != phase: return   # C-324: held on from before this phase, not a tap on it
	if phase == "hook": _hook()
	elif phase in ["ready", "error"]: _parcel_cast()   # C-347: never from a result: it stows

func _now() -> int: return Time.get_ticks_msec()

func _fishing() -> Dictionary:
	return Fishing.fishing_of(host.farm.get("fishing")) if host != null else Fishing.empty()

func _parcel_cast() -> void:
	busy = true
	_cast_no += 1
	_outcome = {}
	model = {}
	_last = {}
	_reported = false
	_sure = false
	_hook_at = -1
	_bag_before = null
	phase = "casting"
	_show_notice(LINES.casting)
	cast_started.emit()
	_refresh_button()
	# C-279: the last cast's answer was lost: the save first, and the line it shows is fished on. Unread, nothing is sent
	# (on the old save the cast would be refused, or take that line in as given up).
	if _unsure:
		var read: Dictionary = await host.read_line()
		if not is_inside_tree() or not visible:
			busy = false
			return
		if read.get("ok", false): _unsure = false
		if _unsure or _fishing().cast is Dictionary:
			busy = false
			if _unsure: _refused(read)
			else: _take_line()
			return
	var bait = host.selected_bait()
	var commands := []
	# A line still in the water (the app closed while fishing): line it in, in the same batch, before casting again.
	if _fishing().cast != null: commands.append({"type": "cancel_line"})
	var cast := {"type": "cast_line", "bait": bait}
	# C-297: the spot the pier walked the player to; the server checks it fishes.
	var spot = host.cast_spot() if host.has_method("cast_spot") else null
	if spot != null: cast["spot"] = spot
	commands.append(cast)
	# C-368 (V-1325, V-1347): the cast goes out SEND_AFTER_FRAMES frames after the panel opens: the frame that opens it sets
	# up the cast's presentation and this panel, the next draws them for the first time, and sending (and, offline,
	# settling it on the device) is left to the one after.
	for i in SEND_AFTER_FRAMES: await get_tree().process_frame
	if not is_inside_tree() or not visible:
		busy = false
		return
	var result: Dictionary = await host.send(commands)
	if not is_inside_tree() or not visible:
		busy = false
		return
	var code := str(result.get("code", ""))
	if not result.get("ok", false) and code == "NETWORK":
		# The answer is lost, perhaps not the cast: the save at once shows whether the line is in the water.
		_unsure = true
		var read: Dictionary = await host.read_line()
		if read.get("ok", false): _unsure = false
	busy = false
	if not is_inside_tree() or not visible: return
	if not result.get("ok", false):
		# The server holds a line (the lost cast, or one cast meanwhile): fish on it.
		if code in ["NETWORK", "ALREADY_CASTING"] and not _unsure and _fishing().cast is Dictionary: _take_line()
		else: _refused(result)
		return
	_take_line()

func _refused(result: Dictionary) -> void:
	phase = "ready"
	_show_notice(_refusal(result), "", "failed")
	_refresh_button()

## Fishes on the line the save holds (the cast just made, or the one the server kept from a cast whose answer was lost,
## C-279), timed from the server's clock: waiting for its bite, at the bite, or (a plain bite's window already over) missed.
func _take_line() -> void:
	_line = _fishing().cast if _fishing().cast is Dictionary else {}
	if _line.is_empty():
		phase = "ready"
		_show_notice(LINES.ready)
		_refresh_button()
		return
	# The bite on this device's clock: the server's bite time less its time now (carried from its last answer).
	_bite_local = _now() + int(_line.bite_at) - int(host.server_now())
	_hook_local = _bite_local + int(_line.hook_ms)
	_sure = Fishing.sure_bite(ParcelFarm.rules().fishing, _fishing())
	phase = "waiting"
	_gauge.model = {}
	_show_notice(LINES.watch)
	_refresh_button()

func _refusal(result: Dictionary) -> String:
	match str(result.get("code", "")):
		"NO_ENERGY": return LINES.no_energy
		"NO_ROD": return LINES.no_rod
		"NO_BAIT": return LINES.no_bait
		"CONDITION_NOT_MET": return LINES.locked % int(result.get("detail", {}).get("min_level", 2))
		"SPOT_LOCKED":
			var d: Dictionary = result.get("detail", {})
			if d.has("need"): return LINES.spot_level % int(d.need)
			return LINES.spot_rod % ParcelItems.name_of(str(d.get("rod", "")))
		"NETWORK": return LINES.unreachable
	return FishingPanel.error_text(str(result.get("code", "")))

## Hook tapped: timed now; the reel starts at once when the cast shows its tier and seed, else when the bite read answers.
func _hook() -> void:
	if _hook_at >= 0: return
	_hook_at = _now()
	if Fishing.shown(_line): _start_reel()
	elif not _revealing: _reveal()

## The save read again from the bite on until it shows this cast's tier and seed (C-241). Stops once the line is in or
## cast again; a Hook still waiting when the read cannot be had brings the line in.
func _reveal() -> void:
	_revealing = true
	var at := int(_line.get("at", -1))
	while true:
		await host.read_line()
		if not is_inside_tree() or not visible or _reported or phase != "hook" or int(_line.get("at", -1)) != at: break
		var cast = _fishing().cast
		if Fishing.shown(cast) and int(cast.at) == at:
			_line = cast
			if _hook_at >= 0: _start_reel()
			break
		# A sure bite (C-252) has no hook window: its grace runs from the Hook tap; untapped it just stops reading.
		if _now() > (maxi(_hook_local, _hook_at) if _sure else _hook_local) + REVEAL_GRACE_MS:
			if _hook_at >= 0: _line_in()
			break
		await get_tree().create_timer(REVEAL_RETRY_S).timeout
		if not is_inside_tree(): break
	_revealing = false

func _start_reel() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	var tier := Fishing.reel_tier(f, int(_line.rarity), Fishing.rod_of(f, str(_line.rod)))
	tier["sure"] = _sure
	set_meta("tier", tier)
	_hook_ms = clampi((_hook_at if _hook_at >= 0 else _now()) - _bite_local, 0, int(_line.hook_ms))
	model = Fishing.initial(f, int(_line.seed))
	inputs = ""
	_accumulator = 0
	phase = "playing"
	_gauge.bar_size = float(tier.bar_size)
	_gauge.fish_texture = P0Logic.icon("fish_sil")
	_show_notice(LINES.reel)
	_refresh_button()

func _process(dt: float) -> void:
	if not visible or host == null or busy: return
	var now := _now()
	if phase in ["waiting", "hook"]:
		if _hook_at >= 0:
			pass   # hooked in time; the reel starts when the bite read shows the cast (_reveal)
		elif now > _hook_local and not _sure:   # a sure bite's float stays down until the player hooks
			_show_notice(LINES.missed, LINES.escaped_head, "failed")
			_missed()
		elif now >= _bite_local and phase != "hook":
			phase = "hook"
			_show_notice(LINES.bite)
			Input.vibrate_handheld(80)
			_refresh_button()
			if not Fishing.shown(_line) and not _revealing: _reveal()
		elif phase == "hook" and auto_play and now > _bite_local + 300:
			_hook()
	elif phase == "playing":
		if dt > 0.5:   # a stalled frame (the app hidden, a hitch): the fish gets away; a sure bite just skips it
			if not _sure: _line_in()
			return
		_accumulator += dt
		var tier: Dictionary = get_meta("tier")
		var f: Dictionary = ParcelFarm.rules().fishing
		var step_s := float(f.reel.step_ms) / 1000.0
		while _accumulator >= step_s and model.outcome == "playing":
			_accumulator -= step_s
			if auto_play: held = float(model.fish) > float(model.bar)
			if inputs.length() < Fishing.MAX_INPUTS: inputs += "1" if held else "0"   # a sure reel has no step limit
			Fishing.step(f, model, held, tier)
		_gauge.model = model
		_gauge.queue_redraw()
		_message_card.visible = int(model.get("step", 0)) < 40
		_primary.set("progress", float(model.progress))
		_primary.set("pulling", held)
		_primary.queue_redraw()
		if model.outcome != "playing":
			phase = "settling"
			if model.outcome == "escaped": _show_notice(LINES.escaped_line, LINES.escaped_head, "failed")
			else: _show_notice(LINES.saving)
			_refresh_button()
			_send_reel()

## The reel's trace to the server; it replays it and says what came of it. The server takes it only once its own clock is
## past the trace's end too (bite + hook + one step_ms per input); reaching it sooner (a slow first answer, or a device
## whose bite came early: its clock ahead of the server's) is turned down and the trace sent again (C-278, as C-275's
## missed bite): _send_until_taken.
func _send_reel() -> void:
	if _reported: return
	_reported = true
	held = false
	busy = true
	var f: Dictionary = ParcelFarm.rules().fishing
	var line := _line
	_bag_before = _bag().duplicate()
	var trace := [{"type": "reel_line", "hook_ms": _hook_ms, "inputs": inputs}]
	var taken_at := int(line.bite_at) + _hook_ms + inputs.length() * int(f.reel.step_ms) - Fishing.REPLAY_SLACK_MS
	# A sure reel (C-252) has no step limit and the server no deadline for it: it may end past the cast's deadline, and
	# gets the grace past its own end instead.
	var result: Dictionary = await _send_until_taken(trace, taken_at, maxi(Fishing.deadline(f, line), taken_at + int(f.settle_grace_ms)))
	busy = false
	if not is_inside_tree(): return
	_settled(result)

## The hook window ran out untapped: hooked too late, a failed reel (C-260), not a line in. The server takes the claim
## only once its own clock is past the window too; a device whose bite came early (its clock ahead of the server's) is
## turned down (REEL_INPUT) and sends it again (C-275): it waits until the server's window is over as the answer's clock
## puts it, at least REEL_RETRY_S (doubling, REEL_RETRY_MAX_S at most), and stops once this cast's deadline is past.
func _missed() -> void:
	if _reported: return
	_reported = true
	held = false
	busy = true
	phase = "settling"
	_refresh_button()
	var f: Dictionary = ParcelFarm.rules().fishing
	var line := _line
	var late := [{"type": "reel_line", "hook_ms": int(line.hook_ms) + 1, "inputs": "0"}]
	# The server's clock at which it takes the claim (server reel_line: bite_at + hook_ms <= now + REPLAY_SLACK_MS).
	var taken_at := int(line.bite_at) + int(line.hook_ms) + 1 - Fishing.REPLAY_SLACK_MS
	var result: Dictionary = await _send_until_taken(late, taken_at, Fishing.deadline(f, line))
	busy = false
	if not is_inside_tree(): return
	_settled(result)

## Sends a reel_line, and while the server turns it down as early (REEL_INPUT too_fast) sends it again (C-275, C-278): it
## waits until `taken_at` (the server's clock at which it takes the claim, as the answer's clock puts it), at least
## REEL_RETRY_S after the last try (doubling, REEL_RETRY_MAX_S at most), and stops once that clock is past `give_up_at`.
## Any other answer (an unfinished trace, a lost line, a taken claim) is the result. The last answer is returned.
func _send_until_taken(commands: Array, taken_at: int, give_up_at: int) -> Dictionary:
	var pause := REEL_RETRY_S
	var result: Dictionary = await host.send(commands)
	while _early(result) and is_inside_tree():
		var now_s: int = host.server_now()
		if now_s > give_up_at: break
		await get_tree().create_timer(maxf(pause, float(taken_at - now_s) / 1000.0)).timeout
		if not is_inside_tree(): break
		pause = minf(pause * 2.0, REEL_RETRY_MAX_S)
		result = await host.send(commands)
	return result

## The server turned a reel_line down as sooner than its clock allows (REEL_INPUT too_fast; an answer without the reason
## is taken as one), not as a trace that does not finish (unfinished: sending it again cannot help).
static func _early(result: Dictionary) -> bool:
	if result.get("ok", false) or str(result.get("code", "")) != "REEL_INPUT": return false
	var detail = result.get("detail")
	return not detail is Dictionary or str(detail.get("reason", "too_fast")) == "too_fast"

## A stall or Stop with a line in the water: in it comes (the player gave up after the bite, all back before it).
func _line_in() -> void:
	if _reported: return
	_reported = true
	held = false
	busy = true
	phase = "settling"
	_refresh_button()
	var result: Dictionary = await host.send([{"type": "cancel_line"}])
	busy = false
	if not is_inside_tree(): return
	_settled(result)

## The cast is settled (the server took the reel, the late hook or the line in; or would not): its result for the
## presentation's arc and the float, the panel's cards and key folded away (P0's on_catch), and the panel stows once the
## arc has played (C-347).
func _settled(result: Dictionary) -> void:
	var last = _fishing().last
	phase = "result"
	# C-341: the failure line, not the reel's "Reeling in…"; a missed bite keeps its own line.
	_outcome = {"text": LINES.missed if _status.text == LINES.missed else LINES.escaped, "icon": null, "fish": "", "refusal": ""}
	if not result.get("ok", false) or not last is Dictionary:
		_last = {"outcome": "escaped"}
		model["outcome"] = "escaped"
		var code := str(result.get("code", ""))
		_outcome.refusal = LINES.unreachable_after if code == "NETWORK" else _refusal(result)
	else:
		match str(last.result):
			"landed":
				var fish := str(last.fish)
				var tier := int(ParcelFarm.rules().fishing.fish.get(fish, 1))
				_last = {"outcome": "caught", "fish_id": fish, "tier": tier}
				model["outcome"] = "caught"
				var text := caught_text(gains(_bag_before, _bag(), fish))
				if int(last.get("coins", 0)) > 0: text = coins_text(text, int(last.coins))   # SEN-C-796: the spot's coins
				_outcome = {"text": text, "icon": ParcelItems.icon_of(fish), "fish": fish, "refusal": ""}
			"cancelled":
				_last = {"outcome": "cancelled"}
				_outcome.text = LINES.stopped
			_:
				_last = {"outcome": "escaped"}
				model["outcome"] = "escaped"
				Input.vibrate_handheld(100)
	_refresh_button()
	_stow(_cast_no, float(STOW_S.get(str(_last.outcome), 0.7)))

## C-347: after `wait` (the arc), the panel closes on the settled cast `cast_no` and says its line, unless it was closed
## or cast again meanwhile.
func _stow(cast_no: int, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	if not is_inside_tree() or not visible or busy or phase != "result" or cast_no != _cast_no: return
	var line := _outcome
	hide()
	closed.emit()
	stowed.emit(line)

## The settled cast's line ({text, icon, fish, refusal}; {} before it settles).
func outcome() -> Dictionary:
	return _outcome

func _bag() -> Dictionary:
	var bag = host.farm.get("bag") if host != null else null
	return bag if bag is Dictionary else {}

## C-296: what a landed cast put in the bag, [[item, count], ...]: every item the bag holds more of than `before` (a spent
## bait, fewer, is not one), the landed fish first. A reel whose bag was not read before it (null) gives the fish ×1.
static func gains(before: Variant, after: Dictionary, fish: String) -> Array:
	if not before is Dictionary: return [[fish, 1]]
	var out := []
	for item in after:
		var n := int(after[item]) - int(before.get(item, 0))
		if n > 0: out.append([str(item), n])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] == fish and b[0] != fish)
	return out if not out.is_empty() else [[fish, 1]]

## SEN-C-796: a catch's line with the spot's coins after it: "… · +2 coins", one "… · +1 coin" (C-45, C-796#21).
static func coins_text(text: String, coins: int) -> String:
	return (LINES.spot_coin if coins == 1 else LINES.spot_coins) % [text, coins]

## The catch's line: "Got Pond Crucian ×1" (more gains joined).
static func caught_text(items: Array) -> String:
	var parts := PackedStringArray()
	for g in items: parts.append(LINES.gain % [ParcelItems.name_of(str(g[0])), int(g[1])])
	return LINES.caught % LINES.gains_sep.join(parts)

func _refresh_button() -> void:
	super._refresh_button()
	if phase == "result":   # C-347: as P0's on_catch, the result has no card or key: the float says it
		for n in [_message_card, _primary, _guide, _gauge]: n.visible = false

## Stop fishing: a line in the water comes in first (the server keeps none behind).
func _cancel(reason := "stopped") -> void:
	held = false
	if phase in ["waiting", "hook", "playing"] and not _reported:
		await _line_in()
	elif phase == "casting":
		return
	if phase == "result": return   # C-347: settled: it stows
	if reason == "interrupted": _show_notice(LINES.interrupted, LINES.interrupted_head, "failed")
	_refresh_button()

func close() -> void:
	if busy: return
	await _cancel()
	hide()
	closed.emit()
