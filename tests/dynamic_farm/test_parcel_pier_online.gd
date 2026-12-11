extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-329: others at the pier (SEN-C-305 §2.1; the room service is C-326's). The room is a stand-in P0Online (RoomStub): it
## never opens a socket; what the server would send is handed to it as the server's own messages and frames, and what it
## would send is kept. Checked:
##   the connection   the pier takes the save's API client (the remote store's) and joins with C-328's shared
##                    connection (parcel_room_online.gd: its base's /parcels/online, the sign-in token as `authorization:
##                    Bearer`, no x-p0-* header); none without a token (the local stand-in, signed out): the pier is one
##                    player's, no pill; P0's handshake and address are as they were;
##   the others       a joined layer's people walk on the deck (OnlineCrowd), each with the name over their head (D-819's
##                    tag: 22 high, the same on the screen however the view zooms, at most 120 wide, `Traveller 8c3f` for
##                    one without a name; none over the player), the crowd's own Label3D names off, the names over the
##                    pier's world hints and under its bar; the shared people pill left of the place chip, 8 apart on its
##                    row, counts the layer, the player too; its tap opens SEN-C-330's people drawer (Back closes it), a
##                    tap on another's figure their name card, its drawer over the gesture bar (C-380); one leaving
##                    goes, and only with their `left` (C-380); the safety layer takes a scene tap first and is closed
##                    once the pier is left; C-410: its `Blocked Mia` is D-819 figure 2's dark glass pill, centred, one
##                    line, 12 under the top bar, clear of the bar, the people pill and the place chip;
##   their lines      another's cast, reel and catch drawn on their float and line at the pier's bay (not the P0 pond's
##                    0.11), with the pier's float and ink line;
##   our line         a cast, the bite, the reel (its hold and fish) and the catch go to the room as the panel moves, the
##                    rig's action with them (fishing_wait, fishing_reel); the catch stays told after the panel stows,
##                    until the player walks (then `none`); the save hears only its own commands (visit_pier, cast_line,
##                    reel_line), none from the room;
##   layers           Layer 2 says so once (P0's toast); a page over the pier leaves the room and comes back into it;
##                    leaving the pier leaves it.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_online.gd
## Loaded at run time, as Pier (it uses the Avatar autoload, which a preload here would compile before).
var RoomOnline: GDScript

## SEN-C-330's safety layer as the pier sees it: takes the taps it is told to, and is closed once.
class SafetyStub extends RefCounted:
	var take := false
	var picks := 0
	var closes := 0
	func pick(_screen: Vector2) -> bool:
		picks += 1
		return take
	func close() -> void: closes += 1

## SEN-C-330's server as the safety layer asks it (ParcelSafetyApi): every Block kept.
class SafetyAnswers extends RefCounted:
	var blocked: Array = []
	func block(peer: int) -> bool:
		blocked.append(peer)
		return true
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")

## A room connection that never connects: the test plays the server (its messages and frames), and keeps what it sends.
class RoomStub extends P0Online:
	var sent: Array = []
	func _init() -> void:
		transport = func(m: Dictionary) -> void: sent.append(m.duplicate(true))
	func _connect() -> void:
		_reset()
	func _process(dt: float) -> void:
		if not _stopped and epoch != 0: _tick(dt)
	func say(m: Dictionary) -> void:
		_message(JSON.stringify(m))
	func fishes() -> Array:
		return sent.filter(func(m: Dictionary) -> bool: return m.t == "fish")
	func actions() -> Array:
		return sent.filter(func(m: Dictionary) -> bool: return m.t == "input").map(func(m: Dictionary) -> String: return str(m.action))

var _tick_no := 0

func _run() -> void:
	summary = "PARCEL_PIER_ONLINE"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	RoomOnline = load("res://modules/dynamic_farm/parcel_room_online.gd")
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	_connection_checks()
	var store := _flaky("online")
	var pier := _open_pier(store)
	router.stack.append(pier)
	await _until_read(pier)
	_check(pier.online == null and pier.get_node_or_null("Room") == null and not pier.people_pill.is_visible_in_tree(),
		"the local stand-in has no sign-in: no room, no people capsule (the pier is one player's)")
	var room := RoomStub.new()
	pier.attach_online(room)
	_check(room.join_message().outpost == "df-pier:aquatic_park" and room.join_message().at == [pier.actor.position.x, pier.actor.position.z],
		"the pier joins its room where the player stands: %s" % [room.join_message()])
	await _others(pier, room)
	await _their_line(pier, room)
	await _our_line(pier, room, store)
	await _layers(pier, room)
	var safety := SafetyStub.new()
	pier.safety = safety
	safety.take = true
	_check(pier.tap_scene(pier.cam.unproject_position(pier.walkable_point(pier.entrance))) and safety.picks == 1 and not pier.actor.mover.is_moving(),
		"SEN-C-330's safety layer takes a scene tap first (a name card): the player does not walk")
	root.remove_child(pier)
	_check(room._stopped and safety.closes == 1 and pier.safety == null, "leaving the pier leaves the room and closes the safety layer once")
	router.stack.erase(pier)
	pier.free()
	_finish(router, real_router)

func _connection_checks() -> void:
	var signed_out := ApiClient.new("https://farm.sensenjoy.cn/dynamicfarm/v1")
	_check(not RoomOnline.can_join(null) and not RoomOnline.can_join(signed_out), "no API client or no token: no room")
	var client := ApiClient.new("https://farm.sensenjoy.cn/dynamicfarm/v1")
	client.token = "tok-123"
	var o: P0Online = RoomOnline.connection(client)
	_check(RoomOnline.can_join(client) and o.url == "wss://farm.sensenjoy.cn/dynamicfarm/v1/parcels/online", "the room's address is the API's /parcels/online, wss: %s" % o.url)
	_check(o.handshake_headers() == PackedStringArray(["authorization: Bearer tok-123"]),
		"the handshake carries the sign-in token alone, no x-p0-* header: %s" % [o.handshake_headers()])
	_check(o.trace == "PARCEL_ROOM", "C-380: the room logs who comes and goes, ids only, under PARCEL_ROOM (%s)" % o.trace)
	o.free()
	# C-380 (V-1345): the gesture bar's inset in HUD units: 132 of 2400 device px at the bottom is 44 of an 800 high HUD.
	_check(is_equal_approx(RoomOnline.bottom_inset(Rect2i(0, 96, 1080, 2172), Vector2i(1080, 2400), 800.0), 44.0)
		and RoomOnline.bottom_inset(Rect2i(0, 0, 1080, 2400), Vector2i(1080, 2400), 800.0) == 0.0
		and RoomOnline.bottom_inset(Rect2i(), Vector2i(1080, 2400), 800.0) == 0.0,
		"the safe area's bottom inset, in the HUD's units (none reported: none)")
	var remote: Node3D = (load(SCENE) as PackedScene).instantiate()
	remote.setup({"store": RemoteStore.new(client, PARCEL, "r8"), "parcel_id": PARCEL})
	var local: Node3D = (load(SCENE) as PackedScene).instantiate()
	local.setup({"store": LocalStore.new(PARCEL, DIR), "parcel_id": PARCEL})
	_check(remote.online_client == client and local.online_client == null, "the pier joins with the remote save's API client; the local stand-in has none")
	remote.free()
	local.free()
	var p0 := P0Online.new()
	p0.player_id = "p0-player"
	p0.access_key = "key"
	var headers := p0.handshake_headers()
	_check(headers.has("x-p0-player: p0-player") and headers.has("x-p0-key: key") and not Array(headers).any(func(h: String) -> bool: return h.begins_with("authorization")),
		"P0's handshake is as it was: %s" % [headers])
	_check(p0.trace == "", "P0's rooms log nothing")
	_check(P0Online.ws_url("http://127.0.0.1:3110/v1") == "ws://127.0.0.1:3110/v1/p0/online", "P0's address is as it was")
	p0.free()

## A frame v1 (the server's snapshot) of `members` [{id, x, z, yaw?, action?}] for `epoch`.
func _frame(epoch: int, members: Array) -> PackedByteArray:
	_tick_no += 1
	var b := PackedByteArray()
	b.resize(P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * members.size())
	b.encode_u16(0, 1)
	b.encode_u32(2, _tick_no)
	b.encode_u32(6, epoch)
	b.encode_u16(10, members.size())
	for i in members.size():
		var m: Dictionary = members[i]
		var at := P0Online.FRAME_HEADER + P0Online.FRAME_MEMBER * i
		b.encode_u16(at, int(m.id))
		b.encode_float(at + 2, float(m.x))
		b.encode_float(at + 6, float(m.z))
		b.encode_float(at + 10, float(m.get("yaw", 0.0)))
		b[at + 18] = int(m.get("action", 0))
		b.encode_u32(at + 20, _tick_no)
	return b

## Where the others stand: on the deck, a little way from the player.
func _deck(pier: Node3D, dx: float) -> Vector3:
	return pier.walkable_point(pier.actor.position + Vector3(dx, 0, -1.0))

func _others(pier: Node3D, room: RoomStub) -> void:
	room.say({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false,
		"self": 1, "epoch": 1, "spawn": [pier.actor.position.x, pier.actor.position.z]})
	room.say({"t": "roster", "count": 2, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"},
		{"id": 2, "player": "bbbb0000", "name": "Mia"}]})
	await process_frame
	await process_frame
	var chip: Control = pier.people_pill
	var place: Control = pier._top.get_node("Place")
	_check(chip.is_visible_in_tree() and chip.count_label.text == "2", "joined: the people pill shows the layer, the player too (%s)" % chip.count_label.text)
	var c := chip.get_global_rect()
	var p := place.get_global_rect()
	_check(absf(p.position.x - c.end.x - pier.PILL_GAP) <= 1.0 and absf(c.get_center().y - p.get_center().y) <= 1.0 and c.position.x > 0.0,
		"… left of the place chip on its row, %d apart (capsule %s, place %s)" % [pier.PILL_GAP, c, p])
	_check(c.size.y >= 30.0 and c.size.y <= 32.0 and c.size.x >= 52.0, "… 30 high, at least 52 wide (%s)" % c.size)
	var bar: Array = pier._top.get_children().map(func(n: Node) -> String: return str(n.name))
	_check(bar == ["Back", "PeopleSlot", "Place", "EnergySlot"] and pier.energy_chip.get_parent().name == &"EnergySlot",
		"no key is added to the top bar: the pill between Back and the place (C-645: the Energy capsule in its slot): %s" % [bar])
	# C-633 (SEN-C-622 §4 item 1): on a 360 phone the pill made the row 25 wider than the screen and the Energy capsule ran
	# 13 off it; the place and the city now cut with … and the capsule keeps whole on the screen, clear of the place.
	# Wide again, they show whole.
	var was := root.size
	root.size = Vector2i(360, 780)
	await process_frame
	await process_frame
	var energy: UiEnergyChip = pier.energy_chip
	var face: Rect2 = energy.visual_rect()
	var place_at: Rect2 = place.get_global_rect()
	var screen_w: float = pier.get_viewport().get_visible_rect().size.x
	_check(screen_w == 360.0 and energy.is_visible_in_tree() and face.end.x <= screen_w - UiTokens.SIZE_SCREEN_EDGE + 0.5
		and face.position.x >= place_at.end.x and is_equal_approx(face.size.x, UiTokens.SIZE_HUD_CLAY_ENERGY_W),
		"C-633: in the room the Energy capsule stays whole on the %d px screen, right of the place (%s, place %s)" % [screen_w, face, place_at])
	var capsule: Variant = place
	var lines: Array[Label] = [capsule.label(), capsule.detail_label()]
	var whole := func(line: Label) -> float:
		return line.get_theme_font(&"font").get_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, -1, line.get_theme_font_size(&"font_size")).x
	var title: Label = lines[0]
	_check(title.text == "Aquatic Park Pier" and title.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE
		and title.size.x < whole.call(title) - 1.0 and title.size.x > whole.call(title) * 0.5,
		"C-633: … the place `%s` cuts with … in what is left (%.0f of %.0f)" % [title.text, title.size.x, whole.call(title)])
	_check(lines[1].text == "San Francisco" and lines[1].size.x >= whole.call(lines[1]) - 0.5,
		"C-633: … the city, shorter, shows whole (%.0f of %.0f)" % [lines[1].size.x, whole.call(lines[1])])
	_check(pier._top.get_children().map(func(n: Node) -> String: return str(n.name)) == bar, "C-633: … the bar's keys and order as they were")
	# C-645: with the pill, not fishing and fishing (the panel open as a cast opens it, its Stop key at the row's end), on
	# the 360 phone and a tablet's portrait (C-542#192: the place ran under the Energy capsule's links).
	for screen: Vector2i in [Vector2i(360, 780), Vector2i(800, 1280)]:
		root.size = screen
		await process_frame
		await process_frame
		for row: Array in TopRow.checks(pier, "%d, pill, not fishing" % screen.x): _check(row[0], row[1])
		pier.panel.host = pier
		pier.panel.show()
		pier.panel._fit()
		await process_frame
		await process_frame
		for row: Array in TopRow.checks(pier, "%d, pill, fishing" % screen.x): _check(row[0], row[1])
		if screen.x == 360:
			_check(title.size.x < whole.call(title) - 1.0 and title.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE,
				"C-645: 360, fishing: the place cuts with … in what the Stop key leaves (%.0f of %.0f)" % [title.size.x, whole.call(title)])
		pier.panel.hide()
		pier.panel.host = null
		await process_frame
		await process_frame
		_check(is_equal_approx(pier._top.offset_right, -UiTokens.SIZE_SCREEN_EDGE), "C-645: %d, the panel shut: the bar reaches the edge again" % screen.x)
	root.size = was
	await process_frame
	await process_frame
	for line in lines:
		_check(line.size.x >= whole.call(line) - 0.5, "C-633: on a wider screen `%s` shows whole again (%.0f)" % [line.text, line.size.x])
	var pressed := [0]
	pier.people_pressed.connect(func(): pressed[0] += 1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	chip._gui_input(up)
	_check(pressed[0] == 1, "the pill's tap is people_pressed")
	var layer: Control = pier.safety
	_check(layer != null and layer.name == "RoomSafety" and not layer.stack.is_empty() and layer.rows().size() == 2 and layer._title().begins_with("Aquatic Park"),
		"… which opens SEN-C-330's people drawer over the pier: %s" % [layer._title() if layer else null])
	var view_h: float = pier.get_viewport().get_visible_rect().size.y
	_check(layer != null and is_equal_approx(layer.safe_bottom, RoomOnline.safe_bottom(view_h)) and layer.people != null
		and is_equal_approx(layer.people.safe_bottom, layer.safe_bottom),
		"C-380: the drawer keeps its last row over the gesture bar, as Washington Square's (%s)" % [layer.safe_bottom if layer else null])
	_check(pier.is_back_navigation_locked() and layer.stack.is_empty() and not pier._leaving, "Android Back closes the drawer, not the pier")
	_check(pier.world_hints.get_index() < pier.player_tags.get_index() and pier.player_tags.get_index() < pier._top.get_index()
		and pier.wait_spinner.get_parent() == pier.world_hints, "the names draw over the world hints (the read's spinner, the catch's line) and under the bar")
	_check(not pier.toast.current_text().begins_with("Layer"), "Layer 1 says nothing")
	var mia := _deck(pier, 1.2)
	var frame := func() -> void: room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}, {"id": 2, "x": mia.x, "z": mia.z, "action": 1}]))
	await _until(func() -> bool: return _tag_of(pier, 2) == "Mia" and _rig(pier, 2) != null, 3.0, frame)
	_check(pier.crowd.actors.has(2) and not pier.crowd.actors.has(1) and _tag_of(pier, 2) == "Mia" and _tag_of(pier, 1) == "",
		"another at the pier walks on the deck with their name over their head; none over the player")
	var rig: Variant = _rig(pier, 2)
	_check(rig != null and rig.root.visible and (rig.root.global_position - mia).length() < 0.05 and not rig.label.visible,
		"… an animated rig where the room says (%s), the crowd's own Label3D name off" % [rig.root.global_position if rig else null])
	var tag: Control = pier.player_tags.tag(2)
	var head: Vector2 = pier.cam.unproject_position(mia + Vector3.UP * RoomOnline.NameTags.HEAD_M)
	_check(is_equal_approx(tag.size.y, 22.0) and absf(tag.get_global_rect().end.y - (head.y - 6.0)) <= 1.0 and absf(tag.get_global_rect().get_center().x - head.x) <= 1.0,
		"the tag is 22 high, 6 over the head (%s, head %s)" % [tag.get_global_rect(), head])
	var tag_w := tag.size.x
	await _stacked(pier, room, layer, mia)
	var at: Vector2 = pier.cam.unproject_position(mia + Vector3.UP * 0.9)
	_check(pier.tap_scene(at) and is_instance_valid(layer.card) and layer.card_peer == 2 and not pier.actor.mover.is_moving(),
		"a tap on Mia's figure opens her name card (R5), the player stays")
	# C-410 (D-819 figure 2): Block on her card, kept: `Blocked Mia` is the dark glass pill under the top bar.
	var answers := SafetyAnswers.new()
	layer.api = answers
	layer.card.block_pressed.emit()   # C-524: its `···` menu's Block
	await process_frame
	layer.stack.card().move_pressed.emit()
	await process_frame
	await process_frame
	var t: ToastLayer = layer.toast
	var pill: Control = t._panel
	var box := pill.get_theme_stylebox(&"panel") as UiStyleBox
	var bar_rect: Rect2 = pier._top.get_global_rect()
	_check(answers.blocked == [2] and t.current_text() == "Blocked Mia" and t.current_severity() == ToastLayer.Severity.SUCCESS
		and t.is_pill() and box.bg_color == UiTokens.COLOR_GLASS_FILL_STRONG and is_equal_approx(pill.size.y, UiTokens.SIZE_TOAST_MIN_H)
		and t.label().get_line_count() == 1 and absf(pill.position.x * 2.0 + pill.size.x - t.size.x) <= 1.0,
		"C-410: `Blocked Mia` is D-819 figure 2's dark glass pill, centred, one line (%s)" % pill.get_global_rect())
	_check(is_equal_approx(pill.get_global_rect().position.y, bar_rect.end.y + UiTokens.SPACE_S5)
		and is_equal_approx(t.pill_top(), pier.safety_toast_top())
		and [pier._top, pier.people_pill, place].all(func(c: Control) -> bool: return not pill.get_global_rect().intersects(c.get_global_rect())),
		"… 12 under the top bar, clear of the bar, the people pill and the place chip (bar %s, pill %s)" % [bar_rect, pill.get_global_rect()])
	t.dismiss()
	layer.close()
	pier.p0_zoom(0.8)
	pier.p0_zoom_end()
	for i in 20:
		frame.call()
		await process_frame
	_check(is_equal_approx(tag.size.y, 22.0) and is_equal_approx(tag.size.x, tag_w), "… the same size on the screen however the view zooms (C-W6)")
	pier._pinch = pier.ElasticZoom.new(pier.ZOOM_RANGE.x, pier.ZOOM_RANGE.y)
	pier._set_zoom(1.0)
	room.say({"t": "peer", "count": 3, "member": {"id": 3, "player": "8c3fd00d"}})
	room.say({"t": "peer", "count": 4, "member": {"id": 4, "player": "9d00e11e", "name": "Sunflower_Fisherman_of_the_Bay"}})
	var two := _deck(pier, -1.2)
	var three := _deck(pier, 2.4)
	var more := func() -> void: room._frame(_frame(1, [{"id": 2, "x": mia.x, "z": mia.z}, {"id": 3, "x": two.x, "z": two.z}, {"id": 4, "x": three.x, "z": three.z}]))
	await _until(func() -> bool: return _tag_of(pier, 3) != "" and _tag_of(pier, 4) != "", 3.0, more)
	_check(_tag_of(pier, 3) == "Traveller 8c3f", "one without a name is P0's Traveller and their handle's first four (%s)" % _tag_of(pier, 3))
	var long_tag: Control = pier.player_tags.tag(4)
	_check(long_tag.size.x <= 120.0 + 0.5 and long_tag.size.x >= 100.0 and (long_tag.get_child(0) as Label).text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
		"a long name is cut with … at 120 wide (%.0f)" % long_tag.size.x)
	_check(chip.count_label.text == "4", "the pill counts them (%s)" % chip.count_label.text)
	room.say({"t": "left", "id": 3, "count": 3})
	room.say({"t": "left", "id": 4, "count": 2})
	for i in 3:
		more.call()
		await process_frame
	_check(_tag_of(pier, 3) == "" and _tag_of(pier, 4) == "" and not pier.crowd.actors.has(3) and chip.count_label.text == "2",
		"the ones who leave go, their names with them (%s)" % chip.count_label.text)
	# C-380 (V-1346): only their `left` takes someone out — a roster missing Mia, or frames without her, are no leave.
	room.say({"t": "roster", "count": 1, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"}]})
	for i in 3:
		room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}]))
		await process_frame
	_check(chip.count_label.text == "2" and pier.crowd.actors.has(2) and _tag_of(pier, 2) == "Mia",
		"no `left` for Mia: she stays, the pill at 2 (%s)" % chip.count_label.text)

