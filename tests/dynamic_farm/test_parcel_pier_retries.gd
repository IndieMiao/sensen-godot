extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## The pier's fishing panel when the server's answer comes late, is turned down as early, or is lost: the cases of
## test_parcel_pier.gd that wait out bites and reels on a FlakyStore (its helpers), in a file of their own so each stays
## well inside the CI gate's per-file limit (tools/ci/dynamic_farm_tests.sh, 180 s; C-279 took the pier's file past it).
## C-275: a missed bite's late hook turned down as early is sent again until taken, never past the deadline.
## C-278: a reel's trace turned down as early likewise.
## C-279: a cast that went through but whose answer was lost is fished on from the save, not cast over.
## C-347: a settled cast stows the panel: its line is checked where the notice was, and a reel never taken floats the
## failure line with the refusal in a toast.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_retries.gd

func _run() -> void:
	summary = "PARCEL_PIER_RETRIES"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	var slow := int(OS.get_environment("PARCEL_PIER_FRAME_MS"))
	if slow > 0:
		var frames := SlowFrames.new()
		frames.ms = slow
		root.add_child(frames)
		print("slow frames: +%d ms each" % slow)
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	await _missed_clock_ahead(true)
	await _missed_clock_ahead(false)
	await _missed_past_deadline()
	await _reel_clock_ahead(false)
	await _reel_clock_ahead(true)
	await _reel_past_deadline()
	for kind in ["read", "past_deadline_sure", "past_deadline_plain", "already"]: await _lost_cast(kind)
	_finish(router, real_router)

## C-279 (SEN-C-238's V-963): the cast went through on the server (the line in, 5 Energy spent) but its answer was lost
## (NETWORK). `kind`:
##   read                 the panel's read at once shows the line: it fishes on it (a new account's sure bite: it lands);
##   past_deadline_sure   that read fails too ("Couldn't reach the server. Tap Cast to retry.") and the next Cast comes past
##                        the line's deadline: it reads first and fishes on the sure bite, which lands (before, the cast
##                        went over it: given up, nothing back, the sure bite spent — bites 0 → 1 — and 5 more Energy);
##   past_deadline_plain  the same past the two sure bites: the line's bite went unhooked, a missed bite (a failed reel,
##                        all 5 back in the newbie period), not given up;
##   already              the next Cast goes out on the old save all the same (as when a read came before the lost cast
##                        went through): the server says ALREADY_CASTING with the line, and the panel fishes on it.
## Each way the save took one cast, nothing was given up, and the chip ends on the save's Energy. No copy changes.
func _lost_cast(kind: String) -> void:
	var tag := "lost cast, %s" % kind
	var store := _flaky("lost_" + kind)
	var rules := ParcelFarm.rules()
	var f: Dictionary = rules.fishing
	var bites := 2 if kind == "past_deadline_plain" else 0
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm["fishing"] = {"cast": null, "casts": bites, "caught": {}, "landed_at": null, "gifted_at": T0 - 86400000,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": bites}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	await _until_read(pier)
	var panel: Node = pier.panel
	var chip: UiEnergyChip = pier.energy_chip
	var full := chip.energy
	store.lose_sends = 1
	if kind != "read": store.fail_reads = 1
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "%s: a tap on the water" % tag)
	await _until(func() -> bool: return panel.visible and not panel.busy and panel.phase != "casting", WALK_S + REPLY_S)
	var held = Fishing.fishing_of(inner._load().farm.fishing).cast
	_check(held is Dictionary and store.sent == ["cast_line"], "%s: the server took the cast (sent %s)" % [tag, store.sent])
	if kind == "read":
		_check(panel.phase in ["waiting", "hook"] and held is Dictionary and int(panel._line.get("at", -1)) == int(held.at)
			and panel._sure and chip.energy == full - int(f.cast_energy),
			"%s: the read at once shows the line and the panel fishes on it, the chip %d → %d (%s)" % [tag, full, chip.energy, panel.phase])
	else:
		_check(panel.phase == "ready" and panel._status.text == str(panel.LINES.unreachable) and chip.energy == full,
			"%s: the read failed too: 'Couldn't reach the server', the chip still on the old save (%s, %d)" % [tag, panel._status.text, chip.energy])
		if kind == "already":
			panel._unsure = false
		elif held is Dictionary:
			_shift_ms = Fishing.deadline(f, held) - int(inner.now_ms.call()) + 1000
		panel._action()
		await _until(func() -> bool: return panel.phase in ["waiting", "hook", "playing", "result"], REPLY_S)
		_check(panel.phase in ["waiting", "hook", "playing", "result"] and not "cancel_line" in store.sent,
			"%s: the next Cast fishes on the server's line (%s, sent %s)" % [tag, panel.phase, store.sent])
	await _until(func() -> bool: return panel.phase == "result" and not panel.busy, REEL_S)
	var saved: Dictionary = inner._load().farm
	var fs := Fishing.fishing_of(saved.fishing)
	var want := "escaped" if kind == "past_deadline_plain" else "landed"
	var refund := int(f.cast_energy) if kind == "past_deadline_plain" else 0
	_check(panel.phase == "result" and fs.cast == null and int(fs.casts) == bites + 1 and int(fs.bites) == bites + 1 and fs.last is Dictionary
		and str(fs.last.result) == want and int(fs.last.refund) == refund and not "cancel_line" in store.sent,
		"%s: one cast on the save, %s, %d back (casts %d, bites %d, %s, sent %s)" % [tag, want, refund, int(fs.casts), int(fs.bites), str(fs.last), store.sent])
	var line: String = panel.outcome().get("text", "")
	_check(line == str(panel.LINES.missed) if kind == "past_deadline_plain" else line.begins_with("Got "),
		"%s: the result's line as before (C-347: it floats) (%s)" % [tag, line])
	var server_e := int(ParcelFarm.settle_energy(rules, saved.duplicate(true), int(inner.now_ms.call())).value)
	_check(chip.energy == server_e and int(pier.energy_now().value) == server_e,
		"%s: the chip ends on the save's Energy (%d, save %d)" % [tag, chip.energy, server_e])
	await _drop(pier)
	_shift_ms = 0

