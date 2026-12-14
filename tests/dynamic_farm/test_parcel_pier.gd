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
## C-297 (the owner on SEN-C-291, 3): a tap on the water walks to the spot that fishes nearest to the player (not the edge
## point by the tap), any edge alike; taps either side of the belvedere fish from that side; the cast names its spot.
## C-341: a reel that gets away ends on the failure line ("No fish this time."), not the "Reeling in…" it showed while the
## trace went out; a missed bite keeps its own line. In the default view a tap on the bay in front of the island at the
## pier's foot (outside the model's water_polygon) walks to the nearest spot by C-297's rule and casts; a tap on the
## island's land still does nothing.
## C-347 (the owner on SEN-Q-534): a settled cast does not stay on a result card with Again. The card, key, hint and gauge
## fold away at once, the panel stows after the arc (1.3 s a catch, 0.7 s otherwise), the player is free, and the line
## floats over their head (the catch's "Got Pond Crucian ×1" with the fish, a missed bite's or a lost reel's failure line);
## a tap on the water right then casts nothing, one after RECAST_GUARD_MS casts again. A Stop closes without a line.
## C-382: a tap on the water before the spots are worked out is held, frames going on, and casts once they are in.
## SEN-C-796: these cases are the whole edge as one spot (a Fishing 1 save fishes anywhere), so they and every file on these
## helpers (_clean) run on the rules without `fishing.spots` (ONE_SPOT_RULES, as server/test/parcels/fishing.test.ts does);
## the ten spots are test_parcel_pier_spots.gd's.
## C-604: a computer's keyboard: Space is the thumb button (pressed in the hook phase, let go it hooks the first sure
## bite), the arrow keys walk on the deck and stop when let go, Esc is Back to the map.
## The late, early-refused and lost answers (C-275, C-278, C-279) are in test_parcel_pier_retries.gd, on this file's helpers.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier.gd
## A loaded machine's slow frames, reproduced without loading the CPU (each frame sleeps this many ms; C-261):
##   PARCEL_PIER_FRAME_MS=250 godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
## The pier scene's script, for its read constants; loaded at run time (it uses autoloads a preload here would compile before).
var Pier: GDScript
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
## C-296: the compass rose's centre in the pier model's own coordinates (muni_pier.glb's "Dock fittings", SEN-C-233).
const COMPASS_AT := Vector3(15.2825, 0.0, 0.0159)
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const Keys = preload("res://tests/dynamic_farm/keys_fixture.gd")
const TopRow = preload("res://tests/dynamic_farm/pier_top_row_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_pier.tscn"
const T0 := 1795392000000
## C-361: this run's saves, a directory per process (and one per _flaky tag beside it): runs of these files side by side on
## one machine (the project's worktrees share user://) no longer clear each other's saves. _finish removes them.
var DIR := "user://test_parcel_pier_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
## The thumb key's and the hint line's English (P0FishingPanel's words, C-232#28).
## C-347: no Again (a settled cast stows).
const KEYS := ["Cast", "Wait", "Hook", "Reel", "Saving", "Retry", "Reeling in"]
const GUIDES := ["Tap to cast · tap again when a fish bites", "Hold to reel · release to ease"]
## The summary line's prefix (test_parcel_pier_retries.gd prints its own).
var summary := "PARCEL_PIER"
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
	## C-604: Esc is Android Back: the top scene closes a layer first (AppRouter.handle_back).
	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_GO_BACK_REQUEST and top_instance() != null: top_instance().is_back_navigation_locked()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

## C-842: the material a piece given `m` is drawn with. Under GL Compatibility the GlesColour autoload (GlesAlbedo,
## SGODOT-458) swaps a vertex-coloured StandardMaterial3D (the kit's rod; not its line or ovals) for its vcol_matte as the
## piece comes into the tree, one per look: the kit's drawing and every cast's rod then draw that very matte, so the
## drawing builds the program the casts use. Under the RD renderers nothing is swapped.
func _drawn(m: Material) -> Material:
	return GlesAlbedo.matte(m) if GlesAlbedo.on() and GlesAlbedo.swaps(m) else m

## Waits until `done` holds or `budget_s` of game time has gone by, calling `each` every frame (C-261). Game time is what the
## pier's walk, reel and retry timers advance by; on a loaded machine it falls behind the wall clock (SlowFrames), and the
## wall-clock deadlines this test had (the second reel's 45 s, C-231's V-849) ran out before the game had played out.
func _until(done: Callable, budget_s: float, each := Callable()) -> void:
	var played := 0.0
	while not done.call() and played < budget_s:
		if each.is_valid(): each.call()
		await process_frame
		played += root.get_process_delta_time()

## C-361: for a reel that must get away, the band kept on the half of the gauge away from the fish: held (rising to the
## top) while the fish is in the lower half, let go (sinking to the bottom) while it is in the upper half. Holding only
## while the fish is below the band, as these tests did, can land it: the bar pinned at an end, a fish turning near that
## end stays inside a tier-1 band (0.34 wide) long enough — about 1 seed in 120 with the input read every step, about 1
## in 25 when a frame plays several steps on one input (CI's slower frames). The cast's seed comes from the save's clock,
## so it is another every run: the escaped reels failed now and then on CI. _away_checks: this input never lands one.
static func away_from(model: Dictionary) -> bool:
	return float(model.get("fish", 0.5)) < 0.5

## Seeds per tier for _away_checks.
const AWAY_SEEDS := 128

## C-361: away_from lets a plain reel on every tier get away with the Starter Rod (the pier tests' rod), on AWAY_SEEDS
## seeds from the cast's rule, its input read every step or once per frame of the most steps a frame plays (the capped
## process delta, SlowFrames).
func _away_checks() -> void:
	var f: Dictionary = ParcelFarm.rules().fishing
	var step_s := float(f.reel.step_ms) / 1000.0
	var most := ceili(float(Engine.max_physics_steps_per_frame + 1) / Engine.physics_ticks_per_second / step_s)
	for rarity: String in f.reel.tiers:
		var tier := Fishing.reel_tier(f, int(rarity), Fishing.rod_of(f, "rod_starter"))
		for every: int in [1, most]:
			var landed := 0
			var top := 0.0
			for i in AWAY_SEEDS:
				var s := Fishing.initial(f, Fishing.cast_seed(PARCEL, T0 + i * 7919, 2 + i))
				var held := false
				while s.outcome == "playing":
					if int(s.step) % every == 0: held = away_from(s)
					Fishing.step(f, s, held, tier)
					top = maxf(top, float(s.progress))
				if s.outcome != "escaped": landed += 1
			_check(landed == 0, "C-361: tier %s, the input read every %d step(s): the band kept away, all %d reels get away (%d landed, progress at most %.2f)"
				% [rarity, every, AWAY_SEEDS, landed, top])

## The save's read in game time at most: READ_TRIES tries, each after up to SETTLE_FRAMES frames (each at most the capped
## delta, max_physics_steps_per_frame + 1 physics steps) and READ_RETRY_S apart, and the gift's reply.
func _read_s() -> float:
	var frame := float(Engine.max_physics_steps_per_frame + 1) / Engine.physics_ticks_per_second
	return Pier.READ_TRIES * (Pier.SETTLE_FRAMES * frame + Pier.READ_RETRY_S) + REPLY_S

## C-296 (the owner's SEN-C-291 no. 5): the pier's pinch goes the farm's way. The farm (dynamic_farm.gd) multiplies its
## camera's size by the spread before over the spread now, so fingers apart bring it closer; GestureArbiter's pinch factor
## is that same ratio. Its reach: 0.71 to 1.47 times the walking view (C-348: the P0 pond's, VIEW_RANGE; was 0.8 to 1.4).
func _pinch_checks(pier: Node3D) -> void:
	await process_frame
	var normal: float = pier.cam.size
	pier.p0_zoom(0.8)   # fingers apart: the spread grows by a quarter
	pier._place_camera()
	var apart: float = pier.cam.size
	pier.p0_zoom(1.0 / 0.8)
	pier._place_camera()
	var back: float = pier.cam.size
	pier.p0_zoom(1.25)   # fingers together
	pier._place_camera()
	var together: float = pier.cam.size
	pier.p0_zoom_end()
	_check(apart < normal * 0.9 and is_equal_approx(back, normal) and together > normal * 1.1,
		"fingers apart zoom in, together zoom out, as on the farm (%.2f → %.2f / %.2f)" % [normal, apart, together])
	for f in [0.5, 2.0]:
		for k in 8: pier.p0_zoom(f)
		pier.p0_zoom_end()
		await _until(func() -> bool: return not pier._pinch.step(0.0) and not pier._pinch.is_held(), 3.0)
		await process_frame
		var want: float = normal * (pier.VIEW_RANGE.x if f < 1.0 else pier.VIEW_RANGE.y)
		_check(absf(pier.cam.size - want) < normal * 0.01, "a long pinch %s stops at %.2f× the walking view (%.2f)" % ["apart" if f < 1.0 else "together", want / normal, pier.cam.size])
	pier._pinch = pier.ElasticZoom.new(pier.ZOOM_RANGE.x, pier.ZOOM_RANGE.y)
	pier._set_zoom(1.0)
	pier._place_camera()

## C-296 (the owner's SEN-C-291 no. 4): the compass rose on the pier's deck flickered at its centre: its cardinal and
## diagonal points were flat triangles at one height overlapping near the centre in different colours, and coplanar
## overlapping faces z-fight. No two of its faces facing up at one height may overlap.
func _compass_checks(pier: Node3D) -> void:
	var fittings := _named(pier, "Dock fittings") as MeshInstance3D
	_check(fittings != null and fittings.mesh != null, "the pier model has its dock fittings (the compass)")
	if fittings == null or fittings.mesh == null: return
	var promenade := fittings.get_parent() as Node3D
	var centre: Vector3 = promenade.global_transform * COMPASS_AT
	var layers := {}
	for surface in fittings.mesh.get_surface_count():
		var arrays := fittings.mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colours = arrays[Mesh.ARRAY_COLOR]
		var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for k in range(0, index.size(), 3):
			var w: Array[Vector3] = []
			for j in 3: w.append(fittings.global_transform * verts[index[k + j]])
			if absf(w[0].y - w[1].y) > 1e-5 or absf(w[0].y - w[2].y) > 1e-5: continue
			if w.any(func(v: Vector3) -> bool: return Vector2(v.x - centre.x, v.z - centre.z).length() > 0.6): continue
			# Facing down (culled from above): Godot's front faces wind clockwise seen from the front (the importer turns
			# glTF's counter-clockwise ones round), so a face up has its edges' cross product pointing down.
			if (w[1] - w[0]).cross(w[2] - w[0]).y >= 0.0: continue
			var key := snappedf(w[0].y, 0.0001)
			if not layers.has(key): layers[key] = []
			var colour: Color = colours[index[k]] if colours is PackedColorArray else Color.WHITE
			layers[key].append({"poly": PackedVector2Array([Vector2(w[0].x, w[0].z), Vector2(w[1].x, w[1].z), Vector2(w[2].x, w[2].z)]), "colour": colour})
	var faces := 0
	var fights := 0
	var area := 0.0
	for key in layers:
		var faces_at: Array = layers[key]
		faces += faces_at.size()
		for i in faces_at.size():
			for j in range(i + 1, faces_at.size()):
				if faces_at[i].colour.is_equal_approx(faces_at[j].colour): continue
				for poly in Geometry2D.intersect_polygons(faces_at[i].poly, faces_at[j].poly):
					var a := _area(poly)
					if a > 1e-6:
						fights += 1
						area += a
	_check(faces >= 16 + 2 * 30, "the compass's faces found (%d facing up in %d layers)" % [faces, layers.size()])
	_check(fights == 0, "no two compass faces of different colours overlap at one height (%d pairs, %.1f cm²)" % [fights, area * 1e4])

static func _area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in poly.size(): s += poly[i].cross(poly[(i + 1) % poly.size()])
	return absf(s) * 0.5

func _named(n: Node, wanted: String) -> Node:
	if n.name == wanted: return n
	for c in n.get_children():
		var f := _named(c, wanted)
		if f != null: return f
	return null

## SEN-C-796: every file on these helpers starts on the one-spot rules (_one_spot_rules); test_parcel_pier_spots.gd goes back
## to the shipped ten spots right after.
func _clean() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	_one_spot_rules()

## The _flaky directories this run made (_finish removes them with DIR).
var _dirs: Array[String] = []

## C-381 (C-368#126): this file's own record of the kit's drawing (parcel_pier's kit_mark_path), in DIR: _clean clears it
## at the start and _finish with DIR, so a file's first pier is cold whatever file ran before it, never on the app
## cache's shared record. Every pier a file opens in the tree takes it (_own_kit_mark).
func _kit_mark_file() -> String:
	return DIR.path_join("kit_warm_%s.txt" % summary.to_lower())

## C-381: whether each pier this file opened (in order) was hot (its kit drawn in the way in's frame) or cold.
var kit_visits: Array[String] = []

## C-381: `pier` keeps its kit's record in this file's own (_kit_mark_file); before it enters the tree.
func _own_kit_mark(pier: Node3D) -> void:
	pier.kit_mark_path = _kit_mark_file()
	pier.ready.connect(func() -> void: kit_visits.append("hot" if pier.kit_hot else "cold"), CONNECT_ONE_SHOT)

## With PARCEL_PIER_FRAME_MS set, every frame sleeps that long (SlowFrames): a loaded machine's slow frames.
func _slow_frames() -> void:
	var slow := int(OS.get_environment("PARCEL_PIER_FRAME_MS"))
	if slow > 0:
		var frames := SlowFrames.new()
		frames.ms = slow
		root.add_child(frames)
		print("slow frames: +%d ms each" % slow)

## SEN-C-796: the shipped rules less `fishing.spots`, written here for RulesSource to read as the bundled ones.
const ONE_SPOT_RULES := "user://c796_one_spot_rules.json"

func _one_spot_rules() -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	raw.fishing.erase("spots")
	var file := FileAccess.open(ONE_SPOT_RULES, FileAccess.WRITE)
	file.store_string(JSON.stringify(raw))
	file.close()
	ParcelFarm.RulesSource.reset()
	ParcelFarm.RulesSource.bundled_path = ONE_SPOT_RULES
	_check(ParcelFarm.rules().has("fishing") and not ParcelFarm.rules().fishing.has("spots"), "SEN-C-796: these cases run with the pier as one spot")

func _run() -> void:
	_clean()
	ParcelCoins.forget()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	_slow_frames()
	_away_checks()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0 + Time.get_ticks_msec() - _start
	# SEN-C-797: Fishing already Lv2, so the two catches below (8 each) stay short of Lv4 and its gift of Spinner Lures,
	# which would join the catch's line and the bait chip.
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"bait_worm": 2},
		"welcomed_at": T0 - 86400000, "coins": 40, "level": 2, "skills": {"xp": {"fishing": 16.0}, "firsts": []}}), 3)   # SEN-C-754 (R6): Fishing opens at farm Lv2
	var device_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	_check(TranslationServer.translate("Cast") != "Cast", "the device locale is zh_CN with its translations (Cast → %s)" % TranslationServer.translate("Cast"))
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	_own_kit_mark(pier)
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
	_check(chip != null and chip.visible and chip.clay and chip.get_parent().get_parent() == pier._top
		and chip.get_parent().get_index() == pier._top.get_node("Place").get_index() + 1,
		"the farm's clay Energy chip sits in the top bar right after the place (C-645: in its slot)")
	_check(chip.energy == full and chip.energy_max == full and chip.value_label.text == "%d/%d" % [full, full] and chip.regen_text() == "Full"
		and chip.state() == UiHud.Energy.FULL, "it shows the save's Energy: %s, %s" % [chip.value_label.text, chip.regen_text()])
	var place: Rect2 = pier._top.get_node("Place").get_global_rect()
	var face: Rect2 = chip.visual_rect()
	var screen_w: float = pier.get_viewport().get_visible_rect().size.x
	_check(face.position.x >= place.end.x and face.end.x <= screen_w - UiTokens.SIZE_SCREEN_EDGE + 0.5 and is_equal_approx(face.size.x, UiTokens.SIZE_HUD_CLAY_ENERGY_W),
		"its %d px capsule fits beside the place on a %d px screen (%.0f–%.0f)" % [UiTokens.SIZE_HUD_CLAY_ENERGY_W, screen_w, face.position.x, face.end.x])
	# SEN-C-623 (design SEN-C-622 图 2, owner SEN-Q-971): the farm's coins capsule under the top bar at the right (the first
	# row is full), its right edge 8 from the screen's, its top 4 under the bar's lowest key, showing the save's coins.
	var coins: Control = pier.coins
	var coin_rect: Rect2 = coins.get_global_rect() if coins != null else Rect2()
	var bar_rect: Rect2 = pier._top.get_global_rect()
	_check(coins != null and coins.visible and coins.label.text == "40" and coins.get_parent() != pier._top,
		"the coins capsule shows the save's 40 coins, off the bar's row")
	_check(is_equal_approx(coin_rect.end.x, screen_w - 8.0) and is_equal_approx(coin_rect.position.y, bar_rect.end.y + 4.0),
		"… under the bar at the right: %s (bar %s)" % [coin_rect, bar_rect])
	_check(coins != null and is_equal_approx(coin_rect.size.x, coins.get_combined_minimum_size().x) and coin_rect.position.x > screen_w * 0.5,
		"… as small as its contents, not stretched across the row: %s (screen %s)" % [coin_rect, screen_w])
	# SEN-C-623 × SEN-C-598: the coins capsule (under the bar at the right) and the phone button (bottom right) both show, apart.
	_check(pier.phone_key != null and pier.phone_key.button.is_visible_in_tree() and coins.is_visible_in_tree()
		and not pier.phone_key.button.get_global_rect().intersects(coin_rect), "the coins and the phone button both show, apart (coins %s, phone %s)"
		% [coin_rect, pier.phone_key.button.get_global_rect() if pier.phone_key != null else Rect2()])
	# SEN-C-542 × SEN-C-623: the voice team's row (in a team) goes under the coins capsule, not over it.
	var vrow: Control = pier._voice_row
	_check(vrow != null and coins in (vrow.get("also_below") as Array) and float(vrow.call("_below_bottom")) >= coin_rect.end.y - 0.5,
		"the team row goes under the coins capsule (%s)" % [vrow.call("_below_bottom") if vrow != null else null])
	# SEN-C-661: the phone key's tip (a task row's line) is a pill under the coins capsule, not over it on the second row.
	if pier.phone_key != null and coins != null:
		var tip: ToastLayer = pier.phone_key.tip_layer()
		tip.show_toast("Head back to the map and tap Washington Square for a coop blueprint.", ToastLayer.Severity.INFO)
		var tip_pill: Control = tip._panel
		for i in 4: await process_frame
		_check(tip_pill.is_visible_in_tree() and is_equal_approx(tip_pill.get_global_rect().position.y, coin_rect.end.y + ToastLayer.PILL_GAP)
			and not tip_pill.get_global_rect().intersects(coin_rect) and not tip_pill.get_global_rect().intersects(bar_rect),
			"SEN-C-661: the phone tip's pill %s under the coins capsule %s and the bar" % [tip_pill.get_global_rect(), coin_rect])
		tip.dismiss()
		# SEN-C-542 × SEN-C-661: in a team, the tip goes under the team row (itself under the coins), clear of all three.
		if vrow != null:
			var vbox: Control = vrow.call("toast_below")
			vrow.set_process(false)
			vbox.visible = true
			vrow.call("_place")
			tip.show_toast("Head back to the map and tap Washington Square for a coop blueprint.", ToastLayer.Severity.INFO)
			for i in 4: await process_frame
			var row_rect := vbox.get_global_rect()
			var pill_rect := tip_pill.get_global_rect()
			_check(tip_pill.is_visible_in_tree() and row_rect.position.y >= coin_rect.end.y - 0.5 and pill_rect.position.y >= row_rect.position.y + 1.0
				and not pill_rect.intersects(row_rect) and not pill_rect.intersects(coin_rect) and not pill_rect.intersects(bar_rect),
				"in a team: the phone tip's pill %s under the team row %s, the coins %s and the bar" % [pill_rect, row_rect, coin_rect])
			tip.dismiss()
			vbox.visible = false
			vrow.set_process(true)
	_check(pier._top.get_children().map(func(c): return str(c.name)) == ["Back", "PeopleSlot", "Place", "EnergySlot"],
		"the bar keeps its keys and order (%s)" % [pier._top.get_children().map(func(c): return str(c.name))])
	# C-633: out of the room (no people pill) the place and the city have the room for their whole lines.
	for line: Label in [pier._top.get_node("Place").label(), pier._top.get_node("Place").detail_label()]:
		var whole: float = line.get_theme_font(&"font").get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			line.get_theme_font_size(&"font_size")).x
		_check(line.size.x >= whole - 0.5, "C-633: no people pill, `%s` shows whole (%.0f for %.0f)" % [line.text, line.size.x, whole])
	# C-296: a catch's line is what the bag gained (a spent bait is not one; the fish first, anything else after it).
	var P = pier.panel
	_check(P.gains({"bait_worm": 2, "fish_crucian": 1}, {"bait_worm": 1, "fish_crucian": 2}, "fish_crucian") == [["fish_crucian", 1]],
		"the bag's gain is the fish, the spent bait left out")
	_check(P.gains({"fish_crucian": 1}, {"bait_worm": 2, "fish_crucian": 2}, "fish_crucian") == [["fish_crucian", 1], ["bait_worm", 2]],
		"anything else the bag gained comes after the fish")
	_check(P.gains(null, {"fish_crucian": 3}, "fish_crucian") == [["fish_crucian", 1]], "unread before the reel: the fish ×1")
	_check(P.gains({}, {"fish_crucian": 1, "rod_starter": 1}, "fish_crucian") == [["fish_crucian", 1], ["rod_starter", 1]], "an empty bag before: all it holds now")
	_check(P.caught_text([["fish_crucian", 1]]) == "Got Pond Crucian ×1" and P.caught_text([["fish_crucian", 1], ["bait_worm", 2]]) == "Got Pond Crucian ×1, Worm Bait ×2",
		"the line reads %s / %s" % [P.caught_text([["fish_crucian", 1]]), P.caught_text([["fish_crucian", 1], ["bait_worm", 2]])])
	# C-310: a Legendary fish reads the same way, its name and no tier ("Got Silver Sturgeon ×1").
	var legend: String = P.caught_text([["fish_sturgeon", 1]])
	_check(legend == "Got Silver Sturgeon ×1" and not legend.contains("Legendary"), "the Legendary line reads %s" % legend)
	# C-296: a pinch zooms as on the farm (fingers apart closer, together farther) over the farm's reach.
	await _pinch_checks(pier)
	# C-296: the deck compass's centre does not flicker: no two of its flat faces lie in the same plane over each other.
	if model: _compass_checks(pier)
	# Two taps on the water on two sides of the pier: two different edge points, both cast toward the tap.
	var spots := _two_spots(pier)
	_check(spots.size() == 2, "two water points with an edge point each")
	if spots.size() < 2:
		_finish(router, real_router)
		return
	_nearest_spot(pier)
	var a: Dictionary = pier.cast_plan(spots[0])
	var b: Dictionary = pier.cast_plan(spots[1])
	for p: Dictionary in [a, b]:
		_check(Fishing.fishable_spot(pier.pier_rules(), float(p.spot[0]), float(p.spot[1])) and Vector2(p.origin.x, p.origin.z).is_equal_approx(Vector2(p.spot[0], p.spot[1])),
			"the spot fishes by the server's rule and is where the player goes (%s)" % [p.spot])
		_check(pier.bp.is_walkable(pier.bp.world_to_cell(p.origin)) and Geometry2D.is_point_in_polygon(Vector2(p.target.x, p.target.z), pier.water_polygon)
			and Vector2(p.origin.x, p.origin.z).distance_to(Vector2(p.target.x, p.target.z)) <= pier.MAX_CAST_M + 0.01,
			"stands on the deck, lands on the water within reach")
	var deck: Vector3 = pier.walkable_point(pier.entrance)
	_check(pier.cast_plan(Vector3(deck.x, pier.water_y, deck.z)).is_empty(), "a point under the deck is not a cast")
	var energy_before := int(pier.farm.energy.value)
	var plans := []
	var seen := {}
	for i in 2:
		var spot: Vector3 = spots[i]
		plans.append(pier.cast_plan(spot))   # C-297: from where the player stands now
		var screen: Vector2 = pier.cam.unproject_position(spot)
		_check(pier.tap_scene(screen), "tap %d on the water is taken" % (i + 1))
		await _until(func() -> bool: return pier.panel.visible, WALK_S)
		_check(pier.panel.visible and is_instance_valid(pier.view), "tap %d: walked to the edge and the panel opened" % (i + 1))
		var stood: Vector3 = pier.actor.position
		var want: Dictionary = plans[i]
		_check(Vector2(stood.x, stood.z).distance_to(Vector2(want.origin.x, want.origin.z)) <= pier.ARRIVE_M + pier.CELL_M,
			"tap %d: the player stands at its edge point" % (i + 1))
		var frames := {"hidden_waits": 0, "shown_reels": 0}
		var watch := func() -> void:
			if pier.panel._primary.visible: seen[pier.panel._primary.text] = true
			if pier.panel._guide.visible: seen[pier.panel._guide.text] = true
			if pier.panel.phase == "waiting" and not pier.panel._line.is_empty() and not Fishing.shown(pier.panel._line) \
					and not Fishing.shown(Fishing.fishing_of(pier.farm.fishing).cast):
				frames.hidden_waits += 1
			if pier.panel.phase == "playing" and Fishing.shown(pier.panel._line): frames.shown_reels += 1
		var t0 := Time.get_ticks_msec()
		var bag_before: Dictionary = pier.farm.bag.duplicate()
		if i == 0:
			await _until(func() -> bool: return not pier.panel.phase in ["ready", "casting"], REPLY_S)
			await process_frame
			var cost := int(ParcelFarm.rules().fishing.cast_energy)
			var cast = Fishing.fishing_of(pier.farm.fishing).cast
			_check(cast is Dictionary and cast.get("spot") == want.spot and pier.cast_spot() == want.spot,
				"C-297: the cast names the spot the player stands on (%s)" % [cast.get("spot") if cast is Dictionary else null])
			_check(pier.panel.phase in ["waiting", "hook", "playing"] and chip.energy == full - cost and chip.regen_text().begins_with("+1 in "),
				"the cast takes %d off the chip at once (%d → %d, %s)" % [cost, full, chip.energy, chip.regen_text()])
			# A sure bite (C-252, P0 q(219)): no hook yet, the window passes and the float stays down for the Hook.
			pier.panel.auto_play = false
			_check(pier.panel._sure, "tap 1: the first bite of a new account is a sure one")
			await _until(func() -> bool: return pier.panel.phase == "hook" and pier.panel._now() > pier.panel._hook_local + 1500, REEL_S, watch)
			_check(pier.panel.phase == "hook" and pier.panel._now() > pier.panel._hook_local, "tap 1: past the hook window it still waits for the Hook")
			# C-604: Space is the thumb button: held down it is pressed in this phase, let go it hooks.
			Keys.push(root, KEY_SPACE, true)
			var pressed_in: String = pier.panel._pressed_in
			Keys.push(root, KEY_SPACE, false)
			await _until(func() -> bool: return pier.panel.phase != "hook", REPLY_S)
			_check(pressed_in == "hook" and pier.panel.phase != "hook", "tap 1: Space hooks the sure bite (%s → %s)" % [pressed_in, pier.panel.phase])
			pier.panel.auto_play = true
		await _until(func() -> bool: return pier.panel.phase == "result", REEL_S, watch)
		print("tap %d: reel over in %.1f s wall" % [i + 1, (Time.get_ticks_msec() - t0) / 1000.0])
		# C-241: before the bite the save holds the cast without its tier and seed; the bite read shows them and the reel plays.
		_check(frames.hidden_waits > 0 and frames.shown_reels > 0, "tap %d: no tier or seed before the bite, the reel on them after (%d, %d frames)" % [i + 1, frames.hidden_waits, frames.shown_reels])
		var last = Fishing.fishing_of(pier.farm.fishing).last
		_check(pier.panel.phase == "result" and last is Dictionary and str(last.result) == "landed",
			"tap %d: the reel played out and the save took its result, a sure bite lands (%s)" % [i + 1, str(last)])
		if last is Dictionary and str(last.result) == "landed":
			_check(int(pier.farm.bag.get(str(last.fish), 0)) >= 1 and pier.panel.last_result().outcome == "caught", "a landed fish is in the bag")
			# C-296: the result says what the catch put in the bag, as the bag shows it.
			var got := int(pier.farm.bag.get(str(last.fish), 0)) - int(bag_before.get(str(last.fish), 0))
			var line := "Got %s ×%d" % [load("res://modules/dynamic_farm/parcel_items.gd").name_of(str(last.fish)), got]
			_check(got == 1, "tap %d: the bag gained the fish once (%d)" % [i + 1, got])
			# C-347: no result card: the panel stows and the catch's line floats over the player's head with the fish.
			await _stows(pier, "tap %d" % (i + 1), line, str(last.fish), 1.3)
		_check(Fishing.fishing_of(pier.farm.fishing).cast == null, "no line left in the water")
	var foreign := seen.keys().filter(func(t: String) -> bool: return not t in KEYS and not t in GUIDES)
	_check(not seen.has("Again"), "C-347: the key never says Again (%s)" % [seen.keys()])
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
	# C-604: the arrow keys walk the player on the deck; let go, they stop.
	var from: Vector3 = pier.actor.position
	Keys.push(root, KEY_LEFT, true)
	for i in 12: await process_frame
	Keys.push(root, KEY_LEFT, false)
	var walked: float = pier.actor.position.distance_to(from)
	await process_frame
	from = pier.actor.position
	for i in 3: await process_frame
	_check(walked > 0.2 and pier.actor.position.distance_to(from) < 0.01, "Left walks the player (%.2f m) and its release stops them" % walked)
	# Back (C-604: Esc, as Android's): to the map.
	Keys.tap(root, KEY_ESCAPE)
	for i in 3: await process_frame
	_check(router.pops == 1, "Back pops the pier")
	_check(TranslationServer.get_locale() == "zh_CN", "leaving the pier gives the device its locale back (%s)" % TranslationServer.get_locale())
	TranslationServer.set_locale(device_locale)
	await _read_recovery()
	await _read_wait()
	await _sure_bite_late_reveal()
	await _missed_and_stopped()
	await _escaped_reel()
	await _tap_before_spots()
	if model: await _island_front()
	_finish(router, real_router)