## C-733 (C-731's V-2651, as Washington Square's): Mia on the player's spot, a tap on her name is her name card, not the
## player's emote ring; a little in front of the player her name lies over the player's figure, and a tap there is her
## card too; in front of the player, a tap on them both is her card; Mia behind the player, or gone back to `back`, a tap
## on the player is still the ring.
func _stacked(pier: Node3D, room: RoomStub, layer: Control, back: Vector3) -> void:
	var me: Vector3 = pier.actor.position
	var toward := Vector3(pier.cam.global_basis.z.x, 0, pier.cam.global_basis.z.z).normalized()
	var body: Vector2 = pier.cam.unproject_position(me + Vector3.UP * 0.8)
	await _put(pier, room, me)
	var tag: Control = pier.player_tags.tag(2)
	_check(tag != null and tag.visible and pier.can_emote(), "C-733: Mia on the player's spot, her name over her")
	if tag == null: return
	var on_name: Vector2 = tag.get_global_rect().get_center()
	_check(not pier.emote_tap(on_name, on_name, 10) and not pier.emotes.ring_open and pier.tap_scene(on_name)
		and is_instance_valid(layer.card) and layer.card_peer == 2 and not pier.actor.mover.is_moving(),
		"… a tap on her name is her name card, not the emote ring; the player stays")
	layer.close()
	await _put(pier, room, me + toward * 0.6)
	on_name = tag.get_global_rect().get_center()
	_check(pier.Emotes.self_tap(pier.actor.screen_box(pier.cam), on_name, on_name, 10),
		"C-733: Mia a little in front, her name over the player's figure (%s, figure %s)" % [tag.get_global_rect(), pier.actor.screen_box(pier.cam)])
	_check(not pier.emote_tap(on_name, on_name, 10) and not pier.emotes.ring_open and pier.tap_scene(on_name) and layer.card_peer == 2,
		"… a tap on her name there is her name card, not the emote ring")
	layer.close()
	await _put(pier, room, me + toward * 0.4)
	_check(not pier.emote_tap(body, body, 10) and not pier.emotes.ring_open and pier.tap_scene(body) and layer.card_peer == 2,
		"C-733: Mia in front of the player: a tap on them both is her name card")
	layer.close()
	await _put(pier, room, me - toward * 0.4)
	_check(pier.emote_tap(body, body, 10) and pier.emotes.ring_open and not is_instance_valid(layer.card),
		"C-733: Mia behind the player: a tap on the player is the emote ring")
	pier.emotes.close_ring()
	await _put(pier, room, back)
	_check(pier.emote_tap(body, body, 10) and pier.emotes.ring_open, "C-733: Mia gone from the player: a tap on the player is the ring")
	pier.emotes.close_ring()

