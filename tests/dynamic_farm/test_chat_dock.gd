extends SceneTree
## C-828 (SEN-C-826 §1 / §4 / §5, the owner's SEN-Q-1329): the chat dock's mic key and folded chip, headless on a stand-in
## voice team and friends (test_room_chat.gd has the dock at the pier: the row, the public screen, typing, sending,
## report, fishing's fold). Checked:
##   the mic key   hidden while the voice team does not show; not in a team: the glass key with the white mic and the
##                 green plus (`solo`), spoken `Invite to voice`, whose tap opens `Invite to voice` in the room's stack:
##                 the online friends (face 36, name, `Online`) each with the invite icon in its state (invite / waiting
##                 / full; a tap invites through the team, its terms over the room), or `No friends online`; following
##                 the team; Close and Back close it; banned outside a team: the banned key, its tap the ban's line;
##                 in a team C-542's looks (off, on, speaking, banned, refused), a tap the mic on / off;
##   the scene row the team pill stays where it was while the dock holds the mic key (key_in_dock), its own key back
##                 otherwise;
##   folded        the chip Ø40 at the row's left: the row and the public screen hidden; the unread dot with a line that
##                 came meanwhile, the Ø16 mic badge while the mic is on, spoken `Chat`; unfolded the row back, the dot
##                 gone.
##   godot --headless --path . --script res://tests/dynamic_farm/test_chat_dock.gd
var checks := 0
var failures := 0
var Chat: GDScript
var VoiceUi: GDScript
var Safety: GDScript

class FriendsStub extends Node:
	signal changed
	signal muted(until: int)
	var friends: Array = []
	var online := {}
	var said: Array = []
	var muted_until := 0
	func online_of(handle: String) -> Variant: return online.get(handle)
	func relation(handle: String) -> String:
		return "friend" if friends.any(func(r): return r.handle == handle) else "none"
	func row(handle: String) -> Dictionary:
		for r in friends: if r.handle == handle: return r
		return {}
	static func shown_name(r: Dictionary) -> String: return str(r.get("name", ""))
	func say(text: String, _severity := 0) -> void: said.append(text)
	func shows() -> bool: return true
	func push_sink(_t: Node) -> void: pass
	func pop_sink(_t: Node) -> void: pass
	func refresh() -> void: pass
	func note_muted(until: int) -> void: muted_until = until

class TeamStub extends Node:
	signal changed
	signal explain_microphone
	signal card_changed
	var friends: FriendsStub
	var showing := true
	var team_members: Array = []
	var mic := false
	var talking := false
	var refused := false
	var is_banned := false
	var listen_only := false
	var states := {}
	var invited: Array = []
	var toggles := 0
	func shows() -> bool: return showing
	func in_team() -> bool: return team_members.size() >= 2
	func members() -> Array: return team_members
	func anyone_speaking() -> bool: return false
	func can_speak() -> bool: return not is_banned and not listen_only
	func microphone_on() -> bool: return mic
	func speaking(_h: String) -> bool: return talking
	func self_handle() -> String: return "me00000000000000"
	func microphone_refused() -> bool: return refused
	func banned() -> bool: return is_banned
	func banned_text() -> String: return "Voice chat is off for you until Nov 20."
	func invite_state(handle: String) -> String: return states.get(handle, "invite")
	func invite(handle: String, layer: Control = null) -> void: invited.append([handle, layer])
	func toggle_microphone() -> void:
		toggles += 1
		mic = not mic
		changed.emit()
	func push_host(_h: Control, _top: Callable) -> void: pass
	func pop_host(_h: Control) -> void: pass
	func invite_card() -> Control: return null

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _frames(n := 2) -> void:
	for i in n: await process_frame

func _tap(c: Control) -> void:
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		c.gui_input.emit(e)
		if c.has_method("_gui_input"): c._gui_input(e)

func _row_name(r: Control) -> String: return (r.find_child("Name", true, false) as Label).text

