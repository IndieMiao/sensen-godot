extends SceneTree
## C-391: visiting another player's farm, the visitor's side (SEN-C-305 §2.3; C-327 D-819 4A, 4B, 4C, 4F; C-327#33's
## copy). Headless, on fakes only: the server's answers are handed in (parcel_visit.gd `request`, the map's
## `visit_request`) and the room's socket is a recorder (P0Online.transport, its messages and frames handed in). Fake
## data proves the client logic, not a real visit, a server or a device.
## 1. The view (`GET /parcels/visit`): let in, full, can't visit (one answer for visits off and a block), lost, another
##    parcel's; the lines each says; the read-only store.
## 2. The farm, visited: drawn as its owner sees it (the cottage, the field and its carrot) with none of the farm's
##    controls (no key, quick bar, bag, Energy, coins, tasks, cottage door); a tap picks nothing; nothing is sent; the
##    player walks, with the stick and (C-604) the arrow keys, whose other keys find nothing to press. Its room: the people pill left of the place chip counts the room, the owner's tag has the house, the
##    drawer is `Mia's farm`, positions go out from the grid's corner; the room refusing (full, can't visit) or ending
##    the visit goes back to the map with the line to say. SEN-C-598: the visitor's own phone button, at the farm's place,
##    on their own save (their tasks, not the owner's); Back closes its phone first; open, the arrow keys walk no one
##    (SEN-C-643).
## 3. The map: another player's card offers Visit farm (signed in, in a package that enters one's own farm), its key
##    shows • • • while the server answers; full and can't visit stay on the map and say so (can't visit: Preview in 3D
##    for a while); let in, the farm is read from its owner's release and opens as a visit; back on the map the line a
##    visit left is said once.
##   godot --headless --path . --script res://tests/dynamic_farm/test_farm_visit.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const FarmData = preload("res://modules/dynamic_farm/farm_data.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const Keys = preload("res://tests/dynamic_farm/keys_fixture.gd")
const Claims := preload("res://modules/dynamic_farm/map/claim_controller.gd")
const ClaimApi := preload("res://modules/dynamic_farm/map/claim_api.gd")
const FakeServer := preload("res://modules/dynamic_farm/map/fake_parcel_server.gd")
const SafetyApi := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const CameraInput := preload("res://modules/dynamic_farm/map/geo_native_camera.gd")
const ParcelCoins := preload("res://modules/dynamic_farm/parcel_coins.gd")
const PhoneKey := preload("res://scenes/dynamic_farm/phone_key.gd")
const Tasks := preload("res://modules/dynamic_farm/parcel_tasks.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
const OWNER := "h-mia-0001"
var Visit: GDScript
var FarmRoom: GDScript
var checks := 0
var failures := 0

class Router extends Node:
	var opened: Array = []
	func open_instance(path: String, args: Dictionary, _hold := Callable()) -> void: opened.append([path, args])
	func top_instance() -> Node: return null
	func pop_instance() -> void: pass
class OpaqueBridge extends MapBridge:
	func supports_surface_opacity() -> bool: return true
	func set_map_occlusion_color(_rgb: String) -> bool: return true
	func set_godot_surface_opaque(_opaque: bool) -> bool: return true
class Selector extends Node:
	signal changed
	var selection := {}
	var busy := false
	var map_ready := true
	var parcels := true # SEN-C-884: the map has parcel layers (as on Android)
	var generation := 4
	var message := ""
	var manifest := {"native_map": {"minzoom": 16}, "dataset_version": "r8"}
	var _options: Array = []
	var opened := 0
	var releases_opened: Array = []
	var releases := {}
	func open_farm(release := "") -> void: opened += 1; releases_opened.append(release)
	func home_release(claimed: String) -> String: return claimed if releases.has(claimed) else str(manifest.get("dataset_version", ""))
	func select_home(_id: String, _release: String) -> void: pass
	var config := {}
	func tap(_point: Vector2, _zoom: float) -> void: pass
	func pause() -> void: pass
	func activate() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)
	else: print("PASS ", label)

