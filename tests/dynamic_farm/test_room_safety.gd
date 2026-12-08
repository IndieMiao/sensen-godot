extends SceneTree
## C-330: Block and Report in the dynamic farm's rooms (SEN-C-305 §4.3; C-327 D-819 figures 2, 4E and 5C; Q-492 R1, R5),
## headless on a scripted room (P0Online fed its server's messages) and a scripted server (ParcelSafetyApi.request):
## - the people drawer: `<place> · Layer n`, the player first with `You`, the others with Block / Report only (no Mute);
## - Block asks first; kept, `Blocked <name>` and the row goes with the room's `left`; lost, `Didn't go through · try
##   again` and the row stays; Cancel goes back to the drawer;
## - Report: the reason drawer (four fixed reasons, `Choose a reason` until one is chosen), sent → `Report sent` and
##   back to the drawer; again for the same person → `You already reported this` with no drawer; a failure keeps the
##   drawer and its reason;
## - a tap on another player's figure opens their name card over the head (R5); a tap off it closes it; the player's
##   own figure and empty ground open nothing;
## - ParcelSafetyApi's requests and answers; Settings › Blocked players lists, counts and unblocks (and a failed
##   Unblock puts the row back).
## Loaded at run time: they use autoloads (Localization), which a preload here would compile before.
var RoomSafety: GDScript
var SafetyApi: GDScript
var ReportDrawer: GDScript
var Kind := {}

class FakeCrowd extends Node:
	var actors := {}
	func roster(_members: Dictionary) -> void: pass

## C-565: the room's name tags as NameTags hands them out (tag(id)), placed by the test.
class FakeTags extends Control:
	var at := {}
	func tag(id: int) -> Control: return at.get(id)

var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("ROOM_SAFETY checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## A room: the player (1, Sen) and Leo (4), Mia (5) and one with no name (7) in layer 2 of the pier.
func room() -> Node:
	var online: Node = load("res://modules/p0/p0_online.gd").new()
	online.transport = func(_m): pass
	root.add_child(online)
	online.crowd = FakeCrowd.new()
	root.add_child(online.crowd)
	online._message(JSON.stringify({"t": "joined", "outpost": "df-pier:aquatic_park", "room": 2, "capacity": 12, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 4, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen"},
		{"id": 4, "player": "ab12cd34ab12cd34", "name": "Leo"}, {"id": 5, "player": "ef56ef56ef56ef56", "name": "Mia"},
		{"id": 7, "player": "77aa77aa77aa77aa"}]}))
	return online

## The scripted server: every request noted; `answers[path]` → {ok, json}, a Callable for a later answer.
var sent: Array = []
var answers := {}
func api() -> RefCounted:
	var a: RefCounted = SafetyApi.new()
	a.request = func(method: String, path: String, body) -> Dictionary:
		sent.append([method, path, body])
		var answer = answers.get(path, {"ok": true, "json": {"ok": true}})
		return answer
	return a

func drawer_rows(d: Control) -> Array:
	return d.find_child("People", true, false).get_children().filter(func(c): return c is HBoxContainer)

## C-524: a friends service on a scripted server with no friends; signed in by a stand-in Net.
class FakeAccount extends RefCounted:
	func signed_in() -> bool: return true
class FakeNet extends Node:
	var account := FakeAccount.new()
	var client = null
func quiet_friends() -> Node:
	var f: Node = load("res://modules/dynamic_farm/parcel_friends.gd").new()
	f.net = FakeNet.new()
	f.api = load("res://modules/dynamic_farm/parcel_friends_api.gd").new()
	f.api.request = func(_m, _p, _b): return {"ok": true, "json": {"ok": true, "friends": [], "incoming": [], "outgoing": [], "max_friends": 200}}
	root.add_child(f)
	return f

## C-524: Block and Report are in a row's (or the card's) `···` menu: open it and pick.
var layer_ref: Control
func pick_more(owner: Control, id: String) -> void:
	owner.find_child("More", true, false).pressed.emit()
	await frames()
	layer_ref.menu_node().press(id)
	await frames()

