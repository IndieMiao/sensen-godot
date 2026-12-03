extends "res://tests/dynamic_farm/test_parcel_pier_online.gd"
## C-394: the fixed emotes (SEN-C-305 §2.4; SEN-C-327 D-819 图 3, 3A; SEN-Q-492 R4), at the pier, headless on the local
## stand-in for the parcel save and the pier online test's RoomStub (the server's messages handed in, what the pier sends
## kept). Checked:
##   the tap         a press on the player's own figure (its screen box grown 8), up within 250 ms, moved at most 8, opens
##                   the ring of four over the head (Wave, Thumbs up, Heart, Laugh; Ø48 keys, their icons SEN-C-393's 128
##                   cut, screen-reader names only); a press held longer, one that drags (the joystick) or one beside the
##                   figure does not; walking or a cast under way it does not either;
##   the ring        over the names and under the top bar; no key is added to the HUD; a press outside folds it, as do 4 s
##                   with nothing pressed and Android Back;
##   sending         a key folds the ring, puts its bubble 6 over the head (Ø40, tail 6) for 2 s, then it goes; Heart hops
##                   the rig, Wave plays its clip; the room hears `{t:'emote', epoch, emote}`; the join names the four;
##   cooldown        3 s: the ring opens with its keys at half opacity and the arc of what is left; a key then sends nothing
##                   and the ring stays; once over, a key sends again;
##   the others      Mia's emote from the room puts its bubble 6 over her name tag, her rig plays Wave or hops; a stale
##                   epoch, the player's own id or someone not in the layer is ignored; she leaves, her bubble goes;
##   alone           no room (signed out): the ring and the bubble work, nothing is sent.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_emotes.gd
var Emotes: GDScript
## online_crowd.gd, loaded at run time with the rest (it uses autoloads).
var OnlineCrowd: GDScript

func _run() -> void:
	summary = "PARCEL_EMOTES"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	RoomOnline = load("res://modules/dynamic_farm/parcel_room_online.gd")
	Emotes = load("res://modules/dynamic_farm/parcel_emotes.gd")
	OnlineCrowd = load("res://modules/net/online_crowd.gd")
	_unit_checks()
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var store := _flaky("emotes")
	var pier := _open_pier(store)
	router.stack.append(pier)
	await _until_read(pier)
	await _alone(pier)
	var room := RoomStub.new()
	pier.attach_online(room)
	_check(room.join_message().get("emotes", []) == ["wave", "thumbs_up", "heart", "laugh"], "the join names the four emotes it draws: %s" % [room.join_message()])
	room.say({"t": "joined", "protocol": 1, "outpost": "df-pier:aquatic_park", "room": 1, "capacity": 12, "rejoined": false,
		"self": 1, "epoch": 1, "spawn": [pier.actor.position.x, pier.actor.position.z]})
	room.say({"t": "roster", "count": 2, "members": [{"id": 1, "player": "aaaa0000", "name": "Me"}, {"id": 2, "player": "bbbb0000", "name": "Mia"}]})
	var mia := _deck(pier, 1.4)
	var frame := func() -> void: room._frame(_frame(1, [{"id": 1, "x": pier.actor.position.x, "z": pier.actor.position.z}, {"id": 2, "x": mia.x, "z": mia.z}]))
	await _until(func() -> bool: return _tag_of(pier, 2) == "Mia" and _rig(pier, 2) != null, 3.0, frame)
	await _tap(pier)
	await _send(pier, room)
	await _cooldown(pier, room)
	await _others_emote(pier, room, frame)
	await _not_while(pier)
	root.remove_child(pier)
	router.stack.erase(pier)
	pier.free()
	_finish(router, real_router)

