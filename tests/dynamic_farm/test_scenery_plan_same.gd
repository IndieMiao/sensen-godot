extends SceneTree
## C-337: Scenery.plan was made faster without changing what it lays out.
## 1. Every fixture parcel (r4, r8, yard), each with its own seed and three more seeds,
##    plans exactly what the code before C-337 planned (GOLDEN: whole layout of both layers,
##    role counts, summary and the walker's reservations, hashed after Shade.enforce_budget).
## 2. The rewritten pieces give the old answers on random cases: Walk's connectivity check
##    against one flood, CoreObstacles' local check against flooding the whole parcel, and
##    Proxy.touches against gap().
## `-- --print` prints the fingerprints instead (how GOLDEN was made, from cb390110).
## C-362: the fingerprint writes floats to 3 decimals. Basis(Vector3.UP, yaw) turns each prop
## with float sinf/cosf, whose last bit differs between macOS's libm and glibc, so exact digits
## differed on macOS (arm64 and x86_64 alike) although every placement was the same.
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const CoreObstacles = preload("res://modules/dynamic_farm/farm_core_obstacles.gd")
const Proxy = preload("res://modules/dynamic_farm/farm_prop_proxy.gd")
const FIXTURES := ["r4/p-3139010.json", "r4/p-3139019.json", "r4/p-4591A011-star.json", "r4/p-5402049.json",
	"r8/p-0078042.json", "r8/p-0147008.json", "yard/p-0178001.json"]