## Mia (2) walks to `at` (world), the player standing; her name follows.
func _put(pier: Node3D, room: RoomStub, at: Vector3) -> void:
	var step := func() -> void: room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}, {"id": 2, "x": at.x, "z": at.z}]))
	var there := func() -> bool:
		var rig: Variant = _rig(pier, 2)
		return rig != null and Vector2(rig.root.global_position.x - at.x, rig.root.global_position.z - at.z).length() < 0.05
	await _until(there, 3.0, step)
	for i in 3:
		step.call()
		await process_frame

## The name shown over `id` ("" none).
func _tag_of(pier: Node3D, id: int) -> String:
	var t: Control = pier.player_tags.tag(id)
	return (t.get_child(0) as Label).text if t != null and t.visible else ""

func _rig(pier: Node3D, id: int) -> Variant:
	for entry: Dictionary in pier.crowd.rigs:
		if int(entry.id) == id and (entry.root as Node3D).visible: return entry
	return null

## Mia casts, the fish bites, she reels and lands it: drawn on her float and line, at the pier's bay.
func _their_line(pier: Node3D, room: RoomStub) -> void:
	var mia: Vector3 = pier.crowd.actors[2].target
	var landing := Vector2(mia.x, mia.z) + Vector2(0, 3)
	var state := {"phase": "waiting", "age": 0.0}
	var tell := func() -> void:
		room._frame(_frame(1, [{"id": 2, "x": mia.x, "z": mia.z, "action": 13 if state.phase == "waiting" else 14}]))
		var line := {"id": 2, "sequence": 1, "target": [landing.x, landing.y], "phase": state.phase, "age": state.age,
			"cast_age": 2.0, "held": state.phase == "playing", "fish": 0.5}
		if state.phase == "result": line.merge({"outcome": "caught", "fish_id": "fish_crucian"})
		room.say({"t": "fishing", "epoch": 1, "members": [line]})
	await _until(func() -> bool: return _rig(pier, 2) != null and is_instance_valid(_rig(pier, 2).get("fishing_view")), 3.0, tell)
	var rig: Variant = _rig(pier, 2)
	var view: Node3D = rig.get("fishing_view") if rig != null else null
	_check(view != null and view.remote, "another's line out is drawn at her rig")
	if view == null: return
	await _until(func() -> bool: return false, 0.3, tell)
	_check(is_equal_approx(view.water_y, pier.water_y + 0.02) and absf(view._landing.y - (pier.water_y + 0.11)) < 0.001
		and absf(view.bobber_position.y - (pier.water_y + 0.11)) < 0.1,
		"… her float on the bay where her line landed (%.2f, the bay %.2f), not the P0 pond's height" % [view.bobber_position.y, pier.water_y])
	_check(is_equal_approx(view.float_scale, pier.FLOAT_SCALE) and is_equal_approx(view.line_px, pier.LINE_PX) and view.line_color == pier.LINE_INK,
		"… with the pier's float and ink line, as the player's own")
	state.phase = "playing"
	await _until(func() -> bool: return view._phase == "playing" and view.pull > 0.5, 2.0, tell)
	_check(view._phase == "playing" and view.pull > 0.5, "her reel: the rod bends as she holds (%.2f)" % view.pull)
	state.phase = "result"
	await _until(func() -> bool: return view._phase == "result", 2.0, tell)
	await _until(func() -> bool: return view._catch.visible, 0.5, tell)
	_check(view._phase == "result" and view._catch.visible, "her catch leaves the water")
	room.say({"t": "fishing", "epoch": 1, "members": []})
	await _until(func() -> bool: return not is_instance_valid(_rig(pier, 2).get("fishing_view")), 2.0,
		func() -> void: room._frame(_frame(1, [{"id": 2, "x": mia.x, "z": mia.z}])))
	_check(not is_instance_valid(_rig(pier, 2).get("fishing_view")), "her line in: the rod goes")

