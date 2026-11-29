extends SceneTree
## C-232: the Aquatic Park pier (parcel_pier.tscn), headless on the local stand-in for the parcel save: the model's four
## contours (SEN-C-233's when it is in the build, else the stand-in pier), the first visit's Starter Rod, a tap on the
## water at two different points of the edge walks there and casts toward the tap (the owner on SEN-C-233#50: the
## whole edge fishes), the reel plays (auto_play) and the save takes the server-side result, the bait chip, Back to the map.
## C-241: the cast waits for its bite without a tier or seed and the reel plays on what the read at the bite shows.
## C-250: the farm top bar's clay Energy chip (LOCK-06) beside the place shows the save's Energy; a cast takes 5 off it at
## once; amber short of a cast, red at 0.
## The device runs in Simplified Chinese throughout: the panel's key and hint stay English (W-801's V-773 on C-232).
## C-256: a read of the save that fails on the way in is tried again; when every try fails, a tap on the water reads
## again and casts, and a first-visit gift whose answer was lost is not given twice; no fish or Energy comes twice.
## C-261: a tap on the water while that read is still under way waits at the edge under the pending spinner, joins the read
## (no second one) and casts once it is in, or gives the toast; walking away drops the wait.
## C-268: the Starter Rod's toast that comes up with the panel (a tap that read the save again) sits above its thumb key.
## Every wait below is in game time (the frames' process delta), not the wall clock: see _until.
## C-252 (SEN-Q-375): the save is a new account's, so both casts are sure bites — the first is left unhooked past its
## window and still waits for the Hook, and both land.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier.gd
## A loaded machine's slow frames, reproduced without loading the CPU (each frame sleeps this many ms; C-261):
##   PARCEL_PIER_FRAME_MS=250 godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
## The pier scene's script, for its read constants; loaded at run time (it uses autoloads a preload here would compile before).
var Pier: GDScript
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_pier.tscn"
const T0 := 1795392000000
const DIR := "user://test_parcel_pier"
const PARCEL := "p-3512001"
## The thumb key's and the hint line's English (P0FishingPanel's words, C-232#28).
const KEYS := ["Cast", "Wait", "Hook", "Reel", "Saving", "Again", "Retry", "Reeling in"]
const GUIDES := ["Tap to cast · tap again when a fish bites", "Hold to reel · release to ease"]
var checks := 0
var failures := 0
var _start := 0
## C-279: the save's clock this far ahead of the run's (a stretch of time gone by without the game playing it out).
var _shift_ms := 0
## C-261: game time the waits may take. Walking to an edge point, a command's reply (the read's: _read_s); a whole reel: the bite (at most bite_min_ms + bite_spread_ms after the cast) + the hook (auto_play hooks 0.3 s in) +
## at most reel.max_steps × reel.step_ms (30 s) + the reply.
const WALK_S := 30.0
const REPLY_S := 10.0
const REEL_S := 45.0

## A frame that takes `ms` longer, as on a loaded machine: it sleeps (no CPU spent). Godot caps the frame's process delta
## at max_physics_steps_per_frame physics steps (8 at 60 Hz: about 0.13 s), so the game then runs slower than the wall clock.
class SlowFrames extends Node:
	var ms := 0
	func _process(_dt: float) -> void: OS.delay_msec(ms)

## The parcel save behind a line that drops: the next `fail_reads` reads fail as a timed-out request does (ApiClient's
## NETWORK), and the next `lose_sends` commands are applied but their answer is lost.
class FlakyStore extends RefCounted:
	var inner: RefCounted
	var fail_reads := 0
	var lose_sends := 0
	var reads := 0
	## C-261: reads begun, and reads held on the line while true.
	var started := 0
	var hold := false
	var sent: Array = []
	## C-275: every answer's server_time this far ahead of the clock the save is judged on (the device's reckoning of the
	## server's clock ahead of it), and a reel turned down as early this much further.
	var skew_ms := 0
	var reject_skew_ms := 0
	func _init(store: RefCounted) -> void: inner = store
	func read() -> Dictionary:
		started += 1
		await (Engine.get_main_loop() as SceneTree).process_frame
		while hold: await (Engine.get_main_loop() as SceneTree).process_frame
		reads += 1
		if fail_reads > 0:
			fail_reads -= 1
			return {"ok": false, "code": "NETWORK", "index": 0}
		return _skewed(inner.read())
	func send(base_version: int, commands: Array) -> Dictionary:
		await (Engine.get_main_loop() as SceneTree).process_frame
		for c: Dictionary in commands: sent.append(str(c.type))
		var result: Dictionary = inner.send(base_version, commands)
		if lose_sends > 0:
			lose_sends -= 1
			return {"ok": false, "code": "NETWORK", "index": 0}
		return _skewed(result)
	func _skewed(result: Dictionary) -> Dictionary:
		if result.has("server_time"):
			result.server_time = int(result.server_time) + skew_ms
			if str(result.get("code", "")) == "REEL_INPUT": result.server_time = int(result.server_time) + reject_skew_ms
		return result

