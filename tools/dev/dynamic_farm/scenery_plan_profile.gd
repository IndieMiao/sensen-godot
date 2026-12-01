extends SceneTree
## C-337: times Scenery.plan (and the Shade.enforce_budget that follows it in the layout
## stage) per parcel, phase by phase, and prints the plan's fingerprint so a run before
## and after a change can be compared. Development only; no assertions.
##   godot --headless --path . --script res://tools/dev/dynamic_farm/scenery_plan_profile.gd -- <farm.json>... [--repeat=N]
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const OuterGroves = preload("res://modules/dynamic_farm/farm_outer_groves.gd")
const CoreObstacles = preload("res://modules/dynamic_farm/farm_core_obstacles.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var repeat := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--repeat="): repeat = maxi(1, int(arg.get_slice("=", 1)))
	for path in OS.get_cmdline_user_args():
		if not path.ends_with(".json"): continue
		var data = Data.decode(JSON.parse_string(FileAccess.get_file_as_string(path)))
		if not data.ok:
			print("SCENERY_PROFILE %s decode failed" % path.get_file())
			continue
		var best := {}
		var fingerprint := ""
		for _r in repeat:
			var times := _phases(data)
			fingerprint = times.fingerprint
			times.erase("fingerprint")
			for key: String in times:
				best[key] = minf(best.get(key, INF), times[key])
		var parts := PackedStringArray()
		for key: String in best: parts.append("%s=%.0fms" % [key, best[key]])
		print("SCENERY_PROFILE %s cells=%d %s fingerprint=%s" % [data.block_id, data.cells.size(), " ".join(parts), fingerprint])
	quit(0)

## The same calls as Scenery.plan, timed separately, then the whole plan + budget once more.
func _phases(data: Dictionary) -> Dictionary:
	var out := {}
	var t := Time.get_ticks_usec()
	var recipe: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Scenery.RECIPE_PATH))
	var inventory: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Scenery.INVENTORY_PATH))
	var assets := {}
	for item in inventory.assets: assets[item.id] = item
	var pool: Array[Vector2i] = []
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone == "extension" and not data.protected.has(at): pool.append(at)
	pool.sort_custom(func(a: Vector2i, b: Vector2i): return a.y < b.y or (a.y == b.y and a.x < b.x))
	out.read = _lap(t); t = Time.get_ticks_usec()
	var outer_spec: Dictionary = recipe.outer_groves
	var reference := {"layout": [], "roles": {}}
	var reference_walk := Walk.new(data)
	for role: String in outer_spec.reference_roles:
		Scenery._scatter(reference, data, reference_walk, recipe, outer_spec.reference_art_version, role, assets, pool)
	out.reference_scatter = _lap(t); t = Time.get_ticks_usec()
	Shade.enforce_budget(reference, data, reference_walk)
	out.reference_budget = _lap(t); t = Time.get_ticks_usec()
	var fit := float(inventory.collision_fit_fraction)
	var lost_budget := OuterGroves.lost_cells(reference_walk, reference.layout, assets, fit)
	out.lost_cells = _lap(t); t = Time.get_ticks_usec()
	var rngs := {}
	for stream: String in ["grove", "pile", "clump"]:
		rngs[stream] = Scenery.FixedRandom.new((data.seed_hex + "|" + str(recipe.art_version) + "|" + stream).sha256_text())
	var walk := Walk.new(data)
	OuterGroves.plan(walk, assets, recipe, pool, reference_walk.reserved.size(), lost_budget, fit, rngs)
	out.outer_groves = _lap(t); t = Time.get_ticks_usec()
	var core_rng := Scenery.FixedRandom.new((data.block_id + "|" + str(recipe.core_obstacles.version)).sha256_text())
	CoreObstacles.plan(data, walk, assets, recipe.core_obstacles, core_rng)
	out.core_obstacles = _lap(t); t = Time.get_ticks_usec()
	var whole_walk := Walk.new(data)
	var planned := Scenery.plan(data, whole_walk)
	out.plan_total = _lap(t); t = Time.get_ticks_usec()
	Shade.enforce_budget(planned, data, whole_walk)
	out.enforce_budget = _lap(t)
	out.fingerprint = _fingerprint(planned, whole_walk)
	return out

func _lap(since: int) -> float:
	return (Time.get_ticks_usec() - since) / 1000.0

## Every layout item, both layers, the role counters and the walker's reservations, hashed.
func _fingerprint(planned: Dictionary, walk: RefCounted) -> String:
	var lines := PackedStringArray()
	for layer: Array in [planned.layout, planned.core_obstacles.layout]:
		for item: Dictionary in layer:
			lines.append(var_to_str(item))
	lines.append(var_to_str(planned.roles))
	lines.append(var_to_str(planned.core_obstacles.roles))
	lines.append(var_to_str(planned.outer))
	lines.append(str(planned.eligible_cells, " ", planned.layout_sha256, " ", planned.core_obstacles.layout_sha256, " ", planned.get("shadow_budget_rejected")))
	var reserved: Array = walk.reserved.keys()
	reserved.sort()
	lines.append(var_to_str(reserved))
	return "\n".join(lines).sha256_text()
