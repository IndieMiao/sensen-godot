extends SceneTree
## C-398: C-394's fixed emotes in the farm's visitor room (farm_room.gd, both sides; dynamic_farm.tscn), headless on the
## r4 fixture: the visitor's side on a visit's view, the owner's on the local save; each room's socket a recorder
## (P0Online.transport, the server's messages handed in). Taps go in as a device sends them (the emulated mouse press,
## then the touch, through the viewport: V-1418). Fake data proves the client logic, not a server or a device.
##   the room       its join names the four emotes (the server forwards only to such clients: 0.4.8 names none);
##                  the layer sits over the names, under the farm's keys and top bar; no key is added to the HUD
##   the tap        on the player's own figure opens the ring of four over the head; beside it, or walking, it does not;
##                  without an account (no room) it does not either
##   outside        a tap outside the ring folds it and goes no further: on the owner's figure no name card opens
##                  (visitor); on the ground the farm picks no cell and the player does not walk (owner)
##   sending        a key folds the ring, the bubble over the head, `{t:'emote', epoch, emote}` to the room; Heart hops,
##                  Wave plays the rig's clip until a step
##   cooldown       C-394's 3 s: the keys at half opacity, a key sends nothing; Android Back folds the ring first
##   the others     the other side's emote puts its bubble 6 over their name tag (the owner's with its house)
##   godot --headless --path . --script res://tests/dynamic_farm/test_farm_emotes.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const FarmData = preload("res://modules/dynamic_farm/farm_data.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const OWNER := "h-mia-0001"
var Emotes: GDScript
var checks := 0
var failures := 0

class Router extends Node:
	var farm: Node
	func top_instance() -> Node: return farm
	func pop_instance() -> void: pass
	func open_instance(_path: String, _args: Dictionary, _hold := Callable()) -> void: pass

func _initialize() -> void:
	create_timer(170.0).timeout.connect(func():
		push_error("FAIL timed out")
		print("FARM_EMOTES checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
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

func _frames(n := 3) -> void:
	for i in n: await process_frame

func _run() -> void:
	Emotes = load("res://modules/dynamic_farm/parcel_emotes.gd")
	# The headless window is 0 × 0, which drops what root.push_input hands the GUI: give it the view's size.
	root.size = Vector2i(root.get_visible_rect().size)
	var router := Router.new()
	RouterFixture.install(root, router)
	await _visitor(router)
	await _owner(router)
	print("FARM_EMOTES checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

# ---------------------------------------------------------------- the visitor's side
func _visitor(router: Router) -> void:
	var raw := Fixture.farm()
	var farm := {"v": ParcelFarm.STATE_VERSION, "level": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}}
	var view := {"ok": true, "room": "df-farm:sf:" + str(raw.block_id), "visitors": 8, "owner": {"handle": OWNER, "name": "Mia"},
		"parcel": {"community_id": "sf", "layer": 1, "parcel_id": raw.block_id, "dataset_version": raw.dataset_version,
			"center": [-122.45, 37.73], "farm": farm}, "server_time": int(Time.get_unix_time_from_system() * 1000.0)}
	var net: Node = root.get_node("Net")
	net.client.token = ""
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "visit": view})
	router.farm = scene
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 40.0), "visitor: the visited farm opens")
	_check(await _wait_for(func(): return scene.get_node("ParcelFarming").loaded()), "visitor: the view's farm is applied")
	await _frames()
	# No account: no room, and a tap on oneself opens nothing (C-394's ring is the room's).
	var me: Rect2 = scene.self_box()
	_check(me.has_area(), "visitor: the player's figure has a box on the screen (%s)" % me)
	_check(scene.visits == null and not scene.can_emote(), "visitor: no account, no room: no ring")
	await _device_tap(me.get_center())

	var o := P0Online.new()
	var out: Array = []
	o.transport = func(m: Dictionary): out.append(m)
	scene._build_visits(null, o)
	var room: Node = scene.visits
	var layer = room.emotes
	_check(o.emotes == Emotes.KINDS and o.join_message().get("emotes") == Emotes.KINDS,
		"visitor: the join names the four emotes (%s)" % [o.join_message().get("emotes")])
	var bar: Node = scene._header
	while bar.get_parent() != scene._canvas: bar = bar.get_parent()
	_check(layer.get_parent() == scene._canvas and layer.get_index() == room.tags.get_index() + 1 and layer.get_index() < bar.get_index(),
		"visitor: the emote layer is over the names, under the top bar")
	o._message(JSON.stringify({"t": "joined", "epoch": 3, "self": 1, "room": 1, "capacity": 9}))
	o._message(JSON.stringify({"t": "roster", "members": [{"id": 1, "player": "h-leo-0002", "name": "Leo"},
		{"id": 2, "player": OWNER, "name": "Mia"}]}))
	var wire: Vector3 = o.source.call().position
	o._frame(_frame(1, 3, [{"id": 2, "x": wire.x + 1.6, "z": wire.z}]))
	await _frames(6)
	var mia: Control = room.tags.tag(2)
	_check(mia != null and mia.visible, "visitor: Mia (the owner) walks there with her name")

	await _common(scene, room, o, out, "visitor")

	# A tap outside the ring on Mia's figure folds it and goes no further: no name card.
	me = scene.self_box()
	await _device_tap(me.get_center())
	_check(layer.ring_open, "visitor: the ring again")
	var mia_at: Vector3 = room.crowd.to_global(room.crowd.actors[2].position)
	var on_mia: Vector2 = scene._camera.unproject_position(mia_at + Vector3(0, 0.9, 0))
	_check(not _in_ring(layer, on_mia), "visitor: Mia's figure is clear of the ring (%s)" % on_mia)
	await _device_tap(on_mia)
	await _frames(2)
	_check(not layer.ring_open and not is_instance_valid(room.safety.card) and layer.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"visitor: a tap outside the ring on Mia folds it and opens no name card")
	await _device_tap(on_mia)
	await _frames(2)
	_check(is_instance_valid(room.safety.card), "visitor: then a tap on Mia opens her name card as before")
	# A name card up: no ring.
	await _device_tap(scene.self_box().get_center())
	_check(not layer.ring_open, "visitor: no ring while a name card is up")
	room.safety.call("close")
	await _stacked(scene, room, o, "visitor", 2, "Mia")
	room.close()
	o.stop()
	scene.queue_free()
	await _frames(2)

