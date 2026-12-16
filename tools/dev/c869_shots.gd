extends SceneTree
## SEN-C-869 review captures, drawn by the product code against a local save (a scratch store; nothing goes to a
## server): the bag's Blueprints page holding 8 / 12 (one and two figures), 400 (three) and 4000 Timber and Stone (four,
## with 20000 Coins), the barn's blueprint claimed so its card shows three tiles.
##   godot --path . --resolution 1080x2400 --script res://tools/dev/c869_shots.gd -- <out_dir> [<prefix>]
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const CASES := [["1_digit", 8, 8, 400], ["2_digits", 12, 12, 600], ["3_digits", 400, 400, 20000], ["4_digits", 4000, 4000, 20000]]

var out := ""
var prefix := ""
var raw: Dictionary
var scene: Node

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c869_shots"
	prefix = args[1] if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(prefix + name + ".png"))
	print("SHOT ", prefix + name, " ", img.get_size())

func _run() -> void:
	raw = Fixture.farm()
	for c: Array in CASES:
		var dir := "user://c869_shots_%d_%s" % [OS.get_process_id(), c[0]]
		DirAccess.make_dir_recursive_absolute(dir)
		var store := LocalStore.new(raw.block_id, dir)
		var s := ParcelFarm.empty_state()
		s.welcomed_at = int(Time.get_unix_time_from_system() * 1000.0) - 86400000
		s.bag = {"hoe_starter": 1, "wood": c[1], "stone": c[2]}
		s.coins = c[3]
		s.blueprints_claimed = {"barn": 0}
		store._save(s, 2)
		await _open(store)
		scene.open_book()
		await create_timer(2.0).timeout   # the bag's open fade and the page's cards
		await _frames(2)
		await _shot(c[0])
		scene.queue_free()
		await _frames(2)
		for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
		DirAccess.remove_absolute(dir)
	quit()

func _open(store: RefCounted) -> void:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	while not state.ready: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	while not farming.loaded(): await process_frame
	await _frames(5)
