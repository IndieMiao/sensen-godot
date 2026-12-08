extends SceneTree
## C-392: the farm owner's side of farm visits (SEN-C-327 D-819 4D / 4E / 5A / 5B; Q-492 R3 / R5; server C-390), headless
## on a scripted room (P0Online fed its server's messages) and scripted servers (the APIs' request):
## - the room: `df-farm:<community>:<parcel>` from the dataset's community; joined where the owner stands, in the room's
##   metres (origin at the grid's corner, C-392#10, as the visitors' side): the visitors drawn where the room has them;
## - the visit notice: `%s is visiting`, 3 s; several within a second in one (`%s and %s are visiting`, `%s and %d others
##   are visiting`); nothing again after a reconnect for those still there, nothing on leaving, again for one who comes back;
## - the visitors' names over their heads (none for the owner); a tap on a visitor opens the name card (Block / Report);
##   Block asks first and sends; the room's `left` takes the card and the name away; Back closes the card;
## - Settings › Privacy: `Farm visits` first (before Blocked players), read once (waiting at half opacity), a tap sends at
##   once (no second tap while waiting), kept stays, refused goes back with `Didn't go through · try again`.
## - C-407: Block / Report's toast is the visit notice's pill in its place; either one showing, the other coming takes
##   its place (both orders), so the two never show together.
## Loaded at run time: they use autoloads (Localization), which a preload here would compile before.
var Owner: GDScript
var RoomOnline: GDScript
var SafetyApi: GDScript
var VisitsApi: GDScript

const ROOM := "df-farm:sf:p-3139010"

class Gate extends RefCounted:
	signal opened

class FakeWalk extends RefCounted:
	var center_grid := Vector2(143.5, 11.5)   # r4 p-5402049: 287 × 23 cells
	var cell_m := 0.8

