extends "res://tools/dev/dynamic_farm/style_shots.gd"
## C-834 (SEN-C-764, the indoor style test): the six fixed review pictures both indoor rounds (SEN-C-835, SEN-C-836) are
## judged on. The farmhouse (the cottage's room), its kitchen and the Washington Square Travel Post, two fixed cameras
## each, drawn by the product scenes (parcel_cottage.tscn, parcel_outpost.tscn) on synthetic local saves: no server, no
## sign-in, no map, no farm.
##   tools/dev/dynamic_farm/room_shots.sh <new empty dir>
## which runs
##   godot --path . --rendering-method mobile --script res://tools/dev/dynamic_farm/room_shots.gd -- <new empty dir>
## Writes cottage_1_entry.png, kitchen_1_stove.png, cottage_2_whole.png, kitchen_2_range.png, post_1_entry.png,
## post_2_whole.png (1080×2400, a 20:9 phone's pixels, the HUD hidden) and shots.json (each camera, what stands in its
## frame, each picture's SHA-256), and prints STYLE_SHOT lines. With --headless it builds the same rooms and cameras and
## writes shots.json without pictures.
##
## The pictures (SHOTS), each room's own camera (its kit's yaw, the rooms' 33° pitch, orthographic, the farm's player
## scale) where the game puts it. The cottage opens on two saves: as a player first finds it (the starting hearth,
## nothing cooking) and with all three kitchen upgrades the save can hold (SEN-C-225: the two-burner range, the spice
## rack, the warming cabinet with four dishes) and a pot cooking on each burner; so each piece of the kitchen's art is
## in a picture.
##  - cottage_1_entry: the starting farmhouse, the view on coming in by the door (P0Room.frame_all), the player at the
##    door's spawn.
##  - kitchen_1_stove: the starting hearth as the kitchen frames it when it opens (cottage_kitchen_ui.gd _focus: the
##    push-in on burner 1 under the HUD), the player where a tap on the stove walks them, facing it.
##  - cottage_2_whole: the upgraded farmhouse on the whole room's middle (P0Room's `wholeview` review step), pulled out
##    as far as a pinch goes (ZOOM_RANGE.x).
##  - kitchen_2_range: the upgraded kitchen's range as kitchen_1_stove frames the hearth.
##  - post_1_entry: the Travel Post as it opens from the map (the view on coming in: the player, Jasmine and her
##    counter, the door's button), Jasmine and Scott at their places.
##  - post_2_whole: the same room as cottage_2_whole frames the farmhouse.
## The pictures are 1080×2400 drawn into a SubViewport whose 2D runs at the project's stretch (360×800 here, as on such
## a phone: dressing_shots.gd _canvas_size), so the rooms frame as there; the window's and the screen's size do not
## matter.
##
## The same pictures every run, as style_shots.gd's: the saves are made here at its fixed clock (FIXED_MS); the game
## clock stands still from the first frame (Engine.time_scale 0), so nothing moves between runs and the camera's push-in
## is put at its end at once (its tween would never run); the player wears the default look (the outfit store is the
## output's empty save directory) and every figure (the player, Jasmine, Scott) has its parts merged in slot order in
## the idle clip's first frame (_steady_rig). The light is each room's own fixed one (the cottage's baked rig, the
## post's signed review light; there is no time of day). Only the capture hides things: every CanvasLayer (the HUD, the
## prompts, the name tags, toasts); the rooms' backdrops stay. Nothing in the scenes, the rules or the save format
## changes.
const COTTAGE_SCENE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const OUTPOST_SCENE := "res://scenes/dynamic_farm/parcel_outpost.tscn"
## Loaded once the run starts (a --script compiles before the autoloads these scripts' dependencies name exist).
const KITCHEN_UI := "res://scenes/dynamic_farm/cottage_kitchen_ui.gd"
const KITCHEN := "res://modules/dynamic_farm/parcel_kitchen.gd"
const ROOM_PARCEL := "p-style-room"
## The pictures in order: name, the room, the save it opens on and the camera.
const SHOTS := [
	{"name": "cottage_1_entry", "room": "cottage", "save": "starter", "camera": "entry"},
	{"name": "kitchen_1_stove", "room": "cottage", "save": "starter", "camera": "stove"},
	{"name": "cottage_2_whole", "room": "cottage", "save": "upgraded", "camera": "whole"},
	{"name": "kitchen_2_range", "room": "cottage", "save": "upgraded", "camera": "stove"},
	{"name": "post_1_entry", "room": "post", "save": "post", "camera": "entry"},
	{"name": "post_2_whole", "room": "post", "save": "post", "camera": "whole"},
]
## The upgraded kitchen: every upgrade, the dishes in the warming cabinet, a pot on each burner (recipe, burner).
const DISHES := {"dish_carrot_cake@good": 2, "dish_herbal_tea": 1, "dish_cabbage_potato_stew@perfect": 1}
const POTS := [["herbal_tea", 1], ["carrot_cake", 2]]

