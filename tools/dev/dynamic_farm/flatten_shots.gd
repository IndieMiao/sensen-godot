extends SceneTree
## Flatten captures (C-292) on C-34's local save, not the server: tilled soil (Sow, C-302: Flatten in the second action's
## capsule beside the key), a growing carrot (Harvest's Growing, Flatten beside it), the question a sown cell asks, and the
## ground after both were flattened. Scripted state; not touch or device evidence.
##   godot --path "$QA" --resolution 540x1170 --script res://tools/dev/dynamic_farm/flatten_shots.gd -- <farm.json> <out>
## The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
var scene
var store
var raw: Dictionary
var out := ""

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
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3, "blueprint_cottage": 1}
	store._save(seeded, 2)
	var farming := await _open()
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	# Three cells in a row in front of the player: empty soil, a growing carrot, a ripe one.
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
	seeded.tilled = row.map(func(at): return ParcelFarm.key(at))
	seeded.crops = {ParcelFarm.key(row[1]): {"crop": "crop_carrot", "planted_at": now - 30000, "ripe_at": now + 30000, "watered_at": now - 30000},
		ParcelFarm.key(row[2]): {"crop": "crop_carrot", "planted_at": now - 90000, "ripe_at": now - 1000, "watered_at": now - 80000}}
	store._save(seeded, 3)
	await _close()
	farming = await _open()
	farming.pick(row[0])
	await _frames(20)
	_shot("1-sow-flatten-capsule")
	farming.pick(row[1])
	await _frames(20)
	_shot("2-growing-flatten-capsule")
	farming._second.pressed.emit()
	await _frames(40)
	_shot("3-question")
	var card := farming._ui.find_child("FlattenCard", true, false) as Control
	if card != null: (card.find_child("FlattenConfirm", true, false) as UiCommandButton).activated.emit()
	await _busy(farming)
	farming.pick(row[0])
	await _frames(5)
	farming._second.pressed.emit()
	await _busy(farming)
	farming.pick(row[1])
	await _frames(40)
	_shot("4-flattened")
	print("FLATTEN_SHOTS tilled=%s crops=%s" % [farming.farm.tilled, farming.farm.crops.keys()])
	await _close()
	print("FLATTEN_SHOTS done %s" % out)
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
	while farming.busy and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)

func _close() -> void:
	scene.queue_free()
	await _frames(2)

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	var image := root.get_texture().get_image()
	if image == null: return
	image.save_png(out.path_join("C-292-%s.png" % name))