## C-382 (C-368#141): a tap on the water while the worker still works out the spots (here a stand-in task that takes
## SPOTS_HELD_MS) does not wait for it in its own frame: it is held (tap_waiting), frames go on, and once the spots are in
## it walks and casts the same plan as a tap after them. A tap on the deck meanwhile drops it.
const SPOTS_HELD_MS := 400
func _tap_before_spots() -> void:
	var store := _flaky("early")
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = false
	var spots := _two_spots(pier)
	_check(not spots.is_empty(), "early tap: a water point")
	if spots.is_empty():
		await _drop(pier)
		return
	var want: Dictionary = pier.cast_plan(spots[0])
	var screen: Vector2 = pier.cam.unproject_position(spots[0])
	var hold := func() -> void:
		pier._spots_ready = false
		pier._spots_task = WorkerThreadPool.add_task(OS.delay_msec.bind(SPOTS_HELD_MS), false, "held spots")
	# A tap on the deck meanwhile drops the held tap.
	hold.call()
	_check(pier.tap_scene(screen) and not pier.tap_waiting.is_empty() and pier.plan.is_empty(), "early tap: held")
	var deck: Vector3 = pier.walkable_point(pier.entrance)
	pier.tap_scene(pier.cam.unproject_position(deck))
	_check(pier.tap_waiting.is_empty(), "early tap: a tap on the deck drops it")
	await _until(func() -> bool: return pier._spots_ready and not pier.actor.mover.is_moving(), WALK_S)
	_check(pier.plan.is_empty() and not pier._opening and not pier.panel.visible, "early tap: dropped, no cast once the spots are in")
	# Held until the spots are in, then the same cast as a tap after them.
	hold.call()
	var t0 := Time.get_ticks_usec()
	var taken: bool = pier.tap_scene(screen)
	var tap_ms := (Time.get_ticks_usec() - t0) / 1000.0
	_check(taken and tap_ms < SPOTS_HELD_MS * 0.5 and not pier.tap_waiting.is_empty() and pier.plan.is_empty(),
		"early tap: taken in %.1f ms, not waiting for the spots in its frame" % tap_ms)
	var frames := 0
	var held := 0
	while not pier._spots_ready and frames < 1000:
		await process_frame
		frames += 1
		if not pier._spots_ready and not pier.tap_waiting.is_empty() and pier.plan.is_empty() and not pier._opening: held += 1
	_check(frames >= 1 and held == frames - 1 and pier.tap_waiting.is_empty() and (not pier.plan.is_empty() or pier._opening),
		"early tap: held while frames went on (%d of %d), planned the frame the spots came in" % [held, frames])
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	var cast = Fishing.fishing_of(pier.farm.fishing).cast
	_check(pier.panel.phase in ["waiting", "hook"] and cast is Dictionary and cast.get("spot") == want.spot,
		"early tap: walked there and cast, the spot as a tap after the spots (%s, %s)" % [want.spot, cast.get("spot") if cast is Dictionary else null])
	await pier.panel.close()
	await _until(func() -> bool: return not pier.panel.busy, REPLY_S)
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
	await _stows(pier, "missed bite", str(pier.panel.LINES.missed), "", 0.7, store)
	# C-347: the next cast is a tap on the water (the player is on the spot: no walk).
	_check(pier.tap_scene(pier.cam.unproject_position(spots[0])), "stop: a tap on the water casts again")
	await _until(func() -> bool: return pier.panel.phase in ["hook", "playing"] or pier.panel.phase == "error", REEL_S)
	_check(pier.panel.phase == "hook", "stop: the next cast bit (%s)" % pier.panel.phase)
	var bitten := int(pier.farm.energy.value)
	pier.result_float = null
	await pier.panel.close()
	await _until(func() -> bool: return not pier.panel.busy, REPLY_S)
	fs = Fishing.fishing_of(pier.farm.fishing)
	_check(fs.last is Dictionary and str(fs.last.result) == "escaped" and int(fs.last.refund) == 0 and fs.cast == null
		and store.sent == ["cast_line", "cancel_line"] and int(pier.farm.energy.value) <= bitten + 1,
		"stop after the bite: given up, nothing back even in the newbie period (%s, sent %s)" % [str(fs.last), store.sent])
	await _until(func() -> bool: return false, 1.0)
	_check(not pier.panel.visible and pier.result_float == null and not is_instance_valid(pier.view) and pier.actor.state != "locked",
		"stop: the panel closes without a line and hands the player back")
	await _drop(pier)

