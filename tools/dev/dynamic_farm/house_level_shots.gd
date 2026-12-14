extends SceneTree
## SEN-C-795 captures (R17 per building, SEN-C-771 v2 §8 entry 甲) on a local save, not the server: the bag's Blueprints page with
## the Coop Lv2 card (two Lv1 coops here), the pick mode with only those two marked, a picked coop's card (`Coop · Lv 1`, its
## price, Upgrade), the toast and the page after one went to Lv2 (Coop Lv2 and Lv3 cards, short of coins: grey), and the Animals
## sheet's count for the Lv2 coop. Scripted state; not touch or device evidence.
##   xvfb-run -a godot --path "$QA" --resolution 540x1170 --script res://tools/dev/dynamic_farm/house_level_shots.gd -- <farm.json> <out>
## The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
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
	seeded.level = 2
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"wood": 30, "stone": 30}
	seeded.land_steps = 4   # SEN-C-793: room for two coops side by side in the parcel's land
	store._save(seeded, 2)
	var farming := await _open()
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	await _close()
	farming = await _open()
	for i in 2: await _place("coop")
	await _close()
	var saved: Dictionary = store._load()
	saved.farm.level = 13
	saved.farm.coins = 3000
	saved.farm.bag = {"wood": 40, "stone": 30, "crop_carrot": 20}
	for b: Dictionary in saved.farm.buildings:
		if b.type == "coop": b.animals = ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"]
	store._save(saved.farm, int(saved.version) + 1)
	farming = await _open()
	scene.open_book()
	await _frames(20)
	var book = scene._book
	if book != null and book.scroll != null:
		var card: Control = book.upgrade_card("coop@2")
		if card != null: book.scroll.ensure_control_visible(card)
	await _frames(10)
	await _shot("1-blueprints-upgrade-card")
	book.upgrade_keys["coop@2"].pressed.emit()
	await _frames(30)
	await _shot("2-pick-two-coops")
	var arrange = scene._arrange
	arrange.select(int(arrange.markers.keys()[0]))
	await _frames(30)
	await _shot("3-picked-coop-card")
	arrange.upgrade_key.pressed.emit()
	await _frames(20)
	await _shot("4-upgraded-toast")
	await _frames(60)
	scene.open_book()
	await _frames(20)
	book = scene._book
	if book != null and book.scroll != null:
		var card3: Control = book.upgrade_card("coop@3")
		if card3 != null: book.scroll.ensure_control_visible(card3)
	await _frames(10)
	await _shot("5-blueprints-lv2-lv3")
	scene.close_book()
	await _close()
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

func _close() -> void:
	scene.queue_free()
	await _frames(2)

func _place(type: String) -> void:
	if not scene.book_open(): scene.open_book()
	await _frames(2)
	if scene._book == null or not scene._book.keys.has(type): return
	scene._book.keys[type].pressed.emit()
	await _frames(2)
	var p = scene._placement
	if p == null: return
	for i in 4:
		if p.reason == "": break
		p.turn()
	if p.reason != "": return
	p._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while (scene._placement != null or scene._sending) and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(5)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null: return
	image.save_png(out.path_join("C-795-%s.png" % name))
	print("SHOT ", name)
