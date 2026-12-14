extends SceneTree
## C-766 (SEN-C-764, the flat-toon style test): the four fixed review pictures both style rounds (SEN-C-767, SEN-C-768)
## are judged on. One's own farm and the Aquatic Park pier, each from two fixed cameras, drawn by the product scenes
## (dynamic_farm.tscn, parcel_pier.tscn) on a synthetic local save: no server, no sign-in, no map.
##   tools/dev/dynamic_farm/style_shots.sh <new empty dir>
## which runs
##   godot --path . --rendering-method mobile --script res://tools/dev/dynamic_farm/style_shots.gd -- <new empty dir>
## Writes farm_1_yard.png, farm_2_wide.png, pier_1_arrival.png, pier_2_bay.png (1080×2400, a 20:9 phone's pixels, the
## HUD hidden) and shots.json (each camera, what stands in its frame, each picture's SHA-256), and prints STYLE_SHOT
## lines. The scenes are drawn into a SubViewport of that size with the project's 3D MSAA, so the window's and the
## screen's size do not matter. With --headless it builds the same scenes and cameras and writes shots.json without
## pictures.
##
## The same pictures every run: the farm is the repository's r4 fixture parcel p-3139010 with its own trees, rocks and
## weeds; the save is made here at a fixed clock (FIXED_MS), so the yard's refresh, the crops' stages and the soil come
## out the same. On it: the cottage and the well where the placement rule puts them nearest the arrival point, and a
## 4×3 field beside them: ten ripe crops on wet soil (each kind once), a dry one just sown and one empty tilled cell.
## The farm has no open water: its water is the well and the wet soil; the pier's bay is the pictures' water. The game
## clock stands still from the first frame (Engine.time_scale 0): the shaders' TIME, the clouds' drift, the crops' sway,
## the bay's waves and the player's idle stay at their start, so nothing moves between runs. The sun and sky are each
## scene's own fixed ones (there is no time of day). The player wears the default look (the outfit store is pointed at
## the output's empty save directory) and the pier's kit warm-up mark is kept there too, so nothing from this machine's
## user:// comes in; the player's parts are merged in slot order and it stands in the idle clip's first frame
## (_steady_rig). Only the capture hides things: every CanvasLayer (the HUD, toasts, the guide), the camera's unseen
## warm-up children and the farm's target-cell marker; nothing in the scenes, the rules or the save format changes.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const FARM_SCENE := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const PIER_SCENE := "res://scenes/dynamic_farm/parcel_pier.tscn"
const FIXTURE := "res://tests/dynamic_farm/fixtures/r4/p-3139010.json"
const PIER_PARCEL := "p-style-pier"
## The stand-in server's clock while the save is made and read (2026-11-29 08:53:20 UTC); it never moves.
const FIXED_MS := 1796028800000
const HOUR := 3600000
const DAY := 86400000
## The field: 4 columns by 3 rows of tilled cells.
const FIELD := Vector2i(4, 3)
## Ripe on wet soil, in field order; then one sown dry (seedling on dry soil) and one tilled with nothing sown.
const RIPE := ["crop_carrot", "crop_cabbage", "crop_corn", "crop_pumpkin", "crop_wheat", "crop_potato",
	"crop_strawberry", "crop_melon", "crop_pineapple", "crop_sweet_potato"]
const DRY := "crop_carrot"
## Each camera is the game's own (fixed pitch and yaw, orthographic); only where it looks and the zoom differ, each
## within the pinch's range. farm_1: the home close (ZOOM_OUT_NEAR, as far as a pinch went before C-288) on its middle;
## farm_2: pulled out over the home and the yard behind it, its trees and the island's edge.
const FARM_YARD_ZOOM := 1.4
const FARM_WIDE_ZOOM := 3.2
## farm_2 looks this share of the way from the home's middle to the core's (the yard up the island, less sky below).
const YARD_SHIFT := 0.5
## pier_1: the default view on arrival (zoom 1); pier_2: at the belvedere, pinched fully out over the bay
## (parcel_pier.gd ZOOM_RANGE.x).
const PIER_WIDE_ZOOM := 0.68
## The pictures' size in pixels (the viewport the scenes are drawn in).
const SIZE := Vector2i(1080, 2400)
## The player's clip in every picture, at its first frame.
const IDLE_CLIP := "idle"
## Frames drawn before a picture (the clock stands still; these only let the draw settle).
const SETTLE_FRAMES := 30