## C-341: past the two sure bites, a bite hooked and never reeled gets away. While the trace goes out the card says
## "Fish escaped / Reeling in…"; once the server has settled it, the failure line takes its place (C-347: the panel stows
## and the line floats over the player's head). A catch's line is C-296's.
func _escaped_reel() -> void:
	var store := _flaky("escaped")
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
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "escaped: a tap on the water")
	await _until(func() -> bool: return pier.panel.phase == "hook", WALK_S + REEL_S)
	_check(pier.panel.phase == "hook" and not pier.panel._sure, "escaped: a plain bite (%s)" % pier.panel.phase)
	pier.panel._action()
	var lines := {}
	# The band kept away from the fish every frame (away_from, C-361): it gets away whatever the cast's seed.
	var against := func() -> void:
		var m: Dictionary = pier.panel.model
		if pier.panel.phase == "playing" and m.has("fish"): pier.panel.held = away_from(m)
		if pier.panel.phase == "settling": lines[pier.panel._status.text] = true
	await _until(func() -> bool: return pier.panel.phase == "result", REEL_S, against)
	var P = pier.panel
	var fs := Fishing.fishing_of(pier.farm.fishing)
	_check(P.phase == "result" and fs.last is Dictionary and str(fs.last.result) == "escaped" and P.last_result().get("outcome") == "escaped",
		"escaped: the reel let go, the fish got away (%s)" % str(fs.last))
	_check(lines.has(str(P.LINES.escaped_line)), "escaped: while it went out the card said %s (%s)" % [P.LINES.escaped_line, lines.keys()])
	await _stows(pier, "escaped", str(P.LINES.escaped), "", 0.7, store)
	await _drop(pier)

