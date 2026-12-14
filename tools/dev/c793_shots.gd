extends SceneTree
## SEN-C-793 review captures, drawn by the product code against a local stand-in of the server's save (a scratch store;
## nothing goes to a server): on a real parcel (the pinned big yard, tests/dynamic_farm/fixtures/yard/p-0178001.json) the
## land's outline at the start (120), after Lv2's step (150) and with every step bought, each from the same camera;
## tilling and placing a building outside the land (the grey key `Outside land`, the red preview); and the map's parcel card with its
## land line.
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c793_shots.gd -- <out_dir>
## C793_CARD_ONLY=1 takes only the parcel cards.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Land = preload("res://modules/dynamic_farm/parcel_land.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const FARM := "res://tests/dynamic_farm/fixtures/yard/p-0178001.json"

var out := ""
var dir := "user://c793_shots_%d" % OS.get_process_id()
var scene: Node

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c793_shots"
	DirAccess.make_dir_recursive_absolute(out)
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func _run() -> void:
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FARM))
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now, "barn_corn": now}
	seeded.level = 2
	seeded.coins = 500
	seeded.bag = {"hoe_starter": 1, "pail": 1, "wood": 30, "stone": 30}
	if OS.get_environment("C793_CARD_ONLY") == "1":
		await _map_card()
		quit()
		return
	for steps in [0, 1, 7]:
		var store := LocalStore.new(raw.block_id, dir)
		var s := seeded.duplicate(true)
		if steps > 0: s.land_steps = steps
		store._save(s, 2)
		await _open(raw, store)
		var farming: Node = scene.get_node("ParcelFarming")
		print("LAND steps=%d area=%d rects=%s cells=%d" % [steps, ParcelFarm.land_area(ParcelFarm.rules(), farming.farm, scene.core_cells()),
			farming.land_rects, (scene._data.get("land_zone", {}) as Dictionary).size()])
		_frame_land(farming.land_rects, 2.2 if steps < 7 else 3.2)
		await _frames(20)
		await _shot("c793_land_%d_steps" % steps)
		if steps == 0: await _outside(farming)
		await _close()
		for n in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(n))
	await _map_card()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	quit()

## The camera over the land's middle, zoomed out to its widest.
func _frame_land(rects: Array, zoom: float) -> void:
	if rects.is_empty(): return
	var box: Rect2i = rects[0]
	for r: Rect2i in rects: box = box.merge(r)
	var mid := Vector2(box.get_center())
	var at: Vector3 = scene._walk.point(Vector2i(int(mid.x), int(mid.y)))
	# The camera eases onto the player while idle: the player stands in the land's middle.
	scene._actor.position = at
	scene._walk.position = at
	scene._focus = at
	scene.zoom_by(zoom / scene.zoom())

## Tilling a free cell outside the land: the key greys `Outside land`; then a well's preview there is refused.
func _outside(farming: Node) -> void:
	var zone: Dictionary = scene._data.land_zone
	var cell := Vector2i(-1, -1)
	var best := 1 << 30
	var box: Rect2i = farming.land_rects[0]
	var mid := Vector2(box.get_center())
	for c: Dictionary in scene._data.cells:
		var at := Vector2i(int(c.x), int(c.y))
		if c.zone != "core" or zone.has(at) or farming._obstacles.has(at) or farming.protected_path().has(at): continue
		var d := int((Vector2(at) - mid).length_squared())
		if d < best:
			best = d
			cell = at
	farming.pick(cell)
	await _frames(20)
	print("OUTSIDE cell=%s refusal=%s key=%s" % [cell, farming.current.get("refusal", ""), farming.refusal_line(farming.current)])
	await _shot("c793_till_outside")
	farming.pick(Vector2i(-1, -1))
	scene.open_book()
	await _frames(4)
	if scene._book != null and scene._book.keys.has("well"):
		scene._book.keys["well"].pressed.emit()
		await _frames(4)
		var p = scene._placement
		if p != null:
			p.move_to(cell)
			await _frames(20)
			print("PLACE outside reason=%s" % p.reason)
			await _shot("c793_place_outside")
			p._bar.cancelled.emit()
			await _frames(10)

func _open(raw: Dictionary, store: RefCounted) -> void:
	scene = (load("res://scenes/dynamic_farm/dynamic_farm.tscn") as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)

func _close() -> void:
	scene.queue_free()
	await _frames(4)

## The map page without its native map (as test_claim_controller.gd builds it): a free parcel selected, its card open.
func _map_card() -> void:
	var T: GDScript = load("res://tests/dynamic_farm/test_claim_controller.gd")
	var server = load("res://modules/dynamic_farm/map/fake_parcel_server.gd").new()
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector = T.Selector.new()
	root.add_child(selector)
	page._selector = selector
	page._camera = load("res://modules/dynamic_farm/map/geo_native_camera.gd").new()
	page.add_child(page._camera)
	page._framed = true
	page._area_generation = selector.generation
	var claims = load("res://modules/dynamic_farm/map/claim_controller.gd").new()
	claims.api = load("res://modules/dynamic_farm/map/claim_api.gd").new(server.client("shots"))
	claims.bridge = T.Native.new()
	root.add_child(claims)
	page._claims = claims
	claims.changed.connect(page._render)
	await claims.start()
	claims.reselect = false
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", true)
	for core in [717, 455, 1141]:
		var id := "p-A"
		selector.selection = Fixture.metadata(id)
		selector.selection.block_id = id
		selector.selection.core_cell_count = core
		selector.selection.cell_count = core
		page._render()
		await _frames(20)
		# No native map under this page: what covers the map while it loads is hidden, the card's own layer kept.
		var ui: Node = page._card
		while ui.get_parent() != page: ui = ui.get_parent()
		for c in page.get_children(): if c is CanvasItem and c != ui: c.visible = false
		await _frames(4)
		print("CARD core=%d land=%s visible=%s rect=%s" % [core, page._card_land.text, page._card.is_visible_in_tree(), page._card.get_global_rect()])
		await _shot("c793_parcel_card_%d" % core)
	page.queue_free()
	await _frames(4)
