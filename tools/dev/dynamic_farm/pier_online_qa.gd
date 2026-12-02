extends SceneTree
## C-329 run-through of the pier with a second player in its room, on this checkout's QA server (server/tools/
## dynamicfarm_qa_server.ts with QA_PARCEL_ONLINE=1) and an account of its own: the pier opens on the account's save (RemoteStore) and joins
## df-pier:aquatic_park as the app does. The second player is server/tools/parcel_pier_peer.ts (start it once this prints
## PIER_QA_READY, with --near the entrance printed there). It prints what this player sees and does:
##   PIER_QA_SEES     the others (the room's names, the name tag over each, where they stand, the people pill);
##   PIER_QA_LINE     another's line as it is drawn here (its phase, and its float over the bay);
##   PIER_QA_TOLD     this player's own line as it goes to the room (it casts once the other's reel is seen);
##   PIER_QA_SAVE     this save's Energy and fish at the start and the end (the other's are its own: PEER_SAVE).
## With a display it also saves pictures (A the other on the deck with the name over them and the people pill, B their
## line out, C their reel, D both fishing); headless (a machine without one) it only prints. Not device evidence.
##   godot [--headless] --path <project> --resolution 360x800 --script res://tools/dev/dynamic_farm/pier_online_qa.gd -- \
##     <api base ending in /v1> <token> <parcel id> <dataset version> [<empty out dir for pictures>]
## SENSEN_OFFLINE=1 keeps Net from signing in.
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
var out := ""
var pier: Node3D
var _seen := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[4] if args.size() > 4 else ""
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	var client := ApiClient.new(args[0], ApiClient.make_http_transport(root))
	client.token = args[1]
	pier = (load("res://scenes/dynamic_farm/parcel_pier.tscn") as PackedScene).instantiate()
	pier.setup({"store": RemoteStore.new(client, args[2], args[3]), "parcel_id": args[2]})
	root.add_child(pier)
	await _until(func(): return not pier.farm.is_empty() and pier.online != null and pier.online.epoch != 0, 30.0)
	_save("start")
	print("PIER_QA_READY entrance=%.2f,%.2f layer=%d self=%d" % [pier.actor.position.x, pier.actor.position.z, pier.online.room, pier.online.self_id])
	await _until(func(): return not pier.crowd.actors.is_empty() and _tagged() != "", 120.0)
	await _watch(1.0)
	await _shot("A_other_on_deck")
	await _until(func(): return _their_phase() in ["waiting", "hook"], 120.0)
	await _watch(1.0)
	await _shot("B_other_line_out")
	await _until(func(): return _their_phase() == "playing", 60.0)
	await _watch(0.5)
	await _shot("C_other_reeling")
	pier.panel.auto_play = true
	print("PIER_QA_CASTS tap on the water: %s" % pier.tap_scene(pier.cam.unproject_position(_spot())))
	await _until(func(): return pier.panel.visible and pier.panel.phase == "playing", 60.0)
	await _watch(0.5)
	await _shot("D_both_fishing")
	await _until(func(): return not pier.panel.visible, 60.0)
	await _watch(20.0)
	_save("end")
	quit()

## Plays `seconds`, printing what changes in the room each frame.
func _watch(seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < end:
		_report()
		await process_frame

func _until(done: Callable, seconds: float) -> void:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		_report()
		await process_frame

func _report() -> void:
	var pill: Control = pier.people_pill
	_say("capsule", "PIER_QA_SEES people pill %s" % (pill.count_label.text if pill.is_visible_in_tree() else "hidden"))
	for id in pier.crowd.actors:
		var actor: Dictionary = pier.crowd.actors[id]
		if not actor.ready: continue
		var name := str(actor.member.get("name", "?"))
		var action := "sit" if int(actor.action) == 15 else str(P0Online.ACTIONS[mini(int(actor.action), P0Online.ACTIONS.size() - 1)])
		var p: Vector3 = actor.position
		_say("at%d" % id, "PIER_QA_SEES %s tag=\"%s\" %s" % [name, _tag_of(int(id)), action], " at %.1f,%.1f" % [p.x, p.z])
		var line: Dictionary = _line_of(actor)
		var view = null
		for entry: Dictionary in pier.crowd.rigs:
			if int(entry.id) == int(id) and is_instance_valid(entry.get("fishing_view")): view = entry.fishing_view
		var drawn := " (float y %.2f, the bay %.2f)" % [view.bobber_position.y, pier.water_y] if view != null and not line.is_empty() else ""
		_say("line%d" % id, "PIER_QA_LINE %s %s %s" % [name, line.get("phase", "none"), line.get("fish_id", "")], drawn)
	_say("told", "PIER_QA_TOLD %s" % [pier._line_sent])

## Prints `line` and its `detail` when `line` changed for `key`.
func _say(key: String, line: String, detail := "") -> void:
	if _seen.get(key) == line: return
	_seen[key] = line
	print(line + detail)

func _save(when: String) -> void:
	var fishing: Dictionary = pier.farm.get("fishing", {})
	print("PIER_QA_SAVE %s energy=%s casts=%s bites=%s caught=%s last=%s" % [when, pier.farm.get("energy"), fishing.get("casts"),
		fishing.get("bites"), fishing.get("caught"), fishing.get("last")])

## The name shown over `id` ("" none).
func _tag_of(id: int) -> String:
	var t: Control = pier.player_tags.tag(id)
	return (t.get_child(0) as Label).text if t != null and t.visible else ""

## The first name tag shown ("" none).
func _tagged() -> String:
	for id in pier.crowd.actors:
		var t: String = _tag_of(int(id))
		if t != "": return t
	return ""

## The other player's line now ("" none).
func _their_phase() -> String:
	for actor in pier.crowd.actors.values():
		var line: Dictionary = _line_of(actor)
		if not line.is_empty(): return str(line.get("phase", ""))
	return ""

## An actor's line as the crowd draws it: none once the room has not told it for a second (OnlineCrowd.step's rule).
func _line_of(actor: Dictionary) -> Dictionary:
	return actor.get("fishing", {}) if pier.crowd._time - float(actor.get("fishing_at", 0)) < 1.0 else {}

## A point on the water 3.5 m off the player.
func _spot() -> Vector3:
	var at := Vector2(pier.actor.position.x, pier.actor.position.z)
	for k in 32:
		var w := at + Vector2.from_angle(TAU * k / 32.0) * 3.5
		if Geometry2D.is_point_in_polygon(w, pier.water_polygon) and not Geometry2D.is_point_in_polygon(w, pier.walk_polygon):
			return Vector3(w.x, pier.water_y, w.y)
	return Vector3.ZERO

func _shot(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var file := "C-329_%s_%dx%d.png" % [name, root.size.x, root.size.y]
	root.get_texture().get_image().save_png(out.path_join(file))
	print("shot ", file)