## A pier on a save past its two sure bites (or, `bites` 0, a new account's first), with a rod, the device reckoning the
## server's clock `skew_ms` ahead of it; `welcomed_ago_ms` before T0 the parcel was first entered (newbie period or not).
## Returns the pier once the cast waits for its bite, auto_play as given (off: the bite goes untapped).
func _skewed_pier(store: FlakyStore, welcomed_ago_ms: int, tag: String, bites := 2, auto := false) -> Node3D:
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm["welcomed_at"] = T0 - welcomed_ago_ms
	farm["fishing"] = {"cast": null, "casts": bites, "caught": {}, "landed_at": null, "gifted_at": T0 - welcomed_ago_ms,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": bites}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = auto
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "%s: a tap on the water" % tag)
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	var sure := bites < int(ParcelFarm.rules().fishing.get("sure_bites", 0))
	_check(pier.panel.phase in ["waiting", "hook"] and pier.panel._sure == sure,
		"%s: the cast waits for a %s bite (%s)" % [tag, "sure" if sure else "plain", pier.panel.phase])
	return pier

## C-275 (V-953 on C-260): the device's clock 1 s ahead of the server's, so its bite and hook window end a second early. The
## missed bite's late hook is turned down (REEL_INPUT) until the server's window is over too: the panel keeps sending it
## (with one retry 0.4 s on, as before, it was turned down twice and the line stayed in: given up at the next cast, none
## back), the server takes it as a failed reel: 5 back in the newbie period, 3 after it. No copy changes.
func _missed_clock_ahead(newbie: bool) -> void:
	var tag := "clock 1 s ahead, %s" % ("newbie period" if newbie else "past the newbie period")
	var store := _flaky("ahead_%s" % ("newbie" if newbie else "after"))
	store.skew_ms = 1000
	var rules := ParcelFarm.rules()
	var f: Dictionary = rules.fishing
	var days := int(rules.energy.blessing.days)
	var pier := await _skewed_pier(store, 86400000 if newbie else (days + 1) * 86400000, tag)
	var want := int(f.cast_energy) if newbie else int(f.refund_fail)
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	var reels := store.sent.count("reel_line")
	_check(pier.panel.phase == "result" and fs.cast == null and fs.last is Dictionary and str(fs.last.result) == "escaped"
		and int(fs.last.refund) == want and int(fs.bites) == 3 and reels >= 2 and not "cancel_line" in store.sent,
		"%s: the late hook sent again until taken (%d sends), a failed reel, %d back (%s, sent %s)" % [tag, reels, want, str(fs.last), store.sent])
	_check(pier.panel.outcome().get("text") == str(pier.panel.LINES.missed), "%s: the missed bite's line as before (%s)" % [tag, pier.panel.outcome().get("text")])
	await _drop(pier)

## C-275: the late hook is not sent past this cast's deadline. The device's clock 1 s ahead, and the answer that turns the
## first hook down puts the server's clock a minute on (past the deadline as the device reckons it): no more sends, the
## line stays in (the server never took it), and nothing more goes out while the panel shows its result.
func _missed_past_deadline() -> void:
	var tag := "missed past the deadline"
	var store := _flaky("deadline")
	store.skew_ms = 1000
	store.reject_skew_ms = 60000
	var pier := await _skewed_pier(store, 86400000, tag)
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	_check(pier.panel.phase == "result" and store.sent.count("reel_line") == 1 and fs.cast is Dictionary,
		"%s: one late hook, turned down, not sent again (sent %s, cast %s)" % [tag, store.sent, str(fs.cast)])
	await _until(func() -> bool: return false, 2.0)
	_check(store.sent.count("reel_line") == 1 and not pier.panel.busy, "%s: still nothing more sent (%s)" % [tag, store.sent])
	_turned_down(pier, tag, str(pier.panel.LINES.missed))
	await _drop(pier)