## The player casts; the reel plays (auto_play) on a new account's sure bite and lands. The room hears every phase.
func _our_line(pier: Node3D, room: RoomStub, store: FlakyStore) -> void:
	room.sent.clear()
	var before: Array = store.sent.duplicate()
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "a tap on the water")
	await _until(func() -> bool: return pier.panel.visible and not pier.panel.phase in ["ready", "casting"], WALK_S + REPLY_S)
	for row: Array in TopRow.checks(pier, "pill, cast (%s)" % pier.panel.phase): _check(row[0], row[1])   # C-645: the real cast
	await _until(func() -> bool: return pier.panel.phase == "result", WALK_S + REEL_S)
	await _until(func() -> bool: return not pier.panel.visible, REPLY_S)
	for i in 10: await process_frame
	var fishes := room.fishes()
	var phases := []
	for m: Dictionary in fishes:
		if phases.is_empty() or phases.back() != m.phase: phases.append(m.phase)
	_check(phases == ["casting", "waiting", "hook", "playing", "result"], "the room hears the line as the panel moves: %s" % [phases])
	var casting: Dictionary = fishes[0] if not fishes.is_empty() else {}
	_check(casting.get("target") == [snappedf(pier.panel.landing.x, 0.01), snappedf(pier.panel.landing.z, 0.01)] and int(casting.get("epoch", 0)) == 1,
		"… the cast with where it lands")
	var reel := fishes.filter(func(m: Dictionary) -> bool: return m.phase == "playing")
	_check(not reel.is_empty() and reel.all(func(m: Dictionary) -> bool: return m.held is bool and m.fish is float), "… the reel with its hold and the fish (%d)" % reel.size())
	var last: Dictionary = store.inner._load().farm.fishing.last
	var result: Dictionary = fishes.back() if not fishes.is_empty() else {}
	_check(result.get("phase") == "result" and result.get("outcome") == "caught" and result.get("fish_id") == str(last.fish),
		"… the catch the save landed (%s, the save's %s)" % [result, last.fish])
	var acts := room.actions()
	_check(acts.has("fishing_wait") and acts.has("fishing_reel"), "the rig's action goes with it: %s" % [_squash(acts)])
	var sent: Array = store.sent.slice(before.size())
	_check(sent == ["cast_line", "reel_line"], "the save hears only the player's own commands: %s" % [sent])
	var told := room.fishes().size()
	for i in 30: await process_frame
	_check(room.fishes().size() == told and pier.line_state().phase == "result", "the catch stays told after the panel stows while the player stands")
	var deck: Vector3 = pier.walkable_point(pier.entrance)
	_check(pier.tap_scene(pier.cam.unproject_position(deck)), "a tap on the deck walks")
	await _until(func() -> bool: return room.fishes().back().phase == "none" and room.actions().back() == "run", 2.0)
	_check(room.fishes().back().phase == "none" and room.actions().back() == "run", "walking takes the line in (none) and runs (%s, %s, %s)" % [room.fishes().back(), room.actions().slice(-3), pier.actor.state])
	await _until(func() -> bool: return not pier.actor.mover.is_moving(), WALK_S)

