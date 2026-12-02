extends SceneTree
## C-314 map miniatures: the C-312 mini through each parcel's farm frame to the parts the native model layer draws, the
## controller's reads and limits, and C-286's first home with miniatures around. Fake bridges and fake servers prove the
## client logic only; they are not evidence of Mapbox rendering on a phone (the C-314 Android test item is).
const Minis := preload("res://modules/dynamic_farm/map/parcel_miniatures.gd")
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const ClaimApi := preload("res://modules/dynamic_farm/map/claim_api.gd")
const FakeServer := preload("res://modules/dynamic_farm/map/fake_parcel_server.gd")
const Fixture := preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Contract := preload("res://modules/dynamic_farm/map/geo_contract.gd")
const CameraInput := preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
const OLD := "sf-dynamic-farm-20261101-r1"
const OLD_BASE := "https://old.example/r1/"
class Native extends MapBridge:
	var states := {}
	var minis: Array = [] # [generation, parsed payload] as sent
	func supports_parcels() -> bool: return true
	func set_parcel_states(_gen: int, batch: String) -> void:
		for row in JSON.parse_string(batch):
			if row.selected or row.claimed or row.own or row.get("candidate", false): states[row.block_id] = row
			else: states.erase(row.block_id)
	func set_parcel_claims(_gen: int, _claims: String) -> void: pass
	func set_parcel_building_highlight(_gen: int, _key: String, _parcel := "") -> void: pass
	func set_starter_zone(_gen: int, _json: String) -> void: pass
	func set_parcel_miniatures(gen: int, json: String) -> void: minis.append([gen, JSON.parse_string(json)])
	func last() -> Array: return minis[-1][1].parcels if not minis.is_empty() else []
	func shown() -> Array: return last().map(func(p): return p.block_id)
## The farm JSONs as geo_api answers them: a farm dict, or {ok: false, code} for a failure.
class Api extends Node:
	var farms := {} # "<base>|<path>" -> answer
	var asked: Array = []
	var hold := false
	signal release
	func request(path: String, _sha := "", base := "") -> Dictionary:
		asked.append([path, base])
		if hold: await release
		await Engine.get_main_loop().process_frame
		return farms.get(base + "|" + path, {"ok": false, "code": "http"})
class Selector extends Node:
	signal changed
	var selection := {}
	var busy := false
	var map_ready := true
	var generation := 4
	var message := ""
	var manifest := {"dataset_version": Contract.DATASET, "native_map": {"minzoom": 16}}
	var _options: Array = []
	var config := {}
	func release_base(version: String) -> String: return OLD_BASE if version == OLD else ""
	func home_release(claimed: String) -> String: return str(manifest.dataset_version)
	func open_farm(_release := "") -> void: pass
	func tap(_point: Vector2, _zoom: float) -> void: pass
	func pause() -> void: pass
	func activate() -> void: pass
var checks := 0
var failures := 0

func _initialize() -> void: _run.call_deferred()