# ---------------------------------------------------------------- the owner's side
func _owner(router: Router) -> void:
	var raw := Fixture.farm()
	var dir := "user://test_farm_emotes_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var seeded := ParcelFarm.empty_state()
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	seeded.welcomed_at = now - 8 * 86400000
	seeded.energy = {"value": 100, "at": now, "rested_on": null}
	var file := FileAccess.open(dir.path_join(str(raw.block_id).validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 1, "farm": seeded}))
	file.close()
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true,
		"farm_store": LocalStore.new(raw.block_id, dir)})
	router.farm = scene
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 40.0), "owner: one's own farm opens")
	var farming: Node = scene.get_node("ParcelFarming")
	_check(await _wait_for(func(): return farming.loaded()), "owner: the save is applied")
	await _frames()
	# SEN-C-776 (R23): the cottage's blueprint is there from the start, so this bare save's guide card asks for the home;
	# closed here (as a tap closes it) so it does not sit over the ring above the head.
	farming._tip_closed = farming.tip_step
	farming._refresh_tip()
	var o := P0Online.new()
	var out: Array = []
	o.transport = func(m: Dictionary): out.append(m)
	scene._build_visits(null, o)
	var room: Node = scene.visits
	_check(room != null and not room.visiting() and str(room.room_id).begins_with("df-farm:"), "owner: the farm's own room (%s)" % [room.room_id if room else ""])
	if room == null: return
	var layer = room.emotes
	_check(o.join_message().get("emotes") == Emotes.KINDS, "owner: the join names the four emotes")
	o._message(JSON.stringify({"t": "joined", "epoch": 5, "self": 1, "room": 1, "capacity": 9}))
	o._message(JSON.stringify({"t": "roster", "members": [{"id": 1, "player": OWNER, "name": "Mia"},
		{"id": 4, "player": "h-leo-0002", "name": "Leo"}]}))
	var wire: Vector3 = o.source.call().position
	o._frame(_frame(1, 5, [{"id": 4, "x": wire.x + 1.6, "z": wire.z}]))
	await _frames(6)
	_check(room.tags.tag(4) != null and room.tags.tag(4).visible, "owner: Leo (a visitor) walks there with his name")

	await _common(scene, room, o, out, "owner")
	await _stacked(scene, room, o, "owner", 4, "Leo")

	# A tap outside the ring on the ground folds it and goes no further: no cell picked, no step.
	await _device_tap(scene.self_box().get_center())
	_check(layer.ring_open, "owner: the ring again")
	var view: Vector2 = scene.get_viewport().get_visible_rect().size
	var ground := _clear_point(scene, layer, view)
	farming.picked = null
	farming.picked_object = -1
	var at: Vector3 = scene.player_position()
	await _device_tap(ground)
	await _frames(4)
	_check(not layer.ring_open and farming.picked == null and farming.picked_object == -1 and scene._controls.finger == -1
		and scene.player_position().distance_to(at) < 0.001,
		"owner: a tap outside the ring on the ground folds it; no cell is picked, the player stays (picked %s)" % [farming.picked])
	await _device_tap(ground)
	await _frames(2)
	_check(farming.picked != null or farming.picked_object >= 0, "owner: then a tap there picks as before")
	# Walking: no ring; a ring open folds when the player walks.
	await _device_tap(scene.self_box().get_center())
	_check(layer.ring_open, "owner: the ring once more")
	scene._movement = Vector2(1, 0)
	await _frames(3)
	_check(not layer.ring_open, "owner: walking folds the ring")
	_check(not scene.can_emote(), "owner: walking: no ring")
	scene._movement = Vector2.ZERO
	await _frames(3)
	# The cottage, the profile or the bag over the farm: no ring.
	farming.open_bag()
	await _frames(1)
	_check(farming.bag_open() and not scene.can_emote(), "owner: the bag open: no ring")
	farming.close_bag()
	o.stop()
	scene.queue_free()
	await _frames(2)