var out := ""
var view: SubViewport
var report := {"fixed_ms": FIXED_MS, "fixture": FIXTURE, "shots": {}}
var headless := false

func _initialize() -> void:
	Engine.time_scale = 0.0
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("style_shots: give a new empty output directory")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	if not DirAccess.get_files_at(out).is_empty() or not DirAccess.get_directories_at(out).is_empty():
		printerr("style_shots: %s is not empty" % out)
		quit(2)
		return
	headless = DisplayServer.get_name() == "headless"
	report.renderer = RenderingServer.get_current_rendering_method()
	report.adapter = RenderingServer.get_video_adapter_name()
	view = SubViewport.new()
	view.name = "StyleShots"
	view.size = SIZE
	view.own_world_3d = true
	view.msaa_3d = int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)) as Viewport.MSAA
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	report.size = [SIZE.x, SIZE.y]
	report.msaa_3d = view.msaa_3d
	# The player in the default look: an outfit saved in this machine's user:// (another run's) is not read.
	var avatar := root.get_node_or_null("Avatar")
	if avatar == null:
		printerr("style_shots: no Avatar service")
		quit(1)
		return
	avatar.store.base_dir = out.path_join("save/avatar")
	var ok := await _farm()
	ok = await _pier() and ok
	var f := FileAccess.open(out.path_join("shots.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  ", false))
	f.close()
	print("STYLE_SHOTS ", "ok" if ok else "FAILED", " ", JSON.stringify(report.shots))
	quit(0 if ok else 1)

# ---------------------------------------------------------------- farm
func _farm() -> bool:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var store := LocalStore.new(raw.block_id, out.path_join("save"))
	DirAccess.make_dir_recursive_absolute(out.path_join("save"))
	store.now_ms = func() -> int: return FIXED_MS
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = FIXED_MS - 8 * DAY
	seeded.grants = {"watering": FIXED_MS - 8 * DAY}
	seeded.level = 7
	seeded.coins = 500
	# The well's Timber and Stone (SEN-C-776 R24: 2 + 4, server/test/parcels/farm.test.ts), or placing it is refused.
	seeded.bag = {"hoe_starter": 1, "pail": 1, "blueprint_cottage": 1, "blueprint_well": 1, "wood": 2, "stone": 4}
	store._save(seeded, 1)
	# First opening: where the cottage, the well and the field go, by the game's own placement and tilling rules.
	var scene: Node = await _open_farm(raw, store)
	if scene == null: return false
	var farming: Node = scene.get_node("ParcelFarming")
	var data: Dictionary = scene._data
	var spawn := Vector2i(data.spawn)
	var cottage = await _place(scene, farming, "cottage", spawn)
	var well = await _place(scene, farming, "well", spawn)
	if cottage == null or well == null:
		printerr("style_shots: no room for the cottage or the well")
		return false
	var field := _field(scene, farming, spawn)
	if field.is_empty():
		printerr("style_shots: no room for the %dx%d field" % [FIELD.x, FIELD.y])
		return false
	# The field straight into the save (the stand-in's own format): tilled, sown and watered hours before FIXED_MS.
	var saved: Dictionary = store._load()
	var farm: Dictionary = saved.farm.duplicate(true)
	var rules := ParcelFarm.rules()
	for i in field.size():
		var key := ParcelFarm.key(field[i])
		farm.tilled.append(key)
		if i < RIPE.size():
			var watered := FIXED_MS - 2 * HOUR
			farm.crops[key] = {"crop": RIPE[i], "planted_at": watered - 60000, "watered_at": watered,
				"ripe_at": watered + int(rules.crops[RIPE[i]].grow_seconds) * 1000}
		elif i == RIPE.size():
			farm.crops[key] = {"crop": DRY, "planted_at": FIXED_MS - HOUR, "ripe_at": ParcelFarm.NEVER, "watered_at": null}
	store._save(farm, int(saved.version) + 1)
	scene.queue_free()
	for i in 3: await process_frame
	# Second opening, the one pictured: the save as a player would find it.
	scene = await _open_farm(raw, store)
	if scene == null: return false
	farming = scene.get_node("ParcelFarming")
	var crops: Dictionary = farming.farm.get("crops", {})
	report.farm = {"block_id": raw.block_id, "cottage": [cottage.x, cottage.y], "well": [well.x, well.y],
		"field": field.map(func(c: Vector2i): return [c.x, c.y]), "crops": crops.size(), "tilled": farming.farm.tilled.size(),
		"buildings": ParcelFarm.buildings_of(farming.farm).size(), "wild": farming.farm.get("wild", {}).size()}
	# The player stands still at the open cell nearest the home's middle; farm_1 looks at that middle, farm_2 further up
	# the yard (YARD_SHIFT of the way to the core's middle).
	var home := _home_middle(scene, field, cottage, well)
	var stand: Vector3 = scene._walk.point(_stand_cell(scene, field, home))
	scene._walk.position = stand
	scene._actor.position = stand
	scene._focus = home
	scene._zoom = FARM_YARD_ZOOM
	scene._place_camera()
	scene.set_process(false)   # the camera, the player and the key stay where they are put
	farming._marker.visible = false
	if not await _steady_rig(scene._rig): return false
	report.farm.stand = [stand.x, stand.z]
	var ok := await _shoot("farm_1_yard", scene._camera, _farm_marks(scene, farming, field))
	scene._focus = home.lerp(_core_middle(scene), YARD_SHIFT)
	scene._zoom = FARM_WIDE_ZOOM
	scene._place_camera()
	ok = await _shoot("farm_2_wide", scene._camera, _farm_marks(scene, farming, field)) and ok
	scene.queue_free()
	for i in 3: await process_frame
	return ok

