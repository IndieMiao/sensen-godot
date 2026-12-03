extends SceneTree
## C-391 captures (SEN-C-327 D-819 4A, 4B, 4C, 4F; the visitor's side) on fakes, not the server: the server's answers
## are handed in and the room's socket is a recorder (its roster and one frame handed in). Desktop renders of scripted
## state; not touch, server or device evidence. The map has no native map view here (its background stays empty).
##   1 the map card of another player's parcel: Visit farm (4A)
##   2 / 3 the map after Visit farm: full, then can't visit (4B; the card then offers Preview in 3D)
##   4 the visited farm (4C): no key, bar, bag, Energy or coins; the people pill left of the place chip; the owner Mia
##     beside the visitor with the house before her name
##   5 the pill's drawer: Mia's farm
##   6 back on the map: The visit has ended (4F)
## A still of the map art stands behind the map's UI (map_ui_shots.gd's). Run with a display (or a virtual one) and
## SENSEN_OFFLINE=1; Net's address is set to a closed local port, so nothing here reaches a server.
##   SENSEN_OFFLINE=1 godot --path . --resolution 360x780 --script res://tools/dev/dynamic_farm/visit_shots.gd -- <out>
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const FarmData = preload("res://modules/dynamic_farm/farm_data.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const ClaimApi := preload("res://modules/dynamic_farm/map/claim_api.gd")
const FakeServer := preload("res://modules/dynamic_farm/map/fake_parcel_server.gd")
const CameraInput := preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const OWNER := "h-mia-0001"
const MAP_STILL := "res://assets/ui/backgrounds/map-social.png"
var out := ""
var Visit: GDScript

class Selector extends Node:
	signal changed
	var selection := {}
	var busy := false
	var map_ready := true
	var generation := 4
	var message := ""
	var manifest := {"native_map": {"minzoom": 16}, "dataset_version": "r8"}
	var _options: Array = []
	var config := {}
	func open_farm(_release := "") -> void: pass
	func home_release(claimed: String) -> String: return claimed
	func select_home(_id: String, _release: String) -> void: pass
	func tap(_point: Vector2, _zoom: float) -> void: pass
	func pause() -> void: pass
	func activate() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	Visit = load("res://modules/dynamic_farm/parcel_visit.gd")
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", true)
	var net: Node = root.get_node("Net")
	net.client.base_url = "http://127.0.0.1:9/v1"   # never a server: the answers below are handed in
	await _map_shots()
	await _farm_shots()
	quit(0)

func _map_page() -> Array:
	var server := FakeServer.new()
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera); page.move_child(page._camera, 0)
	var still := TextureRect.new()
	still.texture = load(MAP_STILL)
	still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	still.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	still.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_child(still); page.move_child(still, 1) # over the camera's backdrop, under the UI
	page._framed = true; page._area_generation = selector.generation
	var net: Node = root.get_node("Net")
	net.client.token = "token-of-leo"   # signed in: Visit farm is offered
	net.account.token = "token-of-leo"; net.account.user_id = "u-leo"; net.account.display_name = "Leo"
	var claims := Claims.new(); claims.api = ClaimApi.new(server.client("fake-a")); claims.bridge = MapBridge.new()
	root.add_child(claims)
	page._claims = claims; claims.changed.connect(page._render)
	await claims.start()
	var taken := _taken_id()
	selector.selection = Fixture.metadata(taken); selector.selection.block_id = taken
	page._render()
	await _frames(4)
	return [page, selector, claims]

func _map_shots() -> void:
	var made := await _map_page()
	var page = made[0]
	await _shot("1-map-visit-farm")
	var answer := {"now": {"ok": true, "status": 403, "json": {"ok": false, "code": "VISIT_FULL"}}}
	page.visit_request = func(_path: String) -> Dictionary: return answer.now
	await page._visit()
	await _frames(20)
	await _shot("2-map-full")
	answer.now = {"ok": true, "status": 403, "json": {"ok": false, "code": "VISIT_UNAVAILABLE"}}
	await page._visit()
	await _frames(20)
	await _shot("3-map-cant-visit")
	for n in made: n.queue_free()
	await _frames(2)