const SEEDS := 4
## Fingerprints from the code before C-337 (cb390110), "<fixture>#<seed>": sha256
## (C-362: printed again there with the rounded fingerprint).
const GOLDEN := {
	"r4/p-3139010.json#0": "bdb7c9d25659b0521b1b51d0d06fcadd0798e95e0fa887135fc8eb5b6c826de7",
	"r4/p-3139010.json#1": "cd7b044a3b22249f84dd3531948dd7a0f86b34bfe418160eaf2ad199aa32b189",
	"r4/p-3139010.json#2": "333207385feb222fed9d55cff77ea240ebbf30853bc72581cfe8c184ab97fa66",
	"r4/p-3139010.json#3": "26e6d562d4fea518cd7323b5a9cf5021ac3df86c125586674f2e3a49cb9dac22",
	"r4/p-3139019.json#0": "5840409adf2a3f1b63bb3e7511eeaa550f682e8344feb7c5ff37f3b4dc22eefd",
	"r4/p-3139019.json#1": "698c6adc035ff6bd7b46306f0040b8dc5abd8bd784cd7c60641240ea692ddf71",
	"r4/p-3139019.json#2": "9657fdddf62e546aeae7015710f2bfacfd32e6b123b031a7027fccc9bf3eefa2",
	"r4/p-3139019.json#3": "0019b9e246057d321a8e3ebe7fd7d08dd19a3dd925c60b918cbbc26892df90a8",
	"r4/p-4591A011-star.json#0": "e226a5f0c4f8a98039ee5590b0efb034111e2f5980b98f666fb92f612b54781b",
	"r4/p-4591A011-star.json#1": "a9288011dc824b1d1daced1217e255b2775b46cef07d775b046b7a56f06f7913",
	"r4/p-4591A011-star.json#2": "c00ade6bafdace169e2002cae48cf5c66cc2276cdb142ae782b489ceb28dd697",
	"r4/p-4591A011-star.json#3": "68f59970eb0820953b20fb288f6b3776944c3b171029fa52616e024a47879845",
	"r4/p-5402049.json#0": "b81b74ea4aee9f2e7d7aa313d78af1f65c8208f82e66a33bcda4ef6f7f3ef5e8",
	"r4/p-5402049.json#1": "c2df6f84b8edcfc8f12ebc2c47f81396bd26326af2d5eb3ace412388ad28ad72",
	"r4/p-5402049.json#2": "9eb23d6e248549ed5cca025de6d0a3ab675828cef5774705d371a51d7befd5ee",
	"r4/p-5402049.json#3": "eeb8a4fd0dd739b19bec3e563f0f241ff938613d7f91583f7bb0085bcaef41b4",
	"r8/p-0078042.json#0": "b569290bb9b38a90495cda89139ca69420709facfef533af27a6808cb3bfaa15",
	"r8/p-0078042.json#1": "222424af5a944a5a7363df62b192600763cd10d707a549cf90801ad591dd88c6",
	"r8/p-0078042.json#2": "351c01e1fbd3e60fce4243aaa4556773c2d962facfe2626157a8abf05eabec1b",
	"r8/p-0078042.json#3": "9b326e85287f37116a03dbf045d6eec346022fb800b3f75101cadb926abe426e",
	"r8/p-0147008.json#0": "2d137c8c3e8ab7d9b11b53eb5b307a7f4ebe287840822eaa4c57c31c1966fdd2",
	"r8/p-0147008.json#1": "768c6812ee96f5f66f9cd0d591d70525352e2afe9baefc5d69480d7f62040956",
	"r8/p-0147008.json#2": "f25fccd32fbd33e1567739df798c8962214538504c47de9343bd488dec9f1de2",
	"r8/p-0147008.json#3": "5d56efdf8df2533ae413af9cc9b676c1989ce9866d6a32aad11d35b0593cb537",
	"yard/p-0178001.json#0": "1e2098b1723e7e95ef927a361c5d4b5ba85795558c7e51ab6e38fe5fa465b6f5",
	"yard/p-0178001.json#1": "35b5363591a7366733b7cbe0814d2db69bdc234fe807d7d0e9fc21c1f47ad56d",
	"yard/p-0178001.json#2": "f43440fd16731df4a7718d6303f8d9b915e18eb1d80076c40937757388ee0c41",
	"yard/p-0178001.json#3": "c3c87b4ef9117b98bf3bf965d9d5dbc7c6d785d8ba9f8138c78a06a70dc32876",
}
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
	var printing := OS.get_cmdline_user_args().has("--print")
	var parcels := []
	for name: String in FIXTURES:
		var data = Data.decode(JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/" + name)))
		_check(data.ok, "decode " + name)
		if data.ok: parcels.append([name, data])
	for entry: Array in parcels:
		for variant in SEEDS:
			var data := _variant(entry[1], variant)
			var walk := Walk.new(data)
			var planned := Scenery.plan(data, walk)
			_check(planned.ok, "plan %s#%d" % [entry[0], variant])
			if not planned.ok: continue
			Shade.enforce_budget(planned, data, walk)
			var key := "%s#%d" % [entry[0], variant]
			var print_line := _fingerprint(planned, walk)
			if printing: print("\t\"%s\": \"%s\"," % [key, print_line])
			else: _check(GOLDEN.get(key, "") == print_line, "same layout as before C-337: " + key)
	if printing:
		quit(0)
		return
	for entry: Array in parcels:
		_connectivity(entry[1])
		_core_check(entry[1])
	_touches()
	print("SCENERY_PLAN_SAME_TESTS parcels=%d seeds=%d checks=%d failures=%d" % [parcels.size(), SEEDS, checks, failures])
	quit(1 if failures else 0)

## Seed 0 is the parcel itself; others change the seeds both layers draw from.
func _variant(base: Dictionary, variant: int) -> Dictionary:
	var data := base.duplicate()
	if variant > 0:
		data.seed_hex = ("%s|c337|%d" % [base.seed_hex, variant]).sha256_text()
		data.block_id = "%s|c337|%d" % [base.block_id, variant]
	return data

## Both layers item by item, role counts, summary, and the walker's reserved cells.
## The layers' layout_sha256 are left out: they hash the same items' exact digits.
func _fingerprint(planned: Dictionary, walk: RefCounted) -> String:
	var lines := PackedStringArray()
	for layer: Array in [planned.layout, planned.core_obstacles.layout]:
		for item: Dictionary in layer:
			lines.append(var_to_str(_rounded(item)))
	for part in [planned.roles, planned.core_obstacles.roles, planned.outer]:
		lines.append(var_to_str(part))
	lines.append(str(planned.eligible_cells, " ", planned.get("shadow_budget_rejected")))
	var reserved: Array = walk.reserved.keys()
	reserved.sort()
	lines.append(var_to_str(reserved))
	return "\n".join(lines).sha256_text()

## The item with its transform and box written to 3 decimals.
static func _rounded(item: Dictionary) -> Dictionary:
	var out := item.duplicate()
	var t: Transform3D = item.transform
	out.transform = _decimals([t.basis.x, t.basis.y, t.basis.z, t.origin])
	if item.has("box"):
		var box: AABB = item.box
		out.box = _decimals([box.position, box.size])
	return out

static func _decimals(vectors: Array) -> String:
	var parts := PackedStringArray()
	for v: Vector3 in vectors:
		for axis in 3:
			var text := "%.3f" % v[axis]
			parts.append("0.000" if text == "-0.000" else text)
	return ",".join(parts)

## Walk.try_box's connectivity check (several floods that join) against one flood from
## the first neighbour, the check before C-337, on random solid boxes over the parcel.
func _connectivity(data: Dictionary) -> void:
	var walk := Walk.new(data)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(data.block_id)
	var cells: Array = data.by_cell.keys()
	var differ := 0
	var kept := 0
	var refused := 0
	for i in 300:
		var at: Vector2i = cells[rng.randi() % cells.size()]
		var size := Vector2i(rng.randi_range(1, 4), rng.randi_range(1, 4))
		var added: Array[Vector2i] = []
		for y in size.y:
			for x in size.x:
				var cell := at + Vector2i(x, y)
				if walk.clear_cell(cell): added.append(cell)
		if added.is_empty(): continue
		for cell in added: walk.reserved[cell] = true
		var slow := _one_flood(walk, added)
		if walk._still_connected(added) != slow:
			differ += 1
			push_error("connectivity differs at %s size %s" % [at, size])
		# The mask grows while every clear cell stays joined, as the planner's does.
		if slow and walk.connected(): kept += 1
		else:
			refused += 1
			for cell in added: walk.reserved.erase(cell)
	_check(kept > 0 and refused > 0, "connectivity cases on %s include both answers (%d kept, %d refused)" % [data.block_id, kept, refused])
	_check(differ == 0, "connectivity same as one flood on " + data.block_id)

func _one_flood(walk: RefCounted, added: Array[Vector2i]) -> bool:
	if not walk.clear_cell(walk.data.spawn) or not walk.clear_cell(walk.data.entry): return false
	var targets := {}
	for cell in added:
		for offset in Walk.NEIGHBORS:
			if walk.clear_cell(cell + offset): targets[cell + offset] = true
	if targets.size() <= 1: return true
	var start: Vector2i = targets.keys()[0]
	var queue: Array[Vector2i] = [start]
	var seen := {start: true}
	var found := 1
	var index := 0
	while index < queue.size():
		var at := queue[index]
		index += 1
		for offset in Walk.NEIGHBORS:
			var next: Vector2i = at + offset
			if walk.clear_cell(next) and not seen.has(next):
				seen[next] = true
				queue.append(next)
				if targets.has(next):
					found += 1
					if found == targets.size(): return true
	return false

## CoreObstacles._keeps_open (whole flood once, then local) against flooding the whole
## parcel every time, on random 1x1 and 2x2 core blocks while blockers accumulate.
func _core_check(data: Dictionary) -> void:
	var walk := Walk.new(data)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(data.block_id) + 7
	var core: Array[Vector2i] = []
	for cell: Dictionary in data.cells:
		if cell.zone == "core": core.append(Vector2i(cell.x, cell.y))
	var blocking := {}
	var graph := {}
	var same := true
	var accepted := 0
	var tried := 0
	for i in 400:
		var at := core[rng.randi() % core.size()]
		var size := 1 if rng.randf() < 0.6 else 2
		var cells: Array[Vector2i] = []
		for y in size:
			for x in size: cells.append(at + Vector2i(x, y))
		if cells.has(data.spawn) or cells.any(func(c: Vector2i): return blocking.has(c) or not walk.clear_cell(c)): continue
		tried += 1
		var before := blocking.duplicate()
		var fast := CoreObstacles._keeps_open(cells, data, walk, blocking, graph)
		if blocking != before: same = false
		var ring_open := true
		for cell in CoreObstacles._ring(cells):
			if not walk.clear_cell(cell) or blocking.has(cell): ring_open = false
		var slow := ring_open and CoreObstacles._floods_all(cells, data, walk, blocking)
		if fast != slow:
			same = false
			push_error("core check differs at %s size %d" % [at, size])
		if slow:
			accepted += 1
			for cell in cells: blocking[cell] = true
	_check(same and tried > 0, "core check same as a whole-parcel flood, blockers left as they were, on %s (%d tried, %d accepted)" % [data.block_id, tried, accepted])

## Proxy.touches (cached inverse, no pair array) against gap() < radius, all three shapes.
func _touches() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 337
	var profiles := [
		{"shape":"cylinder", "solid":true, "center_xz_m":[0.1, -0.05], "radius_m":0.35, "height_m":2.0},
		{"shape":"capsule", "solid":true, "center_xz_m":[0.0, 0.2], "radius_m":0.2, "length_m":1.4, "yaw_degrees":30},
		{"shape":"box", "solid":true, "center_xz_m":[-0.2, 0.0], "size_xz_m":[0.9, 0.5], "height_m":0.6, "yaw_degrees":-15}]
	var same := true
	for profile: Dictionary in profiles:
		for i in 40:
			var model := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.2)),
				Vector3(rng.randf_range(-20, 20), 0, rng.randf_range(-20, 20)))
			var proxy := Proxy.new(profile, model, 0.9)
			for j in 50:
				var p := model.origin + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
				if proxy.touches(p, Walk.BODY_RADIUS) != (proxy.gap(p) < Walk.BODY_RADIUS): same = false
	_check(same, "Proxy.touches same as gap() < radius")