func check(value: bool, text: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", text)

func _run() -> void:
	_utm()
	_mini_rows()
	_frames()
	_parts()
	await _controller()
	await _first_home()
	print("DYNAMIC MAP MINIATURES ", checks - failures, "/", checks)
	quit(1 if failures else 0)

## The generator's toUtm (tools/dynamic_farm_gen/src/geo.ts, node 24 on these points) and back.
func _utm() -> void:
	var vectors := [[-122.4071619, 37.7992264, 552191.4191973904, 4183704.6453678575],
		[-122.45190271843384, 37.729419227, 548297.9356654761, 4175935.5788371735],
		[-122.5, 37.8, 544017.7573863559, 4183742.701312378], [-122.38, 37.70, 554655.6174417703, 4172711.088904274]]
	var worst := 0.0
	for v in vectors:
		var ll := Minis.utm_to_lonlat(v[2], v[3])
		worst = maxf(worst, maxf(absf(ll[0] - v[0]), absf(ll[1] - v[1])))
	check(worst < 1e-9, "UTM 10N back to lng/lat matches the generator's toUtm to within 0.1 mm (%s°)" % str(worst))

func _mini_rows() -> void:
	var ok := Minis.parse_mini({"tier": 2.0, "buildings": [["cottage", 10.5, 10.5, 0.0], ["coop", 32.5, 5.5, 1]]})
	check(ok == {"tier": 2, "buildings": [["cottage", 10.5, 10.5, 0], ["coop", 32.5, 5.5, 1]]}, "a C-312 mini as JSON gives tier and buildings")
	check(Minis.parse_mini({"tier": 1, "buildings": [], "dataset_version": OLD}).dataset_version == OLD, "an older release's grid is kept")
	for bad in [null, {}, {"tier": 0, "buildings": []}, {"tier": 4, "buildings": []}, {"tier": 1.5, "buildings": []}, {"tier": 1},
		{"tier": 1, "buildings": [["cottage", -1, 2, 0]]}, {"tier": 1, "buildings": [["cottage", 1, 2, 4]]},
		{"tier": 1, "buildings": [["cottage", 1, 2]]}, {"tier": 1, "buildings": [[3, 1, 2, 0]]},
		{"tier": 1, "buildings": [], "dataset_version": "r9"}, {"tier": 1, "buildings": range(17).map(func(_i): return ["coop", 1, 1, 0])}]:
		check(Minis.parse_mini(bad).is_empty(), "refused: %s" % JSON.stringify(bad))
	# Area reads keep it, reads by id carry none; a mini survives an id read while the owner stays the same.
	var api := ClaimApi.new()
	var rows: Dictionary = api._owners({"ok": true, "status": 200, "json": {"parcels": [
		{"parcel_id": "p-1", "owner": "other", "nickname": "Ada", "mini": {"tier": 3, "buildings": []}},
		{"parcel_id": "p-2", "owner": "other", "nickname": "Bo", "mini": {"tier": 9, "buildings": []}}]}}, true).owners
	check(rows["p-1"].mini == {"tier": 3, "buildings": []} and not rows["p-2"].has("mini") and rows["p-2"].nickname == "Bo",
		"claim_api keeps a valid mini and drops a malformed one, not the row")
	var by_id: Dictionary = api._owners({"ok": true, "status": 200, "json": {"parcels": [
		{"parcel_id": "p-1", "owner": "other", "nickname": "Ada", "mini": {"tier": 3, "buildings": []}}]}}, false).owners
	check(not by_id["p-1"].has("mini"), "a read by id carries no mini")
	var c := Claims.new()
	var before: int = c.revision
	c._merge(rows); c._merge(by_id)
	check(c.owners["p-1"].get("mini") == {"tier": 3, "buildings": []} and c.revision > before, "an id read keeps the parcel's last mini")
	c._merge({"p-1": {"owner": "none", "nickname": ""}})
	check(not c.owners["p-1"].has("mini"), "a parcel given up loses it")
	c.free()

func _farm(id: String, origin: Array, rotation: float, version := Contract.DATASET) -> Dictionary:
	var farm := Fixture.farm(id)
	farm.dataset_version = version
	farm.source_transform = {"crs": "EPSG:32610", "rotation_deg": rotation, "origin_m": origin}
	return farm

func _frames() -> void:
	var f := Minis.frame(_farm("p-A", [552185.5, 4183659.0], 8.838), "p-A", Contract.DATASET)
	check(f.box == [4.0, 4.0, 44.0, 24.0] and is_equal_approx(f.cell, 0.582194) and f.origin == [552185.5, 4183659.0]
		and is_equal_approx(f.rotation, 8.838), "a farm's frame: UTM origin, turn, real cell size and the core's box in cells")
	check(Minis.frame(_farm("p-A", [552185.5, 4183659.0], 0.0), "p-B", Contract.DATASET).is_empty(), "another parcel's farm is refused")
	check(Minis.frame(_farm("p-A", [552185.5, 4183659.0], 0.0), "p-A", OLD).is_empty(), "another release's farm is refused")
	var wrong := _farm("p-A", [552185.5, 4183659.0], 0.0); wrong.source_transform.crs = "EPSG:32611"
	check(Minis.frame(wrong, "p-A", Contract.DATASET).is_empty(), "only UTM 10N (the datasets' frame) is read")
	var bare := Fixture.farm("p-A")
	check(Minis.frame(bare, "p-A", Contract.DATASET).is_empty(), "no origin, no miniature")
	var outside := _farm("p-A", [552185.5, 4183659.0], 0.0); outside.zones.core.runs.append([30, 0, 4, 0])
	check(Minis.frame(outside, "p-A", Contract.DATASET).is_empty(), "a core row outside the grid is refused")
	check(Minis.frame({"ok": false, "code": "network"}, "p-A", Contract.DATASET).is_empty(), "a failed read gives no frame")

## Metres east and north of b from a (local, fine over a parcel).
func _offset(a: Array, b: Array) -> Vector2:
	return Vector2((b[1] - a[1]) * 111319.49 * cos(deg_to_rad(a[2])), (b[2] - a[2]) * 110996.0)

## The grid is laid in UTM, whose north is ~0.35° off true north here (grid convergence) and whose scale is 0.9996:
## within 1 % of the distance and 2 cm of local true east/north.
func _near(got: Vector2, want: Vector2) -> bool: return got.distance_to(want) < 0.01 * want.length() + 0.02

func _parts() -> void:
	# The real r8 farm p-0132028 (oss r8-ce232c99c9c8 farms/p-0132028.json): core box 10..64 × 10..105, 0.5 m cells, 8.838°.
	var real := {"origin": [552185.5323, 4183659.0478], "rotation": 8.838, "cell": 0.5, "box": [10.0, 10.0, 64.0, 105.0]}
	var p := Minis.parts({"tier": 3, "buildings": [["cottage", 30.5, 20.5, 2], ["coop", 40.5, 80.5, 1], ["well", 20.5, 20.5, 0]]}, real)
	check(p.size() == 3 and p[0][0] == "base_3" and p[1][0] == "cottage" and p[2][0] == "coop", "tier 3 base, cottage, coop; the well is not a main building")
	# The core box's middle, grid (37, 57.5): through the farm frame it lands where the generator's toUtm puts it.
	var e := 552185.5323 + (37.0 * cos(deg_to_rad(8.838)) - 57.5 * sin(deg_to_rad(8.838))) * 0.5
	var n := 4183659.0478 + (37.0 * sin(deg_to_rad(8.838)) + 57.5 * cos(deg_to_rad(8.838))) * 0.5
	check(absf(e - 552199.3954588625) < 1e-3 and absf(n - 4183690.2988052033) < 1e-3
		and absf(p[0][1] - -122.40707233633108) < 1e-9 and absf(p[0][2] - 37.79909664244504) < 1e-9,
		"the base stands on the middle of the farm's core (-122.4070723, 37.7990966)")
	check(is_equal_approx(p[0][3], 360.0 - 8.838 - 90.0) and p[0][4] == [47.5 / 16.0, 27.0 / 16.0, 27.0 / 16.0] and p[0][5] == 0.0,
		"the base covers the 27 × 47.5 m box, its long side (grid y) on the model's x: turned 8.838° + 90° anticlockwise = 261.162° on Mapbox")
	check(is_equal_approx(p[1][3], fposmod(-(8.838 + 180.0), 360.0)) and is_equal_approx(p[2][3], fposmod(-(8.838 + 90.0), 360.0)),
		"each building turns with the grid plus its own quarter turns")
	check(p[1][4] == [0.5, 0.5, 0.5] and is_equal_approx(p[1][5], 0.5 * 27.0 / 16.0), "a building at its real cell size, standing on the base's deck")
	var cottage := _offset(p[0], p[1])
	var expect := Vector2(30.5 - 37.0, 20.5 - 57.5).rotated(deg_to_rad(8.838)) * 0.5
	check(_near(cottage, expect), "the cottage stands where its cells are, %.2f m off" % cottage.distance_to(expect))
	# Straight grids: +x is east, +y north; a grid turned 90° has +x north.
	var flat := {"origin": [550000.0, 4180000.0], "rotation": 0.0, "cell": 1.0, "box": [0.0, 0.0, 10.0, 30.0]}
	var q := Minis.parts({"tier": 1, "buildings": [["barn", 15.0, 15.0, 0], ["sheep_pen", 5.0, 25.0, 3]]}, flat)
	check(_near(_offset(q[0], q[1]), Vector2(10, 0)) and _near(_offset(q[0], q[2]), Vector2(0, 10)),
		"unturned grid: +x east, +y north")
	check(q[0][0] == "base_1" and q[0][3] == 270.0 and q[0][4] == [30.0 / 16.0, 10.0 / 16.0, 10.0 / 16.0],
		"a box longer north–south turns the base a quarter so its long side stays on the model's x")
	check(q[1][3] == 0.0 and q[2][3] == 90.0, "rotation 0 faces −y (south) as in the farm: yaw 0; 3 faces −x (west): 90° clockwise")
	var turned := flat.duplicate(); turned.rotation = 90.0
	var t := Minis.parts({"tier": 2, "buildings": [["barn", 15.0, 15.0, 0]]}, turned)
	check(_near(_offset(t[0], t[1]), Vector2(0, 10)) and t[0][0] == "base_2", "a grid turned 90° has +x north")
	check(Minis.parts({"tier": 1, "buildings": [["barn", 15.0, 15.0, 0]]}, flat, ["cottage"]).size() == 1,
		"a type off the map_mini list is not drawn")
	check(Minis.parts({"tier": 1, "buildings": [["coop", 1.0, 1.0, 0]]}, flat, Minis.BUILDINGS, 1.5)[1][4] == [1.5, 1.5, 1.5],
		"building_scale stands them larger")
	check(Minis.parts({"tier": 1, "buildings": []}, {}).is_empty() and Minis.parts({"tier": 1, "buildings": []}, flat).size() == 1,
		"no frame, nothing; a farm with no main building is an empty base")
	var huge := flat.duplicate(); huge.cell = 10.0; huge.box = [0.0, 0.0, 544.0, 544.0]
	check(Minis.parts({"tier": 1, "buildings": []}, huge).is_empty(), "a base beyond the native bounds is left out, not the whole batch")
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Minis.RULES)).map_mini
	check(Minis.new().types == shipped.types.filter(func(type): return type in Minis.BUILDINGS) and shipped.types.all(func(type): return type in Minis.BUILDINGS),
		"the map shows the server's map_mini types, each one a C-313 part")
	for name in Minis.BASES + Minis.BUILDINGS:
		check(FileAccess.file_exists("res://assets/dynamic_farm/map_miniatures/%s.glb" % name), "C-313 part %s is in the repository" % name)

