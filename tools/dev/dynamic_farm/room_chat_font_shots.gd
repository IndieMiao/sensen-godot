extends SceneTree
## C-741 desktop picture of the room channel's drawer, a chat bar line and a bubble over a head holding Chinese and
## full-width punctuation (，。？！：), on a stand-in for the chat (no room, no server). Not device evidence. To see what a
## system without those characters draws (C-736#46: the Sensen_P0 emulator), hide the system's fonts:
##   FONTCONFIG_FILE=<a fonts.conf with no <dir>> godot --path <project> --resolution 720x1280 --rendering-driver opengl3 \
##     --script res://tools/dev/dynamic_farm/room_chat_font_shots.gd -- <empty out dir>
## Writes c741_room_chat.png and prints ROOM_CHAT_FONT_SHOTS lines.
const Chat := preload("res://modules/dynamic_farm/parcel_room_chat.gd")
const Drawer := preload("res://scenes/dynamic_farm/room_chat_drawer.gd")

## What the drawer reads of the chat (parcel_room_chat.gd's names).
class StandIn extends Control:
	const MAX_CHARS := 200
	const PLACEHOLDER := "Message"
	const NOT_SENT := "Not sent · tap to retry"
	var safe_bottom := 0.0
	var top_limit := 0.0
	var lines: Array = []
	func title() -> String: return "Aquatic Park · Layer 1"
	func muted() -> bool: return false
	func muted_text() -> String: return ""
	func waiting_s() -> int: return 0
	func send(_t: String) -> bool: return false
	func retry(_k: int) -> void: pass
	func report(_k: int) -> void: pass
	func _close_drawer() -> void: pass

const SAID := [
	["Mia", "anyone selling bait?", false],
	["Sunflower_Fisher_2026", "钓到了吗？好，走！", false],
	["You", "时间：今天。码头见！", true],
	["Mia", "ok, see you there", false],
]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if not args.is_empty() else ""
	if DisplayServer.get_name() != "headless": root.size = Vector2i(DisplayServer.window_get_size())
	TranslationServer.set_locale("en")
	var view := Control.new()
	view.theme = UiKit.theme()
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	var bg := ColorRect.new()
	bg.color = Color("6E8FA0")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	view.add_child(bg)
	var stand := StandIn.new()
	for i in SAID.size():
		stand.lines.append({"key": i + 1, "msg": i + 1, "id": i + 1, "peer": i + 2, "handle": "", "name": SAID[i][0], "text": SAID[i][1],
			"at": 0, "mine": SAID[i][2], "state": "sent", "nonce": 0})
	view.add_child(stand)
	# the bar's lines and a bubble over a head, top half
	var chat: Control = Chat.new()
	var col := VBoxContainer.new()
	col.position = Vector2(10, 24)
	col.add_theme_constant_override(&"separation", 4)
	view.add_child(col)
	for l in stand.lines: col.add_child(chat._bar_line(l))
	var bubble: Control = Chat.Bubble.new(SAID[1][1])
	view.add_child(bubble)
	bubble.place(Vector2(290, 64))
	# the drawer, bottom
	var d: Control = Drawer.new(stand)
	d.theme = UiKit.theme()
	view.add_child(d)
	d.field.text = "好？"
	d.field.text_changed.emit(d.field.text)
	for i in 60: await process_frame   # the drawer's rise in
	var lacking := []
	for c in "，。？！：":
		if not UiKit.font(&"bold").has_char(c.unicode_at(0)): lacking.append(c)
	print("ROOM_CHAT_FONT_SHOTS nunito lacks %s" % "".join(lacking))
	if out == "" or DisplayServer.get_name() == "headless":
		print("ROOM_CHAT_FONT_SHOTS (no display: not saved)")
	else:
		var image := root.get_texture().get_image()
		image.save_png(out.path_join("c741_room_chat.png"))
		print("ROOM_CHAT_FONT_SHOTS saved %s %dx%d" % [out.path_join("c741_room_chat.png"), image.get_width(), image.get_height()])
	chat.free()
	quit()
