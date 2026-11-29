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
## C-241: until the bite the server's save holds the cast without its tier and seed (so a client cannot line in a cast it
## does not like for free); at the bite the panel reads the save again (host.read_line) and reels on what it shows. A
## Hook tapped before that answer is timed at the tap and the reel starts when the answer is in.
## C-252 (SEN-Q-375, P0 q(219)): one of the account's first two bites (ParcelFishing.sure_bite, `_sure`) keeps its hook
## window open and its reel off zero with no time limit, and a stalled frame is skipped — the server lands it anyway.
## It looks like any other bite: no words or marks (the Hook key's pop is P0's, SGODOT-480).
## FishingPresentation (pose, rod, line, float, landing arc) reads phase, held, model, landing and last_result().
## It extends P0FishingPanel for its look only: the gauge kept off the player's box (player_rect, set by the pier each
## frame) and the Hook key's pop; nothing of the P0 runtime (rt stays null).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
## The tier names in the result line, as P0's rarity names.
const TIERS := ["Common", "Fine", "Rare"]
## Player-visible lines as PM finalised them on C-232#28 (C-45: short, no working shown).
const LINES := {
	"ready": "Cast when you are ready.",
	"casting": "Casting...",
	"watch": "Tap when a fish bites!",
	"bite": "A bite! Tap to hook!",
	"reel": "Keep the fish in the green bar.",
	"missed": "Missed the bite.",
	"escaped_line": "Reeling in…",
	"escaped": "No fish this time.",
	"escaped_head": "Fish escaped",
	"caught_head": "Fish caught!",
	"caught": "%s · %s +1",
	"saving": "Saving...",
	"stopped": "Fishing stopped.",
	"interrupted_head": "Fishing interrupted",
	"interrupted": "Cast again.",
	"no_energy": "Not enough Energy to cast.",
	"no_rod": "You need a fishing rod.",
	"no_bait": "That bait has run out.",
	"unreachable": "Couldn't reach the server. Tap Cast to retry.",
}
## How often the bite read is tried again while the save still hides the cast, and how long past the hook window a
## tapped Hook waits for it before the line comes in.
const REVEAL_RETRY_S := 0.25
const REVEAL_GRACE_MS := 4000
## C-275: a missed bite's late hook turned down as early (REEL_INPUT: the device's bite came before the server's) is sent
## again until the server takes it, at least this long after the last try and doubling up to MISSED_RETRY_MAX_S, and
## never past this cast's deadline on the server's clock as the device reckons it.
const MISSED_RETRY_S := 0.4
const MISSED_RETRY_MAX_S := 3.2

## The pier: send(commands) -> the store's result, farm (the save it holds), server_now() and selected_bait().
var host: Node
var _line := {}
var _bite_local := 0
var _hook_local := 0
var _hook_ms := 0
## When Hook was tapped (this device's clock), -1 before; the reel starts once the cast shows its tier and seed.
var _hook_at := -1
var _revealing := false
## C-268: an empty strip along the top of the hint line over the thumb key (kept in place whether the hint shows or not):
## the pier's toasts sit above it while the panel is open, so a toast (the Starter Rod's on a cast that read the save
## again) never lies under the Wait / Hook key.
var _toast_dock: Control

func _ready() -> void:
	super._ready()
	_toast_dock = Control.new()
	_toast_dock.name = "ToastDock"
	_toast_dock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_dock)

func _fit() -> void:
	super._fit()
	if _toast_dock == null: return
	_toast_dock.position = Vector2(0, _guide.position.y)
	_toast_dock.size = Vector2(_root.size.x, 1)

## What the pier's toasts sit above while the panel is open (ToastLayer.anchor_above).
func toast_dock() -> Control:
	return _toast_dock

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
	if _suppress_next_click:
		_suppress_next_click = false
		return
	if busy or phase == "playing": return
	if phase == "hook": _hook()
	elif phase in ["ready", "result", "error"]: _parcel_cast()

func _now() -> int: return Time.get_ticks_msec()

func _fishing() -> Dictionary:
	return Fishing.fishing_of(host.farm.get("fishing")) if host != null else Fishing.empty()