## C-341: the default view from the entrance. The bay in front of the island at the pier's foot lies outside water_polygon
## (south of z 8.5): a tap there met the water but cast nothing, the player stood still. Now it walks to the spot the
## C-297 rule picks (a spot that fishes, the walk plus tap_weight × the tap's distance) and casts onto water_polygon; the
## cast names that spot and the save takes it (SPOT_FAR otherwise). A tap on the island's land is still nothing.
func _island_front() -> void:
	var size := root.size
	root.size = Vector2i(360, 640)   # a phone's portrait (the device in C-296#74 is 1600×2560)
	var store := _flaky("island")
	var pier := _open_pier(store)
	await _until_read(pier)
	pier.panel.auto_play = false
	for i in 2: await physics_frame
	# Below the island, a third of the way across (the camera keeps the width, so the island sits at the same share of it).
	var view: Rect2 = pier.get_viewport().get_visible_rect()
	var screen: Vector2 = view.size * Vector2(0.35, 0.9)
	var bay: Vector3 = pier.ground_at(screen, pier.water_y)
	_check(bay.z > 13.0 and not Geometry2D.is_point_in_polygon(Vector2(bay.x, bay.z), pier.water_polygon),
		"island front: the tap meets the bay in front of the island (%.1f, %.1f), outside water_polygon" % [bay.x, bay.z])
	_check(pier._on_bay(screen, pier.ground_at(screen, pier.water_y)), "island front: the tap's ray meets no land before the water")
	_check(pier.cast_plan(bay).is_empty(), "island front: as water_polygon has it, no cast (as before C-341)")
	var want: Dictionary = pier.cast_plan(bay, Vector3.INF, true)
	var rule: Dictionary = pier.pier_rules()
	var ok: bool = not want.is_empty()
	_check(ok and Fishing.fishable_spot(rule, float(want.spot[0]), float(want.spot[1]))
		and Geometry2D.is_point_in_polygon(Vector2(want.target.x, want.target.z), pier.water_polygon),
		"island front: a spot that fishes, the line onto water_polygon (%s → %s)" % [want.get("spot"), want.get("target")])
	if ok:
		var field: Dictionary = pier.walk_field(pier.actor.position)
		var t := Vector2(bay.x, bay.z)
		var best := INF
		for at: Vector2 in pier.fish_spots():
			var c: Vector2i = pier.bp.world_to_cell(Vector3(at.x, 0, at.y))
			if field.has(c): best = minf(best, float(field[c]) + float(rule.tap_weight) * at.distance_to(t))
		var chosen := Vector2(float(want.spot[0]), float(want.spot[1]))
		_check(is_equal_approx(float(field[pier.bp.world_to_cell(Vector3(chosen.x, 0, chosen.y))]) + float(rule.tap_weight) * chosen.distance_to(t), best),
			"island front: the best spot by C-297's rule (%s)" % [want.spot])
	# C-361: in the default view, before the cast: once the panel opens the fishing framing eases the view toward the
	# player and the float, by as much as the frames until it closes play (at 100 ms a frame the island's grass left it).
	for at: Vector3 in [Vector3(-2.5, 0.0, 12.0), Vector3(2.5, 0.0, 12.5)]:   # the island's grass either side of its steps
		var land: Vector2 = pier.cam.unproject_position(at)
		_check(view.has_point(land), "island front: its land %s is on screen (%s)" % [at, land])
		var before: Vector3 = pier.actor.position
		_check(not pier._on_bay(land, pier.ground_at(land, pier.water_y)) and not pier.tap_scene(land) and pier.plan.is_empty()
			and pier.actor.position == before, "island front: a tap on the island's land %s is nothing" % at)
	# C-645: on the 360 phone, out of the room (no people pill), before the cast.
	for c: Array in TopRow.checks(pier, "360, no pill, not fishing"): _check(c[0], c[1])
	_check(pier.tap_scene(screen), "island front: the tap is taken")
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	var cast = Fishing.fishing_of(pier.farm.fishing).cast
	_check(pier.panel.phase == "waiting" and cast is Dictionary and ok and cast.get("spot") == want.spot,
		"island front: walked there and cast, the save took the spot (%s, %s)" % [pier.panel.phase, cast.get("spot") if cast is Dictionary else null])
	# C-645 (C-598#98): cast, the Stop key X took the row's right end; it covered half the Energy capsule's `195/200`.
	await process_frame
	await process_frame
	for c: Array in TopRow.checks(pier, "360, no pill, cast"): _check(c[0], c[1])
	# SEN-C-623 × C-645: the coins capsule under the bar stays clear of the Stop key X at the row's end.
	var stop_rect: Rect2 = pier.panel._close_button.get_global_rect()
	var coins_rect: Rect2 = pier.coins.get_global_rect() if pier.coins != null else Rect2()
	_check(pier.coins != null and pier.panel._close_button.is_visible_in_tree() and not stop_rect.intersects(coins_rect),
		"SEN-C-623 × C-645: cast, the coins capsule clear of the Stop key (coins %s, Stop %s)" % [coins_rect, stop_rect])
	await pier.panel.close()
	await _until(func() -> bool: return not pier.panel.busy, REPLY_S)
	await process_frame
	await process_frame
	_check(is_equal_approx(pier._top.offset_right, -UiTokens.SIZE_SCREEN_EDGE) and not pier.panel.visible,
		"C-645: fishing stopped, the bar reaches the screen's edge again (%.0f)" % pier._top.offset_right)
	for c: Array in TopRow.checks(pier, "360, no pill, stopped"): _check(c[0], c[1])
	await _drop(pier)
	root.size = size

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
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	await _drop(pier)

