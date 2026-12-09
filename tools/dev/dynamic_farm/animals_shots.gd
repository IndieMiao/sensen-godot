extends SceneTree
## SEN-C-601 review pictures of Scott's Animals key and sheet against the design (SEN-C-599 D-1624 frames F1–F8), on the
## device stand-in save (no server, no map): his greeting with `Animals`, all three houses built, only the coop, none,
## short of feed / coins, a full coop, a purchase out, bought (`Chicken added`) and a failed send. Not device evidence.
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/animals_shots.gd -- <empty out dir>
## Run with a display (or a virtual one); SENSEN_OFFLINE=1 keeps Net from signing in.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-review"
const T0 := 1795406400000
var Town: GDScript
var out := ""
var dir := ""

func _initialize() -> void:
	_run.call_deferred()

func _coop(n: int) -> Dictionary:
	return {"id": 1, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1, "built_at": T0,
		"animals": ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"].slice(0, n)}

func _barn(n: int) -> Dictionary:
	var herd: Array = []
	for i in n: herd.append("cow")
	return {"id": 2, "type": "barn", "model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0, "built_at": T0,
		"animals": herd, "cutouts": [[0, 0, 2, 2]]}

func _pen(n: int) -> Dictionary:
	var herd: Array = []
	for i in n: herd.append("sheep")
	return {"id": 3, "type": "sheep_pen", "model": "sheep_pen", "x": 20, "y": 30, "width": 6, "depth": 6, "rotation": 0, "built_at": T0,
		"animals": herd}

func _save(store: RefCounted, buildings: Array, bag: Dictionary, coins: int) -> void:
	store._save(ParcelFarm.normalize({"v": 1, "buildings": buildings, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": bag,
		"welcomed_at": T0 - 86400000, "coins": coins, "sales": 3, "gathered": {}, "blueprints_claimed": {"coop": T0 - 3600000},
		"energy": {"value": 200, "at": T0, "rested_on": null}, "drops": [], "drop_seq": 0, "level": 2, "requests_done": 0}), 1)

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	dir = out.path_join("save")
	DirAccess.make_dir_recursive_absolute(dir)
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	root.size = Vector2i(360, 800)
	var backdrop := ColorRect.new()
	backdrop.color = Color("C6CDC7")   # the room behind, as the design's backdrop
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var store := LocalStore.new(PARCEL, dir)
	store.now_ms = func() -> int: return T0
	_save(store, [_coop(1), _barn(1), _pen(2)], {"crop_carrot": 12, "crop_corn": 10, "wild_herb": 20}, 640)
	var town: Control = Town.open(root, Town.CARPENTER, store, PARCEL, dir.path_join("met.json"))
	await _settle()
	await _shot("F1_greeting")
	town.open_animals()
	await _settle()
	await _shot("F2_all_built")
	town.close()
	await _sheet(store, [_coop(1)], {"crop_carrot": 12}, 640, "F3a_coop_only")
	await _sheet(store, [], {}, 640, "F3b_none_built")
	await _sheet(store, [_coop(2), _barn(1), _pen(2)], {"crop_carrot": 2, "crop_corn": 10, "wild_herb": 3}, 180, "F4_short")
	await _sheet(store, [_coop(6), _barn(2), _pen(3)], {"crop_corn": 10, "wild_herb": 20}, 640, "F5_coop_full")
	# F6 / F7: a purchase out, then bought.
	_save(store, [_coop(1), _barn(1), _pen(2)], {"crop_carrot": 12, "crop_corn": 10, "wild_herb": 20}, 640)
	var slow := SlowStore.new(store)
	town = Town.open(root, Town.CARPENTER, slow, PARCEL, dir.path_join("met.json"))
	await _settle()
	town.open_animals()
	await _settle()
	slow.hold = true
	town.animals_sheet.keys.coop.activated.emit()
	await _settle()
	await _shot("F6_buying")
	slow.hold = false
	await _settle(8)
	await _shot("F7_bought")
	town.close()
	# F8: the send fails.
	_save(store, [_coop(1), _barn(1), _pen(2)], {"crop_carrot": 12, "crop_corn": 10, "wild_herb": 20}, 640)
	town = Town.open(root, Town.CARPENTER, DownStore.new(store), PARCEL, dir.path_join("met.json"))
	await _settle()
	town.open_animals()
	await _settle()
	town.animals_sheet.keys.coop.activated.emit()
	await _settle(8)
	await _shot("F8_failed")
	town.close()
	print("ANIMALS_SHOTS done ", out)
	quit()

func _sheet(store: RefCounted, buildings: Array, bag: Dictionary, coins: int, name: String) -> void:
	_save(store, buildings, bag, coins)
	var town: Control = Town.open(root, Town.CARPENTER, store, PARCEL, dir.path_join("met.json"))
	await _settle()
	town.open_animals()
	await _settle()
	await _shot(name)
	town.close()
	await process_frame

func _settle(frames := 40) -> void:
	for i in frames: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("C-601_%s.png" % name))

class SlowStore extends RefCounted:
	var inner: RefCounted
	var hold := false
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary:
		var tree := Engine.get_main_loop() as SceneTree
		while hold: await tree.process_frame
		return inner.send(base_version, commands)

class DownStore extends RefCounted:
	var inner: RefCounted
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(_base_version: int, _commands: Array) -> Dictionary: return {"ok": false, "code": "NETWORK", "index": 0}
