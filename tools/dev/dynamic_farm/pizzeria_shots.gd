extends SceneTree
## C-438 review pictures on a desktop (not device evidence): the North Beach Pizzeria (parcel_pizzeria.tscn) on the local
## stand-in save — the opening view, the pizzaiolo's greeting with Work, the door's Map strip — and the map's pizzeria pin
## beside Washington Square's, its place card, and the pin giving way when zoomed out, over a plain stand-in for the
## native map (the desktop has no Mapbox).
##   godot --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/pizzeria_shots.gd -- <new empty dir> [farm level]
## SEN-C-753: the save's farm level is the second argument (2 when not given); the pizzeria's pin shows as the map judges
## it, from the rules' `pizza.min_level` (1 since SEN-Q-1231: from the start), so `1` pictures the pizzeria at the start.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const CameraInput = preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const TownEntry = preload("res://scenes/dynamic_farm/town_entry.gd")
const MapScript = preload("res://scenes/dynamic_farm/dynamic_farm_map.gd")
const PARCEL := "p-shots"
var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	var path := out.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("PIZZERIA_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var level := int(args[1]) if args.size() > 1 else 2
	var store := LocalStore.new(PARCEL, out.path_join("save"))
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": 0, "level": level}), 1)
	var room: Node3D = (load("res://scenes/dynamic_farm/parcel_pizzeria.tscn") as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL})
	root.add_child(room)
	await _wait(2.0)
	await _shot("01_room_opening")
	room.walk_to("npc_keeper")
	while not is_instance_valid(room.town): await process_frame
	await _wait(1.5)
	await _shot("02_pizzaiolo_greeting")
	room.town.close()
	await _wait(0.3)
	room.p0_dev(PackedStringArray(["nearexit"]))
	await _wait(1.0)
	await _shot("03_door_map")
	room.queue_free()
	await process_frame
	# The map's pins and card over a plain stand-in for the native map.
	var page := Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(page)
	var cam: Control = CameraInput.new()
	page.add_child(cam)
	var town: Control = TownEntry.new()
	var pizza: Control = TownEntry.pizzeria()
	pizza.yields_to = town
	for e: Control in [town, pizza]:
		e.camera = cam
		e.visible = e == town or level >= MapScript.pizzeria_level()   # the map's own test (pizzeria_open) on this level
		e.home_center = [-122.4194, 37.7749]
		page.add_child(e)
	await process_frame   # the stand-in camera has its size from the first frame
	cam.frame_center((TownEntry.LON + pizza.lon) * 0.5, (TownEntry.LAT + pizza.lat) * 0.5, 16.0)
	await _wait(0.5)
	await _shot("04_map_pins")
	cam.frame_center(pizza.lon, pizza.lat, 17.0)
	pizza.open_card()
	await _wait(0.6)
	await _shot("05_map_card")
	pizza.close_card()
	cam.frame_center(TownEntry.LON, TownEntry.LAT, 14.0)
	await _wait(0.6)
	await _shot("06_map_zoomed_out_gives_way")
	print("PIZZERIA_SHOTS done ", out, " farm Lv", level, " pizzeria from Lv", MapScript.pizzeria_level(), " pin ", pizza.visible)
	quit(0)
