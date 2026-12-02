extends SceneTree
## C-345 desktop captures of the yard's refreshed trees and branches on C-34's local save, art only (the save's `wild`
## is set and drawn directly, no refresh rules run): a lineup of the four species (fir, spruce, linden, elm) as sapling,
## young and grown tree, plus fallen branches, near the spawn; then half of the free core cells covered with a mix of
## all refreshed kinds. Each layout is drawn with the current `regrowth` art and, with `--before <regrowth.json>`
## (C-307's placeholder section, e.g. from `git show <base>:assets/farm/data/dynamic_farm_art.json`), with that one too,
## and reports the layer's batches and triangles and the frame's draw calls. Not device or touch evidence.
##   godot --path . --script res://tools/dev/dynamic_farm/regrowth_models_shots.gd -- <farm.json> <out> [--before <json>]
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const WildArt = preload("res://modules/dynamic_farm/parcel_wild_art.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const DAY := 86400000
const SPECIES := ["fir", "spruce", "linden", "elm"]
var scene
var raw: Dictionary
var out := ""
var report := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		quit(1)
		return
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	out = args[1]
	var arts := {"after": WildArt.art().duplicate(true)}
	var at := args.find("--before")
	if at >= 0 and at + 1 < args.size():
		var before = JSON.parse_string(FileAccess.get_file_as_string(args[at + 1]))
		if before is Dictionary: arts.before = before.get("regrowth", before)
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	var store := LocalStore.new(raw.block_id, save_dir)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = int(Time.get_unix_time_from_system() * 1000.0) - 8 * DAY
	store._save(seeded, 1)
	var farming := await _open(store)
	# The yard's own props cleared, so everything standing is a refreshed thing.
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded = farming.farm.duplicate(true)
	seeded.cleared = cleared.keys()
	store._save(seeded, farming.farm_version + 1)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	var free := _free_cells(farming)
	var layouts := {"lineup": _lineup(free, farming), "half": _half(free)}
	for art_name: String in ["before", "after"]:
		if not arts.has(art_name): continue
		WildArt._art = arts[art_name]
		for layout_name: String in layouts:
			await _shoot(farming, layouts[layout_name], "%s-%s" % [layout_name, art_name])
	WildArt._art = arts.after
	var file := FileAccess.open(out.path_join("report.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	print("REGROWTH_MODELS_SHOTS ", JSON.stringify(report))
	quit(0)

func _open(store: RefCounted) -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	while not state.ready: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	while farming.busy or not farming.loaded(): await process_frame
	return farming

## Free core cells (off the path, the buildings and what still stands), nearest the spawn first.
func _free_cells(farming: Node) -> Array:
	var found := []
	var path: Dictionary = farming.protected_path()
	var taken: Dictionary = farming.obstacle_cells()
	var spawn := Vector2i(scene._data.spawn)
	for cell: Dictionary in scene._data.cells:
		var c := Vector2i(int(cell.x), int(cell.y))
		if cell.zone != "core" or path.has(c) or taken.has(c) or c == spawn: continue
		found.append(c)
	found.sort_custom(func(a: Vector2i, b: Vector2i): return (a - spawn).length_squared() < (b - spawn).length_squared())
	return found

## Each species as sapling, young and grown tree, and three fallen branches, on cells two apart nearest the spawn.
## A tree kind's model is picked by the cell, so each wanted (species, stage) takes the next cell that picks it.
func _lineup(free: Array, farming: Node) -> Dictionary:
	var wanted := []
	for s in SPECIES.size():
		for kind: String in ["sapling", "tree_small", "tree_big"]: wanted.append([kind, s])
	for i in 3: wanted.append(["twig", -1])
	var wild := {}
	var used := []
	for cell: Vector2i in free:
		if wanted.is_empty(): break
		if used.any(func(u: Vector2i): return absi(u.x - cell.x) < 2 and absi(u.y - cell.y) < 2): continue
		var s := ParcelFarm.hash32("wild:%s:species" % ParcelFarm.key(cell)) % SPECIES.size()
		for i in wanted.size():
			if wanted[i][1] == -1 or wanted[i][1] == s:
				wild[ParcelFarm.key(cell)] = {"k": wanted[i][0], "at": int(farming.farm.get("regrow", {}).get("at", 0))}
				used.append(cell)
				wanted.remove_at(i)
				break
	report.lineup_missing = wanted
	return wild

## Half of the free core cells, with the refresh's mix of kinds (by a fixed hash per cell).
func _half(free: Array) -> Dictionary:
	var kinds := ["weed", "weed", "grass", "sapling", "tree_small", "tree_big", "stone", "twig"]
	var wild := {}
	for i in free.size():
		if i % 2 == 1: continue
		var key := ParcelFarm.key(free[i])
		wild[key] = {"k": kinds[ParcelFarm.hash32("half:%s" % key) % kinds.size()], "at": 0}
	return wild

## Draws `wild` (art only), reports the layer and saves the overview and the player's view.
func _shoot(farming: Node, wild: Dictionary, name: String) -> void:
	farming.farm.wild = wild.duplicate(true)
	farming._wild_shown = null
	farming._draw_wild()
	var layout := WildArt.layout(wild, scene._walk, farming.rules.get("regrow", {}))
	var models := {}
	for item: Dictionary in layout: models[item.asset] = int(models.get(item.asset, 0)) + 1
	var batches := 0
	var triangles := 0
	for child in farming._wild_root.get_children():
		if child is MultiMeshInstance3D:
			batches += 1
			var mesh: Mesh = child.multimesh.mesh
			var arrays := mesh.surface_get_arrays(0)
			var n: int = (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if arrays[Mesh.ARRAY_INDEX] != null else (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			triangles += n / 3 * child.multimesh.instance_count
	report[name] = {"things": wild.size(), "drawn": layout.size(), "models": models, "batches": batches, "triangles": triangles}
	if DisplayServer.get_name() == "headless": return
	for view: String in ["overview", "player"]:
		scene.set_review_overview(view == "overview")
		for i in 8: await process_frame
		await RenderingServer.frame_post_draw
		report[name]["draw_calls_" + view] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		root.get_texture().get_image().save_png(out.path_join("C-345-%s-%s.png" % [name, view]))
	scene.set_review_overview(false)
