extends SceneTree
## SEN-C-800 edit mode captures on the local save (C-34's parcel, no server), in an offscreen SubViewport at 720×1560
## (logical 360×780, a phone's width at 2×): the mode with nothing changed, a coop with hens (`Coop · Lv 1`, Demolish
## greyed), the empty coop's Demolish question (what comes back, the egg on its way lost), the coop demolished in the
## draft (its dashed place and restore marker, `Cancel · Save`), the well's Move preview, the well put down in the coop's
## place (its amber dot, the restore marker grey), `Discard changes?`, a Save that could not reach the server, a Save the
## server refused (the farm changed; the coop's marker ringed red), a lemon tree's Demolish question (a fifth of its sapling's
## price, its ripe lemons; owner SEN-Q-1296 A), and the yard saved. Scripted state, not touch or device
## evidence.
##   godot --path . --script res://tools/dev/dynamic_farm/edit_mode_shots.gd -- <out>
## The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
var vp: SubViewport
var scene
var store
var raw: Dictionary
var out := ""

## A store answering NETWORK, for the failed Save's picture.
class _Down extends RefCounted:
	var real: RefCounted
	func _init(real_: RefCounted) -> void: real = real_
	func read() -> Dictionary: return real.read()
	func send(_base_version: int, _commands: Array) -> Dictionary: return {"ok": false, "code": "NETWORK", "index": 0}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	out = args[0]
	raw = Fixture.farm()
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1560)
	vp.size_2d_override = Vector2i(360, 780)
	vp.size_2d_override_stretch = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for name in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(name))
	store = LocalStore.new(raw.block_id, save_dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.level = 2
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"hoe_starter": 1, "pail": 1, "wood": 20, "stone": 13, "crop_carrot": 2}
	store._save(seeded, 2)
	var farming := await _open()
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	await _close()
	farming = await _open()
	for type in ["coop", "well", "cottage", "coop"]: await _place(type)
	await _close()
	var saved: Dictionary = store._load()
	var empty_coop := 0
	var hens_coop := 0
	for b: Dictionary in saved.farm.buildings:
		if b.type != "coop": continue
		if empty_coop == 0:
			empty_coop = int(b.id)
			b.animals = []
		else:
			hens_coop = int(b.id)
			b.animals = ["hen_white", "hen_brown", "hen_white"]
	now = int(Time.get_unix_time_from_system() * 1000.0)
	saved.farm.drops = [{"id": 1, "item": "egg", "amount": 1, "building": empty_coop, "animal": 0, "spot": 1, "ready_at": now - 60000},
		{"id": 2, "item": "egg", "amount": 1, "building": empty_coop, "animal": 1, "spot": 4, "ready_at": now + 3600000}]
	saved.farm.drop_seq = 2
	# A lemon tree (SEN-C-775) next to the well, hung once, for its Demolish question (owner SEN-Q-1296 A).
	var tree := 0
	for b: Dictionary in saved.farm.buildings:
		if b.type == "well":
			tree = saved.farm.buildings.reduce(func(m, x): return maxi(m, int(x.id)), 0) + 1
			saved.farm.buildings.append({"id": tree, "type": "lemon_tree", "model": "lemon_tree", "x": int(b.x) - 3, "y": int(b.y),
				"width": 2, "depth": 2, "rotation": 0, "built_at": now - 86400000 * 3, "fruit_day": ParcelFarm.day_index(ParcelFarm.rules(), now) - 1})
			break
	store._save(saved.farm, int(saved.version) + 1)
	farming = await _open()
	var well := 0
	for b: Dictionary in scene.buildings_state():
		if b.type == "well": well = int(b.id)
	scene.open_book()
	await _frames(20)
	scene._book.arrange_key.pressed.emit()
	await _frames(30)
	var arrange = scene._arrange
	_frame_all()
	await _frames(20)
	await _shot("01-edit-idle")
	arrange.select(hens_coop)
	await _frames(30)
	await _shot("02-coop-hens-card")
	arrange.select(empty_coop)
	await _frames(20)
	arrange.demolish_key.pressed.emit()
	await _frames(30)
	await _shot("03-demolish-ask")
	(arrange.card.find_child("DemolishConfirm", true, false) as UiCommandButton).pressed.emit()
	await _frames(40)
	await _shot("04-demolished-pending")
	arrange.select(well)
	await _frames(10)
	arrange.move_key.pressed.emit()
	await _frames(10)
	var p = scene._placement
	var cells: Array = ParcelFarm.building_footprint(_saved(empty_coop))
	p.move_to(cells[cells.size() / 2])
	await _frames(20)
	await _shot("05-move-preview")
	p._bar.confirmed.emit()
	await _frames(40)
	_frame_all()
	await _frames(10)
	await _shot("06-moved-pending")
	arrange.tray.cancelled.emit()
	await _frames(30)
	await _shot("07-discard-ask")
	(arrange.card.find_child("KeepEditing", true, false) as UiCommandButton).pressed.emit()
	await _frames(10)
	farming.store = _Down.new(store)
	arrange.tray.confirmed.emit()
	await _settled()
	await _frames(10)
	await _shot("08-save-failed")
	farming.store = store
	var other: Dictionary = store._load()
	store._save(other.farm, int(other.version) + 1)
	arrange.tray.confirmed.emit()
	await _settled()
	await _frames(5)
	await _shot("09-save-refused")
	if tree != 0:
		arrange.select(tree)
		await _frames(20)
		if arrange.demolish_key != null:
			arrange.demolish_key.pressed.emit()
			await _frames(20)
			await _shot("11-tree-demolish-ask")
		arrange.close_card()
		await _frames(5)
	# The draft again, saved.
	arrange.select(empty_coop)
	await _frames(10)
	arrange.demolish_key.pressed.emit()
	await _frames(10)
	(arrange.card.find_child("DemolishConfirm", true, false) as UiCommandButton).pressed.emit()
	await _frames(10)
	arrange.put(well, cells[cells.size() / 2], 0)
	await _frames(10)
	arrange.tray.confirmed.emit()
	await _settled()
	await _frames(60)
	await _shot("10-saved")
	await _close()
	print("EDIT_MODE_SHOTS done %s" % out)
	quit(0)

func _saved(id: int) -> Dictionary:
	for b: Dictionary in scene.buildings_state():
		if int(b.id) == id: return b
	return {}

## The camera over every building of the save, a little closer than the overview.
func _frame_all() -> void:
	var sum := Vector3.ZERO
	var n := 0
	for b: Dictionary in scene.buildings_state():
		sum += Building.center(scene._walk, Building.at_of(b), Building.base_of(b), int(b.rotation))
		n += 1
	if n == 0: return
	scene._focus = sum / float(n)
	scene._focus.y = 0.0
	scene._zoom = 1.6
	scene._overview = false
	scene._place_camera()

func _settled() -> void:
	var deadline := Time.get_ticks_msec() + 5000
	while scene._arrange != null and scene._arrange.saving and Time.get_ticks_msec() < deadline: await process_frame

func _open() -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	vp.add_child(scene)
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

func _frames(n: int) -> void:
	for _i in n: await process_frame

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
	p._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while (scene._placement != null or scene._sending) and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(5)

## Every shot waits this long first (s), so pops, shrinks, fades and card slides have finished.
const SETTLE_S := 0.8

func _shot(name: String) -> void:
	await create_timer(SETTLE_S).timeout
	await RenderingServer.frame_post_draw
	var image := vp.get_texture().get_image()
	if image == null: return
	image.save_png(out.path_join("C-800-%s.png" % name))
	print("EDIT_MODE shot ", name)