func _wait_for(cond: Callable, secs := 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

func _run() -> void:
	Visit = load("res://modules/dynamic_farm/parcel_visit.gd")
	FarmRoom = load("res://scenes/dynamic_farm/farm_room.gd")
	await _api()
	await _scene()
	await _map()
	print("FARM_VISIT_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## A visitor's view as the server writes it (C-390 visitorFarm: no bag, coins, Energy, board, kitchen …).
static func view_of(block_id: String, dataset: String, farm: Dictionary, name: Variant = "Mia") -> Dictionary:
	return {"ok": true, "room": "df-farm:sf:" + block_id, "visitors": 8, "owner": {"handle": OWNER, "name": name},
		"parcel": {"community_id": "sf", "layer": 1, "parcel_id": block_id, "dataset_version": dataset, "center": [-122.45, 37.73],
			"farm": farm}, "server_time": int(Time.get_unix_time_from_system() * 1000.0)}

# ---------------------------------------------------------------- 1. the view
func _api() -> void:
	var farm := {"v": ParcelFarm.STATE_VERSION, "level": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}}
	var answers := {}
	var paths: Array = []
	var api = Visit.new(null, "sf-r8")
	api.request = func(path: String) -> Dictionary:
		paths.append(path)
		return answers.now
	answers.now = {"ok": true, "status": 200, "json": view_of("p-A", "sf-r8", farm)}
	var r: Dictionary = await api.view("p-A")
	_check(r.ok and r.view.room == "df-farm:sf:p-A" and paths.back() == "/parcels/visit?dataset_version=sf-r8&parcel_id=p-A",
		"let in: the view of p-A from GET /parcels/visit?dataset_version&parcel_id (%s)" % paths.back())
	answers.now = {"ok": true, "status": 403, "json": {"ok": false, "code": "VISIT_FULL"}}
	r = await api.view("p-A")
	_check(not r.ok and r.code == "VISIT_FULL", "full: VISIT_FULL")
	answers.now = {"ok": true, "status": 403, "json": {"ok": false, "code": "VISIT_UNAVAILABLE"}}
	r = await api.view("p-A")
	_check(not r.ok and r.code == "VISIT_UNAVAILABLE", "visits off or a block: VISIT_UNAVAILABLE")
	answers.now = {"ok": false, "status": 0, "json": {}}
	r = await api.view("p-A")
	_check(not r.ok and r.code == "NETWORK", "nothing came back: NETWORK")
	answers.now = {"ok": true, "status": 200, "json": view_of("p-B", "sf-r8", farm)}
	r = await api.view("p-A")
	_check(not r.ok and r.code == "SCHEMA", "a view of another parcel is not taken")
	answers.now = {"ok": true, "status": 404, "json": {"message": "Route GET:/v1/parcels/visit not found", "error": "Not Found",
		"statusCode": 404}}
	r = await api.view("p-A")
	_check(not r.ok and r.code == "", "a server without the visits (404, C-432): a failure with no code")
	_check(Visit.refusal_line("VISIT_FULL", "Mia") == "Mia's farm is full · try again later"
		and Visit.refusal_line("VISIT_UNAVAILABLE", "Mia") == "Can't visit this farm right now",
		"the lines: full, can't visit (C-327#33)")
	_check(Visit.refusal_line("NETWORK", "Mia") == "Couldn't visit. Try again."
		and Visit.refusal_line("", "Mia") == "Couldn't visit. Try again."
		and Visit.refusal_line("SCHEMA", "Mia") == "Couldn't visit. Try again.",
		"any other failure (no network, a 404, a timeout, not a view): C-432#21's line")
	_check(Visit.FARM_TITLE % "Mia" == "Mia's farm" and Visit.ENDED_LINE == "The visit has ended" and Visit.VISIT_FARM == "Visit farm",
		"the drawer's title, the end's line and the key (C-327#33)")
	_check(Visit.owner_name(view_of("p-A", "sf-r8", farm, null)) == "Traveller h-mi", "an owner without a name: Traveller and the handle's first four")
	var store = Visit.Store.new(view_of("p-A", "sf-r8", farm))
	var entered: Dictionary = store.enter()
	_check(entered.ok and ParcelFarm.normalize(entered.farm).size() > 0 and int(entered.farm.get("coins", 0)) == 0 and (entered.farm.bag as Dictionary).is_empty(),
		"the store opens the view's farm (no bag or coins of the owner's)")
	var sent: Dictionary = store.send(0, [{"type": "till", "cell": "1,1"}])
	_check(not sent.ok and sent.code == "VISIT_READ_ONLY", "the store sends nothing: every command is refused here")
	_check(Visit.take_notice() == "" , "no notice before one is left")
	Visit.leave_notice("The visit has ended")
	_check(Visit.take_notice() == "The visit has ended" and Visit.take_notice() == "", "a notice is taken once")

# ---------------------------------------------------------------- 2. the farm, visited
func _scene() -> void:
	var raw := Fixture.farm()
	var data := FarmData.decode(raw)
	var at := _free_block(data)
	var crop_cell := _crop_cell(data, at)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var cottage := {"model": "cottage", "x": at.x, "y": at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var key := ParcelFarm.key(crop_cell)
	var farm := {"v": ParcelFarm.STATE_VERSION, "level": 2, "buildings": [cottage.merged({"id": 1, "type": "cottage"})], "house": cottage,
		"cleared": [], "tilled": [key], "crops": {key: {"crop": "crop_carrot", "planted_at": now - 1000, "watered_at": now - 1000,
		"ripe_at": now + 600000}}, "drops": [], "gathered": {}}
	var view := view_of(raw.block_id, raw.dataset_version, farm)
	var net: Node = root.get_node("Net")
	net.client.token = ""
	ParcelCoins.forget()
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	# SEN-C-598: the visitor's own save (a first visit's, Build Cottage current) for their phone button, as the map hands it.
	var own := ParcelFarm.normalize(ParcelFarm.empty_state().merged({"welcomed_at": now, "bag": {"blueprint_cottage": 1}}, true))
	PhoneKey.record_path = "user://test_farm_visit_phone_%d.json" % OS.get_process_id()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "visit": view,
		PhoneKey.ARG: PhoneKey.save_arg("p-visitor-home", own, now)})
	var state := {"ready": false, "back": 0}
	scene.preview_ready.connect(func(_s): state.ready = true)
	scene.back_requested.connect(func(): state.back += 1)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 40.0), "the visited farm opens")
	var farming: Node = scene.get_node_or_null("ParcelFarming")
	_check(farming != null and farming.visiting, "it is drawn by the farm's own drawing, visiting")
	_check(await _wait_for(func(): return farming.loaded()), "the view's farm is applied")
	for i in 3: await process_frame
	_check(scene.building_node(1) != null, "the owner's cottage stands on the farm")
	_check(farming.farm.crops.has(key) and farming._crop_art.get_child_count() > 0, "the owner's field and carrot are drawn")
	_check(not farming._ui.visible and not farming._keys.is_visible_in_tree() and not farming._bar.is_visible_in_tree()
		and not farming.phone_button.is_visible_in_tree(), "no action key, quick bar, bag or phone")
	_check(farming.energy_chip.get_parent() != scene._header and not farming.energy_chip.is_visible_in_tree()
		and farming.task_button.get_parent() != scene._header and not farming.task_button.is_visible_in_tree(),
		"no Energy or task button in the top bar")
	_check(not scene._coins_capsule.visible, "no coins before the visitor's own save was read (the owner's are never shown)")
	# SEN-C-623 (design SEN-C-622 图 4, owner SEN-Q-971): the visitor's own coins, from their own save's last reply, in the
	# farm's coins slot (the top bar's last key, right edge 8 from the screen's); they follow the next reply.
	ParcelCoins.publish(345, ParcelCoins.current_user(), "p-visitor-own", 7)
	await process_frame
	await process_frame
	var slot: Rect2 = scene._coins_capsule.get_global_rect()
	var screen_w: float = scene.get_viewport().get_visible_rect().size.x
	_check(scene._coins_capsule.visible and scene._coins.text == "345" and scene._coins_capsule.get_parent() == scene._header
		and scene._coins_capsule.get_index() == scene._header.get_child_count() - 1 and is_equal_approx(slot.end.x, screen_w - 8.0),
		"visiting, the farm's coins slot shows the visitor's own coins (%s at %s)" % [scene._coins.text, slot])
	ParcelCoins.publish(300, ParcelCoins.current_user(), "p-visitor-own", 8)
	_check(await _wait_for(func(): return scene._coins.text == "300", 3.0), "… and follows their own save's next reply")
	_check(scene._door == null, "no cottage door")
	# SEN-C-598 (D-1630 frame 6): the visitor's own phone button, at the farm's place, on their own save.
	var phone_key: Control = scene.phone_key
	var screen_size: Vector2 = scene._canvas.get_viewport().get_visible_rect().size
	_check(phone_key != null and phone_key.get_parent() == scene._canvas and phone_key.button.is_visible_in_tree()
		and phone_key.button.get_global_rect().is_equal_approx(Rect2(screen_size.x - PhoneKey.COLUMN_W,
			screen_size.y - PhoneKey.FARM_BOTTOM - UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN, UiTokens.SIZE_TOUCH_MIN)),
		"the visitor's own phone button, at the farm's place")
	_check(phone_key.block_id == "p-visitor-home" and phone_key.farm == own and phone_key.button.badge, "on the visitor's own save, its dot")
	# SEN-C-623 × SEN-C-598: the coins capsule (under the bar at the right) and the phone button (bottom right) both show, apart.
	_check(phone_key != null and phone_key.button.is_visible_in_tree() and scene._coins_capsule.is_visible_in_tree()
		and not phone_key.button.get_global_rect().intersects(slot), "the coins and the phone button both show, apart (coins %s, phone %s)"
		% [slot, phone_key.button.get_global_rect() if phone_key != null else Rect2()])
	phone_key.open_phone()
	await create_timer(0.3).timeout
	_check(phone_key.phone_open() and phone_key.phone.tasks == Tasks.rows(own, phone_key.server_now())
		and phone_key.phone.tasks != Tasks.rows(farming.farm, phone_key.server_now()), "its phone lists the visitor's own tasks, not the owner's")
	_check(not scene.can_emote() and scene.close_modal() and not phone_key.phone_open() and state.back == 0, "Back closes it first, the visit stays")
	DirAccess.remove_absolute(PhoneKey.record_path)
	_check(not farming._marker_shown, "no target cell is marked")
	farming.pick(crop_cell)
	_check(farming.picked == null, "a tap on the field picks nothing")
	var before: Dictionary = farming.farm.duplicate(true)
	var sent: Dictionary = await farming.send({"type": "harvest", "cell": key})
	_check(not sent.get("ok", true) and str(sent.get("code", "")) == "VISIT_READ_ONLY" and farming.farm == before,
		"a command is refused here and the farm is unchanged")
	_check(scene.visits == null, "no account: no room, the farm is the player's alone")
	var from: Vector3 = scene.player_position()
	scene._movement = Vector2(1, 0)
	for i in 12: await process_frame
	scene._movement = Vector2.ZERO
	_check(scene.player_position().distance_to(from) > 0.2, "the visitor walks (%.2f m)" % scene.player_position().distance_to(from))
	# C-604: the keyboard walks the visitor too; the farm's own keys find nothing to press here.
	from = scene.player_position()
	Keys.push(root, KEY_UP, true)
	for i in 12: await process_frame
	Keys.push(root, KEY_UP, false)
	await process_frame
	var keyed: float = scene.player_position().distance_to(from)
	for code in [KEY_SPACE, KEY_1, KEY_B, KEY_TAB]: Keys.tap(root, code)
	await process_frame
	_check(keyed > 0.2 and scene._movement == Vector2.ZERO and not farming.bag_open() and not farming.phone_open()
		and not farming._key.is_held(), "the arrow keys walk the visitor (%.2f m); Space, 1, B and Tab do nothing here" % keyed)
	# SEN-C-643: the visitor's own phone open, the arrow keys walk no one under it; closed, they walk again (above).
	phone_key.open_phone()
	await process_frame
	from = scene.player_position()
	Keys.push(root, KEY_UP, true)
	for i in 12: await process_frame
	var held_walking: bool = scene.keys.walking()
	Keys.push(root, KEY_UP, false)
	await process_frame
	_check(phone_key.phone_open() and not scene.keys_reach_world() and not held_walking and scene._movement == Vector2.ZERO
		and scene.player_position().distance_to(from) < 0.01,
		"the visitor's phone open: Up walks no one (%.2f m)" % scene.player_position().distance_to(from))
	_check(scene.close_modal() and not phone_key.phone_open() and scene.keys_reach_world(), "closed: the keys reach the farm again")
	DirAccess.remove_absolute(PhoneKey.record_path)

	# The room, its socket a recorder.
	var o := P0Online.new()
	var out: Array = []
	o.transport = func(m: Dictionary): out.append(m)
	scene._build_visits(null, o)
	var room: Node = scene.visits
	_check(room != null and room.room_id == "df-farm:sf:" + raw.block_id and room.visiting(), "the room is the one the view named")
	var corner: Vector3 = room.origin
	var walk: RefCounted = scene._walk
	_check(corner.is_equal_approx(Vector3(-walk.center_grid.x * walk.cell_m, 0, walk.center_grid.y * walk.cell_m)),
		"the room's 0, 0 is the grid's corner")
	var me: Vector3 = scene.player_position()
	var wire: Vector3 = o.source.call().position
	_check(wire.is_equal_approx(me - corner) and wire.x >= 0.0 and wire.z <= 0.0,
		"positions go out from the corner: x east, z south negative (%s)" % wire)
	_check(not room.pill.visible, "no pill before the room is joined")
	o._message(JSON.stringify({"t": "joined", "epoch": 3, "self": 1, "room": 1, "capacity": 9}))
	o._message(JSON.stringify({"t": "roster", "members": [{"id": 1, "player": "h-leo-0002", "name": "Leo"},
		{"id": 2, "player": OWNER, "name": "Mia"}]}))
	for i in 3: await process_frame
	var pill: Control = room.pill
	var chip: Control = scene._place_chip
	_check(pill.visible and pill.count_label.text == "2", "the people pill counts the room: 2 (%s)" % pill.count_label.text)
	_check(absf(pill.position.x + pill.size.x + 8.0 - chip.position.x) < 1.0
		and absf((pill.position.y + pill.size.y * 0.5) - (chip.position.y + chip.size.y * 0.5)) < 1.0,
		"the pill sits 8 left of the place chip, on its row (LOCK-30, Q-492 R2)")
	o.epoch = 3
	o._frame(_frame(1, 3, [{"id": 2, "x": wire.x + 1.0, "z": wire.z}]))
	for i in 6: await process_frame
	var tag: Control = room.tags.tag(2)
	var home: Control = tag.get_child(0).get_node_or_null(^"Home") if tag != null else null
	_check(tag != null and (tag.get_child(0) as Label).text == "Mia" and home != null and home.visible,
		"the owner walks there with their name and a house before it")
	var actor: Dictionary = room.crowd.actors.get(2, {})
	var mia_at: Vector3 = room.crowd.to_global(actor.get("position", Vector3.ZERO))
	_check(not actor.is_empty() and mia_at.distance_to(me + Vector3(1, 0, 0)) < 0.05, "and stands where the frame puts them in this farm")
	room.open_people()
	await process_frame
	var titled: Array = room.safety.find_children("*", "Label", true, false).filter(func(l): return l.text == "Mia's farm" and l.is_visible_in_tree())
	_check(titled.size() == 1, "the pill's drawer is titled Mia's farm (C-327#33)")
	_check(scene.close_modal() and not room.is_open(), "Back closes the drawer first")
	var screen: Vector2 = scene._camera.unproject_position(mia_at + Vector3(0, 1.0, 0))
	scene._on_tapped(screen)
	_check(is_instance_valid(room.safety.card), "a tap on the owner opens their name card (Q-492 R5)")
	room.close()
	o._message(JSON.stringify({"t": "error", "code": "VISIT_FULL"}))
	await process_frame
	_check(state.back == 1 and Visit.take_notice() == "Mia's farm is full · try again later",
		"the room full at the door: back to the map, which says Mia's farm is full · try again later")
	# The other ends, on rooms of their own over the same farm.
	for c in [["departed", "VISIT_ENDED", "The visit has ended"], ["error", "VISIT_UNAVAILABLE", "Can't visit this farm right now"]]:
		var o2 := P0Online.new()
		o2.transport = func(_m: Dictionary): pass
		var r2: Node = FarmRoom.new()
		scene.add_child(r2)
		r2.setup(scene, scene._canvas, 1, 150.0, null, str(view.room), FarmRoom.corner(walk), view)
		r2.attach(o2, SafetyApi.new())
		var said := {"line": ""}
		r2.ended.connect(func(line: String): said.line = line)
		o2._message(JSON.stringify({"t": c[0], "code": c[1]}))
		_check(said.line == c[2] and (c[0] != "departed" or o2._stopped), "%s %s: back to the map with %s" % [c[0], c[1], c[2]])
		r2.queue_free()
	o.stop()
	scene.queue_free()
	await process_frame

