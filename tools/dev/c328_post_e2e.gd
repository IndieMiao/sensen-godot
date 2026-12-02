extends SceneTree
## C-328 end to end on a real dynamic farm server (no fakes on the wire): two accounts in Washington Square.
##
##   cd server && PORT=3987 QA_PARCEL_ONLINE=1 GOOGLE_CLIENT_IDS= ./node_modules/.bin/tsx tools/dynamicfarm_qa_server.ts
##   SENSEN_LANGUAGE=en SENSEN_OFFLINE=1 E2E_BASE=http://127.0.0.1:3987/v1 godot --headless --path . -s res://tools/dev/c328_post_e2e.gd
##
## Mia opens the room (parcel_outpost.tscn, as the map opens it, signed in with her token); Leo is a second client in the
## same process: a bare P0Online on his own token (the "script client"). Both accounts are made on the server with their
## nicknames. Checked: each sees the other's name; Leo walks and Mia's crowd follows him; Leo sits on the stool and Mia
## sees him seated there, the stool's prompt gone; Leo gets up, Mia walks to the stool, the server seats her and Leo
## sees it; Mia's connection drops and comes back into the same layer (rejoined); her parcel save is never written.
## Without --headless (a display), E2E_SHOTS=<dir> saves the room's screen at each step.
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const ROOM_ID := "df-post:washington_square"
const STOOL := "seat_stool_1"
const DIR := "user://c328_post_e2e"
const PARCEL := "p-3512001"
var checks := 0
var failures := 0
var shots := ""

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

