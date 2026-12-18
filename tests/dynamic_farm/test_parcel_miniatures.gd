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
	var parcels := true # SEN-C-884: the map has parcel layers (as on Android)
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
	_shapes()
	_filling()
	_vertex_colours()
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
	var crowded := _farm("p-A", [552185.5, 4183659.0], 0.0)
	crowded.grid = {"width": 100, "height": 100, "origin_cell": [-50, -50]}
	crowded.zones.core.runs = range(83).map(func(y): return [y, 0, 100, 0])
	check(Minis.frame(crowded, "p-A", Contract.DATASET).is_empty(), "a core over the generator's 8192 cells is refused (V-1251)")

## Metres east and north of b from a (local, fine over a parcel).
func _offset(a: Array, b: Array) -> Vector2:
	return Vector2((b[1] - a[1]) * 111319.49 * cos(deg_to_rad(a[2])), (b[2] - a[2]) * 110996.0)

## The grid is laid in UTM, whose north is ~0.35° off true north here (grid convergence) and whose scale is 0.9996:
## within 1 % of the distance and 2 cm of local true east/north.
func _near(got: Vector2, want: Vector2) -> bool: return got.distance_to(want) < 0.01 * want.length() + 0.02

func _parts() -> void:
	# The real r8 farm p-0132028 (oss r8-ce232c99c9c8 farms/p-0132028.json): core box 10..64 × 10..105, 0.5 m cells, 8.838°.
	var real := {"origin": [552185.5323, 4183659.0478], "rotation": 8.838, "cell": 0.5, "box": [10.0, 10.0, 64.0, 105.0]}
	var p := Minis.parts({"tier": 3, "buildings": [["cottage", 30.5, 20.5, 2], ["coop", 40.5, 80.5, 1], ["well", 20.5, 20.5, 0]]}, real,
		Minis.BUILDINGS, 1.0)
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
	check(p[1][5] == 0.0 and p[2][5] == 0.0 and p[1][4][0] > 0.5 and p[1][4] == [p[1][4][0], p[1][4][0], p[1][4][0]],
		"C-850: the buildings stand on the ground, larger than their real cell size, scaled alike every way")
	var cottage := _offset(p[0], p[1]).rotated(deg_to_rad(-8.838))
	var coop := _offset(p[0], p[2]).rotated(deg_to_rad(-8.838))
	check(cottage.y < 0.0 and coop.y > 0.0, "the cottage (grid y 20.5) stays before the coop (80.5) along the grid")
	# Straight grids: +x is east, +y north; a grid turned 90° has +x north.
	var flat := {"origin": [550000.0, 4180000.0], "rotation": 0.0, "cell": 1.0, "box": [0.0, 0.0, 10.0, 30.0]}
	# Off the base (x 0–10, y 0–30) a building keeps its place.
	var q := Minis.parts({"tier": 1, "buildings": [["barn", 15.0, 15.0, 0], ["sheep_pen", 5.0, 35.0, 3]]}, flat)
	check(_near(_offset(q[0], q[1]), Vector2(10, 0)) and _near(_offset(q[0], q[2]), Vector2(0, 20)),
		"unturned grid: +x east, +y north")
	check(q[0][0] == "base_1" and q[0][3] == 270.0 and q[0][4] == [30.0 / 16.0, 10.0 / 16.0, 10.0 / 16.0],
		"a box longer north–south turns the base a quarter so its long side stays on the model's x")
	check(q[1][3] == 0.0 and q[2][3] == 90.0, "rotation 0 faces −y (south) as in the farm: yaw 0; 3 faces −x (west): 90° clockwise")
	var turned := flat.duplicate(); turned.rotation = 90.0
	var t := Minis.parts({"tier": 2, "buildings": [["barn", 15.0, 15.0, 0]]}, turned)
	check(_near(_offset(t[0], t[1]), Vector2(0, 10)) and t[0][0] == "base_2", "a grid turned 90° has +x north")
	check(Minis.parts({"tier": 1, "buildings": [["barn", 15.0, 15.0, 0]]}, flat, ["cottage"]).size() == 1,
		"a type off the map_mini list is not drawn")
	check(is_equal_approx(Minis.parts({"tier": 1, "buildings": [["cottage", 5.0, 15.0, 0]]}, flat, Minis.BUILDINGS, 0.5)[1][4][0], 0.5 * 10.0 / 2.78),
		"fill: a lone cottage takes that share of the base's short side")
	check(Minis.parts({"tier": 1, "buildings": []}, {}).is_empty() and Minis.parts({"tier": 1, "buildings": []}, flat).size() == 1,
		"no frame, nothing; a farm with no main building is an empty base")
	var huge := flat.duplicate(); huge.cell = 10.0; huge.box = [0.0, 0.0, 544.0, 544.0]
	check(Minis.parts({"tier": 1, "buildings": []}, huge).is_empty(), "a base beyond the native bounds is left out, not the whole batch")
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Minis.RULES)).map_mini
	check(Minis.new().types == shipped.types.filter(func(type): return type in Minis.BUILDINGS) and shipped.types.all(func(type): return type in Minis.BUILDINGS),
		"the map shows the server's map_mini types, each one a C-313 part")
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Minis.RULES)).buildings
	check(Minis.BUILDINGS.all(func(type): return Minis.FOOTPRINTS[type] == [int(rules[type].width), int(rules[type].depth)]),
		"each building's footprint is the farm's (dynamic_farm.json buildings)")
	for name in Minis.BASES + Minis.BUILDINGS:
		check(FileAccess.file_exists("res://assets/dynamic_farm/map_miniatures/%s.glb" % name), "C-313 part %s is in the repository" % name)