func _squash(a: Array) -> Array:
	var out := []
	for v in a: if out.is_empty() or out.back() != v: out.append(v)
	return out

func _layers(pier: Node3D, room: RoomStub) -> void:
	room.say({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 2, "capacity": 12, "rejoined": false,
		"self": 7, "epoch": 2, "spawn": [0, 0]})
	room.say({"t": "roster", "count": 1, "members": [{"id": 7, "player": "aaaa0000", "name": "Me"}]})
	await process_frame
	_check(pier.toast.current_text() == "Layer 1 is full · you're in Layer 2", "Layer 2 says so once (%s)" % pier.toast.current_text())
	_check(pier.people_pill.count_label.text == "1" and pier.crowd.actors.is_empty(), "alone in the layer: the pill says 1")
	pier.suspend()
	await process_frame
	_check(room._held and room._stopped and not pier.people_pill.is_visible_in_tree(), "a page over the pier leaves the room")
	pier.resume()
	await process_frame
	_check(not room._held and not room._stopped and room.outpost == "df-pier:aquatic_park" and room.join_message().at == [pier.actor.position.x, pier.actor.position.z],
		"… and the pier joins again on its return, where the player stands now (%s)" % [room.join_message().at])
	room.say({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 2, "capacity": 12, "rejoined": true,
		"self": 7, "epoch": 3, "spawn": [0, 0]})
	room.say({"t": "roster", "count": 1, "members": [{"id": 7, "player": "aaaa0000", "name": "Me"}]})
	await process_frame
	_check(pier.people_pill.is_visible_in_tree() and pier.people_pill.count_label.text == "1", "… back in its layer, the pill with it")