## C-347: a reel_line the server never took (turned down past the deadline): the panel has stowed, the failure line floats
## and the toast says why (the refusal's own words, as the card said them before).
func _turned_down(pier: Node3D, tag: String, text: String) -> void:
	var why: String = pier.panel._refusal({"ok": false, "code": "REEL_INPUT"})
	_check(not pier.panel.visible and pier.panel.outcome().get("text") == text and pier.panel.outcome().get("refusal") == why
		and pier.toast.current_text() == why,
		"%s: stowed, %s floats, the toast says %s (%s)" % [tag, text, why, pier.toast.current_text()])

## C-278 (V-957 on C-275): the device's clock 1 s ahead of the server's, so its bite comes a second early. The player hooks
## 1.5 s into the device's window (the bite read already shows the cast, so the reel starts at the tap): the trace claims
## 1.5 s from the bite to the hook, and ends 0.75 s before the server's clock allows it (REEL_INPUT too_fast, 250 ms
## slack). The panel keeps sending the trace until the server takes it (with one retry 0.4 s on, as before, it was turned
## down twice and the line stayed in: given up at the next cast, none back) and the server settles it by its own replay:
## landed or got away as the reel played. A sure bite (a new account's first, C-252) too. No copy changes: the notice is
## the one the reel's outcome gives.
func _reel_clock_ahead(sure: bool) -> void:
	var tag := "reel, clock 1 s ahead%s" % (", sure bite" if sure else "")
	var store := _flaky("reel_ahead_%s" % ("sure" if sure else "plain"))
	store.skew_ms = 1000
	var pier := await _skewed_pier(store, 86400000, tag, 0 if sure else 2)
	var panel: Node = pier.panel
	await _until(func() -> bool: return panel.phase == "hook" and Fishing.shown(panel._line) and panel._now() > panel._bite_local + 1500, REEL_S)
	_check(panel.phase == "hook" and Fishing.shown(panel._line) and panel._now() < panel._hook_local,
		"%s: the bite read shows the cast and the window is still open 1.5 s in (%s)" % [tag, panel.phase])
	panel.auto_play = true
	panel._action()
	_check(panel.phase == "playing", "%s: the Hook starts the reel at the tap (%s)" % [tag, panel.phase])
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	var reels := store.sent.count("reel_line")
	var outcome := str(pier.panel.last_result().get("outcome", ""))
	var landed: bool = fs.last is Dictionary and str(fs.last.result) == "landed"
	_check(pier.panel.phase == "result" and fs.cast == null and fs.last is Dictionary and str(fs.last.result) in ["landed", "escaped"]
		and outcome == ("caught" if landed else "escaped") and int(fs.bites) == (1 if sure else 3) and reels >= 2
		and not "cancel_line" in store.sent and (landed or not sure),
		"%s: the trace sent again until taken (%d sends), settled by the server's replay (%s, panel %s, sent %s)" % [tag, reels, str(fs.last), outcome, store.sent])
	var line: String = pier.panel.outcome().get("text", "")
	_check(line.begins_with("Got ") if landed else line == str(pier.panel.LINES.escaped), "%s: the reel's line as before (%s)" % [tag, line])
	await _drop(pier)

## C-278: the reel's trace is not sent past this cast's deadline. The device's clock 1 s ahead, and the answer that turns the
## first trace down puts the server's clock a minute on (past the deadline as the device reckons it): no more sends, the
## line stays in (the server never took it), and nothing more goes out while the panel shows its result.
func _reel_past_deadline() -> void:
	var tag := "reel past the deadline"
	var store := _flaky("reel_deadline")
	store.skew_ms = 1000
	store.reject_skew_ms = 60000
	var pier := await _skewed_pier(store, 86400000, tag, 2, true)
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	_check(pier.panel.phase == "result" and store.sent.count("reel_line") == 1 and fs.cast is Dictionary,
		"%s: one trace, turned down, not sent again (sent %s, cast %s)" % [tag, store.sent, str(fs.cast)])
	await _until(func() -> bool: return false, 2.0)
	_check(store.sent.count("reel_line") == 1 and not pier.panel.busy, "%s: still nothing more sent (%s)" % [tag, store.sent])
	_turned_down(pier, tag, str(pier.panel.LINES.escaped))
	await _drop(pier)