func _open_farm(raw: Dictionary, store: RefCounted) -> Node:
	var scene: Node = (load(FARM_SCENE) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false, "error": ""}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): state.error = str(message))
	view.add_child(scene)
	while not state.ready and state.error == "": await process_frame
	if state.error != "":
		printerr("style_shots: the farm did not open: ", state.error)
		return null
	var farming: Node = scene.get_node("ParcelFarming")
	while farming.busy or not farming.loaded(): await process_frame
	return scene

## Places `type` unturned at the valid spot nearest `near` by the game's placement rule (Building.nearest, nothing
## cleared) and returns its corner cell, or null.
func _place(scene: Node, farming: Node, type: String, near: Vector2i) -> Variant:
	var obstacles: Dictionary = farming.obstacle_cells()
	var base := Building.base_of(ParcelFarm.rules().buildings[type])
	var at = Building.nearest(scene._data, near, base, Building.blocked(obstacles, farming.farm), farming.protected_path(),
		scene._walk_blocked(obstacles), 0, type)
	if at == null: return null
	var reply: Dictionary = await farming.send({"type": "place_building", "building": type, "x": at.x, "y": at.y,
		"rotation": 0}, 0.0, false)
	return at if reply.get("ok", false) else null

## The FIELD-sized block of tillable cells (core, off the path, buildings and the yard's props) whose middle is nearest
## `near`, in row order; [] when there is none.
func _field(scene: Node, farming: Node, near: Vector2i) -> Array[Vector2i]:
	var data: Dictionary = scene._data
	var taken := Building.blocked(farming.obstacle_cells(), farming.farm)
	var path: Dictionary = farming.protected_path()
	var best: Array[Vector2i] = []
	var best_d := INF
	for cell: Dictionary in data.cells:
		var at := Vector2i(int(cell.x), int(cell.y))
		var d := (Vector2(at) + Vector2(FIELD - Vector2i.ONE) * 0.5).distance_squared_to(Vector2(near))
		if d >= best_d: continue
		var block: Array[Vector2i] = []
		for y in FIELD.y:
			for x in FIELD.x:
				var c := at + Vector2i(x, y)
				if taken.has(c) or Space.till_refusal(data, path, farming.farm, c) != "": break
				block.append(c)
			if block.size() != (y + 1) * FIELD.x: break
		if block.size() == FIELD.x * FIELD.y:
			best = block
			best_d = d
	return best