func _row_shape(r: Control) -> bool:
	return (r.find_child("Online", true, false) as Label).text == "Online" and (r.find_child("Face", true, false) as Control).custom_minimum_size.x == 36.0

func _run() -> void:
	Chat = load("res://modules/dynamic_farm/parcel_room_chat.gd")
	VoiceUi = load("res://scenes/dynamic_farm/voice_team_ui.gd")
	Safety = load("res://scenes/dynamic_farm/room_safety.gd")
	root.size = Vector2i(360, 780)
	var friends := FriendsStub.new()
	root.add_child(friends)
	friends.friends = [{"handle": "mia0000000000000", "name": "Mia"}, {"handle": "kai0000000000000", "name": "Kai"},
		{"handle": "leo0000000000000", "name": "Leo"}]
	friends.online = {"mia0000000000000": true, "kai0000000000000": true, "leo0000000000000": false}
	var team := TeamStub.new()
	team.friends = friends
	root.add_child(team)
	var hud := Control.new()
	hud.theme = UiKit.theme()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(hud)
	var safety: Control = Safety.new()
	safety.friends = friends
	var chat: Control = Chat.new()
	chat.team = team
	chat.friends = friends
	hud.add_child(chat)
	hud.add_child(safety)
	await _frames()
	var o := P0Online.new()
	o.transport = func(_m: Dictionary) -> void: pass
	chat.attach(o, safety, "Aquatic Park")
	o.chat_version = 1
	o.epoch = 1
	o.self_id = 1
	o.members = {1: {"id": 1, "player": "me", "name": "Me"}, 2: {"id": 2, "player": "mia", "name": "Mia"}}
	o.joined.emit({"chat": true, "room": 1, "rejoined": false})
	await _frames()
	_check(chat.bar.visible and chat.mic.visible and chat.mic_look() == "solo" and chat.mic.tooltip_text == "Invite to voice",
		"not in a team: the mic key `solo`, spoken `Invite to voice`")
	_check(is_equal_approx(chat.mic_rect().size.x, 40.0) and is_equal_approx(chat.mic.size.x, 44.0), "Ø40 in a 44 hit area")
	# the scene row keeps the team pill alone while the dock holds the key
	var row: Control = VoiceUi.SceneRow.new(team, null)
	row.key_in_dock = func() -> bool: return chat.has_mic()
	hud.add_child(row)
	team.team_members = [{"handle": "me00000000000000"}, {"handle": "mia0000000000000"}]
	team.changed.emit()
	await _frames()
	_check(row.box.visible and row.pill.visible and not row.key.visible, "in a team: the row shows the pill alone, the key in the dock")
	team.team_members = []
	team.changed.emit()
	await _frames()
	# the invite drawer
	chat.mic.pressed.emit()
	await _frames(3)
	var d: Control = chat.invite_drawer
	_check(d != null and safety.stack.drawer() == d, "its tap: the invite drawer in the room's stack")
	var title: Label = d.find_child("Title", true, false) if d else null
	_check(title != null and title.text == "Invite to voice" and (d.find_child("Close", true, false) as Control) != null, "titled `Invite to voice`, Close at its right")
	var rows: Array = d.rows() if d else []
	_check(rows.size() == 2 and rows.map(_row_name) == ["Mia", "Kai"] and rows.all(_row_shape), "the online friends only, face 36, name, `Online`")
	_check(d.get_global_rect().position.y <= (rows[1] as Control).get_global_rect().position.y and (rows[1] as Control).get_global_rect().end.y <= d.get_global_rect().end.y,
		"the drawer tall enough for its rows (%s, last row %s)" % [d.get_global_rect(), (rows[1] as Control).get_global_rect()])
	var icon: Control = rows[0].find_child("InviteIcon", true, false) if not rows.is_empty() else null
	_check(icon != null and icon.state == "invite", "each with the invite icon")
	icon.pressed.emit()
	_check(team.invited.size() == 1 and team.invited[0][0] == "mia0000000000000" and team.invited[0][1] == safety, "a tap invites through the team (its terms over the room)")
	team.states["mia0000000000000"] = "waiting"
	team.states["kai0000000000000"] = "full"
	team.changed.emit()
	await _frames()
	rows = d.rows()
	_check((rows[0].find_child("InviteIcon", true, false)).state == "waiting" and (rows[1].find_child("InviteIcon", true, false)).state == "full",
		"the icons follow the team: waiting, full")
	friends.online = {}
	friends.changed.emit()
	await _frames()
	rows = d.rows()
	_check(rows.size() == 1 and rows[0] is Label and (rows[0] as Label).text == "No friends online", "none online: `No friends online`")
	var backed: bool = safety.back()
	await _frames()
	_check(backed and safety.stack.is_empty(), "Back closes it")
	# banned outside a team
	team.is_banned = true
	await _frames()
	_check(chat.mic_look() == "banned" and chat.mic.look == "banned", "banned outside a team: the banned key")
	chat.press_mic()
	await _frames()
	_check(friends.said.back() == "Voice chat is off for you until Nov 20." and safety.stack.is_empty(), "its tap: the ban's line, no drawer")
	team.is_banned = false
	# in a team: C-542's looks and the toggle
	team.team_members = [{"handle": "me00000000000000"}, {"handle": "mia0000000000000"}]
	await _frames()
	_check(chat.mic.look == "off", "in a team, mic off: C-542's off")
	chat.press_mic()
	await _frames()
	_check(team.toggles == 1 and chat.mic.look == "on", "a tap: the mic on at once (`on`)")
	team.talking = true
	await _frames()
	_check(chat.mic.look == "speaking", "speaking: the halo")
	team.listen_only = true
	await _frames()
	_check(chat.mic.look == "banned", "banned (listen-only grant) in a team: the lock")
	team.listen_only = false
	team.mic = false
	team.refused = true
	await _frames()
	_check(chat.mic.look == "refused", "refused before: the red !")
	team.refused = false
	team.showing = false
	await _frames()
	_check(not chat.mic.visible and not chat.has_mic(), "the voice team not showing: no mic key in the dock")
	team.showing = true
	# folded
	team.mic = true
	team.talking = false
	chat.fold(true)
	await _frames()
	_check(chat.mode() == "folded" and chat.chip.visible and not chat.bar.visible and chat.chip.tooltip_text == "Chat"
		and is_equal_approx(chat.chip_rect().position.x, 10.0) and is_equal_approx(chat.chip_rect().size.x, 40.0)
		and is_equal_approx(chat.chip_rect().get_center().y, chat.pill_rect().get_center().y), "folded: the Ø40 chip at the row's left, spoken `Chat`")
	_check(chat.chip.mic_on and not chat.chip.unread, "the mic on: its Ø16 mic badge")
	o.said.emit({"id": 2, "msg": 9, "text": "hi", "at": 1})
	await _frames()
	_check(chat.unread and chat.chip.unread, "a line meanwhile: the unread dot")
	team.mic = false
	await _frames()
	_check(not chat.chip.mic_on, "the mic off: no badge")
	chat.fold(false)
	await _frames()
	_check(chat.mode() == "bar" and chat.bar.visible and not chat.chip.visible and not chat.unread and chat.feed_lines().size() == 1,
		"unfolded: the row back, the line in the screen, the dot gone")
	# the safety layer freed while typing (a room swapped under the chat): typing ends, the layer is built again
	chat.start_typing()
	await _frames(3)
	var gone: Control = chat.typing_layer
	_check(chat.typing and gone.get_parent() == safety, "typing over the room")
	safety.free()
	await _frames(2)
	_check(not chat.typing and is_instance_valid(chat.typing_layer) and chat.typing_layer != null and chat.bar.visible and is_instance_valid(chat.toast),
		"its safety layer freed while typing: typing ended, the layer built again, the row back")
	row.free()
	hud.free()
	o.free()
	team.free()
	friends.free()
	print("CHAT_DOCK checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)
