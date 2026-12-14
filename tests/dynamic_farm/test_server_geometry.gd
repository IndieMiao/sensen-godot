extends SceneTree
## C-37: the server now checks building, tilling and outer gathering against its own copy of the parcel geometry
## (server/src/parcels/geometry.ts). fixtures/geometry_cases.json is what the server computes for the pinned r8 farms
## (server/tools/gen_geometry_cases.ts; server/test/parcels/geometry.test.ts holds the server to it). This holds the
## client to the same table, so a normal client is never refused:
##   - core cells: Data.decode's core zone;
##   - protected path: ParcelSpace.protected_path (tilling and building keep off it, C-34/Q-44);
##   - every gatherable outer object (ParcelGather.objects) stands on a cell the server takes as outer (extension, off
##     the walking reserve);
##   - the farthest a gather is sent from (GATHER_REACH_M past the object's bounds) is within economy.gather.reach_m of
##     the object's cell centre, and the position the key sends (`at`) is the player's grid position;
##   - C-354: the yard's own props FarmCoreObstacles.plan lays out (as ParcelRegrow.map_of sends them) are, prop for
##     prop and in the same order, the ones the server lays out itself (server/src/parcels/yard.ts), so the server's
##     yard refuses building, tilling and clearing exactly where the client does. The server does not lay out the outer
##     groves first; that is the same because the cells they take (walk.reserved) are never beside a core cell, where a
##     prop's ring could reach them (C-354#36; server/test/parcels/yard.test.ts covers the ring-around-a-hole case).
##   - SEN-C-793: the land's rectangles (ParcelLand.zone_of) for every number of steps bought are the server's
##     (farm.ts landZoneOf), so tilling and building are refused outside the land where the server refuses them.
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const Gather = preload("res://modules/dynamic_farm/parcel_gather.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Regrow = preload("res://modules/dynamic_farm/parcel_regrow.gd")
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const CASES := "res://tests/dynamic_farm/fixtures/geometry_cases.json"
const FIXTURES := "res://tests/dynamic_farm/fixtures/"
const RULES := "res://assets/farm/data/dynamic_farm.json"
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	var cases: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(RULES))
	var reach := float(rules.economy.gather.get("reach_m", 0.0))
	_check(reach > 0.0 and is_equal_approx(reach, float(cases.reach_m)), "the table was written with the rules' reach_m (%s)" % reach)
	# Loaded, not preloaded: the scene script pulls in the farming UI.
	var key_reach := float(load("res://scenes/dynamic_farm/parcel_farming.gd").get_script_constant_map().get("GATHER_REACH_M", -1.0))
	_check(key_reach > 0.0, "the key's gather reach is known (%s m)" % key_reach)
	var worst := 0.0
	var objects := 0
	var props := 0
	var grove_cells := 0
	var lands := 0
	for file: String in cases.farms:
		var want: Dictionary = cases.farms[file]
		var data := Data.decode(JSON.parse_string(FileAccess.get_file_as_string(FIXTURES + file)))
		_check(data.ok and data.block_id == want.block_id, "%s decodes" % file)
		if not data.ok: continue
		var core := {}
		for cell: Dictionary in data.cells:
			if cell.zone == "core": core[Vector2i(cell.x, cell.y)] = true
		_check(_same(core, _cells(want.core)), "%s: the same core cells" % file)
		_check(_same(Space.protected_path(data), _cells(want.path)), "%s: the same protected path" % file)
		var outer := _cells(want.outer)
		var walk := Walk.new(data)
		var plan := Scenery.plan(data, walk)
		_check(plan.ok, "%s: scenery plans" % file)
		if not plan.ok: continue
		var yard := Regrow.map_of(data, Space.protected_path(data), plan.core_obstacles.layout)
		_check(_rows_equal(yard.core, want.core) and _rows_equal(yard.keep, want.path), "%s: the yard map's core and path are the table's" % file)
		_check(_rows_equal(yard.props, want.yard), "%s: the same yard props as the server lays out (%d of %d)" % [file, yard.props.size(), want.yard.size()])
		props += yard.props.size()
		var land: Dictionary = ParcelFarm.rules().land
		var path := Space.protected_path(data)
		var zones := []
		for steps in (land.steps as Array).size() + 1:
			zones.append(Land.zone_of(land, data, path, {"land_steps": steps}).map(func(r: Rect2i): return [r.position.x, r.position.y, r.end.x, r.end.y]))
		var shipped: Array = (want.land as Array).map(func(z: Array): return z.map(func(r: Array): return r.map(func(n): return int(n))))
		_check(zones == shipped, "%s: the land's rectangles are the server's for 0–%d steps" % [file, zones.size() - 1])
		lands += zones.size()
		var beside := 0
		for cell: Vector2i in walk.reserved:
			grove_cells += 1
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var n := cell + Vector2i(dx, dy)
					if core.has(n): beside += 1
		_check(beside == 0, "%s: no grove cell is beside the core (%d)" % [file, beside])
		Shade.enforce_budget(plan, data, walk)
		var found: Array = Gather.objects(plan.layout, walk, data.block_id, Gather.rules(), plan.recipe.outer_groves.version)
		_check(not found.is_empty(), "%s has gatherable objects" % file)
		var off := 0
		for o: Dictionary in found:
			objects += 1
			if not outer.has(o.cell): off += 1
			var c: Vector3 = walk.point(o.cell)
			var box: AABB = o.box
			for corner: Vector2 in [Vector2(box.position.x, box.position.z), Vector2(box.end.x, box.position.z),
					Vector2(box.position.x, box.end.z), Vector2(box.end.x, box.end.z)]:
				worst = maxf(worst, corner.distance_to(Vector2(c.x, c.z)) + key_reach)
		_check(off == 0, "%s: every gatherable stands on a server outer cell (%d off)" % [file, off])
		# The position sent with a gather: the grid cell the walker's cell_at gives, to the centimetre.
		var p := walk.point(data.spawn) + Vector3(0.13, 0, -0.27)
		var at: Vector2 = walk.grid_at(p)
		_check(Vector2i(floori(at.x), floori(at.y)) == walk.cell_at(p), "%s: grid_at floors to cell_at" % file)
	_check(objects > 0 and worst <= reach, "a gather is never sent from farther than reach_m (%.2f of %.2f m)" % [worst, reach])
	_check(props > 0, "the farms have yard props (%d)" % props)
	_check(grove_cells > 0, "the groves took cells to check (%d)" % grove_cells)
	_check(lands == (cases.farms as Dictionary).size() * 8, "every farm's land checked for 0–7 steps (%d)" % lands)
	print("SERVER_GEOMETRY objects=%d props=%d worst_m=%.2f checks=%d failures=%d" % [objects, props, worst, checks, failures])
	quit(1 if failures else 0)

## Runs [y, x, n] as {Vector2i: true}.
func _cells(runs: Array) -> Dictionary:
	var out := {}
	for run: Array in runs:
		for i in int(run[2]): out[Vector2i(int(run[1]) + i, int(run[0]))] = true
	return out

## Rows of whole numbers and names, equal item for item (the table's numbers read back as floats).
func _rows_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size(): return false
	for i in a.size():
		var x: Array = a[i]
		var y: Array = b[i]
		if x.size() != y.size(): return false
		for j in x.size():
			if typeof(x[j]) == TYPE_STRING or typeof(y[j]) == TYPE_STRING:
				if str(x[j]) != str(y[j]): return false
			elif int(x[j]) != int(y[j]): return false
	return true

func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size(): return false
	for k in a:
		if not b.has(k): return false
	return true