func _unit_checks() -> void:
	var box := Rect2(100, 200, 40, 90)
	_check(Emotes.self_tap(box, Vector2(93, 205), Vector2(93, 205), 250) and Emotes.self_tap(box, Vector2(147, 289), Vector2(147, 281), 10),
		"a tap on one's own figure: inside its box grown 8, up within 250 ms, moved at most 8")
	_check(not Emotes.self_tap(box, Vector2(91, 205), Vector2(91, 205), 10) and not Emotes.self_tap(box, Vector2(120, 250), Vector2(120, 250), 251)
		and not Emotes.self_tap(box, Vector2(120, 250), Vector2(128.5, 250), 10) and not Emotes.self_tap(Rect2(), Vector2.ZERO, Vector2.ZERO, 0),
		"… not 9 outside it, not held 251 ms, not moved 8.5 (the joystick), not without a box")
	var head := Vector2(180, 400)
	var points: Array = Emotes.ring_points(head, 360.0)
	var ok: bool = points.size() == 4
	for i in points.size():
		ok = ok and (points[i] as Vector2).y + Emotes.KEY * 0.5 <= head.y - Emotes.RING_CLEAR + 0.01
		if i > 0: ok = ok and (points[i] as Vector2).distance_to(points[i - 1]) >= Emotes.KEY + 4.0 and (points[i] as Vector2).x > (points[i - 1] as Vector2).x
	_check(ok and absf((points[0] as Vector2).y - (points[3] as Vector2).y) < 0.01 and (points[1] as Vector2).y < (points[0] as Vector2).y
		and absf(((points[0] as Vector2).x + (points[3] as Vector2).x) * 0.5 - head.x) < 0.01,
		"the ring's four keys over the head on an arc, the outer ones lower, apart, centred: %s" % [points])
	var edge: Array = Emotes.ring_points(Vector2(10, 400), 360.0)
	_check((edge[0] as Vector2).x - Emotes.KEY * 0.5 >= Emotes.RING_EDGE - 0.01, "by the screen's side the ring stays on it: %s" % [edge])
	_check(OnlineCrowd.emote_hop(0.0) == 0.0 and OnlineCrowd.emote_hop(OnlineCrowd.EMOTE_HOP_S * 0.5) > 0.15 and OnlineCrowd.emote_hop(OnlineCrowd.EMOTE_HOP_S) == 0.0,
		"a hop rises and lands in %.2f s" % OnlineCrowd.EMOTE_HOP_S)
	for k: String in Emotes.KINDS:
		var tex: Texture2D = Emotes.ICONS[k]
		_check(tex != null and tex.get_width() == 128, "%s: SEN-C-393's icon, the 128 cut" % k)


## The player's head on the screen and a point on their figure.
func _head(pier: Node3D) -> Vector2: return Emotes.head_of(pier.actor.screen_box(pier.cam))
func _body(pier: Node3D) -> Vector2: return pier.actor.screen_box(pier.cam).get_center()

## A press and release on the pier's touchpad at `at` (moved to `to`), held `held_s`.
func _press(pier: Node3D, at: Vector2, to := Vector2.INF, held_s := 0.0) -> void:
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.pressed = true
	down.position = at
	pier._pad._gui_input(down)
	if to.is_finite():
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = to
		pier._pad._gui_input(drag)
	if held_s > 0.0: await create_timer(held_s).timeout
	var up := InputEventScreenTouch.new()
	up.index = 0
	up.pressed = false
	up.position = to if to.is_finite() else at
	pier._pad._gui_input(up)
	pier.p0_joystick(Vector2.ZERO)
	await process_frame

## A key's tap (its release).
func _key(pier: Node3D, kind: String) -> void:
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	pier.emotes.key(kind)._gui_input(up)

func _keys_up(pier: Node3D) -> bool:
	for k: String in Emotes.KINDS:
		if not pier.emotes.key(k).visible: return false
	return true

## Signed out: the ring opens and the bubble shows over the head; nothing goes anywhere.
func _alone(pier: Node3D) -> void:
	_check(pier.online == null and pier.emotes != null, "the local stand-in: no room, the emotes all the same")
	await _press(pier, _body(pier))
	_check(pier.emotes.ring_open and _keys_up(pier), "alone, a tap on one's own figure opens the ring")
	_key(pier, "thumbs_up")
	_check(not pier.emotes.ring_open and pier.emotes.bubble(Emotes.SELF) != null, "… a key shows its bubble over the head (only the player sees it)")
	pier.emotes.close()
	pier.emotes.cooldown_left = 0.0
	await process_frame

