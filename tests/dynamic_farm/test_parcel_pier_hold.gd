extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-324 (SEN-C-296's V-1036, C-296#29): a finger still on the pier's thumb key when the cast's result comes up (the key
## turns Again) does not cast again when it lifts: only a press that begins on the result is an Again. Driven by real
## pointer presses and releases on the key (pushed into the viewport, as a finger's are), not by calling the panel:
##   reel            held from the reel through its end and the save (a sure bite, it lands);
##   saving          pressed after the reel ended, while its trace goes to the server ("Saving"), lifted on the result
##                   (lands) — the device's case: before C-324 the lift cast again, 5 more Energy;
##   missed          pressed on a plain bite and held while its hook window runs out: a missed bite, got away;
##   escaped         pressed during a plain reel that the fish gets away from, lifted on the result;
##   escaped_saving  pressed once that reel ended, while it goes to the server ("Reeling in"), lifted on the result.
## C-347 (SEN-Q-534): there is no Again any more: as the cast settles the key folds away and the panel stows by itself.
## The finger lifts as it settles ("reel", "missed", "escaped") or once the panel has stowed ("saving", "escaped_saving").
## Each way the save does not change (no cast, Energy as it was), and a tap on the water then casts as before (one cast,
## its Energy). On helpers of test_parcel_pier.gd, in a file of its own (the CI per-file limit).
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_hold.gd
## Slow frames as on a loaded machine (C-361), as test_parcel_pier.gd:
##   PARCEL_PIER_FRAME_MS=40 godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_hold.gd

## How long the save is watched after the finger lifts (game time).
const AFTER_S := 1.5

func _run() -> void:
	summary = "PARCEL_PIER_HOLD"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	_slow_frames()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	await _held_sure("reel")
	await _held_sure("saving")
	await _held_plain("missed")
	await _held_plain("escaped")
	await _held_plain("escaped_saving")
	_finish(router, real_router)

## A finger on the panel's thumb key, as the device's touch reaches the GUI (a left button at the key's centre).
func _finger(panel: Node, down: bool) -> void:
	var at: Vector2 = panel._primary.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	move.button_mask = MOUSE_BUTTON_MASK_LEFT if not down else 0
	root.push_input(move, true)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(e, true)

func _tap(panel: Node) -> void:
	_finger(panel, true)
	await process_frame
	_finger(panel, false)
	await process_frame

## A pier on a save with a rod and `bites` bites behind it (0: a new account's, sure bites), the panel waiting for its bite.
func _pier_at(tag: String, bites: int) -> Node3D:
	var store := _flaky("hold_" + tag)
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm["fishing"] = {"cast": null, "casts": bites, "caught": {}, "landed_at": null, "gifted_at": T0 - 86400000,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": bites}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	pier.set_meta("store", store)
	await _until_read(pier)
	pier.panel.auto_play = false
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "%s: a tap on the water" % tag)
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	var sure := bites < int(ParcelFarm.rules().fishing.get("sure_bites", 0))
	_check(pier.panel.phase in ["waiting", "hook"] and pier.panel._sure == sure,
		"%s: the cast waits for a %s bite (%s)" % [tag, "sure" if sure else "plain", pier.panel.phase])
	return pier

func _saved(pier: Node3D) -> Dictionary:
	return (pier.get_meta("store") as FlakyStore).inner._load()

## The finger, down since `tag`'s moment, lifts as the cast settles (its key folded away) or, `late`, once the panel has
## stowed: nothing goes out and the save stays as it was; then a tap on the water casts once, 5 Energy, as before.
func _lift_then_cast(pier: Node3D, tag: String, outcome: String, late: bool) -> void:
	var panel: Node = pier.panel
	var store: FlakyStore = pier.get_meta("store")
	await _until(func() -> bool: return panel.phase == "result" and not panel.busy, REEL_S)
	await process_frame
	_check(panel.phase == "result" and not panel._primary.visible and not panel._message_card.visible
		and str(panel.last_result().get("outcome", "")) == outcome,
		"%s: the result (%s) comes in under the finger: no key, no card (%s)" % [tag, outcome, panel.last_result()])
	var before := _saved(pier)
	var sent := store.sent.duplicate()
	var fs := Fishing.fishing_of(before.farm.fishing)
	if late: await _until(func() -> bool: return not panel.visible, REPLY_S)
	_finger(panel, false)
	await _until(func() -> bool: return false, AFTER_S)
	var after := _saved(pier)
	_check(not panel.visible and store.sent == sent and after == before and Fishing.fishing_of(after.farm.fishing).cast == null,
		"%s: the finger lifts %s: no cast, the save as it was (casts %d → %d, Energy %d → %d, sent %s)" % [tag,
			"after the panel stowed" if late else "as it settles", int(fs.casts), int(Fishing.fishing_of(after.farm.fishing).casts),
			int(before.farm.energy.value), int(after.farm.energy.value), store.sent.slice(sent.size())])
	_check(not is_instance_valid(pier.view) and pier.actor.state != "locked", "%s: the panel stowed, the player free" % tag)
	await _until(func() -> bool: return false, pier.RECAST_GUARD_MS / 1000.0 + 0.05)
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "%s: a tap on the water" % tag)
	await _until(func() -> bool: return panel.visible and not panel.phase in ["result", "casting"], REPLY_S)
	var again := _saved(pier)
	var cost := int(ParcelFarm.rules().fishing.cast_energy)
	var cast_at := int(Fishing.fishing_of(again.farm.fishing).cast.at) if Fishing.fishing_of(again.farm.fishing).cast is Dictionary else 0
	var e_before := int(ParcelFarm.settle_energy(ParcelFarm.rules(), before.farm.duplicate(true), cast_at).value)
	_check(panel.phase in ["waiting", "hook"] and store.sent.slice(sent.size()) == ["cast_line"]
		and int(Fishing.fishing_of(again.farm.fishing).casts) == int(fs.casts) + 1 and Fishing.fishing_of(again.farm.fishing).cast is Dictionary
		and int(ParcelFarm.settle_energy(ParcelFarm.rules(), again.farm.duplicate(true), cast_at).value) == e_before - cost,
		"%s: the tap on the water casts once as before (%s, sent %s, casts %d, Energy %d → %d)" % [tag, panel.phase,
			store.sent.slice(sent.size()), int(Fishing.fishing_of(again.farm.fishing).casts), int(before.farm.energy.value), int(again.farm.energy.value)])
	await panel.close()
	await _drop(pier)