## A farm whose core is `cells` (Vector2i set) on a width × height grid, framed at a UTM origin, unturned, 0.5 m cells.
func _shaped(id: String, cells: Dictionary, width: int, height: int) -> Dictionary:
	var farm := Fixture.shaped_farm(id, cells, width, height)
	farm.source_transform = {"crs": "EPSG:32610", "rotation_deg": 0.0, "origin_m": [552185.5, 4183659.0]}
	farm.source_cell_m = 0.5
	return farm

func _all_core(rect: Array, cells: Dictionary) -> bool:
	for y in range(int(rect[1]), int(rect[3])):
		for x in range(int(rect[0]), int(rect[2])):
			if not cells.has(Vector2i(x, y)): return false
	return true

## The base rectangles parts() puts a mini's bases on, in cells.
func _bases(mini: Dictionary, frame: Dictionary) -> Array: return Minis.base_rects(frame, Minis.footprints(mini))
func _base(mini: Dictionary, frame: Dictionary) -> Array: return _bases(mini, frame)[0]

## C-355 (V-1211): irregular parcels. The base lies on the core's cells only, never on the road or the empty lot beside.
func _shapes() -> void:
	var fixture := Minis.frame(_farm("p-A", [552185.5, 4183659.0], 0.0), "p-A", Contract.DATASET)
	check(fixture.rects == [[4.0, 4.0, 44.0, 24.0]], "a rectangular core is its own one rectangle")
	# Nb097-like: a right triangle (x + y < 40); its box would cover the road along the long side.
	var triangle := {}
	for y in 40:
		for x in 40 - y: triangle[Vector2i(x, y)] = true
	var started := Time.get_ticks_usec()
	var tri := Minis.frame(_shaped("p-T", triangle, 40, 40), "p-T", Contract.DATASET)
	var spent := (Time.get_ticks_usec() - started) / 1000.0
	check(tri.box == [0.0, 0.0, 40.0, 40.0] and not tri.rects.is_empty() and tri.rects.all(func(r): return _all_core(r, triangle)),
		"a triangle's rectangles are all core cells (%d of them, %.1f ms)" % [tri.rects.size(), spent])
	var maximal: bool = tri.rects.all(func(r):
		return not _all_core([r[0] - 1, r[1], r[2], r[3]], triangle) and not _all_core([r[0], r[1] - 1, r[2], r[3]], triangle) \
			and not _all_core([r[0], r[1], r[2] + 1, r[3]], triangle) and not _all_core([r[0], r[1], r[2], r[3] + 1], triangle))
	check(maximal and tri.rects.size() == 40, "each one as large as it goes: one per step of the triangle's edge")
	var cells := _base({"tier": 2, "buildings": []}, tri)
	check(_all_core(cells, triangle) and (cells[2] - cells[0]) * (cells[3] - cells[1]) == 420.0,
		"with no building, the triangle's base is its largest rectangle (21 × 20 cells), not the 40 × 40 box: %s" % [cells])
	var tip := {"tier": 2, "buildings": [["cottage", 4.5, 31.5, 0]]}
	cells = _base(tip, tri)
	var corner := Minis.parts(tip, tri)
	var w: float = (cells[2] - cells[0]) * 0.5; var d: float = (cells[3] - cells[1]) * 0.5
	check(_all_core(cells, triangle) and cells[0] <= 3.0 and cells[3] >= 33.0 and corner[1][5] == 0.0
		and corner[0][4] == [maxf(w, d) / 16.0, minf(w, d) / 16.0, minf(w, d) / 16.0],
		"a cottage in the triangle's tip gets the rectangle that holds it, the base is sent that size, the cottage on the ground: %s" % [cells])
	# 1300 GRANT-like: a long arm on a wide bottom, and a separate block (p-0132028's core in r8 has two parts).
	var ell := Fixture.cells([[0, 0, 50, 30], [0, 30, 26, 60], [32, 70, 12, 20]])
	var l := Minis.frame(_shaped("p-L", ell, 50, 90), "p-L", Contract.DATASET)
	check(l.rects.all(func(r): return _all_core(r, ell)) and l.rects.size() == 3 and l.rects.has([0.0, 0.0, 26.0, 90.0])
		and l.rects.has([0.0, 0.0, 50.0, 30.0]) and l.rects.has([32.0, 70.0, 44.0, 90.0]), "an L and a block: the arm, the bottom and the block, never the 50 × 90 box")
	var two := {"tier": 3, "buildings": [["cottage", 40.5, 10.5, 0], ["coop", 10.5, 50.5, 0]]}
	var lp := Minis.parts(two, l)
	var bases := _bases(two, l)
	check(bases == [[0.0, 0.0, 50.0, 30.0], [0.0, 30.0, 26.0, 90.0]] and lp.size() == 4 and lp[0][0] == "base_3" and lp[1][0] == "base_3",
		"the cottage's rectangle wins over a larger one holding the coop; the coop gets a second base on the arm left over: %s" % [bases])
	var lf := Minis.fill(Minis.footprints(two), bases)
	check(lf[0][2] == 0 and lf[1][2] == 1 and Minis._inside(lf[0][0], bases[0]) and Minis._inside(lf[1][0], bases[1]) and lp[2][4][0] > 0.5 and lp[3][4][0] > 0.5,
		"each building fills its own base")
	var hanging := {"tier": 3, "buildings": [["cottage", 10.5, 10.5, 0], ["coop", 25.5, 50.5, 0]]}
	var hp := Minis.parts(hanging, l)
	check(_bases(hanging, l) == [[0.0, 0.0, 50.0, 30.0]] and hp.size() == 3 and is_zero_approx(hp[2][5]) and hp[2][4] == [0.5, 0.5, 0.5],
		"a coop hanging off the core's edge is on no base (the larger arm would cut through it): it stands on the ground at its true size")
	# V-3067, C-850#113: a building on no base but cut by one (the L's corner) stays clear of those filling that base.
	for layout in [[["cottage", 10.5, 10.5, 0], ["coop", 25.5, 29.5, 0], ["sheep_pen", 10.0, 60.0, 0]],
			[["cottage", 40.5, 10.5, 0], ["coop", 10.5, 29.5, 0]], [["cottage", 40.5, 10.5, 0], ["sheep_pen", 13.0, 30.0, 0], ["barn", 40.0, 22.0, 0]]]:
		var feet := Minis.footprints({"buildings": layout})
		var on := Minis.base_rects(l, feet)
		var got := Minis.fill(feet, on, Minis.FILL, 0.0, Minis.MAX_SCALE / 0.5)
		var clear := true
		for i in got.size():
			for j in range(i + 1, got.size()): if Minis._overlap(got[i][0], got[j][0]): clear = false
		check(clear and got.any(func(g): return g[2] < 0 and g[1] == 1.0) and got.all(func(g): return g[2] < 0 or (Minis._inside(g[0], on[g[2]]) and g[1] >= 1.0))
			and got.any(func(g): return g[2] >= 0 and g[1] > 2.0),
			"one on no base at the L's corner: the rest still fill their base and none covers it (scales %s)" % [got.map(func(g): return snappedf(g[1], 0.01))])
	# p-0132028 (1300 GRANT, r8) in short: the long arm holds three buildings but cuts the coop on the bottom; the bottom
	# holds the cottage and the coop whole, the arm left over takes the barn and the sheep pen.
	var yard := {"tier": 3, "buildings": [["cottage", 20.5, 10.5, 0], ["coop", 25.5, 20.5, 0], ["barn", 10.0, 50.5, 1], ["sheep_pen", 12.0, 80.0, 2]]}
	var yp := Minis.parts(yard, l)
	check(_bases(yard, l) == [[0.0, 0.0, 50.0, 30.0], [0.0, 30.0, 26.0, 90.0]] and yp.size() == 6
		and Minis.fill(Minis.footprints(yard), _bases(yard, l)).all(func(f): return f[2] >= 0),
		"every building of a yard spread over an L stands on a base: %s" % [_bases(yard, l)])
	cells = _base({"tier": 3, "buildings": [["cottage", 38.5, 80.5, 0]]}, l)
	check(cells == [32.0, 70.0, 44.0, 90.0], "a cottage on the separate block: the base is that block: %s" % [cells])
	check(_base({"tier": 3, "buildings": []}, l) == [0.0, 0.0, 26.0, 90.0], "no building: the largest, the arm")
	# The largest 8192-cell farm (the generator's cap) is read once per parcel.
	var full := Fixture.cells([[0, 0, 128, 64]], [[10, 10, 20, 20], [60, 30, 10, 30]])
	started = Time.get_ticks_usec()
	var many := Minis.frame(_shaped("p-F", full, 128, 64), "p-F", Contract.DATASET)
	spent = (Time.get_ticks_usec() - started) / 1000.0
	check(many.rects.all(func(r): return _all_core(r, full)) and spent < 500.0, "a 128 × 64 grid's rectangles in %.1f ms (%d)" % [spent, many.rects.size()])

