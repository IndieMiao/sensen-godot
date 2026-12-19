extends "res://scenes/p0/panels/p0_people_drawer.gd"
## C-524: the dynamic farm's “people on this layer” drawer (C-330; Q-492 R1) with SEN-C-515 D-1388 figure 2F / 2G's rows
## (the owner's SEN-Q-834, C-515#42; SEN-Q-835 R4): 52 high — their face (32), the name as their name tag writes it,
## the friend icon (friend_ui.gd FriendIcon) and `···`, whose menu (`Block` in red, `Report`) the host opens beside it
## (more_pressed). The player's own row: the face, the name and a grey `You`. The title, `No one else here`, `Close`,
## the fades and the bar are P0PeopleDrawer's, unchanged; P0's own drawer (voice) keeps its rows.
## Rows are {peer, name, handle, self?, friend: "none" | "outgoing" | "incoming" | "friend", busy?, friend_icon?}.
## C-561: `friend_icon` false (signed out, or the server's friends switch off) leaves the icon out: face, name, `···`.

signal friend_pressed(peer: int)
signal more_pressed(peer: int, key: Control)

const FriendUi := preload("res://scenes/dynamic_farm/friend_ui.gd")
const ROW_52 := 52.0
const FACE := 32.0

func _init(title_: String = "", rows_: Array = []) -> void:
	super(title_, rows_, false)   # no voice here: no Mute, no Mute all
	FriendUi.ChatFont.fit_name(title, title_)   # C-894: a visit's `测试D's farm` on iOS, Noto Sans SC behind Nunito

## The drawer and its rows as tall as the 52 rows need (P0PeopleDrawer's rule with its row height).
func _size_rows() -> void:
	var n := _lines()
	var chrome := _CHROME_2 if _two else _CHROME
	height = minf(HEIGHT, chrome + maxi(1, n) * (ROW_52 + 1.0))
	_held.custom_minimum_size.y = minf(HEIGHT - chrome, maxi(1, n) * (ROW_52 + 1.0) - 1.0)

## The friend icons as the rows now say, without building the rows again (an open `···` menu keeps its key).
func update_friends(rows_: Array) -> void:
	rows = rows_
	for r in rows_:
		if bool(r.get("self", false)): continue
		var row := list.get_node_or_null("Person_%d" % int(r.peer))
		var icon := row.get_node_or_null("FriendIcon") if row != null else null
		if icon == null: continue
		icon.state = str(r.get("friend", "none"))
		icon.busy = bool(r.get("busy", false))
		icon.visible = bool(r.get("friend_icon", true))

func row_node(peer: int) -> Control: return list.get_node_or_null("Person_%d" % peer)

func _row(r: Dictionary) -> HBoxContainer:
	var peer := int(r.get("peer", 0))
	var row := _base(r)
	row.name = "Person_%d" % peer
	var icon: Button = FriendUi.FriendIcon.new(str(r.get("friend", "none")))
	icon.busy = bool(r.get("busy", false))
	icon.visible = bool(r.get("friend_icon", true))
	icon.pressed.connect(func(): friend_pressed.emit(peer))
	row.add_child(icon)
	var more: Button = FriendUi.MoreKey.new()
	more.pressed.connect(func(): more_pressed.emit(peer, more))
	row.add_child(more)
	return row

func _self_row(r: Dictionary) -> HBoxContainer:
	var row := _base(r)
	row.name = "Self"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var you := UiKit.label("You", UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_SECONDARY)
	you.name = "You"
	you.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	you.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(you)
	return row

## The face and the name, 52 high.
func _base(r: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = ROW_52
	row.add_theme_constant_override(&"separation", UiTokens.SPACE_S4)
	row.add_child(FriendUi.Face.new(FACE, str(r.get("handle", ""))))
	var name_l := UiKit.label(str(r.get("name", "")), UiTokens.STYLE_ROW_TITLE_XB15)
	name_l.name = "Name"
	FriendUi.ChatFont.fit_name(name_l, name_l.text)   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_as_name(name_l)
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name_l)
	return row