## C-347: the cast just settled (the panel at "result"): its card, key, hint and gauge are folded away at once and the
## panel stows by itself about `stow_s` later (the arc). Then the player is free, the line `text` floats over their head
## (with `fish`'s icon, none for ""), a tap on the water right away casts nothing (nothing sent on `store`), and after
## RECAST_GUARD_MS the pier takes taps on the water again (waited out here).
func _stows(pier: Node3D, tag: String, text: String, fish: String, stow_s: float, store: FlakyStore = null) -> void:
	var P = pier.panel
	await _until(func() -> bool: return P.phase == "result", REEL_S)
	_check(P.phase == "result" and P.visible and not (P._message_card.visible or P._primary.visible or P._guide.visible or P._gauge.visible),
		"%s: no result card or key: they fold away as it settles (%s)" % [tag, P.phase])
	_check(P.outcome().get("text") == text, "%s: the result's line is %s (%s)" % [tag, text, P.outcome().get("text")])
	pier.result_float = null
	var played := 0.0
	while P.visible and played < REPLY_S:
		await process_frame
		played += root.get_process_delta_time()
	_check(not P.visible and not is_instance_valid(pier.view) and pier.actor.state != "locked" and absf(played - stow_s) < 0.35,
		"%s: the panel stows by itself %.2f s on (%.1f s), the player free" % [tag, played, stow_s])
	var f: UiGainFloat = pier.result_float
	var icon: Texture2D = load("res://modules/dynamic_farm/parcel_items.gd").icon_of(fish) if fish != "" else null
	var head: Rect2 = pier.actor.screen_box(pier.cam)
	_check(f != null and is_instance_valid(f) and f.text == text and f.icon() == icon and f.is_visible_in_tree(),
		"%s: the line floats: %s%s (%s)" % [tag, text, " with the fish" if fish != "" else "", f.text if f != null else "none"])
	if f != null and is_instance_valid(f):
		_check(f.get_global_rect().end.y <= head.position.y and absf(f.get_global_rect().get_center().x - head.get_center().x) <= 2.0,
			"%s: over the player's head (%s, head %s)" % [tag, f.get_global_rect(), head])
	var sent: Array = store.sent.duplicate() if store != null else []
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and not pier.tap_scene(pier.cam.unproject_position(spots[0])) and not P.visible and pier.plan.is_empty()
		and (store == null or store.sent == sent), "%s: a tap on the water as it stows casts nothing" % tag)
	await _until(func() -> bool: return false, pier.RECAST_GUARD_MS / 1000.0 + 0.05)