class Router extends Node:
	var stack: Array = []
	var pops := 0
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		pops += 1
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

## Waits until `done` holds or `budget_s` of game time has gone by, calling `each` every frame (C-261). Game time is what the
## pier's walk, reel and retry timers advance by; on a loaded machine it falls behind the wall clock (SlowFrames), and the
## wall-clock deadlines this test had (the second reel's 45 s, C-231's V-849) ran out before the game had played out.
func _until(done: Callable, budget_s: float, each := Callable()) -> void:
	var played := 0.0
	while not done.call() and played < budget_s:
		if each.is_valid(): each.call()
		await process_frame
		played += root.get_process_delta_time()

## The save's read in game time at most: READ_TRIES tries, each after up to SETTLE_FRAMES frames (each at most the capped
## delta, max_physics_steps_per_frame + 1 physics steps) and READ_RETRY_S apart, and the gift's reply.
func _read_s() -> float:
	var frame := float(Engine.max_physics_steps_per_frame + 1) / Engine.physics_ticks_per_second
	return Pier.READ_TRIES * (Pier.SETTLE_FRAMES * frame + Pier.READ_RETRY_S) + REPLY_S

func _clean() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

func _run() -> void:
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
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0 + Time.get_ticks_msec() - _start
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"bait_worm": 2},
		"welcomed_at": T0 - 86400000, "coins": 40}), 3)
	var device_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	_check(TranslationServer.translate("Cast") != "Cast", "the device locale is zh_CN with its translations (Cast → %s)" % TranslationServer.translate("Cast"))
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	router.stack.append(pier)
	root.add_child(pier)
	pier.panel.auto_play = true
	await _until(func() -> bool: return not (pier.farm.is_empty() or pier.busy), _read_s())
	await process_frame
	var model := ResourceLoader.exists(pier.PIER_SCENE)
	print("pier model: ", pier.PIER_SCENE if model else "stand-in")
	_check(pier.walk_polygon.size() >= 3 and pier.stand_polygon.size() >= 3 and pier.fish_edge.size() >= 2 and pier.water_polygon.size() >= 3,
		"the pier's four contours read (walk_polygon, stand_polygon, fish_edge, water_polygon)")
	_check(pier.water_y < -0.5, "the water lies under the deck (%.2f)" % pier.water_y)
	_check(pier.bp.is_walkable(pier.bp.world_to_cell(pier.actor.position)), "the player starts on the deck at the entrance")
	# First visit: the Starter Rod, once.
	_check(int(pier.farm.bag.get("rod_starter", 0)) == 1 and Fishing.fishing_of(pier.farm.fishing).gifted_at != null, "the first visit gives a Starter Rod")
	_check(pier.toast.current_text() == "Received Starter Rod ×1", "… and says so")
	# C-250: the Energy chip (LOCK-06) in the top bar, right of the place capsule, as the farm's top bar has it.
	var chip: UiEnergyChip = pier.energy_chip
	var full: int = ParcelFarm.max_energy(ParcelFarm.rules(), pier.farm)
	_check(chip != null and chip.visible and chip.clay and chip.get_parent() == pier._top and chip.get_index() == pier._top.get_node("Place").get_index() + 1,
		"the farm's clay Energy chip sits in the top bar right after the place")
	_check(chip.energy == full and chip.energy_max == full and chip.value_label.text == "%d/%d" % [full, full] and chip.regen_text() == "Full"
		and chip.state() == UiHud.Energy.FULL, "it shows the save's Energy: %s, %s" % [chip.value_label.text, chip.regen_text()])
	var place: Rect2 = pier._top.get_node("Place").get_global_rect()
	var face: Rect2 = chip.visual_rect()
	var screen_w: float = pier.get_viewport().get_visible_rect().size.x
	_check(face.position.x >= place.end.x and face.end.x <= screen_w - UiTokens.SIZE_SCREEN_EDGE + 0.5 and is_equal_approx(face.size.x, UiTokens.SIZE_HUD_CLAY_ENERGY_W),
		"its %d px capsule fits beside the place on a %d px screen (%.0f–%.0f)" % [UiTokens.SIZE_HUD_CLAY_ENERGY_W, screen_w, face.position.x, face.end.x])
	# Two taps on the water on two sides of the pier: two different edge points, both cast toward the tap.
	var spots := _two_spots(pier)
	_check(spots.size() == 2, "two water points with an edge point each")
	if spots.size() < 2:
		_finish(router, real_router)
		return
	var a: Dictionary = pier.cast_plan(spots[0])
	var b: Dictionary = pier.cast_plan(spots[1])
	_check(a.origin.distance_to(b.origin) > 1.0, "the two casts stand at different points of the edge (%.1f m apart)" % a.origin.distance_to(b.origin))
	for p: Dictionary in [a, b]:
		_check(pier.bp.is_walkable(pier.bp.world_to_cell(p.origin)) and Geometry2D.is_point_in_polygon(Vector2(p.target.x, p.target.z), pier.water_polygon)
			and Vector2(p.origin.x, p.origin.z).distance_to(Vector2(p.target.x, p.target.z)) <= pier.MAX_CAST_M + 0.01,
			"stands on the deck, lands on the water within reach")
	var deck: Vector3 = pier.walkable_point(pier.entrance)
	_check(pier.cast_plan(Vector3(deck.x, pier.water_y, deck.z)).is_empty(), "a point under the deck is not a cast")
	var energy_before := int(pier.farm.energy.value)
	var seen := {}
	for i in 2:
		var spot: Vector3 = spots[i]
		var screen: Vector2 = pier.cam.unproject_position(spot)
		_check(pier.tap_scene(screen), "tap %d on the water is taken" % (i + 1))
		await _until(func() -> bool: return pier.panel.visible, WALK_S)
		_check(pier.panel.visible and is_instance_valid(pier.view), "tap %d: walked to the edge and the panel opened" % (i + 1))
		var stood: Vector3 = pier.actor.position
		var want: Dictionary = a if i == 0 else b
		_check(Vector2(stood.x, stood.z).distance_to(Vector2(want.origin.x, want.origin.z)) <= pier.ARRIVE_M + pier.CELL_M,
			"tap %d: the player stands at its edge point" % (i + 1))
		var frames := {"hidden_waits": 0, "shown_reels": 0}
		var watch := func() -> void:
			seen[pier.panel._primary.text] = true
			if pier.panel._guide.visible: seen[pier.panel._guide.text] = true
			if pier.panel.phase == "waiting" and not pier.panel._line.is_empty() and not Fishing.shown(pier.panel._line) \
					and not Fishing.shown(Fishing.fishing_of(pier.farm.fishing).cast):
				frames.hidden_waits += 1
			if pier.panel.phase == "playing" and Fishing.shown(pier.panel._line): frames.shown_reels += 1
		var t0 := Time.get_ticks_msec()
		if i == 0:
			await _until(func() -> bool: return not pier.panel.phase in ["ready", "casting"], REPLY_S)
			await process_frame
			var cost := int(ParcelFarm.rules().fishing.cast_energy)
			_check(pier.panel.phase in ["waiting", "hook", "playing"] and chip.energy == full - cost and chip.regen_text().begins_with("+1 in "),
				"the cast takes %d off the chip at once (%d → %d, %s)" % [cost, full, chip.energy, chip.regen_text()])
			# A sure bite (C-252, P0 q(219)): no hook yet, the window passes and the float stays down for the Hook.
			pier.panel.auto_play = false
			_check(pier.panel._sure, "tap 1: the first bite of a new account is a sure one")
			await _until(func() -> bool: return pier.panel.phase == "hook" and pier.panel._now() > pier.panel._hook_local + 1500, REEL_S, watch)
			_check(pier.panel.phase == "hook" and pier.panel._now() > pier.panel._hook_local, "tap 1: past the hook window it still waits for the Hook")
			pier.panel.auto_play = true
		await _until(func() -> bool: return pier.panel.phase == "result", REEL_S, watch)
		print("tap %d: reel over in %.1f s wall" % [i + 1, (Time.get_ticks_msec() - t0) / 1000.0])
		# C-241: before the bite the save holds the cast without its tier and seed; the bite read shows them and the reel plays.
		_check(frames.hidden_waits > 0 and frames.shown_reels > 0, "tap %d: no tier or seed before the bite, the reel on them after (%d, %d frames)" % [i + 1, frames.hidden_waits, frames.shown_reels])
		seen[pier.panel._primary.text] = true
		var last = Fishing.fishing_of(pier.farm.fishing).last
		_check(pier.panel.phase == "result" and last is Dictionary and str(last.result) == "landed",
			"tap %d: the reel played out and the save took its result, a sure bite lands (%s)" % [i + 1, str(last)])
		if last is Dictionary and str(last.result) == "landed":
			_check(int(pier.farm.bag.get(str(last.fish), 0)) >= 1 and pier.panel.last_result().outcome == "caught", "a landed fish is in the bag")
		_check(Fishing.fishing_of(pier.farm.fishing).cast == null, "no line left in the water")
		await pier.panel.close()
		await process_frame
		_check(not is_instance_valid(pier.view) and pier.actor.state != "locked", "closing the panel hands the player back")
	var foreign := seen.keys().filter(func(t: String) -> bool: return not t in KEYS and not t in GUIDES)
	_check(seen.size() >= 3 and foreign.is_empty(), "on a zh_CN device the key and the hint stay English (%s; not English: %s)" % [seen.keys(), foreign])
	var f: Dictionary = ParcelFarm.rules().fishing
	_check(int(Fishing.fishing_of(pier.farm.fishing).casts) == 2 and int(Fishing.fishing_of(pier.farm.fishing).bites) == 2,
		"two casts went to the save, both bites")
	_check(int(pier.farm.energy.value) <= energy_before - 2 * int(f.refund_fail) + 1, "each cast cost Energy")
	_check(chip.energy == pier.energy_now().value, "the chip follows the save after the reels (%d)" % chip.energy)
	# The farm's colour rule: amber only when short of the next action (a cast), red at 0.
	for case in [[int(f.cast_energy) - 1, UiHud.Energy.LOW], [0, UiHud.Energy.EMPTY], [int(f.cast_energy), UiHud.Energy.NORMAL]]:
		pier.farm.energy = {"value": case[0], "at": pier.server_now(), "rested_on": null}
		await process_frame
		_check(chip.energy == case[0] and chip.state() == case[1], "%d Energy: the chip is %s" % [case[0], UiHud.Energy.keys()[case[1]]])
	# The bait chip: none → Worm Bait → none.
	_check(pier.baits_in_bag() == ["bait_worm"] and pier._bait_key.visible and pier.selected_bait() == null, "the chip shows with a Worm in the bag, no bait picked")
	pier.cycle_bait()
	_check(pier.selected_bait() == "bait_worm" and pier._bait_count.text == "×2", "a tap picks the Worm Bait (×2)")
	pier.cycle_bait()
	_check(pier.selected_bait() == null, "another tap: no bait")
	# Back: to the map.
	pier.leave()
	for i in 3: await process_frame
	_check(router.pops == 1, "Back pops the pier")
	_check(TranslationServer.get_locale() == "zh_CN", "leaving the pier gives the device its locale back (%s)" % TranslationServer.get_locale())
	TranslationServer.set_locale(device_locale)
	await _read_recovery()
	await _read_wait()
	await _sure_bite_late_reveal()
	await _missed_and_stopped()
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
	var head := str(panel.LINES.escaped_head) if kind == "past_deadline_plain" else str(panel.LINES.caught_head)
	_check(panel._notice_heading.text == head, "%s: the notice as before (%s)" % [tag, panel._notice_heading.text])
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
	_check(pier.panel._notice_heading.text == str(pier.panel.LINES.escaped_head), "%s: the missed bite's notice as before (%s)" % [tag, pier.panel._notice_heading.text])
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
	await _drop(pier)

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
	var head := str(pier.panel.LINES.caught_head) if landed else str(pier.panel.LINES.escaped_head)
	_check(pier.panel._notice_heading.text == head, "%s: the reel's notice as before (%s)" % [tag, pier.panel._notice_heading.text])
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
	await _drop(pier)