func _run() -> void:
	RoomSafety = load("res://scenes/dynamic_farm/room_safety.gd")
	SafetyApi = load("res://modules/dynamic_farm/parcel_safety_api.gd")
	ReportDrawer = load("res://scenes/dynamic_farm/report_drawer.gd")
	Kind = load("res://scenes/p0/panels/p0_settings_page.gd").get_script_constant_map()["Kind"]
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var online := room()
	var layer: Control = RoomSafety.new()
	layer.friends = quiet_friends()
	layer_ref = layer
	view.add_child(layer)
	layer.setup(online, api(), "Aquatic Park")
	await frames()

	# ---- the people drawer (R1)
	verify(RoomSafety.shown_name({"player": "77aa77aa"}) == "Traveller 77aa" and RoomSafety.shown_name({"name": " Leo "}) == "Leo",
		"a name as the name tag writes it")
	verify(layer.rows().map(func(r): return [r.peer, r.name, r.get("self", false)]) ==
		[[1, "Sen", true], [4, "Leo", false], [5, "Mia", false], [7, "Traveller 77aa", false]], "the player first, then the others as listed")
	layer.open_people()
	await frames()
	var d: Control = layer.people
	verify(d != null and layer.stack.drawer() == d, "the people pill's drawer opens")
	verify(d.title.text == "Aquatic Park · Layer 2", "titled with the place and the layer (%s)" % d.title.text)
	verify(not d.all_key.visible and d.find_children("Mute", "", true, false).all(func(k): return not k.visible),
		"no Mute, no Mute all (R1: no voice here)")
	var rows := drawer_rows(d)
	verify(rows.size() == 4 and rows[0].name == "Self" and rows[0].find_child("You", true, false) != null
		and rows[0].find_child("Block", true, false) == null, "the player's own row: `You`, no keys")
	verify(rows[1].find_child("FriendIcon", true, false) != null and rows[1].find_child("More", true, false) != null
		and rows[1].find_child("Block", true, false) == null and is_equal_approx(rows[1].custom_minimum_size.y, 52.0),
		"the others (C-524, D-1388 2F): face, name, friend icon and `···`, 52 high; no Block key on the row")
	rows[1].find_child("More", true, false).pressed.emit()
	await frames()
	var m: Control = layer.menu_node()
	verify(m != null and m.texts() == ["Block", "Report"] and rows[1].find_child("More", true, false).open
		and (m.find_child("Block", true, false).get_node("Text") as Label).get_theme_color(&"font_color") == UiTokens.COLOR_DANGER,
		"`···` opens its menu: Block (red) and Report (2G)")
	verify(layer.back() and not layer.menu_open() and layer.stack.drawer() == d, "Back closes the menu first")

	# ---- Block: Cancel goes back; a failure changes nothing; kept, the row goes with the room's `left`
	await pick_more(rows[1], "block")
	var confirm: Control = layer.stack.card()
	verify(confirm != null and confirm.name == "BlockConfirm", "Block asks first")
	verify((confirm.card.find_child("Title", true, false) as Label).text == "Block Leo?"
		and (confirm.card.find_child("Body", true, false) as Label).text == "You won't see each other.\nThey won't be told."
		and confirm.move.label == "Block" and confirm.move.kind == UiCommandButton.Kind.DESTRUCTIVE and confirm.cancel.label == "Cancel",
		"`Block Leo?`, the two lines, Block in red and Cancel")
	confirm.cancelled.emit()
	await frames()
	verify(layer.stack.card() == null and layer.stack.drawer() == d and sent.is_empty(), "Cancel: back to the drawer, nothing sent")
	answers["/parcels/online/block"] = {"ok": false, "json": {"ok": false, "code": "NOT_IN_ROOM"}}
	await pick_more(drawer_rows(layer.people)[1], "block")
	layer.stack.card().move_pressed.emit()
	await frames()
	verify(sent.size() == 1 and sent[0] == ["POST", "/parcels/online/block", {"peer": 4}], "Block sends Leo's peer id")
	verify(layer.toast.current_text() == "Didn't go through · try again" and drawer_rows(layer.people).size() == 4,
		"refused: the network's line, the row stays")
	answers.erase("/parcels/online/block")
	rows = drawer_rows(layer.people)
	await pick_more(rows[1], "block")
	layer.stack.card().move_pressed.emit()
	await frames()
	verify(layer.toast.current_text() == "Blocked Leo" and layer.toast.current_severity() == ToastLayer.Severity.SUCCESS, "kept: `Blocked Leo`")
	verify(layer.stack.card() == null and layer.stack.drawer() == layer.people, "back to the drawer")
	online._message(JSON.stringify({"t": "left", "id": 4, "count": 3}))   # the server takes Leo out of this player's view
	await frames()
	verify(layer.rows().map(func(r): return r.name) == ["Sen", "Mia", "Traveller 77aa"]
		and drawer_rows(layer.people).size() == 3, "Leo's row goes with the room's `left`")

	# ---- Report
	sent.clear()
	rows = drawer_rows(layer.people)
	await pick_more(rows[1], "report")   # Mia
	var rd: Control = layer.stack.drawer()
	verify(rd != null and rd.get_script() == ReportDrawer, "Report opens the reason drawer")
	verify(rd.title.text == "Report Mia" and rd.find_child("Private", true, false).text == "Reports are private. Mia won't know it was you.",
		"`Report Mia` and the privacy line")
	var reasons: Array = rd.find_child("Reasons", true, false).get_children().map(func(r): return r.find_child("Text", true, false).text)
	verify(reasons == ["Offensive name", "Harassment", "Cheating or bots", "Something else"], "the four fixed reasons (%s)" % [reasons])
	verify(rd.find_children("*", "LineEdit", true, false).is_empty() and rd.find_children("*", "TextEdit", true, false).is_empty(),
		"no free text")
	verify(rd.submit.is_unavailable() and rd.submit.text == "Choose a reason", "no reason yet: `Choose a reason`, unavailable")
	rd.submit.pressed.emit()
	await frames()
	verify(sent.is_empty(), "nothing sent without a reason")
	rd.choose("harassment")
	verify(not rd.submit.is_unavailable() and rd.submit.text == "Submit report", "a reason chosen: `Submit report`")
	answers["/parcels/online/report"] = {"ok": false, "json": {}}
	rd.submit.activated.emit()
	await frames()
	verify(sent.size() == 1 and sent[0] == ["POST", "/parcels/online/report", {"peer": 5, "reason": "harassment"}], "sends the peer and the reason id")
	verify(layer.stack.drawer() == rd and rd.reason == "harassment" and layer.toast.current_text() == "Didn't go through · try again",
		"a failure keeps the drawer and its reason")
	answers.erase("/parcels/online/report")
	rd.submit.activated.emit()
	await frames()
	verify(layer.toast.current_text() == "Report sent" and layer.stack.drawer() == layer.people and layer.people != rd,
		"sent: `Report sent`, back to the people drawer")
	sent.clear()
	await pick_more(drawer_rows(layer.people)[1], "report")
	verify(sent.is_empty() and layer.stack.drawer() == layer.people and layer.toast.current_text() == "You already reported this",
		"Mia again: `You already reported this`, no drawer")
	await pick_more(drawer_rows(layer.people)[2], "report")   # the one with no name
	rd = layer.stack.drawer()
	verify(rd.title.text == "Report Traveller 77aa", "a player with no name: `Report Traveller 77aa`")
	answers["/parcels/online/report"] = {"ok": true, "json": {"ok": true, "already": true}}
	rd.choose("offensive_name"); rd.submit.activated.emit()
	await frames()
	verify(layer.toast.current_text() == "You already reported this", "the server's `already` says so too")
	# The day's reports used up (429 REPORT_LIMIT): its own line, the drawer closes back to the people drawer (C-330#29).
	online._message(JSON.stringify({"t": "peer", "count": 4, "member": {"id": 8, "player": "88dd88dd88dd88dd", "name": "Ray"}}))
	await frames()
	var ray := -1
	for i in drawer_rows(layer.people).size():
		if drawer_rows(layer.people)[i].find_child("More", true, false) != null and str(layer.rows()[i].name) == "Ray": ray = i
	await pick_more(drawer_rows(layer.people)[ray], "report")
	rd = layer.stack.drawer()
	answers["/parcels/online/report"] = {"ok": false, "json": {"ok": false, "code": "REPORT_LIMIT"}}
	rd.choose("harassment"); rd.submit.activated.emit()
	await frames()
	verify(layer.toast.current_text() == "Report limit reached · try tomorrow" and layer.toast.current_severity() == ToastLayer.Severity.ERROR
		and layer.stack.drawer() == layer.people, "the daily limit: `Report limit reached · try tomorrow`, back to the people drawer")
	answers.erase("/parcels/online/report")
	rd = null
	layer.close()
	await frames()
	verify(layer.stack.is_empty() and not layer.is_open(), "leaving the room closes everything")

	# ---- the name card (R5): a tap on another player's figure
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.position = Vector3(0, 6, 10)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	await frames()
	online._message(JSON.stringify({"t": "peer", "count": 4, "member": {"id": 9, "player": "99cc99cc99cc99cc", "name": "Kim"}}))
	online.crowd.actors = {5: {"ready": true, "position": Vector3(0, 0, 0)}, 9: {"ready": true, "position": Vector3(4, 0, 0)},
		1: {"ready": true, "position": Vector3(-4, 0, 0)}}
	var vp := root.get_viewport()
	var mid := (cam.unproject_position(Vector3(0, 0, 0)) + cam.unproject_position(Vector3(0, 1.8, 0))) * 0.5
	verify(layer.figure_at(layer._to_layer(mid)) == 5, "Mia's figure is under its middle")
	verify(not layer.pick(cam.unproject_position(Vector3(0, 0, 3))), "empty ground: no card, the scene keeps the tap")
	verify(not layer.pick((cam.unproject_position(Vector3(-4, 0, 0)) + cam.unproject_position(Vector3(-4, 1.8, 0))) * 0.5),
		"the player's own figure: no name card (that is the emote ring's, R4)")
	verify(layer.pick(mid) and is_instance_valid(layer.card) and layer.card_peer == 5, "a tap on Mia opens her name card")
	await frames()
	var c: Control = layer.card
	verify(c.name_label.text == "Mia" and c.face != null and c.friend.state == "none" and c.more != null
		and c.find_child("Block", true, false) == null, "the card (C-524, D-1388 2A): face, her name, the friend icon and `···`")
	var head: Vector2 = layer._to_layer(cam.unproject_position(Vector3(0, 1.8, 0)))
	verify(c.position.y + c.size.y <= head.y and absf(c.position.x + c.size.x * 0.5 - head.x) < 2.0 and is_equal_approx(c.panel.size.x, 232.0)
		and is_equal_approx(c.panel.size.y, 60.0), "232 × 60, over her head, the tail on it")
	verify(layer.pick(cam.unproject_position(Vector3(0, 0, 3))) and not is_instance_valid(layer.card), "a tap off it closes it")
	layer.pick(mid)
	await frames()
	await pick_more(layer.card, "block")
	verify(not is_instance_valid(layer.card) and layer.stack.card() != null
		and (layer.stack.card().card.find_child("Title", true, false) as Label).text == "Block Mia?", "its Block asks first")
	layer.stack.card().move_pressed.emit()
	await frames()
	verify(sent.back() == ["POST", "/parcels/online/block", {"peer": 5}] and layer.toast.current_text() == "Blocked Mia", "and blocks her")
	layer.pick(mid)
	online._message(JSON.stringify({"t": "left", "id": 5, "count": 2}))
	await frames()
	verify(not is_instance_valid(layer.card), "the card goes when its player leaves the view")
	verify(not layer.pick(mid), "and her figure (gone from the room) opens nothing")
	sent.clear()
	layer.pick((cam.unproject_position(Vector3(4, 0, 0)) + cam.unproject_position(Vector3(4, 1.8, 0))) * 0.5)
	await frames()
	await pick_more(layer.card, "report")
	rd = layer.stack.drawer()
	verify(rd != null and rd.get_script() == ReportDrawer and layer.people == null, "the card's Report: the reason drawer")
	rd.close_requested.emit()
	await frames()
	verify(layer.stack.is_empty() and sent.is_empty(), "✕ sends nothing and goes back to the room (it came from the card)")

	# ---- C-410: place_toast() makes the toasts D-819 figure 2's pill (before or after the layer is ready); unplaced,
	# they keep their place at toast_bottom (the farm room re-anchors its own, C-407)
	verify(not layer.toast.is_pill(), "unplaced: the toasts sit at toast_bottom, as before")
	var bar := Control.new()
	bar.position = Vector2(0, 8)
	bar.size = Vector2(400, 44)
	view.add_child(bar)
	layer.place_toast(64.0, [bar])
	layer.toast.show_toast(RoomSafety.REPORT_SENT, ToastLayer.Severity.SUCCESS)
	await frames()
	var p: Control = layer.toast._panel
	verify(layer.toast.is_pill() and is_equal_approx(p.position.y, 64.0)
		and (p.get_theme_stylebox(&"panel") as UiStyleBox).bg_color == UiTokens.COLOR_GLASS_FILL_STRONG
		and absf(p.position.x * 2.0 + p.size.x - layer.toast.size.x) <= 1.0 and layer.toast.label().get_line_count() == 1,
		"placed after ready: `Report sent` is the dark glass pill, centred, one line, its top at 64 (%s)" % p.get_rect())
	bar.size = Vector2(400, 80)
	await frames()
	verify(is_equal_approx(layer.toast._panel.position.y, 88.0 + ToastLayer.PILL_GAP), "under the bar if it grows (%s)" % layer.toast._panel.position)
	layer.toast.dismiss()
	var early: Control = RoomSafety.new()
	early.place_toast(70.0)
	view.add_child(early)
	verify(early.toast.is_pill() and is_equal_approx(early.toast.pill_top(), 70.0), "placed before ready: the pill from the start")
	early.queue_free()
	bar.queue_free()

	# ---- C-565 (SEN-C-515 D-1388 2A / 2B): the card's tail tip over the figure's name tag, the tag showing under it; the
	# toasts stay in their place over the card, and make way only for a card reaching up into that place.
	await frames()
	var kim_head: Vector2 = layer._to_layer(cam.unproject_position(Vector3(4, 1.8, 0)))
	var name_tags := FakeTags.new()
	name_tags.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	name_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.add_child(name_tags)
	var kim_tag := Control.new()
	kim_tag.size = Vector2(60, 22)
	kim_tag.position = Vector2(kim_head.x - 30.0, kim_head.y - 6.0 - 22.0)   # as NameTags places it
	name_tags.add_child(kim_tag)
	name_tags.at[9] = kim_tag
	layer.tags = name_tags
	verify(layer.pick((cam.unproject_position(Vector3(4, 0, 0)) + cam.unproject_position(Vector3(4, 1.8, 0))) * 0.5)
		and layer.card_peer == 9, "a tap on Kim opens his card")
	await frames()
	c = layer.card
	var tail: Control = c.find_child("Tail", true, false)
	var tip := Vector2(c.position.x + tail.position.x + tail.size.x * 0.5, c.position.y + c.size.y)
	verify(tip.distance_to(Vector2(kim_tag.position.x + 30.0, kim_tag.position.y - 6.0)) < 1.0
		and not Rect2(c.position, c.size).intersects(kim_tag.get_rect()),
		"2A: the tail tip 6 over his name tag, the tag showing whole under the card (tip %s, tag %s)" % [tip, kim_tag.get_rect()])
	layer.toast.show_toast(RoomSafety.FAILED, ToastLayer.Severity.ERROR)
	await frames()
	p = layer.toast._panel
	verify(is_equal_approx(p.position.y, 64.0) and p.get_rect().end.y <= c.position.y,
		"2B: the toast in its place over the card (toast %s, card %s)" % [p.get_rect(), c.get_rect()])
	kim_tag.position.y = 60.0   # Kim near the top bar: his card is held at the top of the layer, in the toasts' place
	await frames(3)
	verify(is_equal_approx(c.position.y, 0.0) and is_equal_approx(p.position.y, c.position.y + c.size.y + ToastLayer.PILL_GAP)
		and not p.get_rect().intersects(Rect2(c.position, c.panel.size)),
		"near the top bar: the toast goes under the card, not over its name and friend icon (toast %s, card %s)" % [p.get_rect(), c.get_rect()])
	layer.pick(cam.unproject_position(Vector3(0, 0, 3)))   # off the card: it closes
	await frames(3)
	verify(not is_instance_valid(layer.card) and is_equal_approx(p.position.y, 64.0), "the card closed: the toast back in its place")
	layer.toast.dismiss()
	layer.tags = null
	layer.pick((cam.unproject_position(Vector3(4, 0, 0)) + cam.unproject_position(Vector3(4, 1.8, 0))) * 0.5)
	await frames()
	c = layer.card
	verify(is_equal_approx(c.position.y + c.size.y, kim_head.y - 6.0 - 22.0 - 6.0),
		"no name tag to hand: the tail as high as a tag would reach over his head (%s, head %s)" % [c.get_rect(), kim_head])
	layer.close()
	name_tags.queue_free()

	# ---- ParcelSafetyApi
	sent.clear()
	var a := api()
	answers["/parcels/online/blocks"] = {"ok": true, "json": {"ok": true, "blocked": [{"handle": "aa", "name": "Leo"}, {"handle": "bb", "name": null}, "junk"]}}
	var list = await a.blocked_list()
	verify(list == [{"handle": "aa", "name": "Leo"}, {"handle": "bb", "name": ""}] and sent.back() == ["GET", "/parcels/online/blocks", null],
		"the Blocked list: handles and names")
	answers["/parcels/online/blocks"] = {"ok": false, "json": {}}
	verify(await a.blocked_list() == null, "unread: null")
	verify(await a.unblock("aa") and sent.back() == ["POST", "/parcels/online/unblock", {"handle": "aa"}], "Unblock by handle")
	var before := sent.size()
	verify(await a.report(5, "rude words") == "failed" and sent.size() == before, "an unknown reason is never sent")
	verify(SafetyApi.reason_ids() == ["offensive_name", "harassment", "cheating", "other"], "the server's reason ids")
	answers["/parcels/online/report"] = {"ok": false, "json": {"ok": false, "code": "REPORT_LIMIT"}}
	verify(await a.report(5, "other") == "limit", "the daily limit reads as `limit`")
	answers["/parcels/online/report"] = {"ok": false, "json": {"ok": false, "code": "SCHEMA"}}
	verify(await a.report(5, "other") == "failed", "any other refusal is a failure")
	answers.erase("/parcels/online/report")

	# ---- Settings › Blocked players
	sent.clear()
	var net: Node = root.get_node("Net")
	var token_was: String = net.account.token
	var user_was: String = net.account.user_id
	net.account.token = "c330"; net.account.user_id = "u-c330"
	var host: Control = load("res://scenes/dynamic_farm/parcel_profile.gd").new()
	host.safety = api()
	host.friends = quiet_friends()   # C-524: a scripted friends service (nothing reaches a server)
	answers["/parcels/online/blocks"] = {"ok": true, "json": {"ok": true, "blocked": [{"handle": "aaaa1111aaaa1111", "name": "Leo"},
		{"handle": "bbbb2222bbbb2222", "name": null}]}}
	view.add_child(host)
	await frames()
	var settings: Control = host.open_settings()
	await frames(3)
	var blocked_row: Control = null
	for r in settings.find_children("*", "UiSettingRow", true, false):
		if r.find_child("Title", true, false).text == "Blocked players": blocked_row = r
	verify(blocked_row != null and blocked_row.find_child("Value", true, false) == null and sent.is_empty(),
		"Settings › Privacy: `Blocked players ›`, no number before the list is read; nothing asked")
	settings.open_pressed.emit("blocked_players")
	await frames(3)
	var page: Control = host.top()
	verify(page.kind == Kind.BLOCKED and page.find_child("Blocked_aaaa1111aaaa1111", true, false) != null
		and page.find_child("Blocked_bbbb2222bbbb2222", true, false).find_child("Title", true, false).text == "Traveller bbbb",
		"the list: Leo, and `Traveller bbbb` for the one with no name")
	answers["/parcels/online/unblock"] = {"ok": false, "json": {}}
	page.find_child("Blocked_aaaa1111aaaa1111", true, false).find_child("Unblock", true, false).pressed.emit()
	await frames(3)
	page = host.top()
	verify(page.find_child("Blocked_aaaa1111aaaa1111", true, false) != null and host._toast.current_text() == "Didn't go through · try again",
		"a failed Unblock puts the row back with the network's line")
	answers.erase("/parcels/online/unblock")
	answers["/parcels/online/blocks"] = {"ok": true, "json": {"ok": true, "blocked": [{"handle": "bbbb2222bbbb2222", "name": null}]}}
	page.find_child("Blocked_aaaa1111aaaa1111", true, false).find_child("Unblock", true, false).pressed.emit()
	await frames(3)
	verify(sent.back() == ["POST", "/parcels/online/unblock", {"handle": "aaaa1111aaaa1111"}] and host._blocked.size() == 1,
		"Unblock sends the handle; the row goes")
	host.top().back_pressed.emit()
	await frames(3)
	settings = host.top()
	var value: Label = null
	for r in settings.find_children("*", "UiSettingRow", true, false):
		if r.find_child("Title", true, false).text == "Blocked players": value = r.find_child("Value", true, false)
	verify(settings.kind == Kind.SETTINGS and value != null and value.text == "1", "back on Settings: `Blocked players` 1")
	host.queue_free()
	net.account.token = token_was; net.account.user_id = user_was

	print("ROOM_SAFETY checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
