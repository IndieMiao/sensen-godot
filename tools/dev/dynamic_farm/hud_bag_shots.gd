extends SceneTree
## C-302 captures (SEN-C-294 figures 2 and 3, owner SEN-Q-462) on a local save, not the server: the farm with no
## Blueprints key bottom-left, the guide pointing at the Bag end and its blue disc (1); Till with the hoe on the badge and
## framed on the quick bar (2); Sow with the seed on the badge, the Seeds end framed and Flatten's capsule beside the key
## (3); Water with the pail (4); the Bag end opening the bag on its Blueprints page (5) and the Items page (6); Place into
## the preview (7); Cancel back on the Blueprints page (8); Build back on the farm, the disc one fewer (9).
## Scripted state; not touch or device evidence.
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/hud_bag_shots.gd -- <out> [<farm.json>]
## Without a farm.json the tests' r4 fixture parcel is used. The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
var scene
var store
var raw: Dictionary
var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	out = args[0]
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[1])) if args.size() > 1 else Fixture.farm()
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	store = LocalStore.new(raw.block_id, save_dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.pail_water = 3
	seeded.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "blueprint_cottage": 1, "blueprint_coop": 1, "egg": 2, "wood": 5}
	store._save(seeded, 2)
	var farming := await _open()
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	# Three cells in front of the player: wild ground (Till), empty soil (Sow), a dry carrot (Water).
	var here: Vector2i = scene._walk.cell_at(scene._walk.position)
	var row: Array[Vector2i] = []
	for dy in range(2, 12):
		row = []
		for dx in [-1, 0, 1]:
			var at := here + Vector2i(dx * 2, dy)
			if Space.till_refusal(farming._data, farming._path, seeded, at).is_empty(): row.append(at)
		if row.size() == 3: break
	if row.size() < 3:
		push_error("no free row")
		quit(1)
		return
	# First the guide's first step (no cottage yet): its card and arrow at the Bag end.
	store._save(seeded, 3)
	await _close()
	farming = await _open()
	farming.blueprints_seen_path = out.path_join("save/blueprints_seen.json")
	await _frames(30)
	_shot("1-farm-guide-bag-end")
	await _close()
	# Then a carrot in the bag (the feed on the bar), empty soil and a dry carrot.
	seeded.bag.crop_carrot = 2
	seeded.tilled = [ParcelFarm.key(row[1]), ParcelFarm.key(row[2])]
	seeded.crops = {ParcelFarm.key(row[2]): {"crop": "crop_carrot", "planted_at": now - 30000, "ripe_at": ParcelFarm.NEVER, "watered_at": null}}
	store._save(seeded, 4)
	farming = await _open()
	farming.blueprints_seen_path = out.path_join("save/blueprints_seen_2.json")
	await _frames(30)
	farming.pick(row[0])
	await _frames(20)
	_shot("2-till-hoe")
	farming.pick(row[1])
	await _frames(20)
	_shot("3-sow-seed-flatten")
	farming.pick(row[2])
	await _frames(20)
	_shot("4-water-pail")
	farming.picked = null
	farming._bar.bag_end().pressed.emit()
	await _frames(40)
	_shot("5-bag-blueprints")
	farming._bag.tabs().tab_selected.emit(0)
	await _frames(30)
	_shot("6-bag-items")
	farming._bag.tabs().tab_selected.emit(1)
	await _frames(20)
	scene._book.keys["coop"].pressed.emit()
	await _frames(40)
	_shot("7-preview")
	scene._placement._bar.cancelled.emit()
	await _frames(40)
	_shot("8-cancel-blueprints")
	scene._book.keys["coop"].pressed.emit()
	await _frames(30)
	var p = scene._placement
	for i in 4:
		if p.reason == "": break
		p._bar.secondary_pressed.emit()
		await _frames(15)
	p._bar.confirmed.emit()
	await _busy(farming)
	await _frames(40)
	_shot("9-built-disc")
	print("HUD_BAG_SHOTS disc=%d buildings=%s bar=%s" % [farming._bar.blueprints, scene.buildings_state().map(func(b): return b.type),
		farming._bar.slots.map(func(s): return s.id)])
	await _close()
	print("HUD_BAG_SHOTS done %s" % out)
	quit(0)

func _open() -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	return farming

func _busy(farming: Node) -> void:
	await _frames(2)
	var deadline := Time.get_ticks_msec() + 20000
	while (farming.busy or scene._sending) and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)

func _close() -> void:
	scene.queue_free()
	await _frames(2)

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	var image := root.get_texture().get_image()
	if image == null: return
	image.save_png(out.path_join("C-302-%s.png" % name))