## C-260 (SEN-Q-395): past the two sure bites, in the newbie period. A bite left untapped is a missed bite, a failed reel:
## the panel sends a hook after the window (reel_line, not cancel_line) and all 5 come back. Stop after the next bite is
## giving up: cancel_line, nothing back.
func _missed_and_stopped() -> void:
	var store := _flaky("missed")
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm["fishing"] = {"cast": null, "casts": 2, "caught": {}, "landed_at": null, "gifted_at": T0 - 86400000,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": 2}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = false
	var spots := _two_spots(pier)
	var f: Dictionary = ParcelFarm.rules().fishing
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "missed bite: a tap on the water")
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	_check(pier.panel.phase == "waiting" and not pier.panel._sure, "missed bite: the third bite is not a sure one")
	var before := int(pier.farm.energy.value)
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	_check(pier.panel.phase == "result" and fs.last is Dictionary and str(fs.last.result) == "escaped"
		and int(fs.last.refund) == int(f.cast_energy) and int(fs.bites) == 3 and "reel_line" in store.sent and not "cancel_line" in store.sent,
		"missed bite: a late hook, got away, all %d back in the newbie period (%s, sent %s)" % [int(f.cast_energy), str(fs.last), store.sent])
	_check(int(pier.farm.energy.value) >= before + int(f.cast_energy) - 1, "missed bite: the Energy came back (%d → %d)" % [before, int(pier.farm.energy.value)])
	store.sent.clear()
	pier.panel._action()
	await _until(func() -> bool: return pier.panel.phase in ["hook", "playing"] or pier.panel.phase == "error", REEL_S)
	_check(pier.panel.phase == "hook", "stop: the next cast bit (%s)" % pier.panel.phase)
	var bitten := int(pier.farm.energy.value)
	await pier.panel.close()
	await _until(func() -> bool: return not pier.panel.busy, REPLY_S)
	fs = Fishing.fishing_of(pier.farm.fishing)
	_check(fs.last is Dictionary and str(fs.last.result) == "escaped" and int(fs.last.refund) == 0 and fs.cast == null
		and store.sent == ["cast_line", "cancel_line"] and int(pier.farm.energy.value) <= bitten + 1,
		"stop after the bite: given up, nothing back even in the newbie period (%s, sent %s)" % [str(fs.last), store.sent])
	await _drop(pier)