func _parcel_cast() -> void:
	busy = true
	model = {}
	_last = {}
	_reported = false
	_sure = false
	_hook_at = -1
	phase = "casting"
	_show_notice(LINES.casting)
	cast_started.emit()
	_refresh_button()
	var bait = host.selected_bait()
	var commands := []
	# A line still in the water (the app closed while fishing): line it in, in the same batch, before casting again.
	if _fishing().cast != null: commands.append({"type": "cancel_line"})
	commands.append({"type": "cast_line", "bait": bait})
	var result: Dictionary = await host.send(commands)
	busy = false
	if not is_inside_tree() or not visible: return
	if not result.get("ok", false):
		phase = "ready"
		_show_notice(_refusal(result), "", "failed")
		_refresh_button()
		return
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

## The reel's trace to the server; it replays it and says what came of it.
func _send_reel() -> void:
	if _reported: return
	_reported = true
	held = false
	busy = true
	var result: Dictionary = await host.send([{"type": "reel_line", "hook_ms": _hook_ms, "inputs": inputs}])
	# The trace reached the server sooner than its own clock allows (a slow first answer): once more, a moment later.
	if not result.get("ok", false) and str(result.get("code", "")) == "REEL_INPUT" and is_inside_tree():
		await get_tree().create_timer(0.4).timeout
		result = await host.send([{"type": "reel_line", "hook_ms": _hook_ms, "inputs": inputs}])
	busy = false
	if not is_inside_tree(): return
	_settled(result)

## The hook window ran out untapped: hooked too late, a failed reel (C-260), not a line in. The server takes the claim
## only once its own clock is past the window too; a device whose bite came early (its clock ahead of the server's) is
## turned down (REEL_INPUT) and sends it again (C-275): it waits until the server's window is over as the answer's clock
## puts it, at least MISSED_RETRY_S (doubling, MISSED_RETRY_MAX_S at most), and stops once this cast's deadline is past.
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
	var pause := MISSED_RETRY_S
	var result: Dictionary = await host.send(late)
	while not result.get("ok", false) and str(result.get("code", "")) == "REEL_INPUT" and is_inside_tree():
		var now_s: int = host.server_now()
		if now_s > Fishing.deadline(f, line): break
		await get_tree().create_timer(maxf(pause, float(taken_at - now_s) / 1000.0)).timeout
		if not is_inside_tree(): break
		pause = minf(pause * 2.0, MISSED_RETRY_MAX_S)
		result = await host.send(late)
	busy = false
	if not is_inside_tree(): return
	_settled(result)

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

func _settled(result: Dictionary) -> void:
	var last = _fishing().last
	phase = "result"
	if not result.get("ok", false) or not last is Dictionary:
		_last = {"outcome": "escaped"}
		model["outcome"] = "escaped"
		_show_notice(_refusal(result), LINES.escaped_head, "failed")
		_refresh_button()
		return
	match str(last.result):
		"landed":
			var fish := str(last.fish)
			var tier := int(ParcelFarm.rules().fishing.fish.get(fish, 1))
			_last = {"outcome": "caught", "fish_id": fish, "tier": tier}
			model["outcome"] = "caught"
			_show_notice(LINES.caught % [ParcelItems.name_of(fish), TIERS[clampi(tier - 1, 0, TIERS.size() - 1)]], LINES.caught_head, "caught")
		"cancelled":
			_last = {"outcome": "cancelled"}
			_show_notice(LINES.stopped)
		_:
			_last = {"outcome": "escaped"}
			model["outcome"] = "escaped"
			if _message_card.visible and _notice_heading.text != LINES.escaped_head: _show_notice(LINES.escaped, LINES.escaped_head, "failed")
			Input.vibrate_handheld(100)
	_refresh_button()

func _refresh_button() -> void:
	super._refresh_button()
	if phase == "result":
		_guide.visible = false

## Stop fishing: a line in the water comes in first (the server keeps none behind).
func _cancel(reason := "stopped") -> void:
	held = false
	if phase in ["waiting", "hook", "playing"] and not _reported:
		await _line_in()
	elif phase == "casting":
		return
	if reason == "interrupted": _show_notice(LINES.interrupted, LINES.interrupted_head, "failed")
	_refresh_button()

func close() -> void:
	if busy: return
	await _cancel()
	hide()
	closed.emit()