## Leo's side: what his connection hears (roster members by id, seat messages, the frames' members).
class Ears extends Node:
	var rosters: Array = []
	var last: Dictionary = {}    # id → latest frame state
	func roster(members: Dictionary) -> void: rosters.append(members.duplicate(true))
	func sample(id: int, state: Dictionary) -> void: last[id] = state

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("ok   " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _until(cond: Callable, seconds := 10.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call(): return true
		await process_frame
	return bool(cond.call())

func _shot(name: String) -> void:
	if shots == "" or DisplayServer.get_name() == "headless": return
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	img.save_png(shots.path_join(name + ".png"))
	print("shot " + shots.path_join(name + ".png"))

func _account(client: ApiClient, nickname: String) -> String:
	var email := "c328-%s-%d@example.com" % [nickname.to_lower(), Time.get_unix_time_from_system()]
	var r: ApiClient.Response = await client.request("POST", "/auth/email/register", {"email": email, "password": "correct horse battery", "display_name": nickname})
	if not r.is_success(): print("register %s: %d %s" % [nickname, r.status, r.json])
	return str(r.json.get("token", ""))

func _run() -> void:
	var base := OS.get_environment("E2E_BASE") if OS.has_environment("E2E_BASE") else "http://127.0.0.1:3987/v1"
	shots = OS.get_environment("E2E_SHOTS")
	if shots != "": DirAccess.make_dir_recursive_absolute(shots)
	_clean()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var mia := ApiClient.new(base, ApiClient.make_http_transport(root))
	var leo_client := ApiClient.new(base, ApiClient.make_http_transport(root))
	mia.token = await _account(mia, "Mia")
	leo_client.token = await _account(leo_client, "Leo")
	_check(mia.token != "" and leo_client.token != "", "two accounts signed up on %s (nicknames Mia, Leo)" % base)
	var store := LocalStore.new(PARCEL, DIR)
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"crop_carrot": 2},
		"welcomed_at": 1795392000000}), 3)
	var saved := FileAccess.get_file_as_string(store._path)

	# Mia opens Washington Square signed in.
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "met_path": DIR.path_join("met.json"), "client": mia})
	router.stack.append(room)
	root.add_child(room)
	var joins: Array = []
	_check(await _until(func(): return room.online != null and room.online.epoch > 0), "Mia's room joined %s" % ROOM_ID)
	room.online.joined.connect(func(info): joins.append(info))
	room.online.failed.connect(func(code): print("mia failed %s" % code))
	room.online.connection_changed.connect(func(c): print("mia connected=%s t=%d" % [c, Time.get_ticks_msec()]))
	room.online.roster_changed.connect(func(): print("mia roster %s t=%d" % [room.online.members.keys(), Time.get_ticks_msec()]))
	var mia_id: int = room.online.self_id

	# Leo joins with his own token.
	var ears := Ears.new()
	root.add_child(ears)
	var leo := P0Online.new()
	leo.url = P0Online.ws_url(base, "/parcels/online")
	leo.bearer = leo_client.token
	leo.appearance = load("res://modules/net/online_appearance.gd").payload((root.get_node("/root/Avatar") as Object).get("slot_table").default_config())
	leo.crowd = ears
	var at := [Vector3(-2.4, 0, 1.0), "idle"]
	leo.source = func(): return {"position": at[0], "yaw": 0.0, "action": at[1]}
	root.add_child(leo)
	leo.start(ROOM_ID, Vector2(-2.4, 1.0))
	_check(await _until(func(): return leo.epoch > 0 and leo.room == room.online.room), "Leo joined the same layer (%d)" % leo.room)
	var leo_id: int = leo.self_id
	_check(await _until(func(): return room.online.members.has(leo_id)), "Mia's roster has Leo")
	_check(str(room.online.members.get(leo_id, {}).get("name", "")) == "Leo", "Leo's member carries his nickname")
	_check(str(leo.members.get(mia_id, {}).get("name", "")) == "Mia", "Leo's roster has Mia by her nickname")
	_check(await _until(func(): return room.find_child("People", true, false).visible and str(room.find_child("Count", true, false).text) == "2"),
		"Mia's people pill: 2 in this layer")

	# Leo walks across the room; Mia's crowd follows him and wears his name.
	for i in 60:
		at[0] = Vector3(-2.4, 0, 1.0).lerp(Vector3(0.4, 0, 2.3), (i + 1) / 60.0)
		at[1] = "run" if i < 59 else "idle"
		room.p0_frame({}, 1.0 / 30.0)
		await process_frame
		await create_timer(0.03).timeout
	var leo_rig := func() -> Dictionary:
		for e in room.crowd.rigs: if int(e.id) == leo_id: return e
		return {}
	_check(await _until(func(): room.p0_frame({}, 1.0 / 30.0); return not leo_rig.call().is_empty() and (leo_rig.call().root as Node3D).position.x > 0.0, 8.0),
		"Mia sees Leo walk over to the packing table")
	var tag: Control = room.player_tag(leo_id)
	_check(tag != null and tag.visible and str((tag.get_child(0) as Label).text) == "Leo", "Leo's name over his head on Mia's screen")
	_check(await _until(func(): return ears.last.has(mia_id)), "Leo's connection draws Mia too")
	await _shot("1-leo-walks-in")

	# Leo sits on the stool: Mia sees him seated, the stool's prompt goes.
	var seq := leo.sit(STOOL, Vector2(1.05, 2.6))
	var leo_result := [null]
	leo.result.connect(func(s, ok, code): if s == seq: leo_result[0] = [ok, code])
	_check(await _until(func(): return leo_result[0] != null), "Leo's sit answered")
	_check(leo_result[0] != null and bool(leo_result[0][0]), "the server seats Leo on the stool (%s)" % [leo_result[0]])
	at[0] = Vector3(1.05, 0, 2.6)
	_check(await _until(func(): return room.online.seat_of(leo_id) == STOOL), "Mia's room: Leo's seat is the stool")
	_check(await _until(func():
		room.p0_frame({}, 1.0 / 30.0)
		return str(leo_rig.call().get("animation", "")) == "sit_idle", 5.0), "Mia sees Leo sitting (sit_idle on the stool)")
	_check(absf(room._crowd_height(leo_id) - (room.seat_root_y(STOOL) - room.room.position.y)) < 0.001, "drawn at the stool's height")
	_check(room._marker(STOOL, {}).is_empty(), "taken: the stool's i-seat is gone for Mia")
	await _shot("2-leo-sits")

	# Leo gets up and walks off; Mia taps the stool, walks there, the server seats her; Leo sees her seated.
	leo.stand()
	at[0] = Vector3(1.6, 0, 0.6)
	_check(await _until(func(): return room.online.seat_of(leo_id) == ""), "Leo stands: Mia's room frees the stool")
	_check(room._marker(STOOL, {}).get("kind", "") == "seat", "free: the stool's i-seat is back")
	room.tap_scene(room.cam.unproject_position(room.anchor(STOOL).global_position))
	_check(await _until(func():
		room.p0_frame({}, 1.0 / 30.0)
		return room.seat == STOOL, 20.0), "Mia walks to the stool and the server seats her")
	_check(await _until(func(): return str(leo.members.get(mia_id, {}).get("seat", "")) == STOOL), "Leo hears Mia took the stool")
	_check(await _until(func(): return int(ears.last.get(mia_id, {}).get("action", -1)) == P0Online.ACTIONS.find("sit")), "Leo's frames show Mia sitting")
	for i in 20:
		room.p0_frame({}, 1.0 / 30.0)
		await process_frame
	await _shot("3-mia-sits")

	# Mia's connection drops: she comes back into the same layer, standing; nothing in her save changed.
	room.p0_joystick(Vector2(0, -1))
	room.p0_joystick(Vector2.ZERO)
	var layer: int = room.online.room
	room.online.socket.close(1001, "test drop")
	_check(await _until(func(): return not room.find_child("People", true, false).visible, 5.0), "dropped: the pill goes while it reconnects")
	_check(await _until(func(): return not joins.is_empty(), 15.0), "Mia reconnects")
	_check(not joins.is_empty() and bool(joins[-1].rejoined) and int(joins[-1].room) == layer, "back into the same layer (%s)" % [joins[-1] if joins else {}])
	_check(await _until(func(): return room.online.members.has(leo_id) and str(room.find_child("Count", true, false).text) == "2"),
		"Leo is still there; the pill counts 2 (members %s, pill %s)" % [room.online.members.keys(), room.find_child("Count", true, false).text])
	_check(FileAccess.get_file_as_string(store._path) == saved, "Mia's parcel save was never written by the room")
	leo.stop()
	_check(await _until(func(): return not room.online.members.has(leo_id)), "Leo leaves: gone from Mia's room")
	room.online.stop()
	router.pop_instance()
	await process_frame
	RouterFixture.restore(root, router, real_router)
	_clean()
	print("C328_POST_E2E checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