func _controller() -> void:
	var native := Native.new()
	var api := Api.new(); root.add_child(api)
	var selector := Selector.new(); root.add_child(selector)
	var m := Minis.new(); m.api = api; m.bridge = native; m.selector = selector; root.add_child(m)
	m.configure({"miniatures": {"max_parts": 7, "building_scale": 1.0}})
	check(m.max_parts == 7, "config.json miniatures.max_parts sets the limit")
	var c := Claims.new(); root.add_child(c)
	var origin := [550000.0, 4180000.0]
	c.mine = {"parcel_id": "p-home"}
	c.owners = {
		"p-far": {"owner": "other", "nickname": "", "mini": {"tier": 1, "buildings": [["coop", 10.0, 10.0, 0]]}},
		"p-near": {"owner": "other", "nickname": "", "mini": {"tier": 2, "buildings": [["cottage", 10.0, 10.0, 0], ["coop", 20.0, 10.0, 0]]}},
		"p-home": {"owner": "mine", "nickname": "", "mini": {"tier": 3, "buildings": [["cottage", 10.0, 10.0, 0]]}},
		"p-free": {"owner": "none", "nickname": "", "mini": {"tier": 1, "buildings": []}},
		"p-old": {"owner": "other", "nickname": "", "mini": {"tier": 1, "buildings": [], "dataset_version": OLD}},
		"p-gone": {"owner": "other", "nickname": "", "mini": {"tier": 1, "buildings": [], "dataset_version": "sf-dynamic-farm-20250101-r1"}},
		"p-plain": {"owner": "other", "nickname": ""},
		"p-sel": {"owner": "other", "nickname": "", "mini": {"tier": 1, "buildings": []}},
	}
	c.revision += 1
	var at := {"p-far": [800.0, 0.0], "p-near": [100.0, 0.0], "p-home": [2000.0, 0.0], "p-sel": [3000.0, 0.0]}
	for id in at: api.farms["|" + Contract.farm_path(id)] = _farm(id, [origin[0] + at[id][0], origin[1]], 0.0)
	api.farms[OLD_BASE + "|" + Contract.farm_path("p-old")] = _farm("p-old", [origin[0] + 50.0, origin[1]], 0.0, OLD)
	var center := Minis.utm_to_lonlat(origin[0], origin[1])
	api.hold = true
	m.sync(4, c, "p-sel", center)
	await process_frame
	check(native.shown().is_empty(), "nothing is drawn before the farm frames are read")
	var paths: Array = api.asked.map(func(a): return a[0])
	check(paths.size() == Minis.MAX_FETCHES and paths[0] == Contract.farm_path("p-sel") and paths[1] == Contract.farm_path("p-home"),
		"at most %d reads at once, the selected parcel's first, then the home's" % Minis.MAX_FETCHES)
	check(not paths.has(Contract.farm_path("p-free")) and not paths.has(Contract.farm_path("p-plain")) and not paths.has(Contract.farm_path("p-gone")),
		"no read for a parcel nobody owns, one without a mini, or one on a release no longer served")
	api.hold = false; api.release.emit()
	for i in 8: await process_frame
	check(api.asked.any(func(a): return a == [Contract.farm_path("p-old"), OLD_BASE]), "a save still on an older release reads that release's farm")
	var shown := native.shown()
	check(shown.size() >= 3 and shown[0] == "p-sel" and shown[1] == "p-home", "the selected parcel first, the home next")
	var parts := 0
	for p in native.last(): parts += p.parts.size()
	check(parts <= 7 and shown.has("p-old") and shown.has("p-near") and not shown.has("p-far"),
		"over max_parts the nearest fit and the farthest waits (%d parts: %s)" % [parts, shown])
	check(not shown.has("p-free") and not shown.has("p-plain"), "never a miniature for a parcel nobody owns, or without a mini")
	var sent := native.minis.size()
	m.sync(4, c, "p-sel", center); m.sync(4, c, "p-sel", center)
	check(native.minis.size() == sent, "nothing changed: nothing resent")
	m.recenter(Minis.utm_to_lonlat(origin[0] + 800.0, origin[1]))
	check(native.shown().has("p-far"), "the view moved: the nearest parcels now")
	m.max_parts = 200; c.revision += 1; m.sync(4, c, "", center)
	check(native.shown().size() == 5, "all five with room for them")
	# A read that fails is tried again, then left; a parcel's mini changing rebuilds its parts.
	c.owners["p-new"] = {"owner": "other", "nickname": "", "mini": {"tier": 1, "buildings": []}}; c.revision += 1
	api.farms["|" + Contract.farm_path("p-new")] = {"ok": false, "code": "network"}
	m.sync(4, c, "", center)
	for i in 8: await process_frame
	var tries := api.asked.filter(func(a): return a[0] == Contract.farm_path("p-new")).size()
	check(tries == Minis.MAX_TRIES and not native.shown().has("p-new"), "a failed farm read is tried %d times, then the parcel keeps its building" % tries)
	c.owners["p-near"].mini = {"tier": 3, "buildings": []}; c.revision += 1
	m.sync(4, c, "", center)
	var near: Dictionary = native.last().filter(func(p): return p.block_id == "p-near")[0]
	check(near.parts.size() == 1 and near.parts[0][0] == "base_3", "a parcel cleared further gets its new tier and buildings")
	# Leaving the map and coming back: a new generation gets everything again, from the frames already read.
	var asked := api.asked.size()
	m.pause(); m.sync(5, c, "", center)
	check(native.minis[-1][0] == 5 and native.shown().size() == 5 and api.asked.size() == asked, "back on the map: sent again without reading again")
	for node in [m, c, api, selector]: node.queue_free()
	await process_frame