## C-252 with C-241: a sure bite has no hook window, so the bite read's grace runs from the Hook tap. The reads at the bite
## all fail past the plain window's grace, the Hook comes later still, then a read comes in: the reel plays and the fish
## lands (with the plain window's grace the line would have come in, a fish lost on a sure bite).
func _sure_bite_late_reveal() -> void:
	var store := _flaky("sure")
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = false
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "sure bite: a tap on the water")
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	_check(pier.panel.phase == "waiting" and pier.panel._sure and not Fishing.shown(pier.panel._line),
		"sure bite: the new account's first cast waits, a sure bite, its tier and seed not yet shown")
	store.fail_reads = 1000000
	var grace: int = pier.panel.REVEAL_GRACE_MS
	await _until(func() -> bool: return pier.panel.phase == "hook" and pier.panel._now() > pier.panel._hook_local + grace + 600, REEL_S)
	_check(pier.panel.phase == "hook" and not Fishing.shown(pier.panel._line) and not pier.panel._revealing and store.reads > 1,
		"sure bite: every bite read failed past the window and its grace; the float stays down, reading stopped (%d reads)" % store.reads)
	pier.panel._action()
	var tapped: int = pier.panel._now()
	await _until(func() -> bool: return pier.panel._now() > tapped + 1000, REPLY_S)
	_check(pier.panel.phase == "hook" and pier.panel._hook_at >= 0 and pier.panel._revealing and not "cancel_line" in store.sent,
		"sure bite: Hook tapped later still and the reads still failing: the line stays out, read again (sent %s)" % [store.sent])
	store.fail_reads = 0
	pier.panel.auto_play = true
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	_check(pier.panel.phase == "result" and fs.last is Dictionary and str(fs.last.result) == "landed" and int(fs.bites) == 1
		and not "cancel_line" in store.sent, "sure bite: the read came in, the reel played and the fish landed (%s, sent %s)" % [str(fs.last), store.sent])
	await pier.panel.close()
	await _drop(pier)