## What both sides share: the self tap, a key, the bubble, the room's message, the cooldown, Back, the other's bubble.
func _common(scene: Node, room: Node, o: P0Online, out: Array, side: String) -> void:
	var layer = room.emotes
	var me: Rect2 = scene.self_box()
	_check(scene.can_emote(), "%s: standing in the room, the ring may open" % side)
	# Beside the figure: nothing.
	await _device_tap(me.end + Vector2(30, 30))
	_check(not layer.ring_open, "%s: a tap beside the figure opens nothing" % side)
	await _device_tap(me.get_center())
	_check(layer.ring_open and layer.keys.size() == 4 and Emotes.KINDS.all(func(k): return layer.key(k).visible),
		"%s: a tap on one's own figure opens the ring of four" % side)
	var head: Vector2 = Emotes.head_of(scene.self_box())
	_check(Emotes.KINDS.all(func(k): return layer.key(k).get_global_rect().get_center().y < head.y),
		"%s: the ring is over the head" % side)
	# Heart: the bubble over the head, a hop, the room told.
	var sent_before := out.filter(func(m): return m.get("t") == "emote").size()
	await _device_tap(layer.key("heart").get_global_rect().get_center())
	await _frames(2)
	var sent: Array = out.filter(func(m): return m.get("t") == "emote")
	_check(not layer.ring_open and layer.bubble(Emotes.SELF) != null and sent.size() == sent_before + 1
		and sent.back().emote == "heart" and int(sent.back().epoch) == o.epoch,
		"%s: Heart folds the ring, its bubble over the head, the room told (%s)" % [side, sent.back() if not sent.is_empty() else {}])
	var tip: Vector2 = layer.bubble_tip(Emotes.SELF)
	_check(absf(tip.y - (Emotes.head_of(scene.self_box()).y - Emotes.ABOVE)) < 2.0, "%s: the bubble's tip 6 over the head" % side)
	_check(layer._hop_t >= 0.0 or scene._rig.position.y > 0.0, "%s: Heart hops" % side)
	# Cooldown: the keys at half opacity; a key sends nothing and the ring stays.
	await _device_tap(scene.self_box().get_center())
	_check(layer.ring_open and is_equal_approx(layer.key("wave").modulate.a, 0.5), "%s: cooling: the keys at half opacity" % side)
	await _device_tap(layer.key("wave").get_global_rect().get_center())
	_check(layer.ring_open and out.filter(func(m): return m.get("t") == "emote").size() == sent_before + 1,
		"%s: cooling: Wave sends nothing, the ring stays" % side)
	# Android Back folds the ring first; the farm stays.
	_check(scene.close_modal() and not layer.ring_open and not scene._back_sent, "%s: Back folds the ring, the farm stays" % side)
	# The cooldown over (C-394's 3 s, shortened here): Wave plays the rig's clip until a step.
	await _frames(20)
	layer.cooldown_left = 0.0
	await _device_tap(scene.self_box().get_center())
	await _device_tap(layer.key("wave").get_global_rect().get_center())
	await _frames(3)
	_check(scene._clip == "emote_wave" and out.filter(func(m): return m.get("t") == "emote").back().emote == "wave",
		"%s: Wave plays the rig's clip and goes to the room (%s)" % [side, scene._clip])
	scene._movement = Vector2(1, 0)
	await _frames(3)
	scene._movement = Vector2.ZERO
	await _frames(3)
	_check(scene._clip != "emote_wave" and scene._wave_left == 0.0, "%s: a step ends Wave (%s)" % [side, scene._clip])
	# The other side's emote: its bubble over their name tag.
	var other := 2 if room.visiting() else 4
	o._message(JSON.stringify({"t": "emote", "epoch": o.epoch, "id": other, "emote": "laugh"}))
	await _frames(3)
	var tag: Control = room.tags.tag(other)
	var bubble: Control = layer.bubble(other)
	_check(bubble != null and bubble.visible and tag != null
		and absf(layer.bubble_tip(other).y - (tag.position.y - Emotes.ABOVE)) < 1.0,
		"%s: the other side's Laugh shows 6 over their name tag" % side)
	_check(room.crowd.actors[other].get("emote", "") == "laugh", "%s: and their figure hops" % side)
	o._message(JSON.stringify({"t": "emote", "epoch": o.epoch + 1, "id": other, "emote": "wave"}))
	await _frames(2)
	_check(layer.bubble(other) != null and room.crowd.actors[other].get("emote", "") == "laugh", "%s: a stale epoch is ignored" % side)