## A fresh save (no gift yet) behind a FlakyStore in its own directory.
func _flaky(tag: String) -> FlakyStore:
	var dir := DIR + "_" + tag
	if not dir in _dirs: _dirs.append(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0 + Time.get_ticks_msec() - _start + _shift_ms
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": T0 - 86400000, "coins": 40, "level": 2}), 3)   # SEN-C-754 (R6): Fishing opens at farm Lv2
	return FlakyStore.new(store)

func _open_pier(store: FlakyStore) -> Node3D:
	var pier: Node3D = (load(SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PARCEL})
	pier.read_retry_s = 0.05
	_own_kit_mark(pier)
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
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	_check(not pier.panel.visible, "the panel stows after the cast (C-347)")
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

## C-297: the rule at the planner. From the entrance a tap on the water beyond the belvedere fishes from the foot of the pier
## (the nearest spot to walk to), not from the belvedere by the tap; the spot is the best by walk + tap_weight × distance
## to the tap among all that fish; from the middle of the belvedere a tap either side fishes from that side; from a spot a
## tap keeps it.
func _nearest_spot(pier: Node3D) -> void:
	var rule: Dictionary = pier.pier_rules()
	var all: Array[Vector2] = pier.fish_spots()
	_check(all.size() > 300, "%d spots fish, all round the edge" % all.size())
	var from: Vector3 = pier.actor.position
	var tap := Vector3(20.0, pier.water_y, 0.0)   # the water east of the belvedere, ~20 m out along the pier
	_check(Geometry2D.is_point_in_polygon(Vector2(tap.x, tap.z), pier.water_polygon), "the far tap is on the water")
	var t0 := Time.get_ticks_usec()
	var p: Dictionary = pier.cast_plan(tap)
	print("cast_plan: %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	var field: Dictionary = pier.walk_field(from)
	var walk := func(at: Vector2) -> float: return float(field.get(pier.bp.world_to_cell(Vector3(at.x, 0, at.y)), INF))
	var by_tap := all[0]
	var best := INF
	for at: Vector2 in all:
		if at.distance_to(Vector2(tap.x, tap.z)) < by_tap.distance_to(Vector2(tap.x, tap.z)): by_tap = at
		best = minf(best, walk.call(at) + float(rule.tap_weight) * at.distance_to(Vector2(tap.x, tap.z)))
	var chosen := Vector2(float(p.spot[0]), float(p.spot[1]))
	_check(walk.call(chosen) + 8.0 < walk.call(by_tap), "a far tap: the player fishes %.1f m of walk away, not %.1f m at the spot by the tap"
		% [walk.call(chosen), walk.call(by_tap)])
	_check(is_equal_approx(walk.call(chosen) + float(rule.tap_weight) * chosen.distance_to(Vector2(tap.x, tap.z)), best), "… the best of all %d spots" % all.size())
	var north: Dictionary = pier.cast_plan(Vector3(14.0, pier.water_y, -6.5), Vector3(14.0, 0, 0))
	var south: Dictionary = pier.cast_plan(Vector3(14.0, pier.water_y, 6.0), Vector3(14.0, 0, 0))
	_check(not north.is_empty() and not south.is_empty() and float(north.spot[1]) < -1.0 and float(south.spot[1]) > 1.0
		and north.target.z < north.origin.z and south.target.z > south.origin.z,
		"from the belvedere's middle a tap north fishes from its north edge, a tap south from its south edge, each cast out to its side")
	var stay: Dictionary = pier.cast_plan(Vector3(14.0, pier.water_y, -7.0), north.origin)
	_check(stay.get("spot") == north.spot, "standing on a spot, another tap that way fishes from it")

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
	ParcelFarm.RulesSource.reset()   # SEN-C-796: back to the shipped rules
	DirAccess.remove_absolute(ONE_SPOT_RULES)
	if not kit_visits.is_empty():
		print("%s kit visits: %s" % [summary, ",".join(kit_visits)])
		_check(kit_visits[0] == "cold", "C-381: the file's first pier is cold, on its own kit record, whatever ran before (%s)"
			% ",".join(kit_visits))
	for dir: String in _dirs + [DIR]:
		for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
		DirAccess.remove_absolute(dir)
	print("%s checks=%d failures=%d" % [summary, checks, failures])
	quit(1 if failures else 0)