## A fresh save (no gift yet) behind a FlakyStore in its own directory.
func _flaky(tag: String) -> FlakyStore:
	var dir := DIR + "_" + tag
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0 + Time.get_ticks_msec() - _start + _shift_ms
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": T0 - 86400000, "coins": 40}), 3)
	return FlakyStore.new(store)

func _open_pier(store: FlakyStore) -> Node3D:
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	pier.read_retry_s = 0.05
	root.add_child(pier)
	pier.panel.auto_play = true
	return pier

## Lets the pier's last command come back, then frees it.
func _drop(pier: Node3D) -> void:
	await _until(func() -> bool: return not (pier.busy or pier._reading), _read_s())
	for i in 3: await process_frame
	root.remove_child(pier)
	pier.free()

func _until_read(pier: Node3D) -> void:
	await process_frame
	await _until(func() -> bool: return not (pier._reading or pier.busy), _read_s())

## C-268: the Starter Rod's toast from a tap that read the save again comes up with the panel: it sits above the panel's
## hint line and thumb key (Wait), wholly on screen, and a tap on it (through the panel's input shield) closes it while
## the panel stays open.
func _gift_toast_clear_of_key(pier: Node3D) -> void:
	for i in 3: await process_frame
	var toast: ToastLayer = pier.toast
	var card: Rect2 = toast._panel.get_global_rect()
	var key: Rect2 = pier.panel._primary.get_global_rect()
	var hint: Rect2 = pier.panel._guide.get_global_rect()
	_check(toast.current_text() == "Received Starter Rod ×1" and toast._panel.visible, "the Starter Rod's toast shows with the panel (%s)" % toast.current_text())
	_check(not card.intersects(key) and card.end.y <= hint.position.y and card.end.y <= key.position.y,
		"… above the hint line and the thumb key, not under it (toast %s, key %s, hint %s)" % [card, key, hint])
	_check(Rect2(Vector2.ZERO, toast.size).encloses(card), "… and wholly on screen (%s)" % card)
	var shield := pier.panel.get_node("FishingInputShield") as Control
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.global_position = card.get_center()
	tap.position = card.get_center()
	tap.pressed = false
	shield.gui_input.emit(tap)
	_check(toast.current_text() == "" and pier.panel.visible, "a tap on the toast closes it; the panel stays open")