## C-733 (C-731's V-2651, as Washington Square's): the other side (`other`, `who`) on the player's spot, a tap on their
## name is their name card, not the emote ring; a little in front of the player their name lies over the player's figure,
## and a tap there is their card too; in front of the player, a tap on them both is their card; behind the player, or
## gone, a tap on the player is the ring.
func _stacked(scene: Node, room: Node, o: P0Online, side: String, other: int, who: String) -> void:
	var layer = room.emotes
	var safety: Control = room.safety
	var me: Vector3 = scene._actor.global_position
	var toward := Vector3(scene._camera.global_basis.z.x, 0, scene._camera.global_basis.z.z).normalized()
	var tick := [10]
	await _put(room, o, other, me, tick)
	var tag: Control = room.tags.tag(other)
	_check(tag != null and tag.visible and scene.can_emote(), "%s: C-733: %s on the player's spot, their name over them" % [side, who])
	if tag == null: return
	await _device_tap(tag.get_global_rect().get_center())
	await _frames(2)
	_check(not layer.ring_open and is_instance_valid(safety.card) and safety.card_peer == other,
		"%s: … a tap on their name is their name card, not the emote ring" % side)
	safety.call("close")
	await _put(room, o, other, me + toward * 0.6, tick)
	var on_name: Vector2 = tag.get_global_rect().get_center()
	_check(Emotes.self_tap(scene.self_box(), on_name, on_name, 10),
		"%s: C-733: %s a little in front, their name over the player's figure (%s, figure %s)" % [side, who, tag.get_global_rect(), scene.self_box()])
	await _device_tap(on_name)
	await _frames(2)
	_check(not layer.ring_open and is_instance_valid(safety.card) and safety.card_peer == other,
		"%s: … a tap on their name there is their name card, not the emote ring" % side)
	safety.call("close")
	await _put(room, o, other, me + toward * 0.4, tick)
	var body: Vector2 = scene.self_box().get_center()
	await _device_tap(body)
	await _frames(2)
	_check(not layer.ring_open and is_instance_valid(safety.card) and safety.card_peer == other,
		"%s: C-733: %s in front of the player: a tap on them both is their name card" % [side, who])
	safety.call("close")
	await _put(room, o, other, me - toward * 0.4, tick)
	await _device_tap(body)
	_check(layer.ring_open and not is_instance_valid(safety.card), "%s: C-733: %s behind the player: a tap on the player is the ring" % [side, who])
	layer.close_ring()
	await _put(room, o, other, me + Vector3(1.6, 0, 0), tick)
	await _device_tap(body)
	_check(layer.ring_open and not is_instance_valid(safety.card), "%s: C-733: %s gone from the player: the ring again" % [side, who])
	layer.close_ring()

## The other side (`id`) walks to `at` (world) in the room's frames from `tick[0]` on; their name follows.
func _put(room: Node, o: P0Online, id: int, at: Vector3, tick: Array) -> void:
	var to: Vector3 = room.to_room(at)
	for i in 40:
		o._frame(_frame(tick[0], o.epoch, [{"id": id, "x": to.x, "z": to.z}]))
		tick[0] += 1
		await process_frame
		var p: Vector3 = room.crowd.to_global(room.crowd.actors[id].position)
		if i >= 3 and Vector2(p.x - at.x, p.z - at.z).length() < 0.05: break
	await _frames(3)

func _in_ring(layer, p: Vector2) -> bool:
	for k in Emotes.KINDS:
		if layer.key(k).get_global_rect().grow(8).has_point(p): return true
	return false

## A point on the farm's ground clear of the ring, the figure, the top bar and the farm's keys at the bottom.
func _clear_point(scene: Node, layer, view: Vector2) -> Vector2:
	var me: Rect2 = scene.self_box().grow(40)
	for y in [0.62, 0.55, 0.7, 0.45]:
		for x in [0.2, 0.8, 0.3, 0.7]:
			var p := view * Vector2(x, y)
			if not me.has_point(p) and not _in_ring(layer, p): return p
	return view * Vector2(0.2, 0.62)

## A tap as a device sends it: the emulated mouse press, then the touch; the same for the release.
func _device_tap(at: Vector2) -> void:
	for pressed in [true, false]:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_LEFT
		m.pressed = pressed
		m.position = at
		m.global_position = at
		m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		root.push_input(m)
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.pressed = pressed
		t.position = at
		root.push_input(t)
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
