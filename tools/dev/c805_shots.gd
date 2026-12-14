extends SceneTree
## SEN-C-805 review captures: the map page's free re-pick after the farm wipe, drawn by the product code against the
## in-memory stand-in server (fake_parcel_server.gd; nothing goes to a server) without the native map, as
## test_claim_controller.gd builds the page: the question as the home is framed, the home's card while it lasts, the hint
## and a free starter-zone house while choosing, the move's confirm and the celebration.
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c805_shots.gd -- <out_dir>
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")

var out := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c805_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	await _frames(12)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func _run() -> void:
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	var T: GDScript = load("res://tests/dynamic_farm/test_claim_controller.gd")
	var server = load("res://modules/dynamic_farm/map/fake_parcel_server.gd").new()
	server.nicknames["shots"] = "Ann"
	var ids: Array = [] # Parcels the stand-in leaves free (as test_claim_controller.gd's _free_ids).
	var n := 0
	while ids.size() < 3:
		n += 1
		if ("p-%d" % (3139000 + n)).hash() % 3 != 0: ids.append("p-%d" % (3139000 + n))
	server.zone = {"id": "north-beach", "name": "North Beach", "community_id": "sf", "dataset_version": "x",
		"boundary": [[-122.409202, 37.800444], [-122.406038, 37.800839], [-122.405498, 37.79802], [-122.408632, 37.797627], [-122.409202, 37.800444]],
		"center": [-122.4074, 37.7992], "zoom": 17, "parcel_ids": ids}
	server.claims[ids[0]] = {"player": "shots", "center": [-122.4074, 37.7992]}
	server.repick["shots"] = true
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", true)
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
	claims.claimed.connect(page._celebrate)
	await claims.start()
	page._render()
	# No native map under this page: only the HUD is drawn.
	for c in page.get_children(): if c is CanvasItem and c != page._hud: c.visible = false
	await _shot("c805_1_question")
	page._close_repick()
	selector.selection = Fixture.metadata(ids[0]); selector.selection.block_id = ids[0]
	page._render()
	await _shot("c805_2_home_card")
	page._start_repick()
	selector.selection = {}
	page._render()
	await _shot("c805_3_choosing_hint")
	selector.selection = Fixture.metadata(ids[2]); selector.selection.block_id = ids[2]
	page._render()
	await _frames(20)
	page._render()
	await _shot("c805_4_free_house")
	page._claim.pressed.emit()
	await _shot("c805_5_move_confirm")
	page._claim_selection()
	await _frames(20)
	page._render()
	await _shot("c805_6_moved")
	print("C805 home=%s old=%s repick=%s" % [claims.mine.parcel_id, claims.status(ids[0]), claims.repick])
	quit()