var checks := 0
var failures := 0
var sent: Array = []
var answers := {}

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("FARM_VISITS checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

## C-402 (4D / 5B): `layer`'s toast is the dark glass pill, centred on the layer, on one line, its top at `top`.
func pill_ok(layer: ToastLayer, top: float) -> bool:
	var p: Control = layer._panel
	var box := p.get_theme_stylebox(&"panel") as UiStyleBox
	return layer.is_pill() and box.bg_color == UiTokens.COLOR_GLASS_FILL_STRONG and is_equal_approx(p.position.y, top) \
		and absf(p.position.x * 2.0 + p.size.x - layer.size.x) <= 1.0 and layer.label().get_line_count() == 1 \
		and is_equal_approx(p.size.y, UiTokens.SIZE_TOAST_MIN_H)

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## A scripted server for both APIs: every request noted; `answers[path]` → {ok, json}, or a Gate to wait for first
## (its answer then `answers[path + "#then"]`).
func fake(api: RefCounted) -> RefCounted:
	api.request = func(method: String, path: String, body) -> Dictionary:
		sent.append([method, path, body])
		var answer = answers.get(path, {"ok": true, "json": {"ok": true}})
		if answer is Gate:
			await (answer as Gate).opened
			answer = answers.get(path + "#then", {"ok": true, "json": {"ok": true}})
		return answer
	return api

func member(id: int, handle: String, name := "") -> Dictionary:
	var m := {"id": id, "player": handle}
	if name != "": m["name"] = name
	return m

func _run() -> void:
	Owner = load("res://scenes/dynamic_farm/farm_room.gd")
	RoomOnline = load("res://modules/dynamic_farm/parcel_room_online.gd")
	SafetyApi = load("res://modules/dynamic_farm/parcel_safety_api.gd")
	VisitsApi = load("res://modules/dynamic_farm/parcel_visits_api.gd")

	# ---- the room's id: the server's farmRoomId (C-390)
	verify(RoomOnline.farm_room("sf-dynamic-farm-20261118-r4", "p-3139010") == ROOM
		and RoomOnline.farm_room("sf-dynamic-farm-20261125-r8", "p-5402049") == "df-farm:sf:p-5402049",
		"the farm's room: df-farm:<the dataset's community>:<parcel>")
	verify(RoomOnline.farm_room("xx-unknown", "p-1") == "" and RoomOnline.farm_room("sf-dynamic-farm-20261118-r4", "") == "",
		"no community or no parcel: no room")
	# ---- the room's metres: origin at the grid's corner (C-392#10): room x = scene x + cx × cell, room z = scene z − cy × cell
	var corner: Vector3 = Owner.corner(FakeWalk.new())
	verify(corner.is_equal_approx(Vector3(-114.8, 0, 9.2)), "the corner of a 287 × 23 grid in the scene (%s)" % corner)
	var rules = JSON.parse_string(FileAccess.get_file_as_string("res://assets/farm/data/dynamic_farm.json"))
	var b: Array = rules.online.farm.bounds
	var far := 544 * 0.8   # the widest grid (geometry.ts MAX_AXIS): x from 0 east, z from 0 south (negative)
	verify(float(b[0]) <= 0.0 and float(b[1]) >= far and float(b[2]) <= -far and float(b[3]) >= 0.0,
		"the server's box (C-390 %s) holds the widest farm in the room's metres" % [b])

	# ---- the notice's words (C-327#33)
	var a: RefCounted = Owner.Arrivals.new()
	verify(Owner.Arrivals.text(["Leo"]) == "Leo is visiting" and Owner.Arrivals.text(["Leo", "Mia"]) == "Leo and Mia are visiting"
		and Owner.Arrivals.text(["Leo", "Mia", "Ann", "Bo"]) == "Leo and 3 others are visiting", "one, two, more")
	var me := member(1, "me00me00me00me00", "Sen")
	var leo := member(4, "ab12ab12ab12ab12", "Leo")
	verify(a.update({1: me}, 1, 0) == "", "the owner alone: nothing")
	verify(a.update({1: me, 4: leo}, 1, 100) == "Leo is visiting", "Leo comes: `Leo is visiting`")
	verify(a.update({1: me, 4: leo}, 1, 200) == "", "the same room again: nothing")
	verify(a.update({1: me, 9: member(9, "ab12ab12ab12ab12", "Leo")}, 1, 5000) == "", "Leo under a new peer id (a reconnect): nothing")
	verify(a.update({1: me}, 1, 6000) == "", "Leo leaves: nothing")
	verify(a.update({1: me, 4: leo}, 1, 9000) == "Leo is visiting", "Leo again later: a new visit")
	verify(a.update({1: me, 4: leo, 7: member(7, "77aa77aa77aa77aa")}, 1, 9500) == "Leo and Traveller 77aa are visiting",
		"within a second of Leo: one notice; one with no name is `Traveller 77aa`")

	# ---- the owner's room on a scripted connection
	var world := Node3D.new()
	root.add_child(world)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.position = Vector3(0, 6, 10)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	var hud := CanvasLayer.new()
	root.add_child(hud)
	var keys := Control.new()
	keys.name = "Keys"
	hud.add_child(keys)
	var bar := Control.new()
	bar.name = "TopBar"
	hud.add_child(bar)
	var owner: Node = Owner.new()
	root.add_child(owner)
	var origin := Vector3(-10, 0, 8)   # the grid's corner in the scene: room (10, -8) is the scene's (0, 0)
	owner.setup(world, hud, 1, 150.0, null, ROOM, origin)
	verify(owner.to_room(Vector3(3, 0, -2)).is_equal_approx(Vector3(13, 0, -10)), "scene (3, -2) is the room's (13, -10)")
	verify(owner.tags.get_index() == 1 and owner.safety.get_index() == hud.get_child_count() - 1,
		"the names over the scene under the top bar; the name card over everything")
	var online: P0Online = P0Online.new()
	online.url = "ws://127.0.0.1:9/v1/parcels/online"   # never reached: stopped at once, the messages come scripted
	var out: Array = []
	online.transport = func(m): out.append(m)
	owner.attach(online, fake(SafetyApi.new()))
	var now := {"ms": 0}
	owner.clock = func(): return now.ms
	owner.start(Vector3(3, 0, -2), func(): return {"position": Vector3(3, 0, -2), "yaw": 0.0, "action": "idle"})
	verify(online.outpost == ROOM and online.spawn_at == Vector2(13, -10) and online.join_message().outpost == ROOM
		and online.source.call().position.is_equal_approx(Vector3(13, 0, -10)),
		"joins its own room where the owner stands, in the room's metres")
	online.stop()   # no socket here: the server's messages come scripted
	await frames()
	var toast: ToastLayer = owner.safety.toast
	var notice: ToastLayer = owner.notices   # C-402: the visit notice is 4D's pill, apart from Block / Report's toast
	verify(notice != null and notice.is_pill() and notice.get_index() < owner.safety.get_index(),
		"the visit notice: 4D's pill, under the name card and its drawers")
	online._message(JSON.stringify({"t": "joined", "outpost": ROOM, "room": 1, "capacity": 9, "rejoined": false, "self": 1, "epoch": 1}))
	online._message(JSON.stringify({"t": "roster", "count": 1, "members": [me]}))
	verify(notice.current_text() == "", "alone on the farm: no notice")
	now.ms = 1000
	online._message(JSON.stringify({"t": "peer", "count": 2, "member": leo}))
	verify(notice.current_text() == "Leo is visiting" and is_equal_approx(notice._left, 3.0) and toast.current_text() == "",
		"Leo comes: `Leo is visiting` for 3 s")
	verify(pill_ok(notice, 110.0), "4D: a dark glass pill, centred, one line, its top at 110 (%s)" % notice._panel.get_rect())
	notice.dismiss()
	online._reset()   # the connection drops and comes back: the server puts the owner back with Leo still there
	online._message(JSON.stringify({"t": "joined", "outpost": ROOM, "room": 1, "capacity": 9, "rejoined": true, "self": 2, "epoch": 2}))
	online._message(JSON.stringify({"t": "roster", "count": 2, "members": [member(2, "me00me00me00me00", "Sen"), member(4, "ab12ab12ab12ab12", "Leo")]}))
	verify(notice.current_text() == "", "back after a reconnect: nothing for Leo, still here")
	now.ms = 5000
	online._message(JSON.stringify({"t": "peer", "count": 3, "member": member(5, "ef56ef56ef56ef56", "Mia")}))
	now.ms = 5400
	online._message(JSON.stringify({"t": "peer", "count": 4, "member": member(6, "aa66aa66aa66aa66", "Ann")}))
	verify(notice.current_text() == "Mia and Ann are visiting" and pill_ok(notice, 110.0), "two within a second: `Mia and Ann are visiting`")
	now.ms = 5800
	online._message(JSON.stringify({"t": "peer", "count": 5, "member": member(7, "bb77bb77bb77bb77", "Bo")}))
	verify(notice.current_text() == "Mia and 2 others are visiting" and pill_ok(notice, 110.0),
		"a third: `Mia and 2 others are visiting`, one line")
	# V-1436: the guide bar where the notice starts — the notice goes under it, also when the bar comes meanwhile.
	var guide := Control.new()
	hud.add_child(guide)
	guide.position = Vector2(32, 110)
	guide.size = Vector2(296, 50)
	owner.place_notice(110.0, [guide])
	verify(pill_ok(notice, 110.0 + 50.0 + ToastLayer.PILL_GAP)
		and not notice._panel.get_global_rect().intersects(guide.get_global_rect()), "the guide bar showing: under it, clear of it")
	guide.visible = false
	notice.advance(0.016)
	verify(pill_ok(notice, 110.0), "the guide bar gone: back under the place chip")
	guide.visible = true
	notice.advance(0.016)
	verify(pill_ok(notice, 168.0), "the guide bar coming back while it shows: under it again")
	notice.dismiss()
	online._message(JSON.stringify({"t": "left", "id": 6, "count": 4}))
	online._message(JSON.stringify({"t": "left", "id": 7, "count": 3}))
	verify(notice.current_text() == "", "leaving: nothing")

	# ---- the visitors' names and the name card (R5)
	for at in [[4, Vector3(10, 0, -8)], [5, Vector3(14, 0, -8)]]:   # the room's frames: scene (0, 0) and (4, 0)
		online.crowd.sample(at[0], {"position": at[1], "yaw": 0.0, "hp": 0, "max_hp": 0, "action": 0, "serial": 0})
	owner.step(0.016, Vector3(-4, 0, 0), cam)
	verify(online.spawn_at == Vector2(6, -8), "a rejoin puts the owner where they stand, in the room's metres")
	var leo_tag: Control = owner.tags.tag(4)
	var leo_head := cam.unproject_position(Vector3(0, 1.85, 0))
	verify(leo_tag != null and absf(leo_tag.position.x + leo_tag.size.x * 0.5 - leo_head.x) < 2.0,
		"Leo's name over the scene's (0, 0), where the room has him")
	verify(owner.tags.tag(4) != null and owner.tags.tag(5) != null and owner.tags.tag(2) == null
		and (owner.tags.tag(4).get_child(0) as Label).text == "Leo", "Leo and Mia have their names over their heads; the owner none")
	owner.step(0.016, Vector3(-4, 0, 0), cam, true)
	verify(owner.tags.tag(4) == null, "a page over the farm: the names go")
	var mid := (cam.unproject_position(Vector3(0, 0, 0)) + cam.unproject_position(Vector3(0, 1.8, 0))) * 0.5
	verify(not owner.pick(cam.unproject_position(Vector3(0, 0, 3))), "empty ground: the farm keeps the tap")
	verify(owner.pick(mid) and owner.safety.card_peer == 4 and owner.is_open(), "a tap on Leo: his name card")
	await frames()
	var card: Control = owner.safety.card
	verify(card.name_label.text == "Leo" and card.friend != null and card.more != null, "the card: Leo, the friend icon and `···` (C-524)")
	verify(owner.back() and not owner.is_open() and not owner.back(), "Back closes the card; then nothing is open")
	owner.pick(mid)
	await frames()
	owner.safety.card.block_pressed.emit()   # C-524: its `···` menu's Block
	await frames()
	var confirm: Control = owner.safety.stack.card()
	verify(confirm != null and (confirm.card.find_child("Title", true, false) as Label).text == "Block Leo?", "Block asks first")
	confirm.move_pressed.emit()
	await frames()
	verify(sent.back() == ["POST", "/parcels/online/block", {"peer": 4}] and toast.current_text() == "Blocked Leo", "and blocks Leo")
	# C-407 (D-819 2C, V-1458): Block / Report's toast is the visit notice's pill in its place (under the guide bar still
	# showing from above), and the two never show together: the later takes the earlier's place.
	verify(pill_ok(toast, 168.0) and toast.current_severity() == ToastLayer.Severity.SUCCESS
		and not toast._panel.get_global_rect().intersects(guide.get_global_rect()),
		"2C: `Blocked Leo` is the dark glass pill, centred, one line, in the notice's place under the guide bar (%s)"
		% toast._panel.get_rect())
	now.ms = 9000
	online._message(JSON.stringify({"t": "peer", "count": 4, "member": member(8, "cc88cc88cc88cc88", "Kai")}))
	verify(notice.current_text() == "Kai is visiting" and is_equal_approx(notice._left, 3.0) and toast.current_text() == ""
		and pill_ok(notice, 168.0), "someone comes while `Blocked Leo` shows: `Kai is visiting` takes its place, 3 s")
	await create_timer(0.4).timeout
	verify(not toast._panel.visible and notice._panel.visible, "`Blocked Leo` gone once its exit plays: one pill on screen")
	online._message(JSON.stringify({"t": "left", "id": 4, "count": 2}))   # the server sends him back to the map (C-390)
	owner.step(0.016, Vector3(-4, 0, 0), cam)
	verify(owner.tags.tag(4) == null and not owner.pick(mid), "Leo's figure and name go with the room's `left`")
	# C-407: the other way round — Block while `Kai is visiting` shows: `Blocked Mia` takes its place.
	var mia_mid := (cam.unproject_position(Vector3(4, 0, 0)) + cam.unproject_position(Vector3(4, 1.8, 0))) * 0.5
	verify(notice.current_text() == "Kai is visiting" and owner.pick(mia_mid), "Mia's card, Kai's notice showing")
	await frames()
	owner.safety.card.block_pressed.emit()   # C-524: its `···` menu's Block
	await frames()
	owner.safety.stack.card().move_pressed.emit()
	await frames()
	verify(sent.back() == ["POST", "/parcels/online/block", {"peer": 5}] and toast.current_text() == "Blocked Mia"
		and notice.current_text() == "" and pill_ok(toast, 168.0), "Block while the notice shows: `Blocked Mia` takes its place")
	await create_timer(0.4).timeout
	verify(not notice._panel.visible and toast._panel.visible, "the notice gone once its exit plays: one pill on screen")
	toast.dismiss()
	owner.pick((cam.unproject_position(Vector3(4, 0, 0)) + cam.unproject_position(Vector3(4, 1.8, 0))) * 0.5)
	await frames()
	verify(owner.is_open(), "Mia's card")
	online._stopped = false   # as if its socket were up (the test stopped it at the start)
	owner.hold()
	verify(not owner.is_open() and online._held, "the farm put aside: the card closes, out of the room until it comes back")
	owner.stop()
	owner.queue_free()
	hud.queue_free()
	world.queue_free()
	await frames()

	# ---- Settings › Privacy › Farm visits (5A / 5B)
	sent.clear()
	var net: Node = root.get_node("Net")
	var token_was: String = net.account.token
	var user_was: String = net.account.user_id
	net.account.token = "c392"; net.account.user_id = "u-c392"
	var view := Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var host: Control = load("res://scenes/dynamic_farm/parcel_profile.gd").new()
	host.safety = fake(SafetyApi.new())
	host.visits_api = fake(VisitsApi.new())
	var read_gate := Gate.new()
	answers["/parcels/visits/settings"] = read_gate
	answers["/parcels/visits/settings#then"] = {"ok": true, "json": {"ok": true, "allow_visits": false}}
	view.add_child(host)
	await frames()
	var settings: Control = host.open_settings()
	await frames(3)
	var titles: Array = settings.find_children("*", "UiSettingRow", true, false).map(func(r): return r.find_child("Title", true, false).text)
	verify(titles.find("Farm visits") >= 0 and titles.find("Farm visits") + 1 == titles.find("Blocked players"),
		"Privacy: `Farm visits` first, then `Blocked players` (%s)" % [titles])
	var row: UiSettingRow = settings.find_child("FarmVisits", true, false)
	verify(row.kind == UiSettingRow.Kind.TOGGLE and row.on and row.pending and is_equal_approx(row._switch.modulate.a, 0.5)
		and sent == [["GET", "/parcels/visits/settings", null]], "read as Settings opens: on (the default) and waiting meanwhile")
	(row.find_child("Hit", true, false) as Button).pressed.emit()
	verify(row.on and sent.size() == 1, "no tap while it waits")
	read_gate.opened.emit()
	await frames()
	verify(not row.on and not row.pending and is_equal_approx(row._switch.modulate.a, 1.0), "the server says off: off")
	var put_gate := Gate.new()
	answers["/parcels/visits/settings"] = put_gate
	answers["/parcels/visits/settings#then"] = {"ok": true, "json": {"ok": true, "allow_visits": true}}
	(row.find_child("Hit", true, false) as Button).pressed.emit()
	await frames()
	verify(row.on and row.pending and sent.back() == ["PUT", "/parcels/visits/settings", {"allow_visits": true}],
		"a tap sends at once, no Save: on, waiting at half opacity")
	(row.find_child("Hit", true, false) as Button).pressed.emit()
	verify(sent.size() == 2 and row.on, "a second tap while it waits does nothing")
	put_gate.opened.emit()
	await frames()
	verify(row.on and not row.pending and host.toast().current_text() == "", "kept: stays on")
	answers["/parcels/visits/settings"] = {"ok": false, "json": {}}
	(row.find_child("Hit", true, false) as Button).pressed.emit()
	await frames()
	verify(sent.back() == ["PUT", "/parcels/visits/settings", {"allow_visits": false}] and row.on and not row.pending
		and host.toast().current_text() == "Didn't go through · try again", "refused: back on, `Didn't go through · try again`")
	var header: Control = settings.header
	verify(pill_ok(host.toast(), load("res://scenes/p0/panels/p0_settings_page.gd").header_bottom() + UiTokens.SPACE_S5)
		and not host.toast()._panel.get_global_rect().intersects(header.get_global_rect()),
		"5B: the pill under the header on one line, clear of the title and the back key (%s, header %s)"
		% [host.toast()._panel.get_global_rect(), header.get_global_rect()])
	answers["/parcels/visits/settings"] = {"ok": true, "json": {"ok": true, "allow_visits": true}}
	host.back()
	await frames(3)
	var count := sent.size()
	settings = host.open_settings()
	await frames(3)
	row = settings.find_child("FarmVisits", true, false)
	verify(row.on and not row.pending and sent.size() == count, "Settings again: as kept, not read again")
	host.queue_free()
	net.account.token = ""; net.account.user_id = ""
	host = load("res://scenes/dynamic_farm/parcel_profile.gd").new()
	view.add_child(host)
	await frames()
	settings = host.open_settings()
	await frames(2)
	verify(settings.find_child("FarmVisits", true, false) == null, "signed out: no `Farm visits`")
	host.queue_free()
	net.account.token = token_was; net.account.user_id = user_was

	# ---- the API's answers
	answers.clear()
	var api: RefCounted = fake(VisitsApi.new())
	answers["/parcels/visits/settings"] = {"ok": true, "json": {"ok": true, "allow_visits": true}}
	verify(await api.allows() == true and await api.set_allow(true), "read and kept")
	answers["/parcels/visits/settings"] = {"ok": false, "json": {"ok": false, "code": "UNAUTHENTICATED"}}
	verify(await api.allows() == null and not await api.set_allow(false), "refused: null, not kept")

	print("FARM_VISITS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
