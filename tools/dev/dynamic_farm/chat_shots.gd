extends SceneTree
## C-525 desktop pictures of the private chat (SEN-C-515 D-1388 figure 3: 3A–3H; figure 5: 5A, 5B, 5D; 1C's unread and
## online dot; SEN-C-582: each row's latest message and time, the `···` scrim, the one-line toasts), on a scripted friends service: the server's lists, history and answers handed in, the social connection
## a stand-in that never opens a socket. Not device evidence (the card's emulator item is): no keyboard on the desktop,
## so 3B is drawn as the page stands with the keyboard 300 high (its keyboard hook).
##   godot --path <project> --resolution 720x1560 --rendering-driver opengl3 --script res://tools/dev/dynamic_farm/chat_shots.gd -- <empty out dir>
## Writes c525_*.png and prints CHAT_SHOTS lines.
const Friends := preload("res://modules/dynamic_farm/parcel_friends.gd")
const FriendsApi := preload("res://modules/dynamic_farm/parcel_friends_api.gd")
const DmsApi := preload("res://modules/dynamic_farm/parcel_dms_api.gd")
const Link := preload("res://modules/dynamic_farm/parcel_social_link.gd")
const ChatPage := preload("res://scenes/dynamic_farm/chat_page.gd")
const FriendsPage := preload("res://scenes/dynamic_farm/friends_page.gd")
const DIR := "user://c525_chat_shots"
const MIA := "aaaa1111aaaa1111"

class FakeAccount extends RefCounted:
	func signed_in() -> bool: return true
class FakeNet extends Node:
	signal account_changed(signed_in: bool)
	var account := FakeAccount.new()
	var client = null
class Terms extends RefCounted:
	var toast: ToastLayer
	func ensure(_layer: Control) -> bool: return true
	func refused() -> void: pass

var out := ""
var f: Node
var view: Control
var wire: Array = []
var history: Array = []

func _initialize() -> void:
	_run.call_deferred()