## C-850 (owner C-850#55 “建筑在地图上撑满地块”, C-850#63, #64): the buildings on a base share it out in their farm order and
## fill their shares; nothing leaves the base, covers another or (looking north at the steepest tilt) hides one behind it.
## The four groups the card asks for: a long strip, a square, a wide flat parcel, and a 1 : 3 parcel with one house.
const GROUPS := {
	"long": [[0.0, 0.0, 20.0, 60.0], [["cottage", 10.5, 5.5, 0], ["coop", 9.5, 20.5, 0], ["barn", 10.0, 36.5, 1], ["sheep_pen", 10.0, 52.0, 0]]],
	"square": [[0.0, 0.0, 40.0, 40.0], [["cottage", 8.5, 8.5, 0], ["coop", 28.5, 8.5, 0], ["barn", 12.5, 30.0, 0], ["sheep_pen", 30.0, 30.0, 0]]],
	"wide": [[0.0, 0.0, 60.0, 20.0], [["cottage", 6.5, 10.5, 0], ["barn", 28.0, 10.5, 1], ["sheep_pen", 50.0, 10.0, 0]]],
	"single": [[0.0, 0.0, 20.0, 60.0], [["cottage", 10.5, 30.5, 0]]],
}

func _filling() -> void:
	var tilt := tan(deg_to_rad(Minis.VIEW_PITCH))
	for name in GROUPS:
		var base: Array = GROUPS[name][0]
		var feet := Minis.footprints({"buildings": GROUPS[name][1]})
		var started := Time.get_ticks_usec()
		var got := Minis.fill(feet, [base])
		var spent := (Time.get_ticks_usec() - started) / 1000.0
		var boxes: Array = got.map(func(g): return g[0])
		var clear := true
		for i in boxes.size():
			for j in range(i + 1, boxes.size()): if Minis._overlap(boxes[i], boxes[j]): clear = false
		var area := 0.0
		for b in boxes: area += (b[2] - b[0]) * (b[3] - b[1])
		var cover: float = area / ((base[2] - base[0]) * (base[3] - base[1]))
		var long := 1 if base[3] - base[1] > base[2] - base[0] else 0
		var ordered := true
		for i in range(1, feet.size()):
			var before: float = (feet[i - 1][1][long] + feet[i - 1][1][long + 2]) * 0.5
			var here: float = (feet[i][1][long] + feet[i][1][long + 2]) * 0.5
			if (before < here) != ((boxes[i - 1][long] + boxes[i - 1][long + 2]) < (boxes[i][long] + boxes[i][long + 2])): ordered = false
		var heights: Array = range(got.size()).map(func(i): return Minis.BOUNDS[feet[i][0]][2] * got[i][1])
		check(got.all(func(g): return g[2] == 0 and Minis._inside(g[0], base)) and clear and ordered
			and Minis.hiding(boxes, heights, 0.0, tilt).is_empty() and spent < 50.0,
			"%s: every building on the base, none over another, in the farm's order, none hidden at %d°, %.1f ms" % [name, Minis.VIEW_PITCH, spent])
		match name:
			"long", "square": check(cover > 0.3 and got.all(func(g): return g[1] > 1.5) and range(got.size()).all(func(i): return got[i][3] == feet[i][2]),
				"%s: they fill it, each turned as in the farm (%.0f %% of the base under a building, scales %s)" % [name, cover * 100.0, got.map(func(g): return snappedf(g[1], 0.01))])
			"wide":
				var barn: Array = got[1][0]
				check(got[1][3] % 2 == 0 and barn[2] - barn[0] > barn[3] - barn[1] and cover > 0.3,
					"wide: the barn turns a quarter so its wide roof lies along the long side (%.0f %% covered)" % (cover * 100.0))
			"single":
				var house: Array = got[0][0]
				var s := Minis.FILL * 20.0 / 2.78
				check(is_equal_approx(got[0][1], s) and is_equal_approx(house[0] + house[2], 20.0) and is_equal_approx(house[1] + house[3], 60.0)
					and house[1] > 15.0 and house[3] < 45.0 and got[0][3] == 0,
					"1:3 alone: the house takes %d %% of the short side, in the middle, both ends open, never stretched (%.2f)" % [int(Minis.FILL * 100), s])
	# Hiding (C-850#63): looking north at 70°, a tall house right in front of a low one hides it; set apart it does not.
	var hide := Minis.hiding([[0.0, 0.0, 10.0, 10.0], [0.0, 10.0, 10.0, 14.0]], [12.0, 3.0], 0.0, tilt)
	check(hide == [0, 1] and Minis.hiding([[0.0, 0.0, 10.0, 10.0], [0.0, 40.0, 10.0, 44.0]], [12.0, 3.0], 0.0, tilt).is_empty()
		and Minis.hiding([[0.0, 0.0, 10.0, 10.0], [8.0, 10.0, 18.0, 14.0]], [12.0, 3.0], 0.0, tilt).is_empty(),
		"a house hides a low one right behind it, not one well behind or one mostly beside it")
	check(Minis.hiding([[0.0, 0.0, 10.0, 10.0], [10.0, 0.0, 14.0, 10.0]], [12.0, 3.0], 90.0, tilt) == [0, 1]
		and Minis.hiding([[0.0, 0.0, 10.0, 10.0], [0.0, 10.0, 10.0, 14.0]], [12.0, 3.0], 90.0, tilt).is_empty(),
		"on a grid turned 90° (+x north) behind is along x")
	# A tall cottage right in front of a low barn (rooms as fill() lays them): the cottage moves to the south of its room,
	# the barn to the north of its own, then the cottage stands smaller until the barn shows.
	var placed := [{"i": 0, "room": [0.0, 0.0, 10.0, 10.0], "size": [2.78, 2.8], "height": 2.713, "scale": 3.4, "shift": 0},
		{"i": 1, "room": [0.0, 10.0, 10.0, 14.0], "size": [10.94, 5.92], "height": 3.02, "scale": 0.6, "shift": 0}]
	check(not Minis.hiding(placed.map(func(p): return Minis._box(p, 0.0)), [2.713 * 3.4, 3.02 * 0.6], 0.0, tilt).is_empty(), "laid as is, the barn is hidden")
	Minis._unhide(placed, 0.0)
	var front: Array = Minis._box(placed[0], 0.0)
	check(placed[0].shift == -1 and placed[1].shift == 1 and front[1] == 0.0 and placed[0].scale < 2.0 and placed[0].scale > 1.6
		and Minis.hiding([front, Minis._box(placed[1], 0.0)], [2.713 * placed[0].scale, 3.02 * 0.6], 0.0, tilt).is_empty(),
		"the cottage moves south, the barn north, the cottage stands %.2f times instead of 3.4 and the barn shows" % placed[0].scale)
	var many := Minis.footprints({"buildings": range(8).map(func(i): return ["cottage", 5.5, 4.5 + i * 8.0, 0])})
	var lined := Minis.fill(many, [[0.0, 0.0, 12.0, 80.0]])
	var apart := true
	for i in range(1, lined.size()): if lined[i][0][1] < lined[i - 1][0][3] - Minis.EPS: apart = false
	check(lined.all(func(g): return Minis._inside(g[0], [0.0, 0.0, 12.0, 80.0])) and apart, "past %d buildings they stand in a row along the long side" % Minis.MAX_FILLED)
	var crowd := [["cottage", 2.5, 2.5, 0], ["coop", 9.5, 3.5, 0], ["sheep_pen", 3.0, 9.0, 0], ["barn", 11.5, 9.0, 0], ["cottage", 2.5, 14.5, 0]]
	# C-850#114: a full yard on a small base. None stands under its true size; one that would keeps its farm place.
	var crowded := Minis.footprints({"buildings": crowd})
	var packed := Minis.fill(crowded, [[0.0, 0.0, 18.0, 16.0]])
	var spread := true
	for i in packed.size():
		for j in range(i + 1, packed.size()): if Minis._overlap(packed[i][0], packed[j][0]): spread = false
	var kept: Array = range(packed.size()).filter(func(i): return packed[i][0] == crowded[i][1] and packed[i][1] == 1.0)
	check(spread and not kept.is_empty() and packed.all(func(g): return g[2] == 0 and g[1] >= Minis.MIN_SCALE and Minis._inside(g[0], [0.0, 0.0, 18.0, 16.0])),
		"a full yard on a small base: none under its true size, %d kept in place, none over another (scales %s)" % [kept.size(), packed.map(func(g): return snappedf(g[1], 0.01))])
	var off := Minis.fill(Minis.footprints({"buildings": [["cottage", 70.5, 10.5, 1]]}), [[0.0, 0.0, 60.0, 40.0]])
	check(off[0] == [[69.0, 9.0, 72.0, 12.0], 1.0, -1, 1], "one on no base keeps its place, turn and true size")
	var capped := Minis.fill(Minis.footprints({"buildings": [["cottage", 10.5, 10.5, 0]]}), [[0.0, 0.0, 60.0, 60.0]], Minis.FILL, 0.0, 4.0)
	check(capped[0][1] == 4.0, "no larger than native's bound")
	# The bounds fill() uses are the GLB files' own (as ParcelMiniaturePickTest checks for the native pick).
	for name in Minis.BUILDINGS:
		var glb := FileAccess.get_file_as_bytes("res://assets/dynamic_farm/map_miniatures/%s.glb" % name)
		var json: Dictionary = JSON.parse_string(glb.slice(20, 20 + glb.decode_u32(12)).get_string_from_utf8())
		var lo := Vector3.INF; var hi := -Vector3.INF
		for mesh in json.meshes:
			for prim in mesh.primitives:
				var a: Dictionary = json.accessors[int(prim.attributes.POSITION)]
				lo = lo.min(Vector3(a["min"][0], a["min"][1], a["min"][2])); hi = hi.max(Vector3(a["max"][0], a["max"][1], a["max"][2]))
		var want := [maxf(-lo.x, hi.x), maxf(-lo.z, hi.z), hi.y]
		var b: Array = Minis.BOUNDS[name]
		check(json.nodes.all(func(n): return not (n.has("matrix") or n.has("translation") or n.has("rotation") or n.has("scale")))
			and range(3).all(func(k): return absf(want[k] - b[k]) < 0.01) and absf(lo.y) < 0.01,
			"%s: BOUNDS %s are the GLB's own %s" % [name, b, want.map(func(v): return snappedf(v, 0.001))])

