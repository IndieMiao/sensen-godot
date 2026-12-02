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
##     the object's cell centre, and the position the key sends (`at`) is the player's grid position.
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const Gather = preload("res://modules/dynamic_farm/parcel_gather.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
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
	print("SERVER_GEOMETRY objects=%d worst_m=%.2f checks=%d failures=%d" % [objects, worst, checks, failures])
	quit(1 if failures else 0)

## Runs [y, x, n] as {Vector2i: true}.
func _cells(runs: Array) -> Dictionary:
	var out := {}
	for run: Array in runs:
		for i in int(run[2]): out[Vector2i(int(run[1]) + i, int(run[0]))] = true
	return out

func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size(): return false
	for k in a:
		if not b.has(k): return false
	return true
