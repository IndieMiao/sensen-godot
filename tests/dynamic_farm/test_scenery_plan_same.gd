extends SceneTree
## C-337: Scenery.plan was made faster without changing what it lays out.
## 1. Every fixture parcel (r4, r8, yard), each with its own seed and three more seeds,
##    plans exactly what the code before C-337 planned (GOLDEN: whole layout of both layers,
##    role counts, summary and the walker's reservations, hashed after Shade.enforce_budget).
## 2. The rewritten pieces give the old answers on random cases: Walk's connectivity check
##    against one flood, CoreObstacles' local check against flooding the whole parcel, and
##    Proxy.touches against gap().
## `-- --print` prints the fingerprints instead (how GOLDEN was made, from cb390110).
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const CoreObstacles = preload("res://modules/dynamic_farm/farm_core_obstacles.gd")
const Proxy = preload("res://modules/dynamic_farm/farm_prop_proxy.gd")
const FIXTURES := ["r4/p-3139010.json", "r4/p-3139019.json", "r4/p-4591A011-star.json", "r4/p-5402049.json",
	"r8/p-0078042.json", "r8/p-0147008.json", "yard/p-0178001.json"]
const SEEDS := 4
## Fingerprints from the code before C-337 (cb390110), "<fixture>#<seed>": sha256.
const GOLDEN := {
	"r4/p-3139010.json#0": "29b27e97ff3936c1e9a4dbca1392956b3cfdc491d478b312b5207c4b96158f02",
	"r4/p-3139010.json#1": "62a1d9e89555dabc05c48df416d0ac1eebcba8f891115d640e0d993947f3bb5c",
	"r4/p-3139010.json#2": "5b9c5ec867a39ce7e480aebdadf6b0942b66984787a037122a2ae73c6d0fe8c8",
	"r4/p-3139010.json#3": "b02e981b1a7cb2dd47ac9202a9699e277d4567963c5d70e0d24cd92ea707af92",
	"r4/p-3139019.json#0": "c2b2f66714629f0719878324effd03ad63f21ddc961b159e2da757cf085d5a1a",
	"r4/p-3139019.json#1": "b8697aa33f28320d10c691ce9c84edf7b78d5eaa39004cb76911b7736476c255",
	"r4/p-3139019.json#2": "bfddd8ddfa5db551dc43482f80619456fbb21c904d92aa78cde2daa276b76541",
	"r4/p-3139019.json#3": "12cb726a0f89d1fdcd472c9f2eb48b8875171c89d6d5c0b73a99f8f463bce93b",
	"r4/p-4591A011-star.json#0": "9f6ce240c425fcfc7d702a03dc7818c0d6826e99359c4d6af14c434e53a96083",
	"r4/p-4591A011-star.json#1": "e8b3d00fa0522265d1b1a3dcc9472babe7284fa7647b7fa363363a9cb55dc9e2",
	"r4/p-4591A011-star.json#2": "93088affb08ca67a8024a4b259527d52833a9085467a378e7ac36d711d136dd9",
	"r4/p-4591A011-star.json#3": "1c10dc2cefa9abac7235280601d6245cb74790284283feea6e2e73c128364c8a",
	"r4/p-5402049.json#0": "4228d736c30359db16602528ecf310c5905a3784a1ff05d284cbeba6de2e86f3",
	"r4/p-5402049.json#1": "b00ac003401e313bb8c277576d95d05ae31488d8589c017a0f5aa9d5e5aecd2b",
	"r4/p-5402049.json#2": "ead583d9677b983e38456caa877246078bf608306508a62d675721dd77984069",
	"r4/p-5402049.json#3": "7a78715f3567cadf31934eb415cc1b1d4e4f7cceb48784182bdf28af0e6a470f",
	"r8/p-0078042.json#0": "5f9957c9cb23a20d9b362bc899cbe84d05020ce67acd1587e26d8cb5be0b35d4",
	"r8/p-0078042.json#1": "819774d2af230cf1f9ce3674801cc9ea386687d07864539912b9c57c260958de",
	"r8/p-0078042.json#2": "cf3595a639a51b037f5856efc6f8aecfc08dbf42829f89bd4decfc76abce413d",
	"r8/p-0078042.json#3": "5897082e1f408ede0135cfb217e505aa8cd4d0d00ca466aae1e570064fe5e940",
	"r8/p-0147008.json#0": "6368af8cb5d3f5d8e006211a8c2969830be4e89502e831580368a62e9faf58d3",
	"r8/p-0147008.json#1": "dc0c45392f7abb830950c12b9b9d669beb40f6537a9c9d2899cdd83235bbc4e4",
	"r8/p-0147008.json#2": "188904f0ae5af0eb2d1ff77922c919cd8eb77bb66188bd4996caccd67a49b8a0",
	"r8/p-0147008.json#3": "2638f47da05f85d870bfb35875eb651b2175c00b5b97033e3e0091e5378b34a3",
	"yard/p-0178001.json#0": "6e8a100259a92c3884932d5dd1f1a0ef8a7fa01af419963187afa5cfdd8ca25a",
	"yard/p-0178001.json#1": "d7abfa048249727806f68c67849d4d7018fb7cbb511fb60476de03e39394066e",
	"yard/p-0178001.json#2": "70d4e0e81611df6d5294abe451bf08dd72c06ca4e2cabd83d26ddae443c4938c",
	"yard/p-0178001.json#3": "b4ad5ef3cf67bf3c210413660946da4515a12d1988c335eb1abe514e45b340ba",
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
func _fingerprint(planned: Dictionary, walk: RefCounted) -> String:
	var lines := PackedStringArray()
	for layer: Array in [planned.layout, planned.core_obstacles.layout]:
		for item: Dictionary in layer:
			lines.append(var_to_str(item))
	for part in [planned.roles, planned.core_obstacles.roles, planned.outer]:
		lines.append(var_to_str(part))
	lines.append(str(planned.eligible_cells, " ", planned.layout_sha256, " ", planned.core_obstacles.layout_sha256,
		" ", planned.get("shadow_budget_rejected")))
	var reserved: Array = walk.reserved.keys()
	reserved.sort()
	lines.append(var_to_str(reserved))
	return "\n".join(lines).sha256_text()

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