var room: Node3D
var KitchenUi: GDScript
var Kitchen: GDScript

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("room_shots: give a new empty output directory")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	if not DirAccess.get_files_at(out).is_empty() or not DirAccess.get_directories_at(out).is_empty():
		printerr("room_shots: %s is not empty" % out)
		quit(2)
		return
	headless = DisplayServer.get_name() == "headless"
	var avatar := root.get_node_or_null("Avatar")
	if avatar == null:
		printerr("room_shots: no Avatar service")
		quit(1)
		return
	avatar.store.base_dir = out.path_join("save/avatar")
	KitchenUi = load(KITCHEN_UI)
	Kitchen = load(KITCHEN)
	var canvas := _canvas_size(SIZE)
	report = {"fixed_ms": FIXED_MS, "shots": {}, "renderer": RenderingServer.get_current_rendering_method(),
		"adapter": RenderingServer.get_video_adapter_name(), "size": [SIZE.x, SIZE.y], "canvas": [canvas.x, canvas.y],
		"msaa_3d": int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)), "rooms": {}}
	var ok := true
	var open := ""
	for shot: Dictionary in SHOTS:
		var key := "%s/%s" % [shot.room, shot.save]
		if key != open:
			await _close_room()
			open = key
			if not await _open_room(shot.room, shot.save):
				ok = false
				break
		if not await _frame(shot.camera):
			printerr("room_shots: no %s camera in %s" % [shot.camera, key])
			ok = false
			break
		ok = await _room_shoot(shot.name, key) and ok
	await _close_room()
	var f := FileAccess.open(out.path_join("shots.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  ", false))
	f.close()
	print("STYLE_SHOTS ", "ok" if ok else "FAILED", " ", JSON.stringify(report.shots))
	quit(0 if ok else 1)

## The 2D size a phone of `px` pixels lays the UI out in (dressing_shots.gd's): the project's base size, stretched
## (canvas_items, expand) by the smaller of the two scales, the other side widened.
static func _canvas_size(px: Vector2i) -> Vector2i:
	var base := Vector2(ProjectSettings.get_setting("display/window/size/viewport_width", 360),
		ProjectSettings.get_setting("display/window/size/viewport_height", 640))
	var scale := minf(px.x / base.x, px.y / base.y)
	return Vector2i(roundi(px.x / scale), roundi(px.y / scale))

# ---------------------------------------------------------------- the rooms
func _open_room(kind: String, save: String) -> bool:
	view = SubViewport.new()
	view.name = "RoomShots"
	view.size = SIZE
	view.size_2d_override = _canvas_size(SIZE)
	view.size_2d_override_stretch = true
	view.own_world_3d = true
	view.msaa_3d = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)) as Viewport.MSAA
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var dir := out.path_join("save/" + save)
	DirAccess.make_dir_recursive_absolute(dir)
	var store := LocalStore.new(ROOM_PARCEL, dir)
	store.now_ms = func() -> int: return FIXED_MS
	var farm := _save(save)
	if farm.is_empty(): return false
	store._save(farm, 1)
	var scene := (load(COTTAGE_SCENE if kind == "cottage" else OUTPOST_SCENE) as PackedScene).instantiate() as Node3D
	var args := {"store": store, "parcel_id": ROOM_PARCEL, "farm": farm, "farm_version": 1,
		"clock_offset": FIXED_MS - int(Time.get_unix_time_from_system() * 1000.0)}
	if kind == "post": args = {"store": store, "parcel_id": ROOM_PARCEL, "met_path": dir.path_join("met.json")}
	scene.setup(args)
	view.add_child(scene)
	room = scene
	for i in SETTLE_FRAMES: await process_frame
	room.set_process(false)   # the player, the camera and the prompts stay where they are put
	var rigs: Array = [room.actor.rig]
	if kind == "post":
		for n in room.npcs:
			for child in (room.npcs[n].root as Node).get_children():
				if child.has_method("apply_config"): rigs.append(child)
	for rig in rigs:
		for i in 900:
			if not rig.is_busy(): break
			await process_frame
		if rig.is_busy():
			printerr("room_shots: a figure did not finish dressing")
			return false
		if not await _steady_rig(rig): return false
	var entry := {"scene": COTTAGE_SCENE if kind == "cottage" else OUTPOST_SCENE, "save": save,
		"spawn": _v(room.actor.position), "fits": room._fits, "figures": rigs.size()}
	if kind == "cottage":
		entry.kitchen = {"upgrades": Kitchen.kitchen(room.farm).upgrades.keys(),
			"cabinet": Kitchen.cabinet_count(room.farm),
			"pots": Kitchen.kitchen(room.farm).pots.map(func(p): return [p.recipe, p.stove])}
	else:
		entry.npcs = room.npcs.keys().map(func(n): return [n, room.npcs[n].name])
	report.rooms["%s/%s" % [kind, save]] = entry
	return true

func _close_room() -> void:
	if view == null: return
	view.queue_free()
	view = null
	room = null
	for i in 3: await process_frame