func _tap(pier: Node3D) -> void:
	var hud: Control = pier._hud_root
	var names: Array = hud.get_children().map(func(n: Node) -> String: return str(n.name))
	_check(pier.emotes.get_index() == pier.player_tags.get_index() + 1 and pier.emotes.get_index() < pier._top.get_index(),
		"the emote layer is over the names and under the top bar: %s" % [names])
	var bar: Array = pier._top.get_children().map(func(n: Node) -> String: return str(n.name))
	_check(bar == ["Back", "PeopleSlot", "Place", "Energy"], "no HUD key is added for the emotes: %s" % [bar])
	_check(not pier.emotes.ring_open and pier.emotes.mouse_filter == Control.MOUSE_FILTER_IGNORE, "closed, the layer takes no input")
	var box: Rect2 = pier.actor.screen_box(pier.cam)
	await _press(pier, Vector2(box.end.x + 12.0, box.get_center().y))
	_check(not pier.emotes.ring_open, "a tap beside the figure (12 off it) opens nothing")
	await _press(pier, _body(pier), Vector2.INF, 0.32)
	_check(not pier.emotes.ring_open, "a press held 320 ms on the figure opens nothing")
	await _press(pier, _body(pier), _body(pier) + Vector2(30, 0))
	_check(not pier.emotes.ring_open, "a drag from the figure is the joystick, no ring")
	await _until(func() -> bool: return not pier.actor.mover.is_moving() and pier.actor.state != "move", 2.0)
	box = pier.actor.screen_box(pier.cam)
	await _press(pier, Vector2(box.position.x - 6.0, box.get_center().y))
	_check(pier.emotes.ring_open and _keys_up(pier) and not pier.actor.mover.is_moving(),
		"a tap on one's own figure (6 outside its box) opens the ring of four; the player stays")
	await _until(func() -> bool: return false, 0.3)
	var head := _head(pier)
	var ok := true
	for k: String in Emotes.KINDS:
		var key: Control = pier.emotes.key(k)
		var r := key.get_global_rect()
		ok = ok and is_equal_approx(r.size.x, 48.0) and r.end.y <= head.y - Emotes.RING_CLEAR + 1.0 and key.scale.is_equal_approx(Vector2.ONE)
		ok = ok and str(key.get("accessibility_name")) == Emotes.NAMES[k]
	_check(ok, "the keys are Ø48 over the head (%s), each named for screen readers only" % [pier.emotes.key("wave").get_global_rect()])
	var outside := InputEventScreenTouch.new()
	outside.pressed = true
	outside.position = Vector2(20, 700)
	pier.emotes._gui_input(outside)
	_check(not pier.emotes.ring_open and pier.emotes.mouse_filter == Control.MOUSE_FILTER_IGNORE and not pier.actor.mover.is_moving(),
		"a press outside the ring folds it, and goes no further")
	await _until(func() -> bool: return false, 0.2)
	_check(not _keys_up(pier), "… its keys gone")
	pier.emote_tap(_body(pier), _body(pier), 10)
	await _until(func() -> bool: return not pier.emotes.ring_open, Emotes.RING_IDLE_S + 0.5)
	_check(not pier.emotes.ring_open, "4 s with nothing pressed folds it")
	pier.emote_tap(_body(pier), _body(pier), 10)
	_check(pier.is_back_navigation_locked() and not pier.emotes.ring_open and not pier._leaving, "Android Back folds the ring, the pier stays")

func _send(pier: Node3D, room: RoomStub) -> void:
	_check(pier.emote_tap(_body(pier), _body(pier), 10), "the ring again")
	var before := room.sent.size()
	_key(pier, "heart")
	var told: Array = room.sent.slice(before).filter(func(m: Dictionary) -> bool: return m.t == "emote")
	_check(told == [{"t": "emote", "epoch": 1, "emote": "heart"}], "Heart goes to the room: %s" % [told])
	_check(not pier.emotes.ring_open, "… the ring folds")
	var hop := [0.0]   # a lambda takes locals by value: the highest point goes in a box
	var bubble: Control = pier.emotes.bubble(Emotes.SELF)
	await _until(func() -> bool: return false, 0.4, func(): hop[0] = maxf(hop[0], pier.actor.rig.position.y))
	_check(hop[0] > 0.1 and is_zero_approx(pier.actor.rig.position.y), "the player hops once and lands (%.3f)" % hop[0])
	var head := _head(pier)
	var r := bubble.get_global_rect() if is_instance_valid(bubble) else Rect2()
	_check(is_instance_valid(bubble) and bubble.visible and is_equal_approx(r.size.x, 40.0) and is_equal_approx(r.size.y, 46.0)
		and absf(r.get_center().x - head.x) <= 1.0 and absf(r.end.y - (head.y - 6.0)) <= 2.5,
		"its bubble, Ø40 with a 6 tail, sits 6 over the head (%s, head %s)" % [r, head])
	await _until(func() -> bool: return pier.emotes.bubble(Emotes.SELF) == null, Emotes.BUBBLE_S + 0.5)
	await process_frame
	_check(not is_instance_valid(bubble) and pier.emotes.bubble(Emotes.SELF) == null, "after 2 s the bubble goes")