## The open cell (the walk clear there, not in the field) whose centre is nearest `at`.
func _stand_cell(scene: Node, field: Array[Vector2i], at: Vector3) -> Vector2i:
	var best := field[-1] + Vector2i(0, 1)
	var best_d := INF
	for cell: Vector2i in scene._data.by_cell:
		if cell in field or not scene._walk.clear_cell(cell): continue
		var d: float = scene._walk.point(cell).distance_squared_to(at)
		if d < best_d or (d == best_d and (cell.y < best.y or (cell.y == best.y and cell.x < best.x))):
			best = cell
			best_d = d
	return best

## The middle of the box round the cottage's, the well's and the field's cells, on the ground.
func _home_middle(scene: Node, field: Array[Vector2i], cottage: Vector2i, well: Vector2i) -> Vector3:
	var rules := ParcelFarm.rules()
	var cells: Array[Vector2i] = field.duplicate()
	cells.append_array(Building.cells(cottage, Building.base_of(rules.buildings.cottage)))
	cells.append_array(Building.cells(well, Building.base_of(rules.buildings.well)))
	var box := AABB(scene._walk.point(cells[0]), Vector3.ZERO)
	for c in cells: box = box.expand(scene._walk.point(c))
	var mid := box.get_center()
	mid.y = 0.0
	return mid

## The mean of the core cells' centres, on the ground.
func _core_middle(scene: Node) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for cell: Vector2i in scene._data.by_cell:
		if scene._data.by_cell[cell].zone != "core": continue
		sum += scene._walk.point(cell)
		n += 1
	var mid := sum / float(maxi(n, 1))
	mid.y = 0.0
	return mid

## What the farm camera has in frame: the player, each building, the field's cells and the yard's trees.
func _farm_marks(scene: Node, farming: Node, field: Array[Vector2i]) -> Dictionary:
	var cam: Camera3D = scene._camera
	var marks := {"player": _in_frame(cam, scene._actor.position)}
	for b: Dictionary in ParcelFarm.buildings_of(farming.farm):
		marks[str(b.type)] = _in_frame(cam, Building.center(scene._walk, Building.at_of(b), Building.base_of(b), int(b.get("rotation", 0))))
	marks.field_cells = field.filter(func(c: Vector2i): return _in_frame(cam, scene._walk.point(c))).size()
	var trees := 0
	var in_view := 0
	for item: Dictionary in scene._plan.core_obstacles.layout:
		if item.role != "tree": continue
		trees += 1
		if _in_frame(cam, scene._walk.point(item.cell)): in_view += 1
	marks.core_trees = [in_view, trees]
	return marks

# ---------------------------------------------------------------- pier
func _pier() -> bool:
	var dir := out.path_join("save")
	var store := LocalStore.new(PIER_PARCEL, dir)
	store.now_ms = func() -> int: return FIXED_MS
	# Visited before (the Starter Rod given), so the way in has no gift toast; bait in the bag.
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"rod_starter": 1, "bait_worm": 3}, "welcomed_at": FIXED_MS - 8 * DAY, "coins": 120, "level": 2,
		"fishing": {"cast": null, "casts": 2, "caught": {}, "landed_at": null, "gifted_at": FIXED_MS - 8 * DAY,
			"bought": {"day": null, "counts": {}}, "last": null, "bites": 2}}), 1)
	var pier: Node3D = (load(PIER_SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PIER_PARCEL})
	pier.kit_mark_path = dir.path_join("pier_kit_mark.cfg")   # every run a first visit, as the last
	view.add_child(pier)
	while pier.farm.is_empty() or pier.busy: await process_frame
	for i in SETTLE_FRAMES: await process_frame
	pier.set_process(false)
	if not await _steady_rig(pier.actor.rig): return false
	pier._focus = pier.actor.position
	pier._zoom = 1.0
	pier._place_camera()
	var ok := await _shoot("pier_1_arrival", pier.cam, _pier_marks(pier))
	# Pulled out over the open edge's far half (the belvedere) and the bay, the player standing there.
	var edge: PackedVector2Array = pier.fish_edge
	var far := Vector2.ZERO
	for i in range(edge.size() / 2, edge.size()): far += edge[i]
	far /= float(edge.size() - edge.size() / 2)
	var stand: Vector3 = pier.walkable_point(Vector3(far.x, 0.0, far.y))
	pier.actor.position = stand
	pier._focus = stand
	pier._zoom = PIER_WIDE_ZOOM
	pier._place_camera()
	ok = await _shoot("pier_2_bay", pier.cam, _pier_marks(pier)) and ok
	report.pier = {"entrance": [pier.entrance.x, pier.entrance.z], "stand": [stand.x, stand.z], "water_y": pier.water_y}
	pier.queue_free()
	for i in 3: await process_frame
	return ok