## A frame v1 as the server writes it (server/src/p0/online/frame.ts): header, then 26 bytes a member.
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
		b.encode_float(at + 10, 0.0)
		b[at + 18] = 0
		b.encode_u32(at + 20, 1)
	return b

## A 3×3 core block away from the path and the arrival, for the cottage (test_cottage_door.gd's).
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

## A core cell off the path and away from the cottage's block, for the carrot.
func _crop_cell(data: Dictionary, block: Vector2i) -> Vector2i:
	var path := Space.protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if data.by_cell[at].zone == "core" and not path.has(at) and (at - block).length() > 6 and (at - data.spawn).length() > 3:
			return at
	return Vector2i(-1, -1)

# ---------------------------------------------------------------- 3. the map
func _map() -> void:
	ProjectSettings.set_setting(OWN_FARM, true)
	var server := FakeServer.new()
	var taken := _taken_id()
	var page = load("res://scenes/dynamic_farm/dynamic_farm_map.tscn").instantiate()
	root.add_child(page)
	var selector := Selector.new(); root.add_child(selector)
	page._selector = selector; page._camera = CameraInput.new(); page.add_child(page._camera)
	page._framed = true; page._area_generation = selector.generation
	var claims := Claims.new(); claims.api = ClaimApi.new(server.client("fake-a")); claims.bridge = MapBridge.new()
	root.add_child(claims)
	page._claims = claims; claims.changed.connect(page._render)
	await claims.start()
	var net: Node = root.get_node("Net")
	net.client.token = ""
	selector.selection = Fixture.metadata(taken); selector.selection.block_id = taken
	page._render(); await process_frame
	_check(page._open.visible and not page._visit_key.visible, "without the server's account: Preview in 3D, no Visit farm")
	net.client.token = "token-of-leo"
	page._render(); await process_frame
	_check(page._visit_key.visible and page._visit_key.text == "Visit farm" and not page._visit_key.disabled and not page._open.visible,
		"another player's card: Visit farm in place of Preview in 3D (4A)")
	var paths: Array = []
	var answer := {"now": {}}
	page.visit_request = func(path: String) -> Dictionary:
		paths.append(path)
		await process_frame
		return answer.now
	answer.now = {"ok": true, "status": 403, "json": {"ok": false, "code": "VISIT_FULL"}}
	page._visit()   # left running: the answer comes a frame later
	_check(page._visit_key.text == page.BUSY_DOTS and page._visit_key.disabled, "the key shows • • • while the server answers")
	await _wait_for(func(): return page._visit_asking == "", 5.0)
	_check(paths.back() == "/parcels/visit?dataset_version=%s&parcel_id=%s" % [claims.api.dataset.uri_encode(), taken],
		"it asks for this parcel's view (%s)" % paths.back())
	var owner: String = claims.owner_name(taken)
	_check(page._toasts.current_text() == "%s's farm is full · try again later" % owner and selector.opened == 0
		and page._visit_key.visible and page._visit_key.text == "Visit farm",
		"full: the map stays and says %s's farm is full · try again later (4B)" % owner)
	# C-402 (4B, C-391#58): the pill under the top bar, one line, far from the bottom card and its flag.
	var pill: Control = page._toasts._panel
	var top_end: float = page._top.get_global_rect().position.y + page._top.get_combined_minimum_size().y
	_check(page._toasts.is_pill() and page._toasts.label().get_line_count() == 1
		and is_equal_approx(pill.get_global_rect().position.y, top_end + ToastLayer.PILL_GAP)
		and absf(pill.get_global_rect().get_center().x - page._hud.get_global_rect().get_center().x) <= 1.0
		and pill.get_global_rect().end.y + UiTokens.SPACE_S9 * 2.0 < page._bottom.get_global_rect().position.y,
		"4B: a dark glass pill under the top bar, one line, clear of the bottom card (%s, card %s)"
		% [pill.get_global_rect(), page._bottom.get_global_rect()])
	# C-432: a server without the visits (404) or nothing back (a timeout, no network): the map stays, says so, and the
	# card keeps Visit farm, which asks again.
	for failed in [{"ok": true, "status": 404, "json": {"error": "Not Found", "statusCode": 404}}, {"ok": false, "status": 0, "json": {}}]:
		answer.now = failed
		var asked := paths.size()
		await page._visit()
		_check(page._toasts.current_text() == "Couldn't visit. Try again." and selector.opened == 0
			and page._visit_key.visible and page._visit_key.text == "Visit farm" and not page._visit_key.disabled
			and not page._open.visible and not page.refused_visit(taken) and paths.size() == asked + 1,
			"failed (%s): the map stays, says Couldn't visit. Try again., Visit farm again" % failed.status)
	answer.now = {"ok": true, "status": 403, "json": {"ok": false, "code": "VISIT_UNAVAILABLE"}}
	await page._visit()
	_check(page._toasts.current_text() == "Can't visit this farm right now" and selector.opened == 0
		and page._toasts.label().get_line_count() == 1,
		"visits off or a block: Can't visit this farm right now (4B)")
	_check(page._open.visible and not page._visit_key.visible, "then the card offers Preview in 3D")
	page._visit_refused[taken] = Time.get_ticks_msec() - page.VISIT_REFUSED_MS - 1
	page._render()
	_check(page._visit_key.visible and not page._open.visible, "a while later, Visit farm again")
	var farm := {"v": ParcelFarm.STATE_VERSION, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}}
	selector.releases = {"r6": true}
	answer.now = {"ok": true, "status": 200, "json": view_of(taken, "r6", farm)}
	await page._visit()
	_check(selector.opened == 1 and selector.releases_opened.back() == "r6" and not page._visit_view.is_empty(),
		"let in: the farm is read from the release its owner's save belongs to")
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	page._bridge = OpaqueBridge.new()
	var geo := Fixture.farm(taken); geo.dataset_version = "r6"
	await page._open_farm_scene(geo)
	var args: Dictionary = router.opened.back()[1] if not router.opened.is_empty() else {}
	_check(args.get("visit") is Dictionary and str(args.visit.room) == "df-farm:sf:" + taken and not args.has("preview_only")
		and not args.has("own_parcel"), "and opens as a visit (read only, its room), not a preview")
	_check(args.get(PhoneKey.ARG) == page._phone_save(), "SEN-C-598: with the visitor's own save as last read for their phone button")
	_check(page._visit_view.is_empty(), "the view is used once")
	page._preview()
	_check(page._visit_view.is_empty(), "Preview in 3D never opens as a visit")
	Visit.leave_notice("The visit has ended")
	page.show_toast(Visit.take_notice())
	_check(page._toasts.current_text() == "The visit has ended", "back on the map: The visit has ended (4F)")
	net.client.token = ""
	ProjectSettings.set_setting(OWN_FARM, false)
	RouterFixture.restore(root, router, real_router)
	page.queue_free(); selector.queue_free(); claims.queue_free()
	await process_frame

func _taken_id() -> String:
	var n := 0
	while true:
		n += 1
		var id := "p-%d" % (5402000 + n)
		if id.hash() % 3 == 0: return id
	return ""