## A new account's sure bite, hooked and reeled in (auto_play keeps the band on the fish, as a player does): the finger
## goes down during the reel ("reel") or once it has ended and its trace is on the way ("saving"), and lifts on the result.
func _held_sure(when: String) -> void:
	var tag := "held from the %s" % when
	var pier := await _pier_at(tag, 0)
	var panel: Node = pier.panel
	panel.auto_play = true
	if when == "reel":
		await _until(func() -> bool: return panel.phase == "playing" and int(panel.model.get("step", 0)) > 5, REEL_S)
		_check(panel.phase == "playing", "%s: the reel plays (%s)" % [tag, panel.phase])
	else:
		await _until(func() -> bool: return panel.phase == "settling", REEL_S)
		_check(panel.phase == "settling" and panel._primary.text == "Saving", "%s: the reel ended, its trace on the way (%s)" % [tag, panel._primary.text])
	_finger(panel, true)
	await _lift_then_cast(pier, tag, "caught", when == "saving")

## A plain bite (past the two sure ones): "missed", the finger goes down on the bite and stays while the hook window runs
## out (a press is not a Hook until it lifts); "escaped", the reel plays with the band kept off the fish and the
## finger goes down during it; "escaped_saving", it goes down once that reel has ended ("Reeling in").
func _held_plain(how: String) -> void:
	var tag := "held, %s" % how
	var pier := await _pier_at(tag, 2)
	var panel: Node = pier.panel
	if how == "missed":
		await _until(func() -> bool: return panel.phase == "hook", REEL_S)
		_check(panel.phase == "hook" and panel._primary.text == "Hook", "%s: the bite (%s)" % [tag, panel._primary.text])
		_finger(panel, true)
	else:
		panel.auto_play = true
		await _until(func() -> bool: return panel.phase == "playing", REEL_S)
		panel.auto_play = false
		if how == "escaped": _finger(panel, true)
		# The band kept away from the fish (away_from, C-361), whatever the finger: it gets away whatever the cast's seed.
		await _until(func() -> bool: return panel.phase != "playing", REEL_S, func() -> void: panel.held = away_from(panel.model))
		if how == "escaped_saving":
			_check(panel.phase == "settling" and panel._primary.text == "Reeling in", "%s: the reel ended, got away, on its way (%s)" % [tag, panel._primary.text])
			_finger(panel, true)
	await _lift_then_cast(pier, tag, "escaped", how == "escaped_saving")