## C-854 (V-3021, C-850#35): Godot imports each part's first surface with vertex_color_use_as_albedo off, so C-850
## puts a surface with all-white COLOR_0 first. A re-export that changes the surface order would lose its colour
## silently: every imported surface carries COLOR_0, and every one whose material ignores it carries only white.
func _vertex_colours() -> void:
	for name in Minis.BASES + Minis.BUILDINGS:
		var path := "res://assets/dynamic_farm/map_miniatures/%s.glb" % name
		var scene := load(path) as PackedScene
		var node := scene.instantiate() if scene != null else null
		var surfaces := 0; var plain := 0; var missing: Array = []; var tinted: Array = []
		var meshes: Array = node.find_children("*", "MeshInstance3D", true, false) if node != null else []
		if node is MeshInstance3D: meshes.push_front(node)
		for instance: MeshInstance3D in meshes:
			var mesh := instance.mesh
			if mesh == null: continue
			for s in mesh.get_surface_count():
				surfaces += 1
				var label := "%s#%d" % [instance.name, s]
				var arrays := mesh.surface_get_arrays(s)
				var colours = arrays[Mesh.ARRAY_COLOR]
				var count: int = (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
				if not (colours is PackedColorArray) or (colours as PackedColorArray).size() != count or count == 0:
					missing.append(label); continue
				var material := instance.get_active_material(s) as BaseMaterial3D
				if material != null and material.vertex_color_use_as_albedo: continue
				plain += 1
				var off: Array = Array(colours).filter(func(c: Color) -> bool: return not c.is_equal_approx(Color.WHITE))
				if not off.is_empty(): tinted.append("%s (%d of %d, e.g. %s)" % [label, off.size(), count, off[0]])
		check(surfaces > 0 and missing.is_empty() and tinted.is_empty(),
			"%s: all %d surfaces have COLOR_0, the %d not using it as albedo are pure white (missing %s, tinted %s)"
			% [name, surfaces, plain, missing, tinted])
		if node != null: node.free()

func _controller() -> void:
	var native := Native.new()
	var api := Api.new(); root.add_child(api)
	var selector := Selector.new(); root.add_child(selector)
	var m := Minis.new(); m.api = api; m.bridge = native; m.selector = selector; root.add_child(m)
	m.configure({"miniatures": {"max_parts": 7, "fill": 0.8}})
	check(m.max_parts == 7, "config.json miniatures.max_parts sets the limit")
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://modules/dynamic_farm/map/config.json")).miniatures
	var plain := Minis.new()
	check(plain.fill_share == Minis.FILL and float(shipped.fill) == Minis.FILL and m.fill_share == 0.8,
		"fill defaults to %s, as shipped in config.json" % Minis.FILL)
	plain.free()
	var big := Minis.new(); big.configure({"miniatures": {"fill": 3}})
	var small := Minis.new(); small.configure({"miniatures": {"fill": 0.1}})
	check(big.fill_share == Minis.FILL_LIMITS[1] and small.fill_share == Minis.FILL_LIMITS[0], "fill stays within %s" % [Minis.FILL_LIMITS])
	big.free(); small.free()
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