## C-256: the save read on the way in fails (a stalled first frame times the request out before it leaves).
func _read_recovery() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	# One failed read: the pier tries again by itself, and the first visit's gift comes once.
	var once := _flaky("once")
	once.fail_reads = 1
	var pier := _open_pier(once)
	await _until_read(pier)
	_check(once.reads == 2 and not pier.farm.is_empty() and int(pier.farm.bag.get("rod_starter", 0)) == 1 and once.sent == ["visit_pier"],
		"one failed read is tried again without leaving: the farm is in and the Starter Rod given once (reads %d, sent %s)" % [once.reads, once.sent])
	_check(pier.toast.current_text() == "Received Starter Rod ×1", "… and no 'Could not reach your farm.' (%s)" % pier.toast.current_text())
	var tries: int = pier.READ_TRIES
	await _drop(pier)
	# Every try on the way in fails: the toast says so; a tap on the water reads again, gives the rod and casts.
	var down := _flaky("down")
	down.fail_reads = tries
	pier = _open_pier(down)
	await _until_read(pier)
	_check(down.reads == tries and pier.farm.is_empty() and down.sent.is_empty(), "all %d tries failed: no farm, nothing sent" % tries)
	_check(pier.toast.current_text() == "Could not reach your farm.", "… and the pier says it could not reach the farm (%s)" % pier.toast.current_text())
	var start_farm := ParcelFarm.normalize((down.inner.read() as Dictionary).farm)
	var energy_before: int = int(start_farm.energy.value) if start_farm.get("energy") is Dictionary else ParcelFarm.max_energy(ParcelFarm.rules(), start_farm)
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "a tap on the water is still taken")
	await _until(func() -> bool: return pier.panel.visible, WALK_S + _read_s())
	_check(pier.panel.visible and is_instance_valid(pier.view) and down.reads == tries + 1,
		"the tap read the save again and opened the panel at the edge, still in the pier (reads %d)" % down.reads)
	_check(int(pier.farm.bag.get("rod_starter", 0)) == 1 and down.sent == ["visit_pier"], "the Starter Rod came with that read, once (%s)" % [down.sent])
	await _gift_toast_clear_of_key(pier)
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S)
	var fs := Fishing.fishing_of(pier.farm.fishing)
	var last = fs.last
	_check(pier.panel.phase == "result" and last is Dictionary and int(fs.casts) == 1 and down.sent.count("cast_line") == 1,
		"the cast played out and the save took one cast (%s, sent %s)" % [str(last), down.sent])
	if last is Dictionary:
		var spent := energy_before - int(pier.farm.energy.value)
		var want := int(f.cast_energy) - int(last.refund)
		_check(spent == want or spent == want - 1, "the cast cost its Energy once (%d spent, %d for one cast)" % [spent, want])
		var fish := 0
		for id in f.fish: fish += int(pier.farm.bag.get(id, 0))
		_check(fish == (1 if str(last.result) == "landed" else 0), "a landed fish is in the bag once (%d fish)" % fish)
	await pier.panel.close()
	_check(is_equal_approx(pier.toast.anchor_top(), pier.toast.size.y - UiTokens.SIZE_QUICK_BAR_BOTTOM - UiTokens.SIZE_QUICK_BAR_H),
		"once the panel closes the pier's toasts sit where they did before it opened (%.1f)" % pier.toast.anchor_top())
	await _drop(pier)
	# The gift was applied but its answer lost: the next tap's read sees the save at its old version, the gift goes again,
	# the save refuses a second (PIER_GIFTED) and the bag holds one rod.
	var lost := _flaky("lost")
	lost.lose_sends = 1
	pier = _open_pier(lost)
	await _until_read(pier)
	_check(not pier.farm.is_empty() and Fishing.fishing_of(pier.farm.get("fishing")).gifted_at == null and lost.sent == ["visit_pier"],
		"the gift went once and its answer was lost")
	spots = _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "a tap on the water")
	await _until(func() -> bool: return pier.panel.visible, WALK_S + _read_s())
	var saved: Dictionary = ParcelFarm.normalize((lost.inner.read() as Dictionary).farm)
	_check(pier.panel.visible and int(pier.farm.bag.get("rod_starter", 0)) == 1 and int(saved.bag.get("rod_starter", 0)) == 1
		and Fishing.fishing_of(pier.farm.get("fishing")).gifted_at != null, "the panel opens and the save holds one Starter Rod, not two (sent %s)" % [lost.sent])
	await pier.panel.close()
	await _drop(pier)

