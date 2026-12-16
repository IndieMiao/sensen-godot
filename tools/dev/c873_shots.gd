extends SceneTree
## SEN-C-873 review captures, drawn by the product code against a local stand-in of the server (nothing goes to a server):
## the map's top bar with its coins capsule before buying a second parcel, right after the buy and right after giving it
## up, without entering the farm. No native map under the page (the map's own area stays blank).
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c873_shots.gd -- <out_dir>
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")

var out := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c873_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n: await process_frame

## No native map under this page: what covers the map while it loads is hidden; the top bar's and the card's layers kept.
func _uncover(page: Control) -> void:
	var keep: Array = []
	for node: Node in [page._coins, page._card]:
		while node != null and node.get_parent() != page: node = node.get_parent()
		if node != null: keep.append(node)
	for c in page.get_children(): if c is CanvasItem and not keep.has(c): c.visible = false

func _shot(name: String, page: Control) -> void:
	await _frames(10)
	_uncover(page)
	await _frames(10)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " coins=", page._coins.label.text, " visible=", page._coins.visible, " ", img.get_size())

func _run() -> void:
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	var net = root.get_node_or_null("Net")
	if net == null:
		push_error("Net autoload missing"); quit(1); return
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", true)
	ProjectSettings.set_setting("sensen/dynamic_farm/local_farm_save", false)
	ParcelCoins.forget()
	var dataset := "sf-c873"
	var farm := {"v": 1, "house": {"x": 4, "y": 4, "width": 3, "depth": 3, "rotation": 0}, "cleared": [], "tilled": [],
		"crops": {}, "bag": {"wood": 40, "stone": 40}, "welcomed_at": 0, "coins": 6200, "level": 6}
	var home := {"parcel_id": "p-8730001", "dataset_version": dataset, "center": [-122.4101, 37.7801], "farm": farm, "farm_version": 3}
	var second := "p-8730002"
	var plots := [{"parcel_id": home.parcel_id, "dataset_version": dataset, "center": home.center, "nth": 0}]
	var transport := func(method: String, url: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		var path := url.trim_prefix("https://c873.shots/v1")
		var at := int(Time.get_unix_time_from_system() * 1000.0)
		if method == "GET" and (path.begins_with("/parcels/mine?parcel_id=") or path == "/parcels/mine"):
			return ApiClient.Response.new(true, 200, {"parcel": home.duplicate(true), "plots": plots.duplicate(true), "server_time": at})
		if path.begins_with("/parcels/starter-zone"): return ApiClient.Response.new(true, 200, {"enabled": false})
		if method == "POST" and path == "/parcels/mine/plots":
			home.farm.coins = int(home.farm.coins) - 5000; home.farm.bag = {}; home.farm_version = int(home.farm_version) + 1
			plots.append({"parcel_id": second, "dataset_version": dataset, "center": home.center, "nth": 1, "line": {"id": "crab_pots", "item": "crab", "per_day": 20}})
			var bought := {"parcel_id": second, "dataset_version": dataset, "center": home.center, "farm": {"coins": 0}, "farm_version": 1}
			return ApiClient.Response.new(true, 201, {"parcel": bought, "plots": plots.duplicate(true), "server_time": at})
		if method == "POST" and path == "/parcels/mine/plots/abandon":
			home.farm.coins = int(home.farm.coins) + 1000; home.farm_version = int(home.farm_version) + 1
			plots.resize(1)
			return ApiClient.Response.new(true, 200, {"abandoned": {"community_id": "sf", "layer": 0, "parcel_id": second},
				"refund": {"coins": 1000, "items": {}}, "parcel": home.duplicate(true), "plots": plots.duplicate(true), "server_time": at})
		return ApiClient.Response.new(true, 404, {"code": "NOT_FOUND"})
	net.use_transport(transport, "https://c873.shots/v1", "user://c873_shots_account.json")
	var T: GDScript = load("res://tests/dynamic_farm/test_claim_controller.gd")
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector = T.Selector.new(); root.add_child(selector)
	page._selector = selector
	page._camera = load("res://modules/dynamic_farm/map/geo_native_camera.gd").new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	var claims = load("res://modules/dynamic_farm/map/claim_controller.gd").new()
	claims.api = load("res://modules/dynamic_farm/map/claim_api.gd").new(net.client, dataset)
	claims.bridge = T.Native.new()
	root.add_child(claims)
	page._claims = claims; claims.changed.connect(page._render)
	page._bridge = T.OpaqueBridge.new()
	await claims.start()
	page._render()
	var deadline := Time.get_ticks_msec() + 5000
	while not page._coins.visible and Time.get_ticks_msec() < deadline: await process_frame
	selector.selection = Fixture.metadata(second); selector.selection.block_id = second
	page._render()
	await _shot("c873_1_before_buy", page)
	await page._buy("crab_pots")
	deadline = Time.get_ticks_msec() + 5000
	while page._coins.label.text != "1200" and Time.get_ticks_msec() < deadline: await process_frame
	page._render()
	await _shot("c873_2_after_buy", page)
	await page._plot_give_up_now(second)
	deadline = Time.get_ticks_msec() + 5000
	while page._coins.label.text != "2200" and Time.get_ticks_msec() < deadline: await process_frame
	page._render()
	await _shot("c873_3_after_give_up", page)
	page._bridge = null
	page.queue_free(); selector.queue_free(); claims.queue_free()
	await _frames(4)
	if FileAccess.file_exists("user://c873_shots_account.json"): DirAccess.remove_absolute("user://c873_shots_account.json")
	quit()