## What the pier camera has in frame: the player, the open edge's points and the water's.
func _pier_marks(pier: Node3D) -> Dictionary:
	var cam: Camera3D = pier.cam
	var edge := 0
	for p: Vector2 in pier.fish_edge:
		if _in_frame(cam, Vector3(p.x, 0.0, p.y)): edge += 1
	var water := 0
	for p: Vector2 in pier.water_polygon:
		if _in_frame(cam, Vector3(p.x, pier.water_y, p.y)): water += 1
	return {"player": _in_frame(cam, pier.actor.position), "fish_edge": [edge, pier.fish_edge.size()],
		"water_outline": [water, pier.water_polygon.size()]}

# ---------------------------------------------------------------- capture
## The player the same every run: its parts merged again in slot order and its pose the idle clip's first frame.
## The rig merges the parts into one mesh in the order they finished loading on the loader's threads, which differs
## between runs, and with it how the hair's layers draw (up to 2/255 on a few pixels). Its clips cross-fade (PoseFade,
## SEN-C-606) from the pose drawn when the clip changed, which depends on when the parts and the clip came in, and with
## the clock stopped a fade never ends (up to 10/255 over the body). False when the merge does not settle.
func _steady_rig(rig: Node3D) -> bool:
	var defs: Dictionary = rig._loaded_defs
	var slots := defs.keys()
	slots.sort_custom(func(a, b): return str(a) < str(b))
	var sorted := {}
	for slot in slots: sorted[slot] = defs[slot]
	rig._loaded_defs = sorted
	rig.assembler.rebuild(rig, sorted)
	for i in 300:
		# The assembler's MERGED_NAME and UNMERGED_PREFIX (its class is not named here: a --script compiles before the
		# autoloads its dependencies name exist).
		if rig.skeleton.get_node_or_null("merged_mesh") != null \
				and not rig.skeleton.get_children().any(func(c): return String(c.name).begins_with("unmerged_mesh_")):
			var fade: Node = rig.skeleton.get_node_or_null("PoseFade")
			if fade != null: fade.set("_left", 0.0)
			var player := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
			if player == null or not player.has_animation(IDLE_CLIP):
				printerr("style_shots: the player has no %s clip" % IDLE_CLIP)
				return false
			player.stop()
			rig.skeleton.reset_bone_poses()
			player.play(IDLE_CLIP)
			player.seek(0.0, true)
			return true
		await process_frame
	printerr("style_shots: the player's parts did not merge")
	return false

func _in_frame(cam: Camera3D, p: Vector3) -> bool:
	return not cam.is_position_behind(p) and Rect2(Vector2.ZERO, view.get_visible_rect().size).has_point(cam.unproject_position(p))

## Hides the HUD and the camera's unseen warm-up children, lets the draw settle and saves the viewport's pixels.
func _shoot(name: String, cam: Camera3D, marks: Dictionary) -> bool:
	for layer in view.find_children("*", "CanvasLayer", true, false): (layer as CanvasLayer).visible = false
	for child in cam.get_children():
		if child is Node3D: (child as Node3D).visible = false
	for i in SETTLE_FRAMES: await process_frame
	var shot := {"camera": {"origin": _v(cam.global_position), "rotation_deg": _v(cam.global_rotation_degrees),
		"size": cam.size, "projection": "orthogonal" if cam.projection == Camera3D.PROJECTION_ORTHOGONAL else "perspective"},
		"in_frame": marks}
	if not headless:
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		var path := out.path_join(name + ".png")
		if image == null or image.save_png(path) != OK:
			printerr("style_shots: could not save ", path)
			return false
		shot.png = path.get_file()
		shot.size_px = [image.get_width(), image.get_height()]
		shot.sha256 = FileAccess.get_sha256(path)
	report.shots[name] = shot
	print("STYLE_SHOT %s %s" % [name, JSON.stringify(shot)])
	return true

static func _v(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]
