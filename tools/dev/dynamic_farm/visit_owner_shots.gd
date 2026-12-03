extends SceneTree
## C-392 desktop captures of the farm owner's side of farm visits (SEN-C-327 D-819 4D / 4E / 5A / 5B) on the real own-parcel
## scene with C-34's local save. The room is scripted: the farm's own P0Online is stopped before it reaches a server and fed
## the room's messages (a visitor `Leo` coming in near the owner), and Settings' `Farm visits` answers come from a scripted
## server. Not touch, device or server evidence (the Android test item records those).
##   godot --path . --resolution 540x1170 --script res://tools/dev/dynamic_farm/visit_owner_shots.gd -- <farm.json> <out>
## The save lives in <out>/save and is removed first.
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const VisitsApi = preload("res://modules/dynamic_farm/parcel_visits_api.gd")

class Gate extends RefCounted:
	signal opened

var scene
var out := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		quit(1)
		return
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	out = args[1]
	var save_dir := out.path_join("save")
	DirAccess.make_dir_recursive_absolute(save_dir)
	for f in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(f))
	var store = LocalStore.new(raw.block_id, save_dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"hoe_starter": 1, "pail": 1}
	store._save(seeded, 2)
	var net: Node = root.get_node("Net")
	net.account.token = "c392-qa"
	net.account.user_id = "u-c392-qa"
	# A signed-in client that never reaches a server (port 9): the room is stopped and scripted below.
	var client := ApiClient.new("http://127.0.0.1:9/v1")
	client.token = "c392-qa"
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store,
		"client": client})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(20)
	var visits = scene.visits
	if visits == null:
		print("VISIT_OWNER_SHOTS no room")
		quit(1)
		return
	var online: P0Online = visits.online
	print("VISIT_OWNER_SHOTS room=%s" % online.outpost)
	online.stop()
	var me := {"id": 1, "player": "me00me00me00me00", "name": "Mia"}
	online._message(JSON.stringify({"t": "joined", "outpost": online.outpost, "room": 1, "capacity": 9, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 1, "members": [me]}))
	var at: Vector3 = scene.player_position() + Vector3(1.6, 0, -0.6)
	online._message(JSON.stringify({"t": "peer", "count": 2, "member": {"id": 4, "player": "ab12ab12ab12ab12", "name": "Leo"}}))
	# The notice is up 3 s: the capture comes as soon as Leo's rig is in (frames are slow on a software renderer).
	var started := Time.get_ticks_msec()
	for i in 600:
		online.crowd.sample(4, {"position": visits.to_room(at), "yaw": -0.6, "hp": 0, "max_hp": 0, "action": 0, "serial": 0})
		await process_frame
		if visits.tags.tag(4) != null and i > 10: break
	print("VISIT_OWNER_SHOTS notice=%s after_ms=%d" % [visits.safety.toast.current_text(), Time.get_ticks_msec() - started])
	_shot("4D-visiting")
	var cam := root.get_viewport().get_camera_3d()
	var mid := (cam.unproject_position(at) + cam.unproject_position(at + Vector3(0, 1.8, 0))) * 0.5
	scene._on_tapped(mid)
	await _frames(20)
	_shot("4E-name-card")
	visits.safety.card.block.pressed.emit()
	await _frames(20)
	_shot("4E-block-confirm")
	visits.back()
	await _frames(10)

	# Settings › Privacy › Farm visits, the server scripted: on as read, then a change refused. Signed in again (Net may
	# have dropped the stand-in token on the unreachable server).
	net.account.token = "c392-qa"
	net.account.user_id = "u-c392-qa"
	var profile: Control = scene.open_profile()
	await _frames(20)
	var api: RefCounted = VisitsApi.new()
	var gate := Gate.new()
	var answer := {"value": {"ok": true, "json": {"ok": true, "allow_visits": true}}}
	api.request = func(_method: String, _path: String, _body) -> Dictionary:
		await gate.opened
		return answer.value
	profile.visits_api = api
	var settings: Control = profile.open_settings()
	gate.opened.emit.call_deferred()
	await _frames(30)
	_shot("5A-settings")
	var row: UiSettingRow = settings.find_child("FarmVisits", true, false)
	answer.value = {"ok": false, "json": {}}
	(row.find_child("Hit", true, false) as Button).pressed.emit()
	await _frames(20)
	_shot("5B-sending")
	gate.opened.emit()
	await _frames(4)
	print("VISIT_OWNER_SHOTS failed_toast=%s on=%s" % [profile.toast().current_text(), row.on])
	_shot("5B-failed")
	print("VISIT_OWNER_SHOTS done %s" % out)
	quit(0)

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _shot(name: String) -> void:
	var image := root.get_texture().get_image()
	if image == null: return
	image.save_png(out.path_join("C-392-%s.png" % name))