func _farm_shots() -> void:
	var raw := Fixture.farm()
	var data := FarmData.decode(raw)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var at := _free_block(data)
	var cottage := {"model": "cottage", "x": at.x, "y": at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var tilled: Array = []
	var crops := {}
	var path := Space.protected_path(data)
	var row := 0
	for cell: Dictionary in data.cells:
		var c := Vector2i(cell.x, cell.y)
		if data.by_cell[c].zone != "core" or path.has(c) or (c - at).length() < 6 or (c - data.spawn).length() > 6: continue
		var key := ParcelFarm.key(c)
		tilled.append(key)
		crops[key] = {"crop": "crop_carrot", "planted_at": now - 30000, "watered_at": now - 30000, "ripe_at": now + 30000 * (row % 3)}
		row += 1
		if row >= 6: break
	var farm := {"v": ParcelFarm.STATE_VERSION, "level": 2, "buildings": [cottage.merged({"id": 1, "type": "cottage"})],
		"house": cottage, "cleared": [], "tilled": tilled, "crops": crops, "drops": [], "gathered": {}}
	var view := {"ok": true, "room": "df-farm:sf:" + raw.block_id, "visitors": 8, "owner": {"handle": OWNER, "name": "Mia"},
		"parcel": {"community_id": "sf", "layer": 1, "parcel_id": raw.block_id, "dataset_version": raw.dataset_version,
			"center": [-122.45, 37.73], "farm": farm}, "server_time": now}
	root.get_node("Net").client.token = ""   # the room below is a recorder, never the farm scene's own connection
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "visit": view})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	var o := P0Online.new()
	o.transport = func(_m: Dictionary): pass
	scene._build_visits(null, o)
	var room: Node = scene.visits
	o._message(JSON.stringify({"t": "joined", "epoch": 3, "self": 1, "room": 1, "capacity": 9}))
	o._message(JSON.stringify({"t": "roster", "members": [{"id": 1, "player": "h-leo-0002", "name": "Leo",
		"appearance": {}}, {"id": 2, "player": OWNER, "name": "Mia", "appearance": {}}]}))
	var wire: Vector3 = o.source.call().position
	o._frame(_frame(1, 3, [{"id": 2, "x": wire.x + 1.4, "z": wire.z - 0.6}]))
	await _frames(90)
	await _shot("4-visiting-mia-farm")
	room.open_people()
	await _frames(40)
	await _shot("5-drawer-mias-farm")
	room.close()
	o._message(JSON.stringify({"t": "departed", "code": "VISIT_ENDED"}))
	await _frames(2)
	scene.queue_free()
	await _frames(2)
	var made := await _map_page()
	made[0].show_toast(Visit.take_notice())
	await _frames(20)
	await _shot("6-map-visit-ended")
	for n in made: n.queue_free()

static func _frame(tick: int, epoch: int, members: Array) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(12 + 26 * members.size())
	b.encode_u16(0, 1)
	b.encode_u32(2, tick)
	b.encode_u32(6, epoch)
	b.encode_u16(10, members.size())
	for i in members.size():
		var m: Dictionary = members[i]
		var at := 12 + i * 26
		b.encode_u16(at, int(m.id))
		b.encode_float(at + 2, float(m.x))
		b.encode_float(at + 6, float(m.z))
		b.encode_float(at + 10, 0.6)
		b[at + 18] = 0
		b.encode_u32(at + 20, 1)
	return b

func _free_block(data: Dictionary) -> Vector2i:
	var path := Space.protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 5:
			for dx in 3:
				var c := at + Vector2i(dx, dy - 2)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)

func _taken_id() -> String:
	var n := 0
	while true:
		n += 1
		var id := "p-%d" % (5402000 + n)
		if id.hash() % 3 == 0: return id
	return ""

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null: return
	image.save_png(out.path_join("C-391-%s.png" % name))
	print("SHOT ", name)