func _cooldown(pier: Node3D, room: RoomStub) -> void:
	pier.emotes.cooldown_left = 2.0
	var before := room.sent.size()
	_check(pier.emote_tap(_body(pier), _body(pier), 10), "cooling down, the ring still opens")
	await process_frame
	var key = pier.emotes.key("laugh")
	_check(is_equal_approx(key.modulate.a, 0.5) and key.cooling > 0.5 and key.cooling < 0.7, "… its keys at half opacity, the arc of what is left (%.2f)" % key.cooling)
	_key(pier, "laugh")
	_check(pier.emotes.ring_open and room.sent.slice(before).filter(func(m: Dictionary) -> bool: return m.t == "emote").is_empty()
		and pier.emotes.bubble(Emotes.SELF) == null and pier.toast.current_text() == "",
		"a key then only shakes: nothing goes, no bubble, no toast, the ring stays")
	pier.emotes.cooldown_left = 0.0
	await process_frame
	_check(is_equal_approx(key.modulate.a, 1.0) and key.cooling == 0.0, "the cooldown over, the keys are whole again")
	_key(pier, "wave")
	var told: Array = room.sent.slice(before).filter(func(m: Dictionary) -> bool: return m.t == "emote")
	_check(told.size() == 1 and told[0].emote == "wave" and is_equal_approx(pier.emotes.cooldown_left, Emotes.COOLDOWN_S), "… and a key sends again, 3 s to the next")
	await process_frame
	await process_frame
	_check(pier.actor._clip == "emote_wave" and is_zero_approx(pier.actor.rig.position.y), "Wave plays its clip (no hop)")
	pier.emotes.close()
	pier.emotes.cooldown_left = 0.0

func _others_emote(pier: Node3D, room: RoomStub, frame: Callable) -> void:
	room.say({"t": "emote", "epoch": 1, "id": 2, "emote": "laugh"})
	var hop := [0.0]
	await _until(func() -> bool: return false, 0.25, func():
		frame.call()
		var rig: Variant = _rig(pier, 2)
		if rig != null: hop[0] = maxf(hop[0], (rig.rig as Node3D).position.y))
	var bubble: Control = pier.emotes.bubble(2)
	var tag: Control = pier.player_tags.tag(2)
	var r := bubble.get_global_rect() if bubble != null else Rect2()
	var t := tag.get_global_rect() if tag != null else Rect2()
	_check(bubble != null and bubble.visible and absf(r.get_center().x - t.get_center().x) <= 1.0 and absf(r.end.y - (t.position.y - 6.0)) <= 2.5,
		"Mia's Laugh: its bubble 6 over her name tag (%s, tag %s)" % [r, t])
	_check(hop[0] > 0.1, "… her rig hops (%.3f)" % hop[0])
	room.say({"t": "emote", "epoch": 1, "id": 2, "emote": "wave"})
	await _until(func() -> bool: return str(_rig(pier, 2).animation) == "emote_wave" if _rig(pier, 2) != null else false, 0.5, frame)
	_check(_rig(pier, 2) != null and str(_rig(pier, 2).animation) == "emote_wave", "Mia's Wave plays her rig's clip")
	await _until(func() -> bool: return str(_rig(pier, 2).animation) != "emote_wave" if _rig(pier, 2) != null else true, 3.0, frame)
	_check(_rig(pier, 2) != null and str(_rig(pier, 2).animation) == "idle", "… and she stands idle again after it")
	pier.emotes.close()
	room.say({"t": "emote", "epoch": 9, "id": 2, "emote": "heart"})
	room.say({"t": "emote", "epoch": 1, "id": 1, "emote": "heart"})
	room.say({"t": "emote", "epoch": 1, "id": 5, "emote": "heart"})
	room.say({"t": "emote", "epoch": 1, "id": 2, "emote": "dance"})
	_check(pier.emotes.bubbles.is_empty(), "a stale epoch, the player's own id, someone not in the layer, an unknown emote: nothing")
	room.say({"t": "emote", "epoch": 1, "id": 2, "emote": "heart"})
	_check(pier.emotes.bubble(2) != null, "Mia's Heart")
	room.say({"t": "left", "id": 2, "count": 1})
	await process_frame
	await process_frame
	_check(pier.emotes.bubble(2) == null, "she leaves the layer: her bubble goes")

## Walking or with a cast planned, the ring does not open; walking with it open folds it.
func _not_while(pier: Node3D) -> void:
	pier.emotes.cooldown_left = 0.0
	_check(pier.emote_tap(_body(pier), _body(pier), 10), "standing: the ring")
	pier.p0_joystick(Vector2(1, 0))
	await process_frame
	await process_frame
	_check(not pier.emotes.ring_open, "the joystick (the player walking) folds it")
	_check(not pier.emote_tap(_body(pier), _body(pier), 10), "walking: no ring")
	pier.p0_joystick(Vector2.ZERO)
	await _until(func() -> bool: return not pier.actor.mover.is_moving() and pier.actor.state != "move", 2.0)
	pier.plan = {"origin": pier.actor.position}
	_check(not pier.emote_tap(_body(pier), _body(pier), 10), "a cast on its way: no ring")
	pier.plan = {}