func _request(method: String, path: String, _body) -> Dictionary:
	if path == "/parcels/friends":
		return {"ok": true, "json": {"ok": true, "max_friends": 100, "incoming": [{"handle": "eeee5555eeee5555", "name": "Leo", "at": 1}], "outgoing": [],
			"friends": [{"handle": MIA, "name": "Mia", "since": 1, "online": true, "unread": 2,
					"last": {"id": 4, "mine": false, "text": "See you at the pier!", "at": _now() - 50000}},
				{"handle": "bbbb2222bbbb2222", "name": "Sunflower_Fisher_2026", "since": 2, "online": false, "unread": 0,
					"last": {"id": 3, "mine": true, "text": "Thanks for the tomatoes", "at": _now() - 86400000}},
				{"handle": "cccc3333cccc3333", "name": "Ana", "since": 3, "online": false, "unread": 0,
					"last": {"id": 2, "mine": false, "text": "night!", "at": _now() - 6 * 86400000}},
				{"handle": "dddd4444dddd4444", "name": "Kai", "since": 4, "online": false}]}}
	if path.begins_with("/parcels/dms?"): return {"ok": true, "json": {"ok": true, "messages": history, "more": false, "last_read": 0}}
	return {"ok": method == "POST", "json": {"ok": true}}

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ""
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	DirAccess.make_dir_recursive_absolute(DIR)
	var age: GDScript = load("res://modules/dynamic_farm/age_gate.gd")
	age.record_path = DIR.path_join("age.json")
	age.keep(true)
	TranslationServer.set_locale("en")
	f = Friends.new()
	f.net = FakeNet.new()
	f.api = FriendsApi.new()
	f.api.request = _request
	f.dms = DmsApi.new()
	f.dms.request = _request
	f.terms = Terms.new()
	f.social = Link.new()
	f.social.name = "Social"
	f.social.transport = func(m: Dictionary): wire.append(m)
	root.add_child(f)
	await _frames(5)
	f.social.open_now()
	view = Control.new()
	view.theme = UiKit.theme()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var now := _now()
	history = [
		{"id": 1, "mine": false, "text": "Are you at the pier?", "at": now - 300000},
		{"id": 2, "mine": true, "text": "Just got there!", "at": now - 240000},
		{"id": 3, "mine": false, "text": "I caught a huge bass lol", "at": now - 60000},
		{"id": 4, "mine": false, "text": "See you at the pier!", "at": now - 50000},
	]
	# 1C: the Friends page with Mia's unread and the online dots
	var friends_page: Control = FriendsPage.new(f)
	view.add_child(friends_page)
	await _frames(10)
	_shot("c525_1c_friends.png")
	# 3A: the chat
	var page: Control = await ChatPage.open_over(friends_page, f, MIA)
	await _frames(15)
	_shot("c525_3a_chat.png")
	# 3B: typing with the keyboard up (300)
	page.keyboard = func() -> float: return 300.0
	page.field.text = "On my way, save me a spot"
	page.field.text_changed.emit(page.field.text)
	page.field.grab_focus()
	await _frames(15)
	_shot("c525_3b_keyboard.png")
	page.field.release_focus()
	page.keyboard = Callable()
	page.field.text = ""
	page.field.text_changed.emit("")
	# 3C: sending and not sent
	page.send("On my way")
	f.social.connected = false
	page.send("save me a spot")
	f.social.connected = true
	await _frames(10)
	_shot("c525_3c_sending_failed.png")
	for m in page.messages.duplicate(): if m.id == 0: page.messages.erase(m)
	page._render(true)
	# 3D: filtered
	page.send("you are such an idiot lol")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": wire.back().nonce, "ok": false, "code": "FILTERED"}))
	await _frames(10)
	_shot("c525_3d_filtered.png")
	page.toast.dismiss()
	page.field.text = ""
	# 3E: too fast
	for w in ["wait", "for", "me", "pls", "!!"]:
		page.send(w)
		f.social.receive(JSON.stringify({"t": "dm_result", "nonce": wire.back().nonce, "ok": true, "id": 10 + page.messages.size(), "at": _now(), "text": w}))
	page.send("hurry")
	f.social.receive(JSON.stringify({"t": "dm_result", "nonce": wire.back().nonce, "ok": false, "code": "TOO_FAST", "retry_after": 4}))
	await _frames(10)
	_shot("c525_3e_too_fast.png")
	page.toast.dismiss()
	page.send_ready_at = 0
	page.field.text = ""
	# 3F: muted
	page.muted_until = now + 3 * 3600000
	page._refresh_field()
	await _frames(10)
	_shot("c525_3f_muted.png")
	page.muted_until = 0
	page._refresh_field()
	# 3G: the `···` menu
	page.open_more()
	await _frames(10)
	_shot("c525_3g_menu.png")
	page.close_menu()
	# 5A: report with messages (from a long press on "I caught a huge bass lol")
	var bass: Dictionary = page.messages.filter(func(m): return m.id == 3)[0]
	page.open_line_menu(bass.key)
	await _frames(10)
	_shot("c525_3g_long_press.png")
	page.menu_node().press("report")
	await _frames(30)
	page.report_drawer().choose("offensive_message")
	await _frames(10)
	_shot("c525_5a_report.png")
	page.report_drawer().close_requested.emit()
	await _frames(20)
	# 5B / 5D: the confirm cards
	page.confirm_remove()
	await _frames(20)
	_shot("c525_5b_remove.png")
	page.back()
	await _frames(20)
	page.confirm_block()
	await _frames(20)
	_shot("c525_5d_block.png")
	page.back()
	await _frames(20)
	# 3H: no longer friends
	page.no_longer_friends()
	await _frames(10)
	_shot("c525_3h_no_longer.png")
	page.queue_free()
	await _frames(2)
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)
	quit()

func _now() -> int: return int(Time.get_unix_time_from_system() * 1000.0)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _shot(name: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		print("CHAT_SHOTS %s (no display: not saved)" % name)
		return
	var image := root.get_texture().get_image()
	image.save_png(out.path_join(name))
	print("CHAT_SHOTS saved %s %dx%d" % [out.path_join(name), image.get_width(), image.get_height()])
