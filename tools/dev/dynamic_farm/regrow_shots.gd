extends SceneTree
## C-307 regrowth captures on C-34's local save (the same ParcelRegrow code the server's regrow.ts mirrors), not the
## server: one real parcel with the yard's own props cleared, a cottage and 6 tilled cells (2 sown), entered once (only
## the period is noted), then reopened 3, 10 and 30 days on, each time catching up at most 9 refreshes (3 days) as the
## server does. Each step saves the whole-yard overview and the player's view, and the key on a refreshed thing.
## Scripted time; C-345's models (SEN-C-308's saplings, young trees and branches); not touch or device evidence.
##   godot --path . --script res://tools/dev/dynamic_farm/regrow_shots.gd -- <farm.json> <out>
## With --headless it prints the same counts without images. The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const DAY := 86400000
var scene
var store
var raw: Dictionary
var out := ""
var shift := 0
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
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	store = LocalStore.new(raw.block_id, save_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 8 * DAY
	seeded.bag = {"hoe_starter": 1, "blueprint_cottage": 1, "seed_carrot": 4}
	store._save(seeded, 1)
	var farming := await _open()
	# The yard's own props cleared, so everything standing later came with the refresh.
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded = farming.farm.duplicate(true)
	seeded.cleared = cleared.keys()
	store._save(seeded, farming.farm_version + 1)
	farming = await _reopen()
	var cells := _free_cells(farming, 7)
	var house: Dictionary = await farming.send({"type": "place_house", "x": cells[0].x, "y": cells[0].y, "rotation": 0}) if cells.size() > 6 else {}
	report.house = house.get("ok", false)
	for i in range(1, 7):
		var at: Vector2i = _free_cells(farming, 1)[0] if not _free_cells(farming, 1).is_empty() else cells[i]
		await farming.send({"type": "till", "cell": ParcelFarm.key(at)})
		if i <= 2: await farming.send({"type": "sow", "cell": ParcelFarm.key(at), "crop": "crop_carrot"})
	await _shoot(farming, "day0")
	for step: Array in [["day3", 3], ["day10", 7], ["day30", 20]]:
		shift += int(step[1]) * DAY
		farming = await _reopen()
		await _shoot(farming, step[0])
	var file := FileAccess.open(out.path_join("report.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  "))
	file.close()
	print("REGROW_SHOTS ", JSON.stringify(report))
	quit(0)

## Free core cells for the cottage and the field: away from the path and the spawn, in row order.
func _free_cells(farming: Node, count: int) -> Array:
	var found := []
	var path: Dictionary = farming.protected_path()
	var taken: Dictionary = farming.obstacle_cells()
	var houses := ParcelFarm.building_cells(farming.farm)
	for cell: Dictionary in scene._data.cells:
		var at := Vector2i(int(cell.x), int(cell.y))
		if cell.zone != "core" or path.has(at) or taken.has(at) or houses.has(at) or ParcelFarm.key(at) in farming.farm.tilled: continue
		if Space.till_refusal(scene._data, path, farming.farm, at) != "": continue
		if (at - Vector2i(scene._data.spawn)).length() < 6: continue
		found.append(at)
		if found.size() >= count: break
	return found

func _open() -> Node:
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

func _reopen() -> Node:
	scene.queue_free()
	await process_frame
	return await _open()

## The counts by kind, the overview, the player's view and the key on the nearest refreshed thing.
func _shoot(farming: Node, name: String) -> void:
	var wild: Dictionary = farming.farm.get("wild", {})
	var kinds := {}
	for w: Dictionary in wild.values(): kinds[w.k] = int(kinds.get(w.k, 0)) + 1
	report[name] = {"wild": wild.size(), "kinds": kinds, "tilled": farming.farm.tilled.size(), "regrow": farming.farm.get("regrow")}
	var nearest = null
	for key: String in wild:
		var at: Vector2i = ParcelFarm.parse_key(key)
		if nearest == null or (at - Vector2i(scene._data.spawn)).length() < (nearest - Vector2i(scene._data.spawn)).length(): nearest = at
	if DisplayServer.get_name() == "headless": return
	scene.set_review_overview(true)
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-307-%s-overview.png" % name))
	scene.set_review_overview(false)
	if nearest != null: farming.pick(nearest)
	for i in 6: await process_frame
	if nearest != null: report[name].key = [farming.verb_label(farming.current), farming._key.cost, farming.current.get("command", {})]
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-307-%s-player.png" % name))
	farming.picked = null