## C-286 (SEN-C-303#4): a player without a home lands flat on the lit house, ring and hint as before; the offered houses
## never become miniatures; the claim is celebrated; the camera never moves for a miniature (LOCK-08).
func _first_home() -> void:
	var server := FakeServer.new()
	var free: Array = []
	var i := 0
	while free.size() < 2:
		var id := "p-%07d" % (3000000 + i); i += 1
		if not id.hash() % 3 == 0: free.append(id)
	var neighbour := "p-0000003"
	server.claims[neighbour] = {"player": "neighbour", "center": []}
	server.minis[neighbour] = {"tier": 2, "buildings": [["cottage", 10.5, 10.5, 0]]}
	server.zone = {"id": "sf", "name": "SF", "boundary": [[-122.41, 37.79], [-122.40, 37.79], [-122.40, 37.80], [-122.41, 37.79]],
		"center": [-122.407, 37.799], "zoom": 17, "parcel_ids": free}
	var rows := [[free[0], -122.4073, 37.7994], [free[1], -122.4074, 37.7995]]
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	selector.manifest = {"dataset_version": Contract.DATASET, "native_map": {"minzoom": 16, "center": [-122.4519, 37.7294], "initial_zoom": 16.5}}
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._area_generation = selector.generation
	ProjectSettings.set_setting(OWN_FARM, true)
	var native := Native.new()
	var claims := Claims.new(); claims.api = ClaimApi.new(server.client("fake-a")); claims.bridge = native
	root.add_child(claims)
	page._claims = claims; claims.changed.connect(page._render); claims.claimed.connect(page._celebrate)
	claims.examples = rows
	var api := Api.new(); root.add_child(api)
	for id in free + [neighbour]: api.farms["|" + Contract.farm_path(id)] = _farm(id, [552185.5, 4183659.0], 0.0)
	var minis := Minis.new(); minis.api = api; minis.bridge = native; minis.selector = selector; root.add_child(minis)
	page._minis = minis
	claims.attach(selector.generation, "")
	page._camera.frame_center(-122.50, 37.80, 15.0)
	await claims.start(); for k in 3: await process_frame
	check(page._framed and is_zero_approx(page._camera.pitch) and is_equal_approx(page._camera.zoom, page.FIRST_HOME_ZOOM)
		and page._marker.visible and page._message.text == page.PICK_LIT, "first framing: flat at the first-home zoom, the ring lit, 'Tap the glowing house…'")
	var view: Array = [page._camera.center.duplicate(), page._camera.zoom, page._camera.pitch]
	await claims.refresh_area([-122.41, 37.79, -122.40, 37.80]); for k in 6: await process_frame
	page._render(); for k in 6: await process_frame
	check(native.shown() == [neighbour], "the neighbour's farm stands as a miniature")
	check(native.states.has(free[0]) and native.states[free[0]].get("candidate", false) and native.states[free[1]].get("candidate", false)
		and not native.shown().has(free[0]) and not native.shown().has(free[1]), "the offered houses stay offered 3D houses, never miniatures")
	check(page._marker.visible and page._message.text == page.PICK_LIT, "the ring and the hint stay with miniatures around")
	check([page._camera.center, page._camera.zoom, page._camera.pitch] == view, "the camera did not move for the miniatures (LOCK-08)")
	# Picking and claiming the lit house: celebrated; it has no farm yet, so it is no miniature, until the server says.
	selector.selection = Fixture.metadata(free[0]); selector.selection.block_id = free[0]; selector.selection.center = [-122.4073, 37.7994]
	page._render()
	await claims.claim(selector.selection); for k in 4: await process_frame
	check(page._celebration.visible and claims.has_home(), "the claim is celebrated")
	check(not native.shown().has(free[0]), "the new home stays its 3D house while the celebration shows")
	view = [page._camera.center.duplicate(), page._camera.zoom, page._camera.pitch] # The map frames the new home (C-110).
	server.minis[free[0]] = {"tier": 1, "buildings": [["cottage", 20.5, 12.5, 0]]}
	await claims.refresh_area([-122.41, 37.79, -122.40, 37.80]); for k in 6: await process_frame
	page._render(); for k in 6: await process_frame
	check(native.shown().has(free[0]) and native.shown()[0] == free[0] and page._celebration.visible,
		"once the server sends its mini the home is a miniature, first as the selected one; the celebration stays")
	check([page._camera.center, page._camera.zoom, page._camera.pitch] == view, "and the camera did not move for its miniature")
	ProjectSettings.set_setting(OWN_FARM, false)
	page.queue_free(); for node in [selector, claims, api, minis]: node.queue_free()
	await process_frame