## Walks to the edge point of `spot` with a tap and waits there, the read held on the line, past the spinner's delay.
func _tap_and_wait(pier: Node3D, spot: Vector3) -> bool:
	if not pier.tap_scene(pier.cam.unproject_position(spot)): return false
	await _until(func() -> bool: return not pier.waiting.is_empty(), WALK_S)
	var since := Time.get_ticks_msec()
	await _until(func() -> bool: return Time.get_ticks_msec() - since > UiTokens.MOTION_PENDING_DELAY_MS + 50, 60.0)
	await process_frame
	return not pier.waiting.is_empty()

## Whether the pending spinner shows over the player's head.
func _spinner_over_player(pier: Node3D) -> bool:
	var s: UiSpinner = pier.wait_spinner
	var head: Rect2 = pier.actor.screen_box(pier.cam)
	var r := s.get_global_rect()
	return s.is_visible_in_tree() and absf(r.get_center().x - head.get_center().x) <= 1.0 and r.end.y <= head.position.y and r.end.y >= head.position.y - 24.0

## C-261: a tap on the water while the save's read is still under way (C-256's tries; on a vivo S10 ~33 s when all fail).
func _read_wait() -> void:
	var tries: int = Pier.READ_TRIES
	# The read on the way in is slow and comes in: the player waits at the edge under the spinner, the read under way is the
	# one waited for, and once it is in the line goes out once (the gift first).
	var slow := _flaky("slow")
	slow.hold = true
	var pier := _open_pier(slow)
	var spots := _two_spots(pier)
	_check(spots.size() == 2 and await _tap_and_wait(pier, spots[0]), "while the read is under way, a tap on the water walks to its edge point and waits there")
	# The read may still be waiting for calm frames (Pier._settle) before it goes: at most the one read begun.
	_check(_spinner_over_player(pier) and not pier.panel.visible and slow.started <= 1 and slow.sent.is_empty(),
		"… under the pending spinner over the player's head, no panel, at most the one read (%d) begun, nothing sent" % slow.started)
	_check(pier.wait_spinner.find_children("*", "Label", true, false).is_empty(), "the spinner has no words")
	var before: Vector3 = pier.waiting.target
	var out: Vector2 = (Vector2(spots[0].x, spots[0].z) - _edge_point(pier, spots[0])).normalized()
	var nearer: Vector3 = spots[0] - Vector3(out.x, 0, out.y)   # a metre nearer the same edge point
	_check(pier.tap_scene(pier.cam.unproject_position(nearer)) and pier.waiting.get("target", before) != before
		and pier.plan.is_empty() and slow.started <= 1, "another tap from the same edge point aims the waiting cast again: no second read or walk")
	var aim: Vector3 = pier.waiting.get("target", Vector3.INF)
	slow.hold = false
	await _until(func() -> bool: return pier.panel.visible, _read_s())
	_check(pier.panel.visible and is_instance_valid(pier.view) and not pier.wait_spinner.visible and pier.waiting.is_empty(),
		"the read came in: the spinner goes and the panel opens")
	await _until(func() -> bool: return not pier.busy and pier.panel.phase != "casting", REPLY_S)
	_check(slow.started == 1 and slow.sent == ["visit_pier", "cast_line"] and int(Fishing.fishing_of(pier.farm.fishing).casts) == 1
		and pier.panel.landing.is_equal_approx(aim), "one read, the gift, one cast, toward the last tap (sent %s)" % [slow.sent])
	await pier.panel.close()
	await _drop(pier)
	# Every try on the way in fails slowly while the player waits: the spinner turns till the last, then the pier's toast;
	# no read more than the tries, nothing sent, no panel.
	var dead := _flaky("dead")
	dead.hold = true
	dead.fail_reads = tries
	pier = _open_pier(dead)
	spots = _two_spots(pier)
	_check(await _tap_and_wait(pier, spots[1]) and _spinner_over_player(pier), "the read on the way in failing slowly: the player waits under the spinner")
	dead.hold = false
	await _until_read(pier)
	await process_frame
	_check(dead.started == tries and dead.sent.is_empty() and not pier.panel.visible and not pier.wait_spinner.visible and pier.waiting.is_empty(),
		"all %d tries failed: the spinner goes, no further read (%d), nothing sent, no panel" % [tries, dead.started])
	_check(pier.toast.current_text() == "Could not reach your farm.", "… and the pier's toast says so (%s)" % pier.toast.current_text())
	await _drop(pier)
	# Walking away while waiting (a tap on the deck): the spinner goes and the read coming in casts nothing.
	var away := _flaky("away")
	away.hold = true
	pier = _open_pier(away)
	spots = _two_spots(pier)
	_check(await _tap_and_wait(pier, spots[0]), "waiting at the edge for the read")
	_check(pier.tap_scene(pier.cam.unproject_position(pier.walkable_point(pier.entrance))) and pier.waiting.is_empty() and not pier.wait_spinner.visible,
		"a tap on the deck walks away: the wait and the spinner go")
	away.hold = false
	await _until_read(pier)
	for i in 3: await process_frame
	_check(away.started == 1 and away.sent == ["visit_pier"] and not pier.panel.visible and not is_instance_valid(pier.view),
		"the read comes in: the gift, no cast (sent %s)" % [away.sent])
	await _drop(pier)