## The parcel save `save` is: made at FIXED_MS by the game's own commands where it has them.
func _save(save: String) -> Dictionary:
	var rules := ParcelFarm.rules()
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = FIXED_MS - 8 * DAY
	farm.level = 10
	farm.coins = 500
	if save == "post":
		farm.bag = {"crop_carrot": 4, "wood": 3}
		return ParcelFarm.normalize(farm)
	farm.bag = {"blueprint_cottage": 1}
	var placed := ParcelFarm.apply(rules, farm, [{"type": "place_house", "x": 9, "y": 9}], FIXED_MS - 7 * DAY)
	if not placed.get("ok", false):
		printerr("room_shots: the cottage was not placed: ", placed.get("code", ""))
		return {}
	farm = placed.state
	farm.bag = {"hoe_starter": 1, "pail": 1, "wild_herb": 6, "crop_carrot": 4}
	farm.energy = {"value": 120, "at": FIXED_MS, "rested_on": null}
	if save == "upgraded":
		var kitchen: Dictionary = Kitchen.kitchen_of(farm.get("kitchen"))
		var built := FIXED_MS - 3 * DAY
		kitchen.upgrades = {"spice_rack": built, "warming_cabinet": built, "extension": built}
		kitchen.cabinet = DISHES.duplicate()
		farm.kitchen = kitchen
		for pot: Array in POTS:
			var cook := {"type": "cook", "recipe": pot[0], "stove": pot[1]}
			var cooked := ParcelFarm.apply(rules, farm, [cook], FIXED_MS - 60000)
			if not cooked.get("ok", false):
				printerr("room_shots: %s was not put on burner %d: %s" % [pot[0], pot[1], cooked.get("code", "")])
				return {}
			farm = cooked.state
	return ParcelFarm.normalize(farm)

# ---------------------------------------------------------------- the cameras
## Puts the room's camera where `camera` says (SHOTS); false when the room has no such view.
func _frame(camera: String) -> bool:
	if room._shot_tween and room._shot_tween.is_valid(): room._shot_tween.kill()
	room._shot = {}
	room._shot_k = 0.0
	room._zoom = 1.0
	match camera:
		"entry":
			room.frame_all()
		"whole":
			# On the middle of the whole room (P0Room's `wholeview` review step), pulled out as far as a pinch goes: the
			# step's own zoom goes past the pinch's range, where the cottage's backdrop shows its lower edge.
			room.frame_all()
			room.p0_dev(PackedStringArray(["wholeview"]))
			room._zoom = room.ZOOM_RANGE.x
		"stove":
			room.frame_all()
			# Where a tap on the stove walks the player and how they stand on arriving (P0Room walk_to / _arrive).
			var stove: Node3D = room.anchor(room.STOVE)
			if stove == null or room.anchor("cam_stove_1") == null: return false
			var at: Vector3 = room._walk_point(room.STOVE, stove)
			room.actor.teleport(Vector3(at.x, room.floor_y, at.z))
			room.actor.face(stove.global_position)
			room.focus("cam_stove_1", {band = room.band_below_hud(KitchenUi.BAND_TOP),
				size = room.view_size() * KitchenUi.FOCUS_SIZE, release_on_move = false})
			if room._shot_tween and room._shot_tween.is_valid(): room._shot_tween.kill()
			room._shot_k = 1.0
		_:
			return false
	room._update_camera()
	return true

## What the room's camera has in frame: the player, each tappable (the stove, the cabinet, the door, the keepers, the
## board) and each NPC.
func _room_marks() -> Dictionary:
	var cam: Camera3D = room.cam
	var marks := {"player": _in_frame(cam, room.actor.position)}
	for n in room._tappable():
		var a: Node3D = room.anchor(n)
		if a: marks[str(n)] = _in_frame(cam, a.global_position)
	if "npcs" in room:
		for n in room.npcs:
			marks[str(room.npcs[n].name)] = _in_frame(cam, (room.npcs[n].root as Node3D).global_position)
	return marks

## Hides the HUD's layers, lets the draw settle and saves the viewport's pixels (style_shots.gd's _shoot, keeping the
## camera's children: the rooms' backdrop plate is one).
func _room_shoot(name: String, key: String) -> bool:
	for layer in view.find_children("*", "CanvasLayer", true, false): (layer as CanvasLayer).visible = false
	var cam: Camera3D = room.cam
	for i in SETTLE_FRAMES: await process_frame
	var ortho := cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	var shot := {"room": key, "camera": {"origin": _v(cam.global_position),
		"rotation_deg": _v(cam.global_rotation_degrees), "size": snappedf(cam.size, 0.0001),
		"projection": "orthogonal" if ortho else "perspective"},
		"in_frame": _room_marks()}
	if not headless:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		var path := out.path_join(name + ".png")
		if image == null or image.save_png(path) != OK:
			printerr("room_shots: could not save ", path)
			return false
		shot.png = path.get_file()
		shot.size_px = [image.get_width(), image.get_height()]
		shot.sha256 = FileAccess.get_sha256(path)
	report.shots[name] = shot
	print("STYLE_SHOT %s %s" % [name, JSON.stringify(shot)])
	return true