## The point of fish_edge nearest the water point `w` (where cast_plan stands for it).
func _edge_point(pier: Node3D, w: Vector3) -> Vector2:
	var t := Vector2(w.x, w.z)
	var edge: PackedVector2Array = pier.fish_edge
	var best := edge[0]
	for i in edge.size() - 1:
		var q := Geometry2D.get_closest_point_to_segment(t, edge[i], edge[i + 1])
		if q.distance_squared_to(t) < best.distance_squared_to(t): best = q
	return best

## Two water points ~3 m out from fish_edge at a fifth and four fifths of its length, each on the side the water is.
func _two_spots(pier: Node3D) -> Array:
	var out := []
	var edge: PackedVector2Array = pier.fish_edge
	var total := 0.0
	for i in edge.size() - 1: total += edge[i].distance_to(edge[i + 1])
	for share in [0.2, 0.8]:
		var left: float = total * float(share)
		for i in edge.size() - 1:
			var seg := edge[i].distance_to(edge[i + 1])
			if left > seg:
				left -= seg
				continue
			var along: Vector2 = (edge[i + 1] - edge[i]).normalized()
			var at: Vector2 = edge[i] + along * left
			for side in [1.0, -1.0]:
				var w: Vector2 = at + Vector2(-along.y, along.x) * float(side) * 3.0
				if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon):
					out.append(Vector3(w.x, pier.water_y, w.y))
					break
			break
	return out

func _finish(router: Node, real_router: Node) -> void:
	RouterFixture.restore(root, router, real_router)
	print("PARCEL_PIER checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
